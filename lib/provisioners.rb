# frozen_string_literal: true

module DevboxProvisioners
  class Error < StandardError; end

  def self.load(config, root:)
    directory = File.join(File.expand_path(root), "provisioners")
    return unless File.directory?(directory)

    names = {}
    Dir.children(directory).sort.each do |entry|
      path = File.join(directory, entry)
      next unless File.directory?(path) && !entry.start_with?(".")

      load_directory(config, path, names)
    end
  end

  def self.load_directory(config, directory, names)
    ruby_source = File.join(directory, "provision.rb")
    shell_source = File.join(directory, "provision.sh")
    has_ruby = File.file?(ruby_source)
    has_shell = File.file?(shell_source)

    if !has_ruby && !has_shell
      puts "Failed to load provisioner #{ruby_source}: missing provision.rb or provision.sh"
      return
    end

    before = config.vm.provisioners.length
    load_ruby(config, directory) if has_ruby
    ruby_names = config.vm.provisioners.drop(before).map { |item| item.name.to_s }.reject(&:empty?)
    ruby_names.each { |name| register_name(name, ruby_source, names) }

    return unless has_shell

    name = File.basename(directory)
    return if ruby_names.include?(name)

    register_name(name, shell_source, names)
    config.vm.provision name,
                        type: "shell",
                        path: shell_source,
                        run: "never",
                        privileged: false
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
    if names.key?(name)
      raise Error, "Duplicate provisioner name #{name.inspect}: #{names.fetch(name)} and #{source}"
    end

    names[name] = source
  end

  private_class_method :load_directory, :load_ruby, :register_name
end
