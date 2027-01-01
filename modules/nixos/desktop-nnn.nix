{
  config,
  lib,
  pkgs,
  ...
}:

{
  imports = [ ./firefox-policies.nix ];

  # Swanky NNN Stack (NixOS + Niri + Noctalia) as primary Wayland session,
  # with KDE Plasma 6 selectable as full fallback in SDDM at login.

  services.xserver = {
    enable = true;
    xkb = {
      layout = "gb";
      variant = "";
    };
  };

  # SDDM (Wayland) pairs natively with KDE Plasma 6 and shows Niri + Plasma at login
  # without pulling in GNOME Shell / Mutter.
  services.displayManager.sddm = {
    enable = true;
    wayland.enable = true;
  };

  # Primary: Niri scrollable-tiling Wayland compositor.
  # Noctalia Shell is launched strictly inside Niri (via dots/niri/config.kdl) so it never
  # collides with the KDE Plasma fallback session.
  programs.niri.enable = true;

  # Fallback: KDE Plasma 6 Wayland.
  services.desktopManager.plasma6.enable = true;

  # Explicit per-desktop XDG Desktop Portal routing so Niri and KDE never fight over
  # screen sharing, file pickers, or dark-mode settings.
  xdg.portal = {
    enable = true;
    extraPortals = with pkgs; [
      # Required by Niri for ScreenCast and Screenshot portals.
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
      KDE.default = [ "kde" ];
    };
  };

  # Ensure Polkit & Secret Service (GNOME Keyring) are available inside Niri for Wi-Fi secrets.
  security.polkit.enable = true;
  services.gnome.gnome-keyring.enable = true;

  # Core apps & Niri Wayland companions (Ghostty is the terminal, Noctalia handles notifications,
  # KDE's Dolphin is the file manager). Host Firefox uses hardened policies via ./firefox-policies.nix.
  environment.systemPackages =
    (with pkgs; [
      brightnessctl
      cliphist
      fuzzel
      polkit_gnome
      swayidle
      swaylock
      wl-clipboard
      xwayland-satellite
    ])
    ++ lib.optional (!(config.workstation.security.appVms.discord.enable or false)) pkgs.discord;
}
