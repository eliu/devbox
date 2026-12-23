require logging
require config

git::installer() {
  local status=0
  config::get installer.git.enabled || status=$?
  case $status in
    0)
      if ! has_command git; then
        log::info "Installing git..."
        dnf install $QUIET_FLAG_Q -y git >"$QUIET_STDOUT"
      fi
      ;;
    1)
      if has_command git; then
        log::info "Uninstalling git..."
        dnf remove $QUIET_FLAG_Q -y git >"$QUIET_STDOUT"
      fi
      ;;
    *) return "$status" ;;
  esac
}

git::version() {
  has_command git && git version | awk '{print $3}'
}
