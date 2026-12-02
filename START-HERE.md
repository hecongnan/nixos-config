# 我的 NixOS 配置仓库

更新于 2026-10-16。本仓库保存系统配置、声明的软件和固定配置模板。
个人资料、可写应用设置和凭据需要单独加密备份；目前尚未部署完整备份与恢复演练。

## 当前系统

两台设备的硬件和引导配置分别存放在 Git 忽略的 `hosts/aurora/local/` 与 `hosts/laptop/local/`。[多主机维护](docs/multi-host.md)列出恢复文件和模板。

- 主机入口：`nixosConfigurations.aurora`，用户名 aurora，UID/GID 1000。
- 引导器：UEFI GRUB，5 秒菜单，最多 3 个引导代际；主机覆盖了公共模块中的 systemd-boot 设置。
- Windows 菜单使用 `hosts/aurora/local/boot.nix` 记录的 ESP 标识和实际 EFI 启动文件。
- 桌面：补丁版 Niri、DMS、Dank Greeter、Fcitx5/Rime、PipeWire、FlClash 和 computer-use。
- Docker/docker-compose 在 `modules/nixos/docker.nix` 启用，aurora 属于 docker 组。
- 课堂视频的地址、接口和端口见 [课堂配置](hosts/aurora/classroom.nix)，通用实现位于 `oseasy-video-nixos/`。
  远端服务与校园网络不由本仓库重建。
- 显示配置包括 `i915.enable_psr=0` 和自定义面板 EDID；换机时重新审查。

`hosts/aurora/features.nix` 仅管理其列出的功能开关；Docker、课堂视频和引导器另由主机模块设置。

## 验证状态

2026-10-16，当前 Git 基线 `fe35ab0` 的主机离线求值结果与运行、已启动的系统路径一致：

```text
/nix/store/vyynh7s95ab97148vk1qhz4sk1rasi90-nixos-system-aurora-26.11.20261006.151fa4e
```

这不代表个人目录已受配置覆盖，也不表示从零重新构建或完整恢复已通过。

`checks.x86_64-linux.installation` 的 Disko 安装测试在虚拟机中使用可移动介质 EFI 模式，关闭虚拟机的 EFI 变量写入。
恢复两台机器的本地配置后，可用 `nix flake check --offline --no-write-lock-file --no-build "path:$PWD"` 验证求值。
安装和启动的实际效果以 VM 演练与实体机验收为准。

## 日常修改

```bash
cd ~/src/aurora-nixos
nvim assets/niri.kdl
git diff
# 新文件先审查并 git add；Git flake 不会自动纳入未跟踪文件
nixos-rebuild build --flake "path:$PWD#aurora"
# 普通配置变更确认影响后应用
sudo nixos-rebuild switch --flake "path:$PWD#aurora"
# 审查后只提交本次相关文件
git add assets/niri.kdl
git commit -m "调整桌面快捷键"
```

图形登录、驱动、内核和引导变更使用 `sudo nixos-rebuild boot --flake "path:$PWD#aurora"`，再重启验收。
稳定发布应先提交源码，再构建并记录对应 commit、系统路径与备份版本。
日常重建不运行 disko 格式化、nixos-anywhere 或历史分区清除脚本。

## 文件位置

- `flake.nix` / `flake.lock`：入口和依赖锁，一起提交。
- `hosts/aurora/`：教室电脑的策略和功能。硬件、磁盘及显示配置在其 `local/`。
- `modules/nixos/`：可复用系统模块。
- `home/aurora/`：Home Manager 用户配置。
- `assets/`：固定配置与首次初始化模板。
- `oseasy-video-nixos/`：本地模块和运行源码，必须随仓库保存。
- `inventory/`：2026-10-15 采集的额外用户软件清单，不含应用数据。
- `RESTORE.md`：当前恢复边界、准备项和恢复顺序。
- `README.md`：当前目录、模块职责、维护和复现方法。
- `docs/deployment-history.md`：保留原部署细节和带日期的历史记录。

## 软件与可写设置

2026-10-16 原 profile 的 22 项软件已添加到 `home/aurora/packages.nix`，
由 `home/aurora/default.nix` 的 `home.packages` 读取。逐项核对的软件输出与优先级均与原 profile 相同。
21 项直接使用现有锁定的 Nixpkgs；`nvim-system-tools` 已从其 derivation 恢复为
`pkgs/nvim-system-tools/default.nix`，求值产物与原安装完全相同。

后续经授权已激活新配置，Home Manager 服务成功，系统与用户无失败服务。
核验 250 个命令来源后，已移除旧 profile 的 22 个重复条目；清理后命令仍全部可用。
旧 profile 第 12 代保留，未清理 Store。图形应用与真实使用体验仍需日常验收。
`inventory/` 保留为迁移前的核对清单，不是另一份需要同步编辑的软件声明。
后续添加软件直接编辑 `home/aurora/packages.nix`。

当前 `~/.config/nvim` 已是可写的 LazyVim 环境，不是仓库 `assets/init.lua` 的简单模板。
应保存整个配置、`lazy-lock.json`、必要的插件/解析器及编译结果；锁文件不能替代离线插件归档。
DMS 设置、`~/.config/niri/dms`、FlClash 订阅、Rime 用户词库和 Atuin 数据也不会自动同步回仓库。

### VS Code 和共享桌面偏好

新机应用 Flake 后，Home Manager 会写入 VS Code 的用户设置，并在用户任务文件缺失时
初始化 C++ 编译任务。Night Owl 和 Seti 文件夹图标随系统构建安装。第一次从桌面入口
打开 VS Code 时，会在后台从 Marketplace 恢复清单中缺失的扩展，需联网。
编辑器设置、C++ 任务和扩展版本清单位于 `assets/vscode/`。
账号、Cookie 和 VS Code 工作区数据留在本机。已有用户任务可在本机继续编辑。

共享 Kitty 偏好采用笔记本的 12 pt 和配色。DMS、Niri 片段和 Fcitx5 通知偏好在
文件缺失时使用笔记本模板初始化。显示模式按本机自动检测，鼠标电量组件在系统可读取
电量时显示数值。

## 保存副本与隐私

源码远端为 GitHub 仓库 `hecongnan/nixos-config`，本地 remote 名称为 `origin`。本机硬件配置另行备份。
尚未完成加密数据备份、独立密钥保管或离线恢复演练。
GitHub 远端用于保存异地源码；还需另行归档系统和用户环境运行闭包，
并建立带独立恢复密钥的数据加密备份，参见 `RESTORE.md`。

私钥、API Key、密码哈希、订阅、Wi-Fi 凭据、浏览器资料与聊天数据库不以明文提交。
`keys/maintenance.pub` 是授权公钥；配置继续允许其登录 root/aurora，变更前需审查维护访问。
硬件标识、用户名及部署历史仍在仓库中，上传前应审查可见范围。
