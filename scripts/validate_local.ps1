param(
    [switch]$SkipCargoFmt,
    [switch]$SkipCargoTests,
    [switch]$SkipDesktopCheck,
    [switch]$SkipFlutter,
    [switch]$SkipAndroidBuild
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Invoke-Step {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,
        [Parameter(Mandatory = $true)]
        [scriptblock]$Action
    )

    Write-Host "`n==> $Name" -ForegroundColor Cyan
    & $Action
    if ($LASTEXITCODE -ne 0) {
        throw "Step failed: $Name (exit code: $LASTEXITCODE)"
    }
}

$repoRoot = Resolve-Path (Join-Path $PSScriptRoot '..')
Push-Location $repoRoot

try {
    Invoke-Step -Name 'Version sync check' -Action {
        powershell -ExecutionPolicy Bypass -File (Join-Path $repoRoot 'scripts/check_version_sync.ps1')
    }

    if (-not $SkipCargoFmt) {
        Invoke-Step -Name 'cargo fmt --all -- --check' -Action {
            cargo fmt --all -- --check
        }
    }

    Invoke-Step -Name 'cargo check' -Action {
        cargo check
    }

    if (-not $SkipCargoTests) {
        Invoke-Step -Name 'cargo test -p lan_audio_protocol -p lan_audio_server' -Action {
            cargo test -p lan_audio_protocol -p lan_audio_server
        }
        Invoke-Step -Name 'cargo test -p lan_audio_protocol -- legacy' -Action {
            cargo test -p lan_audio_protocol -- legacy
        }
    }

    if (-not $SkipDesktopCheck) {
        Invoke-Step -Name 'cargo check -p lan_audio_desktop' -Action {
            cargo check -p lan_audio_desktop
        }
    }

    if (-not $SkipFlutter) {
        Push-Location (Join-Path $repoRoot 'apps/android_flutter')
        try {
            Invoke-Step -Name 'UI token & fake-control lint' -Action {
                $colorHits = Get-ChildItem -Path lib -Recurse -Filter '*.dart' | Select-String -Pattern 'Color[(]0x|Colors[.](white|black|red|blue|green|grey|orange)' | Where-Object { $_.Path -notmatch 'audio_console_(theme|status)[.]dart$' }
                if ($colorHits) { $colorHits | ForEach-Object { Write-Host $_ }; throw "UI token lint: found $($colorHits.Count) hardcoded color hit(s) outside audio_console_theme.dart/audio_console_status.dart" }
                $fakeHits   = Get-ChildItem -Path lib -Recurse -Filter '*.dart' | Select-String -Pattern 'onTap:\s*\(\)\s*\{\s*\}'
                if ($fakeHits) { $fakeHits | ForEach-Object { Write-Host $_ }; throw "fake-control lint: found $($fakeHits.Count) empty onTap handler(s)" }
                Write-Host 'UI token lint: 0 hits; fake-control lint: 0 hits'
            }
            Invoke-Step -Name 'flutter pub get' -Action {
                flutter pub get
            }
            Invoke-Step -Name 'flutter analyze' -Action {
                flutter analyze
            }
            Invoke-Step -Name 'flutter test' -Action {
                flutter test
            }
        }
        finally {
            Pop-Location
        }
    }

    if (-not $SkipAndroidBuild) {
        $localPropsPath = Join-Path $repoRoot 'apps/android_flutter/android/local.properties'
        if (-not (Test-Path $localPropsPath)) {
            Invoke-Step -Name 'Prepare android/local.properties' -Action {
                powershell -ExecutionPolicy Bypass -File (Join-Path $repoRoot 'scripts/write_local_properties.ps1')
            }
        }

        Push-Location (Join-Path $repoRoot 'apps/android_flutter/android')
        try {
            Invoke-Step -Name 'gradlew.bat assembleDebug' -Action {
                cmd /c gradlew.bat assembleDebug
            }
        }
        finally {
            Pop-Location
        }
    }

    Write-Host "`nLocal validation completed successfully." -ForegroundColor Green
}
finally {
    Pop-Location
}
