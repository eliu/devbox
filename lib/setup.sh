require components/network logging config
SETUP_ENV_FILE="/etc/profile.d/devbox.sh"
# ----------------------------------------------------------------
# Set up environment variables
# PARAMETERS
# $1 -> synopsis
# $2 -> export statement
# ----------------------------------------------------------------
setup::add_context() {
  if [[ -n $2 ]]; then
    grep -Fx -- "$2" "$SETUP_ENV_FILE" > /dev/null 2>&1 || {
      log::verbose "Setting up environment for $1..."
      printf '%s\n' "$2" >> "$SETUP_ENV_FILE" || return
      set +u
      source /etc/profile > /dev/null
      set -u
    }
  else
    log::fatal "Context details not provided."
  fi
}

# ----------------------------------------------------------------
# Remove environment context
# PARAMETERS
# $1 -> keyword
# ----------------------------------------------------------------
setup::del_context() {
  log::verbose "Deleting environment for keyword $1..."
  [[ -f $SETUP_ENV_FILE ]] || return 0
  sed -i -e "/$1/d" "$SETUP_ENV_FILE" || return
  set +u
  source /etc/profile > /dev/null
  set -u
}

# ----------------------------------------------------------------
# Setup hosts
# ----------------------------------------------------------------
setup::hosts() {
  local host_name
  host_name=$(config::get setup.host.name) || return

  if [[ -z $host_name ]]; then
    log::warn "'setup.host.name' not set properly."
    return 0
  fi

  [[ $host_name =~ ^[a-zA-Z0-9.-]+$ ]] || return 1
  local hosts_file=/etc/hosts status service
  local escaped=${host_name//./\\.}
  local managed="^[0-9.]+ (dev|db|redis|file)\.$escaped # devbox$"
  if config::get setup.host.enabled; then
    network::gather_facts || return
    [[ -n ${network_facts[ip]:-} ]] || return 1
    # Refresh only our own addresses when the private network changes.
    sed -i -E "/$managed/s/^[0-9.]+/${network_facts[ip]}/" "$hosts_file" || return
    for service in dev db redis file; do
      if ! awk -v name="$service.$host_name" '
        { for (i=2; i<=NF && $i !~ /^#/; i++) if ($i == name) found=1 }
        END { exit !found }
      ' "$hosts_file"; then
        printf '%s %s.%s # devbox\n' "${network_facts[ip]}" "$service" "$host_name" >> "$hosts_file"
      fi
    done
  else
    status=$?
    [[ $status == 1 ]] || return "$status"
    # Only remove complete entries written by this version of devbox.
    if grep -Eq "$managed" "$hosts_file"; then
      sed -i -E "/$managed/d" "$hosts_file"
    fi
  fi
}

# ----------------------------------------------------------------
# Call network module to resolve dns
# ----------------------------------------------------------------
setup::dns() {
  network::resolve_dns
}