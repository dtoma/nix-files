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

  # C / C++ build, testing, static analysis, SARIF, coverage & debugging tools.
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
    cppcheck # Static analyzer (supports CMake CMAKE_CXX_CPPCHECK & SARIF output)
    sarif-tools # CLI (`sarif summary`, `sarif html`, `sarif diff`) for CMake/compiler/cppcheck SARIF
    gcovr # Line & branch code coverage reports (terminal + offline HTML)
    lcov # Classic lcov/genhtml code coverage tool
    cmake-format # cmake-format & cmake-lint for auditing CMakeLists.txt
  ];

  # Common C / C++ libraries automatically exposed via NIX_CFLAGS_COMPILE, NIX_LDFLAGS,
  # PKG_CONFIG_PATH, and CMAKE_PREFIX_PATH inside devShells.{cpp,cpp-clang,all}.
  cppLibs = with pkgs; [
    # Core utilities, JSON, logging, testing, math & DB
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
    cli11
    curl
    zstd

    # Google OSS & SIMD
    abseil-cpp # absl::flat_hash_map, StatusOr, Time, flags, log
    gbenchmark # Google Benchmark microbenchmarking
    re2 # Linear-time regex engine
    protobuf # Protocol Buffers (protoc + C++ runtime)
    flatbuffers # Zero-copy serialization
    grpc # gRPC C++ RPC stack
    libhwy # Google Highway portable SIMD library

    # Parallelism (GCC ships OpenMP libgomp natively; Clang gets llvmPackages.openmp in #cpp-clang)
    onetbb # Intel oneTBB (also backs GCC C++17/23 `std::execution::par` parallel STL)

    # Game dev: windowing, 2D/3D graphics & math
    SDL2
    SDL2_image
    SDL2_ttf
    SDL2_mixer
    sdl3
    sdl3-image
    sdl3-ttf
    sdl3-mixer
    sfml
    raylib
    glfw3
    glm
    libGL
    vulkan-headers
    vulkan-loader

    # Game dev: 3D & 2D physics
    bullet # 3D rigid/soft-body physics
    box2d # 2D rigid-body physics

    # Game dev: audio & sound
    openal-soft # 3D spatial audio API
    miniaudio # Single-header audio playback/capture
    libsndfile # WAV/FLAC/OGG audio file I/O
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
  # Workaround: nixpkgs's cc-wrapper sets `meta.priority = 10` on BOTH gcc-wrapper and clang-wrapper,
  # so `lib.lowPrio` (`setPrio 10`) is a no-op and triggers a buildEnv collision on `/bin/c++`.
  # Setting priority 20 on clang lets gcc own `/bin/cc` & `/bin/c++` while keeping `clang`/`clang++` on PATH.
  homePackages =
    commonTools
    ++ [
      pkgs.gcc
      (lib.setPrio 20 pkgs.clang)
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
      pkgs.llvmPackages.openmp
      (lib.getDev pkgs.llvmPackages.openmp)
      pkgs.rustPlatform.rustLibSrc
    ]
    ++ cppLibs
    ++ (map lib.getDev cppLibs);
}
