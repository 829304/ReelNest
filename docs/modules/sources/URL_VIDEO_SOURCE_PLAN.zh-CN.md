# 持久 URL 视频媒体源计划（2026-10-28）

状态：**2026-11-02 URL poster 专项 Windows 定向交付通过。** 14文件157/157、analyze/format/diff-check通过，Windows Release与 smoke通过；decoder deadline 最后改动后未重跑全量，完整套件不标绿。真实可见 UI、公网服务及 macOS/Linux 原生验收仍待。2026-11-04 公共视频分类导航与浏览已单独启动开发，见[专项计划](../collections/PUBLIC_VIDEO_CATEGORIES.zh-CN.md)；下文在此前日期记载的“分类入口未迁移”均为对应批次的历史状态，不回算 URL 批次。

2026-11-01 URL 来源管理行缩略图解码档补充：原版行显示64×40，`cacheTarget` 为128×80pt，经2×像素桶得到256px；ReelNest 将显示解码最低宽设为256px。该补充不改变 URL 图片网络策略、请求或下载，不清理缓存；低分辨率源图不会凭空增加细节。详情图库缓存预览稳定性见[详情图 P0 记录](../emby/EMBY_DETAILS.zh-CN.md#2026-11-01详情图库次级图片清晰度与加载稳定性-p0)。

## 范围

- 把用户添加的网络视频地址保存为持久媒体条目，归入唯一的虚拟 URL 来源容器，并在该来源的当前浏览页显示为 `homeVideo` 条目。本批不迁移全局「其他视频」分类入口。
- 支持单条及多行批量添加、地址去重、名称自动生成、管理 sheet 中编辑、删除及复制链接；删除容器内最后一个地址后清理空容器。
- 已交付范围为现有媒体详情、内置播放器、HTTP/HTTPS 外部播放、播放进度持久化，以及添加后自动提取封面；封面提取失败不阻断添加。
- 自动封面与普通预览采用不同解码模式：封面保持源画面比例，最大 900×1350、不放大小图；普通预览仍为 312×176。取样比例依次为 `[0.2, 0.15, 0.2, 0.3]`；每次取样位置为时长乘以比例，至少取第 1 秒，ratio 限于 0.01–0.95。黑帧判定沿用原版 800 点、37×53 坐标采样，亮度低于 16 且黑点比例超过 0.88；封面/预览共用 worker，但以 mode 隔离解码行为。
- 来源健康设置开启时检查 HTTP(S) 地址可达性和响应类型；其他可播放协议不发起健康网络请求。
- 外部播放器能力遵循原版：仅 HTTP/HTTPS 地址可交给外部播放器；其他受支持协议仅由内置播放器尝试，外部打开时明确提示不支持。

不包括 SMB/FTP 网络挂载、音乐、照片或新播放器能力。URL 视频本身可接受原版支持的 FTP 视频地址；这不等同于 FTP 文件系统挂载。

此项是可持久保存到媒体库的 URL 来源；已完成的临时 URL 播放/拖入能力属于独立入口，不代表持久媒体源已迁移。

## 原版行为基线

只读对照 `E:\workspace\829304\MediaLib`：

- `URLSourcePolicy.mediaSourcePath` 固定为 `urlsource://local`，只创建至多一个 `.url` 类型虚拟来源，默认 `homeVideo`、不递归、不自动扫描、不参与元数据拉取、参与健康检查。视频条目类型为 `homeVideo`，URL 保存于 `filePath`，所以仍走现有其他视频浏览和播放链路。
- 支持协议：`http`、`https`、`rtsp`、`rtmp`、`rtp`、`mms`、`srt`、`udp`、`ftp`。添加时去除首尾空白，要求 URL 有 host；默认名称优先取路径末段去扩展名，路径无末段时回退 host。
- 稳定 ID 由规范化 URL 生成；重复地址拒绝单项添加，多行批量按行读取、跳过空白/无效/已有/重复地址，保留输入顺序并报告新增数量。管理支持改名、换地址和删除；换地址时重算 ID 并防止重复，清空后删除虚拟来源。
- 单条添加可自定义名称；批量添加使用自动名称。添加成功即尝试静默截帧，失败不影响地址保存；管理项可重新截帧或选择自定义封面。
- URL 媒体作为普通 `homeVideo` 条目接入当前来源浏览，因此复用详情、内置播放、HTTP(S) 外部播放、播放记录/进度等现有调用链，不另建播放状态模型；全局其他视频分类入口与完整公共分类/集合导航尚未迁移。
- 健康监控只把 HTTP(S) 地址放入探测队列；并发 HEAD 请求失败后以 `Range: bytes=0-1023` 的 GET 兜底，超时 12 秒。HTTP 状态码 ≥400 判为无法访问，`text/html`/`application/xhtml` 判为不可解析，其余 HTTP 响应为正常；健康关闭时取消并清空结果，刷新会剔除已删除条目的过期状态，过期 refresh 回调不得覆盖新结果。
- `SourcesView.swift` 的来源向导选择 URL 后不进入通用策略页，配置提交后直达；来源行提供管理入口，管理 sheet 提供批量添加、编辑、删除、封面和重新健康检查。
- 本项目实现涉及 `SourceKind`、`SourcesPage`、URL 管理 sheet、`SourceLibrary` 与 `LocalMediaDetail`；持久 URL 来源和已完成的临时打开串流仍为不同用户流程。
- 原版策略与健康回归见 `Tests/MediaLibTests/App/URLSourcePolicyTests.swift`、`URLSourceHealthMonitorTests.swift`；ReelNest 当前阶段的定向验证证据与未完成项见下方“当前验证”。

## 2026-11-02 URL poster 封面管理专项（已授权；Windows 定向交付通过，其他验收待）

### 范围与现状

- 仅限持久 URL 媒体源管理行的 `poster`（视频封面）。沿用已有手动截帧流程，不重做第二套截图/解码；本专项核验准确的处理中/成功/失败反馈与自动/手动并发保护。
- 自定义图片导入应写入应用管理的 artwork 存储，并把引用持久化到该 URL 视频既有 `posterPath`；不另造第二套媒体字段。并发协调表 `url_video_artwork_operations` 以当前初始 schema 定义并以外键关联 `media`，owner/manual 用于仲裁；不改 schemaVersion、不加旧版 schema 升级分支、不清库。
- 当前工作区已有手动截帧、自定义图片选择/导入及异步操作竞争保护代码路径；Windows 定向组合、analyze、Release 与 smoke 已通过。全量套件末次不全绿且 decoder deadline 最后改动后未重跑；格式端到端矩阵、用户可见 UI 和 macOS/Linux 原生验收仍待。

### 原版证据

- `Sources/MediaLib/Views/SourcesView.swift` 的 `URLSourceManagementSheet` 每个 URL 行提供“从视频截取封面”和“选择自定义封面…”；该行只调用 `.poster`，不是背景图操作。
- `Sources/MediaLib/App/AppState.swift` 的 `addURLVideo` / `addURLVideos` 在添加后静默尝试自动截帧，截帧失败不回滚 URL 条目。手动 `captureVideoCover` 显示开始提示，成功后更新 `posterPath` 并报告“已更新封面”，失败报告无法读取画面；截帧使用 `ThumbnailGenerator`、ratio 0.2 和避黑帧策略。当前 ReelNest 已有手动截帧能力，本专项只完善结果反馈与并发保护。
- 原版 `chooseCustomArtwork` 将 JPEG、PNG、HEIC、TIFF、WebP、BMP 六种类型列入单文件选择器。`CustomArtworkFileImporter` 在取得安全作用域访问后，将原始文件复制到应用 thumbnails 目录，文件名由清理后的 item ID、`custom-poster` 后缀和时间戳组成，并清理同一条目/同类型的旧普通文件；随后通过 metadata 更新写回 `posterPath`。原版 importer 按扩展名复制文件，不等于这些格式已在 ReelNest 各桌面端成功解码显示。
- 原版入口/实现证据：`Sources/MediaLib/Views/SourcesView.swift`（`URLSourceManagementSheet`）；`Sources/MediaLib/App/AppState.swift`（`captureVideoCover`、`chooseCustomArtwork`、`importCustomArtwork`、`updateMetadata`）；`Sources/MediaLib/App/CustomArtworkFileImporter.swift` 与 `Tests/MediaLibTests/App/CustomArtworkFileImporterTests.swift`。
- 当前工作区实现入口：`apps/client/lib/features/sources/presentation/url_source_sheet.dart`、`url_cover_file_picker.dart`、`apps/client/lib/features/sources/application/url_video_cover_service.dart`、`apps/client/lib/features/sources/data/custom_artwork_importer.dart`。Windows 定向交付证据见“当前验证”。导入上限为输入32MiB、图像32MP及8192边长；JPEG/PNG/WebP 保留原始字节，BMP/TIFF/HEIC 通过 bundled mpv 归一化为 PNG；默认 TMDB artwork 8MiB 上限不变。
- Windows 原生格式探针证据：`apps/client/build/cover-format-native.log` 3/3 通过，人工生成的 BMP/TIFF 与 [libheif 官方 HEIC 样例](https://raw.githubusercontent.com/strukturag/libheif/master/examples/example.heic)均由现有 bundled mpv 解码为 PNG；采用保留尺寸路径，不套用预览312×176或视频封面900×1350档，也不做黑帧过滤。HEIC 样例仅下载到 ignored `apps/client/build/cover-format-probe.heic` 用于探针，不入仓库或发行包；未增加依赖或系统组件。该证据仅证明 Windows 原生解码探针通过，不等于导入/持久化/展示全流程或 macOS/Linux 格式支持完成。

### 实施与验收要求

- **沿用手动截帧**：URL 行继续调用现有截帧服务，不建立第二套截图/解码流程。手动触发要能区分处理中、成功持久化和失败；成功提示只能在封面生成并写入条目后出现，失败不得伪报成功，也不得因反馈改动 URL 添加成功/可播放语义。自动添加截帧继续静默，失败不阻止条目添加。
- **自动/手动竞争**：自动截帧可在添加后仍运行时发生手动截帧或自定义导入。较早开始的自动任务完成后不得覆盖后续用户的明确 poster 选择/截帧；URL 被编辑为新身份或条目被删除后，旧任务结果不得写到新条目或复活旧条目。用可控延迟/完成顺序测试验证；失败路径保留当前有效封面，且只产生与实际操作匹配的结果反馈。
- **自定义导入与持久化**：选择器一次只选一张图片；取消不改封面。当前路径限制输入32MiB、图像32MP及8192边长；成功导入后写入 artwork 存储并持久化到当前 URL item 的 `posterPath`，重载及应用重启后应可再次读取。解码/数据库写回失败时保留此前有效 poster 和来源文件，不留下错误成功反馈；验证替换及清理不会误删用户原图、其他条目或仍被引用的 artwork。TMDB artwork 原有8MiB上限保持不变。
- **格式核查**：逐个核查原版列出的 JPEG、PNG、HEIC、TIFF、WebP、BMP。Windows 原生探针已对人工 BMP/TIFF 与官方 HEIC 样例完成解码成 PNG 的3/3用例；HEIC/TIFF/BMP 的此项证据不等于完整导入/显示/重启验收，也不外推到 macOS/Linux。JPEG/PNG/WebP 和六种格式的端到端矩阵仍待；格式选择器可选或文件可复制都不构成支持证据。未通过端到端实际解码、展示和重启读取验证的平台/格式不得宣称完成；失败时给出明确结果，不静默损坏封面。
- **验收矩阵**：自动截帧晚于手动截帧完成、自定义导入晚于自动截帧完成、旧 URL 请求在 URL 编辑/删除后回调、导入/写回失败、重启恢复、六种图片格式的真实样本与边界文件（包括32MiB/32MP/8192边长限制）、窄窗/高文字缩放下反馈呈现；检查 poster 替换不会影响原始视频地址、播放进度、健康检查或 URL 离线缓存记录。

### 明确范围与状态

- 只做 URL 视频 `poster`。不接背景图/backdrop、不扩展公共合集/手动合集封面，不推广到本地/Emby/Jellyfin/Plex 来源或详情页的其他封面入口。
- 不改变 URL 视频自动截帧时机/静默特性、既有添加/编辑/删除/播放/缓存规则；不新增网络请求、额外媒体下载或播放器控制。
- 当前状态：授权、原版依据和验收要求已记录；backend、UI、native 格式探针各自有独立通过证据，但完整专项组合及交付验收未完成。Windows BMP/TIFF/HEIC 原生解码探针3/3通过，其余格式及导入/持久化/竞态/UI整体验收待补。不得将分组结果当作格式全支持、全专项端到端、Release 或跨平台原生验收结论。

## 迁移与验收要求

- 复用当前 `MediaSource`、`MediaItem`、其他视频浏览、播放和播放进度持久化；虚拟容器与条目增删改必须在应用重启后恢复，禁止新增独立 URL 播放历史。
- URL 健康探测仅在来源 `includeInHealthCheck` 开启时运行，且只探测 HTTP(S)；RTSP/RTMP/FTP 等其他受支持协议显示未知/不参与健康结论，不能因未探测标失效。
- 单条/批量输入的协议校验、规范化、去重、稳定身份、标题回退、更新冲突、空容器清理和部分失败行为均需逐项回归。
- 添加成功自动截帧；封面获取失败时保留可播放条目。URL 行已有手动截帧、自定义导入实现路径；准确反馈、持久化及自动/手动竞争保护仍待本专项验收。
- Windows、macOS、Linux 分别进行原生播放/封面/健康探测验收；未实际完成的端不得标为通过。真实服务器、用户可见 UI 与全量套件按实际证据记录。

## 验收边界

- [x] 单条及多行持久添加、去重、编辑、删除、空容器清理及重启后恢复已接入并纳入定向回归；全量套件状态见下方限制。
- [x] 地址可在 URL 来源当前浏览页显示为 `homeVideo`，并沿用详情、内置播放、HTTP(S) 外部播放及播放进度记录；最终14文件组覆盖封面管理相关 UI/backend/native 回归。全局其他视频分类入口尚未迁移。
- [x] 添加时自动提取封面；封面失败保留地址。URL 行手动截帧、自定义导入、准确反馈、持久化和自动/手动竞争保护纳入 Windows 定向验证；完整套件、格式矩阵和平台限制见“当前验证”。
- [x] 健康监控只探测 HTTP(S)，定向回归覆盖非 HTTP 跳过、关闭来源时不探测、删除条目后的迟到结果保护、响应头分类及不读取超大响应体；headers-only HEAD 仅在传输失败时以 Range GET 兜底，保留原版 HTTP 405 不回退规则。健康 UI 列表及封面管理流程均有 Windows 定向验证。
- [ ] Windows/macOS/Linux 原生验收及精确 UI 对照按平台分别记录；真实 URL 服务和全量测试如未执行则注明待验。

## 当前验证

- Windows 定向交付通过：最终14文件157/157（8秒，启用 native DLL/HEIC，`apps/client/build/url-cover-delivery-tests.log`）；`dart analyze lib test integration_test` clean，14个 Dart 文件格式检查0改动，`git diff --check`通过。Windows Release 55.6秒成功（`apps/client/build/url-cover-management-release.log`）；五秒 smoke 于2026-11-02T11:12:37.2111389+08:00通过，`HiddenWindowResponding=true`、`ClosedNormally=true`、`ExitCode=0`（`apps/client/build/url-cover-management-smoke.json`）。未修改SDK或增加依赖。
- 全量套件仍有验收限制：最后默认全量1299 passed / 18 skipped / 1 failed，唯一失败是 `home_ui_test.dart` 加载阶段 `flutter_tester` WebSocket upgrade 异常，非业务断言；恢复组41/1，截图并发保存旧用例偶发失败。受控复跑通过但未定位稳定根因，未宣称修复。最终 decoder deadline 分类改动后没有重跑完整套件，因此当前完整套件不能标为通过。
- 验收范围仅 URL 视频 `poster`。原版六种格式中，Windows BMP/TIFF/HEIC native 解码探针3/3通过；不代表六格式端到端或其他平台支持。完整自定义导入/重启验收、macOS/Linux原生、真实可见UI与公网服务仍待；不含 backdrop、公共合集或其他来源。
## 2026-10-31 HTTP(S) URL 单视频离线缓存（本轮 Windows 定向交付通过）

用户已授权迁移原版 URL 视频缓存能力。本阶段只覆盖持久 URL 来源中可直接下载的 HTTP(S) 单视频地址，使用原始媒体质量；实现复用 ReelNest 已有视频缓存队列、当前清单、暂存发布、播放租约及容量/孤儿清理机制，不另建 URL 专用下载状态或缓存格式。

原版依据：`Views/VideoCacheMenuItems.swift` 对 URL 视频使用通用“缓存到本地/重新缓存到本地”与删除入口；`MediaLibCore/Models/VideoOfflinePolicy.swift` 的 `isCacheableVideoCandidate` 只接受带 HTTP/HTTPS scheme 的非音乐视频；`AppState.videoCacheQualityChoices` 对没有远程降档选项的地址回退提供“原画 · 直连缓存”。

### 目标行为

- 对 HTTP/HTTPS URL 视频提供与原版一致的“缓存到本地/重新缓存到本地”及删除缓存入口，并接入现有缓存任务、进度和容量信息。
- 单视频按 URL 原始字节下载，不转码、不选择 Emby 画质档。已完成且可用的本地副本优先播放；本地副本缺失、损坏、路径不可用或租约/清单读取失败时，保留清单并回退该 URL 的在线播放，给出独立缓存提示。在线播放自身失败仍显示播放错误。
- 新缓存先写入受管理的暂存位置，校验后原子发布并替换清单。重新缓存期间旧副本仍可播放；下载失败、取消、校验失败或提交失败只清理本次未提交文件，不得删除/覆盖旧缓存。播放会话租约保护正在播放的副本，容量维护与删除不得回收有效租约指向的文件。
- 下载只能处理可作为单文件下载的普通 HTTP(S) 视频响应；下载过程按流写盘，不将整段视频读入内存。遵循现有缓存目录可写性、路径约束和清理规则。

### 验收范围

- [ ] 来源筛选：仅 URL 来源的 HTTP/HTTPS 项可缓存；RTSP、RTMP、RTP、MMS、SRT、UDP、FTP 等其他协议不发起缓存下载，也不因此被判为失效。
- [ ] 文件语义：普通单视频响应成功落盘并按原画播放；拒绝/明确处理 HTML 错误页、无效响应、零字节或写入失败，不登记为已缓存。
- [ ] 队列与任务：重复任务去重，进度/排队/取消/失败状态可见；如复用现有队列不支持的暂停/续传行为，不新增 URL 专属产品流程，按既有缓存任务能力验收。
- [ ] 失败保护：缓存替换时注入下载失败、取消、清单提交失败和进程关闭情形，确认旧文件及旧清单继续有效，新暂存文件最终可安全回收。
- [ ] 播放优先级：可用副本离线优先且不请求原 URL；manifest 有记录但文件缺失或长度损坏时提示并回退在线播放，不抹除旧 manifest 记录；缓存存储故障时在线回退；离线时有副本仍可开始播放。`hasRecord` 只读 manifest 状态，不以文件当前存在性改写旧记录。
- [ ] 并发保护：播放租约期间删除、容量清理及成功重缓存均不移除当前播放文件；释放/过期租约后按公共清理机制回收旧副本。
- [ ] UI 与容量：不可缓存的非 HTTP(S) 地址及清单类地址显示禁用状态和原因；若该条目已有缓存，删除缓存操作仍可用。缓存存在、下载中、失败和删除状态与现有 URL 管理及缓存任务界面一致，容量统计包含 URL 缓存。
- [ ] Windows、macOS、Linux 原生下载/离线播放分别验收；真实可访问 HTTP(S) 文件、可见 UI 和精确原版对照单独记录，未测平台不得标通过。

### 明确不在 2026-10-31 URL 缓存批次范围

- 不做 HLS/DASH 等多段流离线打包、播放列表、直播或分段清单解析。
- 不做转码、画质选择、字幕抓取、跨重启断点续传新流程或其他协议（包括 FTP）下载。
- 当时不做手动截帧设海报或自定义封面。此为 2026-10-31 缓存阶段的历史边界；2026-11-02 用户已另行授权 URL poster 专项，按本计划上方要求推进。

### 本轮交付与验证

- 本轮实现复用共享 manifest/staging/lease/queue，支持 HTTP(S) 原画下载、取消/暂停/续传；HTTP 错误、断流、SQL 发布失败、实际落盘失败均保护旧缓存。缓存目录失败时回退在线播放。
- URL 下载使用独立 `HttpClient`，不携带 Emby 认证；CDN 重定向保留目标 query，不复制旧凭据；服务器认证下载跨站时拒绝。HLS/DASH 依 URL、MIME 和最多 512 字节前缀检查拒绝，不下载分段。
- manifest 有记录但文件缺失或长度损坏时提示并在线回退，保留旧记录；`hasRecord` 只读 manifest。非 HTTP(S)/清单地址保留禁用原因，已有缓存仍可删除。
- 最终定向自动化：11文件175/175，23秒，exit 0（`apps/client/build/url-cache-final-tests.log`），覆盖 URL 缓存/来源 UI、共享 Emby 缓存/离线、外部播放、播放和健康回归。显式设置 `REELNEST_MPV_PATH`，原生 mpv 缓存解码用例实际执行、未跳过。先前68/68与20/20为阶段组，与最终组覆盖重叠、不累计；首轮UI等待超时为中间结果，修正后最终组通过。
- `dart analyze lib test integration_test` 无问题（`apps/client/build/url-cache-final-analyze.log`）；12个变更新增 Dart 文件格式检查0 changed。Windows Release 67.7秒成功（`apps/client/build/url-cache-release.log`）；五秒 `windows-smoke` 于 `2026-10-31T19:31:42.0886533+08:00` 通过（`HiddenWindowResponding=true`、`ClosedNormally=true`、`ExitCode=0`），报告 `apps/client/build/url-cache-smoke.json` 已实际复制并核验。本轮未修改 Flutter SDK。
- 本轮未运行全量 Flutter 测试；此前 Emby browse/scroll 两项已在媒体库浏览 P0 中修复并通过目标回归。URL 缓存专项不改变其全量测试口径。macOS/Linux、真实公网及人工可见 UI 验收仍待。

阶段状态：**HTTP(S) URL 单视频缓存已完成其批次 Windows 定向交付验证。** 这不代表整个 URL 模块完成：全量测试、真实公网、人工可见 UI、macOS/Linux 验收未完成；2026-11-02 URL poster 专项已有工作区代码路径但整体仍待验收，当前 Windows 原生 BMP/TIFF/HEIC 解码探针3/3通过，不等于端到端或跨平台支持完成。公共视频分类导航与浏览已于2026-11-04另行启动开发，URL 来源历史批次不因此重算；当前进度见[公共分类计划](../collections/PUBLIC_VIDEO_CATEGORIES.zh-CN.md)。
