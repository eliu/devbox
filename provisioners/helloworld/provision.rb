# frozen_string_literal: true

require_relative "gems/helloworld_helper"

class Helloworld
  @name = "helloworld"
  @enabled = true

  def self.provision(config)
    config.vm.provision @name,
                        type: "shell",
                        path: HelloworldHelper.script_path,
                        run: "never",
                        privileged: false
  end
end
