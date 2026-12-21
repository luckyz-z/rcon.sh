#!/bin/sh
set -eu

LAB=${LAB:?set LAB to the lab directory}
export LAB
INDEX_URL=${INDEX_URL:?set INDEX_URL to the test index the images and imperiumd were built for}
PUBKEY=${PUBKEY:?set PUBKEY to its public key}
here=$(cd "$(dirname "$0")" && pwd)
vm=$here/vm.sh
results=$LAB/updater.txt
name=${NAME:-up-u24}
image=${IMAGE:-ubuntu-24.04}
OLD=${OLD:-0.5.0-beta.2}
GOOD=${GOOD:-0.5.0-beta.3}
BAD=${BAD:-0.5.0-beta.4}
PW=LabPassword123
LAB_ENV='IMPERIUM_IMAGE_REGISTRY=10.0.2.2:5000/imperiumhq IMPERIUM_RELEASE_BASE=http://10.0.2.2:8000/daemon IMPERIUM_INSTALLER_URL=http://10.0.2.2:8000/install.sh'
GET='curl -fsSL http://10.0.2.2:8000/install.sh'

on() { "$vm" ssh "$name" -- "$@"; }

timed() {
  label=$1
  shift
  start=$(date +%s)
  if "$@"; then st=PASS; else st=FAIL; fi
  printf '%s\t%s\t%s\t%s\n' "$image" "$label" "$st" "$(($(date +%s) - start))" >>"$results"
  printf '== %s %s\n' "$st" "$label"
}

api() {
  on "curl -sS -b /root/jar -c /root/jar -X $1 -H 'content-type: application/json' ${3:+-d '$3'} http://127.0.0.1/api$2"
}

field() { python3 -I -c "import json,sys; d=json.load(sys.stdin); print(eval(sys.argv[1], {'d': d}))" "$1"; }

login() { api POST /auth/login "{\"login\":\"admin\",\"password\":\"$PW\"}" >/dev/null; }

trust_test_list() {
  on "cat >/opt/imperium/compose.override.yml <<EOF
services:
  api:
    environment:
      IMPERIUM_INDEX_URL: $INDEX_URL
      IMPERIUM_RELEASE_PUBKEY: $PUBKEY
EOF
cd /opt/imperium && docker compose up -d >/dev/null 2>&1; i=0; while [ \$i -lt 60 ] && [ \"\$(docker inspect -f '{{.State.Health.Status}}' imperium-api)\" != healthy ]; do i=\$((i+1)); sleep 2; done"
}

has_helper() {
  login
  [ "$(api GET /admin/updates | field "d['helper']")" = True ] || return 1
  on '! docker inspect -f "{{range .Mounts}}{{println .Source}}{{end}}" imperium-api imperium-plugins | grep docker.sock
    [ "$(docker inspect -f "{{range .Mounts}}{{if eq .Destination \"/updater/status\"}}{{.RW}}{{end}}{{end}}" imperium-api)" = false ]
    ! docker exec imperium-api sh -c "echo x > /updater/status/status.json" 2>/dev/null
    systemctl is-active imperium-updater.path'
}

update_to() {
  login
  api POST /admin/updates/check '{}' >/dev/null
  api POST /admin/updates/panel "{\"version\":\"$1\",\"password\":\"$PW\"}" | field "d['current']['state']" || return 1
  i=0
  while [ "$i" -lt 200 ]; do
    state=$(api GET /admin/updates 2>/dev/null | field "d['current'] and 'busy' or d['history'][0]['state']" 2>/dev/null || echo away)
    case $state in busy|away) ;; *) break ;; esac
    i=$((i + 1))
    sleep 3
  done
  echo "ended $state"
  [ "$state" = "$2" ] && [ "$(api GET /health | field "d['version']")" = "$3" ]
}

node_update() {
  login
  before=$(on 'docker ps -q --no-trunc --filter label=com.imperiumpanel.server; docker inspect -f "{{.State.StartedAt}}" $(docker ps -q --filter label=com.imperiumpanel.server)')
  sleep 70
  id=$(api GET /admin/updates | field "[n['id'] for n in d['nodes'] if n['behind']][0]")
  api POST /admin/updates/nodes "{\"nodes\":[\"$id\"],\"password\":\"$PW\"}" >/dev/null
  i=0
  while [ "$i" -lt 100 ] && [ "$(api GET /admin/updates | field "bool(d['current'])")" = True ]; do i=$((i + 1)); sleep 3; done
  [ "$(api GET /admin/updates | field "d['history'][0]['state']")" = "done" ] || return 1
  after=$(on 'docker ps -q --no-trunc --filter label=com.imperiumpanel.server; docker inspect -f "{{.State.StartedAt}}" $(docker ps -q --filter label=com.imperiumpanel.server)')
  [ -n "$before" ] && [ "$before" = "$after" ] || { echo "a game server restarted"; return 1; }
  on "imperiumd --version | grep -q $GOOD && test -x /usr/local/bin/imperiumd.previous"
}

hostile_requests() {
  on 'set -e
    before=$(grep IMPERIUM_VERSION= /opt/imperium/.env)
    for body in "{\"id\":\"6d3c1f0e-8a4b-4c55-9f61-2b9e6f0f7a11\",\"version\":\"0.0.1\"}" "{\"id\":\"6d3c1f0e-8a4b-4c55-9f61-2b9e6f0f7a11\",\"version\":\"99.0.0\"}" "{\"id\":\"6d3c1f0e-8a4b-4c55-9f61-2b9e6f0f7a11\",\"version\":\"1.0.0\",\"image\":\"evil\"}" "x"; do
      docker exec imperium-api sh -c "printf %s \"\$1\" > /updater/inbox/request.json" sh "$body"; sleep 8
    done
    docker exec imperium-api ln -s /etc/shadow /updater/inbox/request.json; sleep 8
    docker exec imperium-api mkdir /updater/inbox/request.json; sleep 8
    test -s /etc/shadow
    test -z "$(ls -A /var/lib/imperium-updater/inbox)"
    test "$before" = "$(grep IMPERIUM_VERSION= /opt/imperium/.env)"
    systemctl is-active imperium-updater.path'
}

cut_short() {
  login
  api POST /admin/updates/panel "{\"version\":\"$1\",\"password\":\"$PW\"}" >/dev/null
  on 'f=/var/lib/imperium-updater/status/status.json; i=0; while [ $i -lt 300 ] && ! { grep -q "\"state\": \"running\"" $f && grep -q "^  \"step\": \"backup\"" $f; }; do i=$((i+1)); sleep 1; done; systemctl kill -s KILL imperium-updater.service; sleep 3; systemctl start imperium-updater.service
    grep "\"state\"" $f; ! grep -q "\"state\": \"running\"" $f'
}

restore() {
  on "printf 'restore\n' | script -qec 'imperium-updater restore' /dev/null && grep -q '\"state\": \"restored\"' /var/lib/imperium-updater/status/status.json"
}

"$vm" up "$name" "$image" "${INDEX:-5}" "${LINK:-listen}" "${LINK_PORT:-24050}" 3072
timed "install $OLD with the updater" on "$GET | env $LAB_ENV IMPERIUM_ADMIN_PASSWORD=$PW sh -s -- --components all --ip 192.168.77.15 --admin-email admin@example.com --version $OLD"
timed "trust the test list" trust_test_list
timed "the helper is there and the API can not write its status" has_helper
"$vm" copy "$name" "$here/verify.sh" /root/verify.sh >/dev/null
timed "a game server runs" on "ADMIN_LOGIN=admin ADMIN_PASSWORD=$PW NODES=1 WANT_VERSION=$OLD sh /root/verify.sh"
timed "hostile requests change nothing" hostile_requests
timed "update the panel to $GOOD" update_to "$GOOD" "done" "$GOOD"
timed "update the node and leave game servers alone" node_update
timed "$BAD is unhealthy and $GOOD comes back" update_to "$BAD" rolled_back "$GOOD"
timed "an update killed halfway ends in a known state" cut_short "$BAD"
timed "restore the database by hand" restore
timed "re-running the installer keeps the newer version" on "$GET | env $LAB_ENV sh && grep -q IMPERIUM_VERSION=$GOOD /opt/imperium/.env"
timed "uninstall removes the updater and keeps its backups" on "$GET | env $LAB_ENV sh -s -- --uninstall --yes && test ! -e /usr/local/sbin/imperium-updater && test ! -e /etc/systemd/system/imperium-updater.path && ls /var/lib/imperium-updater/backups/*.dump"
cat "$results"
