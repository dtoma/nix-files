#!/usr/bin/env python3
"""Minimal stdlib Python 3 CLI for managing workstation KVM AppVMs & disposable MicroVMs.

Invoked via the Nix wrapper in modules/nixos/appvms.nix:
    appvm.py <registry.json> <key_file> <command> [args...]
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
import time
from pathlib import Path
from typing import Any

USAGE = """\
Usage:
  appvm list                        # List configured AppVMs and GUI/VM state
  appvm run <name> [--foreground]   # Launch AppVM via systemd --user (returns immediately)
  appvm exec <name> <cmd...>        # Run an ad-hoc command/GUI app inside a VM via Waypipe
  appvm logs <name> [journalctl..]  # View/follow centralized journald logs
  appvm pull <name> <vm-src> [dst]  # Copy a file/dir out of the AppVM via scp
  appvm push <name> <src> [vm-dst]  # Copy a file/dir into the AppVM (default: Downloads/)
  appvm restart <name>              # Restart the AppVM GUI session
  appvm stop <name>                 # Stop GUI session and power off MicroVM
  appvm status <name>               # Show both user & hypervisor systemd status
  appvm shell <name>                # Open interactive shell inside the AppVM
  appvm reset <name>                # Stop AppVM and wipe its persistent home.img
"""


def notify(title: str, body: str = "") -> None:
    try:
        subprocess.run(
            ["notify-send", "-a", "AppVM", title, body],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )
    except OSError:
        pass


def require_vm(registry: dict[str, Any], name: str) -> dict[str, Any]:
    if name not in registry:
        print(f"Unknown AppVM '{name}'. Configured AppVMs:", file=sys.stderr)
        for key in sorted(registry):
            print(f"  - {key}", file=sys.stderr)
        sys.exit(1)
    return registry[name]


def ssh_opts(key_file: str, port: int, *, scp: bool = False) -> list[str]:
    port_flag = "-P" if scp else "-p"
    opts = [
        *(["-r"] if scp else []),
        "-i",
        key_file,
        port_flag,
        str(port),
        "-o",
        "IdentitiesOnly=yes",
        "-o",
        "ForwardAgent=no",
        "-o",
        "StrictHostKeyChecking=no",
        "-o",
        "UserKnownHostsFile=/dev/null",
        "-o",
        "LogLevel=ERROR",
        "-o",
        "ConnectTimeout=3",
    ]
    return opts


def is_unit_active(unit: str, *, user: bool = False) -> bool:
    cmd = ["systemctl", *(["--user"] if user else []), "is-active", "--quiet", unit]
    return subprocess.run(cmd, check=False).returncode == 0


def unit_state(unit: str, *, user: bool = False) -> str:
    cmd = ["systemctl", *(["--user"] if user else []), "is-active", unit]
    res = subprocess.run(cmd, capture_output=True, text=True, check=False)
    return res.stdout.strip() or "inactive"


def import_wayland_env() -> None:
    # Refresh Wayland env in systemd --user so Waypipe binds the active Niri/KDE socket.
    subprocess.run(
        [
            "systemctl",
            "--user",
            "import-environment",
            "WAYLAND_DISPLAY",
            "XDG_CURRENT_DESKTOP",
            "XDG_RUNTIME_DIR",
        ],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        check=False,
    )


def ensure_started(key_file: str, name: str, vm: dict[str, Any]) -> None:
    unit = f"microvm@{name}.service"
    port = int(vm["sshPort"])
    if not is_unit_active(unit):
        notify(f"Starting {vm['desktopName']}...", "Booting isolated KVM MicroVM (a few seconds)")
        subprocess.run(["systemctl", "start", unit], check=True)

    probe = ["ssh", *ssh_opts(key_file, port), "app@127.0.0.1", "true"]
    for _ in range(45):
        if subprocess.run(probe, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False).returncode == 0:
            return
        time.sleep(1)

    notify(f"AppVM '{name}' failed to start", f"Timed out waiting for SSH on 127.0.0.1:{port}")
    print(f"Timed out waiting for AppVM '{name}' on 127.0.0.1:{port}", file=sys.stderr)
    sys.exit(1)


def run_waypipe(key_file: str, name: str, vm: dict[str, Any], remote_cmd: list[str]) -> int:
    ensure_started(key_file, name, vm)
    opts = ssh_opts(key_file, int(vm["sshPort"]))
    xdg_runtime = os.environ.get("XDG_RUNTIME_DIR", "")
    pulse_sock = Path(xdg_runtime) / "pulse" / "native"
    if vm.get("audio") and xdg_runtime and pulse_sock.is_socket():
        opts.extend(["-R", f"/home/app/.pulse-native:{pulse_sock}"])

    # Workaround/tuning: `-c none` skips CPU compression over local loopback; `--no-gpu` avoids
    # DMABUF/Vulkan negotiation because MicroVM guests have no GPU device.
    cmd = ["waypipe", "-c", "none", "--no-gpu", "ssh", *opts, "app@127.0.0.1", "--", *remote_cmd]
    rc = subprocess.run(cmd, check=False).returncode

    if vm.get("autoStop"):
        subprocess.run(
            ["systemctl", "stop", f"microvm@{name}.service"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )
        notify(f"{vm['desktopName']} stopped", "MicroVM shut down and RAM reclaimed")
    return rc


def main(argv: list[str]) -> int:
    if len(argv) < 3:
        print(USAGE, end="", file=sys.stderr)
        return 1

    registry_path = Path(argv[0])
    key_file = argv[1]
    cmd = argv[2]
    args = argv[3:]
    registry: dict[str, Any] = json.loads(registry_path.read_text(encoding="utf-8"))

    if cmd == "list":
        for name in sorted(registry):
            vm = registry[name]
            gui = unit_state(f"appvm-{name}.service", user=True)
            state = unit_state(f"microvm@{name}.service")
            kind = "persist" if vm.get("persistentHome") else "ephemeral"
            print(
                f"{name:<12} {vm['desktopName']:<22} [gui:{gui:<8} vm:{state:<8}] "
                f"port={vm['sshPort']} {kind}"
            )
        return 0

    if cmd in ("run", "start"):
        if not args:
            print("Usage: appvm run <name> [--foreground]", file=sys.stderr)
            return 1
        name = args[0]
        vm = require_vm(registry, name)
        if len(args) > 1 and args[1] in ("--foreground", "-f"):
            return run_waypipe(key_file, name, vm, ["/etc/appvm-launch"])

        import_wayland_env()
        unit = f"appvm-{name}.service"
        if is_unit_active(unit, user=True):
            print(f"{unit} is already running (logs: appvm logs {name} -f)")
            return 0
        subprocess.run(["systemctl", "--user", "start", unit], check=True)
        print(f"Started {unit} (logs: appvm logs {name} -f)")
        return 0

    if cmd == "_exec":
        if not args:
            return 1
        name = args[0]
        vm = require_vm(registry, name)
        return run_waypipe(key_file, name, vm, ["/etc/appvm-launch"])

    if cmd == "exec":
        if len(args) < 2:
            print("Usage: appvm exec <name> <command> [args...]", file=sys.stderr)
            return 1
        name = args[0]
        vm = require_vm(registry, name)
        return run_waypipe(key_file, name, vm, args[1:])

    if cmd == "logs":
        if not args:
            print("Usage: appvm logs <name> [journalctl args, e.g. -f]", file=sys.stderr)
            return 1
        name = args[0]
        require_vm(registry, name)
        extra = args[1:] or ["-n", "100", "--no-pager"]
        os.execvp("journalctl", ["journalctl", "--user", "-u", f"appvm-{name}.service", *extra])

    if cmd == "restart":
        if not args:
            print("Usage: appvm restart <name>", file=sys.stderr)
            return 1
        name = args[0]
        require_vm(registry, name)
        import_wayland_env()
        subprocess.run(["systemctl", "--user", "restart", f"appvm-{name}.service"], check=True)
        print(f"Restarted appvm-{name}.service")
        return 0

    if cmd in ("pull", "push"):
        if len(args) < 2:
            hint = "<vm-path> [host-dest]" if cmd == "pull" else "<host-src> [vm-dest]"
            print(f"Usage: appvm {cmd} <name> {hint}", file=sys.stderr)
            return 1
        name, src = args[0], args[1]
        dst = args[2] if len(args) > 2 else ("." if cmd == "pull" else "Downloads/")
        vm = require_vm(registry, name)
        ensure_started(key_file, name, vm)
        opts = ssh_opts(key_file, int(vm["sshPort"]), scp=True)
        if cmd == "pull":
            os.execvp("scp", ["scp", *opts, f"app@127.0.0.1:{src}", dst])
        os.execvp("scp", ["scp", *opts, src, f"app@127.0.0.1:{dst}"])

    if cmd == "shell":
        if not args:
            print("Usage: appvm shell <name>", file=sys.stderr)
            return 1
        name = args[0]
        vm = require_vm(registry, name)
        ensure_started(key_file, name, vm)
        opts = ssh_opts(key_file, int(vm["sshPort"]))
        os.execvp("ssh", ["ssh", *opts, "app@127.0.0.1"])

    if cmd == "stop":
        if not args:
            print("Usage: appvm stop <name>", file=sys.stderr)
            return 1
        name = args[0]
        require_vm(registry, name)
        subprocess.run(
            ["systemctl", "--user", "stop", f"appvm-{name}.service"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )
        subprocess.run(
            ["systemctl", "stop", f"microvm@{name}.service"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )
        print(f"Stopped appvm-{name}.service and microvm@{name}.service")
        return 0

    if cmd == "status":
        if not args:
            print("Usage: appvm status <name>", file=sys.stderr)
            return 1
        name = args[0]
        require_vm(registry, name)
        print(f"=== User GUI Session (appvm-{name}.service) ===")
        subprocess.run(["systemctl", "--user", "status", f"appvm-{name}.service", "--no-pager"], check=False)
        print(f"\n=== KVM Hypervisor (microvm@{name}.service) ===")
        subprocess.run(["systemctl", "status", f"microvm@{name}.service", "--no-pager"], check=False)
        return 0

    if cmd == "reset":
        if not args:
            print("Usage: appvm reset <name>", file=sys.stderr)
            return 1
        name = args[0]
        require_vm(registry, name)
        subprocess.run(
            ["systemctl", "--user", "stop", f"appvm-{name}.service"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )
        subprocess.run(
            ["systemctl", "stop", f"microvm@{name}.service"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )
        img = Path(f"/var/lib/microvms/{name}/home.img")
        if img.exists():
            print(f"Wiping persistent state image {img}...")
            subprocess.run(["sudo", "rm", "-f", str(img)], check=True)
            print("Done. Next launch will initialize a fresh /home/app.")
        else:
            print(f"No persistent image found at {img}.")
        return 0

    print(USAGE, end="", file=sys.stderr)
    return 1


if __name__ == "__main__":
    if len(sys.argv) == 2 and sys.argv[1] in ("-h", "--help"):
        print(USAGE, end="")
        sys.exit(0)
    sys.exit(main(sys.argv[1:]))
