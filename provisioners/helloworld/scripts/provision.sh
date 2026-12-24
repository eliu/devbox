#!/usr/bin/env bash
set -euo pipefail

Name="helloworld"

source /vagrant/include/devbox.env
require logging

log::info "Hello from ${Name} extension!"
