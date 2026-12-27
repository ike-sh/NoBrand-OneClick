# 新架构安装、升级与故障排查

旧多内核架构需要干净安装；已有原生 Splicore 节点支持固定版本升级。

## 旧版与新版

旧 NoBrand 多 Core 安装无法原地升级到 Splicore。新版检测 NoBrand 拥有的旧状态、Mita/sing-box/Hysteria/Xray 路径和旧服务名，并在任何安装变更前拒绝。旧 Sudoku Xray 部署也只读识别并拒绝自动转换，新的 Sudoku 与其他代理协议共享 Splicore。第三方 PATH 中的同名二进制或独立服务不构成旧安装证据。

按以下顺序处理旧安装：用对应旧版备份现有客户端信息，使用对应旧版卸载，确认旧版拥有的资源已清理，再新装新版并使用新配置。新版 `uninstall`、`purge`、`backup restore` 不会替你迁移或清理旧安装。不要手工伪造 `architecture` 标记绕过拒绝。

## 新装

参见 [README](../README.md) 的命令。Debian/Ubuntu、RHEL 系和 Alpine 的依赖/服务模板保留；本管理器只接受 Linux AMD64 正式发行包，其他架构拒绝，无源码编译或 legacy fallback。

状态 authority：`architecture=splicore-native`、`splicore_version=v0.8.0`、`config_schema=1`。产品 registry 的 `schema_version=3` 与原生 desired schema 是不同层次。节点直接保存原生 managed creation 文档，不经过 Xray/sing-box 配置转换。

默认 Mieru 是 TCP、MTU 1400、traffic off、低熵关闭。BOTH 映射为一对 TCP/UDP inbound，UDP 使用 port+1。无独立 Mita 下载、账号 metrics scheduler、配额或 tc 限速。旧版的 unsupported CLI 选项会拒绝。

## 原生 tsudoku

完成管理器和内核升级后，用 `sudo nobrand tsudoku` 创建独立节点。默认使用同号 TCP 和 UDP，统一从入口端口段分配，旧 VLESS + FinalMask Sudoku 节点保持原配置。参见[身份登记和传输选项](../README.md#原生-tsudoku)。

私有备份保留服务端密钥、用户公开凭据、限速和对应的绑定信息。客户端私钥仅由客户端保存。恢复较早的快照可能重新启用旧凭据，恢复后请核对用户和权限。含 tsudoku 的配置无法直接降级到 v0.7.1 及更早版本。

## WireGuard

更新管理器和 Splicore 后，可通过 `sudo nobrand wg` 新建节点。每个节点使用一个受管用户态端点和对应的本地入口，每台设备单独管理。自动选择 UDP 监听端口时遵循入口的端口段。入口要求严格地址绑定时无法使用通配监听，请保留原有入口限制。

备份包含客户端私钥、预共享密钥、服务端私钥和数据库。请限制备份访问权限。恢复旧备份可能恢复当时的 Peer 权限和密钥，恢复后请核对设备列表。含 WireGuard 的配置无法直接降级到 v0.6.9 及更早的内核。

## TLS

HY2/TUIC 默认：新私有 CA + 825 天非 CA leaf，SAN 使用 SNI 域名或 IP，serverAuth + digitalSignature，证书链 leaf 在前。私钥 0600；CA 签名 key 不保留。自备证书可在 `nobrand runtime apply --file DESIRED.json` 的原生 TLS 字段中指定，需要符合相同检查；ACME 自动签发不在项目功能内。

sing-box 导出显式 CA、主机名验证且 insecure=false。Mihomo 导出显式叶证书 pin 且 skip-cert-verify=false；已用公开参考客户端实测。HY2 URI 的 `insecure=1` 仅配合强制 `pinSHA256` 使用私有信任，绝不是无约束跳过校验。忽略 pin 的客户端不受支持；使用完整导出配置。不要修改 pin 去适应其他证书。

## REALITY

指定 cover 主机/端口即可。renderer 生成 UUID/keypair/short-id、Vision、回环 Local Tunnel Guard 以及有序的 allow-direct/reject 路由。guard 只拨固定 cover，不拨 sniffed SNI。合法 cover 的普通 TLS 探测可到 cover；其他 SNI、无 SNI 和非 TLS 失败关闭。错误 REALITY 凭据无法访问代理目的地。

cover 不是已认证 VLESS 的目的地白名单；项目没有在这里添加旧 defender/private-IP 防火墙。见[当前使用说明](../README.md)。

## 原生版本升级

从 v4.3.0、v4.4.0、v4.4.1、v4.5.0 或 v4.6.0 升级到 v4.7.0 时，先备份并保留原数据库、配套的提交见证文件、引导配置和 Vault 主密钥。用新版安装器执行 `sudo bash install-nobrand.sh manager upgrade`，再执行 `sudo nobrand runtime upgrade` 将 Splicore 从 v0.6.7、v0.6.9 或 v0.7.1 升至 v0.8.0。已有见证的数据库无需重新建立基线，已有 Snell 节点保留原 PSK。用 `sudo nobrand runtime status` 确认当前版本。

从 v4.2.0 升级时，先用旧版做私有备份，再用 v4.7.0 安装器执行 `manager upgrade` 更新管理器。检查旧库状态并明确接受现有内容后，执行 `sudo nobrand runtime upgrade --acknowledge-current-state` 单独升级内核，不要同时改节点。v0.8.0 首次为旧库建立 Commit Witness 基线，只能证明基线以后的提交。保留原代 DB、Vault 主密钥、配置与二进制；对带 witness 的节点备份时必须保留匹配的 sidecar。发现 pending、损坏或不匹配时保留现场，不自行删除 witness 或覆盖 DB。详见 [上游升级说明](https://github.com/ike-sh/Splicore/blob/v0.8.0/docs/UPGRADE.md)。

候选先校验证书、端口、bootstrap 与 inbound；REALITY 另在 client runtime 停止的私有进程中校验 guard/rules。完成后才停止主服务并切换指针。失败恢复同一 Splicore 架构的上一代 binary/config/database/master key。首次失败不启动任何旧 Core。

`runtime rollback` 回滚上一代已知可用 Splicore。`runtime recover` 处理持久 journal。SIGKILL 后 launcher 检查精确拥有的残留 PID/socket/lock，拒绝活动或第三方占用。

## 备份与卸载

`nobrand backup create PATH` 保存完整 native state/config（0600），序列化 generation 指针；还原归档中的内核时必须匹配已批准的发行身份。恢复前检查 archive traversal、link、类型、大小、native marker，校验精确 artifact 后恢复服务。旧备份不导入。备份含凭据和主密钥，必须私下保存。

`runtime uninstall` 移除 native runtime 的活动资源；`runtime purge` 同时清理其拥有的数据。`nobrand uninstall` 还处理 Forward、SSH 和管理器资源；原生 Sudoku 随 Splicore 处理；保留第三方资源与 SSH 管理员确认流程。legacy 命中时一律拒绝。

## FAQ / 排查

- **升级时显示 Legacy NoBrand…**：不会有自动迁移或自动修复。使用对应旧版备份/卸载，再 clean install。
- **CAPABILITY_UNSUPPORTED**：当前 release 没有该选项的映射；去掉显式不支持选项或选择已支持的模式。不会自动换 Core。
- **PORT_CONFLICT**：指定端口被第三方或其他 managed listener 使用；修改本次安装端口。端口冲突不会判作旧架构。
- **CONFIG_INVALID / native validator**：检查 canonical 文档、TLS 路径/SAN/权限及 cover；候选失败前不会切换主服务。安全错误摘要不含凭据。
- **客户端无法验证 TLS**：重新导入当前配置和 CA/pin，核对 SNI；不关闭验证。
- **未完成安装**：先执行 `nobrand runtime transactions`；完整 generation 快照可用 `runtime recover` 回退。无变更的完整 lifecycle-v2 安装记录保留审计副本后终结；历史变更缺少请求/快照时明确阻塞，禁止直接删除 transaction.env。
- **VLESS + Sudoku 客户端配置**：新建默认启用原生 VLESS Encryption。使用 `nobrand vless-sudoku export` 或 `subscription` 导出完整 Xray 26.10.21 JSON，保留 Encryption 和 FinalMask；已有节点保留原加密模式。
- **只看状态**：`nobrand status`、`nobrand doctor`、`nobrand runtime plan`。显式 export/backup 含敏感数据，不要贴到公开报告。
- **平台与实测范围**：本版仅支持 Linux AMD64。回环连接验收不等于公网或移动设备实测；不提供 ARM64 安装。
