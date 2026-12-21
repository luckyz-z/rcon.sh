#!/bin/sh
set -eu

LAB=${LAB:?set LAB to the lab directory}
here=$(cd "$(dirname "$0")" && pwd)
key=$LAB/ssh/id_ed25519
vms=$LAB/vms

usage() {
  cat <<'EOF'
vm.sh up NAME IMAGE INDEX [listen|connect] [LINKPORT] [MEMORY_MB]
vm.sh ssh NAME [USER] -- COMMAND...
vm.sh copy NAME FILE DEST
vm.sh down NAME
vm.sh console NAME
EOF
  exit 2
}

ensure_key() {
  mkdir -p "$LAB/ssh"
  [ -f "$key" ] || ssh-keygen -q -t ed25519 -N '' -f "$key"
}

sshx() { ssh -i "$key" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=5 -o ServerAliveInterval=15 -o BatchMode=yes "$@"; }
scpx() { scp -i "$key" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o BatchMode=yes "$@"; }

port_of() { cat "$vms/$1/ssh.port"; }

seed() {
  name=$1 idx=$2 dir=$3
  pub=$(cat "$key.pub")
  cat >"$dir/user-data" <<EOF
#cloud-config
hostname: $name
disable_root: false
ssh_pwauth: false
ssh_authorized_keys:
  - $pub
users:
  - default
  - name: lab
    sudo: "ALL=(ALL) NOPASSWD:ALL"
    shell: /bin/bash
    ssh_authorized_keys:
      - $pub
write_files:
  - path: /etc/docker/daemon.json
    permissions: "0644"
    content: |
      {"insecure-registries": ["10.0.2.2:5000"]}
runcmd:
  - mkdir -p /root/.ssh
  - cp /home/lab/.ssh/authorized_keys /root/.ssh/authorized_keys
  - chmod 600 /root/.ssh/authorized_keys
  - sed -i 's/^#\?PermitRootLogin.*/PermitRootLogin prohibit-password/' /etc/ssh/sshd_config
  - systemctl restart ssh || systemctl restart sshd || true
EOF
  printf 'instance-id: %s-%s\nlocal-hostname: %s\n' "$name" "$(date +%s)" "$name" >"$dir/meta-data"
  cat >"$dir/network-config" <<EOF
version: 2
ethernets:
  nat0:
    match:
      macaddress: "52:54:00:aa:00:1$idx"
    dhcp4: true
  lab0:
    match:
      macaddress: "52:54:00:aa:01:1$idx"
    dhcp4: false
    addresses:
      - 192.168.77.1$idx/24
EOF
}

up() {
  name=$1 image=$2 idx=$3 link=${4:-listen} linkport=${5:-0} mem=${6:-3072}
  ensure_key
  arch=$(awk -v n="$image" '$1==n{print $2}' "$here/images.list")
  [ -n "$arch" ] || { echo "unknown image $image" >&2; exit 1; }
  [ -f "$LAB/dl/$image.qcow2" ] || { echo "fetch $image first" >&2; exit 1; }
  dir=$vms/$name
  rm -rf "$dir"
  mkdir -p "$dir"
  seed "$name" "$idx" "$dir"
  sshport=$((2220 + idx))
  printf '%s' "$sshport" >"$dir/ssh.port"
  if [ "$linkport" = 0 ]; then linkport=$((24000 + idx)); fi
  netlink="socket,id=n1,$link=127.0.0.1:$linkport"
  nets="-netdev user,id=n0,hostfwd=tcp:127.0.0.1:$sshport-:22 -device virtio-net-pci,netdev=n0,mac=52:54:00:aa:00:1$idx -netdev $netlink -device virtio-net-pci,netdev=n1,mac=52:54:00:aa:01:1$idx"
  if [ "$arch" = arm64 ]; then
    qemu="qemu-system-aarch64 -M virt -cpu max -smp 4 -m $mem -bios /usr/share/edk2/aarch64/QEMU_EFI.fd"
  else
    qemu="qemu-system-x86_64 -enable-kvm -cpu host -smp 2 -m $mem"
  fi
  nice -n 19 podman run -d --rm --name "imp-vm-$name" --network host --device /dev/kvm --security-opt label=disable \
    -v "$vms:/vms" -v "$LAB/dl:/dl:ro" localhost/imperium-qemu-lab sh -c "
      set -e
      qemu-img create -q -f qcow2 -b /dl/$image.qcow2 -F qcow2 /vms/$name/disk.qcow2 20G
      cd /vms/$name && xorriso -as mkisofs -quiet -output seed.iso -volid cidata -joliet -rock user-data meta-data network-config
      exec $qemu -nographic -serial file:/vms/$name/console.log -monitor none \
        -drive file=/vms/$name/disk.qcow2,if=virtio -drive file=/vms/$name/seed.iso,if=virtio,format=raw,readonly=on $nets
    " >/dev/null
  i=0
  limit=120
  [ "$arch" = arm64 ] && limit=900
  while [ "$i" -lt "$limit" ]; do
    if sshx -p "$sshport" root@127.0.0.1 'cloud-init status --wait >/dev/null 2>&1; true' 2>/dev/null; then
      echo "$name is up on ssh port $sshport"
      return 0
    fi
    i=$((i + 5))
    sleep 5
  done
  echo "$name did not come up; see $dir/console.log" >&2
  exit 1
}

run_ssh() {
  name=$1
  shift
  user=root
  if [ "${1:-}" != "--" ]; then user=$1; shift; fi
  [ "${1:-}" = "--" ] && shift
  sshx -p "$(port_of "$name")" "$user@127.0.0.1" "$@"
}

copy() {
  scpx -P "$(port_of "$1")" "$2" "root@127.0.0.1:$3"
}

down() {
  name=$1
  run_ssh "$name" -- 'systemctl poweroff' >/dev/null 2>&1 || true
  i=0
  while [ "$i" -lt 30 ] && podman container exists "imp-vm-$name" 2>/dev/null; do
    i=$((i + 1))
    sleep 1
  done
  podman stop -t 5 "imp-vm-$name" >/dev/null 2>&1 || true
  rm -rf "${vms:?}/$name"
  echo "$name is down"
}

[ $# -ge 2 ] || usage
cmd=$1
shift
case $cmd in
  up) up "$@" ;;
  ssh) run_ssh "$@" ;;
  copy) copy "$@" ;;
  down) down "$@" ;;
  console) tail -n 60 "$vms/$1/console.log" ;;
  *) usage ;;
esac
