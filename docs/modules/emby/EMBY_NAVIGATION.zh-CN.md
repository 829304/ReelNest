# Emby 视频媒体库导航与浏览

> 2026-10-10 更新：[首次加载与人物作品修正](EMBY_LOADING.zh-CN.md)已接入前台视频分页及按需集列表、服务器人物全部分页、后台批量索引；整库快照的失败/取消保护保留。下文涉及全库等待和仅从详情缓存查询人物的描述属于此前批次。

## 2026-10-20：媒体库浏览页 P1-A 前端收口

筛选控制栏按原 MediaLib 的 `AppAdaptiveControlBar`、`AppControlSegmentedShell`、`GlassCapsuleControl`、`GlassMenuButton` 参数重构。观看筛选为 44px 分段壳与 28px 胶囊；类型和排序使用 38px 下拉。筛选项与下拉控件补齐悬浮、选中、按压、键盘焦点反馈及减少动画适配。

窄窗口下观看筛选可横向滚动，尾部控件换行；680×382 布局已有自动化断言。初始读取和筛选计算期间显示四行原版风格骨架占位，搜索期间采用搜索语义。上述改动只涉及 presentation；媒体分类、筛选/排序规则、服务器行为和持久化口径均未改变。

`emby_navigation_test.dart` 新增控制栏结构与小窗口回归；`flutter analyze` 全量无问题，导航与浏览两个测试文件共 **45 项通过**，包含 Windows/macOS/Linux Flutter 平台变体及明暗主题。最终源码的 `flutter build windows --release --no-pub` **39.8 秒成功**，产物为 `apps/client/build/windows/x64/runner/Release/reelnest.exe`；本轮未执行启动 smoke。仍待真实 Emby 媒体库上的可见窗口人工视觉对照、实体鼠标/键盘验收及三桌面原生运行；平台变体测试不等同于 macOS/Linux 原生验收。阶段汇总见[前端 P1-A 记录](../../archive/NEXT_STAGE.zh-CN.md#2026-10-20-前端-p1-a-emby-媒体库浏览页收口)。


实现日期：2026-10-10。此批接入来源树、分库浏览、搜索、观看筛选、类型筛选、排序和本机想看状态；不代表完整 Emby 或原版 UI 已验收。音乐按用户决定留给独立模块，已有 Audio 同步保留。

## 原版依据

- `Sources/MediaLib/Views/ContentView.swift`：`EmbyLibrarySection`、`embySourceGroup`、`SidebarMetrics`。按来源分组，显示非空的全部视频/想看/收藏，以及服务端命名库；来源可折叠和右键重命名。音乐和音乐最近播放留给后续模块。
- `Sources/MediaLib/Views/LibraryView.swift`：`LibrarySnapshotBuilder`、`availableSortModes`、`selectSortMode`、浏览状态恢复。搜索延迟 180 ms，按当前目的地筛选、排序；分库使用来源 ID 和库 ID 双重定位。
- `Sources/MediaLib/App/AppState.swift`：`items(for:)`、`searchFields(for:)`、`toggleWatchlist`。想看是本机状态，不调用 Emby 写回接口；收藏/观看沿用已实现的远程痕迹模式。
- `Sources/MediaLib/App/PinyinSearchMatcher.swift`：原子串、拼音和首字母匹配语义。具体搜索平台差异见下文。

## 本批行为

侧栏加入已保存的 Emby 来源。全部视频、想看和收藏只在有对应顶层内容时显示；非音乐的命名库即使为空也保留入口。来源折叠状态写入 SQLite，右键重命名复用原来源设置保存，不触发额外扫描。不同账号/服务器的同名库和同 ID 条目始终隔离。

同步成功时，服务端 Views 目录与媒体快照在同一事务提交。分页、数据库写入或取消失败均保留上次目录和媒体索引。仅浏览、搜索、筛选及修改想看不请求服务器；封面加载仍使用已有鉴权图片入口。图片磁盘缓存、内存缓存及预热随后已接入，见 [画质与缓存](EMBY_QUALITY_CACHE.zh-CN.md) 和 [右键/多选与图片内存缓存](EMBY_LIBRARY_ACTIONS.zh-CN.md)。

浏览只展示顶层视频，按当前库/全部视频/想看/收藏限定范围，再取搜索与类型、观看筛选的交集。搜索覆盖标题、原名、简介、年份、ID、类型、编解码器、清晰度、已缓存详情人物/公司/国家以及子集标题和季集编号。系列可由已同步单集的搜索字段命中，不把单集混入顶层海报墙。超过 180 项的过滤和排序在独立 isolate 执行，海报网格按需构建，不受旧的单页数量限制。

观看筛选沿用全部、正在观看、未观看、已观看、想看和喜欢；使用全局已看阈值，默认 90%，阈值保存会使结果刷新。排序包括最近更新、最近添加、标题、年份、时长、观看进度、评分、评级；时长/评分/评级仅在当前范围有数据时显示。标题默认自然升序，其余默认较新/较大优先；重复选择同项反向，主值相同时标题仍升序。最近添加保留首次入库时间，重同步不覆盖本机想看与初始评级。

排序、方向和观看筛选按来源及目的地分别持久化。搜索和类型不跨应用重启恢复；打开详情后返回保留当前页面的搜索、筛选和位置。详情操作条加入想看/移出想看，读状态尚未完成时禁止错误地以默认值切换。设置写入失败显示错误，不调用无关服务端。

排序实现以 `libraryTitleCompare` 保持自然数字标题规则；`filterVideoLibrary` 在单次查询/排序内惰性复用标题分段与 `BigInt` 解析，标题仅解析一次，查询结束即回收，不形成跨页缓存。此优化不改变筛选、排序、反序或 ID 决胜行为；实现与受控基准、验证边界见[2026-10-21 性能检查](../../archive/PERFORMANCE_REVIEW_2026-10-21.zh-CN.md)。

2026-10-21 增量读取补充：想看/评分成功事务发布来源偏好版本并保留全局通知；Emby 展示快照复用内容基础快照，仅覆盖当前来源偏好，不重读整库详情/元数据，也不刷新其他来源。播放器通知和显式错误重试仍会失效基础快照。偏好覆盖需要读取当前来源偏好表并遍历快照重建筛选索引，不能描述为完全 O(1) 或无数据库读取。演员作品缓存未命中时批量读取作品与父剧集；详情见[增量读取记录](../../archive/LIBRARY_INCREMENTAL_READS_2026-10-21.zh-CN.md)。

## 代码边界

| 文件/目录（相对 `apps/client/lib`） | 职责 |
|---|---|
| `features/sources/domain/emby_library.dart` | 目的地、筛选/排序模型、纯搜索与结果排序 |
| `features/sources/data/emby_library_repository.dart` | 本机目录快照、观看状态联合读取、想看及浏览偏好 |
| `features/sources/application/emby_library_providers.dart` | 索引变更刷新、目的地结果和大库 isolate |
| `features/sources/presentation/emby_sidebar.dart` | 来源分组、命名库导航、折叠/重命名 |
| `features/sources/presentation/emby_video_library_page.dart` | 搜索、筛选、排序、扫描入口及海报墙 |
| `features/sources/data/emby_sync_repository.dart` | 组合 Views 和媒体的原子提交 |

当前独立表 `remote_library_views` 使用来源/库 ID 复合主键；`media_library_preferences` 使用来源/媒体 ID 复合外键，随媒体删除。只维护当前初始结构，未添加历史升级、自动清库或旧数据库导入。

## 仍待迁移与验收

本批不是完整 `LibraryView`：手动集合、公共海报设置/其他布局与原版其他功能仍保留在迁移清单中。批量选择/右键操作和离线缓存筛选已在后续批次接入，见 [右键与多选](EMBY_LIBRARY_ACTIONS.zh-CN.md)。库名/题材/库类型推断已按原 `RemoteLibraryClassificationPolicy` 接入 `IndexedMedia.displayType`，媒体身份和播放类型保持同步器的原始值，见 [评级与分类](EMBY_CLASSIFICATION_RATING.zh-CN.md)。公共本地/URL 视频分类页面于 2026-11-04 另行启动开发，范围和状态见[公共视频分类计划](../collections/PUBLIC_VIDEO_CATEGORIES.zh-CN.md)；这不改变 Emby 来源专用导航，也不表示 Emby 分类并入公共分类。

中文拼音使用锁定的 [lpinyin 2.0.3](https://pub.dev/packages/lpinyin)，已覆盖常见汉字全拼/首字母与英文词首字母。尚未等效原 `CFStringTransform(.toLatin)` 对全部文字体系、重音和地区排序的处理；当前数字分段自然排序也不能替代完整 `localizedStandardCompare`。这些属于未迁移的一致性项，不视为用户同意降级，后续公共搜索/排序适配需继续补齐。

侧栏使用原 252 宽、22 缩进、11 图文间距、10/9 内边距、12 圆角与 13.5 字号；网格沿用最小 150、列距 20、行距 30。系统字体/SF Symbols、菜单材质、完整主题和动画仍未通过原版逐项视觉验收，不能称一比一完成。

画质切换/Emby 转码、图片缓存/预热、离线下载与字幕缓存已在后续批次接入，下一项按既定顺序推进首页。TMDB 和完整人物推荐属于公共元数据模块；真实 Emby 连接验收继续延后，不将本机模拟服务通过当作真实兼容性通过。

本轮验证见 [2026-10-10 测试记录](../../archive/TEST_REPORT_2026-10-10.zh-CN.md)。

## 2026-10-12：修复系列在“正在观看”中缺失

用户报告首次进入“全部视频”的观看筛选只显示电影。只读检查本机索引发现 32 个单集有播放位置，而 2,664 个系列父条目的位置均为零。此前顶层筛选只检查父条目，遗漏了单集的观看痕迹；连接器也没有保留原 `EmbyService.mediaItem` 已使用的 `UserData.PlayedPercentage`（系列常无 `RunTimeTicks`）。

修复包含两个读取路径：

- 没有时长时按原规则读取服务端观看百分比；有时长时仍使用真实位置/时长。百分比只用于显示和筛选，不捏造时长或播放位置。本机显式清除的零状态优先，不能被远端旧百分比重新恢复；首页的对应读取也沿同一规则处理。
- 快照按同来源系列索引单集记录。“正在观看”保留有观看痕迹且仍有未完成集的系列，包含电视剧、动漫、纪录片和综艺；看完当前集而还有后续集时仍可出现。全部已完成或清除单集历史后移出。单集本身不混入顶层海报墙，也不把单集位置写进系列父记录。

这些投影使用已有索引，在原快照构建阶段一次准备，筛选不新增逐卡网络请求或强制整库扫描。播放窗口通知仍定向刷新来源。只读 SQL 诊断确认本机现有单集数据可恢复 **7 部系列**的观看资格，未更改用户观看状态或清空数据库；该计数不是实际 GUI 点击验收。

新增 4 项回归覆盖四类系列首次加载、按库筛选、电影同时显示、完成/清除后移出、播放通知重新进入，以及无时长百分比持久化、真实位置优先和首页清除保护。全量 **460 项 Dart 测试通过**，静态分析无问题，7 个相关 Dart 文件格式及差异空白检查通过。

Windows Release 以 `lib/main.dart` 重新构建成功（38.0 秒）；09:32:13 +08:00 启动检查观察 5 秒，窗口响应正常、正常关窗、退出码 0，stderr 仅有 Impeller 后端提示。未操作真实 Emby 的播放/筛选界面，正式 EXE 已更新供用户验收；本批没有提交或推送。

## 2026-10-13：媒体库 P0 前端表面调整

参考原版 `E:/workspace/829304/MediaLib/Sources/MediaLib/Views/LibraryView.swift`。`features/sources/presentation/emby_video_library_page.dart` 将搜索、扫描、选择与管理入口重新分组到响应式表面容器，并为筛选区增加清晰的容器层级；加载、错误和空结果状态统一为状态面板。仅调整可见 UI 组织与样式，业务文案和现有操作行为不变；不涉及音乐、照片、移动端、后端协议或数据规则。

本轮三文件 `fvm flutter analyze --no-pub` 无问题；6 个定向测试文件（浏览、详情、媒体库操作、导航、滚动性能、来源页生命周期）共 **98 项通过**，包含 Windows/macOS/Linux 与亮/暗主题导航用例。`git diff --check` 通过，仅有行尾转换提示。未运行全量测试或 Release 构建；真实三桌面原生窗口截图与逐像素对照仍待验收。海报卡外观增量见[右键、多选与图片内存缓存](EMBY_LIBRARY_ACTIONS.zh-CN.md)，详情页增量见[服务器详情](EMBY_DETAILS.zh-CN.md)。

## 2026-10-14：侧栏菜单悬浮/点击残影修复

原问题是在 Emby 媒体库侧栏快速悬浮/点击后，多行旧背景可能残留为连续灰块；此前曾试图通过清空悬浮选中态避免双重残影，但引入了路由选中状态不及时更新、点击时 hover 消失及退出时动画过快等新问题。本节记录最终状态：选中项与另一行 hover 可同时各显示一层，这是原版行为；缺陷是旧背景残留成第三层或跨多行灰块。

路由响应式状态已在 `apps/client/lib/shell/desktop_shell.dart` 与 `apps/client/lib/features/sources/presentation/emby_sidebar.dart` 通过 `GoRouterState.of(context).uri` 建立依赖。点击不会清除仍在行内的 hover；选中态和 hover 独立，匹配原 MediaLib `SidebarSelectionPill` / `SidebarSelectableRow` 行为。

最终 hover 动效使用 `sidebarHoverEnterMotion = 140ms`、`sidebarHoverExitMotion = 110ms`，曲线为 `easeOutCubic`。`AppSidebarHoverRegion` 只协调相邻行的 hover 所有权，不接管、隐藏或修改路由选中态：从一行移向下一行时，旧行立即交棒，新行渐显；真正离开菜单区域后再自然淡出。这样保留选中胶囊与当前 hover 胶囊各自一层，同时避免旧背景叠成第三层。相关实现位于 `apps/client/lib/ui/theme/design_tokens.dart`、`apps/client/lib/shell/sidebar_components.dart` 和 `apps/client/lib/shell/desktop_shell.dart`。

`app_test.dart` 覆盖 Flutter Widget 测试中的鼠标渐入/渐出事件、快速跨行、点击后仍保留行内 hover、拖出菜单、键盘焦点及不残留旧背景。与 `emby_navigation_test.dart`、`emby_sidebar_startup_test.dart` 三文件合计 **45 项通过**；包含 Windows/macOS/Linux 模拟平台及明暗主题用例。相关文件 `flutter analyze --no-pub` 无问题。这些是组件/平台变体回归，不是原生窗口中的实体鼠标验收。

Windows Release 已重构建，5 秒启动冒烟确认窗口创建并持续响应、正常退出，ExitCode 0。此处的 macOS/Linux 仅是 Flutter 平台变体测试，不是原生运行验收；也未据此宣称真实 Emby 流程或原版逐像素视觉验收完成。正式 Windows 产物：`apps/client/build/windows/x64/runner/Release/reelnest.exe`。
