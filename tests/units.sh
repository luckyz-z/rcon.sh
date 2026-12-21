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
