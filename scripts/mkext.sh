#!/usr/bin/env bash
set -euo pipefail

usage() {
  printf 'Usage: %s --name <name>\n' "${0##*/}" >&2
  exit 2
}

die() {
  printf 'mkext: %s\n' "$*" >&2
  exit 1
}

if [[ $# -eq 2 && $1 == --name ]]; then
  name=$2
elif [[ $# -eq 1 && $1 == --name=* ]]; then
  name=${1#*=}
else
  usage
fi
[[ $name =~ ^[A-Za-z][A-Za-z0-9]*(_[A-Za-z0-9]+)*$ ]] ||
  die "invalid extension name '$name'; use letters, digits and underscores, starting with a letter"

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
target="$root/provisioners/$name"
[[ ! -e $target ]] || die "extension already exists: $target"

mkdir -p "$target"

cat > "$target/provision.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail

Name="${name}"

source /vagrant/include/devbox.env
require logging

log::info "Hello from \${Name} extension!"
EOF
chmod +x "$target/provision.sh"

printf 'Created %s\n' "$target"
