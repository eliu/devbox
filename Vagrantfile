# -*- mode: ruby -*-
# vi: set ft=ruby :


Vagrant.configure("2") do |config|
  config.vm.box = "bento/rockylinux-10"
  config.vm.box_check_update = false
  # https://github.com/dotless-de/vagrant-vbguest/issues/351
  config.vbguest.auto_update = false if Vagrant.has_plugin?("vagrant-vbguest")
  config.vm.network "private_network", ip: "192.168.133.100"
  config.vm.provider "virtualbox" do |vb|
    vb.cpus = 2
    vb.memory = 2048
  end

  # Bootstrap step right after `vagrant up`
  config.vm.provision "shell", keep_color: true, inline: <<-SHELL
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
