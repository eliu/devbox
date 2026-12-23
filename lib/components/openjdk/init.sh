require vagrant
require logging
require config
require setup

OPENJDK_VERSION="$(config::get installer.openjdk.version)"

openjdk::installer() {
  local status=0
  config::get installer.openjdk.enabled || status=$?
  case $status in
    0) openjdk::install ;;
    1) openjdk::uninstall ;;
    *) return "$status" ;;
  esac
}

openjdk::install() {
  has_command java || {
    log::info "Installing openjdk-${OPENJDK_VERSION}-devel..."
    dnf install $QUIET_FLAG_Q -y "java-${OPENJDK_VERSION}-openjdk-devel" >"$QUIET_STDOUT"
    setup::add_context "JAVA_HOME" "export JAVA_HOME=$(readlink -f /etc/alternatives/java_sdk_openjdk)"
  }
}

openjdk::uninstall() {
  if has_command java; then
    setup::del_context "JAVA_HOME"
    log::info "Uninstalling openjdk-${OPENJDK_VERSION}-devel..."
    dnf remove $QUIET_FLAG_Q -y "java-${OPENJDK_VERSION}-openjdk-devel" >"$QUIET_STDOUT"
  fi
}

openjdk::version() {
  has_command java && java -version 2>&1 | head -n 1 | awk -F'"' '{print $2}'
}
