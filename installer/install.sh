#!/bin/sh
set -eu

INSTALLER_VERSION=0.5.0-beta.2.1
BETA_VERSION=0.5.0-beta.2.1
STABLE_VERSION=

REGISTRY=${IMPERIUM_IMAGE_REGISTRY:-ghcr.io/imperiumhq}
RELEASE_BASE=${IMPERIUM_RELEASE_BASE:-https://github.com/imperiumhq/daemon/releases/download}
INSTALLER_URL=${IMPERIUM_INSTALLER_URL:-https://rcon.sh/install.sh}
DIR=${IMPERIUM_DIR:-/opt/imperium}
ETC=/etc/imperium
STATE=$ETC/install.conf
LOG=${IMPERIUM_LOG:-/var/log/imperium-install.log}
BIN=/usr/local/bin/imperiumd
UNIT=/etc/systemd/system/imperiumd.service
UPDATER=/usr/local/sbin/imperium-updater
UPDATER_DIR=/var/lib/imperium-updater
NODE_STATE=/var/lib/imperium
UPDATER_CONF=$ETC/updater.toml
UPDATER_UNITS=/etc/systemd/system
LAYOUT=1
RELEASE_KEYS=MCowBQYDK2VwAyEAZqh/JY1TNgAg/+dL4/gr6XXTly3kwBbIFv1eCp437po=
INDEX_URL=https://github.com/imperiumhq/daemon/releases/download/release-index/index.json
PINNED='release 0.5.0-beta.2 layout=1 api=sha256:6c8d4ad78e126ddab96c9233f311104ea8d172696aed34fff95b26de7edd0ad1 panel=sha256:0baadb93ffeea4d34834db142bb4b8db925d539e29dc1c02e3460336ae6e3bb7 daemon=v0.5.0-beta.2 linux-amd64=19c6783e4e643376f8a84fe5a010a3cc4cf0475c61c34947532ae57b80da4175 linux-arm64=2168ade2fb701216c1d9f668c0a395bcdfa52683cf951be26144942781fd673c
release 0.5.0-beta.1 layout=1 api=sha256:c6360d8f18d8e3a6af05a21be91c11c9807c7727bb300ffb63b0e3c5731596e5 panel=sha256:7179aaa3707fe90d96f3a896e000c12d654fbc75ef2ce30a5ae53fc99f620ad3 daemon=v0.5.0-beta.1.1 linux-amd64=d4d0afe6107d61bba0ea911fe70e750dd395d12ea15e0b7ecc666ce97683cc97 linux-arm64=7bd4be0635b146538b45565eaf9cf90717f2ce45d4af59f172695f68e21b3f3a'
API_LOCAL_PORT=${IMPERIUM_API_LOCAL_PORT:-3080}
DAEMON_PORT=8080
SFTP_PORT=2022

COMPONENTS=
old_components=
ADDRESS=
ADDRESS_KIND=
TLS=
LE_EMAIL=
CERT=
KEY=
ADMIN_EMAIL=
ADMIN_USERNAME=
ADMIN_PASSWORD=${IMPERIUM_ADMIN_PASSWORD:-}
PANEL_URL=
API_URL=
TOKEN=
NODE_ADDRESS=${IMPERIUM_NODE_ADDRESS:-}
VERSION=
VERSION_GIVEN=0
OLD_VERSION=
OLD_PANEL_URL=
BACKUP=
RELEASE_LINE=
UPDATER_HELD=0
CHANNEL=
YES=0
DRY=0
UNINSTALL=0
PURGE=0
NO_FIREWALL=0

WANT_PANEL=0
WANT_API=0
WANT_DAEMON=0
INTERACTIVE=0
GENERATED_PASSWORD=0
ADMIN_DONE=0
UPGRADE=0
NEED_DOCKER=0
FIREWALL=
OS_ID=
OS_VERSION=
OS_LIKE=
OS_NAME=
ARCH=
FAMILY=
DL=
COMPOSE=
WORK=

if [ -t 1 ]; then
  B=$(printf '\033[1m'); D=$(printf '\033[2m'); R=$(printf '\033[0m'); G=$(printf '\033[32m'); Y=$(printf '\033[33m'); E=$(printf '\033[31m'); A=$(printf '\033[38;5;69m')
else
  B=; D=; R=; G=; Y=; E=; A=
fi

log() { [ -w "$LOG" ] && printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >>"$LOG" 2>/dev/null; return 0; }
say() { printf '  %s\n' "$*"; log "$*"; }
step() { printf '\n%s%s%s\n' "$B" "$*" "$R"; log "== $*"; }
ok() { printf '  %sok%s  %s\n' "$G" "$R" "$*"; log "ok $*"; }
warn() { printf '  %swarning%s  %s\n' "$Y" "$R" "$*"; log "warning $*"; }
die() { printf '\n%serror%s: %s\n\n' "$E" "$R" "$*" >&2; log "error $*"; exit 1; }
run() { log "run $*"; "$@" >>"$LOG" 2>&1; }
has() { command -v "$1" >/dev/null 2>&1; }

usage() {
  cat <<EOF
Imperium installer $INSTALLER_VERSION (beta)

  curl -fsSL https://rcon.sh | sh
  curl -fsSL https://rcon.sh | sh -s -- [options]

Runs a short menu when a terminal is attached. Every answer is also a flag:

  --components LIST     panel, api and daemon, comma separated, or all (default all)
  --domain NAME         the panel's domain name
  --ip ADDRESS          use an IP address instead of a domain (default: this machine's public IP)
  --tls MODE            letsencrypt, custom or none (default letsencrypt with a domain, none with an IP)
  --le-email EMAIL      email for Let's Encrypt notices
  --cert FILE --key FILE  your own certificate and key, PEM files
  --admin-email EMAIL   the first admin account
  --admin-username NAME (default admin)
  --admin-password PASS or set IMPERIUM_ADMIN_PASSWORD; left empty, one is generated and shown once
  --panel-url URL       daemon only and API only: where the panel is
  --api-url URL         panel only: where the API is
  --token TOKEN         daemon only: the node token from Admin, Nodes, Add node
  --node-address ADDR   the address the panel uses to reach this node (default: detected)

  --version VERSION     install this version instead of the latest beta
  --channel beta        the release channel (only beta exists for now)
  --yes, -y             no questions, use flags and defaults
  --dry-run             check this machine and print the plan, change nothing
  --no-firewall         leave ufw and firewalld alone
  --uninstall           remove Imperium and keep its data
  --uninstall --purge   remove Imperium and delete its data
  --help                this help

Adding a node from the panel: copy the command from Admin, Nodes, Add node.
It looks like: curl -fsSL https://rcon.sh | sudo sh -s -- --token=TOKEN --panel=URL

Docs: https://imperiumpanel.com/docs/install
EOF
}

parse() {
  while [ $# -gt 0 ]; do
    arg=$1
    shift
    case $arg in
      --*=*) key=${arg%%=*}; val=${arg#*=}; given=1 ;;
      *) key=$arg; val=; given=0 ;;
    esac
    case $key in
      --components|--domain|--ip|--tls|--le-email|--cert|--key|--admin-email|--admin-username|--admin-password|--panel-url|--panel|--api-url|--token|--node-address|--version|--channel)
        if [ "$given" = 0 ]; then
          [ $# -gt 0 ] || die "$key needs a value. Run with --help to see the options."
          val=$1
          shift
        fi
        ;;
    esac
    case $key in
      --components) COMPONENTS=$val ;;
      --domain) ADDRESS=$val; ADDRESS_KIND=domain ;;
      --ip) ADDRESS=$val; ADDRESS_KIND=ip ;;
      --tls) TLS=$val ;;
      --le-email) LE_EMAIL=$val ;;
      --cert) CERT=$val ;;
      --key) KEY=$val ;;
      --admin-email) ADMIN_EMAIL=$val ;;
      --admin-username) ADMIN_USERNAME=$val ;;
      --admin-password) ADMIN_PASSWORD=$val ;;
      --panel-url|--panel) PANEL_URL=$val ;;
      --api-url) API_URL=$val ;;
      --token) TOKEN=$val ;;
      --node-address) NODE_ADDRESS=$val ;;
      --version) VERSION=$val ;;
      --channel) CHANNEL=$val ;;
      --yes|-y) YES=1 ;;
      --dry-run) DRY=1 ;;
      --no-firewall) NO_FIREWALL=1 ;;
      --uninstall) UNINSTALL=1 ;;
      --purge) PURGE=1 ;;
      --help|-h) usage; exit 0 ;;
      *) die "unknown option $arg. Run with --help to see the options." ;;
    esac
  done
}

ARGS_FOR_SUDO=
quote() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }

own_file() {
  case $1 in
    */*) ;;
    -*|sh|dash|bash|ash|ksh|zsh|busybox) return 1 ;;
  esac
  [ -f "$1" ] && [ -r "$1" ]
}

become_root() {
  [ "$(id -u)" = 0 ] && return 0
  [ "$DRY" = 1 ] && return 0
  has sudo || die "run this as root, or install sudo. Imperium installs system services, so it needs root."
  printf '  Imperium needs root to install services. Asking sudo.\n'
  keep=IMPERIUM_ADMIN_PASSWORD,IMPERIUM_IMAGE_REGISTRY,IMPERIUM_RELEASE_BASE,IMPERIUM_INSTALLER_URL,IMPERIUM_DIR,IMPERIUM_LOG,IMPERIUM_NODE_ADDRESS,IMPERIUM_TTY,IMPERIUM_ACME_CA,IMPERIUM_NO_IP_LOOKUP,IMPERIUM_SKIP_OS_CHECK,IMPERIUM_API_LOCAL_PORT
  if own_file "$0" && grep -q '^INSTALLER_VERSION=' "$0" 2>/dev/null; then
    eval "exec sudo --preserve-env=$keep sh $(quote "$0") $ARGS_FOR_SUDO"
  fi
  tmp=$(mktemp)
  fetch "$INSTALLER_URL" "$tmp" || die "could not download the installer again from $INSTALLER_URL to run it with sudo. Run it as root instead."
  chmod 644 "$tmp"
  eval "exec sudo --preserve-env=$keep sh $(quote "$tmp") $ARGS_FOR_SUDO"
}

pick_downloader() {
  if has curl; then DL=curl
  elif has wget; then DL=wget
  else die "neither curl nor wget is installed. Install one of them and run this again."
  fi
}

fetch() {
  case $DL in
    curl) curl -fsSL --retry 3 --connect-timeout 15 -o "$2" "$1" ;;
    wget) wget -q --tries=3 --timeout=30 -O "$2" "$1" ;;
  esac
}

http_status() {
  case $DL in
    curl)
      code=$(curl -s -o /dev/null -w '%{http_code}' --connect-timeout 10 --max-time 20 "$1" 2>/dev/null) || true
      printf '%s' "${code:-000}"
      ;;
    wget)
      code=$(wget -S -q -O /dev/null --tries=1 --timeout=15 "$1" 2>&1 | awk '/^  HTTP\//{c=$2} END{print c}')
      printf '%s' "${code:-000}"
      ;;
  esac
}

post_json() {
  case $DL in
    curl)
      code=$(curl -s -o "$3" -w '%{http_code}' --connect-timeout 10 --max-time 60 -H 'content-type: application/json' -H 'accept: application/json' --data-binary @"$2" "$1" 2>/dev/null) || true
      printf '%s' "${code:-000}"
      ;;
    wget)
      code=$(wget -S -q -O "$3" --tries=1 --timeout=60 --content-on-error --header='content-type: application/json' --header='accept: application/json' --post-file="$2" "$1" 2>&1 | awk '/^  HTTP\//{c=$2} END{print c}')
      printf '%s' "${code:-000}"
      ;;
  esac
}

json_get() { sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"\\([^\"]*\\)\".*/\\1/p" "$2" | head -n 1; }
json_str() { printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'; }

open_tty() {
  [ "$YES" = 1 ] && return 0
  src=${IMPERIUM_TTY:-/dev/tty}
  if [ -r "$src" ] && (exec 3<"$src") 2>/dev/null; then
    exec 3<"$src"
    INTERACTIVE=1
  fi
}

ask() {
  if [ -n "$2" ]; then printf '  %s %s[%s]%s: ' "$1" "$D" "$2" "$R"; else printf '  %s: ' "$1"; fi
  answer=
  IFS= read -r answer <&3 || [ -n "$answer" ] || die "the terminal was closed before every question was answered. Nothing was changed."
  [ -n "$answer" ] || answer=$2
}

ask_secret() {
  printf '  %s: ' "$1"
  stty -echo 2>/dev/null <&3 || true
  answer=
  closed=0
  IFS= read -r answer <&3 || [ -n "$answer" ] || closed=1
  stty echo 2>/dev/null <&3 || true
  printf '\n'
  [ "$closed" = 0 ] || die "the terminal was closed before every question was answered. Nothing was changed."
}

ask_yes() {
  ask "$1 [Y/n]" ""
  case $answer in ''|y|Y|yes|Yes|YES) return 0 ;; *) return 1 ;; esac
}

valid_email() { printf '%s' "$1" | grep -Eq '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'; }
valid_username() { printf '%s' "$1" | grep -Eq '^[A-Za-z0-9_.-]{2,32}$'; }
is_ipv4() { printf '%s' "$1" | grep -Eq '^([0-9]{1,3}\.){3}[0-9]{1,3}$'; }
is_ip() { is_ipv4 "$1" || printf '%s' "$1" | grep -Eq '^[0-9A-Fa-f:]+:[0-9A-Fa-f:]*$'; }
valid_domain() { printf '%s' "$1" | grep -Eq '^([A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z]{2,}$'; }
valid_url() { printf '%s' "$1" | grep -Eq '^https?://[^/[:space:]]+/?$'; }
private_ip() {
  case $1 in
    10.*|192.168.*|127.*|169.254.*|172.1[6-9].*|172.2[0-9].*|172.3[01].*|100.6[4-9].*|100.[7-9][0-9].*|100.1[01][0-9].*|100.12[0-7].*) return 0 ;;
    *) return 1 ;;
  esac
}

osr() { sed -n "s/^$1=//p" /etc/os-release | tr -d "\"'" | head -n 1; }

detect_os() {
  [ "$(uname -s)" = Linux ] || die "Imperium runs on Linux only, this is $(uname -s)."
  [ -r /etc/os-release ] || die "cannot tell which Linux this is (no /etc/os-release)."
  OS_ID=$(osr ID)
  OS_VERSION=$(osr VERSION_ID)
  OS_LIKE=$(osr ID_LIKE)
  OS_NAME=$(osr PRETTY_NAME)
  [ -n "$OS_NAME" ] || OS_NAME=$OS_ID
  major=${OS_VERSION%%.*}
  supported=0
  case $OS_ID in
    ubuntu) FAMILY=debian; case $OS_VERSION in 22.04|24.04|26.04) supported=1 ;; esac ;;
    debian) FAMILY=debian; case $major in 12|13) supported=1 ;; esac ;;
    rocky|almalinux|rhel) FAMILY=rhel; case $major in 9|10) supported=1 ;; esac ;;
    fedora) FAMILY=fedora; [ "${major:-0}" -ge 42 ] 2>/dev/null && supported=1 ;;
    *)
      case " $OS_LIKE " in
        *" debian "*|*" ubuntu "*) FAMILY=debian ;;
        *" rhel "*|*" fedora "*) FAMILY=rhel ;;
      esac
      ;;
  esac
  if [ "$supported" = 0 ]; then
    [ "${IMPERIUM_SKIP_OS_CHECK:-}" = 1 ] || die "$OS_NAME is not supported. The installer supports Ubuntu 22.04, 24.04 and 26.04, Debian 12 and 13, Rocky Linux and AlmaLinux 9 and 10, and Fedora 42 or newer. Set IMPERIUM_SKIP_OS_CHECK=1 to try anyway."
    warn "$OS_NAME is not supported; going on because IMPERIUM_SKIP_OS_CHECK=1"
  fi
  case $(uname -m) in
    x86_64|amd64) ARCH=amd64 ;;
    aarch64|arm64) ARCH=arm64 ;;
    *) die "$(uname -m) is not supported. Imperium runs on 64-bit x86 (amd64) and ARM (arm64)." ;;
  esac
  [ -d /run/systemd/system ] || die "systemd is not running here. Imperium needs systemd to keep its services running."
}

keep_parts() {
  if [ "$WANT_PANEL$WANT_API" = 00 ]; then
    case ,$old_components, in *,api,*) COMPONENTS=api,$COMPONENTS ;; esac
    case ,$old_components, in *,panel,*) COMPONENTS=panel,$COMPONENTS ;; esac
  elif [ "$WANT_DAEMON" = 0 ]; then
    case ,$old_components, in *,daemon,*) COMPONENTS=$COMPONENTS,daemon ;; esac
  fi
}

save_state() {
  mkdir -p "$ETC"
  chmod 700 "$ETC"
  umask 077
  {
    printf '# Answers from the Imperium installer, used again on re-runs. No secrets here.\n'
    for v in COMPONENTS ADDRESS ADDRESS_KIND TLS LE_EMAIL PANEL_URL API_URL NODE_ADDRESS VERSION ADMIN_DONE; do
      x=
      eval "x=\${$v}"
      printf '%s=%s\n' "$v" "$(quote "$x")"
    done
  } >"$STATE.tmp"
  mv "$STATE.tmp" "$STATE"
  umask 022
}

load_state() {
  [ -r "$STATE" ] || return 0
  UPGRADE=1
  old_components=$(sed -n "s/^COMPONENTS='\(.*\)'$/\1/p" "$STATE")
  for part in api panel; do
    grep -q "^    container_name: imperium-$part$" "$DIR/compose.yml" 2>/dev/null || continue
    case ,$old_components, in *,$part,*) ;; *) old_components=$part${old_components:+,$old_components} ;; esac
  done
  [ "$(sed -n "s/^ADMIN_DONE='\(.*\)'$/\1/p" "$STATE")" = 1 ] && ADMIN_DONE=1
  [ -n "$TLS" ] || [ -z "$CERT$KEY" ] || TLS=custom
  new_le_email=$LE_EMAIL
  asked_tls=$TLS
  for v in ADDRESS ADDRESS_KIND TLS LE_EMAIL PANEL_URL API_URL NODE_ADDRESS; do
    eval "cur=\${$v}"
    [ -n "$cur" ] && continue
    val=$(sed -n "s/^$v='\(.*\)'$/\1/p" "$STATE" | sed "s/'\\\\''/'/g")
    eval "$v=\$val"
  done
  if [ -z "$asked_tls" ] && [ -n "$new_le_email" ] && [ "$ADDRESS_KIND" = domain ]; then TLS=letsencrypt; fi
  [ -n "$COMPONENTS" ] || COMPONENTS=$old_components
}

set_components() {
  WANT_PANEL=0; WANT_API=0; WANT_DAEMON=0
  list=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr ',+ ' '   ')
  for c in $list; do
    case $c in
      all) WANT_PANEL=1; WANT_API=1; WANT_DAEMON=1 ;;
      panel) WANT_PANEL=1 ;;
      api) WANT_API=1 ;;
      daemon|node) WANT_DAEMON=1 ;;
      *) die "unknown component $c. Use panel, api, daemon or all." ;;
    esac
  done
  [ $((WANT_PANEL + WANT_API + WANT_DAEMON)) -gt 0 ] || die "pick at least one component: panel, api or daemon."
  COMPONENTS=
  [ "$WANT_PANEL" = 1 ] && COMPONENTS=panel
  [ "$WANT_API" = 1 ] && COMPONENTS=${COMPONENTS:+$COMPONENTS,}api
  [ "$WANT_DAEMON" = 1 ] && COMPONENTS=${COMPONENTS:+$COMPONENTS,}daemon
  return 0
}

public_ip() {
  [ "${IMPERIUM_NO_IP_LOOKUP:-}" = 1 ] && return 0
  for u in https://api.ipify.org https://ipv4.icanhazip.com; do
    t=$(mktemp)
    if fetch "$u" "$t" 2>/dev/null; then
      ip=$(tr -d ' \r\n' <"$t")
      rm -f "$t"
      is_ipv4 "$ip" && { printf '%s' "$ip"; return 0; }
    fi
    rm -f "$t"
  done
  return 0
}

route_ip() {
  target=${1:-1.1.1.1}
  has ip || return 0
  ip -4 route get "$target" 2>/dev/null | awk '{for(i=1;i<NF;i++) if($i=="src"){print $(i+1); exit}}'
}

resolve_host() {
  h=$1
  is_ipv4 "$h" && { printf '%s' "$h"; return 0; }
  has getent && getent ahostsv4 "$h" 2>/dev/null | awk 'NR==1{print $1}'
  return 0
}

url_host() { printf '%s' "$1" | sed -e 's#^[a-zA-Z]*://##' -e 's#/.*##' -e 's#:[0-9]*$##'; }

detect_machine_ip() {
  local_ip=$(route_ip)
  if [ -n "$local_ip" ] && ! private_ip "$local_ip"; then printf '%s' "$local_ip"; return 0; fi
  pub=$(public_ip)
  if [ -n "$pub" ]; then printf '%s' "$pub"; return 0; fi
  printf '%s' "$local_ip"
}

detect_node_address() {
  [ -n "$NODE_ADDRESS" ] && return 0
  if [ -n "$PANEL_URL" ] && [ "$WANT_API" = 0 ]; then
    panel_ip=$(resolve_host "$(url_host "$PANEL_URL")")
    if [ -n "$panel_ip" ]; then
      via=$(route_ip "$panel_ip")
      if [ -n "$via" ] && { ! private_ip "$via" || private_ip "$panel_ip"; }; then
        NODE_ADDRESS=$via
        return 0
      fi
    fi
  fi
  if [ "$WANT_API" = 1 ] && [ "$ADDRESS_KIND" = ip ]; then
    NODE_ADDRESS=$ADDRESS
    return 0
  fi
  NODE_ADDRESS=$(detect_machine_ip)
}

ask_components() {
  printf '\n  What should this machine run?\n\n'
  printf '    1) Panel, API and daemon, everything on this machine\n'
  printf '    2) Panel and API\n'
  printf '    3) Daemon only, to add this machine as a node\n'
  printf '    4) Pick each part\n\n'
  ask "Choose" 1
  case $answer in
    1) set_components all ;;
    2) set_components panel,api ;;
    3) set_components daemon ;;
    4)
      list=
      ask_yes "Panel (the web interface)?" && list=panel
      ask_yes "API (accounts, servers, the database)?" && list=$list,api
      ask_yes "Daemon (runs game servers on this machine)?" && list=$list,daemon
      set_components "${list#,}"
      ;;
    *) die "pick 1, 2, 3 or 4." ;;
  esac
}

ask_address() {
  default=$ADDRESS
  [ -n "$default" ] || default=$(detect_machine_ip)
  printf '\n'
  ask "Domain name or IP address for the panel" "$default"
  ADDRESS=$answer
  if is_ip "$ADDRESS"; then ADDRESS_KIND=ip; else ADDRESS_KIND=domain; fi
}

ask_tls() {
  printf '\n  HTTPS:\n\n'
  if [ "$ADDRESS_KIND" = domain ]; then
    printf "    1) Let's Encrypt, free and automatic\n"
    printf '    2) Use my own certificate\n'
    printf '    3) None, plain HTTP\n\n'
    ask "Choose" 1
    case $answer in 1) TLS=letsencrypt ;; 2) TLS=custom ;; 3) TLS=none ;; *) die "pick 1, 2 or 3." ;; esac
  else
    printf "    1) None, plain HTTP (Let's Encrypt needs a domain name)\n"
    printf '    2) Use my own certificate\n\n'
    ask "Choose" 1
    case $answer in 1) TLS=none ;; 2) TLS=custom ;; *) die "pick 1 or 2." ;; esac
  fi
  if [ "$TLS" = letsencrypt ]; then
    while :; do
      ask "Email for Let's Encrypt notices" "$LE_EMAIL"
      valid_email "$answer" && { LE_EMAIL=$answer; break; }
      say "That does not look like an email address."
    done
  fi
  if [ "$TLS" = custom ]; then
    ask "Certificate file (PEM, full chain)" "$CERT"
    CERT=$answer
    ask "Private key file (PEM)" "$KEY"
    KEY=$answer
  fi
}

ask_admin() {
  printf '\n  The first admin account:\n\n'
  while :; do
    ask "Email" "$ADMIN_EMAIL"
    valid_email "$answer" && { ADMIN_EMAIL=$answer; break; }
    say "That does not look like an email address."
  done
  while :; do
    ask "Username" "${ADMIN_USERNAME:-admin}"
    valid_username "$answer" && { ADMIN_USERNAME=$answer; break; }
    say "Use 2 to 32 letters, numbers, dots, dashes or underscores."
  done
  [ -n "$ADMIN_PASSWORD" ] && return 0
  while :; do
    ask_secret "Password (leave empty to generate one)"
    first=$answer
    if [ -z "$first" ]; then GENERATED_PASSWORD=1; break; fi
    if [ "${#first}" -lt 8 ]; then say "Use at least 8 characters."; continue; fi
    ask_secret "Password again"
    if [ "$answer" = "$first" ]; then ADMIN_PASSWORD=$first; break; fi
    say "The two passwords did not match. Try again."
  done
}

ask_daemon_pairing() {
  printf '\n  Pair this node with your panel. Leave both empty to pair later.\n\n'
  ask "Panel URL, like https://panel.example.com" "$PANEL_URL"
  PANEL_URL=$answer
  [ -n "$PANEL_URL" ] || return 0
  ask "Node token from Admin, Nodes, Add node" "$TOKEN"
  TOKEN=$answer
}

questions() {
  if [ "$UPGRADE" = 1 ] && [ -n "$COMPONENTS" ] && [ "$INTERACTIVE" = 1 ]; then
    printf '\n  Imperium is already installed here (%s).\n' "$COMPONENTS"
    if ask_yes "Upgrade or repair it with the same settings?"; then
      set_components "$COMPONENTS"
      INTERACTIVE=0
      return 0
    fi
    COMPONENTS=
  fi
  if [ -z "$COMPONENTS" ]; then
    if [ "$INTERACTIVE" = 1 ]; then ask_components; else set_components all; fi
  else
    set_components "$COMPONENTS"
  fi
  [ "$INTERACTIVE" = 1 ] || return 0
  if [ "$WANT_PANEL" = 1 ] || [ "$WANT_API" = 1 ]; then
    ask_address
    ask_tls
  fi
  if [ "$WANT_PANEL" = 1 ] && [ "$WANT_API" = 0 ]; then
    printf '\n'
    ask "URL of your Imperium API, like https://api.example.com" "$API_URL"
    API_URL=$answer
  fi
  if [ "$WANT_API" = 1 ] && [ "$WANT_PANEL" = 0 ]; then
    printf '\n'
    ask "URL of your Imperium panel, like https://panel.example.com" "$PANEL_URL"
    PANEL_URL=$answer
  fi
  if [ "$WANT_API" = 1 ] && [ "$ADMIN_DONE" != 1 ]; then ask_admin; fi
  if [ "$WANT_DAEMON" = 1 ] && [ "$WANT_API" = 0 ] && [ -z "$TOKEN" ]; then ask_daemon_pairing; fi
  return 0
}

check_answers() {
  if [ "$WANT_PANEL" = 1 ] || [ "$WANT_API" = 1 ]; then
    if [ -z "$ADDRESS" ]; then
      ADDRESS=$(detect_machine_ip)
      ADDRESS_KIND=ip
      [ -n "$ADDRESS" ] || die "could not find this machine's IP address. Pass --domain or --ip."
    fi
    [ -n "$ADDRESS_KIND" ] || { if is_ip "$ADDRESS"; then ADDRESS_KIND=ip; else ADDRESS_KIND=domain; fi; }
    if [ "$ADDRESS_KIND" = domain ]; then valid_domain "$ADDRESS" || die "$ADDRESS is not a domain name. Use --ip for an IP address."; fi
    if [ "$ADDRESS_KIND" = ip ]; then is_ip "$ADDRESS" || die "$ADDRESS is not an IP address."; fi
    if [ -z "$TLS" ]; then
      if [ "$ADDRESS_KIND" = domain ] && [ -n "$LE_EMAIL" ]; then TLS=letsencrypt
      elif [ -n "$CERT" ]; then TLS=custom
      elif [ "$ADDRESS_KIND" = domain ]; then die "pick HTTPS for $ADDRESS: --tls letsencrypt --le-email you@example.com, --tls custom --cert FILE --key FILE, or --tls none."
      else TLS=none
      fi
    fi
    case $TLS in
      letsencrypt)
        [ "$ADDRESS_KIND" = domain ] || die "Let's Encrypt needs a domain name, not an IP address. Use --tls none or --tls custom."
        valid_email "$LE_EMAIL" || die "Let's Encrypt needs an email: --le-email you@example.com"
        ;;
      custom)
        if [ -z "$CERT" ] && [ -z "$KEY" ] && [ "$UPGRADE" = 1 ] && [ -s "$DIR/certs/cert.pem" ]; then
          :
        else
          [ -n "$CERT" ] && [ -n "$KEY" ] || die "--tls custom needs --cert FILE and --key FILE."
          [ -r "$CERT" ] || die "cannot read the certificate $CERT."
          [ -r "$KEY" ] || die "cannot read the key $KEY."
          grep -q 'BEGIN CERTIFICATE' "$CERT" || die "$CERT is not a PEM certificate."
          grep -q 'PRIVATE KEY' "$KEY" || die "$KEY is not a PEM private key."
          if has openssl; then
            a=$(openssl x509 -noout -pubkey -in "$CERT" 2>/dev/null | openssl sha256 2>/dev/null)
            b=$(openssl pkey -pubout -in "$KEY" 2>/dev/null | openssl sha256 2>/dev/null)
            [ -n "$a" ] && [ "$a" = "$b" ] || die "the certificate and the key do not belong together."
          else
            warn "openssl is not installed, so the certificate and key were not checked against each other"
          fi
        fi
        ;;
      none) ;;
      *) die "--tls takes letsencrypt, custom or none." ;;
    esac
  fi
  if [ "$WANT_PANEL" = 1 ] && [ "$WANT_API" = 0 ]; then
    [ -n "$API_URL" ] || die "a panel without the API needs to know where the API is: --api-url https://api.example.com"
    API_URL=${API_URL%/}
    valid_url "$API_URL" || die "--api-url must be a plain address like https://api.example.com, with no path."
  fi
  if [ "$WANT_API" = 1 ] && [ "$WANT_PANEL" = 0 ]; then
    [ -n "$PANEL_URL" ] || die "an API without the panel needs to know where the panel is: --panel-url https://panel.example.com"
  fi
  if [ -n "$PANEL_URL" ]; then
    PANEL_URL=${PANEL_URL%/}
    valid_url "$PANEL_URL" || die "the panel URL must look like https://panel.example.com (got $PANEL_URL)."
  fi
  if [ "$WANT_API" = 1 ] && [ "$ADMIN_DONE" != 1 ]; then
    [ -n "$ADMIN_EMAIL" ] || die "the API needs a first admin: --admin-email you@example.com"
    valid_email "$ADMIN_EMAIL" || die "$ADMIN_EMAIL does not look like an email address."
    [ -n "$ADMIN_USERNAME" ] || ADMIN_USERNAME="admin"
    valid_username "$ADMIN_USERNAME" || die "the admin username can use 2 to 32 letters, numbers, dots, dashes or underscores."
    if [ -z "$ADMIN_PASSWORD" ]; then GENERATED_PASSWORD=1
    elif [ "${#ADMIN_PASSWORD}" -lt 8 ]; then die "the admin password needs at least 8 characters."
    fi
  fi
  if [ "$WANT_DAEMON" = 1 ] && [ -n "$TOKEN" ] && [ "$WANT_API" = 0 ]; then
    [ -n "$PANEL_URL" ] || die "a node token needs the panel address too: --panel=https://panel.example.com"
  fi
  if [ "$WANT_DAEMON" = 1 ] && [ -z "$TOKEN" ] && [ -n "$PANEL_URL" ] && [ "$WANT_API" = 0 ] && [ ! -s "$ETC/node.conf" ]; then
    warn "no node token given, so this node will not be paired yet"
  fi
  [ -n "$VERSION" ] && VERSION_GIVEN=1
  if [ -z "$VERSION" ]; then
    case ${CHANNEL:-beta} in
      beta) VERSION=$BETA_VERSION ;;
      stable) [ -n "$STABLE_VERSION" ] || die "there is no stable release yet. Use --channel beta."; VERSION=$STABLE_VERSION ;;
      *) die "--channel takes beta or stable." ;;
    esac
  fi
  VERSION=${VERSION#v}
  installed=$(env_get IMPERIUM_VERSION)
  OLD_VERSION=$installed
  OLD_PANEL_URL=$(env_get PANEL_URL)
  if [ "$VERSION_GIVEN" = 0 ] && { [ "$WANT_API" = 1 ] || [ "$WANT_PANEL" = 1 ]; } && newer_version "$installed" "$VERSION"; then
    say "Imperium $installed is installed, which is newer than $VERSION, so it stays on $installed"
    VERSION=$installed
  fi
  if [ "$WANT_DAEMON" = 1 ]; then
    detect_node_address
    [ -n "$NODE_ADDRESS" ] || die "could not find a public IP address for this machine, so the panel would not know how to reach it. Pass --node-address with the IP or domain name the panel should use."
  fi
}

newer_version() {
  [ -n "$1" ] && [ "$1" != "$2" ] || return 1
  top=$(printf '%s\n%s\n' "$1" "$2" | sed 's/-/~/' | sort -V | tail -n 1 | sed 's/~/-/')
  [ "$top" = "$1" ]
}

updater_unfinished() {
  [ -e "$UPDATER_DIR/restore.json" ] || grep -q '^  "state": "running"' "$UPDATER_DIR/status/status.json" 2>/dev/null
}

hold_updater() {
  [ -d "$UPDATER_DIR" ] || return 0
  run systemctl stop imperium-updater.path || true
  UPDATER_HELD=1
  if updater_unfinished; then
    say "an update or restore started earlier is not finished; waiting for it"
    run systemctl start imperium-updater.service || true
  fi
  has flock || { warn "flock is missing, so this can not check that no update is running"; return 0; }
  exec 9>"$UPDATER_DIR/lock"
  if ! flock -n 9; then
    say "an update from the panel is running; waiting for it to finish"
    flock -w "$1" 9 || return 1
  fi
  [ ! -e "$UPDATER_DIR/restore.json" ] || return 1
  if updater_unfinished; then
    warn "an earlier update never finished; this run repairs it"
    rm -f "$UPDATER_DIR/status/status.json"
  fi
  return 0
}

let_updater_go() {
  [ "$UPDATER_HELD" = 1 ] || return 0
  UPDATER_HELD=0
  exec 9>&-
  [ -f "$UPDATER_UNITS/imperium-updater.path" ] || return 0
  run systemctl start imperium-updater.path || true
}

port_busy() {
  hex=$(printf '%04X' "$1")
  for f in /proc/net/tcp /proc/net/tcp6; do
    [ -r "$f" ] || continue
    awk -v p=":$hex" 'NR>1 && $4=="0A" && substr($2, length($2)-4)==p {found=1} END{exit found?0:1}' "$f" && return 0
  done
  return 1
}

port_owner() {
  has ss || return 0
  ss -ltnp "sport = :$1" 2>/dev/null | awk 'NR==2{print $NF}' | sed -n 's/.*(("\([^"]*\)".*/\1/p'
}

preflight() {
  step "Checking this machine"
  ok "$OS_NAME, $ARCH"
  mem=$(awk '/^MemTotal:/{print int($2/1024)}' /proc/meminfo)
  need=512
  [ "$WANT_API" = 1 ] && need=900
  [ "$mem" -ge "$need" ] || die "this machine has ${mem} MB of memory. Imperium needs at least ${need} MB here."
  if [ "$WANT_API" = 1 ] && [ "$WANT_DAEMON" = 1 ] && [ "$mem" -lt 1800 ]; then
    warn "${mem} MB of memory is tight for the panel and game servers on one machine; 2 GB or more is better"
  else
    ok "${mem} MB of memory"
  fi
  free=$(df -Pk /var/lib 2>/dev/null | awk 'NR==2{print int($4/1024/1024)}')
  [ "${free:-0}" -ge 4 ] || die "only ${free:-0} GB of disk is free under /var/lib. Imperium needs at least 4 GB, and game servers need more."
  ok "${free} GB of disk free"
  if [ -d "$DIR" ] || [ -x "$BIN" ]; then UPGRADE=1; fi
  ports=
  if [ "$WANT_PANEL" = 1 ] || [ "$WANT_API" = 1 ]; then
    ports=80
    [ "$TLS" != none ] && ports="$ports 443"
  fi
  [ "$WANT_DAEMON" = 1 ] && ports="$ports $DAEMON_PORT $SFTP_PORT"
  for p in $ports; do
    if port_busy "$p"; then
      who=$(port_owner "$p")
      case $who in
        docker-proxy|imperiumd|caddy|rootlessport) [ "$UPGRADE" = 1 ] && continue ;;
      esac
      if [ "$UPGRADE" = 1 ] && [ -z "$who" ]; then continue; fi
      die "port $p is already in use${who:+ by $who}. Imperium needs it. Stop that service or use another machine."
    fi
  done
  ports=$(printf '%s' "$ports" | sed 's/^ //')
  case $ports in
    '') ;;
    *' '*) if [ "$UPGRADE" = 1 ]; then ok "ports $ports are free or already Imperium's"; else ok "ports $ports are free"; fi ;;
    *) if [ "$UPGRADE" = 1 ]; then ok "port $ports is free or already Imperium's"; else ok "port $ports is free"; fi ;;
  esac
  if has docker && docker info >/dev/null 2>&1; then
    ok "Docker $(docker version --format '{{.Server.Version}}' 2>/dev/null)"
  else
    NEED_DOCKER=1
  fi
  if [ "$NO_FIREWALL" = 0 ]; then
    if has ufw && ufw status 2>/dev/null | grep -q 'Status: active'; then FIREWALL=ufw
    elif has firewall-cmd && firewall-cmd --state >/dev/null 2>&1; then FIREWALL=firewalld
    fi
  fi
  if has getenforce && [ "$(getenforce 2>/dev/null)" = Enforcing ]; then ok "SELinux is enforcing; files are labelled for it"; fi
}

summary() {
  step "Plan"
  say "Imperium     $VERSION (beta)"
  say "Components   $(printf '%s' "$COMPONENTS" | sed 's/,/, /g')"
  if [ "$WANT_PANEL" = 1 ] || [ "$WANT_API" = 1 ]; then
    say "Address      $(site_url)"
    case $TLS in
      letsencrypt) say "HTTPS        Let's Encrypt ($LE_EMAIL)" ;;
      custom) say "HTTPS        your certificate" ;;
      none) say "HTTPS        none, plain HTTP" ;;
    esac
  fi
  [ "$WANT_PANEL" = 1 ] && [ "$WANT_API" = 0 ] && say "API          $API_URL"
  [ "$WANT_API" = 1 ] && [ "$WANT_PANEL" = 0 ] && say "Panel        $PANEL_URL"
  if [ "$WANT_API" = 1 ] && [ "$ADMIN_DONE" != 1 ]; then
    if [ "$GENERATED_PASSWORD" = 1 ]; then pw="a generated password, shown at the end"; else pw="the password you chose"; fi
    say "Admin        $ADMIN_USERNAME, $ADMIN_EMAIL, $pw"
  fi
  if [ "$WANT_DAEMON" = 1 ]; then
    if [ "$WANT_API" = 1 ]; then say "Node         this machine, paired automatically, reached at $NODE_ADDRESS"
    elif [ -n "$TOKEN" ]; then say "Node         paired with $PANEL_URL, reached at $NODE_ADDRESS"
    elif [ -s "$ETC/node.conf" ]; then say "Node         already paired, kept as it is"
    else say "Node         not paired yet; the end of the install says how"
    fi
  fi
  [ "$NEED_DOCKER" = 1 ] && say "Docker       not found, will be installed from Docker's own packages"
  has_updater && say "Updates      from Admin, Updates in the panel; a small systemd service on this machine installs them"
  if [ -n "$FIREWALL" ]; then say "Firewall     $FIREWALL is on; the ports Imperium needs will be opened"; fi
  [ "$UPGRADE" = 1 ] && say "Existing     found an earlier install; it is upgraded and repaired, data is kept"
  if [ "$WANT_PANEL" = 1 ] || [ "$WANT_API" = 1 ]; then files="$DIR, $ETC"; else files="$ETC, $BIN"; fi
  say "Files        $files, log in $LOG"
}

confirm() {
  [ "$DRY" = 1 ] && return 0
  [ "$INTERACTIVE" = 1 ] || return 0
  printf '\n'
  ask_yes "Install?" || { printf '\n  Nothing was changed.\n\n'; exit 0; }
}

site_url() {
  host=$ADDRESS
  case $host in *:*) host="[$host]" ;; esac
  if [ "$TLS" = none ]; then printf 'http://%s' "$host"; else printf 'https://%s' "$host"; fi
}

pkg_install() {
  case $FAMILY in
    debian) DEBIAN_FRONTEND=noninteractive run apt-get install -y -q "$@" ;;
    rhel|fedora) run dnf install -y -q "$@" ;;
    *) return 1 ;;
  esac
}

install_docker() {
  step "Installing Docker"
  case $FAMILY in
    debian)
      run apt-get update -q || die "apt-get update failed. See $LOG."
      pkg_install ca-certificates || true
      install -m 0755 -d /etc/apt/keyrings
      fetch "https://download.docker.com/linux/$OS_ID/gpg" /etc/apt/keyrings/docker.asc || die "could not download Docker's signing key."
      chmod a+r /etc/apt/keyrings/docker.asc
      codename=$(osr VERSION_CODENAME)
      printf 'deb [arch=%s signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/%s %s stable\n' "$(dpkg --print-architecture)" "$OS_ID" "$codename" >/etc/apt/sources.list.d/docker.list
      run apt-get update -q || die "could not read Docker's package list for $OS_NAME. See $LOG."
      pkg_install docker-ce docker-ce-cli containerd.io docker-compose-plugin docker-buildx-plugin || die "installing Docker failed. See $LOG."
      ;;
    rhel)
      repo=https://download.docker.com/linux/rhel/docker-ce.repo
      add_dnf_repo "$repo"
      pkg_install docker-ce docker-ce-cli containerd.io docker-compose-plugin docker-buildx-plugin || die "installing Docker failed. See $LOG."
      ;;
    fedora)
      add_dnf_repo https://download.docker.com/linux/fedora/docker-ce.repo
      if ! pkg_install docker-ce docker-ce-cli containerd.io docker-compose-plugin docker-buildx-plugin; then
        warn "Docker's own packages are not out for $OS_NAME yet; using Fedora's moby-engine"
        rm -f /etc/yum.repos.d/docker-ce.repo
        pkg_install moby-engine docker-compose || die "installing Docker failed. See $LOG."
      fi
      ;;
    *) die "cannot install Docker on $OS_NAME automatically. Install Docker with the compose plugin, then run this again." ;;
  esac
  run systemctl enable --now docker || die "Docker was installed but did not start. See $LOG."
  ok "Docker $(docker version --format '{{.Server.Version}}' 2>/dev/null)"
}

add_dnf_repo() {
  if dnf config-manager --help 2>/dev/null | grep -q addrepo; then
    run dnf config-manager addrepo --overwrite --from-repofile="$1" || die "could not add Docker's package repository."
  else
    pkg_install dnf-plugins-core || true
    run dnf config-manager --add-repo "$1" || die "could not add Docker's package repository."
  fi
}

ensure_compose() {
  if docker compose version >/dev/null 2>&1; then COMPOSE="docker compose"; return 0; fi
  if has docker-compose && docker-compose version 2>/dev/null | grep -q 'v2\|version 2'; then COMPOSE=docker-compose; return 0; fi
  say "Docker Compose is missing; installing it"
  pkg_install docker-compose-plugin || pkg_install docker-compose-v2 || pkg_install docker-compose || true
  if docker compose version >/dev/null 2>&1; then COMPOSE="docker compose"; return 0; fi
  if has docker-compose && docker-compose version 2>/dev/null | grep -q 'v2\|version 2'; then COMPOSE=docker-compose; return 0; fi
  die "Docker Compose v2 is needed and could not be installed. Install the docker compose plugin, then run this again."
}

ensure_docker() {
  if [ "$NEED_DOCKER" = 1 ]; then
    if has docker; then
      run systemctl enable --now docker || true
      docker info >/dev/null 2>&1 || install_docker
    else
      install_docker
    fi
  else
    run systemctl enable docker || true
  fi
  if [ "$WANT_PANEL" = 1 ] || [ "$WANT_API" = 1 ]; then ensure_compose; fi
}

open_firewall() {
  [ -n "$FIREWALL" ] || return 0
  ports=
  if [ "$WANT_PANEL" = 1 ] || [ "$WANT_API" = 1 ]; then
    ports=80
    [ "$TLS" != none ] && ports="$ports 443"
  fi
  [ "$WANT_DAEMON" = 1 ] && ports="$ports $DAEMON_PORT $SFTP_PORT"
  step "Opening ports in $FIREWALL"
  shut=
  for p in $ports; do
    case $FIREWALL in
      ufw) run ufw allow "$p/tcp" || shut="$shut $p" ;;
      firewalld) run firewall-cmd --permanent --add-port="$p/tcp" || shut="$shut $p" ;;
    esac
  done
  if [ "$FIREWALL" = firewalld ]; then run firewall-cmd --reload || shut=$ports; fi
  if [ -n "$shut" ]; then
    warn "$FIREWALL did not open these ports, so open them yourself: $(printf '%s' "$shut" | sed 's/^ //'). See $LOG."
    return 0
  fi
  ok "opened $(printf '%s' "$ports" | sed -e 's/^ //' -e 's#\([0-9]\)\( \|$\)#\1/tcp\2#g' -e 's/ /, /g')"
}

secret_b64() { head -c 32 /dev/urandom | base64 | tr -d '\n'; }
secret_hex() { od -An -tx1 -N24 /dev/urandom | tr -d ' \n'; }
gen_password() { LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom 2>/dev/null | head -c 20; }

env_get() { [ -r "$DIR/.env" ] && sed -n "s/^$1=//p" "$DIR/.env" | head -n 1; return 0; }

write_env() {
  app_key=$(env_get APP_KEY)
  [ -n "$app_key" ] || app_key=$(secret_b64)
  pg=$(env_get POSTGRES_PASSWORD)
  [ -n "$pg" ] || pg=$(secret_hex)
  site=$(site_url)
  panel=$site
  api=$site
  [ "$WANT_PANEL" = 0 ] && panel=$PANEL_URL
  umask 077
  {
    printf '# Written by the Imperium installer. Keep this file: APP_KEY unlocks every secret in the database.\n'
    printf '# To move to another version, run the installer again: curl -fsSL https://rcon.sh | sudo sh\n'
    printf 'IMPERIUM_VERSION=%s\n' "$VERSION"
    printf 'IMPERIUM_REGISTRY=%s\n' "$REGISTRY"
    printf 'IMPERIUM_COMPONENTS=%s\n' "$COMPONENTS"
    printf 'PANEL_URL=%s\n' "$panel"
    printf 'API_URL=%s\n' "$api"
    printf 'API_LOCAL_PORT=%s\n' "$API_LOCAL_PORT"
    printf 'APP_KEY=%s\n' "$app_key"
    printf 'POSTGRES_PASSWORD=%s\n' "$pg"
  } >"$DIR/.env.tmp"
  mv "$DIR/.env.tmp" "$DIR/.env"
  umask 022
}

write_caddyfile() {
  site=$(site_url)
  {
    printf '# Written by the Imperium installer. Re-running the installer writes it again.\n'
    printf '{\n'
    [ "$TLS" = letsencrypt ] && printf '\temail %s\n' "$LE_EMAIL"
    [ "$TLS" = letsencrypt ] && [ -n "${IMPERIUM_ACME_CA:-}" ] && printf '\tacme_ca %s\n' "$IMPERIUM_ACME_CA"
    [ "$TLS" = none ] && printf '\tauto_https off\n'
    printf '\tadmin off\n'
    printf '}\n\n'
    case $TLS in
      none) printf ':80 {\n' ;;
      *) printf '%s {\n' "$site" ;;
    esac
    [ "$TLS" = custom ] && printf '\ttls /certs/cert.pem /certs/key.pem\n'
    printf '\tencode zstd gzip\n'
    if [ "$WANT_API" = 1 ] && [ "$WANT_PANEL" = 1 ]; then
      printf '\t@api path /api /api/*\n'
      printf '\thandle @api {\n\t\treverse_proxy api:3080\n\t}\n'
      printf '\thandle {\n\t\treverse_proxy panel:8080\n\t}\n'
    elif [ "$WANT_API" = 1 ]; then
      printf '\treverse_proxy api:3080\n'
    else
      printf '\t@api path /api /api/*\n'
      printf '\thandle @api {\n\t\treverse_proxy %s {\n\t\t\theader_up Host {upstream_hostport}\n\t\t}\n\t}\n' "$API_URL"
      printf '\thandle {\n\t\treverse_proxy panel:8080\n\t}\n'
    fi
    printf '}\n'
  } >"$DIR/Caddyfile"
}

has_updater() { [ "$WANT_API" = 1 ] && [ "$VERSION" != 0.5.0-beta.1 ]; }
has_sandbox() { [ "$WANT_API" = 1 ] && [ "$VERSION" != 0.5.0-beta.1 ]; }

write_compose() {
  {
    printf '# Written by the Imperium installer. Settings live in .env next to this file.\n'
    printf '# Re-running the installer writes this file again, so keep your own changes in compose.override.yml.\n'
    printf 'name: imperium\n\nservices:\n'
    if [ "$WANT_API" = 1 ]; then
      cat <<'EOF'
  postgres:
    image: docker.io/library/postgres:17-alpine
    container_name: imperium-postgres
    restart: unless-stopped
    environment:
      POSTGRES_PASSWORD: ${POSTGRES_PASSWORD}
      POSTGRES_DB: imperium
    volumes:
      - postgres:/var/lib/postgresql/data
    networks: [internal]
    healthcheck:
      test: ["CMD", "pg_isready", "-U", "postgres", "-d", "imperium"]
      interval: 5s
      timeout: 5s
      retries: 30

  api:
    image: ${IMPERIUM_REGISTRY}/api:${IMPERIUM_VERSION}
    container_name: imperium-api
    restart: unless-stopped
    depends_on:
      postgres:
        condition: service_healthy
EOF
      if has_sandbox; then
        cat <<'EOF'
      plugins:
        condition: service_started
EOF
      fi
      cat <<'EOF'
    environment:
      DATABASE_URL: postgres://postgres:${POSTGRES_PASSWORD}@postgres:5432/imperium
      APP_KEY: ${APP_KEY}
      PANEL_URL: ${PANEL_URL}
      API_URL: ${API_URL}
      TRUST_PROXY: "1"
EOF
      has_updater && printf '      UPDATER_DIR: /updater\n'
      if has_sandbox; then
        cat <<'EOF'
      PLUGIN_RUNNER_SOCKET: /run/imperium/plugins.sock
    volumes:
      - data:/data
      - plugins:/run/imperium:ro
EOF
      else
        cat <<'EOF'
    volumes:
      - data:/data
EOF
      fi
      if has_updater; then
        printf '      - %s/inbox:/updater/inbox:z\n' "$UPDATER_DIR"
        printf '      - %s/status:/updater/status:ro,z\n' "$UPDATER_DIR"
      fi
      cat <<'EOF'
    ports:
      - "127.0.0.1:${API_LOCAL_PORT}:3080"
    networks: [internal, web]

EOF
    fi
    if has_sandbox; then
      cat <<'EOF'
  # Runs sandboxed plugin code: no network, no secrets, none of the panel's files.
  plugins:
    image: ${IMPERIUM_REGISTRY}/api:${IMPERIUM_VERSION}
    container_name: imperium-plugins
    command: ["tini", "--", "bun", "/runner/runner/main.ts"]
    restart: unless-stopped
    user: "0:10001"
    network_mode: none
    ipc: none
    read_only: true
    cap_drop: [ALL]
    cap_add: [SETUID, SETGID]
    security_opt:
      - no-new-privileges:true
      - label=level:s0
    pids_limit: 512
    mem_limit: 1g
    tmpfs:
      - /tmp:rw,nosuid,nodev,noexec,size=256m,mode=1733
      - /data:ro,size=4k,mode=0700
    volumes:
      - plugins:/run/imperium
    healthcheck:
      test: ["CMD", "test", "-S", "/run/imperium/plugins.sock"]
      interval: 5s
      timeout: 5s
      retries: 6

EOF
    fi
    if [ "$WANT_PANEL" = 1 ]; then
      cat <<'EOF'
  panel:
    image: ${IMPERIUM_REGISTRY}/panel:${IMPERIUM_VERSION}
    container_name: imperium-panel
    restart: unless-stopped
    networks: [web]

EOF
    fi
    cat <<'EOF'
  caddy:
    image: docker.io/library/caddy:2-alpine
    container_name: imperium-caddy
    restart: unless-stopped
    ports:
      - "80:80"
EOF
    if [ "$TLS" != none ]; then
      printf '      - "443:443"\n      - "443:443/udp"\n'
    fi
    printf '    depends_on: [%s]\n' "$(
      d=
      [ "$WANT_API" = 1 ] && d=api
      [ "$WANT_PANEL" = 1 ] && d=${d:+$d, }panel
      printf '%s' "$d"
    )"
    cat <<'EOF'
    volumes:
      - ./Caddyfile:/etc/caddy/Caddyfile:ro,z
      - ./certs:/certs:ro,z
      - caddy-data:/data
      - caddy-config:/config
    networks: [web]

networks:
  web: {}
EOF
    [ "$WANT_API" = 1 ] && printf '  internal: {}\n'
    printf '\nvolumes:\n  caddy-data: {}\n  caddy-config: {}\n'
    [ "$WANT_API" = 1 ] && printf '  postgres: {}\n  data: {}\n'
    has_sandbox && printf '  plugins: {}\n'
    return 0
  } >"$DIR/compose.yml"
}

dc() { (cd "$DIR" && $COMPOSE "$@"); }

wait_healthy() {
  name=$1
  tries=${2:-90}
  i=0
  while [ "$i" -lt "$tries" ]; do
    s=$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$name" 2>/dev/null || true)
    case $s in healthy|running) return 0 ;; esac
    i=$((i + 1))
    sleep 2
  done
  return 1
}

install_stack() {
  step "Installing the panel stack"
  pull_images
  backup_before_upgrade
  mkdir -p "$DIR/certs"
  chmod 755 "$DIR"
  if [ "$TLS" = custom ] && [ -n "$CERT" ]; then
    cp "$CERT" "$DIR/certs/cert.pem.tmp" && mv "$DIR/certs/cert.pem.tmp" "$DIR/certs/cert.pem"
    (umask 077 && cp "$KEY" "$DIR/certs/key.pem.tmp") && mv "$DIR/certs/key.pem.tmp" "$DIR/certs/key.pem"
    chmod 644 "$DIR/certs/cert.pem"
    chmod 600 "$DIR/certs/key.pem"
  fi
  write_env
  write_caddyfile
  if has_updater; then updater_folders; fi
  write_compose
  ok "wrote $DIR/compose.yml, .env and Caddyfile"
  if [ "$WANT_API" = 1 ]; then dc pull -q postgres >>"$LOG" 2>&1 || die "could not download the Postgres image. Check this machine can reach docker.io. See $LOG."; fi
  dc pull -q caddy >>"$LOG" 2>&1 || die "could not download the Caddy image. Check this machine can reach docker.io. See $LOG."
  dc up -d --remove-orphans >>"$LOG" 2>&1 || die "the containers did not start. Run 'cd $DIR && $COMPOSE logs' to see why."
  if [ "$UPGRADE" = 1 ]; then
    dc up -d --no-deps --force-recreate caddy >>"$LOG" 2>&1 || die "the web server could not be started again. Run 'cd $DIR && $COMPOSE logs caddy' to see why."
  fi
  if [ "$WANT_API" = 1 ]; then
    wait_healthy imperium-api 120 || die "the API did not become healthy. Run 'cd $DIR && $COMPOSE logs api' to see why.${BACKUP:+ The database from before this upgrade is in $BACKUP.}"
    ok "API is up and the database is migrated"
    dc exec -T api bun scripts/imperium.ts setup >>"$LOG" 2>&1 || die "setting up the database failed. See $LOG."
    if has_sandbox; then
      if wait_healthy imperium-plugins 30; then ok "plugin sandbox is up"
      else warn "the plugin sandbox did not start, so sandboxed plugins stay off. Run 'cd $DIR && $COMPOSE logs plugins' to see why."
      fi
    fi
    if [ "$ADMIN_DONE" != 1 ]; then make_admin; fi
    if has_updater; then install_updater; else remove_updater; fi
  else
    remove_updater
  fi
  if [ "$WANT_PANEL" = 1 ]; then
    wait_healthy imperium-panel 60 || die "the panel did not start. Run 'cd $DIR && $COMPOSE logs panel' to see why."
    ok "panel is up"
  fi
  wait_healthy imperium-caddy 30 || die "the web server did not start. Run 'cd $DIR && $COMPOSE logs caddy' to see why."
  if [ "$TLS" = none ]; then
    code=$(http_status "http://127.0.0.1/")
    case $code in 2*|3*) ok "answering on $(site_url)" ;; *) warn "the web server answered $code on port 80" ;; esac
  else
    ok "web server is up; HTTPS starts once $ADDRESS points at this machine"
  fi
  if [ "$WANT_PANEL" = 1 ] && [ "$WANT_API" = 0 ]; then
    code=$(http_status "${API_URL%/}/api/health")
    case $code in
      2*) ok "the API at $API_URL answers" ;;
      000) warn "cannot reach the API at $API_URL from here. The panel loads but sign-in fails until it can." ;;
      *) warn "the API at $API_URL answered $code to /api/health. Check the URL." ;;
    esac
  fi
}

make_admin() {
  if dc exec -T api bun scripts/imperium.ts status 2>/dev/null | grep -q 'admin: yes'; then
    ADMIN_DONE=1
    ok "an admin already exists, so none was made"
    return 0
  fi
  [ "$GENERATED_PASSWORD" = 1 ] && ADMIN_PASSWORD=$(gen_password)
  f=$WORK/admin.json
  (umask 077 && printf '{"email":"%s","username":"%s","password":"%s"}' "$(json_str "$ADMIN_EMAIL")" "$(json_str "$ADMIN_USERNAME")" "$(json_str "$ADMIN_PASSWORD")" >"$f")
  out=$(dc exec -T api bun scripts/imperium.ts admin <"$f" 2>&1) || { rm -f "$f"; die "making the admin failed: $out"; }
  rm -f "$f"
  log "$out"
  ADMIN_DONE=1
  ok "made the admin $ADMIN_USERNAME"
}

sha256_of() {
  if has sha256sum; then sha256sum "$1" | awk '{print $1}'
  elif has shasum; then shasum -a 256 "$1" | awk '{print $1}'
  else openssl dgst -sha256 "$1" | awk '{print $NF}'
  fi
}

has_ed25519() { has openssl && openssl pkeyutl -help 2>&1 | grep -q -e -rawin; }

ensure_openssl() {
  has_ed25519 && return 0
  say "installing OpenSSL to check the release's signature"
  [ "$FAMILY" = debian ] && run apt-get update -q
  pkg_install openssl || true
  has_ed25519 || die "OpenSSL 3 or newer is needed to check that the release is genuine, and it could not be installed. Nothing was changed. Install openssl and run this again."
}

signed_by_us() {
  for k in $RELEASE_KEYS; do
    printf -- '-----BEGIN PUBLIC KEY-----\n%s\n-----END PUBLIC KEY-----\n' "$k" >"$WORK/key.pem"
    openssl pkeyutl -verify -pubin -inkey "$WORK/key.pem" -rawin -in "$1" -sigfile "$2" >/dev/null 2>&1 && return 0
  done
  return 1
}

open_list() {
  json_get list "$1" | base64 -d >"$WORK/list" 2>/dev/null || return 1
  json_get list_signature "$1" | base64 -d >"$WORK/list.sig" 2>/dev/null || return 1
  [ -s "$WORK/list" ] && [ -s "$WORK/list.sig" ] || return 1
  { printf 'imperium-install-list-v1\n'; cat "$WORK/list"; } >"$WORK/list.message"
  signed_by_us "$WORK/list.message" "$WORK/list.sig"
}

release_line() { awk -v v="$1" '($1 == "release" || $1 == "withdrawn") && $2 == v {print; exit}'; }
release_field() { printf '%s\n' "$RELEASE_LINE" | tr ' ' '\n' | sed -n "s/^$1=//p" | head -n 1; }

list_missing() {
  case $DL in
    curl) code=$(curl -sIL -o /dev/null -w '%{http_code}' --connect-timeout 10 --max-time 30 "$INDEX_URL" 2>/dev/null) || true ;;
    wget) code=$(wget -S -q --spider --tries=1 --timeout=30 "$INDEX_URL" 2>&1 | awk '/^  HTTP\//{c=$2} END{print c}') ;;
  esac
  [ "${code:-000}" = 404 ]
}

check_release() {
  step "Checking the release"
  pinned=$(printf '%s\n' "$PINNED" | release_line "$VERSION")
  RELEASE_LINE=
  if [ -n "$pinned" ] && list_missing; then
    say "there is no signed list of releases yet"
  else
    ensure_openssl
    fetch "$INDEX_URL" "$WORK/index.json" || die "could not download the signed list of releases from $INDEX_URL. Nothing was changed. Check this machine can reach it."
    open_list "$WORK/index.json" || die "the list of releases is not signed by Imperium, so nothing was installed. If this machine runs in FIPS mode, its OpenSSL can not check Ed25519 signatures."
    seen=$(cat "$UPDATER_DIR/seen.json" "$NODE_STATE/release-index.json" 2>/dev/null | sed 's/}/}\n/g' | sed -n 's/.*"issued_at":[[:space:]]*\([0-9]*\).*/\1/p' | sort -n | tail -n 1)
    issued=$(awk '$1 == "issued" {print $2; exit}' "$WORK/list")
    [ "${issued:-0}" -ge "${seen:-0}" ] || die "the list of releases is older than one this machine has seen before, so nothing was installed. Try again later."
    RELEASE_LINE=$(release_line "$VERSION" <"$WORK/list")
    [ -n "$RELEASE_LINE$pinned" ] || die "$VERSION is not in the signed list of releases, so nothing was installed."
    ok "the release list is signed by Imperium"
  fi
  case $RELEASE_LINE in
    withdrawn*)
      [ "$VERSION" = "$OLD_VERSION" ] || die "$VERSION was withdrawn. Pick another version with --version, or wait for the next one."
      warn "$VERSION was withdrawn. It is repaired because it is installed here; update to a newer one soon."
      ;;
  esac
  if [ -n "$pinned" ]; then
    RELEASE_LINE=$pinned
    say "$VERSION came out before releases were signed, so it is checked against digests written into this installer"
  fi
  needs=$(release_field layout)
  [ "${needs:-1}" -le "$LAYOUT" ] || die "$VERSION needs a newer installer than this one ($INSTALLER_VERSION). Run: curl -fsSL https://rcon.sh | sudo sh"
}

pull_images() {
  say "downloading images, this can take a minute"
  for image in api panel; do
    [ "$image" = api ] && [ "$WANT_API" = 0 ] && continue
    [ "$image" = panel ] && [ "$WANT_PANEL" = 0 ] && continue
    digest=$(release_field "$image")
    [ -n "$digest" ] || die "$VERSION was published without the $image image. Nothing was changed."
    run docker pull -q "$REGISTRY/$image@$digest" || die "could not download the $image image of $VERSION from $REGISTRY. Check this machine can reach it. See $LOG."
    run docker tag "$REGISTRY/$image@$digest" "$REGISTRY/$image:$VERSION" || die "could not name the $image image. See $LOG."
  done
  ok "images for $VERSION are here and are the ones that were released"
}

backup_before_upgrade() {
  [ "$WANT_API" = 1 ] && [ -n "$OLD_VERSION" ] && [ "$OLD_VERSION" != "$VERSION" ] || return 0
  if [ "$(docker inspect -f '{{.State.Running}}' imperium-postgres 2>/dev/null)" != true ]; then
    warn "the database is not running, so there is no backup from before this upgrade"
    return 0
  fi
  install -d -m 0700 "$DIR/backups"
  BACKUP=$DIR/backups/$(date +%Y%m%d%H%M%S)-before-$VERSION.dump
  if ! (umask 077 && docker exec imperium-postgres pg_dump -U postgres -Fc imperium >"$BACKUP.part" 2>>"$LOG") || [ ! -s "$BACKUP.part" ]; then
    rm -f "$BACKUP.part"
    die "the database could not be backed up, so nothing was upgraded. Is the disk full? See $LOG."
  fi
  mv "$BACKUP.part" "$BACKUP"
  find "$DIR/backups" -name '*-before-*.dump' | sort | sed '$d' | sed '$d' | sed '$d' | while IFS= read -r old; do rm -f "$old"; done
  ok "backed up the database to $BACKUP"
}

fetch_imperiumd() {
  tag=$(release_field daemon)
  tag=${tag:-v$VERSION}
  asset=imperiumd-$tag-linux-$ARCH
  [ -s "$WORK/$asset" ] && return 0
  want=$(release_field "linux-$ARCH")
  [ -n "$want" ] || { FETCH_ERROR="$VERSION has no daemon for $ARCH, so it was not installed."; return 1; }
  if [ -x "$BIN" ] && [ "$(sha256_of "$BIN")" = "$want" ]; then
    cp "$BIN" "$WORK/$asset"
    return 0
  fi
  say "downloading $asset"
  fetch "$RELEASE_BASE/$tag/$asset" "$WORK/$asset.part" || { FETCH_ERROR="could not download $RELEASE_BASE/$tag/$asset. Check this machine can reach it."; return 1; }
  got=$(sha256_of "$WORK/$asset.part")
  [ "$want" = "$got" ] || { rm -f "$WORK/$asset.part"; FETCH_ERROR="$asset is not the file that was released. The download is damaged or was changed; nothing was installed."; return 1; }
  mv "$WORK/$asset.part" "$WORK/$asset"
  ok "$asset is the one that was released"
}

place_binary() {
  install -m 0755 "$1" "$2.new"
  mv -f "$2.new" "$2"
  if has restorecon; then restorecon "$2" >/dev/null 2>&1 || true; fi
}

install_daemon_binary() {
  FETCH_ERROR=
  if [ -x "$BIN" ] && [ "$VERSION_GIVEN" = 0 ]; then
    running=$("$BIN" --version 2>/dev/null | awk '{print $2}')
    if newer_version "${running#v}" "$VERSION"; then
      ok "imperiumd $running is newer and stays"
      return 0
    fi
  fi
  fetch_imperiumd || die "$FETCH_ERROR"
  if [ -x "$BIN" ] && [ "$(sha256_of "$BIN")" = "$(sha256_of "$WORK/$asset")" ]; then
    ok "imperiumd $tag is already installed"
    return 0
  fi
  place_binary "$WORK/$asset" "$BIN"
  ok "installed $("$BIN" --version 2>/dev/null || printf 'imperiumd') at $BIN"
}

updater_folders() {
  install -d -m 0700 "$UPDATER_DIR" "$UPDATER_DIR/backups" "$UPDATER_DIR/taken"
  install -d -m 0700 -o 10001 -g 10001 "$UPDATER_DIR/inbox"
  install -d -m 0755 "$UPDATER_DIR/status"
}

write_updater_units() {
  cat >"$UPDATER_UNITS/imperium-updater.path" <<EOF
[Unit]
Description=Watch for Imperium update requests
Documentation=https://github.com/imperiumhq/daemon/blob/main/docs/updates.md

[Path]
PathExists=$UPDATER_DIR/inbox/request.json
Unit=imperium-updater.service

[Install]
WantedBy=multi-user.target
EOF
  cat >"$UPDATER_UNITS/imperium-updater.service" <<EOF
[Unit]
Description=Imperium updater
Documentation=https://github.com/imperiumhq/daemon/blob/main/docs/updates.md
After=docker.service network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=$UPDATER serve
TimeoutStartSec=infinity
Restart=on-failure
RestartSec=60
UMask=0077
ProtectSystem=strict
ReadWritePaths=$DIR $UPDATER_DIR $(dirname "$UPDATER")
ProtectHome=read-only
PrivateTmp=yes
ProtectKernelTunables=yes
ProtectKernelModules=yes
ProtectControlGroups=yes
RestrictAddressFamilies=AF_UNIX AF_INET AF_INET6 AF_NETLINK
RestrictSUIDSGID=yes
LockPersonality=yes

[Install]
WantedBy=multi-user.target
EOF
  if has restorecon; then restorecon "$UPDATER_UNITS/imperium-updater.path" "$UPDATER_UNITS/imperium-updater.service" >/dev/null 2>&1 || true; fi
  run systemctl daemon-reload
}

install_updater() {
  FETCH_ERROR=
  if ! fetch_imperiumd; then
    warn "$FETCH_ERROR"
    updater_off
    return 0
  fi
  place_binary "$WORK/$asset" "$UPDATER"
  mkdir -p "$ETC"
  chmod 700 "$ETC"
  {
    printf '# Written by the Imperium installer. Says where the updater finds the panel.\n'
    printf 'dir = "%s"\n' "$DIR"
    printf 'layout = %s\n' "$LAYOUT"
  } >"$UPDATER_CONF.tmp"
  mv "$UPDATER_CONF.tmp" "$UPDATER_CONF"
  chmod 600 "$UPDATER_CONF"
  write_updater_units
  if run "$UPDATER" setup && run systemctl enable imperium-updater.service && run systemctl enable --now imperium-updater.path; then
    ok "updates can be installed from Admin, Updates"
  else
    updater_off
  fi
}

updater_off() {
  rm -f "$UPDATER_DIR/status/helper.json"
  warn "the updater could not be set up, so Admin, Updates shows the steps to do by hand. Everything else works. See $LOG."
}

remove_updater() {
  [ -f "$UPDATER_UNITS/imperium-updater.path" ] || [ -e "$UPDATER" ] || return 0
  run systemctl disable --now imperium-updater.path || true
  run systemctl disable imperium-updater.service || true
  rm -f "$UPDATER_UNITS/imperium-updater.path" "$UPDATER_UNITS/imperium-updater.service" "$UPDATER" "$UPDATER.previous" "$UPDATER.new" "$UPDATER_CONF"
  rm -rf "$UPDATER_DIR/inbox" "$UPDATER_DIR/status"
  run systemctl daemon-reload || true
}

write_unit() {
  cat >"$UNIT.tmp" <<EOF
[Unit]
Description=Imperium daemon
Documentation=https://imperiumpanel.com/docs/install
After=network-online.target docker.service
Wants=network-online.target docker.service

[Service]
Type=simple
ExecStart=$BIN games serve
Restart=always
RestartSec=5
TimeoutStopSec=90
KillMode=mixed
LimitNOFILE=65536
Environment=IMPERIUM_LOG=info

[Install]
WantedBy=multi-user.target
EOF
  mv "$UNIT.tmp" "$UNIT"
  if has restorecon; then restorecon "$UNIT" >/dev/null 2>&1 || true; fi
  run systemctl daemon-reload
}

can_pair_itself() {
  case $1 in imp2_*) "$BIN" games pair --help >/dev/null 2>&1 ;; *) return 1 ;; esac
}

pair_itself() {
  set -- games pair --panel "$1" --address "$NODE_ADDRESS" --name "$(hostname)" --memory-mib "${mem:-0}" --disk-mib "${disk:-0}"
  [ -n "$shown" ] && set -- "$@" --shown-panel "$shown"
  if ! IMPERIUM_NODE_TOKEN=$token "$BIN" "$@" >"$WORK/pair.out" 2>&1; then
    msg=$(sed -e 's/^imperiumd: //' "$WORK/pair.out" | tail -n 1)
    die "${msg:-this node could not be paired with $panel.}"
  fi
  rm -f "$WORK/pair.out"
}

on_this_machine() {
  case $1 in http://127.*|http://localhost|http://localhost:*|http://\[::1\]*) return 0 ;; *) return 1 ;; esac
}

enrol() {
  panel=$1
  token=$2
  shown=${3:-}
  code=$(http_status "$panel/api/health")
  case $code in
    200) ;;
    000) die "cannot reach the panel at $panel. Check the address, and that this machine can reach it over the network." ;;
    *) die "$panel does not look like an Imperium panel (it answered $code on /api/health)." ;;
  esac
  mem=$(awk '/^MemTotal:/{print int($2/1024)}' /proc/meminfo)
  disk=$(df -Pk /var/lib 2>/dev/null | awk 'NR==2{print int($4/1024)}')
  cpus=$(grep -c '^processor' /proc/cpuinfo 2>/dev/null || printf 1)
  if can_pair_itself "$token"; then
    pair_itself "$panel"
    ok "paired with ${shown:-$panel}, and encrypted"
    return 0
  fi
  case $token:$panel in
    imp2_*:http://*) on_this_machine "$panel" || die "this version of the daemon can only pair by sending its key readable, and $panel uses http. Nothing was sent. Install the current version, or give the panel https." ;;
  esac
  host=$NODE_ADDRESS
  case $host in *:*) host="[$host]" ;; esac
  req=$WORK/enrol.json
  res=$WORK/enrol.out
  (umask 077 && printf '{"token":"%s","apiUrl":"http://%s:%s","name":"%s","version":"v%s","memoryMiB":%s,"diskMiB":%s,"cpuThreads":%s}' \
    "$(json_str "$token")" "$host" "$DAEMON_PORT" "$(json_str "$(hostname)")" "$VERSION" "${mem:-0}" "${disk:-0}" "${cpus:-1}" >"$req")
  code=$(post_json "$panel/api/daemon/enrol" "$req" "$res")
  rm -f "$req"
  case $code in
    201|200) ;;
    401|404|409|410) rm -f "$res"; die "the panel refused the node token: it is wrong, already used or expired. Tokens last one hour. Make a new one in Admin, Nodes, Add node, and run the new command." ;;
    000) rm -f "$res"; die "cannot reach $panel to pair this node." ;;
    *) msg=$(json_get message "$res"); rm -f "$res"; die "the panel answered $code when pairing${msg:+: $msg}" ;;
  esac
  secret=$(json_get token "$res")
  uuid=$(json_get nodeUuid "$res")
  rm -f "$res"
  [ -n "$secret" ] || die "the panel did not send a node key back. Is it an Imperium panel?"
  (umask 077 && printf '%s' "$secret" >"$ETC/games.token.tmp") && mv "$ETC/games.token.tmp" "$ETC/games.token"
  {
    printf '# This node is paired with the panel below. The node key is in games.token.\n'
    printf 'PANEL_URL=%s\n' "${shown:-$panel}"
    printf 'NODE_UUID=%s\n' "$uuid"
    printf 'NODE_ADDRESS=%s\n' "$NODE_ADDRESS"
  } >"$ETC/node.conf"
  chmod 600 "$ETC/node.conf"
  [ -n "$shown" ] && call_locally "$panel"
  ok "paired with ${shown:-$panel}"
  case $panel in
    http://*) on_this_machine "$panel" || warn "the panel or this daemon is an older version without encryption, and the panel uses http, so the node key went over the network readable. Update both, and they encrypt the connection and change the key on their own." ;;
  esac
}

call_locally() {
  { grep -v '^PANEL_LOCAL_URL=' "$ETC/node.conf"; printf 'PANEL_LOCAL_URL=%s\n' "$1"; } >"$ETC/node.conf.tmp"
  chmod 600 "$ETC/node.conf.tmp"
  mv "$ETC/node.conf.tmp" "$ETC/node.conf"
}

move_pairing() {
  now=$(site_url)
  [ -n "$OLD_PANEL_URL" ] && [ "$OLD_PANEL_URL" != "$now" ] || return 0
  grep -qxF "PANEL_URL=$OLD_PANEL_URL" "$ETC/node.conf" || return 0
  { printf 'PANEL_URL=%s\n' "$now"; grep -v '^PANEL_URL=' "$ETC/node.conf"; } >"$ETC/node.conf.tmp"
  chmod 600 "$ETC/node.conf.tmp"
  mv "$ETC/node.conf.tmp" "$ETC/node.conf"
}

install_daemon() {
  step "Installing the daemon"
  install_daemon_binary
  mkdir -p "$ETC" /var/lib/imperium/games
  chmod 700 "$ETC"
  if [ ! -f "$ETC/games.toml" ]; then
    "$BIN" games init --listen "0.0.0.0:$DAEMON_PORT" --sftp-listen "0.0.0.0:$SFTP_PORT" --force >/dev/null 2>&1 || die "imperiumd could not write its settings to $ETC."
  fi
  if [ "$WANT_API" = 1 ]; then
    if [ ! -s "$ETC/node.conf" ]; then
      t=$(dc exec -T api bun scripts/imperium.ts enrol-token "$(hostname)" 2>>"$LOG" | tail -n 1)
      [ -n "$t" ] || die "could not make a node token on the local API. See $LOG."
      enrol "http://127.0.0.1:$API_LOCAL_PORT" "$t" "$(site_url)"
    else
      move_pairing
      grep -qxF "PANEL_URL=$(site_url)" "$ETC/node.conf" && call_locally "http://127.0.0.1:$API_LOCAL_PORT"
      ok "this node is already paired with the local panel"
    fi
  elif [ -n "$TOKEN" ]; then
    enrol "$PANEL_URL" "$TOKEN"
  elif [ -s "$ETC/node.conf" ]; then
    ok "this node is already paired; kept as it is"
  fi
  write_unit
  run systemctl enable imperiumd || warn "imperiumd will not start by itself after a reboot. See $LOG."
  run systemctl restart imperiumd || die "imperiumd did not start. Run 'journalctl -u imperiumd' to see why."
  i=0
  while [ "$i" -lt 30 ]; do
    port_busy "$DAEMON_PORT" && break
    i=$((i + 1))
    sleep 1
  done
  if port_busy "$DAEMON_PORT"; then ok "imperiumd is running on port $DAEMON_PORT, SFTP on $SFTP_PORT"
  else die "imperiumd did not start listening on port $DAEMON_PORT. Run 'journalctl -u imperiumd' to see why."
  fi
}

finish() {
  printf '\n%sImperium %s is installed.%s\n\n' "$B" "$VERSION" "$R"
  if [ "$WANT_PANEL" = 1 ]; then
    printf '  Panel      %s%s%s\n' "$A" "$(site_url)" "$R"
  elif [ "$WANT_API" = 1 ]; then
    printf '  API        %s/api\n' "$(site_url)"
  fi
  if [ "$WANT_API" = 1 ] && [ -n "$ADMIN_EMAIL" ]; then
    printf '  Admin      %s (%s)\n' "$ADMIN_USERNAME" "$ADMIN_EMAIL"
    if [ "$GENERATED_PASSWORD" = 1 ] && [ -n "$ADMIN_PASSWORD" ]; then
      printf '  Password   %s%s%s\n' "$B" "$ADMIN_PASSWORD" "$R"
      printf '             %sShown once and not saved anywhere. Change it after you sign in.%s\n' "$D" "$R"
    fi
  fi
  if [ "$WANT_DAEMON" = 1 ]; then
    if [ -s "$ETC/node.conf" ]; then
      scheme=http
      grep -qx 'ENCRYPTED_ONLY=yes' "$ETC/node.conf" && scheme=https
      printf '  Node       %s, reached at %s://%s:%s\n' "$(hostname)" "$scheme" "$NODE_ADDRESS" "$DAEMON_PORT"
      printf '             %sIt shows up under Admin, Nodes within a minute. Add ports for game servers there.%s\n' "$D" "$R"
    else
      printf '  Node       installed, not paired yet. In your panel open Admin, Nodes, Add node,\n'
      printf '             then run the command it shows here.\n'
    fi
  fi
  if [ "$WANT_PANEL" = 1 ] && [ "$TLS" = letsencrypt ]; then
    printf '\n  Point %s at this machine if it does not already; the certificate comes on its own.\n' "$ADDRESS"
  fi
  if [ "$WANT_DAEMON" = 1 ]; then
    printf '\n  Game servers need their own ports open, like 25565 for Minecraft.\n'
  fi
  if [ "$WANT_PANEL" = 1 ] || [ "$WANT_API" = 1 ]; then
    printf '\n  Sign in to finish setting up: mail, backups and everything else live in the panel.\n'
  fi
  if [ "$WANT_PANEL" = 1 ] || [ "$WANT_API" = 1 ]; then files="$DIR, $ETC"; else files=$ETC; fi
  printf '  Files: %s. Log: %s\n\n' "$files" "$LOG"
}

uninstall() {
  pick_downloader
  printf '\n%sUninstalling Imperium%s\n' "$B" "$R"
  if [ "$INTERACTIVE" = 1 ]; then
    if [ "$PURGE" = 1 ]; then
      printf '\n  This removes Imperium and deletes all its data, including the database and every game server file.\n'
      ask "Type delete to go on" ""
      [ "$answer" = delete ] || { printf '\n  Nothing was changed.\n\n'; exit 0; }
    else
      ask_yes "Remove Imperium? The database, game server files and settings are kept." || exit 0
    fi
  fi
  hold_updater 2700 || run systemctl stop imperium-updater.service || true
  if [ -e "$UPDATER" ] || [ -f "$UPDATER_UNITS/imperium-updater.path" ]; then
    remove_updater
    ok "removed the updater"
  fi
  if [ -f "$DIR/compose.yml" ] && has docker; then
    if docker compose version >/dev/null 2>&1; then COMPOSE="docker compose"; elif has docker-compose; then COMPOSE=docker-compose; fi
    if [ -n "$COMPOSE" ]; then
      if [ "$PURGE" = 1 ]; then dc down -v --remove-orphans >>"$LOG" 2>&1 || die "the panel containers and the database volume could not be removed, so $DIR was kept. See $LOG, then run this again."; else dc down --remove-orphans >>"$LOG" 2>&1 || true; fi
      ok "stopped and removed the panel containers"
    fi
  fi
  if [ -f "$UNIT" ] || [ -x "$BIN" ]; then
    run systemctl disable --now imperiumd || true
    rm -f "$UNIT" "$BIN" "$BIN.previous" "$BIN.new" "$BIN.failed"
    run systemctl daemon-reload || true
    ok "removed the daemon"
  fi
  if [ "$PURGE" = 1 ]; then
    if has docker; then
      ids=$(docker ps -aq --filter label=com.imperiumpanel.server 2>/dev/null || true)
      if [ -n "$ids" ]; then
        printf '%s\n' "$ids" | xargs docker rm -f >>"$LOG" 2>&1 || true
        ok "removed the game server containers"
      fi
    fi
    rm -rf "$DIR" "$ETC" /var/lib/imperium "$UPDATER_DIR"
    ok "deleted $DIR, $ETC and /var/lib/imperium"
  else
    [ -d "$DIR" ] && say "kept $DIR (settings and the APP_KEY) and the database volume"
    [ -d /var/lib/imperium ] && say "kept /var/lib/imperium (game server files) and $ETC"
    [ -d "$UPDATER_DIR/backups" ] && say "kept the database backups in $UPDATER_DIR/backups"
    say "game server containers were left as they are"
    say "remove everything with: curl -fsSL https://rcon.sh | sudo sh -s -- --uninstall --purge"
  fi
  printf '\n  Docker and any firewall rules were left in place.\n\n'
}

main() {
  for a in "$@"; do ARGS_FOR_SUDO="$ARGS_FOR_SUDO $(quote "$a")"; done
  parse "$@"
  pick_downloader
  become_root
  if [ "$(id -u)" = 0 ]; then
    mkdir -p "$(dirname "$LOG")"
    touch "$LOG" && chmod 600 "$LOG"
  fi
  log "installer $INSTALLER_VERSION started with components='$COMPONENTS' tls='$TLS' dry=$DRY"
  printf '\n%sImperium%s installer %s %s(beta)%s\n' "$B" "$R" "$INSTALLER_VERSION" "$D" "$R"
  if [ "$UNINSTALL" = 1 ]; then
    open_tty
    uninstall
    exit 0
  fi
  detect_os
  if [ -n "$TOKEN" ] && [ -n "$PANEL_URL" ] && [ -z "$COMPONENTS" ]; then
    COMPONENTS=daemon
    YES=1
  fi
  load_state
  open_tty
  questions
  check_answers
  preflight
  summary
  if [ "$DRY" = 1 ]; then
    printf '\n  Dry run: nothing was changed.\n\n'
    exit 0
  fi
  confirm
  WORK=$(mktemp -d)
  trap 'rm -rf "$WORK"; let_updater_go; if [ "$INTERACTIVE" = 1 ]; then stty echo 2>/dev/null <&3 || true; fi' EXIT
  trap 'exit 130' INT TERM HUP
  hold_updater 2700 || die "an update or a database restore on this machine is not finished. Run: sudo imperium-updater repair"
  check_release
  ensure_docker
  open_firewall
  if [ "$WANT_PANEL" = 1 ] || [ "$WANT_API" = 1 ]; then install_stack; fi
  if [ "$WANT_DAEMON" = 1 ]; then install_daemon; fi
  keep_parts
  save_state
  finish
}

main "$@"
