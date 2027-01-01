# Shared offline-ready development toolchains for C++, Python, Rust, and Haskell.
# Single source of truth imported by:
#   - home/dev.nix          (lightweight always-available global tools & Python REPL)
#   - modules/nixos/dev.nix (pins all devShells & headers against nix.gc for offline use)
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

  # C / C++ build, testing, static analysis, coverage & debugging tools.
  cppTools = with pkgs; [
    cmake
    ninja
    gnumake
    pkg-config
    bear # Generates compile_commands.json for clangd in Make/custom projects
    ccache
    gdb
    lldb
    valgrind
    clang-tools # clangd, clang-format, clang-tidy
    cppcheck # Static analyzer
    gcovr # Line & branch code coverage reports (terminal + offline HTML)
  ];

  # Trimmed C / C++ libraries exposed via NIX_CFLAGS_COMPILE, NIX_LDFLAGS,
  # PKG_CONFIG_PATH, and CMAKE_PREFIX_PATH inside devShells.{cpp,cpp-clang,all}.
  cppLibs = with pkgs; [
    # Core utilities, JSON, logging, testing, math & DB
    fmt
    nlohmann_json
    spdlog
    catch2_3
    gtest
    eigen
    sqlite
    openssl
    zlib
    cli11
    zstd

    # Networking & async I/O (zero-Boost)
    asio # Standalone Asio (TCP/UDP/TLS + C++20 coroutines; #define ASIO_STANDALONE)
    httplib # cpp-httplib single-header HTTP/HTTPS server & client
    liburing # Linux io_uring async socket & disk I/O
    curl # libcurl HTTP client

    # Google OSS & SIMD
    abseil-cpp # absl::flat_hash_map, StatusOr, Time, flags, log
    gbenchmark # Google Benchmark microbenchmarking
    re2 # Linear-time regex engine
    protobuf # Protocol Buffers (protoc + C++ runtime)
    flatbuffers # Zero-copy serialization
    libhwy # Google Highway portable SIMD library

    # Parallelism (GCC ships OpenMP libgomp natively; Clang gets llvmPackages.openmp in #cpp-clang)
    onetbb # Intel oneTBB (also backs GCC C++17/23 `std::execution::par` parallel STL)

    # Game dev: raylib + SDL3 + Box2D + audio + OpenGL/Vulkan
    raylib
    sdl3
    sdl3-image
    sdl3-ttf
    sdl3-mixer
    box2d # 2D rigid-body physics (v3.1 C API)
    glm
    openal-soft # 3D spatial audio API
    miniaudio # Single-header audio playback/capture
    libsndfile # WAV/FLAC/OGG audio file I/O
    libGL
    vulkan-headers
    vulkan-loader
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

  # Lightweight global environment only (no global clang/Rust/Haskell/heavy C++ build tools).
  # Full language toolchains stay 100% offline via `nix develop /etc/nixos#<lang> --offline`
  # (aliases: `dev-cpp`, `dev-py`, `dev-rs`, `dev-hs`) and `direnv` / Emacs `envrc`.
  homePackages =
    commonTools
    ++ [
      pkgs.gcc
      pkgs.gnumake
      pkgs.pkg-config
      pythonEnv
      pkgs.uv
    ];

  # Pin all offline devShell toolchains, stdenvs, rustLibSrc, and C++ headers/libs in
  # system.extraDependencies (modules/nixos/dev.nix) so weekly `nix.gc` never evicts them.
  offlineGcRoots =
    [
      pkgs.stdenv
      pkgs.clangStdenv
      pkgs.llvmPackages.openmp
      (lib.getDev pkgs.llvmPackages.openmp)
      pkgs.rustPlatform.rustLibSrc
    ]
    ++ cppTools
    ++ cppLibs
    ++ (map lib.getDev cppLibs)
    ++ pythonTools
    ++ rustTools
    ++ haskellTools;
}
