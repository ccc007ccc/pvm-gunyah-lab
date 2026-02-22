#!/system/bin/sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
. "$SCRIPT_DIR/common.sh"

need_root
load_config
ensure_dirs

PURGE_RUNTIME=1
PURGE_LOGS=0
PURGE_ARTIFACTS=0

for arg in "$@"; do
  case "$arg" in
    --purge-logs)
      PURGE_LOGS=1
      ;;
    --purge-artifacts)
      PURGE_ARTIFACTS=1
      ;;
    --all)
      PURGE_LOGS=1
      PURGE_ARTIFACTS=1
      ;;
    --keep-runtime)
      PURGE_RUNTIME=0
      ;;
    *)
      echo "未知参数: $arg" >&2
      echo "支持参数: --purge-logs --purge-artifacts --all --keep-runtime" >&2
      exit 1
      ;;
  esac
done

kill_match() {
  pattern="$1"
  sig="$2"
  for pid in $(pgrep -f "$pattern" 2>/dev/null || true); do
    [ "$pid" = "$$" ] && continue
    [ "$pid" = "$PPID" ] && continue
    kill "-$sig" "$pid" >/dev/null 2>&1 || true
  done
}

# 1) 停止项目相关进程。
kill_match "$PROJECT_ROOT/scripts/run_vm_safe.sh" TERM
kill_match "$PROJECT_ROOT/scripts/net_hot_reload.sh" TERM
kill_match "crosvm.*$(basename "$VM_IMAGE")" TERM
sleep 1
kill_match "$PROJECT_ROOT/scripts/run_vm_safe.sh" KILL
kill_match "$PROJECT_ROOT/scripts/net_hot_reload.sh" KILL
kill_match "crosvm.*$(basename "$VM_IMAGE")" KILL

# 2) 清理网络与状态。
if [ "$PURGE_RUNTIME" = "1" ]; then
  "$SCRIPT_DIR/net_safe_down.sh" >/dev/null 2>&1 || true
  [ -f "$HOT_RELOAD_PID_FILE" ] && rm -f "$HOT_RELOAD_PID_FILE"
  [ -f "$HOT_RELOAD_LOG_FILE" ] && rm -f "$HOT_RELOAD_LOG_FILE"
  [ -f "$STATE_FILE" ] && rm -f "$STATE_FILE"
fi

# 3) 清理挂载点（仅本项目固定路径）。
for m in "$MOUNT_POINT" /data/local/tmp/pvm-gunyah-lab-mnt-check /data/local/tmp/pvm-gunyah-lab-mnt-check2; do
  if mount | grep -q " $m "; then
    umount "$m" >/dev/null 2>&1 || true
  fi
done

# 4) 可选清理日志。
if [ "$PURGE_LOGS" = "1" ]; then
  rm -f "$LOG_DIR"/*.txt "$LOG_DIR"/*.log "$LOG_DIR"/*.md "$LOG_DIR"/.guest_cmd_* 2>/dev/null || true
fi

# 5) 可选清理镜像与二进制。
if [ "$PURGE_ARTIFACTS" = "1" ]; then
  rm -f "$VM_IMAGE" 2>/dev/null || true
  rm -f "$PROJECT_ROOT/artifacts/images"/* 2>/dev/null || true
  rm -f "$PROJECT_ROOT/artifacts/bin"/* 2>/dev/null || true
  touch "$PROJECT_ROOT/artifacts/bin/.gitkeep"
fi

log_info "安全清理完成: purge_runtime=$PURGE_RUNTIME purge_logs=$PURGE_LOGS purge_artifacts=$PURGE_ARTIFACTS"
