# Changelog

## 4.7.0 - 2026-12-27

- 将 Linux AMD64 内核更新至 [Splicore v0.8.0](https://github.com/ike-sh/Splicore/releases/tag/v0.8.0)，保留 v0.7.1 快照的识别和回滚能力。建议先备份，再分别升级管理器和内核。
- 主菜单第 20 项和 `nobrand tsudoku` 新增原生 tsudoku/1 部署（实验性）。支持 tsumux、QUIC 和可选 HTTPHT，保留原有 VLESS + FinalMask Sudoku。
- 自动监听端口遵循入口的计算范围或自定义段。默认 `on` 同时检查同号 TCP 和 UDP，`off` 仅 TCP，`force` 仅 UDP。手动指定仍允许使用段外空闲端口。
- 支持单独增删、启停用户、轮换密钥和调整上下行限速。可自动生成仅显示一次的客户端链接，也可通过文件登记公开凭据。详见[使用说明](README.md#原生-tsudoku)。

## 4.6.0 - 2026-12-24

- Linux AMD64 内核更新至 [Splicore v0.7.1](https://github.com/ike-sh/Splicore/releases/tag/v0.7.1)。保留 v0.6.9 旧快照的识别和回滚支持。从 v4.5.0 升级时，先备份，再分别更新管理器和内核，详见[升级说明](README.md#更新与回滚)。
- 新增 WireGuard 菜单及 `nobrand wg` 命令。一个 UDP 监听可服务多台设备，支持单独添加、禁用、启用、改名、轮换密钥、设置访问策略及删除 Peer。
- 可按设备导出 WireGuard 配置、二维码、Mihomo、Surge 或 sing-box 端点。默认使用私有 IPv4 网段和仅访问公网的策略。
- 所有自动分配的服务监听端口均受入口端口段限制。无法计算或找不到空闲端口时停止分配。手动指定的空闲端口可超出自动段，仍会检查保留和占用情况。
- 修复 Mieru BOTH 在端口段末尾分配时，UDP 端口可能越界的问题。

## 4.5.0 - 2026-12-23

- 更新 **Akira** 的 Lucky PSK 筛选算法。新装 Snell v6 时，`default` 模式的 ASCII 策略先检查固定的 6 字节可打印前缀，再对 21、538、1200 字节三档载荷各模拟 20 轮。候选上限提高到 500,000。`popcount` 保留两档检查。
- 省略版本时仍安装 Snell v5。v4、v5、手动指定的 PSK 和已有节点均不参与筛选。
- 将 Linux amd64 内核更新至 [Splicore v0.6.9](https://github.com/ike-sh/Splicore/releases/tag/v0.6.9)，同步更新发行包、校验清单和二进制校验值。保留 v0.6.7 旧快照的校验与回滚支持。
- 从 v4.3.0 或 v4.4.x 升级时，先备份并更新管理器，再执行 `sudo nobrand runtime upgrade`。详见 [升级说明](README.md#更新与回滚)。

## 4.4.1 - 2026-12-21

- 修复 [#5](https://github.com/ike-sh/NoBrand-OneClick/issues/5)。管理多个节点时可按编号、完整名称或 ID 选择，输入有误可重试。单节点自动选中，Mieru 的 TCP 和 UDP 双监听合并为一项，删除前需确认。
- Snell v6 安装完成后和查看节点时显示 Mihomo YAML。可用 `nobrand snell export --name NAME --format mihomo` 单独导出。支持 Mihomo 1.19.34 及以上版本，沿用节点的展示端点和 PSK。

## 4.4.0 - 2026-12-20

- 新建 Snell v6 节点时，菜单和命令行默认启用并推荐 Lucky PSK。筛选算法来自 **Akira**，默认使用 ASCII 策略生成 48 位字母数字密钥。
- 新装 v6 可用 `--psk-profile popcount` 切换策略，或用 `--psk-length 32` 调整长度。手动指定 `--psk` 时直接使用原值。
- 省略 Snell 版本仍安装 v5。v4 和 v5 沿用原有随机密钥生成方式，升级管理器不会更换已有节点的 PSK。

## 4.3.0 - 2026-11-28

- Linux AMD64 单内核升级至 Splicore v0.6.7。旧版数据库需要显式确认首次 Commit Witness 基线；整代备份与回滚保留数据库、主密钥及匹配的 witness。
- 新签发的受管 TLS 证书如因主机时钟短暂回拨尚未生效，最多等待 3 秒重新验证；不跳过证书有效期检查。
- 重排双语主菜单：SOCKS5 第 7 项、Shadowsocks 2022 第 8 项，卸载固定在第 18 项。
- 新增受管 Snell v6；不更改已有 v4/v5 节点。客户端配置按目标导出；v6 不提供 Mihomo 配置，不开放 QUIC Proxy Mode。
- 新增受管 Shadowsocks 2022，支持三种加密方法、同端口 TCP + UDP 或仅 TCP、独立密钥轮换及显式导出。仅 TCP 节点不生成语义不完整的分享链接。

## 4.2.0 - 2026-11-21

- 支持 Linux AMD64 (x86_64)，锁定 Splicore v0.6.5 正式发行包。校验发行 Manifest、SHA256SUMS 和二进制身份。
- 新增强制 RFC 1929 用户名密码认证的原生 SOCKS5。支持 TCP CONNECT、可选 UDP ASSOCIATE、Relay 配置及通用 JSON、Mihomo 和 sing-box 导出。
- Mieru 菜单可选 TCP、UDP 或 BOTH，可创建和修改真实监听端口。BOTH 成对提交端口更新，保留独立的客户端展示端点（Issue #2）。
- 将 Mieru 节点名传递给 Mihomo、分享链接和原生配置。自定义入口 Host 或 Port 输入有误时提示并重新输入。
- 原生 v4.1.0 升级保留既有节点和凭据。拒绝降级到与当前 SOCKS5 节点不兼容的内核并保留快照。

## 4.1.0 - 2026-11-11

- 升级并固定 Splicore 正式版 v0.5.0，校验官方 Manifest、发行包和二进制身份。
- VLESS + Sudoku 与其他代理协议共用 Splicore 原生运行时，移除 Xray 服务端生产运行依赖。
- 新建 VLESS + Sudoku 默认通过官方生成器启用原生 VLESS Encryption，服务端私有凭据与客户端公开参数分离。
- 更新 VLESS 客户端 JSON、JSON 订阅及节点展示，完整保留 Encryption 与 FinalMask/Sudoku。
- 保留已有节点的 UUID、端口、密码和原加密模式，以及 v0.4.0 历史快照回滚校验。
- 完善安装事务诊断、异常回滚和恢复流程。

## 4.0.1 - 2026-10-26

### Fixed

- 恢复创建节点完成后、“查看节点”和协议快捷命令的人类可读客户端配置输出。
- 分享链接直接显示，可复制使用，不再暴露内部 `client_profiles` JSON 包装。
- Mihomo / Clash Meta 配置显示为正常多行 YAML，避免 JSON 转义的 `\n` 字符串。
- 改善客户端端点格式，包括 IPv6 与多个配置的展示。
- 机器可读 `client_profiles` schema 保持不变；Splicore 仍固定为 v0.3.0-rc.4，v3.x → v4.x 仍需干净安装。

## 4.0.0 - 2026-10-22

### Breaking Changes

- 首个 Splicore-native 主运行时架构正式版本。v3.x 多 Core 安装不支持原地升级、自动迁移或由新版直接卸载／转换；须使用对应旧版导出信息并卸载，再干净安装 v4.0.0。
- 检测到 NoBrand-owned legacy state、binary 或 service 时，在锁、依赖、下载和服务变更前 fail closed；不修改旧环境，也不误认第三方独立安装。

### Architecture

- 普通代理协议统一固定到 Splicore v0.3.0-rc.4，多个协议共享单一 `nobrand-splicore` runtime。NoBrand 负责安装、配置、客户端导出、事务和生命周期编排。
- FinalMask/Sudoku 保持专用 pinned Xray 例外；SSH Tunnel 使用系统 OpenSSH，Port Forward 保持 Realm / nftables 独立组件。

### Protocols

- Mieru TCP/UDP/BOTH、Snell v4/v5、Hysteria2 + Salamander、TUIC v5、VLESS TCP REALITY + Vision。
- VLESS + FinalMask/Sudoku 例外、SSH Tunnel 和 Port Forward 保持既有公开范围。未开放的 Mieru 选项、HY2 Gecko、端口跳跃和端口范围不会隐式启用。

### REALITY

- 使用 Splicore 原生 Local Tunnel Guard；允许的 cover SNI 仅到固定目标，不提供 arbitrary sniffed-SNI forwarding。
- malformed TLS、no-SNI、HTTP 和 random TCP fail closed；认证后的 VLESS 代理流量保持其正常目的地语义。

### TLS

- HY2/TUIC 新装使用私有 CA 与服务器叶证书，校验 key、SAN、EKU、有效期及证书链；客户端使用显式 CA 或证书 pin。
- 同名 reinstall 保留有效 NoBrand-managed certificate identity；未知或第三方材料不被自动接管，purge 遵循既有 ownership contract。

### Lifecycle

- Fresh install、原子候选校验、失败回滚、restart、crash recovery、uninstall、same-name reinstall、purge 和 legacy refusal。
- 同版本 artifact/config 先 verify，再按合同 NO-OP；未来 Core 升级须更新审核过的固定 manifest，不使用 latest。
- 完成 v4 生命周期与状态兼容性验证；校验当前主版本、原生架构、归属和 schema，拒绝旧架构、畸形状态与不支持的未来版本，保留旧状态不变。

### CI / Quality

- 30 Bash、112 Python、42 runtime、113 shell syntax；ShellCheck、生成构建一致性、secret/redaction scan 和 workflow/actionlint 门禁。
- 发布提交须通过其确切 SHA 的 GitHub main CI，保留 qualification exit 与九个 root fixture 的脱敏证据。

### Qualification Scope

- Automated/local/runtime qualification 和 GitHub CI 通过后发布；专用原生 amd64 systemd 破坏性／真实 reboot campaign 尚未完成。
- arm64 runtime 尚未完成资格；OpenRC adapter 受支持，原生资格待独立环境。
- HY2 nftables port-range 未开放；GitHub Actions Node runtime 警告记为非阻断维护事项。

## 3.2.6 - 2026-09-29

### Fixed

- Release the lifecycle lock while interactive management menus and instance selectors wait for input, then recheck authoritative state under the lock before each action. Concurrent changes remain serialized and stale named selections are rejected.
- Exit menus when their input stream closes instead of repeatedly prompting after a terminal disconnect.
- Let Enter select the sole existing Snell, VLESS REALITY, or TUIC instance; multiple instances still require an explicit name.

### Improved

- Verify IPv4, IPv6, and DNS hostname Display Endpoint handling across Mieru, Snell, Hysteria2, TUIC, VLESS, SSH Tunnel, and Forward display fields. Custom hostnames remain client-facing state and exports; listener, service, firewall, and Linux routing stay independent.
- Add cross-protocol domain endpoint, export, backup, and direct v3.2.4 upgrade regression coverage.

## 3.2.4 - 2026-09-27

### Added

- Mieru user creation now offers automatic or custom client Display Endpoint selection. `user-add --advertise-host` accepts an optional `--advertise-port`; Host-only requests inherit the new user's effective display port.
- Regression coverage for IPv4, IPv6, domains, Host-only, collisions, cancellation, backup/restore, mapped Ingress isolation, and firewall rollback.

### Fixed

- Failed firewall application during Mieru user creation now rolls back the new user and only the bindings created by that transaction, preserving existing ownership.
- Display Endpoint validation rejects invalid dotted-decimal IPv4 candidates instead of treating them as domains.
- Custom Display Endpoint remains client metadata for nodes and exports; it does not alter the Mita listener, Linux route, policy routing, or VPS egress IP.
- Restore Alpine SSH tunnel transaction coverage by declaring `openssh-keygen` in CI, and declare OpenSSH client dependencies for Debian and Ubuntu tests.
- Make the SSH tunnel transaction fixture use the platform's actual `nologin` path so Alpine validates the same policy generated by production code.
- Keep the uninstall-order regression portable to BusyBox `grep` under `pipefail`.
- Run the real runtime suite with the mount and network namespace permissions it requires, including OpenSSH and nftables integration dependencies.

## 3.2.3 - 2026-09-26 (aborted tag; no GitHub Release)

- The v3.2.3 tag remains at its original commit. CI release gates failed, so no GitHub Release was published. The intended changes are released in v3.2.4.

## 3.2.2 — 2026-09-05

### Changed

- Install and verify the canonical `nobrand` / `nb` manager commands before displaying the full management menu on first run.
- Support manager-only installation so Ingress, Doctor, status, and other shared management features remain available before any proxy protocol is deployed.
- Kept protocol behavior compatible with v3.2.1; Multi-Ingress, Strict Ingress, Forward, REALITY, and the Mieru latest-stable resolver retain their existing data-plane semantics.

### Fixed

- Fixed interactive Ingress creation leaking non-interactive CLI argument errors after empty or invalid input, and improved interface/IPv4 defaults and validation.
- Scoped interrupted-operation recovery to the affected component so Manager or Ingress recovery cannot enter an unrelated protocol workflow.
- Made a successful full uninstall exit the current manager process instead of returning to a menu loaded before removal.

## 3.2.1 — 2026-09-03

### Fixed

- Fixed current-version state detection and recovery after interrupted install, repair, or uninstall operations.
- Fixed a partially completed v3.2.0 uninstall being misclassified as a legacy installation.
- Fixed full uninstall failing when the NoBrand configuration directory had already been removed.
- Improved install, repair, and uninstall idempotency so lifecycle operations resume safely from actual remaining state.
- Completed Chinese-first localization for the main CLI, menus, actions, prompts, status output, and errors.

### Changed

- Kept protocol behavior compatible with v3.2.0; Multi-Ingress, Strict Ingress, Forward, REALITY, and the Mieru latest-stable resolver retain their existing data-plane semantics.

## 3.2.0 — 2026-09-02

### Added

- Added first-class Ingress Profiles for public and mapped service entries. Profiles record entry identity, selected local interface/IPv4, port policy, reserved ports, Display Endpoint defaults, enablement, and stable profile IDs without managing Linux network configuration.
- Added `derived-tail`, `custom-range`, and `manual-only` port policies, plus explicit default-profile selection and `--ingress-profile` support for Mieru, Snell v4/v5, Hysteria2, TUIC v5, Plain VLESS/Sudoku, SSH Tunnel metadata, and nftables/Realm Forward rules.
- Added Dual VPS / multi-ingress foundations, profile list/show/add/modify/delete/default/Doctor CLI and menu flows, profile-aware status/nodes output, backup/restore coverage, and Debian/Ubuntu/Rocky/Alpine parser/state qualification.
- Added independent named-instance VLESS REALITY with the fixed `VLESS + TCP + REALITY + xtls-rprx-vision` stack, per-instance UUID/X25519 keypair/short ID/target/service/TCP port/firewall/Profile/Display state, enforcement-resolved Xray listeners, and public-Profile recommendation with mapped-Profile warning-only behavior.
- Added standard REALITY `vless://`, current Xray 26.3.27 JSON (`realitySettings.password` for public material), Mihomo 1.19.30 rule-mode YAML, and sing-box 1.13.20 JSON exporters. Complete Mihomo/sing-box configs have no DIRECT member or fallback.
- Added REALITY status/nodes/Doctor, exact key-derivation and config validation, root-only private-key handling, shared-Xray transactional upgrade/rollback, backup/restore, formal removal, unified uninstall, platform-matrix generation, and three-client local runtime qualification.
- Added a per-instance VLESS REALITY loopback defender: the public REALITY `target` points to an automatically owned `127.0.0.1` dokodemo-door listener; exact sniffed SNI alone reaches a fixed redirect to the validated camouflage target, while wrong/no SNI and random probes hit an adjacent catch-all block. Private destinations, selected dangerous TCP ports, and BitTorrent remain blocked before the allow rule.
- Added transactional private Xray `geoip.dat`/`geosite.dat` installation from the same verified 26.3.27 archive, defender listener/same-process acceptance, internal-port collision ownership, Doctor, backup/restore, rollback, removal, and Xray/Mihomo/sing-box anti-probe runtime coverage.
- Added server-side REALITY `minClientVer="0.0.0"` while keeping the field out of all client exporters and URIs.
- Added automatic REALITY camouflage-host selection from an immutable release-qualified pool. Interactive blank host and non-interactive missing host select candidates in randomized order without replacement, validate the actual requested target port, persist both `camouflage_mode="auto"` and the selected hostname, and fail closed with transactional rollback on pool exhaustion. Explicit hosts record `camouflage_mode="custom"`, are used exactly, and never silently fall back to auto. The default camouflage target port remains 443 and remains independent from the public REALITY listener and internal defender ports.
- Added Profile-level `permissive` and `strict` ingress enforcement. Missing enforcement remains permissive; `--enforcement`, explicit `--apply-existing`, and `nobrand ingress apply PROFILE` provide transactional runtime migration.
- Added native strict binds for Snell v4/v5, Hysteria2, VLESS/Sudoku, VLESS REALITY, TUIC, and Realm Forward; destination-address matching for nftables Forward; and a counter-free NoBrand-owned `inet nobrand_ingress` firewall fallback for Mieru runtimes without a server listen-address field.
- Added real network-namespace TCP/UDP cross-entry isolation tests, strict firewall removal/reapply/cleanup coverage, Profile-wide rollback injection, native-listener rollback, Forward strict import/export, and four-platform strict/permissive parsing and generation checks.

### Changed

- Kept `schema_version=3`. Existing 3.1-style schema-v3 state without ingress fields remains valid and byte-stable during read-only startup through the implicit `legacy-default-route` adapter.
- REALITY state without an explicit `target_port` is interpreted read-only as 443, while state without `camouflage_mode` is interpreted as explicit/custom, without rewriting either file. Existing Microsoft or other explicit hostname state remains unchanged even when the hostname is absent from the qualified automatic pool.
- Port ownership remains host-global and transport-aware in both permissive and strict modes. `TCP:P` and `UDP:P` may coexist; two owners of the same transport and numeric port may not, even when their profiles differ.
- Ingress selection now controls actual-port allocation and automatic Display Endpoint metadata independently of the Linux default-route egress. Profiles do not change addresses, routes, policy rules, `rp_filter`, SSH listeners, provider mappings, or unrelated firewall state.
- Strict enforcement always uses the Profile local address, never the Display Host. It does not add policy routing, `fwmark`, routing tables, default-route changes, per-ingress accounting, quotas, shaping, or `rp_filter` changes. SSH Tunnel remains `NOT_APPLICABLE_TO_SYSTEM_SSH` because its listener is the external system sshd.
- Backup restore now establishes authoritative strict Mieru firewall state before starting wildcard Mieru runtimes; uninstall stops Mieru before clearing that owned table. Forward backend switches preserve Profile, port, Display, Target, and enforcement and restore the old data plane on failure.
- Pinned the shared NoBrand Xray runtime to exact 26.3.27 Linux amd64/arm64 assets with official SHA-256 verification. REALITY uses current `target` server semantics; the legacy Sudoku product remains plain VLESS/TCP/FinalMask with `security=none` and no VLESS Encryption.
- Changed default Mieru install/upgrade resolution to the highest official strict-semver stable release (`draft=false`, `prerelease=false`). A transaction pins exact release metadata, platform asset, API digest, official checksum manifest, downloaded bytes, and installed runtime identity; explicit versions remain pinned overrides.
- Qualified Mieru 3.36.0 as the 2026-09-01 latest stable and last-known-good fallback. Only metadata-fetch failure may use that explicit fallback warning; malformed metadata or an invalid/missing/duplicate asset fails closed. Upgrade rollback restores the previous managed binary, users, services, ports, and credentials.
- Set `PROTOCOL_FEATURE_FREEZE=true`: VLESS REALITY is the final planned protocol feature for 3.2.

### Fixed

- Fixed the TUIC Mihomo exporter to use rule mode so exported configurations keep proxy traffic on the selected TUIC transport instead of permitting a direct bypass.
- Fixed Hysteria2 and VLESS/Sudoku automatic Display Endpoint resets so they resolve through each node's stored Ingress Profile rather than falling back to default-route metadata.
- Redacted REALITY `privateKey`, public material, UUID, short IDs, password, and auth values from Xray validation diagnostics, and made REALITY systemd/OpenRC template replacement/removal fail closed for unowned files.
- Fixed first-use ingress and Forward administrative action ordering so the schema-v3 ownership root is initialized before the lock directory; dispatchers preserve exact action failure status and release only their own re-entrant lock level.
- Fixed BusyBox/Alpine administrative locking by using bounded `timeout` around BusyBox `flock`, and fixed interactive enforcement request leakage between Profile menu operations.

### Known limitations

- Hysteria2: Normal HTTPS/TCP use tested PASS. Some larger SOCKS5 UDP datagrams may experience integrity/time-out issues. This is not classified as Dual-specific, and no upstream defect has been confirmed.
- Port Forward: maximum usable raw UDP datagram size depends on the provider, NAT, tunnel, and Internet path. NoBrand transparently forwards application datagrams without fragmenting, resizing, or clamping them; a controlled backend path can therefore pass a tested size that a particular external path drops.

## 3.1.0 — 2026-08-31

### Added

- Added SSH Tunnel over the machine's existing OpenSSH sshd, with one locked system account and Ed25519 keypair per user, centralized authorized keys, forwarding-only Match policy, `-L`/`-D`/`-R`, `GatewayPorts=no`, host-key fingerprint discovery, strict pinned `known_hosts` export, and explicit private-key export.
- Added a two-phase SSH policy watchdog. Install, update, restore, module uninstall, and unified uninstall require candidate `sshd -t`/`sshd -T`, reload, and confirmation from a brand-new administrator SSH connection before rollback is cancelled or destructive work continues.
- Added TUIC v5 using a NoBrand-owned official sing-box runtime, isolated named instances, multiple UUID/password users, P-256 self-signed TLS, UDP firewall ownership, stable/latest/pinned runtime channels, and Mihomo/sing-box exporters.
- Added Port Forward as a Common Network Feature with a unified schema-v3 rule model, transport-aware Common Port ownership, metadata-only Display Endpoint, CLI/menu CRUD, enable/disable, Doctor, versioned JSON export/import, and transactional backend switching.
- Added an nftables backend for IPv4 TCP/UDP/BOTH DNAT, MASQUERADE default, Preserve Source advanced mode, one marked NoBrand-owned table, atomic candidate application, and ownership/refcount-aware `net.ipv4.ip_forward` persistence.
- Added a Realm backend using the official Realm v2.9.6 musl runtime, GitHub and pinned SHA-256 verification, one `nobrand-realm` systemd/OpenRC daemon, generated multi-endpoint config, IP/IPv6/domain targets, DNS, through/interfaces, Proxy Protocol, transports, extra remotes, load-balancing algorithms, and weights.
- Added real Forward runtime suites for official Realm TCP/UDP/BOTH/domain/multi-rule/advanced configuration, nftables namespace MASQUERADE/Preserve Source and external-table preservation, and nftables→Realm→nftables data-plane switching with induced candidate rollback.
- Added real OpenSSH and TUIC runtime suites. TUIC covers sing-box and Mihomo TCP plus SOCKS5 UDP ASSOCIATE at 64/512/1200/1400 bytes; SSH covers authentication, distinct UID/key isolation, forwarding, session denial, rotation, backup/restore, watchdog, and uninstall.
- Added Docker-daemon-free Debian/Ubuntu/Rocky/Alpine rootfs qualification, repository sanitization, ordinary-output secret checks, and SSH/TUIC install/restore failure injection.

### Changed

- Kept `schema_version=3`; SSH Tunnel, TUIC, and Forward are optional schema-v3 modules, so a valid 3.0 state remains valid and byte-stable when the new modules are absent.
- Unified nodes, status, Doctor, menus, backup/restore, and uninstall now include TUIC v5, SSH Tunnel, Forward nftables, and Forward Realm.
- The shared config root and SSH config root use traverse-only mode 0711 so sshd can read centralized public keys after switching identity; protocol secret directories remain 0700 and secret files remain 0600.
- Unified restore now snapshots and rolls back TUIC runtime/service-template and SSH sshd-config/Linux-account side effects in addition to state/config.
- Unified restore reconstructs Forward's official Realm runtime and restores the nftables table, Realm service/config, sysctl ownership, firewall bindings, and authoritative state transactionally.
- Unified uninstall pauses all other protocol removal until SSH policy removal is confirmed from a new administrator session.

### Fixed

- Fixed TUIC active-service candidate acceptance, which previously interpreted a successful restart/listener/ownership group as transaction failure.
- Fixed complete TUIC shared-runtime rollback after a later instance restart or state commit failure.
- Fixed SSH policy apply/reload and removal rollback, group/user creation cleanup, and account deletion state-write recovery.
- Fixed SSH centralized authorized-key traversal permissions discovered by a real sshd authentication test.
- Fixed service detection in chroot/container environments by requiring a live systemd runtime before choosing `systemctl` reload.
- Fixed jq 1.6 compatibility by avoiding the reserved `label` identifier in SSH user JSON generation.
- Fixed Forward ownership boundaries so same-name external nftables tables, Realm service/runtime paths, and sysctl fragments fail closed instead of being replaced or removed.
- Fixed Realm candidate validation so temporary free listeners are probed without stopping the active Realm data plane first; failed runtime/service/listener acceptance restores every Forward external side effect.
- Fixed Realm advanced validation for DNS nameserver and extra-remote socket addresses, integer timeout/weight bounds, balance target counts, and global DNS consistency.
- Fixed Realm domain/IPv6 to nftables switching so it always requires an explicit IPv4 target and never resolves a domain once and pins the result.
- Fixed `forward modify --port` so an automatic Display Endpoint follows the new listener port while an explicitly customized Display Endpoint remains unchanged.
- Fixed unified Forward restore so a missing NoBrand-owned sysctl fragment is reconstructed from valid ownership state, while a symlink, foreign file, or mismatched content continues to fail closed.

### Validation status

- Final unit/transaction, warning-level ShellCheck, real upstream runtime, deterministic-build, repository-sanitization, and Debian/Ubuntu/Rocky/Alpine platform gates pass.
- Real-machine qualification passes the exact 3.1.0 candidate for upgrade preservation, all supported protocols, TUIC TCP/UDP, SSH Tunnel SOCKS5, nftables/Realm Forward, backend switching and rollback, backup/restore, unified uninstall, fresh reinstall, external-resource preservation, and final production-style health.
- `LOCAL_TEST_GATE=PASS`, `REAL_MACHINE_GATE=PASS`, and `PROTOCOL_FEATURE_FREEZE=true`. Snell v5 QUIC Proxy Mode remains OFF and its official QUIC wire remains NOT VERIFIED.

## 3.0.0 — 2026-08-28

### Unified clean architecture

- Reduced the public surface to one release asset (`install-nobrand.sh`), one canonical command (`nobrand`), and one short symlink (`nb -> nobrand`).
- Removed the second installer, management wrappers named after the Mieru runtime, basename compatibility routing, raw-main installation fallback, and compatibility build artifacts.
- Introduced the authoritative `/var/lib/nobrand-oneclick/` root with an exact `schema_version=3` / `ownership=nobrand-v3` marker and root-only permissions.
- Legacy Mieru and previous NoBrand state now fail closed without being read, imported, converted, deleted, or modified. Help and version remain state-independent.
- Unified backup/restore and uninstall now cover Mieru, Snell, Hysteria2, VLESS/Sudoku, and common owned resources while preserving pre-existing/external resources.

### Full Mieru parity

- Preserved the mature Mieru Profile, TCP/UDP/BOTH, MTU, Multiplexing, Handshake, Traffic Pattern, Low Entropy, version-channel, multi-user, isolated-v2, quota, expiry, tc/rate, BBR/FQ, firewall, exporter, diagnostics, backup, systemd, and OpenRC behavior.
- Added an exhaustive parity inventory plus a frozen v2.2.1 authority fixture and golden tests for defaults, Profiles, Mita server JSON, official client JSON, `mierus://`, Mihomo YAML, Endpoint, and port semantics.
- Moved the official upstream Mita binary to an explicit NoBrand-managed runtime path. The runtime keeps its upstream name but is not a management command.
- Added host-only and port-only Mieru Display Endpoint updates by merging the unchanged effective half into a complete validated pair; Endpoint updates remain isolated from config, PID, listener, firewall, tc, and quota.

### Protocol and safety hardening

- Snell support is strictly v4/v5. Removed active v6 state/runtime/service migration and old QUIC-field migration code; no hidden v1/v2/v3/v6 install path exists.
- Preserved Snell v5 QUIC exposure semantics: OFF by default, TCP always managed, same-number UDP ownership only when explicitly enabled.
- Preserved Xray Hysteria2 semantics and Plain VLESS + FinalMask/Sudoku over TCP with `VLESS_ENCRYPTION_ENABLED=false`.
- Added schema-v3, command-topology, missing-CLI-value, unified-uninstall ownership, and Mieru Endpoint isolation regressions.
- Renamed distribution compatibility smoke entry points to platform smoke tests and updated CI to validate only the canonical artifacts.

## 1.3.0 — 2026-08-28

### Removed

- Removed Snell v6 after its one permitted final public-path qualification returned 3/20 HTTPS and failed both download and upload through the forced public entry.
- Removed active v6 menu, CLI, resolver, download, runtime, config, state, service, exporter, Doctor, nodes, backup/restore and upgrade product paths. Historical migration/negative tests and release records remain intentionally.

### Added

- Added Snell v5 `--quic on|off` installation and `set-quic` controls; non-interactive v5 defaults to OFF when omitted, while v4 rejects QUIC ON.
- Added explicit `quic_proxy_enabled` and `managed_udp` state, same-number UDP ownership, same-process TCP/UDP listener acceptance and Doctor/nodes visibility.
- Added native Hysteria2 Mihomo and sing-box exports and completed NoBrand-exporter → transfer → config-check → real-client round trips.
- Added Mihomo 1.19.30 / sing-box 1.14.0-rc.1 20-request public connectivity, 256 MiB download/upload, restart recovery, packet-capture and resource matrices, plus Mieru/Xray reference-client controls.
- Added exact removed-v6 migration tests and comprehensive QUIC install/toggle/firewall/rollback/endpoint/backup/Doctor tests.

### Changed

- Snell product scope is now v5 Recommended/Default and v4 Compatibility only.
- Snell v5 QUIC OFF owns TCP only even when the official runtime keeps a local auxiliary UDP socket; QUIC ON owns TCP and same-number UDP without rewriting server config, restarting service or rotating PSK.
- Snell v5 automatic port allocation checks both TCP and UDP when QUIC ON is requested.
- sing-box exports a v5 non-QUIC server using its upstream v4-compatible client wire expression; Mihomo ordinary `udp: true` is documented separately from official QUIC Proxy Mode.
- Normalized legacy v4/v5 state to explicit false QUIC fields without inferring user choice from a runtime UDP socket.

### Fixed

- Fixed the Snell install acceptance condition that could invert a successful service/listener check into rollback.
- Fixed legacy QUIC state normalization and fail-closed handling for invalid or contradictory boolean state.
- Fixed exact v6 migration ownership boundaries so cleanup never infers same-number UDP ownership or touches an unrelated HY2 rule.
- Fixed exporter return propagation and exporter fields discovered by real Mihomo/sing-box parsing and launch tests.
- Preserved bidirectional transactional rollback when QUIC firewall or state persistence fails.

### Validation

- Docker Debian 12 unit and runtime suites pass, including official Xray 26.3.27 and Surge Snell v4.1.1/v5.0.1 data-plane/listener checks and a removed-v6 negative download assertion.
- The 1.3.0 real-client report records raw baseline, every successful/failed run, HTTP 429 environment blocks, cold-start sensitivity and server/client restart outcomes without promoting unsupported or blocked combinations to PASS.

## 1.1.0 — 2026-08-27

- Added Plain VLESS + FinalMask + Sudoku over TCP with isolated config/state/service and the existing transport-aware Common Port and Display Endpoint layers.
- Reused the NoBrand-owned Xray-core binary while keeping HY2 and VLESS processes, state, config, and services isolated.
- Explicitly removed the planned VLESS Encryption dependency: no key-generation subcommand, encryption/decryption key pair, ML-KEM, xorpub, method, RTT, or ticket state.
- Added Xray client JSON and VLESS URL export using Display Endpoint; endpoint-only updates do not touch server config, listener, service, PID, or firewall.
- Added an atomic shared-Xray upgrade transaction that validates both configs, accepts both active listeners, and restores binary plus both state files on failure.
- Added jq-canonical Xray-OneClick Sudoku golden coverage, Encryption-absence checks, systemd/OpenRC generation, lifecycle/idempotency/remove/rollback tests, and a real Xray FinalMask/Sudoku localhost data plane.
- Added VLESS to unified nodes/status/doctor/backup/uninstall, the top menu, the complete 1–11 protocol submenu, CLI aliases, documentation, and CI.
- Fixed boolean state getters so an explicit `enabled=false` is preserved instead of being mistaken for a missing value.
- Reserved the default-route IPv4 tail block base `xx00` in Common Port so an outer NAT/DNAT SSH or management port that is invisible to guest socket inspection cannot be auto-selected by a proxy.
- Rejected the reserved tail-base `xx00` for explicit TCP and UDP listener requests as well as automatic allocation; the automatic pool remains `xx01-xx99`.
- Documented the official Snell v5 same-port auxiliary UDP listener as upstream runtime behavior while keeping NoBrand canonical ownership, nodes, and firewall management on TCP.
- Kept Snell v6 classified as Experimental independently of upstream Beta/RC/GA labeling, and documented the known environment-dependent public-path behavior without turning it into a static Doctor failure.
- Added a strict NoBrand `--version` response, rejected unknown or surplus top-level CLI arguments, and made the build fail when any `src/*.sh` module is omitted or duplicated in the ordered manifest.
- Completed destructive IPLC/Debian validation, including real TTY, six-protocol 20/20 public E2E, restart/lifecycle/Endpoint/backup/remove-reinstall checks, and final simultaneous regression; the later external Snell v6 public-payload blackhole is retained as `ENVIRONMENT BLOCKED` in the validation report instead of being promoted to PASS.

## 1.0.0 — 2026-08-27

- Fused the mature Mieru OneClick architecture with official Snell v4/v5/v6 and Xray-core Hysteria2.
- Added transport-aware Common Port Registry and strict Real/Display Endpoint separation.
- Preserved Mieru isolated-v2, multi-user, quota, tc, export, backup, service, firewall and CLI behavior.
- Added isolated Xray HY2 with P-256, Salamander, atomic rollback and golden tests.
- Added official Surge Snell resolver, multi-instance services/state, release metadata, exporters and rollback.
- Added unified menu/nodes/status/doctor/backup and Debian/Ubuntu/Rocky/Alpine + real runtime tests.
- Relicensed the fused project under GPL-3.0 while preserving Mieru MIT attribution.
