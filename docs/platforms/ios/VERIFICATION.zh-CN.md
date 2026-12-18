# iOS 验证矩阵

状态：Active（初始，2026-12-17）\
规则：模拟器与真机结果分开记录；未能验证或依赖签名/网络的项明确标注。每条记录包含日期、分支提交、设备/模拟器与结果。

## 环境基线

- 开发主机：macOS 26.7.3，Xcode 27.3，Flutter 3.47.6（`.fvmrc` 固定）。
- 模拟器：iPhone 18 Pro（iOS 27.2）等。
- 真机：用户 iPhone 16 Pro，通过用户侧登 IPA 验收。

## 验证项

| 项目 | 模拟器 | 真机（iPhone 16 Pro） | 证据/备注 |
|---|---|---|---|
| iOS 工程静态分析与编译 | 通过（2026-12-18） | — | `flutter analyze --fatal-infos` 无问题；`flutter build ios --simulator --debug` 成功（`Built build/ios/iphonesimulator/Runner.app`，Xcode build 14.5s，P2 文案微调后重建；P3 后端改动后静态分析通过、Xcode build 19.4s） |
| iOS 模拟器启动到应用首屏 | 通过（2026-12-18，P2） | — | iPhone 18 Pro（iOS 27.2），`simctl install/launch` 成功，进程存活，日志无 MissingPluginException/Dart 异常；首屏为 iOS 4 Tab Shell（首页/媒体库/搜索/设置），无音乐/仪表盘/本地/URL/FTP 入口；启动跳过 window_manager/desktop_multi_window/便携存储 |
| 桌面端全量回归（防回退） | 通过（2026-12-18，P2） | — | `flutter test` 全量 1613 通过、48 跳过、0 失败（含桌面路由/首页/设置/Emby 等既有测试）；`flutter analyze --fatal-infos` 无问题 |
| 移动 Shell / 4 Tab 导航 / 设置 | 通过（模拟器 2026-12-18） | 未验证 | `test/ios_shell_test.dart` 8 项通过；`integration_test/ios_shell_smoke_test.dart` 在 iPhone 18 Pro 模拟器通过（真实 `bootstrap` 启动：4 Tab 切换、添加服务器弹层、共享 Emby 表单打开/取消、外观深浅色切换并恢复跟随系统）；截图核对首页/媒体库/搜索/设置及深浅色无文字下划线、图标缺字或溢出。iOS 原生接入表单、真实来源管理待 P3 |
| Emby 连接、选库、同步、浏览、搜索 | 未验证 | 未验证 | P3 后端 BE2 已实现（`IosServerBackend`，无 UI 封装，复用共享连接/选库/同步逻辑）；本阶段按要求未测试；iOS UI、浏览与搜索详情待 P3-UI |
| Emby 播放、画质、音轨/字幕、续播、进度写回 | 未验证 | 未验证 | P3 播放后端已实现（`IosPlaybackBackend`，无 UI，复用共享 `PlaybackSession`/`MediaKitVideoEngine`）；本阶段按要求未测试；需真实服务器（用户后续提供账号）验证 |
| Jellyfin 闭环 | 未验证 | 未验证 | 待 P4 |
| Plex 闭环 | 未验证 | 未验证 | 待 P4 |
| 播放器手势（双侧双击 ±10s、横滑、竖滑亮度/音量、锁定） | 未验证 | 未验证 | 待 P3 播放页 |
| Keychain 凭据保存/重开恢复 | 未验证 | 未验证 | iOS Keychain 选项已配置（device-only，first_unlock_this_device）；待 P3 复核 |
| 断网/离线/错误重试 | 未验证 | 未验证 | 待 P3 |
| IPA 构建与侧载 | — | 未验证 | 待用户侧载验收 |

## P1 基线记录（2026-12-18）

- 分支：`ios`，基点 `4cd24d0`（独立 worktree `ReelNest-ios`）。
- Flutter 3.47.6，Xcode 27.3。`flutter pub get --offline --enforce-lockfile` 完成（本机 pub 缓存）。
- **依赖准备（环境注意）**：本机直连 `github.com` 的 TLS 被拦截（curl 35），`pod install` 第一次无法由 `media_kit_libs_ios_video` 的 Makefile 下载 libmpv。临时通过 `https://gh-proxy.com/https://github.com/...` 下载 `libmpv-xcframeworks_v0.6.0_ios-universal-video-default.tar.gz` 到插件 `.cache/xcframeworks/`，SHA256 校验与插件 Makefile 一致（`a95bc18508af26136b8a408341c05b5585d644ec013f00ac07db09d2e28d36ae`）后 `pod install` 解压成功。该下载位于 CocoaPods 生成的 `.symlinks` 目录（未纳入版本库），新环境或 `flutter clean` 后需重新准备；后续考虑加入正式的准备脚本或镜像配置。
- `ios/Podfile` 取消注释并固定 `platform :ios, '15.0'`（与 Xcode 工程一致），消除 CocoaPods 自动推断告警。
- 模拟器构建与启动截图见上表；应用可正常显示当前 `MobileShell` 首屏与添加媒体源提示，无崩溃。
- 未验证：真实 Emby/Jellyfin/Plex 连接与播放、播放器手势、Keychain、真机 IPA 侧载；桌面端全量自动化本轮未重跑（本轮无 `lib/` 改动）。

## P2 骨架记录（2026-12-18）

- 分支：`ios`（worktree `ReelNest-ios`），基线 `a23b9da`；P2 改动为当前工作区（未提交）。
- 平台隔离：新增 `lib/platform/app_platform.dart`（`usesIosInterface` / `usesDesktopInterface` / `isDesktopRuntime`）；`bootstrap.dart` 在非桌面运行时直接启动 `ReelNestApp`，不初始化 `window_manager`、`desktop_multi_window` 与便携存储；`ReelNestApp` 在 iOS 跳过本地自动扫描与 TMDB 后台服务；`AppShell` 仅在桌面注册文件打开监听。
- 路由与 Shell：`createRouter()` 按 `usesIosInterface` 选择 4 Tab 路由（`/`、`/sources`、`/search`、`/settings`），桌面 5 分支保持不变；`IosShell` 使用模糊底栏、安全区与 ≥44pt 触控目标；桌面专属入口（音乐、仪表盘、本地/URL/FTP 等）在 iOS 不出现。
- iOS 主题与组件：`lib/ui/ios/ios_theme.dart`（`IosPalette`、`IosText`、`IosTheme` 浅/深色、iOS 页面转场）与 `lib/ui/ios/ios_components.dart`（卡片、状态 chip、提示、空/加载状态、底部弹层、模糊栏）。修复说明：`MaterialApp` 的 fallback `DefaultTextStyle` 含黄色双下划线并依赖 `Material` 祖先；iOS 页面使用 `CupertinoPageScaffold`，因此在 `ReelNestApp.builder` 为 iOS 根节点提供 `DefaultTextStyle(style: IosText.body(...))` 覆盖 Navigator 上层，并加回归断言。
- 首页：空态引导与“添加媒体服务器”；有服务器时显示远程服务器摘要卡（状态、类型、条目数），点击进入媒体库；快捷搜索入口。继续观看/接下来观看/最近添加/跨来源推荐行待 P3 接入。
- 媒体库：仅列出远程视频来源；添加服务器弹层仅提供 Emby/Jellyfin/Plex；来源卡片显示在线/离线/同步中/等待同步/同步失败/已取消、条目数与扫描进度；操作菜单含立即同步/取消同步、选库与同步策略、重新认证、移除服务器（二次确认）。P2 复用共享 `EmbyConnectionSheet` / `EmbyLibrarySheet`，iOS 原生表单与真实连接/同步/移除路径待 P3 在模拟器与真机验证。
- 搜索：跨远程来源搜索，复用 `HomeRepository.search`、`HomeSearchState` 与 180+ 结果工作线程排序；支持结果分组、加载/部分/错误/空态、最多 8 条内存历史与清空；点击结果进入详情待 P3。
- 设置：外观三段选择（跟随系统/浅色/深色，复用 `appearanceProvider` 持久化）、媒体服务器入口与添加服务器、关于（版本与支持范围）；隐藏音乐输出、TMDB、Trakt、保险库等桌面设置。
- 依赖：新增 `cupertino_icons` 1.0.9（`pubspec.lock` 已锁定；离线 pub 缓存可用）提供 Apple 风格系统图标，解决图标缺字；`NOTICE` 已补充说明。桌面默认主题/路由/壳层逻辑保持原样。
- 自动化：`flutter analyze --fatal-infos` 无问题；`flutter test test/ios_shell_test.dart` 8 项通过（4 Tab 路由与桌面 5 分支隔离、iOS 平台默认路由、4 Tab Shell 与隐藏入口、添加服务器仅三类、远程卡操作与移除确认取消、外观切换与设置跳转、跨来源搜索与历史、默认文字样式无下划线）；桌面端 `flutter test` 全量 1613 通过、48 跳过、0 失败；`flutter test integration_test/ios_shell_smoke_test.dart -d <iPhone 18 Pro UDID>`（iOS 27.2）通过并逐页截图核对首页/媒体库/搜索/设置/添加服务器弹层/共享 Emby 表单及深浅色。
- 未验证/留待后续：真实 Emby/Jellyfin/Plex 连接、选库、同步、移除、重新认证、搜索命中与详情跳转（P3/P4）；真实服务器播放、播放器手势与进度写回（P3/P4）；Keychain 持久化（P3 复核）；真机 iPhone 16 Pro 侧载与全部交互（P5）；动态字号、VoiceOver 实机朗读与长时间性能。

## P3 后端记录（2026-12-18）

- 分支：`ios`（worktree `ReelNest-ios`），基线 `86c8671`；本轮只做 BE1、BE2 与播放后端，不改造前端 UI。
- **BE1 iOS 运行底座**：
  - `ios/Runner/Info.plist` 新增 `NSAppTransportSecurity.NSAllowsArbitraryLoads = true`，沿用既有 `NSLocalNetworkUsageDescription`。范围：允许用户填写的 HTTP/HTTPS Emby/Jellyfin/Plex 服务器地址与媒体流；风险：放弃系统 ATS 强制 HTTPS 校验，仅通过 HTTPS 连接时仍加密，后续真机/发布评审前需复核是否改为按域允许。
  - `ios/Runner/AppDelegate.swift`：启动时配置 `AVAudioSession` `.playback` / `.moviePlayback`（不主动激活；失败不阻断启动）；通过 `FlutterImplicitEngineBridge.applicationRegistrar.messenger()` 注册 `reelnest/playback_sleep`（仅播放时设置 `UIApplication.shared.isIdleTimerDisabled`）与 `reelnest/subtitle_fonts`（返回 `UIFont.familyNames`），避免 iOS 播放路径触发 `MissingPluginException`。不加入后台音频/PiP。
  - `SecureCredentialStore` 增加 iOS `IOSOptions(accessibility: first_unlock_this_device, synchronizable: false)`；凭据仅存本机 Keychain，不随备份迁移。
  - `SubtitleFontCatalog` 为 `ios` 复用 Apple 平台候选字体列表；`RuntimeStoragePaths` 现有 `path_provider` 沙盒路径与 SQLite/日志/临时目录路径已复核可用，未改动。
- **BE2 服务器后端（无 UI）**：
  - 抽取 `lib/features/sources/application/remote_source_rules.dart` 共享输入校验、连接默认 `SourceOptions`、可选库过滤（隐藏 photos）与选库范围变更判断；桌面 `emby_sheets.dart` 改为调用同一 helper（行为不变）。
  - 新增 `lib/features/sources/application/ios_server_backend.dart`：`iosServerBackendProvider` 提供 `addServer`（校验→共享 `EmbyConnectionRepository.connect/connectPlex`→刷新可达性→触发 `sourceScansProvider.scan`）、`reauthenticate`、`selectableLibraries`、`saveLibrarySelection`（选库/参与策略→范围变更时触发同步）、`sync`/`cancelSync`、`removeServer`、`isReachable`；另提供 `iosRemoteSourcesProvider`、`iosSelectableLibrariesProvider` 供后续 UI 订阅。P2 现有 UI 仍复用共享表单，未切换到新后端。
- **播放后端（无 UI）**：
  - 新增 `lib/features/playback/application/ios_playback_backend.dart`：`iosPlaybackBackendProvider` 以单个 `PlaybackSession` + `MediaKitVideoEngine` 复用共享流准备、画质切换、音轨/字幕、续播与 `PlaybackProgress` 本地 checkpoint/Emby 会话上报；拒绝本地/URL/FTP/保险库等 iOS 范围外来源；不依赖 `window_manager`/`desktop_multi_window`/桌面 IPC，不关闭应用级共享数据库/连接/缓存。
  - `PlaybackSession` 增加 `pause()`（仅在播放时暂停并保存 checkpoint，供切后台）与 `isClosed` getter；后端通过 `WidgetsBindingObserver` 在 `paused/detached` 暂停并保存，`close` 保持桌面语义（保存失败返回仍打开的会话供重试/丢弃）；`checkpointChanges` 流替代桌面 IPC 通知进度刷新。
- **检查结果**：`flutter analyze --fatal-infos` 无问题；`flutter build ios --simulator --debug` 成功（`Built build/ios/iphonesimulator/Runner.app`，Xcode build 19.4s）。按用户要求本阶段未编写/运行自动化测试、模拟器行为验证、桌面回归与真实服务器验证；因此 BE1/BE2/播放后端均只到“已实现+静态/编译检查”，未标记完成。

## 记录模板

```text
日期 / 提交：
设备或模拟器：
验证项：
结果：
未通过或未覆盖：
```
