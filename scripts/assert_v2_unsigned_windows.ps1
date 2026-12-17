[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$BinaryPath,
    [Parameter(Mandatory)][string]$InstallerPath
)

$ErrorActionPreference = 'Stop'

foreach ($path in @($BinaryPath, $InstallerPath)) {
    $file = Get-Item -LiteralPath $path
    if ($file -isnot [System.IO.FileInfo] -or $file.Length -le 0) {
        throw "Expected a nonempty Windows executable: $path"
    }
    $status = (Get-AuthenticodeSignature -LiteralPath $file.FullName).Status
    if ($status -ne 'NotSigned') {
        throw "Expected Authenticode status NotSigned for this build, got ${status}: $($file.Name)"
    }
    Write-Host "Verified Windows Authenticode status NotSigned: $($file.Name)"
}
