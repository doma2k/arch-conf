# Arch Linux Config

Stable, reproducible Arch Linux installation with a personalised, development-focused setup.

This README is the **single source of truth** for *what* gets installed and *why*.
The installation script and config folders should mirror the decisions documented here.

**Target machine:** Dell Latitude E5430 · 720p (1366×768) · old hardware.
**Guiding principle:** simplicity and low resource use over eye candy.

---

## Decisions at a glance

| Layer        | Choice            | Status    |
| ------------ | ----------------- | --------- |
| Base / WM    | Sway (Wayland)    | ✅ chosen |
| Primary use  | Software dev      | ✅ chosen |
| Terminal     | Foot              | ✅ chosen |
| Shell        | bash (default)    | ✅ chosen |
| Editor       | Neovim (kickstart)| ✅ chosen |
| Multiplexer  | tmux              | ✅ chosen |
| Status bar   | Yambar            | ✅ chosen |
| Launcher     | fuzzel            | ✅ chosen |
| Lock + idle  | swaylock+swayidle | ✅ chosen |
| Notifications| mako              | ✅ chosen |
| Wallpaper    | swaybg            | ✅ chosen |
| Audio        | PipeWire stack    | ✅ chosen |
| Network      | NetworkManager    | ✅ chosen |
| Bluetooth    | bluez (CLI)       | ✅ chosen |
| Fonts        | Hack Nerd Font    | ✅ chosen |
| Theme        | Gruvbox Dark      | ✅ chosen |
| Browser      | Firefox           | ✅ chosen |
| File manager | PCManFM           | ✅ chosen |
| Screenshots  | grim+slurp        | ✅ chosen |
| Clipboard    | wl-clipboard      | ✅ chosen |
| Power/thermal| brightnessctl+thermald | ✅ chosen |
| Login        | greetd + tuigreet | ✅ chosen |
| Apps         | zathura/imv/mpv/archives | ✅ chosen |
| Languages    | Rust, C++         | ✅ chosen |
| Containers   | skipped           | ✅ chosen |
| AUR helper   | paru              | ✅ chosen |
| Firewall     | ufw               | ✅ chosen |
| Disk crypto  | none (plain ext4) | ✅ chosen |

---

## Tool tree

Legend: ✅ decided · ⬜ to decide · 💡 candidate / not yet evaluated

```
arch-conf
├── Base system
│   └── (base, linux, linux-firmware — set by archinstall/pacstrap)   ⬜
│
├── Display / Window manager
│   └── Sway ............... Wayland tiling compositor (i3-compatible)  ✅
│       ├── yambar ........ status bar (lightweight)                   ✅
│       ├── swaybg ......... wallpaper (image from current system)      ✅
│       ├── swaylock ....... screen locker                             ✅
│       ├── swayidle ....... idle management (lock/suspend)            ✅
│       ├── fuzzel ........ application launcher (lightweight)         ✅
│       └── mako ........... notification daemon                       ✅
│
├── Terminal
│   ├── Foot .............. Wayland-native terminal emulator           ✅
│   └── bash ............. default shell (revisit: zsh/fish later)     ✅
│
├── Editor / Dev
│   └── Neovim ............ keyboard-driven modal editor               ✅
│       └── kickstart.nvim  single-file init.lua you own/edit          ✅
│           ├── lazy.nvim ........ plugin manager                       ✅
│           ├── nvim-lspconfig + mason  LSP + auto-install servers      ✅
│           ├── nvim-cmp ......... autocomplete                         ✅
│           ├── nvim-treesitter .. syntax/parsing                       ✅
│           ├── telescope ........ fuzzy find / grep                    ✅
│           └── gruvbox .......... colorscheme (matches system theme)   ✅
│           (language servers depend on dev toolchain — TBD)
│
├── Multiplexer
│   └── tmux .............. session persistence + splits                ✅
│
└── System essentials
    └── Audio
        ├── pipewire ...... audio server (replaces Pulse/JACK)          ✅
        ├── wireplumber ... session/policy manager                      ✅
        ├── pipewire-pulse  PulseAudio compatibility                    ✅
        ├── pipewire-alsa .. ALSA compatibility                         ✅
        └── (wpctl) ....... volume via laptop media keys (no GUI mixer) ✅
    └── Network
        └── NetworkManager  wifi/ethernet, roaming (nmtui/nmcli)        ✅
    └── Bluetooth
        ├── bluez ......... Bluetooth stack/daemon                      ✅
        └── bluez-utils ... bluetoothctl CLI (no GUI applet)            ✅
    └── Fonts & theme
        ├── ttf-hack-nerd  monospace Nerd Font (heavier = TN-friendly)  ✅
        ├── noto-fonts .... general UI/sans font                        ✅
        ├── noto-fonts-emoji emoji rendering                            ✅
        ├── fontconfig .... slight hinting + antialiasing               ✅
        └── Gruvbox Dark .. theme (dark-gray bg, not pure black)        ✅
    └── Browser
        └── firefox ....... daily browser (official repo, no AUR)       ✅
    └── File manager
        └── pcmanfm ....... light GUI FM for drag-drop / USB mount      ✅
            (daily file ops via terminal; yazi skipped, revisit later)
    └── Screenshots
        ├── grim .......... capture screen                              ✅
        ├── slurp ......... select region                               ✅
        └── wl-clipboard .. wl-copy screenshot to clipboard             ✅
    └── Clipboard
        └── wl-clipboard .. copy/paste (no history manager)             ✅
    └── Power / thermal (AC-only, no battery)
        ├── brightnessctl . screen brightness (bound to keys)           ✅
        ├── thermald ...... Intel thermal throttling management         ✅
        ├── lm_sensors .... temp/fan monitoring (`sensors`)             ✅
        └── (i8kutils) .... manual Dell fan control — fallback only     ⬜
            (TLP/battery tuning skipped — machine runs on AC)
    └── Glue / session
        ├── greetd ........ minimal login daemon                        ✅
        ├── tuigreet ...... TUI greeter, auto-starts Sway               ✅
        ├── polkit ........ privilege agent (lxqt-policykit)            ✅
        ├── gvfs .......... PCManFM mounting/trash/MTP                  ✅
        ├── xdg-desktop-portal ...... portal base                       ✅
        └── xdg-desktop-portal-wlr .. screenshare/file-picker on wlroots ✅
    └── Everyday apps
        ├── zathura ....... PDF viewer (keyboard-driven)                ✅
        ├── imv ........... image viewer (Wayland)                      ✅
        ├── mpv ........... media player                                ✅
        └── unzip/zip/p7zip/tar .. archive tools                        ✅
    └── Dev toolchain
        ├── Base
        │   ├── git ....... version control                             ✅
        │   ├── base-devel  gcc/make/etc. (build + AUR)                 ✅
        │   ├── openssh ... SSH client/keys                             ✅
        │   └── ripgrep, fd, fzf, bat, eza, jq, curl, wget, btop, man-db ✅
        ├── Rust
        │   ├── rustup .... toolchain (rustc, cargo)                    ✅
        │   └── rust-analyzer  LSP                                      ✅
        ├── C++
        │   ├── gcc (base-devel) + cmake + gdb                          ✅
        │   └── clang / clangd  LSP                                     ✅
        ├── Containers .... skipped (old machine, not needed)           ✅
        └── AUR helper
            └── paru ...... AUR package manager                         ✅
    └── Security
        ├── ufw ........... firewall, default-deny incoming             ✅
        ├── wireguard-tools  VPN for public Wi-Fi (config added later)  ✅
        ├── arch-audit .... CVE check of installed packages             ✅
        └── (skipped) ..... fail2ban / AppArmor / USBGuard — overkill   ⬜
```

---

## Rationale

### Sway (window manager)
i3-compatible tiling WM for Wayland. Chosen over Hyprland for **stability and
minimalism** — predictable, well-documented, and a plain-text config that fits the
"reproducible" goal. Over a full desktop (KDE/GNOME) because we want a lean,
keyboard-driven dev environment.

### Foot (terminal)
Lightweight, fast, **Wayland-native**. No GPU/X11 baggage, minimal dependencies,
pairs naturally with Sway. Simple INI config that's easy to version-control.

### bash (shell)
Sticking with the **default** for now — maximum compatibility, zero surprises,
nothing extra to install. Starship prompt / zsh / fish can be added later without
disrupting anything.

### Neovim (editor)
Terminal-native, keyboard-driven editor that fits the tiling + Foot workflow.
Stays in the terminal (no GUI context-switch), fully scriptable, and its config
is plain text — ideal for reproducible setups.

### Neovim — kickstart.nvim
Config approach: **kickstart.nvim** — a single, well-commented `init.lua` that you
own and edit, not a framework. Gives real IDE features (LSP, autocomplete,
treesitter, fuzzy find) while staying small and understandable. Chosen over a
full distro (LazyVim — heavier, more abstraction, harder to slim/debug on old
hardware) and over from-scratch (slower, reinvents what kickstart solves cleanly).
Fits the "reproducible config you control" goal. Building blocks: `lazy.nvim`
(plugins), `nvim-lspconfig` + `mason` (LSP servers), `nvim-cmp` (completion),
`nvim-treesitter` (syntax), `telescope` (fuzzy find), gruvbox to match the system
theme. Actual language servers are pulled in once the dev toolchain is decided.

### tmux (multiplexer)
Ubiquitous, scriptable terminal multiplexer. Keeps sessions alive across SSH
drops and detach/reattach, and adds panes/windows independent of the WM. Chosen
over zellij for **ubiquity and stability** — it's everywhere, battle-tested, and
its plain-text config version-controls cleanly.

### Yambar (status bar)
Minimal, Wayland-native status bar with a simple YAML config — same lightweight
philosophy (and author) as Foot. Chosen over Waybar because the target machine is
old/720p: Waybar's CSS rendering uses more RAM and its eye-candy isn't a fit here.
Will be kept thin/single-row to save vertical space on the 720p screen.

### fuzzel (launcher)
Wayland-native, lightweight fuzzy application launcher with a tiny memory
footprint and simple INI config. Same minimal philosophy as Foot/Yambar. Chosen
over wofi (GTK, heavier) — on old hardware we want fast launch and low overhead,
not CSS theming.

### swaylock + swayidle (lock + idle)
Official Sway-project tools. `swaylock` is a minimal password screen locker;
`swayidle` handles idle events — lock after N minutes, blank the screen, and
suspend on lid close to save battery. Chosen over swaylock-effects (blur = extra
GPU work) and gtklock (GTK dependency); both add weight for eye-candy we don't
need. Gives a real lock for a laptop carried around, while staying lean.

### mako (notifications)
Wayland-native notification daemon built for Sway — lightweight, low memory,
simple INI config. Handles volume/brightness/battery and app popups. Chosen over
dunst (heavier, X11-origin) and fnott (more minimal but smaller community); mako
is the natural Sway fit with plenty of examples.

### swaybg (wallpaper)
Official Sway tool for setting a solid color or background image — minimal, one
line in the Sway config. Chosen over swww (animated daemon = needless overhead
here). The current wallpaper was exported from the old i3 system (feh-set,
1366×768 = native res) to `install/assets/wallpaper.png`; stage 3 copies it to
`~/Pictures/wallpaper.png`, which the Sway config will point swaybg at.

### PipeWire (audio)
Modern Arch audio standard — replaces PulseAudio and JACK with lower latency and
active maintenance. Stack: `pipewire` (server) + `wireplumber` (session manager)
+ `pipewire-pulse`/`pipewire-alsa` (compatibility so existing apps just work).
No GUI mixer (pavucontrol) — volume is controlled via the laptop's built-in
media keys, bound in Sway to `wpctl` (ships with WirePlumber, no extra package).

### NetworkManager (network)
Chosen over iwd+systemd-networkd because the laptop travels a lot and connects to
many café/public Wi-Fis. NetworkManager remembers networks and auto-reconnects,
roams between them, handles captive-portal logins, and has built-in VPN support —
exactly the roaming use case. Enabled via `systemctl enable NetworkManager.service`.
Kept lean: `nmtui`/`nmcli` for control, no GUI applet (Yambar shows status).
Note: the network daemon is just a systemd service — nothing manages the network
until one is enabled; the Arch live ISO's iwd/networkd does not carry over.

### bluez (Bluetooth)
`bluez` + `bluez-utils` for the stack and `bluetoothctl` CLI — pairing/management
from the terminal, no GUI applet (blueman skipped to avoid a GTK/tray dependency).
PipeWire already handles Bluetooth audio, so no extra audio package is needed.
Enabled via `systemctl enable bluetooth.service`.

### Fonts & theme (tuned for the TN panel)
The E5430's TN panel has washed-out blacks, low contrast, and 720p resolution,
so font weight and theming matter more than usual:
- **Hack Nerd Font** — chosen over JetBrains Mono because its heavier strokes stay
  crisp on a low-contrast panel; Nerd Font variant supplies glyphs for Foot/Yambar.
- **noto-fonts** + **noto-fonts-emoji** — general UI text and emoji (no CJK; large
  and not needed).
- **fontconfig** — slight hinting + antialiasing so text stays sharp at small sizes.
- **Gruvbox Dark** — dark theme on dark *gray* (not pure black, which the panel
  can't render well and would waste contrast); warm, high-contrast palette applied
  consistently across Foot / Neovim / Yambar. Light theme considered but rejected.
- Bump terminal/editor font size a point or two for 720p readability.

### Firefox (browser)
Daily driver — full web compatibility, good Wayland support, in the official repo
(no AUR helper needed). LibreWolf (privacy-hardened fork) was considered but skipped
to keep things simple and repo-only; Firefox can be privacy-tweaked later if wanted.

### PCManFM (file manager)
Lightweight GTK GUI file manager for the things a terminal handles poorly:
drag-and-drop (uploads, attachments), USB/SD mounting, photo thumbnail browsing.
Daily file operations stay in the terminal (`cd`/`ls`/`mv`/`cp`). A terminal FM
(yazi) was considered but skipped — terminal covers it; can add later for visual
browsing/previews if the need shows up.

### grim + slurp + wl-clipboard (screenshots)
Standard wlroots/Sway screenshot stack, all tiny: `grim` captures, `slurp` selects
a region, `wl-clipboard` (`wl-copy`) puts the result on the clipboard. Composed via
Sway keybinds (full screen, region, region-to-clipboard). Annotation tool (swappy)
skipped — essential-only.

### wl-clipboard (clipboard)
Core Wayland copy/paste (`wl-copy`/`wl-paste`) — already installed for screenshots,
covers clipboard between terminal and apps. Clipboard history manager (cliphist)
skipped to stay lean; can add later if recall of past copies is missed.

### Power / thermal (AC-only machine, no battery)
The laptop has **no battery** — it's effectively a desktop on permanent AC, so
battery tuning is irrelevant: **TLP skipped** (would only throttle for no gain),
and idle/lid behaviour set to *not* suspend (blank screen only) via swayidle/logind.
- **brightnessctl** — screen brightness, bound to the laptop brightness keys.
- **thermald** — Intel thermal daemon; manages throttling to keep an old, possibly
  dusty machine from overheating under compile loads. Note: it manages thermal
  *throttling*; fan RPM is driven by the firmware/EC in response to temperature.
- **lm_sensors** — read temps/fan RPM (`sensors`) to confirm thermald is working.
- **i8kutils + dell_smm_hwmon** — manual Dell fan control; **fallback only**, fiddly,
  add only if fans misbehave (stuck loud, or not spinning when hot).
- Yambar: no battery module (clock/network/etc. only).

### Glue / session
Pieces that make the chosen desktop work end-to-end:
- **greetd + tuigreet** — minimal login: greetd is a tiny login daemon, tuigreet a
  clean TUI greeter that launches Sway on login. Chosen over SDDM/LightDM (GUI,
  heavier) and plain autologin (no auth) — light but still a real login.
- **polkit** (lxqt-policykit agent) — lets PCManFM mount drives and apps request
  privileges without dropping to a sudo terminal.
- **gvfs** — backends for PCManFM: USB/MTP mounting, trash, network shares.
- **xdg-desktop-portal** + **-wlr** — portals for screen-share/screenshot and native
  file-picker dialogs under a wlroots compositor (needed for browser screen-share, etc.).

### Everyday apps
All tiny, all fit the lean/keyboard-driven workflow:
- **zathura** — keyboard-driven (Vim-like) PDF viewer.
- **imv** — lightweight Wayland image viewer.
- **mpv** — minimal media player that plays essentially everything.
- **unzip / zip / p7zip / tar** — extract and create common archives.

### Dev toolchain (Rust + C++)
**Base** (any dev setup): `git`, `base-devel` (gcc/make — also required to build AUR
packages), `openssh`; plus CLI quality-of-life: `ripgrep` (telescope depends on it),
`fd`, `fzf`, `bat`, `eza`, `jq`, `curl`, `wget`, `btop`, `man-db`.

**Rust** — `rustup` (manages rustc/cargo and toolchains; preferred over the `rust`
package for flexibility) + `rust-analyzer` for the Neovim LSP.

**C++** — gcc comes with `base-devel`; add `cmake` (builds) and `gdb` (debugging),
and `clang`/`clangd` to provide the LSP for Neovim (clangd reads `compile_commands.json`,
which CMake can emit).

**Containers** — skipped: not needed for this work and avoids the overhead on old
hardware. Can add `podman` (rootless, lighter) later if required.

**AUR helper** — `paru` (Rust-based, fits the toolchain) to install AUR packages.
Bootstrapped manually once via the **`paru-bin`** package (a precompiled binary) —
NOT built from source: compiling paru's Rust is slow/OOM-prone on this low-RAM
machine, and makepkg's default `/tmp` build dir is a small RAM-backed tmpfs that
the build overflows. So the bootstrap clones `paru-bin` and runs `makepkg -si`
under `$HOME` (real disk). Needs `base-devel` + `git` first.

### Security (tuned for a travel laptop on public Wi-Fi)
- **No disk encryption** — the root is plain ext4. Full-disk encryption (LUKS) was
  deliberately dropped: the per-boot passphrase and initramfs/CPU overhead aren't
  worth it for this machine's threat model. Keep secrets out of the repo and rely
  on the firewall + good account hygiene instead.
- **ufw** — simple firewall set to **default-deny incoming / allow outgoing**.
  A laptop exposes no services, so this is cheap insurance on untrusted networks.
  Chosen over bare nftables for ease of management, and over firewalld for weight.
- **arch-audit** — lists installed packages with known CVEs; run periodically.
  Arch is rolling, so `pacman -Syu` regularly *is* the patching strategy.
- **WireGuard** (`wireguard-tools`) — kernel-native VPN to tunnel all traffic on
  café Wi-Fi. The package is installed; the tunnel config (keys + endpoint) is
  added later once you have a server — drop a `wg0.conf` in `/etc/wireguard/` (or
  import via NetworkManager), then `wg-quick up wg0`.
- **Skipped:** fail2ban (no inbound SSH server), AppArmor (config effort vs lean
  goal), USBGuard/Secure Boot (niche) — revisit if the threat model changes.

---

## Installation

Install from the live ISO. Stages 1–2 build a confirmed-booting **minimal** base
(`install/v2/`); packages and desktop are layered on after that.

| Stage | Script | Runs where | Does |
| ----- | ------ | ---------- | ---- |
| 1 | `v2/install.sh` | live ISO (root) | partition + format + pacstrap minimal base + fstab → chroot |
| 2 | `v2/chroot.sh` | inside chroot | time/locale/host/user, bootloader, NetworkManager |
| 3 | `post-install.sh` | after reboot (user) | paru, AUR (Hack Nerd Font), rustup, per-user audio, dotfiles (if any) |

**Usage:**
```sh
# From the Arch live ISO, after connecting to network (iwctl):
# Repo is PRIVATE — HTTPS clone prompts for a GitHub username + a Personal Access
# Token (classic, repo scope) as the password. (Or copy your ssh key into the live
# env and use git@github.com:doma2k/arch-conf.git.)
git clone https://github.com/doma2k/arch-conf.git && cd arch-conf
bash install/v2/install.sh   # prompts per-machine; DESTRUCTIVE — wipes disk
umount -R /mnt && reboot
# After reboot, log in, connect to network, then run stage 3:
nmtui                              # connect to Wi-Fi (stage 3 needs internet)
~/arch-conf/install/post-install.sh
```

**Disk, hostname, username, timezone, and locale are all prompted at runtime**
(each with a default — Enter to accept — and validated). Only fixed values
(`KEYMAP`, `FS`, `EFI_SIZE`) live in the CONFIG block.

**Design notes:**
- **Disk:** GPT + EFI (512M) + plain ext4 root (no encryption). No swap
  partition — `zram` (RAM-backed, zstd) is configured instead, which suits a
  low-RAM machine.
- **Kernel:** `linux-lts` primary (stable on old hardware) + mainline `linux` as a
  fallback; `intel-ucode` microcode. systemd-boot entries: LTS, LTS-fallback
  (recovery initramfs), and mainline.
- **Graphics:** `mesa` + `libva-intel-driver` for the Intel HD 4000 (Ivy Bridge).
- **Boot:** **UEFI only** (systemd-boot; it's UEFI-only). systemd-boot is installed
  by **copying its EFI binary directly onto the ESP** — both the standard path and
  the `\EFI\BOOT\BOOTX64.EFI` removable fallback — and then `bootctl install`
  registers a real NVRAM boot entry (first in BootOrder) so firmware selects the
  installed system rather than, say, a CD still in the drive. The copy is the
  safety net if the NVRAM write fails (chroot/old firmware). Verified before reboot.
- **Mirrors:** refreshed with `reflector` before pacstrap.
- **Security:** `ufw` default-deny firewall (policy written in chroot, applied on
  first boot), `arch-audit` for CVE checks. No disk encryption (see above). User is
  added to `wheel,video,input,audio,storage,network`; sudo granted via a
  `/etc/sudoers.d` drop-in.
- **Time/SSD:** `systemd-timesyncd` (clock sync for TLS/git) and `fstrim.timer`
  enabled.
- **Safety:** `set -euo pipefail`, network/disk checks, and a typed disk
  re-confirmation before anything is wiped.
- **AUR-only:** Hack *Nerd* Font is built via paru in stage 3 (plain `ttf-hack`
  is installed earlier as a fallback).

## Testing in a VM (do this before real hardware)

`install/vm-test.sh` rehearses the whole installer in QEMU under **UEFI**, against
a throwaway virtual disk, with the repo shared in over 9p so the **real scripts**
run unmodified.

```sh
pacman -S qemu-full edk2-ovmf          # one-time deps
bash install/vm-test.sh                # uses the newest archlinux-*.iso in repo root
```

Inside the booted live ISO:
```sh
mount -t 9p -o trans=virtio,version=9p2000.L archconf /root/arch-conf
bash /root/arch-conf/install/v2/install.sh   # disk prompt: /dev/sda (the default)
umount -R /mnt && reboot                   # VM reboots into the installed system
```

Notes: the virtual disk persists at `install/vm-test/disk.qcow2` (git-ignored) —
delete it to start fresh; networking is auto-DHCP (no `iwctl` needed); KVM is used
if available, else slower TCG emulation.

---

## Configs — deferred

For now we ship **no custom dotfiles** — the system boots on each app's built-in
defaults to get a working machine first, then we tune. The installer handles this
gracefully: `post-install.sh` skips the dotfile step when `config/` is absent.

Consequence of defaults: apps are *installed* but not yet *wired together* — Sway
uses its stock `/etc/sway/config` (built-in swaybar + dmenu menu, no Gruvbox, no
media-key binds). Yambar/fuzzel/theme/keybinds activate once we write
`~/.config/sway/config` and friends. Neovim also runs on built-in defaults for
now — kickstart.nvim is the intended setup but deferred with the other configs.

## Open questions

- [x] Export current background image from existing system → `install/assets/wallpaper.png`
- [ ] i8kutils/dell_smm_hwmon — only if fans misbehave (fallback)
- [ ] Populate `config/` later: sway (wire up yambar/fuzzel/theme/media keys),
      foot, mako, tmux, nvim (kickstart), ...
- [ ] Decide dotfile strategy: symlink (current) vs copy vs GNU stow
- [ ] WireGuard: add tunnel config (keys + endpoint) once a VPN server exists
- [ ] Run `install/vm-test.sh` end-to-end before installing on the E5430
