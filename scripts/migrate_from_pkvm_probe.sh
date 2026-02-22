#!/system/bin/sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
. "$SCRIPT_DIR/common.sh"

load_config
ensure_dirs

OLD_BASE="${OLD_BASE:-/data/data/com.termux/files/home/pkvm_probe/safe_test}"

if [ ! -d "$OLD_BASE" ]; then
  echo "未找到旧目录: $OLD_BASE" >&2
  exit 1
fi

mkdir -p "$PROJECT_ROOT/artifacts/bin" "$PROJECT_ROOT/artifacts/images"

copy_if_exists() {
  src="$1"
  dst="$2"
  if [ -f "$src" ]; then
    cp -f "$src" "$dst"
    echo "迁移: $src -> $dst"
  fi
}

copy_if_exists "$OLD_BASE/bin/kernel.poly.v0.0.3" "$PROJECT_ROOT/artifacts/bin/kernel.poly.v0.0.3"
copy_if_exists "$OLD_BASE/bin/kernel.poly.v0.0.2" "$PROJECT_ROOT/artifacts/bin/kernel.poly.v0.0.2"
copy_if_exists "$OLD_BASE/bin/busybox.static.aarch64" "$PROJECT_ROOT/artifacts/bin/busybox.static.aarch64"
copy_if_exists "$OLD_BASE/images/ubuntu-base-24.04.3-base-arm64.tar.gz" "$PROJECT_ROOT/artifacts/images/ubuntu-base-24.04.3-base-arm64.tar.gz"

if [ -f /data/local/tmp/u30-ubuntu-24.04.3.img ]; then
  ln -sfn /data/local/tmp/u30-ubuntu-24.04.3.img "$PROJECT_ROOT/artifacts/images/active-ubuntu-30g.img"
  echo "已创建活动镜像软链: artifacts/images/active-ubuntu-30g.img"

  if ln -sfn /data/local/tmp/u30-ubuntu-24.04.3.img /data/local/tmp/pvm-gunyah-lab-ubuntu-30g.img 2>/dev/null; then
    echo "已创建运行默认镜像软链: /data/local/tmp/pvm-gunyah-lab-ubuntu-30g.img"
  else
    echo "提示: 无法写入 /data/local/tmp，首次运行请手工指定 VM_IMAGE"
  fi
fi

echo "迁移完成"
