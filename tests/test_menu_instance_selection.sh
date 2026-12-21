#!/usr/bin/env bash
# Native selector fixture globals are consumed by sourced UI functions.
# shellcheck disable=SC2034
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/testlib.sh"
fixture="$(mktemp -d)"
trap 'rm -rf -- "$fixture"' EXIT
export NOBRAND_STATE_DIR="$fixture/state"
export NOBRAND_CONFIG_DIR="$fixture/config"
export NOBRAND_LIB_DIR="$fixture/lib"
export NOBRAND_LIFECYCLE_DIR="$fixture/journal"
export NOBRAND_LIFECYCLE_LOCK_FILE="$fixture/run/lock"
source_installer
mkdir -p "$NOBRAND_STATE_DIR/splicore/generations/test"
ln -s generations/test "$NOBRAND_STATE_DIR/splicore/current"
path="$NOBRAND_STATE_DIR/splicore/current/desired.json"
set_nodes() {
  status_json="$1"
  jq '{nodes: [.nodes[] | {id,client:{name}}]}' <<<"$status_json" >"$path"
}
nb_splicore_call() { printf '%s\n' "$status_json"; }
replies=()
set_replies() { replies=("$@"); next_reply=0; : >"$fixture/prompts"; }
read_tty() {
  printf '%s\n' "$2" >>"$fixture/prompts"
  [ "$next_reply" -lt "${#replies[@]}" ] || return 1
  printf -v "$1" '%s' "${replies[next_reply]}"
  next_reply=$((next_reply + 1))
}

# Reproduce issue #5 through the real Mieru "set display endpoint" route.
# Status order is intentional, independent of the lexical order of IDs.
set_nodes '{"nodes":[{"id":"z","name":"mieru","listener":{"port":31001}},
                     {"id":"b","name":"mieru38900","listener":{"port":38900}}]}'
nobrand_menu_run() { printf '%s|%s|%s|%s\n' "$2" "$3" "$4" "$NOBRAND_SPLICORE_MENU_PORT" >>"$fixture/actions"; }
set_replies 7 38900 '' unknown 2 0
do_user_manage >"$fixture/menu"
assert_eq 'mieru|set-endpoint|b|38900' "$(<"$fixture/actions")" 'Mieru selection by number after invalid input'
assert_contains "$(<"$fixture/menu")" '1) mieru (z)' 'first numbered node'
assert_contains "$(<"$fixture/menu")" '2) mieru38900 (b)' 'second numbered node'
assert_eq 3 "$(grep -c '未找到唯一匹配的节点' "$fixture/menu")" 'retry on suffix, blank and unknown input'
assert_not_contains "$(<"$fixture/prompts")" 'mieru' 'no apparent prefilled name in prompt'

set_replies mieru38900
nb_splicore_menu_select tuic >/dev/null
assert_eq b "$TUIC_NAME" 'use internal ID for action dispatch'
assert_eq mieru38900 "$NOBRAND_MENU_SELECTION_NAME" 'full name stored for validation'
assert_eq 38900 "$NOBRAND_SPLICORE_MENU_PORT" 'selected port'
nobrand_menu_selection_current || fail 'valid selection failed'
printf '\n' >>"$path"
if nobrand_menu_selection_current; then fail 'modified desired state reused selection'; fi
set_replies z
nb_splicore_menu_select snell >/dev/null
assert_eq z "$SNELL_NAME" 'select by ID'
assert_eq mieru "$NOBRAND_MENU_SELECTION_NAME" 'ID resolves to the node name'
set_replies 0
if nb_splicore_menu_select snell >/dev/null; then fail 'cancel selected a node'; fi
assert_eq '' "$NOBRAND_MENU_SELECTION_ID" 'cancel clears selection'
assert_eq '' "$NOBRAND_SPLICORE_MENU_PORT" 'cancel clears port'
set_replies
if nb_splicore_menu_select snell >/dev/null; then fail 'EOF selected a node'; fi

set_nodes '{"nodes":[{"id":"both-udp","name":"pair","pair":"both","listener":{"port":31002}},
                     {"id":"both","name":"pair","pair":"both","listener":{"port":31001}}]}'
set_replies
nb_splicore_menu_select mieru >/dev/null
assert_eq both "$NOBRAND_MENU_SELECTION_ID" 'single logical node selects the base ID'
assert_eq 31001 "$NOBRAND_SPLICORE_MENU_PORT" 'BOTH uses TCP base port even with UDP first'
[ ! -s "$fixture/prompts" ] || fail 'single logical node prompted for a selection'
: >"$fixture/actions"
set_replies 3 no 3 yes 0
do_user_manage >/dev/null
assert_contains "$(<"$fixture/prompts")" '确认删除 pair' 'confirmation identifies the selected node'
assert_eq 'mieru|remove|both|31001' "$(<"$fixture/actions")" 'automatic selection still requires deletion confirmation'

set_nodes '{"nodes":[{"id":"both-udp","name":"dup","pair":"both","listener":{"port":31002}},
                     {"id":"both","name":"dup","pair":"both","listener":{"port":31001}},
                     {"id":"other","name":"dup","listener":{"port":31003}}]}'
set_replies dup both-udp
LANG_ZH=0 nb_splicore_menu_select mieru >"$fixture/pair"
assert_contains "$(<"$fixture/pair")" 'No unique match' 'ambiguous name retried'
assert_contains "$(<"$fixture/pair")" '2) dup (other)' 'paired listeners occupy one number'
assert_eq both "$NOBRAND_MENU_SELECTION_ID" 'member ID selects the whole pair'
set_replies 2
nb_splicore_menu_select mieru >/dev/null
assert_eq other "$NOBRAND_MENU_SELECTION_ID" 'number disambiguates duplicate names'
(
  read_tty() { printf '\n' >>"$path"; printf -v "$1" 2; }
  if nb_splicore_menu_select mieru >"$fixture/stale"; then fail 'selection ignored concurrent state update'; fi
  assert_contains "$(<"$fixture/stale")" '节点列表已变化' 'stale selection warning'
)
set_nodes '{"nodes":[]}'
if nb_splicore_menu_select mieru >"$fixture/empty"; then fail 'empty list selected a node'; fi
assert_contains "$(<"$fixture/empty")" '尚无 Splicore 节点' 'empty list notice'
pass 'numbered native selection, Mieru endpoint routing, paired listeners, retries and stale state'
