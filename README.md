# 本地开发环境 (devbox)

这是一个可以在本地快速启动用于本地开发的虚拟机模板，可提供容器化环境、Java后端和前端编译工具等。开发人员可以得到一个与服务器环境一致的本地开发环境。

项目具有以下特点：

1. 一致性体验：本地开发环境与生产环境一致，避免因环境差异导致的开发问题。
2. 国内加速器：预配置 DNS 以及国内仓库和软件源。


## 先决条件

本项目基于 Vagrant 和 VirtualBox 搭建，所以开发人员还是需要一些少量的软件安装工作。

- Vagrant： [Vagrant | HashiCorp Developer](https://developer.hashicorp.com/vagrant)
- VirtualBox：[Downloads – Oracle VM VirtualBox](https://www.virtualbox.org/wiki/Downloads)


## 预装软件清单

开发环境启动后会安装如下软件到虚拟机中：

| 软件/系统        | 默认版本              | 备注                                             |
| ---------------- | --------------------- | ------------------------------------------------ |
| Vagrant Box 镜像 | `bento/rockylinux-10` | 基础镜像，提供 Rocky Linux 10 操作系统            |
| OpenJDK          | 21                    |                                                  |
| Apache Maven     | 3.9.12                |                                                  |
| Git              | 2.47.3                | 版本控制                                         |
| CRI              | N/A                   | 容器运行时: docker 或者 podman                   |
| Compose          | N/A                   | 容器编排工具：docker compose 或者 podman compose |
| Node.js          | 24.1.0                | 前端工具                                         |

## 配置选项

在 `config.properties` 中选择要安装的软件。下表中的开关默认关闭，基础环境准备仍会执行。

> 安装开关只接受小写 `true`（安装）或 `false`（卸载）。请保留默认文件中的所有开关。缺少开关或填写非法值时，置备会在安装前停止。
>
> Node.js 和 Maven 只会卸载与当前配置匹配、带有 devbox 管理标记的安装目录。旧版本或手工安装的目录会保留。关闭主机名配置时只清理 devbox 新增且有标记的 hosts 记录。

| 选项                         | 类型   | 含义                                            | 默认值      |
| ---------------------------- | ------ | ----------------------------------------------- | ----------- |
| logging.level                | 字符串 | 日志级别，可选值有`info`, `verbose` ,`debug`    | info        |
| setup.host.enabled           | 布尔   | 是否配置主机名称                                | false       |
| setup.host.name              | 字符串 | 主机名称                                        | example.com |
| installer.git.enabled        | 布尔   | 是否安装 `Git`                                  | false       |
| installer.openjdk.enabled    | 布尔   | 是否安装 `Open JDK`                             | false       |
| installer.epel.enabled       | 布尔   | 是否安装 `EPEL`                                 | false       |
| installer.maven.enabled      | 布尔   | 是否安装 `Apache Maven`                         | false       |
| installer.npm.enabled   | 布尔   | 是否安装 Node.js | false       |
| installer.container.enabled  | 布尔   | 是否安装容器运行时                              | false       |
| installer.container.runtime | 字符串 | 容器运行时：podman 或者 docker                  | docker      |

以上选项既可以在一键启动命令 `vagrant up` 之前配置，也可以在其执行之后配置。在调整完之后，运行 `vagrant provision` 命令以生效配置。

### 网络和版本兼容

虚拟机默认私网地址为 `192.168.133.100`。如与现有网段冲突，在宿主机为当前项目设置 `DEVBOX_IP`，例如在 Bash 中执行 `export DEVBOX_IP=10.20.30.8`。请选择虚拟化环境允许且未占用的 IPv4 地址，并在后续 Vagrant 命令中保留同一设置。已有虚拟机更改地址后请执行 `vagrant reload --provision`，仅运行置备不会重新配置虚拟网卡。

Node.js 安装器按虚拟机内的 `x86_64` 或 `aarch64` 选择对应发行包。这项适配不保证基础镜像和虚拟化软件支持所有宿主机。已有 Node.js 或 Maven 命令的版本与配置不同时，置备会提示差异并保留当前安装。要更换受管版本，先保留原版本号并关闭对应开关，运行置备卸载，再设置新版本、打开开关并重新置备。外部安装由原安装工具管理。

## 一键启动

启动命令很简单，按照 Vagrant 官方建议，只需要执行 `vagrant up` 即可一键启动，命令如下：

```bash
$ vagrant up
```

> 提示：初次运行时由于开发人员本地还未下载任何 Vagrant 基础镜像文件，因此初次运行时会花费更多的时间来下载基础镜像。此处暂无国内环境下的提速方法，所以此时体验不佳。但随后的初始化过程由于使用了国内加速镜像站，速度上会有保障。

安装过程中会输出日志，最后会输出所有已安装成功的软件版本清单。在所有配置项均启用的时候，日志内容大致如下：

```shell
default: Running provisioner: shell...
default: Running: inline script
default: installer.container.enabled  =  true
default: installer.container.runtime  =  docker
default: installer.epel.enabled       =  false
default: installer.git.enabled        =  true
default: installer.maven.enabled      =  true
default: installer.maven.version      =  3.9.12
default: installer.npm.enabled        =  true
default: installer.npm.version        =  24.1.0
default: installer.openjdk.enabled    =  true
default: installer.openjdk.version    =  21
default: logging.level                =  verbose
default: setup.host.enabled           =  false
default: setup.host.name              =  example.com
default: VERBOSE: (13) properties already cached.
default: [INFO] Installing node and npm...
default: VERBOSE: Downloading https://mirrors.aliyun.com/nodejs-release/v24.1.0/node-v24.1.0-linux-x64.tar.xz
default: VERBOSE: Extracting files to /opt...
default: VERBOSE: Setting up environment for PATH...
default: [INFO] Accelerating npm registry...
default: VERBOSE: Gathering facts for networks...
default: dns  =  114.114.114.114,8.8.8.8,0.187.2.4,192.168.3.1,fd17:625c:f037:2::3
default: ip   =  192.168.133.100
default: VERBOSE: Installation complete! Wrap it up...
default: CATEGORY   NAME     VALUE
default: ---------  ----     -----
default: PROPERTY   OS       Rocky Linux release 10.0 (Red Quartz)
default: PROPERTY   IP       192.168.133.100
default: PROPERTY   DNS      114.114.114.114,8.8.8.8,0.187.2.4,192.168.3.1,fd17:625c:f037:2::3
default: ---------  ----     -----
default: VERSION    GIT      2.47.3
default: VERSION    OPENJDK  21.0.9
default: VERSION    MAVEN    3.9.12
default: VERSION    PIP3     23.3.2
default: VERSION    docker   29.1.3
default: VERSION    NODE     v24.1.0
default: VERSION    NPM      11.3.0
```

## 置备器

先执行 `vagrant up` 启动虚拟机。所有自定义置备任务均以 Ruby 扩展的形式放在 `provisioners/<name>/` 下，入口固定为 `provision.rb`；不再支持直接放在 `provisioners/` 根目录的单文件 `.sh` 置备器。

### 扩展目录

```text
provisioners/<name>/
├── provision.rb          # 必需，固定入口
├── scripts/              # 可选，虚拟机内执行的 Shell 脚本
│   └── provision.sh
├── gems/                 # 可选，宿主机 Ruby 辅助模块
│   └── helper.rb
└── config/               # 可选，扩展自己的配置或数据
```

- 加载器只扫描 `provisioners/` 的直属可见目录，并按目录名排序加载。目录名按下划线分段并首字母大写后得到 Ruby 常量名，例如 `my_tasks` 对应 `MyTasks`。
- `provision.rb` 定义该常量，并提供类方法 `self.provision(config)`。`@enabled` 为真时才调用；`@name` 只是元数据，任务名由 `config.vm.provision` 的第一个参数决定。
- 扩展名同时用于目录名、`provision.rb` 的 `@name` 和 `scripts/provision.sh` 中的 `Name` 变量，三者必须保持一致。
- 宿主机 Ruby 辅助模块放在 `gems/`，由 `provision.rb` 使用 `require_relative` 显式加载。
- 虚拟机内执行的脚本放在 `scripts/`，由 `provision.rb` 通过 `config.vm.provision` 的 `path` 注册。请基于 `__dir__` 或 `File.expand_path` 生成路径，不要依赖当前工作目录。
- Shell 脚本在独立会话中执行，不继承引导脚本的函数。需要公共能力时，先执行 `source /vagrant/include/devbox.env`，再用 `require` 导入模块。
- 按需任务应设置 `run: "never"`，否则 `vagrant up` 或 `vagrant provision` 时也会运行。Ruby 扩展会直接在宿主机执行，请只使用可信代码。

### 创建扩展

在项目根目录运行对应平台的生成脚本：

```bash
bash scripts/mkext.sh --name my_tasks
```

```powershell
.\scripts\mkext.ps1 -Name my_tasks
```

名称只能包含英文字母、数字和下划线，并且必须以字母开头，不能有连续或末尾下划线。脚本会创建 `provisioners/<name>/`、`provision.rb`、`scripts/provision.sh` 和 `gems/<name>_helper.rb`，并把名称写入目录名、`@name` 和 `Name`；目标目录已存在时不会覆盖。

完整样例位于 [`provisioners/example/`](provisioners/example/README.md)。加载样例后会注册 `example` 任务，可通过下面的命令运行：

```sh
vagrant provision --provision-with example
```

编写新扩展时，复制 `example/`，按样例中的步骤修改目录名、Ruby 常量名和 `provision.rb` 即可，无需修改 `Vagrantfile`。

## 维护与测试

常驻软件的安装顺序和版本摘要由 `lib/installer.sh` 中的 `installer_components` 决定。每项依次声明组件目录、开关键、安装函数和一个或多个版本查询函数。安装函数在开关关闭时也会被调用，只有明确返回关闭状态才可进入卸载分支。新增开关时请同步更新 `config.properties`、`lib/config.sh` 的必填开关和相关用例。

在项目根目录执行以下离线测试。使用 Bash 5、GNU 命令行工具和 Ruby 3。测试使用临时目录和模拟命令，不会启动虚拟机。

```bash
set -e
ruby -c Vagrantfile
ruby tests/provisioners.rb
for suite in tests/*.sh; do bash "$suite"; done
```

发布前请在一次性虚拟机上验证首次启动、重复置备、按名运行扩展任务（包括 `example` 样例），并确认关闭开关后用户自行安装的 Node.js、Maven 目录仍保留。

## License

[Apache-2.0](LICENSE)

