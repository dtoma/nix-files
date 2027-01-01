# Offline-Ready Development Environments (C++, Python, Rust, Haskell)

Your workstation is pre-configured for rapid learning projects across **C++**, **Python**, **Rust**, and **Haskell**—designed to work **100% offline** (trains, planes, cafés) and integrated seamlessly with **Emacs 30** (`eglot`, `envrc`, `apheleia`, `compile`), **`direnv`**, and **`nix-direnv`**.

---

## 1. How It Works (Architecture)

| Layer | File | What It Does |
| :--- | :--- | :--- |
| **Single Source of Truth** | [`lib/dev-toolchains.nix`](../lib/dev-toolchains.nix) | Defines every compiler, debugger, LSP, Python package, Haskell library, and C++ library once. |
| **Always-Available User Tools** | [`home/dev.nix`](../home/dev.nix) | Puts compilers, REPLs, Python/Haskell bundles, `RUST_SRC_PATH`, `dev-init`, and `dev-sync-rust` directly on `$PATH`. |
| **Offline GC Pinning** | [`modules/nixos/dev.nix`](../modules/nixos/dev.nix) | Installs offline C/POSIX man pages (`documentation.dev`), enables `nix-ld`, and pins flake inputs, `stdenv`/`clangStdenv`, `rustLibSrc`, and all C++ `.dev` headers/libs in `system.extraDependencies` so weekly `nix.gc` never evicts them. |
| **Per-Language Shells** | [`flake.nix`](../flake.nix) | Exposes `#cpp`, `#cpp-clang`, `#python`, `#rust`, `#haskell`, and `#all` `devShells` (wiring `CMAKE_PREFIX_PATH`, `PKG_CONFIG_PATH`, `NIX_CFLAGS_COMPILE`, and `NIX_LDFLAGS` automatically). |

### Daily Cheat Sheet

| Task | Command |
| :--- | :--- |
| Scaffold a new learning project (offline) | `dev-init <cpp\|cpp-clang\|python\|rust\|haskell> [dir] [--offline-rust]` |
| Activate a project's Nix shell automatically | `cd <project> && direnv allow` *(Emacs `envrc` picks it up automatically)* |
| Enter a language shell ad-hoc (offline) | `nix develop /etc/nixos#cpp --offline` *(or `#cpp-clang`, `#python`, `#rust`, `#haskell`, `#all`)* |
| Pre-cache ~18 common Rust crates before travel | `dev-sync-rust` *(run once while online)* |
| Search Haskell types/docs offline | `hoogle "(a -> b) -> [a] -> [b]"` |
| Look up C/POSIX syscalls & libc offline | `man 2 epoll` / `man 3 memcpy` |
| Benchmark any CLI command | `hyperfine './build/app'` |
| Inspect CMake build timing / SARIF / coverage | `cmake-audit trace` / `cmake-audit sarif` / `cmake-audit coverage` |
| Run CMake presets (build + test / audit / ASan) | `cmake --workflow --preset check` *(or `audit`, `sanitizers`, `coverage`)* |
| Re-run tests automatically on file save | `fd -e cpp -e h | entr -c ctest --test-dir build/debug --output-on-failure` |
| Emacs: compile / LSP actions / reload envrc | `C-x p c` (project compile), `C-c l a` (code actions), `C-c e a` (`envrc-allow`) |

---

## 2. Full Inventory of Available Tools & Libraries

### C / C++ (`#cpp` for GCC, `#cpp-clang` for Clang)

| Category | Packages Included | How to Use / Link |
| :--- | :--- | :--- |
| **Compilers** | `gcc` / `g++` (default `cc`/`c++`), `clang` / `clang++` | `#cpp` uses GCC + native OpenMP (`libgomp`); `#cpp-clang` uses Clang + `llvmPackages.openmp` (`libomp`). |
| **Build & Tooling** | `cmake` (4.1.6), `ninja`, `meson`, `gnumake`, `pkg-config`, `bear`, `ccache`, `cmake-format` | `cmake --workflow --preset check` (use `bear -- make` for Makefiles; `cmake-lint` audits `CMakeLists.txt`). |
| **Testing, Audit & SARIF** | `ctest`, `clang-tidy`, `cppcheck` (2.18.3), `sarif-tools`, `gcovr`, `lcov`, `gdb`, `lldb`, `valgrind` | `CMAKE_EXPORT_SARIF=ON`, `cmake-audit sarif\|emacs\|trace\|coverage\|cdash`, and automatic build instrumentation. |
| **Debug & LSP** | `clangd`, `clang-format` | Symlink `ln -sf build/debug/compile_commands.json .` so Emacs `clangd` resolves all Nix headers. |
| **Core & Systems** | `fmt`, `nlohmann_json`, `spdlog`, `catch2_3`, `gtest`, `eigen`, `boost`, `sqlite`, `openssl`, `zlib`, `cli11`, `curl`, `zstd` | CMake `find_package(...)` or `pkg-config` inside `/etc/nixos#cpp`. |
| **Google OSS & SIMD** | `abseil-cpp`, `gbenchmark`, `re2`, `protobuf`, `flatbuffers`, `grpc`, `libhwy` (Highway SIMD) | `find_package(absl)`, `find_package(benchmark)`, `pkg_check_modules(... libhwy)`. |
| **Parallelism** | OpenMP (`-fopenmp`) + `onetbb` | `g++ -fopenmp` (`#cpp`), `clang++ -fopenmp` (`#cpp-clang`), `-ltbb` for GCC `std::execution::par`. |
| **Game Dev — Graphics** | `SDL2` (`_image`, `_ttf`, `_mixer`), `sdl3` (`-image`, `-ttf`, `-mixer`), `sfml`, `raylib`, `glfw3`, `glm`, `libGL`, `vulkan-headers`, `vulkan-loader` | `find_package(raylib)`, `find_package(SDL3)`, `find_package(SFML)`, `find_package(glfw3)`. |
| **Game Dev — Physics** | `bullet` (3D), `box2d` (2D, v3.1 C API) | `find_package(box2d)` → `box2d::box2d`; `pkg_check_modules(... bullet)`. |
| **Game Dev — Audio** | `openal-soft` (3D audio), `miniaudio` (single-header), `libsndfile` (WAV/FLAC/OGG) | `find_package(OpenAL)`, `#include <miniaudio.h>`, `pkg_check_modules(... sndfile)`. |
| **Offline Docs** | `man-pages`, `man-pages-posix`, `documentation.dev` | `man 2 <syscall>`, `man 3 <fn>`. |

### Python (`#python`)

| Category | Packages Included | Notes |
| :--- | :--- | :--- |
| **Runtime & REPL** | `python3` (curated `python3.withPackages`), `ipython` | Works globally anywhere with zero `pip` or virtualenv needed. |
| **LSP, Lint & Manager** | `basedpyright`, `ruff`, `uv` | Emacs uses `basedpyright` + `ruff` format-on-save. Use `uv sync` online → `uv run --offline` later if a project needs extra PyPI packages. |
| **Testing & CLI** | `pytest`, `hypothesis`, `rich`, `typer`, `click`, `pydantic` | Property-based testing (`hypothesis`) + rich terminal UIs. |
| **Scientific & Math** | `numpy`, `scipy`, `pandas`, `matplotlib`, `sympy`, `networkx`, `pillow` | Ready offline for data/algorithms/math experiments. |
| **Web, HTTP & DB** | `requests`, `httpx`, `fastapi`, `uvicorn`, `sqlalchemy`, `beautifulsoup4`, `lxml` | Local API prototyping & scraping. |

### Rust (`#rust`)

| Category | Packages Included | Notes |
| :--- | :--- | :--- |
| **Toolchain & LSP** | `rustc`, `cargo`, `clippy`, `rustfmt`, `rust-analyzer`, `RUST_SRC_PATH` | Emacs `eglot` runs `clippy` on check; `RUST_SRC_PATH` enables 100% offline `std`/`core` docs & go-to-definition. |
| **Workflow & Native** | `cargo-nextest`, `cargo-edit` (`cargo add`), `bacon`, `pkg-config`, `openssl` | Run `bacon` in a split terminal for live compile/clippy/test feedback. |
| **Offline Crates** | `dev-sync-rust` → `~/.cache/rust-offline-mirror/vendor` | Vendors 18 core crates: `anyhow`, `axum`, `chrono`, `clap`, `criterion`, `itertools`, `proptest`, `rand`, `rayon`, `regex`, `reqwest`, `serde`, `serde_json`, `thiserror`, `tokio`, `tracing`, `tracing-subscriber`, `uuid`. |

### Haskell (`#haskell`)

| Category | Packages Included | Notes |
| :--- | :--- | :--- |
| **Toolchain & Docs** | Single default `ghc`, `ghci`, `runghc`, **`hoogle`** (local offline DB), `cabal-install`, `haskell-language-server`, `ormolu`, `hlint` | Single GHC closure shared with Emacs HLS; `dev-init haskell` writes `active-repositories: :none` in `cabal.project` so `cabal` builds 100% offline against Nix's GHC DB. |
| **Core Data** | `containers`, `unordered-containers`, `text`, `bytestring`, `vector`, `split`, `hashable`, `scientific`, `time`, `filepath`, `directory`, `random`, `pretty-simple` | Importable immediately in `ghci`, `runghc`, or `cabal`. |
| **FP & Lenses** | `mtl`, `transformers`, `bifunctors`, `microlens-platform` | Monad transformers & lightweight lenses. |
| **Parsing & JSON** | `parsec`, `megaparsec`, `attoparsec`, `aeson` | Ready for compiler/interpreter/DSL learning projects. |
| **Concurrency** | `async`, `stm` | Software transactional memory & structured concurrency. |
| **Testing** | `QuickCheck`, `hspec`, `tasty`, `tasty-hunit`, `tasty-quickcheck` | Unit + property-based testing. |

### Cross-Language Utilities
`tokei` (code stats), `hyperfine` (CLI benchmarking), `entr` (file-watch runner), `fd`, `ripgrep`, `strace`, `ltrace`, `lsof`.

---

## 3. Example Project Setups (All 100% Offline)

### Example 1: 2D Physics Mini-Game in C++23 (`raylib` + `box2d` v3 + `fmt`)

```bash
dev-init cpp ~/learning/box-drop
cd ~/learning/box-drop && direnv allow
```

Replace `CMakeLists.txt`:

```cmake
cmake_minimum_required(VERSION 3.25)
project(box_drop LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

find_package(raylib REQUIRED)
find_package(box2d REQUIRED)
find_package(fmt REQUIRED)

add_executable(box_drop src/main.cpp)
target_link_libraries(box_drop PRIVATE raylib box2d::box2d fmt::fmt)
```

Replace `src/main.cpp` (click anywhere to spawn bouncing Box2D v3 physics crates):

```cpp
#include <box2d/box2d.h>
#include <fmt/core.h>
#include <raylib.h>
#include <vector>

constexpr float PPM = 50.0f; // 50 pixels per meter

int main() {
  InitWindow(800, 600, "Box2D v3 + Raylib (Offline C++23)");
  SetTargetFPS(60);

  b2WorldDef worldDef = b2DefaultWorldDef();
  worldDef.gravity = {0.0f, 9.8f};
  b2WorldId world = b2CreateWorld(&worldDef);

  // Static floor
  b2BodyDef floorDef = b2DefaultBodyDef();
  floorDef.position = {400.0f / PPM, 570.0f / PPM};
  b2BodyId floorBody = b2CreateBody(world, &floorDef);
  b2Polygon floorBox = b2MakeBox(400.0f / PPM, 20.0f / PPM);
  b2ShapeDef floorShape = b2DefaultShapeDef();
  b2CreatePolygonShape(floorBody, &floorShape, &floorBox);

  std::vector<b2BodyId> boxes;

  while (!WindowShouldClose()) {
    if (IsMouseButtonPressed(MOUSE_BUTTON_LEFT)) {
      Vector2 m = GetMousePosition();
      b2BodyDef bd = b2DefaultBodyDef();
      bd.type = b2_dynamicBody;
      bd.position = {m.x / PPM, m.y / PPM};
      b2BodyId id = b2CreateBody(world, &bd);
      b2Polygon shape = b2MakeBox(20.0f / PPM, 20.0f / PPM);
      b2ShapeDef sd = b2DefaultShapeDef();
      sd.density = 1.0f;
      b2CreatePolygonShape(id, &sd, &shape);
      boxes.push_back(id);
    }

    b2World_Step(world, 1.0f / 60.0f, 4);

    BeginDrawing();
    ClearBackground(RAYWHITE);
    DrawRectangle(0, 550, 800, 40, DARKGRAY);
    for (b2BodyId id : boxes) {
      b2Vec2 p = b2Body_GetPosition(id);
      float deg = b2Rot_GetAngle(b2Body_GetRotation(id)) * RAD2DEG;
      DrawRectanglePro({p.x * PPM, p.y * PPM, 40, 40}, {20, 20}, deg, SKYBLUE);
    }
    DrawText(fmt::format("Left-click to drop boxes ({})", boxes.size()).c_str(), 16, 16, 20, BLACK);
    EndDrawing();
  }

  b2DestroyWorld(world);
  CloseWindow();
}
```

Build, link `compile_commands.json` for Emacs `clangd`, and run:

```bash
cmake -B build -G Ninja
ln -sf build/compile_commands.json .
cmake --build build && ./build/box_drop
```

---

### Example 2: SIMD + Parallelism + Microbenchmarks in C++23 (`libhwy` + OpenMP + `onetbb` + `gbenchmark`)

```bash
dev-init cpp ~/learning/simd-bench
cd ~/learning/simd-bench && direnv allow
```

`CMakeLists.txt`:

```cmake
cmake_minimum_required(VERSION 3.25)
project(simd_bench LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

find_package(PkgConfig REQUIRED)
pkg_check_modules(HWY REQUIRED IMPORTED_TARGET libhwy)
find_package(OpenMP REQUIRED)
find_package(TBB REQUIRED)
find_package(benchmark REQUIRED)

add_executable(bench src/main.cpp)
target_compile_options(bench PRIVATE -O3 -march=native)
target_link_libraries(bench PRIVATE PkgConfig::HWY OpenMP::OpenMP_CXX TBB::tbb benchmark::benchmark_main)
```

`src/main.cpp` (compares scalar vs Google Highway SIMD vs OpenMP vs C++ parallel STL):

```cpp
#include <benchmark/benchmark.h>
#include <execution>
#include <hwy/highway.h>
#include <numeric>
#include <vector>

namespace hn = hwy::HWY_NAMESPACE;

static std::vector<float> make_data(size_t n) {
  std::vector<float> v(n);
  std::iota(v.begin(), v.end(), 1.0f);
  return v;
}

static void BM_ScalarDot(benchmark::State& st) {
  auto a = make_data(st.range(0)), b = make_data(st.range(0));
  for (auto _ : st) {
    float s = 0.0f;
    for (size_t i = 0; i < a.size(); ++i) s += a[i] * b[i];
    benchmark::DoNotOptimize(s);
  }
}

static void BM_HighwaySIMD(benchmark::State& st) {
  auto a = make_data(st.range(0)), b = make_data(st.range(0));
  const hn::ScalableTag<float> d;
  const size_t N = hn::Lanes(d);
  for (auto _ : st) {
    auto acc = hn::Zero(d);
    size_t i = 0;
    for (; i + N <= a.size(); i += N)
      acc = hn::MulAdd(hn::LoadU(d, &a[i]), hn::LoadU(d, &b[i]), acc);
    float s = hn::ReduceSum(d, acc);
    for (; i < a.size(); ++i) s += a[i] * b[i];
    benchmark::DoNotOptimize(s);
  }
}

static void BM_OpenMP(benchmark::State& st) {
  auto a = make_data(st.range(0)), b = make_data(st.range(0));
  for (auto _ : st) {
    float s = 0.0f;
    #pragma omp parallel for reduction(+ : s)
    for (size_t i = 0; i < a.size(); ++i) s += a[i] * b[i];
    benchmark::DoNotOptimize(s);
  }
}

static void BM_ParallelSTL(benchmark::State& st) {
  auto a = make_data(st.range(0)), b = make_data(st.range(0));
  for (auto _ : st) {
    float s = std::transform_reduce(std::execution::par, a.begin(), a.end(), b.begin(), 0.0f);
    benchmark::DoNotOptimize(s);
  }
}

BENCHMARK(BM_ScalarDot)->Arg(1 << 20);
BENCHMARK(BM_HighwaySIMD)->Arg(1 << 20);
BENCHMARK(BM_OpenMP)->Arg(1 << 20);
BENCHMARK(BM_ParallelSTL)->Arg(1 << 20);
```

Run with GCC, or compare against Clang (`#cpp-clang`):

```bash
cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release && cmake --build build && ./build/bench
# Try Clang + libomp:
nix develop /etc/nixos#cpp-clang --offline --command bash -c 'cmake -B build-clang -G Ninja -DCMAKE_BUILD_TYPE=Release && cmake --build build-clang && ./build-clang/bench'
```

---

### Example 3: Async HTTP/JSON Network Server in Rust (`tokio` + `axum` + `serde` + `tracing`)

*(Prerequisite: run `dev-sync-rust` once while online before traveling.)*

```bash
dev-init rust ~/learning/mini-server --offline-rust
cd ~/learning/mini-server && direnv allow
```

Update `Cargo.toml` (all versions match `dev-sync-rust`'s vendored mirror):

```toml
[package]
name = "mini-server"
version = "0.1.0"
edition = "2024"

[dependencies]
axum = "0.8"
serde = { version = "1", features = ["derive"] }
serde_json = "1"
tokio = { version = "1", features = ["full"] }
tracing = "0.1"
tracing-subscriber = { version = "0.3", features = ["env-filter"] }

[dev-dependencies]
reqwest = { version = "0.12", default-features = false, features = ["rustls-tls", "json"] }
```

Replace `src/main.rs`:

```rust
use std::sync::{Arc, Mutex};
use axum::{Json, Router, extract::State, routing::{get, post}};
use serde::{Deserialize, Serialize};
use tokio::net::TcpListener;

#[derive(Clone, Default)]
struct AppState {
    notes: Arc<Mutex<Vec<Note>>>,
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
struct Note {
    title: String,
    body: String,
}

fn app(state: AppState) -> Router {
    Router::new()
        .route("/health", get(|| async { "ok" }))
        .route("/notes", get(list_notes).post(add_note))
        .with_state(state)
}

async fn list_notes(State(state): State<AppState>) -> Json<Vec<Note>> {
    Json(state.notes.lock().unwrap().clone())
}

async fn add_note(State(state): State<AppState>, Json(note): Json<Note>) -> Json<Note> {
    state.notes.lock().unwrap().push(note.clone());
    Json(note)
}

#[tokio::main]
async fn main() {
    tracing_subscriber::fmt::init();
    let listener = TcpListener::bind("127.0.0.1:8080").await.unwrap();
    tracing::info!("listening on http://127.0.0.1:8080");
    axum::serve(listener, app(AppState::default())).await.unwrap();
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn post_and_list_notes() {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        tokio::spawn(async move { axum::serve(listener, app(AppState::default())).await.unwrap() });

        let client = reqwest::Client::new();
        let note = Note { title: "flight".into(), body: "offline rust".into() };
        client.post(format!("http://{addr}/notes")).json(&note).send().await.unwrap();

        let notes: Vec<Note> = client.get(format!("http://{addr}/notes")).send().await.unwrap().json().await.unwrap();
        assert_eq!(notes, vec![note]);
    }
}
```

Test & iterate 100% offline:

```bash
cargo nextest run --offline   # fast parallel test runner
cargo run --offline           # starts server on http://127.0.0.1:8080
bacon                         # live background clippy/check in a split Ghostty pane
```

---

### Example 4: Expression Parser Library + Property Tests in Haskell (`megaparsec` + `hspec` + `QuickCheck`)

```bash
dev-init haskell ~/learning/expr-parser
cd ~/learning/expr-parser && direnv allow
```

Update `expr-parser.cabal` (`library` & `test-suite` `build-depends`):
- In `library`: `build-depends: base, text, megaparsec` and `exposed-modules: Lib, Expr`
- In `test-suite expr-parser-test`: `build-depends: base, text, expr-parser, hspec, QuickCheck`

Add `src/Expr.hs`:

```haskell
{-# LANGUAGE OverloadedStrings #-}

module Expr (Expr (..), parseExpr, eval, render) where

import Data.Text (Text)
import Data.Text qualified as T
import Data.Void (Void)
import Text.Megaparsec
import Text.Megaparsec.Char
import Text.Megaparsec.Char.Lexer qualified as L

type Parser = Parsec Void Text

data Expr
  = Lit Int
  | Add Expr Expr
  | Mul Expr Expr
  deriving (Eq, Show)

sc :: Parser ()
sc = L.space space1 empty empty

lexeme :: Parser a -> Parser a
lexeme = L.lexeme sc

symbol :: Text -> Parser Text
symbol = L.symbol sc

pExpr :: Parser Expr
pExpr = pTerm `chainl1` (Add <$ symbol "+")

pTerm :: Parser Expr
pTerm = pFactor `chainl1` (Mul <$ symbol "*")

pFactor :: Parser Expr
pFactor =
  between (symbol "(") (symbol ")") pExpr
    <|> Lit <$> lexeme (L.signed sc L.decimal)

chainl1 :: Parser a -> Parser (a -> a -> a) -> Parser a
chainl1 p op = p >>= rest
  where
    rest x = (do f <- op; y <- p; rest (f x y)) <|> pure x

parseExpr :: Text -> Either String Expr
parseExpr input =
  case parse (sc *> pExpr <* eof) "<expr>" input of
    Left err -> Left (errorBundlePretty err)
    Right ex -> Right ex

eval :: Expr -> Int
eval (Lit n) = n
eval (Add a b) = eval a + eval b
eval (Mul a b) = eval a * eval b

render :: Expr -> Text
render (Lit n) = T.pack (show n)
render (Add a b) = "(" <> render a <> " + " <> render b <> ")"
render (Mul a b) = "(" <> render a <> " * " <> render b <> ")"
```

Update `test/Spec.hs` (unit tests + QuickCheck round-trip property):

```haskell
{-# LANGUAGE OverloadedStrings #-}

module Main (main) where

import Expr
import Test.Hspec
import Test.QuickCheck

genExpr :: Int -> Gen Expr
genExpr 0 = Lit <$> choose (-100, 100)
genExpr n =
  oneof
    [ Lit <$> choose (-100, 100)
    , Add <$> genExpr (n `div` 2) <*> genExpr (n `div` 2)
    , Mul <$> genExpr (n `div` 2) <*> genExpr (n `div` 2)
    ]

main :: IO ()
main = hspec $ do
  describe "Expr.parseExpr" $ do
    it "respects operator precedence" $
      (eval <$> parseExpr "2 + 3 * 4") `shouldBe` Right 14

    it "round-trips render -> parseExpr for arbitrary ASTs" $
      property $ forAll (sized genExpr) $ \e ->
        parseExpr (render e) == Right e
```

Run tests, REPL, and offline Hoogle:

```bash
cabal test                        # 100% offline via active-repositories: :none
ghci src/Expr.hs                  # instant REPL with megaparsec & text loaded
hoogle "Parsec Void Text"         # local offline Haddock/type lookup
```

---

### Example 5: Data & API Sandbox in Python (`fastapi` + `pydantic` + `numpy` + `hypothesis`)

```bash
dev-init python ~/learning/stats-api
cd ~/learning/stats-api && direnv allow
```

`src/stats_api/main.py`:

```python
import numpy as np
from fastapi import FastAPI
from pydantic import BaseModel, Field

app = FastAPI(title="Offline Stats API")


class Series(BaseModel):
    values: list[float] = Field(min_length=1)


def summarize(values: list[float]) -> dict[str, float]:
    arr = np.asarray(values, dtype=np.float64)
    return {
        "mean": float(arr.mean()),
        "std": float(arr.std()),
        "min": float(arr.min()),
        "max": float(arr.max()),
    }


@app.post("/summarize")
def post_summarize(series: Series) -> dict[str, float]:
    return summarize(series.values)
```

`tests/test_main.py`:

```python
from hypothesis import given, strategies as st
from stats_api.main import summarize


@given(st.lists(st.floats(min_value=-1e6, max_value=1e6, allow_nan=False, allow_infinity=False), min_size=1))
def test_mean_within_bounds(xs: list[float]) -> None:
    stats = summarize(xs)
    assert stats["min"] <= stats["mean"] <= stats["max"]
    assert stats["std"] >= 0.0
```

Run tests, type-check, or launch the local API offline:

```bash
pytest
basedpyright && ruff check .
uvicorn stats_api.main:app --reload
```

---

## 4. CMake 4.1 Testing, Auditing, SARIF, Coverage & Build Instrumentation

`nixos-26.05` ships **CMake 4.1.6**, which includes native **SARIF diagnostic export** (`CMAKE_EXPORT_SARIF`), **CTest** test discovery, and **CMake Build Instrumentation** (timing, target dependencies, CPU load, host RAM deltas, Perfetto flame graphs, and CDash XML telemetry).

### Automatic Build Instrumentation (Zero Project Boilerplate)
[`home/dev.nix`](../home/dev.nix) installs user-level CMake instrumentation queries at:
- `~/.config/cmake/instrumentation-a37d1069-1972-4901-b9c9-f194aaf2b6e0/v1/query/workstation.json` *(CMake 4.1.6 experimental UUID)*
- `~/.config/cmake/instrumentation/v1/query/workstation.json` *(CMake 4.3+ stable path)*

Whenever you run `cmake --build`, `cmake --install`, or `ctest` in **any** CMake project (never inside Nix sandboxes), [`lib/cmake-instrument-callback.py`](../lib/cmake-instrument-callback.py) automatically:
1. Archives raw index + snippet JSONs into `<build>/instrumentation/<index>/`,
2. Generates a multi-lane Chrome/Perfetto **flame graph** at `<build>/instrumentation/latest-trace.json` (open in `https://ui.perfetto.dev/` or `about://tracing` — includes host RAM usage counter track!),
3. Writes an offline terminal summary at `<build>/instrumentation/latest-summary.txt`,
4. Best-effort sends a structured OTLP log record (`service.name = "cmake-instrumentation"`) to your local OpenTelemetry Collector (`http://127.0.0.1:4318/v1/logs`, 200ms timeout, silently skipped if `obs stop` was run) so build/test timings also appear in your local Grafana (`http://127.0.0.1:3001`).

### Presets & Workflows (`dev-init cpp`)
Every project created with `dev-init cpp <dir>` includes a v6 `CMakePresets.json`, `.clang-tidy`, `CTestConfig.cmake`, Catch2 `catch_discover_tests()`, and `CMAKE_EXPORT_SARIF=ON`:

```bash
# Fast daily loop: configure + build + CTest
cmake --workflow --preset check
ln -sf build/debug/compile_commands.json .

# Catch memory & UB bugs (AddressSanitizer + UndefinedBehaviorSanitizer)
cmake --workflow --preset sanitizers

# Full static audit (clang-tidy + cppcheck + CMake SARIF + GCC per-TU SARIF)
cmake --workflow --preset audit
cmake-audit sarif build/audit       # prints summary + generates build/audit/audit-report.html
cmake-audit emacs build/audit       # clickable file:line:col output for Emacs M-x compile

# Line & branch code coverage (gcov / gcovr)
cmake --workflow --preset coverage
cmake-audit coverage build/coverage # terminal table + build/coverage/coverage.html

# Inspect build/test timing & Perfetto trace path
cmake-audit trace build/debug

# Lint CMakeLists.txt itself
cmake-audit lint CMakeLists.txt
```

### CDash Dashboard Mode (Offline Now, Homelab Later)
`cmake-audit cdash <build-dir>` exports `CTEST_USE_INSTRUMENTATION=1`, `CTEST_EXPERIMENTAL_INSTRUMENTATION=a37d1069-1972-4901-b9c9-f194aaf2b6e0`, and `CTEST_USE_VERBOSE_INSTRUMENTATION=1`, then runs CTest in Dashboard Client mode (`Configure.xml`, `Build.xml`, `Test.xml` with full per-command instrumentation attached):
- **Offline:** `cmake-audit cdash build/debug` generates full CTest XML reports locally under `build/debug/Testing/`.
- **Homelab CDash (optional future service):** Uncomment `CTEST_DROP_*` in `CTestConfig.cmake` and run `cmake-audit cdash build/debug --submit` to upload flame graphs & test trends to a self-hosted CDash instance.

---

## 5. Pre-Flight Checklist (Before a Train or Plane Trip)

Run these once while online:

```bash
# 1. Activate latest NixOS config (downloads & GC-pins all toolchains, C++ libs, Python/Haskell bundles, and flake inputs)
rebuild

# 2. Pre-warm the offline Rust crate mirror (~18 common crates)
dev-sync-rust

# 3. Optional: verify offline devShells open cleanly with zero network
nix develop /etc/nixos#cpp --offline --command cmake --version
nix develop /etc/nixos#cpp-clang --offline --command clang++ --version
nix develop /etc/nixos#python --offline --command python3 -c "import numpy, pandas, fastapi, hypothesis; print('ok')"
nix develop /etc/nixos#rust --offline --command cargo --version
nix develop /etc/nixos#haskell --offline --command hoogle "map" | head -n 5
```

> **Adding a new library permanently:**
> - **C++, Python, or Haskell:** Add the package to [`lib/dev-toolchains.nix`](../lib/dev-toolchains.nix) and run `rebuild`.
> - **Rust:** Add the crate to `devSyncRust` in [`home/dev.nix`](../home/dev.nix), run `rebuild`, then re-run `dev-sync-rust`.
