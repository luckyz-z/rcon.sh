#!/bin/sh
set -eu
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
body=$(printf '{"login":"admin","password":"%s"}' "${ADMIN_PASSWORD:?}")
curl -fsS -c "$jar" -H 'content-type: application/json' -d "$body" http://127.0.0.1/api/auth/login >/dev/null
node=$(curl -fsS -b "$jar" -H 'content-type: application/json' -d "{\"name\":\"$1\",\"fqdn\":\"$1.lab.example.com\",\"memoryMiB\":2048,\"diskMiB\":10240}" http://127.0.0.1/api/admin/nodes | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["id"])')
curl -fsS -b "$jar" -H 'content-type: application/json' -d "{\"node\":\"$node\"}" http://127.0.0.1/api/admin/nodes/enrol-token | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["command"])'
