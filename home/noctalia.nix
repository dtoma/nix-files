{
  inputs,
  pkgs,
  ...
}:

{
  imports = [ inputs.noctalia.homeModules.default ];

  programs.noctalia = {
    enable = true;

    # Prebuilt binary pulled from noctalia.cachix.org (see flake.nix & modules/nixos/common.nix).
    package = inputs.noctalia.packages.${pkgs.stdenv.hostPlatform.system}.default;

    # Ensure Noctalia's Wi-Fi (nmcli) and brightness widgets always find their binaries on PATH.
    extraPackages = with pkgs; [
      brightnessctl
      networkmanager
    ];

    # Keep systemd auto-start OFF so Noctalia ONLY launches inside Niri (via dots/niri/config.kdl)
    # and never interferes with GNOME or KDE Plasma 6 fallback sessions!
    systemd.enable = false;

    # Tip: Configure your preferred right-side compact Monochrome bar interactively via Noctalia
    # Settings first, then pin your favorite TOML options declaratively under `settings = { ... };`.
  };
}
