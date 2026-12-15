# Emby 连接与选库（E1）

更新：2026-10-09。属于 [Emby 基础闭环计划](EMBY_PLAN.zh-CN.md) 第一批，当前完成连接、凭据与库范围配置；此处保留 E1 当时范围；E2 已接入 [同步与浏览](EMBY_SYNC.zh-CN.md)，仍不代表完整 Emby 支持。

## 账号播放与下载权限（2026-12-15）

登录读取 `User.Policy`，已有用户校验请求读取 `Policy`。来源配置 `connector.<kind>.<id>` 保存布尔权限和请求开始时间，校验服务器与用户 ID 后在事务中合并。缺失字段沿用上次明确值，旧响应不能覆盖较新的校验。更新权限仅写来源配置，凭据由登录和重新认证流程管理。

原画请求检查播放权限。当前 H.264 与 AAC 转码请求同时检查视频、音频转码权限。重封装标志独立保留。撤销转码时仍可从正在播放的转码流返回原画。下载另查 `EnableContentDownloading`，覆盖入队、继续、重试、自动订阅和实际下载。用户仍可取消任务、停止订阅和删除已缓存文件。普通 HTTP 400 按请求错误处理。

## macOS 设备身份（2026-12-14）

对照 MediaLib `64f8ee2` 的 `EmbyService.swift`，主窗口及独立播放器均通过 [Swift 通道](../../../apps/client/macos/Runner/MainFlutterWindow.swift)读取 `Host.current().localizedName`。取不到显示名时使用 `Mac`。设备名供服务器展示，认证仍使用原有数据库中的稳定设备 ID。Windows 和 Linux 保持网络主机名。

Dart HTTP 请求头只接受 ASCII。[连接器](../../../apps/client/lib/api/emby/emby_client.dart)对设备名中的双引号、反斜杠和控制字符做替换，含非 ASCII 字符的设备名用 UTF-8 百分号编码。[本机 HTTP 回归](../../../apps/client/test/emby_connection_test.dart)覆盖中文、表情、引号及换行。真实服务器界面如何显示编码后的名称仍待核对。

[真实浏览测试](../../../apps/client/integration_test/emby_live_browse_test.dart)仅在显式设置 `REELNEST_EMBY_LIVE=true` 时运行。按当前平台及已配置来源逐个读取凭据，找到首个可用条目即停止，不再强制模拟 Windows 或枚举整个安全存储。日常回归使用本机模拟服务，独立的测试凭据和临时数据库。

## 原版依据

只读参考原仓库 `Sources/MediaLib/App/EmbyService.swift`、`AppState.connectEmbyServer` / 库选择更新 / 重新认证，以及 `Views/SourcesView.swift` 的来源、连接、策略和同步库设置。

- 登录为 `POST Users/AuthenticateByName`，JSON `Username`、`Pw`；用户名去首尾空白，密码保持原值。
- 获取库为 `GET Users/{userID}/Views`；检查会话为 `GET Users/{userID}`。保留反向代理基础路径、HTTP/HTTPS 与不填协议时默认 HTTP 的规则。
- `X-Emby-Authorization` 遵循 MediaBrowser 身份格式，客户端品牌改为 ReelNest，设备 ID 持久化；用户请求同时传递原协议的 `api_key`。
- 新来源默认同步全部媒体库，内部空 ID 列表代表全部；自定义范围至少一个库。服务器新增库在“全部”模式下属于后续同步范围。
- 远程来源默认不自动扫描、不启用本地海报/网络刮削/截图回退，文件大小阈值为零；元数据/健康参与默认开启，观看痕迹模式默认双向。当前只保存这些策略，实际远程任务和观看同步分别在 E2/E3 接入。

## 可用入口与状态

“媒体源 → 添加媒体源…”先选择本地或 Emby；Emby 填写连接信息、确认策略后登录。成功登录并验证库响应后保存来源，默认全库。来源“设置”可读取库列表、切换全部或指定库并保存，也可调整参与策略；“重新认证”更新原账号凭据，“移除”同时清理对应安全凭据与来源配置。

加载进度只在请求期间显示；合法空库、请求失败与未同步媒体内容分别显示。选库失败可以重试；自定义范围为空不可保存，取消不会提交草稿。当前远程来源没有同步/浏览入口，避免误走文件目录扫描。

会话恢复使用已保存令牌验证；401 最多重新登录一次并重试原请求。403/451 或白名单/第三方客户端限制提示不会触发认证循环。缺失安全凭据时可重新认证；切换到不同用户 ID 要添加另一个来源，避免混用已有索引和观看记录。

## 实现与存储

- `apps/client/lib/api/emby/emby_client.dart`：协议、地址规范化、DTO 与错误，不依赖 Widget 或数据库。
- `features/sources/data/emby_connection_repository.dart`：来源独立会话、串行操作、保存/删除回滚、库范围与重新认证。
- `features/sources/application/emby_providers.dart`：客户端生命周期、安全存储装配；可达性调用连接服务，不要求文件适配器。
- `features/sources/presentation/emby_sheets.dart`：来源类型、连接/策略、库选择弹窗；由媒体源页面接入。

来源 ID 独立生成，普通来源路径保存 `emby://host/sourceId`。密码、令牌及完整会话只在系统安全存储，键为 `io.github.user829304.reelnest.emby.source.<sourceId>`，不进入普通 SQL 配置或日志。同服务器不同账号也使用不同键。

非敏感服务器地址、用户名、用户 ID，以及稳定设备 ID 使用既有 SQLite 键值表 `player_preferences`；没有新增数据库升级分支、开发历史兼容或自动清库。这里沿用现有存储结构，连接逻辑与播放器设置仓储没有依赖。

登录/库响应失败不保存来源。新凭据先写安全存储，来源与非敏感配置在 SQL 事务中提交；提交失败清理临时凭据。移除时凭据删除失败保留来源，SQL 删除失败恢复旧凭据。请求超时有上限，成功响应按流限制为 4 MiB，错误正文最多读取 8 KiB，避免先读完整响应再检查大小。

跨站或 HTTP→HTTPS 跨 origin 跳转不会转发凭据，提示填写最终地址；同 origin 重定向有次数上限。这一连接限制需要在真实代理环境核对，不声称与原网络栈重定向行为完全一致。

## 验证与未完成项

新增 18 项 Emby 单元/组件测试，全量 185 项通过；静态分析无问题，128 个 Dart 文件格式检查无变化。通过本机 HTTP 模拟服务器验证真实网络请求、代理路径、身份/密码、隔离和恢复、选库、401 一次刷新、接入限制、空库/异常响应、超时/响应上限、跨站跳转、SQL/安全存储失败回滚，以及实际连接和选库弹窗交互。

模拟服务不能代替真实 Emby 版本兼容验收。macOS/Linux 原生安全存储、真实服务器/代理/证书仍未验证；下一批 E2 实现分页同步、电影/系列/季集映射、海报与详情，E3 再接远程播放和观看进度。

表单采用原三步结构及 620×700 上限、24 内边距、步骤/分区/库行尺寸；完整图标、字体、系统材质、动效和原 macOS 逐项视觉对照仍未验收。本地配置仍沿用已有阶段实现；其他连接器卡片未迁移，不代表删除这些功能。E1 期间按钮暂为“登录”“保存设置”，E2 接上同步后恢复原“登录并同步”“保存并同步”行为。因此不能将本轮功能验证标记为完整 UI 一致性完成。

## Windows 原生与运行包

Windows 4 项原生业务场景通过（工具 `+5` 含 `tearDownAll`）：新增场景使用独立测试键与临时 SQLite，在实际系统安全存储中写入、重新读取会话、401 刷新、保存库范围并删除凭据；不写用户来源或生产凭据键。原有真实 mpv 轨道/字幕渲染、多窗口续播/保存和 EOF 队列三项保持通过。

随后以 `lib/main.dart` 正常入口构建 Windows Release，44.4 秒成功。启动器原生代码本批未变，EXE 时间仍为 2026-10-09 18:36:04；本轮业务代码所在 `data/app.so` 更新于 **19:07:09**，大小 **8,831,880 字节**。正常启动进程 **17348** 创建标题 ReelNest 的主窗口，5 秒后仍响应；stderr 仅 Impeller 后端提示。新版保留打开，运行位置：

`C:/Users/hzx/workspace/829304/ReelNest/apps/client/build/windows/x64/runner/Release/reelnest.exe`

首次启动检查使用隐藏窗口方式，进程运行但没有可见主窗口，未算作冒烟通过；正常关闭该进程后重启，主窗口检查通过。此项没有修改应用启动代码。分发仍需整个 Release 运行目录。

原生 Debug 中既有 AXTree、可选 CUDA 与 integration_test 结果插件提示仍出现，驱动收到全部测试结果并以 0 退出；不据此宣称平台提示已修复。日志为本机忽略文件 `emby-tests.log`、`emby-full-tests.log`、`emby-analyze.log`、`emby-native.log`、`emby-release-build.log`、`emby-startup-visible.stdout.log` / `.stderr.log`，位于 `apps/client/`。没有修改原 MediaLib，没有提交或推送本批代码。

### 媒体源品牌图标

按用户要求，来源类型选择卡片中的 Emby 使用官方 Emby.Resources 的绿色 Logo，保留原色和比例，作为本地 PNG 资源打包，离线也能显示。资源出处见 `apps/client/assets/brands/README.md`。这是用户明确的图标调整，其他连接/库列表图标与完整视觉对照仍待迁移。

图标修改后，相关 20 项来源/Emby 回归与静态分析通过，差异空白检查通过；Windows Release 重新构建成功（37.6 秒），确认 PNG 已打入 flutter_assets。进程 26284 启动 5 秒后主窗口仍响应，stderr 仅 Impeller 提示。没有重复运行原生播放器测试或全量回归；本次修改不涉及播放器/协议。

### E2 接续

E2 已恢复“登录并同步”及改选库后的“保存并同步”，接通媒体索引、海报与基本浏览/详情。上述仅保存策略和远程浏览不可用等描述为 E1 当时状态；当前实现与剩余边界以 [E2 说明](EMBY_SYNC.zh-CN.md) 为准。
