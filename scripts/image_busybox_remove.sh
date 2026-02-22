#!/system/bin/sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
. "$SCRIPT_DIR/common.sh"

need_root
load_config
ensure_dirs

IMG="${IMG:-$VM_IMAGE}"
TARGET_DIR="${TARGET_DIR:-/usr/local/bin}"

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

TARGET_PATH="$MOUNT_POINT$TARGET_DIR"
rm -f "$TARGET_PATH/busybox" "$TARGET_PATH/ip" "$TARGET_PATH/ifconfig" "$TARGET_PATH/ping" "$TARGET_PATH/nslookup"
rm -f "$MOUNT_POINT/etc/pvm_gunyah_lab_note.txt"

log_info "busybox 注入痕迹已移除: $TARGET_PATH"
