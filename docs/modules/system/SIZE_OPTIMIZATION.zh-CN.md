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
| macOS | 通用 `ReelNest.app` | — | 129.70 MB | arm64 + x86_64 | 当前提交已生成清单，另有签名和隔离启动历史记录 |
| macOS | arm64 ZIP | 28.56 MB | 66,226,642 bytes | arm64 | 已解压、验签和架构检查，SHA-256 见验收矩阵 |
| macOS | x86_64 ZIP | 30.27 MB | 68,232,370 bytes | x86_64 | 已解压、验签和架构检查，SHA-256 见验收矩阵 |
| Windows | CI 便携 ZIP（512px 品牌图） | 142,433,865 bytes（约 135.91 MiB） | 332,622,392 bytes（解压） | x86_64 | 相比旧包减少 910,506 bytes，白名单、SHA-256、7 秒启动冒烟通过 |
| Linux | CI Release tar.gz | 16,880,177 bytes（约 16.10 MiB） | 39,399,575 bytes（解压） | x86_64 | 白名单、SHA-256、Xvfb 7 秒启动冒烟通过 |
| macOS | CI Release tar.gz | 54,500,868 bytes（约 51.98 MiB） | 130,261,807 bytes（解压） | universal arm64+x86_64 | 白名单、签名/架构检查、7 秒启动冒烟通过 |

Windows ZIP SHA-256 为 `e0ca9963ba7a257f68e5fe229583a6992a1ada82192ebd5772e02dc9d2876806`。旧包 SHA-256 为 `a6cd7690be67e2b6765db2f8ce277b1add6177d61f6b867c7e0eae5d5713c6d9`，用于计算本轮减量。Linux tar.gz SHA-256 为 `42733f5ec3addf56c8562e3489c4e0743f2a0cade4d4f4e0ac6e968e11ea23b6`。macOS tar.gz SHA-256 为 `89772c19dbf4ed34548b39dbadc255f73f49027ed6058ad5d7380cf0549c7b09`。Windows 和 Linux 的解压大小来自清单的 `totalBytes`，macOS 的解压大小同样来自 CI 清单。历史本机单架构 ZIP 仍保留在下方，不能与本轮通用 CI 归档混用。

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

本轮 GitHub Actions `Platform builds` run `50796951922` 产物来自提交 `3109405`，`Client checks` run `50796951830` 同样成功。品牌图变更对应的 Windows 清单为 [`windows-ci-2026-12-21-logo512.json`](size-manifests/windows-ci-2026-12-21-logo512.json)，基线清单仍保留为 [`windows-ci-2026-12-21.json`](size-manifests/windows-ci-2026-12-21.json)。Linux 和 macOS 清单沿用同一轮构建结果。

Windows 共 50 个文件，解压后 332,622,392 bytes，最大文件是 `libmpv-2.dll`（103,630,336 bytes），其次是 `data/tools/avcodec-62.dll`（93,527,552 bytes）和 `data/tools/avfilter-11.dll`（32,129,536 bytes）。Linux 共 30 个文件，解压后 39,399,575 bytes，最大文件是 `lib/libflutter_linux_gtk.so`（17,218,152 bytes）和 `lib/libapp.so`（16,499,592 bytes）。macOS 共 105 个文件，解压后 130,261,807 bytes，最大文件是 `App.framework/App`（32,434,768 bytes）和 `FlutterMacOS.framework/FlutterMacOS`（30,121,120 bytes）。

Windows runner 启动报告确认隐藏窗口响应、观察 7 秒后正常退出，退出码为 0。品牌图变更没有改变文件数量和核心运行库，实际压缩包减少 910,506 bytes。Linux runner 通过 Xvfb 解压启动，观察 7 秒后正常退出，退出码为 0。macOS verification 报告确认 25 个 Mach-O 均包含 arm64 和 x86_64，签名检查和发布包白名单通过。上述是 CI runner 证据，不能替代真实 Windows/Linux/macOS 目标机的人工安装、升级和硬件兼容性验收。

## 低风险裁剪候选初筛（2026-12-21）

对三平台 CI 清单做了只读分类检查，当前没有可以直接删除的运行时文件。

- Windows 最大文件是 `libmpv-2.dll`、FFmpeg 解码/滤镜 DLL 和 Flutter 引擎，它们分别承载播放器、媒体格式和桌面运行时能力，不能以体积为理由删除。
- `vk_swiftshader.dll`、Vulkan/ANGLE 运行库属于图形后备路径。除非以后明确放弃软件渲染兼容，否则保留。
- `hls1.4.10.js` 由 media_kit 的 HLS 资源带入，不能按“网页脚本”误删。`NOTICES.Z` 属于运行时许可说明，也不能删除。
- Windows/Linux 都包含品牌 PNG。已将应用内使用的 1024×1024 源图等比缩放为 512×512，文件从 1,289,387 bytes 降至 317,678 bytes。品牌位当前最大显示尺寸为 74 logical pixels，512px 仍覆盖高 DPI 显示。应用图标资源没有改动。
- Flutter shader、Material Icons 和 `data/reelnest.png` 目前没有足够证据证明是重复文件。它们可能分别服务于 Flutter 渲染、Material 组件和原生窗口图标，暂不删除。
- macOS 通用包的主要体积来自双架构原生二进制。单架构 ZIP 已经完成，继续减少体积需要改分发策略或重编译原生媒体库，不能通过白名单清理安全获得。

因此 O1-SIZE 下一步只评估品牌 PNG 的无损重导出和按架构分发，不裁剪 FFmpeg、libmpv、字幕、HDR、HLS 或图形后备能力。任何资源变更都需要三平台重新生成清单、哈希和启动冒烟后才能接受。当前清单中的旧体积仅作为变更前基线。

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
