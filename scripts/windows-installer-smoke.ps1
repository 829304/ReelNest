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

function Read-SmokeLog([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return '' }
    $value = Get-Content -LiteralPath $Path -Raw
    if ($null -eq $value) { return '' }
    return $value.Trim()
}

try {
    New-Item -ItemType Directory -Path $root -Force | Out-Null
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Installer -NoGui -SkipLaunch -NoDesktopShortcut -NoStartMenuShortcut -PackagePath $PackagePath -PayloadRoot $PayloadRoot -InstallDirectory $target *> $freshLog
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath (Join-Path $target 'reelnest.exe')) -or
        -not (Test-Path -LiteralPath (Join-Path $target 'data\app.so'))) {
        $details = Read-SmokeLog $freshLog
        throw "Fresh installer smoke failed. $details"
    }
    Write-Host 'Fresh installer smoke passed.'
    New-Item -ItemType Directory -Path (Split-Path -Parent $sentinel) -Force | Out-Null
    Set-Content -LiteralPath $sentinel -Value 'keep-me' -Encoding ascii
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Installer -NoGui -SkipLaunch -NoDesktopShortcut -NoStartMenuShortcut -PackagePath $PackagePath -PayloadRoot $PayloadRoot -InstallDirectory $target *> $upgradeLog
    if ($LASTEXITCODE -ne 0 -or (Get-Content -LiteralPath $sentinel -Raw).Trim() -ne 'keep-me') {
        $details = Read-SmokeLog $upgradeLog
        throw "Upgrade did not preserve userdata. $details"
    }
    Write-Host 'Upgrade userdata preservation passed.'
    $invalid = Join-Path $root 'invalid.zip'
    Set-Content -LiteralPath $invalid -Value 'not-a-zip' -Encoding ascii
    $previousErrorAction = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Installer -NoGui -SkipLaunch -NoDesktopShortcut -NoStartMenuShortcut -PackagePath $invalid -InstallDirectory $target *> $invalidLog
    $invalidExitCode = $LASTEXITCODE
    $ErrorActionPreference = $previousErrorAction
    $invalidDetails = Read-SmokeLog $invalidLog
    $failed = $invalidExitCode -ne 0 -or $invalidDetails.Length -gt 0
    if (-not $failed -or -not (Test-Path -LiteralPath $sentinel)) {
        throw 'Invalid package was not rejected safely.'
    }
    Write-Host 'Invalid package rejection passed.'
    $parent = Split-Path -Parent $ReportPath
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
    @{
        package = (Resolve-Path -LiteralPath $PackagePath).Path
        freshInstall = $true
        upgradePreservedUserdata = $true
        invalidPackageRejected = $true
        logs = @{
            freshInstall = Read-SmokeLog $freshLog
            upgrade = Read-SmokeLog $upgradeLog
            invalidPackage = Read-SmokeLog $invalidLog
        }
    } | ConvertTo-Json | Set-Content -LiteralPath $ReportPath -Encoding UTF8
    Write-Host "Installer smoke report written to $ReportPath"
}
catch {
    Write-Error ("Windows installer smoke failed: " + $_.Exception.ToString())
    throw
}
finally {
    Remove-Item -LiteralPath $registry -Recurse -Force -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue }
}

exit 0
