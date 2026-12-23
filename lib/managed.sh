# Keep state in functions: require sources modules inside a function.
managed::root() { printf '%s\n' /opt; }

managed::error() {
  log::warn "$*"
  return 1
}

managed::safe_path() {
  local path=$1 part
  case "$path" in
    /*) ;;
    *) managed::error "Refusing non-absolute installation path: $path"; return 1 ;;
  esac
  case "$path" in
    /|*/|*//*|*/./*|*/../*|*/.|*/..|*$'\n'*|*$'\r'*)
      managed::error "Refusing unsafe installation path: $path"; return 1 ;;
  esac
  part=$path
  while [[ -n $part ]]; do
    if [[ -L $part || ( -e $part && ! -d $part ) ]]; then
      managed::error "Refusing symlink or non-directory: $part"
      return 1
    fi
    part=${part%/*}
  done
}

managed::directory() {
  local component=$1 version=$2 name root
  if [[ ! $version =~ ^[0-9][a-zA-Z0-9._-]*$ || $version == *..* ]]; then
    managed::error "Invalid $component version: $version"
    return 1
  fi
  case "$component" in
    npm)
      case "${3:-}" in x64|arm64) ;; *) managed::error "Invalid Node architecture"; return 1 ;; esac
      name="node-v${version}-linux-$3" ;;
    maven) name="apache-maven-${version}" ;;
    *) managed::error "Unknown managed component: $component"; return 1 ;;
  esac
  root=$(managed::root) || return
  managed::safe_path "$root/$name" || return
  printf '%s\n' "$root/$name"
}

managed::target() {
  local component=$1 directory=$2 name version architecture= expected
  name=${directory##*/}
  case "$component:$name" in
    npm:node-v*-linux-x64|npm:node-v*-linux-arm64)
      architecture=${name##*-}
      version=${name#node-v}
      version=${version%-linux-*} ;;
    maven:apache-maven-*) version=${name#apache-maven-} ;;
    *) managed::error "Refusing unexpected installation directory: $directory"; return 1 ;;
  esac
  expected=$(managed::directory "$component" "$version" "$architecture") || return
  [[ $directory == "$expected" ]]
}

managed::owned() {
  local component=$1 directory=$2 marker="$2/.devbox-managed" identity
  managed::target "$component" "$directory" || return
  [[ -f $marker && ! -L $marker ]] || return 1
  identity=$(cat -- "$marker") || return
  [[ $identity == "devbox-managed-v1:$component:$directory" ]]
}

managed::ready() {
  local component=$1 directory=$2 executable
  case "$component" in npm) executable=node ;; maven) executable=mvn ;; *) return 1 ;; esac
  managed::safe_path "$directory/bin" || return
  [[ -f $directory/bin/$executable && ! -L $directory/bin/$executable && -x $directory/bin/$executable ]]
}

managed::install() (
  local component=$1 directory=$2 url=$3 root name work entry marker
  root=$(managed::root) || return
  name=${directory##*/}
  managed::target "$component" "$directory" || return
  if [[ -e $directory ]]; then
    if managed::owned "$component" "$directory" && managed::ready "$component" "$directory"; then
      return 0
    fi
    managed::error "Keeping existing installation with unknown ownership or invalid contents: $directory"
    return 1
  fi
  [[ -d $root ]] || { managed::error "Installation root does not exist: $root"; return 1; }
  work=$(mktemp -d "$root/.devbox-${component}.XXXXXX") || return
  trap 'rm -rf -- "$work"' EXIT
  log::verbose "Downloading $url"
  curl -fSL "$url" -o "$work/archive" || return
  tar -tf "$work/archive" > "$work/entries" || return
  [[ -s $work/entries ]] || return 1
  while IFS= read -r entry; do
    case "$entry" in
      "$name"|"$name/"*) ;;
      *) managed::error "Unexpected archive path: $entry"; return 1 ;;
    esac
    case "/$entry" in
      *//*|*/./*|*/../*|*/.|*/..) managed::error "Unsafe archive path: $entry"; return 1 ;;
    esac
  done < "$work/entries"
  mkdir "$work/extract" || return
  tar --no-same-owner --no-same-permissions -xf "$work/archive" -C "$work/extract" || return
  managed::safe_path "$work/extract/$name" || return
  managed::ready "$component" "$work/extract/$name" || return
  marker="$work/extract/$name/.devbox-managed"
  if [[ -e $marker || -L $marker ]]; then
    managed::error "Refusing archive-provided ownership marker: $marker"
    return 1
  fi
  (set -o noclobber; printf 'devbox-managed-v1:%s:%s\n' "$component" "$directory" > "$marker") || return
  managed::target "$component" "$directory" || return
  # -n prevents replacing a directory created while the download was running.
  mv -T -n -- "$work/extract/$name" "$directory" || return
  [[ ! -e $work/extract/$name ]] || { managed::error "Keeping existing directory: $directory"; return 1; }
)

managed::remove() {
  local component=$1 directory=$2
  managed::owned "$component" "$directory" || {
    managed::error "Keeping installation without a matching devbox marker: $directory (other/legacy installations are preserved)"
    return 1
  }
  rm -rf -- "$directory"
}

managed::context_pattern() {
  # setup::del_context embeds this in a sed address; escape its delimiter too.
  printf '%s\n' "$1" | sed 's/[][\\.^$*\/]/\\&/g; s/$/\\(\\\/\\|$\\)/'
}

managed::version_notice() {
  if [[ $2 != "$3" ]]; then
    log::warn "$1 version differs: configured $2, installed $3; keeping the existing installation."
  fi
}
