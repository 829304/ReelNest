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
| 桌面端全量回归（防回退） | 通过（2026-12-18，详情页批次） | — | `flutter test` 全量 1623 通过、48 跳过、0 失败（含桌面路由/首页/设置/Emby 等既有测试）；`flutter analyze --fatal-infos` 无问题 |
| 移动 Shell / 4 Tab 导航 / 设置 | 通过（模拟器 2026-12-18） | 未验证 | `test/ios_shell_test.dart` 8 项通过；`integration_test/ios_shell_smoke_test.dart` 在 iPhone 18 Pro 模拟器通过（真实 `bootstrap` 启动：4 Tab 切换、添加服务器弹层、共享 Emby 表单打开/取消、外观深浅色切换并恢复跟随系统）；截图核对首页/媒体库/搜索/设置及深浅色无文字下划线、图标缺字或溢出。iOS 原生接入表单、真实来源管理待 P3 |
| iOS 首页（磨砂玻璃 / 暖金主题、无品牌大 Hero、首屏完整继续观看、悬浮可收起 Dock、最近页） | 通过（模拟器 2026-12-18） | 未验证 | 按用户 VidHub 参考反馈迭代：左上角平台品牌标识（Emby/Jellyfin/Plex）磨砂当前媒体库胶囊 + 二级菜单（添加媒体库、刷新首页、当前媒体库设置、分割线及其他媒体库切换）+ 圆形搜索钮顶栏；按视口动态计算高度的无按钮 Hero（首屏完整露出继续观看横幅且与 Dock 留 10pt 空隙，轮播最多 7 张、至少 6 张参考可用，居中标题/金星期评分/左对齐简介/居中圆点、抽象电影感占位画）；继续观看卡（居中圆形播放、底部时间与金色进度线）；悬浮 Dock 靠近底边，左侧胶囊为首页/媒体库/最近/我的、右侧独立圆形搜索钮；向下滚动收起为左侧圆形首页按钮，回到顶部或点该按钮展开，展开时点首页回顶露出海报；新增最近页（本次会话浏览记录 + 共享最近播放）；底部内容留白与设置页标题同步适配；模拟器以空态真实启动及合成数据分别截图核对浅/深色顶部、收起/展开 Dock、最近页、内容行与详情页。占位预览页已替换为完整详情页；单集详情已按 VidHub 截图重做为居中片名/元数据/胶囊播放/收藏与想看/简介/演员/剧照横幅/风格/音视频字幕卡/文件卡/更多菜单，深色模式炭灰视觉；剧集详情已重做为统一作品详情（无单集入口，作品/季/集树形切换、季玻璃菜单、10 集分段剧集条、查看全部网格、演职人员/风格/相关影片/当前集音视频与文件卡），模拟器合成数据截图验证；iOS 播放页仍为后续批次，真实 Emby 剧集季/相关接口与真机待后续验证 |
| iOS 剧集作品详情（统一入口 / 季菜单 / 剧集切换 / 查看全部） | 通过（模拟器 2026-12-20） | 未验证 | 所有入口（首页/最近/继续观看/搜索/剧集卡片）规范化为 `/media/{sourceId}/{seriesId}?season=&episode=` 并进入同一作品详情；单集不再有独立详情页，父作品缺失显示“所属作品不可用”；季选择菜单、每 10 集分段横向剧集条、已看勾选/进度线/选中白描边、查看全部两列网格、演职人员、风格、相关影片、当前集音视频/字幕卡与文件卡；模拟器合成数据截图 `media-detail-series-light.png`、`media-detail-series-episodes-light.png`、`media-detail-series-season-menu-light.png`、`media-detail-series-season2-light.png`、`media-detail-series-all-light.png`、`media-detail-series-related-light.png` 已核对 |
| Emby 连接、选库、同步、浏览、搜索 | 部分通过（模拟器真实 Emby 2026-12-18） | 未验证 | 用模拟器真实连接用户提供的 Emby 4.10.1.0，限定“动画电影”库（868 项）完成同步、搜索与真实单集详情浅/深色验证；其余库选库/移除/重新认证/真实播放与真机验证待后续 |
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

## P3 UI 首页批次记录（2026-12-18）

- 分支：`ios`（worktree `ReelNest-ios`），基线 `623ff18`；本轮仅推进首页，详情页与播放页、真实来源管理 UI 留待后续批次。
- **主题与组件**：`lib/ui/ios/ios_theme.dart` 为暖色/金色系浅深色令牌（米白暖底/深棕黑底、金色强调、`onAccent` 保证亮金按钮对比度）；`ios_components.dart` 提供 `IosGlassSurface`（`BackdropFilter` 模糊 + 半透明 tint + 细白边 + 柔和阴影）与 `IosGlassIconButton`；`iosDockBottom` 将悬浮 Dock 置于安全区下方更靠近底部（有 Home Indicator 时距物理底边约 22pt），`iosBottomContentPadding` 同步收紧；底栏高度 56，选中项独立圆角高亮胶囊，Reduce Motion 时零动画。
- **悬浮 Dock / 导航**（`lib/shell/ios_shell.dart`、`lib/shell/ios_dock.dart`）：
  - 左侧圆角磨砂胶囊包含 首页 / 媒体库 / 最近 / 我的 四个目的地（`ios-tab-home/library/recent/settings`），右侧为独立圆形磨砂搜索按钮（`ios-tab-search`），两者以 10pt 间距分离；`我的` 页标题由“设置”改为“我的”。
  - 向下滚动首页超过阈值时 Dock 胶囊收拢为左侧圆形首页按钮（`ios-tab-home-mini`）；首页滚回顶部（offset ≤ 2）或点击该按钮时展开；展开状态点击首页（含从其他 Tab 返回）会滚动到顶部露出 Hero 海报；切换 Tab 自动展开；动画使用 `TweenAnimationBuilder` 宽度与透明度过渡，Reduce Motion 零动画。
  - 路由：iOS 分支顺序为 `/`、`/sources`、`/recent`、`/settings`、`/search`；桌面 5 分支保持原样。
- **首页结构**（`lib/features/home/presentation/ios/`）：
  - 顶部全宽 Hero 轮播（`iosHomeHeroHeight` 按视口扣除悬浮 Dock、10pt 空隙、继续观看行标题与 16:9 卡片高度动态计算并 clamp 360–680pt；iPhone 18 Pro 上约 594pt / 68% 屏高，使首屏完整显示继续观看横幅卡片且底边刚好位于 Dock 上方留有小空隙；最多 7 条、按当前媒体库（激活来源）通过共享 `HomeRecommendationPolicy` 生成并按远程来源/归属过滤）：无品牌字标、无“今日精选”胶囊、无播放/详情按钮；白色大标题居中（31pt）、金色星评分 + `|` 分隔的元数据居中、左对齐三行简介、居中等宽圆点指示器（底部留白 26pt、背景渐隐 28pt、内容标题上边距 20pt，消除 Hero 与内容行之间的空档）；整块 Hero 可点进入预览页；6 秒自动轮播，支持手动滑动、点击指示点、Reduce Motion 暂停；背景复用 `LocalMediaArtwork`，无缓存图时使用抽象电影感占位画（暖色光晕、失焦光斑与层叠山脊剪影，不再使用大字水印）。
  - 顶栏：左侧半透明磨砂当前媒体库胶囊（对应平台品牌标识 `MediaServerBrandMark`：Emby/Jellyfin/Plex 各自 Logo + 当前媒体库名 + 下拉箭头），右侧圆形磨砂搜索按钮；点击媒体库胶囊展开顶部左侧磨砂二级菜单，自上而下为“+ 添加媒体库”（复用 iOS 添加流程）、“刷新首页”（刷新来源、推荐与内容 provider）、“媒体库设置（当前媒体库）”（打开现有选库与同步策略面板）、分割线、其他媒体库列表（各自品牌 Logo + 名称，点击切换当前媒体库并回到顶部）；当前媒体库选择保存在会话内存 `iosActiveSourceIdProvider`，来源缺失时回退到第一个远程来源，首页 Hero 与内容行均按当前媒体库隔离（`iosHomeActiveRecommendationProvider` / `iosHomeCollectionProvider`）；Hero 上透明白字与白色描边，离开 Hero 后切换浅色/主题描边并叠加随滚动出现、颜色自适应的顶部 scrim，状态栏图标随 Hero 区域与主题在浅色/深色间切换。
  - 内容行：继续观看（16:9 卡片，居中圆形播放按钮、底部标题/集数·年份/时间与金色进度线）、最近添加、高分精选、剧集推荐、最近播放（2:3 海报卡），每行最多 12 项；数据来自当前媒体库的共享 `HomeCollection`/`HomeVideoPolicy`/推荐板结果，仅按当前激活的远程视频来源过滤。
  - 状态：来源读取中/无内容加载中显示暖色骨架屏（Hero 骨架同高度、无按钮条）；无来源显示“连接你的媒体服务器”引导；有来源但同步中显示同步态；无内容显示空库态；错误以 `IosNotice` 展示并支持重试；内容区下方有下拉刷新（仅重新读取本地 provider，不启动完整扫描）。
  - 导航：Hero/卡片进入 `/media/:sourceId/:mediaKey` 的 `IosMediaPreviewPage`（占位详情页，磨砂返回按钮、浅色状态栏、暖色横幅占位与播放按钮，提示完整详情/播放后续接入）。
- **最近页**（`lib/features/recent/`）：
  - 标题“最近 / 浏览记录与最近播放”，三列海报网格分“最近浏览”和“最近播放”；最近浏览为本次 App 会话内打开预览页的记录（`iosRecentBrowsingProvider`，最多 30 条，按身份去重，可“清除浏览”，不写入数据库、不跨重启保留），最近播放复用共享 `HomeCollection.recentlyPlayed` 持久化数据；均只展示远程视频来源；无记录/无来源显示引导空态；点击卡片进入预览页。
- **验证**：
  - `flutter analyze --fatal-infos` 无问题；`flutter build ios --simulator --debug` 成功。
  - `flutter test test/ios_home_test.dart test/ios_shell_test.dart` 共 17 项通过；覆盖 iOS 路由含 `/recent`、五入口 Dock 与隐藏桌面入口、最近页浏览记录/最近播放/清除、Dock 下滑收起与点首页按钮展开、展开点首页回顶、媒体库菜单项与点击其他媒体库切换当前媒体库/品牌 Logo/内容刷新、Hero/内容行展示（无 ReelNest 字标、有媒体库胶囊）、6 张 Hero 轮播圆点与首屏继续观看卡底边位于 Dock 上方 10pt 空隙处、预览页往返、空态引导、空库态、浅/深色主题底色、路由编码/非法 key 拒绝。
  - 全量 `flutter test`：1622 通过、48 跳过、0 失败（桌面端无回退）。
  - 模拟器（iPhone 18 Pro / iOS 27.2）：
    - `integration_test/ios_home_preview_test.dart`（ProviderScope 注入合成数据，不联网、不改本地数据库）通过，注入 Emby 与 Jellyfin 两个合成媒体库，捕获浅/深色首页顶部、媒体库二级菜单、滚动后收起 Dock、点首页按钮展开 Dock、预览页、最近页截图；核对 Hero 尺寸/文字/6 个圆点、首屏继续观看整卡露出并与 Dock 留有小空隙、Emby 品牌 Logo 与二级菜单顺序/其他媒体库条目、收起/展开 Dock、最近浏览与最近播放、展开点首页回顶。
    - `integration_test/ios_shell_smoke_test.dart`（真实 `bootstrap` 空库）通过，捕获空态首页浅/深色、最近空态、媒体库/搜索/我的与添加服务器弹层截图。
- **未验证/留待后续**：真实 Emby/Jellyfin/Plex 连接后的海报/背景图加载、真实数量内容行的滚动性能与长标题；完整详情页与 iOS 播放页（当前为占位）；VoiceOver 实机朗读、极端动态字号与真机侧载。

## P3 UI 详情页批次记录（2026-12-18）

- 分支：`ios`（worktree `ReelNest-ios`），基线 `67e75c8`；本轮改动位于当前工作区（未提交）。
- **详情页替换占位**：`lib/features/home/presentation/ios/ios_media_detail_page.dart`（新增）替换原 `ios_media_preview_page.dart`（删除），路由 `/media/:sourceId/:mediaKey` 继续接收 `HomeVideo` extra，非法或缺失 extra 时保留 `IosMediaPreviewInvalidPage`（返回按钮 key `ios-detail-back`）。首页 Hero/内容行、最近页和搜索结果均进入同一详情页，进入时把条目写入本次会话的最近浏览（`iosRecentBrowsingProvider`）。
- **共享数据复用**：
  - 详情与图片复用 `embyDetailProvider` / `embyDetailImageProvider`；原条目为单集时通过新增 `iosDetailRootProvider` 解析父剧集作为详情根，解析失败回退原条目。
  - 剧集复用 `sourceSeasonsProvider` 与新增 `iosSeasonEpisodesProvider`（按季分页读取共享 `SourceRepository.episodes`，处理到总数或上限）；播放进度复用 `playbackRecordProvider`，并以 `HomeVideo.entry.record` / `episodePlayback` 作为共享数据尚未返回时的回退。
  - 默认选中原始单集；从剧集进入时优先上次播放或最近有记录的剧集，无记录回退第一集。
- **页面内容**：
  - 16:9 横幅背景复用 `LocalMediaArtwork`，顶部渐变过渡到页面底色，固定磨砂圆形返回按钮；状态栏图标在 Hero 区域与滚动过 Hero 后按主题自适应（深色底/深色主题用浅色图标，浅色主题滚动后切深色图标）。
  - 标题、评分/年份/类型、来源品牌标识与名称、信息 chips（分级、时长、分辨率、视频编码、地区）；全宽主按钮按进度显示“播放 / 继续播放 / 重新播放”；进度卡展示集号（剧集为 SxxExx）、已观看时间/总时长、百分比与金色进度条；简介、扩展详情/刷新失败提示。
  - 剧集区块：季 chips、集数统计、加载/错误/空态与剧集行（缩略图、集号、标题、简介、已看完/看到百分比、选中态）；切换季刷新剧集列表，点击剧集切换当前续播目标。
  - 剧照区块：横向剧照条（“剧照 N 张”），点击打开 `CupertinoPageRoute(fullscreenDialog: true)` 全屏黑底查看器，支持左右翻页、页码 `当前 / 总数`、标题、圆点与关闭按钮；首期不做复杂缩放。
  - 演员区块：横向人员卡片展示姓名与角色。
  - 播放按钮暂未接入播放器，点击弹出“iOS 播放页即将接入”提示（含目标标题）；播放器与手势控制留待下一批。
- **搜索页接入**：`ios_search_page.dart` 的搜索结果卡支持点击，跳转到对应 `/media/:sourceId/:mediaKey` 详情页。
- **验证**：
  - `flutter analyze --fatal-infos` 无问题。
  - `flutter test test/ios_home_test.dart test/ios_shell_test.dart` 共 18 项通过；新增覆盖电影/剧集详情展示、续播文案与进度、季切换与剧集选中、剧照条与全屏查看器页码/关闭、播放占位提示、搜索跳转与路由非法 key 防护。
  - 全量 `flutter test`：1623 通过、48 跳过、0 失败（桌面端无回退）。
  - 模拟器（iPhone 18 Pro / iOS 27.2，`integration_test/ios_home_preview_test.dart`，ProviderScope 注入合成 Emby/Jellyfin 数据，不联网、不改本地数据库）通过：从首页进入电影详情（续播进度）、滚动到剧照与演员、点击剧照打开全屏查看器并关闭；搜索“漫长的季节”进入剧集详情，核对续播 S01E02 进度、季 chips 与剧集行（含 S01E02 看到 49%）、切换到第 2 季显示对应单集；返回后核对最近浏览。截图（含 `media-detail-light.png`、`media-detail-stills-light.png`、`still-viewer-light.png`、`media-detail-series-light.png`、`media-detail-series-episodes-light.png`、`search-results-light.png`）位于 `apps/client/build/ios-home-preview-v3/`。
- **未验证/留待后续**：真实 Emby/Jellyfin/Plex 详情字段、真实剧照图片加载与缓存、真实播放进度写回；详情页深色主题与极端动态字号/长文本截图；iOS 播放页与手势（待下一批）；真机侧载与 VoiceOver 实机朗读。

### 单集详情页 VidHub 风格重做（2026-12-18）

- 范围：按用户提供的 VidHub 单集详情截图重做电影/单集详情页；**剧集详情暂保持原布局**，待后续单独确认。
- 视觉与主题：跟随应用浅/深色主题；深色模式严格使用截图的炭灰视觉（背景 `#333333`、顶部 `#3A3A3A`、标签白/次级灰、黄色星标、浅灰胶囊播放按钮 `#D9D9DB` + 深色文字、细描边圆角信息卡、浅色半透明更多菜单）；浅色模式沿用应用暖色/金色令牌。顶部返回/更多为悬浮圆形按钮，滚动时顶部渐变过渡，不再出现硬边或内容压住状态栏。
- 页面结构（单集，自上而下）：
  - 顶部 Hero：全宽 16:9 背景图（无缓存图时深色为纯炭灰/浅色为页面底色）、标题居中大号加粗；无品牌行与信息 chips。
  - 元数据：`★ 评分 | 日期/年份 | 类型,类型 | 分级描边标签`；第二行 `时长 · 文件大小 · 分辨率 编码`（时长格式如 `1小时 48分钟`）。
  - 全宽圆角胶囊主按钮（保持“播放 / 继续播放 / 重新播放”进度语义）；下方爱心（收藏）与旗帜（想看）图标，接入共享 `setFavorite` / `VideoPreferencesRepository.setWatchlist` 并刷新状态与提示。
  - 简介无标题直接展示，默认 3 行省略，点击可展开/收起。
  - 演职人员：横向 2:3 圆角人物卡，姓名 + 角色/职务，无图片时灰色占位；保留主创与演员顺序。
  - 剧照：新增横向 16:9 剧照条（标题“剧照”+ 张数），点击进入全屏黑底查看器（翻页、页码、标题、圆点、关闭）。
  - 风格：横向描边胶囊类型标签。
  - 外部评分与相关影片：当前共享数据无对应字段，按用户确认**先留空隐藏**。
  - 音视频字幕信息：横向圆角描边卡片，按 `MediaStreams` 展示视频（标题/内嵌标题/语言/编码/配置文件/等级/分辨率/宽高比/帧率/比特率/视频范围/位深/像素格式/参考帧）、音频（标题/内嵌标题/语言/编码/声道布局/声道数/采样率/配置文件/比特率/默认）与字幕（标题/语言/编码/默认/强制/外部）；缺失字段逐项隐藏，无任何流时不显示该区块。
  - 底部文件信息卡：文件名 + 时长/大小/分辨率/编码一行。
  - 右上角“更多”菜单：按用户确认本期仅“标记为已观看 / 标记为未观看 / 分享”，不显示下载；标记已观看/未观看走共享 `EmbyConnectionRepository.markPlayed` 并刷新本页进度与提示；分享通过新增原生 `reelnest/share` 通道（`AppDelegate.swift` 的 `UIActivityViewController`）打开系统分享面板，Dart 侧为 `PlatformShareTextService` / `shareTextServiceProvider`，测试可注入替身。
- 共享数据扩展：
  - `EmbyDetail` 新增 `streams`（`EmbyMediaStream`，仅展示字段，不保存 DeliveryUrl/URL/认证信息）、`mediaFileName`（从选中 `MediaSource.Name` 安全取文件名，拒绝 URL）与 `ratings`（`EmbyRating`，来源 + 数值 + 是否百分比）；旧缓存 JSON 缺少这些字段时按空兼容。Plex 映射同时根据 `rating`/`audienceRating` 与 `ratingImage`/`audienceRatingImage` 生成来源评分。
  - 新增 `iosDetailActionsProvider` 封装已观看/收藏/想看共享写入，便于测试替身。
- 单集详情后续微调（同批，2026-12-18）：
  - 播放按钮改为进度胶囊：胶囊底色 + 左侧按播放进度比例填充高亮（`ios-detail-play-progress` 可测），有播放进度时下方显示 `上次播放到: mm:ss`；播放/继续/重新播放与点击待接入提示保持不变。
  - 收藏/想看图标缩小为 20pt、更紧凑间距；演职人员头像改为 68×68 圆角正方形卡片，姓名/角色字号收紧；“演职人员/剧照/风格/音视频字幕信息”等标题由 20pt 降到 17.5pt，区块间距略收紧，更贴近 VidHub 比例。
  - 简介下方新增各平台评分行：支持 IMDb、Trakt/紫色对勾、番茄/爆米花、TMDB、豆瓣等来源徽标与数值（百分比来源显示 `%`）；数据来自详情 `Ratings`/Plex 映射，并以本机 TMDB 元数据评分补位；没有评分或来源不支持时整行隐藏，不伪造数据。当前不接入第三方在线评分抓取，真实服务器/第三方评分覆盖需后续确认数据源。

### 真实 Emby 联调记录（2026-12-18）

- 环境：用户提供的真实 Emby 4.10.1.0（HTTPS 可达、证书有效），测试账号为非管理员普通用户；仅在临时测试配置中使用凭据，未写入仓库、文档、日志或名称；测试结束从模拟器移除临时来源并清理本地临时文件。
- 范围：限定同步“动画电影”库（868 项），在模拟器中通过真实 `EmbyConnectionRepository` 连接、同步索引、使用搜索打开并核对真实单集详情（浅色/深色），检查真实背景图、演员头像、多音轨/多字幕流、文件信息、播放进度与缺省字段；只读访问，未点击收藏/想看/已观看写回。
- 真实数据核对样本：
  - `阿基拉`：2 张真实 backdrop、长简介（297 字）、4K HEVC HDR10 视频（3840×2076）、多条音频（含日语 TRUEHD 5.1）、演员头像部分有图/部分无图；页面正确显示背景图、3 行简介省略、演员占位、剧照与真实媒体流字段。
  - `101忠狗`：对应参考截图的影片；Emby 中无 backdrop/poster、无 `Ratings`/`CriticRating`，有已保存进度 `08:08`、3 条音频（含原盘台配/粤配标题）、3 条字幕（含外部 SRT）、`MediaSource.Name` 不带扩展名（`101忠狗 (1961) - 1080p` + `Container=mkv`）；页面显示 `1961/1/25`、`继续播放` + 进度条 + `上次播放到: 08:08`、文件名补 `.mkv`，评分行与剧照区按数据缺失隐藏，演职人员头像按服务端实际图片加载。
- 根据真实效果修正：
  1. 真实库名“动画电影”会被共享展示分类为 `anime`，原先 `_isSeries` 将 `HomeVideoPolicy.seriesTypes`（含 anime）全部当剧集，导致动画电影误用旧剧集详情布局；改为按真实条目层级/类型（`item.isSeries`、`type == tvShow/episode`）判断详情页是否剧集。
  2. `PremiereDate` 为 UTC 时间，日期显示改为转本地时区，`101忠狗` 正确显示 `1961/1/25`（此前会差一天）。
  3. `MediaSource.Name` 缺少扩展名时，底部文件名按 `Container` 补全（如 `.mkv`）。
  4. 语言标签补充 `zhs`/`zht`（简体中文/繁体中文）；浅色模式 Hero 渐变降低透明度，使真实背景图可见且片名保持可读。
- 验证：真实联调临时集成测试在模拟器通过并输出真实截图（`real-akira-light.png`、`real-akira-cast-light.png`、`real-akira-stills-light.png`、`real-akira-info-light.png`、`real-101-light.png`、`real-akira-dark.png`，均位于 `apps/client/build/ios-home-preview-v3/`）；`flutter analyze --fatal-infos` 无问题；全量 `flutter test` 1627 通过、48 跳过、0 失败。
- 真实数据限制：该 Emby 服务器未返回平台评分（`Ratings`/`CriticRating` 为空），评分行按约定隐藏；`101忠狗` 在服务端无任何图片，因此 Hero 为纯色占位，未使用外部抓取图；未验证写回类操作（收藏/想看/已观看）在双向同步下的真实服务端效果。
- 验证：
  - `flutter analyze --fatal-infos` 无问题。
  - iOS 单测 `test/ios_home_test.dart test/ios_shell_test.dart`：22 项通过（新增单集视频布局/元数据/收藏想看/剧照查看器/更多菜单仅三项/分享调用/音视频卡片/文件卡/缺失区块隐藏/深色炭灰配色/动画电影分类与扩展名回归）；动态主题批次后为 23 项；无字海报批次后为 25 项；Logo 叠加批次后为 26 项；首页轮播批次后为 27 项；平台评分批次后 iOS 单测共 31 项（ios_home + ios_shell 29 项 + ratings_test 2 项）。
  - 共享 `test/emby_detail_test.dart`：补充媒体流解析、文件名脱敏与缓存回归，全部通过。
  - 全量 `flutter test`：1627 通过、48 跳过、0 失败（桌面端无回退）。
  - `flutter build ios --simulator --debug` 成功（Xcode build 23.4s，含原生分享通道）。
  - 模拟器（iPhone 18 Pro / iOS 27.2）`integration_test/ios_home_preview_test.dart` 通过：单集浅色首屏、演职/剧照、剧照全屏查看器、音视频信息/文件卡、更多菜单与已观看提示、深色炭灰详情、搜索进入剧集详情等截图；截图位于 `apps/client/build/ios-home-preview-v3/`（`media-detail-light.png`、`media-detail-dark.png`、`media-detail-stills-light.png`、`media-detail-info-light.png`、`media-detail-more-light.png`、`still-viewer-light.png` 等）。
- 未验证/留待后续：真实服务器返回的 `MediaStreams` / 多人海报图 / 真实背景图加载；相关影片与外部评分后续接入；剧集详情重做；原生系统分享面板未在模拟器实际展开截图（原生 `reelnest/share` 通道随模拟器构建编译通过，Dart 侧调用由单测覆盖）；iOS 播放页与手势；真机侧载与 VoiceOver。

### 动态配色、全幅磨砂 Hero 与 Emby RemoteImages 补图（2026-12-19）

- 用户确认方向：单集详情页改为跟随当前主图明暗/色调的动态主题（不再固定跟随应用浅/深色）；主图优先本地 Primary 海报 → 本地 Backdrop → Emby `RemoteImages` 补图并缓存；无主图/提取失败时回退原应用浅/深色主题；本轮只改单集电影详情。
- 界面调整：
  - Hero 使用约 2:3 主图铺满宽度，高度 `min(width × 1.46, height × 0.70)`，主图向下延伸到片名、元数据、播放进度胶囊与收藏/想看按钮之后；按反馈将磨砂模糊层收紧到主图最下方约 20%（`ShaderMask` 0.80→0.99 渐隐），片名/元数据区域只保留以背景色为主的渐进淡出遮罩保证可读，整张主图上半部保持清晰，再在下部过渡到纯动态背景色。
  - 从 48px 缩略图提取平均色与环境明暗：暗图使用贴近海报主色的彩色动态背景（亮度取平均色 HSL 亮度 +0.06，clamp 0.27–0.44，避免把高饱和红海报压成近黑酒红）+ 白色中性文字 + 白色半透明胶囊与浅色磨砂圆按钮（深色图标）；亮图使用浅色 tinted 背景 + 深色中性文字 + 白色胶囊；状态栏图标根据顶部图片亮度切换，滚动后按当前背景明暗切换，顶部随滚动出现背景色渐变 scrim 并隐藏后方内容。
  - 仅背景/磨砂层/卡片 tint 使用图片环境色；标题/正文保持中性白或近黑不染彩色；播放胶囊统一白色半透明 + 深色文字；收藏/想看使用与背景对比的描边图标；卡片、风格标签、文件卡使用半透明同色系表面。
- 实现：
  - 新增 `ios_detail_artwork_providers.dart`：`iosMovieArtworkProvider` 按本地海报/本地背景图/Emby RemoteImages 解析主图字节并计算 `IosAmbientPalette`（`background`、`average`、`isDark`、`topIsDark`）；仅当本地无海报/背景图时请求 Emby `RemoteImages`。
  - `EmbyRemoteImage` 仅保留展示字段与 HTTPS URL；远程图片下载仅允许 `https`、无 userinfo、主机限制在 `image.tmdb.org` / `image.themoviedb.org` / `assets.fanart.tv` / `fanart.tv`，禁止重定向，校验 `image/*`，上限 8MB、超时 15/20 秒；内存 LRU + `managedCache/ios-remote-artwork/<sha256>.img` 磁盘缓存；失败返回 null 回退主题色。
  - 共享接口新增 `RemoteMediaClient.remoteImages`、`EmbyClient.remoteImages`（`GET /Items/{id}/RemoteImages`）与 `EmbyConnectionRepository.remoteImages`，Plex 返回空列表。
- 验证：
  - 真实 Emby 联调（仍限定“动画电影”库，临时凭据/测试文件与模拟器连接已清理）：`101忠狗` 本地无图，自动经 Emby RemoteImages 获取 TMDB 主海报并缓存后显示全幅 Hero 与浅色动态背景，状态栏/按钮/文字对比正确；`阿基拉` 使用本地 Primary 海报（白蓝海报）得到浅蓝灰动态主题；滚动后状态栏图标与顶部 scrim 正确切换。
  - `flutter analyze --fatal-infos` 无问题；iOS 单测 23 项通过（新增动态背景/主图/状态栏回归）；全量 `flutter test`：1628 通过、48 跳过、0 失败。
  - 截图：`apps/client/build/ios-home-preview-v3/real-101-ambient-light.png`、`real-101-ambient-cast.png`、`real-akira-ambient-light.png`、`real-akira-ambient-cast.png`。
- 未处理/后续：平台评分仍缺外部数据源，继续隐藏；`阿基拉` VidHub 截图的红色海报来自外部不同海报素材，Emby 本地 Primary 是白蓝海报，因此动态主色为浅蓝灰而非红色；剧集详情待后续重做；写回类操作未在真实服务端验证。

### 详情页无字海报选择与封面兜底（2026-12-19）

- 对齐 VidHub 的详情海报策略：详情 Hero 优先使用无语言文字海报；海报墙封面不变；仅在无字海报不可用或没有候选时回退到海报墙封面；TMDB 用户 Key 来源留到后续刮削/设置批次。
- 实现：
  - `ios_detail_artwork_providers.dart` 拆成 `iosMovieRemoteArtworkProvider`（Emby RemoteImages 无字海报）与 `iosMovieCoverArtworkProvider`（本地 Emby Primary 封面回退）；页面先显示封面，RemoteImages 解析成功后替换主图并重算动态配色。
  - 新增通用候选模型 `IosDetailPosterCandidate` 与选择函数 `selectTextlessPoster`：`Type=Primary`、语言为空/null/xx、竖版（height > width）、按 URL 去重、过滤异常评分（>100 视为无效）、排序 `score → votes → 像素面积 → URL`；未来 TMDB source 可直接复用。
  - 回退链：Emby `RemoteImages` textless（HTTPS 主机白名单、`_downloadRemoteImage` 磁盘/内存缓存、palette 提取）→ 海报墙封面（本地 Emby Primary）；不再用本地 Backdrop 作为详情主图；无封面时回退应用主题占位。
  - 复用现有 `EmbyRemoteImage` / `EmbyClient.remoteImages` / `EmbyConnectionRepository.remoteImages` / 远程图片缓存与 `_extractPalette`，不涉及 TMDB API Key 或设置页改动。
- 真实 Emby 验证（临时测试/凭据/模拟器来源已清理）：
  - 101忠狗：Emby RemoteImages 选中无字海报 `assets.fanart.tv/fanart/101-dalmatians-58a71fa53cd7f.jpg`（Language=null，score 14），与 VidHub 详情页背景一致；动态配色为浅蓝灰。
  - 阿基拉：Emby RemoteImages 选中 `image.tmdb.org/t/p/original/12fohRqoWKmgSXqIEpbjZcBp1tj.jpg`（Language=null，score 2.542，红底无字海报），动态配色变为深红；与 VidHub 红底效果一致，白色笔刷 Logo 叠加留待 Logo 步骤。
  - 离线/接口失败/无 textless 候选时由 `iosMovieCoverArtworkProvider` 回退本地 Emby Primary（海报墙封面）；无本地封面则保持应用主题占位。
- 验证：`flutter analyze --fatal-infos` 无问题；iOS 单测新增选择器过滤/排序与封面回退用例；模拟器合成预览测试通过；全量 `flutter test` 1630 通过、48 跳过、0 失败；截图 `apps/client/build/ios-home-preview-v3/real-101-textless.png`、`real-akira-textless.png`。
- 未处理/后续：Logo 叠加；TMDB 用户 Key source（在 RemoteImages 不可用/无候选时作为第二层）；平台评分数据源；剧集详情。

### 详情页本地 Logo 叠加（2026-12-19）

- 对齐 VidHub：有合适 Logo 时替换 Hero 文字标题，无 Logo 时继续显示中文文字标题（101忠狗保持文字标题，阿基拉使用本地白色/红色笔刷 Logo）。
- 实现：
  - `EmbyDetail` 增加 `hasLogo`（解析 `ImageTags['Logo']`，旧缓存缺省 false 兼容）；`RemoteMediaClient`/`EmbyClient`/`EmbyConnectionRepository` 新增本地 Logo 获取（`GET /Items/{id}/Images/Logo`，Plex 返回 null）。
  - 新增 `iosMovieLogoProvider`：仅当 `detail.hasLogo == true` 时读取 Emby 本地 Logo（内存 LRU 缓存，限制 4MB），失败/超时返回 null。
  - 标题区域用 `KeyedSubtree('ios-detail-title')` + `Semantics(label: 片名)`，Logo 存在时显示透明 Logo（`ios-detail-logo`，最大 190×88，`BoxFit.contain`，加载失败回退文字标题）；无 Logo 时保持原文字标题样式。不改变无标题布局的其它区域。
- 验证：
  - 真实 Emby：阿基拉本地 `/Items/2183/Images/Logo` 返回白色/红色笔刷 Logo，Hero 正确叠加并与红底无字海报匹配；101忠狗本地 Logo 接口 404，继续显示“101忠狗”文字标题。
  - `flutter analyze --fatal-infos` 无问题；iOS 单测新增 Logo 叠加/文字回退与 `hasLogo` 解析用例，iOS 单测共 26 项通过；模拟器合成预览测试通过；全量 `flutter test` 1631 通过、48 跳过、0 失败。
  - 截图：`apps/client/build/ios-home-preview-v3/real-akira-logo-small.png`、`real-101-text-title.png`（Logo 按反馈缩小到 190×88 并下移，避免遮住阿基拉人物头部）。
- 未处理/后续：TMDB 用户 Key 图片 source（RemoteImages 失败/无候选时的第二层）；平台评分数据源；剧集详情；本轮 Logo 仅用 Emby 本地 Logo，不读取 RemoteImages Logo，也改为后续 TMDB 刮削设置批次再扩展。

### 首页轮播 Hero 复用动态主图与 Logo（2026-12-19）

- 按用户要求，首页 Hero 轮播与详情页统一主图规则：
  - `_IosHomeHeroSlide` 改为 `ConsumerWidget`，每张轮播使用 `iosMovieRemoteArtworkProvider`（Emby RemoteImages 无字海报）→ `iosMovieCoverArtworkProvider`（海报墙封面）的回退链，不再固定使用本地 Backdrop；Hero 高度与 2:3 海报比例匹配，主图完整铺满。
  - 使用同一 `IosAmbientPalette` 计算前景色、标题/元数据/简介/圆点颜色与渐变叠加，底部淡入动态底色；无主图时回退原暗色渐变。
  - 首页整页背景升级为 VidHub 风格：当前轮播无字海报经大半径高斯模糊后铺满全屏，叠加动态底色渐变（Hero 下方先保持主色、再淡入模糊背景），内容行/标题/卡片/提示直接叠在其上；整个首页子树通过动态 `IosPalette` 覆盖主题，切页时交叉淡入；顶部轮播切换加载新图期间保留上一张背景避免闪烁。
  - 首页根据当前轮播页读取主图调色板，状态栏图标与顶部媒体库胶囊/搜索按钮按顶部图片明暗切换（白字/暗字与对应 scrim），切页时同步更新。
  - 底部 Dock 通过 `iosHomeAmbientProvider` 跟随首页动态调色板：浅色背景使用浅色玻璃+深色图标/文字，深色背景使用深色玻璃+白色图标/文字，选中胶囊与收起后的首页圆形按钮同步适配；其它 Tab 保持原主题。
  - 轮播标题复用本地 Logo 叠加（`iosMovieLogoProvider`，有 Emby 本地 Logo 时显示，否则显示文字标题）；Logo 尺寸统一缩小为 `160×72`（同时应用于详情页，较上一版 190×88 更小）。新增 Logo 对比度分析（`iosLogoContrasts`，基于 Logo 不透明像素亮度与环境背景对比），亮背景上的浅色 Logo 或低对比 Logo 自动回退文字标题；Logo 空结果增加会话级负缓存，避免反复请求 404。
  - 内容/背景自测截图：`real-home-ambient-top.png`、`real-home-ambient-rails.png`、`real-home-ambient-slide2.png`（安昂传奇、奇幻变身大冒险、穿靴子的猫2 等真实轮播）。
- 验证：
  - 真实 Emby：首页 Hero 轮播显示无字海报 + 本地 Logo/文字标题（低对比 Logo 自动回退文字）+ 全页模糊动态背景 + 动态顶栏/Dock；阿基拉详情页 Logo 缩小后人物头部更完整。
  - 截图：`apps/client/build/ios-home-preview-v3/real-home-ambient-top.png`、`real-home-ambient-rails.png`、`real-home-ambient-slide2.png`、`real-akira-logo-smaller.png`。
  - `flutter analyze --fatal-infos` 无问题；iOS 单测新增首页 Hero 主图/Logo/动态主题用例，iOS 单测共 27 项通过；模拟器合成预览测试通过；全量 `flutter test` 1632 通过、48 跳过、0 失败（首页整页模糊背景/Dock 调整后重跑）。
- 未处理/后续：TMDB 用户 Key 图片 source、平台评分、剧集详情、播放页。

### 首页 Hero 与继续观看间距收紧（2026-12-19）

- 按反馈对比 VidHub 首页，收紧 Hero 圆点到下一分区标题之间的空白：
  - `IosHomeHeroSlide` 内容底部间距由 26pt 收紧到 8pt，圆点与文字块整体下移；
  - `iosHomeHeroHeight` 的首个分区标题块同步改为 `top 4 + title + bottom 12`，Hero 高度自动增加以保持首屏 continue-watching 卡片底部与 Dock 的 10pt 间距不变；
  - `IosHomeRailHeader` 增加 `topPadding` 参数：首个可见分区标题顶部 4pt，其余分区保持 20pt。
- 验证：`flutter analyze --fatal-infos` 无问题；首屏布局单测通过；真实 Emby 截图 `apps/client/build/ios-home-preview-v3/real-home-spacing.png` 显示圆点与“继续观看”间距明显收紧且卡片仍完整位于 Dock 上方；全量 `flutter test` 1632 通过、48 跳过、0 失败。

### 平台评分接入（MDBList + 用户自有 Key，2026-12-20）

- 方案：采用 MDBList 作为单一聚合数据源，一次查询返回 IMDb / Trakt / Rotten Tomatoes 影评人（番茄）/ 观众（爆米花）；只展示四项，其余来源忽略；缺失项逐项隐藏，全部为空整行隐藏。Key 使用用户自有 MDBList API Key，存 iOS Keychain，不内置共享开发者 Key。
- 实现（`lib/features/ratings/`）：
  - `domain/media_rating.dart`：`MediaRating` / `MediaRatings` / `MediaRatingsQuery`（mediaType + tmdbId/imdbId）。
  - `data/mdblist_client.dart`：`RatingsClient` 接口 + `MdblistClient`；`GET /{provider}/{movie|show}/{id}/?apikey=...`，按 TMDB ID 优先、IMDb ID 回退；解析 `ratings` 数组的 `imdb` / `trakt` / `tomatoes` / `popcorn`，规范化 10 分制与百分比；`GET /user` 校验 Key；8 秒级超时、512KB 上限、HTTPS 校验、拦截跳转、401/403/404/429/5xx 分类提示；Key 不进日志/错误消息。
  - `data/ratings_settings_repository.dart`：Keychain 凭据存储（key `io.github.user829304.reelnest.mdblist.api-key`），保存/清除/格式校验。
  - `data/ratings_cache_repository.dart` + `ratings_service.dart`：复用现有 SQLite `player_preferences` KV（无 schema 变更），缓存键 `ratings.mdblist.v1.<type>.<tmdb|imdb>:<id>`，TTL 24 小时；无 Key 不发请求并返回 null；刷新失败回退陈旧缓存；请求成功但无评分时缓存空结果避免重复请求。
  - `application/ratings_providers.dart`：`ratingsSettingsRepositoryProvider`、`ratingsCredentialProvider`、`ratingsClientProvider`、`ratingsServiceProvider`、`mediaRatingsProvider`（无 ID/无 Key 返回 null，Key 变更时自动重查）。
- UI：
  - 共享 `IosRatingsRow`（`ios_rating_row.dart`）从详情页抽出，保留原有 IMDb/Trakt/番茄/爆米花/TMDB/豆瓣徽标样式与百分比显示；详情页优先使用外部评分，外部为空时继续使用 Emby `Ratings` / 本地 TMDB 评分回退。
  - 首页 Hero 轮播在简介与圆点之间加入评分行；按当前主图动态前景色显示；只按 `IndexedMedia.remote.tmdbId` 查询，无 ID 隐藏。
  - iOS `我的` 页新增“评分”分组（`IosRatingsSettingsSection`）：显示已配置/未配置状态、MDBList API Key 输入、保存并测试（先校验成功再保存）、测试连接、清除；保存/清除后刷新评分 Provider；附 MDBList 署名说明；不写入日志。
- 验证：
  - `test/ratings_test.dart`：本地 HttpServer 测试四平台解析/顺序/百分比/投票数、Key 校验无效 `RatingsFailure`；RatingsService 无 Key 不请求、24h TTL 缓存命中、过期失败回退陈旧缓存、重新抓取、清除 Key 后返回 null。
  - `test/ios_home_test.dart`：验证首页 Hero 与详情页共用外部评分 Provider 显示四项评分；`test/ios_shell_test.dart`：设置页 Key 保存并测试、状态切换、清除。
  - 模拟器合成数据截图已重新生成（首页 Hero 与详情页评分行）；无真实 MDBList Key，**尚未对真实 MDBList API 进行联网验证**，真实 Emby 样本（101忠狗 IMDb 7.3/Trakt 7.5/番茄 98%/爆米花 76%，阿基拉 8.0/8.1/91%/90%）需用户提供 Key 后补验。
  - 全量 `flutter test`：1636 通过、48 跳过、0 失败（评分接入批次）。
  - 评分徽标微调（对照用户提供的 VidHub 截图收紧）：`IosRatingsRow` 项间距 16→14、行间距 6；IMDb/TMDB/豆瓣徽标高 17→12、水平内边距 3、字号 9.5/8.5；Trakt 圆标 12、对勾 7.5；番茄/爆米花 emoji 15→12；徽标与数值间距 4，数值字号 13/w600；详情页与首页 Hero 共用同一行组件。`flutter analyze --fatal-infos` 无问题；相关单测 31 项通过；全量 `flutter test`：1636 通过、48 跳过、0 失败；模拟器合成数据截图 `build/ios-home-preview-v3/home-content-light-top-compact-ratings.png`、`media-detail-light-compact-ratings.png` 与同目录 `media-detail-dark.png` 已核对。
- 未处理/后续：真实 MDBList Key 联调与归属署名页面复核；首页批量请求优化（当前按条目单次请求 + 24h 缓存，轮播按需加载）；剧集详情与播放页。

### 剧集作品详情与统一入口（2026-12-20）

- 用户确认：剧集没有单集详情入口；作品 → 季 → 集是一棵树，所有入口都收敛到同一个作品详情页，在作品详情内点剧集只切换当前集信息，不增加路由栈。
- 入口收敛：
  - 新增 `iosWorkDetailLocation(HomeVideo)`：单集卡片/继续观看条目规范化到父作品路径并附带 `episode`、`season` 查询参数；保留 `iosMediaPreviewLocation` 兼容测试/旧地址；首页、最近、搜索统一使用新 helper。
  - `iosDetailRootProvider` 返回 `IosDetailResolution`：单集必须解析父作品；父作品缺失或不可用时显示“所属作品不可用/重试”页，绝不回退成单集详情。
  - `IosMediaDetailPage` 改为电影/剧集作品分发器，接收路由 `initialSeasonNumber`/`initialEpisodeId`；仍记录最近浏览；电影继续渲染现有 `IosMovieDetailPage`。
- 数据层：
  - 新增 `lib/api/emby/emby_season.dart`：`EmbySeason`（服务端季 ID/季号/简介/日期/图片标记）与 `EmbySimilarItem`（相关影片最小展示字段）；均不保存路径或 URL。
  - `RemoteMediaClient`、`EmbyClient`、`EmbyConnectionRepository` 新增 `seasons`（`GET /Shows/{id}/Seasons`，Jellyfin 兼容查询）和 `similar`（`GET /Items/{id}/Similar`）；Plex 返回空列表；全部失败时静默回退/隐藏。
  - `EmbyClient.detail` 请求补充 `PremiereDate,EndDate,Networks,ProductionYear`；剧集分页请求补充 `Overview,SeriesId,SeriesName,BackdropImageTags,MediaSources,ProviderIds,PremiereDate`，旧缓存缺字段时按空兼容。
  - 新增 `iosSeriesSeasonsProvider`（本地季统计 + 服务端季元数据合并，失败回退本地季）、`iosRelatedProvider`、`iosSeasonRemoteArtworkProvider`/`iosSeasonCoverArtworkProvider`/`iosSeasonLogoProvider`（季主图/Logo 沿无字海报选择器，缺省回退系列主图/Logo）。
  - 当前选集详情复用 `embyDetailProvider(episode)`，驱动简介、时长/大小/分辨率/编码、音视频/字幕流与文件名；外部评分使用 `mediaType: 'show'`，并用 TMDB 剧集评分补位。
- 共享组件与 UI：
  - `IosMovieDetailPage` 的配色/顶部栏/元数据行/播放图标按钮/Label/演员条/风格/音视频卡/文件卡/更多菜单及日期/时长/评分 helper 公开放供电影与剧集共用；电影页顶部栏 scrim 改为 `IgnorePointer`，避免透明区域拦截内容点击。
  - 新增 `IosSeriesDetailPage`：全幅动态 Hero（当前季主图→系列主图→封面回退、模糊渐隐、Logo 对比度回退）、标题/评分日期类型/`共 N 季 · 时长 · 大小 · 分辨率编码`、继续播放胶囊（无进度/继续/重播 + 上次播放到）、收藏/想看、当前集简介加粗前缀 `「作品 · 第X季 · 第Y集」`（无当前集简介回退季/系列简介）、平台评分行、`第X季 ˅` 锚定玻璃菜单（勾选当前季）、`查看全部` 两列网格页（点选回写当前集并返回）、每 10 集分段胶囊与横向剧集条（16:9 缩略图、已看勾选、底部进度线、选中白描边、`1. 标题`）、演职人员、风格、相关影片海报条、当前集音视频字幕卡与文件卡。
  - 切换季重置当前集；在作品页内点击剧集/分段/查看全部只更新选中集状态，不 push 新详情页；更多菜单继续为已观看/未观看/分享（作用于当前集）；剧集页保留共享剧照条与全屏查看器，电影页保持原样。
- 验证：
  - `flutter analyze --fatal-infos` 无问题。
  - `test/ios_home_test.dart` 23 项通过（新增/重写：剧集作品详情季/集切换与当前集音视频文件卡、从单集卡片进入父作品并选中对应集、父作品缺失不出现单集页、12 集分段与查看全部网格）；`test/ios_shell_test.dart`、`test/ratings_test.dart` 与 iOS 相关单测 34 项通过。
  - `test/emby_detail_test.dart` + `test/emby_browse_test.dart` 36 项通过（新增季/相关影片请求解析、详情日期/电视网字段、剧集分页字段断言）。
  - 全量 `flutter test`：1640 通过、48 跳过、0 失败。
  - `integration_test/ios_home_preview_test.dart` 在 iPhone 18 Pro（iOS 27.2）模拟器通过，并截取截图 `apps/client/build/ios-home-preview-v3/media-detail-series-light.png`、`media-detail-series-episodes-light.png`、`media-detail-series-season-menu-light.png`、`media-detail-series-season2-light.png`、`media-detail-series-all-light.png`、`media-detail-series-related-light.png`；查看核对 Hero/元数据/播放胶囊/简介/评分/季菜单/选中剧集/演员/风格/相关影片/音视频卡布局。
  - 自动化截图使用合成数据（季图未命中服务端时回退系列图；相关影片为模拟条目），验证了组件与交互，不代表真实 Emby 的季接口/相关接口已联调。
- 剧照补回与真实 Emby 联调（2026-12-20）：
  - 修复：剧集作品页最初沿 VidHub 截图省略了独立“剧照”区，按用户追问补回；复用共享 `IosDetailStillStrip`/`IosDetailStillViewer`，位于 `演职人员` 后、`风格` 前，支持真实 backdrop 横幅与全屏查看（计数/圆点/关闭）。
  - 当集剧照：剧集页剧照优先读取当前选中集 `episodeDetail.backdropCount`/`episodeDetail.itemId`；当前集没有独立 backdrop 时回退系列/作品剧照。切换剧集时剧照条按 `itemId` 重建（重置横向滚动位置）、张数/查看器同步切换；`test/ios_home_test.dart` 新增用例验证“第1集回退作品 2 张 → 第2集切为当集 1 张并打开 1/1 查看器 → 切回第1集恢复作品 2 张”。
  - 真实剧集无本地剧集缩略图时（`Emby` 剧集 `ImageTags` 为空），剧集卡片与“查看全部”网格回退到当前季/系列主图；避免显示空白占位。
  - 跨季默认续播：新增 `iosSeriesResumeProvider`，从本地播放状态跨季优先选最近/进度最大的在播剧集；真实账号验证默认落在第2季第16集（`上次播放到: 21:19`，服务器未返回 `LastPlayedDate` 时按最大在播进度选取；Emby Resume 接口顺序未接入，因此与 VidHub 截图的第4季第18集/17:07 不同）。
  - 真实 Emby 4.10.1.0 模拟器实机验证（iPhone 18 Pro / iOS 27.2）：限选“国产剧”库（539 剧集/19173 集），打开《爱情公寓》（ID 32114，TMDB 68809/IMDb tt1862521，5 季 124 集）；实测剧集详情排序、季列表（5 季含真实季 ID/季主图/季简介）、当前季主图切换、在线/本地剧照 1 张、演员真实头像、相关影片 Similar 接口返回 12 项并显示真实海报/评分、当前集音视频卡与真实文件 `爱情公寓 - S01E02 - 第 2 集.mp4` / `47分钟 1.57 GB 4K HEVC`、`查看全部` 第1季 20 集网格、季菜单切换与选择第1季第2集更新简介/文件/主图。
  - 真实 Emby 截图（已保存至 `apps/client/build/ios-home-preview-v3/`）：`real-series-light.png`、`real-series-episodes-light.png`、`real-series-season-menu-light.png`、`real-series-season1-light.png`、`real-series-episode2-light.png`、`real-series-all-light.png`、`real-series-stills-light.png`、`real-series-still-viewer-light.png`、`real-series-related-light.png`、`real-series-file-light.png`。
  - 真实联调用临时 `integration_test/_real_emby_preview_test.dart` 与 `/tmp/reelnest_emby_defines.json` 已在完成后删除，仓库内无凭据残留；`flutter analyze --fatal-infos` 无问题；`test/ios_home_test.dart` 24 项通过（含当集剧照/作品回退用例）；合成模拟器 `integration_test/ios_home_preview_test.dart` 通过（含剧集剧照/查看器/相关影片截图步骤）；全量 `flutter test`：1641 通过、48 跳过、0 失败。
  - 未处理/后续：Emby `/Items/Resume` 顺序对齐 VidHub 续播默认集；真实 Jellyfin/Plex 季/相关接口；真实 MDBList `show` 评分；剧集页深色模拟器截图/真机；播放器页面接入后替换“即将接入”提示。


### 多分卷电影详情（2026-12-20）

- 方案确认：电影作品仍然只有一个详情页；`CD1/CD2`、`Pt1/Pt2`、`上/下` 等分卷作为作品内顺序选择的“分卷”，不是独立作品；单文件电影保持原布局。
- 数据层：
  - 新增 `lib/features/home/application/ios_movie_work.dart`：`IosMoviePiece`、`IosMovieWork`、`parseIosMoviePartTitle`、`buildIosMovieWork`、`iosMovieGroupProvider`；支持 `CD/Disc/Disk`、`Part/Pt`（数字及 one–ten）、`上/中/下`、`第N部/卷/篇/部分` 后缀；解析基础片名/卷号/显示标签，普通标题不解析。
  - 归组规则：仅同来源同类型 Movie、归一化基础片名一致、年份不冲突、TMDB ID 不冲突时合并；分卷序号重复视为歧义不合并；`SourceRepository.topLevelMovies` 只读取当前来源顶层电影，不扫描剧集；失败/缺索引回退单电影。
  - 当前 `EmbyDetail` 只保留单个选中 MediaSource，本轮多分卷实现覆盖索引中独立的 CD1/CD2/Pt1/Pt2 电影条目；同一 Emby 条目内 MediaSources 的版本/分卷选择与真实服务端归组样本实机验证列为后续。
- 详情 UI 与交互（`IosMovieDetailPage`）：
  - 电影详情先把入口条目解析为 `IosMovieWork`（根作品 + 有序分卷）；标题使用去掉分卷后缀的基础片名（如“大电影 - CD1/CD2”显示为“大电影”）。
  - 多分卷时在简介/评分后、演职人员前显示“分卷 · 共 N 部”横向卡片条：16:9 缩略图优先分卷本地图片、否则回退作品主图；当前分卷白描边、已看完右上角勾选、底部进度线、标题显示 `CD1/CD2/Pt1/...`；点击分卷只更新当前分卷状态，不新增路由页。
  - 默认分卷：入口条目本身是分卷时优先该分卷；否则按最近播放/最大在播进度选分卷，其次第一部未看完分卷，再不行从第一部开始（全部看完用于重播）。
  - 顶部元数据多分卷显示 `共 N 部 · 总时长 · 总大小 · 分辨率 编码`（总时长/大小汇总各分卷索引元数据，缺失时回退当前分卷详情）；播放胶囊用当前分卷进度，副标题显示 `上次播放到: CD2 12:00`；播放/重新播放按当前分卷状态。
  - 当前分卷详情用于音视频/字幕卡、文件卡（如 `大电影 - CD2.mkv` 与分卷技术行）；剧照优先选中分卷 backdrop，否则回退作品剧照；演职人员/风格/简介/评分/相关影片保持作品级。
  - 收藏、想看、更多菜单“标记为已观看/未观看”对全部分卷生效（按作品整体）；单集电影仍只调用一次根条目；分享使用作品标题。
- 验证：
  - 新增 `test/ios_movie_work_test.dart` 3 项通过：CD/Part/Pt/上中下/第N部解析、同作品分卷排序归组、普通电影与重复分卷不合并。
  - `test/ios_home_test.dart` 25 项通过（新增多分卷电影用例：入口为通用作品时默认选中最远进度 CD2、显示 `共 2 部 · 5小时 10分钟 · 18.00 GB`、`上次播放到: CD2 12:00`、CD2 音视频/文件与作品剧照回退；点 CD1 切到 `重新播放` 与 CD1 文件/媒体流；收藏/已观看作用于两卷；返回仍在同一详情路由）。
  - `flutter analyze --fatal-infos` 无问题；全量 `flutter test`：1645 通过、48 跳过、0 失败。
- 未处理/后续：Emby 单条目内多 MediaSources 分卷/版本；首页/搜索/最近卡片级去重（当前多个分卷条目仍可能并列出现，但点进后收敛到同一作品详情）；真实 Emby 多分卷样本实机验证；播放器按分卷队列自动续播下一部；剧集/多分卷深色模拟器截图与真机。

### iOS 播放页与首期手势（2026-12-21）

- 范围：按确认方案实现 iOS 全屏播放页，先把“能播、能控、能续播、能写回”接通；音轨/字幕切换面板、清晰度切换、播放统计/网络速率 HUD、画中画与后台音频留到后续。
- 后端接入：
  - `IosPlaybackBackend` 实现 `IosPlaybackCoordinator` 接口（`session`、`sessionListenable`、`checkpointChanges`、`open`、`close`）；`open` 支持 `waitForSurface`，让页面先渲染 `Video` surface 再开始播放。
  - `PlaybackSession` 新增可选 `queueResolver`；iOS 后端通过它复用共享队列（剧集按当前剧集库顺序），并对多分卷电影按 `buildIosMovieWork` 生成有序分卷队列，播完当前分卷可自动衔接下一分卷。
  - 复用共享 `PlaybackSession` 的续播、checkpoint/Emby 进度上报、结束自动下一集、暂停/恢复等逻辑；iOS 不新增第二套播放器后端。
- 播放页（`lib/features/playback/presentation/ios/ios_player_page.dart`，路由 `/player`，请求 `IosPlaybackRequest{identity,title,subtitle}`）：
  - 全屏黑底 + `engine.surface()`，顶部安全区返回/作品标题/副标题/锁定控制栏圆形玻璃按钮；中央 ±10 秒与播放/暂停胶囊按钮；底部可点击/横向拖动的时间轴（当前时间/总时长）；加载中“正在准备播放…”、错误提示与重试/退出、进度保存失败对话框（重试/放弃进度并退出）。
  - 控制栏显示 3.6 秒后自动隐藏（播放中），单击画面切换显隐；暂停时保持显示。
  - 手势：左右侧双击 ±10 秒并显示居中 HUD；左右滑动进度预览、松手提交 seek；左侧上下滑仅调玩家内黑色遮罩亮度（不改系统亮度）；右侧上下滑调音量并持久化；锁定控制栏后隐藏所有控制、禁用手势，仅保留解锁按钮。
  - 详情页接入：电影详情（含多分卷当前分卷）与剧集详情（当前选中集）的播放胶囊都跳转 `/player`；原“iOS 播放页即将接入”占位弹窗已删除；系列/分卷标题与当前集上下文传入播放页。
  - 进度刷新：播放页监听 iOS 后端 `checkpointChanges`，检查点后刷新 `playbackCheckpointProvider` 与 `homePlaybackRevisionsProvider`；退出/最终保存后再次刷新详情与首页继续观看数据。
- 验证：
  - 新增 `test/ios_player_test.dart` 3 项通过（本地临时文件 + `FakeVideoEngine` + 测试 `IosPlaybackCoordinator`）：打开/自动隐藏/点击显示、播放暂停、双击 ±10s、横滑 seek、左侧亮度遮罩、右滑音量、时间轴点击 seek、锁定禁用与解锁、返回保存进度并释放引擎、保存失败重试/放弃流程。
  - `test/ios_home_test.dart` 26 项通过（新增详情页播放胶囊打开 `/player` 与失败返回用例）；`test/ios_shell_test.dart` 路由表包含 `/player`；`flutter analyze --fatal-infos` 无问题；全量 `flutter test`：1649 通过、48 跳过、0 失败。
  - 模拟器（iPhone 18 Pro / iOS 27.2）新增 `integration_test/ios_player_preview_test.dart` 通过：控制栏显示、自动隐藏、双击 +10s HUD、音量 HUD、亮度 HUD/遮罩、锁定画面；截图保存在 `apps/client/build/ios-home-preview-v3/`（`ios-player-controls.png`、`ios-player-controls-hidden.png`、`ios-player-seek-hud.png`、`ios-player-volume-hud.png`、`ios-player-brightness.png`、`ios-player-locked.png`）。预览使用 `FakeVideoEngine`，不是真实视频解码。
- 未处理/后续：真实 Emby/Jellyfin/Plex 视频在模拟器/真机上的实际解码、真实流播放/转码续播/进度写回联调；音轨/字幕/清晰度面板；播放信息与网络速率 HUD；多分卷/剧集自动衔接的真实播放验证；横竖屏与安全区极端尺寸；真机 iPhone 16 Pro 侧载验证。（其中音轨/字幕/清晰度面板、播放统计与网络速率 HUD、应用内画中画与后台音频已在下一章实现，限制见下一章。）

### iOS 播放面板、播放统计/网络速率 HUD、应用内画中画与后台音频（2026-12-21）

- 范围：承接上一章留待后续的四项；继续复用共享 `PlaybackSession` 与 `VideoStatsSampler`，不新增第二套播放后端。改动尚未提交。
- 音轨/字幕/清晰度/统计面板（`lib/features/playback/presentation/ios/ios_player_panels.dart`）：
  - 底部控制栏新增音轨、字幕、清晰度（仅 `session.qualityOptions.length > 1` 时显示）、播放统计、画中画（锁定控制栏时不显示）按钮；面板为 `showCupertinoModalPopup` 暗色玻璃底部弹层（高度 `min(屏高 × 0.68, 520/560)`），带标题与关闭按钮。
  - 音轨：`自动选择`（`selectAudio(null)`）与音轨列表（`selectAudio(id)`），打开时刷新轨道，空列表显示加载/暂无回传提示。
  - 字幕：关闭字幕；字幕延迟 `-0.1 / +0.1 / 重置`（`session.subtitleDelay`，显示如 `+0.1 秒`/`0.0 秒`）；内嵌字幕；远程媒体显示“服务器字幕”列表（`selectServerSubtitle`）与“刷新服务器字幕”（`refreshServerSubtitles`），失败显示错误文案；同目录外挂字幕（`addSubtitle`）与已加载外挂轨；打开时刷新轨道，远程媒体同时刷新服务器字幕。
  - 清晰度：列出 `session.qualityOptions` 的标签/说明并勾选当前项；选择后先关闭弹层再 `selectQuality`；无选项时显示“当前片源不支持切换清晰度”。
  - 统计面板：使用共享 `VideoStatsSampler`（默认 1 秒间隔），只在面板挂载期间绑定 `session.engine` 与当前媒体；关闭面板即 `dispose` 停止采样；换引擎/换媒体/加载中/出错时重新绑定并清空旧快照。只读当前引擎属性，不重启、不 seek、不改播放选项、不探测网络、不持久化、不写日志。
  - 六项展示：输出 FPS（估算，`xx.xx FPS（估算）`）、解码器丢帧与视频输出丢帧分开、实际解码（`no` 显示“软件解码”，空或路径样式显示 `--`）、VO 渲染 pass（逐项显示 `最近/平均/峰值 ms`，注明仅已返回项、非整帧或 GPU 总耗时；无 pass 时显示 `-- · 当前 VO 未提供统计`）、前向缓存（`字节 x · 时长 约 x.x s`）、AV 同步偏差（`±xx.x ms`）。未知/无效显示 `--`，有效 0 保留（如 `0`、`0 B`、`0.00 FPS（估算）`）；顶部状态标记“正在载入/暂不可用/正在缓冲/播放中/已暂停”。
- 网络速率 HUD（`ios_player_page.dart`）：
  - 复用桌面规则：`formatIosPlayerNetworkSpeed`（null → `-- KB/s`；0 → `0 KB/s`；小于 10 KB/s 显示一位小数 KB/s；小于 1 MB/s 显示整数 KB/s；否则一位小数 MB/s）；`shouldShowIosNetworkSpeed` 仅在远程 HTTP(S) 媒体（`item.remote != null` 或 `httpStream`）、无本地 `filePath`、未锁定控制栏、且（控制栏可见或暂停/未播放或加载中或出错）时显示；加载/出错无读数显示 `-- KB/s`。mini/PiP 小窗不显示。
  - 数据只取 `VideoClock.networkBytesPerSecond`（引擎对远程 HTTP(S) 的估算），不额外探测网络、不重下载、不以媒体码率代替；未知/本地/离线为 null。位置为右上角安全区下方固定 HUD，`IgnorePointer` 不拦截手势；用 `ValueListenableBuilder<VideoClock>(valueListenable: session.timeline)` 实时更新速率，播放页同时通过 `timeline` 监听刷新播放/加载状态与每秒时间文本（此前只监听 session 通知导致时间与 HUD 不刷新）。
- 应用内画中画（`ios_pip_overlay.dart`、`reelnest_app.dart`）：
  - 全屏播放页新增“画中画”按钮：未锁定、未在关闭中、会话已就绪且当前路由可 pop 时，记录 `iosPipControllerProvider` 状态（同一 `PlaybackSession`、后端、`IosPlaybackRequest`）、取消控件自动隐藏定时器、移交 surface 并 pop 播放页；会话继续播放、不关闭不释放引擎。
  - `ReelNestApp` 仅在 iOS 分支的 `MaterialApp.router.builder` 顶层 Stack 叠加 `_IosPipLayer` → `IosPlayerPipOverlay`（导航之上、不阻塞其余页面点击）；小窗为 16:9 圆角黑色玻璃窗，宽度 `min(184, 屏宽 × 46%)`，默认位于右下安全区内，可在安全区内拖动并记住位置；点按小窗清除覆盖并以当前会话/媒体重新 push `/player`（复用同一 session，不重新 open）；进入新播放页时清除旧小窗；会话被外部关闭时自动移除小窗；显示期间复用已有引擎 surface，避免重复创建与 GlobalKey 冲突。
  - 关闭小窗：调用 `backend.close()` 保存进度；保存失败时通过导航 overlay context 弹出与全屏页相同的重试/放弃进度对话框；成功后刷新 `playbackCheckpointProvider` 与 `homePlaybackRevisionsProvider` 并清除小窗。
  - 限制：这是应用内悬浮小窗，不是系统 `AVPictureInPictureController` 跨 App 画中画。`media_kit_video` 的 iOS 渲染基于 FlutterTexture，无法交给系统 PiP 控制器；系统级跨 App 画中画需要另换原生渲染路径（如 AVSampleBufferDisplayLayer/AVPlayerLayer）并调整架构，未实现。小窗本身没有独立播放/暂停控件，需点按回到播放页操作。
- 后台音频：
  - 原生：`Info.plist` 新增 `UIBackgroundModes: [audio]`；`AppDelegate.swift` 新增 `reelnest/playback_audio` 方法通道，`setActive(bool)` 调用 `AVAudioSession.sharedInstance().setActive(_:options:)`（激活无选项，停用带 `.notifyOthersOnDeactivation`），参数或系统错误以 `FlutterError` 返回；启动时已配置的 `.playback` / `.moviePlayback` 音频类别保持不变。
  - Dart：新增 `lib/platform/playback_audio_session.dart`（`PlaybackAudioSession.setActive`），串行排队调用通道并吞掉平台失败，前台播放不依赖该辅助；`IosPlaybackBackend` 监听会话与 `timeline`，当存在引擎、无错误且（播放中或加载中）时激活音频会话，暂停/关闭/出错/会话退役时停用；生命周期 `paused/detached` 改为只保存进度、不再暂停播放（移除原 `pauseAndSave`），`resumed` 重新同步；后端 `dispose` 时若已激活则停用，`open` 新会话沿用同一逻辑。
  - 限制：锁屏/控制中心 Now Playing 与远程控制命令未实现；无音频输出设备或音频会话被系统中断的场景未处理；真机后台音频未验证。
- 验证：
  - `flutter analyze --fatal-infos` 无问题。
  - `test/ios_player_test.dart` 9 项通过：网络速率格式/显隐规则单测；音轨选择、外挂字幕选择、字幕延迟 ±0.1 与重置、清晰度选择并关闭弹层；播放统计面板展示六项与有效 0、约 1Hz 采样并在关闭面板后停止、未知 `--`、无 VO pass 文案；网络速率 HUD（本地文件隐藏、远程 HTTP 流显示并可随 `timeline` 读数从 `20 KB/s` 变 `0 KB/s` 与 `-- KB/s`、控制栏隐藏/锁定时隐藏）；画中画交接后播放页消失、小窗与 surface 显示且会话未关闭、拖动、点按恢复复用会话、返回关闭；画中画关闭时保存失败的重试/放弃流程。
  - `test/ios_playback_backend_test.dart` 2 项通过：`PlaybackAudioSession` 通道 `setActive(true/false)` 顺序转发；基于 Emby fixture 的后端测试验证打开影片激活音频、`paused` 仅后台保存进度（12s）且不暂停/不关音频、暂停停用、恢复重新激活、`close` 停用音频并释放引擎。
  - `test/ios_shell_test.dart` 10 项通过（新增 iOS app 顶层画中画小窗覆盖在标签页之上但不阻塞标签切换、拖动、关闭移除）；`test/ios_home_test.dart` 26 项通过。
  - 全量 `flutter test`：1658 通过、48 跳过、0 失败。
  - 原生编译：`flutter build ios --simulator --debug` 通过（`build/ios/iphonesimulator/Runner.app`），确认 `AppDelegate.swift` 新通道与 `Info.plist` 后台音频配置可编译。
  - 预览：`integration_test/ios_player_preview_test.dart` 在 iPhone 18 Pro（iOS 27.2）模拟器重新运行通过（控制栏显示/自动隐藏、双击 +10s、音量、亮度、锁定截图步骤全部通过）；本批次未新增面板、统计、网络速率 HUD 与画中画小窗的模拟器截图，也未做真实 Emby/Jellyfin/Plex 流的轨道/清晰度/服务器字幕、真实网络速率读数、真实视频画中画渲染与真机后台音频验收。
- 未处理/后续：系统级跨 App 画中画（需原生渲染路径）；锁屏/控制中心 Now Playing 与远程控制；真机后台音频、音频中断恢复；真实服务器流的音轨/字幕/清晰度/服务器字幕联调与真实网络速率读数；预览小窗默认右下位置可能与底部 Dock 局部重叠（可拖动，必要时调整默认位置）；真机 iPhone 16 Pro 侧载验证。

### 真实 Emby 播放实机验证（2026-12-21）

- 环境：iPhone 18 Pro（iOS 27.2）模拟器 + 真实 Emby 服务器“动画电影”库（868 部）；测试账号为普通用户（`EnableVideoPlaybackTranscoding=false`、`EnablePlaybackRemuxing=false`）。临时连接配置仅保存在 `/tmp`（600 权限），使用临时 `integration_test/_real_emby_playback_test.dart` 与 `--dart-define-from-file` 运行；完成后已删除临时脚本与配置、卸载模拟器测试应用，并清理/扫描所有含凭据字符串的编译缓存（仓库内 0 处残留）。测试影片“超级小怪兽：很久很久以前”（ID 2432，25:09，1920x1080 H264，MKV，约 1.16 GB，EAC3 音轨 2 条、内嵌字幕 35 条）通过搜索 → 详情 → 播放的真实流程进入播放页。
- 真实播放与画面：
  - 同步 868 部影片约 3 秒；索引元数据 `bitrate=6130591`、`resolution=1920x1080`、`codec=h264`。
  - 播放页打开真实 HTTPS 直连流（`filePath=null`、`remote=true`），未走本地缓存；引擎报告时长 1509 秒（25:09）、画面宽高比 1.7778（16:9），播放时钟持续推进（打开后 2 秒内前进 > 0.8 秒）。PiP 小窗与恢复全屏截图中可见影片真实动画画面与字幕渲染；`real-player-playing.png` 截于 00:05 片头黑场，控制栏与速率 HUD 可见。
- 网络速率 HUD：真实播放时出现 `9.0 MB/s`、`16.6 MB/s`、`7.6 MB/s` 等值（`clock.networkBytesPerSecond` 约 9.4–17.4 MB/s，来自 mpv `cache-speed` 估算），HUD 不透明度 1，与底部控制栏同时显示；本批次真实运行只观测到正值，`-- KB/s` / `0 KB/s` / 本地隐藏/锁定隐藏仍由单测覆盖。
- 播放统计（真实面板值）：
  - 输出 FPS（估算）`23.98 FPS（估算）`（引擎原始 23.976），约 1 秒后再次读取仍为 `23.98 FPS（估算）`；解码器丢帧 `0`；视频输出丢帧在一次采样中为 `6`（另序为 `35`/`49`，模拟器测试负载下少量波动）；前向缓存 `字节 46.6 MB · 时长 约 73.8 s`（各次运行 43.9–58.5 MB / 约 70.7–90.0 s）；状态标记“播放中”。
  - 当前 mpv iOS 模拟器实现返回 `hwdec-current`、`avsync`、`vo-passes` 为未知（null/空），面板按约定显示实际解码 `--`、AV 同步偏差 `--`、VO 渲染 pass `-- · 当前 VO 未提供统计`；这只表示未知，不代表软解或硬解结论。
- 音轨面板：mpv 回传 2 条真实音轨 `ENG · EAC3`（ID 1）与 `CHI · EAC3`（ID 2）；初始 `audioId` 未显式返回（面板“自动选择”高亮），选择 ID 1 后高亮 ENG·EAC3，`audioId=1`，继续播放且 `session.error=null`。未人工核听实际声音输出。
- 字幕面板：mpv 内嵌字幕 35 条（含 ASS/SUBRIP），Emby 服务器字幕列表返回 35 条；字幕延迟 `+0.1 秒` 与重置 `0.0 秒` 生效；选择内嵌 ID 2（CHI · Simplified Chinese · SUBRIP）后 `subtitleId=2`；选择服务器字幕 `mediasource_2432:3`（Chinese Simplified 默认 ASS）成功下载并添加为外挂轨 `trackId=36`，无字幕错误且播放继续；恢复全屏截图可见字幕实际渲染。
- 清晰度：真实账号不允许转码，`session.qualityOptions` 为空，底部控制栏正确隐藏清晰度入口（`LIVE_QUALITY_ENTRY_HIDDEN_BY_POLICY`）。真实转码/清晰度切换未能在该账号验证，需有转码权限的账号另行实机验收；清晰度面板选择与重开逻辑仍由 `test/ios_player_test.dart` 覆盖。
- 后台生命周期回调：直接调用真实后端 `IosPlaybackBackend.didChangeAppLifecycleState(AppLifecycleState.paused)`（与系统观察者同一入口）后，播放未暂停、1.8 秒内继续前进，本地进度立即保存（保存值 30 秒）；`resumed` 后继续。未通过系统真实切到后台验证音频输出/锁屏控制，未人工核听后台声音。
- 应用内画中画：点击画中画后播放页退出、顶层小窗显示真实视频画面并继续推进（36 秒 → 39 秒），`PlaybackSession` 实例保持同一、未关闭；拖动位置改变；点按小窗恢复全屏仍复用同一会话，关闭小窗/返回后会话关闭并释放引擎。仍为应用内 16:9 小窗，不是系统跨 App PiP。
- 服务端进度写回：使用真实应用默认的 `RemoteTraceSyncMode.bidirectional` 时，关闭播放页后 Emby `UserData` 的 `PlaybackPositionTicks=427089990`（约 42.7 秒），与测试关闭时本地最终进度 42 秒一致；`PlayCount=0`、`Played=false`（未看完）。注意若连接选项显式设置 `remoteTraceSyncMode: disabled`，按仓库约定不会上报远程播放状态（测试首次运行时因此未写入，随后改为默认双向同步复测通过）。测试影片在测试账号中保留约 42 秒未看完进度，本次未执行服务端“标记未观看”清理。
- 截图（`apps/client/build/ios-home-preview-v3/`）：`real-player-playing.png`、`real-player-stats.png`、`real-player-audio.png`、`real-player-audio-selected.png`、`real-player-subtitles.png`、`real-player-subtitle-server.png`、`real-player-pip.png`、`real-player-restored.png`。
- 未验证/后续：转码与清晰度真实切换（当前测试账号无转码权限）；同目录外挂字幕（远程影片无本地同目录字幕）；真实 Jellyfin/Plex；真机 iPhone 16 Pro、真实系统后台音频/锁屏 Now Playing/远程控制；系统级跨 App 画中画；真实网络速率 `--`/`0` 状态；iOS 模拟器 mpv 暂不返回 `hwdec-current`/`avsync`/`vo-passes` 的底层补全；音轨初始自动选择在面板中的高亮与当前实际播放默认轨的一致性。

### iOS 播放器收口：倍速与下一集/下一部（2026-12-22）

- 范围：补齐 [SCOPE.zh-CN.md](SCOPE.zh-CN.md) 首期播放与 [UI_GUIDELINES.zh-CN.md](UI_GUIDELINES.zh-CN.md) 控制层明确要求、此前 iOS 播放页缺失的“倍速”和“下一集”；复用共享 `PlaybackSession`，不复制播放/队列逻辑，桌面端行为不变。
- 倍速面板（`ios_player_panels.dart`、`ios_player_page.dart`）：
  - 新增 `IosPlayerPanelKind.speed`；底部控制栏新增“倍速”按钮（`ios-player-speed`，`CupertinoIcons.speedometer`），打开暗色玻璃底部面板 `ios-player-panel-speed`。
  - 面板顶部显示当前倍速卡片（键 `ios-player-speed-current` / `ios-player-speed-current-value`，如 `1.0x`）与“调整后立即生效”；下方列出与桌面一致的 9 个预设：`0.5x / 0.75x / 1.0x / 1.25x / 1.5x / 1.75x / 2.0x / 2.5x / 3.0x`（键 `ios-player-speed-<rate>`，`1.0x` 带“正常速度”副标题），勾选当前速率。
  - 点击预设调用共享 `PlaybackSession.rate(preset)`（范围 clamp 0.5–3.0，沿用按条目的倍速偏好记忆），播放中实时生效；`session.playbackRate` 驱动面板刷新；`formatIosPlaybackRate` 统一显示 `0.5x`/`0.75x`/`1.25x`/`1.0x` 等格式（非法/NaN 回退 `1.0x`，越界钳制）。
  - 音频自动选择核对：真实 Emby 验证中初始 `audioId=null` 是 mpv `aid=auto` 的正常语义；桌面轨道面板与 iOS 面板沿用同一规则，在未显式选择时高亮“自动选择”，选择具体音轨后高亮对应轨道。本次核对后未改动共享引擎/面板规则，继续按“自动选择”语义记录。
- 下一集/下一部（`ios_player_page.dart`）：
  - 顶部控制栏在 `session.queue.items.length > 1` 且下一项不是当前项时显示 `ios-player-next`（`CupertinoIcons.forward_end`）；下一项为剧集（当前或下一项 `type == 'episode'`）时语义标签为“下一集”，多分卷电影为“下一部”；单电影、队列仅当前项或最后一集时不显示（无死按钮）；锁定控制栏时随控制层隐藏，加载/未就绪时禁用。
  - 点击调用共享 `session.adjacent(1)`：保存当前进度（含服务端上报队列）、按队列打开下一项（剧集共享库队列/多分卷有序队列）、释放旧引擎并复用同一 `PlaybackSession`；成功后显示居中 HUD（标题“下一集/下一部”，副标签如 `S01E02` 或分卷 `CD2`），顶部副标题随新条目更新；失败保持共享 `transitionMessage` 语义，不自行改路由。
  - 未新增第二套队列或请求；剧集详情仍传系列标题 + 当前集上下文，多分卷电影仍传作品标题 + 当前分卷 label。
- 测试与验证：
  - `flutter analyze --fatal-infos` 无问题。
  - `test/ios_player_test.dart` 12 项全部通过（原 9 项 + 新增 3 项：倍速标签/预设格式；倍速面板显示当前值 `1.0x` → 选择 `1.5x` 实时应用到引擎并更新为 `1.5x` → 恢复 `1.0x` 且继续播放；下一集/多分卷下一部场景分别验证按钮在队列两项时出现、点击后旧引擎释放、新文件打开、HUD 文案与详情 `S01E02`/`CD2`、切换到最后一项后按钮隐藏）。原测试引擎工厂扩展为可多次创建以支持队列切换；未改变已有断言。
  - iOS 相关四文件（`ios_player_test.dart`、`ios_playback_backend_test.dart`、`ios_shell_test.dart`、`ios_home_test.dart`）共 50 项通过。
  - 全量 `flutter test`：1661 通过、48 跳过、0 失败（桌面端无回退）。
  - 模拟器（iPhone 18 Pro / iOS 27.2）：`integration_test/ios_player_preview_test.dart` 扩展倍速面板步骤并通过：打开倍速面板显示 `1.0x`、选择 `1.5x` 后引擎速率更新且面板显示 `1.5x`，并断言单电影预览不显示下一集按钮；截图 `apps/client/build/ios-home-preview-v3/ios-player-speed.png`、`ios-player-speed-selected.png`。预览仍使用 `FakeVideoEngine`，不是真实流。
- 未处理/后续：真实 Emby/Jellyfin/Plex 服务器上的倍速音频听感/音画同步与真实下一集/下一分卷流畅切换及进度写回尚未实机复验；真机 iPhone 16 Pro；真实转码/清晰度切换仍需有转码权限的账号；系统级跨 App 画中画、锁屏 Now Playing/控制中心与真机后台音频。

### iOS 播放器界面重构：紧凑浮动二级面板与横屏全屏（2026-12-22）

- 调研（主流 iOS 播放器做法）：
  - VidHub：App Store 更新记录显示已将字幕、音轨、章节菜单从底部大面板改为 **popover** 模式；倍速支持 0.25x–8x 自定义与手势锁定；控制条按钮可按需隐藏快进/快退与上一集/下一集。
  - Infuse 8：重做播放控制，播放条只保留音频、字幕等少量快捷入口，倍速/音量增强为快捷设置（quick access），避免堆叠过多按钮与深层层级；社区反馈期望更紧凑的快捷倍速控制。
  - Apple 系统播放器（AVPlayerViewController / `AVPlaybackSpeed`）：倍速以紧凑预设菜单呈现；nPlayer 用 `− / 当前倍率 / +` 的紧凑步进面板，点击当前倍率复位。
  - 结论：二级控制不应是通栏、固定半屏以上的大面板；应改为贴近底部控制区的紧凑浮动玻璃卡片，按内容收缩并限制宽高，倍速使用预设网格/芯片，统计缩为指标卡片，长列表在卡片内滚动。参考来源：[VidHub App Store](https://apps.apple.com/us/app/vidhub-video-library-player/id1659622164)、[VidHub 开发更新](https://www.reddit.com/r/VidHubvideoplayer/comments/1ug2bfj/vidhub_development_update_ios_improvements/)、[Infuse 8 发布说明](https://community.firecore.com/t/infuse-8-now-available/51308/)、[Infuse 播放控制](https://support.firecore.com/hc/en-us/articles/215090987-Playback-Controls)、[nPlayer 倍速帮助](https://help.nplayer.tv/en/36-2/playing/playback-rate/)、[Apple WWDC22 视频播放体验](https://developer.apple.com/videos/play/wwdc2022/10147/)、[9to5Mac iOS 16 播放器](https://9to5mac.com/2022/06/23/ios-16-video-player/)。
- 面板重构（`ios_player_panels.dart`）：
  - 移除原全宽底部大面板（固定 `屏高 × 0.68`、520/560 高）。改为底部居中的浮动暗色玻璃卡片：`BackdropFilter` 模糊、圆角 22、宽 `min(屏宽 − 24, 380)`、底部安全区 + 10pt 间距、高度随内容收缩；竖屏最大高 420，横屏最大高 282；遮罩调浅。
  - 倍速：改为“当前倍速 + 数值”一行，下方 3 列 × 3 行紧凑预设芯片（36pt 高、选中描边/勾选）；竖屏实测面板高约 220（原固定 520，约减半以上）。保留 `ios-player-speed-*`、`ios-player-speed-current-value` 键与 `1.5x` 实时切换行为。
  - 播放统计：改为状态行 + 2×2 指标瓦片（FPS、解码器丢帧、视频输出丢帧、实际解码）+ 全宽行（VO 渲染 pass、前向缓存、AV 同步偏差）；保留全部 `ios-player-stats-*` 键、`--`/0/状态文案；竖屏高约 363（原固定 560），横屏在 282 内滚动。
  - 音轨/字幕/清晰度：压缩行高（最小 44）、间距与字号，随内容自动收缩或在最大高度内滚动；字幕延迟、外挂/服务器字幕、清晰度选择关闭面板等交互与键不变。所有面板保留 `ios-player-panel-<kind>` 与统一关闭按钮。
- 横屏全屏播放（`ios_player_page.dart`、`ios_orientation.dart`、`bootstrap.dart`）：
  - 播放页为全屏 `surface()`；横屏时顶部栏/底部栏/锁定按钮/网络速率 HUD 使用 `MediaQuery.padding` 的左右与上下安全区，避免刘海/灵动岛与 Home Indicator 遮挡；横屏压缩底部控制栏顶部留白。
  - 新增 `lib/platform/ios_orientation.dart`：应用启动（非桌面路径）锁定竖屏（Shell/详情/设置保持竖屏）；播放页进入时允许竖屏 + 左右横屏，退出时恢复竖屏锁定；不强制旋转，随设备旋转进入横屏全屏。
- 验证：
  - `flutter analyze --fatal-infos` 无问题。
  - `test/ios_player_test.dart` 13 项全部通过：新增“横屏全屏布局与紧凑面板”（852×393、左右安全区 62/底 21）验证返回/锁定按钮位于安全区内、速度/统计面板宽 ≤380 高 ≤282 且不越界、可操作且无布局异常；面板测试新增尺寸断言（音轨高 <300、倍速 <260、字幕 ≤420 且宽 ≤380、统计高 <380 且宽 ≤380）。
  - iOS 相关四文件（播放器/后端/Shell/首页）共 51 项通过。
  - 全量 `flutter test`：1662 通过、48 跳过、0 失败（桌面端无回退）。
  - 模拟器（iPhone 18 Pro / iOS 27.2）：`integration_test/ios_player_preview_test.dart` 扩展并通过——模拟器窗口实际调用方向切换进入 `landscapeLeft` 再恢复竖屏；横屏下播放页 surface 与控制层正常，倍速与统计面板为紧凑浮动卡片；截图（`apps/client/build/ios-home-preview-v3/`）：`ios-player-speed.png`、`ios-player-speed-selected.png`、`ios-player-stats-compact.png`、`ios-player-landscape.png`、`ios-player-landscape-speed.png`、`ios-player-landscape-stats.png`。预览仍使用 `FakeVideoEngine`，不是真实流。
  - 模拟器 `integration_test/ios_shell_smoke_test.dart` 重新运行通过：`bootstrap` 新增竖屏锁定后应用正常启动与切换页面。
- 未处理/后续：真实 Emby/Jellyfin/Plex 横屏流播放与旋转过程持续播放尚未实机复验；真机 iPhone 16 Pro 横竖屏旋转、安全区与触控；横屏下超长音轨/字幕列表滚动与极端字号；系统级画中画、锁屏控制、真机后台音频未变。

### 播放器视觉深化：玻璃控制甲板与主题强调色（2026-12-22）

- 二次调研结论：
  - Apple HIG《Playing video》与 WWDC22：内容优先、最少化的播放浮层、熟悉的传输控制与底部进度条；WWDC25 Liquid Glass 强调“悬浮玻璃层中的分组控件”，默认单色、只对关键状态使用强调色；系统播放器主操作（播放/暂停）使用高对比醒目按钮。
  - 移动端播放器设计分析（mobileappdesign.io 对 2,622 款 iOS 应用的总结）：控制层自动隐藏、进度条贴近底部、字幕/画质等放在二级控制，触控目标要充足，避免控件遮挡视频主体。
  - Infuse 8 / VidHub 社区反馈：Infuse 8 提供快速访问但被批控件“遮挡画面、过密”；VidHub 新版被反馈控件过靠近灵动岛、拖动目标偏小、底部操作应集中在拇指区。结论：保留底部拇指区单手操作，但把零散胶囊统一成单一玻璃控制甲板，减少视觉噪音，并用单一暖色强调进度与当前激活状态，而非多色堆叠。
- 播放器视觉重构（`ios_player_page.dart`、`ios_player_panels.dart`）：
  - 顶部：三段式更深顶部渐变 + 标题/副标题文字阴影；返回/下一集/锁定改为带真实 `BackdropFilter` 模糊的圆形玻璃按钮（42pt），位于横竖屏安全区内。
  - 中央：播放/暂停改为 72pt 暖白实心圆 + 黑色图标 + 阴影（唯一高对比主操作），图标 160ms 淡入/缩放切换；±10 秒为 50pt 玻璃按钮，间距随横屏略增。
  - 进度条：轨道 4pt，进度与微光改为应用暖金强调色 `#E3A84B`；拖动时滑块由 13pt 放大到 18pt，拖动预览时当前时间文字同步变为强调色；时间行使用等宽数字。
  - 底部：移除零散的横向滚动文字胶囊；改为统一 **56pt 玻璃控制甲板**（圆角 28、`BackdropFilter` 模糊 24、宽上限 380、等宽分栏），包含音轨/字幕/倍速/清晰度（可用时）/统计/画中画，每项图标 + 10.5pt 标签；倍速非 1x 时标签实时显示当前倍率（如 `1.5x`）且图标/文字用暖金强调，清晰度非原画时同样高亮；横竖屏进度、时间与甲板统一收敛到 380pt 居中，修复横屏进度条被拉满全屏的问题。
  - HUD 与面板：HUD 改为深色玻璃卡片 + 暖金进度；倍速当前值、选中芯片（暖金描边/底色/勾选）、音轨/字幕/清晰度选中行统一使用暖金强调，未选中保持中性灰白。
  - 倍速变化通过 timeline 速率变化监听立即刷新甲板标签，无需等待下一秒钟或关闭面板。
- 验证：
  - `flutter analyze --fatal-infos` 无问题；`test/ios_player_test.dart` 13 项通过（新增断言：选择 `1.5x` 后控制甲板即时显示 `1.5x`，恢复 `1.0x` 后恢复“倍速”）；iOS 相关四文件 51 项通过；全量 `flutter test` 1662 通过、48 跳过、0 失败。
  - 模拟器（最终代码在 iPhone 16 Pro / iOS 27.2 模拟器运行；此前 iPhone 18 Pro 模拟器已完成同一流程）`integration_test/ios_player_preview_test.dart` 重新通过，重新生成截图（`apps/client/build/ios-home-preview-v3/`）：`ios-player-controls.png`、`ios-player-controls-hidden.png`、`ios-player-seek-hud.png`、`ios-player-volume-hud.png`、`ios-player-brightness.png`、`ios-player-locked.png`、`ios-player-speed.png`、`ios-player-speed-selected.png`、`ios-player-stats-compact.png`、`ios-player-landscape.png`、`ios-player-landscape-speed.png`、`ios-player-landscape-stats.png`。横屏实际旋转并恢复竖屏，控制/进度/甲板/面板均位于安全区并保持紧凑；预览开始时会先强制竖屏，避免之前运行残留的横屏方向影响结果。
  - 仍使用 `FakeVideoEngine`；真实 Emby 流在新视觉下的横竖屏播放与真机未重新实机验证。
- 未处理/后续：真实 Emby/Jellyfin/Plex 横竖屏流播放与旋转持续播放复验；真机 iPhone 16 Pro 视觉/触控/安全区；极端字号与超长文案；系统级画中画、锁屏控制与真机后台音频未变。

### 播放器分阶段重构（一）：顶部按钮、章节与显示模式弹层（2026-12-22）

- 范围：按用户要求以 VidHub 横屏截图为参考，按从上到下的顺序分阶段实现；本轮只做最上层按钮及其弹层，底部控制区重排（分集目录、左右分组、字幕/音频/设置弹层等）留到下一阶段。
- 顶部按钮（`ios_player_page.dart`）：
  - 左上改为圆形 `×` 关闭（保留 `ios-player-back` 键与保存/退出逻辑）；标题 + 副标题改为顶部居中，保留文字阴影与 `ios-player-title`/`ios-player-subtitle` 键。
  - 右上改为与 VidHub 对应的 3 个圆形玻璃按钮：**章节**（书本图标，`ios-player-chapters`）、**画面比例与显示模式**（矩形箭头图标，`ios-player-display`）、**画中画**（`ios-player-pip`，从底部甲板移入右上）；底部甲板暂移除画中画项。
  - 锁定控制栏从右上移到左侧中部（与中央播放控制同一水平中线），锁定后的解锁按钮也在左侧中部。
  - “下一集/下一部”从顶栏移到中央播放控制组右侧（队列有下一项时显示），保留 `ios-player-next` 键与 `session.adjacent(1)` 行为。
- 锚定弹层框架（新增 `ios_player_popovers.dart`）：
  - 使用 `showGeneralDialog` + 轻遮罩 `0x26000000`，点击外部关闭；170ms 淡入（Reduce Motion 关闭动画）。
  - 通过触发按钮 `GlobalKey` 的 `RenderBox` 取得锚点：弹层宽 `min(屏宽 − 24, 352)`，在按钮下方 8pt 弹出并按安全区水平钳制，顶部绘制指向按钮的三角箭头；最大高度按锚点下方可用空间限制并内部滚动；暖暗玻璃卡片（圆角 24、BackdropFilter 模糊 26、细白边、居中标题、分隔线、44pt 行高、当前项勾选）。
- 章节弹层（`showIosChaptersPopover`）：
  - 打开时调用共享 `session.refreshTimeline()`；监听 `session` / `precision` / `timeline`，读取 `session.precision.value.chapters`；显示章节标题与 `mm:ss - mm:ss` 时间范围，当前章节勾选高亮；点击后关闭弹层并调用共享 `session.seekPlaybackMarker(id)`；无章节显示“当前媒体没有章节信息”。
- 画面比例与显示模式弹层（`showIosDisplayModePopover`）：
  - 检测当前引擎是否实现 `VideoDisplayEngine`；不支持时显示“当前播放后端不支持画面调整”。
  - 实际调用共享 `session.updateDisplaySettings(...)`，分组列出全部共享显示设置：**画面比例**（跟随片源 / 1:1 / 4:3 / 16:9 / 16:10 / 21:9 / 2.39:1）、**缩放裁切**（关闭 / 轻微 / 平衡 / 填满）、**旋转**（跟随源文件 / 顺时针 90 / 180 / 逆时针 90）、**翻转**（关闭 / 水平 / 垂直 / 双向）、**去隔行**（关闭 / 自动 / 开启）；选项实时生效、保持弹层打开并勾选当前值，沿用共享偏好的持久化。
- 验证：
  - `flutter analyze --fatal-infos` 无问题。
  - `test/ios_player_test.dart` 14 项通过：新增“顶部按钮打开章节与显示模式弹层”——验证三个右上按钮存在、锁定按钮位于左侧、章节弹层标题/时间范围/点击“正片”跳到 30 秒并关闭弹层；显示模式弹层实际将 `aspectOverride` 设为 `16:9`、`cropMode` 设为“填满”，中途保持打开，点击外部关闭。
  - iOS 相关四文件（播放器/后端/Shell/首页）共 52 项通过；全量 `flutter test` 1663 通过、48 跳过、0 失败。
  - 模拟器（iPhone 16 Pro / iOS 27.2）`integration_test/ios_player_preview_test.dart` 扩展通过：预览引擎补充 `VideoDisplayEngine` 与两章章节数据，验证章节弹层/显示模式弹层在竖屏与横屏下的锚定位置、尺寸、边界与可点击；截图（`apps/client/build/ios-home-preview-v3/`）：`ios-player-controls.png`、`ios-player-chapters.png`、`ios-player-display.png`、`ios-player-landscape.png`、`ios-player-landscape-display.png`（其余原有截图同步更新）。预览仍使用 Fake/预览引擎，不是真实视频流。
- 未处理/后续（下一阶段）：底部控制区按 VidHub 重排（左下分集目录 + 倍速、中央传输组、右下字幕/音频/设置）；字幕/音频/设置改为锚定 popover 与分集目录条；右侧中部旋转按钮；“跳过片头片尾/按钮开关”等 VidHub 新设置项未决定加入；真实 Emby 流与真机未复验。

### 播放器分阶段重构（二）：底部左下角分集目录（2026-12-22）

- 范围：底部控制区重排第一步——实现 VidHub 左下角第一按钮“分集目录”及其横向分集卡片条；其余底部重排（倍速按钮移到左下并改锚定弹层、中央传输组移到底部、右下字幕/音频/设置）留待后续。
- 目录数据（新增 `ios_player_episode_rail.dart`）：
  - `iosEpisodeDirectoryItems(session)` 从 `session.queue.sequence` 计算：剧集取同一 `parentId` 的兄弟剧集；多分卷电影按 `parseIosMoviePartTitle` 的归一化基础片名取同组分卷；单部电影或仅一项时返回空，不显示入口。
  - `iosDirectoryPrimaryLabel`/`iosDirectorySecondaryLabel`：剧集主标签 `第 N 集`，副标签为真实剧集标题（无标题时回退 `第S季, 第E集`）；多分卷主标签为 `CD1`/`Pt1`/上/下等分卷 label，副标签为分卷标题。
- 左下角按钮与底部布局（`ios_player_page.dart`）：
  - 底部进度/时间区域最大宽由 380 调整为 680（横屏保持居中宽版、竖屏自适应满宽），为底部分组布局做准备。
  - 存在分集目录时，底部操作行左侧显示列表图标按钮（`ios-player-episodes`，`CupertinoIcons.list_bullet`，48pt 触控）并高亮当前打开状态，右侧保留现有控制甲板；无目录（单部电影）时不显示按钮。
  - 点击打开“分集卡片条”：打开期间隐藏顶部/中央/底部控制层与计时器，仅显示底部渐变与横向卡片；点击视频空白区域、系统返回键或选择当前集后关闭并恢复控制层并重新开始自动隐藏计时。
- 分集卡片条：
  - 底部深色渐变上横向 `ListView`，16:9 缩略图卡片（横屏 152pt、竖屏约 156pt 宽），卡片间距 12，按安全区留出左右与底部间距。
  - 缩略图复用 `LocalMediaArtwork`（远程/本地来源），无图时显示深色渐变 + 剧集/影片图标占位；当前集金色描边 + 左下角波形角标；通过 `playbackRecordProvider` 显示观看进度线或已看勾选。
  - 自动滚动到当前集；点击其他集调用共享 `session.open(identity)`（保存当前进度、复用同一 `PlaybackSession` 与新引擎），成功后显示 HUD（主标签 + 副标签），关闭卡片条并恢复控制层。
- 验证：
  - `flutter analyze --fatal-infos` 无问题。
  - `test/ios_player_test.dart` 15 项通过：新增“底部左下角分集目录列出剧集并切换”——验证列表按钮、打开卡片条、当前集/其他集卡片与标签、打开时控制层隐藏、点击第2集切换引擎并更新当前条目、HUD 显示“第 2 集”、点击空白关闭卡片条并恢复控制层，最后正常返回关闭会话。
  - iOS 相关四文件共 53 项通过；全量 `flutter test` 1664 通过、48 跳过、0 失败。
  - 模拟器（iPhone 16 Pro / iOS 27.2）：`integration_test/ios_player_preview_test.dart` 补充分集队列并通过（验证竖屏/横屏打开分集卡片条与点击外部关闭）；新增临时聚焦预览确认竖屏与横屏卡片条外观后已删除临时测试。截图（`apps/client/build/ios-home-preview-v3/`）：`ios-player-episodes.png`、`ios-player-landscape-episodes.png`（竖屏可见当前集金色描边/波形角标与第 1–3 集，横屏可见 5 张卡片排布）。预览为 Fake 引擎与合成条目，缩略图为占位图。
- 未处理/后续：底部下一步（左下倍速按钮与新倍速 popover、中央传输组移到底部、右下字幕/音频/设置锚定弹层）；真实 Emby 剧集缩略图加载与切集后实际流播放、真机未复验；右侧中部旋转按钮未做。

### 播放器分阶段重构（三）：左下倍速按钮与锚定倍速弹层（2026-12-22）

- 范围：底部重排第二步——按 VidHub 截图实现左下角第二个 `1x` 倍速按钮，并将旧版底部大卡片倍速面板替换为按钮上方弹出的 VidHub 风格“播放速度”锚定弹层；其余右下分组与中央传输仍留待后续。
- 倍速按钮（`ios_player_page.dart`）：
  - 底部左组顺序为 [分集目录（有目录时）] + [倍速]；无目录时倍速仍位于左下。倍速按钮 `ios-player-speed` 显示紧凑倍率（`1x`、`1.5x`、`0.75x` 等，48pt 触控区），非 1x 时金色强调。
  - 原底部控制甲板移除倍速项，保留音轨/字幕/清晰度（可用时）/统计，宽度按项数自动收缩。
  - 点击打开 `showIosSpeedPopover`，锚定在倍速按钮上方（箭头向下指向按钮），打开时保持控制层可见但暂停自动隐藏计时。
- 锚定弹层框架增强（`ios_player_popovers.dart`）：
  - `_showAnchoredPopover` 增加 `above/below` 定位；上方弹层以按钮上沿为锚点向上展开，箭头绘制在底部并向下指，最大高度按按钮上方安全空间钳制，左右按安全区居中并保持箭头指向按钮。
- 播放速度弹层（`showIosSpeedPopover`）：
  - 宽上限 276、高上限 380，暖暗毛玻璃卡片、居中标题“播放速度”、点击外部关闭。
  - 自定义倍速：`slider_horizontal_3` 图标 + “自定义”行，下方 44pt 圆角胶囊滑杆（0.5x–3.0x，步进 0.05x，暖白填充比例、左侧手型图标深浅自适应、右侧两位小数读数如 `1.00x`、`1.50x`，键 `ios-player-speed-slider` / `ios-player-speed-current-value`）；拖动期间 `session.rate(value, remember: false)` 实时生效，松手或点按 `remember: true` 写入偏好；带 slider 语义。
  - 预设列表：`0.50x / 0.75x / 1.00x / 1.25x / 1.50x / 1.75x / 2.00x / 2.50x / 3.00x`，46pt 行高、细分隔线、当前项左侧勾选；点击调用 `session.rate(preset)` 并保持弹层打开；键沿用 `ios-player-speed-<preset>`。
  - 移除 `ios_player_panels.dart` 中的旧 `IosPlayerPanelKind.speed` / 倍速 3×3 芯片面板；`formatIosPlaybackRate` 与预设数组继续复用。
- 验证：
  - `flutter analyze --fatal-infos` 无问题。
  - `test/ios_player_test.dart` 15 项通过：更新倍速段验证上方锚定弹层（宽 ≤276、高 ≤380）、初始 `1.00x` → 选择 1.50x 后读数 `1.50x` 且左下按钮变 `1.5x` → 恢复 1.00x 按钮变 `1x`；自定义滑杆在 60% 位置点按后速率 >1.5x；点击外部关闭弹层；横屏测试验证弹层宽 ≤276、高 ≤310、不越界，预设 2.00x 生效并读数 `2.00x`。
  - iOS 相关四文件共 53 项通过；全量 `flutter test` 1664 通过、48 跳过、0 失败。
  - 模拟器（iPhone 16 Pro / iOS 27.2）`integration_test/ios_player_preview_test.dart` 更新并通过，截图（`apps/client/build/ios-home-preview-v3/`）：`ios-player-speed.png`（竖屏自定义滑杆 1.00x 与预设列表）、`ios-player-speed-selected.png`（1.50x 勾选、左下按钮金色 1.5x）、`ios-player-landscape-speed.png`（横屏左上锚定弹层）。预览为 Fake 引擎，未验证真实服务器倍速音频/同步。
- 未处理/后续：右下字幕/音频/设置按钮与对应锚定弹层、中央传输组移到底部、右侧中部旋转按钮；“跳过片头片尾/按钮开关”等 VidHub 新设置项未决定加入；真实 Emby 流倍速听感与真机未复验。

### 二级弹层视觉收敛：更小更轻的 VidHub 风格玻璃（2026-12-23）

- 依据反馈“二级菜单傻大黑粗、对比 VidHub 不够小巧精致”，对全部二级浮层做统一收敛：
  - **材质**：卡片从接近纯黑的不透明深色改为暖灰半透玻璃（`#4A4445`、约 88% 不透明 + `BackdropFilter` 模糊 30），边框 `#FFFFFF` 20% 细线；圆角从 24/22 收到 20；分隔线减为 0.5pt 低对比；箭头缩小到约 7.4pt 半宽。
  - **标题与留白**：弹层标题从 16.5/17pt 降到 15pt、padding 收紧为上下 9/8；内容区顶部/底部留白缩小。
  - **章节弹层**：宽上限 304→292、高上限 320→300；行高 44→36、横向 13/竖向 4、勾选 13pt；两章卡片高度约 125pt。
  - **画面比例与显示模式**：宽 352→284，高 440→340；从 22 行纵向列表改为 **5 组四列紧凑芯片**（27pt 高、圆角 9、11.5pt 文本 + `FittedBox` 防溢出）：画面比例 2 行、缩放裁切/旋转/翻转/去隔行各 1 行，选中态沿用暖金描边/底色；全部 5 组可直接看到，明显减轻纵向体量。
  - **播放速度**：宽 276→228、高 380→276；自定义行图标 14pt/文字 12pt、滑杆高 36pt；预设行高 46→36、文字 15→13pt；“浏览 4–5 行预设”与 VidHub 的小体量浮层接近。
  - **现有底部面板（音轨/字幕/清晰度/统计）**：统一同一暖灰玻璃 token；宽 320/352→304，最大高 340/240（竖/横）；标题 15pt、关闭按钮 34pt、行高 38→36、标题 13→12.5pt、副标题 11pt；字幕延迟卡片与统计瓦片/行同步压缩字号和留白。
- 验证：
  - `flutter analyze --fatal-infos` 无问题。
  - `test/ios_player_test.dart` 15 项通过（更新后的尺寸/交互断言全部通过）；iOS 相关四文件 53 项通过；全量 `flutter test` 1664 通过、48 跳过、0 失败。
  - 模拟器（iPhone 16 Pro / iOS 27.2）`integration_test/ios_player_preview_test.dart` 通过，刷新截图（`apps/client/build/ios-home-preview-v3/`）：`ios-player-speed.png`、`ios-player-speed-selected.png`、`ios-player-chapters.png`、`ios-player-display.png`、`ios-player-stats-compact.png`、`ios-player-landscape-speed.png`、`ios-player-landscape-display.png` 等。竖屏下倍速卡片约 228×276、章节约 292×125、显示模式约 284×330、统计宽 304，均比上一版明显轻量、通透。
- 未处理/后续：底部右侧字幕/音频/设置按钮及其锚定弹层、中央传输组移到底部；真实视频亮背景下的毛玻璃观感与真机尚未核验；真实 Emby 流未复验。
- 居中修正（用户反馈播放键偏左）：中央传输 Row 在存在 `ios-player-next` 时总宽右侧多出 52pt（42pt 按钮 + 10pt 间距），整行居中导致播放键左偏 26pt。已在 Row 左侧加入 `nextItem != null` 时的 52pt 对称占位，播放键回到屏幕正中，下一集按钮向外延伸；`test/ios_player_test.dart` 的下一集/多分卷场景新增 `play-pause` 中心 `dx == 屏宽/2` 断言（容差 0.5pt）并通过。

### 播放器分阶段重构（四）：右下字幕/音频/设置按钮与锚定弹层（2026-12-23）

- 范围：按 VidHub 布局完成底部右侧重构——移除旧底部图标甲板（音轨/字幕/清晰度/统计）与旧底部弹出面板，改为右下三个纯图标按钮 `字幕 / 音频 / 设置`；原有音轨、字幕、清晰度、统计能力全部迁入各自锚定弹层。
- 底部右侧按钮（`ios_player_page.dart`）：
  - `ios-player-subtitles`（气泡 `chat_bubble_text`）、`ios-player-audio`（波形 `waveform`）、`ios-player-settings`（齿轮 `gear_alt`）；48pt 触控、24pt 白色图标、无文字标签，位于底部右侧并保留 6pt 间距；左侧保持 [分集目录]+[倍速]。
  - 移除 `_iosControlDeck` / `_IosPlayerDeckButton` / `_openPanel` 以及 `ios_player_panels.dart` 中的旧 BottomSheet 面板实现；该文件只保留 `iosPlayerAccent`、倍速预设与 `formatIosPlaybackRate`。新增 `ios_player_media_popovers.dart`。
- 锚定弹层组件复用（`ios_player_popovers.dart`）：
  - 公开 `showIosAnchoredPopover`、`IosPopoverPlacement`、`IosPopoverRow`、`IosPopoverSectionTitle`、`IosPopoverHint`；音频/字幕/设置弹层复用同一暖灰玻璃、紧凑行与箭头规则，全部从右下按钮上方弹出、箭头向下指向按钮。
- 音频弹层（`showIosAudioPopover`）：
  - 标题“音频”，宽 ≤268、高 ≤320；打开时刷新轨道；包含“自动选择” + 轨道列表（标题/语言/编码、副标题 ID、当前项勾选），空列表显示加载/暂无回传提示；选择调用共享 `selectAudio`，弹层保持打开并实时更新勾选。
- 字幕弹层（`showIosSubtitlesPopover`）：
  - 标题“字幕”，宽 ≤292、高 ≤360；“主 / 副”分段切换主或副字幕选择（副字幕复用共享 `selectSecondarySubtitle`）。
  - `关闭字幕`；折叠区 `内封字幕 (N)`；`服务器字幕 (N)`（仅远程媒体，显示错误提示与“刷新服务器字幕”行，展开选择共享 `selectServerSubtitle`，选择后切回主字幕）；已加载外挂字幕与同目录字幕直接列出。
  - `字幕设置` 折叠区：`延迟`（±0.1 秒 / 重置，`subtitleDelay`）、`字号`（±0.05x / 重置，0.75–1.50x，`subtitleScale`）、`位置`（±5% / 重置，70–100%，`subtitlePosition`），实时显示并写入共享设置。延迟键沿用 `ios-player-subtitle-delay-*`，新增 `ios-player-subtitle-scale-*`、`ios-player-subtitle-position-*` 与折叠切换键。
- 更多设置弹层（`showIosSettingsPopover`）：
  - 标题“更多设置”，宽 ≤284、高 ≤400；`清晰度`（仅 `qualityOptions.length > 1`，右侧显示当前值，展开后列出选项并调用 `selectQuality`）与 `播放统计` 为折叠区。
  - 播放统计仅在展开时创建采样器（约 1Hz、只读、换引擎/媒体重绑）；收起或关闭弹层即 dispose 停止采样；保留全部统计键、`--`/0/状态规则。
- 验证：
  - `flutter analyze --fatal-infos` 无问题。
  - `test/ios_player_test.dart` 15 项通过；重写右下面板测试覆盖音频轨选择、主/副字幕分段与副轨选择、内封折叠展开、外挂字幕选择、延迟/字号/位置调整与重置、弹层尺寸；更多设置中验证清晰度折叠选择、统计展开前不采样（reads=0）、展开后约 1Hz、关闭弹层后停止采样、未知值 `--`、点外部关闭；横屏验证设置弹层与展开统计尺寸/边界（宽 ≤284、高 ≤310、不越界）。
  - iOS 相关四文件 53 项通过；全量 `flutter test` 1664 通过、48 跳过、0 失败。
  - 模拟器（iPhone 16 Pro / iOS 27.2）`integration_test/ios_player_preview_test.dart` 更新并通过：注入合成音轨/字幕轨道，验证右下 3 图标、音频弹层轨道勾选、字幕弹层主/副/关闭/内封折叠/字幕设置、设置弹层与展开统计、横屏设置+统计尺寸与外部点击关闭；截图（`apps/client/build/ios-home-preview-v3/`）：`ios-player-controls.png`（左下分集+1x、右下字幕/音频/齿轮、中间播放居中）、`ios-player-audio.png`、`ios-player-subtitles.png`、`ios-player-settings.png`、`ios-player-stats-compact.png`、`ios-player-landscape-stats.png`。本地预览无远程转码选项故设置弹层只显示“播放统计”，清晰度折叠行由单测覆盖。
- 未处理/后续：中央传输组从画面中部移到底部、右侧中部旋转按钮；“跳过片头片尾/按钮开关”等 VidHub 新设置未决定加入；真实 Emby 服务器字幕/外挂轨与真机未复验。

### 全局设置页与本次播放设置（2026-12-23）

- 范围：将播放偏好拆为两层——“我的”中的全局默认值，以及播放界面里仅作用于本次播放的临时调整；共享设置模型、偏好仓库与桌面默认行为不变。
- 全局播放设置页（`ios_playback_settings_page.dart`）：
  - “我的”新增“播放”分组与“播放设置”入口（`ios-settings-playback`，根导航推入，隐藏底部 Dock），返回键 `ios-playback-settings-back`；读取/保存失败显示错误与重新读取，保存失败不更新界面状态。
  - 播放行为：播放结束（自动下一集/停在结尾）、自动标记已看、已看判定（70/80/90/95%）、记住播放进度、默认倍速（0.5x–3.0x 预设）、记住倍速、循环当前视频、片头片尾跳过（关闭/显示按钮/自动跳过）；音频：音调校正；字幕：颜色（白/黄/青/绿/橙）、加粗、描边（±0.5）、背景不透明度（±5%）、默认字幕语言（简中/繁中/英/日/韩）。
  - 通过 `PlayerPreferencesRepository` 的 `rememberOptions`（默认倍速、记得续播、自动已看、记住倍速、音调校正）、`rememberWatchedThreshold`、`rememberEndAction`、`rememberLoopCurrentItem`、`rememberMarkerSkipBehavior`、`rememberSubtitleStyle`、`rememberSubtitleLanguage` 持久化；选项弹层使用 Cupertino 底部卡片，页面沿用暖色分组卡片。
  - 底部提示明确全局默认与播放器本次调整的边界。
- 会话隔离（`playback_session.dart`、`playback_session_settings.dart`、`playback_timeline_controller.dart`、`ios_playback_backend.dart`）：
  - `PlaybackSession` 新增 `persistPlaybackAdjustments`（默认 `true`，桌面保持原持久化行为）；`IosPlaybackBackend` 创建会话时传 `false`。
  - 会话内画面显示设置、字幕样式、音画延迟、字幕字号/位置、音量增强、片头片尾跳过行为、循环当前视频、播放结束行为只在内存生效并应用到当前引擎，不写回全局偏好；新会话打开时继续读取全局默认。
  - 按媒体记录的音频/字幕轨偏好与按“记住倍速”策略保存的影片倍速仍按原规则生效。
- 播放器本次设置（`ios_player_page.dart` 所用各弹层）：
  - 清晰度、画面比例/缩放裁切/旋转/翻转/去隔行、主/副字幕与内封/服务器/外挂字幕、字幕延迟/字号/位置、音频轨选择/自动选择、音频延迟、音量增益、当前倍速、播放统计均在播放界面调整；不覆盖“我的”全局默认。
  - 音频弹层新增“音频设置”折叠（`ios-player-audio-settings-toggle`）：音频延迟 `±0.1 秒` / 重置（`ios-player-audio-delay-*`）、音量增强 `±0.1x` / 重置（`ios-player-audio-boost-*`，1.00–2.00x）；实时更新数值与勾选，弹层保持打开。
- 验证：
  - `flutter analyze --fatal-infos` 无问题。
  - 新增 `test/ios_playback_session_scope_test.dart`（2 项）：验证 iOS 会话隔离时显示、字幕样式、延迟、音量增强、跳过行为、循环与结束行为实时应用但不改全局偏好；全局默认在新会话打开时生效；桌面默认持久化路径仍写回偏好。
  - 新增 `test/ios_playback_settings_test.dart`：全局页默认值显示、每个开关/选择/步进控件保存并回读持久化结果；`test/ios_shell_test.dart` 新增入口测试验证“我的”→“播放设置”→修改→返回。
  - `test/ios_player_test.dart` 15 项通过：扩展右下音频弹层测试覆盖音频延迟与音量增强、断言播放器内字幕/音频调整不写入偏好；显示模式测试断言不覆盖全局显示设置。
  - 全量 `flutter test` 1668 通过、48 跳过、0 失败。
  - 模拟器（iPhone 16 Pro / iOS 27.2）实跑：`integration_test/ios_player_preview_test.dart` 通过并检查 `ios-player-audio-settings` 截图（音频轨道 + 折叠“音频设置”两行在 268×320 弹层内完整显示、箭头指向波形按钮）；`integration_test/ios_shell_smoke_test.dart` 通过并检查 `playback-settings-light` 截图（分组样式与亮色主题一致、无截断、返回后恢复“我的”页与底部 Dock）。
- 未处理/后续：全局设置只在新打开播放会话时读取，不热更新当前正在播放或画中画中的会话；真机与真实 Emby 会话未针对本轮设置复验；字幕字体族选择与按钮显示开关未加入本轮范围。

### 媒体库浏览闭环（2026-12-23）

- 范围：补齐 iOS 首期明确要求的媒体库内容浏览，并收口首页查看全部、收藏/想看集中入口与搜索类型/来源筛选。
- 媒体库 Tab（`ios_library_page.dart`）：
  - 原来源卡片列表改为：顶部搜索框、来源胶囊切换（`ios-library-source-${id}`）、紧凑的当前来源状态/操作卡（保留 `ios-source-${id}`、在线状态、地址/条目数、进度条与 `ios-source-actions-${id}` 的全部来源操作）、库范围胶囊（多库时显示 `ios-library-scope-all` / `ios-library-scope-${libraryId}`）。
  - 内容区三列自适应海报网格与列表视图切换（`ios-library-layout-button`，沿用 `IosHomePosterCard` 与 `LocalMediaArtwork` 占位图），卡片进入现有统一作品详情路由。
  - 复用 `embyVideoSnapshotProvider`、`embyVideoResultsProvider`、`filterVideoLibrary` 的共享内容范围/筛选/排序规则；工具栏提供筛选（全部/正在观看/未观看/已观看/想看/喜欢）、题材、排序及倒序切换，选择结果保存到 `EmbyLibraryRepository.settings/saveSettings`；搜索与题材为本次浏览条件，不额外新增持久化字段。
  - 支持服务端扫描中/失败/取消提示与重试、下架媒体库提示回退全部、空库/空筛选/未同步状态、读取或保存设置失败提示与下拉刷新。
- 首页“查看全部”与集合页（`ios_home_navigation.dart`、`ios_home_collection_page.dart`、`router.dart`）：
  - 各首页内容行新增右侧“查看全部”（`ios-home-row-more-${collection}`）；继续观看、最近播放、最近剧集等通过 `HomeRepository.page` 分页加载（36 条/页、触底加载），高分精选与剧集推荐使用当日推荐榜完整已排序列表。
  - 新增 `/collection/:sourceId/:collection` 路由及完整列表页：海报网格、空/错误/加载状态、返回、点击进入详情；支持收藏/想看集合。
- 收藏/想看入口（`ios_settings_page.dart`）：我的 → 媒体库分组新增“收藏”“想看”入口（`ios-settings-favorites`、`ios-settings-watchlist`），显示当前激活来源名称；无来源时给出提示对话框；有来源时进入对应集合页。
- 搜索筛选（`ios_search_page.dart`）：
  - 搜索结果区新增类型筛选（全部/电影/电视剧/动漫/纪录片/综艺/其他）与来源筛选（全部来源 + 远程来源）；切换后即时过滤分组结果和计数，空结果给出“清除筛选”，清空搜索词时重置筛选。
  - 仍调用原有跨来源 `iosSearchProvider`，未改变检索/拼音匹配与来源范围；仅收窄展示结果并按来源筛掉对应错误提示。
- 验证：
  - `flutter analyze --fatal-infos` 无问题。
  - 新增 `test/ios_library_test.dart`（2 项）：验证网格/列表切换、来源与媒体库范围切换、库内搜索与空筛选清除、观看状态/题材/排序/倒序交互；验证 `EmbyLibraryRepository` 持久化筛选与排序。
  - 扩展 `test/ios_home_test.dart`（+3 项）：验证首页“查看全部”进入集合页、分页加载第 2 页、推荐榜行使用当前推荐列表、进入详情并返回首页。
  - 扩展 `test/ios_shell_test.dart`（+3 项）：验证收藏/想看设置入口与集合页、无来源提示对话框、搜索按类型/来源筛选和清除筛选。
  - 全量 `flutter test` 1676 通过、48 跳过、0 失败。
  - 模拟器（iPhone 16 Pro / iOS 27.2）：
    - `integration_test/ios_home_preview_test.dart` 通过并新增截图/检查：`library-grid-light.png`、`library-filter-sheet-light.png`、`library-watchlist-light.png`、`library-shows-light.png`、`library-list-light.png`、`search-filters-light.png`（合成媒体库/目录数据，非真实服务器）。
    - `integration_test/ios_shell_smoke_test.dart` 通过（调整返回设置页后先按滚动容器恢复可见性，验证空媒体库页与全局播放设置往返）。
- 未处理/后续：真实 Emby/Jellyfin/Plex 的媒体库/目录接口与真实入库内容的网格滚动、分页与筛选反馈未做实机复验；当前内容浏览基于共享索引快照与共享结果提供器，未启用桌面新源的首屏渐进 `EmbyBrowseCursor`；来源添加/选库/重新认证仍复用共享桌面表单；缓存管理入口未纳入本轮；iPad 范围声明与真机验收仍未收口。

### 页面职责纠正：首页内容浏览与“媒体库”管理（2026-12-23）

- 背景：上一节把内容网格/筛选放进了底部“媒体库”Tab，与用户确认的 VidHub 参考职责不符。用户明确：“媒体库应该是设置媒体库、添加媒体库的地方；首页就是现在展示的媒体库”；确认底部仍保持 首页 / 媒体库 / 最近 / 我的 四个 Tab。
- 内容浏览迁出“媒体库”Tab（`ios_media_browse_page.dart`）：
  - 原内容浏览页重构为 `IosMediaBrowsePage`，作为独立页面由首页分类/文件夹/“查看全部”打开；保留原网格/列表、范围切换、库内搜索、筛选/题材/排序、空/错/同步状态和设置持久化键。
  - 页面顶部改为标题+返回（`ios-browse-back`）+来源副标题与搜索框；不再包含来源管理操作、来源胶囊或添加服务器入口。
  - 新增 `/browse/:sourceId` 路由与 `iosBrowseLocation`（支持 `library`、`title`、`filter`、`sort`、`genre` 初始参数）；初始筛选/排序覆盖仅首次载入生效，后续范围切换读取该范围已保存设置。
- “媒体库”Tab 恢复为管理与添加（`ios_library_page.dart`）：
  - 恢复服务器来源卡片列表：添加按钮 `ios-add-server`、来源卡片 `ios-source-${id}`、操作菜单 `ios-source-actions-${id}`（立即同步/取消同步、选库与同步策略、重新认证、移除服务器）、在线/离线/同步进度状态及错误重试。
  - 标题副标题改为“添加与管理媒体服务器和媒体库”；页面不再包含内容网格、搜索框、筛选/排序/布局按钮（测试已断言这些键不存在）。
- 首页内容浏览补齐（`ios_home_page.dart`、`ios_home_providers.dart`、`ios_home_navigation.dart`）：
  - 新增 `iosHomeLibraryDataProvider`：基于共享快照与 `filterLibraryEntries`（`recentlyUpdated` 排序）生成当前来源“最近更新”与按已选媒体库分组的行（每行最多 12 项；非音乐库），不修改索引。
  - 首页在继续观看后新增“我的媒体”横向文件夹卡片（`ios-home-library-folder-${libraryId}`，四宫格海报/占位图+库名），随后为“最近更新”（`ios-home-row-more-recent`）与各媒体库分类行（`ios-home-row-more-library-${libraryId}`）；卡片/行点击进入对应 `IosMediaBrowsePage`（保存的图片/筛选排序保持共享规则）。
  - 保留原有继续观看、最近添加、高分精选、剧集推荐、最近播放行及其“查看全部”集合页；刷新会失效媒体库数据与当前快照。
- 保留：搜索类型/来源筛选、“我的”收藏/想看入口、合集页分页与详情跳转；未新增底部 Tab。
- 验证：
  - `flutter analyze --fatal-infos` 无问题。
  - `test/ios_library_test.dart`（2 项）改为验证独立 `IosMediaBrowsePage` 的网格/列表、范围切换（修复 `_selectLibrary` 同步更新 `_libraryId`）、搜索、筛选/题材/排序持久化。
  - `test/ios_home_test.dart` 新增“iOS home shows my media folders, recent and library rows”：验证首页“我的媒体”文件夹、最近更新/媒体库分类行、文件夹与分类行进入对应范围浏览页；全量 `flutter test` 1677 通过、48 跳过、0 失败。
  - `test/ios_shell_test.dart` 补充断言媒体库 Tab 无内容筛选/布局/搜索控件；原有来源操作、搜索筛选、收藏/想看入口测试通过。
  - 模拟器（iPhone 16 Pro / iOS 27.2）：
    - `integration_test/ios_home_preview_test.dart` 通过；新增/更新截图：`home-content-light-media.png`、`library-folders-light.png`、`library-grid-light.png`、`library-filter-sheet-light.png`、`library-watchlist-light.png`、`library-shows-light.png`、`library-list-light.png`、`library-management-light.png`、`search-filters-light.png`（合成来源、快照与目录数据）。
    - `integration_test/ios_shell_smoke_test.dart` 通过（空媒体库管理页、添加服务器 Flow、设置与播放设置往返）。
- 未处理/后续：真实 Emby/Jellyfin/Plex 的媒体库目录、真实内容浏览/分类行性能与滚动、来源添加/选库/重新认证原生表单、真实服务器与真机未复验；首页分类行依赖已同步的 `remote_library_views` 与本地快照；截图 5 中“剧/集/风格/文件夹”顶部维度尚未全量实现（当前为库范围+观看状态/题材/排序）。

### 真实 Emby 媒体库浏览与管理复验（2026-12-24）

- 环境：iPhone 16 Pro（iOS 27.2）模拟器；用户此前提供的真实 Emby 4.10.1.0 服务器，普通测试账号；历史库选择 `EMBY_LIBRARY_ID=3`（动画电影），通过临时 `integration_test/_real_emby_library_test.dart` 与 `/tmp/reelnest_emby_defines.json` 运行（临时文件不进仓库/文档/日志，结束后全部删除并扫描清理含凭据编译缓存；测试期间来源使用 `RemoteTraceSyncMode.disabled`，只读浏览、没有保存选库/写回操作，测试结束移除临时来源）。
- 真实首页（`real-home-library-top-light.png`、`real-home-my-media-light.png`）：
  - 同步“动画电影”869 项后，首页顶栏显示当前来源，继续观看保留真实 101 忠狗（08:08 / 1:19:16）与超级小怪兽条目；
  - “我的媒体”显示真实媒体库文件夹卡片“动画电影”（四联海报/占位拼贴），“最近更新”和“动画电影”行带真实数据与“查看全部”；仅一个已选库时文件夹卡片为一张，列表来自真实同步快照。
- 独立媒体浏览页（`/browse/:sourceId`，由“我的媒体”文件夹进入）：
  - 标题“动画电影 / Emby 媒体库”，读取 869 项真实快照后海报网格显示真实海报与平台评分（101 忠狗、A StoryBots Christmas、BanG Dream!、C.O.D.E.、Code Geass 等；无图条目按占位回退）；
  - 筛选弹层显示真实观看状态与题材；选择“未观看”后仍正确包含未完成但已看 10% 的 101 忠狗（与共享 `watched = record.watched || progress >= threshold` 语义一致），工具栏选中项更新；
  - 排序“标题”生效并显示 `标题 ↑`；列表视图切换后显示真实条目信息（标题、年份/类型、评分、已看进度、题材、进度条）；库内搜索“阿基拉”返回真实单条海报（评分 7.9），结果数量少于全量，无空态错误；真实网格/列表截图：`real-browse-grid-light.png`、`real-browse-filter-sheet-light.png`、`real-browse-unwatched-light.png`、`real-browse-list-light.png`、`real-browse-search-light.png`。
- 媒体库管理 Tab（`real-library-management-light.png`、`real-library-actions-light.png`、`real-library-selection-light.png`）：
  - 不再有海报网格/搜索/筛选（测试断言 `ios-library-search-field`、`ios-library-filter-button` 不存在）；来源卡片显示在线、869 项、同步完成：869 个媒体条目；
  - 操作菜单包含立即同步、选库与同步策略…、重新认证…、移除服务器；
  - 打开“选库与同步策略…”成功读取真实媒体库列表，动画电影已勾选，另显示儿童节目、国产剧、国漫、华语电影、纪录片、欧美剧、日番、日韩剧等；未保存直接取消。
- 结论与清理：真实 Emby 验证测试全流程通过（`All tests passed`），临时来源已从模拟器移除，临时测试与 defines 文件删除，含凭据的构建缓存扫描清理。
- 未验证/限制：单库只读；多库同时选择后的首页多张“我的媒体”卡片、多库范围切换胶囊、真实快速切换期间的布局稳定性与分页加载上限（当前基于全量本地快照按需筛选/懒渲染，未启用桌面首屏 `EmbyBrowseCursor` 渐进加载）未做真实多库复验；媒体库设置弹层仍为共享桌面表单（本轮仅验证读取与取消，未修改）；截图文件夹卡片中部分无图条目为占位图；分类页“剧/集/风格/文件夹”顶部维度未实现；未写回收藏/已看/观看进度；iPhone 16 Pro 真机未验证。

### iOS 来源管理表单视觉统一（2026-12-25）

- 范围：替换“媒体库”Tab 中仍复用共享桌面表单的三个入口，避免蓝色/白色桌面样式混入 iOS 暖色界面。
- 新增 `ios_source_sheets.dart`：
  - `showIosSourceSettingsSheet`：媒体源设置的“同步库/参与策略”改为 iOS 暖色分组卡片；固定底部“取消 / 保存设置（或保存并同步）”；Cupertino 开关、自绘单选/多选指示器、iOS 风格选中卡片、iOS 文本与按钮；保留 `remote-library-all`、`remote-library-${id}`、`remote-libraries-loading/error/empty/list`、`remote-trace-sync-menu` 等键和原保存/校验/错误回滚行为；新增 `ios-source-settings-sheet`、`ios-source-settings-save/cancel`、`remote-trace-sync-${mode.name}` 等可测键。
  - `showIosConnectionSheet`：添加服务器（两步：连接 → 策略）与重新认证改为同一套 iOS 表单壳，支持安全键盘、键盘避让、步骤指示、字段校验、错误/连接中提示；保留 `${kind.name}-server/username/password`、`plex-token`、`remote-source-wizard-steps`、`remote-source-connect-step/settings-step` 以及取消/上一步/提交语义。
  - `ios_source_actions.dart` 的添加、媒体源设置、重新认证改接新 iOS 表单；共享桌面 `EmbyConnectionSheet`/`EmbyLibrarySheet` 不再被 iOS 使用。
- 验证：
  - 新增 `test/ios_source_sheets_test.dart`（3 项）：验证媒体源设置在 iOS 表单中选择库、关闭元数据开关、切到“数据不同步”并保存（回传 scopeChanged、保存参数正确）；验证添加服务器两步流程/校验/开关/策略回传与连接参数；验证空表单提交显示错误且不前进。
  - `test/ios_shell_test.dart` 14 项通过，添加服务器流程仍能在新表单找到 `jellyfin-server` 并取消。
  - 全量 `flutter test` 1680 通过、48 跳过、0 失败；`flutter analyze --fatal-infos` 无问题。
  - 模拟器（iPhone 16 Pro / iOS 27.2）：临时来源表单预览通过并核对 `source-settings-ios-light.png`、`source-connection-ios-light.png`（截图保存在 `apps/client/build/ios-home-preview-v3/` 与 `build/ui-review/`）；`integration_test/ios_shell_smoke_test.dart` 通过（添加服务器入口打开新连接表单后取消）。
- 未处理/后续：本轮只做视觉替换与本地夹具验证，未再次用真实 Emby 服务器做添加/选库/重新认证联调；暗色模式未单独截图核对（沿用同一 IosPalette 令牌）。

### iOS 二级设置与弹出菜单紧凑化（2026-12-25）

- 背景：来源表单视觉统一后，用户反馈“各种设计有点复杂，UI 有点太大”，要求整体简化二级设置菜单与弹出面板；本轮只调整视觉密度、分组与文案，不增删设置项，不改动保存、校验与共享持久化行为。
- 统一底部面板（`ios_components.dart`）：`IosBottomSheetPanel` 顶部圆角收紧为 20、抓手 34×4、标题 17pt、头部/滚动内边距缩小，默认最大高度系数调整为 .84，供追踪同步、筛选/排序/题材等二级弹层共用。
- 来源设置与连接表单（`ios_source_sheets.dart`）：
  - 面板标题缩至 17pt，卡片圆角 14、内边距与间距收紧；步骤指示改为无卡片内联行；输入框 14.5pt、高约 38pt，按钮最低 44pt、圆角 11；状态框高度与提示文案收紧。
  - 同步库/参与策略分区副标题缩为一行并精简文案（如“自动纳入服务器新增库”“元数据、健康检查与同步”“填写地址和 Token”）；库选择改为扁平行（无内层卡片边框，选中以 accentSoft 背景 + 18px 指示器标记），库类型与名称相同时隐藏重复副标题；策略开关缩小为 .86 倍，痕迹同步改为单行值 + 箭头 + 紧凑说明。
  - 连接表单保留两步流程、Plex Token/Emby/Jellyfin 字段、校验和所有既有键；策略选择子面板 `_IosTracePickerSheet` 同步改为紧凑行。
- 添加服务器选择（`ios_add_server_sheet.dart`）：平台图标 38×38、圆角 11、卡片内边距 12×10、标题 14.5pt、说明文字缩短，选择项间距收紧；仍列 Emby/Jellyfin/Plex 并说明 iOS 不提供本地文件与其他来源。
- 媒体库浏览二级面板与工具栏（`ios_media_browse_page.dart`）：分组标题 11pt、选项行最低 44pt、开关行 42pt 且开关 .86 倍；筛选/排序/题材副标题缩短为“观看状态与题材”“排序方式与方向”“只显示所选题材”；类型/范围/筛选/排序工具条与布局按钮高度收紧至 30–32pt，筛选/排序/题材/视图切换行为不变。
- 播放设置页（`ios_playback_settings_page.dart`）：
  - 将原独立的“音频”组并入“播放与音频”，音调校正移入同组，减少一个分区；移除“自动标记已看”“记住播放进度”“默认倍速”“循环当前视频”等自解释副标题，保留阈值、记住倍速、片头片尾跳过和播放结束的简短动态说明；底部说明缩为“全局默认用于之后打开的视频；播放器内调整只作用于本次播放。”
  - 分组圆角 14、分隔线 .5；行内边距、标题/副标题/右侧值字号收紧；步进器按钮 34pt（视觉 26pt），选择弹层（`ios-playback-choice-*`）外边距 8、圆角 16、标题 17pt、选项最低 44pt；所有 `ios-playback-*` 键、默认值、读写与保存逻辑保持不变。
- 验证：
  - `flutter analyze --fatal-infos` 无问题；全量 `flutter test` 1680 通过、48 跳过、0 失败（`test/ios_source_sheets_test.dart` 3 项、`test/ios_playback_settings_test.dart`、`test/ios_library_test.dart`、`test/ios_shell_test.dart` 均通过）。
  - 模拟器（iPhone 16 Pro / iOS 27.2）：
    - 临时来源表单预览通过，核对紧凑媒体源设置与连接表单截图 `build/ui-review/compact/source-settings-ios-compact-light.png`、`source-connection-ios-compact-light.png`；
    - `integration_test/ios_shell_smoke_test.dart` 通过，核对 `playback-settings-light.png`、`add-server-sheet.png`、`add-emby-form.png`；
    - `integration_test/ios_home_preview_test.dart` 通过，核对 `library-filter-sheet-light.png`、`library-grid-light.png` 等（均为合成夹具数据，非真实服务器）。
  - 临时预览测试与截图脚本已删除，本轮未新增真实服务器凭据或敏感数据。
- 未处理/后续：本轮为 iOS 视觉密度调整，未重新用真实 Emby 服务器联调；未逐一截取暗色模式下的来源表单与筛选弹层（沿用同一 `IosPalette` 令牌）；系统超大字号下的极端排版尚未单独验证；三级以上页面（媒体详情、搜索、我的首页）与播放器浮动玻璃弹层不在此轮紧凑化范围内。

### iOS P1 核心缺口修复（2026-12-25）

- 背景：按桌面/macOS 端核对后，用户确认“开始修复 P1”。本轮不等待 Jellyfin/Plex 服务器，先修复现有 Emby 与通用远程链路上的首期核心缺口；未改变桌面端默认行为。
- 刷新与同步：
  - `ios_home_page.dart` 的菜单刷新/下拉刷新与 `ios_media_browse_page.dart` 的下拉刷新会等待 `sourceScansProvider.scan` 后再重载内容；首页已有内容时展示当前来源同步失败提示并可重试。
  - `ios_library_page.dart` 头部新增 `ios-sync-all-sources`“同步全部媒体服务器”，复用 `SourceScans.scanAll`（仅远程来源）；来源卡片展示已读取条目数/同步中提示；同步中仅提供“取消同步”，隐藏选库/重新认证/移除；可达性未知显示“检测中”而非误报在线。
  - 浏览页在 `scan.busy` 时显示“正在同步媒体库 / 已读取 N 个媒体条目”提示。
  - iOS 选库与同步过滤音乐库：新增 `remoteLibraryFilterProvider`（默认桌面不过滤）、`isIosVideoLibrary` 与 `selectableIosVideoLibraries`；`EmbyLibrarySynchronizer`/`EmbySyncRepository` 增加可选 `libraryFilter`（默认 null 保持桌面行为），`bootstrap.dart` 在 iOS 根 `ProviderScope` 注入 `isIosVideoLibrary`，使“同步全部”跳过音乐库且不会在仅音乐库时回退根目录拉取 Audio。
- 剧集按需加载与批量已看：
  - 新增 `iosSeriesForegroundEpisodesProvider`（`retry: null`），未完成同步的远程剧集详情按需调用 `EmbyBrowseRepository.loadEpisodes` 写入本地索引；页面显示“正在读取服务端剧集…”，失败提供明确“重试”，避免 Riverpod 自动重试导致无限加载。
  - 新增 `iosSeriesBatchWatchedProvider`（按整部或单季分页读取剧集并计算已看阈值）与 `iosMarkPlayedProvider`；剧集详情更多菜单新增“标记本季为已观看/未观看”“标记整部为已观看/未观看”，复用共享 `markPlayed` 写回与失败提示。
- 重播起点与播放状态：
  - 共享 `PlaybackSession.open` 增加可选 `at` 参数（桌面调用不传时行为不变）；`IosPlaybackRequest` 增加 `startAt`；`IosPlaybackBackend.open` 对已看完（`watched`）且未指定 `startAt` 的条目从 0 开始，避免从结尾前 5 秒开始并立刻结束；错误重试仍保留当前错误位置。详情“重新播放”、目录切集与显式 `startAt` 均遵循该规则。
  - iOS 播放器“更多设置”新增 `ios-player-restart`“从头播放”（跳回 0）。
  - 新增 `ios-player-notice` 玻璃提示条与 `_playbackNotice`，显示 `syncError`/`controlError`/`transitionMessage`/`cacheWarning`/`saveError`，不再静默吞掉服务端写回或切集失败。
  - 修复保存“已看判定”阈值后未调用 `sources.traceChanged()` 导致首页已看状态可能未及时刷新的问题。
- 片头片尾跳过与标记管理：
  - 新增 `ios_player_markers.dart`：`IosPlayerMarkerSkipPrompt` 在 prompt 模式进入已接受片头/片尾范围时显示紧凑“跳过片头/片尾”玻璃按钮（`ios-player-skip-marker`，样式/位置随控制栏显隐调整，锁定/分集目录打开时隐藏）；点击调用共享 `skipPlaybackMarker`。
  - 章节弹层新增“管理标记”入口，打开深色底部面板 `ios-markers-sheet`：跳过行为三选一、片头/片尾开始结束边界、检测片头片尾（共享候选生成）、添加书签/章节、标记列表（点击跳转、自动候选采用/忽略、手动标记删除）；继续复用共享 `PlaybackSession` 标记方法与本地 SQLite。
- 在线字幕：
  - 打开 iOS 字幕弹层时自动调用 `searchOnlineSubtitles`，关闭时取消搜索；新增可折叠“在线字幕”区（`ios-player-online-subtitles-toggle`），显示 Podnapisi/可选 OpenSubtitles 来源、刷新、搜索/错误状态与最多 20 条结果；点击通过共享 `downloadOnlineSubtitle` 下载并加载字幕。
  - 全局播放设置新增“字幕下载”分区与 `ios-playback-online-subtitle-key` 行，显示已配置/未配置；底部弹层 `ios-online-key-sheet`（`ios-online-key-input/save/clear/cancel`）保存/清除 OpenSubtitles API Key，写入共享 `OnlineSubtitleSettingsRepository`（Keychain）；在线字幕搜索沿用默认字幕语言。
- 范围文档统一：
  - `SCOPE.zh-CN.md` 明确首页为 VidHub 式单激活媒体库（当前媒体库浏览、顶部切换来源、搜索跨全部远程来源），跨来源首页聚合列入暂缓；将在线字幕纳入首期播放字幕范围。
  - `UI_GUIDELINES.zh-CN.md` 同步当前 4 Tab + 搜索圆钮、媒体库管理职责、独立浏览页、最近页、更多菜单批量已看、播放器标记/在线字幕与状态提示。
- 验证：
  - `flutter analyze --fatal-infos`：无问题。
  - 全量 `flutter test`：**1692 通过、48 跳过、0 失败**（较上轮新增 12 项测试）。
  - 新增/扩展测试：
    - `test/ios_playback_backend_test.dart`（+1）：已看完条目重播从 0 开始、显式 `startAt` 生效。
    - `test/emby_sync_test.dart`（+2）：库过滤排除过滤库；仅过滤库时返回空快照而不回退根目录。
    - `test/ios_playback_settings_test.dart`（+1）：在线字幕 Key 保存与清除。
    - `test/ios_home_test.dart`（+3）：首页菜单/下拉刷新触发远程同步；未完成同步剧集按需加载的加载/失败/重试；整季/整部批量已看菜单与回传。
    - `test/ios_library_test.dart`（+1）：浏览页下拉刷新触发远程同步。
    - `test/ios_shell_test.dart`（+1）：媒体库“同步全部”向所有远程来源发起同步。
    - `test/ios_player_test.dart`（+3）：状态提示与“从头播放”；片头跳过提示、标记面板添加书签；在线字幕搜索与下载。
    - `test/ios_source_sheets_test.dart`：补充断言选库隐藏音乐库。
  - 模拟器（iPhone 16 Pro / iOS 27.2）：
    - 临时 `integration_test/_ios_p1_preview_test.dart` 通过并抓取 `build/ui-review/p1/`：`ios-player-skip-prompt.png`、`ios-player-status-notice.png`、`ios-player-markers-sheet.png`（修正为一行紧凑边界按钮）、`ios-player-online-subtitles.png`、`ios-playback-settings-online.png`、`ios-playback-online-key-sheet.png`（均为夹具/假引擎数据）。
    - `integration_test/ios_shell_smoke_test.dart` 通过（真实应用启动、设置、首页、搜索、最近、添加服务器表单流程）。
  - 临时预览测试、截图脚本和临时日志已删除。
- 未处理/限制：
  - 本轮未重新用真实 Emby 服务器联调；真实服务器刷新同步/全部同步、未完成同步剧集按需拉取、在线字幕真实 Podnapisi/OpenSubtitles 网络与 Key、真实视频片头片尾标记/检测/跳过仍需真实环境复验。
  - 上一轮列出的其余 P2（来源别名、播放信息/截图/A-B 循环/逐帧/字幕字体、清播放记录、评级、人物页、外链、全局画面/字幕默认完善、iPad 设备门禁、深链路由、最近页错误/分页等）未在本轮 P1 范围处理。
  - Jellyfin/Plex 仍待服务器环境；真实转码、MDBList 真实 Key、iPhone 16 Pro 真机验收仍待完成。

### 真实 Emby 复验 P1 修复（2026-12-25）

- 环境：iPhone 16 Pro / iOS 27.2 模拟器；用户此前提供的真实 Emby 4.10.1.0，普通测试账号；沿用历史库选择 `EMBY_LIBRARY_ID=3`（动画电影）。临时测试 `integration_test/_real_emby_p1_test.dart` 与权限 600 的 `/tmp/reelnest_emby_defines.json` 通过 `--dart-define-from-file` 注入；测试使用内存 SQLite 与内存凭据仓库覆盖来源存储，避免把真实凭据写入模拟器数据库/Keychain；来源 `RemoteTraceSyncMode.disabled`，未执行收藏/已看/进度写回或选库保存，属于只读联调。
- 通过项：
  - **首次同步与首页**：真实连接并同步“动画电影”库后 `lastScan` 非空、同步状态无失败；首页渲染真实 Hero、继续观看（101忠狗、超级小怪兽）与“我的媒体”文件夹卡片，截图 `build/ui-review/real-p1/real-p1-home-light.png`。
  - **P1 刷新触发同步**：首页来源菜单点击“刷新首页”后，真实同步完成且 `lastScan` 前移、无失败状态，首页内容保持。
  - **P1 同步全部**：媒体库 Tab 点击 `ios-sync-all-sources` 后再次完成真实同步，`lastScan` 前移、无失败。
  - **P1 来源设置库列表**：打开媒体源设置读取真实服务器媒体库，已选“动画电影”，行数与 iOS 过滤后的可同步视频库数量一致（动画电影、儿童节目、国产剧、国漫、华语电影、纪录片、欧美剧、日番、日韩剧、外语电影、播放列表等；截图 `real-p1-source-settings-light.png`）。
  - **真实媒体库浏览**：从首页导航到 `/browse/:sourceId?library=3`，真实海报/平台评分/观看进度网格正常渲染；截图 `real-p1-browse-light.png`。
  - **P1 剧集按需加载**：所选“动画电影”库没有剧集条目，因此测试从真实“国产剧”库用 `itemPage` 取到真实剧集《阿莫吉本的怪奇日常》并写入内存索引（只读服务器请求），随后将来源范围设为全部使 `lastScan=null`（保留索引），调用 `iosSeriesForegroundEpisodesProvider` 向真实服务器按需拉取剧集：返回 2 季，第一季前 10 集成功写入本地索引。限制：该剧集条目来自真实 `itemPage` 而非完整同步“国产剧”库，且未通过 UI 打开该剧详情页，仅验证真实网络/写入链路。
  - **在线字幕网络检查**：直接调用共享 `OnlineSubtitleService` 以“阿基拉”1988 / `zh-CN` 无 Key 搜索 Podnapisi，返回 0 条并提示“Podnapisi：字幕服务连接或响应异常，请稍后重试。”——当前测试环境无法确认在线字幕服务可达，在线字幕真实网络未验证（搜索/下载 UI 与解析流程由夹具和单测覆盖）。
- 清理：临时测试、defines 文件、日志和截图脚本全部删除；卸载模拟器应用；扫描整个 worktree 命中 7 个含真实凭据字符串的构建缓存（3 个 `build/ios/.../kernel_blob.bin` 与 4 个 `.dart_tool/flutter_build/.../app.dill`）并删除，仓库及其他源码位置 0 处命中；测试使用内存凭据仓库，未在模拟器 Keychain 留下连接凭据。
- 未验证/限制：真实 UI 打开剧集详情页并按需展示；批量已看/未看的真实服务器写回（只读要求，未写服务器）；真实流播放与 P1“已看完从 0 重播/从头播放/状态提示”的真机/真实流复验（重播逻辑由单测覆盖，播放器界面由假引擎预览覆盖，上一轮真实 Emby 播放记录见前文）；在线字幕真实服务；Jellyfin/Plex；真实转码、MDBList 真实 Key、iPhone 16 Pro 真机验收。

### iOS P2-A 媒体操作与详情/最近页收口（2026-12-27）

- 背景：按桌面/macOS 核对结果推进 P2-A，补齐详情/媒体浏览的常用媒体操作、详情信息与人物入口、最近页分页与清除、搜索历史持久化及来源重命名；未改变桌面端默认行为与 UI。
- 变更：
  - 详情个人操作：`ios_detail_providers.dart` 新增 `iosClearHistoryProvider`（共享 `markPlayed(..., clearHistory: true)`）与 `iosSetRatingProvider`（共享 `EmbyLibraryRepository.setRating` 并刷新 `videoPreferencesProvider`）；新增紧凑底部评级面板 `ios_detail_rating_sheet.dart`（`ios-rating-sheet`、`ios-rating-star-1..5`、`ios-rating-clear`、`ios-rating-cancel`）。电影与剧集详情更多菜单新增 `ios-detail-more-rating`（显示“评级”或“我的评级 N 星”）与 `ios-detail-more-clear-history`（`清除播放记录`），沿用共享动作/本地记录刷新与错误反馈。
  - 详情信息、外链与人物：新增 `iosDetailFacts` / `IosDetailFacts`（状态/制作公司/播出平台/地区，键 `ios-detail-facts`、`ios-detail-fact-N`）与 `IosDetailLinkChips`（复用共享 `detailLinks`：豆瓣/IMDb/TMDB/维基百科，键 `ios-detail-link-*`）；iOS `external_links.dart` 与 `AppDelegate.swift` 通过 `reelnest/external_links` 通道校验 http(s)/host/无 userInfo 后调用 `UIApplication.shared.open`。主创与演员拆为“主创”“演员”两区（`ios-detail-crew-*`、`ios-detail-cast-*`），点击进入 `IosPersonPage`（`ios-person-page`、`ios-person-back`、`ios-person-work-*`，复用 `embyPersonWorksProvider` 并支持错误重试/空态/作品详情跳转）。
  - 仅海报剧目：无横幅剧照但有海报时，剧照条回退为 2:3 海报条目（`backdropCount == 0`），查看器以 2:3 显示并包入 `InteractiveViewer`（`ios-still-zoom-N`，1–4 倍缩放；原有横幅剧照行为不变）。
  - 媒体浏览批量选择：`ios_media_browse_page.dart` 新增选择模式（`ios-library-select-button`、`ios-library-selection-bar`、`ios-library-selected-count`、`ios-library-select-all`、`ios-library-batch-actions`）；网格/列表长按或点击进入并切换选中，支持全选/清除、批量标记已看/未看、批量个人评级与清除播放记录；结果反馈条 `ios-library-batch-feedback`，失败保留本机状态提示，操作后刷新快照并退出选择。
  - 最近页：`ios_recent_page.dart` 重写为按远程来源分页（每页 36，`HomeRepository.page(recentlyPlayed)`，`HomeVideoPolicy.merge` 去重排序）、下拉刷新、自动/手动“加载更多”、错误展示与重试；保留本次会话“最近浏览”与清除浏览；新增 `ios-recent-clear-played` 确认弹窗（`ios-recent-clear-played-confirm`），拉取最多 5000 条并按来源调用 `iosClearHistoryProvider`，部分写回失败时显示提示。
  - 搜索历史：`ios_search_page.dart` 将最近搜索写入 `preferences` 的 `ios.search.history`（JSON，最多 8 条，损坏/不可用不影响搜索），新页面加载恢复，清空时删除键。
  - 来源重命名：`ios_library_page.dart` 来源操作面板新增 `重命名…`（`ios-source-action-rename`，同步中隐藏），底部原生样式面板 `ios-source-rename-sheet`（输入 `ios-source-rename-input` 最长 32 字，空名禁用保存，取消/保存键 `ios-source-rename-cancel/save`），保存调用 `sourceRepository.updateSettings(name: ..., allowDuringScan: true)`。
  - 状态栏与清理：新增 `iosStatusStyleFor`，`IosPageScaffold` 统一按主题明暗标注状态栏样式（首页仍按主图动态传入），人物页/媒体浏览页显式标注，修复浅色页面继承深色详情后出现白字状态栏；移除 `ios_server_backend.dart` 中未使用的死代码，iOS 跳过桌面离线轮询 `embyOfflineProvider`，iOS 使用原生 `external_links` 通道。
- 验证：
  - `flutter analyze --fatal-infos`：无问题。
  - 全量 `flutter test`：**1700 通过、48 跳过、0 失败**（较 P1 新增 8 项）。
  - 新增/扩展测试：
    - `test/ios_home_test.dart`（+5）：电影详情设置个人评级与清除播放记录；详情事实/外链、主创/演员分区、人物页（含浅色状态栏标注）与仅海报查看器回退；详情刷新失败重试；最近页分页（页 1/页 2 合并、加载更多、清除 40 条播放记录）；最近页错误状态与重试。
    - `test/ios_library_test.dart`（+1）：长按进入选择、点击多选、全选、批量已看、批量 4 星评级与批量清除播放记录及反馈/退出。
    - `test/ios_shell_test.dart`（+2）：来源管理重命名面板（空名校验、取消、保存持久化）；搜索历史写入、跨新启动恢复与清空删除。
  - 模拟器（iPhone 16 Pro / iOS 27.2，ProviderScope 注入合成数据与内存数据库/提供者，不联网、不读写真实服务器凭据）：临时预览测试通过并抓取 `apps/client/build/ui-review/p2a/` 共 15 张截图：`p2a-detail-facts-links.png`、`p2a-detail-crew-cast.png`、`p2a-person-page.png`、`p2a-detail-more-menu.png`、`p2a-detail-rating-sheet.png`、`p2a-detail-poster-strip.png`、`p2a-poster-viewer.png`、`p2a-browse-selection.png`、`p2a-browse-batch-sheet.png`、`p2a-browse-batch-rating-sheet.png`、`p2a-source-actions.png`、`p2a-source-rename-sheet.png`、`p2a-recent-page.png`、`p2a-recent-loaded.png`、`p2a-recent-clear-confirm.png`。人工核对事实标签/外链、主创与演员分区、人物页作品网格、评级/清除菜单项与评级面板、2:3 海报回退和可缩放查看器、批量选择/操作/评级面板、来源操作与重命名面板、最近页首屏/第二页/清除确认，以及浅色页面状态栏黑色图标正常。
  - 临时预览测试 `integration_test/_ios_p2a_preview_test.dart` 与 `/tmp` 日志已删除；本轮未使用真实服务器凭据。
- 未处理/限制：
  - 本轮模拟器验证为合成数据，未重新联调真实 Emby/Jellyfin/Plex；真实服务器上的个人评级/清除历史/批量已看写回、外链唤起 Safari 或系统浏览器仅由单测/通道代码覆盖，尚未实机验证。
  - 最近页真实多来源分页、服务器清除后刷新与部分失败提示依赖真实服务器，尚待联调；搜索历史跨重启仅内存数据库测试覆盖。
  - 真机（iPhone 16 Pro）侧载与 iPad 仍未验证；Jellyfin/Plex 仍待服务器环境。

### iOS P2-A/P1 残留修复（2026-12-29）

- 背景：按审计结果修复 P2-A 与 P1 遗留的代码缺口；未改变桌面端默认行为，共享接口新增参数均为可选。
- 修复内容：
  - **最近页分页**：`ios_recent_page.dart` 先合并旧页与新页再替换 `_items`，修复 `_loadMore` 级联清空旧页导致第二页替换第一页的问题；回归测试断言加载第二页后第一页仍保留。
  - **剧集后代批量与清除**：新增 `iosExpandSeriesTargetsProvider`（按需调用 `loadEpisodes` 后使用共享 `EmbyLibraryRepository.targets(descendants: true)`，等价桌面 `prepareEmbySeries`）；媒体浏览批量已看/未看/清除记录与最近页清除播放记录先展开剧集子项再写回；剧集详情更多菜单新增 `ios-detail-more-season-clear-history`（清除本季播放记录）与 `ios-detail-more-series-clear-history`（清除整部播放记录，含剧集根条目与全部子集）。
  - **播放起点与状态**：`PlaybackSession` 新增可选 `resumeWatchedFromStart`（iOS 后端开启），使“下一集”和自动下一集进入已看完条目前往 0 秒；`_open` 同媒体快速路径在显式 `at` 时执行 seek/恢复播放，修复画中画活跃时同媒体“从头播放”被忽略；`IosPlaybackRequest` 新增 `remoteMedia` 用于首次加载/失败识别远程媒体。`ios_player_page.dart` 监听 `clock.buffering` 显示 `ios-player-buffering`“正在缓冲…”玻璃提示；重试期间隐藏旧错误覆盖层并禁用重复重试（`_starting` 门禁与可空重试回调）；首次远程加载/失败在无会话 item 时也按规则显示 `-- KB/s` HUD。
  - **来源设置与同步**：`showIosSourceSettings` 返回 `null`（取消）/`false`（保存未改库）/`true`（库范围变化）；首页菜单取消/未改范围不再触发完整同步，仅保存未改范围时本地刷新；同步中禁用首页“媒体库设置”项与来源卡片点击进入设置（取消同步菜单仍可用）。`ios_source_sheets.dart` 拆分 `_loadError` 与 `_saveError`：列表读取失败仍显示重试列表，保存失败保留库列表并在列表下方显示可重试错误。重命名改为面板内异步保存（`onSave`），失败保留输入与面板并显示 `ios-source-rename-error`，成功后再关闭。
  - **批量写回进度/取消**：`RemoteMediaClient.setUserFlag`、`EmbyConnectionRepository.markPlayed` 增加可选 `ScanCancellation` 与进度回调；HTTP 客户端（Emby/Jellyfin/Plex）透传取消令牌，逐条写回前检查取消、取消时中止请求且不误计入失败、每次完成回调 `(processed,total)`（保留未完成项本机状态已保存）。新增 `iosMarkPlayedBatchProvider` / `iosClearHistoryBatchProvider`；媒体浏览选择栏写回时显示“处理中 x/y”与取消按钮（`ios-library-batch-progress`、`ios-library-batch-cancel`），取消后显示“已取消批量操作，已写回 x / y 项，本机状态已保存。”并退出选择。剧集详情整季/整部批量操作仍使用原有忙碌状态，未提供独立取消入口（复用同一可取消写回能力待后续 UI 接入）。
- 验证：
  - `flutter analyze --fatal-infos`：无问题。
  - 全量 `flutter test`：**1712 通过、48 跳过、0 失败**（较上轮新增 12 项）。
  - 新增/扩展测试：
    - `test/ios_home_test.dart`：最近页加载更多后第一页仍在且清除 40 条；首页媒体库设置取消不触发远程同步；同步中设置入口禁用；剧集详情整季/整部清除播放记录调用与提示。
    - `test/ios_library_test.dart`：批量操作走剧集展开与进度回调；新增批量写回进度显示/取消/取消反馈测试。
    - `test/ios_player_test.dart`：缓冲提示显示/消失；重试期间隐藏旧错误与加载层且防重复重试；首次远程加载/失败显示 `-- KB/s`。
    - `test/ios_playback_backend_test.dart`：活跃同媒体显式 `startAt: 0` 立即 seek 到 0。
    - `test/video_queue_test.dart`：`resumeWatchedFromStart` 下相邻下一集和自动下一集进入已看完集从 0 开始。
    - `test/ios_source_sheets_test.dart`：保存失败保留媒体库列表并可重试；加载失败与保存错误分离。
    - `test/ios_shell_test.dart`：重命名失败保留输入与错误提示，修改后可成功重试。
    - `test/emby_library_actions_test.dart`：`markPlayed` 上报进度；取消令牌在写回中生效且不继续后续请求。
    - `test/smart_video_collection_ui_test.dart`：测试子类同步 `markPlayed` 可选参数签名。
  - 模拟器（iPhone 16 Pro / iOS 27.2，合成数据/假引擎与受控批量提供者）主体修复预览通过，截图位于 `apps/client/build/ui-review/fixes/`：`fix-series-more-menu.png`（剧集菜单包含整季/整部清除项且完整显示）、`fix-batch-progress.png`（处理中 0/2 与取消按钮）、`fix-batch-cancelled.png`（取消反馈）、`fix-player-buffering.png`（正在缓冲提示）。
  - 临时预览测试（`_ios_fix_*`）与 `/tmp` 日志已删除；本轮未接入真实服务器或凭据。
- 未处理/限制：
  - 本轮所有验证均为单元测试与模拟器合成夹具/假引擎/受控提供者，未重新用真实 Emby/Jellyfin/Plex 服务器联调；真实网络取消正在进行的 HTTP、真实片源缓冲、真机行为仍待验证。
  - 剧集详情整季/整部批量写回与清除暂未显示逐条进度/取消按钮；后续可复用 `iosMarkPlayedBatchProvider`/`iosClearHistoryBatchProvider` 接入。

### iOS C：首期剩余功能收口（第一批，2026-12-29）

- 背景：按用户“首期剩余功能收口 先做C”启动迭代 C；本轮先完成可独立落地且不依赖真实服务器回归的 C1 项及部分 C2 项，桌面端既有行为保持不变。
- 完成内容：
  - **媒体浏览渐进加载**：`IosMediaBrowsePage` 接入桌面同源 `EmbyBrowseCursor`（未完整同步来源按需前台分页并缓存到本地索引），滚动接近底部自动加载、页脚显示加载/加载更多/错误重试（`ios-library-load-more`、`ios-library-browse-error`），切换媒体库范围、同步完成或退出时取消游标；恢复已同步来源走原有全量快照筛选/排序/搜索路径。
  - **批量与单项媒体操作**：媒体浏览选择栏新增“加入想看”（`ios-batch-watchlist`）与“移出媒体库”（`ios-batch-remove`，二次确认 `ios-batch-remove-confirm` 后仅移出本地索引）；新增单项快捷操作面板（卡片/列表 `ios-library-more-*` 按钮触发，含已看/未看、清除记录、想看、喜欢、评级，`ios-library-item-action-*`）。复用 `iosExpandSeriesTargetsProvider` 与共享仓储通知。
  - **剧集详情批量进度/取消**：剧集详情整季/整部批量已看、清除播放记录改用 `iosMarkPlayedBatchProvider`/`iosClearHistoryBatchProvider`，顶部显示 `ios-series-batch-progress` 进度条并可 `ios-series-batch-cancel` 取消，取消保留本机状态并提示已写回进度。
  - **来源与离线体验**：新增 `ios_source_error.dart`，连接/扫描网络失败时附带 iOS 本地网络权限引导文案（“设置 > 隐私与安全性 > 本地网络”）；首页与媒体浏览在当前来源不可达且有缓存时显示离线缓存提示及重试；iOS 回到前台时失效可达性状态。补来源添加→扫描、设置保存范围变化才扫描、取消不扫描、连接失败提示测试。
  - **播放器/字幕**：中央控制新增上一集/上一部按钮（有上一项时显示，锁定按钮上移避让），`ios-player-previous` 与下一集对称；全局播放设置新增“字幕字体”选择（`ios-playback-subtitle-font`，经 `reelnest/subtitle_fonts` 原生产生字体列表）；字幕弹层新增“字幕样式”面板（`ios-subtitle-style-sheet`，当前播放内可调字体/颜色/加粗/描边/背景/恢复默认，仅作用于本次播放）；进度条补充 VoiceOver slider 语义与增减动作。
  - **播放器基础默认与信息**：全局播放设置加入“快进/快退”“恢复回退”“显示剩余时间”“启动音量/音量设定”，写入共享 `PlaybackOptions` 并在新会话生效；底部时长按 `showRemainingTime` 显示 `-剩余时间`；设置弹层新增“播放信息”面板（`ios-playback-info-sheet`，展示条目/类型/ID/来源/容器/分辨率/编码/时长/当前画质/音轨/字幕/倍速/画面设置）。
  - **缓存与后台音频**：`ios_detail_artwork_providers.dart` 增加远程主图磁盘缓存清理（最多 120 个文件、总量约 64MB 的尽力裁剪）与“我的→存储→清除图片缓存”入口（二次确认、结果提示）；`AppDelegate.swift` 监听 `AVAudioSession` 中断/路由变化/媒体服务重置并通过 `reelnest/playback_audio` 通知 Dart，`PlaybackAudioSession` 提供事件流，`IosPlaybackBackend` 在中断开始或旧输出设备丢失时暂停、允许恢复时继续播放，暂停/恢复仍走共享进度保存。
- 验证：
  - `flutter analyze --fatal-infos` 无问题。
  - 全量 `flutter test`：**1722 通过、48 跳过、0 失败**（最终追加播放信息/基础默认后复跑）。
  - 新增/扩展测试：`ios_library_test.dart`（渐进加载三页、单项快捷操作、批量想看/移出及确认取消）；`ios_home_test.dart`（剧集批量进度取消、首页离线缓存提示）；`ios_source_sheets_test.dart`（添加服务器→扫描、设置范围变化才扫描/取消不扫描、连接失败本地网络提示）；`ios_playback_settings_test.dart`（字幕字体选择与持久化、快进/快退、恢复回退、显示剩余时间、启动音量）；`ios_player_test.dart`（上一集/上一部、播放中字幕样式面板、播放信息面板、隐藏/切换）；`ios_shell_test.dart`（设置页清除图片缓存确认/结果）；`ios_playback_backend_test.dart`（音频中断开始/允许恢复/输出丢失暂停）。
  - 模拟器（iPhone 16 Pro / iOS 27.2）：`integration_test/ios_shell_smoke_test.dart` 通过（Xcode 构建含新的原生音频通知监听，真实应用启动与页面切换正常）；临时字幕样式预览通过并截图 `apps/client/build/ui-review/c-fixes/fix-subtitle-style-sheet.png`（字体列表来自真实系统字体通道）；临时预览与日志已删除。
- 未完成/后续（C2 剩余项）：
  - 单条目内多 `MediaSources` 版本/分卷选择、首页/搜索/最近卡片级去重、Emby `/Items/Resume` 续播顺序尚未实现；
  - Plex 的季元数据/相关影片/Logo/RemoteImages/收藏/清晰度能力降级仍待产品或连接器补齐决策；
  - 播放器全局画面显示与音画延迟默认项、截图/A-B 循环/逐帧/均衡器等桌面进阶工具未纳入本轮；全局字幕样式只在当前播放会话内可调，全局设置新增字体选择与基础播放默认；
  - 真实服务器与真机未复验；原生音频中断/输出路由事件仅通过 Dart 事件模拟与模拟器编译验证，真机来电/耳机拔出行为待实机验证；缓存裁剪为尽力而为，未做并发文件锁竞争测试。

### iOS C2 收口补充：续播顺序、Plex 季、卡片去重与精确控制（2026-12-30）

- 完成内容：
  - **Emby/Jellyfin 续播顺序**：`RemoteMediaClient`/`EmbyClient` 新增 `resumeItemIds` 读取 `Items/Resume`（Recursive、Episode、Video、ParentId、Limit），Plex 返回空由本地规则兜底；`EmbyConnectionRepository.resumeItemIds` 走前台读取；`iosSeriesResumeProvider` 优先按服务器 Resume 顺序匹配未看完的本机剧集，失败/为空时保留原有本地最近/进度规则。
  - **Plex 季元数据**：`PlexClient.seasons` 读取 `/library/metadata/{id}/children`，解析 `type=season` 的 ratingKey/title/index/summary/thumb/art 并按季号排序，返回 `EmbySeason`；Plex 其它详情增强（similar/logo/remoteImages/favorite/清晰度）仍维持降级。
  - **卡片级多分卷去重**：新增 `dedupeIosMovieWorkCards`，复用 `buildIosMovieWork` 的同来源/年份/TMDB 兼容与歧义规则，将同一作品的 CD/Pt/上中下分卷折叠为单张卡片；接入首页 Hero/内容行、搜索结果分组、最近浏览/最近播放；普通影片、跨来源或歧义分卷不合并。
  - **精确/节奏控制**：播放器“更多设置”新增 A-B 循环（点按依次设置 A/B/重新开始，显示清除行）与上一帧/下一帧控制，复用共享 `PlaybackSession.cycleABLoop`/`clearABLoop`/`stepFrame`。
- 验证：
  - `flutter analyze --fatal-infos` 无问题。
  - 全量 `flutter test`：**1727 通过、48 跳过、0 失败**（新增 5 项测试：Emby Resume 解析与服务器顺序优先、Plex 季子项解析、多分卷卡片去重/跨来源不合并）。
  - 模拟器（iPhone 16 Pro / iOS 27.2）：`integration_test/ios_player_preview_test.dart` 通过并截图 `apps/client/build/ui-review/c2-fixes/ios-player-settings.png`（更多设置显示 A-B 循环、上一帧/下一帧、播放信息、播放统计、从头播放）。
- 仍未完成/限制：
  - 单条目内多 `MediaSources` 版本/分卷选择；
  - Plex 的 similar/logo/RemoteImages/收藏/清晰度能力仍为已知降级；
  - 播放器全局画面显示/音画延迟默认、截图保存入口、均衡器未实现（A-B 循环/逐帧已完成）；
  - Resume 与 Plex 季仅以本地协议夹具测试，真实 Emby/Jellyfin/Plex 服务器与真机未复验。

### iOS C2 剩余项收口（2026-12-30）

- 背景：继续完成 C2 剩余项，补齐单条目多 `MediaSources` 版本选择、Plex 详情能力、全局画面/音画同步默认、截图保存入口与均衡器；共享层新增参数/字段保持向后兼容，桌面端默认行为不变。
- 完成内容：
  - **多 MediaSources 版本选择**：`EmbyDetail` 新增可选 `EmbyMediaSource` 列表（id、安全文件名、容器、大小、码率、宽高、视频/音频编码；跳过无效 id，不保存原始路径/URL），JSON 缓存向下兼容；`EmbyClient`/`PlexClient` 都从 `MediaSources`/多个 `Media` Part 填充。新增 `PlaybackMediaSourceSelection` 与 `IosPlaybackRequest.source`，`IosPlaybackBackend.open`/`PlaybackSession.open` 接收并应用播放源覆盖（同步覆盖 `mediaSourceId`、容器、分辨率、编码、码率），覆盖版本时跳过旧缓存、切换版本会强制重开活动会话；电影详情与剧集详情新增“版本”横向选择条（`ios-detail-versions`、`ios-detail-version-{id}`），播放按钮把所选版本传入播放器；播放/进度/服务器字幕/播放信息均使用所选媒体源，`EmbyDetail` 选择指定 `mediaSourceId` 时仍按目标源解析流信息。
  - **Plex 详情增强**：`PlexClient` 新增 `/library/metadata/{id}/related` 解析（Hub 中 movie/show，排除自身与剧集，映射 `EmbySimilarItem`）；`plexItem` 识别 `<Image type="clearLogo">`/`clearLogo` 并在详情标记 Logo，`PlexClient.logo` 按同源相对/同源绝对路径取图（仅允许同源或白名单公开 HTTPS 图片域名，不带凭据到外部）；`remoteImages` 仍返回空。电影详情新增“相关影片”横向条（`IosRelatedStrip` 从剧集页提取共享，Emby/Plex 均可用）；Plex 多 `Media`/`Part` 进入版本选择。Plex 收藏保持本机同步（既有行为）；Plex 转码/清晰度保持仅原画直连的明确降级。
  - **全局画面显示与音画同步默认**：iOS 播放设置新增“音画同步默认”（音频延迟/字幕延迟/字幕大小/字幕位置，写入 `videoDefault*` 并新增事务式 `PlayerPreferencesRepository.rememberTiming`）与“画面显示默认”（画面比例/黑边裁切/去隔行/画面旋转/镜像翻转，写入共享显示默认），打开新会话时套用；播放器内仍只作用于本次播放。
  - **截图保存到相册**：`Info.plist` 新增 `NSPhotoLibraryAddUsageDescription`；`AppDelegate` 新增 `reelnest/screenshots` 通道（`saveToPhotos` 请求 `.addOnly` 授权后以 `PHAssetChangeRequest` 写入照片图库，返回安全错误码）；新增 `PlatformIosScreenshotSaver`、`iosScreenshotSaverProvider` 与 `ios_screenshot_sheet.dart`（`ios-screenshot-sheet`：带字幕/纯视频/窗口所见选择 + 取消/保存到相册，结果 HUD 提示，失败保留面板并显示安全错误，临时截图文件保存后清理）；播放器“更多设置”新增“截图”入口；全局播放设置新增“截图内容”默认；iOS `RuntimeStoragePaths.screenshots()` 使用应用支持目录下的临时 `screenshots` 目录。截图内容在播放器内会话级生效，全局默认在下次打开生效。
  - **均衡器**：iOS 播放设置新增“音频均衡器”启用开关与 8 个 firequalizer 预设（`ios-playback-equalizer-enabled`、`ios-playback-equalizer-preset`），保存到共享 `VideoEqualizerSettings` 并在新会话加载；播放器音频弹层“音频设置”新增“均衡器”展开项（启用/关闭与预设列表，`ios-player-audio-equalizer-*`）；iOS 会话内均衡器调整按 `persistPlaybackAdjustments` 仅作用于当前播放，不回写全局默认（桌面默认仍持久化）。
- 验证：
  - `flutter analyze --fatal-infos`：无问题。
  - 全量 `flutter test`：**1734 通过、48 跳过、0 失败**（较上轮新增 7 项：Emby MediaSources 解析/缓存/脱敏、Plex 多版本/clearLogo/related、iOS 播放源覆盖 URL/元数据、会话作用域均衡器/截图不写全局、全局显示/同步/均衡器/截图设置持久化、iOS 播放器截图保存与均衡器交互、活动会话切换播放源强制重开）。
  - 模拟器（iPhone 16 Pro / iOS 27.2）：`integration_test/ios_shell_smoke_test.dart` 通过（含新增 Photos 通道的 Xcode 构建与真实应用壳层启动）；临时预览 `_ios_c2_preview_test.dart` 通过并截图 `apps/client/build/ui-review/c2-remaining/`：`c2-settings-sync.png`、`c2-settings-display.png`、`c2-settings-equalizer.png`、`c2-settings-screenshot.png`（全局播放设置新分区）、`c2-detail-versions.png`（版本条与相关影片条）、`c2-player-audio-equalizer.png`（音频均衡器预设与选中态）、`c2-player-screenshot-sheet.png`（截图保存面板）；临时测试与日志已删除。
- 未完成/限制：
  - Plex 仍不支持转码/清晰度切换与 RemoteImages 远程海报（明确降级）；Plex 收藏仅本机保存。
  - 截图写入相册使用系统 `.addOnly` 授权，模拟器未验证真实相册写入与权限弹窗，真机需复核；播放器截图引擎对 iOS 实机解码/字幕样式截图仍待真机验证。
  - 均衡器实际 firequalizer 音频处理依赖媒体引擎，模拟器只验证 UI/会话/持久化，真机音效需复核。
  - 新增 `MediaSources` 版本选择、Plex related/clearLogo、截图通道与均衡器仅由夹具/单测或合成预览验证，尚未用真实 Emby/Jellyfin/Plex 联调；所有 C 变更仍未提交/push。

### 真实 Emby C2/合并后只读联调（2026-12-31）

- 环境：iPhone 16 Pro / iOS 27.2 模拟器；用户此前提供的真实 Emby 服务器，普通测试账号；沿用 `EMBY_LIBRARY_ID=3`（动画电影）。临时测试 `apps/client/integration_test/_real_emby_c2_test.dart` 与权限 600 的 `/tmp/reelnest_emby_defines.json` 通过 `--dart-define-from-file` 注入（凭据仅在进程内配置）；使用内存 SQLite 与内存凭据仓库覆盖来源存储，来源 `RemoteTraceSyncMode.disabled`、元数据/健康写入关闭，未执行收藏/已看/进度写回或选库保存，属于只读联调。
- 通过项（`flutter test integration_test/_real_emby_c2_test.dart -d <iPhone 16 Pro>` → `All tests passed`）：
  - **连接与选库**：真实认证成功，读取 11 个服务器媒体库，记录已选 1 个库（ID 3）。
  - **同步**：真实同步该库 869 项（`imported=869`、`skipped=0`、`errors=0`、`lastScan=true`）。
  - **浏览**：`EmbyBrowseRepository.open` 首屏返回 60 项。
  - **详情与 C2 字段**：连续读取 3 个电影详情，均解析到真实 `MediaSources`/`versions`/音视频流/演职信息；其中 3 个详情均返回 12 条相关影片；2 个详情带 Logo 且实际取到图片字节（60365、64024 字节）；2 个无本地海报条目通过 RemoteImages 分别得到 199、8 个远程图片候选；本次 3 个样本均为单媒体源（`multiSource=0`），多版本切换仅由夹具/单测覆盖。
  - **续播接口**：`EmbyConnectionRepository.resumeItemIds`（`/Users/{uid}/Items/Resume`）真实返回 6 条剧集 ID。
- 清理：临时测试、临时 `defines` 文件、运行日志与截图脚本均已删除；卸载模拟器应用并关闭模拟器；扫描整个 worktree 命中 4 个含凭据编译缓存（3 个 `build/ios/.../kernel_blob.bin` 与 1 个 `.dart_tool/flutter_build/.../app.dill`）并已删除，仓库及其他源码位置 0 处凭据残留；未向真实服务器写入收藏/已看/进度。
- 未验证/限制：本轮为数据层只读联调，未进行真实 UI 页面截图、真实播放流/音轨/字幕/画质切换与播放器设置/截图/均衡器联调；未验证多版本（多 MediaSources）真实样本、真实剧集季集/相关影片详情 UI、写回操作及 iPhone 16 Pro 真机；Jellyfin/Plex 仍待服务器环境。

### 真实 Emby 播放联调（2026-12-31）

- 环境：iPhone 16 Pro / iOS 27.2 模拟器；同一真实 Emby 服务器（库 3，动画电影），临时 `integration_test/_real_emby_playback_test.dart` 与 `/tmp/reelnest_emby_defines.json`（600 权限）通过 `--dart-define-from-file` 注入；内存 SQLite/内存凭据，来源 `RemoteTraceSyncMode.disabled`，只读联调，不向服务器写回。
- 真实播放项：使用同步得到的条目 `2432`（约 25:09，`1.16 GB`）通过 `IosPlayerPage` + 真实 `MediaKitVideoEngine` 播放；播放启动、位置推进、暂停/恢复、seek 到 8 秒、本地进度保存（8000 ms）均通过；测试后校验 `Track` 与 UI 状态无异常。
- 联调结果：
  - 轨道：真实引擎回传音频轨 2 条、内嵌字幕 35 条；第二条音轨切换回读成功；第一条字幕选择回读成功；服务器字幕接口返回 35 条。
  - 播放器功能：真实画面截图 `session.captureCurrentFrame()` 成功，生成有效 PNG（约 2.40 MB，测试后删除临时文件）；均衡器切换摇滚预设并恢复成功；画面比例切换 `16:9` 并恢复成功；字幕样式加粗/黄色并恢复成功；播放信息面板 `ios-playback-info-sheet` 正常打开。
  - 清理：临时测试、defines、日志与截图文件删除；卸载模拟器应用并关闭模拟器；扫描 worktree 删除含凭据编译缓存（kernel_blob/app.dill），仓库无凭据残留。
- 限制：未测试真实转码/清晰度切换（测试账号无转码权限）、截图写入系统相册权限流程、真机。

### 真实 Emby 复测（2027-01-02）

- 环境：iPhone 16 Pro / iOS 27.2 模拟器；同一真实 Emby 服务器（库 3 动画电影）；临时只读测试与 `/tmp/reelnest_emby_defines.json`（600 权限）通过 `--dart-define-from-file` 注入，使用内存 SQLite/内存凭据与 `RemoteTraceSyncMode.disabled`，未向服务器写入。
- 数据只读复测通过：连接 11 个库、选中 1 个库；同步 869 项（`errors=0`、`lastScan=true`）；首屏浏览 60 项；3 个电影详情的 `MediaSources`/版本/流/演职信息、相关影片均返回 12 条；2 个 Logo 实际取图（60365 / 64024 字节）；2 个无海报条目 RemoteImages 返回 199 / 8 个候选；Resume 返回 6 条。3 个样本仍均为单媒体源。
- 真实播放复测通过：条目 `2432`（1509920 ms，1.16 GB）通过真实 `MediaKitVideoEngine` 播放；时钟推进、暂停/恢复、seek 8 秒、2 条音频轨及切换、35 条内嵌字幕及选择、35 条服务器字幕、真实截图 PNG（2422837 字节）均通过；均衡器摇滚预设、画面 16:9、字幕加粗/黄色、播放信息面板均通过；本地保存位置 9426 ms、时长 1509920 ms。
- 清理：临时测试、defines 文件与运行日志删除；卸载模拟器应用并关闭模拟器；扫描 worktree 命中并删除 6 个含凭据编译缓存（3 个 `kernel_blob.bin`、3 个 `app.dill`），仓库无凭据残留。
- 限制：仍为只读联调；真实转码/清晰度、多 `MediaSources` 真实样本、截图写入相册权限、写回操作、真机与 Jellyfin/Plex 未验证。

## 记录模板

```text
日期 / 提交：
设备或模拟器：
验证项：
结果：
未通过或未覆盖：
```
