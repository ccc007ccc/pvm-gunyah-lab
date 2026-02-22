#!/system/bin/sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
. "$SCRIPT_DIR/common.sh"

need_root
load_config
ensure_dirs

TS="$(ts)"
LOG_FILE="$LOG_DIR/hot_reload_smoke_${TS}.txt"
CMD_FILE="$LOG_DIR/.guest_cmd_hot_reload_${TS}.sh"

VM_SUBNET="${VM_SUBNET_TEST:-172.31.91.0/24}"
HOST_ADDR="${HOST_ADDR_TEST:-172.31.91.1/24}"
GUEST_ADDR="${GUEST_ADDR_TEST:-172.31.91.2}"

cat > "$CMD_FILE" <<GUEST
mount -t proc proc /proc
mount -t sysfs sysfs /sys
BB=/usr/local/bin/busybox
\$BB ifconfig eth0 $GUEST_ADDR netmask 255.255.255.0 up
\$BB route add default gw ${HOST_ADDR%/*} dev eth0 || true
echo ===PING_HOST===
\$BB ping -c 3 ${HOST_ADDR%/*} || true
echo ===PING_WAN===
\$BB ping -c 4 8.8.8.8 || true
echo ===EXIT===
exit
GUEST
chmod 600 "$CMD_FILE"

"$SCRIPT_DIR/net_safe_down.sh" >/dev/null 2>&1 || true
pkill -f "crosvm.*$(basename "$VM_IMAGE")" >/dev/null 2>&1 || true

set +e
timeout -k 5 220 sh -c "(sleep 3; cat '$CMD_FILE') | ENABLE_NET=1 HOT_RELOAD=1 HOT_RELOAD_POLL_INTERVAL=2 VM_SUBNET='$VM_SUBNET' HOST_ADDR='$HOST_ADDR' GUEST_ADDR='$GUEST_ADDR' VM_INIT='/bin/sh' '$SCRIPT_DIR/run_vm_safe.sh'" > "$LOG_FILE" 2>&1
rc=$?
set -e

{
  echo "===RC=== $rc"
  echo "===HOT_RELOAD_LOG_TAIL==="
  tail -n 30 "$HOT_RELOAD_LOG_FILE" 2>/dev/null || true
  echo "===HOT_RELOAD_PID_EXISTS==="
  [ -f "$HOT_RELOAD_PID_FILE" ] && echo yes || echo no
} >> "$LOG_FILE"

"$SCRIPT_DIR/net_safe_down.sh" >/dev/null 2>&1 || true
rm -f "$CMD_FILE"

echo "log=$LOG_FILE"
grep -nE "热重载已启动|VM 启动参数|===PING_HOST===|===PING_WAN===|packet loss|===RC===|===HOT_RELOAD_LOG_TAIL===|已切换上游|热重载启动|===HOT_RELOAD_PID_EXISTS===" "$LOG_FILE" || true
