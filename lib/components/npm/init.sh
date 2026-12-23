require logging config setup managed || return

npm::architecture() {
  local machine
  machine=$(uname -m) || return
  case "$machine" in
    x86_64) printf '%s\n' x64 ;;
    aarch64) printf '%s\n' arm64 ;;
    *) managed::error "Unsupported Node architecture: $machine" ;;
  esac
}

npm::directory() {
  local version architecture
  version=$(config::get installer.npm.version) || return
  architecture=$(npm::architecture) || return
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
  local directory version actual
  directory=$(npm::directory) || return
  version=$(config::get installer.npm.version) || return
  if has_command npm; then
    actual=$(node::version) || actual=unknown
    managed::version_notice Node "$version" "${actual#v}"
    return 0
  fi
  log::info "Installing node and npm..."
  managed::install npm "$directory" "https://mirrors.aliyun.com/nodejs-release/v${version}/${directory##*/}.tar.xz" || return
  setup::add_context PATH "export PATH=$directory/bin:\$PATH" || return
  npm::accelerate
}

npm::uninstall() {
  local directory pattern
  # An unsupported CPU should only block a requested installation.
  case $(uname -m) in x86_64|aarch64) ;; *) return 0 ;; esac
  directory=$(npm::directory) || return
  [[ -e $directory ]] || return 0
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
