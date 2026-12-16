# 原版一致性核对清单

- 状态：Active
- 负责人：项目一致性与文档维护者
- 最后更新：2026-12-16
- 原版基线：`64f8ee258d87389414d5e06740a89f59cd857612`
- 权威范围：原版源码入口、模块迁移状态与一致性缺口

原仓库只读；不采用此前新增的系列摘要服务端接口。本表区分“找到入口”“读过规则”“已迁移”“已验证”“已完成原版对照”，文件存在、测试通过或构建成功均不代表功能/UI 完成。

范围更新（2026-12-16）。首页视觉参数仅作设计参考，功能与交互按[首页验收决定](../modules/home/HOME_UI_SCOPE.zh-CN.md)核查。

范围更新（2026-12-05）。ReelNest Server 及其来源入口已移出产品与验收范围。原 MediaLIB Server 对照仅用于历史追溯。

2026-11-02 URL poster：Windows 定向交付通过（14文件157/157，analyze/format/diff-check、Release 55.6秒及五秒 smoke通过）。完整测试仍有限制：默认全量最后1299/18/1，失败发生于 home UI 加载阶段；恢复组截图并发保存旧用例偶发且未定位根因，decoder deadline 最后改动后未重跑全量。macOS/Linux 原生、真实可见 UI、公网验收待，详见[专项计划](../modules/sources/URL_VIDEO_SOURCE_PLAN.zh-CN.md#当前验证)。
## 当前模块摘要

| 模块 | 当前实现状态 | 主要一致性缺口 | 详细依据 |
|---|---|---|---|
| 桌面外壳与导航 | 首页、媒体源、仪表盘、设置及 Emby 来源树已接入；2026-11-01 桌面外壳/侧边栏 P0 已完成自动化与 Windows 交付验证 | 真实可见视觉、实体键鼠、高 DPI 实机及 macOS/Linux 原生验收待；音乐迷你控制、应用更新、保险库快捷锁定、赞赏和任务重试/取消等原版侧栏能力仍有缺口 | [项目结构](../ARCHITECTURE.zh-CN.md)、下方 2026-11-01 桌面外壳与侧边栏 P0 记录 |
| 首页视频 | H1 基础闭环、H2 推荐/搜索/状态、视频健康评分及 H3 布局编排已接入；照片墙按用户决定移除 | 手动与智能集合、音乐入口已接入。待验导航恢复、编排、排序、断网重连及原生交互 | [首页计划](../modules/home/HOME_IMPLEMENTATION_PLAN.zh-CN.md)、[健康评分](../modules/system/HEALTH_SCORE.zh-CN.md)、[编排](../modules/home/HOME_LAYOUT_EDITOR.zh-CN.md)、[运行状态](../modules/home/HOME_RUNTIME_STATUS.zh-CN.md)、[搜索记录](../modules/home/HOME_SEARCH.zh-CN.md) |
| 公共视频分类 | 2026-11-04 授权批次功能已实现，Windows 定向交付验证通过：七类本地/URL 公共顶层视频入口；远程、隐私和子条目隔离 | 全量未覆盖最后 UI 路由/retry 调整；人工 UI/鼠标、真实媒体播放、macOS/Linux 原生验收待；智能/手动集合为独立批次 | [公共分类计划](../modules/collections/PUBLIC_VIDEO_CATEGORIES.zh-CN.md)、[阶段记录](../archive/NEXT_STAGE.zh-CN.md#2026-11-04-公共视频分类导航与浏览-windows-定向交付验证通过) |
| 本地媒体源 | 目录选择、扫描、索引、浏览、健康、三步来源向导及来源策略保存已接入；URL poster 于2026-11-02完成 Windows 定向交付（14文件157/157、analyze/format、Release/smoke通过） | decoder deadline 最后业务改动后未重跑全量；最后全量不全绿，专项恢复组的截图并发旧用例仍有未定位的偶发失败。真实可见UI、公网及 macOS/Linux 原生验收待；来源策略执行服务、macOS持久授权、移动盘/NAS也仍待 | [本地来源](../platforms/macos/LOCAL_SOURCES.zh-CN.md)、[URL 视频来源计划](../modules/sources/URL_VIDEO_SOURCE_PLAN.zh-CN.md#当前验证)、下方 2026-11-01 来源行 P0 记录 |
| 本地视频播放器 | 播放、续播、字幕/音轨、队列和基础设置已接入；章节/书签、循环及逐帧底层与首批 UI 已接入 | 在线字幕、时间轴预览、片头片尾策略、剩余原版控制/窗口能力、macOS/Linux 原生及完整视觉待完成 | [播放器盘点](../modules/playback/PLAYER_STATUS.zh-CN.md)、[高级播放首批](../modules/playback/PLAYER_PRECISION_BACKEND.zh-CN.md) |
| Emby 视频 | 登录/选库、同步/浏览、详情、播放/状态、字幕、缓存/离线及批量操作已接入 | 真实 Emby 完整 V6、公共集合依赖、三端原生和 UI 对照待完成；公共本地/URL 视频分类为独立开发批次 | [Emby 导航](../modules/emby/EMBY_NAVIGATION.zh-CN.md)、[平台矩阵](../VERIFICATION.zh-CN.md)、[公共分类计划](../modules/collections/PUBLIC_VIDEO_CATEGORIES.zh-CN.md) |
| Jellyfin | 原版入口和范围已确认 | 独立协议差异、连接/浏览/播放/状态及 UI 尚未迁移 | `EmbyService.swift` 及调用链 |
| Plex | 原版入口和范围已确认 | 地址/Token 认证、选库、浏览、播放和状态尚未迁移 | `PlexService.swift` |
| ReelNest Server | 已取消，保留入口隔离测试 | 无迁移任务 | [Mlink 历史记录](../archive/MLINK_CONNECTION.zh-CN.md) |
| 音乐 | 已有远程音乐同步数据必须保留 | 本地/远程浏览、分组、队列、播放、歌词和 UI 作为独立模块待迁移 | `MusicLibraryView.swift`、`MusicPlayerView.swift` 等 |
| 相册 | 2026-10-12 用户明确暂不实现，来源照片入口及首页照片墙已移除 | 移出当前计划与验收范围，恢复需用户重新确认；保留既有数据识别和隔离 | [项目范围](../PROJECT_SCOPE.zh-CN.md) |
| 公共搜索与集合 | 首页已有跨来源视频搜索；公共分类 Windows 定向交付已通过；智能视频合集功能接入并完成 Windows Release/smoke，相关四文件33项、全量1,365通过/18跳过 | 真实媒体播放、人工 UI/实体交互、macOS/Linux 原生验收待；音乐/人物搜索及其他集合操作仍待 | `GlobalSearchView.swift`、集合相关 View、[公共分类计划](../modules/collections/PUBLIC_VIDEO_CATEGORIES.zh-CN.md)、[智能合集计划](../modules/collections/VIDEO_SMART_COLLECTIONS.zh-CN.md) |
| 健康与任务 | 视频评分公式、概览、本地/Emby 核心检查、本地重复/详情缺口、忽略恢复、HTTP(S) URL 健康检查及部分任务/缓存入口已接入；疑似重复条目核对/保留/危险确认完成 Windows 自动化与 Release/smoke 验证，后端6文件74项、`health_ui_test.dart` 14项、全量1,373通过/18跳过/0失败 | HTTP(S) URL 真实公网验收、真实媒体手动操作、原版像素对照、macOS/Linux原生验收待；第二批任务中心、第三批影视资料缺口未开发，本地数据库备份/恢复顺延；音乐、详情修复/补全、公共任务中心其他能力与通知仍待 | [健康评分与媒体库维护](../modules/system/HEALTH_SCORE.zh-CN.md)、`LibraryHealthCenterView.swift`、`BackgroundTaskCenterView.swift`、[阶段记录](../archive/NEXT_STAGE.zh-CN.md#2026-11-09-媒体库维护第一批疑似重复条目windows-验证通过) |
| 设置与引导 | 2026-11-01 设置页原版对齐 P0 已按原版顺序组织当前已实现模块并通过 Windows 自动化；2026-11-12 本地 SQLite 备份/恢复实现完成并接入 SettingsPage“数据、存储与诊断”分区，桌面启动由 `bootstrap` 注入；全量1,396通过/18 conditional skipped/0失败、备份复制失败保护5/5，analyze及531 Dart 文件格式检查通过；Windows Release/smoke通过；2026-11-16 一键清理接入同分区并按原版范围迁移，仅清理可识别的无主视频缓存组；后端/便携定向81项通过、1项条件跳过，补充缓存目录联接回归后维护任务与便携存储专项22/22通过，前端设置/任务中心9/9、健康及设置回归20/20，全量1,404通过/18条件跳过/0失败、analyze及534 Dart 文件格式检查通过；Windows Release 50.8秒及隔离 smoke 通过；2026-11-17 Windows 本地影视缺失封面与截图已实现，专项8项通过 | 备份鼠标自动化启动失败（`0x8007000F`），文件选择器/恢复按钮未实机点测；一键清理真实鼠标点击待验；本地封面全量测试和 Windows Release/smoke 待补，真实本地样片/可见设置 UI 待验；macOS/Linux 按用户要求后置；完整存储诊断、引导、主题预设、语言、音乐/隐私/关于仍有缺口 | `SettingsView.swift`、`PrivacyLockView.swift`、`OnboardingView.swift`、[本地封面与截图计划](../modules/metadata/LOCAL_VIDEO_ARTWORK_PLAN.zh-CN.md)、[一键清理阶段](../archive/NEXT_STAGE.zh-CN.md#2026-11-16-一键清理)、[本地备份/恢复阶段](../archive/NEXT_STAGE.zh-CN.md#2026-11-12-本地-sqlite-数据库备份与恢复自动化与-windows-release-验证通过)、下方设置页 P0 记录 |
| UI 一致性总验收 | 已迁移部分参数和组件，存在组件自动化 | 所有模块均未完成 Windows/macOS/Linux 的 V7 总验收 | [平台矩阵](../VERIFICATION.zh-CN.md) |

数据身份和持久化规则见[数据字典](../DATABASE.zh-CN.md)。模块进入开发或重大补齐时，使用[模块规格模板](../templates/MODULE_SPEC_TEMPLATE.zh-CN.md)逐项记录原版依据、规则、状态和验收证据。

## 2026-11-02 前端 P0 收口：健康/任务中心与共享弹窗

健康中心 loading/error/empty 状态使用稳定高度状态面。任务中心补齐页头取消扫描、危险态清除记录、运行中任务优先说明、总数 badge、进度槽位及适配窄窗口/200%文字缩放的响应式任务行；任务业务规则没有变化。`AppInlineNotice` 操作统一为 `SourceSheetButton` 并在窄窗/高文字缩放时换行，确认框危险操作使用统一危险按钮。来源别名和自动缓存弹窗统一22px圆角、边框、透明 surface tint 和窗口 inset，高缩放内容可滚动。

全局自动化覆盖 sidebar/settings/sources/health/task/dialog，包含浅深色、Windows/macOS/Linux Flutter平台变体、200%文字缩放和高 DPI，73 tests passed；定向 analyze 11项、0 issues。Windows Release 构建成功，产物 `apps/client/build/windows/x64/runner/Release/reelnest.exe`，耗时52.1秒。平台变体和自动化通过不代表 macOS/Linux 真机验收；原生平台与可见 UI 人工验收仍待完成。详见[阶段记录](../archive/NEXT_STAGE.zh-CN.md#2026-11-02-前端-p0-收口健康任务中心与共享弹窗自动化通过)。

## 2026-11-01 设置页原版对齐 P0 状态

对照原版 `E:/workspace/829304/MediaLib/MediaLib/Views/SettingsView.swift`，当前已实现的设置模块按外观、视频播放与缓存、媒体库更新、元数据与匹配、字幕下载、数据/存储/诊断的顺序组织。该顺序不代表其中所有原版设置均已迁移；音乐、缩略图、隐私、关于等未实现内容继续列为待办，本批没有新增功能或改变默认值、业务规则。

页面统一固定172px页头、122px模糊遮罩、最大860px内容宽，沿用28/50左缩进、54px图标和18px圆角卡片；共享设置菜单、文本框、按钮与固定高度反馈槽。长路径截断并提供 Tooltip，布局适配窄屏和高文字缩放。菜单支持 Menu/Shift+F10；页面返回恢复滚动位置和最后文本焦点，目录选择器/确认弹窗关闭后焦点回到触发控件；Reduce Motion 关闭设置过渡。

设置定向59/59，全量 `flutter test` 1307 passed / 15 skipped / 0 failed，`flutter analyze` 0 issues。Windows Release 42.9秒；2026-11-01 22:59:13.8929457 +08 五秒 hidden smoke responding=true、closedNormally=true、ExitCode=0。发行打包白名单规则经核对：仅允许 `reelnest.exe`、DLL 和 `data/`，排除登录态、缓存及 PDB。自动化和 Windows 交付验证通过不等于 macOS/Linux 原生验收；可见 UI、实体键鼠、高 DPI 实机和长服务器名称真实数据仍待核对。详情见[阶段记录](../archive/NEXT_STAGE.zh-CN.md#2026-11-01-设置页原版对齐-p0windows-自动化与交付验证通过)。

## 2026-11-01 桌面外壳与侧边栏 P0 状态

按原版 `ContentView.swift` 保持236/252/272侧栏宽度、22子项缩进及分组、行距、圆角和颜色规则。`AppSidebarRow` 为 hover、press、selected、focus、disabled 提供明确状态，长标题截断并显示 Tooltip。底部 `SidebarStatusCard` 随 text scale 1.0–2.0稳定使用58–80px高度，使轮换/进度变化不推动导航列表。桌面侧栏支持隐藏和恢复，保留当前路由、来源子树、Emby展开态、滚动控制器与用户调整宽度；Reduce Motion 时长为零。

远程目录错误重试使用统一侧栏行。ReadingOrder 方向键、Enter/Space 与鼠标、右键、Menu、Shift+F10 已覆盖；弹出菜单由 Flutter 默认处理 Escape。导航结构、来源业务、照片/音乐范围不变。

自动化覆盖明暗主题、1088×720、2× DPR、200% text、Windows/macOS/Linux Flutter平台变体。定向65项通过，全量1299 passed / 15 skipped / 0 failed，`flutter analyze` clean；Windows Release51.9秒和2026-11-01 22:11:36.1965852 +08五秒 hidden smoke通过。Flutter平台变体不代表三平台原生验收；真实可见视觉、实体键鼠、高 DPI 实机、真实服务器及 macOS/Linux 原生验收仍待。详见[阶段记录](../archive/NEXT_STAGE.zh-CN.md#2026-11-01-桌面外壳与侧边栏-p0windows-验证通过)。

## 2026-11-01 来源管理 SourceRow P0 状态

对照原版 `E:/workspace/829304/MediaLib/Sources/MediaLib/Views/SourcesView.swift`，本地、URL、Emby、Jellyfin、Plex 来源行共用一套布局和交互骨架。状态徽标覆盖可访问/不可访问、链接健康、扫描/同步等待中、运行中、失败和取消；固定详情槽承载路径/消息/进度文本，3px进度线叠在行底部而不影响行高。窄布局、大字号和长文案截断/Tooltip 均有回归，200%文字缩放通过。远程标题显示来源类型名，别名保留在侧栏。

行内仅有“来源操作”菜单入口，菜单收纳设置/管理、扫描/同步/取消、编辑名称、重新定位、重新认证与移除，并支持鼠标、右键、Menu键和 Shift+F10。远程移除显示“断开并移除”，调用既有确认流程，不引入新断连协议。hover、按压、焦点、工作中与 Reduce Motion 状态按原版规则处理；来源业务操作不变。

SourceRow专项4/4，来源/连接/队列/生命周期组合57/57，Emby导航/明暗主题/Windows/macOS/Linux Flutter平台变体组合32/32；全量1291 passed / 15 skipped / 0 failed，`flutter analyze` clean，`git diff --check` 无空白错误（只有既有 CRLF 提示）。Windows Release47.1秒、17:24:01 +08五秒 hidden smoke 窗口响应/正常关闭/ExitCode 0。Flutter平台变体自动化不等于 macOS/Linux 原生验收；可见 UI/实体键鼠、真实服务器及高 DPI 人工视觉仍待。详情见[本地来源阶段记录](../archive/NEXT_STAGE.zh-CN.md#2026-11-01-来源管理-sourcerow-p0windows-定向交付验证通过)与[本地来源文档](../platforms/macos/LOCAL_SOURCES.zh-CN.md#2026-11-01-来源管理-sourcerow-p0windows-定向交付验证通过)。

## 历史审计记录

以下内容保留 2026-10-05 至 2026-10-10 的逐步核对过程。段落中的“本批”“当前”“未接入”只描述当时状态；当前实现结论以上方摘要和最新模块文档为准。

### 初始页面与依赖盘点

原路径相对 MediaLib 仓库；Flutter 路径相对 `apps/client/lib`。

| 模块 | 原入口/依赖 | Flutter 现状与待办 |
|---|---|---|
| 导航、侧栏、窗口 | `Sources/MediaLib/Views/ContentView.swift`、`NativeSidebarMaterialHost.swift` | `shell/` 仅有三项导航，需修正；本批只迁移桌面判定与最小内容尺寸，完整来源树、侧栏材质、状态中心未迁移 |
| 首页 | `Views/HomeView.swift`、`HomeVividComponents.swift` | `features/home/` 已接入首页主流程，剩余行为核查见 M2-8 |
| 视频浏览/详情 | `Views/LibraryView.swift`、`PosterGridView.swift`、`DetailView.swift`、`EpisodeListView.swift` | 对照现行 `features/sources/presentation/` 下的媒体库及详情页 |
| 视频集合与操作 | 智能合集规则/动态结果及手动合集 CRUD 均已接入；智能合集 Windows Release/smoke 和全量自动化通过 | 真实媒体播放、原版像素/实体交互、macOS/Linux 原生验收待；其他菜单/封面仍需逐项对照 | [智能合集计划](../modules/collections/VIDEO_SMART_COLLECTIONS.zh-CN.md)、[手动合集计划](../modules/collections/MANUAL_VIDEO_COLLECTIONS.zh-CN.md) |
| 音乐 | `Views/MusicLibraryView.swift`、`MusicPlayerView.swift`、`MusicSmartPlaylistSheet.swift`、`MusicTagScraperSheet.swift` | 未迁移；歌词、队列、智能歌单、标签依赖仍需细分 |
| 相册 | `Views/AlbumLibraryView.swift`、`JustifiedPhotoGrid.swift`、`MediaImageViewer.swift`、`SystemPhotoLibraryView.swift` | 当前只有基础文件索引；原相册和系统照片库未迁移，跨平台差异待核对 |
| 媒体源 | `Views/SourcesView.swift`、`App/AppState.swift` | `features/sources/` 基础功能可用，但当前表单、来源行和连接状态仍不一致；见下表 |
| 扫描、索引 | `Sources/MediaLibCore/Models/MediaSource.swift`、`Services/MediaScanner.swift`、`FilenameParser.swift` | `domain/`、`sources/`、`storage/` 可复用；本批迁移过滤规则和成功清理语义，元数据/系列模型未完成 |
| Emby/Jellyfin | `Sources/MediaLib/App/EmbyService.swift` 及 AppState 调用链 | 未接入独立客户端；认证、选库、同步及限制状态待逐项迁移 |
| Plex | `Sources/MediaLib/App/PlexService.swift` | 未迁移；原来源配置用服务器地址和 Token，不能替换成账号密码表单 |
| 可选 ReelNest Server | 原 MediaLIB Server：`Sources/MediaLib/App/MlinkDiscoveryService.swift` 及原连接器调用链 | 已取消。原型保留于 Git 历史 |
| 播放器 | `Views/PlayerView.swift`、`PlayerControllerSupport.swift`、`MpvMetalRenderer.swift`、`PlayerWindowActions.swift` | 未迁移；跨平台渲染和窗口适配待核对 |
| 健康、任务 | `Views/LibraryHealthCenterView.swift`、`BackgroundTaskCenterView.swift` | 本地文件健康/影视缺口、来源参与与忽略已接入；仪表盘仅本地监测区域，完整任务中心及其他健康分类仍未迁移 |
| 搜索、隐私、设置、引导 | `Views/GlobalSearchView.swift`、`PrivacyLockView.swift`、`SettingsView.swift`、`OnboardingView.swift` | 仅临时主题设置；其余待逐项审核与迁移 |
| 公共视觉 | `Views/DesignSystemTokens.swift`、`AppColors.swift`、`AppTheme.swift`、`AppButtonStyles.swift`、`VividIconLibrary.swift` | 少量参数已引用；Material 控件、临时图标、背景不算原版复刻 |

上表中 `Views/` 和 `App/` 缩写均位于 `Sources/MediaLib/` 下。非本批模块目前只定位入口，不能标为完整审计。

### 已阅读的导航与窗口规则

`ContentView.navigationRoot`：

- “媒体库”包含首页及视频分组。视频子项按 `visibleVideoSections` 产生，在看/未看/已看为页内筛选，不重复放进侧栏；没有视频时显示“暂无视频”。
- 视频分组还包含智能集合、手动集合与原创建入口。
- 音乐、相册按原可见条件显示；相册含全部/照片/录像。音乐含原分类及智能歌单。
- 每个远程来源有独立来源树，不能压成一个“服务器”页面。
- “管理”包含媒体源、片库健康、设置。侧栏底部保留状态/播放卡片。
- 侧栏宽度最小 236、理想 252、最大 272；条目字体 13.5/semibold，子项缩进 22，横纵内边距 10/9，圆角 12。仅抄渐变色不构成组件迁移。
- `MainWindowToolbarVisibilityGuard.minimumContentSize` 为 **1088×720** 内容逻辑尺寸；原生窗口框需额外计算。不存在按 760 宽度切换移动底栏的原规则。

本批将 Windows/macOS/Linux 选择桌面 Shell 与宽度解耦，并在三个原生 runner 设置最小内容尺寸。Windows 按当前 DPI 加上边框尺寸；首次创建也按内容尺寸计算。macOS/Linux 尚需在对应设备验收。

### 已阅读的媒体源与向导规则

| 部分 | 原行为 | 迁移状态 |
|---|---|---|
| 来源页面 | “添加媒体源…”、“扫描全部”；连接/断开两个分组；扫描进度与原空态 | 已接入页头操作和分组；来源主页 `SourceRow` 仍是过渡实现，原版逐像素/逐交互对照待完成 |
| 入口 | 原版包含本地目录、网络视频地址、网络设备、Emby、Jellyfin、Plex、原 MediaLIB Server | 当前来源以[项目边界](../PROJECT_SCOPE.zh-CN.md)为准，原服务端入口已取消 |
| 步骤 | 来源 → 连接/本地目录与分类 → 设置；URL 视频按原版跳过设置 | 当前已实现三步向导及对应上/下一步返回；未实现连接器不提供假成功 |
| 尺寸 | sheet 宽 620、最大高 680；正文滚动上限 460；来源卡最小宽 188/高 88 | 已接入向导步骤视觉；来源主页卡片和全页仍待原版逐项对照 |
| 本地连接 | 原生目录多选，按目录名自动命名；显示前 4 个目录名，剩余数量汇总 | 已接入 `getDirectoryPaths`、配置区域及步骤间返回；真实原生多选弹窗仍待实机验证 |
| 本地分类 | 自动、电影、电视剧、动漫、纪录片、综艺、其他视频、音乐、照片、其他、保险库 | 本地配置区域已接入分类与保存；SF Symbols 和保险库解锁/隐藏规则仍有缺口；照片入口遵循项目范围决议 |
| 添加多个目录 | 忽略已存在路径；无新路径时提示重复；新增来源进入扫描队列 | 批量保存/自动命名/去重/顺序扫描已接入；重复来源不覆盖原设置，部分失败与重试行为保持；真实原生多选弹窗仍待实机验证 |
| 参与策略 | 自动扫描、元数据、健康、优先写回；照片/家庭视频按既有约束规范化元数据选项 | 向导第三步可选择并持久化 `autoScan`、`includeInMetadataFetch`、`includeInHealthCheck`、`preferMetadataWriteToSource`；SourceOptions 无 schema 变化。保存策略不等同于相应元数据执行服务全部验收 |
| 本地来源设置 | 只有分类与参与策略；取消不写入，保存先关闭弹窗；空闲保存不自动扫描 | 策略可在向导设置页确认并保存；既有来源设置协调行为见实现状态文档，来源主页行视觉仍待逐项对照 |
| 远程策略 | 远程痕迹同步，原默认双向；Emby 选库列表 | 数据模型及持久化已迁移，执行服务/向导仍未接入 |
| 网络设备 | 原版通过 `NSWorkspace` 打开 SMB/FTP/FTPS，再选择系统挂载目录 | Windows SMB 已接入：支持 `smb://主机/共享` 与 UNC、原版三步连接/选目录、临时无盘符 UNC 会话、DPAPI 凭据、手动重挂载/扫描重连，并复用现有扫描/索引/播放链路；目录身份变化/断线保留索引。Flutter 全量1,415通过/18条件跳过/0失败（含凭据回滚、Win32目录句柄及 SMB UI 4项），analyze、541文件格式、diff-check、Windows Release/smoke通过；真实 SMB 服务器仍未联调。Windows FTP/FTPS 未实现，方案待用户选择。详见[阶段记录](../archive/NEXT_STAGE.zh-CN.md#2026-11-16-windows-网络设备来源) |

macOS 的 security-scoped bookmark 持久授权尚未完成；不能只存路径就开放为已完成的沙盒目录来源。

后续批次已接入本地扫描队列：一个活动来源、按次序处理等待来源、重复请求去重、失败后继续、扫描前重查可达性；多选添加/批量保存已接入该队列。可达性遵循 `FileAccessService.isReachableDirectory` 的目录存在性语义，当前在页面加载/恢复前台和扫描后异步刷新；原健康模块缓存与自动重新挂载尚未迁移。

`ui/widgets/source_icons.dart` 翻译 `VividTitleIcon.sourcesObj/sourceOnObj/sourceOffObj` 的 48×48 矢量路径、填色和双层光晕参数，及 `VividIconLibrary` 中所需线性路径。`source_page_sections.dart` 对照页头/分组布局；这不代表字体、系统材质、所有动效与完整来源行已通过 macOS 原版截图对比。

### 扫描规则与本批修改

依据 `FilenameParser.isMediaFile`、`MediaScanner.minimumFileSize`、`MediaScanner.scan`、`AppState.addSources`：

| 规则 | 本批结果 |
|---|---|
| 扩展名 | 完整搬入原视频、音频、图片集合；包括旧实现漏掉的 m2ts、rmvb、mka、caf、dng 等 |
| 默认/普通来源 | 自动来源接受视频/音频，不把海报图片当媒体；音乐来源仅音频，其他视频分类仅视频 |
| 相册 | 接受图片和视频，二者均无文件大小下限 |
| 大小 | 默认视频 50 MiB；音乐新源默认 512 KiB；扫描音频使用 `min(来源阈值, 512 KiB)`；等于阈值可入库 |
| 文件名解析 | 对照原 `FilenameParser` 清理标题/年份，支持 SxxExx、中文季集、EP/E 和季目录编号；电影分类不识别剧集，系列目录优先提供剧名 |
| 索引分类 | 替换全部视频临时归入 `homeVideo` 的实现；按原扫描器保存电影/剧集类型，音乐用曲目前缀清理，相册保留原名及 photo/homeVideo 类型 |
| 数据库 | 仅维护当前初始结构，包含分类/阈值、来源策略和必填的创建/更新时间；不维护开发中间版本兼容，不自动删除本机数据库 |
| 成功清理 | 完整成功扫描删除未发现的旧索引；不再新增“待找回”条目；不删除媒体文件 |
| 失败保护 | 逐文件提交，单文件失败继续并汇总错误；离线、取消、失败不清理旧索引，保留本次已成功导入条目 |
| 进度 | 清单总数、已处理、导入、跳过和错误；隐私来源不暴露当前路径和单文件错误详情；全局进度 UI 仍待迁移 |

**仍存在的扫描差异**：

- 文件名、年份与季集解析已接入并持久化；系列父条目/分类、NFO/本地图片、按季浏览已写入代码，最新一批尚未运行验收。标题订正历史、音频标签、照片完整元数据、截图回退和在线刮削仍未迁移，不称为完整元数据链路。
- 原版解析链接目标并去重；当前内部链接跳过。原平台隐藏属性、自然顺序遍历也未完整迁移。
- `autoScan`、本地文件监控和增量扫描已实现：全局间隔默认关闭、提供原版五档；逐来源参与开关、事件合并、结构变化/溢出完整扫描回退、周期扫描与现有队列均已迁移。Native watcher 错误会脱敏记录并触发保护性全扫。Windows 定向 78/78、analyze、Release/smoke 通过；全量/native Flutter drive、可见截图、真实 NAS/移动盘及 macOS/Linux 实机验收仍待。其他原版差异按[实现状态盘点](../archive/IMPLEMENTATION_STATUS_2026-10-23.zh-CN.md)逐项跟踪，包括来源主页 `SourceRow` 对照、解析链接目标并去重、原平台隐藏属性/自然顺序遍历、标题订正历史、音频标签等；不将已有 TMDB 或远程同步能力笼统记作未实现。
- 当前来源 ID/相对路径键和重新定位操作需继续与原身份、索引清理及播放记录模型核对。
- 对一个仍可读取的空挂载点，成功扫描清理规则会清空该来源索引。挂载状态判定必须继续对照原 `FileAccessService`；没有把 NAS/移动硬盘拔插场景标为已验收。

### 验收与后续顺序

测试参考原 `FilenameParserTests`、`MediaScannerFileCatalogIOTests` 的分类/尺寸样例，覆盖当前 SQLite 初始化与重开、真实目录边界过滤，并保留来源隔离、失败/取消、文件不删除回归。不保留历史 schema 或升级测试。

本批自动化结果在 `archive/NEXT_STAGE.zh-CN.md` 记录。Dart 中切换三个目标平台的组件测试不等于三个操作系统实测。GitHub 构建矩阵已限于三个桌面端，尚未推送触发。

公共弹窗标题/分区/底部操作区已按 `AppColors.swift` 和 `DesignSystemTokens.swift` 翻译为独立组件，保留原尺寸、间距和分隔线参数；经典主题配色子集、主次按钮、分类胶囊已接入本地配置弹窗。完整向导、系统字体/符号、连续圆角、材质、弹簧动效及其他主题仍须迁移并对照验收。

接着完成：公共主题/控件与三步本地向导、目录多选/扫描队列 → 元数据规则与设置执行依赖 → macOS 持久目录访问 → 侧栏/来源树和来源行 → 原版运行截图及三平台验收。依赖未齐的项保持“未完成”，不把本批底层纠偏称为整个阶段完成。

### 已确认的原版缺陷与迁移要求

2026-10-08 用户明确：旧项目暂不修复，重构时避免再次引入。远程有界读取、离线缓存提交/替换和 FFmpeg 子进程管理的风险、源码依据与待执行回归见 [原版缺陷防引入清单](ORIGINAL_DEFECT_GUARDS.zh-CN.md)。这些项在对应模块迁移时验收，不改变当前本地媒体闭环 → Emby 的顺序，也不作为当前 Flutter 已存在缺陷或已修复问题统计。

### 本地来源设置接入（2026-10-08，验收待进行）

后续健康批次已开放健康参与开关，并通过来源变更事件取消/重算健康缓存。其余元数据拉取与写回继续禁用，下文保留设置初次迁移的 UI 缺口。

对照 `SourcesView.SourceSettingsSheet`：620×最大 700、正文最大 520、24 外内边距、16 分区间距、顶部/底部滚动留白 8/20；分类和策略分区沿原顺序。`AppSwitchToggleStyle` 使用 44×26 轨道、20 圆点、3 内距、10 标签间距，禁用透明度 .48；策略组内距 12、行距 10、圆角 16。标题采用 `VividTitleIconNameMapper` 的 slider → gear 映射及原 `gearObj` 几何，来源行设置图标采用原 sliders 路径。信息提示卡片采用原 24 图标圆底、9 间距、12/8 内距与 10 圆角。

本批仍有明确缺口：策略执行依赖未齐；SF Symbols 资源（包括信息卡片原盾牌）、完整主题、连续圆角、弹簧动效、保存按钮符号/键盘快捷操作、原来源行表面和通知方式仍待迁移/校验。信息卡片当前使用原 Vivid 映射中的 checkCircle；这是待补资源，不宣称与原直接使用的 SF Symbol 相同。无截图或三平台实机验收，静态参数迁移不代表 UI 一比一完成。

### 本地影视浏览接入（代码完成，验收待进行）

本批读取 `DetailView.swift`、`EpisodeListView.swift`、`PosterGridView.swift`、`GeneratedPlaceholderPalette.swift` 和 `DesignSystemTokens.swift` 后，将本地数据接到海报网格、详情和季集列表。网格使用原默认最小海报宽 150、列距 20、行距 30、2:3 视频/1:1 音乐裁剪、18 圆角与 12 标题内距；详情使用 210 宽竖海报、24 横向间距、18 内边距和 34 标题；季行高 40，单集缩略图 120×68、内距 10。多季折叠、单季平铺与 Escape 返回沿原交互实现，查询分页放在滚动加载内部。

这些代码参数不等于完整 UI 还原：系统字体/SF Symbols、材质、指针光效、海报检查倾斜、完整页头/筛选排序、详情元信息/操作条、封面实际比例、音乐和相册专用占位图、艺术照/背景展示、定位文件等仍有缺口。当前选中图标复用已有原矢量组件；尚未声称与原 SF Symbol 填充版本等同。观看状态、播放、收藏、订正、外部打开等依赖未迁移，不以无效操作冒充完成。用户本轮明确先做功能、稍后验收，未执行截图对比或三平台运行测试。

### Emby 视频导航增量（2026-10-10）

上述本地影视段落为历史记录；播放、观看和 Emby 收藏已在后续批次接入。本批又按 `ContentView.embySourceGroup` 与 `LibraryView.LibrarySnapshotBuilder` 接入来源树、分库、搜索、观看/类型筛选及 8 种适用排序；想看遵循本机保存，不使用 Emby 端点。目录/索引同事务，来源隔离和离线查询已验证。浅深色/三桌面目标的组件回归通过，但不是三操作系统原生或原版视觉验收。

保留待迁移项：完整公共分类、批量选择/右键、手动集合、缓存筛选、其他浏览布局/设置、SF Symbols/字体/材质/主题/动效，以及 CFStringTransform 全文字体系转写与地区排序。目前覆盖常见汉字拼音、英文首字母及数字自然排序；这些覆盖不能证明全部原语义等效，也不构成删除原能力的决定。完整证据和后续顺序见 [导航范围](../modules/emby/EMBY_NAVIGATION.zh-CN.md)。
