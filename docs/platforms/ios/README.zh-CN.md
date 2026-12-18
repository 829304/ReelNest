# ReelNest iOS 平台

状态：Active（2026-12-17 立项；2026-12-18 P2 iOS Shell/导航/设置骨架模拟器验证通过；P3 后端 BE1/BE2/播放后端已实现，静态分析与模拟器编译通过，尚未做行为/真实服务验证，前端 UI 待开始）\
适用范围：iPhone（不支持 iPad），在独立 `ios` 分支开发\
基线：从 `codex/flutter-bootstrap` 提交 `4cd24d0` 切出，使用独立 git worktree

iOS 是桌面产品的功能子集：只做远程视频平台（Emby、Jellyfin、Plex）闭环与配套浏览，不做本地视频、URL、FTP、音乐和桌面专属能力。iOS 界面不要求与桌面一致，参考 VidHub 的界面布局和配色，结合 Apple 设计语言自行实现。

## 文档索引

- [范围、分支与开发规范](SCOPE.zh-CN.md)
- [界面与交互规范](UI_GUIDELINES.zh-CN.md)
- [验证矩阵](VERIFICATION.zh-CN.md)

产品总体边界见[项目边界](../../PROJECT_SCOPE.zh-CN.md)与仓库根目录 `AGENTS.md`；iOS 分支的明确调整以本文档目录为准。

## 工作方式

- 桌面端继续在原分支（`codex/flutter-bootstrap` 等）开发，iOS 在独立 worktree 的 `ios` 分支开发，互不干扰。
- 共享核心（`domain/`、`api/`、`storage/`、`player/` 公共接口、各功能 `application/` 与 `data/`）尽量复用；平台差异集中在 `platform/` 与 iOS 专属 presentation。
- 桌面端既有行为与 UI 不因 iOS 改动而变化。
- 开发阶段用 iOS 模拟器；真机验收由用户将构建出的 IPA 侧载到 iPhone 16 Pro完成。

## 快速命令

Flutter 版本由根目录 `.fvmrc` 固定为 3.47.6。worktree 内如未生成 `.fvm`，可直接使用 FVM 安装目录或创建本地软链：

```sh
cd apps/client
flutter pub get
flutter analyze --fatal-infos
flutter test
flutter build ios --simulator --debug
```

当前状态与每批验证证据记录在[验证矩阵](VERIFICATION.zh-CN.md)。
