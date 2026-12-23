#!/usr/bin/env bash
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export TRACE="$tmp/trace" QUIET_STDOUT="$tmp/quiet output" QUIET_FLAG_Q=
export ENABLED=0 PRESENT=1 FAIL=0 RUNTIME=docker
check() {
  local expected=$1 want=$2 status=0; shift 2
  : >"$TRACE"
  bash -euo pipefail -c '
    require() { :; }
    config::get() {
      case $1 in
        *.enabled) return "$ENABLED" ;;
        installer.openjdk.version) printf "17\n" ;;
        installer.container.runtime) printf "%s\n" "$RUNTIME" ;;
        *) return 2 ;;
      esac
    }
    record() { printf "%s\n" "$*" >>"$TRACE"; }
    has_command() { if [[ $1 == python3 ]]; then return 0; fi; return "$PRESENT"; }
    log::info() { :; }; log::verbose() { :; }; log::fatal() { return 9; }
    dnf() { if [[ $1 == list ]]; then return "$PRESENT"; fi; record "$1"; return "$FAIL"; }
    vg::exec() { record vg; return "$FAIL"; }; vg::add_user_group() { record group; }
    setup::add_context() { record context; }; setup::del_context() { :; }
    readlink() { printf "/stub/jdk\n"; }; systemctl() { record service; }
    invoke() { printf "%s\n" "$#" "$@" >>"$TRACE"; return "$FAIL"; }
    docker() { invoke docker "$@"; }; podman() { invoke podman "$@"; }
    podman-compose() { invoke podman-compose "$@"; }
    source "$1/lib/components/$2/init.sh"
    epel::accelerate() { record accelerate; }; podman::accelerate() { record accelerate; }
    docker::accelerate() { record accelerate; }; docker::config_repo() { record repo; return "$FAIL"; }
    shift 2
    "$@"
    record after
  ' branches "$root" "$@" || status=$?
  if [[ $status != "$expected" || $(<"$TRACE") != "$want" ]]; then
    printf 'FAIL %s: status=%s (expected %s), trace=%q (expected %q)\n' "$*" "$status" "$expected" "$(<"$TRACE")" "$want" >&2
    exit 1
  fi
}
for component in git epel openjdk cri; do
  for enabled in 2 42; do ENABLED=$enabled check "$enabled" '' "$component" "$component::installer"; done
  ENABLED=0 PRESENT=0 check 0 after "$component" "$component::installer"
  ENABLED=1 PRESENT=1 check 0 after "$component" "$component::installer"
  ENABLED=0 FAIL=7 check 7 install "$component" "$component::installer"
  ENABLED=1 PRESENT=0 FAIL=7 check 7 remove "$component" "$component::installer"
  ENABLED=1 PRESENT=0 check 0 $'remove\nafter' "$component" "$component::installer"
done
check 0 $'install\nafter' git git::installer
check 0 $'install\naccelerate\nafter' epel epel::installer
check 0 $'install\ncontext\nafter' openjdk openjdk::installer
check 0 $'install\naccelerate\nservice\nservice\ngroup\nafter' cri cri::installer
RUNTIME=podman check 0 $'install\nvg\naccelerate\nafter' cri cri::installer
RUNTIME=podman FAIL=7 check 7 install cri cri::installer
RUNTIME=podman ENABLED=1 PRESENT=0 FAIL=7 check 7 vg cri cri::installer
ENABLED=2 check 2 '' cri cri::config_repo
ENABLED=1 check 0 after cri cri::config_repo
FAIL=7 check 7 repo cri cri::config_repo
RUNTIME=podman FAIL=7 check 7 $'5\npodman-compose\nup\nspace value\n\n*' cri cri::compose up 'space value' '' '*'
check 0 $'6\ndocker\ncompose\nup\nspace value\n\n*\nafter' cri cri::compose up 'space value' '' '*'
RUNTIME=podman check 0 $'5\npodman\nup\nspace value\n\n*\nafter' cri cri::cmd up 'space value' '' '*'
printf 'branches: ok\n'
