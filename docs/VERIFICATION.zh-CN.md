# 三桌面端实现与验收矩阵

- 状态：Active
- 负责人：项目文档维护者
- 最后更新：2026-12-15
- 适用范围：Windows、macOS、Linux 第一阶段
- 权威范围：平台实现与验证证据汇总
- 代码范围：macOS 基于 `6c43713` 及本轮 CocoaPods 工程配置、`Podfile.lock` 和主窗口引擎启动顺序修复。12 月 13 日复核的产物还包含目录授权工作区改动。其他模块保留各自批次的验证记录。

## 使用方式

本表汇总“已实现到哪里”和“在哪个平台实际验证过”，不替代各模块的详细规格和测试报告。状态符号：

- ✅：在该平台完成表中注明的原生验证等级。
- ◐：已有实现或部分证据，但尚未完成该平台闭环。
- 🧪：只有 Dart/组件平台变体或模拟环境验证，不是原生验收。
- ⬜：未实现或没有可引用的验证记录。
- ⚠：存在明确限制或仍需专项复验。

验证等级 V0–V7 见[文档维护规范](DOCUMENTATION_GUIDE.zh-CN.md#完成与验证等级)。同一行的三个平台必须分别记录；Windows 结果不能推导 macOS/Linux 已通过。

照片/相册、照片查看器、系统照片库、照片搜索和首页照片墙已按用户决定移出当前产品与三桌面端验收矩阵，不应以“未实现”计入平台缺口。三端仍需回归验证照片入口不可见、既有照片数据不被删除且不混入视频范围；影视海报、背景、演员图片及其缓存继续按视频能力验收。证据见[照片范围记录](modules/system/PHOTO_SCOPE_DECISION.zh-CN.md)。

## 当前总览

### macOS 文件打开、网络设备与隐藏属性

- `macos_media_entry_test.dart`、`network_device_ui_test.dart`、`hidden_file_scan_test.dart` 和 `local_incremental_scan_test.dart` 合计 22 项通过，1 项 Windows 专用测试跳过。完整静态分析通过。
- Finder 使用模拟通道验证冷启动、连续打开、书签传递及失败后继续处理。SMB 模拟挂载结果，使用临时目录验证子目录限制和链接越界，弹窗测试覆盖取消后重试和单次保存为已挂载 NAS。真实 Finder 调度和 NAS 挂载、重连待验。
- 使用 `chflags hidden` 设置临时文件和目录，验证全量与增量扫描、关闭过滤后重新入库。目录授权已有卷 UUID 与目录 inode 校验，移动盘换卷仍需实测。
- `python3 scripts/macos-release.py --offline --repair-adhoc --smoke` 构建 120.3 MB Release，包含 x86_64 与 arm64，签名与权限检查通过，隔离副本运行 7 秒后正常退出。主程序 SHA-256 为 `dbbce5790435016bdf2cc7b484af02053c5ec0009281069ad0ea2ad6bf5acf8b`，App.framework/App 为 `6f96a31ec45446dcfeafa2d5c7e28b8df45e733129bda7468bd21e5dcd0a643e`。

### macOS 项目精简第 6–9 项（2026-12-14）

R1–R8 首轮已完成。当前最新证据为全量回归 1,552 通过、49 跳过、0 失败，macOS Release 120.2 MB，双架构、签名、沙盒和隔离启动通过。

- 按前五项完成后的工作区快照统计，`apps/client/lib` 中所有 Dart 文件从 106,898 行降至 106,271 行，含新增文件。公共 UI 减少 463 行，平台接口减少 2 行，播放器减少 165 行，远程响应读取增加 3 行。职责分工见[项目结构](ARCHITECTURE.zh-CN.md)。
- 全量 Flutter 测试 1,555 通过、49 条件跳过、0 失败，新增 8,192 字节错误响应分类边界测试。严格静态分析通过，671 个 Dart 文件格式检查通过。
- 同下方脚本复验。视口补丁 2 项测试、23 条断言通过。Release 120.2 MB，主程序含 x86_64 和 arm64，签名与沙盒权限校验通过，独立 QA 副本存活 7 秒并正常退出。未复验 Windows、Linux、真实服务器、逐页视觉或发行公证。
- 主程序 SHA-256 为 `d52ec94f9964bf374d9fb378aa5f68b6c99ed311286fe940cb585d9fe803cd76`，App.framework/App 为 `87948f069984e17962ce13f858a0bebb153656129da7d6ed511fd168e1273e02`。

### macOS 项目精简回归（2026-12-14）

- 当时将历史 Mlink 路由、页面和 HTTP 实现迁入测试目录，生产路由和历史测试分别验证。该临时目录已在 02.5-A 移出。依赖与资源核对见[开发指南](DEVELOPMENT.zh-CN.md)。
- 在 `apps/client` 执行 `flutter test --no-pub -j 4 --reporter expanded`。精简前 1,514 通过、49 跳过、39 失败。精简后 1,554 通过、49 跳过、0 失败，新增 1 项正式路由隔离测试。组件测试模拟 macOS 临时授权通道，未替代原生授权验收。严格静态分析覆盖 lib、test、integration_test、tool，未发现问题。格式检查覆盖前三个目录的 664 个 Dart 文件。
- 从仓库根目录运行 `python3 scripts/macos-release.py --offline --repair-adhoc --smoke`。Flutter 3.47.6 构建 Release 0.1.0，主程序包含 x86_64 与 arm64。视口补丁 2 项测试、23 条断言通过。应用标识、签名和沙盒权限检查通过。独立 QA 标识的临时副本启动后存活 7 秒并正常退出。
- 主程序 SHA-256 为 `e7a0e8ebfb7c35900f1b93cb2d78e23e91a5dae4e4e3227d23f8039c9b89e0d7`，App.framework/App 为 `aaf152ace16c58fb443606397fc30363f76864255717a4f8a670cc00a81763fd`。本轮未复验 Windows、Linux、真实服务器、界面操作或发行签名与公证。

### M2 混合来源首页首批（2026-12-15）

- 最终首页 UI 回归 32 项通过，严格静态分析通过。macOS Release 120.4 MB，x86_64 与 arm64 双架构。增量构建时 `codesign` 将错误写入 stderr、修改路径写入 stdout，脚本已合并读取。对最终产物单独重跑签名和启动步骤，限定的本机 ad hoc 修复、权限比对、严格签名检查和隔离启动 7 秒均通过。
- SQLite 与组件回归覆盖本地和 Emby 同名条目、同分排序、切换选库时保留的旧分页和推荐卡片、本地评分与题材检索、单来源重试及减少动态效果时的手动翻页。已有测试继续覆盖布局编辑、跨季下一集、慢来源与从详情返回“查看全部”时的滚动状态。
- 首批 Flutter 全量回归 1,574 项通过，48 项条件跳过，0 失败。随后补齐搜索行显示并新增两项组件测试，验证拼音搜索 `kehuan` 展示“科幻 · ★ 9.4”，以及搜索进入详情后写入 SQLite 并模拟进度通知，返回保留查询，清空查询后首页卡片从 20% 更新为 33%。这两项均使用本地测试数据。
- 每日推荐按 Dart 桌面运行时的 64 位整数溢出计算，用 400 组 Unicode 标识与原 `BigInt` 实现核对。合成 10,053 条、3 来源，固定日期与输入，在同机 Dart JIT 中对比本轮排序优化前后各 4 次完整推荐计算。首轮 334 → 254 ms，随后三轮中位数 252 → 187 ms。轮播、高分、最近剧集、剧集推荐、题材五组共 67 个位置逐项一致。此基准仅计内存计算，未计入 SQLite、图片和界面渲染。
- 当前工作区缺少 `HomeView.swift`，业务边界参考 [H1](modules/home/HOME_H1.zh-CN.md) 与 [H2 原版对照记录](modules/home/HOME_H2_RECOMMENDATIONS.zh-CN.md)。实机视觉与完整播放往返继续跟踪。

### macOS Emby E5–E9（2026-12-15，基于 `4de1349`）

- Flutter 全量回归 1,569 项通过，48 项条件跳过，严格静态分析通过。macOS Release 120.4 MB，x86_64 与 arm64 双架构、ad hoc 签名及隔离启动通过。
- 模拟引擎覆盖网络错误同时报告 EOF、迟到的结束事件、重新打开失败再重试、401 更新凭据、暂停和播放两种状态。断线后以最后有效位置保存和发送停止事件。实际掉线时的 mpv 事件顺序仍需验证。
- `emby_navigation_test.dart` 和 `home_search_test.dart` 验证打开中的权限与搜索结果在主窗收到通知后读取最新状态。其他来源的搜索结果保持复用。离线字幕测试在重下载失败后打开已有副本并加载同目录字幕，确认没有新增服务器请求。
- `local_playback_test.dart` 的 Emby 专项 Profile 用例通过，另有 3 个无关用例跳过。回环服务与真实 mpv 覆盖 503、重试、转码片段切回原画时保留选中字幕、子窗口权限通知、关窗及离线打开。Driver 首次前置窗口失败，前置既有测试窗口后运行完成。
- 同一临时账号只读查询 9,872 个电影和系列标题。对 `4de1349` 与本轮 `LibrarySearchMatcher` 交替使用新 isolate，各做 5 轮，每轮连续执行 `zhongguo`、`sj`、`dianying`、`世界`、`zg`、`中国`、`电影`。命中及顺序逐项一致，中位数由 101 ms 降至 96 ms。计时只涵盖标题匹配，样本不含单集和本地合成父项。

### macOS Emby 实服权限与全量入库（2026-12-15）

- 临时账号允许播放，明确拒绝视频转码、音频转码、重封装和下载。此前转码 HTTP 400 含参数错误，权限结论来自账号策略。转码与下载成功路径仍需具备对应权限的实服。
- 隔离 Flutter 测试通过 `EmbySyncRepository.synchronize` 写入文件 SQLite，凭据仅在内存中。两轮分别耗时 253.515 秒和 307.843 秒，各有 7,371 部电影、2,682 个系列、82,687 个单集。两次主文件分别为 160,567,296 和 160,595,968 字节。测试进程最高 RSS 507,740,160 字节，含 Flutter 测试框架开销。
- 首次提交后取消下一次同步，捕获 `ScanCancelled`，重开数据库核对分类计数和禁止下载状态。92,740 个媒体 ID 唯一，远程元数据同数，单集缺失父系列和外键错误均为 0。此前顶层接口仅统计 2,501 个系列。多出的 181 个系列符合从单集合成父项的字段特征，尚未逐 ID 比对原始响应。
- 从数据库读取 10,053 个顶层标题，用 `LibrarySearchMatcher` 对照“中国”“世界”“电影”及其全拼和首字母。三组中文结果均被对应拼音结果覆盖。首次全拼耗时 742 ms，后续全拼耗时 8 ms 和 3 ms。计时仅涵盖 Dart 标题匹配。
- 模拟服务与组件回归覆盖权限撤销、恢复、迟到响应、凭据隔离、暂停任务、订阅维护和清理入口。常规 Flutter 回归 1,564 项通过、48 项跳过。macOS Release 120.4 MB，双架构与签名检查通过，隔离启动 7 秒后正常退出。

### macOS Emby 原画和独立窗口实服回归（2026-12-15）

- 临时 Profile 集成用例使用独立钥匙串键和数据库，选取一条无观看记录的 HEVC 1440×1080 电影，此后复测同一条。账号服务端留下该视频约 10% 的播放进度。测试结束清理独立凭据与临时数据库。
- 通过 `PlayerShortcutRouter.onAction` 打开和关闭播放信息，面板读到实际 VideoToolbox 硬解，当前可选转码档位为空。早期测试在条目就绪前挂载面板触发空值异常，随后模拟按键未完成打开。最终走播放器已有动作，实机按键和焦点仍待验。
- 主播放页暂停、定位、保存，独立原生子窗重新读取凭据和进度，播放到超过原保存点 5.5 秒后关窗。主窗口收到两次对应来源的 `playbackChanged`，本地进度前进，实服重新分页读出的进度在本地值 ±2 秒内。最终 `flutter drive --profile -d macos` 退出码 0。
- 仍需覆盖 H.264、4K、10-bit、HDR、从详情点击到主窗可见进度刷新及进程完全退出后重启。实服用例为一次性隔离测试，仓库内常规回归继续使用模拟服务。

### macOS Emby 独立窗口与切画质异常恢复

- 同一 Profile 套件在主引擎用真实 mpv 验证切流。模拟服务首次返回 HTTP 503，旧引擎继续暂停。重试时按第 12 秒的 `StartTimeTicks` 请求 24 秒 AVI 的后半段，切回原画后绝对进度仍为 12 秒（容差 500 毫秒）。核对切流请求与停止事件的 `PlaySessionId` 一致。模拟目录使用高码率元数据触发画质选项，实际样本为 160×90 的 AVI。首次直接等待引擎打开时测试卡住，改为持续驱动绘制并限制每步等待时间后通过。
- `integration_test/local_playback_test.dart` 使用 `REELNEST_EMBY_ONLY=true` 运行 macOS Profile。回环模拟服务配合临时 SQLite、专用钥匙串和真实 mpv，主引擎创建独立播放窗，子窗遇到过期令牌后重新登录一次，主窗复用刷新结果。验证续播、播放位置推进、子窗销毁、主窗来源通知和停止上报，数据库与停止事件的进度差在 1 秒以内。
- `emby_quality_cache_test.dart`、`emby_playback_test.dart`、`video_queue_test.dart` 和 `emby_quality_panel_test.dart` 共 85 项通过。模拟解码器覆盖原画与转码往返、播放和暂停状态下保存失败回退、令牌刷新与重试。严格静态分析通过。
- 详情页点击和可见进度刷新、真实服务器转码与独立窗内画质切换仍待实测。

### macOS Emby 视频（2026-12-14）

- [连接与设备身份](modules/emby/EMBY_CONNECTION.zh-CN.md#macos-设备身份2026-12-14)已按原版接入 macOS 本地化设备名。Emby 定向测试 287 项通过，独立 mpv 音乐用例因未指定路径跳过。使用本机回环模拟服务器，未读取真实 Emby 登录或连接真实服务器。
- 在 `apps/client` 运行 `../../.fvm/flutter_sdk/bin/flutter drive --no-pub --profile -d macos --driver=test_driver/integration_test.dart --target=integration_test/local_playback_test.dart --dart-define=REELNEST_EMBY_ONLY=true`。1 个 Emby 业务用例通过，3 个无关本地用例跳过。使用原生钥匙串、临时 SQLite 及 24 秒无声 AVI，验证登录后重开数据库、稳定设备 ID、会话恢复和过期重登、选库、同步、详情、搜索、真实 mpv 续播与跳转、字幕切换、收藏和已看、播放事件及进度写回、缓存和离线播放。离线阶段断言请求数不增加。成功运行后删除测试来源并确认专用凭据已清除。
- 提前返回筛选用例时，Profile 快照编译曾在 Flutter 的 `_window_macos.dart` 报 `_Rect` 非法类 ID。改用测试框架的 skip 后通过。驱动有前台激活失败、IMK 和未检测到 integration_test 插件提示，恢复窗口后完成，退出码 0。一次中断的旧测试残留模拟钥匙串条目，系统拒绝外部清理（-25244），临时库及 AVI 已删除。
- 新 Release 120.3 MB，严格递归签名检查通过。独立 Bundle ID 的副本后台启动 7 秒，确认已完成启动并正常退出。主程序 SHA-256 为 `6db22dfac9ecb4415e1ebb7adb6c95857c7ad14c143f7419ccb8b0ea0f6bcf1e`，`App.framework/App` 为 `2b0ab909a46f1f9e233cf8c254f15f7fa17ecb5e58504f4a6820d44a314781d9`。真实服务器、服务端设备名显示、转码切换、独立播放窗跨引擎会话及可见 UI 仍待验收。

12 月 14 日补验通过[目录移动、同路径替换与重新定位](platforms/macos/LOCAL_SOURCES.zh-CN.md#macos-目录移动与重新定位2026-12-14)。Profile 使用原生书签和临时库，未操作外部目录选择器。12 月 13 日最终 Release 的隔离副本 `p2` 已通过启动截图确认引导页标题、副标题和三条要点均无黄色双下划线。

### macOS 本地媒体库 Release 复核（2026-12-13）

- **V3 构建及本机签名。** 12 月 12 日 23:39（UTC+8）生成 ReelNest.app 0.1.0+1（120.3 MB，arm64 和 x86_64）。次日复核发现外层 `CodeResources` 仍为 18:34 的版本，所记 `App.framework` CDHash 前缀为 `be8b60f6`，实际为 `a7212bee`。框架单独验签通过，按[本机签名检查步骤](DEVELOPMENT.zh-CN.md#增量构建后的本机签名检查)仅重签外层后，`codesign --verify --deep --strict --verbose=4` 通过。标识、Info.plist 和权限均与重签前一致，保留 `get-task-allow`，仅限本机 ad hoc 调试。
- **引导页修复后的最终包。** 12 月 13 日重建 120.3 MB 的 Release，外层旧签名问题复现，按相同步骤重签后严格校验通过。`Contents/Frameworks/App.framework/App` 的 SHA-256 为 `0bbb7572ae270b0ffa39eb2af5c43a35d9feb0931916848aa153af3108291e7f`，`Contents/MacOS/ReelNest` 的 SHA-256 为 `536ff7835b10967e6bfcfced4401342d7bdf457179cc7c39e204f0e5bb238f12`。
- **V2 引导页回归。** 原版 SwiftUI 的引导文字无下划线。[引导层](../apps/client/lib/features/onboarding/presentation/onboarding_gate.dart)显式继承主题正文样式，修复黄色双下划线。`onboarding_ui_test.dart` 由 0/2 改为 2/2 通过，与 `app_test.dart` 合跑 32/32 通过。
- **V5 首版隔离副本。** 在 `p0` 中通过系统目录选择器选取 `Films`，界面和数据库确认已索引 1 部影片，应用支持目录中有 1 份授权书签。详见[本地来源验证记录](platforms/macos/LOCAL_SOURCES.zh-CN.md#macos-持久目录授权2026-12-12)。
- **V5 外部目录和播放。** 引导文字修复前的隔离 Release 副本 `p1` 与修复后版本共用相同授权逻辑。两个外部目录保存 2 份书签，重启应用后直接重扫成功。216 秒影片保存至 91.8 秒，重启后从 86.8 秒续播，关窗后保存至 93.8 秒。静音 WAV 两次播放进度均推进，两次退出码均为 0。出现 `Failed to update ui::AXTree` 和 IMK 信息，部分辅助功能节点消失，鼠标点击仍有效。详见[隔离 Release 实测](platforms/macos/LOCAL_SOURCES.zh-CN.md#macos-外部目录与续播实测2026-12-13)。
- **V5 独立播放窗口 Profile 回归。** 目录授权改动前和改动后均以 `REELNEST_CLOSE_ONLY=true` 运行 [local_playback_test.dart](../apps/client/integration_test/local_playback_test.dart)。最终代码复跑退出码 0，唯一业务用例 `native video window decodes, switches, saves and resumes` 通过，覆盖解码、续播、换集、进度保存、三轮开关播放器及主窗口缩放和导航。日志记录三次 `child removed`，随后为 `final main input verified` 和 `All tests passed`。
- 本次 Profile 日志仍有 `Failed to foreground app; open returned 1`、4 次 `Resize timed out` 和 `integration_test plugin was not detected`。用例直接构造临时库 `SourceRepository`，未注入 `MacosDirectoryGrants`。外部目录授权后的播放证据来自上文 `p1`。

### macOS 本地媒体库（2026-12-12）

在 `6c43713` 及本地媒体库工作区上，目录授权已接入主窗口和播放器引擎。隔离 Debug XCTest 3/3 通过，覆盖原生书签与目录身份检查。Dart 定向两批分别为 35 项通过及 59 项通过、4 项条件跳过。后续实机结果见[本地来源验证记录](platforms/macos/LOCAL_SOURCES.zh-CN.md#macos-持久目录授权2026-12-12)。

### macOS Release 构建与启动（2026-12-12）

- 环境为 macOS 26.7.3（Apple Silicon）、Xcode 27.2（27B52）、CocoaPods 1.17.0、Flutter 3.47.6 和 Dart 3.13.5。按[开发指南](DEVELOPMENT.zh-CN.md#macos-工具链与-release-构建)通过 `.fvm/flutter_sdk` 直接调用 SDK，锁文件解析通过，视口补丁测试 2 项、23 个断言全部通过。
- 首版 `desktop_multi_window` 注册时向尚未运行的引擎发送窗口通知，出现 `invalid engine handle`。[主窗口](../apps/client/macos/Runner/MainFlutterWindow.swift)已调整为先启动引擎再注册插件。
- **V3 构建通过。** 修复后重建 ReelNest.app 0.1.0+1（120.2 MB），本机 ad hoc 签名通过 `codesign --verify --deep --strict`。主程序含 arm64 和 x86_64，SHA-256 为 `d7309e7c9e6c3aa614fe730b729e60d2b8932366f6ae73716e3a1d1c4148af10`。本轮仅在 Apple Silicon 上运行。
- **V4 两次冷启动通过。** 首次自动化连接超时，重连同一进程后完成「首页 → 媒体源 → 设置 → 首页」交互 22.128 秒。第二次完成「首页 → 设置 → 首页」交互 21.978 秒。分别于 13:41:47 和 13:43:08（UTC+8）点击原生关闭按钮，退出码均为 0。两次均记录 `close_database` 和 `native_main_close_requested`，无遗留进程或新增崩溃报告。标准错误输出仅见 MetalSDF 信息，首版引擎报错和 IMK 信息均未复现。
- 本轮使用空白库，未操作已有账号或连接真实媒体源。播放子窗口、持久目录授权、原版 UI 对照、分发签名和公证仍待验收。

### Windows 历史批次

最新片头片尾条目/系列任务批次已通过 Windows 自动化：最终全量 **685 passed / 3 skipped**，分析及 260 文件格式检查通过，Release **41.0 秒**构建、**19:51:30 +08:00** 五秒启动检查通过。覆盖首页/媒体库/详情原入口、系列逐项生成、取消/失败重试/历史；只分析已载入且时长有效的视频。真实 Emby、已打开播放器的跨引擎通知、实体键鼠、macOS/Linux 原生与视觉仍待，见[当前批次](modules/playback/PLAYER_PRECISION_BACKEND.zh-CN.md#当前批次检测入口系列批量分析与任务中心2026-10-15)。下方 668+3、643+3 等仅代表各自历史批次。

前一批单视频内嵌章节片头片尾候选及采用/忽略已完成 Windows 自动化：68 项定向、全量 668 passed / 3 skipped、分析及 253 文件格式检查通过，Windows Release 40.8 秒构建、14:53:36 +08:00 五秒 smoke 通过。开发前基线为 `e3cbb8a`。当时原版媒体条目检测入口、系列批量分析及任务中心仍待迁移，真实来源及三端实机/视觉未据此升级验收。详见[当前候选批次](modules/playback/PLAYER_PRECISION_BACKEND.zh-CN.md#前一批内嵌章节片头片尾候选2026-10-15)。

2026-10-16 主窗口关闭卡顿已定位并修复代码：paused source-change listener 与 `SourceRepository.close` 的等待环已解除；主/子窗口关闭路径覆盖 IPC 回复丢失、拒绝、实际消失等待及超时保留窗口。最终全量 **723 passed / 6 skipped**，analyze、281 个 Dart 文件 format 及 diff-check 通过，相关定向回归 **24 项通过**。Windows 正式 `lib/main.dart` Release 40.2 秒构建成功；单次 `PostMessage WM_CLOSE` smoke 于 11:15:30 +08:00 正常退出，关闭链路记录 **234 ms**。该结果只覆盖本机此次启动/退出，不延伸到有播放器、多页面/下载或其他桌面平台的闭环验收。

最新播放器 P1-C 时间轴预览已完成自动化验证：`flutter analyze --fatal-infos` 零问题，全量 `flutter test --no-pub` **643 passed / 3 skipped**，时间轴/语义树专项与 native 抽帧 1 项通过；Windows Release 42.3 秒构建及 10:01:54 +08:00 五秒 smoke 通过。真实 Emby、人工可见窗口交互/视觉及 macOS/Linux 原生实机验收仍待。详见[P1-C 验证记录](modules/playback/PLAYER_PRECISION_BACKEND.zh-CN.md#播放器-p1-c时间轴预览图2026-10-15)。

### 三端验收明细

| 能力 | Windows | macOS | Linux | 主要证据与缺口 |
|---|---|---|---|---|
| Flutter Release 构建与启动 | ✅ V4 | ✅ V4 | ⬜ | Windows 条目入口/系列任务批次通过。[macOS 2026-12-12 构建与启动记录](#macos-release-构建与启动2026-12-12)覆盖 Apple Silicon 主窗口。Linux 原生构建和运行待验。 |
| Windows 绿色便携存储布局 | ✅ V5 | 不适用 | 不适用 | 全量 731+6、analyze、289 文件 format、diff-check 通过；Profile 原生 portable_runtime 1 项通过。Release 39.2 秒成功；不同 cwd 五秒 smoke 两次单次 WM_CLOSE 正常退出，最新 15:15:41 +08:00。新库 sources/media/credential files 均为 0，日志落 exe/log，cwd 空、旧 Local 缓存未重建。ZIP 37,917,144 字节/37 entries，含 exe 与 `data/app.so`，排除四数据目录和 PDB。Roaming 旧 518 字节 `.dat` hash/size 未被新版改写，需用户手动删除；macOS/Linux 不据此宣称便携 |
| 内嵌章节片头片尾候选与审核 | ◐ V2/V4 | ◐ V0 | ◐ V0 | 单项/系列生成、原版条目入口、任务中心、采用/忽略及取消/失败保护通过 Dart/组件回归，Windows Release/启动通过；未单独启用 native 用例，不代表真实 Emby、可见窗口或三端视觉已验收，见[当前批次](modules/playback/PLAYER_PRECISION_BACKEND.zh-CN.md#当前批次检测入口系列批量分析与任务中心2026-10-15) |
| 桌面外壳、导航与主题 | ◐ V2/V4 | 🧪 V2 | 🧪 V2 | 最新侧栏 hover 修复有 45 项导航/鼠标/键盘及平台变体回归和 Windows 启动冒烟；macOS/Linux 变体不是原生运行，完整原版视觉对照未完成，见[Emby 导航验收](modules/emby/EMBY_NAVIGATION.zh-CN.md#2026-10-14侧栏菜单悬浮点击残影修复) |
| 本地目录来源与扫描 | ◐ V2 | ◐ V5 | ◐ V0–V2 | macOS 已验证[两个外部目录入库与重启重扫](platforms/macos/LOCAL_SOURCES.zh-CN.md#macos-外部目录与续播实测2026-12-13)。Finder 打开文件、SMB 挂载入口和原生隐藏标记已接入，真实移动盘/NAS 和完整异常流程待验。 |
| macOS 持久目录授权 | 不适用 | ◐ V5 | 不适用 | [系统目录选择、书签保存和重启恢复](platforms/macos/LOCAL_SOURCES.zh-CN.md#macos-外部目录与续播实测2026-12-13)已在隔离副本验证。Finder 文件打开、SMB 系统挂载和原生隐藏标记已接入。Release 外部目录失效后的界面重新授权仍待验。 |
| Linux 挂载身份 | 不适用 | 不适用 | 🧪 V2 | UUID 和未知身份保护有测试；尚无 Linux 原生挂载/断开闭环 |
| 本地视频播放与续播 | ✅ V5 | ◐ V5 | ◐ V0 | Windows 已验证真实 mpv、窗口、进度和队列。macOS [临时库 Profile 回归及隔离 Release 授权后续播](#macos-本地媒体库-release-复核2026-12-13)已通过。Linux 仅有[源码接线](platforms/macos/LOCAL_PLAYBACK.zh-CN.md)。 |
| 字幕、音轨与基础播放设置 | ✅ V5 | 🧪 V2 | 🧪 V2 | Windows 原生轨道、字幕、倍速/变调和防休眠接口有历史验证；其他平台待原生验证 |
| 章节、书签、循环与逐帧 | ◐ V2/V5 | ◐ V0 | ◐ V0 | Windows 组件回归及真实 libmpv 章节、循环、逐帧通过，见[高级播放记录](modules/playback/PLAYER_PRECISION_BACKEND.zh-CN.md)；实体键鼠、真实转码和其他平台原生待验收 |
| 手动片头/片尾标记与跳过 | ◐ V2/V5 | ⬜ | ⬜ | Windows 组件回归、真实 mpv session 专项、全量测试、Release 和启动检查通过；未验证可见原生播放器窗口、真实 Emby、实体键鼠或 macOS/Linux，见[当前批次记录](modules/playback/PLAYER_PRECISION_BACKEND.zh-CN.md#当前批次片头片尾手动标记与跳过代码与-windows-自动化验证完成) |
| 播放器窗口 chrome 与控制栏 | ◐ V2/V4 | ◐ V0 | ◐ V0 | P1-A 的剩余时间、锁定和播放信息有 62 项定向回归及 Windows Release/smoke；未重跑全量，616+2 是修改前基线。真实 Emby、可见窗口与 macOS/Linux 原生/目视验收待完成，见[高级播放验证记录](modules/playback/PLAYER_PRECISION_BACKEND.zh-CN.md) |
| 播放器迷你窗与置顶 | ◐ V2/V4 | ◐ V0 | ◐ V0 | P1-B 代码与 Windows 自动化完成，7 文件 66 项、全量 620+2、Release 和 smoke 通过；Windows smoke 不含迷你窗可见交互验收，macOS/Linux 原生实机仍待，见[高级播放验证记录](modules/playback/PLAYER_PRECISION_BACKEND.zh-CN.md) |
| 播放器时间轴预览图 | ◐ V2/V5 | ◐ V0 | ◐ V0 | P1-C 自动化通过：全量 643+3、专项时间轴/语义树及 Windows native 抽帧 1 项通过；Windows Release/smoke 通过，但未做真实可见窗口视觉验收。macOS/Linux 无原生验收；真实 Emby 待完成，见[高级播放验证记录](modules/playback/PLAYER_PRECISION_BACKEND.zh-CN.md#播放器-p1-c时间轴预览图2026-10-15) |
| 播放器关窗后主窗口交互 | ◐ V2/V5 | ◐ V5 | ⬜ | 已修复 paused listener 关闭等待环及主/子窗口关闭协调；source/close 定向 24 项、全量 723+6、analyze、281 文件格式和 diff-check 通过。Windows Release 与单次 WM_CLOSE smoke 通过，日志耗时 234 ms。macOS [三轮 Profile 关窗回归](#macos-本地媒体库-release-复核2026-12-13)通过，活跃任务与 Linux 实机待验。 |
| Emby 登录、选库与会话 | ◐ V2 | ◐ V5 | 🧪 V2 | macOS 原生钥匙串保存、恢复、重登、删除已验证。真实服务器登录待验。 |
| Emby 同步、浏览与详情 | ◐ V2/V5 | ◐ V5 | 🧪 V2 | Windows、macOS 原生套件使用模拟 Emby，真实服务器与大库仍待验。 |
| Emby 播放、字幕与状态写回 | ◐ V5 | ◐ V5 | 🧪 V2 | Windows、macOS 验证模拟服务与真实 mpv，真实服务器写回待 V6。 |
| Emby 图片/视频缓存与离线 | ◐ V2/V5 | ◐ V5 | 🧪 V2 | Windows、macOS 已覆盖生成样本和离线打开，长片、HDR、大文件和真实网络待验。 |
| 首页 H1 与 H2 推荐 | ◐ V2/V4 | 🧪 V2 | 🧪 V2 | 规则和组件测试通过；真实数据操作、滚动性能和原版视觉对照未完成 |
| 首页跨来源视频搜索 | ◐ V2/V4 | 🧪 V2 | 🧪 V2 | 499 项批次、Windows 构建/启动通过；真实 Emby 大库搜索和三端原生待验收 |
| 首页运行状态 | ◐ V2/V4 | 🧪 V2 | 🧪 V2 | 被动状态读取及三平台布局变体通过；见[运行状态](modules/home/HOME_RUNTIME_STATUS.zh-CN.md)；真实交互与原版对照待验收 |
| 首页编排 | ◐ V2/V4 | 🧪 V2 | 🧪 V2 | 拖动、隐藏/恢复和持久化回归通过；见[编排记录](modules/home/HOME_LAYOUT_EDITOR.zh-CN.md)；三端原生待验收 |
| 视频健康评分 | ◐ V2/V4 | 🧪 V2 | 🧪 V2 | 公式、忽略/恢复、范围隔离、Emby 选库完整性及三平台浅深色组件验证通过；依赖与原生缺口见[评分记录](modules/system/HEALTH_SCORE.zh-CN.md) |
| 原版完整 UI 对照 | ⬜ V7 | ⬜ V7 | ⬜ V7 | 所有模块均需固定数据、窗口、缩放和交互对照，组件参数测试不能替代 |
| 安装、签名与发布 | ⬜ | ◐ | ⬜ | macOS 已校验本机 ad hoc 签名。安装包、分发签名、公证、升级和回滚仍待验收。 |

## 跨平台自动化的解释

组件测试中设置 `TargetPlatform.windows`、`macOS` 或 `linux`，可以检查条件分支、文案、主题和部分布局，验证等级仍为 V2。它不能覆盖：

- 原生插件注册和生命周期。
- 文件选择器、目录权限、挂载和安全存储。
- 多窗口消息、系统焦点、输入法和辅助功能。
- media_kit/libmpv 的实际解码与资源释放。
- 系统字体、材质、缩放和 GPU 渲染。
- 安装、签名、公证和系统升级。

CI 中声明某个平台构建也不能自动视为该平台已验证；只有存在可引用的成功工作流或本机记录时才能更新为 V3。

## 当前必须保留的验收缺口

### Windows

- 使用真实 Emby 完成登录恢复、浏览、搜索、播放、字幕、进度与状态写回。
- 测量真实大库的首屏和滚动帧率，而不是只引用合成索引耗时。
- 复验最新代码下的播放器关窗、主窗口交互和数据库关闭日志。
- 与原 macOS MediaLib 按固定数据完成 UI/交互对照。

### macOS

- Finder 文件打开、macOS SMB 挂载和原生隐藏标记已接入，需在 Release 包中用真实文件、共享和隐藏属性完成验收。
- 验证授权失效后的重新定位、移动盘和 NAS 拔插，以及真实音乐的声音输出。
- 排查辅助功能节点消失和 `ui::AXTree` 告警，继续验证活跃任务下的多窗口、防休眠与安全存储。
- 使用原版同机或等效固定条件完成视觉和交互对照。
- 完成签名、公证和应用权限设计后再进入发布验收。

### Linux

- 完成 Release 构建与目标发行环境启动。
- 验证目录选择、UUID 挂载身份、断开恢复、libsecret 和 libmpv。
- 验证窗口、输入、缩放、桌面环境差异和运行时依赖打包。
- 明确支持的发行环境后再形成安装与发布结论。

## 更新规则

每次平台验证后更新对应单元格，并链接到包含以下信息的证据：

1. 日期、ReelNest 提交和操作系统版本。
2. 实际执行命令或人工步骤。
3. 使用模拟服务还是真实服务器。
4. 是否读写用户数据或服务器状态。
5. 通过、失败、跳过和已知诊断。
6. 未覆盖范围。

没有证据链接时不得将 🧪 或 ◐ 改为 ✅。修复某个缺陷也不能顺带提升同模块的其他平台或其他验证等级。
