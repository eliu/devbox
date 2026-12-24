# example 置备器

`provisioners/example/` 是自定义置备器的编写样例。该任务默认不会随 `vagrant up` 执行，需要显式运行：

```bash
vagrant provision --provision-with example
```

## 目录结构

```text
provisioners/example/
├── provision.rb          # 固定入口
├── scripts/
│   └── provision.sh      # 虚拟机内执行的 Shell 脚本
├── gems/
│   └── example_helper.rb # 宿主机 Ruby 辅助模块
└── README.md
```

## 编写步骤

1. 将 `example/` 复制为 `provisioners/<name>/`，或在仓库根目录运行 `bash scripts/mkext.sh --name <name>`（Windows PowerShell 使用 `.\scripts\mkext.ps1 -Name <name>`）生成标准骨架。加载器会把下划线分隔的目录名转换为 Ruby 常量名，例如 `my_tasks` 对应 `MyTasks`。
2. 修改 `provision.rb` 中的类名、`@name`、`@enabled` 和 `self.provision(config)`。通过 `config.vm.provision` 的第一个参数注册命令名；按需任务设置 `run: "never"`。
3. 将虚拟机内执行的 Shell 脚本放在 `scripts/`，可参考 `scripts/provision.sh`。脚本中的 `Name` 保存扩展名，应与扩展目录名及 `provision.rb` 的 `@name` 一致；需要公共能力时先执行 `source /vagrant/include/devbox.env`，再通过 `require` 导入模块。
4. 将宿主机 Ruby 辅助模块放在 `gems/`，并在 `provision.rb` 中使用 `require_relative` 显式加载。引用脚本时基于 `__dir__` 计算绝对路径，不要依赖当前工作目录。
5. 运行 `vagrant provision --provision-with <命令名>` 验证任务。不要把单文件 `.sh` 直接放在 `provisioners/` 根目录。
