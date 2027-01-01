# Shared offline-ready development toolchains for C++, Python, Rust, and Haskell.
# Single source of truth imported by:
#   - home/dev.nix          (always-available user tools & REPLs, pinned in active generation)
#   - modules/nixos/dev.nix (pins C++ library headers & flake inputs against nix.gc for offline use)
#   - flake.nix             (per-language devShells: #cpp, #cpp-clang, #python, #rust, #haskell, #all)
pkgs:
let
  lib = pkgs.lib;

  # Curated Python environment with common learning, scientific, web, and testing libraries.
  # Installed directly from Nix so everything imports 100% offline with zero virtualenv/pip needed.
  pythonEnv = pkgs.python3.withPackages (
    ps: with ps; [
      # Interactive REPL, CLI & testing
      ipython
      pytest
      hypothesis
      rich
      typer
      click
      pydantic

      # Scientific, math & visualization
      numpy
      scipy
      pandas
      matplotlib
      sympy
      networkx
      pillow

      # Web, HTTP, parsing & databases
      requests
      httpx
      fastapi
      uvicorn
      sqlalchemy
      beautifulsoup4
      lxml
    ]
  );

  # Single default GHC + pre-compiled Hackage bundle + local offline Hoogle database.
  # Uses pkgs.haskellPackages (same GHC as haskell-language-server in home/emacs.nix)
  # to avoid pulling a second multi-GB GHC closure.
  haskellEnv = pkgs.haskellPackages.ghcWithHoogle (
    hp: with hp; [
      # Core data structures & utilities
      containers
      unordered-containers
      text
      bytestring
      vector
      split
      hashable
      scientific
      time
      filepath
      directory
      random
      pretty-simple

      # FP abstractions & lenses
      mtl
      transformers
      bifunctors
      microlens-platform

      # Parsing & JSON
      parsec
      megaparsec
      attoparsec
      aeson

      # Concurrency
      async
      stm

      # Testing
      QuickCheck
      hspec
      tasty
      tasty-hunit
      tasty-quickcheck
    ]
  );

  # C / C++ build, debugging & offline documentation tools.
  cppTools = with pkgs; [
    cmake
    ninja
    meson
    gnumake
    pkg-config
    bear # Generates compile_commands.json for clangd in Make/custom projects
    ccache
    gdb
    lldb
    valgrind
    clang-tools # clangd, clang-format, clang-tidy
  ];

  # Common C / C++ libraries automatically exposed via NIX_CFLAGS_COMPILE, NIX_LDFLAGS,
  # PKG_CONFIG_PATH, and CMAKE_PREFIX_PATH inside devShells.{cpp,cpp-clang,all}.
  cppLibs = with pkgs; [
    fmt
    nlohmann_json
    spdlog
    catch2_3
    gtest
    eigen
    boost
    sqlite
    openssl
    zlib
  ];

  # Python tooling (basedpyright & ruff are also in home/emacs.nix).
  pythonTools = [
    pythonEnv
    pkgs.uv # Fast project/venv manager when online; supports `uv --offline` for cached wheels
    pkgs.basedpyright
    pkgs.ruff
  ];

  # Rust toolchain & ergonomics tools (clippy is required by Emacs eglot-workspace-configuration).
  rustTools = with pkgs; [
    rustc
    cargo
    clippy
    rustfmt
    rust-analyzer
    cargo-nextest
    cargo-edit
    bacon
    pkg-config
    openssl
  ];

  # Haskell tools matching the single default GHC in haskellEnv.
  haskellTools = [
    haskellEnv
    pkgs.cabal-install
    pkgs.haskellPackages.hlint
    pkgs.haskellPackages.haskell-language-server
    pkgs.ormolu
  ];

  # Offline documentation & general utilities.
  commonTools = with pkgs; [
    man-pages
    man-pages-posix
    tokei
    hyperfine
    entr
  ];
in
{
  inherit
    pythonEnv
    haskellEnv
    cppTools
    cppLibs
    pythonTools
    rustTools
    haskellTools
    commonTools
    ;

  # Packages installed globally in home/dev.nix so quick scripts, REPLs, and Emacs LSPs work
  # anywhere immediately with zero setup and zero internet.
  # Workaround: mark clang lowPrio so gcc owns /bin/cc and /bin/c++ without a buildEnv collision
  # while keeping `clang` and `clang++` directly available on PATH.
  homePackages =
    commonTools
    ++ [
      pkgs.gcc
      (lib.lowPrio pkgs.clang)
    ]
    ++ cppTools
    ++ pythonTools
    ++ rustTools
    ++ haskellTools;

  # Extra Nix store outputs pinned via system.extraDependencies in modules/nixos/dev.nix so
  # weekly nix.gc never evicts C++ library headers/libs or devShell stdenvs before a flight.
  offlineGcRoots =
    [
      pkgs.stdenv
      pkgs.clangStdenv
      pkgs.rustPlatform.rustLibSrc
    ]
    ++ cppLibs
    ++ (map lib.getDev cppLibs);
}
