{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.workstation.security;

  mkNixPak = inputs.nixpak.lib.nixpak {
    inherit lib pkgs;
  };

  # Bubblewrap-sandboxed Firefox with full native Wayland/GPU/PipeWire acceleration
  # and zero access to ~/.ssh, ~/.config/sops/age, or ~/.gnupg.
  sandboxedFirefox = mkNixPak {
    config =
      { sloth, ... }:
      {
        app.package = pkgs.firefox;
        flatpak.appId = "org.mozilla.firefox";

        dbus.policies = {
          "org.freedesktop.portal.Desktop" = "talk";
          "org.freedesktop.portal.Documents" = "talk";
          "org.freedesktop.Notifications" = "talk";
          "org.a11y.Bus" = "talk";
        };

        gpu.enable = true;
        gpu.provider = "bundle";
        fonts.enable = true;
        locale.enable = true;

        bubblewrap = {
          network = true;
          sockets = {
            wayland = true;
            pipewire = true;
            pulse = true;
          };
          bind = {
            rw = [
              (sloth.concat' sloth.homeDir "/Downloads")
              (sloth.concat' sloth.homeDir "/.mozilla")
              (sloth.concat' sloth.xdgCacheHome "/mozilla")
            ];
            ro = [
              "/etc/resolv.conf"
              "/etc/ssl/certs"
            ];
          };
        };
      };
  };

  dispVmCli = pkgs.writeShellApplication {
    name = "dispvm";
    runtimeInputs = with pkgs; [
      openssh
      systemd
      waypipe
    ];
    text = ''
      SSH_PORT="${toString cfg.disposableVm.sshForwardPort}"
      SSH_OPTS=(
        -i /var/lib/microvms/appvm-key/id_ed25519
        -p "$SSH_PORT"
        -o IdentitiesOnly=yes
        -o ForwardAgent=no
        -o StrictHostKeyChecking=no
        -o UserKnownHostsFile=/dev/null
        -o LogLevel=ERROR
        -o ConnectTimeout=3
      )

      wait_ssh() {
        echo -n "Waiting for disposable MicroVM on 127.0.0.1:$SSH_PORT"
        for _ in $(seq 1 40); do
          if ssh "''${SSH_OPTS[@]}" disp@127.0.0.1 true >/dev/null 2>&1; then
            echo " ready."
            return 0
          fi
          sleep 1
          echo -n "."
        done
        echo " timed out!" >&2
        return 1
      }

      case "''${1:-}" in
        start)
          systemctl start microvm@disposable.service
          wait_ssh
          ;;
        ssh)
          if ! systemctl is-active --quiet microvm@disposable.service; then
            systemctl start microvm@disposable.service
            wait_ssh
          fi
          exec ssh "''${SSH_OPTS[@]}" disp@127.0.0.1
          ;;
        gui)
          shift
          if [[ $# -eq 0 ]]; then
            echo "Usage: dispvm gui <command> [args...]" >&2
            exit 1
          fi
          if ! systemctl is-active --quiet microvm@disposable.service; then
            systemctl start microvm@disposable.service
            wait_ssh
          fi
          exec waypipe -c none --no-gpu ssh "''${SSH_OPTS[@]}" disp@127.0.0.1 -- "$@"
          ;;
        stop)
          echo "Stopping disposable MicroVM (ephemeral root will be discarded)..."
          systemctl stop microvm@disposable.service
          ;;
        status)
          systemctl status microvm@disposable.service --no-pager || true
          ;;
        *)
          cat <<'EOF'
      Usage:
        dispvm start              # Boot fresh ephemeral MicroVM
        dispvm ssh                # Shell into disposable MicroVM (auto-starts)
        dispvm gui <cmd> [args]   # Run isolated GUI app via Waypipe
        dispvm stop               # Destroy ephemeral MicroVM state
        dispvm status             # Check MicroVM systemd state
      EOF
          exit 1
          ;;
      esac
    '';
  };
in
{
  imports = [
    ./appvms.nix
    inputs.impermanence.nixosModules.impermanence
    inputs.microvm.nixosModules.host
  ];

  options.workstation.security = {
    sandboxedFirefox = lib.mkEnableOption "Replace stock Firefox with NixPak/Bubblewrap-sandboxed Firefox";

    disposableVm = {
      enable = lib.mkEnableOption "On-demand Qubes-style disposable MicroVM (0 idle RAM/battery)" // {
        default = true;
      };
      vcpu = lib.mkOption {
        type = lib.types.int;
        default = 4;
      };
      mem = lib.mkOption {
        type = lib.types.int;
        default = 4096;
      };
      sshForwardPort = lib.mkOption {
        type = lib.types.port;
        default = 2225;
      };
      authorizedKeyFiles = lib.mkOption {
        type = lib.types.listOf lib.types.path;
        default = [ ];
        description = "Optional local SSH public key paths (never commit private keys).";
      };
    };
  };

  config = {
    # Hardware security keys (YubiKey FIDO2 sk-ssh-ed25519 / WebAuthn Passkeys).
    services.pcscd.enable = true;
    services.udev.packages = [ pkgs.yubikey-personalization ];

    programs.firefox.enable = lib.mkIf cfg.sandboxedFirefox (lib.mkForce false);

    environment.systemPackages =
      with pkgs;
      [
        bubblewrap
        libfido2
        yubikey-manager
      ]
      ++ lib.optional cfg.sandboxedFirefox sandboxedFirefox.config.env
      ++ lib.optionals cfg.disposableVm.enable [
        waypipe
        dispVmCli
      ];

    # On-demand disposable MicroVM (`dispvm ssh` / `dispvm gui <app>` / `dispvm stop`).
    microvm.vms.disposable = lib.mkIf cfg.disposableVm.enable {
      inherit pkgs;
      autostart = false; # 0 MB RAM and 0% battery until explicitly started

      config = {
        networking.hostName = "dispvm";
        system.stateVersion = "26.05";

        microvm = {
          hypervisor = "qemu"; # User-mode NAT works seamlessly on laptop Wi-Fi/hotspots
          vcpu = cfg.disposableVm.vcpu;
          mem = cfg.disposableVm.mem;
          balloon = true;

          interfaces = [
            {
              type = "user";
              id = "usernet-disp";
              mac = "02:00:00:10:00:01";
            }
          ];

          forwardPorts = [
            {
              from = "host";
              host.address = "127.0.0.1";
              host.port = cfg.disposableVm.sshForwardPort;
              guest.port = 22;
            }
          ];

          # Mount ONLY the guest's read-only /nix/store + host's public control key — zero host $HOME or secrets.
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
              source = "/var/lib/microvms/appvm-pub";
              mountPoint = "/etc/ssh/appvm-keys";
              readOnly = true;
            }
          ];
        };

        networking.useDHCP = true;
        networking.firewall.enable = true;
        networking.firewall.allowedTCPPorts = [ 22 ];

        services.openssh = {
          enable = true;
          authorizedKeysFiles = lib.mkForce [ "/etc/ssh/appvm-keys/authorized_keys" ];
          settings = {
            PermitRootLogin = "no";
            PasswordAuthentication = false;
            KbdInteractiveAuthentication = false;
          };
        };

        users.users.disp = {
          isNormalUser = true;
          extraGroups = [ "wheel" ];
          openssh.authorizedKeys.keyFiles = cfg.disposableVm.authorizedKeyFiles;
        };
        security.sudo.wheelNeedsPassword = false;

        environment.systemPackages = with pkgs; [
          curl
          git
          jq
          python3
          ripgrep
          vim
          waypipe
        ];
      };
    };
  };
}
