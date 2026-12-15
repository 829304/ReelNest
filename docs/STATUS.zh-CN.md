# ReelNest 当前状态

状态：Active

R1–R8 首轮精简和验收已完成，后续进入真实服务器、三桌面端和视觉验收。\
最后更新：2026-12-15\
适用范围：Windows、macOS、Linux 桌面端第一阶段\
权威范围：当前实现、验证状态和未完成项

## 当前结论

ReelNest 已完成本地视频库、Emby 视频主流程、Plex/Jellyfin 接入基础、共享播放器、播放记录、缓存、元数据和首页基础能力。当前仍处于开发和平台验收阶段，没有发布结论。

产品行为、默认值、UI 和交互以原 MediaLib 实现及用户已批准的范围调整为准。照片模块和 ReelNest Server 不在当前产品范围内。iOS/Android 工程保留，但不属于当前验收阶段。

## 最近完成

- 历史 Mlink 运行时代码已从正式入口移除，历史记录迁入 `archive/`。
- 测试数据库、媒体源、窗口和 HTTP fixture 已集中到 `test/support/`。
- 公共媒体库控件、播放器设置控件和状态面板已完成第一批复用。
- 文件选择、路径身份、播放器窗口、FFmpeg 定位和远程响应读取已建立平台或公共接口。
- `PlaybackSession` 已分离设置和进度同步职责。
- Emby/Jellyfin/Plex 已建立 `RemoteMediaClient` 公共客户端边界，Plex 已脱离 Emby 客户端继承关系。
- macOS Release 构建脚本和隔离启动流程已建立。
- macOS Finder 文件打开、SMB 挂载后目录选择、原生隐藏文件查询已接入，定向测试和 Release 构建通过。
- Emby E5–E9 已接入跨窗口权限通知、错误后重开时的位置恢复、首页搜索进度刷新及字幕复用。首页搜索减少重复解码与同系列冗余字段，实服标题检索对照见[验收矩阵](VERIFICATION.zh-CN.md)。
- M2 首页首批已接入本地评分与题材、跨来源同名条目稳定排序、切库过滤和单来源重试。搜索结果可展示本地题材与评分，推荐计算可取消过期任务。
- M2-2、M2-3 已统一首页卡片与系列详情的续播选择。独立窗口提交播放位置后通知主窗，只刷新对应影片的进度。macOS Profile 已覆盖本地与回环 Emby 混合浏览、独立窗口和返回首页。
- M2-4 已统一跨来源继续观看首批取量、分页与选集排序。“查看全部”按最新页面返回的偏移量读取，跳过被剧集优先规则隐藏的电影来源后续页。
- M2-5 首批已优化公开范围过滤、统计、续播和搜索。macOS Profile 使用 92,740 条真实 Emby 索引和占位图，首页就绪中位数从 16.91 秒降至 1.19 秒。预热差异及单独海报测试见[验收矩阵](VERIFICATION.zh-CN.md)。
- M2-5 第二批已实现大库拼音索引复用。同规模合成库首次全拼耗时 3.11 秒，随后 `zg` 和 `cq` 分别耗时 45 和 47 毫秒。
- M2-5 第三批已验证海报缓存写入期间的搜索索引复用。实服 Profile 首次 `zhongguo` 3.195 秒，随后 `zg` 21 毫秒。两轮真实海报滚动共采集 969 帧，1 帧超过 16.667 毫秒。首页重建后复用了全部 41 张海报。
- M2-6 已通过 macOS Profile 混合同名影片实测。首页搜索、详情和推荐可进入独立播放器，重启后按来源分别续播，子窗复用换片只刷新一次。服务端回读与本地保存一致。

## 当前验证

- 静态分析：当前工作区通过。
- 播放器、Emby、Plex、缓存定向回归：已通过对应批次。
- macOS Release 120.4 MB，x86_64 与 arm64 双架构、ad hoc 签名检查和隔离启动通过。
- Emby 账号权限已接入播放、切换画质与离线任务。真实账号两轮 SQLite 同步均为 92,740 条。macOS Profile 已验证 HEVC 原画 VideoToolbox 硬解、独立子窗续播、关窗通知和服务端进度回读，详见[验收矩阵](VERIFICATION.zh-CN.md)。
- 2026-12-15 M2-6 Flutter 全量回归 1,591 项通过，48 项条件跳过，0 失败。

## 未完成工作

- M2 多来源长时间资源回收、实际断网恢复、物理键鼠焦点、原版本地化排序及视觉对照。
- 播放队列、字幕、预览、截图、画质切换职责继续拆分。
- 媒体库、远程来源和音乐界面第二批重复代码复用。
- 远程仓储公共流程和历史 Emby 命名继续整理。
- macOS 实服转码与下载成功路径、多窗口、目录失效、SMB/NAS、音乐和视觉验收。
- Windows 最新代码复验、真实 Emby 和大库性能记录。
- Linux Release、目录授权、凭据、窗口和 libmpv 验收。
- 分发签名、公证、干净环境安装、升级和回滚。

## 权威入口

- 当前路线：[ROADMAP.zh-CN.md](ROADMAP.zh-CN.md)
- 架构说明：[ARCHITECTURE.zh-CN.md](ARCHITECTURE.zh-CN.md)
- 开发和构建：[DEVELOPMENT.zh-CN.md](DEVELOPMENT.zh-CN.md)
- 数据字典：[DATABASE.zh-CN.md](DATABASE.zh-CN.md)
- 平台验收：[VERIFICATION.zh-CN.md](VERIFICATION.zh-CN.md)
- 项目边界：[PROJECT_SCOPE.zh-CN.md](PROJECT_SCOPE.zh-CN.md)
