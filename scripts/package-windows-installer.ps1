param(
    [string]$ReleaseZip = (Join-Path $PSScriptRoot '..\apps\client\build\reelnest-windows-x64.zip'),
    [string]$Destination = (Join-Path $PSScriptRoot '..\apps\client\build\reelnest-windows-installer-x64.zip')
)

$ErrorActionPreference = 'Stop'
$ReleaseZip = (Resolve-Path -LiteralPath $ReleaseZip).Path
$destinationParent = Split-Path -Parent ([IO.Path]::GetFullPath($Destination))
New-Item -ItemType Directory -Path $destinationParent -Force | Out-Null
if (Test-Path -LiteralPath $Destination) { throw "Installer bundle already exists: $Destination" }

$stage = Join-Path ([IO.Path]::GetTempPath()) ('reelnest-installer-' + [guid]::NewGuid().ToString('N'))
try {
    New-Item -ItemType Directory -Path $stage -Force | Out-Null
    Copy-Item -LiteralPath $ReleaseZip -Destination (Join-Path $stage 'reelnest-windows-x64.zip')
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'windows-installer.ps1') -Destination (Join-Path $stage 'ReelNestSetup.ps1')
@'
@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0ReelNestSetup.ps1" -PackagePath "%~dp0reelnest-windows-x64.zip"
if errorlevel 1 pause
'@ | Set-Content -LiteralPath (Join-Path $stage 'ReelNestSetup.cmd') -Encoding ASCII
@'
ReelNest Windows 安装包

双击 ReelNestSetup.cmd 启动安装向导。
安装器会校验应用 ZIP，选择安装目录，创建快捷方式，并在升级失败时恢复旧版本。
ReelNest 的程序、userdata、cache、temp 和 log 均位于安装目录内。
卸载默认保留用户数据，需要清理时运行安装目录中的 Uninstall-ReelNest.ps1 -RemoveUserData。
'@ | Set-Content -LiteralPath (Join-Path $stage '安装说明.txt') -Encoding UTF8
    Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $Destination -CompressionLevel Optimal
    $hash = Get-FileHash -LiteralPath $Destination -Algorithm SHA256
    Set-Content -LiteralPath "$Destination.sha256" -Value "$($hash.Hash.ToLowerInvariant())  $([IO.Path]::GetFileName($Destination))" -NoNewline -Encoding ascii
    Get-Item -LiteralPath $Destination | Select-Object Name, Length
    Write-Output "$($hash.Hash.ToLowerInvariant())  $([IO.Path]::GetFileName($Destination))"
}
finally {
    if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
}
