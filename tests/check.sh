#!/bin/sh
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
run() { podman run --rm --security-opt label=disable -v "$root:/m:ro" "$@"; }
run docker.io/koalaman/shellcheck:stable -s sh /m/installer/install.sh
echo "shellcheck ok"
run docker.io/library/debian:12 dash -n /m/installer/install.sh
echo "dash syntax ok"
run docker.io/library/busybox sh -n /m/installer/install.sh
echo "busybox sh syntax ok"
run docker.io/library/debian:12 dash /m/installer/install.sh --help >/dev/null
echo "dash runs --help"
run docker.io/library/alpine:3 sh -c 'sh /m/installer/install.sh --dry-run --yes 2>&1 | grep -q "is not supported"'
echo "unsupported system is refused"
grep -n "$(printf '\342\200\224')" "$root/installer/install.sh" && { echo "em dash found"; exit 1; }
echo "no em dashes"
sha256sum "$root/installer/install.sh"
