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
old_beta="release 0.5.0-beta.1 layout=1 api=sha256:$(h 9) panel=sha256:$(h 9) linux-amd64=$(h 9) linux-arm64=$(h 9)"
cat >"$work/list" <<EOF
issued 100
$old_beta
release 0.6.0 layout=1 api=sha256:$(h 1) panel=sha256:$(h 2) linux-amd64=$(h 3) linux-arm64=$(h 4)
release 0.7.0 layout=2 api=sha256:$(h 5) panel=sha256:$(h 6) linux-amd64=$(h 7) linux-arm64=$(h 8)
withdrawn 0.5.5 layout=1 api=sha256:$(h 9) panel=sha256:$(h 9) linux-amd64=$(h 9) linux-arm64=$(h 9)
EOF
sign "$work/list" "$work/one.pem" >"$work/good.json"
sign "$work/list" "$work/two.pem" >"$work/foreign.json"
sed 's/"list":"[^"]*"/"list":"'"$(sed 's/0.6.0/0.6.1/' "$work/list" | base64 | tr -d '\n')"'"/' "$work/good.json" >"$work/changed.json"
printf '{}' >"$work/empty.json"
sed 's/^release 0.5.0-beta.1 /withdrawn 0.5.0-beta.1 /' "$work/list" >"$work/withdrawn"
sign "$work/withdrawn" "$work/one.pem" >"$work/withdrawn.json"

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
    list_missing() { [ "$SERVED" = missing ]; }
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
try 0.5.0-beta.1 "" api | grep -q 'not signed by Imperium' || fail "beta.1 goes on with a foreign list"
AMD=d4d0afe6107d61bba0ea911fe70e750dd395d12ea15e0b7ecc666ce97683cc97
SERVED=unreachable
try 0.5.0-beta.1 "" api 2>/dev/null | grep -q 'could not download the signed list' || fail "beta.1 goes on when the list can not be read"
SERVED=missing
NO_OPENSSL=1 try 0.5.0-beta.1 "" linux-amd64 | grep -qx "$AMD" || fail "beta.1 does not install without a list"
SERVED=withdrawn.json
try 0.5.0-beta.1 "" api | grep -q 'was withdrawn. Pick' || fail "a withdrawn beta.1 is installed"
try 0.5.0-beta.1 0.5.0-beta.1 linux-amd64 | grep -qx "$AMD" || fail "a withdrawn beta.1 is repaired with another daemon"
SERVED=good.json
try 0.5.0-beta.1 "" linux-amd64 | grep -qx "$AMD" || fail "beta.1 does not get the updated daemon"
try 0.5.0-beta.1 "" daemon | grep -qx v0.5.0-beta.1.1 || fail "beta.1 does not name the updated daemon"
try 0.5.0-beta.1 "" api | grep -q 'before releases were signed' || fail "beta.1 does not say how it is checked"
for sum in 887ff0e46f18d0eaf1dc15e4a059ccde48ec5165a5e27dc0a99cf85df9862416 80785a95b2bf199d61cab6467c23e2affb16cfad2d46f66f43ee490f06b2eecd; do
  grep -q "$sum" "$root/installer/install.sh" && fail "the installer names a daemon that must not be installed"
done
(
  fetch() { printf '%s\n' "$1" >"$work/asked"; return 1; }
  VERSION=0.5.0-beta.1 ARCH=amd64 BIN=$work/none
  RELEASE_LINE=$(printf '%s\n' "$PINNED" | release_line 0.5.0-beta.1)
  fetch_imperiumd >/dev/null
) || true
grep -qx 'https://github.com/imperiumhq/daemon/releases/download/v0.5.0-beta.1.1/imperiumd-v0.5.0-beta.1.1-linux-amd64' "$work/asked" || fail "beta.1 downloads another daemon"
printf '{"issued_at":101}' >"$work/seen/seen.json"
try 0.6.0 "" api | grep -q 'older than one' || fail "an older list goes on"
printf '{"issued_at":99}' >"$work/seen/seen.json"
try 0.6.0 "" api | grep -qx "sha256:$(h 1)" || fail "a newer list is refused"
printf '{"issued_at":101}' >"$work/seen/release-index.json"
try 0.6.0 "" api | grep -q 'older than one' || fail "a list older than the daemon has seen goes on"
echo "ok release checks"

ETC=$work/etc
mkdir -p "$ETC"
NODE_ADDRESS=198.51.100.7
API_LOCAL_PORT=3080
NEW='imp2_a-token'
cat >"$work/imperiumd" <<'EOF'
#!/bin/sh
[ -n "${OLD_DAEMON:-}" ] && exit 2
[ "$3" = --help ] && exit 0
printf '%s\n' "$*" >"$PAIR_SEEN.args"
printf '%s' "${IMPERIUM_NODE_TOKEN:-}" >"$PAIR_SEEN.token"
[ -z "${PAIR_FAILS:-}" ] || { echo "imperiumd: the panel refused the node token" >&2; exit 1; }
EOF
chmod 755 "$work/imperiumd"
BIN=$work/imperiumd PAIR_SEEN=$work/pair
export PAIR_SEEN
http_status() { printf 200; }
post_json() { cp "$2" "$work/posted"; printf '{"token":"node-secret","nodeUuid":"6d3c1f0e-8a4b-4c55-9f61-2b9e6f0f7a11"}' >"$3"; printf 201; }
forget() { rm -f "$work/posted" "$work/pair.args" "$work/pair.token" "$ETC/node.conf" "$ETC/games.token"; }

forget
enrol http://panel.example.com "$NEW" >"$work/said" 2>&1
[ ! -e "$work/posted" ] || fail "a new token was sent to the panel"
[ "$(cat "$work/pair.token")" = "$NEW" ] || fail "the daemon did not get the token"
grep -q "$NEW" "$work/pair.args" && fail "the token shows up in the list of processes"
grep -q -- '--panel http://panel.example.com --address 198.51.100.7' "$work/pair.args" || fail "the daemon was not told whom to pair with"
grep -q -- '--shown-panel' "$work/pair.args" && fail "a far panel has no second address"
(PAIR_FAILS=1; export PAIR_FAILS; enrol http://panel.example.com "$NEW") >"$work/said" 2>&1 && fail "a refused pairing goes on"
grep -q 'the panel refused the node token' "$work/said" || fail "the reason of the daemon is lost"
[ ! -e "$work/posted" ] || fail "a refused pairing falls back to sending the token"

forget
enrol http://127.0.0.1:3080 "$NEW" https://panel.example.com >"$work/said" 2>&1
grep -q -- '--shown-panel https://panel.example.com' "$work/pair.args" || fail "the panel's own address is lost"

forget
enrol http://panel.example.com an-older-token >"$work/said" 2>&1
grep -q '"token":"an-older-token"' "$work/posted" || fail "an older panel is not paired any more"
grep -q '^PANEL_URL=http://panel.example.com$' "$ETC/node.conf" || fail "the panel is not kept"
grep -q PANEL_LOCAL_URL "$ETC/node.conf" && fail "a far panel was taken for a local one"
grep -q 'without encryption' "$work/said" || fail "nobody hears that the key went over http"
[ "$(cat "$ETC/games.token")" = node-secret ] || fail "the node key is not kept"

forget
(OLD_DAEMON=1; export OLD_DAEMON; enrol http://127.0.0.1:3080 "$NEW" https://panel.example.com) >"$work/said" 2>&1
grep -q '^PANEL_URL=https://panel.example.com$' "$ETC/node.conf" || fail "an older daemon does not get the panel's address"
grep -q '^PANEL_LOCAL_URL=http://127.0.0.1:3080$' "$ETC/node.conf" || fail "the way over this machine is lost"
grep -q 'without encryption' "$work/said" && fail "a panel on this machine needs no warning"
forget
(OLD_DAEMON=1; export OLD_DAEMON; enrol http://panel.example.com "$NEW") >"$work/said" 2>&1 && fail "an older daemon pairs readable over http"
[ ! -e "$work/posted" ] || fail "a command for the encrypted way was sent readable"
grep -q 'Nothing was sent' "$work/said" || fail "nobody hears why an older daemon is not paired"
(OLD_DAEMON=1; export OLD_DAEMON; enrol https://panel.example.com "$NEW") >"$work/said" 2>&1 || fail "an older daemon is not paired over https any more"
grep -q '^PANEL_URL=https://panel.example.com$' "$ETC/node.conf" || fail "the panel is not kept over https"
printf 'PANEL_LOCAL_URL=http://127.0.0.1:3080\n' >>"$ETC/node.conf"
call_locally http://127.0.0.1:4000
[ "$(grep -c PANEL_LOCAL_URL "$ETC/node.conf")" = 1 ] || fail "the local address piles up"
echo "ok pairing"

ADDRESS=new.example.com ADDRESS_KIND=domain TLS=letsencrypt
printf '# paired\nPANEL_URL=https://old.example.com\nNODE_UUID=u\n' >"$ETC/node.conf"
OLD_PANEL_URL=https://old.example.com
move_pairing
grep -qx 'PANEL_URL=https://new.example.com' "$ETC/node.conf" || fail "the node on this machine keeps the old address"
[ "$(grep -c '^PANEL_URL=' "$ETC/node.conf")" = 1 ] || fail "the node has two panel addresses"
grep -qx NODE_UUID=u "$ETC/node.conf" || fail "the node lost its id"
printf 'PANEL_URL=https://elsewhere.example.com\n' >"$ETC/node.conf"
move_pairing
grep -qx 'PANEL_URL=https://elsewhere.example.com' "$ETC/node.conf" || fail "a node of another panel was moved"

kept() {
  (
    STATE=$work/state ADDRESS= ADDRESS_KIND= TLS= LE_EMAIL= CERT= KEY=
    printf "COMPONENTS='panel,api'\nADDRESS='%s'\nADDRESS_KIND='%s'\nTLS='%s'\nLE_EMAIL='%s'\n" "$1" "$2" "$3" "$4" >"$STATE"
    shift 4
    parse "$@"
    load_state
    printf '%s %s %s\n' "$ADDRESS" "$TLS" "$LE_EMAIL"
  )
}
is() { [ "$1" = "$2" ] || fail "expected '$2', got '$1'"; }
is "$(kept a.example.com domain letsencrypt me@example.com)" "a.example.com letsencrypt me@example.com"
is "$(kept a.example.com domain letsencrypt me@example.com --domain b.example.com)" "b.example.com letsencrypt me@example.com"
is "$(kept a.example.com domain letsencrypt me@example.com --cert /c --key /k)" "a.example.com custom me@example.com"
is "$(kept 10.0.0.1 ip none '' --domain b.example.com --le-email you@example.com)" "b.example.com letsencrypt you@example.com"
is "$(kept a.example.com domain none '' --tls none --le-email you@example.com)" "a.example.com none you@example.com"
echo "ok changed settings"

parts() { (old_components=$1; set_components "$2"; keep_parts; printf '%s\n' "$COMPONENTS"); }
is "$(parts panel,api daemon)" panel,api,daemon
is "$(parts panel,api,daemon daemon)" panel,api,daemon
is "$(parts panel,api,daemon panel,api)" panel,api,daemon
is "$(parts panel,api panel)" panel
is "$(parts '' daemon)" daemon
is "$(parts daemon all)" panel,api,daemon
echo "ok parts"

printf 'y' >"$work/tty"
(exec 3<"$work/tty"; ask_yes "Go on?") >/dev/null || fail "an answer without a line end is lost"
: >"$work/tty"
(exec 3<"$work/tty"; ask_yes "Go on?") >"$work/said" 2>&1 && fail "a closed terminal counts as yes"
grep -q 'Nothing was changed' "$work/said" || fail "a closed terminal says nothing"
printf '\n' >"$work/tty"
(exec 3<"$work/tty"; ask_yes "Go on?") >/dev/null || fail "Enter does not take the default"
printf 'INSTALLER_VERSION=0\n' >"$work/sh"
cp "$work/sh" "$work/install.sh"
(cd "$work" && own_file sh) && fail "a file called sh in this folder is taken for the installer"
(cd "$work" && own_file -bash) && fail "a login shell is taken for the installer"
(cd "$work" && own_file install.sh) || fail "sh install.sh does not run itself again"
own_file "$work/install.sh" || fail "a path is not taken"
echo "ok questions"

seen() {
  (
    COMPONENTS= STATE=$work/state
    printf "COMPONENTS='%s'\n" "$1" >"$STATE"
    load_state
    printf '%s\n' "$COMPONENTS"
  )
}
VERSION=0.5.0-beta.2 TLS=none ADDRESS=10.0.0.1 ADDRESS_KIND=ip
set_components panel,api
write_compose
[ "$(seen daemon)" = panel,api,daemon ] || fail "an add-node run hid the panel and the API: $(seen daemon)"
[ "$(seen panel,api,daemon)" = panel,api,daemon ] || fail "parts are doubled: $(seen panel,api,daemon)"
set_components api
write_compose
[ "$(seen daemon)" = api,daemon ] || fail "only the API runs here: $(seen daemon)"
rm -f "$DIR/compose.yml"
[ "$(seen daemon)" = daemon ] || fail "a node without a panel gained parts: $(seen daemon)"
echo "ok parts that an older installer forgot"
