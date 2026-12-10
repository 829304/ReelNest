# ReelNest 文档

更新时间：2026-11-29。

本目录保存 ReelNest 的项目约束、实施计划、模块说明、验证记录和历史试验资料。ReelNest 是 MediaLib 的 Flutter 重构版；第一阶段只开发和验收 Windows、macOS、Linux，功能、UI 与交互不自行增删改。

## 当前快照

- 最新播放器补齐 Windows Profile 原生、Release/smoke 和 Flutter 全量验证通过：libmpv GPU/软件去色带两用例通过，PQ/HLG 六种模式输出 BT.709，自动与 BT.2390 一致；BT.2390 使用33³ LUT。播放专项46/46（含实际 FTPS、原生 mpv、FFmpeg 可选测试），全量1,551通过/38条件跳过/0失败（-j4，1:57）；截图并发首轮唯一失败随后独立11/11及同并发全量复跑通过，未修改截图存储。Release61.0秒及隔离 smoke通过。FTP/FTPS 详情/右键支持快速预览及外部打开，使用运行期临时 loopback URL。真实第三方播放器、远端 NAS/HDR设备和 macOS/Linux 原生仍待。旧软件渲染限制仅保留为历史状态。

- Windows 本地影视缺失封面与截图设置（2026-11-17，已实现，8项定向通过）：默认截取10%视频帧并避开黑屏，可选原版样式默认封面或不生成；截图位置5%–30%每5%一档，并发1–4默认2。PNG 写入便携 `userdata/library/generated-artwork/`，索引使用 `local-cover:`；保护同目录已有海报及 TMDB 封面。设置在下次扫描/重扫生效，关闭生成后只清除自动封面引用并保留图片。全量测试与 Windows Release/smoke 待补。见[专项计划](LOCAL_VIDEO_ARTWORK_PLAN.zh-CN.md)和[阶段记录](NEXT_STAGE.zh-CN.md#2026-11-17-windows-本地影视缺失封面与截图设置)。

- Windows 网络设备来源（2026-11-16，SMB 阶段验证）：原版以 `NSWorkspace` 打开 SMB/FTP/FTPS，再选择已挂载目录。SMB Windows 实现及当时验证数字保持为该历史批次记录；FTP/FTPS 后续已获授权并完成 Windows 内置直连影视来源首批，详见[2026-12-04 阶段记录](NEXT_STAGE.zh-CN.md#2026-12-04-windows-ftpftps-直连影视来源首批)。真实用户 NAS/FTP 与 macOS/Linux 原生验收仍待。

- 一键清理（2026-11-16，Windows 自动化及 Release/smoke 通过）：仅整理应用缓存和任务历史，清理可识别的无主视频缓存组，不删除任意无跟踪文件；用户媒体和备份保留。补充缓存目录联接回归后，维护任务与便携存储专项22/22通过；Flutter 全量1,404通过/18条件跳过/0失败（1分29秒），analyze clean，534个 Dart 文件格式检查无改动，diff-check通过。Windows Release 50.8秒；AOT 含一键清理代码，`data/app.so` 时间00:51:12 +08；隔离 smoke 00:51:28 +08通过（响应5秒、正常关闭、exit 0、创建独立 SQLite）。真实鼠标点击和 macOS/Linux 尚未验收。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-11-16-一键清理)。

- 本地 SQLite 数据库备份与恢复（2026-11-12，实现完成）：入口位于 SettingsPage“数据、存储与诊断”分区；数据库/WAL/便携路径/关闭流程专项首轮复跑29项通过，新增 SQLite 复制失败保护专项5/5通过。全量1,396 passed / 18 conditional skipped / 0 failed（1分28秒），analyze clean，531 Dart 文件格式检查无改动，diff-check通过。Windows Release68.3秒及00:11:49 +08隔离 smoke 通过，产物含最终恢复确认与锁冲突提示；鼠标自动化未能启动（`0x8007000F`），真实点选及 macOS/Linux 原生验收待。路径和数据范围见[阶段记录](NEXT_STAGE.zh-CN.md#2026-11-12-本地-sqlite-数据库备份与恢复自动化与-windows-release-验证通过)和[数据字典](DATA_DICTIONARY.zh-CN.md#本地-sqlite-备份与恢复)。

- 媒体库维护路线（2026-11-09）：第一批疑似重复条目 Windows 自动化与交付验证通过：后端相关6文件74项、`health_ui_test.dart` 全文件14项、全量1,373通过/18跳过/0失败；analyze、522 Dart 文件格式检查及 diff-check 通过；Windows Release48.1秒与隔离目录 smoke 通过。真实媒体手动操作、原版像素对照及 macOS/Linux 原生验收待完成。第二批任务中心、第三批影视资料缺口；本地数据库备份/恢复顺延。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-11-09-媒体库维护第一批疑似重复条目windows-验证通过)和[健康评分与媒体库维护](HEALTH_SCORE.zh-CN.md#2026-11-09-媒体库维护第一批疑似重复条目windows-验证通过)。

- 智能视频合集（2026-11-08）：后端/前端功能接入及 Windows Release/smoke 验证通过；analyze clean、全量1,365通过/18跳过。相关四文件33项通过（智能后端13、前端4、手动合集11、公共分类5）。真实媒体源点击/播放、人工像素/实体交互和 macOS/Linux 原生验收待。详见[智能合集专项](VIDEO_SMART_COLLECTIONS.zh-CN.md)、[阶段记录](NEXT_STAGE.zh-CN.md#2026-11-05-智能视频合集-windows-定向交付验证通过)和[数据字典](DATA_DICTIONARY.zh-CN.md#智能视频合集)。

- 手动视频合集（2026-11-04）：Windows 自动化、Release 与隔离副本 smoke 验证通过。全量1348 passed / 18 conditional skipped / 0 failed；24个 Dart 文件格式检查0 changed，analyze clean，diff-check通过。真实媒体播放、人工视觉/鼠标及 macOS/Linux 原生验收仍待。范围、边界与证据见[专项文档](MANUAL_VIDEO_COLLECTIONS.zh-CN.md)、[阶段记录](NEXT_STAGE.zh-CN.md#2026-11-04-手动视频合集-windows-自动化与交付验证通过)；字段、复合主外键和索引见[数据字典](DATA_DICTIONARY.zh-CN.md#手动视频合集)。

- 公共视频分类导航与浏览（2026-11-04）：功能已实现，Windows 定向交付验证通过。最终前端三文件17/17、analyze clean、12 Dart 文件格式检查0 changed，Windows Release44.7秒及隔离副本五秒 smoke通过。阶段全量1336/18/0在最后 UI 路由和 retry 调整前运行，最终修改后未重跑。人工 UI/鼠标、真实媒体播放和 macOS/Linux 原生验收待。详见[分类计划](PUBLIC_VIDEO_CATEGORIES.zh-CN.md)与[阶段记录](NEXT_STAGE.zh-CN.md#2026-11-04-公共视频分类导航与浏览-windows-定向交付验证通过)。

- URL poster：持久 URL 视频支持手动截帧、自定义封面及自动/手动操作仲裁。Windows 定向交付通过：14文件157/157，analyze/format/diff-check通过，Release 55.6秒及五秒 smoke通过。decoder deadline 最后改动后未重跑全量，历史全量有非全绿限制；macOS/Linux、真实可见 UI 和公网验收仍待。详见[专项计划](URL_VIDEO_SOURCE_PLAN.zh-CN.md)。
- 前端 P0 收口：健康/任务中心与共享弹窗（2026-11-02）：健康中心 loading/error/empty 稳定高度；任务中心状态、取消/清除操作和窄窗/200%文字缩放任务行完善，任务业务规则不变。`AppInlineNotice`、危险确认按钮及来源别名/自动缓存弹窗样式收口。sidebar/settings/sources/health/task/dialog 的浅深色、Windows/macOS/Linux Flutter变体、200%文字缩放和高 DPI 自动化共73项通过，定向 analyze 11项0 issues；Windows Release 成功，产物 `apps/client/build/windows/x64/runner/Release/reelnest.exe`，耗时52.1秒。跨平台变体不代表 macOS/Linux 真机验收。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-11-02-前端-p0-收口健康任务中心与共享弹窗自动化通过)及[一致性审计](design/ORIGINAL_PARITY_AUDIT.zh-CN.md#2026-11-02-前端-p0-收口健康任务中心与共享弹窗)。
- 设置页原版对齐 P0（2026-11-01）：按原版顺序组织当前已实现设置，统一页面骨架、共享控件、键盘操作、滚动/焦点恢复与 Reduce Motion；未实现的音乐、缩略图、隐私、关于仍保持待办。设置定向59/59，全量1307 passed / 15 skipped / 0 failed，analyze 0 issues；Windows Release42.9秒及 hidden smoke通过。发行打包白名单规则经核对，仅允许程序文件与 `data/`，排除登录态、缓存及 PDB。macOS/Linux 原生及可见 UI/实体键鼠验收待。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-11-01-设置页原版对齐-p0windows-自动化与交付验证通过)和[一致性审计](design/ORIGINAL_PARITY_AUDIT.zh-CN.md#2026-11-01-设置页原版对齐-p0状态)。
- 桌面外壳与侧边栏 P0（2026-11-01）：保留原版侧栏尺寸/缩进/分组，统一导航行状态与键鼠菜单；状态卡按文字缩放稳定58–80px，隐藏/恢复侧栏保留路由、子树、Emby展开、滚动和宽度。定向65项、全量1299 passed / 15 skipped / 0 failed、analyze clean；Windows Release51.9秒及22:11:36 +08五秒 hidden smoke通过。1088×720、2× DPR、200% text、Windows/macOS/Linux Flutter平台变体有自动化覆盖，但不等于原生验收。可见视觉、实体键鼠、高 DPI 实机、真实服务器及 macOS/Linux 原生待验。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-11-01-桌面外壳与侧边栏-p0windows-验证通过)及[原版一致性审计](design/ORIGINAL_PARITY_AUDIT.zh-CN.md#2026-11-01-桌面外壳与侧边栏-p0状态)。
- 来源管理 SourceRow P0（2026-11-01）：本地/URL/Emby/Jellyfin/Plex 来源行统一状态、进度、响应式标题与“来源操作”菜单；菜单支持鼠标、右键、Menu键和 Shift+F10，行状态覆盖 hover/press/focus/working/Reduce Motion。SourceRow专项4/4、相关组合57/57、Flutter平台变体32/32、最终全量1291 passed / 15 skipped / 0 failed，analyze clean；Windows Release47.1秒和17:24:01 +08五秒 hidden smoke通过。平台变体不代表原生验收；真实可见UI、实体键鼠、真实服务器、高DPI人工视觉、macOS/Linux原生待。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-11-01-来源管理-sourcerow-p0windows-定向交付验证通过)、[本地来源文档](LOCAL_SOURCES.zh-CN.md#2026-11-01来源管理-sourcerow-p0windows-定向交付验证通过)及[一致性审计](design/ORIGINAL_PARITY_AUDIT.zh-CN.md#2026-11-01-来源管理-sourcerow-p0-状态)。
- 详情页次级图片清晰度与加载稳定性 P0（2026-11-01）：剧集行和 URL 来源管理缩略图显示解码最低宽256；详情图库在同一图片身份已有小图变体时，以缓存预览过渡至1280大图。图库既有500/1280/185请求档与远程策略不变，不清理用户数据。最终全量1288/15/0，定向27/27、关联66/66、analyze clean；Windows Release44.8秒及12:56:25 +08五秒 hidden smoke通过。人工、真实远程图片与 macOS/Linux 验收待。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-11-01-详情页次级图片清晰度与加载稳定性-p0windows-验证通过)、[详情说明](EMBY_DETAILS.zh-CN.md#2026-11-01详情图库次级图片清晰度与加载稳定性-p0)及[URL来源计划](URL_VIDEO_SOURCE_PLAN.zh-CN.md)。
- 首页/搜索/详情海报显示解码档 P0（2026-11-01）：首页竖卡640、继续观看横卡960、搜索缩略图128、横向详情 Hero 640，竖向详情沿用海报墙512；Hero 大背景按实际显示尺寸解码。仅调整显示解码档，远程海报仍默认700px、backdrop默认1280px请求/缓存。最终全量1287/15/0，场景档专项31/31、相关组合64/64、analyze clean；Windows Release45.3秒及12:31:38 +08五秒 hidden smoke通过。人工与跨平台验收待。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-11-01-首页搜索详情海报显示解码档-p0windows-交付验证通过)及[本地来源说明](LOCAL_SOURCES.zh-CN.md#2026-11-01：首页搜索详情海报显示解码档-p0windows-交付验证通过)。
- 海报清晰度 P0（2026-11-01）：海报墙最低显示解码尺寸提高到512×768px，对齐原版256×384pt目标及2×桶；本地、Emby/Jellyfin/Plex、URL 共用的卡片海报路径生效，本批未改远程取图宽度。Emby远程字节仍使用既有默认700px缓存/请求档，预热与可见项的显示 image key/解码尺寸一致。尺寸化显示缓存生成新独立项，非网格小图维持按实际尺寸解码；悬浮高光改用 screen 混合。最终全量1287/15/0，专项9/9，实际定向组合164/164，analyze clean；Windows Release45.9秒及12:14:41 +08五秒 hidden smoke通过。人工可见及跨平台验收待。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-11-01-海报清晰度-p0-修复windows-定向交付验证通过)及[本地来源说明](LOCAL_SOURCES.zh-CN.md#2026-11-01海报清晰度-p0-修复windows-定向交付验证通过)。
- 本地/URL 媒体库 LibraryView P0 完整化（2026-11-01）：全顶层投影搜索、已看/缓存/类型筛选、排序、扫描、选择及批量操作已接入；列表刷新失败保留海报和滚动位置，详情返回恢复锚点；菜单键/Shift+F10 支持本地、URL、Emby及片头片尾菜单。最终全量1287 passed / 15 skipped / 0 failed、受影响模块85项、analyze clean；Windows Release78.6秒及11:27:37 +08正常关闭12秒 smoke通过。macOS/Linux原生、真实来源与可见 UI 原版对照仍待。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-11-01本地url-媒体库-libraryview-p0-完整化windows-交付验证通过)和[本地来源说明](LOCAL_SOURCES.zh-CN.md#2026-11-01本地url媒体库-libraryview-p0完整化windows-交付验证通过)。
- 本地媒体库主界面 P0（2026-11-01）：本地/URL 网格布局、焦点遍历、滚动状态及共享卡片行为对齐；加载/空态/错误稳定占位、分页失败保留已载入内容、窄窗高字号页头适配完成。最终本地页/生命周期/来源定向10/10、较宽组18/18通过；核心实现全量 analyze clean、全量基线1283 passed / 15 skipped / 0 failed，最终补丁后未重跑全量。Windows Release57.4秒及00:25:35 +08正常关闭 smoke通过，烟测数据已清理。详见[阶段记录](NEXT_STAGE.zh-CN.md)。
- 媒体库浏览 P0（2026-10-31）：共享滚动 hover 抑制覆盖本地及 Emby/Jellyfin/Plex 网格；Emby 首屏文案、preparing、分页 footer 和错误保留卡片已收口。8个定向测试文件64/64、analyze clean、Windows Release50.6秒；该批 smoke 只确认进程存活5秒后由测试主动终止。全量历史中间结果1278/15/1已由11-01全量1283/15/0取代，artwork 队列时序失败未在最新全量复现；两项 browse/scroll 失败已修。详见[阶段记录](NEXT_STAGE.zh-CN.md)。

- 前端 P0 剩余桌面菜单与远程来源策略面板（2026-10-31）：Mlink 媒体库排序/剧集季选择统一迁移到 `AppMenuControl<T>`；远程痕迹同步模式文案与紧凑菜单对齐原 Swift，ReelNest 品牌按项目约束保留。定向5 passed、analyze clean（63.9秒）、Windows Release58.0秒及正常关闭 smoke通过；未跑全量，未做可见 UI 或 macOS/Linux 实机验收。代码提交 `16d082be93009205d82c10f7a6cc476ecfac4d00` 已推送。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-10-31-前端-p0-剩余桌面菜单与远程来源策略面板windows-定向验证通过)。
- 共享下拉控件第二批：媒体库与 TMDB（2026-10-31）：Emby/Jellyfin/Plex 类型/排序菜单和 TMDB 匹配宽容度/自动拉取周期已复用 `AppMenuControl<T>`，设置与业务逻辑不变。定向47 passed、analyze clean（5.3秒）、Windows Release48.6秒、正常关闭 smoke通过。本批未跑全量，上一批全量基线不变。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-10-31-前端-p0-共享下拉控件第二批媒体库与-tmdbwindows-定向验证通过)。
- 设置页下拉选择控件统一 P0（2026-10-30）：共享 `AppMenuControl<T>` 按原版玻璃菜单与自适应控件收口，已迁移自动扫描、播放器模式、已看判定和缓存上限，业务值与持久化未改。定向29 passed、analyze clean（4.9秒）、Windows Release59.4秒、正常关闭 smoke通过；本批未跑全量。上一批1247/14/2为独立历史基线。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-10-30-前端-p0-设置页下拉选择控件统一windows-定向验证通过)。
- 普通页面桌面菜单与首页媒体卡右键菜单 P0（2026-10-30）：菜单主题、表面、紧凑项及 hover/focus 统一；首页右键菜单按原版现有功能子集补语义图标/分组，危险操作标红，播放器局部深色菜单保持独立。定向25 passed、analyze clean、Windows Release60.5秒及 smoke通过。当时全量1247/14/2中的 browse/scroll 两项已于10-31媒体库浏览 P0 修复并通过目标回归；该阶段的历史计数不改写。当前全量结果与唯一失败见[媒体库浏览 P0](NEXT_STAGE.zh-CN.md)。
- 全局顶部浮窗通知 P0（2026-10-30）：生产 toast 移至 DesktopShell 内容区顶部并对齐原版通知胶囊；FIFO单条显示、最多12条等待、超时/手动关闭及宿主清理已实现。最终有效测试80项通过（组合79/79及追加队列上限；app_feedback最终7/7），analyze、format/diff-check、Windows Release59.3秒和正常关闭 smoke通过。首轮6项为旧隔离测试缺应用作用域，后增加安全降级后通过。可见像素、实体鼠标、长时队列、高DPI及macOS/Linux原生实机仍待。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-10-30-前端-p0-全局顶部浮窗通知对齐原版windows-定向交付验证通过)。
- 全局危险操作确认弹窗 P0（2026-10-30）：共享确认样式收口为紧凑单层表面，默认安全聚焦“取消”，危险确认保持红色；调用方业务语义不变。7文件60项通过、analyze、format/diff-check、Windows Release104.6秒和正常关闭 smoke通过。可见逐像素、实体键鼠、高DPI及macOS/Linux原生实机仍待。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-10-30-前端-p0-全局危险操作确认弹窗收口windows-定向交付验证通过)。
- 播放器错误反馈与决策弹窗 P0（2026-10-29）：进度保存失败采用专用决策弹窗，播放操作错误改播放器内通知，外部字幕选择错误改面板内联显示；原业务行为不变。6文件87项通过、analyze、Windows Release37.9秒和正常关闭 smoke通过。真实文件选择器失败注入、可见媒体视觉与macOS/Linux验收仍待。详见[播放器状态](PLAYER_STATUS.zh-CN.md#2026-10-29-播放器错误反馈与决策弹窗-p0)和[阶段记录](NEXT_STAGE.zh-CN.md#2026-10-29-播放器错误反馈与决策弹窗-p0windows-定向验证通过)。
- 播放器窗口尺寸与自适应 P0（2026-10-29）：默认1120优选宽度，横竖屏与真实视频比例自适应，记忆普通横屏宽度并正确恢复全屏/最大化/迷你窗状态；360px窄窗 Dock 约束已覆盖。5文件54/54、analyze、Windows Release38.5秒及正常关闭 smoke通过。未验可见真实窗口、实体缩放、竖屏真实视频、macOS/Linux或全量测试。详见[播放器状态](PLAYER_STATUS.zh-CN.md#2026-10-29-播放器窗口尺寸与自适应-p0)与[阶段记录](NEXT_STAGE.zh-CN.md#2026-10-29-播放器窗口尺寸与自适应-p0windows-定向验证通过)。
- 来源主页 P0 以原版 Swift `SourcesView.SourceRowView` 为基线，Windows 定向交付验证通过：8文件82/82、analyze clean、33个Dart文件format 0 changed、diff-check通过；Windows Release52.7秒及五秒 smoke（21:32:15 +08，响应/正常关闭/ExitCode 0）通过。严格84px常态/hover行高与52×52头像断言通过。真实可见UI逐像素复核、macOS/Linux原生、系统目录选择器和真实远程服务仍待，不宣称全局UI一致。见[本地来源文档](LOCAL_SOURCES.zh-CN.md#2026-10-28来源主页-p0windows定向交付验证通过)及[当前阶段记录](NEXT_STAGE.zh-CN.md#2026-10-28-来源主页-p0windows定向交付验证通过)。
- 媒体源系统 P1 首批已按原 Swift 对齐 SourcesPage 空态、加载态及来源类型卡；14个前端用例、全项目analyze和Windows Release34.7秒通过。隐藏启动探针5秒响应，但未能正常关闭窗口，不计smoke通过；可见像素人工验收待。详情见[阶段记录](NEXT_STAGE.zh-CN.md#2026-10-29-媒体源系统-p1-首批windows-前端与-release-验证通过smoke-未完成正常关闭)。
- 媒体源系统 P1 第二批已统一本地向导、来源类型选择及 Emby/Jellyfin/Plex 的共享三步指示器，并补齐步骤无障碍语义、Reduce Motion 与单焦点类型卡交互。7文件41/41、全项目analyze、Windows Release38.0秒和正常关闭 hidden smoke通过（10:38:42 +08，ExitCode 0，无进程残留）；可见像素人工验收及 macOS/Linux仍待。与首批结果分批记录。详见[第二批阶段记录](NEXT_STAGE.zh-CN.md#2026-10-29-媒体源系统-p1-第二批windows-定向交付验证通过)。
- 远程媒体源设置 P0 已按原版收口：同步全部/单库卡、来源类型图标、加载/空态和独立错误重试状态已实现；7文件57/57、全项目analyze、Windows Release46.2秒及正常关闭 hidden smoke通过（14:54:06 +08，ExitCode 0），diff-check通过且无进程残留。可见像素人工验收、macOS/Linux仍待。详见[设置 P0 阶段记录](NEXT_STAGE.zh-CN.md#2026-10-29-媒体源设置-p0windows-定向交付验证通过)。
- TMDB 本地剧集/动漫：手动批量阶段 13 文件 160/160、analyze、Windows Release/smoke 通过；定时自动匹配阶段 15 文件 179/179（48秒）、最终 analyze（4.4秒）、Windows Release（45.9秒）及五秒 hidden smoke（22:08:29 +08，响应/正常关闭/ExitCode 0）通过。自动批次 `data/app.so` 为 2026-10-27 22:07:19 +08、13,239,176 bytes；48个工作区变更 Dart 文件 format 0 changed、diff-check通过。两阶段测试有覆盖重叠，分别记录、不累计；未跑全量/native Flutter drive、真实公服、macOS/Linux、真实15分钟墙钟周期或可见UI验收，SourceRow视觉对照仍待。详见[剧集 TMDB 计划](TMDB_SERIES_METADATA_PLAN.zh-CN.md)。
- 本地视频健康补充与 NFO 写回：15 个定向文件 164/164、analyze、61 个 Dart 文件格式检查及 diff-check 通过；包含写回后 LocalMetadataService 读取和真实来源重扫恢复字段。Windows Release 44.3 秒及五秒 hidden smoke（09:52:30 +08，响应/正常关闭/ExitCode 0）通过。先提交 ReelNest 索引，再独立尝试 NFO，失败保留索引并提示 warning；普通 TMDB 单项/批量/定时匹配不写 NFO。macOS/Linux、真实 NAS 与可见 UI 验收仍待。详见[本地视频元数据写回计划](LOCAL_VIDEO_METADATA_WRITEBACK_PLAN.zh-CN.md)。
- 持久 URL 视频来源管理弹窗 P0 已对照原版收口：URL/UI/数据/来源联动21项通过、2项native mpv conditional skipped、analyze clean、Windows Release38.5秒及正常关闭 smoke通过（15:05:46 +08，ExitCode 0，无残留进程）。管理/删除确认、视觉表面、交互和静态加载态已纳入本批；macOS/Linux、可见逐像素 UI、真实服务和全量测试仍待。封面修订和离线下载等未迁移范围见[URL 视频来源计划](URL_VIDEO_SOURCE_PLAN.zh-CN.md)。
- 来源向导与来源设置 P0（2026-10-27）：已接入原版三步结构及四种当前实现的来源类型；第三步策略保存经 `SourceOptions` 持久化，schema 不变。定向/核心90/90、analyze 0 issues、Windows Release 41.9秒、smoke 21:21:32 +08通过。未实现连接器仍保留迁移范围；来源主页 `SourceRow` 尚未完成原版逐像素/逐交互对照。详见[本地来源阶段记录](NEXT_STAGE.zh-CN.md#2026-10-27-来源向导与来源设置-p0windows-验证通过)。
- 本地媒体自动监控与增量更新（2026-10-27）：8文件78/78通过（16秒），analyze clean（4.6秒）、Windows Release 43.4秒、五秒 hidden smoke 通过（20:54:10 +08，响应/正常关闭/ExitCode 0）；来源 schema 未变。未跑全量/native Flutter drive/可见截图/真实 NAS 或移动盘拔插；Windows 强制 `perDirectory` 用例不代表 Linux 原生验收，macOS/Linux 实机与 macOS 持久目录授权仍待。详见[本地来源文档](LOCAL_SOURCES.zh-CN.md#自动监控与增量更新2026-10-27windows-自动化release-验证通过)。
- 媒体库主界面页头 P0 对齐原版：共享页头恢复原版标题簇、TV 图标、动作对齐与窄布局；移除额外页头卡片/管理按钮并保留原版筛选条双层表面。跨来源63项及补充22项通过，format/analyze、Windows Release41.0秒和五秒 smoke通过。未做真实服务器可见 UI、实体输入、高 DPI、macOS/Linux 精确视觉验收；不代表全局 UI 一致。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-10-27-媒体库主界面-p0-页头对齐原版windows-验证通过)。
- 公共逻辑提取（2026-10-27）：第一批净减48行，176项相关测试通过，Windows Release 47.4秒及20:10 +08 五秒 smoke 通过；第二批净减62行，97/97相关测试通过（8秒）、analyze clean、format 0 changed，Windows Release 46.3秒及20:21:52 +08 五秒 smoke 通过（隐藏窗口响应、正常关闭、ExitCode 0）。两批验证分别记录，不与前端41秒构建混用；不代表全量测试或三平台验收。详见[公共逻辑提取记录](COMMON_LOGIC_EXTRACTION_2026-10-27.zh-CN.md)。
- 原版侧边栏状态卡 P0 第三批 Windows 定向交付验证通过：缺失文件/疑似重复 attention 轮换及原版卡体、glyph、渐变、动画、进度条约束已实现；最终交叉组59/59、复核7/7、analyze clean、format/diff-check通过，Windows Release44.7秒及五秒 hidden smoke通过。可见逐像素、真实健康数据长时轮换、macOS/Linux仍待；音乐、更新、保险库、赞赏和任务操作尚未迁移，侧栏整体未完成。详见[第三批阶段记录](NEXT_STAGE.zh-CN.md#2026-10-29-侧边栏状态卡-p0-第三批收口windows-定向交付验证通过)及[状态总览](IMPLEMENTATION_STATUS_2026-10-23.zh-CN.md#状态基线)。
- P0 本地媒体卡视觉一致性收口已按 `PosterGridView.swift` / `HomeVividTokens` 修正：专项1/1、核心 UI 35/35、Jellyfin/Plex 前端4/4、全项目 analyze、Windows Release 40.9秒及五秒 smoke（10:38:12 +08，响应/关闭/exit 0）与人工窗口复核通过。缺图占位内标题与卡片底部标题为原版设计，均保留。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-10-27-p0-本地媒体卡视觉一致性修正windows-验证通过)。
- 原版视觉纠偏第一批已完成：复用 PointerInspectTilt、媒体海报倾斜、详情 hero/海报与收藏和书签动作回归原版布局。定向16/16、跨来源47/47、analyze、Windows Release 41.0秒及隐藏 smoke 通过。此批不代表全局像素一致；来源/设置/首页逐页审计与 macOS/Linux 实机视觉仍待。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-10-27-原版视觉纠偏第一批windows-验证通过)。
- P0 媒体网格悬浮阴影层级已修正：视觉专项最终2/2、跨来源组合最终63/63，analyze、diff-check、Windows Release 39.7秒和隐藏 smoke通过。首次63项组合因新退出断言少 pump 一帧失败，调整时序后同一组合通过。此项只解决主悬浮阴影遮挡，不代表工具栏/图标/全页面像素审计完成。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-10-27-p0-媒体网格悬浮阴影绘制层级修正)。
- Plex 基础视频连接器已实现：Token 认证、选库、分页浏览/详情与直连播放、进度和已看写回；专属后端 24/24、共享后端 255/255、同步/UI 63 项、Windows Native、Release 与五秒 smoke 通过。各组有重叠，不重复累计；本批未跑全量测试。真实 Plex、macOS/Linux、人工视觉与辅助功能验收仍待。详见[Plex 计划](PLEX_PLAN.zh-CN.md)。

- Jellyfin 基础闭环已实现并交付 Windows Release/smoke；共享协议 255/255、同步/界面组 61/61、Emby 基线 37/37、UI 2/2 和 Windows Native 真实 mpv 业务用例通过。本批未运行全量 Flutter 测试；真实服务器、macOS/Linux 和人工视觉验收仍待。详见[Jellyfin 计划](JELLYFIN_PLAN.zh-CN.md)。
- TMDB 本地电影元数据：最终定向合并复跑 39/39（client16 + service14 + UI9，18秒，exit 0，含series拒绝用例）；全量为 1034 passed / 2 conditional skip / 1 native business test unfinished（exit 1），不能记为全量通过。Windows Delivery Release 与五秒 smoke 通过；随后缓存关闭取消专项46项通过、Windows Release/smoke 通过，该次未复现此前约4.9秒任务状态。真实公服、macOS/Linux 与精确视觉验收待。详见[专项计划](TMDB_MOVIE_METADATA_PLAN.zh-CN.md)及[缓存关闭取消记录](CACHE_SHUTDOWN_2026-10-26.zh-CN.md)。
- 本地剧集 TMDB 手动匹配实现与 Windows 验证完成：后端102/102、前端12/12，Windows Profile 原生、Release/smoke 通过；本批未跑全量，真实公服、macOS/Linux 与人工精确视觉验收待。详见[剧集元数据计划](TMDB_SERIES_METADATA_PLAN.zh-CN.md)。
- [2026-10-23 统一实现状态盘点](IMPLEMENTATION_STATUS_2026-10-23.zh-CN.md)：当前已接入/未实现能力、平台与来源验收边界及建议路线；本轮未重跑测试或构建。
- 在线字幕已冻结并通过最终自动化与 Windows Release/smoke：924 passed / 1 optional benchmark skipped，含专项 39 项；Windows Profile GPU/SW 本机 HTTP fixture 集成两例通过。macOS/Linux 实机、真实 Emby 在线/离线字幕、公开源 live 与可见 UI/原版视觉验收仍待。详见[在线字幕计划与验收模板](ONLINE_SUBTITLES_PLAN.zh-CN.md)。Podnapisi 本机 DNS 暂不可用，不代表无搜索结果；OpenSubtitles live 因暂无测试 API Key 未执行。
- 自定义播放器快捷键代码、自动化及 Windows Release/smoke 验证通过（2026-10-24）：domain 覆盖 59 个动作；最终串行全量 941 passed / 1 optional benchmark skipped，五个定向测试文件 60 passed / 13 秒（包含新增 17 项）；Windows Profile GPU/SW 实际 mpv fixture integration 两例通过。`dart analyze` clean、374 个 Dart 文件 format 0 changed、diff-check clean。Windows Release 79.9 秒成功，五秒 smoke 正常响应并关闭、退出码 0；macOS/Linux、精确视觉、实体键盘和真实 Emby 验收仍待。`openExternal` 随外部播放模块后补；范围见[迁移计划](PLAYER_SHORTCUTS_PLAN.zh-CN.md)。
- 视频系统外部播放器 Windows 自动化、Release/smoke 验证通过：最终文件专项 23 项，全量 991 passed / 2 条件跳过，analyze clean、397 个 Dart 文件 format 0 changes；专项与全量数字不累计相加。Windows Profile 跨 engine、Release 49.1 秒及五秒 smoke（窗口响应、正常关闭、ExitCode 0）通过。真实 Emby/VLC/系统默认关联、崩溃后 lease 回收及 macOS/Linux 实机验收待完成。详见[专项计划](PLAYER_EXTERNAL_PLAYBACK_PLAN.zh-CN.md)。
- 本地文件/网络 URL 临时视频播放与拖入本地视频已获用户批准。稳定偏好版本全量 968 passed / 1 optional benchmark skipped（5 分 14 秒），之后 Escape/Enter UI 专项 4 文件 21 项/4 秒通过，不并入全量数字。最终 analyze clean、386 个 Dart 文件格式检查通过；Windows Release 67.2 秒及五秒 smoke（响应、正常关闭、退出码 0）通过。macOS/Linux 原生、实体拖放/文件选择器、真实服务器非 HTTP 协议和精确 UI 视觉仍待实机验收。详见[专项计划](PLAYER_TEMPORARY_PLAYBACK_PLAN.zh-CN.md)。
- 首页按来源刷新与偏好快照复用（2026-10-22）：96 项相关回归、130 项变更路径回归通过（有重叠）；10,003 媒体夹具访问计数确认构建偏好覆盖时不遍历基底媒体列表。仍读取来源全部偏好行，保留未知范围全局通知及原推荐行为。analyze、Windows Release、23:52 五秒 smoke 通过；真实大库交互、长期 CPU/内存及 macOS/Linux 原生性能仍待。详见[优化记录](SCOPED_REFRESH_PERFORMANCE_2026-10-22.zh-CN.md)和[当前阶段](NEXT_STAGE.zh-CN.md#2026-10-22-首页按来源刷新与偏好快照复用)。
- 首页搜索性能优化（2026-10-22）：已解码搜索文档通过有界 LRU 复用并在 DB 写入/范围变化时失效；Emby 过期搜索实际终止 isolate。91 项相关测试通过，阈值最终调整后 16 项、analyze、Windows Release 和 23:40 五秒 smoke 通过。持久搜索 isolate 未实现；真实大库可见 UI 与 macOS/Linux 性能仍待验收。详见[优化记录](SEARCH_PERFORMANCE_2026-10-22.zh-CN.md)及[当前阶段](NEXT_STAGE.zh-CN.md#2026-10-22-首页搜索复用与-emby-过期任务取消)。
- 视频播放器音频均衡器已实现，Windows 自动化验证通过：后端 17 项、UI 14 项、显式 native 的全量 873 passed / 1 skipped；Windows Profile GPU/SW 实际功能用例通过，353 Dart 文件格式检查 0 改动、analyze clean。Windows Release 41.2 秒成功，14:57:45 +08:00 五秒 smoke 正常响应并关闭、退出码 0。真实设备听感、真实 Emby、macOS/Linux 原生和原版 UI 视觉仍待。详见[阶段计划与验证边界](PLAYER_VIDEO_EQUALIZER_PLAN.zh-CN.md)及[阶段记录](NEXT_STAGE.zh-CN.md#2026-10-22-视频播放器音频均衡器已实现windows-自动化验证通过跨平台真实设备验收待)。
- 播放器截图已实现、Windows 自动化验证通过：显式启用 native 的全量测试 859 passed / 1 skipped，analyze clean、348 个 Dart 文件格式检查 0 改动；Windows Profile GPU/SW 截图及 viewport 功能用例通过，Release 40.5 秒成功、五秒 smoke 通过。macOS/Linux 原生实机、真实用户 Emby 及原版 UI 视觉逐项验收仍待；Windows callback 修复只针对观测到的 resize 竞态。详见[阶段与最终证据](NEXT_STAGE.zh-CN.md#2026-10-22-播放器截图阶段已实现windows-自动化验证通过)、[数据字典](DATA_DICTIONARY.zh-CN.md#player_preferences)和[播放器实现记录](PLAYER_PRECISION_BACKEND.zh-CN.md#2026-10-22-播放器截图实现与验证)。
- 2026-10-22 Windows 播放器窗口与 IME 修复：非迷你窗口 chrome 从 y=0 起高 54px，标题区及右侧拖拽带可拖动、窗口按钮保持独立；Windows inactive/hidden/paused 时释放 TextField 焦点，恢复后重连当前 IME。61 项关键回归、analyze、Windows Release 43.7 秒和 09:28:12 +08:00 五秒 smoke 通过。输入法处理仅限 Windows；详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-10-22-windows-播放器窗口-chrome-拖拽与-ime-焦点修复)及[播放器 UI 验证](PLAYER_PRECISION_BACKEND.zh-CN.md#2026-10-22-windows-播放器窗口-chrome-拖拽与-ime-焦点修复)。
- Emby 媒体库性能优化（2026-10-21）：排序内复用标题解析；后续演员作品批量读取和想看/评分偏好增量覆盖也已实现。排序功能回归分批 64+19 项，增量读取相关回归 80 项通过；增量批次全量为 838 passed / 10 按配置跳过。两个批次均有独立 Windows Release/smoke 证据。Flutter test 排序基准仅反映函数耗时，不代表整页或真实 Emby 性能。持久搜索 isolate、真实大库可见 UI 和 macOS/Linux 原生性能仍待。详见[排序性能检查](PERFORMANCE_REVIEW_2026-10-21.zh-CN.md)、[增量读取记录](LIBRARY_INCREMENTAL_READS_2026-10-21.zh-CN.md)和[当前阶段](NEXT_STAGE.zh-CN.md#2026-10-21-emby-媒体库排序性能优化)。
- 前端 P1-G 全局弹层与反馈表面统一：新增公共 toast/inline notice 与确认弹窗，普通页面反馈和确认样式统一并迁移来源、设置、健康及 Emby 批量移除；播放器专用深色 UI 保持独立，业务流程和按钮语义不变。关键回归 110 项、本批全量 834 项通过/9 项既有条件跳过；另有 2026-10-21 统一提交前最终工作区复验，全量 843 passed / 0 skipped（9 项 native 均执行）、analyze clean、339 个 Dart 文件 format 0 changed、diff-check clean。该复验未重建；最新 Windows Release 仍为 36.6 秒，16:20:50 +08:00 五秒 smoke 通过。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-10-21-前端-p1-g全局弹层与反馈表面统一)。
- 前端 P1-F 仪表盘与任务中心视觉收口：新增共享 dashboard surfaces，统一健康页状态/分区、4/2/1 列概览卡和扫描/分析/离线缓存任务表面；不新增检测规则、后台任务或 schema 变化。最后定向复验 25/25、targeted analyze clean；全量 832 passed / 9 skipped、全项目 analyze 仍通过。最终 Windows Release 36.6 秒及 2026-10-21 15:23:53 +08:00 五秒 smoke 通过，1088×720 明/暗主题健康页截图人工复核通过。真实 Emby、实体键鼠、高 DPI、macOS/Linux 原生目视仍待。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-10-21-前端-p1-f仪表盘与任务中心视觉收口)和[健康评分/仪表盘](HEALTH_SCORE.zh-CN.md#2026-10-21-p1-f仪表盘与任务中心视觉收口)。
- 播放后台性能优化四项已落地并通过自动化验证：显式 mpv 的全量 841/0（9 项 native 实际运行）、analyze、335 文件 format 和 diff-check 通过；90,006 条媒体（其中 90,000 条为无关剧集）的内存 fixture 中目标剧集仅读 3 条，完整偏好 getter 从 25 次 SQL 收敛至 1 次快照。Windows Release 首轮 39.1 秒，最终增量构建 **26.4 秒成功**；2026-10-21 14:55:53 +08:00 五秒 hidden smoke 正常响应、关闭且退出码 0。无真实 Emby 性能对比/提升比例，macOS/Linux 原生和长时性能验收仍待。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-10-21-播放后台性能优化四项落地自动化验证及-windows-releasesmoke-完成)。
- 前端 P1-E 首页视觉收口：按原版统一加载/错误/部分同步状态、统计卡、搜索、视频行/卡、Hero、搜索结果、布局编辑和运行状态卡；保留首页模块及原业务/持久化，未新增照片、音乐或模块。7 个测试文件 97 项通过，全项目 analyze 无问题，Windows Release 37.3 秒成功。真实本地/Emby 混合数据、海报/长标题/大量内容、实体键鼠、高 DPI 及 macOS/Linux 原生实机视觉仍待。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-10-21-前端-p1-e首页视觉收口)、[首页计划](HOME_IMPLEMENTATION_PLAN.zh-CN.md#2026-10-21-p1-e首页视觉收口)和[运行状态](HOME_RUNTIME_STATUS.zh-CN.md#2026-10-21首页运行状态视觉收口)。
- 前端 P1-D 设置/服务器页视觉统一：新增共享 `settings_surfaces.dart` 并迁移设置、观看、缓存、健康忽略和服务器页；保持原业务与默认值，不加入 WebDAV/音乐/照片或未实现设置项。来源加载骨架增加 reduced-motion 兼容的轻微呼吸。相关 Flutter 测试 52 项通过，全项目 analyze 无问题，Windows Release 构建成功。实机 UI、高 DPI、真实服务器操作、缓存路径/清理及 macOS/Linux 原生构建与实机验收仍待。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-10-21-前端-p1-d设置与服务器页面视觉统一)。
- 媒体源管理与添加流程 P1-C 视觉收口：来源卡常态平铺与交互反馈、紧凑横向工具条、统一状态卡/弹窗/确认对话框及 12px 弹窗安全边距；不改来源操作业务、默认值或连接器范围。6 个相关测试文件 58 项通过，单文件补充复验、全项目 analyze 及 Windows Release 41.8 秒构建通过；未做启动 smoke。真实目录/Emby 流程、可见鼠标键盘、长路径与来源数、高 DPI、macOS/Linux 原生实机视觉仍待。详见[媒体源说明](LOCAL_SOURCES.zh-CN.md#2026-10-21媒体源管理与添加流程-p1-c-视觉收口)和[阶段记录](NEXT_STAGE.zh-CN.md#2026-10-21-前端-p1-c媒体源管理与添加流程视觉收口)。
- 本地与 Emby 媒体详情页 P1-B 视觉收口：统一静态页头/Hero/状态卡和横向操作条，修正季标题按钮层级、剧集既有观看状态提示及 extras 间距；不改变播放、评分、想看、已看写回或缓存业务。相关回归 47 项通过，全项目 `flutter analyze --no-pub` 通过，Windows Release 构建成功。真实 Emby 可见 UI、鼠标/键盘、长列表、高 DPI 及 macOS/Linux 原生实机视觉验收仍待。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-10-20-前端-p1-b媒体详情页视觉收口)与[详情页说明](EMBY_DETAILS.zh-CN.md#2026-10-20媒体详情页-p1-b-视觉收口)。
- Emby 媒体库浏览页 P1-A 前端收口：筛选控制栏按原版组件参数重构，补齐状态反馈、减少动画、680×382 窄窗布局及四行加载骨架；不改分类/筛选排序规则、服务器行为或持久化。全量 analyze 通过，导航与浏览定向测试 45 项通过（Windows/macOS/Linux 平台变体、明暗主题）；最终源码 Windows Release 构建 39.8 秒成功。本轮未做启动 smoke；真实媒体库人工视觉、实体键鼠及三桌面原生验收仍待。详见[阶段记录](NEXT_STAGE.zh-CN.md#2026-10-20-前端-p1-a-emby-媒体库浏览页收口)与[Emby 导航](EMBY_NAVIGATION.zh-CN.md#2026-10-20媒体库浏览页-p1-a-前端收口)。
- 当前两项 P2 修复定向、全量和 Windows Release/smoke 验证完成：28 项定向、全量 753 passed / 6 skipped，analyze、296 文件格式检查及 diff-check 通过；Release 45.7 秒，五秒 smoke 正常响应并关闭。无 schema 变更、无用户数据删除、未提交推送。详见[字幕说明](PLAYER_TRACKS.zh-CN.md#p2-修正快速连续样式更新合并windows-验证完成)与[项目边界](PROJECT_SCOPE.zh-CN.md#p2-修正数据库目录边界校验windows-验证完成)。
- 画面显示五项已接通，后端 13 + UI 2 项定向通过。Windows Profile texture 比例/裁切/镜像像素比较及旋转 getter/属性检查通过；768/7 全量、七项 native DLL 专项、Windows 严格暂停 resize 为上一轮结果，本轮未重跑全量。2026-10-17 macOS/Linux 暂停 resize P2 定向 15/15、Windows Profile GPU/SW 及 CMake 下载重试后的 Windows Release/smoke 均通过。2026-10-19 Linux 新增软件 renderer 等比例视口适配：使用上游 `texture_sw.h` 真实 1920×1080 caps，对项目生成 C++ helper/setter/getter 在 Windows 主机编译并以 test doubles 验证（10 组尺寸及自动/旋转/guard 场景、有/无 SW 宏均通过；上游 callback/getter 漂移故障注入均被拒绝）。这不是 Linux GTK/EGL 构建或实机视觉验收；Linux 大窗口/高 DPI/暂停 resize 以及 macOS 原生构建/实机验收仍待。真实 Emby、人工视觉验收、发行前依赖材料归档与通知清点仍待。详见[画面显示 P2 记录](PLAYER_VIDEO_DISPLAY_PLAN.zh-CN.md#p2-macoslinux-暂停时视口-resize-不主动重绘实现落地平台验收待完成2026-10-17)中的 2026-10-19 Linux 补充。
- 用户已批准播放器画面色彩调整五项：亮度、对比度、饱和度、伽马、色相（-100…100，默认 0，步进 5，单项重置）；全局 JSON 偏好 `global.videoColorAdjustments`，完整对象单条写入既有 `player_preferences`，无 schema 变更，本地/Emby 共用。Windows Profile GPU YUV420 五项及 GPU/SW 宽色度 YUV 四组组合/边界像素对比通过；ASS 矢量白字幕在黑画面上显示正常，无字幕时保持全黑；平滑 RGB 梯度确认 hue/saturation 保持原版无效语义而 brightness 生效。当前两条 GPU/SW texture 用例通过，后端 15 + UI 2 共 17 项通过，偏好读取失败不阻断播放回归通过，静态分析 `lib`/`test`/`integration_test` 无问题。暂停尺寸往返 400×240→320×180 已通过：恢复后画面/色彩与白色 ASS 平均像素差 <2、暂停仍为 `yes`、`time-pos` 偏差 <0.02 秒。全量 783 passed / 7 skipped（57 秒）通过；Windows Release 构建 55.0 秒成功，五秒 smoke 于 2026-10-18 18:51:54 +08:00 通过（隐藏窗口响应、正常关闭、退出码 0）。macOS Ruby/Swift、Linux 原生构建、真实 Emby、高分辨率 CPU 长测、非 seekable 流未验收；历史 768/7 不计本轮。详见[画面色彩调整计划](PLAYER_VIDEO_COLOR_ADJUSTMENTS_PLAN.zh-CN.md)。
- 用户已批准的两项原版播放性能控制已实现：硬件解码模式（兼容/自动/关闭）与弱网内存缓冲。全量 817/0、Profile GPU/SW、Windows Release/smoke 通过；但 Profile fixture 不含可硬解视频且 `hwdec-current=no`，不能据此声称实际硬解启用。loopback Range 测试不证明真实 Emby 或弱网收益；真实压缩媒体硬解、Emby、macOS/Linux 原生和人工 UI 验收仍待。范围/偏好结构见[当前阶段记录](NEXT_STAGE.zh-CN.md#video-performance-settings)与[数据字典](DATA_DICTIONARY.zh-CN.md#player_preferences)。
- 去色带与 HDR 色调映射本轮 GPU 路径实现及 Windows 自动化验证完成：Profile GPU/SW 两场景、backend 12 + UI 2、全量 **829 passed / 0 skipped**、analyze/328 文件 format、Windows Release 40.4 秒和 smoke 通过。纯 SW renderer 的任何用户渲染设置编辑（包括默认值）明确拒绝、不保存；读取默认偏好静默，非默认保留 DB 并提示。SW 限制来自渲染路径，与硬件解码无关，软件解码+GPU renderer 仍可用。真实 HDR 片源/显示器、真实 Emby、macOS/Linux 原生及人工 UI 验收待，详见[当前阶段记录](NEXT_STAGE.zh-CN.md#video-deband-tone-mapping)和[数据字典](DATA_DICTIONARY.zh-CN.md#player_preferences)。
- 用户已批准迁移原版锐化四档与滤镜链组合；降噪仅依赖核查并形成实施方案，不在本轮实现。`global.videoSharpenMode` 默认 `off`、持久化原版 enum 名称。共享 owned-filter helper 已接入；锐化 Dart 12 项、显式 DLL native 1 项均包含于启用 `REELNEST_MPV_PATH` 的最终全量 **803 passed / 0 skipped（39 秒）**，全部 8 项 native 实际执行并通过。Windows Profile GPU/SW 锐化用例（17 秒）和 `video_color_test.dart` 两 renderer 用例（19 秒）通过，medium 锐化 ASS/黑画面/暂停 resize 正常，且 19 秒运行已验证关闭锐化后恢复 RGB 原语义。headless native 用例 Temp namespace 通过 `IOOverrides` 隔离至自身 sandbox；PID 复用仅为候选解释，未由崩溃栈独立确诊，未改生产 runtime。318 个 Dart 文件格式 0 改动、analyze clean、diff-check 无错误。代码/UI 已冻结，Windows production Release 42.5 秒和五秒 smoke 均通过；详见[锐化计划](PLAYER_VIDEO_SHARPEN_PLAN.zh-CN.md)。
- 画面显示五项已接通，后端 13 + UI 2 项定向通过。Windows Profile texture 比例/裁切/镜像像素比较及旋转 getter/属性检查通过；768/7 全量、七项 native DLL 专项、Windows 严格暂停 resize 为上一轮结果，本轮未重跑全量。下载重试逻辑更新后的 Windows Release 45.1 秒和 2026-10-16 23:39 smoke 通过。2026-10-17 macOS/Linux 暂停 resize P2 最新 Dart 定向 15/15、analyze 0、305 文件 format 0 改动、diff-check 通过；Windows Profile GPU/SW 两场景及 Linux 生成补丁两种宏配置 MSVC/test doubles 检查通过。Windows Release 41.0 秒和 00:17:46 smoke 通过。Mac Ruby/Pods/Swift、Linux GTK/EGL 原生构建、CI 与两端实机 resize 未验收，不代表两平台原生验收完成。固定 archive 新缓存校验通过，冷缓存网络下载仍未验证。真实 Emby 与人工视觉验收待；发行前仍需长期归档依赖源码/许可证材料并清点通知。详见[画面显示 P2 记录](PLAYER_VIDEO_DISPLAY_PLAN.zh-CN.md#p2-macoslinux-暂停时视口-resize-不主动重绘实现落地平台验收待完成2026-10-17)。
- Windows 绿色便携存储本轮验证完成：全量 731 passed / 6 skipped、analyze clean、289 Dart format 0 改动、Profile 原生 portable_runtime 1 项通过；Release 39.2 秒、不同 cwd 单次 WM_CLOSE smoke 两次、空白 userdata 和 ZIP 白名单均通过。ZIP 含 exe/`data/app.so`，不含用户数据目录或 PDB。Roaming 仍有 518 字节旧凭据 `.dat`，删除受限，需用户手动删除；新版不读取或改写。旧 DB/log、Local 缓存和 Release 副本已清，便携运行需使用空白配置重新添加 Emby；验证范围仅限 Windows，不代表 macOS/Linux 便携。详见[项目边界](PROJECT_SCOPE.zh-CN.md#用户确认的-windows-便携存储约束本轮-windows-验证完成)与[数据字典](DATA_DICTIONARY.zh-CN.md)。
- 播放故障诊断批次最终定向 native、analyze、格式/diff 检查通过，Windows Release 40.8 秒和五秒 smoke 通过；701/4 全量为最后三行兜底修正前结果。真实 Emby 根因仍待新版复现，macOS/Linux 原生未验收；详见[高级播放与当前批次记录](PLAYER_PRECISION_BACKEND.zh-CN.md)。
- 用户于 2026-10-16 明确授权新增播放器输入速率提示：代码已冻结，backend 54、UI 27、隔离 native 2 项通过，analyze、269 文件格式及 diff 检查通过；Windows Release 39.6 秒及五秒 smoke 通过。本轮未跑上一轮 701 项全量；真实 Emby、实体键鼠和 macOS/Linux/三端视觉验收仍待。详见[专项记录](PLAYER_PRECISION_BACKEND.zh-CN.md#用户授权播放器输入速率提示代码冻结windows-验证完成三端验收待定2026-10-16)。
- 播放器六项实时统计实现及 Windows 验证完成：原实现全量 743 passed / 6 skipped、Windows Profile texture 专项及 production Release/smoke 通过；最新整合全量 768 passed / 7 skipped。既有 `playback_stats_test` Windows Profile texture 回归报告与旧库一致，`renderPasses=false`、HTTP cache 读数可用，不切换 VO 强采。真实 Emby、实际硬解启用、转码/切画质、macOS/Linux、可见 UI/视觉及长时间性能验收仍待。详见[实时统计计划](PLAYER_REALTIME_STATS_PLAN.zh-CN.md)。
- 当前播放器主线：片头片尾的首页/媒体库/详情检测入口、系列批量分析与任务中心已接入；最终全量 685 passed / 3 skipped、分析、Windows Release 和启动检查通过。开发前基线为 `fab5dda`；真实来源、三端实机、原版 UI 验收仍待。字幕样式/音画同步及其 Windows 自动化状态以[当前播放器盘点](IMPLEMENTATION_STATUS_2026-10-23.zh-CN.md)和[字幕音轨记录](PLAYER_TRACKS.zh-CN.md)为准；不要沿用旧记录中的 Windows Release/smoke“待复验”状态。ASS/位图、macOS/Linux、Emby 和视觉验收边界见专项记录。
- 最新播放器 UI 固定深色 Chrome 色板覆盖 Dock、右键精度菜单、各设置面板及嵌套菜单，不随海报明暗变浅且不影响普通页面；右键菜单重复迷你悬浮窗入口已移除，迷你悬浮窗仅保留 Dock 按钮和 `P` 快捷键。`playback_test.dart` 20/20、7 个弹层相关测试 47/47、targeted analyze clean；Windows Release 34.5 秒及 2026-10-16 11:03:30 +08:00 五秒 smoke 通过。真实窗口/三端视觉验收未完成，见[Dock 批次记录](PLAYER_PRECISION_BACKEND.zh-CN.md#当前-ui-批次播放器控制栏-dock-重构2026-10-15)。
- 最近完成：高级播放首批章节/书签、单片循环、A–B 与逐帧底层和 UI 接入，以及侧栏/主题整理；此前首页 H1/H2/H3、视频健康评分和来源刷新状态保护已接通。
- 最新侧栏 hover 修复完成 45 项定向回归和 Windows Release/启动冒烟；Windows 结果不代表 macOS/Linux 原生验收，细节见[Emby 导航记录](EMBY_NAVIGATION.zh-CN.md#2026-10-14侧栏菜单悬浮点击残影修复)。
- 来源媒体库 P0 UI 增量已记录：海报卡进度/评分/悬停状态、Emby 视频库响应式工具栏与筛选/状态面板、本地/Emby 共用详情页层级调整。相关范围、原版文件映射和 98 项定向验证见[Emby 导航](EMBY_NAVIGATION.zh-CN.md)、[详情](EMBY_DETAILS.zh-CN.md)及[源码映射](design/SOURCE_MAPPING.md)；原生截图/逐像素验收仍待，全量整合复验见下方记录。
- `4d4a0ee` 的 587 项及后续 609+2 均为历史批次结果。P1-A 之前的提交前整合复验覆盖了两轮 P0 UI、侧栏/Emby 与 Logo 改动：全量 616 项通过、2 项默认关闭的原生用例跳过；这是历史基线，各独立批次“当时未跑全量”的记录仍准确保留。最新 P1-B 全量和 Windows 结果见下方。macOS/Linux 原生验收、真实 Emby 播放仍待，详见[高级播放接口与验证](PLAYER_PRECISION_BACKEND.zh-CN.md#提交前整合复验2026-10-14)。
- P1-A 专项当时为 62 项定向测试且未跑全量；此前 616+2 仅是当时基线。详见[P1-A 验证](PLAYER_PRECISION_BACKEND.zh-CN.md#播放器-p1-a剩余时间控制栏锁定与播放信息2026-10-14)。
- P1-B 的 7 个相关测试文件 66 项、全量 620 项通过/2 项跳过、Windows Release 与 smoke 均为 P1-C 前的验证；迷你窗目视与 macOS/Linux 原生验收仍待。详见[P1-B 验证](PLAYER_PRECISION_BACKEND.zh-CN.md#播放器-p1-b迷你悬浮窗与窗口置顶2026-10-14)。
- 最新播放器 P1-C 自动化验证完成：全量 643 passed / 3 skipped，分析零问题，时间轴/语义树专项及 native 抽帧通过；Windows Release 42.3 秒构建与五秒 smoke 通过。真实 Emby、人工可见窗口交互/视觉和 macOS/Linux 原生验收仍待，P1-C 详细边界见[播放器专项记录](PLAYER_PRECISION_BACKEND.zh-CN.md#播放器-p1-c时间轴预览图2026-10-15)。
- 尚未由该记录证明：真实 Emby 完整操作、实际滚动帧率、macOS/Linux 原生运行、三桌面端原版 UI 对照。
- 独立音乐模块已完成 Windows 本地/Emby 首批、歌单/歌词/标签与音源进阶能力；最新音乐库浏览、播放交互、首页和全局搜索接入的 Windows 全量为1,517通过/3条件跳过、定向69通过，严格 Dart analyze、Release 及隔离启动/响应/正常退出通过。此前进阶批次验证及功能范围见[阶段记录](NEXT_STAGE.zh-CN.md#2026-11-29-音乐库浏览播放交互与首页搜索接入)。线上资料/歌词仍是手动查询；逐屏可见视觉、macOS/Linux原生及真实设备验收待。
- WebDAV 设置备份是后续明确新增功能，当前不实施。
- 用户于 2026-10-12 明确暂不实现照片模块：照片/相册、照片搜索和首页照片墙移出当前入口、计划与验收范围，恢复需重新确认；影视图片功能保留。后续调整与验证见[照片范围记录](PHOTO_SCOPE_DECISION.zh-CN.md)。

当前任务和完成条件见[当前阶段记录](NEXT_STAGE.zh-CN.md)、[播放器总表](PLAYER_STATUS.zh-CN.md)与[高级播放接口及当前批次](PLAYER_PRECISION_BACKEND.zh-CN.md)。首页未完成验收继续保留在[首页实施计划](HOME_IMPLEMENTATION_PLAN.zh-CN.md)。历史测试数字只代表对应批次，不覆盖后续代码。

## 阅读顺序

1. [2026-10-23 统一实现状态盘点](IMPLEMENTATION_STATUS_2026-10-23.zh-CN.md)：当前已接入/未实现能力、平台与来源验收边界及建议路线。
2. [项目边界与一致性要求](PROJECT_SCOPE.zh-CN.md)：产品范围、平台、品牌、数据库和验收约束。
3. [当前阶段记录](NEXT_STAGE.zh-CN.md)：当前下一批及从早期本地来源到首页的实施时间线。
4. [首页实施计划](HOME_IMPLEMENTATION_PLAN.zh-CN.md)：当前 H1 → H2 → H3 主线和验收条件。
5. [项目结构与模块设计](PROJECT_STRUCTURE.zh-CN.md)：代码布局、职责和依赖方向。
6. [开发指南](DEVELOPMENT.zh-CN.md)：环境、命令、构建、CI 和原生验证边界。
7. [原版一致性核对清单](design/ORIGINAL_PARITY_AUDIT.zh-CN.md)：源码依据、当前迁移摘要、现有偏差和历史审计。
8. [三桌面端实现与验收矩阵](PLATFORM_VERIFICATION_MATRIX.zh-CN.md)：按平台区分自动化、原生、真实环境和 UI 对照。

文档作者和模块负责人还应阅读[文档维护规范](DOCUMENTATION_GUIDE.zh-CN.md)；涉及持久化时阅读[数据字典](DATA_DICTIONARY.zh-CN.md)。

若文档叙述冲突，按“用户最新明确要求与 `AGENTS.md` → 项目边界 → 原版指定源码基线 → 当前代码/测试与最新专项记录 → 历史计划”的顺序判断。

## 项目约束与设计

| 文档 | 用途 |
|---|---|
| [项目边界与一致性要求](PROJECT_SCOPE.zh-CN.md) | 权威范围、三桌面端、功能/UI 一致性及数据库原则 |
| [文档维护规范](DOCUMENTATION_GUIDE.zh-CN.md) | 文档类型、状态、验证等级、更新与归档规则 |
| [模块规格模板](templates/MODULE_SPEC_TEMPLATE.zh-CN.md) | 新模块或重大补齐使用的统一规格模板 |
| [Flutter 重构实施计划](FLUTTER_IMPLEMENTATION_PLAN.zh-CN.md) | 完整来源范围、阶段目标和验收标准 |
| [项目结构与模块设计](PROJECT_STRUCTURE.zh-CN.md) | 当前与目标目录、模块职责及依赖方向 |
| [数据字典](DATA_DICTIONARY.zh-CN.md) | 当前 SQLite schema、媒体身份、缓存和敏感数据边界 |
| [三桌面端实现与验收矩阵](PLATFORM_VERIFICATION_MATRIX.zh-CN.md) | Windows、macOS、Linux 的实现状态与验证证据 |
| [原版源码映射](design/SOURCE_MAPPING.md) | Swift/SwiftUI 到 Flutter 的来源映射 |
| [原版一致性核对清单](design/ORIGINAL_PARITY_AUDIT.zh-CN.md) | 已读源码、当前偏差及验收缺口 |
| [原版缺陷防引入清单](design/ORIGINAL_DEFECT_GUARDS.zh-CN.md) | 远程读取、缓存提交、重下载和 FFmpeg 回归要求 |
| [初始化决策](decisions/0001-client-bootstrap.md) | 初始化时期的应用标识、依赖和工程选择 |
| [GitHub 仓库与发布规划](GITHUB_REPOSITORY_PLAN.zh-CN.md) | 仓库、分支、CI、版本、签名与发布安排 |
| [设置云备份与恢复计划](CLOUD_SETTINGS_PLAN.zh-CN.md) | 后续 WebDAV 设置备份；尚未实现 |

## 首页

| 文档 | 状态与内容 |
|---|---|
| [首页实施计划](HOME_IMPLEMENTATION_PLAN.zh-CN.md) | 当前计划；H1 基础闭环、H2 推荐/搜索/状态、H3 编排与桌面验收 |
| [首页 H1 实现记录](HOME_H1.zh-CN.md) | 跨来源统计、续播/历史、想看/收藏、最近剧集、分页与刷新 |
| [首页 H2 推荐实现记录](HOME_H2_RECOMMENDATIONS.zh-CN.md) | 每日推荐、剧集推荐、高分精选、封面配色和后台计算 |
| [首页跨来源视频搜索](HOME_SEARCH.zh-CN.md) | 搜索字段、分组、可取消后台匹配、来源隔离及详情返回 |
| [首页搜索性能优化（2026-10-22）](SEARCH_PERFORMANCE_2026-10-22.zh-CN.md) | 已解码搜索文档有界 LRU、数据库写入/范围失效、Emby 过期 worker 终止及验证边界 |
| [首页按来源刷新与偏好快照优化（2026-10-22）](SCOPED_REFRESH_PERFORMANCE_2026-10-22.zh-CN.md) | 按来源刷新、不可变内容快照上的偏好覆盖、全局通知兼容与回归边界 |
| [首页运行状态](HOME_RUNTIME_STATUS.zh-CN.md) | 来源、基础健康和任务摘要，读取不触发扫描，检测范围与验证记录 |
| [视频健康评分](HEALTH_SCORE.zh-CN.md) | 原版首页/仪表盘公式、本地/Emby 视频范围、重复/详情缺口、忽略恢复与验证 |
| [首页编排](HOME_LAYOUT_EDITOR.zh-CN.md) | 原版编辑入口、拖动/隐藏/恢复、串行持久化与失败重试、桌面组件验证 |
| [首页进度与清除修复](HOME_PROGRESS_FIXES_2026-10-12.zh-CN.md) | 百分比进度、记录区分及远程失败提示 |

## 本地来源与公共浏览

| 文档 | 内容 |
|---|---|
| [本地媒体源与索引](LOCAL_SOURCES.zh-CN.md) | 目录来源、扫描、SQLite、来源隔离和平台边界 |
| [持久 URL 视频媒体源计划](URL_VIDEO_SOURCE_PLAN.zh-CN.md) | 封面修订8文件52/52；管理弹窗P0 21项通过、2 native conditional skip、analyze、Windows Release/smoke通过；URL离线缓存仍为候选 |
| [媒体源别名与 Emby 图标](SOURCE_ALIASES.zh-CN.md) | 侧栏 Logo、来源别名和持久化 |
| [来源刷新与页面生命周期](SOURCE_PAGE_LIFECYCLE_FIX_2026-10-12.zh-CN.md) | 刷新期间保留滚动、多选、分页游标和详情状态 |
| [媒体库进入详情的海报闪烁修复](POSTER_TRANSITION_2026-10-12.zh-CN.md) | 页面切换时的海报占位与过渡修复 |
| [无媒体库与 NAS 的测试方案](MEDIA_TESTING.zh-CN.md) | 合成媒体、可播放样本、SMB 模拟和平台验证 |

## Plex

| 文档 | 内容 |
|---|---|
| [Plex 基础视频来源闭环计划](PLEX_PLAN.zh-CN.md) | 协议边界、原版映射、分项验证、Windows 产物与未完成验收 |

## Jellyfin

| 文档 | 内容 |
|---|---|
| [Jellyfin 基础连接器闭环计划](JELLYFIN_PLAN.zh-CN.md) | 基础闭环及 Windows Release/smoke 已交付；共享协议 255/255、同步/界面组 61/61、Emby 基线 37/37、UI 2/2、Windows Native 真实 mpv 业务用例通过；真实服务、macOS/Linux 与人工视觉验收待 |

## 公共元数据

| 文档 | 内容 |
|---|---|
| [TMDB 本地电影元数据第一批计划](TMDB_MOVIE_METADATA_PLAN.zh-CN.md) | 实现与 Windows Delivery Release/smoke 验证完成；全量存在 1 个未收尾 native 用例，真实公服、跨平台和视觉验收待 |
| [TMDB 本地剧集元数据计划](TMDB_SERIES_METADATA_PLAN.zh-CN.md) | 单项匹配、手动批量与定时自动匹配均有独立记录；自动阶段 179/179、analyze、Windows Release/smoke 通过。真实公服、全量、跨平台与人工视觉验收待 |
| [本地视频健康补充与 NFO 写回计划](LOCAL_VIDEO_METADATA_WRITEBACK_PLAN.zh-CN.md) | 定向 164/164、analyze、format/diff-check、Windows Release/smoke 通过；macOS/Linux、真实 NAS 与可见 UI 待验 |

## 视频播放

| 文档 | 内容 |
|---|---|
| [共用视频播放器实现盘点](PLAYER_STATUS.zh-CN.md) | 本地/Emby 共用播放器已实现能力、固定剩余范围及验收边界 |
| [本地视频播放与续播](LOCAL_PLAYBACK.zh-CN.md) | 独立窗口、进度、基础控制和失败保护 |
| [本地文件与网络 URL 临时播放计划](PLAYER_TEMPORARY_PLAYBACK_PLAN.zh-CN.md) | 开发中：全量、Escape/Enter 专项、analyze/format、Windows Release 与 smoke 通过；跨平台及真实设备验收待完成 |
| [播放队列与播完行为](PLAYER_QUEUE.zh-CN.md) | 同系列队列、相邻项和三种结束行为 |
| [字幕、音轨与音量面板](PLAYER_TRACKS.zh-CN.md) | 本地/双字幕、音轨、输出和增强设置；在线字幕开发状态与最终验收见下方专项计划 |
| [在线字幕搜索与下载计划](ONLINE_SUBTITLES_PLAN.zh-CN.md) | 实现已冻结，924/1 全量自动化及 Windows Release/smoke 通过；三桌面端实机、真实源和可见 UI 验收边界 |
| [基础播放设置与防休眠](PLAYER_BASIC_SETTINGS.zh-CN.md) | 倍速、续播、已看阈值、音量和平台防休眠 |
| [高级播放首批接口与验证](PLAYER_PRECISION_BACKEND.zh-CN.md) | 章节/书签、单片循环、A–B、逐帧、用户授权的输入速率提示及验证边界 |
| [播放器自定义快捷键迁移计划](PLAYER_SHORTCUTS_PLAN.zh-CN.md) | 2026-10-24 自动化及 Windows Release/smoke 通过：941 passed / 1 optional benchmark skipped、`dart analyze`/374 文件 format/diff-check clean、Windows Profile GPU/SW 两例通过；平台/UI 实机验收待补 |
| [系统外部播放器迁移计划](PLAYER_EXTERNAL_PLAYBACK_PLAN.zh-CN.md) | Windows 自动化/Release/smoke通过；真实 Emby/VLC/系统默认关联、崩溃回收及 macOS/Linux 实机验收待完成 |
| [播放器实时统计计划](PLAYER_REALTIME_STATS_PLAN.zh-CN.md) | 六项统计语义、状态与隐私边界；Windows Profile texture 回归通过（`renderPasses` 当前不可用），跨平台及真实场景验收待完成 |
| [播放器画面显示计划](PLAYER_VIDEO_DISPLAY_PLAN.zh-CN.md) | 五项显示设置的原版偏好、默认值、UI 与引擎映射、平台 native 验收边界；接线及 Windows Profile texture 阶段验证通过，Release/跨平台/真实来源验收待完成 |
| [播放器画面色彩调整计划](PLAYER_VIDEO_COLOR_ADJUSTMENTS_PLAN.zh-CN.md) | 五项色彩调整实现及 Windows 验证完成（含 Release/smoke）；macOS/Linux 原生、真实来源与边界验收待完成 |
| [播放器画面锐化与滤镜组合计划](PLAYER_VIDEO_SHARPEN_PLAN.zh-CN.md) | 锐化四档与原版滤镜链迁移；降噪只做 pinned FFmpeg/运行时/分发依赖核查并提出方案，不在本轮实现 |

## Emby 视频

| 文档 | 内容 |
|---|---|
| [Emby 基础闭环计划](EMBY_PLAN.zh-CN.md) | E1–E3 的历史阶段计划和验收范围 |
| [连接与选库（E1）](EMBY_CONNECTION.zh-CN.md) | 登录、凭据、选库、恢复与重新认证 |
| [分页同步与浏览（E2）](EMBY_SYNC.zh-CN.md) | 分页、完整快照、取消/失败保护和基础浏览；超大响应自适应缩页见[首次浏览与人物作品](EMBY_LOADING.zh-CN.md#2026-10-15-超大响应分页自适应修复) |
| [播放与进度同步（E3）](EMBY_PLAYBACK.zh-CN.md) | 鉴权播放、续播、队列、痕迹模式和上报 |
| [收藏、已看与服务器字幕](EMBY_ACTIONS_SUBTITLES.zh-CN.md) | 状态写回/回滚、批量观看和文本字幕 |
| [服务器详情、演职员与艺术照](EMBY_DETAILS.zh-CN.md) | 详情缓存、人员、图片和技术信息 |
| [视频媒体库导航与浏览](EMBY_NAVIGATION.zh-CN.md) | 来源树、分库、筛选、排序、P0 浏览 UI 调整及侧栏切换按压态残留修复 |
| [演员作品批量读取与偏好增量刷新](LIBRARY_INCREMENTAL_READS_2026-10-21.zh-CN.md) | 演员作品批量 SQLite 读取、按来源偏好版本和 Emby 展示快照增量覆盖及验证边界 |
| [首次浏览与人物作品](EMBY_LOADING.zh-CN.md) | 前台分页、后台批量索引和服务器人物作品 |
| [画质与缓存](EMBY_QUALITY_CACHE.zh-CN.md) | 转码画质、图片/视频缓存、手动离线和容量维护 |
| [自动离线订阅与任务入口](EMBY_OFFLINE_SUBSCRIPTIONS.zh-CN.md) | 订阅范围、暂停/到期、网络策略和任务控制 |
| [右键、多选与图片内存缓存](EMBY_LIBRARY_ACTIONS.zh-CN.md) | 菜单、批量栏、索引移除和解码缓存 |
| [初始评级与显示分类](EMBY_CLASSIFICATION_RATING.zh-CN.md) | 评分换算和顶层分类投影 |
| [启动侧栏修复](EMBY_STARTUP_NAVIGATION_2026-10-12.zh-CN.md) | 缓存目录先显示、加载数量和展开响应 |
| [首次剧集播放与分页保护](EMBY_BROWSE_FIXES_2026-10-12.zh-CN.md) | 按需播放准备和延迟分页版本校验 |
| [演员作品与详情加载优化](EMBY_DETAIL_PERFORMANCE_2026-10-11.zh-CN.md) | 详情读取与人物作品性能修正 |

## 验证与性能记录

这些文档记录的是特定提交或批次，数字不能脱离日期当作当前总状态。

| 文档 | 范围 |
|---|---|
| [2026-10-08 本地媒体库回归](TEST_REPORT_2026-10-08.zh-CN.md) | 本地来源、扫描、健康和设置 |
| [2026-10-09 空库启动与错误显示](TEST_REPORT_2026-10-09.zh-CN.md) | 数据库启动、本地播放和 Emby E1/E2 等当日批次 |
| [2026-10-10 Emby 导航、画质与缓存](TEST_REPORT_2026-10-10.zh-CN.md) | Emby 视频批次及 Windows 原生场景 |
| [2026-10-11 媒体库滚动优化](TEST_REPORT_2026-10-11.zh-CN.md) | 卡片索引、显示尺寸解码和图片校验 |
| [数据库读取与关闭优化](DATABASE_PERFORMANCE_2026-10-11.zh-CN.md) | 后台读取、事务关闭和性能边界 |
| [缓存关闭取消与计时（2026-10-26）](CACHE_SHUTDOWN_2026-10-26.zh-CN.md) | 缓存 dispose 取消边界、46 项回归及 Windows Release/smoke；不构成所有媒体库负载下的耗时保证 |
| [前端性能补充检查](FRONTEND_PERFORMANCE_AUDIT_2026-10-11.zh-CN.md) | 页面和图片管线补充审计 |
| [Emby 媒体库排序性能检查](PERFORMANCE_REVIEW_2026-10-21.zh-CN.md) | 单次排序标题解析复用、受控基准、回归证据与未实施优化候选 |
| [播放器关闭后主界面响应检查](FRONTEND_CLOSE_AUDIT_2026-10-11.zh-CN.md) | Windows 关窗、重开和主界面响应 |
| [Windows 构建与冒烟](WINDOWS_SMOKE.zh-CN.md) | 初始化时期的 Windows 构建与 7 项测试；历史记录 |

## 历史试验资料

以下内容保留用于追溯，不是当前产品架构或下一批开发入口：

- [Mlink 服务器连接试验](MLINK_CONNECTION.zh-CN.md)：历史登录/会话实现。
- [媒体浏览与详情试验](LIBRARY_BROWSING.zh-CN.md)：早期 Mlink 数据路径和可复用界面记录。
- [系列摘要接口试验](SERIES_API.zh-CN.md)：旧 MediaLib 服务端扩展，未部署且不再作为依赖。

`design/` 保存原版源码与一致性资料，`decisions/` 保存技术决策。计划文档中的目录或能力不代表代码已经实现；实现记录中的自动化通过也不替代真实服务器和三桌面端验收。
