#!/usr/bin/env bash
#
# v2 — STAGE 2: configure the minimal system (runs inside arch-chroot).
# Goal: a bootable system that reaches a console login. No LUKS, no packages.
#
set -euo pipefail

log() { printf '\n\033[1;32m==>\033[0m %s\n' "$*"; }
die() { printf '\n\033[1;31m==>\033[0m %s\n' "$*" >&2; exit 1; }

: "${HOSTNAME:?}" "${USERNAME:?}" "${TIMEZONE:?}" "${LOCALE:?}" "${KEYMAP:?}" "${ROOT_PART:?}"

# --- Time / locale / hostname ----------------------------------------------
log "Time, locale, hostname"
ln -sf "/usr/share/zoneinfo/$TIMEZONE" /etc/localtime
hwclock --systohc
sed -i "s/^#\(${LOCALE} UTF-8\)/\1/" /etc/locale.gen
locale-gen
echo "LANG=$LOCALE"  > /etc/locale.conf
echo "KEYMAP=$KEYMAP" > /etc/vconsole.conf
echo "$HOSTNAME" > /etc/hostname
cat > /etc/hosts <<EOF
127.0.0.1   localhost
::1         localhost
127.0.1.1   $HOSTNAME.localdomain $HOSTNAME
EOF

# --- Users ------------------------------------------------------------------
# Groups: wheel (sudo), video (backlight), input, audio, storage, network.
log "User + passwords"
useradd -m -G wheel,video,input,audio,storage,network "$USERNAME"
echo '%wheel ALL=(ALL:ALL) ALL' > /etc/sudoers.d/10-wheel
chmod 440 /etc/sudoers.d/10-wheel
visudo -cf /etc/sudoers.d/10-wheel   # validate; aborts on syntax error
# Loop until set: a confirmation typo makes passwd exit nonzero, which under
# `set -e` would abort the install mid-config and leave a half-built system.
echo "Set ROOT password:";      until passwd; do echo "  try again"; done
echo "Set $USERNAME password:"; until passwd "$USERNAME"; do echo "  try again"; done

# --- initramfs (default hooks — NO encrypt in v2) ---------------------------
log "mkinitcpio"
mkinitcpio -P

# --- Bootloader: systemd-boot via direct copy -------------------------------
# Plain root (no LUKS): root by filesystem UUID, rw.
log "systemd-boot"
ROOT_UUID=$(blkid -s UUID -o value "$ROOT_PART")
CMDLINE="root=UUID=$ROOT_UUID rw"

SDBOOT=/usr/lib/systemd/boot/efi/systemd-bootx64.efi
[[ -f $SDBOOT ]] || die "systemd-boot binary missing ($SDBOOT)."
install -Dm644 "$SDBOOT" /boot/EFI/systemd/systemd-bootx64.efi
install -Dm644 "$SDBOOT" /boot/EFI/BOOT/BOOTX64.EFI      # removable-media fallback
# Register a real NVRAM boot entry ("Linux Boot Manager") and make it first in
# BootOrder — otherwise firmware falls back to whatever it finds (e.g. a CD still
# in the drive), which is exactly why a reboot lands back in the ISO. NVRAM now
# persists across VM runs (vm-test.sh keeps OVMF_VARS.fd), so variables are safe.
if ! bootctl --esp-path=/boot install --graceful; then
  log "bootctl install (with NVRAM) failed — retrying --no-variables; BOOTX64.EFI fallback is in place."
  bootctl --esp-path=/boot install --no-variables --graceful \
    || log "bootctl best-effort returned nonzero (ignored — binaries in place)."
fi

install -d /boot/loader/entries
cat > /boot/loader/loader.conf <<'EOF'
default arch.conf
timeout 3
console-mode max
editor no
EOF
# Primary entry + a fallback initramfs entry for recovery.
write_entry() {  # name title initramfs
  cat > "/boot/loader/entries/$1.conf" <<EOF
title   $2
linux   /vmlinuz-linux-lts
initrd  /intel-ucode.img
initrd  /$3
options $CMDLINE
EOF
}
write_entry arch          "Arch Linux (LTS) — v2 minimal" initramfs-linux-lts.img
write_entry arch-fallback "Arch Linux (LTS, fallback)"    initramfs-linux-lts-fallback.img

# Verify the bootloader actually landed.
for f in /boot/EFI/BOOT/BOOTX64.EFI /boot/loader/entries/arch.conf \
         /boot/vmlinuz-linux-lts /boot/initramfs-linux-lts.img; do
  [[ -f $f ]] || die "Boot verification failed: missing $f"
done
log "Bootloader verified."

# --- Network ----------------------------------------------------------------
log "Enable NetworkManager"
systemctl enable NetworkManager.service

log "v2 chroot done — exit, umount, reboot. Expect a login prompt."
