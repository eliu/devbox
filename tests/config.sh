#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work_dir=$(mktemp -d)
trap 'rm -rf -- "$work_dir"' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

assert_equal() {
  [[ $1 == "$2" ]] || fail "${3:-values differ}: expected [$1], got [$2]"
}

expect_status() {
  local expected=$1 actual=0
  shift
  "$@" > "$work_dir/stdout" 2> "$work_dir/stderr" || actual=$?
  assert_equal "$expected" "$actual" "status for $*"
}

assert_error() {
  [[ ! -s $work_dir/stdout ]] || fail 'error wrote to stdout'
  [[ -s $work_dir/stderr ]] || fail 'missing error diagnostic'
  [[ $(< "$work_dir/stderr") == *"$1"* ]] || fail "diagnostic omitted $1"
}

assert_cache_unchanged() {
  assert_equal "$cache_snapshot" "$(declare -p config_cache)" 'failed load changed cache'
}

# Sourcing and loading config must work without the module loader or logging.
require() { fail 'config attempted to require a module'; }
log::is_verbose() { fail 'config called logging'; }
log::verbose() { fail 'config called logging'; }
source "$root/lib/config.sh"
expect_status 1 config::get missing
expect_status 22 config::get missing.enabled
assert_error missing

required_switches=(
  setup.host.enabled
  installer.epel.enabled
  installer.git.enabled
  installer.openjdk.enabled
  installer.maven.enabled
  installer.npm.enabled
  installer.container.enabled
)
config_file="$root/config.properties"
config::load_properties
for key in "${required_switches[@]}"; do
  [[ ${config_cache[$key]} == true || ${config_cache[$key]} == false ]] ||
    fail "invalid repository switch: $key"
done
printf 'ok - repository configuration and independent loading\n'

# Include CRLF, indented comments, literal shell text and an unterminated last line.
config_file="$work_dir/properties with spaces"
sed 's/$/\r/' "$root/config.properties" > "$config_file"
printf '%s\r\n' '' '   # indented comment' '# key=value is a comment' \
  'message = alpha  beta = gamma==delta # literal' \
  'literal = -n \path\* [abc] $HOME $(exit 99) `exit 99`' \
  'spaced key = internal  spaces' 'empty = ' \
  'custom.enabled = false' 'installer.git.enabled = true' >> "$config_file"
printf 'tail = final = value' >> "$config_file"
config::load_properties
assert_equal 'alpha  beta = gamma==delta # literal' "$(config::get message)"
assert_equal '-n \path\* [abc] $HOME $(exit 99) `exit 99`' "$(config::get literal)"
assert_equal 'internal  spaces' "$(config::get 'spaced key')"
assert_equal '' "$(config::get empty)"
assert_equal 'final = value' "$(config::get tail)"
assert_equal $'two\t\twords' "$(config::strip $' \ttwo\t\twords\r ')"
expect_status 0 config::get installer.git.enabled
[[ ! -s $work_dir/stdout ]] || fail 'true switch emitted a value'
expect_status 1 config::get custom.enabled
[[ ! -s $work_dir/stdout && ! -s $work_dir/stderr ]] || fail 'false switch emitted output'
expect_status 22 config::parsevalue custom.enabled invalid
[[ ! -s $work_dir/stdout && ! -s $work_dir/stderr ]] || fail 'invalid boolean emitted output'
expect_status 0 config::parsevalue legacyenabled true
expect_status 1 config::parsevalue legacyenabled false
assert_equal '-n  a=b' "$(config::parsevalue ordinary '-n  a=b')"
printf 'ok - parsing, quoting, comments, CRLF and boolean return values\n'

cache_snapshot=$(declare -p config_cache)
for config_file in "$work_dir/missing" "$work_dir" ''; do
  expect_status 1 config::load_properties
  assert_error 'cannot read properties file'
  assert_cache_unchanged
done
unset config_file
expect_status 1 config::load_properties
assert_error 'cannot read properties file'
assert_cache_unchanged

config_file="$work_dir/invalid.properties"
for key in "${required_switches[@]}"; do
  awk -F= -v missing="$key" '
    { key=$1; gsub(/^[[:space:]]+|[[:space:]]+$/, "", key) }
    key != missing { print }
  ' "$root/config.properties" > "$config_file"
  expect_status 1 config::load_properties
  assert_error "$key"
  assert_cache_unchanged
done

for key in "${required_switches[@]}" extra.enabled; do
  for invalid in '' TRUE False yes 0 'true # comment'; do
    cp -- "$root/config.properties" "$config_file"
    printf '%s = %s\n' "$key" "$invalid" >> "$config_file"
    expect_status 1 config::load_properties
    assert_error "$key must be true or false"
    assert_cache_unchanged
  done
done

for malformed in 'not a property' '= empty key'; do
  cp -- "$root/config.properties" "$config_file"
  printf '%s\n' "$malformed" >> "$config_file"
  expect_status 1 config::load_properties
  assert_error "$config_file:"
  assert_cache_unchanged
done

config_file="$root/config.properties"
config::load_properties
expect_status 1 config::get message
assert_error message
printf 'ok - missing files and switches, invalid values, atomic cache and reload\n'

# Exercise the real startup ordering with only isolated module stubs. No install
# or uninstall implementation is loaded; the fake module records the branch.
mkdir -p "$work_dir/startup/lib"
cat > "$work_dir/startup/lib/config.sh" <<'STUB'
source "$TEST_CONFIG_SOURCE"
config_file=$TEST_PROPERTIES
STUB
cat > "$work_dir/startup/lib/logging.sh" <<'STUB'
log::is_verbose() { return 1; }
log::verbose() { :; }
STUB
cat > "$work_dir/startup/lib/installer.sh" <<'STUB'
if config::get installer.git.enabled; then
  printf 'install\n'
else
  printf 'uninstall\n'
fi > "$TEST_INSTALL_MARKER"
STUB
sed "s|/vagrant|$work_dir/startup|g" "$root/include/devbox.env" > "$work_dir/startup/env"

startup() {
  TEST_CONFIG_SOURCE="$root/lib/config.sh" \
    TEST_PROPERTIES="$1" TEST_INSTALL_MARKER="$work_dir/installer-marker" \
    bash -euo pipefail -c 'source "$1"; require installer' _ "$work_dir/startup/env"
}

expect_status 0 startup "$root/config.properties"
assert_equal uninstall "$(< "$work_dir/installer-marker")" 'false branch'
cp -- "$root/config.properties" "$work_dir/startup.properties"
printf 'installer.git.enabled = true\n' >> "$work_dir/startup.properties"
expect_status 0 startup "$work_dir/startup.properties"
assert_equal install "$(< "$work_dir/installer-marker")" 'true branch'
rm -- "$work_dir/installer-marker"

printf 'extra.enabled = invalid\n' >> "$work_dir/startup.properties"
expect_status 1 startup "$work_dir/startup.properties"
assert_error extra.enabled
[[ ! -e $work_dir/installer-marker ]] || fail 'installer loaded after validation failure'
expect_status 1 startup "$work_dir/missing"
assert_error 'cannot read properties file'
[[ ! -e $work_dir/installer-marker ]] || fail 'installer loaded with missing configuration'
sed '/^installer.git.enabled[[:space:]]*=/d' "$root/config.properties" > "$work_dir/startup.properties"
expect_status 1 startup "$work_dir/startup.properties"
assert_error installer.git.enabled
[[ ! -e $work_dir/installer-marker ]] || fail 'installer loaded with missing switch'
printf 'ok - strict-mode startup rejects invalid config before installer stubs\n'
printf 'All config tests passed.\n'
