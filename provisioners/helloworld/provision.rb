# frozen_string_literal: true

class Helloworld
  @name = "helloworld"
  @enabled = true

  def self.provision(config)
    config.vm.provision @name,
                        type: "shell",
                        inline: <<~SHELL,
                          #!/usr/bin/env bash
                          set -euo pipefail
                          source /vagrant/include/devbox.env
                          require logging
                          log::info "Hello from helloworld extension!"
                        SHELL
                        run: "never",
                        privileged: false
  end
end
