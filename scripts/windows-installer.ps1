<#
ReelNest Windows installer.

The installer keeps the application portable after installation. The executable
and all runtime data remain below the selected directory. It never imports an
old configuration and never deletes userdata during an uninstall or upgrade.

The GUI is intentionally implemented with the Windows inbox WinForms and
shell APIs so the installer itself does not add a second runtime dependency.
#>
[CmdletBinding()]
param(
    [string]$PackagePath = (Join-Path $PSScriptRoot '..\build\reelnest-windows-x64.zip'),
    [string]$PayloadRoot,
    [string]$InstallDirectory = (Join-Path ([Environment]::GetFolderPath('UserProfile')) 'ReelNest'),
    [switch]$NoGui,
    [switch]$SkipLaunch,
    [switch]$NoDesktopShortcut,
    [switch]$NoStartMenuShortcut
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$script:ProductName = 'ReelNest'
$script:ExecutableName = 'reelnest.exe'
$script:Accent = [Drawing.Color]::FromArgb(119, 104, 255)
$script:Panel = [Drawing.Color]::FromArgb(20, 23, 35)
$script:Surface = [Drawing.Color]::FromArgb(31, 36, 54)
$script:Text = [Drawing.Color]::FromArgb(244, 246, 252)
$script:Muted = [Drawing.Color]::FromArgb(166, 174, 198)

function Resolve-FullPath([string]$Path) {
    return [IO.Path]::GetFullPath($Path)
}

function Test-InstallPath([string]$Path) {
    $full = Resolve-FullPath $Path
    if ($full -eq [IO.Path]::GetPathRoot($full)) {
        throw '请选择一个应用目录，不能把磁盘根目录作为安装目录。'
    }
    if ($full.IndexOfAny([IO.Path]::GetInvalidPathChars()) -ge 0) {
        throw '安装目录包含无效字符。'
    }
    return $full.TrimEnd('\')
}

function Assert-Package([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "找不到 Windows 安装包：$Path"
    }
    $sidecar = "$Path.sha256"
    if (Test-Path -LiteralPath $sidecar -PathType Leaf) {
        $expected = ((Get-Content -LiteralPath $sidecar -Raw).Trim() -split '\s+')[0].ToLowerInvariant()
        $actual = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($expected -ne $actual) {
            throw '安装包校验失败，请重新下载后再试。'
        }
    }
}

function Assert-RuntimePayload([string]$Root) {
    $topLevel = @(Get-ChildItem -LiteralPath $Root -Force)
    foreach ($entry in $topLevel) {
        $allowed = ($entry.PSIsContainer -and $entry.Name -eq 'data') -or
            (-not $entry.PSIsContainer -and ($entry.Name -eq $script:ExecutableName -or $entry.Extension.ToLowerInvariant() -eq '.dll'))
        if (-not $allowed) { throw "安装包包含未允许的顶层文件：$($entry.Name)" }
    }
    if (-not (Test-Path -LiteralPath (Join-Path $Root $script:ExecutableName) -PathType Leaf)) {
        throw '安装包缺少 reelnest.exe。'
    }
    if (-not (Test-Path -LiteralPath (Join-Path $Root 'data\app.so') -PathType Leaf)) {
        throw '安装包缺少 data/app.so。'
    }
    foreach ($entry in @(Get-ChildItem -LiteralPath $Root -Recurse -Force)) {
        $relative = $entry.FullName.Substring($Root.Length + 1).Replace('\', '/')
        if ($relative.StartsWith('/') -or $relative.Contains('../') -or $relative.Contains('/..') -or $relative.Contains(':')) {
            throw "安装包包含不安全路径：$relative"
        }
    }
}

function Assert-PayloadRoot([string]$Root) {
    if (-not (Test-Path -LiteralPath (Join-Path $Root $script:ExecutableName) -PathType Leaf) -or
        -not (Test-Path -LiteralPath (Join-Path $Root 'data\app.so') -PathType Leaf)) {
        throw '安装器包缺少必要的运行时文件。'
    }
    foreach ($entry in @(Get-ChildItem -LiteralPath $Root -Recurse -Force)) {
        $relative = $entry.FullName.Substring($Root.Length + 1).Replace('\', '/')
        $top = $relative.Split('/')[0].ToLowerInvariant()
        $allowed = $top -eq 'data' -or $top -eq 'reelnest.exe' -or $top.EndsWith('.dll') -or
            $top -in @('reelnestsetup.ps1', 'reelnestsetup.cmd', 'install.txt')
        if (-not $allowed -or $relative.StartsWith('/') -or $relative.Contains('../') -or $relative.Contains('/..') -or $relative.Contains(':')) {
            throw "安装器包包含不安全或未允许的文件：$relative"
        }
    }
}

function New-Shortcut([string]$Path, [string]$Target, [string]$WorkingDirectory) {
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($Path)
    $shortcut.TargetPath = $Target
    $shortcut.WorkingDirectory = $WorkingDirectory
    $shortcut.IconLocation = "$Target,0"
    $shortcut.Description = 'ReelNest media library'
    $shortcut.Save()
}

function Register-Uninstaller([string]$Root) {
    $uninstaller = Join-Path $Root 'Uninstall-ReelNest.ps1'
    $uninstallerCmd = Join-Path $Root 'Uninstall-ReelNest.cmd'
@'
param([switch]$RemoveUserData)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$process = Get-Process -Name 'reelnest' -ErrorAction SilentlyContinue
if ($process) { throw '请先退出 ReelNest，再运行卸载程序。' }
$preserve = @('userdata', 'cache', 'temp', 'log')
if ($RemoveUserData) {
    Remove-Item -LiteralPath $root -Recurse -Force
} else {
    Get-ChildItem -LiteralPath $root -Force | Where-Object { $_.Name -notin $preserve } | Remove-Item -Recurse -Force
    Write-Host 'ReelNest 已卸载，用户数据、缓存和日志已保留。'
}
Remove-Item -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\ReelNest' -Recurse -Force -ErrorAction SilentlyContinue
'@ | Set-Content -LiteralPath $uninstaller -Encoding UTF8
    "@echo off`r`npowershell.exe -NoProfile -ExecutionPolicy Bypass -File `"%~dp0Uninstall-ReelNest.ps1`" %*" |
        Set-Content -LiteralPath $uninstallerCmd -Encoding ASCII
    $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\ReelNest'
    New-Item -Path $key -Force | Out-Null
    New-ItemProperty -Path $key -Name DisplayName -Value 'ReelNest' -PropertyType String -Force | Out-Null
    New-ItemProperty -Path $key -Name InstallLocation -Value $Root -PropertyType String -Force | Out-Null
    New-ItemProperty -Path $key -Name UninstallString -Value "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$uninstaller`"" -PropertyType String -Force | Out-Null
    New-ItemProperty -Path $key -Name NoModify -Value 1 -PropertyType DWord -Force | Out-Null
    New-ItemProperty -Path $key -Name NoRepair -Value 1 -PropertyType DWord -Force | Out-Null
}

function Copy-PreservedData([string]$Backup, [string]$Destination) {
    foreach ($name in @('userdata', 'cache', 'temp', 'log')) {
        $source = Join-Path $Backup $name
        $target = Join-Path $Destination $name
        if (Test-Path -LiteralPath $source -PathType Container) {
            Copy-Item -LiteralPath $source -Destination $target -Recurse -Force
        }
    }
}

function Install-Payload([string]$Package, [string]$Destination, [scriptblock]$Progress, [string]$SourceRoot) {
    if ($SourceRoot) { $SourceRoot = (Resolve-Path -LiteralPath $SourceRoot).Path } else { Assert-Package $Package }
    $Destination = Test-InstallPath $Destination
    $parent = Split-Path -Parent $Destination
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
    $stage = Join-Path $parent ('.reelnest-stage-' + [guid]::NewGuid().ToString('N'))
    $backup = Join-Path $parent ('.reelnest-backup-' + [guid]::NewGuid().ToString('N'))
    $archiveCopy = $null
    $moved = $false
    try {
        New-Item -ItemType Directory -Path $stage -Force | Out-Null
        & $Progress '正在解压安装文件' 35
        if ($SourceRoot) {
            Assert-PayloadRoot $SourceRoot
            foreach ($item in @(Get-ChildItem -LiteralPath $SourceRoot | Where-Object {
                ($_.PSIsContainer -and $_.Name -eq 'data') -or
                (-not $_.PSIsContainer -and ($_.Name -eq $script:ExecutableName -or $_.Extension.ToLowerInvariant() -eq '.dll'))
            })) {
                Copy-Item -LiteralPath $item.FullName -Destination (Join-Path $stage $item.Name) -Recurse -Force
            }
        } else {
            $archiveCopy = Join-Path $parent ('.reelnest-archive-' + [guid]::NewGuid().ToString('N') + '.zip')
            Copy-Item -LiteralPath $Package -Destination $archiveCopy -Force
            Expand-Archive -LiteralPath $archiveCopy -DestinationPath $stage -Force
        }
        Assert-RuntimePayload $stage
        & $Progress '正在准备安装目录' 55
        if (Test-Path -LiteralPath $Destination) {
            Rename-Item -LiteralPath $Destination -NewName (Split-Path -Leaf $backup) -ErrorAction Stop
        }
        Rename-Item -LiteralPath $stage -NewName (Split-Path -Leaf $Destination) -ErrorAction Stop
        $stage = $null
        $moved = $true
        if (Test-Path -LiteralPath $backup) {
            & $Progress '正在保留用户数据' 67
            Copy-PreservedData $backup $Destination
        }
        & $Progress '正在创建快捷方式' 78
        Register-Uninstaller $Destination
        if (-not $NoDesktopShortcut) {
            $desktop = [Environment]::GetFolderPath('Desktop')
            New-Shortcut (Join-Path $desktop 'ReelNest.lnk') (Join-Path $Destination $script:ExecutableName) $Destination
        }
        if (-not $NoStartMenuShortcut) {
            $start = Join-Path ([Environment]::GetFolderPath('StartMenu')) 'Programs\ReelNest'
            New-Item -ItemType Directory -Path $start -Force | Out-Null
            New-Shortcut (Join-Path $start 'ReelNest.lnk') (Join-Path $Destination $script:ExecutableName) $Destination
            New-Shortcut (Join-Path $start '卸载 ReelNest.lnk') (Join-Path $Destination 'Uninstall-ReelNest.cmd') $Destination
        }
        & $Progress '安装完成' 100
        if (Test-Path -LiteralPath $backup) {
            Remove-Item -LiteralPath $backup -Recurse -Force
        }
    }
    catch {
        if ($stage -and (Test-Path -LiteralPath $stage)) { Remove-Item -LiteralPath $stage -Recurse -Force }
        if (Test-Path -LiteralPath $backup) {
            if (Test-Path -LiteralPath $Destination) { Remove-Item -LiteralPath $Destination -Recurse -Force }
            Rename-Item -LiteralPath $backup -NewName (Split-Path -Leaf $Destination)
        }
        elseif ($moved -and (Test-Path -LiteralPath $Destination)) {
            Remove-Item -LiteralPath $Destination -Recurse -Force
        }
        throw
    }
    finally {
        if ($archiveCopy -and (Test-Path -LiteralPath $archiveCopy)) { Remove-Item -LiteralPath $archiveCopy -Force -ErrorAction SilentlyContinue }
    }
}

function Show-Installer {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    [Windows.Forms.Application]::EnableVisualStyles()
    $form = New-Object Windows.Forms.Form
    $form.Text = 'ReelNest 安装向导'
    $form.ClientSize = New-Object Drawing.Size(780, 500)
    $form.MinimumSize = New-Object Drawing.Size(780, 500)
    $form.StartPosition = 'CenterScreen'
    $form.BackColor = $script:Panel
    $form.ForeColor = $script:Text
    $form.FormBorderStyle = 'FixedSingle'
    $form.MaximizeBox = $false

    $hero = New-Object Windows.Forms.Panel
    $hero.Dock = 'Left'; $hero.Width = 250; $hero.BackColor = [Drawing.Color]::FromArgb(29, 28, 56)
    $form.Controls.Add($hero)
    $brand = New-Object Windows.Forms.Label
    $brand.Text = 'ReelNest'; $brand.Font = New-Object Drawing.Font('Segoe UI Semibold', 28); $brand.ForeColor = $script:Text
    $brand.Location = New-Object Drawing.Point(30, 48); $brand.AutoSize = $true; $hero.Controls.Add($brand)
    $tagline = New-Object Windows.Forms.Label
    $tagline.Text = "你的媒体库`n现在就绪"; $tagline.Font = New-Object Drawing.Font('Segoe UI', 15); $tagline.ForeColor = [Drawing.Color]::FromArgb(212, 216, 236)
    $tagline.Location = New-Object Drawing.Point(34, 105); $tagline.AutoSize = $true; $hero.Controls.Add($tagline)
    $heroHint = New-Object Windows.Forms.Label
    $heroHint.Text = '视频 · 音乐 · 本地与远程来源'; $heroHint.Font = New-Object Drawing.Font('Segoe UI', 9); $heroHint.ForeColor = [Drawing.Color]::FromArgb(157, 159, 206)
    $heroHint.Location = New-Object Drawing.Point(34, 410); $heroHint.AutoSize = $true; $hero.Controls.Add($heroHint)

    $content = New-Object Windows.Forms.Panel
    $content.Dock = 'Fill'; $content.Padding = New-Object Windows.Forms.Padding(38, 34, 38, 28); $content.BackColor = $script:Panel; $form.Controls.Add($content)
    $title = New-Object Windows.Forms.Label
    $title.Text = '安装 ReelNest'; $title.Font = New-Object Drawing.Font('Segoe UI Semibold', 21); $title.AutoSize = $true; $title.Location = New-Object Drawing.Point(38, 34); $content.Controls.Add($title)
    $step = New-Object Windows.Forms.Label
    $step.Text = '第 1 步  ·  选择安装位置'; $step.Font = New-Object Drawing.Font('Segoe UI', 10); $step.ForeColor = $script:Muted; $step.AutoSize = $true; $step.Location = New-Object Drawing.Point(40, 78); $content.Controls.Add($step)
    $hint = New-Object Windows.Forms.Label
    $hint.Text = 'ReelNest 会把程序和运行时数据放在同一个目录，方便迁移和备份。'; $hint.Font = New-Object Drawing.Font('Segoe UI', 10); $hint.ForeColor = $script:Muted; $hint.AutoSize = $true; $hint.Location = New-Object Drawing.Point(40, 124); $content.Controls.Add($hint)
    $pathBox = New-Object Windows.Forms.TextBox
    $pathBox.Text = $InstallDirectory; $pathBox.Font = New-Object Drawing.Font('Segoe UI', 11); $pathBox.BackColor = $script:Surface; $pathBox.ForeColor = $script:Text; $pathBox.BorderStyle = 'FixedSingle'; $pathBox.Location = New-Object Drawing.Point(40, 175); $pathBox.Size = New-Object Drawing.Size(425, 34); $content.Controls.Add($pathBox)
    $browse = New-Object Windows.Forms.Button
    $browse.Text = '浏览…'; $browse.Font = New-Object Drawing.Font('Segoe UI', 10); $browse.FlatStyle = 'Flat'; $browse.FlatAppearance.BorderColor = $script:Accent; $browse.ForeColor = $script:Text; $browse.BackColor = $script:Surface; $browse.Location = New-Object Drawing.Point(480, 173); $browse.Size = New-Object Drawing.Size(92, 38); $content.Controls.Add($browse)
    $browse.Add_Click({ $dialog = New-Object Windows.Forms.FolderBrowserDialog; $dialog.SelectedPath = $pathBox.Text; $dialog.Description = '选择 ReelNest 安装目录'; if ($dialog.ShowDialog() -eq 'OK') { $pathBox.Text = $dialog.SelectedPath } })
    $options = New-Object Windows.Forms.Label
    $options.Text = '安装选项'; $options.Font = New-Object Drawing.Font('Segoe UI Semibold', 11); $options.AutoSize = $true; $options.Location = New-Object Drawing.Point(40, 240); $content.Controls.Add($options)
    $desktop = New-Object Windows.Forms.CheckBox
    $desktop.Text = '创建桌面快捷方式'; $desktop.Checked = $true; $desktop.AutoSize = $true; $desktop.Font = New-Object Drawing.Font('Segoe UI', 10); $desktop.ForeColor = $script:Text; $desktop.Location = New-Object Drawing.Point(40, 278); $content.Controls.Add($desktop)
    $start = New-Object Windows.Forms.CheckBox
    $start.Text = '创建开始菜单入口'; $start.Checked = $true; $start.AutoSize = $true; $start.Font = New-Object Drawing.Font('Segoe UI', 10); $start.ForeColor = $script:Text; $start.Location = New-Object Drawing.Point(40, 313); $content.Controls.Add($start)
    $status = New-Object Windows.Forms.Label
    $status.Text = '准备就绪'; $status.Font = New-Object Drawing.Font('Segoe UI', 9); $status.ForeColor = $script:Muted; $status.AutoSize = $true; $status.Location = New-Object Drawing.Point(40, 370); $content.Controls.Add($status)
    $progress = New-Object Windows.Forms.ProgressBar
    $progress.Minimum = 0; $progress.Maximum = 100; $progress.Value = 0; $progress.Style = 'Continuous'; $progress.Location = New-Object Drawing.Point(40, 398); $progress.Size = New-Object Drawing.Size(532, 8); $content.Controls.Add($progress)
    $install = New-Object Windows.Forms.Button
    $install.Text = '开始安装'; $install.Font = New-Object Drawing.Font('Segoe UI Semibold', 10); $install.FlatStyle = 'Flat'; $install.FlatAppearance.BorderSize = 0; $install.BackColor = $script:Accent; $install.ForeColor = [Drawing.Color]::White; $install.Location = New-Object Drawing.Point(386, 430); $install.Size = New-Object Drawing.Size(186, 42); $content.Controls.Add($install)
    $cancel = New-Object Windows.Forms.Button
    $cancel.Text = '取消'; $cancel.Font = New-Object Drawing.Font('Segoe UI', 10); $cancel.FlatStyle = 'Flat'; $cancel.FlatAppearance.BorderSize = 0; $cancel.BackColor = $script:Panel; $cancel.ForeColor = $script:Muted; $cancel.Location = New-Object Drawing.Point(294, 430); $cancel.Size = New-Object Drawing.Size(78, 42); $content.Controls.Add($cancel)
    $cancel.Add_Click({ $form.Close() })
    $install.Add_Click({
        try {
            $install.Enabled = $false; $browse.Enabled = $false; $cancel.Enabled = $false
            $target = Test-InstallPath $pathBox.Text
            $progressCallback = { param($message, $value) $status.Text = $message; $progress.Value = [Math]::Min(100, [Math]::Max(0, $value)); [Windows.Forms.Application]::DoEvents() }
            Install-Payload $PackagePath $target $progressCallback $PayloadRoot
            $status.Text = '安装完成'
            $progress.Value = 100
            $result = [Windows.Forms.MessageBox]::Show($form, 'ReelNest 已安装完成。现在启动应用吗？', '安装完成', 'YesNo', 'Information')
            $form.Tag = ($result -eq [Windows.Forms.DialogResult]::Yes)
            $form.Close()
        } catch { [Windows.Forms.MessageBox]::Show($form, $_.Exception.Message, '安装失败', 'OK', 'Error') | Out-Null; $install.Enabled = $true; $browse.Enabled = $true; $cancel.Enabled = $true; $status.Text = '安装未完成' }
    })
    $form.Add_Shown({ $pathBox.Focus(); $pathBox.SelectAll() })
    [void]$form.ShowDialog()
    return [bool]$form.Tag
}

try {
    if ($NoGui) {
        $callback = { param($message, $value) Write-Progress -Activity '安装 ReelNest' -Status $message -PercentComplete $value }
        Install-Payload $PackagePath $InstallDirectory $callback $PayloadRoot
        if (-not $SkipLaunch) { Start-Process -FilePath (Join-Path (Test-InstallPath $InstallDirectory) $script:ExecutableName) -WorkingDirectory (Test-InstallPath $InstallDirectory) }
    }
    elseif (Show-Installer) {
        if (-not $SkipLaunch) { Start-Process -FilePath (Join-Path (Test-InstallPath $InstallDirectory) $script:ExecutableName) -WorkingDirectory (Test-InstallPath $InstallDirectory) }
    }
}
catch {
    if ($NoGui) { Write-Error $_; exit 1 }
    [Windows.Forms.MessageBox]::Show($_.Exception.Message, 'ReelNest 安装失败', 'OK', 'Error') | Out-Null
    exit 1
}
