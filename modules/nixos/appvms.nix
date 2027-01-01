{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.workstation.security;
  enabledAppVms = lib.filterAttrs (_: vm: vm.enable) cfg.appVms;
  hasAnyMicroVm = cfg.disposableVm.enable || (enabledAppVms != { });

  # Host-local Ed25519 keypair generated at runtime (never committed to this public repo).
  # Private key is readable only by root and @wheel (never by the `microvm` hypervisor user).
  # Public key lives in a separate 0755 dir mounted read-only into guests via virtiofs.
  keyDir = "/var/lib/microvms/appvm-key";
  keyFile = "${keyDir}/id_ed25519";
  pubDir = "/var/lib/microvms/appvm-pub";
  pubFile = "${pubDir}/authorized_keys";

  # Metadata consumed by the `appvm` launcher CLI.
  appVmRegistry = pkgs.writeText "appvms.json" (
    builtins.toJSON (
      lib.mapAttrs (_name: vm: {
        inherit (vm)
          desktopName
          sshPort
          audio
          autoStop
          autostart
          persistentHome
          ;
      }) enabledAppVms
    )
  );

  appVmCli = pkgs.writeShellApplication {
    name = "appvm";
    runtimeInputs = with pkgs; [
      coreutils
      gnused
      jq
      libnotify
      openssh
      systemd
      waypipe
    ];
    text = ''
      REGISTRY="${appVmRegistry}"
      KEY_FILE="${keyFile}"

      notify() {
        notify-send -a "AppVM" "$1" "''${2:-}" >/dev/null 2>&1 || true
      }

      require_vm() {
        local name="$1"
        if ! jq -e --arg n "$name" 'has($n)' "$REGISTRY" >/dev/null; then
          echo "Unknown AppVM '$name'. Configured AppVMs:" >&2
          jq -r 'keys[]' "$REGISTRY" | sed 's/^/  - /' >&2
          exit 1
        fi
      }

      ssh_opts() {
        local port="$1"
        printf '%s\n' \
          -i "$KEY_FILE" \
          -p "$port" \
          -o IdentitiesOnly=yes \
          -o ForwardAgent=no \
          -o StrictHostKeyChecking=no \
          -o UserKnownHostsFile=/dev/null \
          -o LogLevel=ERROR \
          -o ConnectTimeout=3
      }

      scp_opts() {
        local port="$1"
        printf '%s\n' \
          -r \
          -i "$KEY_FILE" \
          -P "$port" \
          -o IdentitiesOnly=yes \
          -o ForwardAgent=no \
          -o StrictHostKeyChecking=no \
          -o UserKnownHostsFile=/dev/null \
          -o LogLevel=ERROR \
          -o ConnectTimeout=3
      }

      wait_ssh() {
        local name="$1"
        local port="$2"
        mapfile -t opts < <(ssh_opts "$port")
        for _ in $(seq 1 45); do
          if ssh "''${opts[@]}" app@127.0.0.1 true >/dev/null 2>&1; then
            return 0
          fi
          sleep 1
        done
        notify "AppVM '$name' failed to start" "Timed out waiting for SSH on 127.0.0.1:$port"
        echo "Timed out waiting for AppVM '$name' on 127.0.0.1:$port" >&2
        return 1
      }

      ensure_started() {
        local name="$1"
        local desktop_name="$2"
        local port="$3"
        if ! systemctl is-active --quiet "microvm@''${name}.service"; then
          notify "Starting $desktop_name..." "Booting isolated KVM MicroVM (a few seconds)"
          systemctl start "microvm@''${name}.service"
        fi
        wait_ssh "$name" "$port"
      }

      run_foreground() {
        local name="$1"
        local desktop_name port audio auto_stop status
        desktop_name="$(jq -r --arg n "$name" '.[$n].desktopName' "$REGISTRY")"
        port="$(jq -r --arg n "$name" '.[$n].sshPort' "$REGISTRY")"
        audio="$(jq -r --arg n "$name" '.[$n].audio' "$REGISTRY")"
        auto_stop="$(jq -r --arg n "$name" '.[$n].autoStop' "$REGISTRY")"

        ensure_started "$name" "$desktop_name" "$port"

        mapfile -t opts < <(ssh_opts "$port")
        if [[ "$audio" == "true" && -S "''${XDG_RUNTIME_DIR:-}/pulse/native" ]]; then
          opts+=(-R "/home/app/.pulse-native:''${XDG_RUNTIME_DIR}/pulse/native")
        fi

        set +e
        # Workaround/tuning: `-c none` skips CPU compression over local loopback; `--no-gpu` avoids
        # DMABUF/Vulkan negotiation because MicroVM guests have no GPU device.
        waypipe -c none --no-gpu ssh "''${opts[@]}" app@127.0.0.1 -- /etc/appvm-launch
        status=$?
        set -e

        if [[ "$auto_stop" == "true" ]]; then
          systemctl stop "microvm@''${name}.service" >/dev/null 2>&1 || true
          notify "$desktop_name stopped" "MicroVM shut down and RAM reclaimed"
        fi
        return "$status"
      }

      cmd="''${1:-}"
      case "$cmd" in
        list)
          jq -r 'to_entries[] | "\(.key)\t\(.value.desktopName)\tport=\(.value.sshPort)\taudio=\(.value.audio)\tautostart=\(.value.autostart)"' "$REGISTRY" |
            while IFS=$'\t' read -r name label port audio autostart; do
              gui_state="$(systemctl --user is-active "appvm-''${name}.service" 2>/dev/null || true)"
              vm_state="$(systemctl is-active "microvm@''${name}.service" 2>/dev/null || true)"
              printf "%-12s %-20s [gui:%-8s vm:%-8s] %s %s %s\n" "$name" "$label" "$gui_state" "$vm_state" "$port" "$audio" "$autostart"
            done
          ;;
        run | start)
          name="''${2:-}"
          if [[ -z "$name" ]]; then
            echo "Usage: appvm run <name> [--foreground]" >&2
            exit 1
          fi
          require_vm "$name"

          if [[ "''${3:-}" == "--foreground" || "''${3:-}" == "-f" ]]; then
            run_foreground "$name"
            exit 0
          fi

          # Refresh Wayland env in systemd --user so Waypipe binds the active Niri/GNOME/KDE socket.
          systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_RUNTIME_DIR >/dev/null 2>&1 || true
          if systemctl --user is-active --quiet "appvm-''${name}.service"; then
            echo "appvm-''${name}.service is already running (logs: appvm logs $name -f)"
            exit 0
          fi

          systemctl --user start "appvm-''${name}.service"
          echo "Started appvm-''${name}.service (logs: appvm logs $name -f)"
          ;;
        _exec)
          name="''${2:-}"
          require_vm "$name"
          run_foreground "$name"
          ;;
        logs)
          name="''${2:-}"
          if [[ -z "$name" ]]; then
            echo "Usage: appvm logs <name> [journalctl args, e.g. -f]" >&2
            exit 1
          fi
          require_vm "$name"
          shift 2
          if [[ $# -eq 0 ]]; then
            exec journalctl --user -u "appvm-''${name}.service" -n 100 --no-pager
          else
            exec journalctl --user -u "appvm-''${name}.service" "$@"
          fi
          ;;
        restart)
          name="''${2:-}"
          if [[ -z "$name" ]]; then
            echo "Usage: appvm restart <name>" >&2
            exit 1
          fi
          require_vm "$name"
          systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_RUNTIME_DIR >/dev/null 2>&1 || true
          systemctl --user restart "appvm-''${name}.service"
          echo "Restarted appvm-''${name}.service"
          ;;
        pull)
          name="''${2:-}"
          src="''${3:-}"
          dst="''${4:-.}"
          if [[ -z "$name" || -z "$src" ]]; then
            echo "Usage: appvm pull <name> <vm-path> [host-dest]" >&2
            exit 1
          fi
          require_vm "$name"
          desktop_name="$(jq -r --arg n "$name" '.[$n].desktopName' "$REGISTRY")"
          port="$(jq -r --arg n "$name" '.[$n].sshPort' "$REGISTRY")"
          ensure_started "$name" "$desktop_name" "$port"
          mapfile -t opts < <(scp_opts "$port")
          exec scp "''${opts[@]}" "app@127.0.0.1:$src" "$dst"
          ;;
        push)
          name="''${2:-}"
          src="''${3:-}"
          dst="''${4:-Downloads/}"
          if [[ -z "$name" || -z "$src" ]]; then
            echo "Usage: appvm push <name> <host-src> [vm-dest]" >&2
            exit 1
          fi
          require_vm "$name"
          desktop_name="$(jq -r --arg n "$name" '.[$n].desktopName' "$REGISTRY")"
          port="$(jq -r --arg n "$name" '.[$n].sshPort' "$REGISTRY")"
          ensure_started "$name" "$desktop_name" "$port"
          mapfile -t opts < <(scp_opts "$port")
          exec scp "''${opts[@]}" "$src" "app@127.0.0.1:$dst"
          ;;
        shell)
          name="''${2:-}"
          if [[ -z "$name" ]]; then
            echo "Usage: appvm shell <name>" >&2
            exit 1
          fi
          require_vm "$name"
          desktop_name="$(jq -r --arg n "$name" '.[$n].desktopName' "$REGISTRY")"
          port="$(jq -r --arg n "$name" '.[$n].sshPort' "$REGISTRY")"
          ensure_started "$name" "$desktop_name" "$port"
          mapfile -t opts < <(ssh_opts "$port")
          exec ssh "''${opts[@]}" app@127.0.0.1
          ;;
        stop)
          name="''${2:-}"
          if [[ -z "$name" ]]; then
            echo "Usage: appvm stop <name>" >&2
            exit 1
          fi
          require_vm "$name"
          systemctl --user stop "appvm-''${name}.service" >/dev/null 2>&1 || true
          systemctl stop "microvm@''${name}.service" >/dev/null 2>&1 || true
          echo "Stopped appvm-''${name}.service and microvm@''${name}.service"
          ;;
        status)
          name="''${2:-}"
          if [[ -z "$name" ]]; then
            echo "Usage: appvm status <name>" >&2
            exit 1
          fi
          require_vm "$name"
          echo "=== User GUI Session (appvm-''${name}.service) ==="
          systemctl --user status "appvm-''${name}.service" --no-pager || true
          echo ""
          echo "=== KVM Hypervisor (microvm@''${name}.service) ==="
          systemctl status "microvm@''${name}.service" --no-pager || true
          ;;
        reset)
          name="''${2:-}"
          if [[ -z "$name" ]]; then
            echo "Usage: appvm reset <name>" >&2
            exit 1
          fi
          require_vm "$name"
          systemctl --user stop "appvm-''${name}.service" >/dev/null 2>&1 || true
          systemctl stop "microvm@''${name}.service" >/dev/null 2>&1 || true
          img="/var/lib/microvms/''${name}/home.img"
          if [[ -f "$img" ]]; then
            echo "Wiping persistent state image $img..."
            sudo rm -f "$img"
            echo "Done. Next launch will initialize a fresh /home/app."
          else
            echo "No persistent image found at $img."
          fi
          ;;
        *)
          cat <<'EOF'
      Usage:
        appvm list                        # List configured AppVMs and GUI/VM state
        appvm run <name> [--foreground]   # Launch AppVM via systemd --user (returns immediately)
        appvm logs <name> [-f]            # View/follow centralized journald logs
        appvm pull <name> <vm-src> [dst]  # Copy a file/dir out of the AppVM via scp
        appvm push <name> <src> [vm-dst]  # Copy a file/dir into the AppVM (default: Downloads/)
        appvm restart <name>              # Restart the AppVM GUI session
        appvm stop <name>                 # Stop GUI session and power off MicroVM
        appvm status <name>               # Show both user & hypervisor systemd status
        appvm shell <name>                # Open shell inside the AppVM
        appvm reset <name>                # Stop AppVM and wipe its persistent home.img
      EOF
          exit 1
          ;;
      esac
    '';
  };

  mkDesktopEntry =
    name: vm:
    pkgs.makeDesktopItem {
      name = "appvm-${name}";
      desktopName = vm.desktopName;
      genericName = "Isolated AppVM";
      comment = vm.comment;
      exec = "${appVmCli}/bin/appvm run ${name}";
      icon = vm.icon;
      categories = vm.categories;
      terminal = false;
    };

  mkGuestConfig =
    name: vm:
    {
      inherit pkgs;
      autostart = false; # 0 MB RAM and 0% battery until launched

      config = {
        imports = [ vm.extraGuestConfig ];

        networking.hostName = "appvm-${name}";
        system.stateVersion = "26.05";

        microvm = {
          hypervisor = "qemu";
          vcpu = vm.vcpu;
          mem = vm.mem;
          # Free page reporting lets QEMU hand unused guest RAM back to the host automatically.
          balloon = true;

          # User-mode NAT works seamlessly on Wi-Fi, hotspots, and VPNs with zero inbound exposure.
          interfaces = [
            {
              type = "user";
              id = "usernet-${name}";
              mac = vm.mac;
            }
          ];

          forwardPorts = [
            {
              from = "host";
              host.address = "127.0.0.1";
              host.port = vm.sshPort;
              guest.port = 22;
            }
          ];

          # Qubes AppVM model: ephemeral OS root + optional isolated persistent /home/app disk.
          volumes = lib.optionals vm.persistentHome [
            {
              image = "home.img";
              mountPoint = "/home/app";
              size = vm.homeSizeMiB;
              autoCreate = true;
              fsType = "ext4";
            }
          ];

          # Share ONLY read-only /nix/store + host's public control key (zero host $HOME or secrets).
          shares = [
            {
              proto = "virtiofs";
              tag = "ro-store";
              source = "/nix/store";
              mountPoint = "/nix/.ro-store";
            }
            {
              proto = "virtiofs";
              tag = "appvm-ssh-pub";
              source = pubDir;
              mountPoint = "/etc/ssh/appvm-keys";
              readOnly = true;
            }
          ];
        };

        networking.useDHCP = true;
        networking.firewall.enable = true;
        networking.firewall.allowedTCPPorts = [ 22 ];

        # Hardened SSH strictly for Waypipe + PipeWire-Pulse Unix socket forwarding.
        services.openssh = {
          enable = true;
          # Workaround: override NixOS's default /etc/ssh/authorized_keys.d/%u so sshd only trusts
          # the host-generated pubkey mounted read-only via virtiofs (no keys baked into /nix/store
          # and /home/app cannot inject extra authorized_keys).
          authorizedKeysFiles = lib.mkForce [ "/etc/ssh/appvm-keys/authorized_keys" ];
          settings = {
            PermitRootLogin = "no";
            PasswordAuthentication = false;
            KbdInteractiveAuthentication = false;
            AllowStreamLocalForwarding = true;
            StreamLocalBindUnlink = true;
          };
        };

        # Unprivileged guest user (NOT in wheel, zero sudo even inside the MicroVM).
        users.users.app = {
          isNormalUser = true;
          uid = 1000;
          home = "/home/app";
          createHome = true;
        };

        # Ensure freshly formatted persistent home.img is owned by `app` on first boot.
        systemd.tmpfiles.rules = [
          "d /home/app 0700 app users -"
        ];

        # Reuse the exact same host font store paths (0 extra disk space) so CJK & emoji render cleanly.
        fonts = {
          enableDefaultPackages = true;
          packages = with pkgs; [
            nerd-fonts.fira-code
            noto-fonts
            noto-fonts-cjk-sans
            noto-fonts-color-emoji
          ];
          fontconfig = {
            enable = true;
            defaultFonts = {
              monospace = [ "FiraCode Nerd Font" ];
              sansSerif = [
                "Noto Sans"
                "Noto Sans CJK SC"
              ];
            };
          };
        };

        # Immutable guest launcher (avoids SSH argument quoting issues and cannot be tampered with by /home/app).
        environment.etc."appvm-launch" = {
          mode = "0755";
          source = pkgs.writeShellScript "appvm-launch-${name}" ''
            export PATH="/run/current-system/sw/bin:$PATH"
            export XDG_SESSION_TYPE=wayland
            export NIXOS_OZONE_WL=1
            export XDG_RUNTIME_DIR="/run/user/$(id -u)"
            export DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u)/bus"
            if [ -S "/home/app/.pulse-native" ]; then
              export PULSE_SERVER="unix:/home/app/.pulse-native"
            fi
            ${vm.command}
          '';
        };

        environment.systemPackages =
          with pkgs;
          [
            waypipe
            xdg-utils
          ]
          ++ vm.packages;
      };
    };

  appVmSubmodule = lib.types.submodule (
    { name, ... }:
    {
      options = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Enable this Qubes-style GUI AppVM.";
        };
        desktopName = lib.mkOption {
          type = lib.types.str;
          default = "${name} (MicroVM)";
          description = "Display name shown in Noctalia / GNOME / KDE launchers.";
        };
        comment = lib.mkOption {
          type = lib.types.str;
          default = "Run ${name} isolated inside a KVM MicroVM";
          description = "Desktop entry comment.";
        };
        icon = lib.mkOption {
          type = lib.types.str;
          default = "utilities-terminal";
          description = "Icon name or store path for the desktop entry.";
        };
        categories = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ "Network" ];
          description = "XDG desktop menu categories.";
        };
        packages = lib.mkOption {
          type = lib.types.listOf lib.types.package;
          default = [ ];
          description = "Packages installed inside this AppVM.";
        };
        command = lib.mkOption {
          type = lib.types.str;
          description = "Shell command executed inside the guest over Waypipe.";
        };
        sshPort = lib.mkOption {
          type = lib.types.port;
          description = "Unique localhost TCP port forwarded to guest SSH (avoid 2225 used by dispvm).";
        };
        mac = lib.mkOption {
          type = lib.types.str;
          description = "Unique locally-administered MAC address (e.g. 02:00:00:10:01:xx).";
        };
        vcpu = lib.mkOption {
          type = lib.types.ints.positive;
          default = 2;
          description = "Virtual CPU count for this AppVM.";
        };
        mem = lib.mkOption {
          type = lib.types.ints.positive;
          default = 3072;
          description = "RAM in MiB (avoid exact 2048 MiB due to QEMU microvm bug #171; ballooning reclaims unused RAM).";
        };
        persistentHome = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Persist /home/app in an isolated ext4 disk image while keeping OS root ephemeral.";
        };
        homeSizeMiB = lib.mkOption {
          type = lib.types.ints.positive;
          default = 2048;
          description = "Size of the isolated persistent /home/app disk image in MiB.";
        };
        audio = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Forward host PipeWire-Pulse socket over SSH for speaker & microphone access.";
        };
        autoStop = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Automatically power off the MicroVM when the app exits to reclaim 100% of RAM.";
        };
        autostart = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Automatically launch appvm-<name>.service on graphical Wayland login.";
        };
        extraGuestConfig = lib.mkOption {
          type = lib.types.deferredModule;
          default = { };
          description = "Optional additional NixOS guest module configuration.";
        };
      };
    }
  );
in
{
  options.workstation.security.appVms = lib.mkOption {
    type = lib.types.attrsOf appVmSubmodule;
    default = { };
    description = ''
      Reusable Qubes-style GUI AppVMs running under KVM (`microvm.nix` + `waypipe` + optional
      PipeWire audio forwarding). Add any new app as an attribute set here to automatically get
      a hardened MicroVM, systemd user service (`appvm-<name>.service`) with journald logging,
      persistent isolated `/home/app`, `appvm run <name>`, and desktop icon.
    '';
  };

  config = lib.mkMerge [
    # Default Discord AppVM (reusable template example — disable or tune per host if desired).
    {
      workstation.security.appVms.discord = {
        enable = lib.mkDefault true;
        desktopName = lib.mkDefault "Discord (MicroVM)";
        comment = lib.mkDefault "Isolated Discord inside a KVM MicroVM (voice enabled, zero host file access)";
        icon = lib.mkDefault "${pkgs.discord}/share/icons/hicolor/256x256/apps/discord.png";
        categories = lib.mkDefault [
          "Network"
          "InstantMessaging"
        ];
        sshPort = lib.mkDefault 2230;
        mac = lib.mkDefault "02:00:00:10:01:01";
        vcpu = lib.mkDefault 2;
        mem = lib.mkDefault 3072;
        persistentHome = lib.mkDefault true;
        homeSizeMiB = lib.mkDefault 2048;
        audio = lib.mkDefault true;
        autoStop = lib.mkDefault true;
        autostart = lib.mkDefault false;
        packages = lib.mkDefault [ pkgs.discord ];
        # Workarounds for Discord inside a GPU-less NixOS MicroVM:
        #   - SKIP_HOST_UPDATE: avoids Discord blocking launch waiting for an imperative .deb update
        #   - MINIMIZE_TO_TRAY=false: closing the window exits cleanly so systemd stops the MicroVM
        #   - --disable-gpu*: skips GPU/Vulkan probing that stalls or crashes without a VM GPU
        command = lib.mkDefault ''
          mkdir -p "$HOME/.config/discord"
          if [ ! -f "$HOME/.config/discord/settings.json" ]; then
            printf '{\n  "SKIP_HOST_UPDATE": true,\n  "MINIMIZE_TO_TRAY": false\n}\n' > "$HOME/.config/discord/settings.json"
          fi
          exec discord --ozone-platform=wayland --enable-features=UseOzonePlatform,WaylandWindowDecorations --disable-gpu --disable-gpu-compositing
        '';
      };

      workstation.security.appVms.firefox = {
        enable = lib.mkDefault true;
        desktopName = lib.mkDefault "Firefox (MicroVM)";
        comment = lib.mkDefault "Isolated Firefox inside a KVM MicroVM (hardened policies, uBlock Origin, PipeWire audio)";
        icon = lib.mkDefault "firefox";
        categories = lib.mkDefault [
          "Network"
          "WebBrowser"
        ];
        sshPort = lib.mkDefault 2231;
        mac = lib.mkDefault "02:00:00:10:01:02";
        vcpu = lib.mkDefault 4;
        mem = lib.mkDefault 4096;
        persistentHome = lib.mkDefault true;
        homeSizeMiB = lib.mkDefault 4096;
        audio = lib.mkDefault true;
        autoStop = lib.mkDefault true;
        autostart = lib.mkDefault false;
        packages = lib.mkDefault [ ];
        extraGuestConfig = {
          imports = [ ./firefox-policies.nix ];
        };
        command = lib.mkDefault ''
          mkdir -p "$HOME/Downloads"
          export MOZ_ENABLE_WAYLAND=1
          exec firefox
        '';
      };
    }

    (lib.mkIf hasAnyMicroVm {
      assertions = lib.mapAttrsToList (name: vm: {
        assertion = vm.mem != 2048;
        message = "workstation.security.appVms.${name}.mem must not be 2048 (QEMU microvm hangs at exact 2048 MiB; use e.g. 2560 or 3072).";
      }) enabledAppVms;

      microvm.host.enable = true;

      # Auto-provision a host-local Ed25519 control keypair so AppVMs & dispvm work out of the box
      # with zero secrets stored in this public Git repository.
      systemd.services =
        {
          microvm-appvm-key = {
            description = "Generate host-local Ed25519 control keypair for workstation MicroVMs";
            wantedBy = [ "multi-user.target" ];
            before = [
              "microvm@.service"
              "microvm-virtiofsd@.service"
            ];
            serviceConfig = {
              Type = "oneshot";
              RemainAfterExit = true;
            };
            path = with pkgs; [
              coreutils
              openssh
            ];
            script = ''
              install -d -m 0750 -o root -g wheel "${keyDir}"
              install -d -m 0755 -o root -g root "${pubDir}"
              if [ ! -f "${keyFile}" ]; then
                ssh-keygen -t ed25519 -N "" -C "workstation-appvm-control" -f "${keyFile}"
              fi
              chown root:wheel "${keyFile}"
              chmod 0640 "${keyFile}"
              install -m 0644 -o root -g root "${keyFile}.pub" "${pubFile}"
            '';
          };

          "microvm-virtiofsd@" = {
            wants = [ "microvm-appvm-key.service" ];
            after = [ "microvm-appvm-key.service" ];
          };
        }
        // lib.mapAttrs' (
          name: _:
          lib.nameValuePair "microvm-virtiofsd@${name}" {
            wants = [ "microvm-appvm-key.service" ];
            after = [ "microvm-appvm-key.service" ];
          }
        ) enabledAppVms
        // lib.optionalAttrs cfg.disposableVm.enable {
          "microvm-virtiofsd@disposable" = {
            wants = [ "microvm-appvm-key.service" ];
            after = [ "microvm-appvm-key.service" ];
          };
        };

      # Per-AppVM systemd --user services: non-blocking launch, centralized journald logging,
      # automatic VM power-off on session logout/close, and optional login autostart.
      systemd.user.services = lib.mapAttrs' (
        name: vm:
        lib.nameValuePair "appvm-${name}" {
          description = "${vm.desktopName} (Waypipe GUI session)";
          partOf = [ "graphical-session.target" ];
          after = [
            "graphical-session.target"
            "pipewire-pulse.service"
          ];
          wantedBy = lib.optionals vm.autostart [ "graphical-session.target" ];
          serviceConfig = {
            Type = "simple";
            ExecStart = "${appVmCli}/bin/appvm _exec ${name}";
            KillMode = "control-group";
            Restart = "no";
            SyslogIdentifier = "appvm-${name}";
          }
          // lib.optionalAttrs vm.autoStop {
            ExecStopPost = "-${pkgs.systemd}/bin/systemctl stop microvm@${name}.service";
          };
        }
      ) enabledAppVms;

      # Allow @wheel users to start/stop microvm@*.service without sudo prompts so clicking an
      # AppVM icon in Noctalia, GNOME, or KDE works seamlessly.
      security.polkit.extraConfig = ''
        polkit.addRule(function(action, subject) {
          if (action.id == "org.freedesktop.systemd1.manage-units" &&
              /^microvm@[a-z0-9-]+\.service$/.test(action.lookup("unit")) &&
              subject.isInGroup("wheel")) {
            return polkit.Result.YES;
          }
        });
      '';

      microvm.vms = lib.mapAttrs mkGuestConfig enabledAppVms;

      environment.systemPackages = lib.optionals (enabledAppVms != { }) (
        [ appVmCli ] ++ (lib.mapAttrsToList mkDesktopEntry enabledAppVms)
      );
    })
  ];
}
