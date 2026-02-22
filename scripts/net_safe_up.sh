#!/system/bin/sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
. "$SCRIPT_DIR/common.sh"

need_root
load_config
ensure_dirs

UPSTREAM_MODE="$UPSTREAM_IFACE"
ROUTE_TABLE_MODE="$ROUTE_TABLE"
RULE_ADDED=0
TO_SUBNET_RULE_ADDED=0

# 自动选择当前可用上游接口。
if ! picked_if="$(pick_upstream_iface)"; then
  echo "无法自动选择可用上游接口，请检查当前是否已联网" >&2
  exit 1
fi
UPSTREAM_IFACE="$picked_if"

if ! ip link show "$UPSTREAM_IFACE" >/dev/null 2>&1; then
  echo "上游接口不存在: $UPSTREAM_IFACE" >&2
  exit 1
fi

ROUTE_TABLE="$(pick_route_table "$UPSTREAM_IFACE")"
old_forward="$(cat /proc/sys/net/ipv4/ip_forward)"

# 创建并初始化 tap。
if ! ip link show "$TAP_IFACE" >/dev/null 2>&1; then
  ip tuntap add mode tap vnet_hdr "$TAP_IFACE"
fi
ip addr flush dev "$TAP_IFACE" >/dev/null 2>&1 || true
ip addr add "$HOST_ADDR" dev "$TAP_IFACE"
ip link set "$TAP_IFACE" up

# 仅使用自有链，不污染系统默认策略。
ipt -t filter -N "$CHAIN_FWD" 2>/dev/null || true
ipt -t nat -N "$CHAIN_NAT" 2>/dev/null || true
ipt -t filter -F "$CHAIN_FWD"
ipt -t nat -F "$CHAIN_NAT"

ipt -t filter -C FORWARD -j "$CHAIN_FWD" >/dev/null 2>&1 || ipt -t filter -I FORWARD 1 -j "$CHAIN_FWD"
ipt -t nat -C POSTROUTING -j "$CHAIN_NAT" >/dev/null 2>&1 || ipt -t nat -I POSTROUTING 1 -j "$CHAIN_NAT"

ipt -t filter -A "$CHAIN_FWD" -i "$TAP_IFACE" -o "$UPSTREAM_IFACE" -s "$VM_SUBNET" -j ACCEPT
ipt -t filter -A "$CHAIN_FWD" -i "$UPSTREAM_IFACE" -o "$TAP_IFACE" -d "$VM_SUBNET" -m state --state ESTABLISHED,RELATED -j ACCEPT
ipt -t nat -A "$CHAIN_NAT" -s "$VM_SUBNET" -o "$UPSTREAM_IFACE" -j MASQUERADE

if [ "$ALLOW_HOST_ACCESS" = "1" ]; then
  ipt -t filter -N "$CHAIN_IN" 2>/dev/null || true
  ipt -t filter -N "$CHAIN_OUT" 2>/dev/null || true
  ipt -t filter -F "$CHAIN_IN"
  ipt -t filter -F "$CHAIN_OUT"

  ipt -t filter -C INPUT -j "$CHAIN_IN" >/dev/null 2>&1 || ipt -t filter -I INPUT 1 -j "$CHAIN_IN"
  ipt -t filter -C OUTPUT -j "$CHAIN_OUT" >/dev/null 2>&1 || ipt -t filter -I OUTPUT 1 -j "$CHAIN_OUT"

  ipt -t filter -A "$CHAIN_IN" -i "$TAP_IFACE" -j ACCEPT
  ipt -t filter -A "$CHAIN_OUT" -o "$TAP_IFACE" -j ACCEPT
fi

# 为 tap 来流量显式指定路由表，避免被 ROM 默认策略干扰。
if [ "$ENABLE_POLICY_RULE" = "1" ]; then
  if ! ip rule show | grep -F "iif $TAP_IFACE" | grep -F "lookup $ROUTE_TABLE" >/dev/null 2>&1; then
    if ip rule add pref "$RULE_PREF" iif "$TAP_IFACE" lookup "$ROUTE_TABLE" >/dev/null 2>&1; then
      RULE_ADDED=1
    else
      echo "警告: 添加 iif 策略路由失败: iif=$TAP_IFACE table=$ROUTE_TABLE" >&2
    fi
  fi
fi

# 保证宿主访问 VM 子网时走主路由表（tap 路由通常在 main）。
if [ "$ENABLE_TO_SUBNET_RULE" = "1" ]; then
  if ! ip rule show | grep -F "to $VM_SUBNET" | grep -F "lookup main" >/dev/null 2>&1; then
    if ip rule add pref "$TO_SUBNET_RULE_PREF" to "$VM_SUBNET" lookup main >/dev/null 2>&1; then
      TO_SUBNET_RULE_ADDED=1
    else
      echo "警告: 添加 to-subnet 规则失败: subnet=$VM_SUBNET" >&2
    fi
  fi
fi

sysctl -w net.ipv4.ip_forward=1 >/dev/null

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
RULE_ADDED=$RULE_ADDED
TO_SUBNET_RULE_PREF=$TO_SUBNET_RULE_PREF
TO_SUBNET_RULE_ADDED=$TO_SUBNET_RULE_ADDED
OLD_IP_FORWARD=$old_forward
STATE_DIR=$STATE_DIR
HOT_RELOAD_PID_FILE=$HOT_RELOAD_PID_FILE
HOT_RELOAD_LOG_FILE=$HOT_RELOAD_LOG_FILE
STATE

log_info "net up 完成: tap=$TAP_IFACE uplink=$UPSTREAM_IFACE table=$ROUTE_TABLE"
log_info "state: $STATE_FILE"
