# shellcheck shell=bash
# ---------- One NoBrand-owned Splicore artifact, daemon and transaction ----------
# nb_splicore_python is embedded by scripts/build.sh from runtime/splicore.py.
# Forward runtime upgrade/restore flags verbatim. Generic --yes must never
# imply --acknowledge-current-state for a pre-witness database.
nb_splicore_require_platform() {
  if [ "$(uname -s)" = Linux ]; then
    case "$(uname -m)" in x86_64|amd64) return 0 ;; esac
  fi
  printf '[错误 / Error] ARCH_UNSUPPORTED: 不支持当前架构，仅支持 Linux amd64 (x86_64)\n' >&2
  return 1
}

nb_splicore_legacy_notice() {
  cat >&2 <<'NOBRAND_LEGACY_NOTICE'
Legacy NoBrand multi-core installation detected.
Automatic in-place migration is not supported by this version.
No changes were made.

Recommended:
1. Back up current client information.
2. Remove the legacy installation using the matching legacy NoBrand version.
3. Perform a clean installation.
4. Import/use the newly generated client profiles.
NOBRAND_LEGACY_NOTICE
}

nb_splicore_json_marker() {
  [ -f "$1" ] && command -v python3 >/dev/null 2>&1 || return 1
  python3 - "$1" "$2" "$3" <<'NOBRAND_MARKER_PY'
import json, sys
try:
    with open(sys.argv[1], encoding="utf-8") as stream:
        data = json.load(stream)
    valid = isinstance(data, dict) and data.get(sys.argv[2]) == sys.argv[3]
except (OSError, ValueError):
    valid = False
sys.exit(0 if valid else 1)
NOBRAND_MARKER_PY
}

nb_splicore_legacy_preflight() {
  # Read only, dependency free, and before locks, packages, recovery or bootstrap.
  local path registry="${NOBRAND_STATE_DIR}/state.json" system="${NOBRAND_SYSTEM_ROOT:-}"
  local -a owned_paths=(
    "${NOBRAND_STATE_DIR}/mieru/install-state.env" "${NOBRAND_STATE_DIR}/mieru/users.json"
    "${NOBRAND_STATE_DIR}/mieru/.installed" "${NOBRAND_STATE_DIR}/hysteria2/state.json"
    "${NOBRAND_STATE_DIR}/tuic/runtime.json" "${NOBRAND_STATE_DIR}/snell/instances"
    "${NOBRAND_STATE_DIR}/tuic/instances" "${NOBRAND_STATE_DIR}/vless-reality/instances"
    "${NOBRAND_CONFIG_DIR}/hysteria2/config.json" "${NOBRAND_CONFIG_DIR}/vless-reality/instances"
    "${NOBRAND_LIB_DIR}/bin/mita" "${NOBRAND_LIB_DIR}/bin/sing-box"
    "${NOBRAND_LIB_DIR}/bin/hysteria" "${NOBRAND_LIB_DIR}/mieru-instance-run"
    "${NOBRAND_LEGACY_MIERU_STATE_DIR}"
    "${MITA_INSTANCE_SYSTEMD_TEMPLATE}" "${NOBRAND_SNELL_SYSTEMD_TEMPLATE}"
    "${NOBRAND_TUIC_SYSTEMD_TEMPLATE}" "${NOBRAND_REALITY_SYSTEMD_TEMPLATE}"
    "${NOBRAND_HY2_SYSTEMD_SERVICE}" "${NOBRAND_HY2_OPENRC_SERVICE}"
  )
  for path in "${owned_paths[@]}" \
    "${system}"/etc/systemd/system/nobrand-mieru*.service "${system}"/etc/systemd/system/nobrand-mieru*.timer \
    "${system}"/etc/systemd/system/nobrand-snell@*.service "${system}"/etc/systemd/system/nobrand-tuic@*.service \
    "${system}"/etc/systemd/system/nobrand-vless-reality@*.service \
    "${system}"/etc/init.d/nobrand-mieru-* "${system}"/etc/init.d/nobrand-snell-* \
    "${system}"/etc/init.d/nobrand-tuic-* "${system}"/etc/init.d/nobrand-vless-reality-*; do
    case "$path" in /etc/*|/var/lib/mita-oneclick) path="${system}${path}" ;; esac
    if [ -e "$path" ] || [ -L "$path" ]; then
      nb_splicore_legacy_notice
      return 1
    fi
  done
  # Historical Xray deployments are evidence for read-only refusal only.
  for path in "$NOBRAND_XRAY_BIN" "$NOBRAND_XRAY_ASSET_DIR" "$NOBRAND_VLESS_STATE_FILE" "$NOBRAND_VLESS_CONFIG_FILE" \
      "${NOBRAND_VLESS_SYSTEMD_SERVICE}" "${NOBRAND_VLESS_OPENRC_SERVICE}"; do
    case "$path" in /etc/*) path="${system}${path}" ;; esac
    if [ -e "$path" ] || [ -L "$path" ]; then
      nb_splicore_legacy_notice
      return 1
    fi
  done
  if [ -e "$registry" ] || [ -L "$registry" ]; then
    if [ -L "$registry" ] || ! nb_splicore_json_marker "$registry" architecture splicore-native; then
      nb_splicore_legacy_notice
      return 1
    fi
  fi
  path="${NOBRAND_STATE_DIR}/splicore/current"
  if [ -e "$path" ] || [ -L "$path" ]; then
    if [ -L "$path" ]; then
      nb_splicore_json_marker "$path/desired.json" architecture splicore-native || { nb_splicore_legacy_notice; return 1; }
    else
      nb_splicore_json_marker "$path" owner nobrand-splicore-pointer-v1 || { nb_splicore_legacy_notice; return 1; }
    fi
  fi
}

nb_splicore_call() (
  export NOBRAND_STATE_DIR NOBRAND_CONFIG_DIR NOBRAND_LIB_DIR NOBRAND_LIFECYCLE_DIR
  export NOBRAND_LIFECYCLE_LOCK_FILE NOBRAND_LIFECYCLE_TX_FILE
  export PORT ADVERTISE_HOST ADVERTISE_PORT USERNAME PASSWORD PROTOCOL MTU
  export MULTIPLEXING HANDSHAKE_MODE TRAFFIC_PATTERN LOW_ENTROPY_MODE
  export USER_QUOTA_MB USER_EXPIRE USER_BANDWIDTH_MBPS USER_PACKAGE
  export PROFILE PROFILE_CLI MTU_CLI MULTIPLEXING_CLI HANDSHAKE_CLI TRAFFIC_CLI LOW_ENTROPY_CLI
  export PROTOCOL_CLI PORT_CLI PASSWORD_CLI ADVERTISE_CLI
  export TS_USER TS_UDP TS_HTTPHT TS_CREDENTIAL_FILE TS_BANDWIDTH
  export WG_PEER WG_MTU WG_SUBNET WG_POLICY WG_NEW_NAME WG_DNS
  export SS2022_METHOD SS2022_KEY SS2022_UDP
  export SNELL_VERSION SNELL_PSK SNELL_QUIC_PROXY TUIC_SNI TUIC_USER HY2_SNI SCRIPT_VERSION
  export SNELL_PSK_PROFILE SNELL_PSK_LENGTH
  export VLESS_REALITY_TARGET VLESS_REALITY_TARGET_PORT NOBRAND_SPLICORE_LISTEN NOBRAND_SPLICORE_INGRESS_ID
  export NOBRAND_SPLICORE_EXPORT_FORMAT NOBRAND_SPLICORE_CLIENT_VERSION
  export NOBRAND_SPLICORE_DISPLAY_PORT_POLICY
  export SOCKS5_ALLOW_CLEARTEXT_REMOTE SOCKS5_UDP SOCKS5_UDP_LISTEN SOCKS5_UDP_ADVERTISE SOCKS5_UDP_PORT_RANGE
  NOBRAND_SPLICORE_MANAGER_SOURCE="$(nobrand_manager_source_path 2>/dev/null || true)"
  export NOBRAND_SPLICORE_MANAGER_SOURCE
  command -v python3 >/dev/null 2>&1 || {
    printf '[错误] Splicore 管理需要 python3；请安装项目公共依赖。\n' >&2
    return 1
  }
  nb_splicore_python "$@"
)

nb_splicore_installed() {
  [ -L "${NOBRAND_STATE_DIR}/splicore/current" ] \
    && [ -f "${NOBRAND_STATE_DIR}/splicore/current/desired.json" ] \
    && LC_ALL=C grep -Eq '"architecture"[[:space:]]*:[[:space:]]*"splicore-native"' \
      "${NOBRAND_STATE_DIR}/splicore/current/desired.json"
}

nb_socks5_is_loopback() {
  python3 -c 'import ipaddress, sys; a = ipaddress.ip_address(sys.argv[1]); a = getattr(a, "ipv4_mapped", None) or a; sys.exit(not a.is_loopback)' "$1"
}

nb_socks5_prepare_listen() {
  local listen="$INGRESS_LISTEN_HOST" requested
  if [ "$INGRESS_PROFILE_ID" = "$NOBRAND_LEGACY_INGRESS_PROFILE_ID" ]; then listen=127.0.0.1; fi
  requested="$SOCKS5_LISTEN"
  if [ -z "$requested" ] && [ "${INGRESS_ENFORCEMENT_RESOLVED:-}" != strict ] && [ "$YES" -ne 1 ]; then
    read_tty requested "$(t "SOCKS5 TCP 监听 IP [$listen]: " "SOCKS5 TCP listen IP [$listen]: ")" literal || return 1
  fi
  requested="${requested:-$listen}"
  if [[ "$requested" == *%* ]] || ! valid_ip_literal "$requested"; then
    die "$(t 'SOCKS5 TCP 监听地址必须是 IPv4 或 IPv6。' 'SOCKS5 TCP listen address must be an IPv4 or IPv6 literal.')"
    return 1
  fi
  requested="$(nb_normalize_endpoint_host "$requested")" || return 1
  if [ "${INGRESS_ENFORCEMENT_RESOLVED:-}" = strict ] && [ "$requested" != "$listen" ]; then
    die "$(t 'TCP 监听 IP 必须与严格入口配置的地址一致。' 'The TCP listen IP must match the strict ingress profile.')"
    return 1
  fi
  if ! nb_socks5_is_loopback "$requested" && [ "$SOCKS5_ALLOW_CLEARTEXT_REMOTE" -ne 1 ]; then
    if [ "$YES" -eq 1 ]; then
      die "$(t '非回环 SOCKS5 需要 --allow-cleartext-remote，确认使用可信线路或访问控制。' \
        'Non-loopback SOCKS5 requires --allow-cleartext-remote to confirm a trusted or access-controlled network.')"
      return 1
    fi
    confirm 'SOCKS5 凭据和流量为明文。已限制在可信线路或有访问控制的网络中，确认启用非回环监听？[y/N] ' \
      'SOCKS5 credentials and traffic are cleartext. Confirm that access is restricted to a trusted or access-controlled network? [y/N] ' n || return 1
    SOCKS5_ALLOW_CLEARTEXT_REMOTE=1
  fi
  NOBRAND_SPLICORE_LISTEN="$requested"
}

nb_socks5_prompt_udp_mode() {
  local choice
  read_tty choice "$(t 'UDP ASSOCIATE  1) 开启  2) 关闭（默认） [1-2]: ' \
    'UDP ASSOCIATE  1) Enable  2) Disable (default) [1-2]: ')" || return 1
  case "${choice:-2}" in 1) SOCKS5_UDP=on ;; 2) SOCKS5_UDP=off ;; *) return 1 ;; esac
}

nb_socks5_prompt_relay() {
  local bind="$1" display="$2" existing="${3:-}"
  if [ -n "$existing" ] && [ "$existing" != null ]; then
    printf '%s\n' "$existing" | jq -c . || return 1
    t '回车保留当前值。' 'Enter keeps the current value.'
  elif nb_socks5_is_loopback "$bind"; then
    t '回车使用回环地址和系统分配的端口。' 'Enter uses the loopback address and OS-assigned ports.'
  else
    t "非回环需要对外地址和端口范围。客户端入口为 $display。NAT 须将声明的 UDP 端口逐一映射到同号端口。" \
      "Remote relay needs an advertised address and port range. The client endpoint is $display. NAT must map each UDP port to the same internal port."
  fi
  read_tty SOCKS5_UDP_LISTEN "$(t "UDP Relay 监听 IP [TCP 地址 $bind]: " "UDP relay listen IP [TCP address $bind]: ")" literal || return 1
  read_tty SOCKS5_UDP_ADVERTISE "$(t 'UDP Relay 对外 IP 或域名: ' 'UDP relay advertised IP or domain: ')" literal || return 1
  read_tty SOCKS5_UDP_PORT_RANGE "$(t 'UDP Relay 端口范围 FIRST-LAST（回环可用 auto）: ' \
    'UDP relay port range FIRST-LAST (auto on loopback): ')" literal || return 1
}

nb_socks5_udp_interactive() {
  local operation="$1" selector="$2" node
  [ "$YES" -ne 1 ] || return 0
  case "$operation" in install|set-udp|set-udp-relay) ;; *) return 0 ;; esac
  if [ "$operation" != set-udp-relay ]; then
    [ -n "$SOCKS5_UDP" ] || nb_socks5_prompt_udp_mode || return 1
    [ "$SOCKS5_UDP" = on ] || return 0
  fi
  [ -z "$SOCKS5_UDP_LISTEN$SOCKS5_UDP_ADVERTISE$SOCKS5_UDP_PORT_RANGE" ] || return 0
  if [ "$operation" = install ]; then
    nb_socks5_prompt_relay "$NOBRAND_SPLICORE_LISTEN" "${ADVERTISE_HOST:-${NOBRAND_SPLICORE_AUTO_HOST:-}}"
    return $?
  fi
  node="$(nb_splicore_call protocol --protocol socks5 --operation status --selector "$selector" \
    | jq -ce '.nodes | select(length == 1) | .[0]')" || return 1
  if jq -e .udp <<<"$node" >/dev/null; then
    [ "$operation" != set-udp ] || return 0
  elif [ "$operation" = set-udp-relay ]; then
    die "$(t '请先开启 UDP ASSOCIATE。' 'Enable UDP ASSOCIATE first.')"
    return 1
  fi
  nb_socks5_prompt_relay "$(jq -r .listener.host <<<"$node")" "$(jq -r .display_endpoint.host <<<"$node")" \
    "$(jq -c .udp_relay <<<"$node")"
}

nb_ss2022_prompt_options() {
  local choice
  if [ -z "$SS2022_METHOD" ]; then
    read_tty choice "$(t '加密方法: 1) AES-128-GCM  2) AES-256-GCM  3) ChaCha20-Poly1305 [默认 1]: ' \
      'Method: 1) AES-128-GCM  2) AES-256-GCM  3) ChaCha20-Poly1305 [default 1]: ')" || return 1
    case "${choice:-1}" in 1) SS2022_METHOD=2022-blake3-aes-128-gcm ;; 2) SS2022_METHOD=2022-blake3-aes-256-gcm ;;
      3) SS2022_METHOD=2022-blake3-chacha20-poly1305 ;; *) warn "$(t '无效选择' 'Invalid choice')"; return 1 ;; esac
  fi
  if [ -z "$SS2022_UDP" ]; then
    read_tty choice "$(t '传输: 1) 同端口 TCP + UDP  2) 仅 TCP [默认 1]: ' \
      'Transport: 1) TCP + UDP on the same port  2) TCP only [default 1]: ')" || return 1
    case "${choice:-1}" in 1) SS2022_UDP=on ;; 2) SS2022_UDP=off ;; *) warn "$(t '无效选择' 'Invalid choice')"; return 1 ;; esac
  fi
  [ -n "$SS2022_KEY" ] || nb_ss2022_prompt_key
}

nb_ss2022_prompt_key() {
  read_tty SS2022_KEY "$(t 'Base64 密钥（回车安全随机生成）: ' 'Base64 key (Enter to generate securely): ')" secret
}

nb_native_prepare_endpoint() {
  local protocol="$1" selector="$2" node id port owner conflict transport
  local INGRESS_PROFILE_ID
  node="$(nb_splicore_call protocol --protocol "$protocol" --operation status --selector "$selector" \
    | jq -ce '.nodes | select(length==1) | .[0]')" || return 1
  id="$(jq -er '.id' <<<"$node")" || return 1
  port="$(jq -er '.listener.port' <<<"$node")" || return 1
  owner="$protocol:$id"
  INGRESS_PROFILE_ID="$(nb_owner_ingress_profile_id "splicore:$id")" || return 1
  INGRESS_PROFILE_ID="${INGRESS_PROFILE_ID:-$NOBRAND_LEGACY_INGRESS_PROFILE_ID}"
  if [ "$ADVERTISE_CLI" -eq 0 ] && [ "$YES" -ne 1 ]; then
    nb_collect_advertise_endpoint_interactive "$protocol" "$port" || return 1
  fi
  NOBRAND_SPLICORE_DISPLAY_PORT_POLICY=custom
  if [ "$ADVERTISE_AUTO_REQUESTED" -eq 1 ]; then
    ADVERTISE_HOST="$(nb_ingress_profile_display_host "$INGRESS_PROFILE_ID" 2>/dev/null || true)"
    if [ -n "$ADVERTISE_HOST" ]; then
      ADVERTISE_PORT="$(nb_ingress_profile_display_port "$INGRESS_PROFILE_ID" "$port")" || return 1
      NOBRAND_SPLICORE_DISPLAY_PORT_POLICY="$(nb_ingress_profile_json "$INGRESS_PROFILE_ID" | jq -er .display_port_policy)" || return 1
    else
      ADVERTISE_HOST="$(public_ip)" || return 1
    fi
  fi
  if [ -z "$ADVERTISE_PORT" ]; then ADVERTISE_PORT="$port"; NOBRAND_SPLICORE_DISPLAY_PORT_POLICY=follow-actual; fi
  nb_validate_advertise_endpoint "$ADVERTISE_HOST" "$ADVERTISE_PORT" TCP || { warn "$(t '客户端展示入口无效' 'Invalid client endpoint')"; return 1; }
  ADVERTISE_HOST="$(nb_normalize_endpoint_host "$ADVERTISE_HOST")" || return 1
  ADVERTISE_PORT="$(normalize_uint "$ADVERTISE_PORT")" || return 1
  for transport in TCP UDP; do
    [ "$transport" != UDP ] || jq -e '.udp' <<<"$node" >/dev/null || continue
    conflict="$(nb_endpoint_conflict_owner "$transport" "$ADVERTISE_HOST" "$ADVERTISE_PORT" "$owner" || true)"
    [ -z "$conflict" ] || { warn "DISPLAY_ENDPOINT_CONFLICT: $conflict"; return 1; }
  done
}

nb_splicore_protocol() {
  nb_splicore_legacy_preflight || return 1
  local protocol="$1" operation="$2" selector="${3:-}" output conflict transport display_port display_host local_host="" human_output=0
  local NOBRAND_SPLICORE_DISPLAY_PORT_POLICY=""
  local sudoku_status sudoku_port_input="" sudoku_password_input=""
  local -a runtime_options=()
  if nobrand_ssh_confirmation_pending; then
    nobrand_pending_ssh_confirmation_notice
    return 1
  fi
  if [ "$operation" = set-port ]; then
    nb_valid_port "$PORT" || { die "$(t '真实监听端口必须为 1–65535。' 'The listen port must be in 1–65535.')"; return 1; }
    PORT="$(normalize_uint "$PORT")"
  fi
  # Fresh hosts must reach dependency provisioning before any Python API call.
  if [ "$protocol:$operation" = vless-sudoku:install ] && nb_splicore_installed; then
    sudoku_status="$(nb_splicore_call protocol --protocol vless-sudoku --operation status)" || return 1
    if printf '%s\n' "$sudoku_status" | jq -e --arg selector "${selector:-primary}" '.nodes[]? | select(.name==$selector or .id==$selector)' >/dev/null; then
      operation=reconfigure
      if [ "${YES:-0}" -ne 1 ] && [ "${DRY_RUN:-0}" -ne 1 ]; then
        if [ "${PORT_CLI:-0}" -eq 0 ]; then
          PORT="$(printf '%s\n' "$sudoku_status" | jq -r --arg selector "${selector:-primary}" '.nodes[] | select(.name==$selector or .id==$selector) | .listener.port')"
          read_tty sudoku_port_input "$(t '监听端口（留空保留）: ' 'Listen port (blank preserves): ')${PORT}" || return 1
          if [ -n "$sudoku_port_input" ]; then PORT="$sudoku_port_input"; PORT_CLI=1; fi
        fi
        if [ "${PASSWORD_CLI:-0}" -eq 0 ]; then
          read_tty sudoku_password_input "$(t 'Sudoku 密码（留空保留）: ' 'Sudoku password (blank preserves): ')" || return 1
          if [ -n "$sudoku_password_input" ]; then PASSWORD="$sudoku_password_input"; PASSWORD_CLI=1; fi
        fi
      fi
    fi
  fi
  if [ "$protocol" = mieru ]; then
    apply_requested_profile_preserving_cli || return 1
    case "${MTU_REQUEST:-}" in
      '') ;;
      safe) MTU=1400 ;;
      auto) printf '[错误] 请先确定 MTU，使用 1280-1500 的显式值。\n' >&2; return 1 ;;
      *) valid_mtu "$MTU_REQUEST" || return 1; MTU="$MTU_REQUEST" ;;
    esac
  fi
  if [[ "$operation" = set-endpoint && ( "$protocol" = ss2022 || "$protocol" = snell ) ]]; then
    nb_native_prepare_endpoint "$protocol" "$selector" || return 1
  elif [ "$operation" = set-endpoint ] || [ "$operation" = user-set-endpoint ]; then
    if [ "${ADVERTISE_CLI:-0}" -eq 0 ] && [ "${YES:-0}" -ne 1 ]; then
      nb_collect_advertise_endpoint_interactive "$protocol" "${NOBRAND_SPLICORE_MENU_PORT:-443}" || return 1
    fi
  fi
  if [ "$operation" = install ] || { [ "$protocol" = mieru ] && [ "$operation" = user-add ]; }; then
    if [ "${DRY_RUN:-0}" -ne 1 ]; then
      require_root || return 1
      if ! command -v python3 >/dev/null 2>&1 || ! command -v openssl >/dev/null 2>&1 \
         || ! command -v jq >/dev/null 2>&1 || ! command -v curl >/dev/null 2>&1; then
        nobrand_prepare_common deps-only || return 1
      fi
    fi
    if [ "$protocol" = mieru ]; then
      [ "${MIERU_CHANNEL_CLI:-0}" -eq 0 ] || {
        printf '[错误] 独立 Mita 版本选项不适用于固定的 Splicore；请使用 runtime --version。\n' >&2
        return 1
      }
    fi
    if [ "$protocol" = tuic ] && { [ "${TUIC_CHANNEL:-stable}" != stable ] || [ -n "${TUIC_VERSION:-}" ]; }; then
      printf '[错误] 独立 sing-box 版本选项不适用于固定的 Splicore。\n' >&2
      return 1
    fi
    if [ "${DRY_RUN:-0}" -ne 1 ]; then
      nb_prepare_ingress_request || return 1
      nb_prepare_ingress_deployment "$INGRESS_PROFILE_ID" native-bind || return 1
      if [ "$protocol" = wireguard ] && [ "${INGRESS_ENFORCEMENT_RESOLVED:-}" = strict ]; then
        die 'Splicore WireGuard 仅支持通配 UDP 监听，无法保证 strict 入口限制。'; return 1
      fi
      NOBRAND_SPLICORE_INGRESS_ID="$INGRESS_PROFILE_ID"
      NOBRAND_SPLICORE_LISTEN="$INGRESS_LISTEN_HOST"
      if [ "$protocol" = socks5 ]; then
        nb_socks5_prepare_listen || return 1
        if nb_socks5_is_loopback "$NOBRAND_SPLICORE_LISTEN"; then local_host="$NOBRAND_SPLICORE_LISTEN"; fi
      fi
      export NOBRAND_SPLICORE_LISTEN
    elif [ "$protocol" = socks5 ]; then
      NOBRAND_SPLICORE_LISTEN="${SOCKS5_LISTEN:-127.0.0.1}"
    fi
    if [ "${YES:-0}" -ne 1 ] && [ "${DRY_RUN:-0}" -ne 1 ]; then
      if [ -z "$selector" ]; then
        read_tty selector "$(t '节点名 [primary]: ' 'Node name [primary]: ')" || return 1
        selector="${selector:-primary}"
      fi
      if [ "$protocol" = mieru ] && [ "${PROTOCOL_CLI:-0}" -eq 0 ]; then
        nb_mieru_prompt_transport || return 1
      fi
      if [ "$protocol" = socks5 ]; then
        if [ -z "$USERNAME" ]; then
          read_tty USERNAME "$(t 'SOCKS5 用户名: ' 'SOCKS5 username: ')" || return 1
        fi
        if [ "${PASSWORD_CLI:-0}" -eq 0 ]; then
          read_tty PASSWORD "$(t '密码（回车安全随机生成）: ' 'Password (Enter to generate): ')" secret || return 1
        fi
      fi
      if [ "$protocol" = ss2022 ]; then
        nb_ss2022_prompt_options || return 1
      fi
      if [[ "$protocol" = mieru || "$protocol" = socks5 || "$protocol" = ss2022 || "$protocol" = snell || "$protocol" = wireguard || "$protocol" = tsudoku ]] && [ -z "${PORT:-}" ]; then
        read_tty PORT "$(t '服务端真实监听端口（回车自动分配）：' 'Server listen port (Enter to allocate): ')" || return 1
      fi
    fi
    transport=TCP
    case "$protocol" in
      tuic|hysteria2|wireguard) transport=UDP ;;
      mieru) transport="${PROTOCOL:-TCP}" ;;
      tsudoku) if [ "${TS_UDP:-on}" = force ]; then transport=UDP; fi ;;
    esac
    transport="${transport^^}"
    local allocation="$transport"
    if { [ "$protocol" = tsudoku ] && [ "${TS_UDP:-on}" = on ]; } \
      || { [ "$protocol" = ss2022 ] && [ "${SS2022_UDP:-on}" = on ]; } || { [ "$protocol" = snell ] && [ "$SNELL_VERSION" = 5 ]; }; then
      allocation=TCP+UDP
    fi
    if [ -z "${PORT:-}" ]; then
      if [ "${DRY_RUN:-0}" -eq 1 ]; then nb_prepare_ingress_request || return 1; fi
      PORT="$(nb_select_available_port "$allocation" "$INGRESS_PROFILE_ID")" || return 1
    fi
    if [ -n "${PORT:-}" ]; then
      nb_valid_port "$PORT" || { die "$(t '真实监听端口必须为 1–65535。' 'The listen port must be in 1–65535.')"; return 1; }
      PORT="$(normalize_uint "$PORT")"
      if [ "${DRY_RUN:-0}" -ne 1 ]; then
        if [ "$allocation" = TCP+UDP ] && ! nb_port_available_for_profile "$PORT" "$allocation" "$INGRESS_PROFILE_ID"; then
          warn "$(t "TCP 或 UDP 端口 ${PORT} 已占用或被保留。" "TCP or UDP port ${PORT} is occupied or reserved.")"
          return 1
        fi
        if nb_ingress_port_is_reserved "$INGRESS_PROFILE_ID" "$PORT"; then
          nb_describe_port_conflict "${transport/BOTH/TCP}" "$PORT" "$INGRESS_PROFILE_ID" >&2
          return 1
        fi
        if [ "$transport" = BOTH ]; then
          if [ "$PORT" -ge 65535 ]; then
            die "$(t 'BOTH 需要 TCP 基础端口及 UDP 基础端口 + 1。' \
              'BOTH requires the TCP base port and UDP base port + 1.')"
            return 1
          fi
          if nb_ingress_port_is_reserved "$INGRESS_PROFILE_ID" "$((PORT + 1))"; then
            nb_describe_port_conflict UDP "$((PORT + 1))" "$INGRESS_PROFILE_ID" >&2
            return 1
          fi
        fi
        nb_warn_if_outside_recommended_range "$PORT" "$INGRESS_PROFILE_ID"
      fi
    fi
    if [ "${YES:-0}" -ne 1 ] && [ "${DRY_RUN:-0}" -ne 1 ] && [ "${ADVERTISE_CLI:-0}" -eq 0 ]; then
      nb_collect_advertise_endpoint_interactive "$protocol" "$PORT" "$local_host" "$transport" || return 1
    fi
    if [ "${ADVERTISE_AUTO_REQUESTED:-0}" -eq 1 ] && [ -z "${ADVERTISE_HOST:-}" ]; then
      if [ "${DRY_RUN:-0}" -eq 1 ]; then
        NOBRAND_SPLICORE_AUTO_HOST=preview.invalid
      else
        NOBRAND_SPLICORE_AUTO_HOST="${local_host:-$(public_ip)}" || return 1
      fi
      export NOBRAND_SPLICORE_AUTO_HOST
    fi
  fi
  if [ "$operation" = install ] && [ "${DRY_RUN:-0}" -ne 1 ]; then
    if [ -n "${ADVERTISE_PORT:-}" ]; then
      NOBRAND_SPLICORE_DISPLAY_PORT_POLICY=custom
    else
      NOBRAND_SPLICORE_DISPLAY_PORT_POLICY=follow-actual
    fi
    if [ -z "${ADVERTISE_HOST:-}" ] && [ -z "$local_host" ]; then
      ADVERTISE_HOST="$(nb_ingress_profile_display_host "$INGRESS_PROFILE_ID" 2>/dev/null || true)"
      if [ -n "$ADVERTISE_HOST" ]; then
        ADVERTISE_PORT="$(nb_ingress_profile_display_port "$INGRESS_PROFILE_ID" "$PORT")"
        NOBRAND_SPLICORE_DISPLAY_PORT_POLICY="$(nb_ingress_profile_json "$INGRESS_PROFILE_ID" | jq -r '.display_port_policy')" || return 1
      fi
    fi
    if [ -n "${ADVERTISE_HOST:-}" ] && [ -z "${ADVERTISE_PORT:-}" ]; then
      ADVERTISE_PORT="$PORT"
    fi
    nb_require_explicit_endpoint_noninteractive || return 1
    display_port="${ADVERTISE_PORT:-$PORT}"
    display_host="${ADVERTISE_HOST:-${NOBRAND_SPLICORE_AUTO_HOST:-}}"
    if ! nb_validate_advertise_endpoint "$display_host" "$display_port" "$transport" || [ -z "$display_host" ]; then
      die "$(t '客户端入口需要合法的 Host 与 Port。' 'The client endpoint requires a valid Host and Port.')"
      return 1
    fi
    if [ -n "${ADVERTISE_HOST:-}" ]; then ADVERTISE_HOST="$(nb_normalize_endpoint_host "$ADVERTISE_HOST")"; fi
    display_port="$(normalize_uint "$display_port")"
    conflict="$(nb_endpoint_conflict_owner "${transport/BOTH/TCP}" "${ADVERTISE_HOST:-${NOBRAND_SPLICORE_AUTO_HOST:-}}" "$display_port" 2>/dev/null || true)"
    if [ "$allocation" = TCP+UDP ] && [ "$protocol" != snell ] && [ -z "$conflict" ]; then
      conflict="$(nb_endpoint_conflict_owner UDP "$display_host" "$display_port" 2>/dev/null || true)"
    fi
    if [ "$transport" = BOTH ] && [ -z "$conflict" ] && [ "$display_port" -lt 65535 ]; then
      conflict="$(nb_endpoint_conflict_owner UDP "${ADVERTISE_HOST:-${NOBRAND_SPLICORE_AUTO_HOST:-}}" "$((display_port + 1))" 2>/dev/null || true)"
    fi
    if [ -n "$conflict" ]; then
      warn "DISPLAY_ENDPOINT_CONFLICT: $conflict"
      return 1
    fi
  fi
  if [ "$protocol" = socks5 ] && [ "${DRY_RUN:-0}" -ne 1 ]; then
    nb_socks5_udp_interactive "$operation" "$selector" || return 1
  fi
  if [ "${YES:-0}" -ne 1 ] && [ "${DRY_RUN:-0}" -ne 1 ]; then
    case "$protocol:$operation" in
      ss2022:rotate-key)
        [ -n "$SS2022_KEY" ] || nb_ss2022_prompt_key || return 1
        ;;
      socks5:set-username)
        [ -n "$USERNAME" ] || read_tty USERNAME "$(t '新用户名: ' 'New username: ')" || return 1
        ;;
      socks5:rotate-password)
        [ "${PASSWORD_CLI:-0}" -eq 1 ] ||
          read_tty PASSWORD "$(t '新密码（回车安全随机生成）: ' 'New password (Enter to generate): ')" secret || return 1
        ;;
    esac
  fi
  [ "${DRY_RUN:-0}" -ne 1 ] || runtime_options+=(--dry-run)
  [ -z "${NOBRAND_SPLICORE_ARTIFACTS:-}" ] || runtime_options+=(--artifacts "$NOBRAND_SPLICORE_ARTIFACTS")
  output="$(nb_splicore_call protocol --protocol "$protocol" --operation "$operation" \
    --selector "$selector" "${runtime_options[@]}")" || return $?
  case "$operation:$protocol" in
    *:tsudoku|*:wireguard|*:ss2022|export:snell|install:socks5|export:socks5|export:vless-sudoku|subscription:vless-sudoku) ;;
    show:*|client-config:*|export:*|user-show:*) human_output=1 ;;
    install:*|reconfigure:vless-sudoku|user-add:mieru)
      if [ "${DRY_RUN:-0}" -ne 1 ]; then human_output=1; fi
      ;;
  esac
  if [ "$human_output" -eq 1 ]; then
    printf '%s\n' "$output" | nb_render_client_profiles || return $?
  else
    printf '%s\n' "$output"
  fi
  if { [ "$operation" = install ] || [ "$operation" = user-add ]; } && [ "${DRY_RUN:-0}" -ne 1 ]; then
    nobrand_install_manager_script || return 1
  fi
}

nb_splicore_menu_select() {
  local protocol="$1" data nodes count choice="" selected selected_id selected_name selected_port
  local state="${NOBRAND_STATE_DIR}/splicore/current/desired.json" before=""
  nobrand_menu_selection_clear
  NOBRAND_SPLICORE_MENU_PORT=""
  if [ -f "$state" ] && [ ! -L "$state" ]; then
    before="$(sha256sum <"$state" | cut -d' ' -f1)" || return 1
  fi
  data="$(nb_splicore_call protocol --protocol "$protocol" --operation status)" || return 1
  # Keep status order. A Mieru BOTH pair may list UDP before the base listener.
  nodes="$(jq -ce '
    reduce .nodes[] as $n ({}; .[$n.pair // $n.id] += [$n])
    | map((map(select(.id == .pair))[0] // .[0]) + {ids: map(.id)})' <<<"$data")" || return 1
  count="$(jq 'length' <<<"$nodes")" || return 1
  [ "$count" -gt 0 ] || { warn "$(t '尚无 Splicore 节点' 'No Splicore nodes found')"; return 1; }
  if [ "$count" -eq 1 ]; then
    selected="$(jq -c '.[0]' <<<"$nodes")" || return 1
  else
    jq -r 'to_entries[] | "  \(.key + 1)) \(.value.name) (\(.value.id))"' <<<"$nodes" || return 1
    t '  0) 返回' '  0) Back'
    while true; do
      read_tty choice "$(t '请选择节点编号，也可输入完整名称或 ID: ' 'Select a node number, full name or ID: ')" literal || return 1
      [ "$choice" != 0 ] || return 1
      selected="$(jq -c --arg input "$choice" '
        first(to_entries[] | select((.key + 1 | tostring) == $input) | .value)
        // first(.[] | select(.ids | index($input)))
        // (map(select(.name == $input)) | if length == 1 then .[0] else null end)' <<<"$nodes")" || return 1
      [ -n "$choice" ] && [ "$selected" != null ] && break
      warn "$(t '未找到唯一匹配的节点，请重新输入编号、完整名称或 ID。' 'No unique match. Enter a node number, full name or ID again.')"
    done
  fi
  selected_id="$(jq -er '.id' <<<"$selected")" || return 1
  selected_name="$(jq -er '.name' <<<"$selected")" || return 1
  selected_port="$(jq -er '.listener.port' <<<"$selected")" || return 1
  if ! nobrand_menu_selection_record splicore "$selected_id" "$selected_name" "$state" \
     || [ "$before" != "$NOBRAND_MENU_SELECTION_HASH" ]; then
    nobrand_menu_selection_clear
    warn "$(t '节点列表已变化，请重新选择。' 'The node list changed. Select the node again.')"
    return 1
  fi
  NOBRAND_SPLICORE_MENU_PORT="$selected_port"
  export NOBRAND_SPLICORE_MENU_PORT
  t "已选择节点 $selected_name ($selected_id)" "Selected node $selected_name ($selected_id)"
  case "$protocol" in snell) SNELL_NAME="$selected_id" ;; tuic) TUIC_NAME="$selected_id" ;; vless-reality) VLESS_REALITY_NAME="$selected_id" ;; esac
}

nb_splicore_prompt_port() {
  local data
  data="$(nb_splicore_call protocol --protocol "$1" --operation status)" || return 1
  printf '%s\n' "$data" | jq -er --arg id "$2" --arg real "$(t '真实监听' 'Real listener')" \
    --arg display "$(t '客户端入口' 'Display endpoint')" --arg follow "$(t '端口随监听更新' 'Port follows listener')" \
    --arg aux "$(t '同号辅助 UDP socket；不开放 UDP 防火墙' 'Auxiliary same-port UDP socket; no UDP firewall opening')" '
    def endpoint: (if .host | contains(":") then "[\(.host)]" else .host end) + ":\(.port)";
    (.nodes[] | select(.id==$id)) as $node |
    .nodes[] | select(.id==$id or ($node.pair != null and .pair==$node.pair)) |
    "  \($real) \(.listener | endpoint) /\((.transports // [.transport]) | join("+") | ascii_upcase) · \($display) \(.display_endpoint | endpoint)" +
    (if .display_port_policy=="follow-actual" then " (\($follow))" else "" end) +
    (if .protocol=="snell" and .version==5 then " · \($aux)" else "" end)' || return 1
  read_tty PORT "$(t '新的真实监听端口: ' 'New server listen port: ')" || return 1
  nb_valid_port "$PORT" || { warn "$(t '真实监听端口必须为 1–65535。' 'The listen port must be in 1–65535.')"; return 1; }
  PORT="$(normalize_uint "$PORT")"
}

nb_splicore_route_main() {
  # Consumed by main after this function returns.
  # shellcheck disable=SC2034
  NOBRAND_SPLICORE_HANDLED=1
  case "${ACTION:-}" in
    nobrand-runtime) nb_splicore_call "${NOBRAND_RUNTIME_ARGS[@]}" ;;
    nobrand-mieru-set-port) nb_splicore_protocol mieru set-port "$NOBRAND_NATIVE_SELECTOR" ;;
    nobrand-tsudoku)
      if [ "$NOBRAND_NATIVE_ACTION" = menu ]; then tsudoku_menu_loop; return $?; fi
      nb_tsudoku_run "$NOBRAND_NATIVE_ACTION" "$NOBRAND_NATIVE_SELECTOR"
      ;;
    nobrand-wg)
      if [ "$NOBRAND_NATIVE_ACTION" = menu ]; then wireguard_menu_loop; return $?; fi
      nb_wg_run "$NOBRAND_NATIVE_ACTION" "$NOBRAND_NATIVE_SELECTOR"
      ;;
    nobrand-ss2022)
      [ "$NOBRAND_NATIVE_ACTION" != menu ] || { NOBRAND_SPLICORE_HANDLED=0; return 0; }
      nb_splicore_protocol ss2022 "$NOBRAND_NATIVE_ACTION" "$NOBRAND_NATIVE_SELECTOR"
      ;;
    nobrand-socks5)
      [ "$NOBRAND_NATIVE_ACTION" != menu ] || { NOBRAND_SPLICORE_HANDLED=0; return 0; }
      nb_splicore_protocol socks5 "$NOBRAND_NATIVE_ACTION" "$NOBRAND_NATIVE_SELECTOR"
      ;;
    nobrand-snell)
      [[ "${SNELL_ACTION:-menu}" != menu && "${SNELL_ACTION:-menu}" != help ]] || { NOBRAND_SPLICORE_HANDLED=0; return 0; }
      nb_splicore_protocol snell "$SNELL_ACTION" "${SNELL_NAME:-}"
      ;;
    nobrand-tuic)
      [[ "${TUIC_ACTION:-menu}" != menu && "${TUIC_ACTION:-menu}" != help ]] || { NOBRAND_SPLICORE_HANDLED=0; return 0; }
      nb_splicore_protocol tuic "${TUIC_ACTION:-status}" "${TUIC_NAME:-}"
      ;;
    nobrand-hy2)
      [[ "${HY2_ACTION:-menu}" != menu && "${HY2_ACTION:-menu}" != help ]] || { NOBRAND_SPLICORE_HANDLED=0; return 0; }
      nb_splicore_protocol hysteria2 "$HY2_ACTION" hy2
      ;;
    nobrand-vless-reality)
      [[ "${VLESS_REALITY_ACTION:-menu}" != menu && "${VLESS_REALITY_ACTION:-menu}" != help ]] || { NOBRAND_SPLICORE_HANDLED=0; return 0; }
      nb_splicore_protocol vless-reality "$VLESS_REALITY_ACTION" "${VLESS_REALITY_NAME:-}"
      ;;
    nobrand-vless-sudoku)
      [[ "${VLESS_SUDOKU_ACTION:-menu}" != menu && "${VLESS_SUDOKU_ACTION:-menu}" != help ]] || { NOBRAND_SPLICORE_HANDLED=0; return 0; }
      local sudoku_operation="$VLESS_SUDOKU_ACTION" sudoku_selector=primary
      [ "$sudoku_operation" != smoke ] || sudoku_operation=doctor
      [ "$sudoku_operation" != subscription ] || sudoku_selector=""
      nb_splicore_protocol vless-sudoku "$sudoku_operation" "$sudoku_selector"
      ;;
    install|reconfigure|upgrade|uninstall|start|stop|restart|user-add|user-del|user-show|user-list|user-enable|user-disable|user-set-endpoint|user-set-quota|user-set-expire|user-set-rate|user-scan|user-quota-reset|profile-config|traffic-config|low-entropy-config|client-modes-config|mtu-config|version-channel)
      nb_splicore_protocol mieru "$ACTION" "${USERNAME:-${USER_DEL_NAME:-${USER_SHOW_NAME:-}}}"
      ;;
    status|doctor|client-config|show)
      nb_splicore_protocol mieru "$ACTION" "${USERNAME:-${USER_SHOW_NAME:-}}"
      ;;
    user-manage) NOBRAND_SPLICORE_HANDLED=0 ;;
    user-*|rate-status|rate-restore)
      nb_splicore_protocol mieru "$ACTION" "${USERNAME:-}"
      ;;
    *) NOBRAND_SPLICORE_HANDLED=0 ;;
  esac
}
