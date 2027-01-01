# Offline-Ready Development Environments (C++, Python, Rust, Haskell)

Your workstation is pre-configured so you can spin up small learning projects and code productively **without an internet connection** (trains, planes, cafés), integrated directly with **Emacs 30** (`eglot`, `envrc`, `apheleia`, `compile`), **`direnv`**, and **`nix-direnv`**.

Defined in:
- [`lib/dev-toolchains.nix`](../lib/dev-toolchains.nix) — single source of truth for all 4 toolchains & library bundles.
- [`home/dev.nix`](../home/dev.nix) — installs compilers, REPLs, tools, `RUST_SRC_PATH`, `dev-init`, and `dev-sync-rust`.
- [`modules/nixos/dev.nix`](../modules/nixos/dev.nix) — installs offline C/POSIX man pages (`documentation.dev`), enables `nix-ld`, and pins C++ headers/libs + flake inputs in `system.extraDependencies` so weekly `nix.gc` never evicts them before a trip.
- [`flake.nix`](../flake.nix) — exposes `devShells` (`#cpp`, `#cpp-clang`, `#python`, `#rust`, `#haskell`, `#all`).

---

## 1. Quick Start: Spin Up a New Learning Project (1 Second, Offline)

Use `dev-init` anywhere:

```bash
dev-init cpp ~/learning/algorithms
dev-init python ~/learning/data-play
dev-init rust ~/learning/rust-book --offline-rust
dev-init haskell ~/learning/monads
```

Each command creates a minimal starter project with:
- `.envrc` containing `use flake /etc/nixos#<lang>` (auto-loaded in Ghostty via `direnv` and in Emacs via `envrc`),
- idiomatic build/test boilerplate (`CMakeLists.txt` + Catch2, `pyproject.toml` + pytest, `Cargo.toml`, `*.cabal` + `cabal.project` + `hie.yaml` + Hspec),
- clean `.gitignore`.

For quick one-off scripts or REPL experiments, you do **not** even need `dev-init` — `g++`, `clang++`, `python3`, `ipython`, `rustc`, `cargo`, `ghc`, `ghci`, `hoogle`, and all Emacs LSPs are already on `$PATH` globally.

---

## 2. What Is Included Offline

### C / C++ (`#cpp` and `#cpp-clang`)
- **Compilers & Build:** `gcc` / `g++` (default `cc`/`c++`, includes OpenMP `libgomp`), `clang` / `clang++` (`#cpp-clang` includes `llvmPackages.openmp`), `cmake`, `ninja`, `meson`, `gnumake`, `pkg-config`, `bear`, `ccache`
- **Debugging & Analysis:** `gdb`, `lldb`, `valgrind`, `clangd`, `clang-format`, `clang-tidy`
- **Pre-cached Libraries (auto-wired via `CMAKE_PREFIX_PATH` / `PKG_CONFIG_PATH` inside `/etc/nixos#cpp` or `#cpp-clang`):**
  - *Core & Systems:* `fmt`, `nlohmann_json`, `spdlog`, `catch2_3`, `gtest`, `eigen`, `boost`, `sqlite`, `openssl`, `zlib`, `cli11`, `curl`, `zstd`
  - *Google OSS & SIMD:* `abseil-cpp`, `gbenchmark`, `re2`, `protobuf`, `flatbuffers`, `grpc`, `libhwy` (Google Highway SIMD)
  - *Parallelism:* OpenMP (`g++ -fopenmp` in `#cpp`, `clang++ -fopenmp` in `#cpp-clang`) and `onetbb` (enables GCC C++17/23 `std::execution::par` via `-ltbb`)
  - *Game Dev — Graphics & Windowing:* `SDL2` (`_image`, `_ttf`, `_mixer`), `sdl3` (`-image`, `-ttf`, `-mixer`), `sfml`, `raylib`, `glfw3`, `glm`, `libGL`, `vulkan-headers`, `vulkan-loader`
  - *Game Dev — Physics:* `bullet` (3D), `box2d` (2D)
  - *Game Dev — Audio:* `openal-soft` (3D spatial audio), `miniaudio` (single-header audio), `libsndfile` (WAV/FLAC/OGG I/O)
- **Offline Docs:** `man 2 <syscall>`, `man 3 <libc_fn>` (`man-pages`, `man-pages-posix`, `documentation.dev`)

> **Emacs `clangd` tip:** After running `cmake -B build -G Ninja`, symlink `ln -sf build/compile_commands.json .` once so `clangd` resolves all Nix library headers (`fmt`, `absl`, `hwy`, `SDL3`, `Catch2`, etc.) cleanly. For plain Makefiles, run `bear -- make`.

### Python (`#python`)
- **Runtime & REPL:** `python3` (curated Nix `python3.withPackages`), `ipython`
- **LSP, Format & Project Tooling:** `basedpyright`, `ruff`, `uv` *(use `uv --offline` for cached packages)*
- **Pre-installed Offline Libraries (zero `pip` or virtualenv needed):**
  - *Testing & CLI:* `pytest`, `hypothesis`, `rich`, `typer`, `click`, `pydantic`
  - *Scientific & Math:* `numpy`, `scipy`, `pandas`, `matplotlib`, `sympy`, `networkx`, `pillow`
  - *Web, HTTP & DB:* `requests`, `httpx`, `fastapi`, `uvicorn`, `sqlalchemy`, `beautifulsoup4`, `lxml`

### Rust (`#rust`)
- **Toolchain & LSP:** `rustc`, `cargo`, `clippy` (used by Emacs `rust-analyzer`), `rustfmt`, `rust-analyzer`, `RUST_SRC_PATH` (full offline `std`/`core`/`alloc` hover docs & go-to-definition!)
- **Ergonomics:** `cargo-nextest`, `bacon` (live background checker), `cargo-edit` (`cargo add`), `pkg-config`, `openssl`
- **Offline Third-Party Crates (`dev-sync-rust`):**
  - Pure-`std` Rust works 100% offline with zero preparation.
  - Because Cargo fetches third-party crates from `crates.io`, run **`dev-sync-rust`** once while online before traveling. It vendors ~18 common crates (`anyhow`, `axum`, `chrono`, `clap`, `criterion`, `itertools`, `proptest`, `rand`, `rayon`, `regex`, `reqwest`, `serde`, `serde_json`, `thiserror`, `tokio`, `tracing`, `tracing-subscriber`, `uuid`) into `~/.cache/rust-offline-mirror/vendor` and generates a ready `vendor-config.toml`.
  - On the plane, pass `--offline-rust` to `dev-init rust <dir> --offline-rust` (or copy `~/.cache/rust-offline-mirror/vendor-config.toml` to `.cargo/config.toml`) and build with `cargo test --offline`.

### Haskell (`#haskell`)
- **Toolchain & LSP:** Single default `ghc` + `ghci` + `runghc` (`haskellPackages.ghcWithHoogle`), `cabal-install`, `haskell-language-server`, `ormolu`, `hlint`
- **Offline Hoogle:** `hoogle "(a -> b) -> [a] -> [b]"` searches the local pre-built index of every installed library with zero internet!
- **Pre-compiled Offline Hackage Libraries:**
  - *Core:* `containers`, `unordered-containers`, `text`, `bytestring`, `vector`, `split`, `hashable`, `scientific`, `time`, `filepath`, `directory`, `random`, `pretty-simple`
  - *FP & Lenses:* `mtl`, `transformers`, `bifunctors`, `microlens-platform`
  - *Parsing & JSON:* `parsec`, `megaparsec`, `attoparsec`, `aeson`
  - *Concurrency:* `async`, `stm`
  - *Testing:* `QuickCheck`, `hspec`, `tasty`, `tasty-hunit`, `tasty-quickcheck`
- `dev-init haskell` sets `active-repositories: :none` in `cabal.project` so `cabal build` / `cabal test` resolves directly from Nix's pre-installed GHC package DB without needing `cabal update` or Hackage access. (Comment out that line when online if you want to pull extra Hackage packages.)

---

## 3. Pre-Flight Checklist (Before a Train or Plane Trip)

Run these once while you have Wi-Fi:

```bash
# 1. Activate latest NixOS config (downloads & GC-pins all toolchains, C++ headers, Python/Haskell libs, and flake inputs)
rebuild

# 2. Pre-warm the offline Rust crate mirror (~18 common crates)
dev-sync-rust

# 3. Optional: verify offline devShells open cleanly without network
nix develop /etc/nixos#cpp --offline --command cmake --version
nix develop /etc/nixos#python --offline --command python3 -c "import numpy, pandas, fastapi, pytest; print('ok')"
nix develop /etc/nixos#rust --offline --command cargo --version
nix develop /etc/nixos#haskell --offline --command hoogle "map" | head -n 5
```

> **Adding a new library permanently:** Add it to [`lib/dev-toolchains.nix`](../lib/dev-toolchains.nix) and run `rebuild`. Because `modules/nixos/dev.nix` pins everything in your active generation, it will stay cached in `/nix/store` across weekly garbage collection.
