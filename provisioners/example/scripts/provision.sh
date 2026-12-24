#!/usr/bin/env bash
set -euo pipefail

Name="example"

source /vagrant/include/devbox.env
require logging

log::info "Hello from ${Name} extension!"
