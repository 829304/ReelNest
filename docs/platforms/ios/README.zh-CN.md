# ReelNest iOS 平台

状态：Active（2026-12-17 立项；2026-12-18 P2 iOS Shell/导航/设置骨架模拟器验证通过；P3 后端 BE1/BE2/播放后端已实现；P3-UI 首页与详情页批次（磨砂玻璃/暖金主题、无品牌大 Hero、首屏完整继续观看且轮播 6 张、平台品牌 Logo 与当前媒体库切换菜单、可收起悬浮 Dock、搜索独立、最近页与首页状态；完整详情页替换占位页，复用共享详情与播放进度、电影/剧集信息与续播、季集选择、剧照条与全屏查看器、演员，并从首页/最近/搜索进入）已按 VidHub 参考反馈迭代并在模拟器用合成数据及空态验证；单集详情已按 VidHub 截图重做为居中片名、进度胶囊播放、收藏/想看、平台评分行、正方形演员头像、剧照横幅、风格、音视频字幕信息卡、文件卡及已观看/分享菜单，深色模式炭灰视觉；已用真实 Emby 4.10.1.0 单库在模拟器验证真实背景图/演员/多字幕流与“101忠狗”进度，按真实数据修正动画电影分类、时区日期与文件名扩展名；单集详情与首页统一使用动态主图：Emby RemoteImages 无字海报选择 + 海报墙封面兜底、主图动态配色、本地 Logo/文字标题与低对比回退；首页整页使用当前轮播海报的模糊动态背景，顶栏/Dock 随主图明暗与色调适配（阿基拉、101忠狗与首页轮播已实测；Logo 缩至 160×72）；已接入 MDBList 平台评分（用户自有 Key + Keychain、24h 缓存、详情与首页 Hero 评分行、缺失隐藏），待用户 Key 做真实 MDBList 联调；剧集详情已重做为统一作品详情（无单集入口，作品/季/集树形收敛，点击剧集仅切换当前集信息，包含季菜单、10 集分段剧集条、查看全部网格、相关影片与当前集音视频/文件卡，模拟器合成数据验证）；TMDB 用户 Key 留待后续；剧集/季/相关 API、真实剧照与播放进度已在模拟器用真实 Emby《爱情公寓》验证，剧集页已补回独立剧照条与全屏查看器；多分卷电影详情已实现 CD1/CD2、Pt1/Pt2、上/下等分卷解析归组、同一作品详情分卷条、跨卷续播/总进度与分卷媒体/文件卡（单测与模拟器合成数据验证，真实多分卷 Emby 样本待后续）；iOS 全屏播放页已实现（共享 PlaybackSession 续播/写回、控制栏自动隐藏、双击左右 ±10s、横滑进度、左侧亮度遮罩、右侧音量、锁定控制栏、多分卷/剧集队列自动衔接；单测与模拟器 FakeVideoEngine 预览验证通过，真实流播放与真机尚未验证）；iOS 播放面板与后台批次已实现（音轨/字幕/清晰度底部玻璃面板；播放统计面板约 1Hz 只读采样六项指标、关闭即停、未知显示 `--` 且保留有效 0；右上角网络速率 HUD 仅远程 HTTP(S) 媒体显示、未知为 `-- KB/s`、锁定时隐藏；应用内悬浮 16:9 画中画小窗可拖动/点按恢复/关闭保存，非系统跨 App PiP；`UIBackgroundModes: audio` + AVAudioSession 激活/停用通道，后台仅保存进度不暂停；flutter analyze、全量 1658 项测试、模拟器原生编译与播放页预览复跑通过，真实服务器流、真机后台音频、系统级 PiP 与锁屏控制未验证）\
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
