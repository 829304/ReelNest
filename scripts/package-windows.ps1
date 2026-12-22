param(
    [string]$ReleaseDirectory = (Join-Path $PSScriptRoot '..\apps\client\build\windows\x64\runner\Release'),
    [string]$Destination = (Join-Path $PSScriptRoot '..\apps\client\build\reelnest-windows-x64.zip')
)
$ErrorActionPreference = 'Stop'
$ReleaseDirectory = (Resolve-Path -LiteralPath $ReleaseDirectory).Path
if (-not (Test-Path -LiteralPath (Join-Path $ReleaseDirectory 'reelnest.exe')) -or
    -not (Test-Path -LiteralPath (Join-Path $ReleaseDirectory 'data\app.so'))) {
    throw 'Build the production Windows Release before packaging.'
}
$executable = [IO.File]::ReadAllBytes((Join-Path $ReleaseDirectory 'reelnest.exe'))
if ($executable.Length -lt 64 -or $executable[0] -ne 0x4D -or $executable[1] -ne 0x5A) {
    throw 'The Windows executable is not a valid PE file.'
}
$peOffset = [BitConverter]::ToInt32($executable, 0x3C)
if ($peOffset -lt 0 -or $peOffset + 6 -gt $executable.Length -or
    $executable[$peOffset] -ne 0x50 -or $executable[$peOffset + 1] -ne 0x45) {
    throw 'The Windows executable has an invalid PE header.'
}
$machine = [BitConverter]::ToUInt16($executable, $peOffset + 4)
if ($machine -ne 0x8664) { throw "Expected x64 Windows executable, got machine 0x$('{0:X4}' -f $machine)." }
$forbidden = @(Get-ChildItem -LiteralPath $ReleaseDirectory -Recurse | Where-Object {
    [void]($relative = $_.FullName.Substring($ReleaseDirectory.Length + 1).Replace('\', '/').ToLowerInvariant())
    [void]($parts = $relative.Split('/'))
    [void]($name = $_.Name.ToLowerInvariant())
    ($parts | Where-Object { $_ -in @('userdata', 'credentials', 'cache', 'temp', 'log', '.dart_tool', 'pods', 'ephemeral', 'deriveddata', 'xcuserdata') }).Count -gt 0 -or
    $_.Extension.ToLowerInvariant() -in @('.pdb', '.sqlite', '.sqlite3', '.wal', '.shm', '.journal') -or
    $name.EndsWith('.sqlite-wal') -or $name.EndsWith('.sqlite-shm') -or $name.EndsWith('.sqlite-journal')
})
if ($forbidden.Count -gt 0) {
    throw ('Release contains forbidden user data or debug files: ' + (($forbidden | ForEach-Object { $_.FullName }) -join ', '))
}
# Runtime allowlist: never publish portable configuration, credentials, cache,
# logs, temporary files, debug symbols or import staging folders.
$payload = @(Get-ChildItem -LiteralPath $ReleaseDirectory | Where-Object {
    ($_.PSIsContainer -and $_.Name -eq 'data') -or
    (-not $_.PSIsContainer -and ($_.Name -eq 'reelnest.exe' -or $_.Extension -eq '.dll'))
} | Select-Object -ExpandProperty FullName)
$destinationParent = Split-Path -Parent ([IO.Path]::GetFullPath($Destination))
New-Item -ItemType Directory -Path $destinationParent -Force | Out-Null
if (Test-Path -LiteralPath $Destination) { throw 'Archive already exists; use a new destination.' }
# 7-Zip's Deflate-9 produces a smaller ZIP while retaining Explorer-compatible
# compression. Keep Compress-Archive as a local fallback when 7-Zip is absent.
$sevenZip = Get-Command 7z.exe -ErrorAction SilentlyContinue
if ($null -ne $sevenZip) {
    Push-Location $ReleaseDirectory
    try {
        & $sevenZip.Source a -tzip -mx=9 -mm=Deflate -mfb=258 -mpass=15 -bd $Destination `
            'reelnest.exe' '*.dll' 'data' | Out-Host
        if ($LASTEXITCODE -ne 0) {
            throw "7-Zip failed to create the Windows archive (exit code $LASTEXITCODE)."
        }
    }
    finally {
        Pop-Location
    }
} else {
    Compress-Archive -LiteralPath $payload -DestinationPath $Destination -CompressionLevel Optimal
}
$verifyRoot = Join-Path ([IO.Path]::GetTempPath()) ('reelnest-package-' + [guid]::NewGuid().ToString('N'))
try {
    New-Item -ItemType Directory -Path $verifyRoot -Force | Out-Null
    Expand-Archive -LiteralPath $Destination -DestinationPath $verifyRoot -Force
    $topLevel = @(Get-ChildItem -LiteralPath $verifyRoot)
    $unexpectedTopLevel = @($topLevel | Where-Object {
        ($_.PSIsContainer -and $_.Name -ne 'data') -or
        (-not $_.PSIsContainer -and $_.Name -ne 'reelnest.exe' -and $_.Extension.ToLowerInvariant() -ne '.dll')
    })
    if ($unexpectedTopLevel.Count -gt 0 -or
        -not (Test-Path -LiteralPath (Join-Path $verifyRoot 'data')) -or
        -not (Test-Path -LiteralPath (Join-Path $verifyRoot 'reelnest.exe'))) {
        $actualEntries = $topLevel | Select-Object -ExpandProperty Name
        throw ('Archive contains unexpected or missing top-level entries: ' + ($actualEntries -join ', '))
    }
    $expandedForbidden = @(Get-ChildItem -LiteralPath $verifyRoot -Recurse | Where-Object {
        [void]($name = $_.Name.ToLowerInvariant())
        $_.Extension.ToLowerInvariant() -in @('.pdb', '.sqlite', '.sqlite3', '.wal', '.shm', '.journal') -or
        $name.EndsWith('.sqlite-wal') -or $name.EndsWith('.sqlite-shm') -or $name.EndsWith('.sqlite-journal') -or
        @($_.FullName.Substring($verifyRoot.Length + 1).Replace('\', '/').ToLowerInvariant().Split('/') |
            Where-Object { $_ -in @('userdata', 'credentials', 'cache', 'temp', 'log', '.dart_tool', 'pods', 'ephemeral', 'deriveddata', 'xcuserdata') }).Count -gt 0
    })
    if ($expandedForbidden.Count -gt 0) {
        throw ('Archive contains forbidden user data or debug files: ' + (($expandedForbidden | ForEach-Object { $_.FullName }) -join ', '))
    }
}
finally {
    if (Test-Path -LiteralPath $verifyRoot) { Remove-Item -LiteralPath $verifyRoot -Recurse -Force }
}
$hash = Get-FileHash -LiteralPath $Destination -Algorithm SHA256
$checksum = "$($hash.Hash.ToLowerInvariant())  $([IO.Path]::GetFileName($Destination))"
$checksumPath = "$Destination.sha256"
Set-Content -LiteralPath $checksumPath -Value $checksum -NoNewline -Encoding ascii
Get-Item -LiteralPath $Destination | Select-Object Name,Length
Get-Item -LiteralPath $checksumPath | Select-Object Name,Length
Write-Output $checksum
