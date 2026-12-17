# iOS 验证矩阵

状态：Active（初始，2026-12-17）\
规则：模拟器与真机结果分开记录；未能验证或依赖签名/网络的项明确标注。每条记录包含日期、分支提交、设备/模拟器与结果。

## 环境基线

- 开发主机：macOS 26.7.3，Xcode 27.3，Flutter 3.47.6（`.fvmrc` 固定）。
- 模拟器：iPhone 18 Pro（iOS 27.2）等。
- 真机：用户 iPhone 16 Pro，通过用户侧登 IPA 验收。

## 验证项

| 项目 | 模拟器 | 真机（iPhone 16 Pro） | 证据/备注 |
|---|---|---|---|
| iOS 工程静态分析与编译 | 通过（2026-12-18） | — | `flutter analyze --fatal-infos` 无问题；`flutter build ios --simulator --debug` 成功（`Built build/ios/iphonesimulator/Runner.app`，pod install 546ms，Xcode build 9.4s） |
| iOS 模拟器启动到应用首屏 | 通过（2026-12-18） | — | iPhone 18 Pro（iOS 27.2），`simctl install/launch` 成功，进程存活，日志无 MissingPluginException/Dart 异常；首屏仍为既有的窄窗口 MobileShell（首页/媒体源/音乐/仪表盘/设置），不是 iOS 目标界面，P2 重做 |
| 桌面端全量回归（防回退） | 基线通过（桌面分支） | — | 本轮仅文档与 `ios/Podfile` 改动；每批需复跑 |
| 移动 Shell / 4 Tab 导航 / 设置 | 未验证 | 未验证 | 待 P2 |
| Emby 连接、选库、同步、浏览、搜索 | 未验证 | 未验证 | 待 P3 |
| Emby 播放、画质、音轨/字幕、续播、进度写回 | 未验证 | 未验证 | 待 P3；需真实服务器 |
| Jellyfin 闭环 | 未验证 | 未验证 | 待 P4 |
| Plex 闭环 | 未验证 | 未验证 | 待 P4 |
| 播放器手势（双侧双击 ±10s、横滑、竖滑亮度/音量、锁定） | 未验证 | 未验证 | 待 P3 播放页 |
| Keychain 凭据保存/重开恢复 | 未验证 | 未验证 | 待 P1/P3 |
| 断网/离线/错误重试 | 未验证 | 未验证 | 待 P3 |
| IPA 构建与侧载 | — | 未验证 | 待用户侧载验收 |

## P1 基线记录（2026-12-18）

- 分支：`ios`，基点 `4cd24d0`（独立 worktree `ReelNest-ios`）。
- Flutter 3.47.6，Xcode 27.3。`flutter pub get --offline --enforce-lockfile` 完成（本机 pub 缓存）。
- **依赖准备（环境注意）**：本机直连 `github.com` 的 TLS 被拦截（curl 35），`pod install` 第一次无法由 `media_kit_libs_ios_video` 的 Makefile 下载 libmpv。临时通过 `https://gh-proxy.com/https://github.com/...` 下载 `libmpv-xcframeworks_v0.6.0_ios-universal-video-default.tar.gz` 到插件 `.cache/xcframeworks/`，SHA256 校验与插件 Makefile 一致（`a95bc18508af26136b8a408341c05b5585d644ec013f00ac07db09d2e28d36ae`）后 `pod install` 解压成功。该下载位于 CocoaPods 生成的 `.symlinks` 目录（未纳入版本库），新环境或 `flutter clean` 后需重新准备；后续考虑加入正式的准备脚本或镜像配置。
- `ios/Podfile` 取消注释并固定 `platform :ios, '15.0'`（与 Xcode 工程一致），消除 CocoaPods 自动推断告警。
- 模拟器构建与启动截图见上表；应用可正常显示当前 `MobileShell` 首屏与添加媒体源提示，无崩溃。
- 未验证：真实 Emby/Jellyfin/Plex 连接与播放、播放器手势、Keychain、真机 IPA 侧载；桌面端全量自动化本轮未重跑（本轮无 `lib/` 改动）。

## 记录模板

```text
日期 / 提交：
设备或模拟器：
验证项：
结果：
未通过或未覆盖：
```
