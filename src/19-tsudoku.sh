# Native tsudoku/1 uses the same ingress, registry and deployment path as other inbounds.
nb_tsudoku_run() {
  local op="$1" selector="${2:-}"
  case "$op" in
    remove|user-remove|user-rotate)
      if [ "${YES:-0}" != 1 ]; then
        confirm "确认执行 $op？节点 $selector，用户 ${TS_USER:-全部} [y/N] " \
          "Confirm $op for $selector / ${TS_USER:-all users}? [y/N] " n || return 1
      fi ;;
  esac
  nb_splicore_protocol tsudoku "$op" "$selector"
}

nb_tsudoku_pick_user() {
  local users choice selected
  users="$(nb_splicore_call protocol --protocol tsudoku --operation user-list --selector "$1" | jq -ce '.nodes[0].users')" || return 1
  jq -r 'to_entries[] | "  \(.key+1)) \(.value.account_name)  \(if .value.enabled then "✓" else "×" end)  ↓\(.value.bandwidth[0]) ↑\(.value.bandwidth[1]) Mbit/s"' <<<"$users"
  while true; do
    read_tty choice "$(t '用户编号或名称（0 返回）: ' 'User number or name (0 back): ')" literal || return 1
    [ "$choice" != 0 ] || return 1
    selected="$(jq -r --arg v "$choice" 'first(to_entries[]|select((.key+1|tostring)==$v)|.value.account_name) // first(.[]|select(.account_name==$v)|.account_name) // empty' <<<"$users")"
    if [ -n "$selected" ]; then TS_USER="$selected"; return 0; fi
    warn "$(t '无效用户，请重新选择' 'Invalid user, please try again')"
  done
}

nb_tsudoku_menu_action() {
  local choice="$1" op selector="" mode
  local PORT="" PORT_CLI=0 ADVERTISE_HOST="" ADVERTISE_PORT="" ADVERTISE_CLI=0 ADVERTISE_AUTO_REQUESTED=0 YES=0 DRY_RUN=0
  local TS_USER="" TS_UDP=on TS_HTTPHT="" TS_CREDENTIAL_FILE="" TS_BANDWIDTH=""
  local INGRESS_PROFILE="" INGRESS_PROFILE_ID="" INGRESS_PROFILE_CLI=0
  case "$choice" in
    1)
      read_tty selector "$(t '节点名 [tsudoku-1]: ' 'Node name [tsudoku-1]: ')" literal || return 1
      selector="${selector:-tsudoku-1}"
      read_tty TS_USER "$(t '首个用户 [primary]: ' 'First user [primary]: ')" literal || return 1
      read_tty mode "$(t '监听模式 1) TCP + UDP 同端口  2) 仅 TCP  3) 仅 UDP [1]: ' 'Listen on 1) TCP + UDP  2) TCP only  3) UDP only [1]: ')" || return 1
      case "${mode:-1}" in 1|on) TS_UDP=on ;; 2|off) TS_UDP=off ;; 3|force) TS_UDP=force ;; *) return 1 ;; esac
      if [ "$TS_UDP" != force ]; then
        read_tty TS_HTTPHT "$(t 'HTTPHT 前端 URL（留空关闭）: ' 'HTTPHT frontend URL (blank to disable): ')" literal || return 1
      fi
      op=install ;;
    2) nb_tsudoku_run status; return $? ;;
    3) op="user-add" ;; 4) op="user-enable" ;; 5) op="user-disable" ;; 6) op="user-rotate" ;;
    7) op="user-bandwidth" ;; 8) op="user-remove" ;; 9) op="set-port" ;; 10) op="set-endpoint" ;;
    11) op=start ;; 12) op=stop ;; 13) op=doctor ;; 14) op=remove ;;
    *) warn "$(t '无效选择' 'Invalid selection')"; return 1 ;;
  esac
  if [ "$op" != install ]; then
    nb_splicore_menu_select tsudoku || return 1
    selector="$NOBRAND_MENU_SELECTION_ID"
  fi
  case "$op" in
    user-add) read_tty TS_USER "$(t '新用户名: ' 'New user: ')" literal || return 1 ;;
    user-*) nb_tsudoku_pick_user "$selector" || return 1 ;;
    set-port) read_tty PORT "$(t '监听端口: ' 'Listen port: ')" || return 1 ;;
    set-endpoint)
      read_tty ADVERTISE_HOST "$(t '展示地址: ' 'Advertised host: ')" literal || return 1
      read_tty ADVERTISE_PORT "$(t '展示端口（留空跟随监听）: ' 'Advertised port (blank to follow listener): ')" || return 1
      ADVERTISE_CLI=1 ;;
  esac
  case "$op" in
    install|user-add|user-rotate)
      read_tty TS_CREDENTIAL_FILE "$(t '客户端公开凭据文件路径（留空自动生成一次性显示的链接）: ' 'Public credential file (blank to issue a link shown once): ')" literal || return 1 ;;
  esac
  case "$op" in
    install|user-add|user-bandwidth)
      read_tty TS_BANDWIDTH "$(t '限速 下行,上行 Mbit/s，0 不限 [0,0]: ' 'Rate down,up Mbit/s, 0 unlimited [0,0]: ')" || return 1
      TS_BANDWIDTH="${TS_BANDWIDTH:-0,0}" ;;
  esac
  nb_tsudoku_run "$op" "$selector"
}

tsudoku_menu_loop() {
  local choice
  while true; do
    t '========== 原生 tsudoku / 实验性 ==========' '========== Native tsudoku / experimental =========='
    t '  1) 新建节点与首个用户    2) 查看节点与用户' '  1) Install node and user    2) Show nodes and users'
    t '  3) 添加用户              4) 启用用户' '  3) Add user                 4) Enable user'
    t '  5) 禁用用户              6) 轮换用户密钥' '  5) Disable user             6) Rotate user key'
    t '  7) 修改用户限速          8) 删除用户' '  7) Set bandwidth            8) Remove user'
    t '  9) 修改监听端口         10) 修改展示地址' '  9) Change port             10) Change endpoint'
    t ' 11) 启动节点             12) 停止节点' ' 11) Start node              12) Stop node'
    t ' 13) 诊断                 14) 删除节点' ' 13) Doctor                  14) Delete node'
    t '  0) 返回' '  0) Back'
    read_tty choice "$(t '请选择 [0-14]: ' 'Choose [0-14]: ')" || return 0
    [ "$choice" != 0 ] || return 0
    nobrand_menu_run nb_tsudoku_menu_action "$choice"
  done
}
