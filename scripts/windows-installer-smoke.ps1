param(
    [Parameter(Mandatory = $true)]
    [string]$PackagePath,
    [string]$PayloadRoot,
    [string]$Installer = (Join-Path $PSScriptRoot 'windows-installer.ps1'),
    [string]$ReportPath = (Join-Path $PSScriptRoot '..\apps\client\build\smoke\installer.json')
)

$ErrorActionPreference = 'Stop'
$root = Join-Path ([IO.Path]::GetTempPath()) ('reelnest-installer-smoke-' + [guid]::NewGuid().ToString('N'))
$target = Join-Path $root 'ReelNest'
$sentinel = Join-Path $target 'userdata\installer-smoke.txt'
$registry = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\ReelNest'
try {
    New-Item -ItemType Directory -Path $root -Force | Out-Null
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Installer -NoGui -SkipLaunch -NoDesktopShortcut -NoStartMenuShortcut -PackagePath $PackagePath -PayloadRoot $PayloadRoot -InstallDirectory $target
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath (Join-Path $target 'reelnest.exe')) -or
        -not (Test-Path -LiteralPath (Join-Path $target 'data\app.so'))) {
        throw 'Fresh installer smoke failed.'
    }
    New-Item -ItemType Directory -Path (Split-Path -Parent $sentinel) -Force | Out-Null
    Set-Content -LiteralPath $sentinel -Value 'keep-me' -Encoding ascii
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Installer -NoGui -SkipLaunch -NoDesktopShortcut -NoStartMenuShortcut -PackagePath $PackagePath -PayloadRoot $PayloadRoot -InstallDirectory $target
    if ($LASTEXITCODE -ne 0 -or (Get-Content -LiteralPath $sentinel -Raw).Trim() -ne 'keep-me') {
        throw 'Upgrade did not preserve userdata.'
    }
    $invalid = Join-Path $root 'invalid.zip'
    Set-Content -LiteralPath $invalid -Value 'not-a-zip' -Encoding ascii
    $previousErrorAction = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Installer -NoGui -SkipLaunch -NoDesktopShortcut -NoStartMenuShortcut -PackagePath $invalid -InstallDirectory $target 2>$null
    $invalidExitCode = $LASTEXITCODE
    $ErrorActionPreference = $previousErrorAction
    $failed = $invalidExitCode -ne 0
    if (-not $failed -or -not (Test-Path -LiteralPath $sentinel)) {
        throw 'Invalid package was not rejected safely.'
    }
    $parent = Split-Path -Parent $ReportPath
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
    @{
        package = (Resolve-Path -LiteralPath $PackagePath).Path
        freshInstall = $true
        upgradePreservedUserdata = $true
        invalidPackageRejected = $true
    } | ConvertTo-Json | Set-Content -LiteralPath $ReportPath -Encoding UTF8
}
finally {
    Remove-Item -LiteralPath $registry -Recurse -Force -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue }
}
