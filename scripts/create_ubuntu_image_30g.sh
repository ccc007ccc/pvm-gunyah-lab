#!/system/bin/sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
. "$SCRIPT_DIR/common.sh"

need_root
load_config
ensure_dirs

ROOTFS_TAR="${ROOTFS_TAR:-$PROJECT_ROOT/artifacts/images/ubuntu-base-24.04.3-base-arm64.tar.gz}"
IMG_PATH="${IMG_PATH:-$VM_IMAGE}"
IMG_SIZE_GB="${IMG_SIZE_GB:-30}"
MNT="$MOUNT_POINT"

ensure_file_exists "$ROOTFS_TAR" "缺少 rootfs 压缩包"

target_dir="$(dirname "$IMG_PATH")"
mkdir -p "$target_dir"

avail_kb="$(df -Pk "$target_dir" | awk 'NR==2 {print $4}')"
need_kb="$((IMG_SIZE_GB * 1024 * 1024 + 1024 * 1024))"
if [ "$avail_kb" -lt "$need_kb" ]; then
  echo "空间不足: 可用 ${avail_kb}KB, 需要约 ${need_kb}KB" >&2
  exit 1
fi

if [ -f "$IMG_PATH" ]; then
  echo "目标镜像已存在: $IMG_PATH" >&2
  echo "如需重建，请先删除旧镜像" >&2
  exit 1
fi

LOOP_DEV=""
MOUNTED=0
cleanup() {
  set +e
  sync
  if [ "$MOUNTED" = "1" ]; then
    umount "$MNT" >/dev/null 2>&1 || true
  fi
  if [ -n "$LOOP_DEV" ]; then
    losetup -d "$LOOP_DEV" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT INT TERM

mkdir -p "$MNT"
truncate -s "${IMG_SIZE_GB}G" "$IMG_PATH"
if command -v mkfs.ext4 >/dev/null 2>&1; then
  mkfs.ext4 -F "$IMG_PATH" >/dev/null
elif [ -x /system/bin/mke2fs ]; then
  /system/bin/mke2fs -t ext4 -F "$IMG_PATH" >/dev/null
else
  echo "缺少 ext4 格式化命令（mkfs.ext4 或 /system/bin/mke2fs）" >&2
  exit 1
fi

LOOP_DEV="$(losetup -f --show "$IMG_PATH")"
mount -t ext4 -o rw "$LOOP_DEV" "$MNT"
MOUNTED=1

tar -xpf "$ROOTFS_TAR" -C "$MNT"
sync

log_info "镜像创建完成: $IMG_PATH"
log_info "大小: ${IMG_SIZE_GB}G"
log_info "rootfs: $ROOTFS_TAR"
