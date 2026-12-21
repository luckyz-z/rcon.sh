#!/bin/sh
set -eu

LAB=${LAB:?set LAB to the lab directory}
export LAB
here=$(cd "$(dirname "$0")" && pwd)
vm=$here/vm.sh
results=$LAB/results.txt
LAB_ENV='IMPERIUM_IMAGE_REGISTRY=10.0.2.2:5000/imperiumhq IMPERIUM_RELEASE_BASE=http://10.0.2.2:8000/daemon IMPERIUM_INSTALLER_URL=http://10.0.2.2:8000/install.sh'
GET='curl -fsSL http://10.0.2.2:8000/install.sh'
PW=LabPassword123

record() {
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" >>"$results"
  printf '%s %s %s (%ss)\n' "$3" "$1" "$2" "$4"
}

timed() {
  label_os=$1 label_mode=$2
  shift 2
  start=$(date +%s)
  if "$@"; then st=PASS; else st=FAIL; fi
  record "$label_os" "$label_mode" "$st" "$(($(date +%s) - start))"
  [ "$st" = PASS ]
}

on() { "$vm" ssh "$@"; }

expect_fail() {
  out=$(on "$1" -- "$2" 2>&1) && { echo "expected a failure from: $2"; return 1; }
  printf '%s\n' "$out" | grep -q "$3" || { printf 'wrong error:\n%s\n' "$out"; return 1; }
}

verify() {
  "$vm" copy "$1" "$here/verify.sh" /root/verify.sh >/dev/null
  on "$1" -- "ADMIN_LOGIN=${3:-admin} ADMIN_PASSWORD=${4:-$PW} NODES=$2 ${5:-} sh /root/verify.sh"
}

node_command() {
  "$vm" copy "$1" "$here/mktoken.sh" /root/mktoken.sh >/dev/null
  on "$1" -- "ADMIN_PASSWORD=$PW sh /root/mktoken.sh $2" | tail -n 1 | sed "s#curl -fsSL https://rcon.sh | sudo sh#$GET | sudo $LAB_ENV sh#"
}

hub() {
  "$vm" up hub ubuntu-24.04 0 listen 24010 3072
  timed ubuntu-24.04 "panel+api, IP, no TLS, root, Docker installed by the installer" \
    on hub -- "$GET | env $LAB_ENV IMPERIUM_ADMIN_PASSWORD=$PW sh -s -- --components panel,api --ip 192.168.77.10 --admin-email admin@example.com"
  timed ubuntu-24.04 "panel+api verify" verify hub 0
}

node_case() {
  name=$1 image=$2 idx=$3 user=$4 prep=$5 label=$6
  "$vm" up "$name" "$image" "$idx" connect 24010 2048
  [ -n "$prep" ] && on "$name" -- "$prep"
  cmd=$(node_command hub "$name")
  [ "$user" = lab ] || cmd=$(printf '%s' "$cmd" | sed 's#| sudo #| #')
  case $prep in *"purge -y curl"*) cmd=$(printf '%s' "$cmd" | sed 's#curl -fsSL #wget -qO- #') ;; esac
  timed "$image" "daemon only via the panel command, $label" on "$name" "$user" -- "$cmd"
  timed "$image" "daemon online, server created and running" verify hub 1
  timed "$image" "re-run repairs and keeps the pairing" on "$name" -- "$GET | env $LAB_ENV sh"
  timed "$image" "used token is refused clearly" expect_fail "$name" "$cmd" "refused the node token"
  timed "$image" "unreachable panel is reported" expect_fail "$name" "$GET | env $LAB_ENV sh -s -- --token=x --panel=http://192.168.77.99" "cannot reach the panel"
}

node_upgrade() {
  timed "$2" "daemon upgrade to $3 keeps pairing" on "$1" -- "$GET | env $LAB_ENV sh -s -- --version $3"
  timed "$2" "node online after upgrade" verify hub 1 admin "$PW" SERVER=0
}

uninstall_case() {
  name=$1 image=$2
  timed "$image" "uninstall keeps data" on "$name" -- "$GET | env $LAB_ENV sh -s -- --uninstall && test -f /etc/imperium/install.conf && ! test -e /usr/local/bin/imperiumd"
  timed "$image" "reinstall after uninstall" on "$name" -- "$GET | env $LAB_ENV sh"
  timed "$image" "purge removes everything" on "$name" -- "$GET | env $LAB_ENV sh -s -- --uninstall --purge && ! test -e /etc/imperium && ! test -e /var/lib/imperium && ! test -e /opt/imperium"
}

aio() {
  name=$1 image=$2 idx=$3 extra=$4 label=$5
  "$vm" up "$name" "$image" "$idx" connect 24010 3072
  timed "$image" "all three, $label" on "$name" -- "$GET | env $LAB_ENV IMPERIUM_ADMIN_PASSWORD=$PW sh -s -- --ip 192.168.77.1$idx --admin-email admin@example.com $extra"
  timed "$image" "all three verify: login, node online, server running" verify "$name" 1
  timed "$image" "re-run is idempotent" on "$name" -- "$GET | env $LAB_ENV sh"
  timed "$image" "verify after re-run" verify "$name" 1 admin "$PW" SERVER=0
}

custom_cert() {
  "$here/certs.sh" "$LAB/certs" panel.lab.test 192.168.77.16
  "$vm" up f45 fedora-45 6 listen 24026 3072
  for f in panel.lab.test.fullchain.pem panel.lab.test.key ca.pem other.key; do "$vm" copy f45 "$LAB/certs/$f" "/root/$f" >/dev/null; done
  args="--domain panel.lab.test --tls custom --cert /root/panel.lab.test.fullchain.pem --admin-email admin@example.com --node-address 192.168.77.16"
  timed fedora-45 "mismatched key is refused" expect_fail f45 "$GET | env $LAB_ENV IMPERIUM_ADMIN_PASSWORD=$PW sh -s -- $args --key /root/other.key" "do not belong together"
  timed fedora-45 "all three, domain, own certificate from a test CA" on f45 -- "$GET | env $LAB_ENV IMPERIUM_ADMIN_PASSWORD=$PW sh -s -- $args --key /root/panel.lab.test.key"
  timed fedora-45 "verify over HTTPS with the test CA" verify f45 1 admin "$PW" "BASE=https://panel.lab.test CURL_OPTS='--resolve panel.lab.test:443:127.0.0.1 --cacert /root/ca.pem'"
  "$vm" down f45
}

letsencrypt() {
  "$vm" up a10 alma-10 7 listen 24027 3072
  timed alma-10 "Let's Encrypt refused for an IP" expect_fail a10 "$GET | sh -s -- --ip 192.168.77.17 --tls letsencrypt --le-email a@example.com --admin-email admin@example.com --yes --dry-run" "needs a domain name"
  timed alma-10 "all three, Let's Encrypt staging" on a10 -- "$GET | env $LAB_ENV IMPERIUM_ACME_CA=https://acme-staging-v02.api.letsencrypt.org/directory IMPERIUM_ADMIN_PASSWORD=$PW sh -s -- --domain panel.lab.test --tls letsencrypt --le-email admin@example.com --admin-email admin@example.com --node-address 192.168.77.17"
  timed alma-10 "Caddy config valid and ACME staging contacted" on a10 -- "docker exec imperium-caddy caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile && docker logs imperium-caddy 2>&1 | grep -q acme-staging"
  timed alma-10 "re-run switches to IP and plain HTTP" on a10 -- "$GET | env $LAB_ENV sh -s -- --ip 192.168.77.17 --tls none --yes"
  timed alma-10 "verify after the switch" verify a10 1
}

case_list=${*:-hub d12 r9 u22 a64 hub-upgrade d13 f45 a10 down-hub}
: >"$results"
"$here/serve.sh" start
for c in $case_list; do
  case $c in
    hub) hub ;;
    d12) node_case d12 debian-12 1 lab "" "sudo user, curl, no Docker"; node_upgrade d12 debian-12 0.5.0-beta.2; "$vm" down d12 ;;
    r9) node_case r9 rocky-9 2 root "dnf -y -q install firewalld && systemctl enable --now firewalld" "root, SELinux enforcing, firewalld on"; uninstall_case r9 rocky-9; "$vm" down r9 ;;
    u22) node_case u22 ubuntu-22.04 3 lab "export DEBIAN_FRONTEND=noninteractive; apt-get -qq update && apt-get -qq install -y docker.io && apt-get -qq purge -y curl" "sudo user, wget only, Ubuntu's docker.io preinstalled"; "$vm" down u22 ;;
    a64) node_case a64 debian-12-arm64 4 lab "" "arm64 emulated, sudo user"; "$vm" down a64 ;;
    hub-upgrade) timed ubuntu-24.04 "panel+api upgrade to 0.5.0-beta.2" on hub -- "$GET | env $LAB_ENV sh -s -- --version 0.5.0-beta.2"; timed ubuntu-24.04 "verify after upgrade" verify hub 0 ;;
    f45) custom_cert ;;
    a10) letsencrypt; uninstall_case a10 alma-10; "$vm" down a10 ;;
    d13) aio d13 debian-13 5 "" "IP, no TLS, root"; uninstall_case d13 debian-13; "$vm" down d13 ;;
    down-hub) "$vm" down hub ;;
    *) echo "unknown case $c" >&2 ;;
  esac
done
printf '\nresults in %s\n' "$results"
