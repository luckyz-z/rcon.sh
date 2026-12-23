#!/bin/sh
set -eu

LAB=${LAB:?set LAB to the lab directory}
www=$LAB/www
key=$LAB/release.pem
[ -f "$key" ] || openssl genpkey -algorithm ed25519 -out "$key"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

{
  printf 'issued %s\n' "$(date +%s)"
  for sums in "$www"/daemon/v*/SHA256SUMS; do
    version=$(basename "$(dirname "$sums")")
    version=${version#v}
    line="release $version layout=1"
    for image in api panel; do
      [ -s "$LAB/digests/$image-$version" ] || { echo "no digest for $image $version, run serve.sh for it first" >&2; exit 1; }
      line="$line $image=$(cat "$LAB/digests/$image-$version")"
    done
    for arch in amd64 arm64; do
      sum=$(awk -v f="imperiumd-v$version-linux-$arch" '$2 == f {print $1}' "$sums")
      [ -z "$sum" ] || line="$line linux-$arch=$sum"
    done
    printf '%s\n' "$line"
  done
} >"$work/list"
{ printf 'imperium-install-list-v1\n'; cat "$work/list"; } >"$work/message"
openssl pkeyutl -sign -inkey "$key" -rawin -in "$work/message" -out "$work/sig"
printf '{"list":"%s","list_signature":"%s"}\n' "$(base64 <"$work/list" | tr -d '\n')" "$(base64 <"$work/sig" | tr -d '\n')" >"$www/index.json"

public=$(openssl pkey -in "$key" -pubout | sed '/^-/d' | tr -d '\n')
sed -i \
  -e "s|^RELEASE_KEYS=.*|RELEASE_KEYS=$public|" \
  -e "s|^INDEX_URL=.*|INDEX_URL=http://10.0.2.2:8000/index.json|" \
  -e "/^PINNED='/,/'\$/c\\PINNED=" \
  "$www/install.sh"
cat "$work/list"
