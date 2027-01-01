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
  hasAnyMicroVm = enabledAppVms != { };

  # Host-local Ed25519 keypair generated at runtime (never committed to this public repo).
  # Private key is readable only by root and @wheel (never by the `microvm` hypervisor user).
  # Public key lives in a separate 0755 dir mounted read-only into guests via virtiofs.
  keyDir = "/var/lib/microvms/appvm-key";
  keyFile = "${keyDir}/id_ed25519";
  pubDir = "/var/lib/microvms/appvm-pub";
  pubFile = "${pubDir}/authorized_keys";

  # Metadata consumed by lib/appvm.py.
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
      libnotify
      openssh
      python3
      systemd
      waypipe
    ];
    text = ''
      exec python3 ${../../lib/appvm.py} "${appVmRegistry}" "${keyFile}" "$@"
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
              # Linux IFNAMSIZ caps network interface names at 15 characters (e.g. `un-disposable`).
              id = "un-${builtins.substring 0 12 name}";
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

        # Unprivileged guest user by default; `allowSudo = true` enables sandboxed sudo inside disposable VMs.
        users.users.app = {
          isNormalUser = true;
          uid = 1000;
          home = "/home/app";
          createHome = true;
          extraGroups = lib.optionals vm.allowSudo [ "wheel" ];
        };
        security.sudo.wheelNeedsPassword = lib.mkIf vm.allowSudo false;

        # Ensure freshly formatted persistent home.img is owned by `app` on first boot.
        systemd.tmpfiles.rules = lib.optionals vm.persistentHome [
          "d /home/app 0700 app users -"
        ];

        # Reuse host font store paths (0 extra disk space) so CJK & emoji render cleanly.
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
          description = "Enable this Qubes-style KVM MicroVM.";
        };
        desktopName = lib.mkOption {
          type = lib.types.str;
          default = "${name} (MicroVM)";
          description = "Display name shown in Noctalia / KDE launchers.";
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
        createDesktopEntry = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Generate an XDG .desktop launcher entry for this AppVM.";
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
          description = "Unique localhost TCP port forwarded to guest SSH.";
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
        allowSudo = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Allow passwordless sudo for the guest `app` user inside this VM (e.g. disposable sandboxes).";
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
      Unified Qubes-style KVM MicroVMs (`microvm.nix` + `waypipe` + optional PipeWire audio).
      Persistent apps (e.g. Discord, Firefox) and ephemeral sandboxes (`disposable`) share this
      single builder and the `appvm` CLI (`appvm run`, `appvm shell`, `appvm exec`).
    '';
  };

  config = lib.mkMerge [
    {
      # Ephemeral disposable sandbox (replaces separate dispvm module; wiped on every stop).
      workstation.security.appVms.disposable = {
        enable = lib.mkDefault true;
        desktopName = lib.mkDefault "Disposable MicroVM";
        comment = lib.mkDefault "Ephemeral KVM sandbox (wiped on stop)";
        createDesktopEntry = lib.mkDefault false;
        sshPort = lib.mkDefault 2225;
        mac = lib.mkDefault "02:00:00:10:00:01";
        vcpu = lib.mkDefault 4;
        mem = lib.mkDefault 4096;
        persistentHome = lib.mkDefault false;
        audio = lib.mkDefault false;
        autoStop = lib.mkDefault true;
        allowSudo = lib.mkDefault true;
        packages = lib.mkDefault (
          with pkgs;
          [
            curl
            git
            jq
            python3
            ripgrep
            vim
          ]
        );
        command = lib.mkDefault "exec bash";
      };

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

      # Auto-provision a host-local Ed25519 control keypair so all AppVMs work out of the box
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
        ) enabledAppVms;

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
      # AppVM icon in Noctalia or KDE works seamlessly.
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

      environment.systemPackages = [
        appVmCli
        pkgs.waypipe
      ]
      ++ (lib.mapAttrsToList mkDesktopEntry (lib.filterAttrs (_: vm: vm.createDesktopEntry) enabledAppVms));
    })
  ];
}
