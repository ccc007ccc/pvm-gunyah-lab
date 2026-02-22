#!/system/bin/sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
. "$SCRIPT_DIR/common.sh"

need_root
load_config
ensure_dirs

TS="$(ts)"
LOG_FILE="$LOG_DIR/net_regression_${TS}.txt"
CMD_FILE="$LOG_DIR/.guest_cmd_${TS}.sh"

# 避免污染默认网段，测试脚本采用独立网段。
VM_SUBNET="${VM_SUBNET_TEST:-172.31.90.0/24}"
HOST_ADDR="${HOST_ADDR_TEST:-172.31.90.1/24}"
GUEST_ADDR="${GUEST_ADDR_TEST:-172.31.90.2}"

cat > "$CMD_FILE" <<GUEST
mount -t proc proc /proc
mount -t sysfs sysfs /sys
BB=/usr/local/bin/busybox
\$BB ifconfig eth0 $GUEST_ADDR netmask 255.255.255.0 up
\$BB route add default gw ${HOST_ADDR%/*} dev eth0 || true
echo nameserver 8.8.8.8 > /etc/resolv.conf
echo ===PING_HOST===
\$BB ping -c 3 ${HOST_ADDR%/*} || true
echo ===PING_WAN===
\$BB ping -c 4 8.8.8.8 || true
echo ===NSLOOKUP===
\$BB nslookup www.google.com 8.8.8.8 || true
echo ===EXIT===
exit
GUEST
chmod 600 "$CMD_FILE"

cleanup() {
  set +e
  "$SCRIPT_DIR/net_safe_down.sh" >/dev/null 2>&1 || true
  pkill -f "crosvm.*$(basename "$VM_IMAGE")" >/dev/null 2>&1 || true
  rm -f "$CMD_FILE"
}
trap cleanup EXIT INT TERM

"$SCRIPT_DIR/net_safe_down.sh" >/dev/null 2>&1 || true
pkill -f "crosvm.*$(basename "$VM_IMAGE")" >/dev/null 2>&1 || true

{
  echo "===START=== $(now_iso)"
  echo "===ROUTE_GET_WAN==="
  ip route get "$PROBE_DST" || true
  echo "===NET_UP==="
  VM_SUBNET="$VM_SUBNET" HOST_ADDR="$HOST_ADDR" "$SCRIPT_DIR/net_safe_up.sh"
  echo "===STATE==="
  cat "$STATE_FILE" || true
} > "$LOG_FILE" 2>&1

set +e
timeout -k 5 220 sh -c "(sleep 3; cat '$CMD_FILE') | ENABLE_NET=1 HOT_RELOAD=0 VM_SUBNET='$VM_SUBNET' HOST_ADDR='$HOST_ADDR' GUEST_ADDR='$GUEST_ADDR' VM_INIT='/bin/sh' '$SCRIPT_DIR/run_vm_safe.sh'" >> "$LOG_FILE" 2>&1
VM_RC=$?
set -e

{
  echo "===VM_EXIT_CODE=== $VM_RC"
  echo "===FWD_CHAIN==="
  iptables -L "$CHAIN_FWD" -vn || true
  echo "===NAT_CHAIN==="
  iptables -t nat -L "$CHAIN_NAT" -vn || true
} >> "$LOG_FILE" 2>&1

echo "log=$LOG_FILE"
grep -nE "===START===|===NET_UP===|===PING_HOST===|===PING_WAN===|===NSLOOKUP===|packet loss|Non-authoritative answer|===VM_EXIT_CODE===|ACCEPT|MASQUERADE" "$LOG_FILE" || true
