{
  description = "Public NixOS + Home Manager configs: NNN stack (Niri + Noctalia) with GNOME/KDE fallbacks";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    # Temporary pin for linux-firmware 20261124 (pre-regression nixos-26.05 commit, Dec 24 2026).
    # Upstream linux-firmware 20261224 breaks Qualcomm QCNFA765/WCN6855 hw2.1 (ath11k_pci error -110,
    # Linux Kernel Bugzilla #222492). Remove once upstream reverts/fixes WCN6855 amss.bin.
    nixpkgs-firmware.url = "github:NixOS/nixpkgs/ccc29507785b016f9945cf301258b97d6aa8db29";

    home-manager = {
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixos-hardware.url = "github:NixOS/nixos-hardware/master";

    # Pin Noctalia to the `cachix` branch and DO NOT set `inputs.nixpkgs.follows`:
    # overriding nixpkgs breaks cache hashes and forces a ~1h local C++ build.
    noctalia.url = "github:noctalia-dev/noctalia-shell/cachix";

    # Qubes-style workstation security (zero secrets in this public repo):
    impermanence.url = "github:nix-community/impermanence";

    microvm = {
      url = "github:microvm-nix/microvm.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixpak = {
      url = "github:nixpak/nixpak";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      nixpkgs-unstable,
      home-manager,
      nixos-hardware,
      ...
    }@inputs:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};

      # Expose `pkgs.unstable.*` cleanly when you want a newer package without moving off 26.05.
      unstableOverlay = _final: prev: {
        unstable = import nixpkgs-unstable {
          inherit (prev.stdenv.hostPlatform) system;
          config.allowUnfree = true;
        };
      };

      mkWorkstation =
        {
          hostPath,
          extraModules ? [ ],
        }:
        nixpkgs.lib.nixosSystem {
          inherit system;
          specialArgs = { inherit inputs; };
          modules = [
            { nixpkgs.overlays = [ unstableOverlay ]; }
            ./modules/nixos/common.nix
            ./modules/nixos/desktop-nnn.nix
            ./modules/nixos/security.nix
            hostPath
            home-manager.nixosModules.home-manager
            {
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;
                backupFileExtension = "hm-bak";
                extraSpecialArgs = { inherit inputs; };
                users.dtoma = import ./home;
              };
            }
          ]
          ++ extraModules;
        };
    in
    {
      nixosConfigurations = {
        thinkpad = mkWorkstation {
          hostPath = ./hosts/thinkpad;
          extraModules = [
            nixos-hardware.nixosModules.lenovo-thinkpad-x13-amd
            nixos-hardware.nixosModules.common-cpu-amd-pstate
            nixos-hardware.nixosModules.common-gpu-amd
          ];
        };

        # Convenience alias matching your current hostname ("nixos") during initial migration.
        nixos = self.nixosConfigurations.thinkpad;

        desktop = mkWorkstation {
          hostPath = ./hosts/desktop;
        };
      };

      devShells.${system}.default = pkgs.mkShell {
        packages = with pkgs; [
          git
          nh
          nixfmt
          statix
        ];
      };
    };
}
