#!/bin/sh
set -eu

LAB=${LAB:?set LAB to the lab directory}
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
version=${VERSION:-0.5.0-beta.1}
www=$LAB/www

start() {
  mkdir -p "$www/daemon/v$version" "$LAB/digests"
  cp "$repo/installer/install.sh" "$www/install.sh"
  if [ -d "$LAB/release/daemon/v$version" ]; then
    cp "$LAB/release/daemon/v$version/"* "$www/daemon/v$version/"
  fi
  if ! podman container exists imp-lab-registry; then
    nice -n 19 podman run -d --name imp-lab-registry -p 127.0.0.1:5000:5000 docker.io/library/registry:2 >/dev/null
  else
    podman start imp-lab-registry >/dev/null
  fi
  sleep 2
  for img in api panel; do
    if podman image exists "localhost/imperium-$img:$version"; then
      podman push -q --tls-verify=false --digestfile "$LAB/digests/$img-$version" "localhost/imperium-$img:$version" "127.0.0.1:5000/imperiumhq/$img:$version"
      echo "pushed imperiumhq/$img:$version"
    fi
  done
  "$here/sign-list.sh"
  if [ ! -f "$LAB/www.pid" ] || ! kill -0 "$(cat "$LAB/www.pid")" 2>/dev/null; then
    nohup python3 -I -m http.server 8000 --bind 127.0.0.1 --directory "$www" >"$LAB/www.log" 2>&1 &
    echo $! >"$LAB/www.pid"
  fi
  echo "registry on 127.0.0.1:5000, files on 127.0.0.1:8000 (10.0.2.2 from the VMs)"
}

stop() {
  if [ -f "$LAB/www.pid" ]; then
    kill "$(cat "$LAB/www.pid")" 2>/dev/null || true
    rm -f "$LAB/www.pid"
  fi
  podman stop imp-lab-registry >/dev/null 2>&1 || true
  podman rm imp-lab-registry >/dev/null 2>&1 || true
}

case ${1:-start} in
  start) start ;;
  stop) stop ;;
  *) echo "serve.sh start|stop" >&2; exit 2 ;;
esac
