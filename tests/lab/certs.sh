#!/bin/sh
set -eu
out=${1:?output directory}
name=${2:?domain}
ip=${3:?ip}
mkdir -p "$out"
cd "$out"
[ -f ca.pem ] || openssl req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out ca.pem -days 30 -subj "/CN=Imperium lab CA" 2>/dev/null
openssl req -newkey rsa:2048 -nodes -keyout "$name.key" -out "$name.csr" -subj "/CN=$name" 2>/dev/null
printf 'subjectAltName=DNS:%s,IP:%s\n' "$name" "$ip" >"$name.ext"
openssl x509 -req -in "$name.csr" -CA ca.pem -CAkey ca.key -CAcreateserial -out "$name.crt" -days 30 -extfile "$name.ext" 2>/dev/null
cat "$name.crt" ca.pem >"$name.fullchain.pem"
openssl req -newkey rsa:2048 -nodes -keyout other.key -out other.csr -subj "/CN=other" 2>/dev/null
echo "made $out/$name.fullchain.pem and $name.key, signed by $out/ca.pem"
