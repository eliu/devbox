#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
mkdir -p "$fixture/lib/components"

# Relocate only the production /vagrant paths; all modules and commands are stubs.
sed "s|/vagrant/lib/|$fixture/lib/|g" "$root/include/devbox.env" > "$fixture/devbox.env"
sed "s|/vagrant/config.properties|$fixture/config.properties|g" \
  "$root/lib/config.sh" > "$fixture/lib/config.sh"
cp "$root/lib/logging.sh" "$fixture/lib/logging.sh"
cp "$root/lib/installer.sh" "$fixture/lib/installer.sh"
cat > "$fixture/config.properties" <<'EOF'
setup.host.enabled=true
installer.container.enabled=true
installer.git.enabled=true
installer.openjdk.enabled=true
installer.maven.enabled=true
installer.npm.enabled=true
installer.epel.enabled=true
logging.level=info
EOF
cat > "$fixture/support.sh" <<'EOF'
tick() {
  printf '%s\n' "$1" >> "$TRACE"
  [[ ${FAIL_AT-} != "$1" ]] || return 37
}
cat() {
  if [[ $# == 1 && $1 == /etc/system-release ]]; then
    printf '%s\n' 'Stub Linux'
  else
    command cat "$@"
  fi
}
column() { tick format || return $?; cat; }
bootstrap() {
  local module=sentinel requested_module_path=sentinel module_path=sentinel key=sentinel
  source "$fixture/devbox.env" || return $?
  [[ $module == sentinel && $requested_module_path == sentinel &&
     $module_path == sentinel && $key == sentinel ]] || return 90
  require installer || return $?
}
EOF
cat > "$fixture/lib/style.sh" <<'EOF'
style::green() { printf '%s\n' "$1"; }
style::cyan() { printf '%s\n' "$1"; }
style::yellow() { printf '%s\n' "$1"; }
style::red() { printf '%s\n' "$1"; }
EOF
cat > "$fixture/lib/setup.sh" <<'EOF'
tick load:setup || return $?
setup::add_context() { tick "pre:context:$1"; }
setup::dns() { tick pre:dns; }
setup::hosts() { tick pre:hosts; }
repo::accelerate() { tick pre:repo; }
cache_calls=0
repo::system_cache() {
  cache_calls=$((cache_calls + 1))
  tick "cache:system:$cache_calls"
}
repo::user_cache() { tick post:user-cache; }
EOF
cat > "$fixture/lib/components/network.sh" <<'EOF'
tick load:network || return $?
declare -gA network_facts
network::gather_facts() {
  tick facts || return $?
  network_facts=([ip]='192.0.2.1' [dns]='192.0.2.53 192.0.2.54')
}
EOF
while read -r component prefix switch; do
  mkdir -p "$fixture/lib/components/$component"
  cat > "$fixture/lib/components/$component/init.sh" <<EOF
tick load:$component || return \$?
$prefix::installer() {
  tick install:$component || return \$?
  if [[ -n '$switch' ]] && ! config::get '$switch'; then
    tick remove:$component || return \$?
  fi
  return 0
}
$prefix::version() {
  tick version:$component || return \$?
  printf '%s\n' '$component 1.0  with spaces'
}
EOF
done <<'EOF'
pip pip3
cri cri installer.container.enabled
git git installer.git.enabled
openjdk openjdk installer.openjdk.enabled
maven maven installer.maven.enabled
npm npm installer.npm.enabled
epel epel installer.epel.enabled
EOF
cat >> "$fixture/lib/components/cri/init.sh" <<'EOF'
CRI_COMMAND=podman
cri::config_repo() { tick pre:cri-repo; }
EOF
cat >> "$fixture/lib/components/git/init.sh" <<'EOF'
git::version() {
  tick version:git || return $?
  printf '%s\n' 'git 1.0  with spaces' 'git second line'
}
EOF
cat >> "$fixture/lib/components/npm/init.sh" <<'EOF'
node::version() { tick version:node || return $?; printf '%s\n' 'node 20'; }
EOF

run() {
  : > "$fixture/trace"
  if output=$(bash -euo pipefail -c '
    fixture=$1
    TRACE=$fixture/trace
    source "$fixture/support.sh"
    eval "$2"
  ' installer-test "$fixture" "$1" 2>&1); then
    status=0
  else
    status=$?
  fi
}
equal() {
  if [[ $1 != "$2" ]]; then
    printf 'FAIL %s\nexpected: %s\nactual: %s\n%s\n' "$3" "$2" "$1" "$output" >&2
    exit 1
  fi
}
contains() {
  [[ $output == *"$1"* ]] || { printf 'FAIL missing %s\n%s\n' "$1" "$output" >&2; exit 1; }
}

run 'bootstrap; require components/git; installer::main'
equal "$status" 0 'strict mode and source from function'
equal "$(sed -n '/^load:/p' "$fixture/trace")" \
  $'load:setup\nload:network\nload:openjdk\nload:maven\nload:epel\nload:pip\nload:git\nload:npm\nload:cri' 'module order and load once'
equal "$(sed -n '/^install:/p' "$fixture/trace")" \
  $'install:pip\ninstall:cri\ninstall:git\ninstall:openjdk\ninstall:maven\ninstall:npm\ninstall:epel' 'installation order'
equal "$(sed -n '/^pre:/p; /^cache:/p; /^post:/p' "$fixture/trace")" \
  $'pre:context:LANG\npre:context:LC_ALL\npre:context:TZ\npre:context:PATH\npre:dns\npre:hosts\npre:repo\npre:cri-repo\ncache:system:1\ncache:system:2\npost:user-cache' 'pre and post processing'
equal "$(printf '%s\n' "$output" | sed -n 's/^VERSION|\([^|]*\)|.*/\1/p')" \
  $'PIP3\npodman\nGIT\nGIT\nOPENJDK\nMAVEN\nNODE\nNPM\nEPEL' 'summary order and actual CRI name'
contains $'VERSION|GIT|git 1.0  with spaces\nVERSION|GIT|git second line'
contains 'PROPERTY|DNS|192.0.2.53 192.0.2.54'

# Preserve whitespace splitting for grouped, separate and mixed arguments.
run '
  source "$fixture/devbox.env"
  require "logging config"
  require components/openjdk components/maven
  require "components/epel components/pip"
  require components/git "components/npm components/cri"
  require "$(printf "components/network\tsetup\ncomponents/git")"
  require "components/openjdk components/maven" components/epel
'
equal "$status" 0 'grouped and mixed module arguments'
equal "$(sed -n '/^load:/p' "$fixture/trace")" \
  $'load:openjdk\nload:maven\nload:epel\nload:pip\nload:git\nload:npm\nload:cri\nload:network\nload:setup' 'whitespace splitting and deduplication'

# Reorder and shorten the real registry, so a separate hardcoded execution list fails.
run 'bootstrap; installer_components=("${installer_components[5]}" "${installer_components[0]}"); installer::main'
equal "$status" 0 'changed registry'
equal "$(sed -n '/^install:/p' "$fixture/trace")" $'install:npm\ninstall:pip' 'registry drives installation'
equal "$(printf '%s\n' "$output" | sed -n 's/^VERSION|\([^|]*\)|.*/\1/p')" \
  $'NODE\nNPM\nPIP3' 'registry drives summary'

sed -i 's/\.enabled=true/.enabled=false/g' "$fixture/config.properties"
run 'bootstrap; installer::main'
equal "$status" 0 'disabled components'
equal "$(sed -n '/^install:/p' "$fixture/trace")" \
  $'install:pip\ninstall:cri\ninstall:git\ninstall:openjdk\ninstall:maven\ninstall:npm\ninstall:epel' 'disabled installers still called'
equal "$(sed -n '/^remove:/p' "$fixture/trace")" \
  $'remove:cri\nremove:git\nremove:openjdk\nremove:maven\nremove:npm\nremove:epel' 'disabled removal paths'
equal "$(printf '%s\n' "$output" | sed -n '/^VERSION/p')" \
  'VERSION|PIP3|pip 1.0  with spaces' 'disabled versions omitted, pip unconditional'
sed -i 's/\.enabled=false/.enabled=true/g' "$fixture/config.properties"

# An explicit conditional caller disables errexit inside functions: failures must
# still propagate without running the next step.
for failed in pre:context:LANG pre:context:LC_ALL pre:context:TZ pre:context:PATH \
  pre:dns pre:hosts pre:repo pre:cri-repo cache:system:1 \
  install:pip install:cri install:git install:openjdk install:maven install:npm install:epel \
  cache:system:2 post:user-cache facts version:pip version:cri version:git \
  version:openjdk version:maven version:node version:npm version:epel format; do
  run "bootstrap; FAIL_AT=$failed; if installer::main; then exit 91; else exit \$?; fi"
  equal "$status" 37 "failure status: $failed"
  equal "$(tail -n 1 "$fixture/trace")" "$failed" "stop after failure: $failed"
done

# A failing command inside a multi-step installer must stop before the next command.
run 'bootstrap; git::installer() { false; tick unexpected; }; installer::main'
equal "$status" 1 'errexit inside a component'
equal "$(tail -n 1 "$fixture/trace")" install:cri 'failed command stops subsequent work'

for invocation in \
  'require absent' \
  'if require absent; then tick unexpected; fi' \
  'load_missing() { require absent; tick unexpected; }; if load_missing; then tick unexpected; fi'; do
  run "set +e; source \"\$fixture/devbox.env\"; exec 2> \"\$fixture/missing.stderr\"; $invocation; tick unexpected"
  equal "$status" 1 'missing module terminates without errexit, including conditionals'
  equal "$(< "$fixture/trace")" '' 'nothing runs after missing module'
  equal "$output" '' 'missing module diagnostic uses stderr'
  output=$(< "$fixture/missing.stderr")
  contains "require: module not found: absent ($fixture/lib/absent.sh)"
done
mv "$fixture/lib/components/maven/init.sh" "$fixture/maven.saved"
run 'set +e; if bootstrap; then installer::main; fi; tick unexpected'
equal "$status" 1 'missing component stops loading'
equal "$(tail -n 1 "$fixture/trace")" load:openjdk 'no later module or installation'
contains "require: module not found: components/maven ($fixture/lib/components/maven/init.sh)"
mv "$fixture/maven.saved" "$fixture/lib/components/maven/init.sh"
printf '%s\n' 'return 43' > "$fixture/lib/broken.sh"
run 'source "$fixture/devbox.env"; if require broken; then exit 91; else exit $?; fi'
equal "$status" 43 'failed source status'

sed -i 's/installer.git.enabled=true/installer.git.enabled=invalid/' "$fixture/config.properties"
run 'if source "$fixture/devbox.env"; then exit 91; else result=$?; fi; [[ ${module_loaded[config]+loaded} && ${module_loaded[logging]+loaded} ]] || exit 92; exit "$result"'
equal "$status" 1 'invalid config rejected after config and logging load'
contains 'installer.git.enabled must be true or false'
sed -i 's/installer.git.enabled=invalid/installer.git.enabled=true/' "$fixture/config.properties"
sed -i 's/logging.level=info/logging.level=verbose/' "$fixture/config.properties"
run 'bootstrap; [[ $QUIET_STDOUT == /dev/stdout && -z $QUIET_FLAG_Q && -z $QUIET_FLAG_S && -z $QUIET_PULL ]]'
equal "$status" 0 'verbose scope and quiet flags'
contains 'installer.git.enabled = true'
contains 'VERBOSE: (8) properties already cached.'
sed -i 's/logging.level=verbose/logging.level=info/' "$fixture/config.properties"
run 'bootstrap; [[ $QUIET_STDOUT == /dev/null && $QUIET_FLAG_Q == -q && $QUIET_FLAG_S == -s && $QUIET_PULL == --quiet-pull ]]'
equal "$status" 0 'normal quiet flags'
equal "$output" '' 'normal startup has no verbose output'

printf '%s\n' 'installer tests passed (isolated stubs, strict mode)'
