#!/usr/bin/env bash
# shellcheck disable=SC2034
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/testlib.sh"
assert_contains "$(bash "$TEST_ROOT/dist/install-nobrand.sh" wg --help)" 'nobrand wg install' 'standalone parser loads before dispatch'
source_installer

# The real CLI and allocator run against a synthetic route and socket table.
NOBRAND_TEST_LOCAL_IPV4=192.0.2.36
NOBRAND_TEST_RANDOM_START=0
nb_splicore_legacy_preflight() { :; }
nb_splicore_installed() { return 1; }
nobrand_ssh_confirmation_pending() { return 1; }
require_root() { :; }
nobrand_install_manager_script() { :; }
nb_prepare_ingress_request() { INGRESS_PROFILE_ID="$NOBRAND_LEGACY_INGRESS_PROFILE_ID"; }
nb_prepare_ingress_deployment() { INGRESS_LISTEN_HOST=0.0.0.0; INGRESS_ENFORCEMENT_RESOLVED="${enforcement:-permissive}"; }
nb_registry_rows() { :; }
nb_port_is_listening() { [[ "$1:$2" = UDP:3601 || "$1:$2" = TCP:3602 ]]; }
nb_render_client_profiles() { cat; }
nb_splicore_call() { printf '%s/%s/%s/%s/%s\n' "$3" "$5" "$7" "$PORT" "$WG_PEER"; }
parse_nobrand_wg_args install --name office --peer phone --advertise-host edge.example -y
assert_eq "wireguard/install/office/3602/phone" "$(nb_splicore_route_main)" 'WG uses first available UDP port'
if (enforcement=strict; nb_splicore_route_main) >/dev/null 2>&1; then fail 'WG accepted strict wildcard bind'; fi
assert_contains "$(PORT=52001; nb_splicore_route_main 2>/dev/null)" "wireguard/install/office/52001/phone" 'explicit free port outside pool'
if (PORT=3600; nb_splicore_route_main) >/dev/null 2>&1; then fail 'WG accepted reserved base'; fi
if (parse_nobrand_wg_args peer remove --name office) >/dev/null 2>&1; then fail 'peer selector required'; fi
if (parse_nobrand_wg_args peer add --name office --peer phone --port 12345) >/dev/null 2>&1; then fail 'peer cannot request a listener'; fi
parse_nobrand_wg_args peer rename --name office --peer phone --new-name work
assert_eq "wireguard/peer-rename/office//phone" "$(nb_splicore_route_main)" 'peer edit routed to one node'
assert_eq work "$WG_NEW_NAME" 'new name parsed'
pass 'WireGuard CLI, listener and device options'

YES=1 ADVERTISE_CLI=1 ADVERTISE_HOST=edge.example ADVERTISE_PORT=""
PROTOCOL_CLI=1 PROTOCOL=TCP SOCKS5_LISTEN=127.0.0.1 SNELL_VERSION=6 SS2022_UDP=off
for protocol in mieru snell ss2022 socks5 vless-sudoku vless-reality tuic hysteria2 wireguard; do
  case "$protocol" in tuic|hysteria2|wireguard) expected=3602 ;; *) expected=3601 ;; esac
  output="$(nb_splicore_protocol "$protocol" install node)"
  assert_contains "$output" "$protocol/install/node/$expected/" "calculated $protocol port"
  if (nb_ingress_profile_auto_range() { return 2; }; nb_splicore_protocol "$protocol" install node) >/dev/null 2>&1; then
    fail "$protocol allocated outside a missing pool"
  fi
done
for protocol in snell ss2022; do
  output="$(SS2022_UDP=on SNELL_VERSION=5 nb_splicore_protocol "$protocol" install node)"
  assert_contains "$output" "$protocol/install/node/3603/" "both transports free for $protocol"
done
forward_port_allowed() { [ "$1" = 3699 ]; }
assert_eq 3699 "$(forward_select_available_port BOTH "$NOBRAND_LEGACY_INGRESS_PROFILE_ID")" 'forward BOTH uses one number'
if (forward_port_allowed() { return 1; }; forward_select_available_port TCP "$NOBRAND_LEGACY_INGRESS_PROFILE_ID"); then
  fail 'forward escaped an exhausted pool'
fi
pass 'all native listener types and forwarding use configured pools'
