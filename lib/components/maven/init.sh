require vagrant logging config setup components/openjdk managed || return

maven::directory() {
  local version
  version=$(config::get installer.maven.version) || return
  managed::directory maven "$version"
}

maven::installer() {
  local enabled
  if config::get installer.maven.enabled; then enabled=0; else enabled=$?; fi
  case "$enabled" in
    0) maven::install ;;
    1) maven::uninstall ;;
    *) log::warn "Invalid installer.maven.enabled (expected true or false)"; return 22 ;;
  esac
}

maven::accelerate() {
  grep aliyun "$VAGRANT_HOME/.m2/settings.xml" > /dev/null 2>&1 || {
    log::info "Accelerating maven repo..."
    mkdir -p "$VAGRANT_HOME/.m2" || return
    cp /vagrant/lib/components/maven/settings.xml "$VAGRANT_HOME/.m2/settings.xml" || return
    vg::chown "$VAGRANT_HOME/.m2"
  }
}

maven::install() {
  local directory version major actual
  directory=$(maven::directory) || return
  version=$(config::get installer.maven.version) || return
  major=${version%%.*}
  if has_command mvn; then
    has_command java || openjdk::install || return
    actual=$(maven::version) || actual=unknown
    managed::version_notice Maven "$version" "${actual:-unknown}"
    return 0
  fi
  # Refuse external directories before attempting any dependency installation.
  if [[ -e $directory ]] && ! managed::owned maven "$directory"; then
    managed::error "Keeping existing installation with unknown ownership: $directory"
    return 1
  fi
  openjdk::install || return
  has_command java || { managed::error "You must install java platform first!"; return 1; }
  log::info "Installing maven..."
  managed::install maven "$directory" "https://mirrors.aliyun.com/apache/maven/maven-${major}/${version}/binaries/apache-maven-${version}-bin.tar.gz" || return
  maven::accelerate || return
  setup::add_context MAVEN_HOME "export MAVEN_HOME=$directory" || return
  setup::add_context PATH "export PATH=$directory/bin:\$PATH"
}

maven::uninstall() {
  local directory pattern
  directory=$(maven::directory) || return
  [[ -e $directory ]] || return 0
  if ! managed::owned maven "$directory"; then
    log::warn "Keeping other/legacy Maven installations; no matching devbox marker at $directory."
    return 0
  fi
  pattern=$(managed::context_pattern "$directory") || return
  log::info "Uninstalling managed maven from $directory..."
  managed::remove maven "$directory" || return
  setup::del_context "$pattern"
}

# ----------------------------------------------------------------
# Print currently installed maven version
# ----------------------------------------------------------------
maven::version() {
  has_command java && has_command mvn && mvn -version | head -n 1 | awk '{print $3}'
}
