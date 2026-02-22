#!/system/bin/sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
. "$SCRIPT_DIR/common.sh"

need_root
load_config
ensure_dirs

IMG="${IMG:-$VM_IMAGE}"
BUSYBOX_BIN="${BUSYBOX_BIN:-$PROJECT_ROOT/artifacts/bin/busybox.static.aarch64}"
TARGET_DIR="${TARGET_DIR:-/usr/local/bin}"
FORCE_OVERWRITE="${FORCE_OVERWRITE:-0}"

ensure_file_exists "$IMG" "缺少镜像"
ensure_file_exists "$BUSYBOX_BIN" "缺少 busybox 静态二进制"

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
mkdir -p "$TARGET_PATH"

if [ -e "$TARGET_PATH/busybox" ] && [ "$FORCE_OVERWRITE" != "1" ]; then
  echo "目标已存在: $TARGET_PATH/busybox" >&2
  echo "如需覆盖请设置 FORCE_OVERWRITE=1" >&2
  exit 1
fi

cp "$BUSYBOX_BIN" "$TARGET_PATH/busybox"
chmod 755 "$TARGET_PATH/busybox"
ln -sf busybox "$TARGET_PATH/ip"
ln -sf busybox "$TARGET_PATH/ifconfig"
ln -sf busybox "$TARGET_PATH/ping"
ln -sf busybox "$TARGET_PATH/nslookup"

cat > "$MOUNT_POINT/etc/pvm_gunyah_lab_note.txt" <<NOTE
本文件由 pvm-gunyah-lab 注入。
用途：提供最小网络调试工具（busybox）。
回滚：执行 scripts/image_busybox_remove.sh
NOTE

log_info "busybox 注入完成: $TARGET_PATH"
