{ config, ... }:

{
  # Symlink ~/.config/niri/config.kdl directly to your Git checkout (`~/nix-files/dots/niri/config.kdl`)
  # so editing keybinds, gaps, or colors hot-reloads Niri immediately without a full nixos-rebuild!
  xdg.configFile."niri/config.kdl".source =
    config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nix-files/dots/niri/config.kdl";
}
