#!/system/bin/sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
. "$SCRIPT_DIR/common.sh"

load_config
mkdir -p "$LOG_DIR"

TS="$(ts)"
OUT="$LOG_DIR/preflight_${TS}.md"

check_cmd() {
  c="$1"
  if command -v "$c" >/dev/null 2>&1; then
    echo "- [x] $c"
  else
    echo "- [ ] $c"
  fi
}

check_cmd_or_path() {
  c="$1"
  p="$2"
  if command -v "$c" >/dev/null 2>&1 || [ -x "$p" ]; then
    echo "- [x] $c"
  else
    echo "- [ ] $c"
  fi
}

{
  echo "# 设备预检查报告"
  echo
  echo "- 时间: $(now_iso)"
  echo "- 报告路径: $OUT"
  echo "- 项目根目录: $PROJECT_ROOT"
  echo
  echo "## 1. 基础信息"
  echo
  echo "- 当前用户: $(id)"
  echo "- 内核: $(uname -a)"
  echo "- Android 版本: $(getprop ro.build.version.release 2>/dev/null || echo unknown)"
  echo "- SDK: $(getprop ro.build.version.sdk 2>/dev/null || echo unknown)"
  echo "- 设备: $(getprop ro.product.model 2>/dev/null || echo unknown)"
  echo
  echo "## 2. 虚拟化能力"
  echo
  if [ -r /sys/hypervisor/type ]; then
    echo "- hypervisor.type: $(cat /sys/hypervisor/type)"
  else
    echo "- hypervisor.type: 不可读"
  fi
  echo "- /dev/gunyah: $(ls -l /dev/gunyah 2>/dev/null || echo 不存在)"
  echo "- /dev/kvm: $(ls -l /dev/kvm 2>/dev/null || echo 不存在)"
  echo "- /dev/vhost-vsock: $(ls -l /dev/vhost-vsock 2>/dev/null || echo 不存在)"
  echo "- protected_vm.supported: $(getprop ro.boot.hypervisor.protected_vm.supported 2>/dev/null || echo unknown)"
  echo
  echo "## 3. APEX 与命令可用性"
  echo
  echo "- crosvm 路径: $CROSVM_BIN"
  if [ -x "$CROSVM_BIN" ]; then
    echo "- crosvm 可执行: 是"
    echo "- crosvm 关键参数检查:"
    env -u LD_PRELOAD "$CROSVM_BIN" run --help 2>/dev/null | grep -E -- "--protected-vm|--protected-vm-without-firmware|--net|--rwdisk" | sed 's/^/  - /' || echo "  - 未匹配到预期参数"
  else
    echo "- crosvm 可执行: 否"
  fi
  echo
  echo "## 4. 网络基线"
  echo
  echo "- 默认路由:"
  (ip route 2>/dev/null | grep '^default ' || ip route show default 2>/dev/null || true) | sed 's/^/  /'
  echo "- route get $PROBE_DST:"
  ip route get "$PROBE_DST" 2>/dev/null | sed 's/^/  /' || echo "  无"
  echo "- 接口状态:"
  ip -o link show 2>/dev/null | sed 's/^/  /' || echo "  无"
  echo
  echo "## 5. 空间检查"
  echo
  vm_dir="$(dirname "$VM_IMAGE")"
  if [ -d "$vm_dir" ]; then
    df -h "$vm_dir" | sed 's/^/  /'
  else
    echo "  目标镜像目录不存在: $vm_dir"
  fi
  echo
  echo "## 6. 本机命令检查"
  echo
  check_cmd su
  check_cmd ip
  check_cmd_or_path iptables /system/bin/iptables
  check_cmd_or_path losetup /system/bin/losetup
  check_cmd_or_path mount /system/bin/mount
  check_cmd_or_path umount /system/bin/umount
  check_cmd_or_path mkfs.ext4 /system/bin/mke2fs
  check_cmd tar
  check_cmd timeout
  echo
  echo "## 7. 结论建议"
  echo
  echo "1. 若 /dev/gunyah 存在且 crosvm 带 protected 参数，具备继续验证条件。"
  echo "2. 若当前非 root，所有网络脚本都会失败，需要 su 执行。"
  echo "3. 若 VM 镜像目录剩余空间不足，请先清理后再创建 30G 镜像。"
} > "$OUT"

echo "preflight_report=$OUT"
