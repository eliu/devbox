# -*- mode: ruby -*-
# vi: set ft=ruby :


Vagrant.configure("2") do |config|
  config.vm.box = "bento/rockylinux-10"
  config.vm.box_check_update = false
  # https://github.com/dotless-de/vagrant-vbguest/issues/351
  config.vbguest.auto_update = false if Vagrant.has_plugin?("vagrant-vbguest")
  private_ip = ENV.fetch("DEVBOX_IP", "192.168.133.100")
  octets = private_ip.split(".", -1)
  unless octets.size == 4 && octets.all? { |part| /\A(?:0|[1-9][0-9]{0,2})\z/.match?(part) && part.to_i <= 255 }
    raise ArgumentError, "DEVBOX_IP must be an IPv4 address"
  end
  config.vm.network "private_network", ip: private_ip
  config.vm.provider "virtualbox" do |vb|
    # UEFI + NEM hangs during AP startup with more than one vCPU.
    vb.cpus = 1
    vb.memory = 2048
  end

  # Bootstrap step right after `vagrant up`
  config.vm.provision "shell", keep_color: true, env: { "DEVBOX_IP" => private_ip }, inline: <<-SHELL
    #!/usr/bin/env bash
    set -euo pipefail
    source /vagrant/include/devbox.env
    require installer
    installer::main
  SHELL

  # Load provisioners dynamically
  require_relative "lib/provisioners"
  DevboxProvisioners.load(config, root: __dir__)
end
