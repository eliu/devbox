#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
require() { :; }
declare -A network_facts=([ip]=10.0.0.8)
network::gather_facts() { return "${network_status:-0}"; }
config::get() {
  if [[ $1 == setup.host.name ]]; then echo example.com; else return "$switch_status"; fi
}
sed "s|/etc/hosts|$work/hosts|g" "$root/lib/setup.sh" > "$work/setup.sh"
source "$work/setup.sh"
printf '%s\n' '10.0.0.5 db.example.com' '10.0.0.2 other.example.com' > "$work/base"
cp "$work/base" "$work/hosts"
switch_status=0
setup::hosts
setup::hosts
[[ $(grep -c '# devbox$' "$work/hosts") == 3 ]]
network_facts[ip]=172.16.1.6
setup::hosts
[[ $(grep -c '^172\.16\.1\.6 ' "$work/hosts") == 3 ]]
cp "$work/hosts" "$work/before"
if network_status=2 setup::hosts; then exit 1; fi
switch_status=22
if setup::hosts; then exit 1; fi
cmp "$work/hosts" "$work/before"
switch_status=1
setup::hosts
cmp "$work/hosts" "$work/base"
echo 'hosts OK'
