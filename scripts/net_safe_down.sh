#!/system/bin/sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
. "$SCRIPT_DIR/common.sh"

need_root
load_config
ensure_dirs

# 默认值可在 state 文件缺失时兜底。
RULE_ADDED="${RULE_ADDED:-0}"
TO_SUBNET_RULE_ADDED="${TO_SUBNET_RULE_ADDED:-0}"
OLD_IP_FORWARD="${OLD_IP_FORWARD:-}"

if [ -f "$STATE_FILE" ]; then
  # shellcheck disable=SC1090
  . "$STATE_FILE"
fi

# 先停止热重载守护。
if [ -f "$HOT_RELOAD_PID_FILE" ]; then
  hot_pid="$(cat "$HOT_RELOAD_PID_FILE" 2>/dev/null || true)"
  if [ -n "$hot_pid" ] && kill -0 "$hot_pid" >/dev/null 2>&1; then
    kill "$hot_pid" >/dev/null 2>&1 || true
    sleep 1
    kill -9 "$hot_pid" >/dev/null 2>&1 || true
  fi
  rm -f "$HOT_RELOAD_PID_FILE"
fi

while ipt -t filter -C FORWARD -j "$CHAIN_FWD" >/dev/null 2>&1; do
  ipt -t filter -D FORWARD -j "$CHAIN_FWD" >/dev/null 2>&1 || true
done

while ipt -t nat -C POSTROUTING -j "$CHAIN_NAT" >/dev/null 2>&1; do
  ipt -t nat -D POSTROUTING -j "$CHAIN_NAT" >/dev/null 2>&1 || true
done

while ipt -t filter -C INPUT -j "$CHAIN_IN" >/dev/null 2>&1; do
  ipt -t filter -D INPUT -j "$CHAIN_IN" >/dev/null 2>&1 || true
done

while ipt -t filter -C OUTPUT -j "$CHAIN_OUT" >/dev/null 2>&1; do
  ipt -t filter -D OUTPUT -j "$CHAIN_OUT" >/dev/null 2>&1 || true
done

ipt -t filter -F "$CHAIN_FWD" >/dev/null 2>&1 || true
ipt -t nat -F "$CHAIN_NAT" >/dev/null 2>&1 || true
ipt -t filter -X "$CHAIN_FWD" >/dev/null 2>&1 || true
ipt -t nat -X "$CHAIN_NAT" >/dev/null 2>&1 || true
ipt -t filter -F "$CHAIN_IN" >/dev/null 2>&1 || true
ipt -t filter -F "$CHAIN_OUT" >/dev/null 2>&1 || true
ipt -t filter -X "$CHAIN_IN" >/dev/null 2>&1 || true
ipt -t filter -X "$CHAIN_OUT" >/dev/null 2>&1 || true

if [ "${RULE_ADDED:-0}" = "1" ]; then
  ip rule del pref "$RULE_PREF" iif "$TAP_IFACE" lookup "$ROUTE_TABLE" >/dev/null 2>&1 || true
  ip rule del pref "$RULE_PREF" >/dev/null 2>&1 || true
fi

if [ "${TO_SUBNET_RULE_ADDED:-0}" = "1" ]; then
  ip rule del pref "$TO_SUBNET_RULE_PREF" to "$VM_SUBNET" lookup main >/dev/null 2>&1 || true
  ip rule del pref "$TO_SUBNET_RULE_PREF" >/dev/null 2>&1 || true
fi

# 清理所有残留 iif 规则。
ip rule show | while IFS= read -r line; do
  case "$line" in
    *"iif $TAP_IFACE"*)
      pref="${line%%:*}"
      ip rule del pref "$pref" >/dev/null 2>&1 || true
      ;;
  esac
done

# 清理所有残留 to-subnet 规则。
ip rule show | while IFS= read -r line; do
  case "$line" in
    *"to $VM_SUBNET"*lookup\ main*)
      pref="${line%%:*}"
      ip rule del pref "$pref" >/dev/null 2>&1 || true
      ;;
  esac
done

if ip link show "$TAP_IFACE" >/dev/null 2>&1; then
  ip link del "$TAP_IFACE" >/dev/null 2>&1 || true
fi
ip tuntap del mode tap "$TAP_IFACE" >/dev/null 2>&1 || true

if [ -n "${OLD_IP_FORWARD:-}" ]; then
  sysctl -w net.ipv4.ip_forward="$OLD_IP_FORWARD" >/dev/null || true
fi

rm -f "$STATE_FILE"

log_info "net down 完成: tap=$TAP_IFACE"
