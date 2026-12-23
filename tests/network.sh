#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir "$work/bin"
export NETWORK_TEST_WORK=$work
export PATH="$work/bin:$PATH"

cat > "$work/bin/ip" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
[[ $* == '-brief -family inet addr' ]] || exit 98
[[ ${NETWORK_TEST_IP_FAIL:-0} == 0 ]] || exit 42
cat "$NETWORK_TEST_WORK/addresses"
STUB

cat > "$work/bin/nmcli" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "$NETWORK_TEST_WORK/queries"
[[ ${NETWORK_TEST_NMCLI_FAIL:-0} == 0 ]] || exit 43
if [[ $* == '-g UUID conn show --active' ]]; then
  cut -d '|' -f 1 "$NETWORK_TEST_WORK/connections"
elif [[ $# == 6 && $1 == -g && $3 == conn && $4 == show && $5 == uuid ]]; then
  while IFS='|' read -r uuid method device dns; do
    [[ $uuid == "$6" ]] || continue
    case $2 in
      ipv4.method) printf '%s\n' "$method" ;;
      GENERAL.DEVICES) printf '%s\n' "$device" ;;
      ipv4.dns) printf '%s\n' "$dns" ;;
      *) exit 98 ;;
    esac
    exit 0
  done < "$NETWORK_TEST_WORK/connections"
  exit 44
elif [[ $# == 6 && $1 == con && $2 == mod && $3 == uuid && $5 == +ipv4.dns ]]; then
  awk -F '|' -v OFS='|' -v uuid="$4" -v dns="$6" '
    $1 == uuid { $4 = ($4 == "" ? dns : $4 "," dns) }
    { print }
  ' "$NETWORK_TEST_WORK/connections" > "$NETWORK_TEST_WORK/connections.next"
  mv "$NETWORK_TEST_WORK/connections.next" "$NETWORK_TEST_WORK/connections"
  printf '%s|%s\n' "$4" "$6" >> "$NETWORK_TEST_WORK/modifications"
else
  exit 98
fi
STUB

cat > "$work/bin/systemctl" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
[[ $* == 'restart NetworkManager' ]] || exit 98
printf '%s\n' "$*" >> "$NETWORK_TEST_WORK/restarts"
STUB
chmod +x "$work/bin/"*

# Only the fixture paths and stub executables are visible to the module.
require() { :; }
log::verbose() { :; }
log::info() { :; }
log::is_verbose() { return 1; }
log::fatal() { printf '%s\n' "$*" >&2; return 1; }
sed -e "s|/etc/resolv.conf|$work/resolv.conf|g" \
    -e "s|/vagrant/lib/components/network/nameserver.conf|$work/nameserver.conf|g" \
    "$root/lib/components/network/init.sh" > "$work/network.sh"
source "$work/network.sh"

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
assert_equal() { [[ $1 == "$2" ]] || fail "$3: expected '$1', got '$2'"; }
assert_no_changes() {
  [[ ! -s $work/modifications && ! -s $work/restarts ]] || fail 'unexpected system change'
}
expect_failure() {
  if "$@" > "$work/error" 2>&1; then
    fail "unexpected success: $*"
  fi
  assert_no_changes
}
reset() {
  unset DEVBOX_IP NETWORK_TEST_IP_FAIL NETWORK_TEST_NMCLI_FAIL
  network_facts=()
  : > "$work/addresses"
  : > "$work/connections"
  : > "$work/modifications"
  : > "$work/restarts"
  : > "$work/queries"
  printf '%s\n' 'nameserver 1.1.1.1' > "$work/resolv.conf"
  printf '%s\n' 114.114.114.114 8.8.8.8 > "$work/nameserver.conf"
}
multiple_addresses() {
  printf '%s\n' \
    'lo UNKNOWN 127.0.0.1/8' \
    'nat UP 10.0.2.15/24' \
    'ens10 UP 10.20.30.40/24 10.20.30.41/24' \
    'ens172 UP 172.20.1.100/24' \
    'ens192 UP 192.168.133.100/24' > "$work/addresses"
}

# Exact addresses, including secondary addresses, win over every other subnet.
reset
multiple_addresses
for pair in '10.20.30.40 ens10' '172.20.1.100 ens172' '192.168.133.100 ens192' '10.20.30.41 ens10'; do
  read -r DEVBOX_IP expected_device <<< "$pair"
  export DEVBOX_IP
  network::gather_facts
  assert_equal "$DEVBOX_IP" "${network_facts[ip]}" 'target IPv4'
  assert_equal "$expected_device" "${network_facts[device]}" 'target device'
  assert_equal '1.1.1.1' "${network_facts[dns]}" 'DNS facts'
done
assert_no_changes
[[ ! -s $work/queries ]] || fail 'legacy facts unexpectedly need nmcli'
unset DEVBOX_IP
network::gather_facts
assert_equal '192.168.133.100' "${network_facts[ip]}" 'default IPv4'
printf '%s\n' 'lo UNKNOWN 127.0.0.1/8' 'legacy UP 172.31.20.5/24' > "$work/addresses"
network::gather_facts
assert_equal '172.31.20.5' "${network_facts[ip]}" 'unambiguous legacy caller'
multiple_addresses
sed -i '/ens192/d' "$work/addresses"
expect_failure network::gather_facts
[[ ! ${network_facts[ip]+x} ]] || fail 'stale IP survived failure'

# No prefix/substring matching, and no explicit missing/empty value fallback.
for target in 10.20.30.4 172.20.1.10 192.168.133.10 ''; do
  reset
  multiple_addresses
  export DEVBOX_IP=$target
  expect_failure network::resolve_dns
  [[ ! -s $work/queries ]] || fail 'invalid target reached nmcli'
done
reset
export DEVBOX_IP=10.20.30.40
printf '%s\n' 'first UP 10.20.30.40/24' 'second UP 10.20.30.40/24' > "$work/addresses"
expect_failure network::gather_facts

# A unique auto connection remains preferred over the target manual connection.
# Keep resolv.conf unchanged so the second call must check persistent DNS values.
reset
multiple_addresses
export DEVBOX_IP=172.20.1.100
printf '%s\n' \
  'manual|manual|ens172|' \
  'unrelated|manual|ens192|' \
  'uplink|auto|nat|8.8.8.8,1.1.1.1' > "$work/connections"
network::resolve_dns
network::resolve_dns
assert_equal 'uplink' "${network_facts[uuid]}" 'preferred auto connection'
assert_equal 'uplink|114.114.114.114' "$(cat "$work/modifications")" 'only missing DNS added'
assert_equal '1' "$(wc -l < "$work/restarts" | tr -d ' ')" 'one restart'
grep -Fxq 'manual|manual|ens172|' "$work/connections" || fail 'manual connection changed'

# Without auto, only the manual connection on the selected device may change.
for pair in '10.20.30.40 ens10' '172.20.1.100 ens172' '192.168.133.100 ens192'; do
  reset
  multiple_addresses
  read -r DEVBOX_IP expected_device <<< "$pair"
  export DEVBOX_IP
  printf '%s\n' 'other|manual|nat|' "target|manual|$expected_device|" > "$work/connections"
  # Duplicate entries in the input list must also be harmless.
  printf '%s\n' 114.114.114.114 >> "$work/nameserver.conf"
  network::resolve_dns
  network::resolve_dns
  assert_equal 'target' "${network_facts[uuid]}" 'matching manual connection'
  assert_equal $'target|114.114.114.114\ntarget|8.8.8.8' "$(cat "$work/modifications")" 'idempotent manual DNS'
  assert_equal '1' "$(wc -l < "$work/restarts" | tr -d ' ')" 'manual restart count'
  grep -Fxq 'other|manual|nat|' "$work/connections" || fail 'unrelated manual connection changed'
done

# Multiple auto connections are safe only when exactly one owns the target.
reset
multiple_addresses
export DEVBOX_IP=10.20.30.40
printf '%s\n' 'other|auto|nat|' 'target|auto|ens10|' > "$work/connections"
network::resolve_dns
assert_equal 'target' "${network_facts[uuid]}" 'target auto among multiple auto'

for connections in \
  $'a|auto|nat|\nb|auto|ens192|\ntarget|manual|ens10|' \
  'unrelated|manual|ens192|' \
  $'a|manual|ens10|\nb|manual|ens10|' \
  $'a|auto|ens10|\nb|auto|ens10|' \
  ''; do
  reset
  multiple_addresses
  export DEVBOX_IP=10.20.30.40
  printf '%s' "$connections" > "$work/connections"
  # Ensure the final connection is processed even by line-based stubs.
  [[ -z $connections ]] || printf '\n' >> "$work/connections"
  expect_failure network::resolve_dns
  [[ ! ${network_facts[uuid]+x} ]] || fail 'ambiguous connection retained a UUID'
done

# Existing DNS keeps the legacy no-op, but cannot hide an explicit bad target.
reset
printf '%s\n' 'nameserver 114.114.114.114' > "$work/resolv.conf"
network::resolve_dns
[[ ! -s $work/queries ]] || fail 'existing DNS unexpectedly queried nmcli'
export DEVBOX_IP=172.20.1.100
expect_failure network::resolve_dns
multiple_addresses
network::resolve_dns
assert_no_changes

# Command failures propagate and never trigger changes or a restart.
reset
multiple_addresses
export DEVBOX_IP=10.20.30.40
export NETWORK_TEST_IP_FAIL=1
expect_failure network::resolve_dns
unset NETWORK_TEST_IP_FAIL
export NETWORK_TEST_NMCLI_FAIL=1
expect_failure network::resolve_dns

echo 'network OK (isolated ip/nmcli/systemctl stubs)'
