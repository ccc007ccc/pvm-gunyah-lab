#!/system/bin/sh
set -eu

APPLY=0
if [ "${1:-}" = "--apply" ]; then
  APPLY=1
fi

missing_pkgs=""

need_pkg() {
  cmd="$1"
  pkg="$2"
  if ! command -v "$cmd" >/dev/null 2>&1; then
    case " $missing_pkgs " in
      *" $pkg "*) ;;
      *) missing_pkgs="$missing_pkgs $pkg" ;;
    esac
  fi
}

# 仅检查 termux 常见用户态命令。
need_pkg awk gawk
need_pkg sha256sum coreutils
need_pkg timeout coreutils
need_pkg losetup util-linux
need_pkg mount util-linux
need_pkg umount util-linux
need_pkg tar tar
need_pkg sed sed
need_pkg grep grep

if ! command -v mkfs.ext4 >/dev/null 2>&1 && [ ! -x /system/bin/mke2fs ]; then
  case " $missing_pkgs " in
    *" e2fsprogs "*) ;;
    *) missing_pkgs="$missing_pkgs e2fsprogs" ;;
  esac
fi

if [ -z "$missing_pkgs" ]; then
  echo "依赖检查通过：无需安装"
  exit 0
fi

echo "缺少依赖包:$missing_pkgs"
if [ "$APPLY" = "1" ]; then
  pkg update -y
  # shellcheck disable=SC2086
  pkg install -y $missing_pkgs
  echo "安装完成"
else
  echo "可执行：pkg install -y$missing_pkgs"
fi
