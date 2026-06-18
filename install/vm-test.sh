#!/usr/bin/env bash
#
# VM test harness — rehearse the installer in QEMU (UEFI) before touching real
# hardware. Boots the Arch ISO against a blank virtual disk, with this repo
# shared in over 9p so you can run the REAL install scripts unmodified.
#
# Requirements (Arch):  pacman -S qemu-full edk2-ovmf
# Usage:                bash install/vm-test.sh [path-to-arch.iso]
#                       (defaults to the newest archlinux-*.iso in the repo root)
#
set -euo pipefail

log() { printf '\n\033[1;32m==>\033[0m %s\n' "$*"; }
die() { printf '\n\033[1;31m==>\033[0m %s\n' "$*" >&2; exit 1; }

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$REPO_DIR/install/vm-test"
DISK="$WORK/disk.qcow2"
DISK_SIZE="20G"
RAM="4096"
CPUS="$(nproc)"   # use all host cores so guest builds (paru/yambar) are fast

# --- Locate the ISO ---------------------------------------------------------
ISO="${1:-$(ls -t "$REPO_DIR"/archlinux-*.iso 2>/dev/null | head -1 || true)}"
[[ -n "$ISO" && -f "$ISO" ]] || die "No ISO found. Pass one: bash install/vm-test.sh <iso>"

# --- Dependencies -----------------------------------------------------------
command -v qemu-system-x86_64 >/dev/null || die "Install qemu: pacman -S qemu-full"

# Find OVMF UEFI firmware (path differs across edk2 versions).
OVMF_CODE=""
for c in /usr/share/edk2/x64/OVMF_CODE.4m.fd \
         /usr/share/edk2/x64/OVMF_CODE.fd \
         /usr/share/edk2-ovmf/x64/OVMF_CODE.fd \
         /usr/share/OVMF/OVMF_CODE.fd; do
  [[ -f $c ]] && { OVMF_CODE="$c"; break; }
done
[[ -n $OVMF_CODE ]] || die "OVMF firmware not found. Install it: pacman -S edk2-ovmf"
OVMF_VARS_SRC="${OVMF_CODE/CODE/VARS}"

# --- Prepare work dir, disk, and a writable copy of UEFI NVRAM ---------------
# IMPORTANT: the UEFI NVRAM (OVMF_VARS.fd) must PERSIST across runs so a boot
# entry written during install survives a later boot-from-disk. So we only reset
# NVRAM when creating a fresh disk — never clobber it on a reuse run.
mkdir -p "$WORK" "$WORK/shared"   # shared/ is a WRITABLE host<->guest folder
if [[ ! -f $DISK ]]; then
  log "Creating blank $DISK_SIZE virtual disk (+ fresh UEFI NVRAM)"
  qemu-img create -f qcow2 "$DISK" "$DISK_SIZE"
  cp -f "$OVMF_VARS_SRC" "$WORK/OVMF_VARS.fd"
  FRESH=1   # fresh disk: attach the ISO and boot the installer
else
  log "Reusing existing virtual disk ($DISK) and its UEFI NVRAM. Delete the disk to start fresh."
  [[ -f "$WORK/OVMF_VARS.fd" ]] || cp -f "$OVMF_VARS_SRC" "$WORK/OVMF_VARS.fd"
  FRESH=0   # reuse run: boot from disk, do NOT attach the ISO (else it reboots into the ISO)
fi

# Attach the ISO only for a fresh install. On a reuse run we want to boot the
# freshly installed system from disk — keeping the CD in the drive is exactly
# what makes the firmware boot back into the ISO after install.
CDROM=()
if [[ $FRESH -eq 1 ]]; then
  CDROM=(-cdrom "$ISO" -boot menu=on)
else
  CDROM=(-boot menu=on,order=c)
fi

# --- KVM acceleration if available ------------------------------------------
ACCEL=(); [[ -e /dev/kvm && -w /dev/kvm ]] && ACCEL=(-enable-kvm -cpu host) \
  || log "KVM unavailable — running in slow TCG emulation."

if [[ $FRESH -eq 1 ]]; then
cat <<EOF

  Booting the Arch ISO in QEMU (UEFI). Inside the live environment:

    1. (Network is auto-configured via DHCP — verify: ping archlinux.org)
    2. Mount the repo (read-only) and the shared log folder (writable):
         mkdir -p /root/arch-conf /root/shared
         mount -t 9p -o trans=virtio,version=9p2000.L archconf /root/arch-conf
         mount -t 9p -o trans=virtio,version=9p2000.L shared   /root/shared
       (anything written to /root/shared appears on the host at
        install/vm-test/shared/ — dump logs there for inspection)
    3. Run the installer against the virtual disk:
         bash /root/arch-conf/install/v2/install.sh
       At the disk prompt, the virtual disk is  /dev/sda  (the default).
    4. After it finishes:  umount -R /mnt && reboot
       The VM will boot your freshly installed system from disk.

  Close the VM window (or Ctrl-C here) to stop. Disk persists in:
    $DISK

EOF
else
cat <<EOF

  Booting the INSTALLED system from disk (no ISO attached). Expect a login
  prompt. To start over from the live ISO, delete the disk first:
    rm $DISK

  Close the VM window (or Ctrl-C here) to stop.

EOF
fi
read -rp "Press Enter to launch the VM..."

# -boot menu lets you pick CD vs disk; the disk is IDE so it shows as /dev/sda
# (matching the installer's default), and the repo is shared read-only over 9p.
exec qemu-system-x86_64 \
  "${ACCEL[@]}" \
  -m "$RAM" -smp "$CPUS" \
  -machine q35 \
  -drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE" \
  -drive if=pflash,format=raw,file="$WORK/OVMF_VARS.fd" \
  -drive file="$DISK",format=qcow2,if=ide \
  "${CDROM[@]}" \
  -nic user,model=virtio-net-pci \
  -device qemu-xhci -device usb-tablet \
  -virtfs local,path="$REPO_DIR",mount_tag=archconf,security_model=none,readonly=on \
  -virtfs local,path="$WORK/shared",mount_tag=shared,security_model=none \
  -vga virtio -display gtk,grab-on-hover=on
