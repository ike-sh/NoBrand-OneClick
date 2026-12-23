# NoBrand-OneClick

各原生代理协议共享正式版 **Splicore v0.6.9** 运行时。详见 [上游发行页](https://github.com/ike-sh/Splicore/releases/tag/v0.6.9)。

支持平台：Linux AMD64 (x86_64)

当前版本 [v4.5.0](https://github.com/ike-sh/NoBrand-OneClick/tree/v4.5.0)。可在 [GitHub Releases](https://github.com/ike-sh/NoBrand-OneClick/releases/tag/v4.5.0) 下载安装器和校验文件。更新内容见 [CHANGELOG](CHANGELOG.md)。

新建 VLESS + Sudoku 默认启用原生 VLESS Encryption，支持完整客户端 JSON 和 JSON 订阅输出。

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
| SSH Tunnel | 系统 OpenSSH 策略与账号 |
| Port Forward | Realm / nftables |

Mieru 流量伪装、低熵、配额、到期、tc 限速及独立 Mita 版本通道不在当前原生界面中；显式请求不支持的配置会报错。HY2 Gecko 为 Core Experimental 能力，端口跳跃为 Core 支持能力，两者均未在 NoBrand 中开放，默认不启用端口范围。

## 安装和管理

下载并校验 v4.5.0 安装器，然后启动菜单。

```bash
curl -fLO https://raw.githubusercontent.com/ike-sh/NoBrand-OneClick/refs/tags/v4.5.0/install-nobrand.sh &&
echo 'c208fef6d52cc2e6f83f6b2937a09df6eb14859e200f9872d653f0336089d8f4  install-nobrand.sh' | sha256sum -c - &&
sudo bash install-nobrand.sh
```

从源码构建使用 `bash scripts/build.sh`，生成 `install-nobrand.sh` 与 `dist/install-nobrand.sh`。

Alpine Linux 请先安装 `bash` 与 `curl`，然后以 root 身份执行 `bash install-nobrand.sh`。

以下示例使用 v4.5.0 管理器。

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

**从 v4.3.0、v4.4.0 或 v4.4.1 升级到 v4.5.0** 时，管理器和内核需要分别更新。已有 Snell 节点保留原 PSK，客户端无需重新配置。

1. 先用旧管理器执行 `sudo nobrand backup create /root/nobrand-pre45.tar.gz`，私下保存备份。保留原数据库、配套的提交见证文件、引导配置和 Vault 主密钥。
2. 按上文下载并校验 v4.5.0 安装器，执行 `sudo bash install-nobrand.sh manager upgrade`。
3. 执行 `sudo nobrand runtime upgrade`，将 Splicore 从 v0.6.7 升至 v0.6.9。升级期间不要同时修改节点。完成后用 `sudo nobrand runtime status` 核对版本。

**从 v4.2.0 原生部署升级**时，先按前两步备份并更新管理器。若旧库尚未建立 Commit Witness，管理员核对并明确接受当前数据库内容后，第三步改用 `sudo nobrand runtime upgrade --acknowledge-current-state`。首次基线只在停服后的候选副本上建立，无法证明此前提交的完整性。遇到待提交、损坏或不匹配的见证文件时，请保留现场，不要删除或覆盖文件。

升级保留上一代二进制、数据库、密钥和状态用于整代回滚。相同版本和配置通过校验后沿用当前部署。失败的新装恢复到未安装状态，失败的更新恢复上一代。降级到不支持现有节点的内核时，管理器会拒绝操作并保留快照。不要将旧二进制与新库或不同代的 witness 混用。

- [v4.3.0 客户端、流量与升级验收](docs/V4.3-ACCEPTANCE.md)
- [安装、升级、FAQ 与排查](docs/SPLICORE-MIGRATION.md)
- [当前架构与模块边界](docs/MODULE-DEPENDENCIES.md)

## License

GPL-3.0。来源与第三方依赖见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
