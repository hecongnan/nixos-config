# 多主机维护

| 设备 | Flake 入口 | 主机模块 |
| --- | --- | --- |
| 教室电脑 | `.#aurora` | `hosts/aurora/default.nix` |
| 笔记本 | `.#laptop` | `hosts/laptop/default.nix` |
| 安装预览虚拟机 | `.#aurora-preview` | `tests/preview.nix` |

Flake 入口用于选择构建配置。两台实体机都从各自的 `local/` 目录加载机器专属配置。`aurora-preview` 使用虚拟机参数，在有本机配置和没有本机配置的副本中都使用相同的虚拟机配置。

## 配置放在哪里

| 位置 | 用途 |
| --- | --- |
| `flake.nix`、`flake.lock` | 声明入口与依赖，锁定依赖版本。 |
| `hosts/<机器>/default.nix` | 选择公共模块、可选服务和机器专属模块。 |
| `hosts/<机器>/local/` | 由 Git 忽略，用于该机器的真实磁盘、挂载、硬件和引导。模板单独放在 `examples/`。 |
| `modules/nixos/` | 共享基础系统、网络、账号与 SSH、桌面和 Home Manager。Docker 由每个需要的主机单独导入。 |
| `home/aurora/` | 两台机器共用的 Fish、Neovim、Niri、DMS、输入法和用户应用。 |
| `assets/`、`pkgs/` | 配置模板、脚本和自定义软件包。 |
| `tests/`、`docs/` | 检查、安装预览和维护说明。 |

添加用户软件时编辑 `home/aurora/packages.nix`。新增共享服务时，在 `modules/nixos/` 编写模块，并由公共入口或需要它的主机导入。单机的驱动、磁盘、引导和接口放在其主机目录。

## 恢复两台实体机的本地配置

从每台机器对应的备份恢复它自己的 `local/` 目录。先查看备份文件清单，并保留目标机器上已有的配置。

在对应机器的仓库根目录解包。先把示例路径指向该机器的实际备份。

```bash
archive=/path/to/aurora-local.tar # 笔记本选择 laptop-local.tar
tar -tf "$archive"
tar --keep-old-files -xf "$archive"
```

| 目标机 | 恢复到 | 系统构建所需 |
| --- | --- | --- |
| 教室电脑 | `hosts/aurora/local/` | `machine.nix`（磁盘、分区及确认状态）、`hardware-configuration.nix`、`boot.nix`（Windows 链式启动项）、`platform.nix`、`display.nix`、以及显示模块引用的 `edid/` 文件。 |
| 笔记本 | `hosts/laptop/local/` | `machine.nix`（实际主机名）、`hardware-configuration.nix`（本机挂载）、`boot.nix`（已核对的引导及 EFI 设置）。 |

教室电脑的原始 EDID、平台调试副本和 `legacy-partitions.txt` 可随该机器备份保留。历史分区工具才需要 `legacy-partitions.txt`。Aurora 的账户和 GRUB 菜单策略继续由其主机模块管理。课堂视频的地址、接口和端口集中在 [课堂配置](../hosts/aurora/classroom.nix)。

如果没有备份，从该机器的 `examples/*.example` 开始，按真实设备核对并填写。硬件模块可以在目标机运行 `sudo nixos-generate-config --show-hardware-config` 获取。教室电脑还需将扫描出的挂载与已确认的 Disko 声明对照。填入正确的磁盘、ESP、Windows EFI 入口及所需的显示设置后，再确认 `installationReady`。登录凭据和密钥独立保存。`path:` 构建会把本机配置复制到本地 Nix Store，因此 `local/` 也只应包含普通系统设置。

在目标机器的仓库根目录用 `path:` 方式构建，让 Nix 可以读到 Git 忽略的模块。

```bash
host=aurora # 在笔记本上改为 laptop
nix eval --no-write-lock-file --raw "path:$PWD#nixosConfigurations.$host.config.networking.hostName"
nixos-rebuild build --flake "path:$PWD#$host" --no-write-lock-file
```

公开 Git 源码可以列出两个入口。缺少本机文件时，实体机系统构建会提示恢复。首次应用前请核对目标机的实际挂载、EFI 启动项和手动安装的 GRUB 主题。
