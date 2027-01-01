{
  config,
  lib,
  pkgs,
  ...
}:

{
  imports = [ ./firefox-policies.nix ];

  # Swanky NNN Stack (NixOS + Niri + Noctalia) as primary Wayland session,
  # with GNOME and KDE Plasma 6 selectable as full fallbacks in GDM at login.

  services.xserver = {
    enable = true;
    xkb = {
      layout = "gb";
      variant = "";
    };
  };

  # Single display manager (GDM — Wayland-only in GNOME 50) showing Niri, GNOME, and Plasma in the session picker.
  services.displayManager.gdm.enable = true;

  # Primary: Niri scrollable-tiling Wayland compositor.
  # Noctalia Shell is launched strictly inside Niri (via dots/niri/config.kdl) so it never
  # collides with GNOME or KDE Plasma fallback sessions.
  programs.niri.enable = true;

  # Fallback 1: GNOME Wayland.
  services.desktopManager.gnome.enable = true;

  # Fallback 2: KDE Plasma 6 Wayland.
  services.desktopManager.plasma6.enable = true;

  # Workaround: GNOME (seahorse) and KDE Plasma 6 (ksshaskpass) collide on programs.ssh.askPassword.
  # Note: exporting SSH_ASKPASS also causes Git HTTPS prompts to invoke Seahorse, which is neutralized
  # via `programs.git.settings.core.askPass = ""` in home/default.nix.
  programs.ssh.askPassword = lib.mkForce "${pkgs.seahorse}/libexec/seahorse/ssh-askpass";

  # Trim noisy stock desktop games/tour bloat while keeping both fallbacks complete.
  environment.gnome.excludePackages = with pkgs; [
    atomix
    cheese
    epiphany
    geary
    gnome-music
    gnome-tour
    hitori
    iagno
    tali
  ];

  # Explicit per-desktop XDG Desktop Portal routing so Niri, GNOME, and KDE never fight over
  # screen sharing, file pickers, or dark-mode settings.
  xdg.portal = {
    enable = true;
    extraPortals = with pkgs; [
      xdg-desktop-portal-gnome
      xdg-desktop-portal-gtk
      kdePackages.xdg-desktop-portal-kde
    ];
    config = {
      common.default = [ "gtk" ];
      niri = {
        default = [
          "gnome"
          "gtk"
        ];
        "org.freedesktop.impl.portal.Access" = [ "gtk" ];
        "org.freedesktop.impl.portal.Notification" = [ "gtk" ];
        "org.freedesktop.impl.portal.Secret" = [ "gnome-keyring" ];
        "org.freedesktop.impl.portal.ScreenCast" = [ "gnome" ];
        "org.freedesktop.impl.portal.Screenshot" = [ "gnome" ];
      };
      gnome.default = [
        "gnome"
        "gtk"
      ];
      KDE.default = [ "kde" ];
    };
  };

  # Ensure Polkit & Secret Service (GNOME Keyring) are available inside Niri for Wi-Fi secrets.
  security.polkit.enable = true;
  services.gnome.gnome-keyring.enable = true;

  # Core apps & Niri Wayland companions (XWayland via xwayland-satellite, clipboard, auth agent).
  # Host Firefox is enabled with hardened enterprise policies via ./firefox-policies.nix.

  environment.systemPackages =
    (with pkgs; [
      alacritty
      brightnessctl
      cliphist
      fuzzel
      kitty
      mako
      nautilus
      polkit_gnome
      swayidle
      swaylock
      wl-clipboard
      xwayland-satellite
    ])
    ++ lib.optional (!(config.workstation.security.appVms.discord.enable or false)) pkgs.discord;
}
