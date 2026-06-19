#!/usr/bin/env bash
#
# v2 — STAGE 1: minimal bootable Arch (run from the live ISO).
#
# Deliberately tiny: UEFI + GPT + plain ext4 + base system + kernel +
# NetworkManager. NO desktop, NO extra packages. The ONLY goal is to reach a
# console login prompt after reboot. Once this is proven to boot, we layer on
# packages incrementally. (This system uses no disk encryption by design.)
#
# !! DESTRUCTIVE !! Wipes the target disk.  Run:  bash install/v2/install.sh
#
set -euo pipefail

# Fixed config (per-machine disk/host/user are prompted below).
TIMEZONE="Europe/Kyiv"
LOCALE="en_US.UTF-8"
KEYMAP="us"
EFI_SIZE="512MiB"
DEFAULT_DISK="/dev/sda"

log()  { printf '\n\033[1;32m==>\033[0m %s\n' "$*"; }
warn() { printf '\n\033[1;33m==>\033[0m %s\n' "$*"; }
die()  { printf '\n\033[1;31m==>\033[0m %s\n' "$*" >&2; exit 1; }

# --- Checks -----------------------------------------------------------------
[[ $EUID -eq 0 ]] || die "Run as root (live ISO)."
[[ -d /sys/firmware/efi/efivars ]] || die "Not UEFI — boot the ISO in UEFI mode."
ping -c1 -W3 archlinux.org &>/dev/null || die "No network (connect with iwctl first)."

# --- Prompts ----------------------------------------------------------------
# bash pre-sets $HOSTNAME (and the live env may export USERNAME); unset both or
# the -z/regex guards below would silently skip the prompt and use that value.
unset HOSTNAME USERNAME
while [[ -z "${HOSTNAME:-}" ]]; do read -rp "Hostname: " HOSTNAME; done
while [[ ! "${USERNAME:-}" =~ ^[a-z_][a-z0-9_-]*$ ]]; do read -rp "Username: " USERNAME; done
echo; echo "Disks:"; lsblk -d -o NAME,SIZE,MODEL
while :; do
  read -rp "Target disk to WIPE [$DEFAULT_DISK]: " DISK; DISK="${DISK:-$DEFAULT_DISK}"
  [[ -b $DISK ]] && break || echo "  not a block device: $DISK"
done
warn "About to ERASE $DISK."
read -rp "Type the disk path again to confirm: " c; [[ "$c" == "$DISK" ]] || die "Mismatch — aborted."

# --- Partition: GPT [EFI 512M] + [root ext4] --------------------------------
log "Partitioning $DISK"
timedatectl set-ntp true
parted -s "$DISK" \
  mklabel gpt \
  mkpart EFI  fat32 1MiB "$EFI_SIZE" \
  set 1 esp on \
  mkpart root ext4  "$EFI_SIZE" 100%

if [[ $DISK == *nvme* || $DISK == *mmcblk* ]]; then P="p"; else P=""; fi
EFI_PART="${DISK}${P}1"
ROOT_PART="${DISK}${P}2"

# --- Format + mount ---------------------------------------------------------
log "Formatting"
mkfs.fat -F32 "$EFI_PART"
mkfs.ext4 -F "$ROOT_PART"
log "Mounting"
mount "$ROOT_PART" /mnt
mount --mkdir "$EFI_PART" /mnt/boot

# --- Mirrors ----------------------------------------------------------------
# Refresh from fast, current mirrors instead of the ISO's stale order. Best-effort.
log "Refreshing mirrorlist (reflector)"
reflector --age 12 --protocol https --sort rate --latest 20 --save /etc/pacman.d/mirrorlist \
  || warn "reflector failed — keeping the ISO's existing mirrorlist."

# --- Keyring ----------------------------------------------------------------
# A months-old ISO ships a stale keyring; pacstrap then fails signature checks on
# current packages. Refresh it first (its install hook re-imports the keys).
log "Refreshing archlinux-keyring"
pacman -Sy --noconfirm archlinux-keyring \
  || warn "keyring refresh failed — pacstrap may hit signature errors."

# --- Base system (minimal) --------------------------------------------------
# Speed up the big download on slow hardware (live ISO now, installed system after).
sed -i 's/^#\?ParallelDownloads.*/ParallelDownloads = 10/' /etc/pacman.conf
log "pacstrap (minimal base)"
pacstrap -K /mnt base linux-lts linux-firmware intel-ucode \
  networkmanager sudo vim
sed -i 's/^#\?ParallelDownloads.*/ParallelDownloads = 10/' /mnt/etc/pacman.conf

# --- fstab ------------------------------------------------------------------
log "fstab"
genfstab -U /mnt >> /mnt/etc/fstab
cat /mnt/etc/fstab           # echo it so we can see exactly what was generated

# --- Copy the repo into the new system --------------------------------------
# Drop scripts + config/ + assets into /root/arch-conf so post-install.sh can run
# on the metal after reboot and its dotfile symlinks point at a PERSISTENT path.
# Copy ONLY source paths — never the repo root's multi-GB ISO or vm-test/ disk.
log "Copying repo into new system"
SRC="$(cd "$(dirname "$0")/../.." && pwd)"     # repo root (from install/v2)
DEST=/mnt/root/arch-conf
install -d "$DEST/install/v2" "$DEST/install/assets"
cp "$SRC"/install/v2/*.sh         "$DEST/install/v2/"
cp "$SRC"/install/post-install.sh "$DEST/install/"
[[ -d "$SRC/config" ]] && cp -r "$SRC/config" "$DEST/"
cp -r "$SRC"/install/assets/.     "$DEST/install/assets/" 2>/dev/null || true

# --- Hand off to chroot -----------------------------------------------------
log "Entering chroot"
arch-chroot /mnt /usr/bin/env \
  HOSTNAME="$HOSTNAME" USERNAME="$USERNAME" TIMEZONE="$TIMEZONE" \
  LOCALE="$LOCALE" KEYMAP="$KEYMAP" ROOT_PART="$ROOT_PART" \
  bash /root/arch-conf/install/v2/chroot.sh

log "Done. Now:  umount -R /mnt && reboot   (expect a console login prompt)"
