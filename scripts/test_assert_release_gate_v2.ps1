#!/usr/bin/env pwsh
# Fixture tests for the v2 contract. These never produce actual release evidence.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot 'assert_release_gate_v2.ps1')

$dir = Join-Path ([System.IO.Path]::GetTempPath()) ("lan-v2-gate-test-" + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $dir
$gatePath = Join-Path $dir 'gate.json'
$devicePath = Join-Path $dir 'device.json'
$sha = 'a' * 40
$now = [datetimeoffset]::Parse('2026-12-15T08:00:00Z')
$savedForce = $env:FORCE_RELEASE
$script:count = 0

function New-GateFixture {
    return @{
        contract_version = 2
        release_version = '2.0.0'
        source_sha = $sha
        release_decision = 'allow_release'
        validate_local_passed = $true
        rewrite_validate_passed = $true
        device_acceptance_passed = $true
        acceptance_json_present = $true
        rollback_verified = $true
        android_release_apk_present = $true
        windows_exe_present = $true
        known_blockers = 0
        critical_bugs = 0
        blocking_failure_codes = @()
        current_main_path = @{ data_plane = 'v2_header'; effective_codec = 'opus' }
        rollback_path = @{ data_plane = 'legacy_las1'; effective_codec = 'pcm16' }
    }
}

function New-DeviceFixture {
    $matrix = foreach ($platform in @('windows', 'linux')) {
        foreach ($transport in @('wifi', 'usb')) {
            $filename = "$platform-$transport.test-only.txt"
            $path = Join-Path $dir $filename
            [System.IO.File]::WriteAllText($path, "LOCAL NON-RELEASE FIXTURE $platform/$transport")
            @{
                platform = $platform
                transport = $transport
                status = 'passed'
                source_sha = $sha
                audio_source = "${platform}_loopback"
                physical_devices = $true
                synthetic = $false
                sender_model = 'TEST ONLY Sender'
                android_model = 'TEST ONLY Android'
                duration_sec = 1800
                tested_at = '2026-12-14T08:00:00Z'
                evidence_file = $filename
                evidence_sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $path).Hash.ToLowerInvariant()
            }
        }
    }
    return @{
        contract_version = 2
        release_version = '2.0.0'
        source_sha = $sha
        acceptance_decision = 'passed'
        test_matrix = $matrix
    }
}

function Confirm-Case {
    param(
        [string]$Name,
        [scriptblock]$Edit,
        [string]$ExpectedFailure
    )
    $gate = New-GateFixture
    $device = New-DeviceFixture
    if ($Edit) { & $Edit $gate $device }
    $gate | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $gatePath
    $device | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $devicePath
    $failure = $null
    try {
        Assert-V2ReleaseEvidence -Version '2.0.0' -CandidateSourceSha $sha -GatePath $gatePath -DevicePath $devicePath -NowUtc $now
    } catch {
        $failure = $_.Exception.Message
    }
    if ($ExpectedFailure) {
        if (-not $failure -or $failure -notmatch $ExpectedFailure) { throw "Unexpected result in '${Name}': $failure" }
    } elseif ($failure) {
        throw "Unexpected rejection in '${Name}': $failure"
    }
    $script:count++
}

try {
    $env:FORCE_RELEASE = 'false'
    Confirm-Case 'matching v2 shape' {} ''
    Confirm-Case 'inherited override' { param($g, $d) $g.human_override = @{ reason = 'v1.23 historical fixture' } } 'human_override'
    Confirm-Case 'version mismatch' { param($g, $d) $g.release_version = '1.23' } 'release_version'
    Confirm-Case 'source mismatch' { param($g, $d) $d.source_sha = 'b' * 40 } 'source_sha'
    Confirm-Case 'partial matrix' { param($g, $d) $d.test_matrix = @($d.test_matrix | Select-Object -First 3) } 'exactly 4'
    Confirm-Case 'experimental sender is not accepted in production' { param($g, $d) $d.test_matrix[3].platform = 'macos' } 'Invalid or duplicate'
    Confirm-Case 'duplicate route' { param($g, $d) $d.test_matrix[1].transport = 'wifi' } 'duplicate'
    Confirm-Case 'short physical run' { param($g, $d) $d.test_matrix[0].duration_sec = 1799 } 'at least 1800'
    Confirm-Case 'stale sample' { param($g, $d) $d.test_matrix[0].tested_at = '2026-11-01T08:00:00Z' } 'stale'
    Confirm-Case 'future sample' { param($g, $d) $d.test_matrix[0].tested_at = '2026-12-15T09:00:00Z' } 'future-dated'
    Confirm-Case 'synthetic flag' { param($g, $d) $d.test_matrix[0].synthetic = $true } 'synthetic'
    Confirm-Case 'synthetic audio source' { param($g, $d) $d.test_matrix[0].audio_source = 'synthetic' } 'audio_source'
    Confirm-Case 'nonphysical device' { param($g, $d) $d.test_matrix[0].physical_devices = $false } 'physical_devices'
    Confirm-Case 'emulator name' { param($g, $d) $d.test_matrix[0].android_model = 'Android Emulator' } 'physical hardware'
    Confirm-Case 'string boolean' { param($g, $d) $g.validate_local_passed = 'false' } 'JSON boolean'
    Confirm-Case 'rollback not verified' { param($g, $d) $g.rollback_verified = $false } 'rollback_verified'
    Confirm-Case 'record source mismatch' { param($g, $d) $d.test_matrix[0].source_sha = 'b' * 40 } 'source_sha'
    Confirm-Case 'evidence digest changed' { param($g, $d) $d.test_matrix[0].evidence_sha256 = 'b' * 64 } 'does not match'
    Confirm-Case 'evidence missing' { param($g, $d) $d.test_matrix[0].evidence_file = 'absent.bin' } 'missing'
    if ($PSVersionTable.PSEdition -eq 'Core' -and [Environment]::OSVersion.Platform -eq [PlatformID]::Unix) {
        Confirm-Case 'evidence symlink' {
            param($g, $d)
            $target = Join-Path $dir $d.test_matrix[0].evidence_file
            $null = [System.IO.File]::CreateSymbolicLink((Join-Path $dir 'symlink.test-only'), $target)
            $d.test_matrix[0].evidence_file = 'symlink.test-only'
        } 'not a regular local file'
    }
    Confirm-Case 'evidence traversal' { param($g, $d) $d.test_matrix[0].evidence_file = '../outside.bin' } 'beside the device manifest'
    Confirm-Case 'blocking failures present' { param($g, $d) $g.blocking_failure_codes = @('RELEASE_GATE_BLOCKED') } 'empty JSON array'
    $env:FORCE_RELEASE = 'true'
    Confirm-Case 'FORCE_RELEASE rejected' {} 'FORCE_RELEASE'
    Write-Host "$count v2 gate contract fixture checks passed; fixtures are not physical evidence."
} finally {
    $env:FORCE_RELEASE = $savedForce
    Remove-Item -LiteralPath $dir -Force -Recurse
}
