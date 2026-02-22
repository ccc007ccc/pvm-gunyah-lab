# pvm-gunyah-lab

这是一个在 Android 手机上方便跑虚拟机的脚本项目。  
核心是通过 `root + crosvm` 启动受保护虚拟机（pVM），并提供联网、测试、清理的现成脚本。

## 1. 项目定位

本项目的定位：

1. 目的：方便你在手机上稳定、可重复地跑虚拟机。
2. 安全边界：不刷机、不写系统分区、不改 SELinux。
3. 工具化：启动、联网、热切换、回归、卸载都脚本化。
4. 术语说明：这不是标准 `vm run/virtmgr` 服务链，也不是传统 `/dev/kvm` 路线；当前后端是 `Gunyah`。

## 2. 技术路线（一句话）

绕开 `vm run` 受限链路，直接 root 调用 `crosvm` 启动 protected VM；  
网络采用 TAP + NAT + 策略路由，并通过热重载在 `WLAN/流量/VPN` 之间自动切换。

## 3. pkvm 与 pkvmfw 的关系

1. pKVM：Android 受保护虚拟化能力（内核/Hypervisor能力集合）。
2. pvmfw：protected VM firmware，是 protected 启动链第一段固件。
3. 结论：`pvmfw` 不是完整虚拟机；它负责校验与引导，真正跑 Linux 的是后续 kernel/rootfs。

详细见 `docs/08_pkvm_vs_pkvmfw.md`。

## 4. 快速开始

1. 安装基础依赖（仅检查）：

```sh
sh scripts/install_prereqs_termux.sh
```

2. 迁移旧实验资产（可选）：

```sh
sh scripts/migrate_from_pkvm_probe.sh
```

3. 预检查（普通用户可运行）：

```sh
sh scripts/preflight_check.sh
```

4. 采集设备状态（建议 root）：

```sh
su -c 'sh scripts/collect_device_status.sh'
```

5. 生成 30G Ubuntu 镜像（需要 rootfs 包）：

```sh
su -c 'ROOTFS_TAR=/path/to/ubuntu-base.tar.gz sh scripts/create_ubuntu_image_30g.sh'
```

6. 启动 VM（含自动联网与热重载）：

```sh
su -c 'VM_INIT=/usr/local/sbin/pvm_guest_boot.sh HOT_RELOAD=1 sh scripts/run_vm_safe.sh'
```

7. 跑自动配网回归（推荐）：

```sh
su -c 'sh scripts/test_guest_autonet_bootstrap.sh'
```

8. 跑传统网络回归（可选，手工配网路径）：

```sh
su -c 'sh scripts/test_network_regression.sh'
```

9. 跑热重载冒烟：

```sh
su -c 'sh scripts/test_hot_reload_smoke.sh'
```

说明：`test_guest_autonet_bootstrap.sh`、`test_network_regression.sh`、`test_hot_reload_smoke.sh`
请串行执行，不要并发运行（共享 tap/state，并发会互相影响）。

10. 停止并清理运行痕迹：

```sh
su -c 'sh scripts/safe_remove_all.sh'
```

11. 深度清理（含日志与产物）：

```sh
su -c 'sh scripts/safe_remove_all.sh --all'
```

12. 配置 Termux 一键命令（可选）：

```sh
sh scripts/setup_termux_env.sh
source ~/.bashrc
```

## 5. 目录结构

```text
pvm-gunyah-lab/
├── README.md
├── config/
│   └── default.env
├── docs/
│   ├── 00_项目总览.md
│   ├── 01_技术路线与架构.md
│   ├── 02_安装前检查清单.md
│   ├── 03_部署与首次启动.md
│   ├── 04_镜像管理与其他系统镜像.md
│   ├── 05_网络自动切换与热重载.md
│   ├── 06_测试体系与回归标准.md
│   ├── 07_无痕卸载与回滚.md
│   ├── 08_pkvm_vs_pkvmfw.md
│   ├── 09_风险边界与危险操作确认模板.md
│   ├── 10_证据索引与迁移清单.md
│   ├── 11_FAQ_故障排查.md
│   ├── 12_开源发布清单.md
│   ├── 13_当前设备状态快照_20260222.md
│   └── 14_持久化Ubuntu简明安装.md
├── scripts/
├── artifacts/
│   ├── bin/
│   └── images/
├── logs/
└── state/
```

## 6. 脚本分类

- 基础能力
  - `scripts/common.sh`
  - `scripts/preflight_check.sh`
  - `scripts/collect_device_status.sh`
  - `scripts/install_prereqs_termux.sh`

- 网络与运行
  - `scripts/net_safe_up.sh`
  - `scripts/net_hot_reload.sh`
  - `scripts/net_safe_down.sh`
  - `scripts/run_vm_safe.sh`

- 镜像管理
  - `scripts/create_ubuntu_image_30g.sh`
  - `scripts/image_busybox_inject.sh`
  - `scripts/image_busybox_remove.sh`
  - `scripts/image_install_guest_bootstrap.sh`
  - `scripts/install_persistent_ubuntu.sh`

- 测试与回归
  - `scripts/test_network_regression.sh`
  - `scripts/test_hot_reload_smoke.sh`
  - `scripts/test_guest_autonet_bootstrap.sh`

- 清理与迁移
  - `scripts/safe_remove_all.sh`
  - `scripts/migrate_from_pkvm_probe.sh`
  - `scripts/setup_termux_env.sh`

## 7. 安全边界

1. 本项目默认不包含刷写脚本，不触碰 `pvmfw/boot/vendor_boot` 分区。
2. 默认不执行 `setenforce 0`、`magiskpolicy --live`。
3. 所有网络策略修改均在 `net_safe_down.sh` 与 `safe_remove_all.sh` 可撤销。

## 8. 持久化 VM 建议

1. 使用稳定的 ext4 镜像文件作为系统盘（不要把业务写入临时 ramdisk）。
2. 每次修改前做镜像快照（文件拷贝或 `cp --reflink=auto`）。
3. 网络始终开启热重载，以适应 WiFi/流量/VPN 切换。
4. 升级脚本前先跑 `test_network_regression.sh` 与 `test_hot_reload_smoke.sh`。
5. 回归脚本请串行执行，避免并发清理共享网络状态导致误判。

## 9. 进一步阅读

1. `docs/03_部署与首次启动.md`
2. `docs/04_镜像管理与其他系统镜像.md`
3. `docs/07_无痕卸载与回滚.md`
4. `docs/11_FAQ_故障排查.md`
5. `docs/14_持久化Ubuntu简明安装.md`
