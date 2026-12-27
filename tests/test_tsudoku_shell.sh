#!/usr/bin/env bash
# shellcheck disable=SC2034
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/testlib.sh"
assert_contains "$(bash "$TEST_ROOT/dist/install-nobrand.sh" tsudoku --help)" 'nobrand tsudoku install' 'standalone CLI'
fixture="$(mktemp -d)"
trap 'rm -rf -- "$fixture"' EXIT
export NOBRAND_STATE_DIR="$fixture/state" NOBRAND_CONFIG_DIR="$fixture/config" NOBRAND_LIB_DIR="$fixture/lib"
export NOBRAND_LIFECYCLE_DIR="$fixture/lifecycle" NOBRAND_LIFECYCLE_LOCK_FILE="$fixture/lock"
export NOBRAND_TEST_LOCAL_IPV4=192.0.2.36 NOBRAND_TEST_RANDOM_START=0
source_installer

# Both registry rows must survive a stopped node. They must not leak any credential.
mkdir -p "$NOBRAND_STATE_DIR/splicore/current"
state="$NOBRAND_STATE_DIR/splicore/current/desired.json"
cat >"$state" <<'JSON'
{"owner":"nobrand-splicore-v1","nodes":[{"id":"ts-a","protocol":"tsudoku","enabled":false,"document":{"listener":{"port":3666},"display_endpoint":{"host":"edge.example","port":8443},"settings":{"udp":"on"},"users":[{"key":"private-sentinel"}]}}]}
JSON
rows="$(nb_registry_rows)"
assert_eq $'tsudoku:ts-a|TCP|3666|edge.example|8443\ntsudoku:ts-a|UDP|3666|edge.example|8443' "$rows" 'dual sockets retained'
for mode in off force; do
  jq --arg mode "$mode" '.nodes[0].document.settings.udp=$mode' "$state" >"$fixture/new"
  mv "$fixture/new" "$state"
  transport=TCP; [ "$mode" != force ] || transport=UDP
  assert_eq "tsudoku:ts-a|$transport|3666|edge.example|8443" "$(nb_registry_rows)" 'one socket for a single transport'
done
nb_splicore_legacy_preflight() { :; }
nobrand_ssh_confirmation_pending() { return 1; }
require_root() { :; }
nobrand_install_manager_script() { :; }
nb_prepare_ingress_request() { INGRESS_PROFILE_ID="$NOBRAND_LEGACY_INGRESS_PROFILE_ID"; }
nb_prepare_ingress_deployment() { INGRESS_LISTEN_HOST=0.0.0.0; }
nb_port_is_listening() { [[ "$1:$2" = UDP:3601 || "$1:$2" = TCP:3602 ]]; }
nb_splicore_call() { printf '%s/%s/%s/%s/%s/%s/%s\n' "$3" "$5" "$7" "$PORT" "$TS_USER" "$TS_UDP" "$TS_BANDWIDTH"; }
run_ts() {
  parse_nobrand_tsudoku_args "$@" || return 1
  nb_splicore_route_main
}
install_ts() { run_ts install --name lab --user phone --advertise-host edge.example -y "$@"; }
assert_eq 'tsudoku/install/lab/3603/phone/on/' "$(install_ts)" 'default requires both TCP and UDP'
assert_eq 'tsudoku/install/lab/3601/phone/off/' "$(install_ts --udp off)" 'TCP only'
assert_eq 'tsudoku/install/lab/3602/phone/force/' "$(install_ts --udp force)" 'UDP only'
assert_contains "$(install_ts --port 53123)" '/53123/phone/on/' 'explicit port outside auto pool'
assert_contains "$(install_ts --bandwidth 10,2 --httpht http://edge.example/path)" '/on/10,2' 'HTTPHT and rate limits'
assert_eq 'tsudoku/user-rotate/lab//laptop/on/' "$(run_ts user rotate --name lab --user laptop -y)" 'rotation scope'
for args in '--port 3600' '--port 3601' '--port 3602' '--udp bad' '--udp force --httpht https://edge.example/path'; do
  read -r -a parts <<<"$args"
  if (install_ts "${parts[@]}") >/dev/null 2>&1; then fail "unexpected success $args"; fi
done
if (run_ts user remove --name lab -y) >/dev/null 2>&1; then fail 'missing user accepted'; fi
nb_ingress_profile_auto_range() { printf '3601|3602'; }
if (install_ts) >/dev/null 2>&1; then fail 'exhausted dual pool must not escape'; fi
nb_ingress_profile_auto_range() { return 2; }
if (install_ts --udp off) >/dev/null 2>&1; then fail 'manual profile allocated a listener'; fi
assert_contains "$(install_ts --port 50001)" '/50001/phone/on/' 'manual-only profile accepts a free manual port'
pass 'native tsudoku CLI and transport-aware port policy'
