{
  inputs,
  lib,
  pkgs,
  ...
}:

{
  nixpkgs.config.allowUnfree = true;

  # Cap retained EFI boot entries so the 1 GiB /boot partition does not fill up across rebuilds.
  boot.loader.systemd-boot.configurationLimit = lib.mkDefault 15;

  # Flakes, store optimization, automatic GC, and prebuilt Noctalia binary cache.
  nix = {
    # Make `nix shell nixpkgs#<pkg>` reuse the pinned local 26.05 store path instantly and offline.
    registry.nixpkgs.flake = inputs.nixpkgs;
    daemonCPUSchedPolicy = "idle";
    daemonIOSchedClass = "idle";
    settings = {
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      auto-optimise-store = true;
      allowed-users = [
        "root"
        "@wheel"
      ];
      # Keep trusted-users restricted to root: in Nix, trusted-users is equivalent to
      # passwordless root via nix-daemon. Global caches below work for @wheel without it.
      trusted-users = [ "root" ];
      extra-substituters = [ "https://noctalia.cachix.org" ];
      extra-trusted-public-keys = [
        "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
      ];
    };
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 30d";
    };
  };

  # Keep Niri/Wayland and audio responsive during Nix builds and kill a runaway build before the desktop session.
  systemd.services.nix-daemon.serviceConfig.OOMScoreAdjust = 500;

  # Clean NixOS rebuild CLI (`nh os switch`, `nh os test`, `nh clean all`).
  programs.nh = {
    enable = true;
    flake = "/home/dtoma/nix-files";
  };

  # Timezone, UK keyboard layout, and Chinese Pinyin input (Fcitx5 + CJK fonts).
  time.timeZone = "Europe/Zurich";
  console.keyMap = "uk";

  i18n = {
    defaultLocale = "en_US.UTF-8";
    supportedLocales = [
      "en_US.UTF-8/UTF-8"
      "zh_CN.UTF-8/UTF-8"
    ];
    extraLocaleSettings = {
      LC_ADDRESS = "en_US.UTF-8";
      LC_IDENTIFICATION = "en_US.UTF-8";
      LC_MEASUREMENT = "en_US.UTF-8";
      LC_MONETARY = "en_US.UTF-8";
      LC_NAME = "en_US.UTF-8";
      LC_NUMERIC = "en_US.UTF-8";
      LC_PAPER = "en_US.UTF-8";
      LC_TELEPHONE = "en_US.UTF-8";
      LC_TIME = "en_US.UTF-8";
    };
    # Native Wayland Chinese Pinyin input via Fcitx5 (works cleanly across Niri, GNOME, and KDE
    # without IBus's non-GNOME Wayland notification spam). Toggle with Alt+Space (leaves Ctrl+Space free for Emacs).
    inputMethod = {
      enable = true;
      type = "fcitx5";
      fcitx5 = {
        waylandFrontend = true;
        addons = with pkgs; [
          qt6Packages.fcitx5-chinese-addons
          fcitx5-gtk
        ];
        settings = {
          globalOptions = {
            # Privacy: never load cloudpinyin (prevents sending typed Pinyin to external servers)
            # and silence its first-run prompt.
            "Behavior/DisabledAddons"."0" = "cloudpinyin";
            # Use Alt+Space instead of Ctrl+Space so Emacs `C-SPC` (set-mark-command) is never intercepted.
            "Hotkey/TriggerKeys"."0" = "Alt+space";
          };
          addons.pinyin.globalSection = {
            CloudPinyinEnabled = "False";
            FirstRun = "False";
          };
          inputMethod = {
            GroupOrder."0" = "Default";
            "Groups/0" = {
              Name = "Default";
              "Default Layout" = "gb";
              DefaultIM = "keyboard-gb";
            };
            "Groups/0/Items/0".Name = "keyboard-gb";
            "Groups/0/Items/1".Name = "pinyin";
          };
        };
      };
    };
  };

  # Fonts including Nerd Fonts + Noto CJK for crisp Chinese rendering across Niri, GNOME, and KDE.
  fonts = {
    enableDefaultPackages = true;
    packages = with pkgs; [
      ibm-plex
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

  # Core networking, audio, Bluetooth, power, and printing (required by Noctalia widgets too).
  networking.networkmanager.enable = true;
  networking.firewall.enable = true;
  networking.nftables.enable = true;

  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
  };

  services = {
    # Reclaim RAM gracefully before the kernel OOM-freezes the desktop during heavy builds.
    earlyoom = {
      enable = true;
      freeMemThreshold = 5;
      freeSwapThreshold = 10;
    };
    upower.enable = true;
    # Disabled by default to avoid running the CUPS daemon when not printing;
    # flip to `true` and rebuild whenever you need to print.
    printing.enable = false;
    pulseaudio.enable = false;
    pipewire = {
      enable = true;
      alsa.enable = true;
      alsa.support32Bit = true;
      pulse.enable = true;
    };
  };
  security.rtkit.enable = true;
  security.apparmor.enable = true;

  # Kernel & process hardening defaults (mature, zero-breakage workstation baseline).
  boot.kernel.sysctl = {
    "kernel.kptr_restrict" = 2;
    "kernel.dmesg_restrict" = 1;
    "kernel.yama.ptrace_scope" = 1; # Block unprivileged cross-process memory snooping
    "kernel.unprivileged_bpf_disabled" = 1; # Close unprivileged eBPF LPE attack surface
    "net.core.bpf_jit_harden" = 2;
    "fs.protected_hardlinks" = 1;
    "fs.protected_symlinks" = 1;
    "fs.suid_dumpable" = 0; # Prevent SUID binaries from dumping sensitive core files
    "net.ipv4.conf.all.rp_filter" = 1;
    "net.ipv4.conf.default.rp_filter" = 1;
    "net.ipv4.conf.all.accept_redirects" = 0;
    "net.ipv6.conf.all.accept_redirects" = 0;
    "net.ipv4.tcp_syncookies" = 1;
  };

  # Blacklist unused legacy network protocols & filesystems (classic kernel CVE surface).
  boot.blacklistedKernelModules = [
    "dccp"
    "sctp"
    "rds"
    "tipc"
    "cramfs"
    "freevxfs"
    "jffs2"
    "hfs"
    "hfsplus"
  ];

  # Primary user (no secrets or SSH keys committed here; manage SSH keys locally or via YubiKey).
  users.users.dtoma = {
    isNormalUser = true;
    description = "dt";
    extraGroups = [
      "networkmanager"
      "wheel"
    ];
  };

  environment.systemPackages = with pkgs; [
    curl
    git
    jq
    nfs-utils
    nix-prefetch-git
    nix-tree
    ripgrep
    vlc
    wget
  ];

  system.stateVersion = "26.05";
}
