#!/system/bin/sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
. "$SCRIPT_DIR/common.sh"

need_root
load_config
ensure_dirs

TS="$(ts)"
LOG_FILE="$LOG_DIR/guest_autonet_${TS}.txt"
CMD_FILE="$LOG_DIR/.guest_cmd_autonet_${TS}.sh"

HOST_IP="${HOST_ADDR%/*}"
GUEST_BOOT_INIT="${GUEST_BOOT_INIT:-/usr/local/sbin/pvm_guest_boot.sh}"

cat > "$CMD_FILE" <<GUEST
BB=/usr/local/bin/busybox
echo ===AUTO_NET_IF===
\$BB ifconfig eth0 || true
echo ===AUTO_NET_ROUTE===
\$BB route -n || true
echo ===PING_HOST===
\$BB ping -c 3 $HOST_IP || true
echo ===PING_WAN===
\$BB ping -c 4 1.1.1.1 || true
echo ===NSLOOKUP===
\$BB nslookup baidu.com 223.5.5.5 || true
echo ===EXIT===
exit
GUEST
chmod 600 "$CMD_FILE"

cleanup() {
  set +e
  "$SCRIPT_DIR/safe_remove_all.sh" >/dev/null 2>&1 || true
  rm -f "$CMD_FILE"
}
trap cleanup EXIT INT TERM

"$SCRIPT_DIR/safe_remove_all.sh" >/dev/null 2>&1 || true

set +e
timeout -k 5 220 sh -c "(sleep 5; cat '$CMD_FILE') | VM_INIT='$GUEST_BOOT_INIT' ENABLE_NET=1 HOT_RELOAD=1 VM_IMAGE='$VM_IMAGE' '$SCRIPT_DIR/run_vm_safe.sh'" > "$LOG_FILE" 2>&1
rc=$?
set -e

{
  echo "===RC=== $rc"
} >> "$LOG_FILE"

echo "log=$LOG_FILE"
grep -nE "===AUTO_NET_IF===|===AUTO_NET_ROUTE===|===PING_HOST===|===PING_WAN===|===NSLOOKUP===|packet loss|Non-authoritative answer|Name:|===RC===|热重载已启动" "$LOG_FILE" || true
