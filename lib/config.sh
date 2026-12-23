config_file="/vagrant/config.properties"
# Bash make declaration of associated array as local variable
# by default. We have to use -g option to make it globally visible
# especially when sourcing this file inside a function.
declare -gA config_cache

# ----------------------------------------------------------------
# Parse value from config
# Parameters
# $1 -> key
# $2 -> raw value to be parsed
# ----------------------------------------------------------------
config::parsevalue() {
  if [[ ${1-} =~ enabled$ ]]; then
    case ${2-} in
      "true") return 0 ;;
      "false") return 1 ;;
      *) return 22;;
    esac
  else
    printf '%s\n' "${2-}"
  fi
}

# ----------------------------------------------------------------
# Strip both leading and trailing whitespaces.
# Parameters
# $1 -> string to be stripped
# ----------------------------------------------------------------
config::strip() {
  local value=${1-}
  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"
  printf '%s\n' "$value"
}

# ----------------------------------------------------------------
# Get property from config_cache
# $1 -> property name
# ----------------------------------------------------------------
config::get() {
  local key=${1-}
  if [[ -z $key ]] || [[ ! ${config_cache[$key]+present} ]]; then
    printf 'config: missing property: %s\n' "$key" >&2
    [[ $key == *.enabled ]] && return 22
    return 1
  fi
  config::parsevalue "$key" "${config_cache[$key]}"
}

# ----------------------------------------------------------------
# Load all properties into config_cache
# ----------------------------------------------------------------
config::load_properties() {
  local path=${config_file-} line prop value key
  local line_number=0
  local -A pending=()
  local -a required_switches=(
    setup.host.enabled
    installer.epel.enabled
    installer.git.enabled
    installer.openjdk.enabled
    installer.maven.enabled
    installer.npm.enabled
    installer.container.enabled
  )

  if [[ ! -f $path || ! -r $path ]]; then
    printf 'config: cannot read properties file: %s\n' "$path" >&2
    return 1
  fi

  while IFS= read -r line || [[ -n $line ]]; do
    line_number=$((line_number + 1))
    line=$(config::strip "$line")
    [[ -z $line || $line == \#* ]] && continue
    if [[ $line != *=* ]]; then
      printf 'config: %s:%s: expected key=value\n' "$path" "$line_number" >&2
      return 1
    fi
    prop=$(config::strip "${line%%=*}")
    value=$(config::strip "${line#*=}")
    if [[ -z $prop ]]; then
      printf 'config: %s:%s: empty property name\n' "$path" "$line_number" >&2
      return 1
    fi
    if [[ $prop == *.enabled && $value != true && $value != false ]]; then
      printf 'config: %s:%s: %s must be true or false\n' \
        "$path" "$line_number" "$prop" >&2
      return 1
    fi
    pending["$prop"]="$value"
  done < "$path" || return 1

  for key in "${required_switches[@]}"; do
    if [[ ! ${pending[$key]+present} ]]; then
      printf 'config: %s: missing required switch: %s\n' "$path" "$key" >&2
      return 1
    fi
  done

  # Publish only a complete, validated configuration.
  config_cache=()
  for key in "${!pending[@]}"; do
    config_cache["$key"]="${pending[$key]}"
  done
  return 0
}
