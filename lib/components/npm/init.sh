require logging config setup managed || return

npm::directory() {
  local version architecture
  version=$(config::get installer.npm.version) || return
  architecture=x64
  managed::directory npm "$version" "$architecture"
}

npm::installer() {
  local enabled
  if config::get installer.npm.enabled; then enabled=0; else enabled=$?; fi
  case "$enabled" in
    0) npm::install ;;
    1) npm::uninstall ;;
    *) log::warn "Invalid installer.npm.enabled (expected true or false)"; return 22 ;;
  esac
}

npm::install() {
  local directory version
  directory=$(npm::directory) || return
  version=$(config::get installer.npm.version) || return
  if has_command npm; then
    return 0
  fi
  log::info "Installing node and npm..."
  managed::install npm "$directory" "https://mirrors.aliyun.com/nodejs-release/v${version}/${directory##*/}.tar.xz" || return
  setup::add_context PATH "export PATH=$directory/bin:\$PATH" || return
  npm::accelerate
}

npm::uninstall() {
  local directory pattern
  directory=$(npm::directory) || return
  if ! managed::owned npm "$directory"; then
    log::warn "Keeping other/legacy Node installations; no matching devbox marker at $directory."
    return 0
  fi
  pattern=$(managed::context_pattern "$directory") || return
  log::info "Uninstalling managed node and npm from $directory..."
  managed::remove npm "$directory" || return
  setup::del_context "$pattern"
}

npm::accelerate() {
  log::info "Accelerating npm registry..."
  npm config set registry https://registry.npmmirror.com
}

npm::version() { npm --version; }
node::version() { node --version; }
