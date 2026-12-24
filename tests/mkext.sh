#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

assert_contains() {
  grep -Fq -- "$1" "$2" || fail "$3"
}

make_repo() {
  local repo=$1
  mkdir -p "$repo/scripts" "$repo/provisioners"
  cp "$root/scripts/mkext.sh" "$repo/scripts/"
}

repo="$work/bash-repo"
make_repo "$repo"
bash "$repo/scripts/mkext.sh" --name my_tasks >"$work/stdout" 2>"$work/stderr"
target="$repo/provisioners/my_tasks"
[[ -f $target/provision.sh ]] || fail 'missing provision.sh'
assert_contains 'Name="my_tasks"' "$target/provision.sh" 'wrong Name in provision.sh'
assert_contains 'log::info "Hello from ${Name} extension!"' "$target/provision.sh" 'Name is not used by provision.sh'
bash -n "$target/provision.sh"

printf '%s\n' 'keep' > "$target/sentinel"
if bash "$repo/scripts/mkext.sh" --name my_tasks >"$work/stdout" 2>"$work/stderr"; then
  fail 'existing extension was overwritten'
fi
[[ $(< "$target/sentinel") == keep ]] || fail 'existing extension was modified'
assert_contains 'already exists' "$work/stderr" 'missing duplicate diagnostic'

for bad in '' bad-name _bad 9lives bad__name bad_ '../escape' 'two words'; do
  if bash "$repo/scripts/mkext.sh" --name "$bad" >"$work/stdout" 2>"$work/stderr"; then
    fail "invalid name accepted: $bad"
  fi
done
if bash "$repo/scripts/mkext.sh" --Name my_tasks >"$work/stdout" 2>"$work/stderr"; then
  fail 'unknown option accepted'
fi
[[ ! -s $work/stdout ]] || fail 'error wrote to stdout'

bash "$repo/scripts/mkext.sh" --name FooBar >/dev/null
assert_contains 'Name="FooBar"' "$repo/provisioners/FooBar/provision.sh" 'mixed-case name was not preserved'

bash "$repo/scripts/mkext.sh" --name=inline_tasks >/dev/null
assert_contains 'Name="inline_tasks"' "$repo/provisioners/inline_tasks/provision.sh" '--name=<value> form failed'

if command -v pwsh >/dev/null 2>&1; then
  ps_repo="$work/ps-repo"
  mkdir -p "$ps_repo/scripts" "$ps_repo/provisioners"
  cp "$root/scripts/mkext.ps1" "$ps_repo/scripts/"
  ps_script="$ps_repo/scripts/mkext.ps1"
  if command -v cygpath >/dev/null 2>&1; then
    ps_script=$(cygpath -w "$ps_script")
  fi
  pwsh -NoProfile -File "$ps_script" -Name ps_tasks >/dev/null
  ps_target="$ps_repo/provisioners/ps_tasks"
  [[ -f $ps_target/provision.sh ]] || fail 'PowerShell did not create provision.sh'
  assert_contains 'Name="ps_tasks"' "$ps_target/provision.sh" 'PowerShell generated wrong Name'
  if pwsh -NoProfile -File "$ps_script" -Name ps_tasks >"$work/ps-out" 2>"$work/ps-err"; then
    fail 'PowerShell overwrote existing extension'
  fi
  if pwsh -NoProfile -File "$ps_script" -Name bad-name >"$work/ps-out" 2>"$work/ps-err"; then
    fail 'PowerShell accepted invalid name'
  fi

  parity_bash="$work/parity-bash"
  parity_ps="$work/parity-ps"
  make_repo "$parity_bash"
  mkdir -p "$parity_ps/scripts" "$parity_ps/provisioners"
  cp "$root/scripts/mkext.ps1" "$parity_ps/scripts/"
  parity_ps_script="$parity_ps/scripts/mkext.ps1"
  if command -v cygpath >/dev/null 2>&1; then
    parity_ps_script=$(cygpath -w "$parity_ps_script")
  fi
  bash "$parity_bash/scripts/mkext.sh" --name shared_ext >/dev/null
  pwsh -NoProfile -File "$parity_ps_script" -Name shared_ext >/dev/null
  cmp "$parity_bash/provisioners/shared_ext/provision.sh" "$parity_ps/provisioners/shared_ext/provision.sh" ||
    fail 'generators differ for provision.sh'
fi

printf 'mkext tests passed\n'
