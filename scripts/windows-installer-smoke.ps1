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
$freshLog = Join-Path $root 'fresh-install.log'
$upgradeLog = Join-Path $root 'upgrade.log'
$invalidLog = Join-Path $root 'invalid-package.log'
try {
    New-Item -ItemType Directory -Path $root -Force | Out-Null
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Installer -NoGui -SkipLaunch -NoDesktopShortcut -NoStartMenuShortcut -PackagePath $PackagePath -PayloadRoot $PayloadRoot -InstallDirectory $target *> $freshLog
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath (Join-Path $target 'reelnest.exe')) -or
        -not (Test-Path -LiteralPath (Join-Path $target 'data\app.so'))) {
        $details = if (Test-Path -LiteralPath $freshLog) { (Get-Content -LiteralPath $freshLog -Raw).Trim() } else { '' }
        throw "Fresh installer smoke failed. $details"
    }
    New-Item -ItemType Directory -Path (Split-Path -Parent $sentinel) -Force | Out-Null
    Set-Content -LiteralPath $sentinel -Value 'keep-me' -Encoding ascii
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Installer -NoGui -SkipLaunch -NoDesktopShortcut -NoStartMenuShortcut -PackagePath $PackagePath -PayloadRoot $PayloadRoot -InstallDirectory $target *> $upgradeLog
    if ($LASTEXITCODE -ne 0 -or (Get-Content -LiteralPath $sentinel -Raw).Trim() -ne 'keep-me') {
        $details = if (Test-Path -LiteralPath $upgradeLog) { (Get-Content -LiteralPath $upgradeLog -Raw).Trim() } else { '' }
        throw "Upgrade did not preserve userdata. $details"
    }
    $invalid = Join-Path $root 'invalid.zip'
    Set-Content -LiteralPath $invalid -Value 'not-a-zip' -Encoding ascii
    $previousErrorAction = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Installer -NoGui -SkipLaunch -NoDesktopShortcut -NoStartMenuShortcut -PackagePath $invalid -InstallDirectory $target *> $invalidLog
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
        logs = @{
            freshInstall = (Get-Content -LiteralPath $freshLog -Raw).Trim()
            upgrade = (Get-Content -LiteralPath $upgradeLog -Raw).Trim()
            invalidPackage = (Get-Content -LiteralPath $invalidLog -Raw).Trim()
        }
    } | ConvertTo-Json | Set-Content -LiteralPath $ReportPath -Encoding UTF8
}
finally {
    Remove-Item -LiteralPath $registry -Recurse -Force -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue }
}
