#!/system/bin/sh
set -eu

HOME_DIR="${HOME:-/data/data/com.termux/files/home}"
BASHRC="$HOME_DIR/.bashrc"
PROJECT_ROOT="/data/data/com.termux/files/home/pvm-gunyah-lab"

START_MARK="# >>> pvm-gunyah-lab >>>"
END_MARK="# <<< pvm-gunyah-lab <<<"

BLOCK="$(cat <<'BLOCK_EOF'
# >>> pvm-gunyah-lab >>>
export PVM_GUNYAH_LAB_HOME="/data/data/com.termux/files/home/pvm-gunyah-lab"
export PVM_GUNYAH_VM_IMAGE="/data/local/tmp/pvm-gunyah-lab-ubuntu-30g.img"

alias pvm-install='su -c "VM_IMAGE=/data/local/tmp/pvm-gunyah-lab-ubuntu-30g.img sh /data/data/com.termux/files/home/pvm-gunyah-lab/scripts/install_persistent_ubuntu.sh"'
alias pvm-start='su -c "VM_IMAGE=/data/local/tmp/pvm-gunyah-lab-ubuntu-30g.img VM_INIT=/usr/local/sbin/pvm_guest_boot.sh HOT_RELOAD=1 sh /data/data/com.termux/files/home/pvm-gunyah-lab/scripts/run_vm_safe.sh"'
alias pvm-stop='su -c "sh /data/data/com.termux/files/home/pvm-gunyah-lab/scripts/safe_remove_all.sh"'
alias pvm-net-test='su -c "VM_IMAGE=/data/local/tmp/pvm-gunyah-lab-ubuntu-30g.img sh /data/data/com.termux/files/home/pvm-gunyah-lab/scripts/test_network_regression.sh"'
alias pvm-autonet-test='su -c "VM_IMAGE=/data/local/tmp/pvm-gunyah-lab-ubuntu-30g.img GUEST_BOOT_INIT=/usr/local/sbin/pvm_guest_boot.sh sh /data/data/com.termux/files/home/pvm-gunyah-lab/scripts/test_guest_autonet_bootstrap.sh"'
alias pvm-state='su -c "cat /data/local/tmp/pvm-gunyah-lab-state/network.env 2>/dev/null || echo no-state"'
# <<< pvm-gunyah-lab <<<
BLOCK_EOF
)"

if [ ! -f "$BASHRC" ]; then
  touch "$BASHRC"
fi

if grep -F "$START_MARK" "$BASHRC" >/dev/null 2>&1; then
  tmpf="${BASHRC}.tmp.$$"
  awk -v s="$START_MARK" -v e="$END_MARK" '
    $0==s {inblk=1; next}
    $0==e {inblk=0; next}
    !inblk {print}
  ' "$BASHRC" > "$tmpf"
  cat "$tmpf" > "$BASHRC"
  rm -f "$tmpf"
fi

{
  echo
  echo "$BLOCK"
} >> "$BASHRC"

echo "已写入 $BASHRC"
echo "请执行: source $BASHRC"
echo "可用命令: pvm-install / pvm-start / pvm-stop / pvm-net-test / pvm-autonet-test / pvm-state"
