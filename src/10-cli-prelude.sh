if [ -z "${BASH_VERSION:-}" ]; then
  echo "[错误] 请使用 bash 运行此脚本" >&2
  if [ -f /etc/alpine-release ]; then
    echo "Alpine 默认无 bash，请先安装后执行（root 无需 sudo）：" >&2
    echo "  apk add --no-cache bash curl" >&2
    echo "  curl -fsSLO https://github.com/ike-sh/NoBrand-OneClick/releases/latest/download/install-nobrand.sh" >&2
    echo "  bash install-nobrand.sh" >&2
  else
    echo "  curl -fsSLO https://github.com/ike-sh/NoBrand-OneClick/releases/latest/download/install-nobrand.sh" >&2
    echo "  sudo bash install-nobrand.sh" >&2
  fi
  exit 1
fi

on_error() {
  if declare -F nb_lifecycle_restore_pre_mutation >/dev/null 2>&1 \
     && [ "${NOBRAND_LIFECYCLE_ACTIVE:-0}" -eq 1 ] \
     && nb_lifecycle_tx_valid \
     && [ "$(nb_lifecycle_field STATUS)" = in-progress ] \
     && [ "$(nb_lifecycle_mutation_started)" = 0 ]; then
    nb_lifecycle_restore_pre_mutation >/dev/null 2>&1 || true
  fi
  msg "[错误] 步骤失败: ${STAGE}" >&2
  exit 1
}
trap on_error ERR

usage() {
  cat <<EOF
NoBrand-OneClick ${SCRIPT_VERSION} / Splicore ${SPLICORE_VERSION}
用法 / Usage: nobrand <protocol> <action> [options]
协议 / Protocols: mieru, snell, hy2, tuic, vless-reality, vless-sudoku, socks5, ss2022, tsudoku, wg, ssh, forward
Actions: install, show, status, doctor, start, stop, restart, uninstall
Fresh install: [--port PORT] --advertise-host HOST -y
Mieru: --protocol TCP|UDP|BOTH --user NAME --password VALUE --mtu 1400
Mieru / SOCKS5: set-port --name NAME --port PORT
tsudoku install [--name NAME] [--user USER] [--udp on|off|force] [--port PORT]
  tsudoku user add|list|enable|disable|rotate|remove|bandwidth --name NAME [--user USER]
WireGuard: wg install [--name NAME] [--peer DEVICE] [--subnet CIDR] [--port PORT]
  wg peer add|list|rename|enable|disable|rotate|remove|policy --name NAME [--peer DEVICE]
  wg export --name NAME --peer DEVICE [--format conf|qr|mihomo|sing-box|surge]
SS2022: --method METHOD --udp on|off [--key BASE64]; export --name NAME --format json|uri|mihomo|sing-box
Snell: --version 4|5|6; QUIC Proxy Mode is unsupported.
REALITY: --target COVER_HOST --target-port 443; native Vision and Local Tunnel Guard.
HY2: --sni HOST; fresh TLS trust and Salamander credentials.
Native state: nobrand runtime status|doctor|backup|restore|rollback
Product backup: nobrand backup create|list|restore --file PATH
Legacy multi-core in-place migration is NOT SUPPORTED. Use a clean installation.
EOF
}

msg() { printf '%s\n' "$*"; }
warn() { msg "[警告] $*"; }
die() {
  msg "[错误] $*" >&2
  if [ "${MENU_MODE:-0}" -eq 1 ]; then
    return 1
  fi
  exit 1
}

t() {
  local zh="$1"
  local en="$2"
  if [ "$LANG_ZH" -eq 1 ]; then
    msg "$zh"
  else
    msg "$en"
  fi
}

print_banner() {
  msg ""
  t "NoBrand-OneClick / Mieru  v${SCRIPT_VERSION}" \
    "NoBrand-OneClick / Mieru  v${SCRIPT_VERSION}"
  t "作者: ${SCRIPT_AUTHOR} / https://github.com/${SCRIPT_REPO}" \
    "Author: ${SCRIPT_AUTHOR} / https://github.com/${SCRIPT_REPO}"
}

parse_nobrand_common_option() {
  case "${1:-}" in
    --yes|-y) YES=1 ;;
    --dry-run) DRY_RUN=1 ;;
    --port)
      PORT="${2:-}"
      PORT_CLI=1
      [ -n "$PORT" ] && [[ "$PORT" != --* ]] || die "--port 需要端口号"
      return 2
      ;;
    --ingress-profile)
      INGRESS_PROFILE="${2:-}"
      INGRESS_PROFILE_CLI=1
      [ -n "$INGRESS_PROFILE" ] && [[ "$INGRESS_PROFILE" != --* ]] || die "--ingress-profile 需要入口配置 ID 或名称"
      return 2
      ;;
    --advertise-host)
      ADVERTISE_HOST="${2:-}"
      ADVERTISE_CLI=1
      ADVERTISE_AUTO_REQUESTED=0
      [ -n "$ADVERTISE_HOST" ] && [[ "$ADVERTISE_HOST" != --* ]] || die "--advertise-host 需要地址"
      return 2
      ;;
    --advertise-port)
      ADVERTISE_PORT="${2:-}"
      ADVERTISE_CLI=1
      ADVERTISE_AUTO_REQUESTED=0
      [ -n "$ADVERTISE_PORT" ] && [[ "$ADVERTISE_PORT" != --* ]] || die "--advertise-port 需要端口"
      return 2
      ;;
    --advertise-auto)
      ADVERTISE_HOST=""
      ADVERTISE_PORT=""
      ADVERTISE_CLI=1
      ADVERTISE_AUTO_REQUESTED=1
      ;;
    *) return 1 ;;
  esac
  return 0
}

parse_nobrand_ingress_args() {
  INGRESS_ACTION="${1:-list}"
  [ "$#" -eq 0 ] || shift
  case "$INGRESS_ACTION" in
    create) INGRESS_ACTION=add ;;
    remove) INGRESS_ACTION=delete ;;
    default) INGRESS_ACTION='set-default' ;;
    list|show|add|modify|delete|set-default|unset-default|apply|doctor) ;;
    help|-h|--help) INGRESS_ACTION=help ;;
    *) die "未知 Ingress 操作: $INGRESS_ACTION" ;;
  esac
  if [ "$#" -gt 0 ] && [[ "$1" != --* ]]; then
    case "$INGRESS_ACTION" in show|modify|delete|set-default|apply) INGRESS_PROFILE_SELECTOR="$1"; shift ;; esac
  fi
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --id|--profile)
        INGRESS_PROFILE_SELECTOR="${2:-}"
        [ -n "$INGRESS_PROFILE_SELECTOR" ] && [[ "$INGRESS_PROFILE_SELECTOR" != --* ]] || die "$1 需要入口配置 ID 或名称"
        shift 2
        ;;
      --name)
        [ -n "${2:-}" ] && [[ "${2:-}" != --* ]] || die '--name 需要名称' || return 1
        INGRESS_NAME="$2"; INGRESS_NAME_CLI=1; shift 2
        ;;
      --type)
        [ -n "${2:-}" ] && [[ "${2:-}" != --* ]] || die '--type 需要类型' || return 1
        INGRESS_TYPE="$(printf '%s' "$2" | tr '[:upper:]' '[:lower:]')"; INGRESS_TYPE_CLI=1; shift 2
        ;;
      --interface)
        [ -n "${2:-}" ] && [[ "${2:-}" != --* ]] || die '--interface 需要网卡名' || return 1
        INGRESS_INTERFACE="$2"; INGRESS_INTERFACE_CLI=1; shift 2
        ;;
      --address)
        [ -n "${2:-}" ] && [[ "${2:-}" != --* ]] || die '--address 需要本地 IPv4' || return 1
        INGRESS_ADDRESS="$2"; INGRESS_ADDRESS_CLI=1; shift 2
        ;;
      --port-policy)
        [ -n "${2:-}" ] && [[ "${2:-}" != --* ]] || die '--port-policy 需要端口策略' || return 1
        INGRESS_PORT_POLICY="$(printf '%s' "$2" | tr '_' '-' | tr '[:upper:]' '[:lower:]')"
        INGRESS_PORT_POLICY_CLI=1; shift 2
        ;;
      --range-start) INGRESS_RANGE_START="${2:-}"; INGRESS_RANGE_START_CLI=1; shift 2 ;;
      --range-end) INGRESS_RANGE_END="${2:-}"; INGRESS_RANGE_END_CLI=1; shift 2 ;;
      --reserve|--reserved)
        [ -n "${2:-}" ] && [[ "${2:-}" != --* ]] || die "$1 需要端口或逗号分隔端口"
        INGRESS_RESERVED_PORTS="${INGRESS_RESERVED_PORTS}${INGRESS_RESERVED_PORTS:+,}${2}"
        INGRESS_RESERVED_CLI=1
        shift 2
        ;;
      --advertise-host|--display-host)
        INGRESS_DISPLAY_HOST_DEFAULT="${2:-}"; INGRESS_DISPLAY_HOST_CLI=1
        [ -n "$INGRESS_DISPLAY_HOST_DEFAULT" ] && [[ "$INGRESS_DISPLAY_HOST_DEFAULT" != --* ]] || die "$1 需要地址"
        shift 2
        ;;
      --clear-advertise-host|--clear-display-host) INGRESS_DISPLAY_HOST_DEFAULT=""; INGRESS_DISPLAY_HOST_CLI=1; shift ;;
      --display-port-policy)
        INGRESS_DISPLAY_PORT_POLICY="$(printf '%s' "${2:-}" | tr '_' '-' | tr '[:upper:]' '[:lower:]')"
        INGRESS_DISPLAY_PORT_POLICY_CLI=1; shift 2
        ;;
      --display-port) INGRESS_DISPLAY_PORT="${2:-}"; INGRESS_DISPLAY_PORT_CLI=1; shift 2 ;;
      --enable) INGRESS_ENABLED=true; INGRESS_ENABLED_CLI=1; shift ;;
      --disable) INGRESS_ENABLED=false; INGRESS_ENABLED_CLI=1; shift ;;
      --enforcement)
        INGRESS_ENFORCEMENT="$(printf '%s' "${2:-}" | tr '[:upper:]' '[:lower:]')"
        INGRESS_ENFORCEMENT_CLI=1
        shift 2
        ;;
      --apply-existing) INGRESS_APPLY_EXISTING=1; shift ;;
      --yes|-y) YES=1; shift ;;
      *) die "未知 Ingress 参数: $1" ;;
    esac
  done
  case "$INGRESS_ACTION" in
    show|modify|delete|set-default|apply) [ -n "$INGRESS_PROFILE_SELECTOR" ] || die "${INGRESS_ACTION} 需要入口配置 ID 或名称" ;;
  esac
  if [ "$INGRESS_ACTION" = add ]; then
    [ "$INGRESS_NAME_CLI" -eq 1 ] && [ -n "$INGRESS_NAME" ] \
      && [ "$INGRESS_TYPE_CLI" -eq 1 ] && [ -n "$INGRESS_TYPE" ] \
      && [ "$INGRESS_INTERFACE_CLI" -eq 1 ] && [ -n "$INGRESS_INTERFACE" ] \
      && [ "$INGRESS_ADDRESS_CLI" -eq 1 ] && [ -n "$INGRESS_ADDRESS" ] \
      && [ "$INGRESS_PORT_POLICY_CLI" -eq 1 ] && [ -n "$INGRESS_PORT_POLICY" ] \
      || die 'ingress add 非交互模式需要 --name --type --interface --address --port-policy' \
      || return 1
  fi
  ACTION="nobrand-ingress"
  NOBRAND_ARGS_HANDLED=1
}

parse_nobrand_native_args() {
  local protocol="$1" operation="$2" rc
  shift 2
  NOBRAND_NATIVE_ACTION="$operation"
  NOBRAND_NATIVE_SELECTOR=""
  case "$protocol:$operation" in
    socks5:help|socks5:-h|socks5:--help) ACTION=nobrand-help; NOBRAND_ARGS_HANDLED=1; return 0 ;;
    socks5:menu|socks5:install|socks5:status|socks5:doctor|socks5:show|socks5:export|socks5:set-port|\
    socks5:set-username|socks5:rotate-password|socks5:set-udp|socks5:set-udp-relay|\
    socks5:start|socks5:stop|socks5:remove|mieru:set-port|snell:set-port) ;;
    *) die "未知 $protocol 操作: $operation"; return 1 ;;
  esac
  while [ "$#" -gt 0 ]; do
    case "$operation:$1" in
      *:--name)
        NOBRAND_NATIVE_SELECTOR="${2:-}"
        [ -n "$NOBRAND_NATIVE_SELECTOR" ] && [[ "$NOBRAND_NATIVE_SELECTOR" != --* ]] || die "--name 需要节点名"
        shift 2 ;;
      install:--user|set-username:--user)
        USERNAME="${2:-}"
        [ -n "$USERNAME" ] && [[ "$USERNAME" != --* ]] || die "--user 需要用户名"
        shift 2 ;;
      install:--password|rotate-password:--password)
        PASSWORD="${2:-}"
        [ -n "$PASSWORD" ] && [[ "$PASSWORD" != --* ]] || die "--password 需要密码"
        PASSWORD_CLI=1
        shift 2 ;;
      install:--listen)
        SOCKS5_LISTEN="${2:-}"
        [ -n "$SOCKS5_LISTEN" ] && [[ "$SOCKS5_LISTEN" != --* ]] || die "--listen 需要 IP 地址"
        shift 2 ;;
      install:--allow-cleartext-remote)
        SOCKS5_ALLOW_CLEARTEXT_REMOTE=1
        shift ;;
      install:--udp|set-udp:--udp)
        SOCKS5_UDP="${2:-}"
        case "$SOCKS5_UDP" in on|off) ;; *) die "--udp 需要 on 或 off" ;; esac
        shift 2 ;;
      install:--udp-*|set-udp:--udp-*|set-udp-relay:--udp-*)
        [ -n "${2:-}" ] && [[ "$2" != --* ]] || die "$1 需要值"
        case "$1" in
          --udp-listen) SOCKS5_UDP_LISTEN="$2" ;;
          --udp-advertise) SOCKS5_UDP_ADVERTISE="$2" ;;
          --udp-port-range) SOCKS5_UDP_PORT_RANGE="$2" ;;
          *) die "未知 $protocol 参数: $1" ;;
        esac
        shift 2 ;;
      export:--format)
        NOBRAND_SPLICORE_EXPORT_FORMAT="${2:-}"
        case "$NOBRAND_SPLICORE_EXPORT_FORMAT" in json|mihomo|sing-box) ;; *) die "--format 需要 json、mihomo 或 sing-box" ;; esac
        shift 2 ;;
      install:--*|install:-y|set-port:--port|set-port:--dry-run|set-port:--yes|set-port:-y|\
      set-udp:--yes|set-udp:-y|set-udp-relay:--yes|set-udp-relay:-y|\
      set-username:--yes|set-username:-y|rotate-password:--yes|rotate-password:-y|remove:--yes|remove:-y)
        rc=0
        parse_nobrand_common_option "$1" "${2:-}" || rc=$?
        case "$rc" in 0) shift ;; 2) shift 2 ;; *) die "未知 $protocol 参数: $1"; return 1 ;; esac
        ;;
      *) die "未知 $protocol 参数: $1"; return 1 ;;
    esac
  done
  [ "$operation" != set-port ] || [ -n "$PORT" ] || die "--port 需要端口号"
  case "$operation" in
    show|export|set-port|set-username|rotate-password|set-udp|set-udp-relay|start|stop|remove)
      [ -n "$NOBRAND_NATIVE_SELECTOR" ] || die "--name 需要节点名"
      ;;
  esac
  ACTION="nobrand-$protocol"
  [ "$protocol" != mieru ] || ACTION="nobrand-mieru-set-port"
  NOBRAND_ARGS_HANDLED=1
}

# Native tsudoku is distinct from the existing VLESS FinalMask Sudoku mode.
parse_nobrand_tsudoku_args() {
  local op="${1:-menu}" rc
  [ "$#" -eq 0 ] || shift
  if [ "$op" = user ]; then
    op="user-${1:-list}"
    [ "$#" -eq 0 ] || shift
  fi
  case "$op" in
    help|-h|--help) ACTION=nobrand-help; NOBRAND_ARGS_HANDLED=1; return 0 ;;
    menu|install|status|show|doctor|start|stop|remove|set-port|set-endpoint|user-list|user-add|user-enable|user-disable|user-rotate|user-bandwidth|user-remove) ;;
    *) die "未知 tsudoku 操作: $op"; return 1 ;;
  esac
  NOBRAND_NATIVE_SELECTOR="" TS_USER="" TS_UDP=on TS_HTTPHT="" TS_CREDENTIAL_FILE="" TS_BANDWIDTH=""
  while [ "$#" -gt 0 ]; do
    case "$op:$1" in
      menu:*) die 'tsudoku menu 不接受参数'; return 1 ;;
      *:--name|install:--user|user-*:--user|install:--udp|install:--httpht|install:--credential-file|\
      user-add:--credential-file|user-rotate:--credential-file|install:--bandwidth|user-add:--bandwidth|user-bandwidth:--bandwidth)
        [ -n "${2:-}" ] && [[ "$2" != --* ]] || { die "$1 缺少参数"; return 1; }
        case "$1" in
          --name) NOBRAND_NATIVE_SELECTOR="$2" ;;
          --user) [ "$op" != user-list ] || { die 'user list 只需要节点名'; return 1; }; TS_USER="$2" ;;
          --udp) case "$2" in on|off|force) TS_UDP="$2" ;; *) die '--udp on|off|force'; return 1 ;; esac ;;
          --httpht) TS_HTTPHT="$2" ;;
          --credential-file) TS_CREDENTIAL_FILE="$2" ;;
          --bandwidth) TS_BANDWIDTH="$2" ;;
        esac
        shift 2 ;;
      install:--port|set-port:--port|install:--ingress-profile|install:--advertise-*|install:--dry-run|\
      set-endpoint:--advertise-host|set-endpoint:--advertise-port|*:--yes|*:-y)
        rc=0; parse_nobrand_common_option "$1" "${2:-}" || rc=$?
        case "$rc" in 0) shift ;; 2) shift 2 ;; *) die "未知 tsudoku 参数: $1"; return 1 ;; esac ;;
      *) die "未知 tsudoku 参数: $1"; return 1 ;;
    esac
  done
  case "$op" in
    menu|install|status|doctor) ;;
    *) [ -n "$NOBRAND_NATIVE_SELECTOR" ] || { die '请用 --name 指定节点'; return 1; } ;;
  esac
  case "$op" in
    install) [ "$TS_UDP" != force ] || [ -z "$TS_HTTPHT" ] || { die 'HTTPHT 源站需要 TCP，不能与 --udp force 同时使用'; return 1; } ;;
    set-port) [ -n "$PORT" ] || { die '请指定 --port'; return 1; } ;;
    set-endpoint) [ -n "$ADVERTISE_HOST" ] || { die '请指定 --advertise-host'; return 1; } ;;
    user-list) ;;
    user-*)
      [ -n "$TS_USER" ] || { die '请用 --user 指定用户'; return 1; }
      [ "$op" != user-bandwidth ] || [ -n "$TS_BANDWIDTH" ] || { die '请指定 --bandwidth 下行,上行'; return 1; } ;;
  esac
  NOBRAND_NATIVE_ACTION="$op"
  ACTION=nobrand-tsudoku
  NOBRAND_ARGS_HANDLED=1
}

# Managed WireGuard shares the native daemon, lifecycle lock and port registry.
parse_nobrand_wg_args() {
  local op="${1:-menu}" rc
  [ "$#" -eq 0 ] || shift
  if [ "$op" = peer ]; then
    op="peer-${1:-list}"
    [ "$#" -eq 0 ] || shift
  fi
  case "$op" in
    help|-h|--help) ACTION=nobrand-help; NOBRAND_ARGS_HANDLED=1; return 0 ;;
    menu|install|status|doctor|start|stop|remove|set-port|set-endpoint|set-mtu|export|peer-list|peer-add|peer-enable|peer-disable|peer-remove|peer-rotate|peer-rename|peer-policy) ;;
    show) op=status ;;
    *) die "未知 WireGuard 操作: $op"; return 1 ;;
  esac
  NOBRAND_NATIVE_SELECTOR="" NOBRAND_SPLICORE_EXPORT_FORMAT=""
  WG_PEER="" WG_MTU="" WG_SUBNET="" WG_POLICY="" WG_NEW_NAME="" WG_DNS=""
  while [ "$#" -gt 0 ]; do
    case "$op:$1" in
      menu:*) die 'wg menu 不接受参数'; return 1 ;;
      *:--name|install:--peer|peer-*:--peer|export:--peer|install:--subnet|install:--dns|install:--mtu|set-mtu:--mtu|\
      peer-rename:--new-name|install:--policy|peer-policy:--policy|peer-add:--policy|export:--format)
        [ -n "${2:-}" ] && [[ "$2" != --* ]] || { die "$1 缺少参数"; return 1; }
        case "$1" in
          --name) NOBRAND_NATIVE_SELECTOR="$2" ;;
          --peer) WG_PEER="$2" ;;
          --subnet) WG_SUBNET="$2" ;;
          --mtu) WG_MTU="$2" ;;
          --dns) WG_DNS="$2" ;;
          --new-name) WG_NEW_NAME="$2" ;;
          --policy) case "$2" in public|lan) WG_POLICY="$2" ;; *) die '--policy public|lan'; return 1 ;; esac ;;
          --format) case "$2" in conf|mihomo|sing-box|surge|qr) NOBRAND_SPLICORE_EXPORT_FORMAT="$2" ;; *) die '不支持的 WireGuard 配置格式'; return 1 ;; esac ;;
        esac
        shift 2 ;;
      install:--port|set-port:--port|install:--ingress-profile|install:--advertise-*|set-endpoint:--advertise-host|\
      set-endpoint:--advertise-port|install:--dry-run|*:--yes|*:-y)
        rc=0; parse_nobrand_common_option "$1" "${2:-}" || rc=$?
        case "$rc" in 0) shift ;; 2) shift 2 ;; *) die "未知 WireGuard 参数: $1"; return 1 ;; esac ;;
      *) die "未知 WireGuard 参数: $1"; return 1 ;;
    esac
  done
  case "$op" in
    menu|install|status|doctor) ;;
    *) [ -n "$NOBRAND_NATIVE_SELECTOR" ] || { die '请指定 --name 节点名'; return 1; } ;;
  esac
  case "$op" in
    peer-list) ;;
    export|peer-*) [ -n "$WG_PEER" ] || { die '请指定 --peer 设备名或 ID'; return 1; } ;;
  esac
  case "$op" in
    set-port) [ -n "$PORT" ] || { die '请指定 --port'; return 1; } ;;
    set-endpoint) [ -n "$ADVERTISE_HOST" ] || { die '请指定 --advertise-host'; return 1; } ;;
    set-mtu) [ -n "$WG_MTU" ] || { die '请指定 --mtu'; return 1; } ;;
    peer-rename) [ -n "$WG_NEW_NAME" ] || { die '请指定 --new-name'; return 1; } ;;
    peer-policy) [ -n "$WG_POLICY" ] || { die '请指定 --policy'; return 1; } ;;
  esac
  NOBRAND_NATIVE_ACTION="$op"
  ACTION=nobrand-wg
  NOBRAND_ARGS_HANDLED=1
}

parse_nobrand_ss2022_args() {
  local operation="${1:-menu}" rc
  [ "$#" -eq 0 ] || shift
  case "$operation" in
    help|-h|--help) ACTION=nobrand-help; NOBRAND_ARGS_HANDLED=1; return 0 ;;
    menu|install|status|show|set-port|set-endpoint|set-udp|rotate-key|export|start|stop|restart|remove|doctor) ;;
    *) die "未知 SS2022 操作: $operation"; return 1 ;;
  esac
  NOBRAND_NATIVE_SELECTOR=""
  NOBRAND_SPLICORE_EXPORT_FORMAT=""
  while [ "$#" -gt 0 ]; do
    case "$operation:$1" in
      menu:*) die 'ss2022 menu 不接受参数'; return 1 ;;
      *:--name|install:--method|install:--key|rotate-key:--key|install:--udp|set-udp:--udp|export:--format)
        [ -n "${2:-}" ] && [[ "$2" != --* ]] || { die "$1 缺少参数"; return 1; }
        case "$1" in
          --name) NOBRAND_NATIVE_SELECTOR="$2" ;;
          --method)
            case "$2" in 2022-blake3-aes-128-gcm|2022-blake3-aes-256-gcm|2022-blake3-chacha20-poly1305) SS2022_METHOD="$2" ;;
              *) die '不支持的 SS2022 method'; return 1 ;; esac ;;
          --key) SS2022_KEY="$2" ;;
          --udp) case "$2" in on|off) SS2022_UDP="$2" ;; *) die '--udp 需要 on 或 off'; return 1 ;; esac ;;
          --format) case "$2" in json|uri|mihomo|sing-box) NOBRAND_SPLICORE_EXPORT_FORMAT="$2" ;; *) die '--format 需要 json、uri、mihomo 或 sing-box'; return 1 ;; esac ;;
        esac
        shift 2 ;;
      install:--port|set-port:--port|install:--ingress-profile|install:--advertise-*|set-endpoint:--advertise-*|\
      install:--yes|install:-y|set-endpoint:--yes|set-endpoint:-y|rotate-key:--yes|rotate-key:-y|remove:--yes|remove:-y|*:--dry-run)
        rc=0; parse_nobrand_common_option "$1" "${2:-}" || rc=$?
        case "$rc" in 0) shift ;; 2) shift 2 ;; *) die "未知 SS2022 参数: $1"; return 1 ;; esac ;;
      *) die "未知 SS2022 参数: $1"; return 1 ;;
    esac
  done
  case "$operation" in
    menu|install|status|doctor) ;;
    *) [ -n "$NOBRAND_NATIVE_SELECTOR" ] || { die '--name 需要节点名'; return 1; } ;;
  esac
  [ "$operation" != set-port ] || [ -n "$PORT" ] || { die '--port 需要端口号'; return 1; }
  [ "$operation" != set-udp ] || [ -n "$SS2022_UDP" ] || { die '--udp 需要 on 或 off'; return 1; }
  NOBRAND_NATIVE_ACTION="$operation"
  ACTION=nobrand-ss2022
  NOBRAND_ARGS_HANDLED=1
}

parse_nobrand_snell_args() {
  if [ "${1:-}" = set-port ]; then
    parse_nobrand_native_args snell "$@" || return 1
    SNELL_ACTION=set-port
    SNELL_NAME="$NOBRAND_NATIVE_SELECTOR"
    return 0
  fi
  SNELL_ACTION="${1:-menu}"
  [ "$#" -eq 0 ] || shift
  case "$SNELL_ACTION" in
    v4|4) SNELL_ACTION=install; SNELL_VERSION=4; ;;
    v5|5) SNELL_ACTION=install; SNELL_VERSION=5; ;;
    v6|6) SNELL_ACTION=install; SNELL_VERSION=6; ;;
    add|create) SNELL_ACTION=install ;;
    list|nodes) SNELL_ACTION=show ;;
    delete|uninstall) SNELL_ACTION=remove ;;
    endpoint) SNELL_ACTION="set-endpoint" ;;
    quic|set-quic) SNELL_ACTION="set-quic" ;;
    menu|install|show|export|set-endpoint|remove|start|stop|restart|status|doctor|upgrade) ;;
    help|-h|--help) SNELL_ACTION=help ;;
    *) die "未知 Snell 操作: $SNELL_ACTION" ;;
  esac
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --name)
        SNELL_NAME="${2:-}"
        [ -n "$SNELL_NAME" ] || die "--name 需要节点名"
        shift 2
        ;;
      --version)
        SNELL_VERSION="${2:-}"
        [ -n "$SNELL_VERSION" ] || die "--version 需要 4、5 或 6"
        shift 2
        ;;
      --format)
        [ "$SNELL_ACTION" = export ] || { die '--format 仅用于 snell export'; return 1; }
        case "${2:-}" in json|surge|sing-box|mihomo) NOBRAND_SPLICORE_EXPORT_FORMAT="$2" ;; *) die '--format 需要 json、surge、sing-box 或 mihomo'; return 1 ;; esac
        shift 2
        ;;
      --psk)
        SNELL_PSK="${2:-}"
        [ -n "$SNELL_PSK" ] || die "--psk 需要值"
        shift 2
        ;;
      --psk-profile)
        case "${2:-}" in
          ascii|popcount) SNELL_PSK_PROFILE="$2" ;;
          *) die '--psk-profile 需要 ascii 或 popcount'; return 1 ;;
        esac
        shift 2
        ;;
      --psk-length)
        case "${2:-}" in
          32|48) SNELL_PSK_LENGTH="$2" ;;
          *) die '--psk-length 需要 32 或 48'; return 1 ;;
        esac
        shift 2
        ;;
      --quic)
        SNELL_QUIC_PROXY="${2:-}"
        [ -n "$SNELL_QUIC_PROXY" ] || die "--quic 需要 on 或 off"
        case "$SNELL_QUIC_PROXY" in
          on|off) ;;
          *) die "--quic 只支持 on 或 off" ;;
        esac
        shift 2
        ;;
      *)
        local consumed=0 rc=0
        parse_nobrand_common_option "$1" "${2:-}" || rc=$?
        case "$rc" in
          0) consumed=1 ;;
          2) consumed=2 ;;
          *) die "未知 Snell 参数: $1" ;;
        esac
        shift "$consumed"
        ;;
    esac
  done
  case "$SNELL_VERSION" in
    4|5|6) ;;
    *) die "Snell 只支持 v4、v5、v6"; return 1 ;;
  esac
  if [ -n "$SNELL_PSK_PROFILE$SNELL_PSK_LENGTH" ]; then
    [ "$SNELL_ACTION:$SNELL_VERSION" = install:6 ] || {
      die '--psk-profile 和 --psk-length 仅用于安装 Snell v6'; return 1
    }
    [ -z "$SNELL_PSK" ] || { die '自动筛选参数不能与 --psk 同时使用'; return 1; }
  fi
  [ "$SNELL_QUIC_PROXY" != on ] || { die 'Splicore 不支持 Snell QUIC Proxy Mode'; return 1; }
  [ "$SNELL_ACTION" != export ] || [ -n "$SNELL_NAME" ] || { die '--name 需要节点名'; return 1; }
  ACTION="nobrand-snell"
  NOBRAND_ARGS_HANDLED=1
}

parse_nobrand_hy2_args() {
  HY2_ACTION="${1:-menu}"
  [ "$#" -eq 0 ] || shift
  case "$HY2_ACTION" in
    add|create|reconfigure) HY2_ACTION=install ;;
    nodes) HY2_ACTION=show ;;
    delete|uninstall) HY2_ACTION=remove ;;
    endpoint) HY2_ACTION=set-endpoint ;;
    menu|install|show|set-endpoint|remove|start|stop|restart|status|doctor|upgrade) ;;
    help|-h|--help) HY2_ACTION=help ;;
    *) die "未知 Hysteria2 操作: $HY2_ACTION" ;;
  esac
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --sni)
        HY2_SNI="${2:-}"
        [ -n "$HY2_SNI" ] || die "--sni 需要域名或 IPv4"
        shift 2
        ;;
      *)
        local consumed=0 rc=0
        parse_nobrand_common_option "$1" "${2:-}" || rc=$?
        case "$rc" in
          0) consumed=1 ;;
          2) consumed=2 ;;
          *) die "未知 Hysteria2 参数: $1" ;;
        esac
        shift "$consumed"
        ;;
    esac
  done
  ACTION="nobrand-hy2"
  NOBRAND_ARGS_HANDLED=1
}

parse_nobrand_vless_sudoku_args() {
  VLESS_SUDOKU_ACTION="${1:-menu}"
  NOBRAND_SPLICORE_EXPORT_FORMAT=""
  NOBRAND_SPLICORE_CLIENT_VERSION=""
  [ "$#" -eq 0 ] || shift
  case "$VLESS_SUDOKU_ACTION" in
    add|create|reconfigure) VLESS_SUDOKU_ACTION=install ;;
    nodes) VLESS_SUDOKU_ACTION=show ;;
    delete|uninstall) VLESS_SUDOKU_ACTION=remove ;;
    endpoint) VLESS_SUDOKU_ACTION="set-endpoint" ;;
    menu|install|show|export|client-config|subscription|set-endpoint|remove|start|stop|restart|status|doctor|smoke|upgrade) ;;
    help|-h|--help) VLESS_SUDOKU_ACTION=help ;;
    *) die "未知 VLESS Sudoku 操作: $VLESS_SUDOKU_ACTION" ;;
  esac
  while [ "$#" -gt 0 ]; do
    local consumed=0 rc=0
    case "$1" in
      --format|--client-version)
        case "$VLESS_SUDOKU_ACTION" in export|subscription) ;; *) die "$1 仅用于 export / subscription" ;; esac
        [ -n "${2:-}" ] || die "$1 缺少参数"
        if [ "$1" = --format ]; then NOBRAND_SPLICORE_EXPORT_FORMAT="$2"; else NOBRAND_SPLICORE_CLIENT_VERSION="$2"; fi
        shift 2
        continue
        ;;
    esac
    parse_nobrand_common_option "$1" "${2:-}" || rc=$?
    case "$rc" in
      0) consumed=1 ;;
      2) consumed=2 ;;
      *) die "未知 VLESS Sudoku 参数: $1" ;;
    esac
    shift "$consumed"
  done
  ACTION="nobrand-vless-sudoku"
  NOBRAND_ARGS_HANDLED=1
}

parse_nobrand_vless_reality_args() {
  local consumed rc
  VLESS_REALITY_ACTION="${1:-menu}"
  [ "$#" -eq 0 ] || shift
  case "$VLESS_REALITY_ACTION" in
    add|create) VLESS_REALITY_ACTION=install ;;
    nodes) VLESS_REALITY_ACTION=show ;;
    delete) VLESS_REALITY_ACTION=remove ;;
    endpoint) VLESS_REALITY_ACTION=set-endpoint ;;
    menu|install|show|export|set-endpoint|remove|uninstall|start|stop|restart|status|doctor|upgrade) ;;
    help|-h|--help) VLESS_REALITY_ACTION=help ;;
    *) die "未知 VLESS REALITY 操作: $VLESS_REALITY_ACTION" ;;
  esac
  if [ "$#" -gt 0 ] && [[ "$1" != --* ]]; then
    case "$VLESS_REALITY_ACTION" in
      show|export|set-endpoint|remove|uninstall|start|stop|restart|status|doctor)
        VLESS_REALITY_NAME="$1"; shift ;;
    esac
  fi
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --name)
        VLESS_REALITY_NAME="${2:-}"
        [ -n "$VLESS_REALITY_NAME" ] && [[ "$VLESS_REALITY_NAME" != --* ]] \
          || die '--name 需要 VLESS REALITY 实例名称'
        shift 2
        ;;
      --target|--server-name|--sni)
        VLESS_REALITY_TARGET="${2:-}"
        [ -n "$VLESS_REALITY_TARGET" ] && [[ "$VLESS_REALITY_TARGET" != --* ]] \
          || die "$1 需要公网主机名"
        shift 2
        ;;
      --target-port)
        VLESS_REALITY_TARGET_PORT="${2:-}"
        [ -n "$VLESS_REALITY_TARGET_PORT" ] && [[ "$VLESS_REALITY_TARGET_PORT" != --* ]] \
          || die '--target-port 需要端口'
        shift 2
        ;;
      *)
        consumed=0; rc=0
        parse_nobrand_common_option "$1" "${2:-}" || rc=$?
        case "$rc" in
          0) consumed=1 ;;
          2) consumed=2 ;;
          *) die "未知 VLESS REALITY 参数: $1" ;;
        esac
        shift "$consumed"
        ;;
    esac
  done
  ACTION="nobrand-vless-reality"
  NOBRAND_ARGS_HANDLED=1
}

parse_nobrand_tuic_args() {
  local consumed rc
  TUIC_ACTION="${1:-menu}"
  [ "$#" -eq 0 ] || shift
  if [ "$TUIC_ACTION" = user ]; then
    TUIC_USER_ACTION="${1:-list}"
    [ "$#" -eq 0 ] || shift
    case "$TUIC_USER_ACTION" in
      add|create) TUIC_ACTION="user-add" ;;
      delete|del|remove) TUIC_ACTION="user-delete" ;;
      list) TUIC_ACTION="user-list" ;;
      show|export) TUIC_ACTION="user-show" ;;
      rotate|rotate-key) TUIC_ACTION="user-rotate" ;;
      *) die "未知 TUIC 用户操作: $TUIC_USER_ACTION" ;;
    esac
  else
    case "$TUIC_ACTION" in
      add|create) TUIC_ACTION=install ;;
      remove|delete) TUIC_ACTION=uninstall ;;
      endpoint) TUIC_ACTION="set-endpoint" ;;
      upgrade) TUIC_ACTION="upgrade-runtime" ;;
      menu|install|start|stop|restart|status|doctor|show|export|set-endpoint|upgrade-runtime|uninstall) ;;
      help|-h|--help) TUIC_ACTION=help ;;
      *) die "未知 TUIC 操作: $TUIC_ACTION" ;;
    esac
  fi
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --name)
        TUIC_NAME="${2:-}"
        [ -n "$TUIC_NAME" ] && [[ "$TUIC_NAME" != --* ]] || die '--name 需要 TUIC 实例名称'
        shift 2
        ;;
      --user)
        TUIC_USER="${2:-}"
        [ -n "$TUIC_USER" ] && [[ "$TUIC_USER" != --* ]] || die '--user 需要 TUIC 用户名称'
        shift 2
        ;;
      --sni)
        TUIC_SNI="${2:-}"
        [ -n "$TUIC_SNI" ] && [[ "$TUIC_SNI" != --* ]] || die '--sni 需要域名或 IPv4'
        shift 2
        ;;
      --channel)
        TUIC_CHANNEL="${2:-}"
        [ -n "$TUIC_CHANNEL" ] && [[ "$TUIC_CHANNEL" != --* ]] || die '--channel 需要 stable、latest 或 pinned'
        shift 2
        ;;
      --runtime-version|--version)
        TUIC_VERSION="${2:-}"
        TUIC_CHANNEL=pinned
        [ -n "$TUIC_VERSION" ] && [[ "$TUIC_VERSION" != --* ]] || die '--runtime-version 需要精确版本'
        shift 2
        ;;
      *)
        consumed=0 rc=0
        parse_nobrand_common_option "$1" "${2:-}" || rc=$?
        case "$rc" in
          0) consumed=1 ;;
          2) consumed=2 ;;
          *) die "未知 TUIC 参数: $1" ;;
        esac
        shift "$consumed"
        ;;
    esac
  done
  case "$TUIC_CHANNEL" in stable|latest|pinned) ;; *) die 'TUIC 通道只支持 stable、latest、pinned' ;; esac
  ACTION="nobrand-tuic"
  NOBRAND_ARGS_HANDLED=1
}

parse_nobrand_ssh_args() {
  local consumed rc
  SSH_TUNNEL_ACTION="${1:-menu}"
  [ "$#" -eq 0 ] || shift
  if [ "$SSH_TUNNEL_ACTION" = user ]; then
    SSH_TUNNEL_USER_ACTION="${1:-list}"
    [ "$#" -eq 0 ] || shift
    case "$SSH_TUNNEL_USER_ACTION" in
      add|create) SSH_TUNNEL_ACTION="user-add" ;;
      delete|del|remove) SSH_TUNNEL_ACTION="user-delete" ;;
      list) SSH_TUNNEL_ACTION="user-list" ;;
      show) SSH_TUNNEL_ACTION="user-show" ;;
      export) SSH_TUNNEL_ACTION="user-export" ;;
      rotate|rotate-key) SSH_TUNNEL_ACTION="user-rotate-key" ;;
      *) die "未知 SSH Tunnel 用户操作: $SSH_TUNNEL_USER_ACTION" ;;
    esac
  else
    case "$SSH_TUNNEL_ACTION" in
      add|create) SSH_TUNNEL_ACTION=install ;;
      remove|delete) SSH_TUNNEL_ACTION=uninstall ;;
      endpoint) SSH_TUNNEL_ACTION="set-endpoint" ;;
      menu|install|status|doctor|show|export|set-endpoint|confirm-admin|uninstall) ;;
      help|-h|--help) SSH_TUNNEL_ACTION=help ;;
      *) die "未知 SSH Tunnel 操作: $SSH_TUNNEL_ACTION" ;;
    esac
  fi
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --user)
        SSH_TUNNEL_USER="${2:-}"
        [ -n "$SSH_TUNNEL_USER" ] && [[ "$SSH_TUNNEL_USER" != --* ]] || die '--user 需要 SSH Tunnel 用户标签'
        shift 2
        ;;
      --token)
        SSH_TUNNEL_WATCHDOG_TOKEN="${2:-}"
        [ -n "$SSH_TUNNEL_WATCHDOG_TOKEN" ] && [[ "$SSH_TUNNEL_WATCHDOG_TOKEN" != --* ]] \
          || die '--token 需要看门狗令牌'
        shift 2
        ;;
      *)
        consumed=0 rc=0
        parse_nobrand_common_option "$1" "${2:-}" || rc=$?
        case "$rc" in
          0) consumed=1 ;;
          2) consumed=2 ;;
          *) die "未知 SSH Tunnel 参数: $1" ;;
        esac
        shift "$consumed"
        ;;
    esac
  done
  ACTION="nobrand-ssh-tunnel"
  NOBRAND_ARGS_HANDLED=1
}

parse_nobrand_forward_args() {
  local value
  FORWARD_ACTION="${1:-menu}"
  [ "$#" -eq 0 ] || shift
  case "$FORWARD_ACTION" in
    create) FORWARD_ACTION=add ;;
    remove) FORWARD_ACTION=delete ;;
    endpoint) FORWARD_ACTION=set-endpoint ;;
    switch) FORWARD_ACTION=switch-backend ;;
    menu|add|delete|modify|list|show|enable|disable|set-endpoint|switch-backend|doctor|export|import|upgrade-runtime|uninstall) ;;
    help|-h|--help) FORWARD_ACTION=help ;;
    *) die "未知 Port Forward 操作: $FORWARD_ACTION" ;;
  esac
  if [ "$#" -gt 0 ] && [[ "$1" != --* ]]; then
    case "$FORWARD_ACTION" in
      delete|modify|show|enable|disable|set-endpoint|switch-backend)
        FORWARD_RULE_ID="$1"; shift ;;
      export) FORWARD_EXPORT_FILE="$1"; shift ;;
      import) FORWARD_IMPORT_FILE="$1"; shift ;;
    esac
  fi
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --id|--rule|--rule-id)
        FORWARD_RULE_ID="${2:-}"
        [ -n "$FORWARD_RULE_ID" ] && [[ "$FORWARD_RULE_ID" != --* ]] || die "$1 需要规则 ID 或名称"
        shift 2
        ;;
      --name)
        FORWARD_NAME="${2:-}"
        [ -n "$FORWARD_NAME" ] && [[ "$FORWARD_NAME" != --* ]] || die '--name 需要规则名'
        shift 2
        ;;
      --note)
        FORWARD_NOTE="${2:-}"
        [[ -n "${2:-}" && "${2:-}" != --* ]] || die '--note 需要说明文字'
        shift 2
        ;;
      --backend)
        FORWARD_BACKEND="$(printf '%s' "${2:-}" | tr '[:upper:]' '[:lower:]')"
        [ -n "$FORWARD_BACKEND" ] && [[ "$FORWARD_BACKEND" != --* ]] || die '--backend 需要 nftables 或 realm'
        shift 2
        ;;
      --protocol)
        FORWARD_PROTOCOL="${2:-}"
        [ -n "$FORWARD_PROTOCOL" ] && [[ "$FORWARD_PROTOCOL" != --* ]] || die '--protocol 需要 TCP、UDP 或 BOTH'
        shift 2
        ;;
      --listen|--listen-host)
        FORWARD_LISTEN_HOST="${2:-}"
        FORWARD_LISTEN_HOST_CLI=1
        [ -n "$FORWARD_LISTEN_HOST" ] && [[ "$FORWARD_LISTEN_HOST" != --* ]] || die "$1 需要监听地址"
        shift 2
        ;;
      --port|--listen-port)
        FORWARD_LISTEN_PORT="${2:-}"
        [ -n "$FORWARD_LISTEN_PORT" ] && [[ "$FORWARD_LISTEN_PORT" != --* ]] || die "$1 需要监听端口"
        shift 2
        ;;
      --target)
        FORWARD_TARGET_HOST="${2:-}"
        [ -n "$FORWARD_TARGET_HOST" ] && [[ "$FORWARD_TARGET_HOST" != --* ]] || die '--target 需要 IPv4、IPv6 或域名'
        shift 2
        ;;
      --target-port)
        FORWARD_TARGET_PORT="${2:-}"
        [ -n "$FORWARD_TARGET_PORT" ] && [[ "$FORWARD_TARGET_PORT" != --* ]] || die '--target-port 需要端口'
        shift 2
        ;;
      --source-mode)
        FORWARD_SOURCE_MODE="$(printf '%s' "${2:-}" | tr '[:upper:]' '[:lower:]')"
        [ -n "$FORWARD_SOURCE_MODE" ] && [[ "$FORWARD_SOURCE_MODE" != --* ]] || die '--source-mode 需要 masquerade 或 preserve'
        FORWARD_SOURCE_MODE_CLI=1
        shift 2
        ;;
      --through) FORWARD_THROUGH="${2:-}"; [[ -n "${2:-}" && "${2:-}" != --* ]] || die '--through 需要出站 IP'; FORWARD_ADVANCED_CLI=1; shift 2 ;;
      --interface) FORWARD_INTERFACE="${2:-}"; [[ -n "${2:-}" && "${2:-}" != --* ]] || die '--interface 需要网络接口'; FORWARD_ADVANCED_CLI=1; shift 2 ;;
      --listen-interface) FORWARD_LISTEN_INTERFACE="${2:-}"; [[ -n "${2:-}" && "${2:-}" != --* ]] || die '--listen-interface 需要监听网络接口'; FORWARD_ADVANCED_CLI=1; shift 2 ;;
      --tcp-timeout) FORWARD_TCP_TIMEOUT="${2:-}"; [[ -n "${2:-}" && "${2:-}" != --* ]] || die '--tcp-timeout 需要秒数'; FORWARD_ADVANCED_CLI=1; shift 2 ;;
      --udp-timeout) FORWARD_UDP_TIMEOUT="${2:-}"; [[ -n "${2:-}" && "${2:-}" != --* ]] || die '--udp-timeout 需要秒数'; FORWARD_ADVANCED_CLI=1; shift 2 ;;
      --proxy-send) FORWARD_PROXY_SEND="${2:-}"; [[ -n "${2:-}" && "${2:-}" != --* ]] || die '--proxy-send 需要 true 或 false'; FORWARD_ADVANCED_CLI=1; shift 2 ;;
      --proxy-accept) FORWARD_PROXY_ACCEPT="${2:-}"; [[ -n "${2:-}" && "${2:-}" != --* ]] || die '--proxy-accept 需要 true 或 false'; FORWARD_ADVANCED_CLI=1; shift 2 ;;
      --proxy-version) FORWARD_PROXY_VERSION="${2:-}"; [[ -n "${2:-}" && "${2:-}" != --* ]] || die '--proxy-version 需要 1 或 2'; FORWARD_ADVANCED_CLI=1; shift 2 ;;
      --proxy-accept-timeout) FORWARD_PROXY_ACCEPT_TIMEOUT="${2:-}"; [[ -n "${2:-}" && "${2:-}" != --* ]] || die '--proxy-accept-timeout 需要秒数'; FORWARD_ADVANCED_CLI=1; shift 2 ;;
      --dns-mode) FORWARD_DNS_MODE="${2:-}"; [[ -n "${2:-}" && "${2:-}" != --* ]] || die '--dns-mode 需要 Realm DNS 模式'; FORWARD_ADVANCED_CLI=1; shift 2 ;;
      --dns-protocol) FORWARD_DNS_PROTOCOL="${2:-}"; [[ -n "${2:-}" && "${2:-}" != --* ]] || die '--dns-protocol 需要 tcp、udp 或 tcp_and_udp'; FORWARD_ADVANCED_CLI=1; shift 2 ;;
      --dns-nameservers) FORWARD_DNS_NAMESERVERS="${2:-}"; [[ -n "${2:-}" && "${2:-}" != --* ]] || die '--dns-nameservers 需要逗号分隔地址'; FORWARD_ADVANCED_CLI=1; shift 2 ;;
      --listen-transport) FORWARD_LISTEN_TRANSPORT="${2:-}"; [[ -n "${2:-}" && "${2:-}" != --* ]] || die '--listen-transport 需要 Realm 传输字符串'; FORWARD_ADVANCED_CLI=1; shift 2 ;;
      --remote-transport) FORWARD_REMOTE_TRANSPORT="${2:-}"; [[ -n "${2:-}" && "${2:-}" != --* ]] || die '--remote-transport 需要 Realm 传输字符串'; FORWARD_ADVANCED_CLI=1; shift 2 ;;
      --extra-targets) FORWARD_EXTRA_TARGETS="${2:-}"; [[ -n "${2:-}" && "${2:-}" != --* ]] || die '--extra-targets 需要逗号分隔 host:port'; FORWARD_ADVANCED_CLI=1; shift 2 ;;
      --balance) FORWARD_BALANCE="${2:-}"; [[ -n "${2:-}" && "${2:-}" != --* ]] || die '--balance 需要 off、roundrobin 或 iphash'; FORWARD_ADVANCED_CLI=1; shift 2 ;;
      --weights) FORWARD_WEIGHTS="${2:-}"; [[ -n "${2:-}" && "${2:-}" != --* ]] || die '--weights 需要逗号分隔权重'; FORWARD_ADVANCED_CLI=1; shift 2 ;;
      --file)
        value="${2:-}"
        [ -n "$value" ] && [[ "$value" != --* ]] || die '--file 需要路径'
        [ "$FORWARD_ACTION" = import ] && FORWARD_IMPORT_FILE="$value" || FORWARD_EXPORT_FILE="$value"
        shift 2
        ;;
      --advertise-host|--advertise-port|--advertise-auto|--ingress-profile|--yes|-y|--dry-run)
        local consumed=0 rc=0
        parse_nobrand_common_option "$1" "${2:-}" || rc=$?
        case "$rc" in 0) consumed=1 ;; 2) consumed=2 ;; *) die "未知 Forward 参数: $1" ;; esac
        shift "$consumed"
        ;;
      *) die "未知 Forward 参数: $1" ;;
    esac
  done
  ACTION="nobrand-forward"
  NOBRAND_ARGS_HANDLED=1
}

detect_nobrand_entry() {
  # Every shipped executable is the NoBrand parser. There is deliberately no
  # legacy basename branch in the 3.0 public API.
  [ "$#" -gt 0 ] || { NOBRAND_ARGS_HANDLED=1; return 0; }
  case "$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')" in
    mieru)
      shift
      if [ "$#" -eq 0 ]; then
        ACTION="nobrand-mieru-menu"
        NOBRAND_ARGS_HANDLED=1
      elif [ "$1" = set-port ]; then
        parse_nobrand_native_args mieru "$@"
      else
        # The mature Mieru option parser is an internal NoBrand subsystem.
        NOBRAND_REPARSED_ARGS=("$@")
      fi
      ;;
    snell)
      shift
      parse_nobrand_snell_args "$@"
      ;;
    tsudoku)
      shift
      parse_nobrand_tsudoku_args "$@"
      ;;
    wg|wireguard)
      shift
      parse_nobrand_wg_args "$@"
      ;;
    ss2022)
      shift
      parse_nobrand_ss2022_args "$@"
      ;;
    socks5)
      shift
      if [ "$#" -eq 0 ]; then
        parse_nobrand_native_args socks5 menu
      else
        parse_nobrand_native_args socks5 "$@"
      fi
      ;;
    hy2|hysteria2)
      shift
      parse_nobrand_hy2_args "$@"
      ;;
    vless-sudoku|sudoku)
      shift
      parse_nobrand_vless_sudoku_args "$@"
      ;;
    vless-reality|reality)
      shift
      parse_nobrand_vless_reality_args "$@"
      ;;
    tuic)
      shift
      parse_nobrand_tuic_args "$@"
      ;;
    ssh|ssh-tunnel)
      shift
      parse_nobrand_ssh_args "$@"
      ;;
    forward|port-forward)
      shift
      parse_nobrand_forward_args "$@"
      ;;
    ingress)
      shift
      parse_nobrand_ingress_args "$@"
      ;;
    runtime)
      shift
      NOBRAND_RUNTIME_ARGS=("$@")
      ACTION="nobrand-runtime"; NOBRAND_ARGS_HANDLED=1
      ;;
    manager)
      shift
      NOBRAND_MANAGER_ACTION="${1:-}"
      [ "$#" -eq 0 ] || shift
      case "$NOBRAND_MANAGER_ACTION" in
        install|upgrade) ;;
        *) die 'manager 只支持 install 或 upgrade' ;;
      esac
      [ "$#" -eq 0 ] || die 'manager install/upgrade 不接受额外参数'
      ACTION="nobrand-manager-upgrade"; NOBRAND_ARGS_HANDLED=1
      ;;
    status)
      [ "$#" -eq 1 ] || die 'status 不接受参数'
      ACTION="nobrand-status"; NOBRAND_ARGS_HANDLED=1
      ;;
    nodes)
      shift
      while [ "$#" -gt 0 ]; do
        case "$1" in
          --protocol)
            NOBRAND_PROTOCOL_FILTER="${2:-}"
            if [ "$NOBRAND_PROTOCOL_FILTER" = wg ]; then NOBRAND_PROTOCOL_FILTER=wireguard; fi
            [ -n "$NOBRAND_PROTOCOL_FILTER" ] \
              || die "--protocol 需要 mieru、snell、hy2、tuic、vless-reality、vless-sudoku、socks5、ss2022、tsudoku、wg、ssh 或 forward"
            shift 2
            ;;
          *) die "未知 nodes 参数: $1" ;;
        esac
      done
      ACTION="nobrand-nodes"; NOBRAND_ARGS_HANDLED=1
      ;;
    doctor)
      [ "$#" -eq 1 ] || die 'doctor 不接受参数'
      ACTION="nobrand-doctor"; NOBRAND_ARGS_HANDLED=1
      ;;
    backup)
      shift
      NOBRAND_BACKUP_ACTION="${1:-create}"
      [ "$#" -eq 0 ] || shift
      case "$NOBRAND_BACKUP_ACTION" in create|restore|list) ;; *) die "backup 只支持 create、restore、list" ;; esac
      if [ "$#" -gt 0 ]; then
        NOBRAND_BACKUP_PATH="$1"
        shift
      fi
      [ "$#" -eq 0 ] || die "backup 参数过多"
      ACTION="nobrand-backup"; NOBRAND_ARGS_HANDLED=1
      ;;
    uninstall|remove)
      shift
      while [ "$#" -gt 0 ]; do
        case "$1" in
          --yes|-y) YES=1; shift ;;
          *) die "未知 uninstall 参数: $1" ;;
        esac
      done
      ACTION="nobrand-uninstall"; NOBRAND_ARGS_HANDLED=1
      ;;
    network|bbr)
      [ "$#" -eq 1 ] || die 'network/bbr 不接受参数'
      ACTION="nobrand-network"; NOBRAND_ARGS_HANDLED=1
      ;;
    menu)
      [ "$#" -eq 1 ] || die 'menu 不接受参数'
      ACTION=""; NOBRAND_ARGS_HANDLED=1
      ;;
    help|-h|--help)
      [ "$#" -eq 1 ] || die 'help 不接受参数'
      ACTION="nobrand-help"; NOBRAND_ARGS_HANDLED=1
      ;;
    version|--version)
      [ "$#" -eq 1 ] || die 'version 不接受参数'
      ACTION="nobrand-version"; NOBRAND_ARGS_HANDLED=1
      ;;
    *) die "未知 NoBrand 操作: $1（使用 --help 查看帮助）" ;;
  esac
}

NOBRAND_REPARSED_ARGS=()
if [ "${1:-}" = --lang ]; then
  case "${2:-}" in zh) LANG_ZH=1 ;; en) LANG_ZH=0 ;; *) die '--lang 需要 zh 或 en' ;; esac
  shift 2
fi
detect_nobrand_entry "$@"
if [ "${#NOBRAND_REPARSED_ARGS[@]}" -gt 0 ]; then
  set -- "${NOBRAND_REPARSED_ARGS[@]}"
fi

while [ "$NOBRAND_ARGS_HANDLED" -eq 0 ] && [ $# -gt 0 ]; do
  _arg_lc="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
  case "$_arg_lc" in
    --install) ACTION=install ;;
    --reconfigure) ACTION=reconfigure ;;
    --upgrade) ACTION=upgrade ;;
    --uninstall) ACTION=uninstall ;;
    --status) ACTION=status ;;
    --client-config|--show) ACTION="client-config" ;;
    --mtu-config|--set-mtu) ACTION="mtu-config" ;;
    --start) ACTION=start ;;
    --stop) ACTION=stop ;;
    --restart) ACTION=restart ;;
    --users|--user-list) ACTION="user-list" ;;
    --user-add) ACTION="user-add" ;;
    --user-del|--user-delete)
      ACTION="user-del"
      USER_DEL_NAME="${2:-}"
      [ -n "$USER_DEL_NAME" ] || die "--user-del 需要用户名"
      shift
      ;;
    --user-show)
      ACTION="user-show"
      USER_SHOW_NAME="${2:-}"
      [ -n "$USER_SHOW_NAME" ] || die "--user-show 需要用户名"
      shift
      ;;
    --user-set-quota) ACTION="user-set-quota" ;;
    --user-set-expire) ACTION="user-set-expire" ;;
    --user-set-endpoint) ACTION="user-set-endpoint" ;;
    --user-enable)
      ACTION="user-enable"
      USER_SHOW_NAME="${2:-}"
      [ -n "$USER_SHOW_NAME" ] || die "--user-enable 需要用户名"
      shift
      ;;
    --user-disable)
      ACTION="user-disable"
      USER_SHOW_NAME="${2:-}"
      [ -n "$USER_SHOW_NAME" ] || die "--user-disable 需要用户名"
      shift
      ;;
    --user-scan) ACTION="user-scan" ;;
    --user-quota-reset) ACTION="user-quota-reset" ;;
    --user-set-rate|--user-set-bandwidth) ACTION="user-set-rate" ;;
    --rate-status|--tc-status) ACTION="rate-status" ;;
    --rate-restore|--tc-restore) ACTION="rate-restore" ;;
    --user-usage|--usage) ACTION="user-usage" ;;
    --user-export-clients)
      ACTION="user-export-clients"
      if [ -n "${2:-}" ] && [[ "${2}" != --* ]]; then
        MITA_CLIENT_EXPORT_DIR="${2}"
        shift
      fi
      ;;
    --doctor|--verify) ACTION=doctor ;;
    --perf) ACTION=perf ;;
    --profile-config) ACTION="profile-config" ;;
    --user-backup) ACTION="user-backup" ;;
    --user-restore)
      ACTION="user-restore"
      USER_RESTORE_FILE="${2:-}"
      [ -n "$USER_RESTORE_FILE" ] || die "--user-restore 需要备份文件路径"
      shift
      ;;
    --user-export)
      ACTION="user-export"
      if [ -n "${2:-}" ] && [[ "${2}" != --* ]]; then
        shift
      fi
      ;;
    --user-import)
      ACTION="user-import"
      USER_RESTORE_FILE="${2:-}"
      [ -n "$USER_RESTORE_FILE" ] || die "--user-import 需要文件路径"
      shift
      ;;
    install|upgrade|uninstall|status|reconfigure|client-config|show|mtu|mtu-config|set-mtu|profile|profile-config|perf|menu|start|stop|restart|配置|节点|users|user-list|user-add|user-del|user-delete|user-show|user-manage|user-set-endpoint|user-set-quota|user-set-expire|user-enable|user-disable|user-scan|user-quota-reset|user-set-rate|user-set-bandwidth|rate-status|rate-restore|tc-status|tc-restore|user-backup|user-restore|user-export|user-import|user-usage|usage|user-export-clients|doctor|verify|help)
      [ -z "$ACTION" ] && ACTION="$_arg_lc"
      [ "$_arg_lc" = show ] && ACTION="client-config"
      { [ "$_arg_lc" = mtu ] || [ "$_arg_lc" = set-mtu ]; } && ACTION="mtu-config"
      [ "$_arg_lc" = profile ] && ACTION="profile-config"
      [ "$_arg_lc" = menu ] && ACTION=""
      [ "$_arg_lc" = 配置 ] && ACTION="client-config"
      [ "$_arg_lc" = 节点 ] && ACTION="client-config"
      [ "$_arg_lc" = users ] && ACTION="user-list"
      [ "$_arg_lc" = user-delete ] && ACTION="user-del"
      [ "$_arg_lc" = user-manage ] && ACTION="user-manage"
      [ "$_arg_lc" = user-set-bandwidth ] && ACTION="user-set-rate"
      [ "$_arg_lc" = tc-status ] && ACTION="rate-status"
      [ "$_arg_lc" = tc-restore ] && ACTION="rate-restore"
      [ "$_arg_lc" = usage ] && ACTION="user-usage"
      [ "$_arg_lc" = verify ] && ACTION=doctor
      [ "$_arg_lc" = help ] && ACTION=help
      # 裸子命令后的位置参数：user-del bob / user-restore /path.json
      if [ -n "${2:-}" ] && [[ "${2}" != --* ]]; then
        case "$ACTION" in
          user-del)
            USER_DEL_NAME="${2}"
            shift
            ;;
          user-show|user-enable|user-disable)
            USER_SHOW_NAME="${2}"
            shift
            ;;
          user-restore|user-import)
            USER_RESTORE_FILE="${2}"
            shift
            ;;
          user-export)
            shift
            ;;
          user-export-clients)
            MITA_CLIENT_EXPORT_DIR="${2}"
            shift
            ;;
          mtu-config)
            MTU_REQUEST="${2}"
            MTU_CLI=1
            shift
            ;;
        esac
      fi
      ;;
    --yes|-y) YES=1 ;;
    --dry-run) DRY_RUN=1 ;;
    --port)
      PORT="${2:-}"
      PORT_CLI=1
      [ -n "$PORT" ] || die "--port 需要端口号"
      shift
      ;;
    --ingress-profile)
      INGRESS_PROFILE="${2:-}"
      INGRESS_PROFILE_CLI=1
      [ -n "$INGRESS_PROFILE" ] && [[ "$INGRESS_PROFILE" != --* ]] || die "--ingress-profile 需要入口配置 ID 或名称"
      shift
      ;;
    --port-range)
      PORT_RANGE="${2:-}"
      [ -n "$PORT_RANGE" ] || die "--port-range 需要端口段"
      shift
      ;;
    --protocol)
      PROTOCOL="${2:-}"
      PROTOCOL_CLI=1
      [ -n "$PROTOCOL" ] && [[ "$PROTOCOL" != --* ]] || die "--protocol 需要 TCP、UDP 或 BOTH"
      shift
      ;;
    --profile)
      PROFILE="${2:-}"
      PROFILE_CLI=1
      [ -n "$PROFILE" ] || die "--profile 需要 iplc、balanced、stealth 或 custom"
      shift
      ;;
    --advertise-host|--entry-ip)
      ADVERTISE_HOST="${2:-}"
      ADVERTISE_CLI=1
      ADVERTISE_AUTO_REQUESTED=0
      [ -n "$ADVERTISE_HOST" ] || die "--advertise-host 需要入口地址"
      shift
      ;;
    --advertise-port|--entry-port)
      ADVERTISE_PORT="${2:-}"
      ADVERTISE_CLI=1
      ADVERTISE_AUTO_REQUESTED=0
      [ -n "$ADVERTISE_PORT" ] || die "--advertise-port 需要入口端口"
      shift
      ;;
    --advertise-auto)
      ADVERTISE_HOST=""
      ADVERTISE_PORT=""
      ADVERTISE_CLI=1
      ADVERTISE_AUTO_REQUESTED=1
      ;;
    --mtu)
      MTU_REQUEST="${2:-}"
      MTU_CLI=1
      [ -n "$MTU_REQUEST" ] || die "--mtu 需要 safe、auto 或 1280-1500 的数值"
      shift
      ;;
    --traffic-pattern|--traffic)
      TRAFFIC_PATTERN="${2:-}"
      TRAFFIC_CLI=1
      [ -n "$TRAFFIC_PATTERN" ] && [[ "$TRAFFIC_PATTERN" != --* ]] \
        || die "--traffic-pattern 需要 off、conservative 或 aggressive"
      shift
      ;;
    --low-entropy)
      LOW_ENTROPY_MODE="${2:-}"
      LOW_ENTROPY_CLI=1
      [ -n "$LOW_ENTROPY_MODE" ] && [[ "$LOW_ENTROPY_MODE" != --* ]] \
        || die "--low-entropy 需要 off、56、48、40 或 32"
      shift
      ;;
    --multiplexing)
      MULTIPLEXING="${2:-}"
      MULTIPLEXING_CLI=1
      [ -n "$MULTIPLEXING" ] && [[ "$MULTIPLEXING" != --* ]] \
        || die "--multiplexing 需要 off、low、middle 或 high"
      shift
      ;;
    --handshake-mode|--handshake)
      HANDSHAKE_MODE="${2:-}"
      HANDSHAKE_CLI=1
      [ -n "$HANDSHAKE_MODE" ] && [[ "$HANDSHAKE_MODE" != --* ]] \
        || die "--handshake-mode 需要 no-wait 或 standard"
      shift
      ;;
    --mieru-channel)
      MIERU_CHANNEL="${2:-}"
      MIERU_CHANNEL_CLI=1
      [ -n "$MIERU_CHANNEL" ] || die "--mieru-channel 需要 stable 或 latest"
      shift
      ;;
    --mieru-version)
      MIERU_VERSION="${2:-}"
      MIERU_CHANNEL="pinned"
      MIERU_CHANNEL_CLI=1
      [ -n "$MIERU_VERSION" ] || die "--mieru-version 需要版本号"
      shift
      ;;
    --user)
      USERNAME="${2:-}"
      [ -n "$USERNAME" ] && [[ "$USERNAME" != --* ]] || die "--user 需要用户名"
      shift
      ;;
    --password)
      PASSWORD="${2:-}"
      PASSWORD_CLI=1
      [ -n "$PASSWORD" ] && [[ "$PASSWORD" != --* ]] || die "--password 需要值"
      shift
      ;;
    --package|--plan)
      USER_PACKAGE="${2:-}"
      [ -n "$USER_PACKAGE" ] && [[ "$USER_PACKAGE" != --* ]] || die "--package 需要套餐名"
      shift
      ;;
    --quota-mb|--quota)
      USER_QUOTA_MB="${2:-}"
      [ -n "$USER_QUOTA_MB" ] && [[ "$USER_QUOTA_MB" != --* ]] || die "--quota-mb 需要数值"
      shift
      ;;
    --quota-days)
      USER_QUOTA_DAYS="${2:-}"
      [ -n "$USER_QUOTA_DAYS" ] && [[ "$USER_QUOTA_DAYS" != --* ]] || die "--quota-days 需要数值"
      shift
      ;;
    --quota-mode)
      USER_QUOTA_MODE="${2:-}"
      [ -n "$USER_QUOTA_MODE" ] && [[ "$USER_QUOTA_MODE" != --* ]] || die "--quota-mode 需要 rolling 或 calendar"
      shift
      ;;
    --expire|--expires)
      USER_EXPIRE="${2:-}"
      [ -n "$USER_EXPIRE" ] && [[ "$USER_EXPIRE" != --* ]] || die "--expire 需要日期、+Nd 或 0"
      shift
      ;;
    --bandwidth|--rate|--mbps)
      USER_BANDWIDTH_MBPS="${2:-}"
      [ -n "$USER_BANDWIDTH_MBPS" ] && [[ "$USER_BANDWIDTH_MBPS" != --* ]] || die "--bandwidth 需要 Mbps 数值"
      shift
      ;;
    --op-user)
      OP_USER="${2:-}"
      [ -n "$OP_USER" ] && [[ "$OP_USER" != --* ]] || die "--op-user 需要 Linux 用户名"
      shift
      ;;
    --enable-bbr) ENABLE_BBR=1 ;;
    --lang)
      case "${2:-}" in
        en) LANG_ZH=0 ;;
        zh) LANG_ZH=1 ;;
        *) die "--lang 需要 zh 或 en" ;;
      esac
      shift
      ;;
    --help|-h) usage; exit 0 ;;
    --version)
      if [ "$LANG_ZH" -eq 1 ]; then
        printf '%s Mieru %s\n作者: %s\n' "$SCRIPT_NAME" "$SCRIPT_VERSION" "$SCRIPT_AUTHOR"
      else
        printf '%s Mieru %s\nAuthor: %s\n' "$SCRIPT_NAME" "$SCRIPT_VERSION" "$SCRIPT_AUTHOR"
      fi
      exit 0
      ;;
    *)
      if [[ "$1" == --* ]]; then
        die "未知参数：$1（使用 --help 查看帮助）"
      fi
      ;;
  esac
  shift
done
unset _arg_lc
