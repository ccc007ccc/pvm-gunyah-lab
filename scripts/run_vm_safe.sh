#!/system/bin/sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
. "$SCRIPT_DIR/common.sh"

need_root
load_config
ensure_dirs

NET_UP_SCRIPT="$SCRIPT_DIR/net_safe_up.sh"
NET_DOWN_SCRIPT="$SCRIPT_DIR/net_safe_down.sh"
HOT_RELOAD_SCRIPT="$SCRIPT_DIR/net_hot_reload.sh"
HOT_RELOAD_PID=""

ensure_file_exists "$CROSVM_BIN" "缺少 crosvm"
ensure_file_exists "$VM_IMAGE" "缺少镜像"
ensure_file_exists "$VM_KERNEL" "缺少内核"

if pgrep -f "crosvm.*$(basename "$VM_IMAGE")" >/dev/null 2>&1; then
  if [ "$AUTO_KILL_EXISTING" = "1" ]; then
    pkill -f "crosvm.*$(basename "$VM_IMAGE")" >/dev/null 2>&1 || true
    sleep 1
  else
    echo "检测到已有 crosvm 正在使用镜像: $VM_IMAGE" >&2
    echo "如需自动停止，请设置 AUTO_KILL_EXISTING=1" >&2
    exit 1
  fi
fi

cleanup() {
  set +e
  [ -n "${HOT_RELOAD_PID:-}" ] && kill "$HOT_RELOAD_PID" >/dev/null 2>&1 || true
  if [ "$ENABLE_NET" = "1" ]; then
    "$NET_DOWN_SCRIPT" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT INT TERM

if [ "$ENABLE_NET" = "1" ]; then
  "$NET_UP_SCRIPT"

  if [ "$HOT_RELOAD" = "1" ] && [ -x "$HOT_RELOAD_SCRIPT" ]; then
    : > "$HOT_RELOAD_LOG_FILE"
    POLL_INTERVAL="$HOT_RELOAD_POLL_INTERVAL" "$HOT_RELOAD_SCRIPT" >/dev/null 2>&1 &
    HOT_RELOAD_PID=$!
    log_info "热重载已启动: pid=$HOT_RELOAD_PID interval=${HOT_RELOAD_POLL_INTERVAL}s"
  fi
fi

run_crosvm() {
  host_ip="${HOST_ADDR%/*}"
  guest_ip="$GUEST_ADDR"
  guest_netmask="${GUEST_NETMASK:-255.255.255.0}"
  dns1="${DNS1:-223.5.5.5}"
  dns2="${DNS2:-1.1.1.1}"

  set -- "$CROSVM_BIN" --log-level debug run

  if [ "$DISABLE_SANDBOX" = "1" ]; then
    set -- "$@" --disable-sandbox
  fi

  set -- "$@" --no-balloon

  case "$PROTECTED_MODE" in
    without-firmware)
      set -- "$@" --protected-vm-without-firmware
      ;;
    with-firmware)
      set -- "$@" --protected-vm-with-firmware
      ;;
    protected)
      set -- "$@" --protected-vm
      ;;
    *)
      echo "不支持的 PROTECTED_MODE: $PROTECTED_MODE" >&2
      exit 1
      ;;
  esac

  set -- "$@" \
    --swiotlb "$SWIOTLB_MB" \
    --params "root=$VM_ROOT_PARAM rw console=ttyS0 init=$VM_INIT pvm.host_addr=$host_ip pvm.guest_addr=$guest_ip pvm.guest_netmask=$guest_netmask pvm.dns1=$dns1 pvm.dns2=$dns2" \
    --mem "$VM_MEM_MB" \
    --cpus "$VM_CPUS"

  if [ "$ENABLE_NET" = "1" ]; then
    set -- "$@" --net tap-name="$TAP_IFACE"
  fi

  set -- "$@" --rwdisk "$VM_IMAGE"

  if [ -n "$VM_INITRD" ]; then
    set -- "$@" -i "$VM_INITRD"
  fi

  set -- "$@" "$VM_KERNEL"

  ulimit -l unlimited
  env -u LD_PRELOAD "$@"
}

log_info "VM 启动参数: image=$VM_IMAGE kernel=$VM_KERNEL net=$ENABLE_NET mode=$PROTECTED_MODE"
set +e
run_crosvm
rc=$?
set -e

log_info "VM 退出: rc=$rc"
exit "$rc"
