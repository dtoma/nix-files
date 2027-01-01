# Workstation Operations Guide (`appvm`, `obs`, & `systemd`)

Quick reference for day-to-day commands, unified KVM MicroVMs, on-demand local observability, and all `systemd` user/system services configured in this repository.

---

## 1. Daily Cheat Sheet

| Task | Command |
| :--- | :--- |
| Test a NixOS change (reverts on reboot) | `rebuild-test` *(alias for `nh os test`)* |
| Activate a NixOS change permanently | `rebuild` *(alias for `nh os switch`)* |
| Boot a throwaway QEMU test VM of this host | `rebuild-vm` *(builds & runs in `/tmp`; delete `/tmp/<host>.qcow2` for a fresh disk)* |
| Inspect `/nix/store` closure sizes interactively | `nix-tree` *(or `nix-tree /run/current-system`)* |
| Open Emacs in Ghostty (connects to daemon) | `em [file]` |
| Open native Wayland Emacs GUI frame | `emc [file]` |
| Launch isolated Discord / Firefox | `appvm run discord` / `appvm run firefox` |
| List all MicroVMs (GUI + KVM states) | `appvm list` |
| Follow AppVM logs live | `appvm logs discord -f` |
| Copy a download out of Firefox AppVM | `appvm pull firefox Downloads/file.pdf .` |
| Open a wipe-on-close disposable shell | `appvm shell disposable` *(or `appvm exec disposable <cmd>`)* |
| Start / inspect / stop local Grafana (`:3001`) | `obs start` / `obs status` / `obs stop` *(off at boot by default)* |
| Enter offline dev shell | `dev-cpp` / `dev-py` / `dev-rs` / `dev-hs` |
| Scaffold a project from native Nix template | `nix flake init -t /etc/nixos#<lang> --offline` *(see [`docs/DEV-ENVIRONMENTS.md`](DEV-ENVIRONMENTS.md))* |
| Pre-cache Rust crates before traveling | `dev-sync-rust` |

---

## 2. Unified KVM MicroVMs (`appvm`)

Defined in [`modules/nixos/appvms.nix`](../modules/nixos/appvms.nix), driven by the stdlib Python 3 CLI [`lib/appvm.py`](../lib/appvm.py), and tuned per host in [`hosts/thinkpad/default.nix`](../hosts/thinkpad/default.nix).

Each MicroVM runs a separate Linux kernel under **QEMU/KVM** (`balloon = true` reclaims unused RAM), with an **ephemeral OS root**, an optional isolated persistent `/home/app` disk image (`/var/lib/microvms/<name>/home.img`), **Waypipe** seamless Wayland windows, and optional host **PipeWire-Pulse** speaker/mic forwarding over a private SSH Unix socket.

### Configured MicroVMs

| Name | Launcher Entry | SSH Port | vCPU / RAM | State | Audio | Notes |
| :--- | :--- | :---: | :---: | :---: | :---: | :--- |
| `discord` | **Discord (MicroVM)** | `127.0.0.1:2230` | 2 / 3072 MiB | 2 GiB (`home.img`) | Yes | Replaces host Discord; seeds `MINIMIZE_TO_TRAY: false` |
| `firefox` | **Firefox (MicroVM)** | `127.0.0.1:2231` | 4 / 4096 MiB | 4 GiB (`home.img`) | Yes | Uses shared hardened [`firefox-policies.nix`](../modules/nixos/firefox-policies.nix) (uBlock Origin, HTTPS-Only, zero telemetry) |
| `disposable` | *(CLI only)* | `127.0.0.1:2225` | 4 / 4096 MiB | Ephemeral (wiped on stop) | No | Replaces separate `dispvm` module; passwordless `sudo` inside guest only |

### All `appvm` Commands

```bash
# Status & discovery
appvm list                                  # Show [gui:active/inactive vm:active/inactive], ports, persist/ephemeral
appvm status <name>                         # Show systemd status of both user GUI unit & KVM hypervisor unit

# Launching (non-blocking via systemd --user by default)
appvm run <name>                            # Start appvm-<name>.service & return terminal immediately
appvm start <name>                          # Alias for `appvm run <name>`
appvm run <name> --foreground               # Run attached in current terminal (for live debugging)
appvm restart <name>                        # Restart the GUI Waypipe tunnel cleanly

# Ad-hoc commands & disposable sandbox
appvm shell disposable                      # Interactive shell in fresh ephemeral VM (wiped on stop)
appvm exec disposable <cmd> [args...]       # Run an ad-hoc CLI or GUI app via Waypipe inside a VM

# Centralized logs (journald)
appvm logs <name>                           # Last 100 log lines from appvm-<name>.service
appvm logs <name> -f                        # Follow live logs (Ctrl+C does NOT stop the app)
appvm logs <name> --since "10 min ago"      # Any journalctl flags work

# File transfer (zero host $HOME mount needed)
appvm pull <name> <vm-path> [host-dest]     # Copy file/dir OUT (e.g. `appvm pull firefox Downloads/doc.pdf ~/Downloads/`)
appvm push <name> <host-src> [vm-dest]      # Copy file/dir IN  (default vm-dest: `Downloads/`)

# Shutdown & factory reset
appvm stop <name>                           # Stop GUI session and power off KVM VM (0 MB RAM)
appvm reset <name>                          # Stop VM and delete /var/lib/microvms/<name>/home.img (fresh state)
```

### How to Auto-Start an AppVM on Login or Add a New One

Edit [`hosts/thinkpad/default.nix`](../hosts/thinkpad/default.nix):

```nix
workstation.security.appVms = {
  discord = {
    enable = true;
    autostart = true; # Auto-launches appvm-discord.service on graphical login
  };

  # Wrap any new app in ~8 lines:
  signal = {
    desktopName = "Signal (MicroVM)";
    icon = "signal-desktop";
    sshPort = 2232;                 # Unique localhost port
    mac = "02:00:00:10:01:03";      # Unique locally-administered MAC
    packages = [ pkgs.signal-desktop ];
    command = "exec signal-desktop --ozone-platform=wayland --disable-gpu";
  };
};
```

> **Security architecture note:** MicroVMs share a host-local Ed25519 control keypair generated at boot by `microvm-appvm-key.service` (`/var/lib/microvms/appvm-key/id_ed25519`, `0640 root:wheel`, never committed to Git). Guests only see the read-only public key mount (`/etc/ssh/appvm-keys`) and `/nix/store` — never your host `$HOME`, `~/.ssh`, or YubiKeys (`IdentitiesOnly=yes`, `ForwardAgent=no`). A scoped Polkit rule lets `@wheel` start/stop `microvm@*.service` without password prompts when clicking launcher icons.

---

## 3. Systemd User Services (`systemctl --user`)

Managed declaratively by NixOS and Home Manager (`systemd.user.startServices = "sd-switch"` automatically reloads changed user units on `nh os switch`).

| Unit | Source | Auto-start | What It Does & Useful Commands |
| :--- | :--- | :---: | :--- |
| `emacs.service` | [`home/emacs.nix`](../home/emacs.nix) | Graphical login | Runs native Wayland `emacs-pgtk` daemon so `em` (TTY) and `emc` (GUI frame) open instantly and inherit `WAYLAND_DISPLAY` + Fcitx5.<br>Restart after editing `early-init.el`: `systemctl --user restart emacs.service`<br>Logs: `journalctl --user -u emacs.service -n 50` |
| `appvm-discord.service` | [`modules/nixos/appvms.nix`](../modules/nixos/appvms.nix) | On demand *(or `autostart = true`)* | Waypipe + PipeWire-Pulse tunnel for Discord MicroVM. Bound to `graphical-session.target`; `ExecStopPost` powers off `microvm@discord.service` on exit/logout.<br>Control: `appvm run/stop/logs discord` |
| `appvm-firefox.service` | [`modules/nixos/appvms.nix`](../modules/nixos/appvms.nix) | On demand *(or `autostart = true`)* | Same lifecycle as above for hardened Firefox MicroVM.<br>Control: `appvm run/stop/logs firefox` |
| `docker.service` *(rootless)* | [`hosts/thinkpad/default.nix`](../hosts/thinkpad/default.nix) | User login | Rootless Docker daemon (sets `DOCKER_HOST` automatically — no `sudo docker` needed).<br>Check: `systemctl --user status docker.service` |
| `pipewire.service` / `pipewire-pulse.service` | [`modules/nixos/common.nix`](../modules/nixos/common.nix) | User login | Audio & microphone stack (`$XDG_RUNTIME_DIR/pulse/native` is also forwarded into AppVMs).<br>Restart if audio glitches: `systemctl --user restart pipewire pipewire-pulse` |
| `xdg-desktop-portal*.service` | [`modules/nixos/desktop-nnn.nix`](../modules/nixos/desktop-nnn.nix) | On demand | Per-desktop routed portals (Niri → GNOME/GTK/keyring, KDE → KDE). |

> **Why Noctalia is NOT a systemd user service:** In [`home/noctalia.nix`](../home/noctalia.nix), `systemd.enable = false` is intentional — Noctalia is launched exclusively inside Niri via `spawn-at-startup "noctalia"` in [`dots/niri/config.kdl`](../dots/niri/config.kdl) so it never collides with the KDE Plasma fallback session.

### Quick `systemctl --user` Commands

```bash
systemctl --user list-units --type=service --state=running   # See all active user services
systemctl --user status emacs.service                        # Check Emacs daemon
systemctl --user restart emacs.service                       # Reload Emacs daemon cleanly
systemctl --user --failed                                    # Check for any failed user units
```

---

## 4. Systemd System Services (`systemctl`)

| Unit | Source | Boot | Purpose & Useful Commands |
| :--- | :--- | :---: | :--- |
| `microvm@<name>.service` | [`modules/nixos/appvms.nix`](../modules/nixos/appvms.nix) | On demand | QEMU/KVM hypervisor for each MicroVM (`discord`, `firefox`, `disposable`).<br>Boot/kernel logs: `journalctl -u microvm@discord.service -n 100` |
| `microvm-virtiofsd@<name>.service` | `microvm.nix` | On demand | Serves read-only `/nix/store` and `/etc/ssh/appvm-keys` into the guest via `virtiofs`. |
| `microvm-appvm-key.service` | [`modules/nixos/appvms.nix`](../modules/nixos/appvms.nix) | Yes | Oneshot boot service that ensures the host-local Ed25519 AppVM keypair exists with tight permissions. |
| `bolt.service` | [`hosts/thinkpad/default.nix`](../hosts/thinkpad/default.nix) | Yes | Thunderbolt / USB4 PCIe DMA authorization (`boltctl list`, `boltctl enroll <uuid>`). |
| `fwupd.service` | [`hosts/thinkpad/default.nix`](../hosts/thinkpad/default.nix) | On demand | LVFS BIOS & hardware firmware updates (`fwupdmgr refresh && fwupdmgr get-updates`). |
| `fprintd.service` | [`hosts/thinkpad/default.nix`](../hosts/thinkpad/default.nix) | On demand | Goodix fingerprint reader daemon (`fprintd-enroll`, `fprintd-list dtoma`). |
| `pcscd.service` | [`modules/nixos/security.nix`](../modules/nixos/security.nix) | Yes | Smartcard / YubiKey FIDO2 & PIV daemon (`ykman info`). |
| `power-profiles-daemon.service` | [`hosts/thinkpad/default.nix`](../hosts/thinkpad/default.nix) | Yes | Power modes (`powerprofilesctl get`, wired into Noctalia). |
| `tailscaled.service` | [`hosts/thinkpad/default.nix`](../hosts/thinkpad/default.nix) | Yes | Tailscale VPN mesh (`tailscale status`, `sudo tailscale up`). |
| `apparmor.service` | [`modules/nixos/common.nix`](../modules/nixos/common.nix) | Yes | Linux AppArmor LSM confinement. |
| `earlyoom.service` | [`modules/nixos/common.nix`](../modules/nixos/common.nix) | Yes | Prevents desktop freezes under memory pressure during heavy builds (kills runaway builds first alongside `nix-daemon` `OOMScoreAdjust = 500`). |
| `nix-gc.timer` | [`modules/nixos/common.nix`](../modules/nixos/common.nix) | Weekly | Automatic garbage collection (`--delete-older-than 30d`). Manual clean: `nh clean all --keep 5` |
| `opensnitchd.service` | [`modules/nixos/observability.nix`](../modules/nixos/observability.nix) | Yes | Lightweight passive OpenSnitch eBPF outbound flow monitor (`process -> dst_ip:port` → `journald`). Run `opensnitch-ui` anytime. |
| `opentelemetry-collector` / `prometheus` / `prometheus-node-exporter` / `loki` / `grafana` | [`modules/nixos/observability.nix`](../modules/nixos/observability.nix) | **On demand** | Heavy local LGTM stack (`127.0.0.1` only). Start with `obs start`, pause with `obs stop` (set `autoStartStack = true` to run at boot). |
| `cups.service` *(disabled)* | [`modules/nixos/common.nix`](../modules/nixos/common.nix) | No | Intentionally disabled (`services.printing.enable = false`); flip to `true` when you need to print. |

---

## 5. Local Observability Stack (`obs` & Grafana)

Defined in [`modules/nixos/observability.nix`](../modules/nixos/observability.nix) with declarative dashboards in [`modules/nixos/dashboards/`](../modules/nixos/dashboards/). All services bind strictly to **`127.0.0.1`** (zero exposed ports when traveling). By default `autoStartStack = false` keeps the 5 LGTM daemons stopped at boot (~500 MiB RAM & battery saved); **OpenSnitch** stays active passively in the background logging outbound connections to `journald`.

- **Grafana UI:** `http://127.0.0.1:3001` (instant read-only Viewer access, zero login needed)
- **Pre-provisioned Dashboards:**
  1. **Workstation Hardware & Power** *(default home)* — CPU, RAM, NVMe free space & I/O, battery % & live wattage, CPU/NVMe/Wi-Fi temperatures.
  2. **Network & Firewall Monitor** — per-interface Rx/Tx throughput (`wlp1s0`, `tailscale0`), Wi-Fi signal dBm, TCP socket states, OpenSnitch eBPF per-process outbound connections (`process -> IP:port`), firewall refused packets & NetworkManager/Tailscale logs.
  3. **Systemd, AppVMs & Security Logs** — active/failed systemd units, journald error spikes, `appvm-*` / `microvm@*` logs, and `sudo` / `polkit` / `bolt` / `apparmor` events.
- **Quick CLI:**
  ```bash
  obs start     # Start on-demand OTel/Prometheus/Loki/Grafana stack
  obs status    # Check service states (LGTM + OpenSnitch) and live RAM usage
  obs stop      # Stop LGTM stack (OpenSnitch keeps logging to journald)
  obs url       # Print http://127.0.0.1:3001
  ```

---

## 6. Centralized Logging (`journalctl`)

```bash
# AppVM GUI / Waypipe / app stdout+stderr (user journal)
appvm logs discord -f
appvm logs firefox -n 50

# AppVM KVM hypervisor / guest boot console (system journal)
journalctl -u microvm@discord.service -b --no-pager

# OpenSnitch outbound flow logs (even when Grafana is stopped!)
journalctl -t opensnitch-flow -n 50 --no-pager

# Emacs daemon logs
journalctl --user -u emacs.service -b --no-pager

# Any host errors since boot (great for hardware/driver checks like Wi-Fi)
journalctl -b -p err --no-pager

# System-wide failed units
systemctl --failed
```

---

## 7. Live-Editable Configs vs. NixOS Rebuild

| File(s) | Reload Mechanism | Needs `nh os switch`? |
| :--- | :--- | :---: |
| [`dots/niri/config.kdl`](../dots/niri/config.kdl) | Hot-reloaded immediately by Niri on save | No |
| [`dots/emacs/init.el`](../dots/emacs/init.el) | `M-x eval-buffer` or `systemctl --user restart emacs` | No |
| [`dots/emacs/early-init.el`](../dots/emacs/early-init.el) | `systemctl --user restart emacs` | No |
| `modules/nixos/*`, `hosts/*`, `home/*`, `flake.nix` | `rebuild-test` (`nh os test`) → `rebuild` (`nh os switch`) | Yes |
