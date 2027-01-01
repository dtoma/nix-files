{
  config,
  lib,
  pkgs,
  ...
}:

{
  # Desktop Workstation (NVIDIA RTX 3060 — Gaming + Photo Editing + NNN/GNOME/KDE)
  # TODO: generate & import ./hardware-configuration.nix when migrating from Debian -> NixOS:
  # imports = [ ./hardware-configuration.nix ];
  fileSystems."/" = lib.mkDefault {
    device = "/dev/disk/by-label/nixos";
    fsType = "ext4";
  };

  networking.hostName = "desktop";

  boot.loader.systemd-boot = {
    enable = true;
    editor = false; # Prevent boot-menu `init=/bin/sh` kernel param tampering
  };
  boot.loader.efi.canTouchEfiVariables = true;
  boot.supportedFilesystems = [ "nfs" ];

  # NVIDIA RTX 3060 (Ampere): open kernel modules are recommended on modern NixOS.
  services.xserver.videoDrivers = [ "nvidia" ];
  hardware.graphics = {
    enable = true;
    enable32Bit = true;
  };
  hardware.nvidia = {
    modesetting.enable = true;
    open = true;
    nvidiaSettings = true;
    powerManagement.enable = false;
    package = config.boot.kernelPackages.nvidiaPackages.stable;
  };

  # Gaming + Photo Editing.
  programs.steam = {
    enable = true;
    gamescopeSession.enable = true;
    remotePlay.openFirewall = false;
    localNetworkGameTransfers.openFirewall = false;
  };
  programs.gamemode.enable = true;
  programs.gamescope.enable = true;
  services.colord.enable = true;

  # Arm wired NIC Wake-on-LAN so your homelab router can wake the desktop remotely.
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="net", NAME=="en*", RUN+="${pkgs.ethtool}/bin/ethtool -s $name wol g"
  '';

  services.tailscale.enable = true;

  workstation.security = {
    disposableVm = {
      enable = true;
      vcpu = 4;
      mem = 4096;
    };
  };

  environment.systemPackages = with pkgs; [
    darktable
    digikam
    displaycal
    gimp
    mangohud
    rawtherapee
  ];
}
