#!/usr/bin/env bash
set -euo pipefail

project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
sandbox=$(mktemp -d)
trap 'command rm -rf -- "$sandbox"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
log::warn() { printf '%s\n' "$*" >> "$MESSAGES"; }
log::info() { :; }
log::verbose() { :; }

# Match the real loader: source inside a function, without loading system modules.
require() {
  local module
  for module in "$@"; do
    case "$module" in
      managed) source "$project/lib/managed.sh" ;;
      components/npm|components/maven) source "$project/lib/$module/init.sh" ;;
    esac
  done
}
require components/npm components/maven
managed::root() { printf '%s\n' "$CASE_ROOT/opt"; }

config::get() {
  case "$1" in
    installer.*.enabled)
      case "$ENABLED" in true) return 0 ;; false) return 1 ;; *) return 22 ;; esac ;;
    installer.*.version) printf '%s\n' "$VERSION" ;;
    *) fail "Unexpected config key: $1" ;;
  esac
}
uname() { [[ $1 == -m ]] || fail 'Unexpected uname arguments'; printf '%s\n' "$ARCH"; }
has_command() {
  case "$1" in npm|mvn) [[ $EXTERNAL == 1 ]] ;; java) [[ $JAVA == 1 ]] ;; *) return 1 ;; esac
}
node() { [[ $1 == --version ]] || fail 'Unexpected node call'; printf 'v%s\n' "$INSTALLED_VERSION"; }
mvn() { [[ $1 == -version ]] || fail 'Unexpected mvn call'; printf 'Apache Maven %s\n' "$INSTALLED_VERSION"; }
npm() { printf 'accelerate\n' >> "$ACTIONS"; [[ $FAILURE != accelerate ]]; }
openjdk::install() { printf 'java\n' >> "$ACTIONS"; [[ $FAILURE != java ]]; }
maven::accelerate() { printf 'accelerate\n' >> "$ACTIONS"; [[ $FAILURE != accelerate ]]; }
setup::add_context() {
  printf 'add\n' >> "$ACTIONS"
  [[ $FAILURE != context ]] || return 1
  printf '%s\n' "$2" >> "$PROFILE"
}
setup::del_context() {
  printf 'delete-context\n' >> "$ACTIONS"
  sed -i -e "/$1/d" "$PROFILE"
}

# All network/archive operations are stubs; filesystem operations stay in sandbox.
curl() {
  [[ $# == 4 && $1 == -fSL && $3 == -o && $4 == "$sandbox/"* ]] || fail 'Unsafe curl arguments'
  printf 'download %s\n' "$2" >> "$ACTIONS"
  [[ $FAILURE != download ]] || return 1
  printf 'stub archive\n' > "$4"
}
tar() {
  if [[ $1 == -tf ]]; then
    printf 'list\n' >> "$ACTIONS"
    [[ $FAILURE != list ]] || return 1
    case "$FAILURE" in
      traversal) printf '%s/../escape\n' "$PAYLOAD" ;;
      absolute) printf '/%s/bin\n' "$PAYLOAD" ;;
      wrong-root) printf 'unexpected/bin\n' ;;
      empty) : ;;
      *) printf '%s/\n%s/bin/%s\n' "$PAYLOAD" "$PAYLOAD" "$BINARY" ;;
    esac
  else
    [[ $# == 6 && $3 == -xf && $5 == -C && $6 == "$sandbox/"* ]] || fail 'Unsafe tar arguments'
    printf 'extract\n' >> "$ACTIONS"
    mkdir -p "$6/$PAYLOAD/bin"
    [[ $FAILURE != extract ]] || return 1
    printf '#!/bin/sh\nexit 0\n' > "$6/$PAYLOAD/bin/$BINARY"
    chmod +x "$6/$PAYLOAD/bin/$BINARY"
    case "$FAILURE" in
      executable-link)
        command rm -- "$6/$PAYLOAD/bin/$BINARY"
        ln -s "$CASE_ROOT/outside/keep" "$6/$PAYLOAD/bin/$BINARY" ;;
      marker-link) ln -s "$CASE_ROOT/outside/keep" "$6/$PAYLOAD/.devbox-managed" ;;
      bin-link)
        command rm -rf -- "$6/$PAYLOAD/bin"
        ln -s "$CASE_ROOT/outside" "$6/$PAYLOAD/bin" ;;
      root-link)
        command rm -rf -- "$6/$PAYLOAD"
        ln -s "$CASE_ROOT/outside" "$6/$PAYLOAD" ;;
    esac
  fi
}
rm() {
  [[ $# == 3 && $1 == -rf && $2 == -- && $3 == "$sandbox/"* && $3 != *'*'* ]] || fail 'Unsafe removal'
  printf 'remove %s\n' "$3" >> "$ACTIONS"
  [[ $FAILURE != remove || $3 != "$DIRECTORY" ]] || return 1
  command rm "$@"
}
mv() {
  [[ $# == 5 && $1 == -T && $2 == -n && $3 == -- && $5 == "$sandbox/"* ]] || fail 'Unsafe move'
  if [[ $FAILURE == race ]]; then
    mkdir "$5"
    printf 'external\n' > "$5/keep"
  fi
  command mv "$@"
}

count=0
run() {
  local name=$1
  shift
  (
    CASE_ROOT="$sandbox/$name"
    mkdir -p "$CASE_ROOT/opt" "$CASE_ROOT/outside"
    ACTIONS="$CASE_ROOT/actions" MESSAGES="$CASE_ROOT/messages" PROFILE="$CASE_ROOT/profile"
    : > "$ACTIONS"; : > "$MESSAGES"; : > "$PROFILE"
    printf 'keep\n' > "$CASE_ROOT/outside/keep"
    ENABLED=true ARCH=x86_64 EXTERNAL=0 JAVA=1 FAILURE=none
    VERSION=20.11.1 INSTALLED_VERSION=20.11.1
    COMPONENT=$1
    if [[ $COMPONENT == maven ]]; then VERSION=3.9.6; INSTALLED_VERSION=3.9.6; fi
    if [[ $COMPONENT == npm ]]; then PAYLOAD="node-v$VERSION-linux-x64"; BINARY=node
    else PAYLOAD="apache-maven-$VERSION"; BINARY=mvn; fi
    DIRECTORY="$CASE_ROOT/opt/$PAYLOAD"
    shift
    "$@"
    [[ -f $CASE_ROOT/outside/keep ]] || fail 'Outside sentinel removed'
    local leftover
    for leftover in "$CASE_ROOT/opt"/.devbox-*; do
      [[ ! -e $leftover ]] || fail "Temporary files leaked: $leftover"
    done
  )
  count=$((count + 1))
  printf 'ok - %s\n' "$name"
}

invalid_flag() {
  ENABLED=$1
  local status=0
  "$COMPONENT::installer" || status=$?
  [[ $status == 22 && ! -s $ACTIONS ]] || fail 'Invalid flag changed installation'
  grep -q 'Invalid installer' "$MESSAGES" || fail 'Invalid flag not reported'
}
legacy() {
  ENABLED=$1
  mkdir "$DIRECTORY"
  printf 'legacy\n' > "$DIRECTORY/keep"
  printf 'external environment\n' > "$PROFILE"
  local status=0
  "$COMPONENT::installer" || status=$?
  if [[ $ENABLED == true ]]; then [[ $status != 0 ]] || fail 'External directory accepted'; fi
  [[ -f $DIRECTORY/keep && ! -s $ACTIONS ]] || fail 'Legacy installation modified'
  grep -q 'external environment' "$PROFILE" || fail 'Legacy environment modified'
  [[ -s $MESSAGES ]] || fail 'Legacy preservation not reported'
}
failure() {
  FAILURE=$1
  if "$COMPONENT::installer"; then fail "Installation unexpectedly succeeded: $FAILURE"; fi
  if grep -q 'delete-context' "$ACTIONS"; then fail 'Installation failure entered uninstall'; fi
  case "$FAILURE" in
    accelerate|context) managed::owned "$COMPONENT" "$DIRECTORY" || fail 'Committed installation lost' ;;
    race) [[ -f $DIRECTORY/keep ]] || fail 'Racing external directory overwritten' ;;
    *) [[ ! -e $DIRECTORY ]] || fail 'Failed installation published' ;;
  esac
  case "$FAILURE" in
    download) if grep -qE 'list|extract|add' "$ACTIONS"; then fail 'Continued after download failure'; fi ;;
    list|traversal|absolute|wrong-root|empty) if grep -qE 'extract|add' "$ACTIONS"; then fail 'Continued after invalid listing'; fi ;;
    extract) if grep -q 'add' "$ACTIONS"; then fail 'Continued after extraction failure'; fi ;;
    java) if grep -q 'download' "$ACTIONS"; then fail 'Continued after Java failure'; fi ;;
  esac
}
success() {
  "$COMPONENT::installer"
  managed::owned "$COMPONENT" "$DIRECTORY" || fail 'Missing ownership marker'
  managed::ready "$COMPONENT" "$DIRECTORY" || fail 'Missing executable'
  [[ $(grep -c '^download ' "$ACTIONS") == 1 ]] || fail 'Unexpected downloads'
  "$COMPONENT::installer"
  [[ $(grep -c '^download ' "$ACTIONS") == 1 ]] || fail 'Repeated download of managed installation'
  mkdir "$DIRECTORY-extra"
  printf 'keep sibling\n' > "$DIRECTORY-extra/keep"
  printf 'export OTHER=%s-extra\n' "$DIRECTORY" >> "$PROFILE"
  ENABLED=false
  "$COMPONENT::installer"
  [[ ! -e $DIRECTORY && -f $DIRECTORY-extra/keep ]] || fail 'Uninstall removed the wrong directory'
  [[ $(cat "$PROFILE") == "export OTHER=$DIRECTORY-extra" ]] || fail 'Uninstall removed unrelated environment or left managed context'
}
symlink_guard() {
  case "$1" in
    target) ln -s "$CASE_ROOT/outside" "$DIRECTORY" ;;
    ancestor) rmdir "$CASE_ROOT/opt"; ln -s "$CASE_ROOT/outside" "$CASE_ROOT/opt" ;;
    marker)
      mkdir "$DIRECTORY"
      printf 'devbox-managed-v1:%s:%s\n' "$COMPONENT" "$DIRECTORY" > "$CASE_ROOT/outside/marker"
      ln -s "$CASE_ROOT/outside/marker" "$DIRECTORY/.devbox-managed" ;;
    wrong-marker)
      mkdir "$DIRECTORY"
      printf 'devbox-managed-v1:%s:%s-other\n' "$COMPONENT" "$DIRECTORY" > "$DIRECTORY/.devbox-managed" ;;
  esac
  if "$COMPONENT::installer"; then fail 'Unsafe installation accepted'; fi
  ENABLED=false
  "$COMPONENT::installer" || :
  [[ ! -s $ACTIONS && -s $MESSAGES ]] || fail 'Symlink/unowned target changed'
}
unsafe_version() {
  VERSION=$1
  if "$COMPONENT::installer"; then fail 'Unsafe version accepted'; fi
  [[ ! -s $ACTIONS ]] || fail 'Unsafe version performed operations'
}

remove_failure() {
  "$COMPONENT::installer"
  local before
  before=$(cat "$PROFILE")
  FAILURE=remove ENABLED=false
  if "$COMPONENT::installer"; then fail 'Removal failure ignored'; fi
  [[ -d $DIRECTORY && $(cat "$PROFILE") == "$before" ]] || fail 'Failed removal changed environment'
  if grep -q 'delete-context' "$ACTIONS"; then fail 'Failed removal deleted context'; fi
}

unsafe_target() {
  local path
  for path in / '' relative "$CASE_ROOT/opt/../outside" "$CASE_ROOT/opt/unrelated" "$DIRECTORY/child"; do
    if managed::remove "$COMPONENT" "$path"; then fail "Unsafe removal accepted: $path"; fi
  done
  [[ ! -s $ACTIONS ]] || fail 'Unsafe removal performed operations'
}

architecture() {
  ARCH=$1
  if [[ $ARCH == unknown ]]; then
    if npm::installer; then fail 'Unknown architecture accepted'; fi
    ENABLED=false
    npm::installer || fail 'Disabled Node blocked an unrelated architecture'
    [[ ! -s $ACTIONS ]] || fail 'Unknown architecture performed operations'
  else
    [[ $(npm::architecture) == "$2" ]] || fail 'Wrong architecture mapping'
    PAYLOAD="node-v$VERSION-linux-$2"
    DIRECTORY="$CASE_ROOT/opt/$PAYLOAD"
    success
    grep -q "linux-$2.tar.xz" "$ACTIONS" || fail 'Wrong architecture download'
  fi
}
version_notice() {
  EXTERNAL=1
  INSTALLED_VERSION=$1
  "$COMPONENT::installer"
  [[ ! -s $ACTIONS ]] || fail 'External command modified'
  if [[ $INSTALLED_VERSION == "$VERSION" ]]; then
    [[ ! -s $MESSAGES ]] || fail 'Equal versions reported as different'
  else
    grep -q 'version differs' "$MESSAGES" || fail 'Missing version difference notice'
  fi
}

for component in npm maven; do
  for flag in invalid '' TRUE; do run "$component-flag-${flag:-empty}" "$component" invalid_flag "$flag"; done
  for flag in true false; do run "$component-legacy-$flag" "$component" legacy "$flag"; done
  for mode in download list traversal absolute wrong-root empty extract executable-link marker-link bin-link root-link race accelerate context; do
    run "$component-fail-$mode" "$component" failure "$mode"
  done
  for mode in target ancestor marker wrong-marker; do run "$component-$mode" "$component" symlink_guard "$mode"; done
  for version in '../bad' '1/2' '' '1..2' '1;echo'; do
    run "$component-version-$count" "$component" unsafe_version "$version"
  done
  run "$component-success" "$component" success
  run "$component-remove-failure" "$component" remove_failure
  run "$component-unsafe-target" "$component" unsafe_target
  run "$component-version-diff" "$component" version_notice 1.0.0
  if [[ $component == npm ]]; then expected=20.11.1; else expected=3.9.6; fi
  run "$component-version-same" "$component" version_notice "$expected"
done
run maven-fail-java maven failure java
run npm-x86_64 npm architecture x86_64 x64
run npm-aarch64 npm architecture aarch64 arm64
run npm-unknown npm architecture unknown
printf 'Passed %s isolated cases.\n' "$count"
