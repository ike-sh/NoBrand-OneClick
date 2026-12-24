#!/usr/bin/env bash
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/testlib.sh"

source_installer
assert_eq 4.6.0 "$SCRIPT_VERSION" 'authoritative release target'
assert_eq 'NoBrand-OneClick 4.6.0' \
  "$(bash "$TEST_ROOT/install-nobrand.sh" --version | head -n1)" 'installer version'
assert_eq 'NoBrand-OneClick 4.6.0' \
  "$(bash "$TEST_ROOT/dist/install-nobrand.sh" --version | head -n1)" 'dist version'
assert_contains "$(bash "$TEST_ROOT/install-nobrand.sh" --help)" \
  'NoBrand-OneClick 4.6.0' 'help banner version'
readme="$(<"$TEST_ROOT/README.md")"
assert_contains "$readme" \
  "当前版本 [v${SCRIPT_VERSION}](https://github.com/${SCRIPT_REPO}/tree/v${SCRIPT_VERSION})" 'README version and tag URL'
assert_contains "$readme" \
  "https://github.com/${SCRIPT_REPO}/releases/tag/v${SCRIPT_VERSION}" 'README GitHub release URL'
assert_contains "$readme" \
  "https://raw.githubusercontent.com/${SCRIPT_REPO}/refs/tags/v${SCRIPT_VERSION}/install-nobrand.sh" 'README tagged installer URL'
digest="$(python3 -c 'import hashlib, pathlib, sys; print(hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest())' "$TEST_ROOT/install-nobrand.sh")"
assert_contains "$readme" "echo '$digest  install-nobrand.sh' | sha256sum -c - &&" 'README validates the exact installer before launch'
grep -Eq "^## ${SCRIPT_VERSION//./\\.} - [0-9]{4}-[0-9]{2}-[0-9]{2}$" "$TEST_ROOT/CHANGELOG.md" \
  || fail 'CHANGELOG missing dated release heading'
cmp -s "$TEST_ROOT/install-nobrand.sh" "$TEST_ROOT/dist/install-nobrand.sh" \
  || fail 'installer and dist differ'
if grep -R -n -E 'v?3\.2\.[5]' "$TEST_ROOT/src" "$TEST_ROOT/scripts" \
  "$TEST_ROOT/tests" "$TEST_ROOT/README.md" "$TEST_ROOT/CHANGELOG.md" \
  "$TEST_ROOT/install-nobrand.sh" "$TEST_ROOT/dist/install-nobrand.sh"; then
  fail 'unpublished candidate appears in current product sources'
fi
pass '4.6.0 source, installers, help, README tag and checksum, and dated CHANGELOG match'
