#!/system/bin/sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
. "$SCRIPT_DIR/common.sh"

need_root
load_config
ensure_dirs

IMG="${IMG:-$VM_IMAGE}"
BOOTSTRAP_INIT_PATH="${BOOTSTRAP_INIT_PATH:-/usr/local/sbin/pvm_guest_boot.sh}"
HOST_IP_DEFAULT="${HOST_IP_DEFAULT:-${HOST_ADDR%/*}}"
GUEST_IP_DEFAULT="${GUEST_IP_DEFAULT:-$GUEST_ADDR}"
GUEST_NETMASK="${GUEST_NETMASK:-255.255.255.0}"
DNS1="${DNS1:-223.5.5.5}"
DNS2="${DNS2:-1.1.1.1}"

ensure_file_exists "$IMG" "缺少镜像"

if pgrep -f "crosvm.*$(basename "$IMG")" >/dev/null 2>&1; then
  echo "镜像正在被 VM 使用，请先停止 VM" >&2
  exit 1
fi

LOOP_DEV=""
MOUNTED=0
cleanup() {
  set +e
  sync
  if [ "$MOUNTED" = "1" ]; then
    umount "$MOUNT_POINT" >/dev/null 2>&1 || true
  fi
  if [ -n "$LOOP_DEV" ]; then
    losetup -d "$LOOP_DEV" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT INT TERM

mkdir -p "$MOUNT_POINT"
LOOP_DEV="$(losetup -f --show "$IMG")"
mount -t ext4 -o rw "$LOOP_DEV" "$MOUNT_POINT"
MOUNTED=1

BOOT_PATH="$MOUNT_POINT$BOOTSTRAP_INIT_PATH"
BOOT_DIR="$(dirname "$BOOT_PATH")"
mkdir -p "$BOOT_DIR"

cat > "$BOOT_PATH" <<'SCRIPT'
#!/bin/sh
set -eu

get_arg() {
  key="$1"
  for tok in $(cat /proc/cmdline 2>/dev/null); do
    case "$tok" in
      "$key"=*)
        echo "${tok#*=}"
        return 0
        ;;
    esac
  done
  return 1
}

HOST_IP_DEFAULT="__HOST_IP_DEFAULT__"
GUEST_IP_DEFAULT="__GUEST_IP_DEFAULT__"
GUEST_NETMASK_DEFAULT="__GUEST_NETMASK__"
DNS1_DEFAULT="__DNS1__"
DNS2_DEFAULT="__DNS2__"

HOST_IP="$(get_arg pvm.host_addr || echo "$HOST_IP_DEFAULT")"
GUEST_IP="$(get_arg pvm.guest_addr || echo "$GUEST_IP_DEFAULT")"
GUEST_NETMASK="$(get_arg pvm.guest_netmask || echo "$GUEST_NETMASK_DEFAULT")"
DNS1="$(get_arg pvm.dns1 || echo "$DNS1_DEFAULT")"
DNS2="$(get_arg pvm.dns2 || echo "$DNS2_DEFAULT")"

mount -t proc proc /proc 2>/dev/null || true
mount -t sysfs sysfs /sys 2>/dev/null || true
mount -t devtmpfs devtmpfs /dev 2>/dev/null || true

BB=/usr/local/bin/busybox
if [ -x "$BB" ]; then
  "$BB" ifconfig eth0 "$GUEST_IP" netmask "$GUEST_NETMASK" up || true
  "$BB" route add default gw "$HOST_IP" dev eth0 || true
else
  if command -v ip >/dev/null 2>&1; then
    ip link set eth0 up >/dev/null 2>&1 || true
    ip addr flush dev eth0 >/dev/null 2>&1 || true
    ip addr add "$GUEST_IP/24" dev eth0 >/dev/null 2>&1 || true
    ip route add default via "$HOST_IP" dev eth0 >/dev/null 2>&1 || true
  fi
fi

cat > /etc/resolv.conf <<DNS
nameserver $DNS1
nameserver $DNS2
DNS

mkdir -p /root
touch /root/.bash_history 2>/dev/null || true

if [ -f /root/.bashrc ]; then
  grep -F "HISTFILE=/root/.bash_history" /root/.bashrc >/dev/null 2>&1 || echo "export HISTFILE=/root/.bash_history" >> /root/.bashrc
  grep -F "HISTSIZE=5000" /root/.bashrc >/dev/null 2>&1 || echo "export HISTSIZE=5000" >> /root/.bashrc
  grep -F "HISTFILESIZE=10000" /root/.bashrc >/dev/null 2>&1 || echo "export HISTFILESIZE=10000" >> /root/.bashrc
  grep -F "set -o emacs" /root/.bashrc >/dev/null 2>&1 || echo "set -o emacs" >> /root/.bashrc
fi

export TERM=xterm-256color
export HISTFILE=/root/.bash_history
export HISTSIZE=5000
export HISTFILESIZE=10000

SHELL_BIN="/bin/sh"
SHELL_ARG="-i"
if [ -x /bin/bash ]; then
  SHELL_BIN="/bin/bash"
  SHELL_ARG="-li"
fi

if [ -x "$BB" ] && "$BB" --list 2>/dev/null | grep -qx cttyhack; then
  exec "$BB" cttyhack "$SHELL_BIN" "$SHELL_ARG"
fi

exec "$SHELL_BIN" "$SHELL_ARG"
SCRIPT

sed -i "s|__HOST_IP_DEFAULT__|$HOST_IP_DEFAULT|g" "$BOOT_PATH"
sed -i "s|__GUEST_IP_DEFAULT__|$GUEST_IP_DEFAULT|g" "$BOOT_PATH"
sed -i "s|__GUEST_NETMASK__|$GUEST_NETMASK|g" "$BOOT_PATH"
sed -i "s|__DNS1__|$DNS1|g" "$BOOT_PATH"
sed -i "s|__DNS2__|$DNS2|g" "$BOOT_PATH"

chmod 755 "$BOOT_PATH"

cat > "$MOUNT_POINT/etc/pvm_gunyah_lab_guest_boot_note.txt" <<NOTE
本镜像已启用自动 guest 引导脚本：$BOOTSTRAP_INIT_PATH
功能：自动配网 + DNS + bash 历史 + cttyhack 交互。
如需使用：启动时传 VM_INIT=$BOOTSTRAP_INIT_PATH
NOTE

log_info "guest 引导脚本已安装: $BOOTSTRAP_INIT_PATH"
