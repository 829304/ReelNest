# O1-SIZE 三平台构建体积与文件清单基线

状态：O1-SIZE 第一批已完成单架构分发和 macOS 发布包白名单，Windows/Linux 等待 Release 产物

采集时间：2026-12-21

## 盘点口径

- 本轮只生成清单和基线，不裁剪发布内容，也不删除依赖。
- 已有产物使用历史发布记录中的大小和校验信息。没有留在工作区的产物不重新推算文件明细。
- 新增 [`scripts/size_manifest.py`](../../../scripts/size_manifest.py)，可以对目录、ZIP 或 tar.gz 生成相同格式的 JSON 文件清单。它只记录相对路径、字节数和粗分类，不读取用户数据、凭据或媒体正文。
- 目录模式默认排除 `build`、`.dart_tool`、`Pods`、`ephemeral`、`DerivedData` 和 `xcuserdata`，避免把 SDK、CocoaPods 和构建中间物计入产品基线。
- Linux 没有可引用的原生 Release 归档，因此记录为待构建，不能用 Windows 或 macOS 数据估算。

## 三平台包大小

| 平台 | 产物 | 记录大小 | 架构 | 证据状态 |
|---|---|---:|---|---|
| macOS | 通用 `ReelNest.app` | 129.70 MB | arm64 + x86_64 | 当前提交已生成清单，另有签名和隔离启动历史记录 |
| macOS | arm64 ZIP | 28.56 MB | arm64 | 已解压、验签和架构检查，SHA-256 见验收矩阵 |
| macOS | x86_64 ZIP | 30.27 MB | x86_64 | 已解压、验签和架构检查，SHA-256 见验收矩阵 |
| Windows | 便携 ZIP | 37,917,144 bytes（约 37.92 MB） | PE x64 | 已有 37 entries、白名单和 SHA-256 记录 |
| Linux | Release tar.gz | 暂无 | x86_64 目标已写入脚本 | 等待 Linux CI 生成归档 |

macOS 的通用 `.app` 是解压后的应用目录大小，ZIP 是单架构压缩包大小，二者不能直接相减作为裁剪收益。Windows 记录来自历史便携包，Linux 仅完成打包脚本和 CI 接线。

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

## Windows/Linux 当前清单状态

- Windows 当前工作区没有 `build/windows/x64/runner/Release` 或便携 ZIP，无法生成本轮文件级最大文件和解压大小。已有历史记录只有 ZIP 37,917,144 bytes、37 entries、`reelnest.exe`、DLL 和 `data/app.so` 白名单结果。
- Linux 当前工作区没有 `build/linux/x64/release/bundle` 或 tar.gz，无法生成本轮文件级最大文件和解压大小。`scripts/package-linux.py` 已固定目标为 64 位 little-endian x86_64，并要求 `reelnest` 与 `data/app.so`。
- Windows/Linux 的真实清单必须来自同一提交的 Release runner。拿到归档后直接运行 `size_manifest.py --archive ...`，再将 JSON 放入本目录，不用历史包大小推导文件明细。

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
| `assets/branding/reelnest_logo.png` | 1,289,387 |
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

1. 当前已知最大应用资源是 ReelNest 品牌 PNG，约 1.23 MiB。它属于低风险资源检查候选，但在确认 Retina 显示质量和启动图标引用前不直接压缩。
2. 运行时体积主要预计来自 Flutter AOT、Flutter 引擎、media_kit/libmpv、FFmpeg 和平台插件。源码与资源大小不能代表最终包占用。
3. Windows/macOS 已有历史包大小，Linux 需要一次 CI Release 归档后才能完成三平台文件级对照。
4. 下一步优先生成同一提交的 macOS 通用/单架构、Windows 和 Linux 清单，再检查测试文件、文档、重复资源和未引用资源是否进入包。确认清单后才评估低风险压缩，不先裁剪编解码器、字幕、HDR 或外部来源能力。
