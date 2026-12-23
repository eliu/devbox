require logging
require config


# ----------------------------------------------------------------
# Install and accelerate epel repo
# Scope: private
# ----------------------------------------------------------------
epel::installer() {
  local status=0
  config::get installer.epel.enabled || status=$?
  case $status in
    0)
      if ! dnf list installed "epel*" > /dev/null 2>&1; then
        log::info "Installing epel-release..."
        dnf install $QUIET_FLAG_Q -y epel-release >"$QUIET_STDOUT" 2>&1
        epel::accelerate
      fi
      ;;
    1)
      if dnf list installed "epel*" > /dev/null 2>&1; then
        log::info "Uninstalling epel-release..."
        dnf remove $QUIET_FLAG_Q -y epel-release >"$QUIET_STDOUT" 2>&1
      fi
      ;;
    *) return "$status" ;;
  esac
}

epel::accelerate() {
  grep aliyun /etc/yum.repos.d/epel.repo > /dev/null 2>&1 || {
    log::info "Accelerating epel repo..."
    # https://developer.aliyun.com/mirror/epel/?spm=a2c6h.25603864.0.0.43455993b5QGRS
    rm -f /etc/yum.repos.d/epel-cisco-openh264.repo
    sed -i.bak \
      -e 's|^#baseurl=https://download.example/pub|baseurl=https://mirrors.aliyun.com|' \
      -e 's|^metalink|#metalink|' \
      /etc/yum.repos.d/epel*
    repo::notify_cache
  }
}

epel::version() {
  dnf list installed "epel*" 2>/dev/null | grep epel | awk '{print $1"."$2}'
}
