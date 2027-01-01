# nix-files

Public NixOS (`nixos-26.05`) + Home Manager workstation configurations featuring the **NNN Stack (NixOS + Niri + Noctalia Shell)** with **KDE Plasma 6** fallback (SDDM), Chinese Pinyin input, unified Qubes-style KVM MicroVMs (`microvm.nix`), on-demand observability, and offline-ready dev shells & templates.

> **Security Policy — Zero Secrets in Public Git:**
> This repository intentionally contains **zero secrets, zero private MAC addresses, zero personal domains, and zero homelab credentials**. Keep sensitive homelab infrastructure and `sops-nix` secrets off GitHub entirely (e.g., on your local Synology NAS / self-hosted Git or encrypted Restic backups).

## Repository Structure & Import Graph

Everything starts in [`flake.nix`](flake.nix) (`mkWorkstation`, `devShells`, `templates`), which composes host configs (`hosts/`), shared NixOS system modules (`modules/nixos/`), Home Manager modules (`home/`), live-symlinked dotfiles (`dots/`), native flake templates (`templates/`), and shared helpers (`lib/`).

![Repository Structure and Module Import Graph](docs/images/repo-architecture.png)

## Workstation Runtime Stack

How the desktop sessions, unified Qubes-style KVM MicroVMs, on-demand localhost observability + always-on OpenSnitch eBPF auditing, and offline-ready development toolchains fit together at runtime:

![Workstation Runtime Architecture](docs/images/runtime-stack.png)

## Highlights

- **NNN Primary Desktop + KDE Fallback ([`modules/nixos/desktop-nnn.nix`](modules/nixos/desktop-nnn.nix)):**
  - **Niri** scrollable-tiling Wayland compositor + **Noctalia Shell** (prebuilt from `noctalia.cachix.org`—zero 1-hour C++ builds!).
  - **KDE Plasma 6** selectable anytime from the **SDDM** login screen, with Noctalia scoped strictly to Niri and explicit per-desktop `xdg.portal` routing.
  - Live-editable `~/.config/niri/config.kdl` symlinked to [`dots/niri/config.kdl`](dots/niri/config.kdl) for instant hot-reload without rebuilding.
- **Emacs 30 — Coding + Prose ([`home/emacs.nix`](home/emacs.nix), [`dots/emacs/init.el`](dots/emacs/init.el)):**
  - Native Wayland `emacs-pgtk` daemon + Ghostty TTY (`em` / `emc`), 21 tree-sitter grammars, `eglot`, `corfu`, `apheleia`, `envrc`, `expreg`, `iedit`, `avy`, `vundo`, and a NANO-inspired prose writing mode (`olivetti`, `jinx`, `harper-ls`, `pandoc`).
  - Live-editable `~/.config/emacs/` symlinked to `dots/emacs/`; see the printable desk reference in [`dots/emacs/CHEATSHEET.md`](dots/emacs/CHEATSHEET.md).
- **Offline Development Toolchains & Templates ([`lib/dev-toolchains.nix`](lib/dev-toolchains.nix), [`home/dev.nix`](home/dev.nix), [`modules/nixos/dev.nix`](modules/nixos/dev.nix), [`templates/`](templates/)):**
  - Lightweight global `$PATH` (`gcc`, `gnumake`, `pkg-config`, `python3` + 21 libs, `uv`) plus GC-pinned offline `devShells` (`#cpp`, `#cpp-clang`, `#python`, `#rust`, `#haskell`, `#all`) — aliases: `dev-cpp`, `dev-py`, `dev-rs`, `dev-hs`.
  - Native Nix project templates (`nix flake init -t /etc/nixos#<lang> --offline`) and `dev-sync-rust` offline crate mirror.
  - See [`docs/DEV-ENVIRONMENTS.md`](docs/DEV-ENVIRONMENTS.md) for the full offline workflow & pre-flight checklist.
- **Chinese Keyboard Input ([`modules/nixos/common.nix`](modules/nixos/common.nix)):**
  - `en_US.UTF-8` + `zh_CN.UTF-8` locales, UK (`gb`) keyboard layout, Wayland-native `fcitx5` + offline `pinyin` (`cloudpinyin` disabled, toggle with `Alt+Space`), and `noto-fonts-cjk-sans`.
- **Qubes-Style Security & On-Demand Observability ([`modules/nixos/appvms.nix`](modules/nixos/appvms.nix), [`lib/appvm.py`](lib/appvm.py), [`modules/nixos/observability.nix`](modules/nixos/observability.nix)):**
  - YubiKey FIDO2 (`pcscd` + `libfido2`), hardened Firefox policies ([`firefox-policies.nix`](modules/nixos/firefox-policies.nix)), and unified KVM MicroVMs (`appvm run discord`, `appvm run firefox`, `appvm shell disposable`, `appvm exec disposable <cmd>`) managed by a clean stdlib Python 3 CLI.
  - Local OTel/Prometheus/Loki/Grafana (`http://127.0.0.1:3001`) stays **off at boot** to save RAM & battery (`obs start` / `obs stop`); passive OpenSnitch eBPF flow logging stays on.
  - See [`docs/OPERATIONS.md`](docs/OPERATIONS.md) for the full `appvm`, `obs`, and `systemd` user/system service reference.
- **Hosts:**
  - `thinkpad` — Lenovo ThinkPad X13 Gen 4 (`21J3CTO1WW`, AMD Ryzen 7 PRO 7840U, Radeon 780M, 32 GB RAM).
  - `desktop` — NVIDIA RTX 3060 gaming + photo editing workstation stub.

## Quick Start (ThinkPad)

```bash
# 1. Clone into ~/nix-files
git clone https://github.com/dtoma/nix-files.git ~/nix-files
cd ~/nix-files

# 2. Symlink /etc/nixos -> ~/nix-files and run a safe test activation first
./scripts/bootstrap.sh thinkpad --test

# 3. Once happy, make it permanent (from then on, `nh os switch` or `rebuild` works anywhere!)
./scripts/bootstrap.sh thinkpad --switch
```

## Day-to-Day Updates

```bash
cd ~/nix-files
nix flake update          # bump nixpkgs, home-manager, nixos-hardware, noctalia
nh os test                # verify before committing
nh os switch              # activate + show clean package diff
git commit -am "chore: update flake.lock" && git push
```

## Useful Niri Shortcuts

| Keybind | Action |
| :--- | :--- |
| `Mod + Return` | Open Ghostty terminal |
| `Mod + Space` | Noctalia launcher (`Mod + D` for Fuzzel backup) |
| `Mod + B` | Firefox |
| `Mod + E` | Dolphin file manager |
| `Mod + O` | Scrollable workspace overview |
| `Mod + H/J/K/L` or Arrows | Navigate scrollable strip |
| `Mod + Q` | Close window |
| `Mod + Shift + E` | Exit Niri back to SDDM (switch to KDE Plasma fallback) |
