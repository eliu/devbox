require logging
declare -gA network_facts
# ----------------------------------------------------------------
# Get uuids of all active connections
# Scope: private
# ----------------------------------------------------------------
network::get_active_uuids() {
  nmcli -g UUID conn show --active
}

# ----------------------------------------------------------------
# Get ipv4 method, the possible value might be auto or manual
# $1 -> network uuid
# Scope: private
# ----------------------------------------------------------------
network::get_ipv4_method_of() {
  nmcli -g ipv4.method conn show uuid "$1"
}

# ----------------------------------------------------------------
# Prefer auto connections; use the target device to resolve ambiguity or
# fall back to its manual connection when no auto connection exists.
# Scope: private
# ----------------------------------------------------------------
network::gather_uuid_with_auto_method() {
  local uuids uuid method device auto_uuid='' target_auto='' manual_uuid=''
  local auto_count=0 target_auto_count=0 manual_count=0
  unset 'network_facts[uuid]'
  uuids=$(network::get_active_uuids) || return
  for uuid in $uuids; do
    method=$(network::get_ipv4_method_of "$uuid") || return
    [[ $method == auto || $method == manual ]] || continue
    device=$(nmcli -g GENERAL.DEVICES conn show uuid "$uuid") || return
    if [[ $method == auto ]]; then
      auto_uuid=$uuid
      auto_count=$((auto_count + 1))
      if [[ $device == "${network_facts[device]}" ]]; then
        target_auto=$uuid
        target_auto_count=$((target_auto_count + 1))
      fi
    elif [[ $device == "${network_facts[device]}" ]]; then
      manual_uuid=$uuid
      manual_count=$((manual_count + 1))
    fi
  done
  if (( auto_count == 1 )); then
    network_facts[uuid]=$auto_uuid
  elif (( target_auto_count == 1 )); then
    network_facts[uuid]=$target_auto
  elif (( auto_count == 0 && manual_count == 1 )); then
    network_facts[uuid]=$manual_uuid
  else
    log::fatal "Failed to locate an unambiguous DNS connection for ${network_facts[device]}."
    return 1
  fi
}

# ----------------------------------------------------------------
# Gather dns list
# ----------------------------------------------------------------
network::gather_dns() {
  network_facts[dns]=$(grep '^nameserver' /etc/resolv.conf | awk '{print $2}' | xargs | tr ' ' ',')
}

# ----------------------------------------------------------------
# Gather static ip address
# Scope: private
# ----------------------------------------------------------------
network::gather_static_ip() {
  local target=${DEVBOX_IP-192.168.133.100} addresses candidates matches selected_ip device
  unset 'network_facts[ip]' 'network_facts[device]'
  addresses=$(ip -brief -family inet addr) || return
  candidates=$(awk '
    $1 != "lo" {
      device = $1
      sub(/@.*/, "", device)
      for (i = 3; i <= NF; i++) {
        split($i, address, "/")
        if (address[1] ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/ &&
            address[1] !~ /^(127|169\.254)\./)
          print address[1], device
      }
    }' <<< "$addresses")
  matches=$(awk -v target="$target" '$1 == target' <<< "$candidates")
  # Legacy callers may omit DEVBOX_IP. Never guess among several addresses.
  if [[ -z $matches && ! ${DEVBOX_IP+x} ]]; then
    matches=$candidates
  fi
  if [[ -z $matches || $matches == *$'\n'* ]]; then
    log::fatal "Failed to locate a unique network interface for DEVBOX_IP=$target."
    return 1
  fi
  read -r selected_ip device <<< "$matches"
  network_facts[ip]=$selected_ip
  network_facts[device]=$device
}

# ----------------------------------------------------------------
# Gather all facts for network info, including
# 1. uuid      -> exported to network_facts[uuid]
# 2. static ip -> exported to network_facts[ip]
# 3. dns list  -> exported to network_facts[dns]
# ----------------------------------------------------------------
network::gather_facts() {
  log::verbose "Gathering facts for networks..."
  unset 'network_facts[uuid]'
  network::gather_static_ip || return
  if [[ ${1:-} = '--of-all' ]]; then
    network::gather_uuid_with_auto_method || return
  fi
  network::gather_dns || return

  log::is_verbose && fmt_dict network_facts || true
}

network::dns_available() {
  grep -Eq '^nameserver[[:space:]]+114\.' /etc/resolv.conf
}

# ----------------------------------------------------------------
# Resolve DNS issue in China
# ----------------------------------------------------------------
network::resolve_dns() {
  if network::dns_available; then
    if [[ ${DEVBOX_IP+x} ]]; then
      network::gather_static_ip || return
    fi
    return 0
  fi

  network::gather_facts --of-all || return
  local configured_dns nameservers nameserver changed=false
  configured_dns=$(nmcli -g ipv4.dns conn show uuid "${network_facts[uuid]}") || return
  configured_dns=$(printf '%s' "$configured_dns" | tr ',;\n\t' '    ')
  nameservers=$(cat /vagrant/lib/components/network/nameserver.conf) || return

  log::info "Resolving dns..."
  for nameserver in $nameservers; do
    case " $configured_dns " in
      *" $nameserver "*) continue ;;
    esac
    log::verbose "Adding nameserver $nameserver..."
    nmcli con mod uuid "${network_facts[uuid]}" +ipv4.dns "$nameserver" || return
    configured_dns="$configured_dns $nameserver"
    changed=true
  done

  if [[ $changed == true ]]; then
    log::verbose "Restarting network manager..."
    systemctl restart NetworkManager || return
  fi
  return 0
}

export network_facts
