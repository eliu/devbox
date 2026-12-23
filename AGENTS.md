# devbox 项目约定

## Bash 组件引用

- 保留 `include/devbox.env` 中的 `require` 函数。项目内所有自定义 Bash 组件及其依赖必须统一通过 `require` 加载，禁止用 `source` 或 `.` 直接引入组件文件。
- 模块名使用相对于 `lib/` 的路径，省略 `.sh` 或 `/init.sh`。例如，`require logging` 加载 `lib/logging.sh`，`require components/network` 加载 `lib/components/network/init.sh`。
- 独立置备脚本若尚未初始化运行环境，先执行 `source /vagrant/include/devbox.env`，再用 `require` 引用组件。组件加载失败时应停止当前操作并向调用方返回错误。
