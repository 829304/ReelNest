# ReelNest 安装器设计与实现

Windows 安装器已通过 CI 冒烟。macOS 双架构 DMG 已通过本机挂载验证。

更新：2026-12-22

## 设计目标

- 安装过程有清晰的欢迎、目录选择、安装进度和完成反馈。
- 安装器保持 Windows 绿色便携存储约定，程序和运行时数据位于同一安装根目录。
- 升级失败时恢复旧版本，用户数据不参与覆盖和清理。
- 安装包校验失败、路径越界和运行中升级都在安装前阻止。
- 安装器使用 Windows 自带 PowerShell、WinForms 和 Shell API，不额外携带第二套运行时。

## Windows 第一版

入口文件是[`scripts/windows-installer.ps1`](../scripts/windows-installer.ps1)，安装包整理脚本是[`scripts/package-windows-installer.ps1`](../scripts/package-windows-installer.ps1)。

安装界面采用深色 ReelNest 视觉。左侧为品牌和媒体类型提示，右侧依次显示安装位置、快捷方式选项、进度状态和完成操作。安装目录默认使用当前用户目录下的 `ReelNest`，用户可以改为其他可写目录。

安装流程如下。

1. 读取 Windows x64 ZIP 和可选 `.sha256` 文件。
2. 检查 ZIP 路径安全、顶层白名单、`reelnest.exe` 和 `data/app.so`。
3. 检查目标目录和运行中的 `reelnest.exe`。
4. 先解压到同卷临时目录。
5. 旧目录存在时整体改名为备份目录。
6. 将新目录原子移动到目标路径。
7. 从备份目录复制 `userdata`、`cache`、`temp` 和 `log`，成功后再清理备份。
8. 注册卸载入口，创建桌面和开始菜单快捷方式。
9. 任意一步失败时删除新目录并恢复旧目录。

### 数据与卸载规则

- 安装器不导入旧配置，不改变应用内便携存储规则。
- 覆盖升级保留原目录中的 `userdata`、`cache`、`temp` 和 `log`。
- 卸载默认删除程序文件并保留上述用户数据目录。
- `Uninstall-ReelNest.ps1 -RemoveUserData` 才会执行数据清理。
- 安装器不写用户或系统环境变量。

## 发布包形式

Windows CI 在 Release ZIP 生成后，额外生成 `reelnest-windows-installer-x64.zip`。该安装器包直接包含已校验的 Windows 运行时文件和引导脚本。

- `ReelNestSetup.cmd`
- `ReelNestSetup.ps1`
- `reelnest.exe`、DLL 和 `data/`
- `INSTALL.txt`

正式发布时同时保留便携 ZIP，方便用户选择直接解压运行。Windows CI 已在 run `51113435363` 中完成安装器包生成、首次安装、覆盖升级、用户数据保留、无效包拒绝和 Release 启动冒烟。安装器 ZIP 仍需在正式发布阶段接入 Windows Authenticode 签名和干净系统人工安装验收。`stage-release.py` 会在 CI artifact 含有安装器 ZIP 时自动把它放入候选发布目录。

本轮生成的安装器包为 `142,439,710` bytes，SHA-256 为 `718c160e6df505bccf3f7fee70ddbee6ad831bb7aaa37aaf02f99a953f6d8a74`。该大小包含完整 Windows 运行时和安装引导脚本，用户数据、缓存、日志和临时目录不在包内。

## 其他桌面平台

- macOS 使用 arm64 和 x86_64 分架构 DMG。镜像采用标准拖放式安装界面，包含签名的单架构 `ReelNest.app`、`Applications` 别名和 Finder 拖放引导背景。生成后自动挂载镜像并检查 Applications 别名、签名、白名单和 Mach-O 架构，避免把通用 App 或用户数据带入正式包。
- Linux 继续使用系统依赖方案，安装引导负责依赖检查、目录选择和 `.desktop` 入口生成。
- 三个平台共享安装状态、错误文案、回滚语义和发布验收矩阵。

### macOS DMG 使用与发布规则

脚本入口是[`scripts/package-macos-dmg.py`](../scripts/package-macos-dmg.py)。它从已经验证的通用 Release App 生成两个正式镜像：

- `ReelNest-macos-arm64.dmg` 供 Apple Silicon 使用。
- `ReelNest-macos-x86_64.dmg` 供 Intel Mac 使用。

Finder 窗口为 640 × 380，深蓝渐变背景上显示安装提示、紫色箭头和对应芯片名称。两个 104 点图标分别位于左右两侧。用户打开镜像后，将 `ReelNest.app` 拖到 `Applications`。DMG 不写入用户目录，不携带旧登录态、媒体库、缓存或日志。通用 App 和通用 tar.gz 仍只用于 CI 内部兼容性检查。

## Linux 用户级安装

保留 x86_64 的 tar.gz。安装向导 `reelnest-linux-installer-x64.pyz` 内含同一份归档，用户任选一种下载。安装器使用 Python 3.9+，图形模式还需要 PyGObject 和 GTK 3。安装前应核对发布的 SHA-256。

深色渐变窗口显示 ReelNest 图标、安装位置、依赖检测结果和安装按钮。缺少 GTK 绑定时可用命令行。运行库缺失时提示用户补齐后重新运行，不执行 sudo、不联网安装依赖。

默认安装到 `~/.local/opt/ReelNest`。目录选择器和 `--prefix` 指定父目录。菜单入口写入 `$XDG_DATA_HOME/applications/io.github.user829304.reelnest.desktop`，默认使用 `~/.local/share/applications`。程序与用户库分离。

升级前退出应用并选择原位置。安装器检查文件清单、哈希和菜单内容，遇到外来文件或修改过的安装时停止。在同一文件系统暂存新版本，菜单写入失败时恢复原目录。卸载只移除受管程序和菜单，保留用户媒体库、凭据及设置。卸载时需保留或重新下载安装器。
