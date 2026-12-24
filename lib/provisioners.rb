# frozen_string_literal: true

module DevboxProvisioners
  class Error < StandardError; end

  def self.load(config, root:)
    directory = File.join(File.expand_path(root), "provisioners")
    return unless File.directory?(directory)

    Dir.children(directory).sort.each do |entry|
      path = File.join(directory, entry)
      next unless File.directory?(path) && !entry.start_with?(".")

      load_ruby(config, path)
    end
  end

  def self.load_ruby(config, directory)
    source = File.join(directory, "provision.rb")
    require source
    module_name = File.basename(directory).split("_").map(&:capitalize).join
    begin
      provisioner = Object.const_get(module_name)
    rescue NameError => error
      raise Error, "#{source}: expected #{module_name} to be defined (#{error.message})"
    end

    return unless provisioner.instance_variable_get(:@enabled)

    unless provisioner.respond_to?(:provision)
      raise Error, "#{source}: #{module_name} must define the class method self.provision(config)"
    end

    # Ruby extensions keep control of their registrations and run during configuration.
    begin
      provisioner.provision(config)
    rescue StandardError => error
      raise Error, "#{source}: #{module_name}.provision(config) failed: #{error.class}: #{error.message}"
    end
  rescue LoadError => error
    puts "Failed to load provisioner #{source}: #{error.message}"
  end

  private_class_method :load_ruby
end
