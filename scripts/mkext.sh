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

IFS=_ read -r -a parts <<< "$name"
constant=
for part in "${parts[@]}"; do
  part=${part,,}
  constant+="${part^}"
done

mkdir -p "$target/scripts" "$target/gems"

cat > "$target/provision.rb" <<EOF
# frozen_string_literal: true

require_relative "gems/${name}_helper"

class ${constant}
  @name = "${name}"
  @enabled = true

  def self.provision(config)
    config.vm.provision @name,
                        type: "shell",
                        path: ${constant}Helper.script_path,
                        run: "never",
                        privileged: false
  end
end
EOF

cat > "$target/gems/${name}_helper.rb" <<EOF
# frozen_string_literal: true

module ${constant}Helper
  def self.script_path
    File.expand_path("../scripts/provision.sh", __dir__)
  end
end
EOF

cat > "$target/scripts/provision.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail

Name="${name}"

source /vagrant/include/devbox.env
require logging

log::info "Hello from \${Name} extension!"
EOF
chmod +x "$target/scripts/provision.sh"

printf 'Created %s\n' "$target"
