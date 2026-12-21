#!/bin/sh
set -eu

BASE=${BASE:-http://127.0.0.1}
LOGIN=${ADMIN_LOGIN:?}
PASSWORD=${ADMIN_PASSWORD:?}
WANT_VERSION=${WANT_VERSION:-0.5.0-beta.1}
SERVER=${SERVER:-1}
NODES=${NODES:-1}
CURL_OPTS=${CURL_OPTS:-}
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT

pass() { printf 'PASS %s\n' "$*"; }
fail() { printf 'FAIL %s\n' "$*"; exit 1; }
j() { python3 -I -c "import json,sys; d=json.load(sys.stdin); print(eval(sys.argv[1], {'d': d}))" "$1"; }
api() {
  m=$1 p=$2
  shift 2
  if [ $# -gt 0 ]; then
    curl -sS $CURL_OPTS -b "$jar" -c "$jar" -X "$m" -H 'content-type: application/json' -d "$1" "$BASE/api$p"
  else
    curl -sS $CURL_OPTS -b "$jar" -c "$jar" -X "$m" "$BASE/api$p"
  fi
}

v=$(api GET /health | j "d['version']")
[ "$v" = "$WANT_VERSION" ] && pass "api health ok, version $v" || fail "api health said version $v"

curl -sS $CURL_OPTS "$BASE/" | grep -q '<title>Imperium' && pass "panel page loads" || fail "panel page did not load"
code=$(curl -sS $CURL_OPTS -o /dev/null -w '%{http_code}' "$BASE/admin/nodes")
[ "$code" = 200 ] && pass "panel deep link answers 200" || fail "panel deep link answered $code"

body=$(printf '{"login":"%s","password":"%s"}' "$LOGIN" "$PASSWORD")
admin=$(api POST /auth/login "$body" | j "d['user']['admin']")
[ "$admin" = True ] && pass "admin $LOGIN signs in" || fail "admin $LOGIN could not sign in"

[ "$NODES" = 0 ] && exit 0

i=0
online=0
while [ "$i" -lt 45 ]; do
  online=$(api GET /admin/nodes | j "sum(1 for n in d if n['status']=='online')")
  [ "$online" -ge "$NODES" ] && break
  i=$((i + 1))
  sleep 4
done
[ "$online" -ge "$NODES" ] && pass "$online node(s) online" || fail "only $online of $NODES node(s) online: $(api GET /admin/nodes)"

[ "$SERVER" = 1 ] || exit 0

node=$(api GET /admin/nodes | j "[n for n in d if n['status']=='online'][-1]['id']")
nodeip=$(api GET /admin/nodes | j "[n for n in d if n['status']=='online'][-1]['apiUrl'].split('//')[1].rsplit(':',1)[0]")
api POST "/admin/nodes/$node/allocations" "{\"ip\":\"$nodeip\",\"ports\":\"25600-25609\"}" >/dev/null
tpl=$(api GET /admin/templates | j "next((t['id'] for t in d if t['name']=='Lab sleeper'), '')")
if [ -z "$tpl" ]; then
  tpl=$(api POST /admin/templates '{"game":"generic","software":"busybox","name":"Lab sleeper","images":[{"label":"busybox","image":"docker.io/library/busybox:latest"}],"startup":"sh -c \"while true; do echo alive; sleep 5; done\"","stop":"^C","installScript":"echo installed > /mnt/server/installed.txt","installImage":"docker.io/library/busybox:latest","installEntrypoint":"sh"}' | j "d['id']")
fi
[ -n "$tpl" ] && pass "lab template $tpl ready" || fail "could not make the lab template"
created=$(api POST /servers "{\"name\":\"lab-$(hostname)\",\"memory\":256,\"disk\":1024,\"template\":\"$tpl\",\"node\":\"$node\",\"start\":true}")
sid=$(printf '%s' "$created" | j "d['id']") || fail "server create failed: $created"
pass "server $sid created on node $node"

i=0
power=
status=installing
while [ "$i" -lt 60 ]; do
  s=$(api GET "/servers/$sid?live=1")
  status=$(printf '%s' "$s" | j "d['status']")
  power=$(printf '%s' "$s" | j "d['power']")
  [ "$power" = running ] && break
  if [ "$status" != installing ] && [ "$status" != None ] && [ "$status" != active ]; then fail "server status $status"; fi
  if [ "$status" != installing ] && [ "$i" -gt 20 ] && [ "$power" = offline ]; then api POST "/servers/$sid/power" '{"signal":"start"}' >/dev/null; fi
  i=$((i + 1))
  sleep 4
done
[ "$power" = running ] && pass "server $sid is running" || fail "server $sid did not start (status $status, power $power)"
