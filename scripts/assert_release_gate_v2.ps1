# Validation implementation; dot-sourced by assert_release_gate.ps1.
# This file does not authorize publication or create evidence.

function Get-V2Field {
    param($Record, [string]$Field, [string]$Label)
    if ($Record -isnot [System.Management.Automation.PSCustomObject]) {
        throw "$Label must be a JSON object"
    }
    $property = $Record.PSObject.Properties[$Field]
    if ($null -eq $property -or $null -eq $property.Value) {
        throw "$Label missing field: $Field"
    }
    return ,$property.Value
}

function Confirm-V2Value {
    param($Actual, [string]$Expected, [string]$Label)
    if ($Actual -isnot [string] -or $Actual -cne $Expected) {
        throw "$Label must be '$Expected'"
    }
}

function Confirm-V2Boolean {
    param($Actual, [bool]$Expected, [string]$Label)
    if ($Actual -isnot [bool] -or $Actual -ne $Expected) {
        throw "$Label must be the JSON boolean $Expected"
    }
}

function Confirm-V2Zero {
    param($Actual, [string]$Label)
    if (($Actual -isnot [int] -and $Actual -isnot [long]) -or $Actual -ne 0) {
        throw "$Label must be the JSON integer 0"
    }
}

function Confirm-V2SchemaVersion {
    param($Actual, [string]$Label)
    if (($Actual -isnot [int] -and $Actual -isnot [long]) -or $Actual -ne 2) {
        throw "$Label must use contract_version 2"
    }
}

function Get-V2TestedTime {
    param($Value, [string]$Label)
    # PowerShell 7.5's JSON parser may already have converted an ISO date.
    if ($Value -is [datetime] -and $Value.Kind -eq [System.DateTimeKind]::Utc) {
        return [datetimeoffset]$Value
    }
    $date = [datetimeoffset]::MinValue
    if ($Value -isnot [string] -or $Value -cnotmatch '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,7})?Z$' -or
        -not [datetimeoffset]::TryParse($Value, [System.Globalization.CultureInfo]::InvariantCulture,
            [System.Globalization.DateTimeStyles]::AssumeUniversal, [ref]$date)) {
        throw "$Label must be an ISO-8601 UTC timestamp"
    }
    return $date
}

function Confirm-V2HardwareName {
    param($Value, [string]$Label)
    if ($Value -isnot [string] -or $Value.Trim().Length -lt 3 -or
        $Value -match '(?i)\b(?:emulator|simulator|synthetic|virtual machine|placeholder|unknown)\b') {
        throw "$Label must identify physical hardware"
    }
}

function Assert-V2ReleaseEvidence {
    param(
        [string]$Version,
        [string]$CandidateSourceSha,
        [string]$GatePath,
        [string]$DevicePath,
        [datetimeoffset]$NowUtc = [datetimeoffset]::UtcNow
    )

    if ($Version -cnotmatch '^2\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)$') {
        throw 'v2 release requires an exact major.minor.patch VERSION'
    }
    if ($CandidateSourceSha -cnotmatch '^[0-9a-f]{40}$' -or $CandidateSourceSha -eq ('0' * 40)) {
        throw 'v2 release requires -CandidateSourceSha with the full built commit SHA'
    }
    if ($env:FORCE_RELEASE -ieq 'true') {
        throw 'FORCE_RELEASE is not accepted by the v2 release gate'
    }
    foreach ($path in @($GatePath, $DevicePath)) {
        $manifest = Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
        if ($null -eq $manifest -or $manifest.PSIsContainer -or
            ($manifest.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
            throw "Missing or non-regular v2 acceptance artifact: $path"
        }
    }
    $gate = Get-Content -Raw -LiteralPath $GatePath | ConvertFrom-Json
    $device = Get-Content -Raw -LiteralPath $DevicePath | ConvertFrom-Json
    foreach ($artifact in @($gate, $device)) {
        if ($artifact.PSObject.Properties.Name -contains 'human_override') {
            throw 'human_override cannot authorize a v2 release'
        }
        Confirm-V2SchemaVersion (Get-V2Field $artifact 'contract_version' 'V2 manifest') 'V2 manifest'
        Confirm-V2Value (Get-V2Field $artifact 'release_version' 'V2 manifest') $Version 'Manifest release_version'
        Confirm-V2Value (Get-V2Field $artifact 'source_sha' 'V2 manifest') $CandidateSourceSha 'Manifest source_sha'
    }
    Confirm-V2Value (Get-V2Field $gate 'release_decision' 'Release gate') 'allow_release' 'release_decision'
    foreach ($field in @('validate_local_passed','rewrite_validate_passed','device_acceptance_passed',
        'acceptance_json_present','rollback_verified','android_release_apk_present','windows_exe_present')) {
        Confirm-V2Boolean (Get-V2Field $gate $field 'Release gate') $true $field
    }
    Confirm-V2Zero (Get-V2Field $gate 'known_blockers' 'Release gate') 'known_blockers'
    Confirm-V2Zero (Get-V2Field $gate 'critical_bugs' 'Release gate') 'critical_bugs'
    $codes = Get-V2Field $gate 'blocking_failure_codes' 'Release gate'
    if ($codes -isnot [array] -or $codes.Count -ne 0) {
        throw 'blocking_failure_codes must be an empty JSON array'
    }
    $main = Get-V2Field $gate 'current_main_path' 'Release gate'
    Confirm-V2Value (Get-V2Field $main 'data_plane' 'Main path') 'v2_header' 'Main data plane'
    Confirm-V2Value (Get-V2Field $main 'effective_codec' 'Main path') 'opus' 'Main codec'
    $rollback = Get-V2Field $gate 'rollback_path' 'Release gate'
    Confirm-V2Value (Get-V2Field $rollback 'data_plane' 'Rollback path') 'legacy_las1' 'Rollback data plane'
    Confirm-V2Value (Get-V2Field $rollback 'effective_codec' 'Rollback path') 'pcm16' 'Rollback codec'
    Confirm-V2Value (Get-V2Field $device 'acceptance_decision' 'Device manifest') 'passed' 'acceptance_decision'

    $sources = [ordered]@{
        'windows' = 'windows_loopback'
        'linux' = 'linux_loopback'
        'macos' = 'macos_loopback'
    }
    $expected = foreach ($platform in $sources.Keys) {
        foreach ($transport in @('wifi', 'usb')) { "${platform}:$transport" }
    }
    $matrix = Get-V2Field $device 'test_matrix' 'Device manifest'
    if ($matrix -isnot [array] -or $matrix.Count -ne $expected.Count) {
        throw "test_matrix requires exactly $($expected.Count) physical platform/transport records"
    }
    $seenRuns = [System.Collections.Generic.HashSet[string]]::new()
    $seenHashes = [System.Collections.Generic.HashSet[string]]::new()
    $seenFiles = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $deviceDir = Split-Path -Parent (Resolve-Path -LiteralPath $DevicePath).Path
    $directory = Get-Item -LiteralPath $deviceDir
    if ($directory.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
        throw 'Device manifest evidence directory must not be a symlink'
    }

    foreach ($sample in $matrix) {
        $platform = Get-V2Field $sample 'platform' 'Physical record'
        $transport = Get-V2Field $sample 'transport' 'Physical record'
        $run = "${platform}:$transport"
        if ($expected -cnotcontains $run -or -not $seenRuns.Add($run)) {
            throw "Invalid or duplicate physical platform/transport record: $run"
        }
        Confirm-V2Value (Get-V2Field $sample 'status' $run) 'passed' "$run status"
        Confirm-V2Value (Get-V2Field $sample 'source_sha' $run) $CandidateSourceSha "$run source_sha"
        Confirm-V2Value (Get-V2Field $sample 'audio_source' $run) $sources[$platform] "$run audio_source"
        Confirm-V2Boolean (Get-V2Field $sample 'physical_devices' $run) $true "$run physical_devices"
        Confirm-V2Boolean (Get-V2Field $sample 'synthetic' $run) $false "$run synthetic"
        Confirm-V2HardwareName (Get-V2Field $sample 'sender_model' $run) "$run sender_model"
        Confirm-V2HardwareName (Get-V2Field $sample 'android_model' $run) "$run android_model"
        $duration = Get-V2Field $sample 'duration_sec' $run
        if (($duration -isnot [int] -and $duration -isnot [long]) -or $duration -lt 1800) {
            throw "$run duration_sec must be a JSON integer of at least 1800"
        }
        $time = Get-V2TestedTime (Get-V2Field $sample 'tested_at' $run) "$run tested_at"
        if ($time -lt $NowUtc.AddDays(-30) -or $time -gt $NowUtc.AddMinutes(5)) {
            throw "$run physical evidence is stale or future-dated"
        }

        $relative = Get-V2Field $sample 'evidence_file' $run
        $hash = Get-V2Field $sample 'evidence_sha256' $run
        if ($relative -isnot [string] -or $relative -cnotmatch '^[A-Za-z0-9][A-Za-z0-9._-]*$' -or
            $relative.EndsWith('.') -or -not $seenFiles.Add($relative)) {
            throw "$run evidence_file must be a unique filename beside the device manifest"
        }
        if ($hash -isnot [string] -or $hash -cnotmatch '^[0-9a-f]{64}$' -or -not $seenHashes.Add($hash)) {
            throw "$run evidence_sha256 must be a unique lowercase SHA-256"
        }
        $file = Get-Item -LiteralPath (Join-Path $deviceDir $relative) -ErrorAction SilentlyContinue
        if ($null -eq $file -or $file.PSIsContainer -or $file.Length -le 0 -or
            ($file.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
            throw "$run evidence_file is missing, empty, or not a regular local file"
        }
        if ((Get-FileHash -Algorithm SHA256 -LiteralPath $file.FullName).Hash.ToLowerInvariant() -cne $hash) {
            throw "$run evidence_sha256 does not match the file"
        }
    }
}
