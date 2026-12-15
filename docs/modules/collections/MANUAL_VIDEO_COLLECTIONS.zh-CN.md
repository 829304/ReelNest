# 手动视频合集

更新时间：2026-11-04。状态：**Windows 自动化与 Release/smoke 验证通过；真实媒体播放、人工视觉和跨平台验收待完成**。

## 范围与行为

本批迁移原版手动视频合集：创建、重命名/编辑、删除；从已选媒体新建合集并加入、向现有合集批量加入、从当前合集批量移出；合集内项目维持用户顺序，并提供移到顶部、上移、下移、移到底部四种移动操作。集合页详情和播放复用现有媒体详情与播放调用链。

合集封面由成员海报派生，不另存图片文件：无海报时显示占位；有成员时按首张封面或最多四张海报拼图显示。首页展示开关默认关闭；启用后仅呈现非空集合，每个合集最多展示12项。侧栏行、集合页头、首页板块都复用这套派生封面。

只纳入本地与持久 URL 视频条目，包括单集。远程服务器媒体、隐私来源内容、音乐和照片均隔离；照片模块仍按项目边界暂不实现。智能合集不是本批范围。

ReelNest 使用真实媒体复合身份 `(sourceId, localId)`，不以可能跨来源重复的裸媒体 ID 建立合集成员关系。删除集合通过级联删除成员关系；删除对应媒体或来源时，成员外键级联清理失效引用。移出合集/删除合集只移除 SQLite 索引关系，不删除磁盘原始媒体文件或封面源文件。

## 原版依据

只读核对 `E:/workspace/829304/MediaLib`：

- `Sources/MediaLibCore/Models/VideoManualCollection.swift`：名称规范化、成员 ID 顺序、首页开关默认关闭及四种重排操作。
- `Sources/MediaLibCore/Database/VideoManualCollectionRepository.swift`：合集与有序成员持久化、去重、加入/移出和删除。
- `Sources/MediaLib/App/AppState.swift`（手动合集方法约 1530 行起）：来源/类型准入、显示过滤、首页非空成员和 12 项上限。
- `Sources/MediaLib/Views/VideoManualCollectionSheet.swift`：新建/编辑表单、名称与首页展示设置。
- `Sources/MediaLib/Views/VideoManualCollectionCoverView.swift`：首张/最多四张派生拼图封面与页面页头。
- `Sources/MediaLib/Views/VideoManualCollectionMenuItems.swift`：选中条目的创建/加入/移出及四种成员顺序操作。
- `Sources/MediaLib/Views/LibraryView.swift`：合集页详情、筛选排序、返回及批量选择调用。
- `Sources/MediaLib/Views/ContentView.swift`：独立于智能合集的侧栏入口、封面预览和创建/编辑入口。
- `Sources/MediaLib/Views/HomeView.swift`：仅发布开关开启且内容非空的手动合集首页板块。

原版模型以内部媒体 ID 保存成员；ReelNest 的持久化按本项目 `(sourceId, localId)` 身份隔离，并用复合外键处理媒体/来源删除。原仓库只读。

## 当前实现与验证

- 数据库层当前表已接入，沿用 `schemaVersion = 1` 和 `beforeOpen` 当前表结构定义；不增加历史版本迁移或兼容分支。
- 数据层三文件 **41 项通过**。其中7项手动合集回归覆盖本地/URL/单集、相同媒体 ID 跨来源隔离、隐私祖先隔离、四种移动操作、并发编辑、事务回滚、185条后台解码、首页显示限制12项、来源删除级联及数据库重开。
- 最终 Windows 全量：`flutter test --no-pub --concurrency=6 --reporter expanded` **1348 passed / 18 conditional skipped / 0 failed**，79秒。首轮为1347/18/1；侧栏等待合集结果时曾掩盖已知分类数量，修正为合计已知结果并隔离测试 fixture 后，最终全量通过。
- UI 覆盖创建菜单关闭后创建并保留成员、合集页排序/反序与删除后的状态、详情访问校验和侧栏导航。最终 `dart format` 检查24个文件0 changed；`dart analyze lib test integration_test` clean；`git diff --check` 通过。
- Windows Release **54.0秒**；生产源码构建前后哈希一致，`data/app.so` **13,927,304 bytes**，时间 **2026-11-04 22:12:30 +08**。隔离副本五秒 smoke 于 **2026-11-04 22:13:19.6867181 +08** 通过：窗口响应、正常关闭、ExitCode 0，使用独立数据库。
- 上述结果验证了 Windows 自动化与发行构建/启动关闭；真实媒体播放、人工视觉对照及 macOS/Linux 原生验收仍待完成。

完整字段、主键、外键与索引见[数据字典](../../DATABASE.zh-CN.md#手动视频合集)。阶段状态见[当前阶段记录](../../archive/NEXT_STAGE.zh-CN.md#2026-11-04-手动视频合集数据层完成-ui-与-windows-验证待补)。

## 后续验收

- [x] 创建菜单关闭后创建并保留成员；合集页排序/反序、删除状态及侧栏导航定向覆盖。
- [x] 数据边界覆盖本地/URL/单集、同 ID 跨来源、隐私祖先、首页限12项、来源删除级联及数据库重开。
- [ ] 真实媒体播放链路与人工视觉/鼠标对照；Windows 自动化覆盖不替代这些验收。
- [x] Windows Release 与隔离副本 smoke；最终全量 1348 passed / 18 conditional skipped / 0 failed。
- [ ] macOS/Linux 原生运行与逐项 UI 对照另行验收。
