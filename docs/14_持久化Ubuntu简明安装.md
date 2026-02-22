# 持久化 Ubuntu 简明安装

## 1. 如何查看最近一次安装记录（动态）

在项目根目录执行：

```sh
cd ~/pvm-gunyah-lab
ls -1t logs/install_persistent_ubuntu_*.txt | head -n 1
ls -1t logs/install_persistent_ubuntu_*.md | head -n 1
ls -1t logs/preflight_*.md | head -n 1
```

最近一次按本文档完成的安装记录（2026-02-23）：

1. 安装日志：`logs/install_persistent_ubuntu_20260223_001035.txt`
2. 安装摘要：`logs/install_persistent_ubuntu_20260223_001035.md`
3. 预检查报告：`logs/preflight_20260223_001037.md`
4. 镜像路径：`/data/local/tmp/pvm-gunyah-lab-ubuntu-30g.img`

说明：镜像文件存在即为持久化安装成功，手机重启后镜像仍在。

## 2. 最简安装流程（只要 Ubuntu）

在项目根目录执行：

```sh
cd ~/pvm-gunyah-lab
su -c 'VM_IMAGE=/data/local/tmp/pvm-gunyah-lab-ubuntu-30g.img ROOTFS_TAR=/data/data/com.termux/files/home/pvm-gunyah-lab/artifacts/images/ubuntu-base-24.04.3-base-arm64.tar.gz RUN_NET_TEST=0 sh scripts/install_persistent_ubuntu.sh'
```

这个命令会自动：

1. 检查环境。
2. 若镜像不存在则创建 30G Ubuntu 镜像。
3. 向镜像注入 busybox 与 guest 自动配网启动脚本。
4. 做一次启动冒烟（含热重载）。
5. 清理运行态。
6. 输出安装日志与摘要。

## 3. 启动与停止

启动 Ubuntu VM：

```sh
su -c 'VM_IMAGE=/data/local/tmp/pvm-gunyah-lab-ubuntu-30g.img VM_INIT=/usr/local/sbin/pvm_guest_boot.sh HOT_RELOAD=1 sh scripts/run_vm_safe.sh'
```

停止并清理：

```sh
su -c 'sh scripts/safe_remove_all.sh'
```

## 4. 一键命令（Termux）

先写入环境变量与别名：

```sh
sh scripts/setup_termux_env.sh
source ~/.bashrc
```

之后可直接用：

1. `pvm-install`：执行持久化安装流程。
2. `pvm-start`：启动 VM（自动配网 + bash + 热重载）。
3. `pvm-stop`：停止并清理。
4. `pvm-net-test`：执行传统网络回归（手工配网路径）。
5. `pvm-autonet-test`：执行自动配网回归。
6. `pvm-state`：查看当前网络状态文件。

## 5. 常见注意事项

1. 需要 root（`su -c`）。
2. 首次创建 30G 镜像前，确认空间足够。
3. 若只想安装不测网络，设 `RUN_NET_TEST=0`。
4. 若想安装后立刻跑网络验证，设 `RUN_NET_TEST=1`。
5. 若进入 VM 后要直接 ping，优先用 `pvm-start`（它会走自动配网 init）。
6. 网络回归脚本请串行执行，不要并发跑多个测试（它们共用 tap/state，可能互相清理导致误报）。

## 6. 验收命令（串行）

安装完成后，建议按顺序执行：

```sh
cd ~/pvm-gunyah-lab
su -c 'VM_IMAGE=/data/local/tmp/pvm-gunyah-lab-ubuntu-30g.img sh scripts/test_guest_autonet_bootstrap.sh'
su -c 'VM_IMAGE=/data/local/tmp/pvm-gunyah-lab-ubuntu-30g.img sh scripts/test_hot_reload_smoke.sh'
```

判定标准：

1. `test_guest_autonet_bootstrap.sh` 日志里 `PING_HOST` 和 `PING_WAN` 都是 `0% packet loss`。
2. `test_hot_reload_smoke.sh` 日志里 `PING_HOST` 和 `PING_WAN` 都是 `0% packet loss`，且 `===RC=== 0`。
