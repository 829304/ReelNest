# 映栖 · ReelNest

**让喜欢的声音与影像，有处可栖。**

ReelNest 是 [MediaLib](https://github.com/829304/MediaLib) 的 Flutter 多平台重构版。第一阶段只开发和验收 **Windows、macOS、Linux** 三个桌面端。iOS 自 2026-12-17 起在独立 `ios` 分支推进（功能子集与移动端界面规范见 [iOS 平台说明](docs/platforms/ios/README.zh-CN.md)）；Android 工程暂时保留，不推进。

功能、默认值、业务规则与服务器连接行为遵循[项目边界](docs/PROJECT_SCOPE.zh-CN.md)。Windows、macOS、Linux 的新版视觉、导航与页面布局由[桌面界面设计规范](docs/design/DESKTOP_UI.zh-CN.md)统一定义。当前处于 U0 设计阶段。

## 当前状态

客户端支持本地和远程媒体库管理、视频播放、音乐与元数据维护。各平台的完成度见[三端验收矩阵](docs/VERIFICATION.zh-CN.md)。查看[macOS 剩余工作](docs/ROADMAP.zh-CN.md)或从[文档索引](docs/README.md)进入具体模块。

## 项目结构

```text
ReelNest/
├── apps/client/       # Flutter 客户端及平台工程
├── docs/              # 项目边界、计划、实现与验证记录
├── scripts/           # 本地验证脚本
└── .github/           # 检查与三桌面端构建工作流
```

当前只有 `apps/client` 一个 Flutter 包。代码按功能和边界组织在 `features/`、`sources/`、`api/`、`storage/`、`player/`、`platform/` 与 `ui/` 中。旧 Mlink 实现仅存于 Git 历史，当前测试验证正式路由不暴露旧入口。详细职责见[项目结构与模块设计](docs/ARCHITECTURE.zh-CN.md)。

## 开发

Flutter 由根目录 `.fvmrc` 固定为 **3.47.6**。安装 FVM 后：

```sh
cd apps/client
fvm flutter pub get --enforce-lockfile
fvm flutter analyze --fatal-infos
fvm flutter test
fvm flutter run -d windows
```

macOS 和 Linux 分别使用 `-d macos`、`-d linux`。环境要求、原生验证、构建产物和 Windows 文件系统注意事项见[开发指南](docs/DEVELOPMENT.zh-CN.md)。

## 技术方向

- Flutter / Dart：共享界面与业务逻辑。
- Riverpod：按领域组织状态与依赖。
- SQLite / Drift：本地索引、缓存与当前初始表结构。
- media_kit：通过项目播放接口封装的视频引擎。
- 原生平台适配：文件访问、窗口、防休眠和桌面系统能力。

## 参考基线

原版行为参考 MediaLib 提交 [`64f8ee2`](https://github.com/829304/MediaLib/tree/64f8ee258d87389414d5e06740a89f59cd857612)。旧 MediaLib 仓库只读使用，不是运行 ReelNest 所必需的服务端。资源与来源说明见 [NOTICE](NOTICE)。
