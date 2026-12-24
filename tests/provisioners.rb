# frozen_string_literal: true

# Run with: ruby tests/provisioners.rb (no Vagrant installation or gems needed).
require "tmpdir"
require "fileutils"
require "stringio"
require_relative "../lib/provisioners"

ENV.delete("DEVBOX_IP")

module Vagrant
  class VM
    attr_accessor :box, :box_check_update
    attr_reader :registrations, :networks, :provider_name, :provider_settings

    def initialize
      @registrations = []
      @networks = []
    end

    def network(name, **options)
      @networks << [name, options]
    end

    def provider(name)
      @provider_name = name
      @provider_settings = Struct.new(:cpus, :memory).new
      yield @provider_settings
    end

    Provisioner = Struct.new(:name)
    def provisioners
      @registrations.map { |name, opts| Provisioner.new(opts[:type] && name.to_sym) }
    end

    def provision(name, **options)
      @registrations << [name, options]
    end
  end

  class << self
    attr_reader :config

    def has_plugin?(_name)
      false
    end

    def configure(version)
      raise "Unexpected Vagrant API version: #{version}" unless version == "2"

      @config = Struct.new(:vm).new(VM.new)
      yield @config
    end
  end
end

module ProvisionerTests
  ROOT = File.expand_path("..", __dir__)
  class Failure < StandardError; end

  def self.assert(condition, message = "Assertion failed")
    raise Failure, message unless condition
  end

  def self.equal(expected, actual)
    assert(expected == actual, "Expected #{expected.inspect}, got #{actual.inspect}")
  end

  def self.raises(type, *fragments)
    begin
      yield
    rescue type => error
      fragments.each { |fragment| assert(error.message.include?(fragment), error.message) }
      return error
    end
    raise Failure, "Expected #{type}"
  end

  def self.ruby_extension(constant, enabled: "true", name: "nil", body: nil)
    body ||= "config.vm.provision #{constant.inspect}, type: 'shell', inline: 'stub'"
    <<~RUBY
      module #{constant}
        @enabled = #{enabled}
        @name = #{name}
        def self.provision(config)
          #{body}
        end
      end
    RUBY
  end

  def self.declared_constants(files)
    files.each_with_object([]) do |(path, content), names|
      next unless path.end_with?(".rb")

      content.scan(/^(?:class|module)\s+([A-Z][A-Za-z0-9_]*)/).flatten.each do |name|
        names << name unless names.include?(name)
      end
    end
  end

  def self.project(files = {})
    constants = declared_constants(files)
    previous_stdout = $stdout
    Dir.mktmpdir("provisioners test [root] ") do |root|
      FileUtils.mkdir_p(File.join(root, "lib"))
      FileUtils.cp(File.join(ROOT, "Vagrantfile"), File.join(root, "Vagrantfile"))
      # Reuse the real loader while giving Vagrantfile its own project root.
      File.write(File.join(root, "lib/provisioners.rb"),
                 "require #{File.join(ROOT, 'lib/provisioners.rb').inspect}\n")
      files.each do |path, content|
        target = File.join(root, path)
        FileUtils.mkdir_p(File.dirname(target))
        File.write(target, content)
      end
      outside = File.join(root, "unrelated working directory")
      FileUtils.mkdir_p(outside)
      output = StringIO.new
      $stdout = output
      Dir.chdir(outside) { Kernel.load(File.join(root, "Vagrantfile")) }
      yield Vagrant.config.vm, output.string, root if block_given?
    end
  ensure
    $stdout = previous_stdout
    constants.reverse_each do |constant|
      Object.send(:remove_const, constant) if Object.const_defined?(constant, false)
    end
  end

  def self.load_repository
    previous_stdout = $stdout
    output = StringIO.new
    $stdout = output
    Kernel.load(File.join(ROOT, "Vagrantfile"))
    [Vagrant.config.vm, output.string]
  ensure
    $stdout = previous_stdout
  end

  def self.test_bootstrap_without_extensions
    project do |vm, output|
      equal("bento/rockylinux-10", vm.box)
      equal(false, vm.box_check_update)
      equal([["private_network", { ip: "192.168.133.100" }]], vm.networks)
      equal("virtualbox", vm.provider_name)
      equal([1, 2048], [vm.provider_settings.cpus, vm.provider_settings.memory])
      equal(["shell"], vm.registrations.map(&:first))
      options = vm.registrations.first.last
      equal(true, options[:keep_color])
      assert(options[:inline].include?("installer::main"))
      assert(!options.key?(:run))
      equal("", output)
    end
  end

  def self.test_private_network_address
    ENV["DEVBOX_IP"] = "10.20.30.8"
    project do |vm|
      equal("10.20.30.8", vm.networks.first.last[:ip])
      equal("10.20.30.8", vm.registrations.first.last[:env]["DEVBOX_IP"])
    end
    ENV["DEVBOX_IP"] = "10.20.30.256"
    raises(ArgumentError, "DEVBOX_IP") { project }
  ensure
    ENV.delete("DEVBOX_IP")
  end

  def self.test_extension_directories_are_loaded_in_order
    files = {
      "provisioners/zulu/provision.rb" => ruby_extension(
        "Zulu", body: "config.vm.provision 'zulu-task', type: 'shell', inline: 'stub'"
      ),
      "provisioners/bravo/provision.rb" => ruby_extension(
        "Bravo", name: '"metadata-only"',
        body: "raise 'wrong timing' unless config.vm.registrations.map(&:first) == ['shell']\n" \
              "config.vm.provision 'actual-name', type: 'shell', inline: 'stub'\n" \
              "config.vm.provision 'another-name', type: 'shell', inline: 'stub'"
      ),
      "provisioners/alpha/provision.sh" => "#!/usr/bin/env bash\nexit 0\n",
      "provisioners/alpha.sh" => "exit 99\n",
      "provisioners/ignored.txt" => "ignored",
      "provisioners/ignored.SH" => "ignored"
    }
    project(files) do |vm, output, root|
      equal(%w[shell alpha actual-name another-name zulu-task], vm.registrations.map(&:first))
      equal("", output)
      # Repeated Vagrant configuration gets a fresh registration list.
      Kernel.load(File.join(root, "Vagrantfile"))
      equal(%w[shell alpha actual-name another-name zulu-task], Vagrant.config.vm.registrations.map(&:first))
    end
  end

  def self.test_shell_entry_is_registered_directly
    files = {
      "provisioners/hello/provision.sh" => "#!/usr/bin/env bash\nexit 0\n"
    }
    project(files) do |vm, output, root|
      script = File.join(root, "provisioners", "hello", "provision.sh")
      equal(%w[shell hello], vm.registrations.map(&:first))
      equal({ type: "shell", path: script, run: "never", privileged: false },
            vm.registrations.assoc("hello").last)
      equal("", output)
    end
  end

  def self.test_ruby_and_shell_entries_can_cooperate
    files = {
      "provisioners/bravo/provision.sh" => "#!/usr/bin/env bash\nexit 0\n",
      "provisioners/bravo/provision.rb" => <<~RUBY
        module Bravo
          @enabled = true

          def self.provision(config)
            config.vm.provision "bravo-up", type: "shell",
                                             path: File.expand_path("provision.sh", __dir__),
                                             args: "up", run: "never", privileged: false
          end
        end
      RUBY
    }
    project(files) do |vm, output, root|
      script = File.join(root, "provisioners", "bravo", "provision.sh")
      equal(%w[shell bravo-up bravo], vm.registrations.map(&:first))
      equal({ type: "shell", path: script, args: "up", run: "never", privileged: false },
            vm.registrations.assoc("bravo-up").last)
      equal({ type: "shell", path: script, run: "never", privileged: false },
            vm.registrations.assoc("bravo").last)
      equal("", output)
    end
  end

  def self.test_ruby_can_claim_the_shell_task_name
    files = {
      "provisioners/custom/provision.sh" => "#!/usr/bin/env bash\nexit 0\n",
      "provisioners/custom/provision.rb" => <<~RUBY
        module Custom
          @enabled = true

          def self.provision(config)
            config.vm.provision "custom", type: "shell",
                                           path: File.expand_path("provision.sh", __dir__),
                                           args: "run", run: "never", privileged: false
          end
        end
      RUBY
    }
    project(files) do |vm, output, root|
      script = File.join(root, "provisioners", "custom", "provision.sh")
      equal(%w[shell custom], vm.registrations.map(&:first))
      equal({ type: "shell", path: script, args: "run", run: "never", privileged: false },
            vm.registrations.assoc("custom").last)
      equal("", output)
    end
  end

  def self.test_shell_entry_remains_when_ruby_is_disabled
    files = {
      "provisioners/quiet/provision.sh" => "#!/usr/bin/env bash\nexit 0\n",
      "provisioners/quiet/provision.rb" => ruby_extension("Quiet", enabled: "false")
    }
    project(files) do |vm, output, root|
      script = File.join(root, "provisioners", "quiet", "provision.sh")
      equal(%w[shell quiet], vm.registrations.map(&:first))
      equal({ type: "shell", path: script, run: "never", privileged: false },
            vm.registrations.assoc("quiet").last)
      equal("", output)
    end
  end

  def self.test_extension_supports_scripts_and_gems
    files = {
      "provisioners/bravo/gems/helper.rb" => <<~RUBY,
        module BravoHelper
          def self.script_path
            File.expand_path("../scripts/task.sh", __dir__)
          end
        end
      RUBY
      "provisioners/bravo/scripts/task.sh" => "#!/usr/bin/env bash\nexit 0\n",
      "provisioners/bravo/provision.rb" => <<~RUBY
        require_relative "gems/helper"

        module Bravo
          @enabled = true

          def self.provision(config)
            config.vm.provision "bravo-task", type: "shell", path: BravoHelper.script_path,
                                             run: "never", privileged: false
          end
        end
      RUBY
    }
    project(files) do |vm, output, root|
      equal(%w[shell bravo-task], vm.registrations.map(&:first))
      equal({ type: "shell", path: File.join(root, "provisioners", "bravo", "scripts", "task.sh"),
              run: "never", privileged: false }, vm.registrations.assoc("bravo-task").last)
      equal("", output)
    end
  end

  def self.test_enable_rules_and_metadata_fallback
    files = {
      "provisioners/disabled/provision.rb" => ruby_extension("Disabled", enabled: "false", name: '"shell"'),
      "provisioners/unset/provision.rb" => "module Unset; @name = 'bad name'; end\n",
      "provisioners/explicit_nil/provision.rb" => ruby_extension("ExplicitNil", enabled: "nil"),
      "provisioners/truthy_zero/provision.rb" => ruby_extension("TruthyZero", enabled: "0", name: "false"),
      "provisioners/truthy_text/provision.rb" => ruby_extension("TruthyText", enabled: '"false"'),
      "provisioners/old/provision.rb" => ruby_extension("Old", name: '"display name"')
    }
    project(files) do |vm, output|
      equal(%w[shell Old TruthyText TruthyZero], vm.registrations.map(&:first))
      equal("", output)
    end
  end

  def self.test_missing_entry_and_dependency_are_skipped
    project(
      "provisioners/missing/placeholder.txt" => "",
      "provisioners/broken/provision.rb" => "require_relative 'absent_dependency'\n",
      "provisioners/zulu/provision.rb" => ruby_extension(
        "Zulu", body: "config.vm.provision 'zulu', type: 'shell', inline: 'stub'"
      ),
      "provisioners/ignored.sh" => "exit 99\n"
    ) do |vm, output, root|
      equal(%w[shell zulu], vm.registrations.map(&:first))
      %w[missing broken].each do |name|
        assert(output.include?("Failed to load provisioner #{root}/provisioners/#{name}/provision.rb"))
      end
    end
  end

  def self.test_ruby_class_method_diagnostics
    raises(DevboxProvisioners::Error, "/provisioners/instance_only/provision.rb", "self.provision(config)") do
      project("provisioners/instance_only/provision.rb" => <<~RUBY)
        class InstanceOnly
          @enabled = true
          def provision(config); end
        end
      RUBY
    end
    raises(DevboxProvisioners::Error, "/provisioners/wrong_arity/provision.rb", "WrongArity.provision(config)", "ArgumentError") do
      project("provisioners/wrong_arity/provision.rb" => <<~RUBY)
        module WrongArity
          @enabled = true
          def self.provision; end
        end
      RUBY
    end
    raises(DevboxProvisioners::Error, "/provisioners/failed/provision.rb", "Failed.provision(config)", "original failure") do
      project("provisioners/failed/provision.rb" => ruby_extension("Failed", body: "raise 'original failure'"))
    end
    raises(DevboxProvisioners::Error, "/provisioners/undefined/provision.rb", "expected Undefined") do
      project("provisioners/undefined/provision.rb" => "# Expected module is absent.\n")
    end
  end

  def self.test_repository_example_extension
    vm, output = load_repository
    equal(%w[shell example helloworld], vm.registrations.map(&:first))
    script = File.join(ROOT, "provisioners", "example", "provision.sh")
    equal({ type: "shell", path: script, run: "never", privileged: false },
          vm.registrations.assoc("example").last)
    assert(File.read(script).include?('Name="example"'))
    assert(File.file?(File.join(ROOT, "provisioners", "example", "README.md")))
    equal("", output)
  ensure
    %i[Helloworld].each do |constant|
      Object.send(:remove_const, constant) if Object.const_defined?(constant, false)
    end
  end

  def self.run
    tests = singleton_methods.grep(/^test_/).sort
    failures = []
    tests.each do |test|
      send(test)
      puts "PASS #{test}"
    rescue StandardError => error
      failures << test
      warn "FAIL #{test}: #{error.class}: #{error.message}\n#{error.backtrace.first(5).join("\n")}"
    end
    puts "#{tests.length} tests, #{failures.length} failures"
    exit(failures.empty? ? 0 : 1)
  end
end

ProvisionerTests.run
