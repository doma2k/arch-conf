#!/usr/bin/env bash
#
# System-transfer helper around a removable medium (SD/USB). Two jobs:
#
#   sd-transfer.sh backup  <medium>   # on the CURRENT system: stash keys/configs/
#                                      # data + a live-ISO bootstrap onto the card
#   sd-transfer.sh restore <medium>   # on the NEW system: put that data back
#
# The card then doubles as the install trigger: boot the Arch USB, mount this card,
# run  arch-conf-boot/bootstrap.sh  — it sets up the ssh key, clones arch-conf, and
# starts the installer. (Toolchains/caches are excluded — they regenerate.)
#
# SECURITY: the archive holds ssh + gpg keys (and any wallet dirs you add) in the
# CLEAR on an exFAT card. Keep the card safe; encrypt it (zuluCrypt/gpg) if it travels.
#
set -euo pipefail

# What travels. Relative to $HOME; missing paths are skipped. Deliberately minimal:
# essential keys + a few app profiles + crypto wallets. General system/shell/git
# config is NOT carried — the new machine is configured fresh by this repo.
# Excluded on purpose: ~/.local/share/darkfi/{darkfid,darkirc*} (regenerable node/
# chat data, ~800M) and ~/.logos-blockchain-circuits (public zk keys, regenerable).
ITEMS=(
  .ssh .gnupg                  # essential keys (ssh + gpg)
  .gitconfig .config/git       # git identity (so you can commit/push on the new box)
  .claude .claude.json         # Claude
  .config/discord              # Discord
  .config/halloy               # Halloy
  .config/mozilla              # Firefox profile (this system uses XDG path, not ~/.mozilla)
  .config/darkfi               # darkfi config (+ darkirc identity key)
  .local/share/darkfi/drk      # darkfi WALLET (crypto — irreplaceable)
  .config/Logos                # logos config (no on-disk wallet found)
)

# Regenerable junk inside the items above — caches and the auto-updated Discord
# electron binaries (~1G, redownloaded on launch). Cuts the archive from ~1.7G
# to ~80M. Login tokens / settings live elsewhere and are kept.
EXCLUDES=(
  '.config/discord/app-*'          # electron app binaries (~1G)
  '.config/discord/Cache'
  '.config/discord/logs'
  '.config/discord/download'
  '*/Code Cache' '*/GPUCache' '*/Dawn*Cache' '*/Cache_Data'
  '.config/mozilla/firefox/*/storage/default'   # site IndexedDB (chess.com, ...)
  '.config/mozilla/firefox/*/storage/permanent' # browser-internal idb
  '.config/mozilla/firefox/*/cache2'
)

# Configs the install auto-restores (subset of the archive) — see post-install.sh.
# Includes ssh key + git identity so you can push directly after post-install.
AUTO_RESTORE=(.ssh .gitconfig .config/git .claude .claude.json
              .config/discord .config/halloy .config/mozilla)

BOOT_DIR="arch-conf-boot"
ARCHIVE_REL="$BOOT_DIR/transfer.tar.zst"
REPO_SSH="git@github.com:doma2k/arch-conf.git"

log() { printf '\n\033[1;32m==>\033[0m %s\n' "$*"; }
die() { printf '\n\033[1;31m==>\033[0m %s\n' "$*" >&2; exit 1; }

cmd="${1:-}"; dest="${2:-}"
[[ $EUID -ne 0 ]] || die "run as your normal user, not root."
[[ -n $dest ]] || die "usage: $0 {backup|restore} <medium-path>"

case "$cmd" in
backup)
  [[ -d $dest ]] || die "not a directory (is the card mounted?): $dest"
  install -d "$dest/$BOOT_DIR"

  present=()
  for i in "${ITEMS[@]}"; do [[ -e "$HOME/$i" ]] && present+=("$i"); done
  [[ ${#present[@]} -gt 0 ]] || die "nothing to back up."
  log "Archiving ${#present[@]} items -> $dest/$ARCHIVE_REL"
  printf '   - %s\n' "${present[@]}"
  ex=(); for e in "${EXCLUDES[@]}"; do ex+=(--exclude="$e"); done
  tar --zstd "${ex[@]}" -C "$HOME" -cpf "$dest/$ARCHIVE_REL" "${present[@]}"

  # ssh key also dropped plainly so bootstrap.sh can read it before the archive exists.
  install -d -m 700 "$dest/$BOOT_DIR/ssh"
  cp "$HOME/.ssh/id_ed25519"     "$dest/$BOOT_DIR/ssh/" 2>/dev/null || die "no ~/.ssh/id_ed25519"
  cp "$HOME/.ssh/id_ed25519.pub" "$dest/$BOOT_DIR/ssh/" 2>/dev/null || true

  cat > "$dest/$BOOT_DIR/bootstrap.sh" <<BS
#!/bin/bash
# Run from the Arch live ISO (after networking is up). Sets up the ssh key, clones
# arch-conf, and launches the installer.
set -e
HERE="\$(cd "\$(dirname "\$0")" && pwd)"
install -d -m 700 ~/.ssh
if [ -f "\$HERE/ssh/id_ed25519" ]; then          # plain key dropped beside bootstrap
  cp "\$HERE/ssh/id_ed25519"     ~/.ssh/
  cp "\$HERE/ssh/id_ed25519.pub" ~/.ssh/ 2>/dev/null || true
else                                             # old card: pull key from the archive
  tar --zstd -C ~ -xpf "\$HERE/transfer.tar.zst" .ssh/id_ed25519 .ssh/id_ed25519.pub 2>/dev/null \
    || { echo "no ssh key on card (neither ssh/ nor in transfer.tar.zst)"; exit 1; }
fi
chmod 600 ~/.ssh/id_ed25519
ssh -o StrictHostKeyChecking=accept-new -T git@github.com 2>&1 | grep -i 'successfully\|hi ' || true
git clone $REPO_SSH ~/arch-conf
echo; echo "Repo at ~/arch-conf — starting installer."
exec bash ~/arch-conf/install/v2/install.sh
BS
  chmod +x "$dest/$BOOT_DIR/bootstrap.sh"

  cat > "$dest/$BOOT_DIR/INSTALL.txt" <<'TXT'
arch-conf — install instructions
================================
You need: this SD card + the Arch ISO USB stick.
Flow: steps 1-4 give a booting BASE system; step 5 finishes the full desktop.
(There's a reboot in the middle — the desktop can't be set up from the USB.)

1. Boot the target from the USB (UEFI mode). Wait for the root@archiso prompt.

2. Get online:
     wired  -> usually automatic
     wifi   -> iwctl
                 station wlan0 connect <SSID>
                 exit
   verify: ping -c1 archlinux.org

3. Mount THIS card and run the bootstrap:
     lsblk                      # find the card's partition, e.g. /dev/mmcblk0p1
     mkdir -p /mnt/sd
     mount /dev/mmcblk0p1 /mnt/sd
     /mnt/sd/arch-conf-boot/bootstrap.sh
   (finds the ssh key on the card -- from ssh/ or, on older cards, out of
    transfer.tar.zst -> you'll type its passphrase -> clones the repo ->
    starts the installer; it prompts for hostname/user/disk[DESTRUCTIVE]/passwords)

4. When it says done:
     umount -R /mnt && reboot   (pull the USB so it boots from disk)

5. After reboot: log in, get online (nmtui), then:
     mkdir -p /mnt/sd && mount /dev/mmcblk0p1 /mnt/sd   # card again
     ~/arch-conf/install/post-install.sh
   (AUR + dotfiles; auto-restores Claude/Discord/Halloy/Firefox from the card)

   Full data restore (darkfi wallet, gpg, ssh, ...):
     ~/arch-conf/install/sd-transfer.sh restore /mnt/sd
   (prompts for the ssh/gpg passphrase again as it unpacks the keys)

Keep this card safe — it holds your ssh/gpg keys and darkfi wallet.
TXT
  sync
  log "Done. Card ready. Instructions written to $BOOT_DIR/INSTALL.txt"
  echo "   On the target: boot the Arch USB, mount the card, run $BOOT_DIR/bootstrap.sh"
  ;;

restore)
  [[ -f "$dest/$ARCHIVE_REL" ]] || die "no archive at $dest/$ARCHIVE_REL"
  log "Restoring everything from $dest/$ARCHIVE_REL into $HOME"
  tar --zstd -C "$HOME" -xpf "$dest/$ARCHIVE_REL"
  chmod 700 "$HOME/.ssh" 2>/dev/null || true
  chmod 600 "$HOME/.ssh/id_ed25519" 2>/dev/null || true
  log "Restored. Re-login (or restart the apps) to pick up the configs."
  ;;

*) die "usage: $0 {backup|restore} <medium-path>" ;;
esac
