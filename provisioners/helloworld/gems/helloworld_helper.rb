# frozen_string_literal: true

module HelloworldHelper
  def self.script_path
    File.expand_path("../scripts/provision.sh", __dir__)
  end
end
