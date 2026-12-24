# devbox 项目约定

本文件约束在本仓库中新增或修改文件、模块、置备器、配置和测试。需求超出既有机制时，先确认应落在哪一层，不要建立平行实现。

## 1. 文件模块化与 `require`

- `include/devbox.env` 是唯一的 Bash 引导入口和 `require` 实现，必须保留。除它内部按路径加载模块外，项目内所有自定义 Bash 组件及其依赖必须统一通过 `require` 导入；禁止在组件中用 `source` 或 `.` 直接引入组件文件。
- 独立置备脚本或其他未继承启动环境的 Bash 入口，若尚未初始化运行环境，必须先执行 `source /vagrant/include/devbox.env`，再用 `require` 导入所需模块。不要依赖当前工作目录或调用方已经加载的函数。
- 模块名相对于 `lib/` 书写，省略 `.sh` 或 `/init.sh`：
  - 通用模块放在 `lib/<module>.sh`，使用 `require <module>`，例如 `require logging`。
  - 功能组件放在 `lib/components/<component>/init.sh`，使用 `require components/<component>`，例如 `require components/network`；组件专用的模板、配置和数据文件与组件放在同一目录。
  - 禁止在 `require` 中写绝对路径、`/vagrant/lib/...`、`.sh`、`/init.sh` 或 `source` 语义的路径。
- 按需加载且依赖自洽：调用方只导入自己直接使用的模块；每个模块在文件顶部用 `require` 声明自己的直接依赖，不依赖调用方的加载顺序，也不依赖其他模块的传递导入。功能入口不得无条件加载无关组件。
- 每个文件只承担一项职责。模块函数使用 `<module>::<function>` 或 `<component>::<function>` 命名，避免污染公共命名空间；确实需要跨模块共享的全局变量必须注释说明原因。
- 模块顶层只做依赖声明、定义和必要的初始化，不执行安装、卸载、修改系统文件等有副作用的操作。模块加载或初始化失败时必须停止当前操作并向上返回错误，调用方不得吞掉错误后继续执行。

## 2. 自定义 Provisioner 扩展机制

- 所有自定义置备任务都必须实现为 `provisioners/<name>/` 下的扩展，加载器由 `Vagrantfile` 调用 `lib/provisioners.rb` 中的 `DevboxProvisioners.load` 发现并注册。不再支持直接放在 `provisioners/` 根目录的单文件 `.sh` 置备器，不得恢复该机制或把任务硬编码进 `Vagrantfile`、`lib/installer.sh`。
- 扩展目录约定：
  - 每个扩展目录至少包含 `provision.rb` 或 `provision.sh` 之一。两者都是可选入口，既可以单独使用，也可以放在同一扩展目录中协作。
  - `provision.sh` 是 Shell 入口。加载器会把它直接注册为以目录名 `<name>` 命名的按需 Shell 任务，默认设置 `run: "never"` 和 `privileged: false`，并基于扩展目录生成绝对 `path`。脚本中的 `Name` 变量应与目录名一致。
  - `provision.rb` 是 Ruby 入口。目录名按下划线分段并首字母大写映射为 Ruby 常量名，例如 `my_tasks` 对应 `MyTasks`；其中的 `@name` 应与目录名一致。
  - 同一目录同时存在两个入口时先加载 Ruby。Ruby 可以注册额外任务，也可以基于 `__dir__` / `File.expand_path` 引用同目录的 `provision.sh` 并以自定义名称、参数或权限注册。若 Ruby 已注册与目录同名的任务，加载器不再重复注册该 Shell 入口；否则加载器补充名为 `<name>` 的直接 Shell 任务。
  - `scripts/` 可选，用于存放不由加载器自动注册的辅助 Shell 脚本。Ruby 引用这些脚本时必须基于 `__dir__` / `File.expand_path` 提供绝对 `path`，不得依赖当前工作目录。
  - `gems/` 存放扩展在宿主机使用的 Ruby 辅助模块。`provision.rb` 必须使用 `require_relative` 显式加载自己直接依赖的模块，不得依赖全局 `$LOAD_PATH` 或调用方预先加载。
  - 扩展专用的配置和数据文件应与入口放在同一扩展目录中，不放在仓库根目录或其他扩展目录。
  - 新增扩展可运行 `scripts/mkext.sh --name <name>` 或 `scripts/mkext.ps1 -Name <name>` 生成直接 Shell 入口骨架。两个生成脚本必须保持等价输出，校验名称合法性，并在目标目录已存在时拒绝覆盖。
- `provision.rb` 契约：
  - 定义与目录名映射一致的 Ruby 类或模块，并提供类方法 `self.provision(config)`。只有 `@enabled` 为 Ruby 真值时才调用；应使用布尔值 `true`/`false`，不要用字符串表示开关。该开关只控制 Ruby 入口，不影响同目录直接注册的 Shell 入口。
  - `@name` 仅是元数据。实际任务名由 `config.vm.provision` 的第一个参数决定，一个扩展可以注册多个任务。
  - 按需任务应显式设置 `run: "never"`；执行时机、权限和依赖由扩展自行声明。Ruby 扩展在宿主机加载并直接操作 Vagrant `config`，只允许运行可信代码，不要假定虚拟机内的文件或服务已经存在。
- `provision.sh` 契约：
  - 作为独立 Shell 入口时直接由加载器注册，不依赖 `provision.rb`；与 Ruby 入口共存时仍可被 Ruby 以其他任务名注册。
  - 在虚拟机内独立运行，需要公共能力时必须遵守第 1 节：先加载 `/vagrant/include/devbox.env`，再 `require` 所需模块。
- 加载器只扫描 `provisioners/` 的直属可见目录；普通文件和隐藏目录应被忽略。`provisioners/example/` 是标准 Shell 样例，`provisioners/helloworld/` 是仅 Ruby 入口样例，`scripts/mkext.*` 是标准生成入口；变更扩展契约时必须同步更新 `lib/provisioners.rb`、`tests/provisioners.rb`、`scripts/mkext.sh`、`scripts/mkext.ps1`、`tests/mkext.sh`、`provisioners/example/README.md` 和主 `README.md`。

## 3. 项目架构与语言边界

- 运行环境是 Vagrant + VirtualBox 驱动的本地 Rocky Linux 10 虚拟机，基础镜像为 `bento/rockylinux-10`；仓库通过 `/vagrant` 挂载到虚拟机，默认私网地址为 `192.168.133.100`，可通过 `DEVBOX_IP` 覆盖。
- 分层与语言：
  - 宿主机编排层使用 Ruby/Vagrant DSL。`Vagrantfile` 负责虚拟机、网络、VirtualBox 资源、引导步骤和加载扩展；`lib/provisioners.rb` 负责宿主机侧的扩展发现、校验和任务注册。
  - 虚拟机引导与核心库使用 Bash 5 和 Rocky Linux 的 GNU 工具。`include/devbox.env` 初始化模块加载器、配置和日志环境；`lib/*.sh` 提供配置、日志、环境、仓库、用户和受管安装等公共能力；`lib/components/<component>/init.sh` 实现组件的安装、卸载和版本查询；`lib/installer.sh` 按 `installer_components` 的顺序编排预处理、组件执行、后处理和版本摘要。
  - 自定义置备扩展可以由 Ruby 宿主机入口、Shell 入口或两者组成。Ruby 用于 Vagrant 配置和宿主侧编排，Bash 用于虚拟机内配置与安装；两者既能独立成为入口，也可在同一个扩展中协作。
  - 仓库根目录的 `scripts/` 存放宿主机开发工具 `mkext.sh` 和 `mkext.ps1`，不是虚拟机内的置备组件；它们不得依赖客户机路径或通过 `/vagrant/include/devbox.env` 加载。
  - `config.properties` 是受校验的配置数据，由 Bash 的 `config` 模块解析，不是可执行脚本。离线测试使用 Ruby 3 与 Bash 5/GNU 工具，不得为测试引入真实虚拟机和外部网络依赖。
- 启动链路为：`Vagrantfile` 引导脚本 -> `source /vagrant/include/devbox.env` -> `require installer` -> `installer::main` -> `installer_components` 中的组件 -> 摘要输出。自定义置备任务由 `Vagrantfile` 在引导步骤之后动态注册。

## 4. 功能作用域与改动边界

- 本项目用于快速创建国内网络环境下、可重复置备的本地开发虚拟机，使开发环境与服务器环境保持一致；它不是生产环境部署工具、应用发布工具或通用 Linux 配置管理系统。
- 负责的范围：
  - Vagrant 虚拟机、VirtualBox 资源、私网地址、宿主机名映射和基础环境初始化。
  - 语言环境、时区、PATH、DNS、hosts、软件源和缓存加速，以及始终安装的 Python pip 基础能力。
  - 通过 `config.properties` 选择的 EPEL、Git、OpenJDK、Maven、Node.js/npm、Docker、Podman 及对应 Compose 能力的安装、卸载和版本清单。
  - 对 devbox 管理的 Node.js/Maven 目录进行带标记的安全卸载，并提供 `provisioners/` 作为按需任务的扩展点。
- 不负责的范围：生产部署、CI/CD 流水线、业务应用生命周期管理、数据库/中间件部署、虚拟机之外的主机软件安装，以及清理非 devbox 管理的用户数据。
- 改动边界：
  - 所有 `*.enabled` 开关只接受小写 `true`/`false`，可选软件默认关闭；即使全部关闭，基础环境准备仍要执行。不得删除或绕过 `config.properties` 的必填开关校验。
  - 新增可长期维护的软件能力应落在 `lib/components/<component>/` 并接入 `installer_components`；有配置开关时同步更新 `config.properties`、`lib/config.sh` 的必填开关、测试和 `README.md`。一次性的项目或团队任务应写入 `provisioners/`，不要扩展核心安装器。
  - 安装、卸载和配置操作必须幂等并可重复置备，失败必须向调用方传播。关闭开关时必须按当前设计清理对应资源，但不得删除没有匹配 devbox 标记的 Node.js/Maven 目录，也不得删除不属于 devbox 的 hosts 记录。
  - 不得在文档或代码之外引入未说明的目录约定、加载方式或运行依赖；扩展或改变既有契约时，同步更新本节、`README.md` 和相关测试。
