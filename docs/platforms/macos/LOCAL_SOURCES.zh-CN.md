# 本地媒体源与索引

状态：Active。首批实现日期：2026-10-05；最后更新：2026-12-19。本文维护本地目录来源、扫描、索引、浏览、设置与文件保护边界；播放器和远程连接器的当前状态分别见对应模块文档。

## macOS 持久目录授权（2026-12-12）

本批以 `6c43713` 加 macOS 工作区改动为基线。目录多选和可达性对照 MediaLib `64f8ee2` 的 `SourcesView.swift`（`chooseLocalDirectories`）与 `FileAccessService.swift`，访问与释放配对参考 `SecurityScopedBookmarkAuditTests.swift`。ReelNest 的沙盒适配覆盖本地文件夹、移动硬盘和已挂载 NAS。

- 在来源向导中选择目录，保存时创建并验证安全作用域书签。主窗口和播放器引擎分别通过 [`reelnest/directory_access`](../../../apps/client/macos/Runner/MainFlutterWindow.swift) 获取和释放访问权。每个引擎对同一来源的同一授权代次复用访问权，供监控、读取和解码使用。
- [来源仓储](../../../apps/client/lib/features/sources/data/source_repository.dart)在 SQLite 事务外恢复授权，避免在事务中等待挂载。恢复时不弹窗、不自动挂载。校验路径、卷 UUID 和目录 inode 后，才可续用授权及刷新过期书签。缺少书签、目录被替换或无法确认卷身份时，保留原索引，阻止扫描和失效索引清理误删记录。
- 原卷重新接入后可重新探测。用户可通过「重新定位」重新选择原目录或指定新位置，保留来源 ID。重新定位或移除成功后释放并清理旧授权，移除来源保留原始媒体。书签命名、事务回滚与备份边界见[数据字典](../../DATABASE.zh-CN.md#macos-目录授权)。

在 Apple Silicon 上，隔离 Debug [原生 XCTest](../../../apps/client/macos/RunnerTests/RunnerTests.swift) 3/3 通过，覆盖两个插件实例间恢复、错误路径、损坏或缺失书签、符号链接和同路径目录替换。含[授权回归](../../../apps/client/test/macos_directory_grants_test.dart)的 6 个 Dart 测试文件共 35 项通过，另有 5 个既有测试文件修正夹具后 59 项通过、4 项条件跳过。两批单列。

### M3-2 目录恢复（2026-12-19）

恢复请求携带从来源授权代次中提取的卷 UUID 和目录 inode。原生层不弹窗、不主动挂载，核对路径后短暂进入安全作用域检查身份。缺少预期身份或身份不同会立即释放作用域，不续签、不返回令牌。仅原身份匹配时允许更新过期书签，Dart 侧在保存前再次比对。原目录返回可以重试，新目录仍须用户重新选择。临时目录与换卷探测的验证范围见[验收矩阵](../../VERIFICATION.zh-CN.md)。

### macOS 外部目录与续播实测（2026-12-13）

首版隔离副本 `p0` 通过 macOS 系统目录选择器选取 `Films`，界面和数据库均确认 1 部影片入库，生成 1 份授权书签。后续隔离 Release 副本 `p1` 使用引导文字修复前的构建（`App.framework/App` SHA-256 为 `7c005237aa75ccaf0853923aab454b35936c38bd5885015ff59363888ed1b298`），目录授权逻辑与[引导修复后的构建](../../VERIFICATION.zh-CN.md#macos-本地媒体库-release-复核2026-12-13)一致。

- 在 `p1` 的系统选择器中分别选择沙盒外的 `Films` 和 `Music` 测试目录，索引 1 部影片和 1 首静音 WAV，保存 2 份书签。重启应用后两来源均可达，无需重选。执行「扫描全部」后每个来源分别扫描到 1 个文件，两个来源的 `last_scan` 均递增。
- 从详情打开独立播放器，216 秒影片跳转至 91.8 秒后返回主窗口。重启应用后首页显示 43%，从首页播放时由 86.8 秒开始，符合[默认回退 5 秒](../../../apps/client/lib/features/playback/domain/playback_record.dart)的续播规则。关窗后保存进度 93.8 秒。
- WAV 元数据可读，初次播放进度由 0 增至 4 秒，重启应用后由 0 增至 3 秒。静音样本只验证元数据和进度，实际声音输出待验。
- 两次退出码均为 0。标准错误输出出现 `Failed to update ui::AXTree` 和 IMK 信息，部分控件的辅助功能节点消失，鼠标仍可点击。辅助功能、失效授权重新定位、移动盘和 NAS 拔插仍待验收。

### macOS 目录移动与重新定位（2026-12-14）

在 macOS Profile 中运行[目录迁移集成测试](../../../apps/client/integration_test/macos_directory_relocation_test.dart)，1 个业务用例通过。使用独立的临时 SQLite 库、沙盒临时目录和真实原生书签通道。目录改名后，原路径缺失或被空目录替换时，扫描均被拒绝，索引和旧书签保留。替换目录出现同名文件后，播放器路径解析仍被拒绝。调用来源仓储重新定位后，旧书签已移除，重新打开数据库能以原来源 ID 读取新书签，重扫仍只有 1 条记录，播放路径指向移动后的文件。

在 `apps/client` 运行以下命令可复验。驱动返回 0，日志仍有前台激活失败及未检测到 integration_test 插件的警告。此用例只验证路径解析，未解码占位文件。重开仓储在同一进程内完成，沙盒外目录通过 Release 界面重新授权仍待实测。

```sh
../../.fvm/flutter_sdk/bin/flutter drive --no-pub --profile -d macos --driver=test_driver/integration_test.dart --target=integration_test/macos_directory_relocation_test.dart
```

## 2026-11-01：来源管理 SourceRow P0（Windows 定向交付验证通过）

对照原版 `E:/workspace/829304/MediaLib/Sources/MediaLib/Views/SourcesView.swift`，本地、URL、Emby、Jellyfin、Plex 来源行已统一布局与交互。状态徽标覆盖可访问/不可访问、URL 链接健康、扫描/同步等待中、运行中、失败及取消。扫描/同步进度以3px线显示在行底部，不占布局；路径、进度和消息共用固定详情槽，状态显隐不改变行高。身份区域响应式排布，窄窗/大字号下状态换行；名称和路径单行截断并带 Tooltip，200%文字缩放回归通过。远程来源行标题保持 Emby/Jellyfin/Plex，别名留在侧栏。

行内只保留一个“来源操作”菜单按钮；设置/管理、扫描/同步/取消、编辑名称、重新定位、重新认证和移除均收纳其中。菜单支持鼠标、右键、Menu键和 Shift+F10。远程移除标签为“断开并移除”，沿用原移除确认流程，不新增断连协议或改变数据规则。hover 上浮柔影、按压压低填色且无阴影、键盘焦点1.6px描边、工作中低强度选中底色；Reduce Motion 下不位移。本地/URL/远程行共用交互骨架，各类型原有业务操作不变。

SourceRow专项4/4；来源/连接/队列/生命周期组合57/57；Emby导航、明暗主题及 Windows/macOS/Linux Flutter平台变体组合32/32；全量1291 passed / 15 skipped / 0 failed，`flutter analyze` clean，`git diff --check` 无空白错误（仅既有 CRLF 提示）。Windows Release47.1秒；2026-11-01 17:24:01 +08 hidden smoke观察5秒，窗口响应、正常关闭、ExitCode 0。Flutter平台变体不等于原生验收；真实可见 UI/实体键鼠、真实服务器、高 DPI 人工视觉及 macOS/Linux 原生仍待验收。阶段记录见[当前阶段](../../archive/NEXT_STAGE.zh-CN.md#2026-11-01-来源管理-sourcerow-p0windows-定向交付验证通过)。

## 2026-11-01：剧集与来源管理次级缩略图解码 P0

系列详情中的剧集行缩略图显示为120×68pt，按原版2×/64px桶策略设最低显示解码宽256px。URL 来源管理行显示64×40，原版 `cacheTarget` 为128×80pt，再经2×桶处理，ReelNest 最低显示解码宽同为256px。该项只调整显示解码档，网络行为不变，也不清理缓存或用户数据。解码档不能补足低分辨率源图缺失的细节。详情图库加载预览与平台验证边界见[详情图片记录](../../modules/emby/EMBY_DETAILS.zh-CN.md#2026-11-01详情图库次级图片清晰度与加载稳定性-p0)。

## 2026-11-01：首页/搜索/详情海报显示解码档 P0（Windows 交付验证通过）

场景级显示解码下限从海报墙延伸到首页、搜索和详情：158×236 首页竖版卡最低640px，236×138继续观看横卡960px，40×60搜索海报128px，320pt横向详情 Hero 640px；竖向详情沿用海报墙512px。页面组件显式指定相应档位。首页 Hero 背景继续按实际显示尺寸解码，不施加额外下限。

上述档位只控制显示解码。远程字节请求策略不变：常规海报默认700px，backdrop默认1280px；可用时使用既有远程缓存/请求数据后按场景下限解码。源图片低于目标尺寸时不会因此凭空增加细节。

验证：首批相关4文件26/26；首页/详情/来源组合64/64且 `flutter analyze --no-pub` 0 issues；加入首页竖/横卡、搜索缩略图和详情 Hero 档位断言后专项31/31；最终带文件报告全量1287 passed / 15 skipped / 0 failed。定向组存在覆盖，不累加为独立总数。Windows Release45.3秒；2026-11-01 12:31:38 +08 五秒 hidden smoke responding=true、closedNormally=true、ExitCode=0。人工可见差异、真实低分辨率源图及 macOS/Linux 原生仍待验收。

## 2026-11-01：海报清晰度 P0 修复（Windows 定向交付验证通过）

原版 `ArtworkImageCache.posterGridTargetSize` 为256×384pt，内部固定使用2×像素桶。Flutter 海报墙将 `posterGridDecodeWidth` 设为512px，对应高度768px，作为最低显示物理解码尺寸；本批没有更改远程取图请求宽度。共享 `LocalMediaCard` 海报墙路径使本地、Emby、Jellyfin、Plex 与 URL 来源统一按此下限解码。小型非网格图片仍按实际显示尺寸解码。Emby 预热与可见请求使用一致的显示 image key/解码尺寸；常规远程 `artwork` 字节仍由原有默认700px缓存/请求提供，再在可用时按512×768最低尺寸解码。

显示解码缓存键包含目标尺寸，新512档会产生独立缓存项，不需要清理既有用户缓存；远程字节缓存仍使用既有默认700档。低于目标尺寸的原图不会因此凭空变清晰。海报 hover directional highlight 的 `BoxDecoration` 使用 `BlendMode.screen`，与原版 Swift `.blendMode(.screen)` 对齐，消除普通 source-over 白色叠层导致的蒙雾感。

验证：`emby_scroll_performance_test.dart` 与 `media_card_visual_parity_test.dart` 共9/9；媒体库/Emby/首页有效定向组合164/164。一次旧命令误包含不存在的 `home_page_test.dart`，不计作通过；其余82项通过，随后真实首页73项通过。`flutter analyze --no-pub` 0 issues；首次默认并发全量1286 passed / 15 skipped / 1 failed，之后带文件报告的最终完整复跑1287 passed / 15 skipped / 0 failed。Windows Release45.9秒；2026-11-01 12:14:41 +08 五秒 hidden smoke responding=true、closedNormally=true、ExitCode=0。人工可见清晰度、真实低分辨率源图及 macOS/Linux 原生验收仍待。

## 2026-11-01：本地/URL 媒体库 LibraryView P0 完整化（Windows 交付验证通过）

本地与持久 URL 媒体库已补齐原版 `LibraryView` 的主要控制与管理操作：搜索、已看筛选、URL 已缓存筛选、类型和排序菜单、来源扫描、选择模式及窄窗口下可横向滚动的筛选栏。搜索按输入法组合状态处理；搜索、筛选和排序使用来源全部顶层投影，不依赖当前已加载的海报页，超过180项时在 isolate 计算。已有音乐来源浏览入口继续保留，音乐条目不加入首页公开视频投影。

刷新或结果请求失败时保留已有海报和滚动位置；加载、空态、错误面板使用固定尺寸。进入详情后返回会恢复列表滚动锚点。批量栏支持选择/取消当前可见项、标记已看/未看、加入想看、设置1–5星或清除评级、清除播放记录及移除来源索引；单条右键菜单支持加入/移出想看。批量偏好复用现有存储，不新增数据库 schema。本地来源的移除只删除索引、不删除磁盘文件；URL 条目移除先确认，再删除条目及对应本地缓存。

本地菜单提供外部打开、片头/片尾分析、已看/播放记录、想看、喜欢和评级；URL 菜单提供已看/播放记录、想看、评级、缓存和复制 URL。Local、URL、Emby 与片头/片尾菜单可通过 Menu 键或 Shift+F10 打开。

本轮实现验证：全项目 `flutter analyze` 0 issues；受影响模块85项通过；最终全量 `flutter test` 为1287 passed / 15 skipped / 0 failed；Windows Release78.6秒，2026-11-01 11:27:37 +08 12 秒 smoke 窗口响应、正常关闭且 ExitCode 0。此状态表示自动化与 Windows 交付验证通过；macOS/Linux 原生、真实来源数据和可见 UI 与原版逐项对照仍待验收。阶段时间线见[当前阶段记录](../../archive/NEXT_STAGE.zh-CN.md#2026-11-01本地url-媒体库-libraryview-p0-完整化windows-交付验证通过)。

## 2026-10-28：来源主页 P0（Windows 定向交付验证通过）

本轮严格按原版 Swift `SourcesView.SourceRowView` 对照修订 `sources_page.dart` 与 `source_page_sections.dart`，属于原版迁移，不是产品重新设计。来源列表改为紧凑单行：52×52 avatar、水平18/垂直16 padding，常态/hover行高严格84px；状态与来源类型badge同层；34×34轻量操作内嵌行内，移除旧底部文字工具栏。hover上浮-4px、180ms、22 blur。边框移至 `foregroundDecoration` 模拟 Swift `strokeBorder`，避免占布局多2px。Emby/Jellyfin/Plex行用原版通用server glyph，品牌mark保留于连接流程；别名、重新定位、重新认证入口由「更多」菜单保留。Flutter未使用Material `Card` widget，但行仍以 `_SourceCardSurface` 表现原版静态surface；真实可见UI逐像素验收仍待。

原版参考：`E:\workspace\829304\MediaLib\Sources\MediaLib\Views\SourcesView.swift` 的 `SourceRowView`（约1379行起）。原版行含52×52来源图标、标题与状态徽标/路径（URL来源显示地址数）、同行右侧操作；采用14pt操作间距、水平18/垂直16 padding，hover时才上浮并显示柔影。URL来源显示管理入口；其他来源显示设置/扫描，网络来源按状态提供重新挂载，删除有确认对话框。

首轮六文件回归曾报58/3；已修复行容器边框占布局2px导致86px高的问题，将border移至 `foregroundDecoration` 模拟Swift `strokeBorder`。静止/hover严格84px断言通过，未放宽断言。Jellyfin/Plex用例改为等待参与策略sheet关闭且来源头像出现，再验证源行；provider名称保持原sourceTitle。更多菜单、重新认证通过；另补本地「更多→重新定位」可用且点击不被整行导航抢占的回归。

最终8文件交付组82/82（18秒，`apps/client/build/source-row-delivery-tests.log`）通过，覆盖来源6文件及URL UI/app；别名保存与导航名保持、Jellyfin/Plex重新认证、本地更多菜单重新定位、来源扫描、URL管理与空态均通过。严格常态/hover 84px、头像52×52断言通过。首轮58/3与三文件中间5/5是中间结果，不累计。33个工作区Dart文件format检查0变化，`diff-check`通过；analyze no issues（`apps/client/build/source-row-analyze.log`）。Windows Release 52.7秒（`apps/client/build/source-row-release.log`）；五秒hidden smoke于`2026-10-28T21:32:15.4742902+08:00`通过，窗口响应、正常关闭、ExitCode 0（`apps/client/build/source-row-smoke.json`）。

状态：**Windows 本批定向交付验证通过。** macOS/Linux原生、系统目录选择器、真实远程服务及真实可见UI逐像素验收仍待；不宣称全局UI一致。本轮不改写2026-10-27来源向导历史，也不影响URL视频来源专项记录。

最新要求见[项目边界](../../PROJECT_SCOPE.zh-CN.md)：第一阶段三桌面端，功能与 UI 完全对照原版。本文仅记录当前代码，不是产品规范；简化页面、扫描默认值变化、缺失能力和 Mlink 入口移除均需审核纠正，不能视为用户同意的功能修改。

2026-10-12 范围调整：照片/相册来源入口已移出当前产品、计划与验收范围，不再作为后续来源模块。下文涉及相册的早期实现描述仅用于说明保留的文件类型识别、既有数据隔离和历史行为，不授权恢复入口或继续开发照片功能；影视海报、背景图等图片管线不受影响。详见[照片范围记录](../../modules/system/PHOTO_SCOPE_DECISION.zh-CN.md)。

## 2026-10-21：媒体源管理与添加流程 P1-C 视觉收口

来源主页卡片常态平铺，移除默认 Card 常驻阴影；悬浮和键盘焦点显示单层柔影并平滑上移，减少动画模式下不位移。卡片重排为 52px 图标、名称、可达性/来源类型徽标、路径、条目数及上次扫描/同步时间；保留别名、浏览、设置、扫描/取消、重新定位、Emby 重新认证与移除全部既有入口，工具操作区改为横向可滚动紧凑排列。

扫描进度及消息、页面忙碌、目录选择不可用、加载、错误和空状态统一为项目静态卡片材质；添加/扫描页头按钮统一。重新定位和移除使用新增 `SourceConfirmationDialog`，其中移除保留破坏性强调。来源别名弹窗统一 sheet 材质，保存失败仍留在弹窗。本地添加、来源设置和 Emby 弹窗采用 12px 安全边距与边框；Emby 登录/选库的忙碌、错误、空结果提示统一，痕迹同步下拉改为表单样式。

本批只调整界面呈现；扫描、登录、选库、保存、删除、重新认证业务逻辑与默认值不变，不新增连接器，也不代表完整三步向导完成。来源/Emby/导航/扫描协调相关 6 个测试文件共 **58 项通过**；`sources_grouping_test.dart` 单文件复验覆盖鼠标悬浮、默认 Card 移除及 680×382 下来源选择至本地配置弹窗。`flutter analyze --no-pub` 全项目无问题；Windows Release **41.8 秒成功**，产物 `apps/client/build/windows/x64/runner/Release/reelnest.exe`。本轮未执行启动 smoke。

仍待真实目录选择器、真实 Emby 登录/选库、可见窗口鼠标/键盘、长路径/大量来源、Windows 高 DPI，以及 macOS/Linux 原生实机视觉验收。

## 2026-10-27：来源向导与来源设置 P0（Windows 验证通过）

添加来源现按原版三步结构运行：来源选择 → 连接/目录与媒体分类 → 设置/参与策略。配置页“上一步”返回来源类型选择，设置页“上一步”返回配置页。当前可选择已实现的本地目录、Emby、Jellyfin、Plex；没有把网络视频 URL、网络位置或 ReelNest Server 标为已完成连接器，也没有将原版可选连接器永久移出迁移范围。

第三步可确认并保存 `autoScan`、`includeInMetadataFetch`、`includeInHealthCheck`、`preferMetadataWriteToSource`。`SourceOptions` 通过 `SourceRepository.addFolders` 持久化，不改 schema；照片/家庭视频按既有策略规范化元数据选项，重复来源保留原设置，部分失败和重试行为保持不变。新增本地来源说明文案、`chevronRight` 图标及步骤视觉。

本轮定向/核心测试 90/90 通过（包含来源策略后端测试），`flutter analyze` 0 issues；Windows Release 41.9 秒成功；`windows-smoke` 于 `2026-10-27T21:21:32.9178198+08:00` 五秒通过，HiddenWindowResponding=true、ClosedNormally=true、ExitCode=0。

此交付记录的是 2026-10-27 批次状态：当时来源主页卡片 `SourceRow` 仍是过渡实现，未完成原版逐像素/逐交互验收。后续接入见 2026-10-28 来源主页 P0 记录；真实目录选择器、macOS/Linux 原生验收及未接入后端的其他原版连接器仍按各自边界跟踪。

## 已实现的流程

首页“管理媒体源” → 添加媒体源三步向导（来源选择 → 连接/目录与分类 → 设置/参与策略）→ 添加并扫描 → 浏览顶层媒体 → 电影详情或系列季集列表。来源行可打开设置、修改分类与参与策略并保存；来源主页 `SourceRow` P0 已完成本批 Windows 定向交付验证，真实可见 UI/实体键鼠和 macOS/Linux 原生验收仍待。系列/NFO/浏览和设置已接入；自动化、原生和三端验收状态以[平台验收矩阵](../../VERIFICATION.zh-CN.md)为准。

文件来源使用同一个文件适配器，不需要 MediaLib 服务端、Mlink 登录或账号。一次多选目录，按目录名自动命名，跳过已有目录，新增目录按选择顺序扫描。每个来源使用随机生成的稳定 ID，文件主键为来源 ID 加目录内相对路径；系列用来源内系列目录（根目录散集则用剧名）编码生成独立键。重新定位根目录时保留来源 ID；相对路径不变的文件和系列保留身份。

默认产品路由已移除 Mlink 入口，首页不再初始化服务器会话。历史 Mlink 实现已归档，正式路由通过[入口隔离测试](../../../apps/client/test/app_test.dart)。

## 模块

| 路径（相对 apps/client/lib） | 职责 |
|---|---|
| `domain/media_source.dart` | 六种来源类型、来源内媒体身份、索引条目、取消信号 |
| `domain/source_options.dart` | 原版来源策略默认值、同步模式和选库规范化；执行服务尚未全部迁移 |
| `domain/source_settings_draft.dart` | 本地设置草稿与原版保存归一化；保留面板外配置 |
| `domain/source_scan.dart` | 文件清单/处理事件、进度与错误汇总 |
| `sources/source_adapter.dart` | 来源采集边界，目前由文件适配器实现 |
| `sources/filesystem/file_source_adapter.dart` | 异步目录遍历、扩展名分类、文件大小/修改时间读取 |
| `sources/filesystem/filename_parser.dart` | 对照原版清理标题、解析年份与季集、识别系列目录 |
| `sources/filesystem/local_metadata_service.dart` | 原顺序读取本地 NFO、海报和背景图，异步文件 I/O，大文本解析移至 isolate |
| `platform/directory_access.dart` | 系统目录选择入口与平台支持状态 |
| `platform/macos_directory_grants.dart` | macOS 目录书签管理、恢复、身份复核与释放 |
| `storage/library_database.dart` | Drift/SQLite 当前初始表结构与后台数据库 isolate |
| `features/sources/data/source_repository.dart` | 来源保存/定位/移除、扫描发布、分页查询与来源隔离 |
| `features/sources/application/source_providers.dart` | 依赖装配、数据刷新、扫描队列与保存后的扫描重启协调 |
| `features/sources/presentation/source_settings_sheet.dart` | 原本地来源设置：分类与参与策略草稿；向导第三步可编辑并持久化来源策略，执行服务状态按模块验收 |
| `features/sources/presentation/` | 来源管理、添加目录、索引浏览与文件信息 |

数据库位于平台应用支持目录的 `library/reelnest.sqlite`。源文件只读；此数据库不打开或修改旧 MediaLib 的数据库。当前数据库同时保存来源、媒体索引、播放状态、偏好和缓存清单等数据，完整表结构见[数据字典](../../DATABASE.zh-CN.md)；本地来源模块不得绕过来源身份读写其他来源的数据。

参考旧 `MediaSource.swift`、`SourceRepository.swift`、`MediaScanner.swift`、`SourcesView.swift`，未宣称完整迁移旧扫描器。文件名解析已接入：自动来源区分电影、剧集与音乐，电影标题/年份、剧集季号/集号及系列目录写入索引；指定电影分类不会识别为剧集，其余分类按原 `resolvedMovieType` 处理未识别为剧集的视频。为保护既有数据，底层仍能识别旧相册来源中的照片/其他视频并保留原文件名，但当前不提供新建或切换为照片来源的入口。音乐使用原曲目前缀清理规则，音频标签尚未读取。来源分类选择已接入：默认自动来源接受视频/音频；视频阈值 50 MiB，音乐新源默认 512 KiB，扫描音频取来源阈值与 512 KiB 的较小值。保险库分类待解锁/隐藏规则完成后开放。

系列父条目及单集关联已接入，父条目按原 `resolvedSeriesType` 分类；来源内顶层浏览只展示电影/系列等顶层条目，进入系列后按季查询。多季默认折叠、单季平铺，季号 0 为特别篇，空季号排最后。本地海报直接读取文件，扫描成功时间参与图片缓存键；旧服务端认证和图片接口不参与该链路。

NFO 按原 `LocalMetadataService` 的候选次序处理：单文件依次选择同名 NFO、`movie.nfo`、`tvshow.nfo`；系列目录先 `tvshow.nfo` 再 `movie.nfo`。只读第一个存在的候选，不跨文件合并字段；读取失败或无有效字段时由扫描器回退。读取标题、原名、正数年份及简介（plot 优先于 overview），保留原正则标签语义，不扩展为通用 XML 导入。海报按 poster/cover/folder，背景图按 fanart/backdrop/background，扩展名按 jpg/jpeg/png/webp/heic 的原顺序查找。两项来源策略分别控制文本读取与图片发现。

同一条目的重扫按原仓储保留本轮未读到的年份、简介、原名和图片等已存字段；影片/剧集/旧相册视频等身份类别切换时重置这些描述字段，避免旧值串入新类别。季集关系与季集编号按本轮扫描更新。手工订正历史、音频标签、截图回退及在线刮削仍待迁移；照片完整元数据不在当前范围。背景图路径已保存，完整影视艺术照/背景展示链路另行迁移；这些影视图片及 HEIC 等格式的三平台解码验收不属于照片模块。

上述字段只加入当前初始数据库结构，不提供开发中间数据库的升级逻辑，也不自动清理用户本机数据。

## 来源设置（2026-10-08，待运行验收）

本地设置按原 `SourceSettingsSheet` 只显示分类和参与策略，未增加名称、递归、大小阈值或 NFO 控件。保存使用独立草稿，取消不写入；照片分类不再提供选择入口，既有旧相册来源仍保持数据隔离且不参与元数据拉取；其他视频不参与元数据拉取，关闭元数据参与时也关闭写回。音乐保存沿用原严格大于 5 MiB 时调整为 512 KiB 的规则。2026-10-08 时健康检查参与开关已接入视频健康评分，其他策略值当时只回显；2026-10-27 P0 后，添加来源三步向导的第三步可编辑并保存四项来源策略（见上方阶段记录）。持久化不代表每个策略对应的执行服务均已验收；保险库仍需先完成保护规则。

存储由 `SourceRepository.updateSettings` 负责；`SourceScans.saveSettings` 协调“先保存，成功后再取消/重启”，只在这个流程中允许扫描期间更新配置。保存成功后全局仍有活动扫描，才结束旧任务并优先重扫编辑来源；原批次剩余请求取消，后追加的请求保留，重复请求共享完成信号。空闲保存不自动扫描；保存失败不取消原任务。通过仓储变更流刷新来源与详情，既有媒体分类在下一次扫描才重新识别。健康缓存和原通知服务仍未迁移，页面暂复用现有提示方式。

本批只通过格式化与静态分析，尚未执行运行验收。没有新增数据库升级或自动删除开发数据。

## 本地健康检测（2026-10-08，后续批次）

`features/health` 已接入本地来源离线、文件缺失与影视元数据缺口，以及仪表盘对应列表。“参与健康检查”现可编辑；元数据拉取/写回依旧未接执行服务。设置变更、来源移除/重定位和扫描结束会取消旧检测、清空旧结果并重算。探测异步执行，不在数据库事务或 Widget 构建里访问文件系统；每轮复用相同路径的探测结果，界面消费已派生的快照。

来源离线和可清理候选分离；忽略告警不会让离线条目变成可清理条目。检测不改写媒体索引，不删除文件。元数据完整性沿原规则检查影视顶层条目的封面/年份/简介，音乐标签缺口待标签模型迁移；相册与其他视频不计入影视缺口，照片文件本身仍可被缺失检测报告。

忽略/恢复状态保存在当前初始表 `ignored_health_issues`，以类别、来源 ID 和本地身份隔离；重开应用可读取。没有新增升级或自动清理开发数据库。失效索引清理已接入，验证见同日测试记录末尾；在线补充、音乐/重复项/链接等检测功能仍未完成。仪表盘及任务中心的 UI 已在 2026-10-21 P1-F 收口，组件/截图验证与真实 Emby、实体键鼠、高 DPI 和 macOS/Linux 原生目视验收范围见[阶段记录](../../archive/NEXT_STAGE.zh-CN.md#2026-10-21-前端-p1-f仪表盘与任务中心视觉收口)。

## 扫描与文件保护

- 新增目录按原版默认递归扫描并忽略点号开头的文件/目录；Windows 同时检查系统 Hidden 属性，在进入隐藏目录前跳过。原生属性按最多 128 项分批在后台 isolate 读取；读取失败中止本轮扫描并保留旧索引，不作为成功空扫描。关闭 `ignoreHidden` 时不做隐藏检查。相应配置已存储，本地来源设置弹窗没有这两个编辑控件；macOS 非点号的原生隐藏标记仍待平台适配验证。
- 按原支持列表与来源分类处理视频、音频、图片；普通来源的图片是附属资源，不当媒体索引。扩展名入库不代表该文件可播放。
- 内部符号链接不跟随，防止循环和意外跨目录；用户所选根目录先解析为规范路径。相同根路径重复添加会拒绝，Windows 根路径查重忽略大小写；不去重相互嵌套的不同来源。
- 先枚举支持的文件清单，再逐文件提交正式索引。连接内临时表只记录本轮已导入身份，用于完整成功后的旧条目清理；不再整批暂存后发布。
- 一个剧集文件的系列和单集在同一事务中写入，扫描进度仍按文件计数；本轮保留集合同时记录父子身份。完整成功后的清理同时处理消失的单集和无剩余单集的系列；来源移除一并删除父子索引，不删除磁盘媒体。
- 单个文件读取或写入索引失败时继续其余文件并汇总错误。取消、部分失败和根目录不可访问时，保留原有索引及本轮已成功导入文件，成功扫描时间不变。取消是协作式的，已交给操作系统的文件 I/O 仍可能等待系统返回。
- 对照原版后改为：完整成功扫描删除未发现的旧索引，不删除媒体文件。离线、失败、取消时不清理旧索引。新增和重新定位时记录来源挂载信息，扫描开始及发布成功前重新比对；即使卸载后目录仍可读，也不以空扫描清理旧索引。未知信息或挂载变化会保留索引，需要恢复原挂载或重新定位确认；真实 NAS/移动盘拔插尚未验收。
- 重新定位需要确认新目录；移除来源需要明确确认，只删除该来源的应用索引，不触碰源文件。
- 应用入口使用单个本地扫描队列；重复来源请求去重，排队来源在开始前重查目录可达性，离线/失败后继续后续来源，支持取消活动或排队请求。仓储层同一来源也不允许重叠扫描。跨进程扫描锁与实时数据库刷新尚未实现。

## 自动监控与增量更新（2026-10-27，Windows 自动化/Release 验证通过）

全局“自动扫描间隔”默认关闭，选项为关闭、每 15 分钟、每小时、每 6 小时、每天；关闭时不启动文件监控或周期任务。开启后同时启用文件事件监控与周期完整扫描。来源设置中的 `autoScan` 可逐来源关闭；本地目录、移动硬盘和已挂载 NAS 路径均可参与，Emby/Jellyfin/Plex 等远程服务器来源不自动同步。扫描执行前再次检查该来源的 `autoScan` 状态。

文件事件按 1.2 秒合并。Windows/macOS 递归监控来源根目录；Linux 建立逐目录 inotify 监控树并在目录结构变化后重建。事件归属按最长根路径匹配。普通文件变化走 `scanChanges`；根路径变化、目录结构变化或原生事件溢出/中断走受保护的完整扫描。活跃扫描期间到达的变更进入后续队列；待执行变更按来源合并路径，完整扫描请求覆盖该来源的局部变更。周期扫描用于兜底并定期恢复监控。

增量扫描复用完整扫描的文件解析、NFO/海报读取及隐藏文件过滤。仓储只移除已确认缺失的媒体和空父系列；失败、取消或磁盘身份变化不删除旧索引，也不推进 `lastScan`。关闭全局自动扫描、移除来源、关闭来源 `autoScan` 时释放相应监听；应用退出先停止监控再关闭数据库。Native watcher 错误带 error/stack 交给 scanner 错误回调并脱敏写入 diagnostics，同时触发保护性完整扫描；单个来源的监听失败不阻塞其他来源。

最终验证：8 个文件 78/78 通过（16 秒，`apps/client/build/automatic-scan-tests.log`）：`automatic_source_scanner_test` 8 项，其余七文件沿用此前数量；包含真实文件通知到 `SourceScans` 再到数据库新增/重命名/删除链路及 watcher 错误回退。`flutter analyze` clean（4.6 秒，`automatic-scan-analyze.log`）；Windows Release 成功（43.4 秒，`automatic-scan-release.log`）；五秒 hidden smoke 于 `2026-10-27T20:54:10.8061317+08:00` 通过，窗口响应、正常关闭、ExitCode 0（`automatic-scan-smoke.json`）。这些最终日志已覆盖前一轮结果；来源 schema 未变。

平台边界：未运行全量测试、native Flutter drive、可见截图验收或真实 NAS/移动盘拔插。Windows 原生递归监控用例通过；另有一个在 Windows 强制 `perDirectory` 策略的测试，只验证该策略逻辑，不能作为 Linux 原生验收。该批次 macOS/Linux 仍待实机验证，macOS 持久目录授权当时尚未接入。NAS 文件事件可靠性受挂载方式和操作系统影响，依靠周期扫描兜底。

## 平台状态

Windows、macOS、Linux 均已接入目录选择。移动硬盘与已挂载 NAS 按目录接入，挂载协议、网络发现或独立 SMB/NFS 客户端另行验收。

macOS 通过[目录书签](#macos-持久目录授权2026-12-12)恢复沙盒访问。Windows/Linux 保存路径，重启后依靠当前用户的系统权限访问；失去权限时需恢复访问或重新定位。iOS/Android 工程保留但不推进移动端目录授权，不作为第一阶段缺口。参考 [file_selector 的平台能力](https://pub.dev/packages/file_selector)。

Drift 的原生连接使用后台 isolate 执行 SQL，依据 [Native Drift 文档](https://drift.simonbinder.eu/platforms/vm/)。开发阶段只维护当前初始表结构，包含分类、阈值、来源策略及必填的创建/更新时间。`schemaVersion = 1` 是 Drift 所需的初始标识，没有历史升级分支或开发版本兼容承诺；实际发布后有需要再设计升级。已有开发数据库不会被程序自动删除或重建。大库扫描和网络盘性能尚未专项测量。

## 验证与下一步

后续对照批次新增来源分组/前台刷新、扫描队列、逐文件失败/取消语义和来源策略持久化测试；页头和分组图标按原矢量源码翻译。历史 schema 兼容测试已移除，当前验证结果见阶段文档。macOS 原生目录弹窗见[外部目录实测](#macos-外部目录与续播实测2026-12-13)，完整视觉和真实 NAS 拔插仍待验收。以下保留最初 14 项测试记录作为历史背景，旧整批发布行为已由上文逐文件提交替代。

2026-10-05：静态分析通过，14 项测试通过；Windows Release 构建成功（约 39 秒），实际启动与进入媒体源页面正常，SQLite 初始化和空列表显示正常。其中新增 6 项真实文件系统/SQLite 测试和 1 项来源 UI 测试：

- 来源隔离、支持格式与点号目录过滤、稳定分页、重复路径拒绝。
- 后台 SQLite 关闭后重新打开、根目录重新定位、来源与媒体身份保持。
- 写入一批暂存后取消，正式索引和成功时间不变，之后可重新扫描。
- 部分枚举失败、根目录断开、文件缺失与恢复。
- 移除来源只清理对应索引，原始文件及其他来源不受影响。
- 非递归和隐藏选项。
- 新界面添加/扫描/浏览/文件信息及窄屏大字号；若本地操作请求远程来源凭据，测试立即失败。

测试使用合成文件和临时数据库，UI 测试注入选择器与文件适配器；不代表真实 NAS、移动盘或原生目录弹窗已完成端到端验证。其余 7 项是原有界面与隔离的 Mlink 试验回归。

后续以[下一阶段安排](../../archive/NEXT_STAGE.zh-CN.md)为准：先纠正原版行为、三步来源向导、桌面框架及平台访问，再推进播放器和连接器。更多明确缺口见[一致性核对清单](../../design/ORIGINAL_PARITY_AUDIT.zh-CN.md)。

## 失效索引清理与挂载保护（2026-10-08）

下文保留 2026-10-08 批次的挂载表探测记录。macOS 目录来源现采用[卷 UUID 与目录 inode 校验](#macos-持久目录授权2026-12-12)。

仪表盘沿原版 `LibraryHealthCenterView` / `AppState.removeMissingItemsFromIndex` 接通单项“移出索引”和批量“清理失效索引”。确认弹窗明确只删除 ReelNest 内部索引，不修改媒体文件。忽略告警、来源离线或参与检查策略不会授权额外删除。

确认之后重新读取来源及索引，核对来源位置、设置和条目内容；健康候选重新计算，且通过逐层目录列举确认文件确实不存在。权限或 I/O 异常、恢复的文件、嵌套排除来源及状态不明的来源保留。提交前复查参与的挂载与数据库内容；应用内清理期间拦截扫描、来源修改/删除/重新定位。一次清理使用同一事务，失败整批回滚；删除最后一个失效单集时同时移除其无剩余子项的系列父项，保留其他来源和其余单集。

平台探测集中在 `platform/directory_safety.dart`：Windows 在后台查询卷 GUID/序列号/文件系统类型，网络盘查询 UNC 来源；Linux 读取 `/proc/self/mountinfo`，按最长路径边界选择挂载，再通过 util-linux 的 `lsblk` 读取本地文件系统 UUID；macOS 读取系统挂载表。网络挂载来源在保存前去除用户信息。平台查询失败视为未知；初次记录未知时禁止发布扫描，可重新定位确认。`access_identity` 只加入当前初始表，没有开发中间数据库迁移、重建或自动删除数据。

边界：Linux 本地卷身份包含文件系统 UUID，设备名与设备编号只用于查找卷，不作为持久身份；缺失 UUID、探测失败或查询过程中挂载/UUID 变化均视为未知，保留索引。网络挂载仍按文件系统、服务器与共享路径识别，不执行块设备查询。macOS 在该批次使用挂载点、文件系统类型和挂载来源，尚未接入卷 UUID，其替换磁盘边界仍待原生适配验收。应用内操作门禁不覆盖其他进程，SQLite 提交也不能与外部文件系统变更构成原子事务。原生网络 I/O 取消仍受系统返回时间约束。当时 macOS 持久目录授权尚未完成，不因挂载表解析实现而开放其目录按钮。

本批新增 17 项回归（数据/平台 16 项、界面交互 1 项），覆盖真实 Windows 普通目录卷查询和其余平台挂载表解析；真实拔插、NAS 故障、macOS/Linux 原生执行及正式应用构建另行验收。

## 本地视频播放（2026-10-09）

详情播放、系列首集及单集双击已接入独立播放器，支持基本控制、按原默认规则续播与已看状态。来源重扫保留同类媒体播放记录，删除来源/索引级联清理其记录。底层引擎不处理服务器登录，直接访问现有目录；离线及缺失文件保留进度。完整功能、数据边界与平台验证见 [本地视频播放](LOCAL_PLAYBACK.zh-CN.md)。

## Linux 卷身份修复（2026-10-09）

已复现旧计算方法缺少卷 UUID 的问题。现改为挂载表定位 + `lsblk --json --list --paths --output NAME,MAJ:MIN,UUID` 的当前卷查询，UUID 查询前后比对挂载及身份，未缓存为长期结果；扫描和清理沿用已有的提交前复查。查询双管道并发读取，单管道上限 1 MiB、进程等待上限 5 秒。UUID 为空、不可读、候选冲突或挂载发生变化时返回未知，不退回设备名称身份，也不退回父挂载。

Linux 需要 util-linux 的 lsblk，常规 Ubuntu 桌面环境通常提供；缺失时安全保留索引。已有开发来源的旧 Linux 身份不会自动转换，确认正确目录后可通过现有“重新定位”重新登记，不自动清库或重建来源。Windows 和 macOS 身份算法未修改。本轮在 Windows 验证注入的 Linux 挂载/UUID 数据及真实临时目录/SQLite；Linux 原生命令和实盘替换仍待对应环境验证。

依据：[Linux 挂载表定义](https://www.kernel.org/doc/html/latest/filesystems/proc.html)、[lsblk 手册](https://man7.org/linux/man-pages/man8/lsblk.8.html)。
