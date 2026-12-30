# 文档索引迁移说明

当前核心入口见 [文档状态](STATUS.md)、[路线](ROADMAP.md)、[架构](ARCHITECTURE.md)、[开发指南](DEVELOPMENT.md)、[数据字典](DATABASE.md) 和 [平台验收](VERIFICATION.md)。

中文维护文档： [文档状态](STATUS.zh-CN.md)、[路线](ROADMAP.zh-CN.md)、[架构](ARCHITECTURE.zh-CN.md)、[开发指南](DEVELOPMENT.zh-CN.md)、[数据字典](DATABASE.zh-CN.md) 和 [平台验收](VERIFICATION.zh-CN.md)。

# ReelNest 文档

## 阅读顺序

| 需要了解 | 维护入口 |
|---|---|
| 当前实现和未完成项 | [文档状态](STATUS.zh-CN.md) |
| 哪些能力属于交付范围 | [项目边界](PROJECT_SCOPE.zh-CN.md) |
| macOS 接下来做什么 | [剩余任务与完成条件](ROADMAP.zh-CN.md) |
| 后续独立优化项目 | [内存优化专项待办（暂缓）](modules/system/MEMORY_OPTIMIZATION.zh-CN.md) |
| 各平台实际验证到哪里 | [三端验收矩阵](VERIFICATION.zh-CN.md) |
| 如何运行、测试和构建 | [开发指南](DEVELOPMENT.zh-CN.md) |
| 模块和平台代码放在哪里 | [项目结构](ARCHITECTURE.zh-CN.md) |
| 数据、缓存与凭据如何存放 | [数据字典](DATABASE.zh-CN.md) |

按任务查阅下方模块说明。历史数据见[实施时间线](archive/NEXT_STAGE.zh-CN.md)和[归档索引](archive/README.md)，当前状态以验收矩阵为准。

## 项目约束与设计

| 文档 | 用途 |
|---|---|
| [项目边界与一致性要求](PROJECT_SCOPE.zh-CN.md) | 产品范围、功能一致性及数据库原则 |
| [桌面界面设计规范](design/DESKTOP_UI.zh-CN.md) | Apple 与 VidHub 设计方向、iOS 暖色主题、导航、关键页面和 U0 样稿 |
| [照片范围决定](modules/system/PHOTO_SCOPE_DECISION.zh-CN.md) | 已移出产品和验收的范围与数据保留要求 |
| [文档维护规范](DOCUMENTATION_GUIDE.zh-CN.md) | 文档类型、状态、验证等级、更新与归档规则 |
| [模块规格模板](templates/MODULE_SPEC_TEMPLATE.zh-CN.md) | 新模块或重大补齐使用的统一规格模板 |
| [项目结构与模块设计](ARCHITECTURE.zh-CN.md) | 当前与目标目录、模块职责及依赖方向 |
| [数据字典](DATABASE.zh-CN.md) | 当前 SQLite schema、媒体身份、缓存和敏感数据边界 |
| [三桌面端实现与验收矩阵](VERIFICATION.zh-CN.md) | Windows、macOS、Linux 的实现状态与验证证据 |
| [原版源码映射](design/SOURCE_MAPPING.md) | Swift/SwiftUI 到 Flutter 的来源映射 |
| [原版一致性核对清单](design/ORIGINAL_PARITY_AUDIT.zh-CN.md) | 已读源码、当前偏差及验收缺口 |
| [原版缺陷防引入清单](design/ORIGINAL_DEFECT_GUARDS.zh-CN.md) | 远程读取、缓存提交、重下载和 FFmpeg 回归要求 |
| [初始化决策](decisions/0001-client-bootstrap.md) | 初始化时期的应用标识、依赖和工程选择 |
| [设置云备份与恢复计划](modules/system/CLOUD_SETTINGS_PLAN.zh-CN.md) | 后续 WebDAV 设置备份；尚未实现 |

## 首页

| 文档 | 状态与内容 |
|---|---|
| [首页实施计划](modules/home/HOME_IMPLEMENTATION_PLAN.zh-CN.md) | 当前计划；H1 基础闭环、H2 推荐/搜索/状态、H3 编排与桌面验收 |
| [首页 H1 实现记录](modules/home/HOME_H1.zh-CN.md) | 跨来源统计、续播/历史、想看/收藏、最近剧集、分页与刷新 |
| [首页 H2 推荐实现记录](modules/home/HOME_H2_RECOMMENDATIONS.zh-CN.md) | 每日推荐、剧集推荐、高分精选、封面配色和后台计算 |
| [首页跨来源视频搜索](modules/home/HOME_SEARCH.zh-CN.md) | 搜索字段、分组、可取消后台匹配、来源隔离及详情返回 |
| [首页运行状态](modules/home/HOME_RUNTIME_STATUS.zh-CN.md) | 来源、基础健康和任务摘要，读取不触发扫描，检测范围与验证记录 |
| [视频健康评分](modules/system/HEALTH_SCORE.zh-CN.md) | 原版首页/仪表盘公式、本地/Emby 视频范围、重复/详情缺口、忽略恢复与验证 |
| [首页编排](modules/home/HOME_LAYOUT_EDITOR.zh-CN.md) | 原版编辑入口、拖动/隐藏/恢复、串行持久化与失败重试、桌面组件验证 |

## 本地来源与公共浏览

| 文档 | 内容 |
|---|---|
| [本地媒体源与索引](platforms/macos/LOCAL_SOURCES.zh-CN.md) | 目录来源、扫描、SQLite、来源隔离和平台边界 |
| [持久 URL 视频媒体源计划](modules/sources/URL_VIDEO_SOURCE_PLAN.zh-CN.md) | 封面修订8文件52/52；管理弹窗P0 21项通过、2 native conditional skip、analyze、Windows Release/smoke通过；URL离线缓存仍为候选 |
| [影片封面](modules/metadata/LOCAL_VIDEO_ARTWORK_PLAN.zh-CN.md) | 选择、截图与本地缓存 |
| [公共视频分类](modules/collections/PUBLIC_VIDEO_CATEGORIES.zh-CN.md) | 分类和范围隔离 |
| [手动合集](modules/collections/MANUAL_VIDEO_COLLECTIONS.zh-CN.md) · [智能合集](modules/collections/VIDEO_SMART_COLLECTIONS.zh-CN.md) | 视频集合与规则 |
| [保险库](modules/sources/VAULT_PLAN.zh-CN.md) | 私密来源和访问控制 |
| [媒体源别名与 Emby 图标](modules/sources/SOURCE_ALIASES.zh-CN.md) | 侧栏 Logo、来源别名和持久化 |
| [无媒体库与 NAS 的测试方案](modules/system/MEDIA_TESTING.zh-CN.md) | 合成媒体、可播放样本、SMB 模拟和平台验证 |

## Plex

| 文档 | 内容 |
|---|---|
| [Plex 基础视频来源闭环计划](modules/emby/PLEX_PLAN.zh-CN.md) | 协议边界、原版映射、分项验证、Windows 产物与未完成验收 |

## Jellyfin

| 文档 | 内容 |
|---|---|
| [Jellyfin 基础连接器闭环计划](modules/emby/JELLYFIN_PLAN.zh-CN.md) | 基础闭环及 Windows Release/smoke 已交付；共享协议 255/255、同步/界面组 61/61、Emby 基线 37/37、UI 2/2、Windows Native 真实 mpv 业务用例通过；真实服务、macOS/Linux 与人工视觉验收待 |

## 公共元数据

| 文档 | 内容 |
|---|---|
| [TMDB 本地电影元数据第一批计划](modules/metadata/TMDB_MOVIE_METADATA_PLAN.zh-CN.md) | 实现与 Windows Delivery Release/smoke 验证完成；全量存在 1 个未收尾 native 用例，真实公服、跨平台和视觉验收待 |
| [TMDB 本地剧集元数据计划](modules/metadata/TMDB_SERIES_METADATA_PLAN.zh-CN.md) | 单项匹配、手动批量与定时自动匹配均有独立记录；自动阶段 179/179、analyze、Windows Release/smoke 通过。真实公服、全量、跨平台与人工视觉验收待 |
| [本地视频健康补充与 NFO 写回计划](modules/metadata/LOCAL_VIDEO_METADATA_WRITEBACK_PLAN.zh-CN.md) | 定向 164/164、analyze、format/diff-check、Windows Release/smoke 通过；macOS/Linux、真实 NAS 与可见 UI 待验 |

## 视频播放

| 文档 | 内容 |
|---|---|
| [视频均衡器](modules/playback/PLAYER_VIDEO_EQUALIZER_PLAN.zh-CN.md) | 音频均衡和预设 |
| [共用视频播放器实现盘点](modules/playback/PLAYER_STATUS.zh-CN.md) | 本地/Emby 共用播放器已实现能力、固定剩余范围及验收边界 |
| [本地视频播放与续播](platforms/macos/LOCAL_PLAYBACK.zh-CN.md) | 独立窗口、进度、基础控制和失败保护 |
| [本地文件与网络 URL 临时播放计划](modules/playback/PLAYER_TEMPORARY_PLAYBACK_PLAN.zh-CN.md) | 开发中：全量、Escape/Enter 专项、analyze/format、Windows Release 与 smoke 通过；跨平台及真实设备验收待完成 |
| [播放队列与播完行为](modules/playback/PLAYER_QUEUE.zh-CN.md) | 同系列队列、相邻项和三种结束行为 |
| [字幕、音轨与音量面板](modules/playback/PLAYER_TRACKS.zh-CN.md) | 本地/双字幕、音轨、输出和增强设置；在线字幕开发状态与最终验收见下方专项计划 |
| [在线字幕搜索与下载计划](modules/music/ONLINE_SUBTITLES_PLAN.zh-CN.md) | 实现已冻结，924/1 全量自动化及 Windows Release/smoke 通过；三桌面端实机、真实源和可见 UI 验收边界 |
| [基础播放设置与防休眠](modules/playback/PLAYER_BASIC_SETTINGS.zh-CN.md) | 倍速、续播、已看阈值、音量和平台防休眠 |
| [高级播放首批接口与验证](modules/playback/PLAYER_PRECISION_BACKEND.zh-CN.md) | 章节/书签、单片循环、A–B、逐帧、用户授权的输入速率提示及验证边界 |
| [播放器自定义快捷键迁移计划](modules/playback/PLAYER_SHORTCUTS_PLAN.zh-CN.md) | 2026-10-24 自动化及 Windows Release/smoke 通过：941 passed / 1 optional benchmark skipped、`dart analyze`/374 文件 format/diff-check clean、Windows Profile GPU/SW 两例通过；平台/UI 实机验收待补 |
| [系统外部播放器迁移计划](modules/playback/PLAYER_EXTERNAL_PLAYBACK_PLAN.zh-CN.md) | Windows 自动化/Release/smoke通过；真实 Emby/VLC/系统默认关联、崩溃回收及 macOS/Linux 实机验收待完成 |
| [播放器实时统计计划](modules/playback/PLAYER_REALTIME_STATS_PLAN.zh-CN.md) | 六项统计语义、状态与隐私边界；Windows Profile texture 回归通过（`renderPasses` 当前不可用），跨平台及真实场景验收待完成 |
| [播放器画面显示计划](modules/playback/PLAYER_VIDEO_DISPLAY_PLAN.zh-CN.md) | 五项显示设置的原版偏好、默认值、UI 与引擎映射、平台 native 验收边界；接线及 Windows Profile texture 阶段验证通过，Release/跨平台/真实来源验收待完成 |
| [播放器画面色彩调整计划](modules/playback/PLAYER_VIDEO_COLOR_ADJUSTMENTS_PLAN.zh-CN.md) | 五项色彩调整实现及 Windows 验证完成（含 Release/smoke）；macOS/Linux 原生、真实来源与边界验收待完成 |
| [播放器画面锐化与滤镜组合计划](modules/playback/PLAYER_VIDEO_SHARPEN_PLAN.zh-CN.md) | 锐化四档与原版滤镜链迁移；降噪只做 pinned FFmpeg/运行时/分发依赖核查并提出方案，不在本轮实现 |

## Emby 视频

| 文档 | 内容 |
|---|---|
| [Emby 基础闭环计划](modules/emby/EMBY_PLAN.zh-CN.md) | E1–E3 的历史阶段计划和验收范围 |
| [连接与选库（E1）](modules/emby/EMBY_CONNECTION.zh-CN.md) | 登录、凭据、选库、恢复与重新认证 |
| [分页同步与浏览（E2）](modules/emby/EMBY_SYNC.zh-CN.md) | 分页、完整快照、取消/失败保护和基础浏览；超大响应自适应缩页见[首次浏览与人物作品](modules/emby/EMBY_LOADING.zh-CN.md#2026-10-15-超大响应分页自适应修复) |
| [播放与进度同步（E3）](modules/emby/EMBY_PLAYBACK.zh-CN.md) | 鉴权播放、续播、队列、痕迹模式和上报 |
| [收藏、已看与服务器字幕](modules/emby/EMBY_ACTIONS_SUBTITLES.zh-CN.md) | 状态写回/回滚、批量观看和文本字幕 |
| [服务器详情、演职员与艺术照](modules/emby/EMBY_DETAILS.zh-CN.md) | 详情缓存、人员、图片和技术信息 |
| [视频媒体库导航与浏览](modules/emby/EMBY_NAVIGATION.zh-CN.md) | 来源树、分库、筛选、排序、P0 浏览 UI 调整及侧栏切换按压态残留修复 |
| [首次浏览与人物作品](modules/emby/EMBY_LOADING.zh-CN.md) | 前台分页、后台批量索引和服务器人物作品 |
| [画质与缓存](modules/emby/EMBY_QUALITY_CACHE.zh-CN.md) | 转码画质、图片/视频缓存、手动离线和容量维护 |
| [自动离线订阅与任务入口](modules/emby/EMBY_OFFLINE_SUBSCRIPTIONS.zh-CN.md) | 订阅范围、暂停/到期、网络策略和任务控制 |
| [右键、多选与图片内存缓存](modules/emby/EMBY_LIBRARY_ACTIONS.zh-CN.md) | 菜单、批量栏、索引移除和解码缓存 |
| [初始评级与显示分类](modules/emby/EMBY_CLASSIFICATION_RATING.zh-CN.md) | 评分换算和顶层分类投影 |

## 验证与性能记录

[平台验收矩阵](VERIFICATION.zh-CN.md)记录各端验证证据。[历史报告](archive/README.md)里的测试数字仅适用于对应日期和提交。

## 历史试验资料

[历史试验、审计及阶段测试报告](archive/README.md)仅供追溯。
