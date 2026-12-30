# HTTPS 请求优化记录

状态：O1-HTTP 第一轮完成，O2-HTTP 已完成，O1-SIZE 待排期

本轮目标是减少来源客户端重复建立连接的开销，同时保持认证、重定向、超时、响应大小限制和请求重试边界不变。

## 盘点结果

当前共有 10 个 Dart 文件、13 个 `HttpClient` 构造或工厂入口。

| 来源或用途 | 生命周期 | 本轮处理 |
|---|---|---|
| Emby | 来源级客户端 | 保持现状，已有连接复用和关闭路径 |
| Plex API | 来源级客户端 | 保持 API 与下载分离，避免长视频下载影响 API 请求 |
| Plex 下载 | 来源级客户端 | 保持独立，支持 Range、ETag 和断点续传 |
| TMDB API 与图片 | 客户端实例级 | 已改为同一 `TmdbClient` 复用连接池 |
| 音乐资料与封面 | 客户端实例级 | 已改为同一生产客户端复用连接池，公开服务之间不共享认证头 |
| Trakt | 来源级客户端 | 保持现状，未改变写入请求行为 |
| GitHub 更新检查 | 来源级客户端 | 保持现状，单一客户端由调用者关闭 |
| 在线字幕 | 请求级客户端 | 保持短生命周期，避免 API 凭据与下载地址跨请求残留 |
| URL 健康探针 | 请求级客户端 | 保持短生命周期，探针完成后强制关闭 |
| URL 视频下载和 mpv 抽帧 | 任务级客户端 | 保持任务级关闭，避免签名 URL 和媒体流被长期持有 |

## 已完成改动

### 网络可观测性

- 新增 `HttpRequestTelemetry`，按客户端实例保存进程内聚合数据。
- 记录请求/响应数、状态码、响应字节、连接端点变化、连接复用、HTTPS 新连接握手近似次数、连接/响应头/首字节阶段耗时、重试、取消、超时、TLS/Socket、解析和 HTTP 4xx/5xx 分类。
- 支持条件请求和 304 计数。观测对象只保存聚合值，不保存 token、查询参数、完整 URL、响应正文或媒体内容。
- Dart `HttpClient` 没有公开 TLS 握手回调，因此“TLS 握手次数”按 HTTPS 新连接端点估算，不能替代系统级 packet trace 或 Instruments 网络时间线。

### TMDB

- `TmdbClient` 现在按实例懒加载一个 `HttpClient`，搜索、详情、人物和图片请求复用同一连接池。
- `tmdbClientProvider` 在 provider 销毁时关闭客户端。
- 取消或超时只中止当前 `HttpClientRequest`，不会销毁整个来源客户端。后续请求仍可复用连接池。
- 保留 HTTPS 校验、测试环境 loopback HTTP、禁止跟随重定向、凭据不进入重定向、4 MB/8 MB 响应上限、最多两次瞬态重试和原有 `Retry-After` 退避。

### 音乐资料

- 生产音乐资料客户端现在按实例持有一个 `HttpClient`，查询和封面请求共享连接池。
- 增加独立的可选生命周期接口，provider 销毁时关闭生产客户端，不要求测试替身实现关闭方法。
- 取消和超时只中止当前请求。封面重定向仍逐跳验证允许的来源，任何凭据都不会随重定向发送。
- 音乐资料没有新增自动重试。429、503 和其他失败仍保持原有提示，避免对外部服务制造重试风暴。

### GitHub 更新检查

- 更新检查保存进程内的 ETag、Last-Modified 和上次成功响应。
- 后续检查发送 `If-None-Match`/`If-Modified-Since`，服务端返回 304 时复用上次成功响应，不重新解析空正文。
- 该缓存只属于当前客户端进程，不写入用户数据库，不跨账号或来源共享。
- 304 只用于公开、幂等的 Release 列表 GET。TMDB、音乐服务和带认证的媒体来源本轮没有盲目加入通用 ETag 缓存。

### 音乐资料公开 GET

- MusicBrainz、iTunes 和 LRCLIB 的 JSON 查询按完整公开查询地址保存进程内 ETag/Last-Modified，最多保留 24 个条目。
- 收到 304 时复用已解析的 JSON 结果，不重新下载正文。
- 该缓存不包含封面二进制、歌词归档或媒体文件，客户端关闭时清空。

### Emby 与 Plex 来源观测

- Emby API 和 Plex API 请求现在复用各自已有的来源客户端并上报连接端点、响应状态、响应字节和阶段耗时。
- Plex API 与下载客户端继续分离。媒体播放流、下载流和签名 URL 没有接入公开 JSON 的条件缓存。
- Emby 的幂等 GET 在 Socket、TLS、连接和超时类瞬态网络失败时最多自动重试两次，退避为 250/500 ms。认证、进度写回、转码准备、下载和媒体流不重试。Plex 的认证、重定向、取消、大小限制和写回请求行为没有改变。

### 真实 Emby HTTPS 采样（2026-12-20）

- 使用临时账号完成登录后，只读请求 `Users/{id}/Views` 三次。三次均返回 HTTP 200，第一次连接约 TCP 8 ms、TLS 360 ms、首字节 731 ms、总计 733 ms，后两次 TCP/TLS 均为 0，首字节约 177–187 ms，总计约 198–212 ms。三次请求使用同一 Cloudflare 远端地址，证明同一客户端进程可以复用 HTTPS 连接。
- 独立的 `Users/{id}/Items?Limit=1&Recursive=true&IncludeItemTypes=Movie` 请求重新建立连接，TCP 约 8 ms、TLS 394 ms、首字节 823 ms、总计 823 ms。
- `openssl s_client` 对同一主机协商 TLS 1.3，密码套件为 `TLS_AES_256_GCM_SHA384`，证书校验通过。
- `Views` 响应只返回 `HTTP/1.1 200 OK`，没有 HTTP `ETag` 或 `Last-Modified` 响应头。响应 JSON 中的条目 `Etag` 是媒体条目字段，不能直接作为 HTTP 条件请求验证器，因此没有对 Emby API 擅自发送 `If-None-Match`。
- 首次采样遇到一次 `SSL_ERROR_SYSCALL`，后续只读重试成功。另一次将客户端超时设为 1 ms，得到客户端主动中止，随后重新连接成功。该结果证明连接恢复可用，但不代表 Emby 服务端断线后应用自动重试已通过。当前 Emby API 仅对幂等 GET 增加上述瞬态网络重试，POST、进度写回和媒体流仍保持原行为。

## 重试边界

- 幂等 GET 请求在明确的网络、Socket、TLS 或超时失败时最多重试两次。Emby 的 HTTP 429/5xx 继续走原有显式错误流程，不自动重试。
- GitHub 公开 Release 列表 GET 现在对 429、5xx、超时和网络失败最多重试两次，使用 Retry-After 或 0.5/1 秒退避。
- Plex、Trakt、字幕、下载和播放状态写回没有新增自动重试。
- POST、进度写回、认证、转码准备和来源变更请求不自动重试。
- 取消、超时、401/403、跨站或降级重定向不会被当作可重试瞬态错误。

### Emby 断线注入回归

- loopback `HttpServer` 在首次 GET 响应前销毁 socket，第二次 GET 成功返回空库，确认只重试一次并记录一次 retry。
- 注入一次连接超时或 TLS 握手失败，随后由 loopback GET 成功，确认两类瞬态网络错误都能恢复且只发送一次实际服务端请求。
- 在 250 ms 退避期间触发 `ScanCancellation`，确认请求返回 `ScanCancelled`，不会发送第二次 GET。
- 连续销毁三次 GET socket，确认初始请求后只重试两次，最终返回网络失败，不会无限重试。
- loopback 返回 HTTP 503，确认 Emby GET 保持显式 `EmbyError.response`、保留 503 状态且不自动重试。
- 认证 POST 在响应前断线，确认只发送一次，不会因为写请求而重试。
- Emby 浏览离线恢复 fixture 已按“初始请求 + 两次瞬态重试”计数，恢复后仍保留原有离线快照流程。
- 真实公网 Emby 服务端断线尚未注入，以上结果属于本地可控断线模拟，不能替代公网断线实机验收。

## 验证

- `http_observability_test.dart`、`playback_diagnostics_test.dart`、`app_update_test.dart`、`tmdb_client_test.dart`、`music_lookup_client_test.dart`、`emby_connection_test.dart` 和 `plex_backend_test.dart` 本轮定向共 74 项通过。
- loopback 实测确认同一 `HttpClient` 连续请求使用 1 个新连接并复用 1 次连接，同时记录阶段耗时和响应字节。
- loopback 实测确认条件 GET 的 304 命中、缓存复用和非失败分类。
- 新增测试确认同一 TMDB 客户端的连续请求只创建一个 `HttpClient`。
- 新增测试确认同一音乐资料客户端的连续查询只创建一个 `HttpClient`。
- 已覆盖原有 TMDB Retry-After、429/503、取消、超限和凭据隔离测试。
- 已覆盖 Emby 断线注入、GET 自动重试成功、退避取消边界和认证 POST 不重试。
- 已补充连接超时、TLS 握手失败和 HTTP 5xx 不重试边界。
- Emby 断线恢复用例同时断言遥测快照：成功恢复为 2 次 GET、1 次响应、1 次 retry 和 1 次传输失败；连接超时记录 1 次 timeout；TLS 失败按现有隐私安全设计计入传输失败聚合；503 记录 1 次 `http5xx` 和状态码分布且 retry 为 0。
- O2-HTTP 阶段收尾补充了取消、总请求超时和连续重试耗尽的遥测断言。取消记录 1 次 cancelled 且不发送第二次 GET；总请求超时记录 1 次 timeout、retry 为 0；连续断线耗尽记录 3 次请求、2 次 retry 和 3 次传输失败。
- 定向 `flutter analyze` 涉及文件无问题。

公网 TLS 真值仍需系统级工具配合，Dart 层只提供新连接估算。下面补充 curl 实机采样结果，应用内诊断仍不保存 TLS 原始握手内容。

## 公网 HTTPS 实机采样（2026-12-20 15:36 UTC）

使用不带账号凭据的 `curl --http1.1`，在同一进程内连续请求同一主机两次。输出只保留阶段耗时、状态码和连接复用信息，采样 trace 已清理。

| 端点 | 第一次 | 第二次 | TLS/复用观察 |
|---|---|---|---|
| `api.github.com/rate_limit` | HTTP 200，TCP 16 ms，TLS 1,358 ms，首字节 1,728 ms，总计 1,729 ms | HTTP 200，TCP/TLS 0 ms，首字节 357 ms，总计 357 ms | TLS 1.3，第二次复用现有连接 |
| `musicbrainz.org/ws/2/recording` | HTTP 503，TCP 15 ms，TLS 463 ms，首字节 727 ms，总计 727 ms | HTTP 503，TCP/TLS 0 ms，首字节 284 ms，总计 284 ms | TLS 1.3，第二次复用现有连接，服务端当时繁忙 |

这组采样证明了公网 TCP/TLS 连接复用路径可用，但不代表所有网络或所有时间段的稳定性。MusicBrainz 当时返回 503，未把它写成业务成功，也验证了客户端对瞬态服务端错误的分类边界。
