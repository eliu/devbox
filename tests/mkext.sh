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
[[ -f $target/provision.rb ]] || fail 'missing provision.rb'
[[ -f $target/gems/my_tasks_helper.rb ]] || fail 'missing Bash extension helper'
[[ -f $target/scripts/provision.sh ]] || fail 'missing scripts/provision.sh'
assert_contains 'class MyTasks' "$target/provision.rb" 'wrong Ruby class name'
assert_contains 'require_relative "gems/my_tasks_helper"' "$target/provision.rb" 'wrong helper require'
assert_contains '@name = "my_tasks"' "$target/provision.rb" 'wrong @name'
assert_contains 'path: MyTasksHelper.script_path' "$target/provision.rb" 'wrong script helper'
assert_contains 'module MyTasksHelper' "$target/gems/my_tasks_helper.rb" 'wrong helper module'
assert_contains 'File.expand_path("../scripts/provision.sh", __dir__)' "$target/gems/my_tasks_helper.rb" 'wrong script path'
assert_contains 'Name="my_tasks"' "$target/scripts/provision.sh" 'wrong Name in provision.sh'
assert_contains 'log::info "Hello from ${Name} extension!"' "$target/scripts/provision.sh" 'Name is not used by provision.sh'
bash -n "$target/scripts/provision.sh"
if command -v ruby >/dev/null 2>&1; then
  ruby -c "$target/provision.rb" >/dev/null
  ruby -c "$target/gems/my_tasks_helper.rb" >/dev/null
fi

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
assert_contains 'class Foobar' "$repo/provisioners/FooBar/provision.rb" 'mixed-case mapping differs from loader'
[[ -f $repo/provisioners/FooBar/gems/FooBar_helper.rb ]] || fail 'helper filename did not preserve extension name'

bash "$repo/scripts/mkext.sh" --name=inline_tasks >/dev/null
assert_contains 'Name="inline_tasks"' "$repo/provisioners/inline_tasks/scripts/provision.sh" '--name=<value> form failed'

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
  assert_contains 'class PsTasks' "$ps_target/provision.rb" 'PowerShell generated wrong class'
  assert_contains '@name = "ps_tasks"' "$ps_target/provision.rb" 'PowerShell generated wrong @name'
  assert_contains 'Name="ps_tasks"' "$ps_target/scripts/provision.sh" 'PowerShell generated wrong Name'
  [[ -f $ps_target/gems/ps_tasks_helper.rb ]] || fail 'PowerShell generated wrong helper file'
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
  for relative in provision.rb gems/shared_ext_helper.rb scripts/provision.sh; do
    cmp "$parity_bash/provisioners/shared_ext/$relative" "$parity_ps/provisioners/shared_ext/$relative" ||
      fail "generators differ for $relative"
  done
fi

printf 'mkext tests passed\n'
