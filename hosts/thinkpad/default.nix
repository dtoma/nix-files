{ inputs, pkgs, ... }:

{
  # Lenovo ThinkPad X13 Gen 4 (21J3CTO1WW)
  #   AMD Ryzen 7 PRO 7840U + Radeon 780M + 32 GB RAM + Samsung PM9A1 1 TB NVMe
  #   Qualcomm QCNFA765 Wi-Fi 6E, Quectel EM05-G LTE, Goodix 27c6:6594 fingerprint
  imports = [ ./hardware-configuration.nix ];

  networking.hostName = "thinkpad";

  boot.loader.systemd-boot = {
    enable = true;
    editor = false; # Prevent boot-menu `init=/bin/sh` kernel param tampering
  };
  boot.loader.efi.canTouchEfiVariables = true;
  boot.supportedFilesystems = [ "nfs" ];

  # Workaround for Linux Kernel Bugzilla #222492:
  # linux-firmware 20261224 broke Qualcomm QCNFA765 / WCN6855 hw2.1 (17cb:1103)
  # with `probe with driver ath11k_pci failed with error -110`.
  # Pull linux-firmware 20261124 directly from cache.nixos.org via pinned nixos-26.05 commit.
  nixpkgs.overlays = [
    (_final: prev: {
      linux-firmware =
        inputs.nixpkgs-firmware.legacyPackages.${prev.stdenv.hostPlatform.system}.linux-firmware;
    })
  ];

  # ThinkPad X13 Gen 4 AMD hardware features:
  hardware.enableRedistributableFirmware = true;
  services.fwupd.enable = true; # LVFS BIOS & firmware security updates
  services.hardware.bolt.enable = true; # Authorize Thunderbolt/USB4 PCIe DMA devices explicitly
  services.fprintd.enable = true; # Goodix 27c6:6594 fingerprint reader
  services.power-profiles-daemon.enable = true; # Integrates with amd_pstate=active & Noctalia
  networking.modemmanager.enable = true; # Quectel EM05-G cellular WWAN
  security.tpm2 = {
    enable = true;
    pkcs11.enable = true;
    tctiEnvironment.enable = true;
  };

  # Rootless Docker (preserved from your existing ThinkPad config).
  virtualisation.docker = {
    enable = true;
    rootless = {
      enable = true;
      setSocketVariable = true;
    };
  };

  # Steam (firewall ports kept closed on a roaming laptop; open only if you need Remote Play).
  programs.steam = {
    enable = true;
    remotePlay.openFirewall = false;
    dedicatedServer.openFirewall = false;
    localNetworkGameTransfers.openFirewall = false;
  };

  # VPN for reaching your homelab remotely (zero open inbound ports).
  services.tailscale.enable = true;

  # Qubes-style KVM MicroVMs (unified under `appvm`: `appvm run/shell/exec <name>`).
  workstation.security.appVms = {
    disposable = {
      enable = true; # Ephemeral sandbox (wiped on stop; 0 MB RAM until started)
      vcpu = 4;
      mem = 4096;
    };
    discord = {
      enable = true;
      autostart = false; # Flip true to auto-launch appvm-discord.service on graphical login
    };
    firefox = {
      enable = true; # Host Firefox stays installed for now (YubiKey WebAuthn / video calls)
      autostart = false;
    };
    # Example — wrap another app in ~10 lines:
    # signal = {
    #   desktopName = "Signal (MicroVM)";
    #   icon = "signal-desktop";
    #   sshPort = 2232;
    #   mac = "02:00:00:10:01:03";
    #   packages = [ pkgs.signal-desktop ];
    #   command = "exec signal-desktop --ozone-platform=wayland --disable-gpu";
    # };
  };

  # Local localhost-only OTel + Prometheus + Loki + Grafana stack (http://127.0.0.1:3001).
  # Off at boot by default (`obs start` / `obs stop` on demand); OpenSnitch stays active.
  workstation.observability = {
    enable = true;
    autoStartStack = false;
    retentionDays = 7;
    enableTempo = false; # Flip true when testing OTel/OpenFeature traces locally
    # remoteGateway = "nuc.tailnet.ts.net:4317"; # Uncomment once homelab NUC OTel Gateway is live
  };

  environment.systemPackages = with pkgs; [
    fwupd
    wireguard-tools
  ];
}
