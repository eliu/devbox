# frozen_string_literal: true

require_relative "gems/example_helper"

class Example
  @name = "example"
  @enabled = true

  def self.provision(config)
    config.vm.provision @name,
                        type: "shell",
                        path: ExampleHelper.script_path,
                        run: "never",
                        privileged: false
  end
end
