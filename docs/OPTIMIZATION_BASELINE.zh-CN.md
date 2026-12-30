# ReelNest 核心优化 O0 基线

持续复测见[桌面性能基准](PERFORMANCE_BASELINE.zh-CN.md)，其中保留各阶段的运行条件、原始结果与未验证项。

采集时间：2026-12-21

范围：内存占用、HTTPS 请求、构建体积

说明：本次先盘点代码、资源和已有可引用的 Release 记录。内存进程采样需要在固定 Release 和媒体条件下重新运行，当前文档明确区分历史记录与本次盘点。

## 1. 工程规模

| 指标 | 当前值 | 采集方式 |
|---|---:|---|
| `apps/client/lib` Dart 文件 | 438 个 | `find apps/client/lib -name '*.dart'` |
| `apps/client/lib` 生产代码 | 107,667 行 | `wc -l` |
| `apps/client/lib` 磁盘大小 | 4.5 MB | `du -sh` |
| `apps/client/assets` 磁盘大小 | 1.3 MB | `du -sh` |
| 直接运行时依赖 | 25 个，不含 Flutter SDK | `pubspec.yaml` |

初始资源盘点中最大文件是 `assets/branding/reelnest_logo.png`，约 1.2 MB。随后已将应用内品牌图等比缩放到 512×512，当前文件为 317,678 bytes。Emby 和 Plex 品牌资源合计约 20 KB，资源目录没有发现测试媒体或文档文件。

## 2. 内存基线

### 已有可引用记录

| 场景 | 记录 |
|---|---|
| macOS Profile 连续 30 轮本地/回环 Emby 换源 | 最高关窗 RSS 从 641 MiB 降至 370 MiB |
| 本地 4K HEVC，默认缓冲，关窗 16 秒后 | 528 MiB、383 MiB 两次记录 |
| 本地 4K HEVC，关闭缓冲对照组 | 268 MiB |
| 播放器引擎残留 | 前四轮记录为 0 个 mpv 核心 |

### 本次 O0 状态

本次没有重新启动播放器进程，因此没有生成新的 RSS、Physical Footprint、Dart 堆、原生堆、GPU/IOSurface、线程、文件描述符或 mpv 核心采样。上表作为历史对照，下一步必须在同一 macOS Release、同一片源和同一窗口条件下重新采集。

### 首批采样任务

1. 空库、92,740 条大库首页静置和连续滚动
2. 本地 1080P、本地 4K、Emby 1080P 和 Emby 4K 各 10 分钟短基线
3. 播放器开关、换片、全屏和迷你窗各 30 次
4. 采集 RSS、Physical Footprint、Dart/原生堆、GPU/IOSurface、线程、文件描述符、引擎数和 mpv 核心数

### O1-MEM 首轮结果（2026-12-20）

- macOS Release 测试入口运行 60 秒默认缓冲和关闭缓冲两轮，均为 `Release checks: 3, passed=true`。
- 默认缓冲测试入口 RSS 基线 344.7 MiB，关闭缓冲为 199.0 MiB。首次播放采样分别为 118.2 MiB 和 218.5 MiB，播放器关闭后分别为 94.4 MiB 和 93.0 MiB，空闲 16 秒后分别为 54.0 MiB 和 31.5 MiB。
- 外部 `ps` 全程峰值分别为 380.3 MiB 和 421.8 MiB。默认缓冲 20–50 秒平均约 104.8 MiB，关闭缓冲约 167.6 MiB。
- 两轮均完成隐藏、恢复、checkpoint、关窗和窗口移除。纹理日志出现 160×90 与 1120×630 两档尺寸，首轮记录当时尚未直接采样 GPU/IOSurface。
- O1-MEM 补采已建立原生占用口径。Release 播放阶段 Footprint 约 525–575 MB、IOSurface 约 72–75 MB，播放器关闭后 IOSurface 降到约 4–10 MB。最终空闲 60 秒 RSS 约 71 MiB，Footprint 约 341 MB。Profile VM Service 的 Dart 堆播放期约 126 MiB，关闭后约 32–43 MiB。Release 没有 VM Service，Dart 堆数据来自同条件 Profile，只用于趋势判断。
- 单轮对照显示启动和稳定阶段的内存曲线不同，暂不改变默认值。Instruments/VM Tracker 分配栈定位已补齐，下一步是重复 3 轮验证趋势并观察 60 秒稳定后的增量。
- O1-MEM Instruments/VM Tracker 分配栈已完成。Allocations Statistics 中持久 Heap/Anonymous VM 约 157.6 MB，持久 IOAccelerator 约 100.6 MB，IOSurface 约 10.6 MB。`vmmap -stacks` 将主要 `VM_ALLOCATE` 归因于 Dart VM isolate/page space、消息序列化、FFI 回调和 Flutter Engine 窗口启动。`MALLOC_SMALL` 主要来自 AppKit 窗口初始化、Flutter/Impeller、Metal 和 CoreGraphics。视频表面栈来自 media-kit-video 的 `CVPixelBufferCreate`/`IOSurfaceCreate`。未发现 ReelNest 自有业务对象占据主要持久分配，因此本轮不再修改播放器生命周期或默认缓冲。
- O1-MEM 三轮固定条件复测已完成。三轮 Profile 均通过 `Memory lifecycle checks: 2, passed=true`。最终空闲 60 秒的 RSS 分别约 280.0、192.3、298.1 MiB，Footprint 稳定区间分别约 379–407、404–438、381–420 MB，IOSurface 均约 10.5–10.6 MB。应用内 Dart heap 分别约 32.8、30.7、38.1 MiB，窗口/引擎代理数量均回到 1。三轮没有出现 Dart heap 或 IOSurface 单调增长。

## 3. HTTPS 请求基线

### HttpClient 入口

当前发现 **10 个 Dart 文件、13 个 `HttpClient` 构造或工厂入口**。

| 模块 | 文件 | 当前形态 |
|---|---|---|
| Emby | `api/emby/emby_client.dart` | 来源客户端持有一个 `HttpClient` |
| Plex | `api/plex/plex_client.dart` | 账号请求和下载通道各一个客户端 |
| TMDB | `features/metadata/data/tmdb_client.dart` | 工厂注入，调用路径创建客户端 |
| Trakt | `features/trakt/data/trakt_client.dart` | 客户端构造时创建 |
| 音乐资料 | `features/music/data/music_lookup_client.dart` | 工厂加两个按调用创建路径 |
| 更新检查 | `features/updates/data/github_release_client.dart` | 客户端构造时创建 |
| 在线字幕 | `features/playback/data/online_subtitle_service.dart` | 请求时创建 |
| URL 健康检查 | `features/sources/application/url_video_health_monitor.dart` | 工厂注入，按检查创建 |
| URL 下载 | `features/sources/data/url_video_download.dart` | 下载任务创建并在结束时关闭 |
| 预览抽帧 | `player/mpv_video_frame_preview.dart` | 请求时创建 |

### 当前网络保护

- Emby 已有来源级连接、响应大小限制、Range 校验、取消和重定向处理。
- Plex 已区分账号请求和下载请求。
- 远程下载已有 If-Range、ETag 和分块读取路径。
- 各模块的超时、重试、User-Agent、连接复用和缓存策略还没有统一入口。

### 首批网络采样任务

1. 为 Emby、TMDB、Trakt、音乐资料和在线字幕记录连续请求的连接数、请求数和响应字节数。
2. 区分新建 TLS 连接、复用连接、304、取消、401、429/503 和超限响应。
3. 核对每个来源的凭据范围、重定向目标和客户端关闭时机。
4. 以来源级 `RemoteHttpClientFactory` 作为第一批重构边界，保留测试注入能力。

### O1-HTTP 第一轮结果（2026-12-20）

- 已完成来源级 HTTPS 客户端静态盘点，明确区分来源级客户端、任务级客户端和短生命周期探针。
- TMDB 已从每次请求创建并关闭客户端改为 `TmdbClient` 实例级复用。provider 销毁时关闭连接池，取消和超时只中止当前请求。
- 音乐资料与封面已改为生产客户端实例级复用。不同公开服务仍按 URL 白名单校验，不共享认证头，也没有新增自动重试。
- TMDB 与音乐定向回归共 32 项通过，定向静态分析无问题。新测试分别确认连续请求只创建一个 `HttpClient`。
- 本轮未改变 Emby、Plex、Trakt、字幕、URL 探针、URL 下载或 mpv 抽帧的生命周期。它们分别保留来源级、下载任务级或短探针级边界，避免签名 URL、视频流或认证状态被长期持有。
- 本轮尚未采集真实 TLS 握手次数、连接复用率、DNS/首字节时间或 304 命中率。这些指标列入 O2-HTTP 的可观测性与条件请求评估。

### O2-HTTP 可观测性与条件请求结果（2026-12-20）

- 新增进程内聚合网络观测，覆盖请求/响应、状态码、响应字节、连接端点变化、连接复用、HTTPS 新连接握手近似值、连接/响应头/首字节耗时、重试、取消、超时、TLS/Socket、解析和 HTTP 4xx/5xx 分类。
- loopback 真实 TCP 回归中连续两次请求记录为 1 次新连接、1 次复用，阶段耗时和字节数均有值。
- GitHub 更新检查已接入 ETag、Last-Modified、If-None-Match、If-Modified-Since 和 304 缓存复用。缓存只在当前客户端进程内有效。
- Emby 与 Plex API 已接入相同的来源级观测，Plex 下载客户端仍保持独立。
- 包含 Emby/Plex 和受控诊断入口的本轮 O2-HTTP 定向回归共 74 项通过，涉及文件静态分析通过。
- Dart `HttpClient` 没有 TLS 握手事件回调，因此当前 TLS 数字是按 HTTPS 新连接端点估算。尚未用 Instruments、代理或系统 packet trace 取得公网 TLS 握手真值。
- 公网 HTTPS 实机采样已完成。GitHub 同进程两次请求第一次 TCP/TLS/首字节/总计约 16/1,358/1,728/1,729 ms，第二次 TCP/TLS 为 0 ms、总计约 357 ms，并观察到 TLS 1.3 与连接复用。MusicBrainz 同进程两次请求也复用连接，但服务端当时两次均返回 503，已按失败记录，不宣称服务可用。
- 真实 Emby HTTPS 实机采样已完成。认证后的 `Views` 连续三次请求均为 200，第一次 TLS 约 360 ms，后两次 TLS 为 0、总计约 198–212 ms。独立 `Items` 请求重新建立 TLS，约 394 ms。服务端 TLS 1.3、证书校验通过。Emby 响应没有 HTTP ETag/Last-Modified，JSON 内的媒体条目 `Etag` 未用于条件请求。首轮出现一次临时 `SSL_ERROR_SYSCALL`，重试恢复。客户端主动超时后重新连接成功，但没有把它写成服务端断线自动重试通过。
- Emby loopback 断线注入已覆盖幂等 GET 自动恢复、退避期间取消和认证 POST 不重试。真实公网服务端断线尚未注入，不能把本地 socket 结果写成公网自动恢复结论。

## 4. 构建体积基线

### 已有 Release 记录

| 平台 | 产物 | 记录值 | 状态 |
|---|---|---:|---|
| macOS | 通用 Release `.app` | 129.70 MB（129,698,258 bytes） | 当前提交已生成 105 文件清单，universal arm64+x86_64 |
| macOS | arm64 ZIP | 28.56 MB | 已有解压、签名和架构检查 |
| macOS | x86_64 ZIP | 30.27 MB | 已有解压、签名和架构检查 |
| Windows | 便携 ZIP | 37,917,144 字节 | 历史 Windows Release 记录 |
| Linux | Release 归档 | 暂无 | 当前工作区没有 Linux Release 产物，等待 Linux CI 产物 |

macOS 当前提交已生成并保存文件级清单，Windows 记录来自历史便携发布批次，Linux 没有可引用归档。Linux 体积和文件组成不能由 macOS 或 Windows 推算。

### 文件和依赖盘点

- `apps/client/lib` 约 4.5 MB 源码，`assets` 约 1.3 MB。
- 运行时直接依赖 25 个，不含 Flutter SDK。
- 体积重点候选是 Flutter AOT、Flutter 引擎、media_kit/libmpv、FFmpeg、平台插件和品牌资源。
- 依赖裁剪和媒体运行库裁剪必须先经过媒体格式、字幕、HDR、外部来源和离线播放矩阵确认。

### 首批体积任务

1. 从同一提交生成 macOS 通用/单架构、Windows 和 Linux 文件级清单。
2. 对每个归档标出最大文件、二进制架构、插件和资源占比。
3. 检查测试媒体、文档、重复图片和未引用资源是否进入 Release。
4. 先做资源和归档层面的低风险压缩，再评估依赖与 FFmpeg/libmpv 裁剪。

### O1-SIZE 基线盘点（2026-12-21）

- 当前提交已生成 macOS Release 文件级清单。Windows 使用最近可引用的历史归档记录，Linux 没有可引用归档，不能把其他平台大小推算为 Linux。
- 新增 `scripts/size_manifest.py`，目录模式默认排除 `build`、`.dart_tool`、`Pods`、`ephemeral`、`DerivedData` 和 `xcuserdata`。对当前 `apps/client` 运行后得到 840 个源文件、10,564,912 bytes，分类汇总为 assets 3,593,114 bytes、source 5,954,968 bytes、runtime-data 601,033 bytes、other 415,797 bytes。该数字是源码工程清单，不是发布包大小。
- 源码清单最大文件是 `assets/branding/reelnest_logo.png` 和 macOS AppIcon 的 1024px PNG。它们仍需核对显示质量、引用关系和平台打包行为后才能评估压缩。
- 三平台包记录已集中到[O1-SIZE 体积与文件清单](modules/system/SIZE_OPTIMIZATION.zh-CN.md)。macOS 最大二进制、解压大小和架构已补齐，Windows/Linux 待同一提交的 Release 产物后补齐。

## 5. O0 后的优化顺序

| 批次 | 工作 | 目标 |
|---|---|---|
| O1-MEM | 播放器缓冲、GPU 表面和窗口生命周期采样 | 找到 4K/换片/关窗的主要常驻分配 |
| O1-HTTP | 来源级客户端工厂和连接复用基线 | 减少重复 TLS、重复请求和连接泄漏 |
| O1-SIZE | 三平台文件级体积清单 | 确定最大文件和安全裁剪范围 |
| O2-MEM | 首页、大库、图片和后台任务释放 | 控制大库常驻对象和离屏图片 |
| O2-HTTP | ETag、304、取消、幂等重试和安全边界 | 减少无效请求并保持来源隔离 |
| O2-SIZE | 资源清理、重复依赖分析和归档优化 | 在功能矩阵通过后降低体积 |

## 6. 当前下一步

O1-MEM、O1-HTTP 和 O2-HTTP 已完成。O2-HTTP 已覆盖连接观测、条件请求、幂等重试、取消、超时、TLS、5xx 和重试耗尽边界。下一步转入 O1-SIZE 的三平台文件级清单，继续保持不改变产品默认值、网络协议和媒体运行库的约束。
