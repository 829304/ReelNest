# O1-SIZE 三平台构建体积与文件清单基线

状态：O1-SIZE 三平台 Release 清单、发布包白名单和 runner 启动冒烟已完成；真实目标机安装验收仍待后续

采集时间：2026-12-21

## 盘点口径

- 本轮只生成清单和基线，不裁剪发布内容，也不删除依赖。
- 已有产物使用历史发布记录中的大小和校验信息。没有留在工作区的产物不重新推算文件明细。
- 新增 [`scripts/size_manifest.py`](../../../scripts/size_manifest.py)，可以对目录、ZIP 或 tar.gz 生成相同格式的 JSON 文件清单。它只记录相对路径、字节数和粗分类，不读取用户数据、凭据或媒体正文。
- 目录模式默认排除 `build`、`.dart_tool`、`Pods`、`ephemeral`、`DerivedData` 和 `xcuserdata`，避免把 SDK、CocoaPods 和构建中间物计入产品基线。
- Windows、Linux 和 macOS 已取得同一 CI 提交的 Release 归档。归档级结果、文件清单和启动报告分别记录在本文件及验收矩阵中。

## 三平台包大小

| 平台 | 产物 | 归档大小 | 解压大小 | 架构 | 证据状态 |
|---|---|---:|---:|---|---|
| macOS | 通用 `ReelNest.app`（CI 内部验证） | — | 129.70 MB | arm64 + x86_64 | 不作为发布包，仅用于构建和兼容性验证 |
| macOS | arm64 ZIP（CI） | 27,958,991 bytes（约 26.66 MiB） | 65,752,946 bytes | arm64 | CI 架构清单、签名和发布包校验通过 |
| macOS | x86_64 ZIP（CI） | 29,280,403 bytes（约 27.92 MiB） | 67,321,506 bytes | x86_64 | CI 架构清单、签名和发布包校验通过 |
| Windows | CI 便携 ZIP（Deflate-9） | 133,158,254 bytes（约 127.01 MiB） | 332,622,392 bytes（解压） | x86_64 | 相比品牌图基线减少 10,186,117 bytes，白名单、SHA-256、7 秒启动冒烟通过 |
| Linux | CI Release tar.gz | 16,880,177 bytes（约 16.10 MiB） | 39,399,575 bytes（解压） | x86_64 | 白名单、SHA-256、Xvfb 7 秒启动冒烟通过 |
| macOS | CI Release tar.gz（内部验证） | 54,500,868 bytes（约 51.98 MiB） | 130,261,807 bytes（解压） | universal arm64+x86_64 | 仅用于 CI 验证，不作为发布包 |

Windows ZIP SHA-256 为 `1b44ca9eada3a5d80006151020642a9765c2422e132119708a4ca2f4f0b22452`。Deflate-9 相比 512px 品牌图基线再减少 9,275,611 bytes，相比原始基线共减少 10,186,117 bytes。Linux tar.gz SHA-256 为 `42733f5ec3addf56c8562e3489c4e0743f2a0cade4d4f4e0ac6e968e11ea23b6`。macOS tar.gz SHA-256 为 `89772c19dbf4ed34548b39dbadc255f73f49027ed6058ad5d7380cf0549c7b09`。Windows 和 Linux 的解压大小来自清单的 `totalBytes`，macOS 的解压大小同样来自 CI 清单。历史本机单架构 ZIP 仍保留在下方，不能与本轮通用 CI 归档混用。

## 当前提交的 macOS Release 清单

本机使用 Flutter 3.47.6 生成当前工作区的 macOS Release。`ReelNest.app` 的文件级清单已保存为[`macos-release-2026-12-21.json`](size-manifests/macos-release-2026-12-21.json)。目录清单默认只统计普通文件，不重复计算符号链接。

| 指标 | 结果 |
|---|---:|
| 普通文件数 | 105 |
| 解压后普通文件总大小 | 129,698,258 bytes（129.70 MB） |
| 架构 | Mach-O universal，包含 arm64 和 x86_64 |
| 最大文件 | `Contents/Frameworks/App.framework/Versions/A/App`，32,325,712 bytes |
| 第二大文件 | `Contents/Frameworks/FlutterMacOS.framework/Versions/A/FlutterMacOS`，30,035,744 bytes |
| 第三大文件 | `Contents/Frameworks/Avcodec.framework/Versions/A/Avcodec`，14,934,272 bytes |

当前 macOS 清单的类别汇总为 native 123,574,944 bytes、other 4,235,932 bytes、assets 1,740,356 bytes、runtime-data 147,026 bytes。`native` 包含 Flutter、media-kit、FFmpeg/libmpv、SQLite 和其他平台框架。

本机另生成了一个临时 tar.gz 作为压缩参考，归档大小 54,088,554 bytes，归档内普通文件解压合计 129,752,537 bytes。它不是 CI 正式包，不能替代发布脚本产生的 macOS 归档。

## 当前提交的单架构分发结果

`scripts/macos-release.py --offline --repair-adhoc --package arm64 x86_64` 已完成当前提交的单架构打包。每个 ZIP 都经过架构检查、签名/权限检查、发布包白名单检查，并输出对应 JSON 清单。

| 架构 | ZIP 大小 | 解压后普通文件大小 | 文件数 | 最大文件 | SHA-256 |
|---|---:|---:|---:|---|---|
| arm64 | 28,575,330 bytes（28.58 MB） | 66,226,642 bytes | 105 | `App.framework/App`，15,843,408 bytes | `578075486dbc7fefaa53e4729ccc004ab6cd2c1a7faecbeb23a832ca9bfb3f9a` |
| x86_64 | 30,287,642 bytes（30.29 MB） | 68,232,370 bytes | 105 | `App.framework/App`，16,460,208 bytes | `50d14d1aeab409bc5ffb08a6cbe4ea0de6fca5fbc6409627cecd9c6e8d0f4766` |

清单文件为[`macos-arm64-2026-12-21.json`](size-manifests/macos-arm64-2026-12-21.json)和[`macos-x86_64-2026-12-21.json`](size-manifests/macos-x86_64-2026-12-21.json)。单架构 ZIP 相比通用应用目录显著降低下载体积，用户端只接收目标架构的一套 Flutter、FFmpeg 和 libmpv 二进制。

## 发布包白名单

- macOS 打包前后均检查 `userdata`、`credentials`、`cache`、`temp`、`log`、`.dart_tool`、`Pods`、`ephemeral`、`DerivedData`、`xcuserdata`、SQLite sidecar、PDB 和其他调试文件。
- macOS 拒绝指向应用包外的符号链接，确保 ZIP 不携带路径逃逸内容。
- Windows 继续使用 `package-windows.ps1` 的 `reelnest.exe`、DLL 和 `data/` 白名单，并排除用户数据、缓存、凭据、调试文件和构建中间物。
- Linux 继续使用 `package-linux.py` 的 `reelnest`、`data/app.so` 和路径安全检查，并排除用户数据、缓存、凭据、调试文件和构建中间物。

## CI Release 文件级清单

本轮 GitHub Actions `Platform builds` run `50997261309` 产物来自提交 `4196811`，Windows、Linux 和 macOS job 均成功。Windows 最新清单为 [`windows-ci-2026-12-22-deflate9.json`](size-manifests/windows-ci-2026-12-22-deflate9.json)，macOS 分架构清单为 [`macos-ci-arm64-2026-12-22.json`](size-manifests/macos-ci-arm64-2026-12-22.json) 和 [`macos-ci-x86_64-2026-12-22.json`](size-manifests/macos-ci-x86_64-2026-12-22.json)。

Windows 共 50 个文件，归档 133,158,254 bytes，解压后 332,622,392 bytes，最大文件是 `libmpv-2.dll`（103,630,336 bytes），其次是 `data/tools/avcodec-62.dll`（93,527,552 bytes）和 `data/tools/avfilter-11.dll`（32,129,536 bytes）。Linux 共 30 个文件，解压后 39,399,575 bytes，最大文件是 `lib/libflutter_linux_gtk.so`（17,218,152 bytes）和 `lib/libapp.so`（16,499,592 bytes）。macOS 通用包共 105 个文件，解压后 130,261,807 bytes，最大文件是 `App.framework/App`（32,434,768 bytes）和 `FlutterMacOS.framework/FlutterMacOS`（30,121,120 bytes）。CI 分架构包分别为 arm64 65,752,946 bytes 和 x86_64 67,321,506 bytes。

Windows runner 启动报告确认隐藏窗口响应、观察 7 秒后正常退出，退出码为 0。Deflate-9 没有改变文件数量和核心运行库，仅改变 ZIP 压缩方式。Linux runner 通过 Xvfb 解压启动，观察 7 秒后正常退出，退出码为 0。macOS verification 报告确认 25 个 Mach-O 均包含 arm64 和 x86_64，签名检查和发布包白名单通过。上述是 CI runner 证据，不能替代真实 Windows/Linux/macOS 目标机的人工安装、升级和硬件兼容性验收。

## 低风险裁剪候选初筛（2026-12-21）

对三平台 CI 清单做了只读分类检查，当前没有可以直接删除的运行时文件。

- Windows 最大文件是 `libmpv-2.dll`、FFmpeg 解码/滤镜 DLL 和 Flutter 引擎，它们分别承载播放器、媒体格式和桌面运行时能力，不能以体积为理由删除。
- `vk_swiftshader.dll`、Vulkan/ANGLE 运行库属于图形后备路径。除非以后明确放弃软件渲染兼容，否则保留。
- `hls1.4.10.js` 由 media_kit 的 HLS 资源带入，不能按“网页脚本”误删。`NOTICES.Z` 属于运行时许可说明，也不能删除。
- Windows/Linux 都包含品牌 PNG。已将应用内使用的 1024×1024 源图等比缩放为 512×512，文件从 1,289,387 bytes 降至 317,678 bytes。品牌位当前最大显示尺寸为 74 logical pixels，512px 仍覆盖高 DPI 显示。应用图标资源没有改动。
- Flutter shader、Material Icons 和 `data/reelnest.png` 目前没有足够证据证明是重复文件。它们可能分别服务于 Flutter 渲染、Material 组件和原生窗口图标，暂不删除。
- macOS 通用包的主要体积来自双架构原生二进制。单架构 ZIP 已经完成，继续减少体积需要改分发策略或重编译原生媒体库，不能通过白名单清理安全获得。

因此 O1-SIZE 已完成品牌图、Windows 压缩和 macOS 分架构产物优化。正式发布不包含 macOS 通用包，也不裁剪 FFmpeg、libmpv、字幕、HDR、HLS 或图形后备能力。任何资源变更都需要三平台重新生成清单、哈希和启动冒烟后才能接受。当前清单中的旧体积仅作为变更前基线。

## 原生媒体运行库深度审计（2026-12-22）

### Windows

Windows Release 解压后 332,622,392 bytes。主要体积集中在以下运行时：

| 组件 | 大小 | 结论 |
|---|---:|---|
| `libmpv-2.dll` | 103,630,336 bytes | 播放器核心，当前为固定哈希的 LGPL 预编译 DLL，已移除 media_kit 包中的重复 DLL、头文件和导入库 |
| `avcodec-62.dll` | 93,527,552 bytes | FFmpeg 编解码器，播放器和音乐标签写回需要 |
| `avfilter-11.dll` | 32,129,536 bytes | 播放器滤镜、字幕/画面处理和音乐标签写回需要 |
| `avformat-62.dll` | 19,948,032 bytes | 视频、音频和封装格式读写需要 |
| `swscale-9.dll` | 12,972,032 bytes | 视频色彩/缩放路径需要 |
| `avdevice-62.dll` | 4,950,016 bytes | 被随附 `ffmpeg.exe` 的 PE 导入表直接引用，不能只从发布包删除 |
| `avutil-60.dll`、`swresample-6.dll`、`ffmpeg.exe` | 4,053,456 bytes | FFmpeg 基础库、音频重采样和标签写回命令入口 |

对 CI Release 中的 `ffmpeg.exe` PE 导入表做了静态检查，它直接导入 `avcodec-62.dll`、`avdevice-62.dll`、`avfilter-11.dll`、`avformat-62.dll`、`avutil-60.dll`、`swresample-6.dll` 和 `swscale-9.dll`。因此当前不能用白名单删除其中任何一个 DLL。`ffmpeg_runtime.cmake` 已只解包这 8 个文件和许可文件，没有把 FFmpeg 开发头文件、静态库或文档带进包。

`libmpv-2.dll` 的构建替换保留了 SHA-256 校验，当前固定文件约 103.6 MB。对现有 DLL 做压缩、剥离或替换都会改变校验，且可能破坏硬解、HDR、字幕、滤镜或纹理路径。安全的进一步缩减只能作为独立的原生媒体构建项目，使用与当前格式矩阵一致的定制 mpv/FFmpeg 配置，完成全量视频、音乐、字幕、HDR、截图和多窗口回归后再替换。

### macOS

当前通用包解压后约 130.3 MB，主要原生二进制均同时包含 arm64 和 x86_64。最新 CI 单架构发布结果为 arm64 ZIP 27.96 MB、x86_64 ZIP 29.28 MB，已经证明按架构分发可以把下载体积降低约 46%–49%，同时保留完整运行库和功能。继续保留一个通用包不会有同等安全的文件级裁剪空间。

macOS 的 `App.framework`、`FlutterMacOS.framework`、`Avcodec.framework`、`Harfbuzz.framework` 和 `Mpv.framework` 均属于运行时或媒体能力。`Harfbuzz` 与字幕/字体渲染相关，`Avcodec` 与 `Mpv` 不能按“最大文件”直接删除。现阶段发布策略固定为只提供 arm64 与 x86_64 包，通用包仅用于 CI 内部验证，不进入发布目录。真正减少通用包解压体积需要重编译原生媒体框架，风险高于按架构分发。

### 总体决策

- 已完成且已验收：品牌资源缩放、Windows ZIP Deflate-9、发布包白名单和 macOS arm64/x86_64 分架构 ZIP。
- 当前不做：删除 FFmpeg DLL、删除 libmpv、删除 Swift/Flutter 图形后备库、压缩二进制后直接覆盖、把 FFmpeg 改成首次联网下载。
- 下一步若继续优化，优先做 macOS arm64/x86_64 分架构 CI 产物和发布说明。定制 libmpv/FFmpeg 属于独立原生构建项目，不与普通发布清理混做。

## 当前工作区源文件清单

| 范围 | 文件数 | 字节数 | 说明 |
|---|---:|---:|---|
| `apps/client/lib` | 439 Dart 文件 | 3.52 MiB | 108,256 行生产代码 |
| `apps/client/assets` | 4 文件 | 1.25 MiB | 没有测试媒体或文档资源进入资产目录 |
| `apps/client/macos` | 88 文件 | 2.04 MiB | 平台源码和工程配置，不等于 Release 二进制 |
| `apps/client/windows` | 23 文件 | 0.22 MiB | 平台源码和工程配置，不等于 Release 二进制 |
| `apps/client/linux` | 12 文件 | 0.42 MiB | 平台源码和工程配置，不等于 Release 二进制 |

当前资产明细如下。

| 资源 | 字节数 |
|---|---:|
| `assets/branding/reelnest_logo.png` | 317,678 |
| `assets/brands/plex.png` | 15,398 |
| `assets/brands/emby.png` | 2,448 |
| `assets/brands/README.md` | 1,051 |

`pubspec.yaml` 当前有 26 个依赖条目，其中 2 个是 Flutter SDK 依赖，24 个是包依赖。依赖仍需结合平台插件注册和媒体格式矩阵分析，当前不做删除判断。

## 统一文件清单命令

检查源码和资产。

```bash
python3 scripts/size_manifest.py \
  --root apps/client \
  --output /private/tmp/reelnest-client-size.json
```

检查现有 Release 目录或归档。

```bash
python3 scripts/size_manifest.py \
  --root apps/client/build/macos/Build/Products/Release/ReelNest.app

python3 scripts/size_manifest.py \
  --archive apps/client/build/reelnest-windows-x64.zip

python3 scripts/size_manifest.py \
  --archive apps/client/build/reelnest-linux-x64.tar.gz
```

清单中的 `categoryBytes` 用于区分 `executable`、`native`、`runtime-data`、`assets`、`source` 和 `other`。拿到三端同一提交的产物后，将把最大文件、解压大小、归档大小、架构和类别占比补入本文件。

## 当前结论与下一步

1. 品牌 PNG 已完成低风险等比缩放，当前为 317,678 bytes。启动图标没有改动，待三平台 CI 重新生成清单并完成启动冒烟后确认最终收益。
2. 运行时体积主要预计来自 Flutter AOT、Flutter 引擎、media_kit/libmpv、FFmpeg 和平台插件。源码与资源大小不能代表最终包占用。
3. 三平台同一 CI 提交的 Release 清单、哈希和 runner 启动冒烟已经完成，下一步可以基于最大文件评估低风险压缩候选。
4. 继续检查测试文件、文档、重复资源和未引用资源是否进入包。确认不会影响媒体格式、字幕、HDR、来源连接和原版行为后，再决定是否裁剪，暂不删除编解码器或外部来源能力。
