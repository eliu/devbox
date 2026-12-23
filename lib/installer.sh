# module|enable property (empty means always)|installer|LABEL=version function ...
# Keep this global when the module is sourced from require().
declare -ga installer_components=(
  'pip||pip3::installer|PIP3=pip3::version'
  'cri|installer.container.enabled|cri::installer|CRI=cri::version'
  'git|installer.git.enabled|git::installer|GIT=git::version'
  'openjdk|installer.openjdk.enabled|openjdk::installer|OPENJDK=openjdk::version'
  'maven|installer.maven.enabled|maven::installer|MAVEN=maven::version'
  'npm|installer.npm.enabled|npm::installer|NODE=node::version NPM=npm::version'
  'epel|installer.epel.enabled|epel::installer|EPEL=epel::version'
)

installer::load_components() {
  local entry component rest
  require logging config setup components/network || return
  for entry in "${installer_components[@]}"; do
    IFS='|' read -r component rest <<< "$entry"
    require "components/$component" || return
  done
}

installer::load_components || return


# ----------------------------------------------------------------
# Pre-process before installation
# Scope: private
# ----------------------------------------------------------------
installer::preprocess() {
  setup::add_context "LANG" "export LANG=en_US.UTF-8" || return
  setup::add_context "LC_ALL" "export LC_ALL=en_US.UTF-8" || return
  setup::add_context "TZ" "export TZ=Asia/Shanghai" || return
  setup::add_context "PATH" "export PATH=/usr/local/bin:\$PATH" || return
  setup::dns || return
  setup::hosts || return
  repo::accelerate || return
  cri::config_repo || return
  repo::system_cache || return
}

# ----------------------------------------------------------------
# Post-process after installation
# Scope: private
# ----------------------------------------------------------------
installer::postprocess() {
  repo::system_cache || return
  repo::user_cache || return
}

# ----------------------------------------------------------------
# Print machine info and versions
# Scope: private
# ----------------------------------------------------------------
installer::summary() {
  local rows value entry component enabled install version_specs spec label version line status
  local -a versions
  network::gather_facts || return
  log::verbose "Installation complete! Wrap it up..." || return
  # Collect first so a failed version command cannot be hidden by the formatter.
  rows='---------|----|-----'
  value=$(cat /etc/system-release) || return
  value=$(style::green "$value") || return
  rows+=$'\n'"PROPERTY|OS|$value"
  value=$(style::green "${network_facts[ip]}") || return
  rows+=$'\n'"PROPERTY|IP|$value"
  value=$(style::green "${network_facts[dns]}") || return
  rows+=$'\n'"PROPERTY|DNS|$value"
  rows+=$'\n---------|----|-----'
  for entry in "${installer_components[@]}"; do
    IFS='|' read -r component enabled install version_specs <<< "$entry"
    if [[ -n $enabled ]]; then
      if config::get "$enabled"; then
        :
      else
        status=$?
        [[ $status == 1 ]] && continue
        return "$status"
      fi
    fi
    read -r -a versions <<< "$version_specs"
    for spec in "${versions[@]}"; do
      label=${spec%%=*}
      version=${spec#*=}
      if [[ $label == CRI ]]; then
        label=$CRI_COMMAND
      fi
      value=$("$version") || return
      while IFS= read -r line; do
        line=$(style::green "$line") || return
        rows+=$'\n'"VERSION|$label|$line"
      done <<< "$value"
    done
  done
  column -t -s '|' -N CATEGORY,NAME,VALUE <<< "$rows"
}

# ----------------------------------------------------------------
# Print machine info and versions
# ----------------------------------------------------------------
installer::main() {
  local entry component enabled install version_specs status
  log::is_debug && set -x || true
  installer::preprocess || return
  for entry in "${installer_components[@]}"; do
    IFS='|' read -r component enabled install version_specs <<< "$entry"
    # Disabled components still run their installer to perform removal.
    # Keep the call out of an OR-list: Bash would disable errexit in the
    # entire component, including package manager commands.
    "$install"
    status=$?
    (( status == 0 )) || return "$status"
  done
  installer::postprocess || return
  installer::summary || return
  log::is_debug && set +x || true
}
