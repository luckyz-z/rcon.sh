#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
dest=${LAB:?set LAB to the lab directory}/dl
mkdir -p "$dest"
want=${1:-}
while read -r name arch url sums; do
  [ -n "$want" ] && [ "$want" != "$name" ] && continue
  file=$dest/$name.qcow2
  [ -s "$file" ] && { echo "have $name"; continue; }
  echo "fetching $name ($arch)"
  curl -fL --retry 3 -o "$file.part" "$url"
  curl -fsSL -o "$file.sums" "$sums"
  base=${url##*/}
  sum=$(grep -E "[ (*]$base\)?( |\$)" "$file.sums" | grep -oE '[0-9a-f]{64,128}' | head -n 1 || true)
  if [ -z "$sum" ]; then
    echo "no checksum for $base, refusing $name" >&2
    rm -f "$file.part"
    exit 1
  fi
  case ${#sum} in
    64) got=$(sha256sum "$file.part" | cut -d' ' -f1) ;;
    *) got=$(sha512sum "$file.part" | cut -d' ' -f1) ;;
  esac
  if [ "$got" != "$sum" ]; then
    echo "checksum mismatch for $name" >&2
    rm -f "$file.part"
    exit 1
  fi
  mv "$file.part" "$file"
  echo "verified $name"
done < "$here/images.list"
