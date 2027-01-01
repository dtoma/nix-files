# Workstation Operations Guide (`appvm`, `dispvm`, & `systemd`)

Quick reference for day-to-day commands, KVM AppVMs, and all `systemd` user/system services configured in this repository.

---

## 1. Daily Cheat Sheet

| Task | Command |
| :--- | :--- |
| Test a NixOS change (reverts on reboot) | `rebuild-test` *(alias for `nh os test`)* |
| Activate a NixOS change permanently | `rebuild` *(alias for `nh os switch`)* |
| Open Emacs in Ghostty (connects to daemon) | `em [file]` |
| Open native Wayland Emacs GUI frame | `emc [file]` |
| Launch isolated Discord / Firefox | `appvm run discord` / `appvm run firefox` |
| List AppVM GUI + KVM states | `appvm list` |
| Follow AppVM logs live | `appvm logs discord -f` |
| Copy a download out of Firefox AppVM | `appvm pull firefox Downloads/file.pdf .` |
| Spin up a wipe-on-close disposable shell | `dispvm ssh` *(then `dispvm stop`)* |
| Open local Grafana dashboards | `http://127.0.0.1:3001` *(or `obs status` / `obs stop` / `obs start`)* |
| Scaffold an offline C++/Python/Rust/Haskell project | `dev-init <lang> [dir]` *(see [`docs/DEV-ENVIRONMENTS.md`](DEV-ENVIRONMENTS.md))* |
| Pre-cache Rust crates before traveling | `dev-sync-rust` |

---

## 2. KVM AppVMs (`appvm`)

Defined in [`modules/nixos/appvms.nix`](../modules/nixos/appvms.nix) and enabled per host in [`hosts/thinkpad/default.nix`](../hosts/thinkpad/default.nix).

Each AppVM runs a separate Linux kernel under **QEMU/KVM** (`balloon = true` reclaims unused RAM), with an **ephemeral OS root**, an isolated persistent `/home/app` disk image (`/var/lib/microvms/<name>/home.img`), **Waypipe** seamless Wayland windows, and host **PipeWire-Pulse** speaker/mic forwarding over a private SSH Unix socket.

### Configured AppVMs

| Name | Launcher Entry | SSH Port | vCPU / RAM | Persistent Home | Audio | Notes |
| :--- | :--- | :---: | :---: | :---: | :---: | :--- |
| `discord` | **Discord (MicroVM)** | `127.0.0.1:2230` | 2 / 3072 MiB | 2 GiB (`home.img`) | Yes | Replaces host Discord; seeds `MINIMIZE_TO_TRAY: false` |
| `firefox` | **Firefox (MicroVM)** | `127.0.0.1:2231` | 4 / 4096 MiB | 4 GiB (`home.img`) | Yes | Uses shared hardened [`firefox-policies.nix`](../modules/nixos/firefox-policies.nix) (uBlock Origin, HTTPS-Only, zero telemetry) |

### All `appvm` Commands

```bash
# Status & discovery
appvm list                                  # Show [gui:active/inactive vm:active/inactive], ports, autostart
appvm status <name>                         # Show systemd status of both user GUI unit & KVM hypervisor unit

# Launching (non-blocking via systemd --user by default)
appvm run <name>                            # Start appvm-<name>.service & return terminal immediately
appvm start <name>                          # Alias for `appvm run <name>`
appvm run <name> --foreground               # Run attached in current terminal (for live debugging)
appvm restart <name>                        # Restart the GUI Waypipe tunnel cleanly

# Centralized logs (journald)
appvm logs <name>                           # Last 100 log lines from appvm-<name>.service
appvm logs <name> -f                        # Follow live logs (Ctrl+C does NOT stop the app)
appvm logs <name> --since "10 min ago"      # Any journalctl flags work

# File transfer (zero host $HOME mount needed)
appvm pull <name> <vm-path> [host-dest]     # Copy file/dir OUT (e.g. `appvm pull firefox Downloads/doc.pdf ~/Downloads/`)
appvm push <name> <host-src> [vm-dest]      # Copy file/dir IN  (default vm-dest: `Downloads/`)

# Inspection, shutdown & factory reset
appvm shell <name>                          # Open an interactive shell as `app` inside the MicroVM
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

> **Security architecture note:** AppVMs share a host-local Ed25519 control keypair generated at boot by `microvm-appvm-key.service` (`/var/lib/microvms/appvm-key/id_ed25519`, `0640 root:wheel`, never committed to Git). Guests only see the read-only public key mount (`/etc/ssh/appvm-keys`) and `/nix/store` — never your host `$HOME`, `~/.ssh`, or YubiKeys (`IdentitiesOnly=yes`, `ForwardAgent=no`). A scoped Polkit rule lets `@wheel` start/stop `microvm@*.service` without password prompts when clicking launcher icons.

---

## 3. Disposable MicroVM (`dispvm`)

Defined in [`modules/nixos/security.nix`](../modules/nixos/security.nix). Completely ephemeral (no persistent `home.img` — every `dispvm stop` discards all state). Consumes **0 MB RAM / 0% battery** until started.

```bash
dispvm start                    # Boot fresh ephemeral KVM MicroVM (4 vCPU, 4096 MiB, port 2225)
dispvm ssh                      # Shell into dispvm (auto-starts if stopped)
dispvm gui <cmd> [args...]      # Run an isolated GUI app over Waypipe
dispvm status                   # Inspect microvm@disposable.service
dispvm stop                     # Power off and wipe all ephemeral state
```

---

## 4. Systemd User Services (`systemctl --user`)

Managed declaratively by NixOS and Home Manager (`systemd.user.startServices = "sd-switch"` automatically reloads changed user units on `nh os switch`).

| Unit | Source | Auto-start | What It Does & Useful Commands |
| :--- | :--- | :---: | :--- |
| `emacs.service` | [`home/emacs.nix`](../home/emacs.nix) | Graphical login | Runs native Wayland `emacs-pgtk` daemon so `em` (TTY) and `emc` (GUI frame) open instantly and inherit `WAYLAND_DISPLAY` + Fcitx5.<br>Restart after editing `early-init.el`: `systemctl --user restart emacs.service`<br>Logs: `journalctl --user -u emacs.service -n 50` |
| `appvm-discord.service` | [`modules/nixos/appvms.nix`](../modules/nixos/appvms.nix) | On demand *(or `autostart = true`)* | Waypipe + PipeWire-Pulse tunnel for Discord MicroVM. Bound to `graphical-session.target`; `ExecStopPost` powers off `microvm@discord.service` on exit/logout.<br>Control: `appvm run/stop/logs discord` |
| `appvm-firefox.service` | [`modules/nixos/appvms.nix`](../modules/nixos/appvms.nix) | On demand *(or `autostart = true`)* | Same lifecycle as above for hardened Firefox MicroVM.<br>Control: `appvm run/stop/logs firefox` |
| `docker.service` *(rootless)* | [`hosts/thinkpad/default.nix`](../hosts/thinkpad/default.nix) | User login | Rootless Docker daemon (sets `DOCKER_HOST` automatically — no `sudo docker` needed).<br>Check: `systemctl --user status docker.service` |
| `pipewire.service` / `pipewire-pulse.service` | [`modules/nixos/common.nix`](../modules/nixos/common.nix) | User login | Audio & microphone stack (`$XDG_RUNTIME_DIR/pulse/native` is also forwarded into AppVMs).<br>Restart if audio glitches: `systemctl --user restart pipewire pipewire-pulse` |
| `xdg-desktop-portal*.service` | [`modules/nixos/desktop-nnn.nix`](../modules/nixos/desktop-nnn.nix) | On demand | Per-desktop routed portals (Niri → GNOME/GTK/keyring, GNOME → GNOME/GTK, KDE → KDE). |

> **Why Noctalia is NOT a systemd user service:** In [`home/noctalia.nix`](../home/noctalia.nix), `systemd.enable = false` is intentional — Noctalia is launched exclusively inside Niri via `spawn-at-startup "noctalia"` in [`dots/niri/config.kdl`](../dots/niri/config.kdl) so it never collides with GNOME or KDE Plasma fallback sessions.

### Quick `systemctl --user` Commands

```bash
systemctl --user list-units --type=service --state=running   # See all active user services
systemctl --user status emacs.service                        # Check Emacs daemon
systemctl --user restart emacs.service                       # Reload Emacs daemon cleanly
systemctl --user --failed                                    # Check for any failed user units
```

---

## 5. Systemd System Services (`systemctl`)

| Unit | Source | Purpose & Useful Commands |
| :--- | :--- | :--- |
| `microvm@<name>.service` | [`modules/nixos/appvms.nix`](../modules/nixos/appvms.nix) / [`security.nix`](../modules/nixos/security.nix) | QEMU/KVM hypervisor for each AppVM (`discord`, `firefox`, `disposable`).<br>Boot/kernel logs: `journalctl -u microvm@discord.service -n 100` |
| `microvm-virtiofsd@<name>.service` | `microvm.nix` | Serves read-only `/nix/store` and `/etc/ssh/appvm-keys` into the guest via `virtiofs`. |
| `microvm-appvm-key.service` | [`modules/nixos/appvms.nix`](../modules/nixos/appvms.nix) | Oneshot boot service that ensures the host-local Ed25519 AppVM keypair exists with tight permissions. |
| `bolt.service` | [`hosts/thinkpad/default.nix`](../hosts/thinkpad/default.nix) | Thunderbolt / USB4 PCIe DMA authorization.<br>Commands: `boltctl list`, `boltctl enroll <uuid>` |
| `fwupd.service` | [`hosts/thinkpad/default.nix`](../hosts/thinkpad/default.nix) | LVFS BIOS & hardware firmware security updates.<br>Commands: `fwupdmgr refresh && fwupdmgr get-updates` |
| `fprintd.service` | [`hosts/thinkpad/default.nix`](../hosts/thinkpad/default.nix) | Goodix fingerprint reader daemon.<br>Commands: `fprintd-enroll`, `fprintd-list dtoma` |
| `pcscd.service` | [`modules/nixos/security.nix`](../modules/nixos/security.nix) | Smartcard / YubiKey FIDO2 & PIV daemon.<br>Check key: `ykman info` |
| `power-profiles-daemon.service` | [`hosts/thinkpad/default.nix`](../hosts/thinkpad/default.nix) | Power modes (`power-saver` / `balanced` / `performance`, wired into Noctalia).<br>Command: `powerprofilesctl get` |
| `tailscaled.service` | [`hosts/thinkpad/default.nix`](../hosts/thinkpad/default.nix) | Tailscale VPN mesh.<br>Commands: `tailscale status`, `sudo tailscale up` |
| `apparmor.service` | [`modules/nixos/common.nix`](../modules/nixos/common.nix) | Linux AppArmor LSM confinement. |
| `nix-gc.timer` | [`modules/nixos/common.nix`](../modules/nixos/common.nix) | Weekly automatic garbage collection (`--delete-older-than 30d`).<br>Manual clean: `nh clean all --keep 5` |
| `cups.service` *(disabled)* | [`modules/nixos/common.nix`](../modules/nixos/common.nix) | Intentionally disabled (`services.printing.enable = false`); flip to `true` when you need to print. |
| `opentelemetry-collector.service` | [`modules/nixos/observability.nix`](../modules/nixos/observability.nix) | Local OTel Collector (`127.0.0.1:4317/:4318`) scraping `node_exporter` and `journald`, exporting to local Prometheus & Loki (and optionally dual-exporting to the homelab NUC). |
| `prometheus.service` / `prometheus-node-exporter.service` | [`modules/nixos/observability.nix`](../modules/nixos/observability.nix) | Localhost-only metrics store (`127.0.0.1:9090`, 7-day retention) & hardware/battery/thermal/Wi-Fi/systemd exporter (`127.0.0.1:9100`). |
| `loki.service` | [`modules/nixos/observability.nix`](../modules/nixos/observability.nix) | Localhost-only Loki 3.x OTLP log store (`127.0.0.1:3100`, 7-day compactor retention). |
| `grafana.service` | [`modules/nixos/observability.nix`](../modules/nixos/observability.nix) | Localhost-only Grafana UI (`http://127.0.0.1:3001`, read-only anonymous Viewer, pre-provisioned dashboards). |
| `opensnitchd.service` | [`modules/nixos/observability.nix`](../modules/nixos/observability.nix) | OpenSnitch eBPF per-process outbound network monitor (`DefaultAction=allow`, logs every `process -> dst_ip:port` via syslog into Loki/Grafana). Run `opensnitch-ui` anytime for interactive inspection/rules. |

---

## 6. Local Observability Stack (`obs` & Grafana)

Defined in [`modules/nixos/observability.nix`](../modules/nixos/observability.nix) with declarative dashboards in [`modules/nixos/dashboards/`](../modules/nixos/dashboards/). All services bind strictly to **`127.0.0.1`** (zero exposed ports when traveling).

- **Grafana UI:** `http://127.0.0.1:3001` (instant read-only Viewer access, zero login needed)
- **Pre-provisioned Dashboards:**
  1. **Workstation Hardware & Power** *(default home)* — CPU, RAM, NVMe free space & I/O, battery % & live wattage, CPU/NVMe/Wi-Fi temperatures.
  2. **Network & Firewall Monitor** — per-interface Rx/Tx throughput (`wlp1s0`, `tailscale0`), Wi-Fi signal dBm, TCP socket states, OpenSnitch eBPF per-process outbound connections (`process -> IP:port`), firewall refused packets & NetworkManager/Tailscale logs.
  3. **Systemd, AppVMs & Security Logs** — active/failed systemd units, journald error spikes, `appvm-*` / `microvm@*` logs, and `sudo` / `polkit` / `bolt` / `apparmor` events.
- **Quick CLI:**
  ```bash
  obs status    # Check service states and live RAM footprint of each component
  obs stop      # Pause the stack (e.g. long flight on battery)
  obs start     # Resume the stack
  obs url       # Print http://127.0.0.1:3001
  ```
- **Staging for Homelab:** Edit JSON dashboards in [`modules/nixos/dashboards/`](../modules/nixos/dashboards/), run `nh os test`, verify live at `http://127.0.0.1:3001`, then promote to `dtoma/homelab`. Set `workstation.observability.enableTempo = true` to test traces locally, or set `remoteGateway = "nuc.tailnet.ts.net:4317"` to dual-export to your homelab NUC.

---

## 7. Centralized Logging (`journalctl`)

```bash
# AppVM GUI / Waypipe / app stdout+stderr (user journal)
appvm logs discord -f
appvm logs firefox -n 50

# AppVM KVM hypervisor / guest boot console (system journal)
journalctl -u microvm@discord.service -b --no-pager

# Emacs daemon logs
journalctl --user -u emacs.service -b --no-pager

# Any host errors since boot (great for hardware/driver checks like Wi-Fi)
journalctl -b -p err --no-pager

# System-wide failed units
systemctl --failed
```

---

## 8. Live-Editable Configs vs. NixOS Rebuild

| File(s) | Reload Mechanism | Needs `nh os switch`? |
| :--- | :--- | :---: |
| [`dots/niri/config.kdl`](../dots/niri/config.kdl) | Hot-reloaded immediately by Niri on save | No |
| [`dots/emacs/init.el`](../dots/emacs/init.el) | `M-x eval-buffer` or `systemctl --user restart emacs` | No |
| [`dots/emacs/early-init.el`](../dots/emacs/early-init.el) | `systemctl --user restart emacs` | No |
| `modules/nixos/*`, `hosts/*`, `home/*`, `flake.nix` | `rebuild-test` (`nh os test`) → `rebuild` (`nh os switch`) | Yes |
