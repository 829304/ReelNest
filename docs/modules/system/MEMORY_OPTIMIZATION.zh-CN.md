# 内存优化专项待办

2026-12-16 · 暂缓，待单独排期。当前优先推进[功能开发](../../ROADMAP.zh-CN.md)。下列优先级仅用于专项内部排序，编号与 macOS 功能阶段独立。

## 重启专项时的基线

前四轮已处理 mpv 核心滞留、海报缓存回收、大库搜索对象复用、播放器引擎短时复用和主窗隐藏期间的进度合并。复测入口、条件和中途失败见[平台验收矩阵](../../VERIFICATION.zh-CN.md)的 M2-7 记录。

- macOS Profile 连续 30 轮本地与回环 Emby 换源，最高关窗 RSS 采样从 641 降至 370 MiB。仍有失效通道和帧时间警告。
- 本地 4K HEVC 约 39.9 Mbps，三次各播放 150 秒。默认缓冲两次关窗 16 秒后 RSS 为 528、383 MiB，关闭缓冲的对照组为 268 MiB。两组线程采样均为 0 个 mpv 核心，空闲分配区仍常驻约 95、203 MiB。原生回收接口返回 0 字节，实验已撤回。

## O1-MEM 固定条件采样（2026-12-20）

使用 macOS Apple Silicon Release 测试入口 `integration_test/macos_home_release.dart`，同一无声样本、同一窗口尺寸、同一 `REELNEST_HIDE_PLAYER=true`、同一 60 秒播放时长分别运行默认缓冲和关闭内存缓冲两轮。测试内部输出 `Release checks: 3, passed=true`，覆盖首页、播放器隐藏/恢复、进度 checkpoint、关窗和 16 秒空闲回收。外部采样每 2 秒使用 `ps` 记录主进程 RSS，单位换算为 MiB 时按 1024² 计算。

| 条件 | 测试入口 RSS 基线 | 首个播放采样 | 隐藏恢复后 | 播放器关闭 | 空闲 16 秒 |
|---|---:|---:|---:|---:|---:|
| 默认内存缓冲 | 344.7 MiB | 118.2 MiB | 84.0 MiB | 94.4 MiB | 54.0 MiB |
| 关闭内存缓冲 | 199.0 MiB | 218.5 MiB | 112.4 MiB | 93.0 MiB | 31.5 MiB |

外部 `ps` 采样包含启动、窗口复用和测试收尾阶段。默认缓冲的全程峰值为 380.3 MiB，20–50 秒区间平均约 104.8 MiB。关闭缓冲的全程峰值为 421.8 MiB，20–50 秒区间平均约 167.6 MiB。两轮只有单次样本，不能据此改变产品默认值，也不能据此断言关闭缓冲在所有来源上更省内存。

纹理和窗口观测如下。

- 默认缓冲记录 `VideoOutput.Resize` 18 次、`TextureGL: resize` 12 次、子窗口移除 3 次。
- 关闭缓冲记录 `VideoOutput.Resize` 16 次、`TextureGL: resize` 10 次、子窗口移除 3 次。
- 两轮均出现 Flutter frame time clamping 诊断，默认缓冲 16 次、关闭缓冲 8 次。没有出现业务播放错误，GPU/IOSurface 没有通过本轮外部工具直接测量。
- 纹理日志包含 160×90 和 1120×630 两档尺寸，重复窗口周期会重新创建和销毁纹理。

### O1-MEM 下一步

1. 默认和关闭缓冲各重复 3 轮，固定冷启动和测试顺序，分开记录启动峰值与稳定播放区间。
2. 已用 Instruments Allocations、VM Tracker、`vmmap -stacks` 和 GPU/IOSurface 观测补齐本轮原生分配数据。
3. 对单次换片、全屏、迷你窗和连续 30 次开关窗口做生命周期采样，关注 60 秒稳定后的单调增长。
4. 在本地 4K、Emby 1080P、Emby 4K 和转码条件具备后分别建立来源基线。

## O1-MEM 首轮低风险代码收敛（2026-12-20）

本轮没有改变默认内存缓冲、解码器、画质、字幕或窗口交互。修改集中在已经存在的播放器生命周期路径。

- 视口目标已经提交后，重复的 `videoParams` 通知不再创建无效的 resize 定时器。
- 播放器销毁时立即取消待处理的视口目标和 reset 标记。已经开始执行的原生 `setSize` 仍会等待完成，避免关闭过程中访问已销毁播放器。
- macOS 可复用窗口停靠时，在挂载空页面后等待一帧，确保旧 ProviderScope、播放器页面和订阅先完成卸载，再进入 5.5 秒复用宽限期。

### 验收

- 两文件静态分析通过，`flutter analyze --no-pub lib/player/media_kit_video_engine.dart lib/features/playback/presentation/player_window_app.dart` 无问题。
- 视口集成入口在当前运行配置下按平台条件跳过，未将跳过计入通过。已有视口关闭时仍有 resize 排队的回归代码保持不变。
- macOS Release 生命周期入口通过，输出 `Release checks: 3, passed=true`。60 秒后台播放、恢复、进度检查点、播放器关窗、窗口复用和 16 秒空闲回收均通过。
- 本轮运行中测试入口基线 RSS 约 132.2 MiB，播放稳定期约 58–105 MiB，关窗后采样约 85.9 MiB，空闲 16 秒约 47.5 MiB。运行包含三组生命周期用例，不能与 O1 首轮单轮对照直接计算收益。

这轮优化主要减少无效定时器、过期视口状态和窗口复用期间的旧页面存活时间。当前没有 Instruments、Physical Footprint 或 GPU/IOSurface 数据，因此暂不宣称已经降低了所有场景的峰值内存。下一步仍需按固定条件重复采样，并补充原生分配观测。

## O1-MEM 播放器窗口、换片与全屏采样（2026-12-20）

新增 Release 专项入口 `integration_test/macos_memory_release.dart`，排除首页套件，只保留持续播放和播放器窗口生命周期用例。编译参数包含 `REELNEST_MEMORY_LIFECYCLE=true` 时才启用采样标记和全屏探针，正式构建不包含额外业务路径。外部每 2 秒使用 `ps` 记录主进程 RSS。

### 修复前后观察

| 阶段 | 修复前观察 | 提前取消来源策略订阅后 |
|---|---:|---:|
| 持续播放采样基线 | 368.1 MiB | 371.9 MiB |
| 全屏进入后 | 344.9 MiB | 312.6 MiB |
| 全屏退出后 | 345.7 MiB | 313.5 MiB |
| 持续播放关闭 | 327.2 MiB | 106.5 MiB |
| 第 1 轮播放器关闭 | 296.0 MiB | 253.9 MiB |
| 第 2 轮播放器关闭 | 321.5 MiB | 273.6 MiB |
| 第 3 轮播放器关闭 | 331.0 MiB | 299.5 MiB |
| 最后空闲 16 秒 | 270.6 MiB | 232.8 MiB |

两次运行均为独立 Release 进程，操作顺序相同，不能将每个数值视为严格配对实验。修复后的运行输出 `Memory lifecycle checks: 2, passed=true`，全屏进出没有出现持续增长，三轮关闭后 RSS 仍有逐轮抬升，但在 16 秒空闲时明显回落。

### 本轮代码调整

播放器窗口关闭时提前、且只执行一次取消来源策略订阅。这样晚到的策略事件不会在子窗口销毁期间继续持有连接、会话和窗口状态。正常 `dispose()` 仍保留幂等保护，未改变播放、换片、全屏和复用流程。

当前结论是关闭路径的异步订阅滞留得到缓解，macOS 分配区和原生纹理回收仍需要 Instruments、Physical Footprint、GPU/IOSurface 与多轮固定条件数据确认。三轮关闭后仍存在的 RSS 余量暂不作为 Dart 引用泄漏处理。

## O1-MEM 原生占用、Dart 堆与 60 秒空闲复核（2026-12-20）

### Physical Footprint 与 GPU/IOSurface

在同一 macOS Release 生命周期进程中使用 `footprint` 和 `vmmap -summary` 采样。播放阶段的 Footprint 约为 **525–575 MB**，其中 IOSurface 约 **72–75 MB**，主要是视频输出表面。播放器关闭后 IOSurface 下降到约 **4 MB**，窗口循环期间短暂回到约 **10 MB**，最终没有继续增长。播放结束后的 Footprint 仍可能在 **294–391 MB** 区间，主要类别转为 `untagged (VM_ALLOCATE)`、`MALLOC_SMALL` 和保留虚拟内存。

专项入口将最终空闲观察扩展到 60 秒，结果如下。

| 时点 | RSS | Footprint | IOSurface |
|---|---:|---:|---:|
| 播放阶段采样 | 约 326 MiB | 约 437–593 MB | 约 27–55 MB |
| 持续播放关闭后短时 | 约 201 MiB | 约 215 MB | 约 3.5 MB |
| 三轮窗口关闭后短时 | 约 266 MiB | 约 378 MB | 约 10 MB |
| 最终空闲约 60 秒 | 约 71 MiB | 约 341 MB | 约 10 MB |

RSS 在 60 秒内回落，IOSurface 没有随窗口轮次持续累积。因此当前没有证据支持“播放器窗口仍持有 GPU 表面”的判断。Footprint 高于 RSS 的部分包含保留虚拟内存和系统共享区域，不能直接当作活跃 Dart 或 mpv 对象。

### Dart 堆

Release 构建没有 Dart VM Service。为获得 Dart 堆口径，使用相同专项入口构建 macOS Profile，通过 Dart VM Service 的 `getMemoryUsage` 和 `getAllocationProfile(gc=true)` 采样。Profile 数据仅用于对象存活趋势，不与 Release RSS 直接相减。

- 初始 VM 堆约 **211 MiB**，完成启动和首轮播放后稳定在约 **126 MiB**。
- 播放器关闭和窗口循环期间降至约 **74 MiB**，随后最低约 **32 MiB**。
- 最后采样约 **43 MiB**，没有随三轮窗口关闭持续增长。

### 本轮处理结论

上一轮提前取消来源策略订阅的修复继续保留。Physical Footprint、IOSurface 和 Profile Dart 堆均显示关闭后的对象会释放，60 秒 RSS 也能回落到约 71 MiB。本轮没有再修改原生窗口延迟销毁或默认缓冲，避免为了压低短时 RSS 破坏窗口复用和播放稳定性。剩余 Footprint 更符合 macOS 分配区保留，后续若要继续压缩，需要 Instruments Allocations/VM Tracker 对具体分配栈给出证据后再决定。

## O1-MEM Instruments 与 VM Tracker 分配栈定位（2026-12-20）

本轮使用当前 Release 可执行文件直接启动后再由 `xctrace` attach，避免 LaunchServices 将采样重定向到旧 Debug bundle。Allocations 模板同时启用了 VM Tracker 自动快照。由于 `xctrace show` 不支持两个动态表的直接显示，改用 `xctrace export --xpath` 查询 Allocations Statistics、Allocations List 和 VM Tracker Regions Map，并用 `MallocStackLogging=1` 配合 `vmmap -stacks` 复核调用栈。

### 结果摘要

- Allocations Statistics 的一轮记录包含约 **157.6 MB** 持久的 Heap/Anonymous VM。持久 Anonymous VM 约 **159.7 MB**，其中 IOAccelerator 约 **100.6 MB**，IOSurface 约 **10.6 MB**。这与 `footprint` 观察到的播放表面在关窗后显著回落一致。
- 持久小块 malloc 主要是 `Malloc 3.5 KiB`、`Malloc 2 KiB`、`Malloc 7 KiB`、`Malloc 10 KiB` 等类别，单类别均低于 1.3 MB。没有出现由 ReelNest Dart 类或播放器会话类占据几十 MB 的持久对象类别。
- `vmmap -stacks` 中的 `VM_ALLOCATE` 栈主要落在 Dart VM 的 `VirtualMemory::AllocateAligned`，来源包括 isolate/page space、消息序列化和 FFI 回调元数据。另有窗口创建时的 Flutter Engine 启动栈，以及极少量 CoreVideo/OpenGL texture cache 栈。
- `MALLOC_SMALL` 的可识别分配栈主要来自 AppKit `NSWindow`/主题窗口初始化、Flutter/Impeller 的渲染和 Metal 资源路径。视频表面相关栈落在 `media-kit-video` 的 `VideoOutput.setSize`、`TextureHW.createPixelBuffer`、`CVPixelBufferCreate` 和 `IOSurfaceCreate`，属于纹理尺寸变化时的正常原生路径。
- `heap` 活跃对象列表的主要条目来自 `Avutil::av_malloc`、Metal `MTLResourceList`、Flutter `sk_malloc_flags`、Dart allocator、CoreGraphics 和 mpv 的 `ta_alloc_size`。没有发现 ReelNest 自有 Swift/Dart 业务对象成为主要活跃分配来源。

### 判断与动作

这些回溯没有证明存在可由 ReelNest 业务层直接释放的 `MALLOC_SMALL` 或 `VM_ALLOCATE` 引用滞留。当前保留量更符合 Flutter/Dart VM 分配区、Impeller/Metal 资源池和 macOS malloc zone 的复用策略。播放器关闭后 IOSurface 和 GPU 相关区域已经回落，Dart 堆也没有随窗口轮次持续增长，因此本轮不修改默认缓冲、解码器、窗口复用时长或渲染后端。

本轮把“原生分配栈已定位，暂无安全业务层改动”作为阶段结论。后续只有在 Instruments 的持久对象类别出现 ReelNest 自有引用，或重复开关窗口在 60 秒稳定后仍有单调增长时，才继续改动生命周期代码。采样过程生成的 trace 和栈日志保留在 `/private/tmp`，不纳入项目目录。

## O1-MEM 三轮固定条件复测（2026-12-20）

在同一 macOS Apple Silicon Profile 构建下连续运行三轮 `macos_memory_release.dart`。每轮使用同一无声视频样本，播放 30 秒，完成一次全屏进入/退出、播放器隐藏与恢复，再执行三次开窗、换片、关窗，最后空闲 60 秒。外部每 5 秒记录 RSS、`footprint` Physical Footprint 和 `vmmap -summary` 的 IOSurface。Dart 堆由应用内 VM Service WebSocket 探针在同一采样点读取。`windows/engines` 使用 `WindowController.getAll()` 作为当前多窗口引擎数量代理，插件没有提供独立的 FlutterEngine 计数 API。

### 最终 60 秒空闲阶段

| 轮次 | RSS | Footprint | IOSurface | Dart heap | Dart capacity | 窗口/引擎代理 |
|---|---:|---:|---:|---:|---:|---:|
| 1 | 约 280.0 MiB | 约 379–407 MB | 约 10.6 MB | 约 32.8 MiB | 约 35.8 MiB | 1 / 1 |
| 2 | 约 192.3 MiB | 约 404–438 MB | 约 10.6 MB | 约 30.7 MiB | 约 32.8 MiB | 1 / 1 |
| 3 | 约 298.1 MiB | 约 381–420 MB | 约 10.5 MB | 约 38.1 MiB | 约 40.3 MiB | 1 / 1 |

播放与全屏阶段的窗口/引擎代理数量为 2，播放器关闭后的最终空闲阶段均回到 1。三轮全屏、换片和关窗用例均输出 `Memory lifecycle checks: 2, passed=true`。Dart heap 在三轮最终空闲阶段没有呈单调增长，IOSurface 也没有随轮次累积。RSS 的轮次差异约为 192–298 MiB，Footprint 约为 379–438 MB，仍包含 Profile 运行时、Metal 资源池和 macOS 分配区保留，不能直接归因于业务引用。

本轮新增的应用内堆探针只在 `REELNEST_MEMORY_LIFECYCLE=true` 时执行，不改变正式运行路径。基于三轮结果，暂不追加播放器销毁、缓冲默认值或渲染后端改动。后续压力项保留更长时间和更多轮次的持续趋势验证。

## 第五轮 · 播放器缓冲与渲染

- [ ] **P0 播放器缓冲**。按实际读取方式区分本地、离线、挂载和网络视频。对照现有两档设置，验证首帧、拖动定位、快进回退、弱网恢复和连续播放。改变产品默认值或原版行为前须由用户确认。
- [ ] **P0 GPU 纹理**。追踪 4K 原尺寸到实际视口的重复分配，核查缩放、全屏、迷你窗、换片时的旧纹理与 VideoToolbox 解码表面释放。覆盖 10-bit、HDR 和暂停画面。

| 缓冲实验候选，单位 MiB | 前向 | 后向 |
|---|---:|---:|
| 现有默认档，90 秒 | 256 | 96 |
| 现有关闭内存缓冲档，20 秒 | 96 | 24 |
| 本地 SSD、已下载离线视频 | 32 | 8 |
| 本地机械硬盘 | 64 | 16 |
| SMB、NFS 挂载 | 128 | 32 |
| Emby 原画 | 192 | 64 |
| Emby 服务端转码 | 96 | 24 |
| FTP 等远程来源 | 128 | 32 |

## 第六轮 · macOS 原生回收

- [x] **P0 原生内存与窗口生命周期**。已完成一轮 Instruments Allocations、VM Tracker、`footprint`、`vmmap -stacks` 和 Profile Dart 堆交叉定位。当前未发现 ReelNest 自有业务对象的持久大块分配，保留量主要属于 Flutter/Dart VM、Impeller/Metal、AppKit、CoreVideo 和 media-kit-video。

- [ ] **P1 原生内存持续压力**。在相同 Release 条件下重复 30–100 轮窗口开关、换片和全屏，记录 60 秒稳定后的 Footprint、引擎数、mpv 核心数和 IOSurface。只有出现单调增长或业务对象持久栈，才继续改动生命周期代码。

## 第七轮 · 媒体库与后台任务

- [ ] **P1 大库常驻数据**。以 92,740 条索引为参照，检查查询字段、同片多份实例、首页推荐中间结果、剧集按需加载、拼音索引、跨来源集合、详情页退出及 Riverpod 无监听状态的释放。
- [ ] **P1 图片解码**。核查海报和背景图的实际显示尺寸、Retina 倍率、多尺寸副本、离屏解码、首页与详情共享、全局缓存和自有缓存重叠、播放期间活跃组件持图。
- [ ] **P2 数据库与后台任务**。检查 SQLite 页缓存、多窗连接、同步批次、事务、后台 Isolate、扫描、元数据匹配、图片与离线下载、定时器和订阅取消。音乐部分随音乐模块复核引擎、封面、队列、歌词、频谱及音视频切换。

## 第八轮 · 真实来源与持续压力测试

- [ ] **P1 Emby 远程播放**。覆盖 1080P、4K HEVC、HDR、服务端转码、切画质、换集、断线重试、切字幕及边播边下载，核查旧连接、分片、解码器、字幕文件、字体和队列释放。
- [ ] **P0 建立可重复的 Release 基线**。用相同设备、片源、构建模式和窗口条件重复采样。记录操作前、稳定期、峰值以及关窗后 5、15、60 秒的 RSS、Physical Footprint、Dart 堆、原生堆、GPU 与 IOSurface、引擎数、mpv 核心数、文件描述符和线程数。分别报告 RSS 与物理占用，并检查稳定后的增长趋势。

| 场景 | 建议测试量 |
|---|---|
| 空库、真实大库首页静置 | 各 30 分钟 |
| 首页连续滚动 | 10 分钟 |
| 搜索、详情进出、播放器开关、换片 | 各 100 次 |
| 本地 1080P、本地 4K、真实 Emby 连播 | 各 60 分钟 |
| 切换画质 | 30 次 |
| 主窗前后台切换、全屏与迷你窗切换 | 各 50 次 |

## 待校准的 macOS Release 目标

以下为排期讨论时的建议值，待 Release 实测后确定验收标准。

| 场景 | 建议 RSS 上限 |
|---|---:|
| 空白启动 | 150 MiB |
| 普通首页、大库首页、海报墙滚动 | 250、350、500 MiB |
| 首页后台静置 | 200 MiB |
| 本地 1080P、4K | 350、450 MiB |
| Emby 1080P、4K | 450、600 MiB |
| 关窗 30 秒后 | 250 MiB |
| 连续开关 100 次，稳定后增量 | 50 MiB |

复用期结束后目标为 0 个残留 mpv 核心。若专项完成后仍持续超出目标，再结合分配栈评估单引擎多窗口、原生播放器窗口配合 Flutter 控制界面、共享播放服务、跨窗口共享数据服务及播放器独立进程的收益与维护成本。
