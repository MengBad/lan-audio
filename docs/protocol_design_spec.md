# LAN Audio 协议设计规范

> 对应版本：v1.19｜整理日期：2026-12-12
> 事实来源：`crates/lan_audio_protocol/src/lib.rs`（常量与结构，已核对）、`crates/lan_audio_domain/src/lib.rs`、`docs/protocol.md`、`docs/protocol_v2_migration.md`、`docs/hires_pcm24.md`（已归档）、`CHANGELOG.md`
> 冲突规则：**代码常量 > 本文 > `docs/protocol.md`**。发现文档与代码不一致时，以代码为准并修正文档。

---

## 0. 给 agent 的使用说明

1. 协议改动只能是**增量、向后兼容**。旧端遇到未知控制消息必须安静忽略；旧服务端永远不应收到它无法解析的数据面包。
2. 改协议的顺序：先改本文与 `docs/protocol.md` → 改 `lan_audio_protocol` → 改 `lan_audio_server` → 改 Android（Kotlin `LasPacketParser` / Dart `las_packet.dart`）→ 补测试。
3. 所有多字节字段为**小端**（Kotlin 与 Rust 两侧必须一致）；USB 通道的长度前缀例外，为大端（见 2.2）。
4. 不得删除 LAS1 / `pcm16` 回滚能力。不得把 v3 / PCM24 变成默认。
5. 新能力一律走 capabilities 协商，不要用临时字段。

---

## 1. 协议目标与分层

**目标**：为低延迟产品化升级建立稳定接口，而不是一次性替换全部流量。

- 模式同步：服务端与客户端明确同步当前音频模式。
- 格式显式：控制面与数据面都能表达 codec / sample_rate / channels。
- 参数重同步：模式或格式变化时用 `config_changed` / `discontinuity` 通知接收端。
- 可诊断、可回滚、可扩展（codec、USB、播放后端、麦克风回传都通过 capabilities 承载）。

**分层与端口**

| 层 | 载体 | 常量（代码） |
|---|---|---|
| 控制面 | WebSocket + JSON | `WS_PORT = 39991` |
| 数据面（Wi-Fi） | UDP 二进制 | `UDP_AUDIO_PORT = 39992` |
| 数据面（USB，adb reverse） | TCP，`4 字节大端长度 + 帧` | — |
| 反向麦克风通道 | TCP | 数据 `7878`、控制 `7879` |
| 发现 | mDNS `_lan-audio._tcp.local.` + UDP 广播 + 手动 IPv4 + QR | — |

---

## 2. 版本策略

| 版本 | 含义 | 状态 |
|---|---|---|
| v1 | `client_hello` / `server_welcome` + `LAS1` 数据包 | **保留**（回滚路径 `legacy_las1`） |
| v2 | `protocol_version = 2`，`hello` / `hello_ack` + `LAV2` 数据头 | **默认** |
| v3 | `protocol_version = 3`，magic 仍为 `LAV2`，用于分片 PCM24 | 能力门控，默认关闭 |

规则：

- **前向兼容**：接收端忽略未知字段。
- **后向兼容**：服务端与客户端允许保留 v1 流程。
- **控制面**未识别的消息类型：忽略并写 debug 日志。
- **数据面**无法识别的包头：丢弃并计数。
- v3 包**只在双方都协商 `supports_hires_pcm24 = true` 时才发送**；旧客户端永远不会收到 v3 包。

---

## 3. 控制面消息（WebSocket JSON）

全部使用 `serde(tag = "type")`。字段全集以 `lan_audio_protocol/src/lib.rs` 为准。

### 3.1 握手与会话

| 消息 | 方向 | 作用 |
|---|---|---|
| `hello` | 客户端 → 服务端 | `protocol_version`、`device_name`、`client_id`、`udp_port`、`desired_sample_rate`、`channels`、`preferred_audio_mode`、`capabilities` |
| `hello_ack` | 服务端 → 客户端 | `accepted`、`session_id`、`current_audio_mode`、`transport_type`、`mode_profile`、协商后的 codec / 采样率 |
| `server_info` / `client_info` | 双向 | 应用名、平台、版本、推荐连接方式、当前 `mode_profile` |
| `client_list` / `client_joined` / `client_left` | 服务端 → 客户端 | 多设备会话（最多 4 个） |

### 3.2 运行期

| 消息 | 方向 | 作用 |
|---|---|---|
| `set_audio_mode` | 客户端 → 服务端 | 请求切换模式 / 偏好 codec |
| `audio_mode_changed` | 服务端 → 客户端 | 生效回执，含 `mode_profile` 与 `effective_codec`；必要时配合数据面 `config_changed` + `discontinuity` |
| `playback_state` / `metrics_snapshot` | 客户端 → 服务端 | 播放状态与指标 |
| `client_ping` | 客户端 → 服务端 | 心跳，默认 1 Hz |
| `client_watermark`（v1.9） | 客户端 → 服务端 | 驱动服务端 Kalman + PID 同步引擎。字段（均为无符号）：`ts_unix_ms`、`jitter_buf_ms`、`ring_buf_ms`、`silence_fill_delta`、`underrun_delta`、`jitter_p95_us` |
| `retransmission_request`（v1.17） | 客户端 → 服务端 | 检测到 UDP 序号缺口后，一次最多请求 8 帧；服务端从有界 64 帧缓存里经原 UDP 路径重发；可选回 `retransmission_not_found` |
| `reconnect_hint` / `error` | 服务端 → 客户端 | 重连提示、结构化错误（失败码来自 `lan_audio_domain`） |

### 3.3 向后兼容要求

- 新增消息必须是**新的 `type` 标签**，旧端忽略即可，不得改变已有消息的字段含义。
- 新增字段必须可选，有默认值。
- 旧 `opus_experimental` 字面量仍要兼容解析为 `opus`。

---

## 4. 数据面包格式（小端）

### 4.1 LAS1（legacy，回滚路径）

`AUDIO_MAGIC = "LAS1"`；头长 `AUDIO_HEADER_LEN = 4 + 1 + 1 + 4 + 8 + 4 + 1 + 2 + 2 = 27` 字节，其后为 payload；总长必须等于 `头长 + payload_len`，否则丢弃。

### 4.2 LAV2（v2，默认）

`UDP_AUDIO_HEADER_V2_LEN = 33` 字节：

| 字段 | 类型 | 说明 |
|---|---|---|
| `magic` | `[u8;4]` | 固定 `LAV2` |
| `protocol_version` | u8 | `2` |
| `header_size` | u16 | 当前头长度 |
| `flags` | u16 | 见 4.4 |
| `sequence` | u32 | 递增序号 |
| `timestamp_ms` | u64 | 帧时间戳 |
| `codec` | u8 | `1` = pcm16，`2` = f32，`3` = opus |
| `channels` | u8 | 声道数 |
| `sample_rate` | u32 | 采样率 |
| `frame_duration_ms` | u16 | 帧时长 |
| `payload_size` | u16 | payload 字节数 |
| `reserved` | u16 | 预留 |

### 4.3 v3（分片 PCM24，默认关闭）

`UDP_AUDIO_HEADER_V3_LEN = 37` 字节 = v2 头 + 末尾 `logical_seq: u32`；`protocol_version = 3`；原 `reserved` 改为 `frag_index(u8) | total_frags(u8)`（小端：字节 0 为 `frag_index`，字节 1 为 `total_frags`）。`total_frags == 1` 表示不分片，此时 `logical_seq == sequence`。新增 codec `Pcm24 = 4`（24 位有符号整数、大端、立体声交织、**不重采样**，`sample_rate` 携带原生采样率）。

### 4.4 flags

| 位 | 常量 | 含义 |
|---|---|---|
| `1 << 0` | `UDP_FLAG_V2_SILENCE` | 静音帧 |
| `1 << 1` | `UDP_FLAG_V2_CONFIG_CHANGED` | 参数变化后的新配置边界 |
| `1 << 2` | `UDP_FLAG_V2_DISCONTINUITY` | 接收侧应重置 jitter buffer 与解码器状态 |

---

## 5. capabilities 协商

连接建立时双向声明；运行时策略取**交集**；不支持的能力不得强制启用。

| 能力 | 含义 |
|---|---|
| `supports_pcm16` / `supports_f32` | 样本格式 |
| `supports_opus` | 稳定 Opus 链路（Android 按 `libopus` JNI 是否可用动态声明） |
| `supports_opus_experimental` / `supports_opus_future` | **仅兼容保留**，让旧客户端继续协商到稳定 `opus` |
| `supports_modes` / `supports_metrics` | 模式同步与指标 |
| `supports_low_latency` / `supports_high_quality` | 模式能力 |
| `supports_native_audio_track` / `supports_fast_path` / `supports_stable_audio_track` | Android 播放后端能力 |
| `supports_usb_tethering` | 产品层推荐 USB 网络共享作为低延迟路径 |
| `supports_usb_direct_future` | 为 USB direct 预留，非默认 |
| `supports_hires_pcm24` | 双端同时为 `true` 才会发 v3 + PCM24；**默认 `false`** |

---

## 6. 模式契约（以 `lan_audio_domain::mode_contract` 为准）

| 模式 | 首选 codec | 起始 / 最大缓冲 | 批大小 | 丢帧阈值 | 帧长 | 切换时重置缓冲 | 后端优先级 |
|---|---|---|---|---|---|---|---|
| `ultra_low_latency` | pcm16 | 10 / 60 ms | 1 | 40 ms | 5 ms | 是 | FastPath |
| `low_latency` | opus | 40 / 180 ms | 1 | 140 ms | 10 ms | 是 | FastPath → AudioTrack |
| `balanced`（默认） | opus | 60 / 300 ms | 2 | 220 ms | 10 ms | 是 | AudioTrack → FastPath |
| `high_quality` | opus | **140** / 500 ms | 3 | 420 ms | 10 ms | 否 | AudioTrack → FastPath |

> **文档与代码不一致**：`docs/protocol.md` 的模式矩阵只列 3 档，且 `high_quality` 起始缓冲写为 120 ms；代码（`lan_audio_domain`）是 4 档、`high_quality` 为 140 ms。修改文档时以代码为准。

承载路径：`hello.preferred_audio_mode` → `hello_ack.mode_profile` → `set_audio_mode` → `audio_mode_changed.mode_profile` → `server_info.mode_profile`。

---

## 7. 运行时 snapshot 契约

UI 只消费稳定 snapshot，字段定义在 `lan_audio_domain`：

- 路径：`transport`、`mode`、`data_plane`（配置/协商的包格式）、`active_data_plane`（实际路径：`legacy_las1` / `v2_header` / `usb_direct`）、`rollback_available`、`codec`、`effective_codec`、`state`、`rollback_state`
- 指标：`metrics.{buffered_ms, underrun, late_packets, dropped_packets, rtt_ms, reconnect_count, decode_errors, sink_write_gap_ms_p95}`，以及 `rx_frames_per_sec`、`audio_track_write_frames_per_sec`
- 音频处理：`eq_enabled`、`eq_settings`（60 Hz / 1 kHz / 10 kHz）、`loudness_normalization_enabled`、`metrics.loudness_gain_db`、`master_gain_db`（v1.18）
- 其他：事件同步补包开关状态（v1.17，默认关）

规则：服务控制、本机地址、adb 设备列表不属于 snapshot；新增字段必须可选；UI 与服务端禁止各自重复定义。

---

## 8. 迁移与降级规则

**当前默认**：`windows_loopback + v2_header + opus`。**回滚**：`legacy_las1 + pcm16`（证据：`active_data_plane = legacy_las1`、`codec = pcm16`、`rollback_state = active`）。

迁移顺序（已完成前五步）：控制面与 capabilities → 模式状态 → 播放策略 → 数据面 header 灰度 → codec（Opus，保留 PCM16 fallback）→ 逐步切换默认流量。

**codec 降级规则**（服务端按数据面能力降级）：

| 条件 | 结果 |
|---|---|
| 数据面为 `legacy_las1` | 降为 `pcm16` |
| `--force-rollback` | 回滚到 `legacy_las1 + pcm16` |
| watchdog 进入 Red | 回到 `opus`（PCM24 不降码率，直接回 Opus 48 kHz） |
| 客户端不支持 PCM24 | 回 `opus`（设计文档曾设想在 `hello_ack.message` 写 `hires_unsupported_falling_back_to_opus`，**代码中未实现**，不要依赖） |

---

## 9. 附录：Hi-Res PCM24（已归档）

- 状态：**UI 入口已在 v1.11 移除**；协议层代码保留，不是用户可见功能。原因：带宽约 4.6 Mbps（96 kHz / 24 bit / 立体声）与弱 Wi-Fi 兼容性问题。
- 设计决策（2026-05-14 定案）：只支持 **96 kHz / 24 bit**，不做 192 kHz；分片上限 2；分片信息并入 `reserved` 并升级到 v3；桌面 mix format 低于 96 kHz 时只提示、不拦截。
- Android 直通已回退到 v1.9.4 基线。重启此功能必须：独立播放路径、真机样本、不触碰默认主路径。
- 同期落地的改动：Opus 路径的重采样器由 nearest-neighbor 升级为 rubato sinc 插值。

---

## 10. 测试与验收

- 每个新消息、新字段、新包头：补 **JSON / 二进制 round-trip 测试**（`lan_audio_protocol`）。
- 数据面改动：跑 `cargo test -p lan_audio_protocol -p lan_audio_server`，包括 `multi_client_broadcast`、`opus_stress`。
- 回滚冒烟（每周与每次发版）：
  `cargo run -p lan_audio_server --bin desktop_headless -- --audio-source synthetic --force-rollback`，并核对上述回滚证据。
- 真机样本记录到 `artifacts/release/device_acceptance.json`（Wi-Fi 与 USB 分开记）。

**未验证（不得写成已稳定）**：USB direct 长稳；4 档模式切换重同步回归；`ultra_low_latency` 的真机 p95。
