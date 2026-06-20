#!/usr/bin/env bash
#
# Arch Linux install — STAGE 3 (run AFTER first reboot, as your normal user).
#
# Bootstraps the AUR helper (paru), installs AUR-only packages (Hack Nerd Font),
# sets up the Rust toolchain, enables the per-user audio stack, and deploys the
# dotfiles from this repo's config/ folder.
#
set -euo pipefail

log() { printf '\n\033[1;32m==>\033[0m %s\n' "$*"; }
die() { printf '\n\033[1;31m==>\033[0m %s\n' "$*" >&2; exit 1; }

[[ $EUID -ne 0 ]] || die "Run as your normal user, NOT root."
REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"

# --- Network check ----------------------------------------------------------
# This stage fetches paru, AUR packages, and the Rust toolchain — it needs
# internet. After a fresh install you must connect first (e.g. `nmtui`).
ping -c1 -W3 archlinux.org &>/dev/null || \
  die "No network. Connect first: run 'nmtui' (or 'nmcli device wifi connect ...'), then re-run."

# --- Keyring + full system upgrade ------------------------------------------
# Two problems this avoids: (1) a stale ISO keyring -> "unknown key"/GPGME errors,
# and (2) AUR binaries like paru-bin are linked against CURRENT pacman, so on an
# un-upgraded (ISO-era) system they die with "libalpm.so.NN: cannot open shared
# object". So refresh keys, then do a FULL upgrade (never `-Sy` alone, which leaves
# a partial-upgrade state — exactly what breaks libalpm).
log "Refreshing keyring + full system upgrade (needed before AUR)"
sudo pacman -Sy --noconfirm archlinux-keyring || die "keyring refresh failed."
sudo pacman -Su --noconfirm || die "system upgrade failed — fix mirrors and re-run."

# --- XDG user directories ---------------------------------------------------
log "Creating XDG user directories (~/Downloads, ~/Documents, ...)"
xdg-user-dirs-update

# --- Rust toolchain ---------------------------------------------------------
# The `rustup` package ships `cargo`/`rustc` as proxies that refuse to run until a
# default toolchain is set ("rustup could not choose a version to run"). We set it
# here so the dev toolchain works and any future Rust AUR build won't fail. (paru
# itself is installed as a precompiled binary below, so it needs no Rust build.)
log "Setting up Rust (stable) via rustup"
rustup toolchain install stable
rustup default stable

# --- AUR helper: paru (built from source) -----------------------------------
# We build `paru` from source rather than `paru-bin`. paru-bin is a precompiled
# binary linked against whatever pacman the packager had; during a pacman soname
# bump it ends up needing a newer libalpm.so than stable ships and dies with
# "libalpm.so.NN: cannot open shared object". Building from source links against
# the INSTALLED libalpm, so it always matches. Costs a Rust compile (rustup set
# up above); we cap it for the low-RAM E5430 and build under $HOME (real disk),
# never the default /tmp tmpfs (~half RAM) which the build would overflow.
if ! command -v paru &>/dev/null; then
  log "Bootstrapping paru (compiling from source)"
  export CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-2}"   # RAM knob: lower if OOM
  tmp="$(mktemp -d -p "$HOME")"
  git clone https://aur.archlinux.org/paru.git "$tmp/paru"
  ( cd "$tmp/paru" && makepkg -si --noconfirm )
  rm -rf "$tmp"
fi

# --- AUR packages ------------------------------------------------------------
# ttf-hack-nerd: Hack Nerd Font (patched, glyphs for Yambar/Foot); plain ttf-hack
# from the official repos was installed earlier as a fallback.
log "Installing AUR packages"
paru -S --needed --noconfirm ttf-hack-nerd

# --- yambar (AUR, patched build) --------------------------------------------
# yambar is AUR-only and builds from source. Its current source trips
# -Werror=discarded-qualifiers against Arch's GCC/libs, and yambar compiles with
# warnings-as-errors, so the build aborts. We rebuild it with `-Dwerror=false`
# injected into the meson setup (demoting that back to a warning) while still
# producing a proper pacman-tracked package. Revisit if upstream fixes it.
if ! command -v yambar &>/dev/null; then
  log "Building yambar (AUR, warnings-as-errors disabled)"
  yb="$(mktemp -d -p "$HOME")"
  git clone https://aur.archlinux.org/yambar.git "$yb/yambar"
  # Inject -Dwerror=false into the meson invocation (yambar's PKGBUILD calls it as
  # `meson ../$pkgname ...`, old positional style). Matching the line-start `meson`
  # covers that and the newer `meson setup` form.
  sed -i -E 's/^([[:space:]]*)meson /\1meson -Dwerror=false /' "$yb/yambar/PKGBUILD"
  ( cd "$yb/yambar"
    # yambar's source tarball is PGP-signed; makepkg verifies it, so import the
    # upstream key(s) the PKGBUILD declares (paru would auto-import, but we build
    # by hand for the -Dwerror patch). Sourcing the PKGBUILD reads validpgpkeys.
    mapfile -t _keys < <(. ./PKGBUILD 2>/dev/null; printf '%s\n' "${validpgpkeys[@]}")
    for k in "${_keys[@]}"; do
      [[ -n $k ]] && gpg --keyserver keyserver.ubuntu.com --recv-keys "$k" || true
    done
    makepkg -si --noconfirm
  )
  rm -rf "$yb"
fi

# --- Per-user audio (PipeWire) ----------------------------------------------
log "Enabling PipeWire for this user"
systemctl --user enable --now pipewire.service wireplumber.service pipewire-pulse.service

# --- Dotfiles ----------------------------------------------------------------
# Symlink configs from this repo into ~/.config so the repo stays the source of
# truth (edits in ~/.config flow straight back to git).
log "Deploying dotfiles from $REPO_DIR/config"
if [[ -d "$REPO_DIR/config" ]]; then
  mkdir -p "$HOME/.config"
  for dir in "$REPO_DIR"/config/*/; do
    name="$(basename "$dir")"
    target="$HOME/.config/$name"
    [[ -e "$target" && ! -L "$target" ]] && mv "$target" "$target.bak"
    ln -sfn "${dir%/}" "$target"
  done
else
  log "No config/ folder yet — skipping dotfile deploy (populate it later)."
fi

# --- Wallpaper ---------------------------------------------------------------
# Copy the bundled wallpaper (exported from the old i3 system, 1366x768 = native)
# into ~/Pictures. The Sway config (deferred) will point swaybg at this path.
if [[ -f "$REPO_DIR/install/assets/wallpaper.png" ]]; then
  log "Installing wallpaper to ~/Pictures/wallpaper.png"
  mkdir -p "$HOME/Pictures"
  cp "$REPO_DIR/install/assets/wallpaper.png" "$HOME/Pictures/wallpaper.png"
fi

# --- Transfer: restore Claude + Discord from the SD/USB (if present) ---------
# Pull just these from a transfer archive (made by install/sd-transfer.sh) so the
# new machine feels like home. Full restore (firefox/darkfi/logos/etc.) is:
#   install/sd-transfer.sh restore <card-mountpoint>
xfer=$(ls /run/media/"$USER"/*/arch-conf-boot/transfer.tar.zst \
          /media/"$USER"/*/arch-conf-boot/transfer.tar.zst \
          /mnt/*/arch-conf-boot/transfer.tar.zst 2>/dev/null | head -1 || true)
if [[ -n $xfer ]]; then
  log "Restoring ssh key + git identity + Claude/Discord/Halloy/Firefox from $xfer"
  tar --zstd -C "$HOME" -xpf "$xfer" \
    .ssh .gitconfig .config/git \
    .claude .claude.json .config/discord .config/halloy .config/mozilla 2>/dev/null || \
    log "  (some items not in the archive — skipped)"
  # exFAT loses Unix modes; ssh refuses keys that aren't tight. Fix them so you
  # can push directly (key + identity now in place).
  chmod 700 "$HOME/.ssh" 2>/dev/null || true
  chmod 600 "$HOME/.ssh/id_ed25519" 2>/dev/null || true
  # The backed-up Firefox profile lives in ~/.config/mozilla; stock Firefox reads
  # ~/.mozilla. Bridge them so the restored profile (bookmarks/logins/sessions) is
  # picked up. Skip if ~/.mozilla already exists.
  if [[ -d "$HOME/.config/mozilla" && ! -e "$HOME/.mozilla" ]]; then
    ln -sfn "$HOME/.config/mozilla" "$HOME/.mozilla"
    log "Firefox profile bridged: ~/.mozilla -> ~/.config/mozilla"
  fi
fi

# Neovim uses the lean config/nvim/init.lua (symlinked above): built-in LSP for
# clangd + rust-analyzer, no plugin manager. Swap in kickstart.nvim if wanted.

log "Stage 3 complete. Log out/in (or reboot) to start Sway via greetd."
