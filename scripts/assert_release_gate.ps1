#!/usr/bin/env pwsh
# Release gate assertion - artifact-driven, not prose-driven.
# Source of truth: artifacts/release/acceptance_gate.json + device_acceptance.json
# In v1 only, FORCE_RELEASE / gate.human_override covers manual fields.
# The v2 gate requires version-specific physical evidence with no override.
# Compile, artifact, blocking-code, main-path and rollback-contract checks always run.

param(
    [string]$CandidateSourceSha,
    [string]$GatePath,
    [string]$DevicePath,
    [switch]$ContractOnly
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$repoRoot = Resolve-Path (Join-Path $PSScriptRoot '..')
$version = (Get-Content -Raw (Join-Path $repoRoot 'VERSION')).Trim()
if ($version -notmatch '^\d+\.\d+(?:\.\d+)?$') {
    throw "Invalid VERSION value: $version"
}

if ($version -match '^0*2\.') {
    if ($version -cnotmatch '^2\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)$') {
        throw 'v2 release requires an exact major.minor.patch VERSION'
    }
    . (Join-Path $PSScriptRoot 'assert_release_gate_v2.ps1')
    if ($ContractOnly) {
        if ($CandidateSourceSha -or $GatePath -or $DevicePath) {
            throw '-ContractOnly cannot be combined with real release evidence arguments'
        }
        & (Join-Path $PSScriptRoot 'test_assert_release_gate_v2.ps1')
        Write-Host "PASS: v$version gate contract checks only (no release authorization)"
        exit 0
    }
    if (-not $GatePath) { $GatePath = Join-Path $repoRoot 'artifacts/release/acceptance_gate.json' }
    if (-not $DevicePath) { $DevicePath = Join-Path $repoRoot 'artifacts/release/device_acceptance.json' }
    Assert-V2ReleaseEvidence -Version $version -CandidateSourceSha $CandidateSourceSha -GatePath $GatePath -DevicePath $DevicePath
    $resolved = git -C $repoRoot rev-parse --verify "$CandidateSourceSha^{commit}"
    if ($LASTEXITCODE -ne 0 -or $resolved -cne $CandidateSourceSha) {
        throw "Candidate source SHA is not a commit in this checkout: $CandidateSourceSha"
    }
    $builtVersion = git -C $repoRoot show "${CandidateSourceSha}:VERSION"
    if ($LASTEXITCODE -ne 0 -or (("$builtVersion").Trim()) -cne $version) {
        throw "Candidate source commit does not contain VERSION $version"
    }
    Write-Host "PASS: v$version release gate evidence for $CandidateSourceSha"
    exit 0
}
if ($ContractOnly -or $CandidateSourceSha -or $GatePath -or $DevicePath) {
    throw 'Custom release-evidence arguments apply only to the v2 gate'
}

$gatePath = Join-Path $repoRoot 'artifacts/release/acceptance_gate.json'
$devicePath = Join-Path $repoRoot 'artifacts/release/device_acceptance.json'
foreach ($p in @($gatePath, $devicePath)) {
    if (-not (Test-Path -LiteralPath $p)) { throw "Missing acceptance artifact: $p" }
}

$gate = Get-Content -Raw -LiteralPath $gatePath | ConvertFrom-Json
$device = Get-Content -Raw -LiteralPath $devicePath | ConvertFrom-Json

$required = @(
    'contract_version', 'release_decision', 'current_main_path', 'rollback_path',
    'validate_local_passed', 'rewrite_validate_passed', 'device_acceptance_passed',
    'acceptance_json_present', 'rollback_verified', 'android_release_apk_present',
    'windows_exe_present', 'known_blockers', 'critical_bugs', 'blocking_failure_codes'
)
foreach ($field in $required) {
    if ($null -eq $gate.$field) { throw "Release gate missing field: $field" }
}

$hasHumanOverride = ($gate.PSObject.Properties.Name -contains 'human_override')
$forceRelease = ($env:FORCE_RELEASE -eq 'true') -or $hasHumanOverride
$manualFields = @('device_acceptance_passed', 'rewrite_validate_passed', 'acceptance_json_present')

$errors = New-Object System.Collections.Generic.List[string]
foreach ($field in @('validate_local_passed','rewrite_validate_passed','device_acceptance_passed','acceptance_json_present','rollback_verified','android_release_apk_present','windows_exe_present')) {
    if (-not [bool]$gate.$field) {
        if ($forceRelease -and ($manualFields -contains $field)) {
            Write-Warning "FORCE_RELEASE: manual field '$field' is [human-override], not a compile/artifact/rollback field."
        }
        else {
            $errors.Add("$field=false")
        }
    }
}

# G6: stale device sample check (maintenance_loop_spec section 7 / section 9).
function Get-JsonLeafValues {
    param([object]$Node, [string]$Key)
    $out = @()
    if ($null -eq $Node) { return $out }
    if ($Node -is [System.Management.Automation.PSCustomObject]) {
        foreach ($prop in $Node.PSObject.Properties) {
            if ($prop.Name -eq $Key) { $out += $prop.Value }
            else { $out += Get-JsonLeafValues -Node $prop.Value -Key $Key }
        }
    }
    return $out
}
$testedAtValues = @(Get-JsonLeafValues -Node $device -Key 'tested_at')
if ($testedAtValues.Count -gt 0) {
    $newest = $null
    foreach ($t in $testedAtValues) {
        if ([string]::IsNullOrWhiteSpace([string]$t)) { continue }
        $parsed = [datetime]::MinValue
        if (-not [datetime]::TryParse([string]$t, [ref]$parsed)) { continue }
        if ($null -eq $newest -or $parsed -gt $newest) { $newest = $parsed }
    }
    if ($null -ne $newest) {
        $sampleAgeDays = [int]([datetime]::UtcNow.Date - $newest.ToUniversalTime().Date).TotalDays
        if ($sampleAgeDays -gt 30) {
            Write-Warning ("device sample stale ({0} days, tested_at={1:yyyy-MM-dd}) - release decision downgraded to continue_grayscale per maintenance_loop_spec section 7" -f $sampleAgeDays, $newest)
            if ($gate.release_decision -eq 'allow_release' -and -not $forceRelease) {
                $errors.Add("device sample stale ($sampleAgeDays days) - release_decision must be continue_grayscale per maintenance_loop_spec section 7")
            }
        }
    }
}
else {
    Write-Warning 'device_acceptance.json has no tested_at field - release decision downgraded to continue_grayscale per maintenance_loop_spec section 7'
    if ($gate.release_decision -eq 'allow_release' -and -not $forceRelease) {
        $errors.Add('device_acceptance.json missing tested_at - release_decision must be continue_grayscale per maintenance_loop_spec section 7')
    }
}
if ([int]$gate.known_blockers -gt 0) { $errors.Add("known_blockers=$($gate.known_blockers)") }
if ([int]$gate.critical_bugs -gt 0) { $errors.Add("critical_bugs=$($gate.critical_bugs)") }
$nonReleaseCodes = @($gate.blocking_failure_codes | Where-Object { $_ -ne 'RELEASE_GATE_BLOCKED' })
if ($nonReleaseCodes.Count -gt 0) { $errors.Add("blocking_failure_codes=$($nonReleaseCodes -join ',')") }
if ($gate.release_decision -ne 'allow_release') {
    if ($forceRelease -and $gate.release_decision -eq 'continue_fixing' -and $hasHumanOverride) {
        Write-Warning 'FORCE_RELEASE: release_decision=continue_fixing is [human-override] (confirmed in gate artifact).'
    }
    else {
        $errors.Add("release_decision=$($gate.release_decision)")
    }
}

# Contract checks: never overridable.
$main = $gate.current_main_path
$rollback = $gate.rollback_path
if ($main.data_plane -ne 'v2_header' -or $main.effective_codec -ne 'opus') {
    $errors.Add('current_main_path is not v2_header+opus')
}
if ($rollback.data_plane -ne 'legacy_las1' -or $rollback.effective_codec -ne 'pcm16') {
    $errors.Add('rollback_path is not legacy_las1+pcm16')
}
if ($device.acceptance_decision -ne 'passed') {
    if ($forceRelease) {
        Write-Warning "FORCE_RELEASE: device_acceptance=$($device.acceptance_decision) is [human-override]."
    }
    else {
        $errors.Add("device_acceptance=$($device.acceptance_decision)")
    }
}
if ($device.test_matrix.usb_synthetic.status -ne 'passed' -or $device.test_matrix.wifi_windows_loopback.status -ne 'passed') {
    if ($forceRelease) {
        Write-Warning 'FORCE_RELEASE: device test_matrix statuses are [human-override].'
    }
    else {
        $errors.Add('device_acceptance: both usb_synthetic and wifi_windows_loopback must be passed')
    }
}

if ($errors.Count -gt 0) {
    throw "Release gate blocked: $($errors -join '; ')"
}

if ($forceRelease) {
    Write-Host "PASS: release gate open for v$version (FORCE_RELEASE: manual items are [human-override])"
}
else {
    Write-Host "PASS: release gate open for v$version (main=v2_header+opus, rollback=legacy_las1+pcm16)"
}
exit 0
