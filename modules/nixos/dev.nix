{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.workstation.dev;
  toolchains = import ../../lib/dev-toolchains.nix pkgs;
in
{
  options.workstation.dev = {
    enable = lib.mkEnableOption "offline-ready system support for C++, Python, Rust, and Haskell development" // {
      default = true;
    };
  };

  config = lib.mkIf cfg.enable {
    # Install offline C/POSIX/library man pages (man 2 / man 3) for local lookup without internet.
    documentation.dev.enable = true;

    # Allow dynamically linked prebuilt binaries & Python wheels (e.g. via `uv`) to run cleanly on NixOS.
    programs.nix-ld.enable = true;

    # Workaround for offline `nix develop /etc/nixos#<lang> --offline` & `direnv`:
    # Pin flake input source trees, stdenvs, rustLibSrc, and all C++ dev headers/libs in the active
    # system generation so weekly `nix.gc` never evicts them before a train/plane trip.
    system.extraDependencies =
      toolchains.offlineGcRoots
      ++ [
        inputs.nixpkgs.outPath
        inputs.nixpkgs-firmware.outPath
        inputs.home-manager.outPath
        inputs.nixos-hardware.outPath
        inputs.noctalia.outPath
        inputs.microvm.outPath
      ];
  };
}
