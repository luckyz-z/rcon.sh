#!/bin/sh
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
sed '$d' "$root/installer/install.sh" >"$work/lib.sh"
export IMPERIUM_DIR="$work/opt" IMPERIUM_LOG="$work/log"
. "$work/lib.sh"
mkdir -p "$DIR"

fail() { printf 'FAIL %s\n' "$*"; exit 1; }
yes_newer() { newer_version "$1" "$2" || fail "$1 should be newer than $2"; }
not_newer() { newer_version "$1" "$2" && fail "$1 should not be newer than $2"; return 0; }

yes_newer 0.5.0 0.5.0-beta.1
yes_newer 0.5.0-beta.10 0.5.0-beta.9
yes_newer 0.6.0-beta.1 0.5.9
yes_newer 1.0.0 0.99.0
not_newer 0.5.0-beta.1 0.5.0
not_newer 0.5.0 0.5.0
not_newer 0.5.0 0.6.0
not_newer "" 0.5.0
echo "ok versions"

VERSION=0.5.0-beta.2 TLS=none ADDRESS=10.0.0.1 ADDRESS_KIND=ip
set_components panel,api
write_compose
grep -q '^      UPDATER_DIR: /updater$' "$DIR/compose.yml" || fail "the API does not know the updater folder"
grep -q '^      - /var/lib/imperium-updater/inbox:/updater/inbox:z$' "$DIR/compose.yml" || fail "no inbox"
grep -q '^      - /var/lib/imperium-updater/status:/updater/status:ro,z$' "$DIR/compose.yml" || fail "status is not read-only"
grep -q 'docker.sock' "$DIR/compose.yml" && fail "a container has the Docker socket"
echo "ok compose with the updater"

VERSION=0.5.0-beta.1
write_compose
grep -q updater "$DIR/compose.yml" && fail "beta.1 has no updater"
VERSION=0.5.0-beta.2
set_components panel
API_URL=https://api.example.com
write_compose
grep -q updater "$DIR/compose.yml" && fail "a panel without the API needs no updater"
echo "ok compose without the updater"

run() { :; }
UPDATER_UNITS=$work
write_updater_units
grep -q '^PathExists=/var/lib/imperium-updater/inbox/request.json$' "$work/imperium-updater.path" || fail "path unit"
grep -q '^ExecStart=/usr/local/sbin/imperium-updater serve$' "$work/imperium-updater.service" || fail "service unit"
grep -q "^ReadWritePaths=$DIR /var/lib/imperium-updater /usr/local/sbin$" "$work/imperium-updater.service" || fail "writable paths"
echo "ok units"
grep -q '^Restart=on-failure$' "$work/imperium-updater.service" || fail "the updater is not started again after a crash"

WORK=$work/check
mkdir -p "$WORK"
LOG=$work/log
sign() {
  { printf 'imperium-install-list-v1\n'; cat "$1"; } >"$work/message"
  openssl pkeyutl -sign -inkey "$2" -rawin -in "$work/message" -out "$work/sig"
  printf '{"payload":"e30=","signature":"e30=","list":"%s","list_signature":"%s"}' "$(base64 <"$1" | tr -d '\n')" "$(base64 <"$work/sig" | tr -d '\n')"
}
openssl genpkey -algorithm ed25519 -out "$work/one.pem"
openssl genpkey -algorithm ed25519 -out "$work/two.pem"
public() { openssl pkey -in "$1" -pubout | sed '/^-/d' | tr -d '\n'; }
h() { printf "%064d" "$1"; }
cat >"$work/list" <<EOF
issued 100
release 0.6.0 layout=1 api=sha256:$(h 1) panel=sha256:$(h 2) linux-amd64=$(h 3) linux-arm64=$(h 4)
release 0.7.0 layout=2 api=sha256:$(h 5) panel=sha256:$(h 6) linux-amd64=$(h 7) linux-arm64=$(h 8)
withdrawn 0.5.5 layout=1 api=sha256:$(h 9) panel=sha256:$(h 9) linux-amd64=$(h 9) linux-arm64=$(h 9)
EOF
sign "$work/list" "$work/one.pem" >"$work/good.json"
sign "$work/list" "$work/two.pem" >"$work/foreign.json"
sed 's/"list":"[^"]*"/"list":"'"$(sed 's/0.6.0/0.6.1/' "$work/list" | base64 | tr -d '\n')"'"/' "$work/good.json" >"$work/changed.json"
printf '{}' >"$work/empty.json"

RELEASE_KEYS=$(public "$work/one.pem")
open_list "$work/good.json" || fail "a good list is refused"
for bad in foreign changed empty; do open_list "$work/$bad.json" && fail "a $bad list is accepted"; done
RELEASE_KEYS="$(public "$work/two.pem") $(public "$work/one.pem")"
open_list "$work/good.json" || fail "the second key does not work"
RELEASE_KEYS=
open_list "$work/good.json" && fail "a list is accepted without any key"
RELEASE_KEYS=$(public "$work/one.pem")
echo "ok signatures"

try() {
  (
    fetch() { cp "$work/$SERVED" "$2"; }
    has_ed25519() { [ "${NO_OPENSSL:-0}" = 0 ]; }
    pkg_install() { return 1; }
    UPDATER_DIR=$work/seen NODE_STATE=$work/seen
    VERSION=$1 OLD_VERSION=${2:-} ARCH=amd64
    check_release && release_field "$3"
  ) 2>&1
}
mkdir -p "$work/seen"
SERVED=good.json
try 0.6.0 "" linux-amd64 | grep -qx "$(h 3)" || fail "the daemon's checksum is not taken from the list"
try 0.6.0 "" api | grep -qx "sha256:$(h 1)" || fail "the image digest is not taken from the list"
try 0.6.5 "" api | grep -q 'not in the signed list' || fail "an unknown version goes on"
try 0.7.0 "" api | grep -q 'newer installer' || fail "a newer layout goes on"
try 0.5.5 "" api | grep -q 'was withdrawn. Pick' || fail "a withdrawn version is installed"
try 0.5.5 0.5.5 api | grep -qx "sha256:$(h 9)" || fail "a withdrawn version that is installed can not be repaired"
NO_OPENSSL=1 try 0.6.0 "" api | grep -q 'Nothing was changed. Install openssl' || fail "it goes on without OpenSSL"
SERVED=foreign.json
try 0.6.0 "" api | grep -q 'not signed by Imperium' || fail "a foreign list goes on"
NO_OPENSSL=1 try 0.5.0-beta.1 "" linux-amd64 | grep -qx 887ff0e46f18d0eaf1dc15e4a059ccde48ec5165a5e27dc0a99cf85df9862416 || fail "beta.1 does not install any more"
try 0.5.0-beta.1 "" api | grep -q 'before releases were signed' || fail "beta.1 does not say how it is checked"
SERVED=good.json
printf '{"issued_at":101}' >"$work/seen/seen.json"
try 0.6.0 "" api | grep -q 'older than one' || fail "an older list goes on"
printf '{"issued_at":99}' >"$work/seen/seen.json"
try 0.6.0 "" api | grep -qx "sha256:$(h 1)" || fail "a newer list is refused"
printf '{"issued_at":101}' >"$work/seen/release-index.json"
try 0.6.0 "" api | grep -q 'older than one' || fail "a list older than the daemon has seen goes on"
echo "ok release checks"
