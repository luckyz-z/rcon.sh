#!/bin/sh
set -eu

LAB=${LAB:?set LAB to the lab directory}
export LAB
here=$(cd "$(dirname "$0")" && pwd)
vm=$here/vm.sh
results=$LAB/features.txt
NEW=${NEW:-0.5.0-beta.2}
API_REPO=${API_REPO:-$here/../../../imperium-api}
PLUGINS=${PLUGINS:?set PLUGINS to a folder with player-notes.imp and sandbox-probe.imp}
LAB_ENV='IMPERIUM_IMAGE_REGISTRY=10.0.2.2:5000/imperiumhq IMPERIUM_RELEASE_BASE=http://10.0.2.2:8000/daemon IMPERIUM_INSTALLER_URL=http://10.0.2.2:8000/install.sh'
GET='curl -fsSL http://10.0.2.2:8000/install.sh'
PW=LabPassword123

on() { "$vm" ssh "$@"; }

timed() {
  label_os=$1 label=$2
  shift 2
  start=$(date +%s)
  if "$@"; then st=PASS; else st=FAIL; fi
  printf '%s\t%s\t%s\t%s\n' "$label_os" "$label" "$st" "$(($(date +%s) - start))" >>"$results"
  printf '== %s %s: %s (%ss)\n' "$st" "$label_os" "$label" "$(($(date +%s) - start))"
}

prepare() {
  name=$1 ip=$2
  "$here/certs.sh" "$LAB/certs-$name" panel.lab.test "$ip" >/dev/null
  "$here/certs.sh" "$LAB/certs-$name" mail.lab.test "$ip" >/dev/null
  on "$name" -- 'mkdir -p /root/lab && chmod 755 /root/lab'
  for f in "$LAB/certs-$name/ca.pem" "$LAB/certs-$name/panel.lab.test.fullchain.pem" "$LAB/certs-$name/panel.lab.test.key" "$LAB/certs-$name/mail.lab.test.fullchain.pem" "$LAB/certs-$name/mail.lab.test.key" "$PLUGINS/player-notes.imp" "$PLUGINS/sandbox-probe.imp" "$here/features.ts" "$here/verify.sh" "$API_REPO/tests/smtp-server.py"; do
    "$vm" copy "$name" "$f" "/root/lab/" >/dev/null
  done
  on "$name" -- 'chmod 644 /root/lab/*'
}

ARGS="--domain panel.lab.test --tls custom --cert /root/lab/panel.lab.test.fullchain.pem --key /root/lab/panel.lab.test.key --admin-email admin@example.com"

features() {
  name=$1 what=$2
  shift 2
  on "$name" -- "docker run --rm --network host --add-host panel.lab.test:127.0.0.1 -v /root/lab:/lab:ro,z -e NODE_EXTRA_CA_CERTS=/lab/ca.pem -e ADMIN_PASSWORD=$PW $* \$(docker inspect -f '{{.Config.Image}}' imperium-api) bun /lab/features.ts $what"
}

server() {
  on "$1" -- "ADMIN_LOGIN=admin ADMIN_PASSWORD=$PW NODES=1 WANT_VERSION=\${WANT:-0.5.0-beta.1} BASE=https://panel.lab.test CURL_OPTS='--resolve panel.lab.test:443:127.0.0.1 --cacert /root/lab/ca.pem' sh /root/lab/verify.sh"
}

sandbox_facts() {
  on "$1" -- 'set -e
    f=$(docker inspect -f "{{.HostConfig.Privileged}} {{.HostConfig.NetworkMode}} {{.HostConfig.ReadonlyRootfs}} {{.HostConfig.CapDrop}} {{.HostConfig.CapAdd}} {{len .Mounts}}" imperium-plugins)
    echo "plugins container: $f"
    case "$f" in "false none true [ALL] [CAP_SETGID CAP_SETUID] 1"|"false none true [ALL] [SETUID SETGID] 1") ;; *) exit 1 ;; esac
    docker inspect -f "{{range .Config.Env}}{{println .}}{{end}}" imperium-plugins | cut -d= -f1 | grep -E "KEY|PASSWORD|DATABASE" && exit 1
    docker inspect -f "{{.HostConfig.Privileged}} {{.HostConfig.CapAdd}}" imperium-api | grep -q "^false" || exit 1
    ps -eo uid,args | grep "[r]unner/sdk/server/runtime.ts"
    ! ps -eo uid,args | grep "[r]unner/sdk/server/runtime.ts" | grep -Ev "^ *5[1-9][0-9]{3} |^ *6[01][0-9]{3} "'
}

mail_server() {
  on "$1" -- "systemctl stop lab-smtp-$2 2>/dev/null; systemctl reset-failed lab-smtp-$2 2>/dev/null; systemd-run -q --unit lab-smtp-$2 sh -c \"exec python3 -I /root/lab/smtp-server.py --host 0.0.0.0 --port $3 --mode $2 --cert /root/lab/mail.lab.test.fullchain.pem --key /root/lab/mail.lab.test.key --user panel@lab.test --password 'lab mail password' >/root/smtp-$2.log 2>&1\""
}

override() {
  on "$1" -- "cat >/opt/imperium/compose.override.yml <<EOF
services:
  api:
    extra_hosts:
      - mail.lab.test:host-gateway
$2
EOF
cd /opt/imperium && docker compose up -d >/dev/null 2>&1 && sleep 3 && i=0; while [ \$i -lt 60 ] && [ \"\$(docker inspect -f '{{.State.Health.Status}}' imperium-api)\" != healthy ]; do i=\$((i+1)); sleep 2; done"
}

mail() {
  name=$1 image=$2
  mail_server "$name" starttls 2525
  mail_server "$name" tls 2465
  override "$name" ""
  timed "$image" "SMTP refuses a certificate it cannot trust" features "$name" mail-untrusted -e SMTP_PORT=2525
  override "$name" "    environment:
      NODE_EXTRA_CA_CERTS: /lab-ca.pem
    volumes:
      - /root/lab/ca.pem:/lab-ca.pem:ro,z"
  timed "$image" "SMTP send test over STARTTLS" features "$name" mail -e SMTP_PORT=2525
  timed "$image" "SMTP send test over TLS" features "$name" mail -e SMTP_PORT=2465 -e SMTP_MODE=tls
  timed "$image" "both mails arrived signed in and encrypted" on "$name" -- 'for m in starttls tls; do grep "\"event\": \"mail\"" /root/smtp-$m.log | tail -n 1 | grep "\"tls\": true" | grep "\"auth\": \"panel@lab.test\"" | grep -q "owner@lab.test" || exit 1; done; tail -n 1 /root/smtp-tls.log | cut -c1-260'
}

check_all() {
  name=$1 image=$2
  timed "$image" "node online, server running, over HTTPS" server "$name"
  timed "$image" "player-notes and the hostile probe run sandboxed" features "$name" plugins
  timed "$image" "the plugin container holds no more than it should" sandbox_facts "$name"
  on "$name" -- 'docker stop -t 3 imperium-plugins >/dev/null'
  timed "$image" "nothing falls back when the plugin container is stopped" features "$name" sandbox-down
  timed "$image" "no plugin process runs anywhere then" on "$name" -- '! pgrep -af "[s]dk/server/runtime.ts"'
  on "$name" -- 'docker start imperium-plugins >/dev/null'
  timed "$image" "plugins come back with the container" features "$name" sandbox-back
  timed "$image" "console and files over HTTPS through the panel" features "$name" console
  mail "$name" "$image"
}

clean() {
  name=$1 image=$2 idx=$3 prep=$4
  "$vm" up "$name" "$image" "$idx" listen "2403$idx" 3072
  prepare "$name" "192.168.77.1$idx"
  [ -z "$prep" ] || on "$name" -- "$prep"
  timed "$image" "clean install of $NEW, own certificate" on "$name" -- "$GET | env $LAB_ENV IMPERIUM_ADMIN_PASSWORD=$PW sh -s -- $ARGS --node-address 192.168.77.1$idx"
  check_all "$name" "$image"
}

upgrade() {
  name=$1 image=$2 idx=$3
  "$vm" up "$name" "$image" "$idx" listen "2403$idx" 3072
  prepare "$name" "192.168.77.1$idx"
  timed "$image" "published beta.1 from rcon.sh, ghcr.io and GitHub" on "$name" -- "curl -fsSL https://rcon.sh/install.sh | env IMPERIUM_ADMIN_PASSWORD=$PW sh -s -- $ARGS --node-address 192.168.77.1$idx"
  timed "$image" "beta.1: node online, server running" server "$name"
  timed "$image" "beta.1: a sandboxed plugin is refused" features "$name" no-sandbox
  timed "$image" "re-running the installer upgrades to $NEW" on "$name" -- "$GET | env $LAB_ENV sh"
  timed "$image" "the stack runs $NEW" on "$name" -- "docker inspect -f '{{.Config.Image}}' imperium-api imperium-panel imperium-plugins | grep -c ':$NEW\$' | grep -qx 3"
  check_all "$name" "$image"
  timed "$image" "re-run again changes nothing that matters" on "$name" -- "$GET | env $LAB_ENV sh"
  timed "$image" "plugins still run sandboxed" features "$name" plugins
}

touch "$results"
for c in ${*:-u24 d12 r9 up}; do
  case $c in
    u24) clean u24 ubuntu-24.04 1 "" ;;
    d12) clean d12 debian-12 2 "" ;;
    r9)
      clean r9 rocky-9 3 "dnf -y -q install firewalld && systemctl enable --now firewalld"
      timed rocky-9 "SELinux is still enforcing with no denials for Imperium" on r9 -- 'getenforce | grep -qx Enforcing && ! ausearch --input-logs -m avc -ts boot 2>/dev/null | grep -E "imperium|bun|tini"'
      timed rocky-9 "Docker with its own SELinux separation turned on" on r9 -- "sed -i 's/{/{\"selinux-enabled\": true, /' /etc/docker/daemon.json && systemctl restart docker && cd /opt/imperium && docker compose up -d --force-recreate >/dev/null 2>&1; sleep 20; docker info -f '{{.SecurityOptions}}' | grep selinux; ps -eo label,args | grep '[r]unner/main.ts'"
      timed rocky-9 "plugins run sandboxed with it too" features r9 plugins
      ;;
    up) upgrade up ubuntu-24.04 4 ;;
    down-*) "$vm" down "${c#down-}" ;;
    *) echo "unknown case $c" >&2 ;;
  esac
done
