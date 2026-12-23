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

  def self.project(files = {})
    constants = files.keys.map do |path|
      match = %r{\Aprovisioners/([^/]+)/provision\.rb\z}.match(path)
      match[1].split("_").map(&:capitalize).join if match
    end.compact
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
    constants.each do |constant|
      Object.send(:remove_const, constant) if Object.const_defined?(constant, false)
    end
  end

  def self.test_bootstrap_without_extensions
    project do |vm, output|
      equal("bento/rockylinux-10", vm.box)
      equal(false, vm.box_check_update)
      equal([["private_network", { ip: "192.168.133.100" }]], vm.networks)
      equal("virtualbox", vm.provider_name)
      equal([2, 2048], [vm.provider_settings.cpus, vm.provider_settings.memory])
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

  def self.test_sorted_entries_paths_and_ruby_timing
    files = {
      "provisioners/zulu.sh" => "exit 99\n",
      "provisioners/bravo/provision.rb" => ruby_extension(
        "Bravo", name: '"metadata-only"',
        body: "raise 'wrong timing' unless config.vm.registrations.map(&:first) == ['shell']\n" \
              "config.vm.provision 'actual-name', type: 'shell', inline: 'stub'\n" \
              "config.vm.provision 'another-name', type: 'shell', inline: 'stub'"
      ),
      "provisioners/bravo/nested.sh" => "exit 99\n",
      "provisioners/alpha.sh" => "exit 99\n",
      "provisioners/ignored.txt" => "ignored",
      "provisioners/ignored.SH" => "ignored"
    }
    project(files) do |vm, output, root|
      equal(%w[shell actual-name another-name alpha zulu], vm.registrations.map(&:first))
      %w[alpha zulu].each do |name|
        equal({ type: "shell", path: File.join(root, "provisioners", "#{name}.sh"),
                run: "never", privileged: false }, vm.registrations.assoc(name).last)
      end
      equal("", output)
      # Repeated Vagrant configuration gets a fresh name registry.
      Kernel.load(File.join(root, "Vagrantfile"))
      equal(%w[shell actual-name another-name alpha zulu], Vagrant.config.vm.registrations.map(&:first))
    end
  end

  def self.test_original_enable_rules_and_fallback_names
    files = {
      "provisioners/disabled/provision.rb" => ruby_extension("Disabled", enabled: "false", name: '"shell"'),
      "provisioners/unset/provision.rb" => "module Unset; @name = 'bad name'; end\n",
      "provisioners/explicit_nil/provision.rb" => ruby_extension("ExplicitNil", enabled: "nil"),
      "provisioners/truthy_zero/provision.rb" => ruby_extension("TruthyZero", enabled: "0", name: "false"),
      "provisioners/truthy_text/provision.rb" => ruby_extension("TruthyText", enabled: '"false"')
    }
    project(files) do |vm|
      equal(%w[shell TruthyText TruthyZero], vm.registrations.map(&:first))
    end
  end

  def self.test_missing_ruby_file_and_dependency_are_skipped
    project(
      "provisioners/missing/placeholder.txt" => "",
      "provisioners/broken/provision.rb" => "require_relative 'absent_dependency'\n",
      "provisioners/zulu.sh" => "exit 99\n"
    ) do |vm, output, root|
      equal(%w[shell zulu], vm.registrations.map(&:first))
      %w[missing broken].each do |name|
        assert(output.include?("Failed to load provisioner #{root}/provisioners/#{name}/provision.rb"))
      end
    end
  end

  def self.test_shell_names_are_validated
    ["bad name", "bad.name", "-bad", "_bad", "", ".hidden"].each do |name|
      raises(DevboxProvisioners::Error, "Invalid provisioner name", "#{name}.sh") do
        project("provisioners/#{name}.sh" => "exit 99\n")
      end
    end
    project("provisioners/Task_1-two.sh" => "exit 99\n") do |vm|
      equal(%w[shell Task_1-two], vm.registrations.map(&:first))
    end
  end

  def self.test_reserved_bootstrap_name
    raises(DevboxProvisioners::Error, '"shell"', "reserved", "/provisioners/shell.sh") do
      project("provisioners/shell.sh" => "exit 99\n")
    end
  end

  def self.test_duplicate_names_report_both_paths
    raises(DevboxProvisioners::Error, "Duplicate", "/provisioners/alpha.sh", "/provisioners/zulu/provision.rb") do
      project(
        "provisioners/alpha.sh" => "exit 99\n",
        "provisioners/zulu/provision.rb" => ruby_extension(
          "Zulu", name: ":metadata", body: "config.vm.provision 'alpha', type: 'shell'"
        )
      )
    end
  end

  def self.test_legacy_metadata_is_not_a_registration
    project("provisioners/old/provision.rb" => ruby_extension("Old", name: '"display name"'),
            "provisioners/new.sh" => "exit 99\n") do |vm|
      equal(%w[shell Old new], vm.registrations.map(&:first))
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
