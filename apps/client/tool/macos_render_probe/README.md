# U9-3-2 macOS 双窗口渲染复现

从本目录运行。脚本在独立目录复用客户端的 macOS 工程、依赖锁和构建配置，替换两个 Swift 入口和 Dart target。应用标识为 `dev.reelnest.renderprobe`。不读取用户数据库、凭据或远程媒体。样片为临时生成的无声 160 × 90 AVI。需要项目 Flutter SDK、已缓存的 Pub 依赖、Xcode 和 CocoaPods。

```bash
export PROBE_DIR="$(mktemp -d /private/tmp/reelnest-probe.XXXXXX)"
./build.sh
PROBE_ROUNDS=1 ./run.sh
PROBE_CACHE=verify ./run.sh
PROBE_CACHE=off MODES=flutter SIZES=alternate PROBE_ROUNDS=12 ./run.sh
PROBE_CACHE=off MODES="texture decode video" SIZES=alternate PROBE_ROUNDS=3 ./run.sh
```

运行会在桌面打开测试窗口。日志存放于专属目录下的 `run.*`。完成后清理本次创建的 PROBE_DIR。不要用既有工程路径作输出目录。

| MODES | 验证条件 |
|---|---|
| flutter | 只运行两个 Flutter 引擎和动画，不注册媒体插件、不创建外部纹理 |
| texture | 注册自制 CVPixelBuffer，切换尺寸并检查光栅线程读取次数，无 mpv |
| decode | mpv 使用 null 视频输出，显式开启视频轨。检查播放进度和视频宽度，无 Flutter 视频纹理 |
| video | 注册 media_kit_video，除进度与宽度外，还等待视频首帧 |

默认依次测试四组的 fixed 和 burst。fixed 只表示程序不主动调整窗口，系统仍可改变实际大小。burst 每 16 ms 提交一组尺寸中的下一项。aspect 额外锁定 16:9，等待系统调窗。alternate 每轮按 A、B、A 排列提交 42 次宽度，A 为 1120，B 为 2026。检查日志中的实际像素，不以目标值代替读数。MODES 和 SIZES 可用空格分隔。

## 引擎诊断

默认关闭。构建使用 .fvm/macos 或 FLUTTER_ROOT。修复版 verify 只做真实缓存的混合尺寸、占用、复用和未命中断言，不替换引擎方法。其余 model、guard、observe 仅用于 3.47.6 历史对照，须另用独立目录构建。仅对指定引擎版本的隔离进程使用 Objective-C 运行时诊断。model 将两个模拟表面依次归还给真实 FlutterBackBufferCache，退出 0 表示成功复现错误选择。guard 在取出尺寸错误时返回空值，让引擎按缓存未命中重新分配。每次错配输出请求和返回尺寸。工具不修改 SDK 文件。禁止将诊断入口接入正式应用。

仅在可接受测试进程崩溃时才执行以下对照。observe 记录尺寸后原样返回，可能触发 SIGSEGV。脚本在首个异常退出后停止，系统崩溃报告位于 macOS DiagnosticReports。触发受时序影响。

```bash
PROBE_CACHE=observe MODES=flutter SIZES=alternate PROBE_ROUNDS=12 ./run.sh
```

结果及引擎代码位置见 [U9 验收记录](../../../../docs/design/U9_MACOS.zh-CN.md)。
