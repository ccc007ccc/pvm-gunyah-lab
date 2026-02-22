#!/system/bin/sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
. "$SCRIPT_DIR/common.sh"

load_config
mkdir -p "$LOG_DIR"

TS="$(ts)"
OUT="${OUT:-$LOG_DIR/device_status_${TS}.md}"

root_state="否"
if [ "$(id -u)" = "0" ]; then
  root_state="是"
fi

{
  echo "# 设备状态采集"
  echo
  echo "- 时间: $(now_iso)"
  echo "- root 执行: $root_state"
  echo "- 输出文件: $OUT"
  echo
  echo "## 1. 基础信息"
  echo
  echo "- id: $(id)"
  echo "- uname: $(uname -a)"
  echo "- Android: $(getprop ro.build.version.release 2>/dev/null || echo unknown)"
  echo "- SDK: $(getprop ro.build.version.sdk 2>/dev/null || echo unknown)"
  echo "- 机型: $(getprop ro.product.model 2>/dev/null || echo unknown)"
  echo
  echo "## 2. 虚拟化能力"
  echo
  if [ -r /sys/hypervisor/type ]; then
    echo "- hypervisor: $(cat /sys/hypervisor/type)"
  else
    echo "- hypervisor: 不可读"
  fi
  echo "- /dev/gunyah: $(ls -l /dev/gunyah 2>/dev/null || echo 不存在)"
  echo "- /dev/kvm: $(ls -l /dev/kvm 2>/dev/null || echo 不存在)"
  echo "- /dev/vhost-vsock: $(ls -l /dev/vhost-vsock 2>/dev/null || echo 不存在)"
  echo "- ro.boot.hypervisor.protected_vm.supported: $(getprop ro.boot.hypervisor.protected_vm.supported 2>/dev/null || echo unknown)"
  echo
  echo "## 3. crosvm 能力"
  echo
  echo "- crosvm: $CROSVM_BIN"
  if [ -x "$CROSVM_BIN" ]; then
    echo "- crosvm 关键参数："
    env -u LD_PRELOAD "$CROSVM_BIN" run --help 2>/dev/null | grep -E -- "--protected-vm|--protected-vm-without-firmware|--net|--rwdisk|--device-tree-overlay" | sed 's/^/  - /' || true
  else
    echo "- crosvm 不可执行"
  fi
  echo
  echo "## 4. 网络环境"
  echo
  echo "- route get $PROBE_DST:"
  ip route get "$PROBE_DST" 2>/dev/null | sed 's/^/  /' || true
  echo "- default route:"
  (ip route 2>/dev/null | grep '^default ' || ip route show default 2>/dev/null || true) | sed 's/^/  /'
  echo
  echo "## 5. 结论"
  echo
  echo "1. 若 /dev/gunyah 存在，说明具备 Gunyah 链路前提。"
  echo "2. 若 crosvm 参数包含 protected-vm 系列，说明可走 crosvm 直跑路线。"
  echo "3. 网络连通性由 net_safe_up/net_hot_reload 动态判定，不依赖固定 wlan0。"
} > "$OUT"

echo "device_status_report=$OUT"
