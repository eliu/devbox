# frozen_string_literal: true

module DevboxProvisioners
  class Error < StandardError; end

  NAME_PATTERN = /\A[A-Za-z0-9][A-Za-z0-9_-]*\z/

  def self.load(config, root:)
    directory = File.join(File.expand_path(root), "provisioners")
    return unless File.directory?(directory)

    # Preserve the ordering and registration semantics of legacy extensions.
    entries = Dir.children(directory).sort.map { |entry| File.join(directory, entry) }
    names = {}
    entries.each do |path|
      next unless File.directory?(path) && !File.basename(path).start_with?(".")
      previous = config.vm.provisioners.length
      load_ruby(config, path)
      # @name was only metadata. A Ruby extension can register several names.
      config.vm.provisioners.drop(previous).each do |item|
        names[item.name.to_s] = File.join(path, "provision.rb") if item.name
      end
    end

    entries.each do |path|
      next unless File.file?(path) && path.end_with?(".sh")
      name = File.basename(path, ".sh")
      register_name(name, path, names)
      config.vm.provision name, type: "shell", path: path,
                                run: "never", privileged: false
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

  def self.register_name(name, source, names)
    unless NAME_PATTERN.match(name)
      raise Error, "Invalid provisioner name #{name.inspect} in #{source}; " \
                   "use letters, digits, underscores or hyphens, starting with a letter or digit"
    end
    if name == "shell"
      raise Error, "Provisioner name \"shell\" is reserved for bootstrap: #{source}"
    end
    if names.key?(name)
      raise Error, "Duplicate provisioner name #{name.inspect}: #{names.fetch(name)} and #{source}"
    end

    names[name] = source
  end

  private_class_method :load_ruby, :register_name
end
