#!/system/bin/sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
. "$SCRIPT_DIR/common.sh"

need_root
load_config
ensure_dirs

TS="$(ts)"
INSTALL_LOG="$LOG_DIR/install_persistent_ubuntu_${TS}.txt"
SUMMARY_MD="$LOG_DIR/install_persistent_ubuntu_${TS}.md"

ROOTFS_TAR="${ROOTFS_TAR:-$PROJECT_ROOT/artifacts/images/ubuntu-base-24.04.3-base-arm64.tar.gz}"
IMG_SIZE_GB="${IMG_SIZE_GB:-30}"
RUN_NET_TEST="${RUN_NET_TEST:-1}"
SMOKE_TIMEOUT_SEC="${SMOKE_TIMEOUT_SEC:-25}"
GUEST_BOOT_INIT="${GUEST_BOOT_INIT:-/usr/local/sbin/pvm_guest_boot.sh}"

run_and_log() {
  desc="$1"
  shift
  {
    echo
    echo "===== $desc ====="
    echo "cmd: $*"
    "$@"
    rc=$?
    echo "rc=$rc"
    return $rc
  } >> "$INSTALL_LOG" 2>&1
}

mkdir -p "$LOG_DIR"

{
  echo "# Ubuntu 持久化安装日志"
  echo
  echo "- 时间: $(now_iso)"
  echo "- 项目目录: $PROJECT_ROOT"
  echo "- VM_IMAGE: $VM_IMAGE"
  echo "- VM_KERNEL: $VM_KERNEL"
  echo "- ROOTFS_TAR: $ROOTFS_TAR"
  echo "- IMG_SIZE_GB: $IMG_SIZE_GB"
  echo "- RUN_NET_TEST: $RUN_NET_TEST"
} > "$INSTALL_LOG"

# 1) 基础检查
ensure_file_exists "$CROSVM_BIN" "缺少 crosvm"
ensure_file_exists "$VM_KERNEL" "缺少内核"

# 2) 预清理，避免镜像被占用
run_and_log "安装前清理运行态" "$SCRIPT_DIR/safe_remove_all.sh"

# 3) 生成/复用持久化镜像
if [ -f "$VM_IMAGE" ]; then
  echo "[info] 复用已有镜像: $VM_IMAGE" >> "$INSTALL_LOG"
else
  ensure_file_exists "$ROOTFS_TAR" "缺少 Ubuntu rootfs 压缩包"
  run_and_log "创建 Ubuntu 30G 镜像" \
    env ROOTFS_TAR="$ROOTFS_TAR" IMG_PATH="$VM_IMAGE" IMG_SIZE_GB="$IMG_SIZE_GB" \
    "$SCRIPT_DIR/create_ubuntu_image_30g.sh"
fi

# 4) 预检查
run_and_log "设备预检查" "$SCRIPT_DIR/preflight_check.sh"
LATEST_PREFLIGHT="$(ls -1t "$LOG_DIR"/preflight_*.md | head -n 1)"

# 5) 准备 guest 侧自动启动（一次写入，后续持久生效）
run_and_log "注入 busybox 工具到镜像" \
  env IMG="$VM_IMAGE" FORCE_OVERWRITE=1 "$SCRIPT_DIR/image_busybox_inject.sh"

run_and_log "安装 guest 自动配网启动脚本" \
  env IMG="$VM_IMAGE" BOOTSTRAP_INIT_PATH="$GUEST_BOOT_INIT" "$SCRIPT_DIR/image_install_guest_bootstrap.sh"

# 6) 最小启动冒烟（限时，验证 guest 启动脚本可进入 shell）
{
  echo
  echo "===== VM 启动冒烟（guest 自动配网脚本） ====="
  echo "cmd: timeout -k 5 $SMOKE_TIMEOUT_SEC sh -c 'ENABLE_NET=1 HOT_RELOAD=1 VM_INIT=$GUEST_BOOT_INIT VM_IMAGE=$VM_IMAGE $SCRIPT_DIR/run_vm_safe.sh'"
} >> "$INSTALL_LOG"

set +e
timeout -k 5 "$SMOKE_TIMEOUT_SEC" sh -c "ENABLE_NET=1 HOT_RELOAD=1 VM_INIT='$GUEST_BOOT_INIT' VM_IMAGE='$VM_IMAGE' '$SCRIPT_DIR/run_vm_safe.sh'" >> "$INSTALL_LOG" 2>&1
SMOKE_RC=$?
set -e

{
  echo "smoke_rc=$SMOKE_RC"
  echo "说明: 0=正常退出, 124=timeout 终止, 其他值=异常"
} >> "$INSTALL_LOG"

if [ "$SMOKE_RC" != "0" ] && [ "$SMOKE_RC" != "124" ]; then
  echo "安装失败：最小启动冒烟异常，详见 $INSTALL_LOG" >&2
  exit 1
fi

# 7) 网络回归（可选，验证“无需手输配网命令”）
NET_LOG=""
if [ "$RUN_NET_TEST" = "1" ]; then
  run_and_log "自动配网网络回归" \
    env VM_IMAGE="$VM_IMAGE" GUEST_BOOT_INIT="$GUEST_BOOT_INIT" "$SCRIPT_DIR/test_guest_autonet_bootstrap.sh"
  NET_LOG="$(ls -1t "$LOG_DIR"/guest_autonet_*.txt | head -n 1 || true)"
fi

# 8) 清理运行态
run_and_log "清理运行态" "$SCRIPT_DIR/safe_remove_all.sh"

# 9) 写安装摘要
{
  echo "# Ubuntu 持久化安装结果"
  echo
  echo "- 时间: $(now_iso)"
  echo "- 镜像路径: $VM_IMAGE"
  echo "- 内核路径: $VM_KERNEL"
  echo "- guest init: $GUEST_BOOT_INIT"
  echo "- 安装日志: $INSTALL_LOG"
  echo "- 预检查报告: $LATEST_PREFLIGHT"
  if [ -n "$NET_LOG" ]; then
    echo "- 网络回归日志: $NET_LOG"
  fi
  echo
  echo "## 判定"
  echo
  echo "1. 镜像存在即持久化安装成功（重启手机后镜像仍在）。"
  echo "2. 最小启动冒烟 rc=$SMOKE_RC（0 或 124 视为可接受）。"
  if [ "$RUN_NET_TEST" = "1" ] && [ -n "$NET_LOG" ]; then
    echo "3. 已执行网络回归，详见日志。"
  fi
  echo
  echo "## 下次启动"
  echo
  echo "命令:"
  echo "su -c 'VM_IMAGE=$VM_IMAGE VM_INIT=$GUEST_BOOT_INIT HOT_RELOAD=1 sh $SCRIPT_DIR/run_vm_safe.sh'"
} > "$SUMMARY_MD"

echo "install_log=$INSTALL_LOG"
echo "install_summary=$SUMMARY_MD"
