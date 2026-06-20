#!/usr/bin/env bash
#
# v2 — STAGE 2: configure the system (runs inside arch-chroot).
# Base config + the official-repo package layer (Sway desktop, audio, dev tools)
# matching README's tool tree. AUR bits + dotfiles come later in post-install.sh.
# No LUKS by design.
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

# Repo lives in the user's home so post-install.sh (stage 3) runs after reboot
# and its dotfile symlinks resolve to a persistent path (~/arch-conf/config/*).
cp -r /root/arch-conf "/home/$USERNAME/arch-conf"
chown -R "$USERNAME:$USERNAME" "/home/$USERNAME/arch-conf"

# --- Packages (official repos) ----------------------------------------------
# Mirrors README's tool tree. AUR-only bits (Hack Nerd Font, yambar) come later.
log "Installing packages from official repos"
pacman -S --noconfirm --needed \
  `# Graphics (Intel HD 4000 / Ivy Bridge) + base utils` \
  mesa libva-intel-driver man-pages man-db xdg-user-dirs efibootmgr \
  `# Dev base needed for paru/AUR builds in post-install` \
  git base-devel \
  `# zram swap (low-RAM machine)` \
  zram-generator \
  `# Wayland / Sway desktop (yambar is AUR-only — post-install)` \
  sway swaybg swaylock swayidle foot fuzzel mako libnotify \
  `# Login` \
  greetd greetd-tuigreet \
  `# Audio (PipeWire)` \
  pipewire wireplumber pipewire-pulse pipewire-alsa \
  `# Bluetooth` \
  bluez bluez-utils \
  `# Security: firewall + CVE checks + VPN` \
  ufw arch-audit wireguard-tools \
  `# Fonts (plain Hack now; Nerd-patched via AUR in post-install)` \
  ttf-hack noto-fonts noto-fonts-emoji \
  `# Screenshots / clipboard` \
  grim slurp wl-clipboard \
  `# Power / thermal (AC-only: brightness + Intel thermal + sensors)` \
  brightnessctl thermald lm_sensors \
  `# Files + glue (polkit lets sway escalate for session/privilege)` \
  pcmanfm gvfs polkit lxqt-policykit xdg-desktop-portal xdg-desktop-portal-wlr \
  `# Everyday apps` \
  firefox zathura zathura-pdf-mupdf imv mpv unzip zip p7zip \
  `# Terminal / editor` \
  tmux neovim \
  `# Dev toolchain (Rust + C++)` \
  rustup rust-analyzer clang cmake gdb \
  `# CLI quality-of-life` \
  ripgrep fd fzf bat eza jq curl wget btop openssh

# --- zram (swap in RAM — suits a low-RAM machine) ---------------------------
log "Configuring zram swap"
cat > /etc/systemd/zram-generator.conf <<'EOF'
[zram0]
zram-size = ram / 2
compression-algorithm = zstd
EOF
# Tune the VM for zram (fast, compressed): swap eagerly instead of reclaiming page
# cache, and disable readahead (Arch wiki zram recommendations).
cat > /etc/sysctl.d/99-zram.conf <<'EOF'
vm.swappiness = 180
vm.watermark_boost_factor = 0
vm.watermark_scale_factor = 125
vm.page-cluster = 0
EOF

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

# --- Services ---------------------------------------------------------------
log "Enabling services"
systemctl enable NetworkManager.service
systemctl enable bluetooth.service
systemctl enable thermald.service
systemctl enable greetd.service
systemctl enable ufw.service
systemctl enable systemd-timesyncd.service   # keep clock synced (TLS/git/portals)
systemctl enable fstrim.timer                 # periodic SSD TRIM

# Firewall: default-deny incoming. We WRITE the policy here but can't run
# `ufw enable` in a chroot (it loads rules into the live kernel and fails). Instead
# flip ENABLED=yes directly — otherwise ufw.service's init is a no-op on boot and
# the firewall silently stays OFF. ufw.service then enforces on first boot.
log "Configuring ufw (default deny incoming, enabled)"
ufw default deny incoming
ufw default allow outgoing
sed -i 's/^ENABLED=no/ENABLED=yes/' /etc/ufw/ufw.conf
# PipeWire/WirePlumber are socket-activated per-user (enabled in post-install).

# --- greetd: launch Sway via tuigreet ---------------------------------------
log "Configuring greetd to start Sway"
install -d /etc/greetd
cat > /etc/greetd/config.toml <<EOF
[terminal]
vt = 1

[default_session]
command = "tuigreet --time --remember --cmd sway"
user = "greeter"
EOF

log "v2 chroot done — exit, umount, reboot. Expect the tuigreet login (Sway)."
