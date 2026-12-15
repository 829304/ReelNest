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

## 当前验证

- 静态分析：当前工作区通过。
- 播放器、Emby、Plex、缓存定向回归：已通过对应批次。
- macOS Release 120.4 MB，x86_64 与 arm64 双架构、ad hoc 签名检查和隔离启动通过。
- Emby 账号权限已接入播放、切换画质与离线任务。真实账号两轮 SQLite 同步均为 92,740 条。macOS Profile 已验证 HEVC 原画 VideoToolbox 硬解、独立子窗续播、关窗通知和服务端进度回读，详见[验收矩阵](VERIFICATION.zh-CN.md)。
- 2026-12-15 M2 首批 Flutter 全量回归 1,574 项通过，48 项条件跳过，0 失败。随后补齐搜索行显示，新增本地题材展示与详情返回后进度刷新两项组件回归均通过。

## 未完成工作

- M2 混合首页真实独立窗口播放、重启续播、跨来源下一集取量、分页排序和大库首屏与滚动验收。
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
