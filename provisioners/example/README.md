# example 置备器

`provisioners/example/` 是 Shell 扩展的编写样例。目录根部的 `provision.sh` 会由加载器直接注册为按需任务 `example`，无需 Ruby 包装，也不会随 `vagrant up` 自动运行：

```bash
vagrant provision --provision-with example
```

## 目录结构

```text
provisioners/example/
├── provision.sh          # Shell 入口，自动注册为 example 任务
└── README.md
```

## 编写步骤

1. 将 `example/` 复制为 `provisioners/<name>/`，或在仓库根目录运行 `bash scripts/mkext.sh --name <name>`（Windows PowerShell 使用 `.\scripts\mkext.ps1 -Name <name>`）生成标准骨架。
2. 修改 `provision.sh` 中的 `Name`，使其与扩展目录名一致。脚本在虚拟机内独立执行，需要公共能力时先执行 `source /vagrant/include/devbox.env`，再通过 `require` 导入模块。
3. 仅需宿主机侧 Vagrant 配置或需要注册多个任务时，再在同一目录增加 `provision.rb`。它定义与目录名对应的 Ruby 类（`my_tasks` 对应 `MyTasks`），通过 `self.provision(config)` 注册任务。
4. Ruby 代码可以直接操作 `config.vm.provision`，也可以引用同目录的 `provision.sh` 并用 `File.expand_path("provision.sh", __dir__)` 生成绝对路径。若 Ruby 注册了与目录同名的任务，加载器会使用 Ruby 的注册；否则会把 `provision.sh` 直接注册为同名任务。
5. 宿主机 Ruby 辅助模块放在 `gems/`，在 `provision.rb` 中使用 `require_relative` 显式加载。扩展专用配置放在同一目录的 `config/` 中。
6. 运行 `vagrant provision --provision-with <命令名>` 验证任务。不要把单文件 `.sh` 直接放在 `provisioners/` 根目录。

仅使用 Ruby 的完整样例位于 [`provisioners/helloworld/`](../helloworld/)。
