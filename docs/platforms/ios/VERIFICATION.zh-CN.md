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

## 记录模板

```text
日期 / 提交：
设备或模拟器：
验证项：
结果：
未通过或未覆盖：
```
