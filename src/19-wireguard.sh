# Managed WireGuard shares the native daemon, lifecycle lock and port registry.
nb_wg_run() {
  local op="$1" selector="${2:-}" response
  case "$op" in
    remove|peer-remove|peer-rotate)
      if [ "${YES:-0}" != 1 ]; then
        confirm "确认执行 $op？节点 $selector，设备 ${WG_PEER:-全部} [y/N] " \
          "Confirm $op for $selector / ${WG_PEER:-all peers}? [y/N] " n || return 1
      fi ;;
  esac
  if [ "$op" = export ] && [ "$NOBRAND_SPLICORE_EXPORT_FORMAT" = qr ]; then
    command -v qrencode >/dev/null || { die '二维码需要 qrencode，可改用 --format conf'; return 1; }
    response="$(nb_splicore_protocol wireguard "$op" "$selector")" || return 1
    printf '%s\n' "$response" | qrencode -t ANSIUTF8
    return
  fi
  nb_splicore_protocol wireguard "$op" "$selector"
}

nb_wg_pick_peer() {
  local selector="$1" peers choice selected
  peers="$(nb_splicore_call protocol --protocol wireguard --operation peer-list --selector "$selector" | jq -ce '.nodes[0].peers')" || return 1
  [ "$(jq length <<<"$peers")" -gt 0 ] || { warn '尚无 Peer，请先添加设备。'; return 1; }
  jq -r 'to_entries[] | "  \(.key+1)) \(.value.name)  \(.value.address)  \(if .value.enabled then "启用" else "禁用" end)  \(.value.last_handshake // "-")"' <<<"$peers"
  while true; do
    read_tty choice '设备编号、名称或 ID（0 返回）: ' literal || return 1
    [ "$choice" != 0 ] || return 1
    selected="$(jq -r --arg v "$choice" 'first(to_entries[]|select((.key+1|tostring)==$v)|.value.id) // first(.[]|select(.id==$v or .name==$v)|.id) // empty' <<<"$peers")"
    if [ -n "$selected" ]; then WG_PEER="$selected"; return 0; fi
    warn '无效设备，请重新选择。'
  done
}

nb_wg_menu_action() {
  local choice="$1" op selector="" format
  local PORT="" PORT_CLI=0 ADVERTISE_HOST="" ADVERTISE_PORT="" ADVERTISE_CLI=0 ADVERTISE_AUTO_REQUESTED=0 YES=0 DRY_RUN=0
  local WG_PEER="" WG_MTU="" WG_SUBNET="" WG_POLICY="" WG_NEW_NAME="" WG_DNS="" NOBRAND_SPLICORE_EXPORT_FORMAT=""
  local INGRESS_PROFILE="" INGRESS_PROFILE_ID="" INGRESS_PROFILE_CLI=0
  case "$choice" in
    1)
      read_tty selector '节点名 [wg-1]: ' literal || return 1
      read_tty WG_PEER '首个设备名称 [peer-1]: ' literal || return 1
      read_tty WG_SUBNET '隧道网段 [自动选择 10.66.x.0/24]: ' || return 1
      read_tty WG_MTU 'MTU [1420]: ' || return 1
      nb_wg_run install "${selector:-wg-1}"; return $? ;;
    2) nb_wg_run status; return $? ;;
    3) op=peer-add ;; 4) op="export" ;; 5) op=peer-enable ;; 6) op=peer-disable ;;
    7) op=peer-rotate ;; 8) op=peer-rename ;; 9) op=peer-policy ;; 10) op=peer-remove ;;
    11) op=set-port ;; 12) op=set-endpoint ;; 13) op=set-mtu ;; 14) op=start ;;
    15) op=stop ;; 16) op=doctor ;; 17) op=remove ;; *) warn '无效选择'; return 1 ;;
  esac
  nb_splicore_menu_select wireguard || return 1
  selector="$NOBRAND_MENU_SELECTION_ID"
  case "$op" in
    peer-add) read_tty WG_PEER '新设备名称: ' literal || return 1 ;;
    peer-*|export) nb_wg_pick_peer "$selector" || return 1 ;;
  esac
  case "$op" in
    export)
      read_tty format '1) WireGuard  2) 二维码  3) Mihomo  4) sing-box  5) Surge [1]: ' || return 1
      case "${format:-1}" in 1) NOBRAND_SPLICORE_EXPORT_FORMAT=conf ;; 2) NOBRAND_SPLICORE_EXPORT_FORMAT=qr ;;
        3) NOBRAND_SPLICORE_EXPORT_FORMAT=mihomo ;; 4) NOBRAND_SPLICORE_EXPORT_FORMAT=sing-box ;;
        5) NOBRAND_SPLICORE_EXPORT_FORMAT=surge ;; *) return 1 ;; esac ;;
    peer-rename) read_tty WG_NEW_NAME '新设备名称: ' literal || return 1 ;;
    peer-policy) read_tty WG_POLICY 'public 仅公网 / lan 允许访问内网（仍禁止本机）[public]: ' || return 1
      WG_POLICY="${WG_POLICY:-public}" ;;
    set-port) read_tty PORT 'UDP 监听端口: ' || return 1 ;;
    set-endpoint) read_tty ADVERTISE_HOST '展示地址: ' || return 1
      read_tty ADVERTISE_PORT '展示端口（留空跟随监听端口）: ' || return 1; ADVERTISE_CLI=1 ;;
    set-mtu) read_tty WG_MTU '新 MTU（会中断此节点的连接）: ' || return 1 ;;
  esac
  nb_wg_run "$op" "$selector"
}

wireguard_menu_loop() {
  local choice
  while true; do
    msg '========== WireGuard =========='
    t '  1) 新建节点及首个设备    2) 节点、握手及流量' '  1) Install with first peer   2) Status and traffic'
    t '  3) 添加设备              4) 导出配置 / 二维码' '  3) Add peer                 4) Export / QR'
    t '  5) 启用设备              6) 禁用设备' '  5) Enable peer              6) Disable peer'
    t '  7) 轮换设备密钥          8) 修改设备名称' '  7) Rotate peer keys         8) Rename peer'
    t '  9) 设备访问策略         10) 删除设备' '  9) Peer policy             10) Remove peer'
    t ' 11) 修改监听端口         12) 修改展示地址' ' 11) Change UDP port         12) Change endpoint'
    t ' 13) 修改 MTU             14) 启动节点' ' 13) Change MTU              14) Start node'
    t ' 15) 停止节点             16) 诊断' ' 15) Stop node               16) Doctor'
    t ' 17) 删除节点              0) 返回' ' 17) Delete node              0) Back'
    read_tty choice "$(t '请选择 [0-17]: ' 'Choose [0-17]: ')" || return 0
    [ "$choice" != 0 ] || return 0
    nobrand_menu_run nb_wg_menu_action "$choice"
  done
}
