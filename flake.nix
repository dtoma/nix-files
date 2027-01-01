{
  description = "Public NixOS + Home Manager configs: NNN stack (Niri + Noctalia) with KDE Plasma 6 fallback";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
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

    # KVM AppVMs & ephemeral MicroVMs (zero secrets in this public repo):
    microvm = {
      url = "github:microvm-nix/microvm.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      home-manager,
      nixos-hardware,
      ...
    }@inputs:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      devToolchains = import ./lib/dev-toolchains.nix pkgs;

      mkWorkstation =
        {
          hostPath,
          extraModules ? [ ],
        }:
        nixpkgs.lib.nixosSystem {
          inherit system;
          specialArgs = { inherit inputs; };
          modules = [
            ./modules/nixos/common.nix
            ./modules/nixos/desktop-nnn.nix
            ./modules/nixos/dev.nix
            ./modules/nixos/security.nix
            ./modules/nixos/observability.nix
            hostPath
            home-manager.nixosModules.home-manager
            {
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;
                # Rename pre-existing dotfiles instead of failing activation during migrations.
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

        desktop = mkWorkstation {
          hostPath = ./hosts/desktop;
        };
      };

      # Offline-ready devShells (all inputs & packages are pinned in /nix/store by modules/nixos/dev.nix).
      # Use via `dev-cpp`/`dev-py`/`dev-rs`/`dev-hs`, `nix develop /etc/nixos#<name> --offline`,
      # or in `.envrc`: `use flake /etc/nixos#<name>`.
      devShells.${system} = {
        default = pkgs.mkShell {
          packages = with pkgs; [
            git
            nh
            nixfmt
            statix
          ];
        };

        cpp = pkgs.mkShell {
          nativeBuildInputs = devToolchains.cppTools ++ devToolchains.commonTools;
          buildInputs = devToolchains.cppLibs;
        };

        cpp-clang = (pkgs.mkShell.override { stdenv = pkgs.clangStdenv; }) {
          nativeBuildInputs = devToolchains.cppTools ++ devToolchains.commonTools;
          # Keep llvmPackages.openmp scoped to Clang (GCC already ships libgomp + omp.h natively,
          # and mixing both omp.h headers in the GCC shell causes ABI mismatches).
          buildInputs = devToolchains.cppLibs ++ [ pkgs.llvmPackages.openmp ];
        };

        python = pkgs.mkShell {
          packages = devToolchains.pythonTools ++ devToolchains.commonTools;
        };

        rust = pkgs.mkShell {
          nativeBuildInputs = devToolchains.rustTools ++ devToolchains.commonTools;
          RUST_SRC_PATH = "${pkgs.rustPlatform.rustLibSrc}";
        };

        haskell = pkgs.mkShell {
          packages = devToolchains.haskellTools ++ devToolchains.commonTools;
        };

        all = pkgs.mkShell {
          nativeBuildInputs =
            devToolchains.commonTools
            ++ devToolchains.cppTools
            ++ devToolchains.pythonTools
            ++ devToolchains.rustTools
            ++ devToolchains.haskellTools;
          buildInputs = devToolchains.cppLibs;
          RUST_SRC_PATH = "${pkgs.rustPlatform.rustLibSrc}";
        };
      };

      # Native Nix project templates (replaces bash heredoc scaffolder):
      #   nix flake init -t /etc/nixos#<cpp|python|rust|haskell> --offline
      templates = {
        cpp = {
          path = ./templates/cpp;
          description = "C++23 starter (CMakePresets + SARIF + CTest/Catch2 + clang-tidy + coverage)";
        };
        python = {
          path = ./templates/python;
          description = "Python starter (pyproject.toml + pytest + Ruff + basedpyright)";
        };
        rust = {
          path = ./templates/rust;
          description = "Rust 2024 starter (Cargo + unit test + offline direnv)";
        };
        haskell = {
          path = ./templates/haskell;
          description = "Haskell GHC2021 starter (Cabal offline DB + Hspec + hie.yaml)";
        };
      };
    };
}
