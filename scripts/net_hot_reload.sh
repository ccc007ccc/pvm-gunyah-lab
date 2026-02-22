#!/system/bin/sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
. "$SCRIPT_DIR/common.sh"

need_root
load_config
ensure_dirs

POLL_INTERVAL="${POLL_INTERVAL:-$HOT_RELOAD_POLL_INTERVAL}"

if [ ! -f "$STATE_FILE" ]; then
  echo "缺少状态文件: $STATE_FILE" >&2
  exit 1
fi

# shellcheck disable=SC1090
. "$STATE_FILE"

UPSTREAM_MODE="${UPSTREAM_MODE:-auto}"
ROUTE_TABLE_MODE="${ROUTE_TABLE_MODE:-auto}"

hr_log() {
  echo "[$(now_iso)] $*" >> "$HOT_RELOAD_LOG_FILE"
}

remove_iif_rules() {
  ip rule show | while IFS= read -r line; do
    case "$line" in
      *"iif $TAP_IFACE"*)
        pref="${line%%:*}"
        ip rule del pref "$pref" >/dev/null 2>&1 || true
        ;;
    esac
  done
}

remove_to_subnet_rules() {
  ip rule show | while IFS= read -r line; do
    case "$line" in
      *"to $VM_SUBNET"*lookup\ main*)
        pref="${line%%:*}"
        ip rule del pref "$pref" >/dev/null 2>&1 || true
        ;;
    esac
  done
}

apply_uplink() {
  ifc="$1"
  table="$2"

  if ! ip link show "$ifc" >/dev/null 2>&1; then
    hr_log "跳过无效上游: $ifc"
    return 1
  fi

  ipt -t filter -N "$CHAIN_FWD" 2>/dev/null || true
  ipt -t nat -N "$CHAIN_NAT" 2>/dev/null || true
  ipt -t filter -C FORWARD -j "$CHAIN_FWD" >/dev/null 2>&1 || ipt -t filter -I FORWARD 1 -j "$CHAIN_FWD"
  ipt -t nat -C POSTROUTING -j "$CHAIN_NAT" >/dev/null 2>&1 || ipt -t nat -I POSTROUTING 1 -j "$CHAIN_NAT"

  ipt -t filter -F "$CHAIN_FWD"
  ipt -t nat -F "$CHAIN_NAT"
  ipt -t filter -A "$CHAIN_FWD" -i "$TAP_IFACE" -o "$ifc" -s "$VM_SUBNET" -j ACCEPT
  ipt -t filter -A "$CHAIN_FWD" -i "$ifc" -o "$TAP_IFACE" -d "$VM_SUBNET" -m state --state ESTABLISHED,RELATED -j ACCEPT
  ipt -t nat -A "$CHAIN_NAT" -s "$VM_SUBNET" -o "$ifc" -j MASQUERADE

  if [ "$ENABLE_POLICY_RULE" = "1" ]; then
    remove_iif_rules
    ip rule add pref "$RULE_PREF" iif "$TAP_IFACE" lookup "$table" >/dev/null 2>&1 || ip rule add iif "$TAP_IFACE" lookup "$table" >/dev/null 2>&1 || true
  fi

  if [ "$ENABLE_TO_SUBNET_RULE" = "1" ]; then
    remove_to_subnet_rules
    ip rule add pref "$TO_SUBNET_RULE_PREF" to "$VM_SUBNET" lookup main >/dev/null 2>&1 || ip rule add to "$VM_SUBNET" lookup main >/dev/null 2>&1 || true
  fi

  UPSTREAM_IFACE="$ifc"
  ROUTE_TABLE="$table"

  cat > "$STATE_FILE" <<STATE
TAP_IFACE=$TAP_IFACE
VM_SUBNET=$VM_SUBNET
HOST_ADDR=$HOST_ADDR
UPSTREAM_IFACE=$UPSTREAM_IFACE
UPSTREAM_MODE=$UPSTREAM_MODE
CHAIN_FWD=$CHAIN_FWD
CHAIN_NAT=$CHAIN_NAT
CHAIN_IN=$CHAIN_IN
CHAIN_OUT=$CHAIN_OUT
ALLOW_HOST_ACCESS=$ALLOW_HOST_ACCESS
ENABLE_POLICY_RULE=$ENABLE_POLICY_RULE
ENABLE_TO_SUBNET_RULE=$ENABLE_TO_SUBNET_RULE
ROUTE_TABLE=$ROUTE_TABLE
ROUTE_TABLE_MODE=$ROUTE_TABLE_MODE
RULE_PREF=$RULE_PREF
RULE_ADDED=1
TO_SUBNET_RULE_PREF=$TO_SUBNET_RULE_PREF
TO_SUBNET_RULE_ADDED=1
OLD_IP_FORWARD=$OLD_IP_FORWARD
STATE_DIR=$STATE_DIR
HOT_RELOAD_PID_FILE=$HOT_RELOAD_PID_FILE
HOT_RELOAD_LOG_FILE=$HOT_RELOAD_LOG_FILE
STATE

  hr_log "已切换上游: uplink=$UPSTREAM_IFACE table=$ROUTE_TABLE"
  return 0
}

if [ -f "$HOT_RELOAD_PID_FILE" ]; then
  old_pid="$(cat "$HOT_RELOAD_PID_FILE" 2>/dev/null || true)"
  if [ -n "$old_pid" ] && [ "$old_pid" != "$$" ] && kill -0 "$old_pid" >/dev/null 2>&1; then
    kill "$old_pid" >/dev/null 2>&1 || true
    sleep 1
  fi
fi

echo "$$" > "$HOT_RELOAD_PID_FILE"

cleanup() {
  set +e
  if [ -f "$HOT_RELOAD_PID_FILE" ] && [ "$(cat "$HOT_RELOAD_PID_FILE" 2>/dev/null)" = "$$" ]; then
    rm -f "$HOT_RELOAD_PID_FILE"
  fi
}
trap cleanup EXIT INT TERM

hr_log "热重载启动: mode_if=$UPSTREAM_MODE mode_table=$ROUTE_TABLE_MODE poll=${POLL_INTERVAL}s"

last_if="$UPSTREAM_IFACE"
last_table="$ROUTE_TABLE"

while :; do
  sleep "$POLL_INTERVAL"

  old_mode_if="$UPSTREAM_IFACE"
  UPSTREAM_IFACE="$UPSTREAM_MODE"
  picked_if="$(pick_upstream_iface 2>/dev/null || true)"
  UPSTREAM_IFACE="$old_mode_if"

  if [ -z "$picked_if" ]; then
    hr_log "等待网络恢复: 无可用上游接口"
    continue
  fi

  UPSTREAM_IFACE="$picked_if"
  ROUTE_TABLE="$ROUTE_TABLE_MODE"
  picked_table="$(pick_route_table "$picked_if")"

  if [ "$picked_if" = "$last_if" ] && [ "$picked_table" = "$last_table" ]; then
    continue
  fi

  if apply_uplink "$picked_if" "$picked_table"; then
    last_if="$picked_if"
    last_table="$picked_table"
  fi
done
