# ReelNest 开发指南

更新：2026-12-22。

ReelNest 是独立的 MediaLib Flutter 重构项目。正常应用直接管理本地来源并连接 Emby 等服务器，不要求运行或修改旧 MediaLib 服务端。第一阶段只开发和验收 Windows、macOS、Linux；iOS/Android 工程暂时保留。

## 当前工程

- 客户端位于 `apps/client`，目前是仓库内唯一的 Flutter 包。
- Flutter 固定为 **3.47.6**，Dart 版本随该 SDK；应用版本为 `0.1.0+1`。
- 应用标识为 `io.github.user829304.reelnest`。
- 已接入本地视频来源与播放、Emby 视频闭环，以及首页 H1、H2 推荐与跨来源视频搜索。当前详细状态见[文档索引](README.md)。
- Mlink 实现仅留在 Git 历史中。正式客户端的来源路由见 `test/app_test.dart` 的隔离断言。
- 数据库只维护当前初始表结构；不要为开发中间版本增加升级分支，也不要自动删除本机开发数据。

代码职责和依赖方向见[项目结构](ARCHITECTURE.zh-CN.md)，产品范围以[项目边界](PROJECT_SCOPE.zh-CN.md)为准。

## 环境准备

安装 FVM 后，在仓库根目录执行：

```sh
fvm install
```

FVM 读取根目录 `.fvmrc`。根目录不是 Dart 包，不在根目录执行 `pub get`。首次建立 IDE SDK 链接时，可在支持符号链接的文件系统上执行：

```sh
fvm use 3.47.6 --force --skip-pub-get
```

进入客户端目录并解析锁定依赖：

```sh
cd apps/client
fvm flutter pub get --enforce-lockfile
```

不要手工修改 `pubspec.lock` 或 Flutter 生成的插件注册文件，也不要移除 CI 中的锁文件校验。

## 运行

在 `apps/client` 目录执行：

```sh
fvm flutter run -d windows
fvm flutter run -d macos
fvm flutter run -d linux
```

只在当前操作系统执行对应命令，并预先安装 Flutter 要求的原生工具链。第一阶段不推进手机或模拟器运行。

## 常规检查

```sh
fvm dart format --output=none --set-exit-if-changed lib test integration_test
fvm flutter analyze --fatal-infos
fvm flutter test
```

单元和组件测试使用隔离数据库、测试资源或协议替身。测试通过不等于真实服务器、原生播放、滚动性能或视觉对照已经验收。

### 按变更选择回归范围

在 `apps/client` 运行。日常修改先跑对应文件，涉及公共组件时追加关联页面，发布前执行上方全量检查。

| 场景 | 操作 |
|---|---|
| 模块定向 | `fvm flutter test test/app_test.dart test/app_theme_test.dart` |
| 媒体库与菜单联动 | `fvm flutter test test/emby_navigation_test.dart test/sources_ui_test.dart test/ftp_video_actions_ui_test.dart test/url_video_cache_ui_test.dart` |
| 原生平台、引擎和授权 | 按下文原生集成测试选择目标，明确区分模拟和实机结果 |
| 阶段交付 | 全量回归后执行对应平台的 Release 构建及启动验证 |

测试工具位于 `test/support/`。普通数据库和来源使用 `test_database.dart`，使用方负责关闭资源。保留自定义 SQL 拦截、故障注入与文件数据库的专用创建逻辑。`video_library_fixture.dart` 按播放器、来源、临时目录的顺序释放资源。`test_window.dart` 恢复屏幕尺寸和像素比例，`fixture_http_client.dart` 为本地模拟服务创建独立 HTTP 客户端。

## Release 构建

按当前平台执行：

```sh
fvm flutter build windows --release
fvm flutter build macos --release
fvm flutter build linux --release
```

Windows 产物位于 `apps/client/build/windows/x64/runner/Release/`。分发或移动时必须保留整个目录，不能只复制 `reelnest.exe`；DLL 与 `data/` 都是运行所需内容。

Windows 构建后可从仓库根目录执行启动冒烟：

```powershell
.\scripts\windows-smoke.ps1
```

该脚本只确认本次启动的 Release 窗口能够创建、保持响应并正常退出，不覆盖具体业务操作。

若运行行为与已验证源码不一致，应核对实际启动路径与 `data/app.so`，必要时完整重建。不能仅根据 EXE 文件时间或构建命令成功判断业务代码已经更新。

## 原生集成测试

Windows 本地播放器场景：

```sh
fvm flutter drive --driver test_driver/integration_test.dart --target integration_test/local_playback_test.dart -d windows
```

该场景使用测试生成的媒体和数据库，不访问用户媒体库。不要用 `flutter test -d windows` 替代；独立播放器窗口需要 `flutter drive` 的原生进程环境。

真实 Emby 只读浏览场景默认跳过，只有在正式应用已经保存可用 Emby 来源与凭据时才显式开启：

```sh
fvm flutter drive --no-pub -d windows --driver=test_driver/integration_test.dart --target=integration_test/emby_live_browse_test.dart --dart-define=REELNEST_EMBY_LIVE=true
```

该测试为来源建立隔离索引，不应创建、清除或覆盖正式登录；运行前仍应确认目标服务器和本机凭据适合测试。详细边界见[Emby 首次浏览与人物作品](modules/emby/EMBY_LOADING.zh-CN.md)。

macOS/Linux 的原生播放、目录授权和完整业务流程必须在对应系统单独验证，不能用 Flutter 平台变体组件测试代替。

## Windows 本机文件系统

当前工程位于 `C:\Users\hzx\workspace\829304\ReelNest`，FVM 缓存位于 NTFS。Windows 开发者模式与符号链接能力已经用于本机 Flutter 插件构建。

历史上把工程或 SDK 放在 exFAT 会造成两个问题：

1. FVM 不能建立 SDK 符号链接。
2. Flutter 的 Windows 解锁与构建步骤可能因 `Zone.Identifier` 和子进程编码失败。

Windows 原生开发应把工程和 Flutter SDK 缓存放在 NTFS，并启用所需的符号链接权限。编辑器可以指向根目录 `.fvm/flutter_sdk`；个人 SDK 绝对路径只能保存在本机设置中，不提交到仓库。

## 依赖与资源核对（2026-12-14）

`apps/client/pubspec.yaml` 中 25 项直接运行依赖均有用途。24 项在生产 Dart 代码中直接导入，`media_kit_libs_video` 负责原生 libmpv 装配。开发依赖分别用于 Flutter 测试、静态检查和集成测试。应用清单用于读取版本，品牌图标和 Emby、Plex 图片均有引用。移除依赖前同时核对平台插件注册、原生动态库和运行时资产，保持锁文件与资源许可记录一致。

## macOS 工具链与 Release 构建

在仓库根目录执行[自动化脚本](../scripts/macos-release.py)。默认检查 SDK 版本、锁定依赖和视口补丁，构建 Release 并验证签名、应用标识和沙盒权限，输出架构及 SHA-256。失败时返回非零退出码。

```sh
python3 scripts/macos-release.py
# 本机已缓存所有 Dart 依赖时可用，包含独立启动检查
python3 scripts/macos-release.py --offline --repair-adhoc --smoke
# 同时导出 Apple Silicon 与 Intel 单架构 ZIP，也可只指定其中一种架构
python3 scripts/macos-release.py --offline --repair-adhoc --smoke --package arm64 x86_64
```

- `--package` 从通用版 `ReelNest.app` 生成 `apps/client/build/macos/packages/ReelNest-macos-{arm64,x86_64}.zip`。Apple Silicon 选 `arm64`，Intel 选 `x86_64`。每个 ZIP 解压并核对签名、沙盒权限和二进制架构后才替换对应产物。带 `--smoke` 时额外启动与当前 Python 进程架构匹配的解压副本。生成的包沿用本机签名，正式分发仍需签名与公证。发布时提供同架构的 DMG 与 ZIP。通用构建仅用于 CI 兼容性验证。
- `--offline` 仅对 pub 生效。首次运行先按下文准备 Xcode、CocoaPods 及原生依赖。
- `--repair-adhoc` 仅允许修复下文的本机增量签名问题。其他签名错误会中止构建。不得用于分发签名。
- `--smoke` 使用临时副本及独立的 `io.github.user829304.reelnest.qa.releasesmoke` 沙盒。启动 7 秒后检查状态并请求正常退出，保留独立测试容器。此项不覆盖可见交互、播放、签名公证或安装包。
- 生成 macOS 分架构 DMG 时执行：

```sh
python3 -m venv apps/client/build/dmg-tools
apps/client/build/dmg-tools/bin/python -m pip install --only-binary=:all: -r scripts/dmg-requirements.txt
apps/client/build/dmg-tools/bin/python scripts/package-macos-dmg.py \
  --app apps/client/build/macos/Build/Products/Release/ReelNest.app \
  --output-dir apps/client/build/macos/packages \
  --architecture arm64 x86_64
```

  脚本为每个架构创建只含目标 Mach-O slice 的 DMG，加入 `Applications` 别名和 Finder 拖放引导背景，然后挂载镜像复核签名、架构和白名单。CI 上传 DMG 及其 `.sha256`、`.manifest.json`，通用 App/tar.gz 只保留在 CI 内部 artifact。
- 测试公共工具位于 `apps/client/test/support/`。内存凭据、可复用影片对、规范化临时根目录、临时文件授权通道分别由 `memory_credential_store.dart`、`video_library_fixture.dart`、`test_directories.dart`、`transient_access_fixture.dart` 提供。故障注入和真实原生授权仍使用各自专用测试。


准备完整的 Xcode，完成首次启动配置并用 `xcodebuild -version` 检查当前工具链。播放器插件通过 CocoaPods 集成，可用 `brew install cocoapods` 安装，再用 `pod --version` 确认。首次构建需要下载插件和原生播放器依赖。

macOS 的 `pod install` 调用 [prepare_media.py](../apps/client/macos/prepare_media.py)，需要 Python 3、curl、tar 和 Xcode 命令行工具。脚本核验 media-kit v0.6.0 macOS universal video-full 与 FFmpeg 6.0 源码的 SHA-256，分别编译 arm64 和 x86_64 的 libavfilter，合并并重定向到包内同版本动态库。只替换工程生成的插件链接。下载和构建缓存位于 `apps/client/macos/Flutter/ephemeral/reelnest-media`，清理后首次安装需联网。`--offline` 仅控制 Pub。修改脚本后在 `apps/client/macos` 执行 `pod install`，再重建应用。

在仓库根目录确认 `.fvm/flutter_sdk` 指向 [`.fvmrc`](../.fvmrc) 指定的 Flutter SDK。可按上文使用 FVM 建立链接，也可将链接指向已解压的同版本官方 SDK。以下命令通过链接直接调用 Flutter，依次解析锁定依赖、检查视口补丁并构建 Release。

```sh
cd apps/client
../../.fvm/flutter_sdk/bin/flutter pub get --enforce-lockfile
ruby macos/test/media_kit_viewport_test.rb
../../.fvm/flutter_sdk/bin/flutter build macos --release --no-pub
```

产物位于 `apps/client/build/macos/Build/Products/Release/ReelNest.app`。启动冒烟需打开该产物，确认首屏显示、窗口响应操作并能正常关窗退出。原生业务场景和分发签名另行验收。

### 增量构建后的本机签名检查

在 `apps/client` 下检查应用及内嵌框架的签名。若增量构建更新了 `App.framework`，外层 `CodeResources` 仍可能记录旧的 CDHash。

```sh
APP=build/macos/Build/Products/Release/ReelNest.app
codesign --display --verbose=3 --entitlements - "$APP"
codesign --verify --deep --strict --verbose=4 "$APP"
codesign --verify --strict --verbose=4 "$APP/Contents/Frameworks/App.framework"
```

仅当本机调试产物显示 `Signature=adhoc`，内嵌框架单独验签通过，且外层校验只报告 `App.framework` 的旧签名记录时，才按本次做法保留元数据重签外层应用。重签后复核应用标识和权限。分发签名及公证另行处理。

```sh
codesign --force --sign - --preserve-metadata=identifier,entitlements,flags,runtime "$APP"
codesign --verify --deep --strict --verbose=4 "$APP"
codesign --display --verbose=3 --entitlements - "$APP"
```

## Linux 依赖

Linux 的 Flutter 桌面工具链之外，播放器构建还需要 `libmpv-dev` 和 `mpv`。CI 当前安装：

```sh
sudo apt-get install -y clang cmake ninja-build pkg-config libgtk-3-dev libstdc++-12-dev libsecret-1-dev libmpv-dev mpv
```

Linux 正式发布继续采用系统依赖方案。目标机需要提供对应的 libmpv/mpv、FFmpeg 和桌面运行库，当前 tar.gz 不宣称完全自包含。发行环境仍需单独验证运行时依赖和打包策略。

### Linux 安装引导

在仓库根目录对已构建的 Linux Release 执行下列命令。打包要求输出文件尚不存在。原生验证使用系统 Python、PyGObject、GTK 3、desktop-file-utils、Xvfb、xauth 及应用运行库。

```sh
python3 scripts/package-linux.py --installer
xvfb-run -a /usr/bin/python3 scripts/linux-installer-smoke.py apps/client/build/reelnest-linux-installer-x64.pyz --native
```

从下载目录用普通用户执行。自定义位置时，安装和卸载都追加相同的 `--prefix /绝对路径`。不带参数时显示向导。

```sh
python3 reelnest-linux-installer-x64.pyz --check
python3 reelnest-linux-installer-x64.pyz
# 命令行安装
python3 reelnest-linux-installer-x64.pyz --install
# 卸载并保留用户数据
python3 reelnest-linux-installer-x64.pyz --uninstall
```

## CI

- `.github/workflows/check.yml`：在 PR、`main`、`codex/**` 提交或手动触发时执行锁文件解析、格式检查、静态分析和测试。
- `.github/workflows/build.yml`：在 `main`、`codex/**` 提交或手动触发时构建 Windows、macOS、Linux Release。
- Windows 上传便携 ZIP 和安装器 ZIP；macOS 正式发布使用 arm64 与 x86_64 两个 ZIP 及两个对应 DMG，通用 tar.gz 仅作为 `reelnest-macos-ci-internal-*` CI 内部验证 artifact；Linux 上传依赖系统运行库的 tar.gz 和安装器 pyz，并额外上传 `reelnest-linux-runtime-policy-*` 依赖说明。正式 artifact 不携带用户数据。产物保留 7 天。
- Windows 打包脚本会检查 PE x64 头、`reelnest.exe` 与 `data/app.so`，拒绝用户数据、凭据、缓存、日志、SQLite、PDB 和临时目录，并生成同名 `.sha256` 清单。Linux 使用 `scripts/package-linux.py` 检查 64 位 little-endian ELF、可执行权限、`lib/libapp.so`、路径逃逸和用户数据后生成 tar.gz 及 `.sha256` 清单。CI 上传归档和校验清单，但仍不等于目标系统上的人工安装验收。
- CI 发布任务会在归档生成后执行 `scripts/windows-smoke.ps1` 和 `scripts/linux-smoke.sh`。Linux 无显示器时使用 `xvfb-run`，解压归档后启动 7 秒、请求正常退出并上传 JSON 报告。两项冒烟只覆盖启动、存活和退出，不覆盖可见 UI、媒体解码或真实来源。
- 当前工作流不构建 iOS/Android，也不执行正式分发签名、公证、商店上传或正式发布。

Windows 安装器设计和当前实现见[安装器设计](INSTALLER_DESIGN.zh-CN.md)。`scripts/windows-installer.ps1` 提供深色向导界面、ZIP 校验、目录选择、快捷方式、升级备份和失败回滚。`scripts/package-windows-installer.ps1` 组装自包含的 `reelnest-windows-installer-x64.zip`。CI run `51113435363` 已完成首次安装、覆盖升级保留用户数据、无效包拒绝和启动冒烟。该安装器包仍需正式 Authenticode 签名和干净 Windows 环境人工验收。

### 整理发布候选包

在仓库根目录使用 Python 3 和已登录的 GitHub CLI 运行[发布整理脚本](../scripts/stage-release.py)。将环境变量 `RUN_ID` 设为目标提交成功的 `Platform builds` 运行编号。产物过期后须重新构建。

```sh
python3 scripts/stage-release.py "$RUN_ID"
cd "build/release-$RUN_ID"
shasum -a 256 -c SHA256SUMS
```

脚本按运行编号和完整提交 SHA 选取三组 release 产物与 Linux 依赖说明，核对架构清单、字节数及 Windows、Linux 和 DMG 的 SHA-256。macOS 两个 ZIP 的哈希在本地计算。依赖说明缺失、校验失败或目标目录已存在时停止。

发版时用 `RELEASE-NOTES.md` 作为发布正文，保留 Apple Silicon、Intel 选包说明和 Linux 系统依赖。附件选 Windows x64 ZIP、Windows 安装器 ZIP、macOS arm64 和 x86_64 两个 ZIP、两个对应 DMG、Linux x64 tar.gz、Linux 安装器 pyz 与 `SHA256SUMS`。通用包、文件清单和验证报告留在 CI。默认要求两个 DMG 齐全。仅对没有 DMG 的历史运行追加 `--legacy-no-dmg`。正式签名及公证后若包内容发生变化，须重新验包并生成校验值。

## 验证记录的写法

每轮文档至少区分以下层级：

1. 代码已接入。
2. 格式、静态分析和 Dart 测试通过。
3. Release 构建与启动冒烟通过。
4. 对应平台原生业务场景通过。
5. 真实媒体源或服务器流程通过。
6. 与原 MediaLib 的功能、交互和视觉对照通过。

低层级结果不能替代高层级验收。测试数量必须带日期或批次，不能把历史数字写成当前总状态。

初始化、早期 Mlink 和服务端扩展的历史记录分别见 [Windows 构建与冒烟](archive/WINDOWS_SMOKE.zh-CN.md)、[Mlink 连接试验](archive/MLINK_CONNECTION.zh-CN.md)、[媒体浏览试验](archive/LIBRARY_BROWSING.zh-CN.md)和[系列摘要接口试验](archive/SERIES_API.zh-CN.md)。
