#!/system/bin/sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
PROJECT_ROOT="$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)"
CONFIG_FILE_DEFAULT="$PROJECT_ROOT/config/default.env"

# 加载配置文件：优先使用环境变量 CONFIG_FILE。
load_config() {
  cfg="${CONFIG_FILE:-$CONFIG_FILE_DEFAULT}"
  if [ -f "$cfg" ]; then
    # shellcheck disable=SC1090
    . "$cfg"
  fi

  LOG_DIR="${LOG_DIR:-$PROJECT_ROOT/logs}"
  STATE_DIR="${STATE_DIR:-/data/local/tmp/pvm-gunyah-lab-state}"
  MOUNT_POINT="${MOUNT_POINT:-/data/local/tmp/pvm-gunyah-lab-mnt}"

  VM_IMAGE="${VM_IMAGE:-/data/local/tmp/pvm-gunyah-lab-ubuntu-30g.img}"
  VM_KERNEL="${VM_KERNEL:-$PROJECT_ROOT/artifacts/bin/kernel.poly.v0.0.3}"
  VM_INITRD="${VM_INITRD:-}"
  CROSVM_BIN="${CROSVM_BIN:-/apex/com.android.virt/bin/crosvm}"

  VM_MEM_MB="${VM_MEM_MB:-2048}"
  VM_CPUS="${VM_CPUS:-2}"
  VM_ROOT_PARAM="${VM_ROOT_PARAM:-/dev/vda}"
  VM_INIT="${VM_INIT:-/bin/sh}"
  SWIOTLB_MB="${SWIOTLB_MB:-64}"
  PROTECTED_MODE="${PROTECTED_MODE:-without-firmware}"
  DISABLE_SANDBOX="${DISABLE_SANDBOX:-1}"
  AUTO_KILL_EXISTING="${AUTO_KILL_EXISTING:-1}"

  ENABLE_NET="${ENABLE_NET:-1}"
  TAP_IFACE="${TAP_IFACE:-vmt0}"
  VM_SUBNET="${VM_SUBNET:-172.31.80.0/24}"
  HOST_ADDR="${HOST_ADDR:-172.31.80.1/24}"
  GUEST_ADDR="${GUEST_ADDR:-172.31.80.2}"
  UPSTREAM_IFACE="${UPSTREAM_IFACE:-auto}"
  ROUTE_TABLE="${ROUTE_TABLE:-auto}"
  PROBE_DST="${PROBE_DST:-1.1.1.1}"
  ALLOW_HOST_ACCESS="${ALLOW_HOST_ACCESS:-1}"
  ENABLE_POLICY_RULE="${ENABLE_POLICY_RULE:-1}"
  ENABLE_TO_SUBNET_RULE="${ENABLE_TO_SUBNET_RULE:-1}"
  RULE_PREF="${RULE_PREF:-17900}"
  TO_SUBNET_RULE_PREF="${TO_SUBNET_RULE_PREF:-12990}"

  HOT_RELOAD="${HOT_RELOAD:-1}"
  HOT_RELOAD_POLL_INTERVAL="${HOT_RELOAD_POLL_INTERVAL:-2}"

  CHAIN_FWD="${CHAIN_FWD:-PKVM_SAFE_FWD}"
  CHAIN_NAT="${CHAIN_NAT:-PKVM_SAFE_NAT}"
  CHAIN_IN="${CHAIN_IN:-PKVM_SAFE_IN}"
  CHAIN_OUT="${CHAIN_OUT:-PKVM_SAFE_OUT}"

  STATE_FILE="${STATE_FILE:-$STATE_DIR/network.env}"
  HOT_RELOAD_PID_FILE="${HOT_RELOAD_PID_FILE:-$STATE_DIR/hot_reload.pid}"
  HOT_RELOAD_LOG_FILE="${HOT_RELOAD_LOG_FILE:-$STATE_DIR/hot_reload.log}"
}

need_root() {
  if [ "$(id -u)" != "0" ]; then
    echo "请以 root 执行：su -c $0" >&2
    exit 1
  fi
}

ensure_dirs() {
  mkdir -p "$LOG_DIR" "$STATE_DIR"
}

ipt() {
  /system/bin/iptables -w 5 "$@"
}

ts() {
  date +%Y%m%d_%H%M%S
}

now_iso() {
  date -Is
}

log_info() {
  echo "[$(now_iso)] $*"
}

ensure_file_exists() {
  path="$1"
  msg="$2"
  if [ ! -f "$path" ]; then
    echo "$msg: $path" >&2
    exit 1
  fi
}

# 检查某个命令是否存在。
require_cmd() {
  c="$1"
  if ! command -v "$c" >/dev/null 2>&1; then
    echo "缺少命令: $c" >&2
    exit 1
  fi
}

# 从默认路由和 route get 结果中提取候选上游。
collect_iface_candidates() {
  CANDIDATES=""

  add_candidate() {
    cand="$1"
    [ -z "$cand" ] && return 0
    case " $CANDIDATES " in
      *" $cand "*) ;;
      *) CANDIDATES="$CANDIDATES $cand" ;;
    esac
  }

  add_candidate "$(ip route get "$PROBE_DST" 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}')"
  for d in $(
    {
      ip route show default 2>/dev/null
      ip route 2>/dev/null | grep '^default ' || true
    } | awk '{for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1)}}'
  ); do
    add_candidate "$d"
  done

  echo "$CANDIDATES"
}

# 判断接口是否适合作为真实上游。
iface_is_usable() {
  ifc="$1"
  case "$ifc" in
    ""|lo|"$TAP_IFACE"|dummy*|ifb*|ovnet*|vmt*|tunl*|gre*|gretap*|erspan*|ip_vti*|ip6_vti*|sit*|ip6tnl*|ip6gre*|p2p*|wifi-aware*)
      return 1
      ;;
  esac

  if ! ip link show "$ifc" >/dev/null 2>&1; then
    return 1
  fi

  # 要求至少有一个全局地址。
  if ! ip -o addr show dev "$ifc" scope global 2>/dev/null | grep -q .; then
    return 1
  fi

  table_has_default=0
  if ip route show table "$ifc" 2>/dev/null | grep -E "^default .* dev $ifc( |$)" | grep -vq "linkdown"; then
    table_has_default=1
  fi
  if [ "$table_has_default" = "0" ]; then
    if ip route show default 2>/dev/null | grep -E " dev $ifc( |$)" | grep -vq "linkdown"; then
      table_has_default=1
    fi
  fi

  [ "$table_has_default" = "1" ]
}

pick_upstream_iface() {
  if [ "$UPSTREAM_IFACE" != "auto" ]; then
    echo "$UPSTREAM_IFACE"
    return 0
  fi

  for cand in $(collect_iface_candidates); do
    if iface_is_usable "$cand"; then
      echo "$cand"
      return 0
    fi
  done

  return 1
}

pick_route_table() {
  ifc="$1"
  if [ "$ROUTE_TABLE" != "auto" ]; then
    echo "$ROUTE_TABLE"
    return 0
  fi

  table="$(ip rule show | awk -v ifc="$ifc" '
    index($0, "oif " ifc) > 0 {
      for (i = 1; i <= NF; i++) {
        if ($i == "lookup") {
          print $(i+1)
          exit
        }
      }
    }')"

  if [ -z "$table" ]; then
    if ip route show table "$ifc" >/dev/null 2>&1; then
      table="$ifc"
    else
      table="main"
    fi
  fi

  echo "$table"
}

append_line_if_missing() {
  file="$1"
  line="$2"
  if ! grep -F -x "$line" "$file" >/dev/null 2>&1; then
    echo "$line" >> "$file"
  fi
}
