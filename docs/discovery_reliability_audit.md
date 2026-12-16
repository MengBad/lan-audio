# LAN Audio：局域网发现、自动连接与界面审计

## 边界

本次从已发布的 v2.0.0 开始修复，不覆盖既有不可变 Release，不改生产保护，也不自动发正式版。保留 IPv4 局域网、手输 IP 和 USB 三条独立路径；IPv6-only 不作为本次已支持场景。不改变默认 v2/Opus 或 legacy/PCM16 回滚。

## 发现的问题和修复方向

| 层级 | 审计发现 | 验收 |
| --- | --- | --- |
| Android 自动选择 | 首次使用无历史地址时直接退出；不区分唯一与多个在线发送端 | 单一新 mDNS 端点可自动连，有历史端优先，多个陌生端不抢连；关闭自动连接、手动操作、USB 仍优先 |
| Android DNS-SD | 并发调用旧版 Resolve，失败条目被丢弃；发现和丢失使用不同的键；Flutter 不处理空列表 | 排队解析、丢失后清除，丢线不会让过期条目可选；mDNS 显示不等待 RTT 探测 |
| 发送端 | 启动时只有一次 IPv4 快照，尚未联网或换网时广告会过时；同名发送端 DNS 主机名可能冲突 | 无 IPv4 启动后接网仍广告；独立客户端从真实 DNS-SD 获得可连接端点；核对主机名、版本和端口 |
| 连接 UI | 服务器条目只能选，没有实际连接操作；mDNS/UDP 标签错误依赖延迟是否已测 | 可达的“连接所选服务器”；扫描中、空列表及操作状态明确；键盘、屏幕阅读器及 2× 字号下保留刷新、手动 IP 和 USB 回退 |

## 自动化组合

1. **纯逻辑与 UI**：Flutter 选择策略和连接页组件检查，覆盖首次启动、历史优先、多目标、扫描去重、手动回退、中英双语及 2× 字号。Rust 检查服务记录、地址过滤和版本；Windows/Linux 的原生编译仍走仓库 Sender CI。
2. **真实组播集成**：在 Linux runner 建两个隔离网卡，运行仓库生产 headless 发送程序；第二端用独立 Zeroconf 浏览与解析 `_lan-audio._tcp.local.`，只连接 DNS-SD 返回的地址和端口。绝不把预填 IP 连接当成发现成功。测量从浏览开始到连接成功的时间，不将它称作播放或声学延迟。
3. **Android 应用联调**：真实 NSD 需要能交换组播的拓扑。Android Emulator 36.5+ 的双实例共享 Wi-Fi 是可行路径；普通 ADB/端口转发只用于安装或有线测试，不能当作 mDNS。以无历史启动、无预配置地址、DNS-SD 找到唯一发送端并收到连接证据为成功标准。设备或 runner 不适用时明确标记未验证；外部/实体 Wi-Fi 和 Windows 到 Android 不由虚拟 Linux 结果替代。
4. **量测与调优**：分别记录开始浏览→收到 DNS-SD 结果→连接，以及连接→首次播放写入。只按可比较拓扑汇总实际观测；未采齐样本不设假基线、也不声称 p95 或声学延迟改善。

CI 只构建、验证并保留日志，不维护生产密钥、权限或 Release。GitHub 上的正式版本保持 v2.0.0，修复在单独 PR 里接受验证。

参考：[Android 网络服务发现](https://developer.android.com/develop/connectivity/wifi/use-nsd)、[双模拟器网络](https://developer.android.com/studio/run/emulator-networking-interconnect)。
