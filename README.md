# NoBrand-OneClick

各原生代理协议共享正式版 **Splicore v0.8.0** 运行时。详见 [上游发行页](https://github.com/ike-sh/Splicore/releases/tag/v0.8.0)。

支持平台：Linux AMD64 (x86_64)

当前版本 [v4.7.0](https://github.com/ike-sh/NoBrand-OneClick/tree/v4.7.0)。可在 [GitHub Releases](https://github.com/ike-sh/NoBrand-OneClick/releases/tag/v4.7.0) 下载安装器和校验文件。更新内容见 [CHANGELOG](CHANGELOG.md)。

新增[原生 tsudoku](#原生-tsudoku)，通过主菜单第 20 项或 `nobrand tsudoku` 管理。所有协议自动分配监听端口时都遵循入口的[端口规则](#自动分配监听端口)。

## 重要升级说明：v3.x → v4.x

**需要干净安装。旧版 NoBrand 多 Core 安装不支持原地升级、自动迁移或由新版直接卸载／转换。**

1. 使用原 3.x 版本保存／导出现有客户端信息。
2. 使用对应旧版本完成卸载。
3. 确认旧 NoBrand-owned runtime、service 和 state 已清理。
4. 使用当前 v4.x 稳定版干净安装。
5. 使用当前 v4.x 稳定版重新生成并导入客户端配置。

检测到 NoBrand 拥有的旧状态、二进制或服务时，新版在创建锁、安装依赖、下载和服务操作前拒绝。第三方独立安装的同名软件不会被当作 NoBrand 资源。

## 当前协议范围

| 协议 / 模式 | 当前实现 |
|---|---|
| Mieru TCP / UDP / BOTH | Splicore；MTU、多路复用、客户端握手模式；默认 traffic off |
| Snell v4 / v5 / v6 | 受管 Inbound，支持 TCP 与普通 UDP 转发；不开放 QUIC Proxy Mode |
| Hysteria2 + Salamander | Splicore；新 CA + 服务器叶证书；独立 auth/obfs secret |
| TUIC v5 | Splicore；UUID + password；独立 TLS 信任 |
| VLESS + TCP + REALITY + Vision | Splicore 原生 Local Tunnel Guard |
| VLESS Encryption + FinalMask/Sudoku | Splicore 原生 TCP；新建默认 mlkem768 + random + 1rtt |
| SOCKS5 | 原生 TCP CONNECT，UDP ASSOCIATE 可选，强制 RFC 1929 用户名密码认证 |
| Shadowsocks 2022 | 每个节点独立密钥；同端口 TCP + UDP（默认）或仅 TCP，不提供 AEAD 2017 |
| tsudoku/1（实验性） | 独立原生协议，支持 tsumux、QUIC、HTTPHT 和多用户限速 |
| WireGuard | Splicore 用户态 UDP 节点，每台设备独立 Peer，可单独停用、轮换密钥和导出配置 |
| SSH Tunnel | 系统 OpenSSH 策略与账号 |
| Port Forward | Realm / nftables |

Mieru 流量伪装、低熵、配额、到期、tc 限速及独立 Mita 版本通道不在当前原生界面中；显式请求不支持的配置会报错。HY2 Gecko 为 Core Experimental 能力，端口跳跃为 Core 支持能力，两者均未在 NoBrand 中开放，默认不启用端口范围。

## 安装和管理

下载并校验 v4.7.0 安装器，然后启动菜单。

```bash
curl -fLO https://raw.githubusercontent.com/ike-sh/NoBrand-OneClick/refs/tags/v4.7.0/install-nobrand.sh &&
echo '844c5cebdb7ce11aeacfc0701e291cb318e2982df224b6f1f30ccbfdac75c3d6  install-nobrand.sh' | sha256sum -c - &&
sudo bash install-nobrand.sh
```

从源码构建使用 `bash scripts/build.sh`，生成 `install-nobrand.sh` 与 `dist/install-nobrand.sh`。

Alpine Linux 请先安装 `bash` 与 `curl`，然后以 root 身份执行 `bash install-nobrand.sh`。

以下示例使用 v4.7.0 管理器。

```bash
# 也可先安装管理命令
sudo bash install-nobrand.sh manager install
sudo nobrand mieru install --user primary --port 31001 --advertise-host entry.example -y
sudo nobrand snell install --name snell --version 6 --port 31002 --advertise-host entry.example -y
sudo nobrand hy2 install --port 31003 --sni tls.example --advertise-host entry.example -y
sudo nobrand tuic install --name tuic --user primary --port 31004 --advertise-host entry.example -y
sudo nobrand vless-reality install --name reality --target www.microsoft.com --port 31005 --advertise-host entry.example -y
sudo nobrand vless-sudoku install --port 31006 --advertise-host entry.example -y
sudo nobrand ss2022 install --name edge --port 31007 --advertise-host entry.example -y
```

`entry.example`、端口和 TLS/cover 域名是占位值。监听端口与展示端点分开；`--advertise-auto` 可探测展示地址。REALITY cover 需要可用的 TLS 服务。全部代理协议（含 Sudoku）由一个 `nobrand-splicore` 服务承载；仅在候选校验时短暂启动私有验证进程。

```bash
nobrand status
nobrand doctor
nobrand nodes
nobrand runtime capabilities
nobrand runtime plan
nobrand runtime transactions   # 只读查看两类事务，不启动服务
sudo nobrand runtime recover  # 验证快照后恢复；依据不足则保留现场并报错
nobrand hy2 show
nobrand vless-reality export --name reality
nobrand vless-sudoku show
nobrand vless-sudoku export > sudoku-client.json
nobrand vless-sudoku subscription > sudoku-subscription.json
sudo nobrand runtime restart
sudo nobrand runtime rollback
sudo nobrand backup create /root/nobrand-native.tar.gz
sudo nobrand backup restore /root/nobrand-native.tar.gz
sudo nobrand uninstall
```

客户端导出包含 UUID、Sudoku 密码等连接凭据，请私下保存。Sudoku 的 JSON 导出与订阅采用 Xray 26.10.21 格式，完整保留公开 Encryption 和 FinalMask 参数；无法完整表达的 URI 或其他格式会明确报错。服务端 decryption 通过 Splicore 私有凭据保存，不进入客户端输出。备份含私钥、客户端凭据与数据库主密钥，文件权限为 0600。

### 选择节点

管理多个节点时，输入列表编号即可选择，也可以输入完整节点名或 ID。输入有误或名称重复时可重新选择，输入 `0` 返回。只有一个节点时自动选中。Mieru 的 BOTH 节点只显示一次，修改展示端点时同时更新 TCP 和 UDP 入口。

### 自动分配监听端口

省略监听端口时，Mieru、Snell、Hysteria2、TUIC、两种 VLESS、SOCKS5、SS2022、WireGuard、tsudoku 和端口转发都从当前入口的端口段中选取空闲端口。默认用本机出口 IPv4 的末段乘以 100，再加 1 到 99。例如末段为 `.36` 时，自动分配范围是 `3601–3699`，保留 `3600`。指定自定义端口段时以该段为准。

- Mieru BOTH 使用连续的两个端口，TCP 和 UDP 都必须落在段内。上例中 TCP 最大为 3698，UDP 为 3699。
- Snell v5、启用 UDP 的 SS2022、默认模式的 tsudoku 和双协议端口转发使用同一端口号，同时检查 TCP 和 UDP。
- 无法计算范围、入口只允许手动指定或端口段已满时，自动分配会停止。可以手动指定范围外的空闲端口，仍需避开保留端口和已有监听。代理协议使用 `--port`，端口转发使用 `--listen-port`。

这些规则适用于新分配的服务监听端口。已有节点和客户端展示端口保持原值。SSH Tunnel 复用系统 SSH 服务，SOCKS5 的公网 UDP 中继范围需单独指定。

### 原生 tsudoku

主菜单第 20 项使用 Splicore 的实验性 [tsudoku/1 协议](https://github.com/ike-sh/Splicore/blob/v0.8.0/docs/protocol/TSUDOKU.md)，兼容上游 v2.0.0。原有第 6 项 VLESS + FinalMask Sudoku 的命令、配置和客户端格式保持不变。

```bash
# 替换为实际入口地址。省略 --port 时按入口规则自动分配。
sudo nobrand tsudoku install --name office --user phone --advertise-host entry.example -y
sudo nobrand tsudoku user add --name office --user laptop --bandwidth 100,20
sudo nobrand tsudoku status --name office
```

| 安装选项 | 服务端监听 | 传输方式 |
|---|---|---|
| `--udp on`（默认） | 同一号码的 TCP 和 UDP 均需空闲 | TCP 走 tsumux，UDP 走 QUIC |
| `--udp off` | 仅 TCP | TCP 和 UDP 数据均走 tsumux |
| `--udp force` | 仅 UDP | TCP 和 UDP 数据均走 QUIC |

**请立即私下保存 `client_uri`。** 安装、添加用户或轮换密钥时，默认由 Splicore 生成独立客户端身份。包含客户端私钥的 `sudoku://` 链接仅在该次操作成功后显示一次。管理器保存服务端身份和用户公开凭据，无法从状态或备份重建原链接。丢失链接时，用 `user rotate` 重新生成并在对应设备导入。

如需让客户端私钥始终留在设备上，可在安装、添加或轮换时用 `--credential-file /root/phone.credential` 登记客户端通过 `splicore tsudoku keygen` 生成的公开 `credential` 字段。文件中只放该字段的值。此时脚本返回服务器公钥、展示端点和传输模式，由客户端保管自己的私钥并配置连接。请勿传入完整身份文件或分享链接。

```bash
sudo nobrand tsudoku user list --name office
sudo nobrand tsudoku user disable --name office --user laptop
sudo nobrand tsudoku user enable --name office --user laptop
sudo nobrand tsudoku user bandwidth --name office --user laptop --bandwidth 50,10
sudo nobrand tsudoku user rotate --name office --user phone
sudo nobrand tsudoku user remove --name office --user laptop
```

每个节点最多登记 128 个用户，含已禁用用户。限速按下行、上行顺序填写，单位为 Mbit/s，`0,0` 取消限制。运行中可单独修改用户，禁用、移除、换钥或修改限速会中断该用户的会话。为保证整代重建，脚本要求保留至少一条用户记录。可禁用最后一名用户，或删除节点。

安装时可选 `--httpht https://entry.example/path`，源站需使用 `on` 或 `off`。HTTPS 需要自行配置可信的 TLS 前端。展示地址和端口应指向客户端实际连接的入口。修改监听或展示端点后，请同步更新客户端。节点级操作可能短暂重启共享服务。

### WireGuard

在主菜单选择第 19 项，或运行 `sudo nobrand wg`。每个节点只占用一个 UDP 端口。同一节点下每台设备使用独立的隧道地址、密钥对和预共享密钥，请为不同设备分别创建 Peer。

```bash
# 省略 --port 自动分配。将 entry.example 换为真实公网地址或域名。
sudo nobrand wg install --name office --peer phone --advertise-host entry.example -y
sudo nobrand wg peer add --name office --peer laptop
sudo nobrand wg status --name office
sudo nobrand wg export --name office --peer phone --format qr
sudo nobrand wg peer disable --name office --peer laptop
sudo nobrand wg peer enable --name office --peer laptop
sudo nobrand wg peer rotate --name office --peer phone
```

安装、添加设备和轮换密钥时会显示对应设备的配置。轮换后请在该设备上重新导入配置。用 `wg export` 选择 `conf`（默认）、`qr`（需安装 `qrencode`）、`mihomo`、`surge` 或 `sing-box`（放入 `endpoints`）。配置、二维码及备份均含私钥，请妥善保管。状态列表仅显示设备信息、握手和流量等数据。

默认从 `10.66.x.0/24` 选择可用网段，服务端占用首个地址，每个 Peer 分配独立的 `/32`。可用 `--subnet` 指定不冲突的私有 IPv4 网段，前缀长度为 16 到 30。默认 MTU 为 1420，DNS 为 `1.1.1.1`，安装时可用 `--mtu` 和 `--dns` 修改。导出配置接管 IPv4 流量，IPv6 流量不经过此隧道。默认 `--policy public` 仅允许访问公网，使用 `--policy lan` 可访问内网，两种策略均禁止访问服务端本机。

Peer 可独立增删、改名、启停或调整策略，禁用后仍保留地址。增删整个节点会切换共享服务配置，可能短暂中断其他连接。用户态 WireGuard 使用通配地址监听 UDP，不支持要求绑定特定本地地址的 `strict` 入口，选择此类入口时安装会停止。

### Mieru 真实监听端口

添加节点时可选择 TCP（默认）、UDP 或 BOTH。真实监听端口可以手动指定，回车自动分配。已有节点可在 Mieru 菜单选择「修改真实监听端口」，也可运行 `sudo nobrand mieru set-port --name NAME --port PORT`。BOTH 一次更新 TCP 基础端口和 UDP 基础端口加一。独立设置的展示端点保持原值，标记为跟随监听的展示端口同步更新。节点名会用于 Mihomo 和 Mieru 客户端展示。

### Snell

**仅新建 Snell v6 节点时默认启用并推荐 Lucky PSK。** 筛选算法来自 **Akira**。在菜单选择「安装 Snell v6」或运行 `nobrand snell install --version 6`，安装器会按 ASCII 策略在本地筛选 48 位字母数字 PSK。

`snell install` 省略版本时仍默认安装 v5。v4 和 v5 沿用原来的随机 PSK 生成方式，不参与筛选。已有节点不会自动升级或更换密钥。

可用 `--psk-profile popcount` 切换筛选策略，用 `--psk-length 32` 改为 32 位。筛选参数仅适用于 v6 新装。手动指定 `--psk` 时沿用原值，不能与筛选参数同时使用。

在 `default` 模式下，ASCII 策略先检查首包的前 6 个字节是否始终为可打印字符，再分别模拟 21、538 和 1200 字节的首轮载荷。三档都要通过全部 20 轮检查。`popcount` 仍检查 21 和 538 字节两档。

预览时跳过筛选。正式安装最多尝试 500,000 个候选，达到上限时在部署前报错。

Snell v6 安装完成后，脚本会显示 **Mihomo / Clash Meta**、Surge 和 sing-box 配置，三者均使用版本 6。请使用 [Mihomo v1.19.34](https://github.com/MetaCubeX/mihomo/releases/tag/v1.19.34) 或更新版本。将 [Snell YAML](https://wiki.metacubex.one/config/proxies/snell/) 中以 `- name:` 开头的整段复制到 `proxies:` 下。配置使用节点的展示地址、展示端口和原 PSK，模式为 `default`。

已有节点无需重装。以下命令中的 `snell` 请替换为实际节点名。

```bash
sudo nobrand snell show --name snell
sudo nobrand snell export --name snell --format mihomo
```

Snell v4 导出版本 4。v5 为 Surge 导出版本 5，为 sing-box 和 Mihomo 导出兼容的版本 4。

Snell 支持普通 UDP 转发，不开放 QUIC Proxy Mode。v5 内核还占用同号 UDP 监听端口，管理器会预留该端口，但不会为 QUIC 打开防火墙或导出配置。

### Shadowsocks 2022

`nobrand ss2022` 可创建、改端口/展示入口、轮换密钥、导出和删除节点。AES-128 使用 16 字节密钥，AES-256 与 ChaCha20 使用 32 字节；手动输入必须是标准 Base64，否则拒绝。省略时安全随机生成，轮换后需重新导出。`show`、`status` 和 Doctor 不显示密钥；`nobrand ss2022 export --name edge --format sing-box` 等显式导出包含密钥。仅 TCP 配置请用 Mihomo、sing-box 或通用信息，`ss://` 无法表达此限制。Snell v6 和 SS2022 均为上游 experimental 能力。三种 SS2022 方法均与 sing-box 1.14.1 实通；Mihomo 的 ChaCha20 首轮有一次 TCP 无回显，后续多组冷启动未复现。需要稳妥的 Mihomo 配置可选默认 AES-128；详见[实测记录](docs/V4.3-ACCEPTANCE.md)。

### SOCKS5 认证和导出

SOCKS5 强制用户名密码认证。安装时提供用户名，密码留空时由系统安全随机生成。TCP CONNECT 始终可用，UDP ASSOCIATE 默认关闭。凭据与流量均以明文传输。非回环监听需要在菜单确认使用可信线路或访问控制，命令行可显式使用 `--allow-cleartext-remote`。

在 SOCKS5 菜单开启 UDP 或配置 Relay。非回环 Relay 需要对外地址与端口范围。IPLC/NAT 需在上游将每个对外 UDP 端口转发到服务端的同号端口。

`nobrand socks5 show --name NAME` 显示完整连接参数。`nobrand socks5 export --name NAME` 导出通用 JSON，可用 `--format mihomo` 或 `--format sing-box` 切换格式。

## TLS 与 REALITY 安全边界

HY2/TUIC 默认生成新的私有 CA 和非 CA 服务器叶证书，校验 SAN、有效期、KeyUsage、serverAuth、链顺序和私钥匹配。CA 签名私钥生成后删除。sing-box 配置携带 CA 并验证主机名；Mihomo 配置带显式叶证书 SHA256 pin。HY2 URI 使用 `insecure=1&pinSHA256=...` 表达私有信任的强制 pin，不能删除 pin 或交给忽略 pin 的客户端。优先导入完整配置。自备证书使用显式 canonical desired state；项目不管理 ACME。

REALITY 目标是一个仅监听回环的原生 guard。guard 只将允许的 cover SNI 放行到固定目标，其后紧跟该 guard 的 reject 规则；HTTP、随机 TCP、畸形 TLS 和缺失 SNI 均拒绝。已认证的 VLESS 代理负载仍是正常代理流量，不继承 cover SNI 白名单；这不是旧 Xray defender/private-IP 防火墙的逐字段等价实现。

## 更新与回滚

旧 Xray/Mita 等多内核部署 → 新架构：**不支持自动原地迁移**。新版只读检测并拒绝，不转换或删除旧节点、凭据、服务或防火墙。使用匹配的旧安装器导出、备份并处理旧部署；第三方软件不被接管。

**从 v4.3.0、v4.4.0、v4.4.1、v4.5.0 或 v4.6.0 升级到 v4.7.0** 时，管理器和内核需要分别更新。已有 Snell 节点保留原 PSK，客户端无需重新配置。

1. 先用旧管理器执行 `sudo nobrand backup create /root/nobrand-pre47.tar.gz`，私下保存备份。保留原数据库、配套的提交见证文件、引导配置和 Vault 主密钥。
2. 按上文下载并校验 v4.7.0 安装器，执行 `sudo bash install-nobrand.sh manager upgrade`。
3. 执行 `sudo nobrand runtime upgrade`，将 Splicore 从 v0.6.7、v0.6.9 或 v0.7.1 升至 v0.8.0。升级期间不要同时修改节点。完成后用 `sudo nobrand runtime status` 核对版本。

**从 v4.2.0 原生部署升级**时，先按前两步备份并更新管理器。若旧库尚未建立 Commit Witness，管理员核对并明确接受当前数据库内容后，第三步改用 `sudo nobrand runtime upgrade --acknowledge-current-state`。首次基线只在停服后的候选副本上建立，无法证明此前提交的完整性。遇到待提交、损坏或不匹配的见证文件时，请保留现场，不要删除或覆盖文件。

升级保留上一代二进制、数据库、密钥和状态用于整代回滚。相同版本和配置通过校验后沿用当前部署。失败的新装恢复到未安装状态，失败的更新恢复上一代。降级到不支持现有节点的内核时，管理器会拒绝操作并保留快照。不要将旧二进制与新库或不同代的 witness 混用。

- [v4.3.0 客户端、流量与升级验收](docs/V4.3-ACCEPTANCE.md)
- [安装、升级、FAQ 与排查](docs/SPLICORE-MIGRATION.md)
- [当前架构与模块边界](docs/MODULE-DEPENDENCIES.md)

## License

GPL-3.0。来源与第三方依赖见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
