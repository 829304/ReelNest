# ReelNest 已实现与未实现能力盘点（2026-10-23）

> 历史记录，仅供追溯。当前计划见[项目边界](../PROJECT_SCOPE.zh-CN.md)和[验收矩阵](../VERIFICATION.zh-CN.md)。

本文保留 2026-10-23 的历史盘点基线。公共视频分类导航与浏览于2026-11-04完成 Windows 定向交付验证；全量测试在最后 UI 路由与 retry 调整前运行，真实可见 UI/鼠标、真实媒体播放及 macOS/Linux 原生验收仍待。详见[专项计划](../modules/collections/PUBLIC_VIDEO_CATEGORIES.zh-CN.md)和[最新阶段记录](NEXT_STAGE.zh-CN.md#2026-11-04-公共视频分类导航与浏览-windows-定向交付验证通过)。

本盘点主要记录 2026-10-23 的阶段基线；2026-10-26 TMDB 本地电影元数据最新证据以阶段表及[专项计划](../modules/metadata/TMDB_MOVIE_METADATA_PLAN.zh-CN.md)为准。

2026-11-13 补记：本地 SQLite 数据库备份与恢复实现已完成。可达入口为 SettingsPage“数据、存储与诊断”分区中的 `LibraryBackupSettings`（经 `IgnoredHealthSettings` 嵌入），桌面启动时由 `bootstrap` 注入操作；专项首轮复跑29项通过，新增 SQLite 复制失败保护专项5/5通过。Flutter 全量1,396通过/18 conditional skipped/0失败，Dart analyze clean，531 Dart 文件格式检查无改动、diff-check通过。鼠标自动化受 Windows 运行时启动错误影响（`0x8007000F`），未实机点测文件选择器/恢复按钮。Windows Release68.3秒、隔离 smoke通过；macOS/Linux 原生验收待。范围和路径见[当前阶段记录](NEXT_STAGE.zh-CN.md#2026-11-12-本地-sqlite-数据库备份与恢复自动化与-windows-release-验证通过)；下列“待迁移”仍保留为本文件 2026-10-23 历史盘点状态。

URL poster 封面管理已完成 Windows 定向交付：最终14文件157/157、analyze clean、14 Dart format 0 changed、diff-check通过；Windows Release 55.6秒及五秒 smoke（2026-11-02 11:12:37 +08，响应/正常关闭/ExitCode 0）通过。最后默认全量1299/18/1的失败为 home UI 加载阶段 WebSocket upgrade 异常，另有恢复组截图并发旧用例偶发失败且根因未定位；decoder deadline 最后改动后未重跑全量，不宣称全量通过。macOS/Linux、真实可见 UI 与公网验收待，详见[URL 专项计划](../modules/sources/URL_VIDEO_SOURCE_PLAN.zh-CN.md#当前验证)。
2026-11-02 前端 P0 收口：健康中心 loading/error/empty 使用稳定高度状态面；任务中心补齐页头取消扫描、危险态清除记录、运行中优先说明、总数 badge、进度槽及窄窗/200%文字缩放响应式任务行，业务规则未变。`AppInlineNotice` 操作统一使用 `SourceSheetButton` 并支持换行，确认框危险操作统一危险按钮；来源别名和自动缓存弹窗按22px圆角、边框、透明 surface tint、窗口 inset 与高缩放可滚动内容收口。sidebar/settings/sources/health/task/dialog 自动化覆盖浅深色、Windows/macOS/Linux Flutter平台变体、200%文字缩放及高 DPI，73 tests passed；定向 analyze 11项、0 issues。Windows Release 构建成功，产物 `apps/client/build/windows/x64/runner/Release/reelnest.exe`，耗时52.1秒。平台变体不等于 macOS/Linux 真机验收。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-11-02-前端-p0-收口健康任务中心与共享弹窗自动化通过)及[原版一致性审计](../design/ORIGINAL_PARITY_AUDIT.zh-CN.md#2026-11-02-前端-p0-收口健康任务中心与共享弹窗)。

2026-11-01 设置页原版对齐 P0：当前已实现设置模块按外观→视频播放与缓存→媒体库更新→元数据与匹配→字幕下载→数据/存储/诊断顺序组织；音乐、缩略图、隐私、关于等未实现项目不标记为已完成。本批统一172px页头/122px遮罩、860px内容宽和原版缩进/图标/卡片，复用设置菜单、文本框、按钮及固定高度反馈槽，并接入长路径Tooltip、窄屏/大字体适配、页面返回后滚动/焦点恢复、对话框关闭后焦点返回和 Reduce Motion。设置定向59/59，全量1307 passed / 15 skipped / 0 failed，`flutter analyze` 0 issues；Windows Release42.9秒、22:59:13 +08五秒 hidden smoke通过。发行打包白名单规则经核对，仅允许程序文件与 `data/`，排除登录态、缓存及PDB。Windows自动化交付验证通过；Flutter平台变体不等于macOS/Linux原生验收。可见UI、实体键鼠、高DPI实机、长服务器名称真实数据仍待。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-11-01-设置页原版对齐-p0windows-自动化与交付验证通过)。
2026-11-01 桌面外壳与侧边栏 P0：按原版 `ContentView.swift` 保持236/252/272宽度、22子项缩进和原分组/行距/圆角/颜色；统一侧栏行 hover/press/selected/focus/disabled、Tooltip、键盘与上下文菜单。状态卡按 text scale 1–2稳定在58–80px，侧栏可隐藏/恢复并保留路由、来源子树、Emby展开态、滚动控制器及用户宽度；远程目录重试改为标准侧栏行。65项 app/sidebar status/Emby startup/navigation 定向通过，全量1299 passed / 15 skipped / 0 failed，analyze clean；Windows Release51.9秒，22:11:36 +08五秒 hidden smoke正常响应并关闭。1088×720、2× DPR、200% text及Windows/macOS/Linux Flutter变体有自动化覆盖，但不代表原生验收。人工可见视觉、实体键鼠、高 DPI 实机、真实服务器及 macOS/Linux原生仍待。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-11-01-桌面外壳与侧边栏-p0windows-验证通过)。

2026-11-01 来源管理 `SourceRow` P0：按原版 `SourcesView.swift` 收口本地、URL、Emby、Jellyfin、Plex 来源行状态、进度详情槽、响应式身份徽标与统一“来源操作”菜单；菜单支持鼠标、右键、Menu键和 Shift+F10，远程移除仍走既有确认流程。hover/press/focus/working/Reduce Motion 状态及 200% 文字缩放回归通过。SourceRow专项4/4、来源等组合57/57、Emby导航/明暗主题/Windows macOS Linux Flutter变体组合32/32、全量1291 passed / 15 skipped / 0 failed，analyze clean，diff-check无空白错误；Windows Release47.1秒及17:24:01 +08五秒 smoke通过。上述 Flutter 变体测试不是对应系统的原生验收；真实可见 UI/实体键鼠、服务器、高 DPI 人工视觉及 macOS/Linux 原生仍待。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-11-01-来源管理-sourcerow-p0windows-定向交付验证通过)及[本地来源文档](../platforms/macos/LOCAL_SOURCES.zh-CN.md#2026-11-01-来源管理-sourcerow-p0windows-定向交付验证通过)。

2026-11-01 详情页次级图片清晰度与加载稳定性 P0：剧集行120×68pt缩略图最低解码宽256；URL 来源管理行64×40、cacheTarget 128×80pt，按2×像素桶取最低宽256。详情图库在同一 `source/item/backdrop/index/revision` 身份下由500/185小图切到1280大图时，高解码完成前继续显示已缓存预览，身份隔离不变。Emby/Jellyfin/Plex/URL 网络策略与图库500/1280/185请求档不变，无新增探测/重复下载，不清理用户数据，低分辨率源图不会凭空增细节。定向27/27、关联66/66、analyze clean；最终全量1288 passed / 15 skipped / 0 failed。测试固定40ms并发时序假设已修正；`video_screenshot`临时文件竞争复测26/26并通过最终全量，均非产品回归。Windows Release44.8秒及2026-11-01 12:56:25 +08五秒 smoke通过。人工视觉、真实远程低清/高延迟和macOS/Linux原生仍待。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-11-01-详情页次级图片清晰度与加载稳定性-p0windows-验证通过)。

2026-11-01 首页/搜索/详情海报显示解码档 P0：`artwork_image_pipeline.dart` 增加场景解码下限：首页158×236竖卡640、236×138继续观看横卡960、40×60搜索海报128、320pt横向详情 Hero 640，竖向详情使用既有海报墙512；首页/搜索/详情组件显式传入档位。首页 Hero 大背景仍按实际显示尺寸解码。场景档只控制显示解码，不变更远程请求：海报默认700px、backdrop默认1280px；低分辨率源图不因解码档提高而增加细节。首批相关4文件26/26，首页/详情/来源组64/64、analyze clean，新增场景断言专项31/31；最终全量1287 passed / 15 skipped / 0 failed。Windows Release45.3秒及2026-11-01 12:31:38 +08五秒 hidden smoke通过。人工可见差异、低分辨率源图、macOS/Linux原生待验。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-11-01-首页搜索详情海报显示解码档-p0windows-交付验证通过)。

2026-11-01 海报清晰度 P0：原版海报网格目标为256×384pt并固定按2×像素桶处理；Flutter 共享网格路径现以512px宽（高768px）作为最低物理解码尺寸，本地/Emby/Jellyfin/Plex/URL 的 `LocalMediaCard` 海报墙一致生效；本批未改变远程取图请求宽度。Emby常规 `artwork` 缓存/请求仍使用默认700px远程档，远程字节在可用时按512×768最低显示解码尺寸解码；Emby预热与可见请求的显示 image key/解码尺寸一致，远程字节缓存仍使用同一默认700档。非网格小图仍按显示尺寸；显示解码缓存键含尺寸，新512档独立缓存，无需清理现有缓存；低于目标尺寸的源图不会因此凭空增加细节。悬浮 directional highlight 使用 `BlendMode.screen` 对齐原版 Swift。专项9/9，媒体库/Emby/首页有效定向组合164/164（排除误含不存在测试文件的命令；剩余82项及后续真实首页73项分别通过），`flutter analyze --no-pub` 0 issues；最终带文件报告的全量1287 passed / 15 skipped / 0 failed。首次并发全量1286/15/1是中间结果，不替代最终复跑。Windows Release45.9秒及2026-11-01 12:14:41 +08五秒 smoke通过。人工可见清晰度、真实低分辨率源图和macOS/Linux原生待验。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-11-01-海报清晰度-p0-修复windows-定向交付验证通过)。

2026-11-01 本地/URL 媒体库 LibraryView P0 完整化：本地与 URL 来源具备全顶层投影搜索、已看/缓存/类型筛选、排序、扫描、选择及批量管理；超180项查询在 isolate 执行。列表刷新/结果失败保留已有海报和滚动位置，详情返回恢复锚点；Local、URL、Emby、片头/片尾菜单支持 Menu 键与 Shift+F10。批量偏好不改 schema，本地移除只删索引，URL 移除在确认后清理条目与本地缓存；音乐浏览入口保留且不进入首页公开视频投影。全项目 analyze 0 issues、受影响模块85项、全量1287 passed / 15 skipped / 0 failed；Windows Release78.6秒及2026-11-01 11:27:37 +08 12秒 smoke正常关闭通过。macOS/Linux原生、真实来源及可见 UI 原版对照待验。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-11-01本地url-媒体库-libraryview-p0-完整化windows-交付验证通过)与[本地来源文档](../platforms/macos/LOCAL_SOURCES.zh-CN.md#2026-11-01本地url媒体库-libraryview-p0完整化windows-交付验证通过)。

2026-11-01 本地媒体库主界面 P0：`SourceLibraryPage` 对齐原版页边距32/28、页头、20/30海报网格、150px最小列宽和独立38px返回顶部；Local/URL共享焦点遍历、hover抑制、滚动位置记忆及卡片行为。新增稳定最小420px状态面板；冷分页失败保留前页、只显示单一重试入口，其他失败占位不持续转圈。`source_library_page_test.dart` 最终5项，本地页/生命周期/来源定向10/10、较宽定向组18/18通过。核心实现全量analyze clean（48.6秒）、全量基线1283 passed / 15 conditional skipped / 0 failed（4:43）；最终补丁后未重跑全量。最终代码 Windows Release57.4秒，五秒 smoke 于2026-11-01 00:25:35 +08响应、正常关闭、ExitCode 0；烟测临时数据已清理。详见[阶段记录](NEXT_STAGE.zh-CN.md)。

2026-10-31 媒体库浏览 P0：新增共享 `ScrollHoverScope` 并接入本地/Emby/Jellyfin/Plex 网格，统一滚动时 hover 抑制及静止200ms恢复；修复 Emby 未完整同步首屏副文案、首开假空态及分页 footer/错误卡片保留。8个定向测试文件64/64、`dart analyze lib test integration_test` clean、Windows Release50.6秒。隐藏 smoke 仅确认进程存活5秒，随后由测试主动终止，不计正常关闭通过。该批默认与串行全量中间结果1278 passed/15 skipped/1 failed，之后由11-01主界面 P0的1283/15/0全量基线取代；该基线又由本地/URL LibraryView 完整化批次的1287/15/0更新。artwork 队列时序失败未在后续全量复现。历史 browse/scroll 两项已修复。详见[阶段记录](NEXT_STAGE.zh-CN.md)。

2026-10-27 更新：Plex 基础视频连接器已完成本阶段实现与 Windows 自动化验证；Plex 专属后端24/24、共享后端255/255、同步/UI 63项通过，前端2/2、Windows Native、analyze、427 Dart文件format、Windows Release和五秒smoke通过。组合日志有重叠，不重复累计；未运行全量Flutter测试，不使用真实Token。真实 Plex、macOS/Linux原生、人工视觉及辅助功能验收仍待，故不宣称整体产品验收完成。详细证据见[Plex 计划](../modules/emby/PLEX_PLAN.zh-CN.md)。2026-10-26 Jellyfin 基础视频来源闭环已实现；共享协议定向 255/255、同步/界面组 61/61、Emby 基线 37/37、Jellyfin UI 2/2、Windows Native 真实 mpv 业务用例、Windows Release 和五秒 smoke 通过。各组分开记录、不累加；本批未跑全量 Flutter 测试。真实 Jellyfin、macOS/Linux 原生和人工视觉验收待完成。详细证据见[Jellyfin 计划](../modules/emby/JELLYFIN_PLAN.zh-CN.md)。

2026-10-27 P0 前端视觉状态：`LocalMediaCard` 悬浮阴影及评分胶囊已按原版 `PosterGridView.swift` / `HomeVividTokens` 修正；媒体卡视觉专项1/1、核心 UI 35/35、Jellyfin/Plex 前端4/4、全项目 analyze、Windows Release 40.9秒及五秒 smoke 通过（10:38:12 +08，窗口响应、正常关闭、exit 0）。人工复核首页/侧栏/媒体库/占位/评分/筛选正常；缺图占位内标题和卡片底部标题是原版设计，保留。详见[当前阶段 P0 记录](NEXT_STAGE.zh-CN.md#2026-10-27-p0-本地媒体卡视觉一致性修正windows-验证通过)。

2026-10-29 侧边栏状态卡 P0 第三批收口：失效文件/疑似重复 attention 轮换、严格224×58卡体及图标/渐变/动画/进度条细节已按原版收口。最终5文件59/59、专项复核7/7、analyze clean（61.4秒）、3文件format 0 changed、diff-check通过、Windows Release44.7秒及五秒hidden smoke通过。可见逐像素、真实健康数据长时轮换、macOS/Linux仍待；侧栏其他原版能力仍未迁移。详见[NEXT_STAGE](NEXT_STAGE.zh-CN.md#2026-10-29-侧边栏状态卡-p0-第三批收口windows-定向交付验证通过)。
2026-10-29 媒体源系统 P1 首批：SourcesPage空态/加载态和来源类型卡按原版几何、动效、无障碍语义收口；14个前端用例、全项目analyze及Windows Release通过。启动探针仅确认5秒响应；隐藏窗口无法正常关闭，进程后续被终止，故不计smoke通过。可见像素验收仍待，详见[NEXT_STAGE](NEXT_STAGE.zh-CN.md#2026-10-29-媒体源系统-p1-首批windows-前端与-release-验证通过smoke-未完成正常关闭)。
2026-10-29 媒体源系统 P1 第二批：新增共享三步 `source_wizard_steps.dart` 并接入本地、来源类型选择和 Emby/Jellyfin/Plex 连接流程；补齐步骤语义、Reduce Motion 和连接/设置切换，统一类型卡单焦点交互，业务行为不变。7文件41/41、analyze clean、Windows Release38.0秒及正常关闭 smoke通过（10:38:42 +08，ExitCode 0，无进程残留）。可见像素及 macOS/Linux仍待。详见[NEXT_STAGE](NEXT_STAGE.zh-CN.md#2026-10-29-媒体源系统-p1-第二批windows-定向交付验证通过)。
2026-10-29 媒体源设置 P0：远程媒体库行、类型图标、加载/空态与错误重试按 Swift 基线收口，业务保存与同步逻辑未变。7文件57/57、analyze clean（60.9秒）、Windows Release46.2秒及正常关闭 hidden smoke通过（14:54:06 +08，ExitCode 0）；diff-check通过、无进程残留。可见像素及macOS/Linux仍待，详见[NEXT_STAGE](NEXT_STAGE.zh-CN.md#2026-10-29-媒体源设置-p0windows-定向交付验证通过)。
2026-10-29 播放器窗口尺寸与自适应 P0：默认1120优选宽度、横竖屏/实际视频比例自适应、仅普通横屏记忆宽度、迷你窗往返约束恢复及360px Dock窄态已实现。5文件54/54、analyze、Windows Release38.5秒和正常关闭 smoke通过；可见真实窗口、实体缩放、竖屏真实视频、macOS/Linux与全量Flutter测试未验。详见[NEXT_STAGE](NEXT_STAGE.zh-CN.md#2026-10-29-播放器窗口尺寸与自适应-p0windows-定向验证通过)。
2026-10-29 播放器错误反馈与决策弹窗 P0：保存失败决策、播放器内播放操作通知及字幕面板内联错误已按原行为收口；6文件87项通过、analyze、Windows Release37.9秒及正常关闭 smoke通过。真实文件选择器失败注入、可见媒体视觉与macOS/Linux未验，播放业务/持久化/后端未改。详见[NEXT_STAGE](NEXT_STAGE.zh-CN.md#2026-10-29-播放器错误反馈与决策弹窗-p0windows-定向验证通过)。
2026-10-30 前端 P0 全局危险操作确认弹窗：共享确认表面、默认安全取消焦点、窄窗布局已收口，现有调用方行为不变。7文件60项、analyze、format/diff-check、Windows Release和正常关闭 smoke通过；可见逐像素/实体键鼠、高DPI及macOS/Linux原生实机仍待。详见[NEXT_STAGE](NEXT_STAGE.zh-CN.md#2026-10-30-前端-p0-全局危险操作确认弹窗收口windows-定向交付验证通过)。
2026-10-30 前端 P0 全局顶部浮窗通知：生产 `showAppToast` 已改为内容区顶部浮窗；单条FIFO、最多12条等待、超时及宿主销毁清理均覆盖。首轮6项由缺少应用作用域的旧隔离测试引起，增加安全降级后最终组合79/79、补充队列上限后有效集合80项通过；analyze、format/diff-check、Windows Release59.3秒及正常关闭 smoke通过。可见像素、实体鼠标、长队列、高DPI及macOS/Linux原生实机仍待。详见[NEXT_STAGE](NEXT_STAGE.zh-CN.md#2026-10-30-前端-p0-全局顶部浮窗通知对齐原版windows-定向交付验证通过)。
2026-10-30 前端 P0 普通页面菜单表面/首页媒体卡右键菜单：普通桌面菜单主题与hover/focus统一，右键菜单按原版现有子集补齐图标/分组与危险操作颜色；播放器局部深色菜单保持独立。定向25 passed、analyze、Windows Release60.5秒及smoke通过。当时全量为1247 passed / 14 skipped / 2 failed；其中 browse/scroll 两项后续已修复并通过回归。当前全量状态见上方阶段更新。详见[NEXT_STAGE](NEXT_STAGE.zh-CN.md)。
2026-10-30 设置页下拉选择控件统一 P0：共享 `AppMenuControl<T>` 并迁移自动扫描、播放器模式、已看判定、缓存上限四项，未改设置值/持久化/业务规则。定向29 passed、analyze clean、Windows Release59.4秒和正常关闭 smoke通过；本批未跑全量。上一批1247/14/2基线保留为独立历史结果。详见[NEXT_STAGE](NEXT_STAGE.zh-CN.md#2026-10-30-前端-p0-设置页下拉选择控件统一windows-定向验证通过)。
2026-10-31 共享下拉控件第二批：Emby/Jellyfin/Plex媒体库类型/排序菜单及TMDB匹配宽容度/自动拉取周期接入 `AppMenuControl<T>`；设置值和业务逻辑不变。定向组合47 passed、analyze clean、Windows Release48.6秒及正常关闭 smoke通过。本批未跑全量，上一批全量基线保持原样。详见[NEXT_STAGE](NEXT_STAGE.zh-CN.md#2026-10-31-前端-p0-共享下拉控件第二批媒体库与-tmdbwindows-定向验证通过)。
2026-10-31 前端 P0 剩余桌面菜单与远程来源策略：Mlink 排序/季选择接入共享 `AppMenuControl<T>`，远程痕迹同步模式面板按 Swift 基线恢复；业务值、查询和回调保持不变。提交 `16d082be93009205d82c10f7a6cc476ecfac4d00` 已推送。定向5 passed、analyze、Windows Release58.0秒及正常关闭 smoke通过；未重跑全量、可见 UI 或 macOS/Linux。详见[NEXT_STAGE](NEXT_STAGE.zh-CN.md#2026-10-31-前端-p0-剩余桌面菜单与远程来源策略面板windows-定向验证通过)。
2026-10-28 侧边栏状态卡 P0 第三批初始实现记录：新增健康扫描快照驱动的失效文件/疑似重复专属状态，只在快照完整且与当前来源修订、配置和扫描时间匹配时显示；当时尚未测试、analyze、构建或人工验收。后续收口及验证见2026-10-29记录。音乐迷你控制、应用更新、保险库快捷锁定、赞赏提示、失败任务重试/活动任务取消仍未迁移。

2026-10-27 P0 媒体网格绘制层级：`HoverLiftShadow` 以 `OverlayPortal` 显示主悬浮阴影，解决 SliverGrid 索引绘制下海报阴影被后绘制兄弟覆盖的问题；主卡片仍独立负责交互、焦点、tilt 和缩放。视觉专项最终2/2、跨来源组合最终63/63、analyze、diff-check、Windows Release 39.7秒及五秒 smoke通过。首次组合因退出断言少 pump 一帧失败，修正测试时序后最终63/63通过。此修正不代表工具栏/图标/全页面像素审计完成。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-10-27-p0-媒体网格悬浮阴影绘制层级修正)。

2026-10-27 媒体库主界面页头 P0：新增共享 `VideoLibraryPageHeader`，按 `LibraryView.swift` 调整标题簇、TV 图标几何/颜色与右侧动作对齐；Emby 视频库移除额外页头卡片/管理按钮、收窄搜索并恢复线性图标与原版副标题。保留 `AppAdaptiveControlBar` 原版双层表面，未改搜索/筛选/排序/同步/选择/服务器/持久化语义。四文件跨来源63 passed，另有媒体卡/侧栏/app 22 passed；format 0 changed、analyze clean、Windows Release 41.0秒及隐藏 smoke通过。未运行全量测试，未验真实来源可见 UI、实体输入、高 DPI、macOS/Linux 精确视觉；不代表全局 UI 已与原版一致。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-10-27-媒体库主界面-p0-页头对齐原版windows-验证通过)。

2026-10-27 公共逻辑提取分两批完成。第一批：原始偏好存储及串行任务/可取消等待工具，11个调用方减少103行、公共实现新增55行，净减48行；176项相关测试通过，analyze clean，Windows Release 47.4秒及20:10 +08五秒 smoke 通过。第二批：播放设置事务和 JSON 读取共用逻辑，目标文件净减62行；9个相关测试文件97/97通过（8秒）、analyze clean、format 0 changed，Windows Release 46.3秒；最终 smoke 于20:21:52 +08观测5秒，隐藏窗口响应、正常关闭、ExitCode 0。第二批 Release 与前端41秒构建分别记录。两批均保留业务差异，不代表全量测试、真实媒体验收或三平台验收。详情见[提取记录](COMMON_LOGIC_EXTRACTION_2026-10-27.zh-CN.md)。

- 状态基线：本轮对当前源码、原版实现与既有验证记录进行核对整理；不代替各专项文档，也不把代码存在当成端到端完成。
- 产品阶段：Windows 本地视频与 Emby 视频已形成可用基础闭环；不是 MediaLib 原版全部功能迁移完成，更不是 Windows/macOS/Linux 三端验收完成。
- 平台范围：仅盘点 Windows、macOS、Linux 桌面端。
- 最新整体测试快照：已提交基线 `998b019` 对应 **881 passed / 1 skipped**。随后首页搜索写入竞态修复仍在工作区，未提交；本轮没有重跑测试，因此该结果不覆盖工作区新增改动，也不证明全部功能、来源或三个原生平台均已通过。

## 状态口径

下文分别使用：

- **已接入**：应用代码路径已串通，不代表实际服务、所有平台或完整用户流程已验收。
- **Windows 自动化通过**：仅指相应 Windows 测试/Profile/Release/smoke 证据；组件或 smoke 不等于真实媒体库人工验收。
- **待实机/来源验收**：真实 Emby、设备、长期性能或人工操作仍未覆盖。
- **尚未实现/部分实现**：原版能力没有闭环，不能因 enum、配置字段、文案、依赖或模型存在而标成已支持。

本盘点采用已接入功能清单 + 明确缺口 + 分层验收范围；不估算完成百分比。旧日期测试结果继续留在专项记录中，只作为对应日期/批次的证据。

## 当前能力总览

| 模块 | 实现状态 | Windows 自动化/构建 | 真实来源与人工验收 | macOS 原生 | Linux 原生 | 原版 UI 视觉 |
|---|---|---|---|---|---|---|
| 本地视频来源与索引 | 文件夹、移动盘、已挂载 NAS 路径、自动监控/增量更新及当前四种可用来源的三步向导已接入；2026-11-01 SourceRow P0 和桌面侧栏行/折叠恢复 P0 已完成 Windows 自动化交付验证；原版完整连接器集合仍有缺口 | SourceRow：8文件82/82、Windows Release52.7秒及正常关闭 smoke通过。侧栏 SourceRow P0：4/4、相关57/57、平台变体32/32；桌面外壳 P0：65项定向、全量1299/15/0、analyze、Release51.9秒及正常关闭 smoke通过。P1首批和第二批、媒体源设置 P0 的历史证据见阶段记录 | 系统目录选择器、真实远程服务、空态/加载态/向导/类型卡/远程媒体库设置可见像素、实体键鼠、高 DPI 人工视觉待 | Flutter平台变体不代表原生验收；macOS原生行为及持久目录授权待 | Flutter平台变体不代表原生验收；Linux原生行为待 | 当前有尺寸/交互自动化；可见 UI逐项对照未完成，不代表全局UI一致 |
| Emby 视频 | 连接、同步/浏览/详情/用户操作/播放与缓存等主要视频流程已接入 | 有大量分层自动化证据；详见[Emby 文档](../README.md#emby-视频)及专项记录 | 真实 Emby 全流程仍待系统验收 | 未完成全平台验收 | 未完成全平台验收 | 原版逐页/逐交互视觉仍待 |
| Plex 基础视频来源 | 基础 server+Token、独立来源、浏览/搜索/详情、direct 播放及用户状态回写已实现；本地收藏语义已明确 | 前端2/2、Windows Native mpv单业务用例、Plex专属后端24/24、共享后端255/255、同步/UI 63项、Windows Release/smoke通过；组合日志276/276和85/85含重叠不重复累计 | 不使用真实 Token，真实 Plex 待后续 | 待验证 | 待验证 | 原版逐项视觉待验 |
| 原版视觉纠偏（第一批） | 新增可复用 `PointerInspectTilt`，海报与详情 hero 按 Swift `PointerInspectTiltModifier` 迁移；详情 hero 恢复直接 HStack/窄屏结构，海报边框渐变及收藏/书签独立按钮按原版对齐。媒体卡主悬浮阴影绘制层级已由后续 `HoverLiftShadow` 修正 | 专项16/16、跨来源 Emby/source/Jellyfin/Plex/TMDB 47/47；后续阴影视觉专项2/2、跨来源63/63最终通过；analyze clean、Windows Release 39.7秒、隐藏 smoke 通过 | Windows Release 已运行；未覆盖全页人工像素审计 | 待验证 | 待验证 | 阴影层级修正不等于工具栏/图标映射或全页面像素一致；SF Symbols/自定义图标和逐页尺寸颜色动效审计仍待 |
| 媒体库主界面页头 P0 | 共享 `VideoLibraryPageHeader` 对齐原版标题簇/TV 图标/动作基线；移除 Emby 页头额外卡片和管理按钮，恢复原版搜索尺寸、线性图标、副标题与窄布局轨道；保留原版双层筛选表面及全部业务语义 | 跨来源四文件63 passed；media_card_visual_parity + sidebar_status_card + app_test 22 passed；format 0 changed、analyze clean、Windows Release41.0秒、hidden smoke通过 | 未验证真实 Emby/Jellyfin/Plex 可见 UI、实体输入及高 DPI | 待验证 | 待验证 | 此次仅页头 P0 对齐；全局像素一致、其他页面精确视觉待 |
| 侧边栏状态卡（功能部分迁移，当前布局已覆盖缩放） | `SidebarStatusCard` 固定在侧栏底部；显示活动任务、离线/健康异常、扫描有效时的失效文件/疑似重复专属状态、轮换近期任务/来源摘要、继续观看、真实缓存统计及任务完成提示；观察快照，不新增磁盘/服务器探测；text scale 1.0–2.0 时稳定58–80px，不因轮换/进度推动列表 | 第三批最终5文件59/59、复核7/7及本次侧栏 P0 定向65项、全量1299/15/0、analyze clean；Windows Release51.9秒、五秒 hidden smoke通过；详见阶段记录 | 自动化范围见各阶段记录；真实健康数据长时轮换、可见视觉与全流程人工验收待 | 待验证 | 待验证 | 基础卡体、glyph/渐变、转场/进度与缩放高度有自动化约束；可见窗口逐像素对照待。仍缺音乐迷你控制、更新、保险库锁定、赞赏、失败重试/活动任务取消 |
| Jellyfin 基础视频来源 | 独立 kind/provider/凭据/URI；登录恢复、选库、浏览/搜索/详情、视频播放/音轨字幕/续播/切集/上报基础闭环已实现 | 定向分组 255/255、同步/界面 61/61、UI 2/2、Windows Native 真实 mpv、Release 44.1 秒及五秒 smoke 通过；本批未跑全量 | 真实 Jellyfin 服务未验 | Windows Native 基础链路通过 | macOS/Linux 原生待验 | 人工精确视觉待验 |
| 首页 | 影视 Hero、统计、剧集推荐、播放/最近/想看/收藏/新增/高分及运行状态、编排和搜索已接入；不等于完整公共浏览/集合系统 | 自动化和 Windows 验证见[首页文档](../README.md#首页)及各优化记录 | 大库可见交互和真实来源组合仍待 | 原生性能/视觉待验 | 原生性能/视觉待验 | 原版逐项视觉仍待 |
| 共用视频播放器 | 本地/Emby共用会话；基础/高级播放能力持续迁移。2026-10-29窗口尺寸与自适应 P0 已完成 Windows 定向实现和自动化验证 | 本批播放器窗口/播放/基础设置/画面设置/快捷键5文件54/54、analyze、Windows Release38.5秒与正常关闭 smoke通过；见[播放器状态页](../modules/playback/PLAYER_STATUS.zh-CN.md) | 可见真实窗口、实体拖拽缩放、竖屏真实视频及真实 Emby/设备听感/硬解/HDR/长播等仍待 | 原生验收待 | 原生验收待 | 窗口自动化约束通过；完整原版布局/图标/字体/材质及可见交互对照待 |
| 健康/任务/应用设置 | 健康评分与忽略恢复、失效路径/重复/详情缺口、扫描/分析/缓存任务中心已有接线 | 各模块有分层自动化及 Windows 证据 | 在线补资料修复未实现；通用原版后台任务/重试系统并未全部迁移 | 原生验收待 | 原生验收待 | 当前不是完整原版设置/引导 |
| 发布与平台支持 | Windows 便携存储、DPAPI、路径防逃逸及打包白名单已实现 | CI 有 Ubuntu check 与三桌面 build artifact workflow；build workflow 只由 main push/手动触发，Codex 分支 push 不自动 build | 当前 workflow 不调用 windows-smoke，也不运行原生播放器 Profile；没有三端全绿/实机结论 | 原生目录权限/稳定卷身份、构建及运行待 | 构建与运行验收待 | 三平台视觉/交互验收待 |

详细播放器功能及跨层证据见[共用视频播放器实现盘点](../modules/playback/PLAYER_STATUS.zh-CN.md)和播放器专项文档；Emby 细节见[Emby 视频文档索引](../README.md#emby-视频)。

## 来源与本地媒体闭环

### 当前接入范围

- 当前已交付的来源入口为 `localFolder`、Emby、Jellyfin 与 Plex 基础视频连接器；Jellyfin 保持独立来源身份并复用 Emby-compatible 协议实现。分组验证、Windows Native/Release/smoke 及未验边界见[Jellyfin 计划](../modules/emby/JELLYFIN_PLAN.zh-CN.md)。本地入口可使用移动盘及已经由操作系统挂载的 NAS 路径。
- 本地文件侧已有多选去重、部分成功、扫描队列/取消/错误、分类/阈值/隐藏属性、文件名和季集识别、NFO/本地资料/海报/背景、来源重定位、离线保护、索引安全清理；清理索引不删除用户媒体文件。
- 当前 `add_source_dialog` 已按原版三步结构提供来源选择、连接/目录与分类、设置/参与策略；当前已接入本地目录、Emby、Jellyfin、Plex。持久 URL 视频来源已进入实现阶段，规格见[URL 视频来源计划](../modules/sources/URL_VIDEO_SOURCE_PLAN.zh-CN.md)；网络位置/ReelNest Server 等仍待迁移。原版入口未实现不代表永久删除。
- `source_providers` 中 `localFolder`、`removableDrive`、`mountedNas` 共用 `FileSourceAdapter`；Emby/Jellyfin 走远程连接器与 Emby-compatible 协议链路，按 kind 隔离身份并处理差异；Plex 独立协议连接器已实现基础视频闭环，前端/Windows Native、Plex专属后端24/24、共享后端255/255和同步/UI 63项、Windows Release/smoke均通过。组合日志276/276与85/85不重复累计。

### 明确未闭环

- 来源设置可选择并持久化元数据拉取/写回参与偏好；偏好保存不等同于相关执行链路的完整验收。TMDB 电影/剧集功能状态分别见[电影元数据计划](../modules/metadata/TMDB_MOVIE_METADATA_PLAN.zh-CN.md)和[剧集元数据计划](../modules/metadata/TMDB_SERIES_METADATA_PLAN.zh-CN.md)。
- macOS 的目录持久授权未接入且相关按钮禁用；macOS 当前没有可用的稳定卷 UUID 身份，不能笼统记成“待实机验证”。
- Windows SMB 网络设备已接入，支持 `smb://主机/共享` 与 UNC，采用临时无盘符会话及便携 DPAPI 凭据，扫描、索引、播放复用现有文件来源；断线/目录身份变化保留索引。Flutter 全量1,415通过/18条件跳过/0失败（含凭据回滚、Win32目录句柄和 SMB UI 4项），analyze clean、541文件格式无改动、diff-check通过；Windows Release 54.0秒及隔离 smoke通过，AOT核对包含 `WNetAddConnection2W` 和网络来源类型。真实 SMB 设备未联调。Windows FTP/FTPS 未实现，待用户选择绿色直连或可选挂载依赖；已挂载目录可作为本地来源仍不等于 Windows FTP/FTPS 内置支持。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-11-16-windows-网络设备来源)。
- Jellyfin 基础视频来源闭环已实现；真实 Jellyfin、macOS/Linux 和人工 UI 视觉验收仍待。Plex 基础视频连接器已完成本阶段实现；真实服务与跨平台验收仍待。持久 URL 封面修订后8文件52/52、最终 analyze、Windows Release39.0秒及 smoke通过；旧版189/189、修订前20/20和53.1秒Release/14:59 smoke仅作前序中间证据。HTTP(S) URL 单视频缓存本轮实现完成并通过 Windows 定向交付：11文件175/175，原生 mpv 实际执行，`dart analyze lib test integration_test` clean，12个变更新增 Dart 文件格式检查0 changed，Windows Release67.7秒及五秒 smoke通过。全量测试未运行；macOS/Linux、真实公网及人工可见 UI待验。2026-11-02 URL poster 专项代码路径存在但无完整验收结论；Windows BMP/TIFF/HEIC 原生解码探针3/3通过，不等于端到端/跨平台支持。历史 Emby browse/scroll 两项已由媒体库浏览 P0 修复；该 URL 缓存记录形成时媒体库全量基线为1283 passed / 15 conditional skipped / 0 failed，当前完整化批次更新为1287/15/0。详见[专项计划](../modules/sources/URL_VIDEO_SOURCE_PLAN.zh-CN.md)。旧 Mlink router 仅为测试原型且 `enableLegacyMlink=false`，不构成 ReelNest Server 正式连接器或自有服务端。

### 自动监控与增量扫描（实现完成；平台/真实设备验收待）

全局间隔、逐来源参与、文件事件与周期扫描、增量队列、错误脱敏记录和保护性完整扫描已实现；Windows 定向 78/78、analyze、Release/smoke 通过。未运行全量测试、native Flutter drive、可见截图或真实 NAS/移动盘拔插。Windows 强制 `perDirectory` 用例不代表 Linux 原生验收；macOS/Linux 仍待设备实测，macOS 持久目录授权缺口未变。详见[本地来源文档](../platforms/macos/LOCAL_SOURCES.zh-CN.md#自动监控与增量更新2026-10-27windows-自动化release-验证通过)。

## Emby 视频闭环

### 已接线的主要流程

登录/会话/认证恢复、选库与别名；分页同步、失败/取消保护；前台按需浏览及人物作品分页；视频库分区、筛选/排序/搜索、右键与多选；电影、剧集、季集详情，演员/艺术照/关联链接；观看、收藏、想看和评分操作；播放准备、进度上报、服务端字幕；画质选择及 Emby 服务端转码请求；图片缓存预热、离线下载、自动订阅和缓存管理。

这些属于客户端协议/产品流程接线。真实 Emby 服务器已接入并使用过；尚缺覆盖当前整合版本的系统性全流程验收记录。专项批次中使用 fixture 或未覆盖真实 Emby 的历史验证仍按各自原意保留。

Emby 服务端转码是服务器对视频流的转换能力，不代表 ReelNest 客户端本地实时转码，也不代表 Emby 服务器 GPU 配置/管理已实现。全局 TMDB、音乐和手动合集不是基础 Emby 协议接线的前置项。

## 首页、集合与元数据边界

- 首页 `HomeModule.implemented` 当前除音乐推荐/继续听之外均为 true：包括 Hero、统计、剧集推荐、继续观看/最近播放/想看/收藏/最近添加/高分/运行状态、布局编排、查看更多和跨来源影视搜索。
- `HomeCollection` 不等同原版完整公共电影/剧集浏览，也不构成智能集合、手动合集和自定义封面完整闭环。
- 公共 TMDB 元数据、匹配、写回及完整集合管理属于后续模块，不应描述为基础 Emby 视频协议尚未完成的原因。
- 近期首页搜索缓存、按来源刷新/偏好快照优化各有独立 2026-10-22 记录；其基准、失效、取消和已知限制以对应专项文档为准，不在本盘点改写原记录。

## 共用视频播放器

### 已接入能力

本地/HTTP/Emby/离线缓存播放、独立 mpv 窗口、播放/seek/续播/已看、倍速/变调保护、音量/增强、音轨/输出设备、队列/切集/结束行为；内嵌/同目录/手动/服务器字幕与双字幕、字幕样式/语言偏好/时移；逐帧、循环、A–B、章节/标记、片头片尾候选审核与批量分析任务、时间轴预览图；全屏、mini、置顶、控制栏锁定、播放信息面板；六项实时统计和网络输入速率提示。

画面与音频设置已接入：比例/裁切/去隔行/旋转/镜像、五项色彩调整、四档锐化、硬件解码模式、弱网内存缓冲、GPU 去色带/HDR 色调映射，以及三模式截图和八预设视频均衡器。各功能的 Windows 自动化结果及限制详见[播放器专项记录](../README.md#视频播放)。

纯 SW renderer 对 HDR/去色带用户编辑明确不支持，是已经确认的平台能力边界，不是未修复 bug；“硬解模式设置可用”不等于实际硬件解码已启用。实际 HDR 片源/显示器、4K 长播、CPU/内存长期表现及真实设备听感是验收项，不是说对应设置代码不存在。

### 未实现或仍需单独方案

- **代码、自动化及 Windows Release/smoke 通过；平台/产品验收待补**：视频播放器自定义快捷键。domain 已包含 59 项批准动作（原版 enum 60 cases，排除 `openExternal`；无漏动作）；2026-10-24 最终串行全量 941 passed / 1 optional benchmark skipped（3 分 11 秒），五个定向测试文件 60 passed / 13 秒（包含新增 17 项），Windows Profile GPU/SW 实际 mpv fixture integration 两例通过；`dart analyze` clean、374 个 Dart 文件 format 0 changed、diff-check clean。Windows Release 79.9 秒成功，五秒 smoke 正常响应并关闭、退出码 0。macOS/Linux、精确视觉、实体键盘及真实 Emby 未验收。`openExternal` 随外部播放模块后补；鼠标/触控板另列后续。详见[快捷键计划](../modules/playback/PLAYER_SHORTCUTS_PLAN.zh-CN.md)。
- **实现已冻结，自动化与 Windows Release/smoke 通过；平台/来源人工验收未完成**：Podnapisi/OpenSubtitles 在线字幕搜索/下载。最终全量 924 passed / 1 optional benchmark skipped，包含该专项 39 项；Windows Profile GPU/SW 本机 fixture 集成两例通过，Release 38.5 秒、smoke 正常关闭/退出码 0。公开服务 live、macOS/Linux 实机、真实 Emby 在线/离线字幕和可见 UI 对照未验收。详见[在线字幕计划](../modules/music/ONLINE_SUBTITLES_PLAN.zh-CN.md)。不能与已接入的本地/Emby 字幕选择、样式和同步混为一项。
- **已实现并冻结，Windows 验证通过；平台人工验收待**：视频本地文件/网络 URL 临时播放与拖入本地视频。获批入口为本地文件选择器、网络串流输入，以及主桌面内容区/播放器窗口两个视频文件拖放目标；首页文本模块排序保持原状。OS 冷启动 open-files/CLI 尚未接入，明确列为后续缺口，不属于本批验收。临时身份使用稳定 SHA-256 64 字符 ID（文件为 `file` + 规范化路径，网络流为 `stream` + trim 后 URL），跨窗口 JSON 校验重算结果；原始路径、URL、令牌不持久化。已索引路径按来源 `relative_id` 精确复用身份及续播；临时目标为单项队列，未知项不写进度/活动记录。音轨/字幕/倍速偏好按原版稳定 ID 持久化；未知媒体没有 marker 外键目标，marker 仅内存并在关闭时清理。稳定偏好版本定向 19 项及完整 Flutter 回归（968 passed / 1 optional benchmark skipped，5 分 14 秒，exit 0）通过；之后补充网络串流提示 Escape/Enter 行为，4 文件 UI 专项 21 项/4 秒通过，未并入前述全量。最终 `dart analyze lib test integration_test` clean、386 个 Dart 文件 format 0 changed、diff-check clean；Windows Release 67.2 秒及五秒 smoke 通过。Windows 不写注册表/系统关联；macOS scope/lease 与 entitlement 已接线但未原生验证；`desktop_drop 0.8.0` 固定适配 SDK 3.47.6，未升级 SDK。macOS/Linux 原生、实体拖放/文件选择器、真实服务器非 HTTP 协议及精确 UI 视觉仍待实机验收；音乐、媒体库导入、批量拖放和外部播放器不并入本批，详见[专项计划](../modules/playback/PLAYER_TEMPORARY_PLAYBACK_PLAN.zh-CN.md)。
- **Windows 自动化、Release/smoke 通过；真实来源/跨平台验收待**：最终文件专项 23 项通过（后端 15、前端 7、Windows 原生 helper 1）；Dart 全量 991 passed / 2 条件跳过，`dart analyze` 无问题、397 个 Dart 文件 format 0 changes。全量包含后端 15 项，但 UI 损坏恢复补丁晚于全量文件载入；专项与全量结果分别记录、不累计相加。Windows Profile `integration_test/external_playback_test.dart` 跨 engine 测试通过，验证 secondary engine→IPC→主 service/helper、本地中文/`&` 路径、HTTP(S) 与失败回传，相关数据库表均为 0；不代表真实 Emby/VLC/系统默认关联验收。Release 49.1 秒、五秒 smoke 窗口响应正常/正常关闭/ExitCode 0。真实 Emby/VLC/系统默认关联、崩溃后 lease 回收及 macOS/Linux 未实机验证。排除音乐、默认文件关联/注册表及播放进度回读。详见[专项计划](../modules/playback/PLAYER_EXTERNAL_PLAYBACK_PLAN.zh-CN.md)。
- 窗口启动宽度/比例偏好及自适应；当前 `player_window_app` 仍固定 960×540。
- 降噪：pinned `hqdn3d` 能力及许可/分发依赖有差异，需单独依赖和产品方案，不得随意换 DLL 或作为锐化顺手扩展。
- 完整原版播放器视觉与交互验收仍未完成。功能已接入或 Windows Profile 通过均不等于逐项 UI 对照通过。

## 健康、任务、设置及其他原版功能

- 健康评分、忽略/恢复、失效路径/重复/元数据缺口检测及扫描/片头片尾分析/缓存任务中心已有接线；2026-11-02 健康中心状态面、任务行和任务操作视觉 P0 通过73项跨平台 Flutter 自动化，任务业务规则未变。macOS/Linux 真机及可见 UI 人工验收仍待。
- 在线补资料/修复没有实现；通用的原版后台任务、统一重试和恢复体系也不是全部完成。
- 设置页当前已按外观、视频播放与缓存、媒体库更新、元数据与匹配、字幕下载、数据/存储/诊断顺序组织已实现模块，并完成 Windows 自动化/交付 P0。音乐、缩略图、隐私、关于等仍未实现；引导、主题预设、界面语言、完整数据/存储/诊断能力及原版视觉/跨平台验收仍有缺口。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-11-01-设置页原版对齐-p0windows-自动化与交付验证通过)及[原版一致性审计](../design/ORIGINAL_PARITY_AUDIT.zh-CN.md#2026-11-01-设置页原版对齐-p0状态)。
- 原版设置里的界面语言、`posterMinWidth`/`posterMaxWidth`、重播新手引导仍待迁移。
- 本地数据库立即备份/从备份恢复、打开数据位置与统一空间整理已接入；一键清理仅清理可识别的无主视频缓存组，不删除任意无跟踪文件。后端/便携定向81项通过、1项条件跳过；补充缓存目录联接回归后，维护任务与便携存储专项22/22通过。前端设置/任务中心9/9及健康/设置回归20/20通过，Flutter 全量1,404通过/18条件跳过/0失败（1分29秒），analyze clean、534个 Dart 文件格式检查无改动、diff-check通过。Windows Release 50.8秒、隔离 smoke 通过；真实鼠标点击待验。完整存储诊断仍待迁移，macOS/Linux 按用户要求后置。该缺口不代表要增加开发期间的历史 schema 迁移。
- 保险库/隐私锁、Trakt 等原服务尚未形成对应完整闭环；`media_type_grid_picker` 当前禁用。

## 明确范围调整与后续新增

- **照片/相册**：用户已将其从当前产品入口、计划和验收范围移除；不作为本盘点的未实现待办。保护既有数据的识别/隔离与影视 artwork 是不同能力。
- **音乐**：后续独立大模块统一实现；目前只有部分音频索引同步，不并入视频播放器完成度。
- 音乐 AirPlay 支持状态待进一步核对；本盘点不据此宣称已支持或已实现。
- **WebDAV 设置云备份**：用户明确确认的后续新增需求，首版不要求 ReelNest 统一账号；它不是原版缺失功能，也不是当前原版迁移阶段。
- 原版本地数据库备份/恢复与数据位置/存储诊断属于原版待迁移，和新增 WebDAV 设置云备份是两项不同需求；新增本地备份能力不构成增加历史数据库 schema 迁移的授权。

## 建议分阶段路线

顺序是阶段建议，不是完成承诺；平台基础能力与短功能批次可并行推进。每个功能批次仍先读原版实现/测试，范围只覆盖该批，不把多项未完成功能打包成大阶段。

| 顺序 | 阶段 | 收口目标与边界 |
|---|---|---|
| P0 并行 | 桌面平台基础 | 尽早完成 macOS 本地目录持久授权与稳定卷身份；建立 macOS/Linux 原生构建、运行和基础交互验收路径，不能无限等待高级功能之后再做。 |
| 1（已实现并冻结） | 在线字幕 | 自动化与 Windows Release/smoke 已通过；macOS/Linux、真实来源、真实 Emby 与可见 UI 对照仍按[专项验收表](../modules/music/ONLINE_SUBTITLES_PLAN.zh-CN.md)待验。 |
| 2（自动化/Windows 验证通过） | 自定义播放器快捷键 | 59 个批准动作已实现；全量、定向、Windows Profile GPU/SW、Release 与 smoke 均通过。macOS/Linux、真实用户键盘与原版 UI 视觉验收仍待，详见[计划](../modules/playback/PLAYER_SHORTCUTS_PLAN.zh-CN.md)。 |
| 3（已实现并冻结，Windows 验证通过；平台人工验收待） | 本地文件/URL 临时视频与拖入 | 全量 968/1、Escape/Enter UI 专项 21 项、analyze/format、Windows Release/smoke 通过；macOS/Linux 原生、实体文件输入/拖放、真实服务器非 HTTP 协议及精确 UI 视觉验收待完成。详见[专项计划](../modules/playback/PLAYER_TEMPORARY_PLAYBACK_PLAN.zh-CN.md)。 |
| 4（Windows 验证通过） | 视频系统外部播放器 | 最终文件专项23项；全量991 passed/2条件跳过，analyze/format、Windows Profile跨engine、Release/smoke通过；真实 Emby/VLC/系统默认关联、崩溃回收和 macOS/Linux实机验收待完成。不含音乐、默认文件关联/注册表或进度回读。详见[专项计划](../modules/playback/PLAYER_EXTERNAL_PLAYBACK_PLAN.zh-CN.md)。 |
| 5（实现与 Windows 交付验证完成；全量/平台验收有缺口） | TMDB 本地电影元数据 | 最终定向复跑 `tmdb-final-targeted.log`：client16 + service14 + UI9 共39/39通过（18秒，exit 0，含series拒绝用例）。Windows Profile 原生业务用例及 marker skip native 独立复跑各自通过，不与专项/全量相加。全量 `tmdb-full-final.log` 为 1034 passed / 2 conditional skip / 1 native business test unfinished，exit 1，不记为全量通过。Delivery Release 56.0秒、五秒 smoke 正常关闭/ExitCode 0；后续缓存关闭取消专项46项通过，另一次 smoke 未重现此前约4.9秒的具体任务状态，不作为所有负载的关闭耗时保证。真实TMDB公服、macOS/Linux与精确视觉验收待。详见[专项计划](../modules/metadata/TMDB_MOVIE_METADATA_PLAN.zh-CN.md)及[缓存关闭取消记录](CACHE_SHUTDOWN_2026-10-26.zh-CN.md)。 |
| 5（实现与 Windows 交付验证完成；全量/平台验收有缺口） | TMDB 本地电影元数据 | 最终定向复跑 `tmdb-final-targeted.log`：client16 + service14 + UI9 共39/39通过（18秒，exit 0，含series拒绝用例）。Windows Profile 原生业务用例及 marker skip native 独立复跑各自通过，不与专项/全量相加。全量 `tmdb-full-final.log` 为 1034 passed / 2 conditional skip / 1 native business test unfinished，exit 1，不记为全量通过。Delivery Release 56.0秒、五秒 smoke 正常关闭/ExitCode 0；后续缓存关闭取消专项46项通过，另一次 smoke 未重现此前约4.9秒的具体任务状态，不作为所有负载的关闭耗时保证。真实TMDB公服、macOS/Linux与精确视觉验收待。详见[专项计划](../modules/metadata/TMDB_MOVIE_METADATA_PLAN.zh-CN.md)及[缓存关闭取消记录](CACHE_SHUTDOWN_2026-10-26.zh-CN.md)。 |
| 5b（实现与 Windows 验证通过；平台验收待） | TMDB 本地剧集手动匹配 | 后端最终定向102/102、UI12/12，analyze clean、417 Dart files format 0 changed；Windows Profile 原生业务用例、Release42.3秒与五秒 smoke 均通过。本批未跑全量。按既有有效季集号获取季详情（最多并发2、不逐集请求），更新已有 episode 的 title/overview/year 并保护身份、编号、路径、图片、播放记录；匹配期间集合/编号变化则拒绝整事务。真实TMDB公服、macOS/Linux与人工精确视觉待验。详见[专项计划](../modules/metadata/TMDB_SERIES_METADATA_PLAN.zh-CN.md)。 |
| 5c（Windows 定向交付验证通过；平台/真实公服验收待） | TMDB 本地剧集/动漫手动批量匹配 | 13文件160/160（41秒）、analyze clean4.8秒、44个变更 Dart 文件 format0 changed、diff-check通过；Windows Release52.7秒及五秒 smoke通过。首轮74/159为中间计数不累计。没有全量/native Flutter drive、真实TMDB公服、macOS/Linux、实体目录或可见UI验收；SourceRow未改，来源列表视觉对照未完成。详见[专项计划](../modules/metadata/TMDB_SERIES_METADATA_PLAN.zh-CN.md)。 |
| 5d（Windows 定向交付验证通过；平台/真实公服验收待） | TMDB 本地剧集/动漫定时自动匹配 | 15文件179/179（48秒）、analyze clean4.4秒；Windows Release45.9秒，`data/app.so` 为2026-10-27 22:07:19 +08、13,239,176 bytes；五秒 hidden smoke 于22:08:29 +08响应、正常关闭、ExitCode 0。48个工作区变更 Dart 文件 format0 changed、diff-check通过。与手动批量160项有覆盖重叠，分批记录不累计。未跑全量/native Flutter drive、真实TMDB公服、macOS/Linux、可见UI或真实15分钟墙钟周期验收。详见[专项计划](../modules/metadata/TMDB_SERIES_METADATA_PLAN.zh-CN.md)。 |
| 5e（Windows 定向交付验证通过；平台/实地视觉验收待） | 本地视频健康补充与 NFO 写回 | 定向15文件164/164（约9秒）、analyze无问题（3.9秒）、61个变更/新增 Dart 文件格式检查0更改、diff-check通过；覆盖 writer/policy/supplement、health UI、来源配置、TMDB与app回归，并验证 NFO 写入后读取及真实来源重扫恢复字段。此前失败/重复运行不累计。Windows Release44.3秒及五秒 hidden smoke通过（09:52:30 +08，响应/正常关闭/ExitCode 0）。仅本地电影、电视剧/动漫的健康一键补充可触发写回；默认关闭且要求来源参与元数据。索引先提交、NFO独立写入，失败保留索引并提示 warning，不是跨数据库/文件系统原子事务。普通单项/批量/定时匹配不写 NFO。macOS/Linux、真实 NAS/挂载与可见 UI 验收待。详见[阶段计划](../modules/metadata/LOCAL_VIDEO_METADATA_WRITEBACK_PLAN.zh-CN.md)。 |
| 5f（持久 URL 视频来源；缓存本轮 Windows 定向交付通过，整体模块未完成） | 持久 URL 视频媒体源 | URL来源浏览/详情/播放/进度、自动封面、健康管理与管理弹窗已接入。管理弹窗按原版保留单条/批量添加、名称、健康检查、封面、编辑、删除及空容器清理；删除确认说明本机下载文件不删除。此前 URL 管理 UI/数据/来源联动21项、2项native mpv conditional skipped、analyze、Windows Release38.5秒及正常关闭 smoke通过；封面修订8文件52/52、analyze、Release39.0秒/smoke通过，详见[URL计划](../modules/sources/URL_VIDEO_SOURCE_PLAN.zh-CN.md)。本轮 HTTP(S) URL 单视频原画缓存实现完成：11文件175/175、native mpv执行未跳过、`dart analyze lib test integration_test` clean、12个变更新增 Dart 文件格式检查0 changed、Windows Release67.7秒及2026-10-31 19:31:42 +08五秒 smoke通过（响应/正常关闭/ExitCode 0，报告已核验）。缺失/长度损坏缓存提示并在线回退、保留manifest；非HTTP(S)/清单地址显示禁用原因但已有缓存仍可删除。全量测试未运行；macOS/Linux、真实公网、人工可见 UI待。2026-11-02 URL poster 专项代码路径存在但无完整验证结论；Windows 原生 bundled mpv 对 BMP/TIFF/HEIC 解码成 PNG 探针3/3通过，保留尺寸且无黑帧过滤，不等于端到端/跨平台支持；导入限制32MiB/32MP/8192边长，schemaVersion未变、不清库。范围仅URL poster，不含 backdrop/公共合集。此前 browse/scroll 两项已由媒体库浏览 P0 修复；该缓存批次记录中的全量基线为1283 passed / 15 conditional skipped / 0 failed，当前全量已更新为1287/15/0。 |
| 6（基础闭环已实现；Windows 交付验证通过） | Jellyfin 基础视频连接器 | 共享协议 255/255、同步/界面组 61/61、独立 UI 2/2、Emby 基线 37/37、Windows Native 真实 mpv、Release/smoke 通过；本批未跑全量。真实服务器、macOS/Linux 与人工视觉验收待。详见[Jellyfin 计划](../modules/emby/JELLYFIN_PLAN.zh-CN.md)。 |
| 7（Plex 基础连接器已实现；Windows 自动验证通过） | Plex 视频来源闭环 | 独立 XML/`X-Plex-*` protocol、source identity 与本地 favorite 保护；Plex专属后端24/24、共享后端255/255、同步/UI 63项、前端2/2、Windows Native和Windows Release/smoke通过。组合报告有重叠，不重复累计。真实服务、macOS/Linux、人工视觉及辅助功能验收待。见[Plex 计划](../modules/emby/PLEX_PLAN.zh-CN.md)。 |
| 8 | 其他来源 | 网络视频来源/网络设备支持分别立项；内置 SMB/FTP/FTPS 连接挂载不能由已挂载目录替代。 |
| 7 | 集合、隐私与完整设置 | 智能/手动合集及封面、保险库/隐私锁、原版完整引导/主题/语言/设置，按原版模块拆分。 |
| 后续短批 | 鼠标与触控板 | 与键盘快捷键拆分；按原版动作、灵敏度、误触和跨平台行为另行实现/验收。 |
| 后续 | 音乐独立模块 | 统一实现本地/远程音乐浏览、分组、队列、播放；不提前把部分同步描述成音乐闭环。 |
| 后续新增 | WebDAV 设置备份 | 按已批准范围另行设计/实现/验收，不扩张成媒体源或自动双向同步。 |

## 每批固定完成标准

1. 对照原版 Swift/SwiftUI、连接器、依赖和测试；先列明该批功能边界与失败/取消行为。
2. 区分领域实现、平台接入、真实来源和用户可见页面；数据模型、feature flag 或配置字段不能单独算完工。
3. 每批提供相应自动化证据。Windows 自动化/Release/smoke 单列；真实 Emby/设备操作单列；macOS 原生、Linux 原生分别列证；原版 UI 视觉对照单列。
4. 清楚标出未执行/失败/不适用项；旧日期的验证数字保留原语境，不用它覆盖新代码，也不将单项通过泛化为全平台通过。

## 主要索引

- [共用视频播放器状态与专项索引](../modules/playback/PLAYER_STATUS.zh-CN.md)
- [本地来源与索引](../platforms/macos/LOCAL_SOURCES.zh-CN.md)
- [Emby 视频流程](../README.md#emby-视频)
- [首页模块](../README.md#首页)
- [项目边界](../PROJECT_SCOPE.zh-CN.md)
- [后续 WebDAV 设置云备份](../modules/system/CLOUD_SETTINGS_PLAN.zh-CN.md)
