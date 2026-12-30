param(
    [string]$ReleaseDirectory = (Join-Path $PSScriptRoot '..\apps\client\build\windows\x64\runner\Release'),
    [string]$Destination = (Join-Path $PSScriptRoot '..\apps\client\build\reelnest-windows-installer-x64.zip'),
    [string]$PayloadDirectory = (Join-Path $PSScriptRoot '..\apps\client\build\windows-installer-payload')
)

$ErrorActionPreference = 'Stop'
$ReleaseDirectory = (Resolve-Path -LiteralPath $ReleaseDirectory).Path
$destinationParent = Split-Path -Parent ([IO.Path]::GetFullPath($Destination))
New-Item -ItemType Directory -Path $destinationParent -Force | Out-Null
if (Test-Path -LiteralPath $Destination) { throw "Installer bundle already exists: $Destination" }
if (Test-Path -LiteralPath $PayloadDirectory) { Remove-Item -LiteralPath $PayloadDirectory -Recurse -Force }
New-Item -ItemType Directory -Path $PayloadDirectory -Force | Out-Null

# Keep the installer bundle self-contained. The portable ZIP remains the
# separately published artifact. This avoids depending on .NET ZIP support for
# the Deflate-9 portable archive during installation.
$payload = @(Get-ChildItem -LiteralPath $ReleaseDirectory | Where-Object {
    ($_.PSIsContainer -and $_.Name -eq 'data') -or
    (-not $_.PSIsContainer -and ($_.Name -eq 'reelnest.exe' -or $_.Extension.ToLowerInvariant() -eq '.dll'))
})
foreach ($item in $payload) {
    Copy-Item -LiteralPath $item.FullName -Destination (Join-Path $PayloadDirectory $item.Name) -Recurse -Force
}
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'windows-installer.ps1') -Destination (Join-Path $PayloadDirectory 'ReelNestSetup.ps1')
@'
@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0ReelNestSetup.ps1" -PayloadRoot "%~dp0"
if errorlevel 1 pause
'@ | Set-Content -LiteralPath (Join-Path $PayloadDirectory 'ReelNestSetup.cmd') -Encoding ASCII
@'
ReelNest Windows installer

Double-click ReelNestSetup.cmd to start the setup wizard.
The installer validates the runtime files, selects an install directory,
creates shortcuts, and restores the previous version if an upgrade fails.
ReelNest keeps userdata, cache, temp, and log below the install directory.
'@ | Set-Content -LiteralPath (Join-Path $PayloadDirectory 'INSTALL.txt') -Encoding ASCII

Compress-Archive -Path (Join-Path $PayloadDirectory '*') -DestinationPath $Destination -CompressionLevel Optimal
$hash = Get-FileHash -LiteralPath $Destination -Algorithm SHA256
Set-Content -LiteralPath "$Destination.sha256" -Value "$($hash.Hash.ToLowerInvariant())  $([IO.Path]::GetFileName($Destination))" -NoNewline -Encoding ascii
Get-Item -LiteralPath $Destination | Select-Object Name, Length
Write-Output "$($hash.Hash.ToLowerInvariant())  $([IO.Path]::GetFileName($Destination))"
