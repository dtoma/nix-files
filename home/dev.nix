{
  pkgs,
  ...
}:

let
  toolchains = import ../lib/dev-toolchains.nix pkgs;

  # Quick offline-ready project scaffolder for small learning projects.
  # Sets up `.envrc` pointing at `/etc/nixos#<lang>` so direnv + Emacs envrc/eglot activate immediately.
  devInit = pkgs.writeShellApplication {
    name = "dev-init";
    runtimeInputs = with pkgs; [
      coreutils
      gnused
    ];
    text = ''
      usage() {
        cat <<'EOF'
      Usage: dev-init <cpp|cpp-clang|python|rust|haskell> [directory] [--offline-rust]

      Scaffolds a minimal learning project pre-wired for direnv (`use flake /etc/nixos#<lang>`)
      and Emacs 30 (project.el, envrc, eglot, format-on-save). Works 100% offline.

      Examples:
        dev-init cpp ~/learning/algorithms
        dev-init python ~/learning/data-play
        dev-init rust ~/learning/rust-book --offline-rust
        dev-init haskell ~/learning/monads
      EOF
        exit 1
      }

      lang="''${1:-}"
      dir="''${2:-.}"
      flag="''${3:-}"

      if [[ -z "$lang" ]]; then
        usage
      fi

      mkdir -p "$dir"
      dir="$(cd "$dir" && pwd)"
      name="$(basename "$dir" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9_-]/-/g')"
      py_pkg="$(printf '%s' "$name" | tr '-' '_')"

      case "$lang" in
        cpp | cpp-clang)
          mkdir -p "$dir/src" "$dir/tests"
          cat > "$dir/.envrc" <<EOF
      use flake /etc/nixos#$lang
      EOF
          cat > "$dir/CMakeLists.txt" <<EOF
      cmake_minimum_required(VERSION 3.25)
      project($py_pkg LANGUAGES CXX)

      set(CMAKE_CXX_STANDARD 23)
      set(CMAKE_CXX_STANDARD_REQUIRED ON)
      set(CMAKE_CXX_EXTENSIONS OFF)
      set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
      set(CMAKE_EXPORT_SARIF ON)

      option(ENABLE_SARIF_DIAGNOSTICS "Emit per-TU GCC SARIF diagnostics (*.sarif)" OFF)

      find_package(fmt REQUIRED)
      find_package(Catch2 3 REQUIRED)

      add_executable(app src/main.cpp)
      target_link_libraries(app PRIVATE fmt::fmt)
      target_compile_options(app PRIVATE -Wall -Wextra -Wpedantic)
      if(ENABLE_SARIF_DIAGNOSTICS AND CMAKE_CXX_COMPILER_ID STREQUAL "GNU")
        target_compile_options(app PRIVATE -fdiagnostics-format=sarif-file)
      endif()

      include(CTest)
      if(BUILD_TESTING)
        include(Catch)
        add_executable(tests tests/test_main.cpp)
        target_link_libraries(tests PRIVATE Catch2::Catch2WithMain fmt::fmt)
        target_compile_options(tests PRIVATE -Wall -Wextra -Wpedantic)
        if(ENABLE_SARIF_DIAGNOSTICS AND CMAKE_CXX_COMPILER_ID STREQUAL "GNU")
          target_compile_options(tests PRIVATE -fdiagnostics-format=sarif-file)
        endif()
        catch_discover_tests(tests)
      endif()
      EOF
          cat > "$dir/CMakePresets.json" <<'EOF'
      {
        "version": 6,
        "configurePresets": [
          {
            "name": "base",
            "hidden": true,
            "generator": "Ninja",
            "binaryDir": "''${sourceDir}/build/''${presetName}",
            "cacheVariables": {
              "CMAKE_EXPORT_COMPILE_COMMANDS": "ON",
              "CMAKE_EXPORT_SARIF": "ON"
            }
          },
          {
            "name": "debug",
            "displayName": "Debug (Ninja + SARIF + compile_commands)",
            "inherits": "base",
            "cacheVariables": {
              "CMAKE_BUILD_TYPE": "Debug"
            }
          },
          {
            "name": "release",
            "displayName": "Release (Optimized)",
            "inherits": "base",
            "cacheVariables": {
              "CMAKE_BUILD_TYPE": "Release"
            }
          },
          {
            "name": "sanitizers",
            "displayName": "ASan + UBSan",
            "inherits": "base",
            "cacheVariables": {
              "CMAKE_BUILD_TYPE": "RelWithDebInfo",
              "CMAKE_CXX_FLAGS": "-fsanitize=address,undefined -fno-omit-frame-pointer",
              "CMAKE_EXE_LINKER_FLAGS": "-fsanitize=address,undefined"
            }
          },
          {
            "name": "audit",
            "displayName": "Audit (clang-tidy + cppcheck + SARIF)",
            "inherits": "base",
            "cacheVariables": {
              "CMAKE_BUILD_TYPE": "Debug",
              "ENABLE_SARIF_DIAGNOSTICS": "ON",
              "CMAKE_CXX_CLANG_TIDY": "clang-tidy",
              "CMAKE_CXX_CPPCHECK": "cppcheck;--enable=warning,style,performance,portability;--inline-suppr;--quiet"
            }
          },
          {
            "name": "coverage",
            "displayName": "Coverage (gcov / gcovr)",
            "inherits": "base",
            "cacheVariables": {
              "CMAKE_BUILD_TYPE": "Debug",
              "CMAKE_CXX_FLAGS": "--coverage -O0 -g",
              "CMAKE_EXE_LINKER_FLAGS": "--coverage"
            }
          }
        ],
        "buildPresets": [
          { "name": "debug", "configurePreset": "debug" },
          { "name": "release", "configurePreset": "release" },
          { "name": "sanitizers", "configurePreset": "sanitizers" },
          { "name": "audit", "configurePreset": "audit" },
          { "name": "coverage", "configurePreset": "coverage" }
        ],
        "testPresets": [
          { "name": "debug", "configurePreset": "debug", "output": { "outputOnFailure": true } },
          { "name": "release", "configurePreset": "release", "output": { "outputOnFailure": true } },
          { "name": "sanitizers", "configurePreset": "sanitizers", "output": { "outputOnFailure": true } },
          { "name": "audit", "configurePreset": "audit", "output": { "outputOnFailure": true } },
          { "name": "coverage", "configurePreset": "coverage", "output": { "outputOnFailure": true } }
        ],
        "workflowPresets": [
          {
            "name": "check",
            "steps": [
              { "type": "configure", "name": "debug" },
              { "type": "build", "name": "debug" },
              { "type": "test", "name": "debug" }
            ]
          },
          {
            "name": "sanitizers",
            "steps": [
              { "type": "configure", "name": "sanitizers" },
              { "type": "build", "name": "sanitizers" },
              { "type": "test", "name": "sanitizers" }
            ]
          },
          {
            "name": "audit",
            "steps": [
              { "type": "configure", "name": "audit" },
              { "type": "build", "name": "audit" },
              { "type": "test", "name": "audit" }
            ]
          },
          {
            "name": "coverage",
            "steps": [
              { "type": "configure", "name": "coverage" },
              { "type": "build", "name": "coverage" },
              { "type": "test", "name": "coverage" }
            ]
          }
        ]
      }
      EOF
          cat > "$dir/.clang-tidy" <<'EOF'
      Checks: >
        bugprone-*,
        clang-analyzer-*,
        modernize-*,
        performance-*,
        readability-*,
        -modernize-use-trailing-return-type,
        -readability-magic-numbers,
        -readability-identifier-length
      WarningsAsErrors: ""
      HeaderFilterRegex: '^(src|include)/'
      EOF
          cat > "$dir/CTestConfig.cmake" <<EOF
      # Optional CDash dashboard client metadata (used by 'cmake-audit cdash' / 'ctest -D Experimental').
      set(CTEST_PROJECT_NAME "$name")
      set(CTEST_NIGHTLY_START_TIME "01:00:00 UTC")
      # Uncomment once you host a CDash instance (e.g. on your homelab NUC):
      # set(CTEST_DROP_METHOD "https")
      # set(CTEST_DROP_SITE "cdash.home.arpa")
      # set(CTEST_DROP_LOCATION "/submit.php?project=$name")
      # set(CTEST_DROP_SITE_CDASH TRUE)
      EOF
          cat > "$dir/src/main.cpp" <<'EOF'
      #include <fmt/core.h>

      int main() {
        fmt::print("Hello from C++23!\n");
        return 0;
      }
      EOF
          cat > "$dir/tests/test_main.cpp" <<'EOF'
      #include <catch2/catch_test_macros.hpp>

      TEST_CASE("sanity check") {
        REQUIRE(1 + 1 == 2);
      }
      EOF
          printf 'build/\ncompile_commands.json\n.direnv/\n' > "$dir/.gitignore"
          echo "Scaffolded C++23 project (CMakePresets + SARIF + CTest + clang-tidy + coverage) in $dir"
          echo "Next:"
          echo "  cd \"$dir\" && direnv allow"
          echo "  cmake --workflow --preset check && ln -sf build/debug/compile_commands.json ."
          echo "  cmake --workflow --preset audit && cmake-audit sarif build/audit && cmake-audit trace build/audit"
          ;;

        python)
          mkdir -p "$dir/src/$py_pkg" "$dir/tests"
          cat > "$dir/.envrc" <<'EOF'
      use flake /etc/nixos#python
      EOF
          cat > "$dir/pyproject.toml" <<EOF
      [project]
      name = "$name"
      version = "0.1.0"
      requires-python = ">=3.12"

      [tool.pytest.ini_options]
      pythonpath = ["src"]

      [tool.ruff]
      line-length = 100

      [tool.basedpyright]
      include = ["src", "tests"]
      typeCheckingMode = "standard"
      EOF
          : > "$dir/src/$py_pkg/__init__.py"
          cat > "$dir/src/$py_pkg/main.py" <<'EOF'
      def greet(who: str = "world") -> str:
          return f"Hello, {who}!"


      if __name__ == "__main__":
          print(greet())
      EOF
          cat > "$dir/tests/test_main.py" <<EOF
      from $py_pkg.main import greet


      def test_greet() -> None:
          assert greet("Python") == "Hello, Python!"
      EOF
          printf '__pycache__/\n.pytest_cache/\n.venv/\n.direnv/\n' > "$dir/.gitignore"
          echo "Scaffolded Python project in $dir"
          echo "Next:"
          echo "  cd \"$dir\" && direnv allow && pytest"
          ;;

        rust)
          mkdir -p "$dir/src"
          cat > "$dir/.envrc" <<'EOF'
      use flake /etc/nixos#rust
      EOF
          cat > "$dir/Cargo.toml" <<EOF
      [package]
      name = "$name"
      version = "0.1.0"
      edition = "2024"

      [dependencies]
      EOF
          cat > "$dir/src/main.rs" <<'EOF'
      fn greet(who: &str) -> String {
          format!("Hello, {who}!")
      }

      fn main() {
          println!("{}", greet("Rust"));
      }

      #[cfg(test)]
      mod tests {
          use super::*;

          #[test]
          fn test_greet() {
              assert_eq!(greet("Rust"), "Hello, Rust!");
          }
      }
      EOF
          printf 'target/\n.direnv/\n' > "$dir/.gitignore"

          vendor_cfg="$HOME/.cache/rust-offline-mirror/vendor-config.toml"
          if [[ "$flag" == "--offline-rust" ]]; then
            if [[ -f "$vendor_cfg" ]]; then
              mkdir -p "$dir/.cargo"
              cp "$vendor_cfg" "$dir/.cargo/config.toml"
              echo "Wired offline Rust crate vendor config from $vendor_cfg"
            else
              echo "Warning: $vendor_cfg not found. Run 'dev-sync-rust' once while online to cache crates." >&2
            fi
          fi
          echo "Scaffolded Rust project in $dir"
          echo "Next:"
          echo "  cd \"$dir\" && direnv allow && cargo test --offline"
          ;;

        haskell)
          mkdir -p "$dir/app" "$dir/src" "$dir/test"
          cat > "$dir/.envrc" <<'EOF'
      use flake /etc/nixos#haskell
      EOF
          cat > "$dir/cabal.project" <<'EOF'
      packages: .
      -- Resolve build-depends strictly from Nix's pre-installed ghcWithHoogle DB (100% offline).
      -- Comment this line out when online if you want Cabal to fetch extra packages from Hackage.
      active-repositories: :none
      EOF
          cat > "$dir/hie.yaml" <<EOF
      cradle:
        cabal:
          - path: "src"
            component: "lib:$name"
          - path: "app"
            component: "exe:$name"
          - path: "test"
            component: "test:$name-test"
      EOF
          cat > "$dir/$name.cabal" <<EOF
      cabal-version:   3.0
      name:            $name
      version:         0.1.0.0
      build-type:      Simple

      common warnings
        ghc-options: -Wall

      library
        import:           warnings
        exposed-modules:  Lib
        hs-source-dirs:   src
        build-depends:    base, text
        default-language: GHC2021

      executable $name
        import:           warnings
        main-is:          Main.hs
        hs-source-dirs:   app
        build-depends:    base, $name
        default-language: GHC2021

      test-suite $name-test
        import:           warnings
        type:             exitcode-stdio-1.0
        hs-source-dirs:   test
        main-is:          Spec.hs
        build-depends:    base, $name, hspec
        default-language: GHC2021
      EOF
          cat > "$dir/src/Lib.hs" <<'EOF'
      module Lib (greet) where

      greet :: String -> String
      greet who = "Hello, " <> who <> "!"
      EOF
          cat > "$dir/app/Main.hs" <<'EOF'
      module Main (main) where

      import Lib (greet)

      main :: IO ()
      main = putStrLn (greet "Haskell")
      EOF
          cat > "$dir/test/Spec.hs" <<'EOF'
      module Main (main) where

      import Lib (greet)
      import Test.Hspec

      main :: IO ()
      main = hspec $ do
        describe "greet" $ do
          it "greets Haskell" $
            greet "Haskell" `shouldBe` "Hello, Haskell!"
      EOF
          printf 'dist-newstyle/\n.direnv/\n' > "$dir/.gitignore"
          echo "Scaffolded Haskell project in $dir"
          echo "Next:"
          echo "  cd \"$dir\" && direnv allow && cabal test"
          echo "  (Or run 'ghci src/Lib.hs' / 'hoogle \"(a -> b) -> [a] -> [b]\"' offline anytime!)"
          ;;

        *)
          usage
          ;;
      esac
    '';
  };

  # Pre-warms an offline Rust vendor mirror (~18 bread-and-butter crates) so `cargo build --offline`
  # works on trains/planes without crates.io access. Run once while online before traveling.
  devSyncRust = pkgs.writeShellApplication {
    name = "dev-sync-rust";
    runtimeInputs = with pkgs; [
      cargo
      coreutils
      pkg-config
      rustc
    ];
    text = ''
      mirror="$HOME/.cache/rust-offline-mirror"
      mkdir -p "$mirror/src"

      cat > "$mirror/Cargo.toml" <<'EOF'
      [package]
      name = "offline-crate-mirror"
      version = "0.1.0"
      edition = "2024"

      [dependencies]
      anyhow = "1"
      axum = "0.8"
      chrono = { version = "0.4", features = ["serde"] }
      clap = { version = "4", features = ["derive"] }
      criterion = "0.5"
      itertools = "0.14"
      proptest = "1"
      rand = "0.9"
      rayon = "1"
      regex = "1"
      reqwest = { version = "0.12", default-features = false, features = ["rustls-tls", "json"] }
      serde = { version = "1", features = ["derive"] }
      serde_json = "1"
      thiserror = "2"
      tokio = { version = "1", features = ["full"] }
      tracing = "0.1"
      tracing-subscriber = { version = "0.3", features = ["env-filter"] }
      uuid = { version = "1", features = ["v4", "serde"] }
      EOF

      printf 'fn main() {}\n' > "$mirror/src/main.rs"

      echo "==> Fetching & vendoring common Rust crates into $mirror/vendor..."
      # Pass an absolute vendor path so vendor-config.toml works when copied into any project's .cargo/config.toml.
      (
        cd "$mirror" || exit 1
        cargo vendor --versioned-dirs "$mirror/vendor" > "$mirror/vendor-config.toml"
      )

      echo "==> Done! Offline Rust crate mirror ready at: $mirror/vendor"
      echo "    For any new offline project:"
      echo "      dev-init rust ~/learning/my-app --offline-rust"
      echo "    Or copy $mirror/vendor-config.toml to <project>/.cargo/config.toml"
      echo "    (See $mirror/Cargo.toml for exact cached crate versions.)"
    '';
  };

  # CMake 4.1+ build instrumentation callback: archives timing/memory snippets, writes Perfetto
  # trace.json + text summary, and best-effort logs build telemetry to local OTel (127.0.0.1:4318).
  cmakeInstrumentCallback = pkgs.writeShellApplication {
    name = "cmake-instrument-callback";
    runtimeInputs = [ pkgs.python3 ];
    text = ''
      exec python3 ${../lib/cmake-instrument-callback.py} "$@"
    '';
  };

  # User-level CMake instrumentation query (applies automatically to all user CMake projects,
  # never inside Nix sandbox builds).
  cmakeInstrumentationQuery = builtins.toJSON {
    version = 1;
    queries = [
      "staticSystemInformation"
      "dynamicSystemInformation"
    ];
    hooks = [
      "postCMakeBuild"
      "postInstall"
      "postTest"
    ];
    callbacks = [ "${cmakeInstrumentCallback}/bin/cmake-instrument-callback" ];
  };

  # Unified CLI for inspecting CMake SARIF diagnostics, build timing traces, coverage, and CDash runs.
  cmakeAudit = pkgs.writeShellApplication {
    name = "cmake-audit";
    runtimeInputs = with pkgs; [
      cmake
      cmake-format
      coreutils
      cppcheck
      findutils
      gcovr
      sarif-tools
    ];
    text = ''
      usage() {
        cat <<'EOF'
      Usage: cmake-audit <command> [build-dir] [args...]

      Commands:
        trace    [build-dir]              Show latest CMake build/test instrumentation summary & trace.json path
        sarif    [build-dir]              Run cppcheck SARIF (if compile_commands.json exists), summarize all *.sarif, & build audit-report.html
        emacs    [build-dir]              Emit all *.sarif diagnostics in Emacs compile-mode format (clickable file:line:col)
        coverage [build-dir]              Print line/branch coverage and generate <build-dir>/coverage.html via gcovr
        cdash    [build-dir] [--submit]   Run CTest Dashboard with CMake 4.1 instrumentation enabled (offline unless --submit)
        lint     [path]                   Run cmake-lint on CMakeLists.txt (default: ./CMakeLists.txt)
      EOF
        exit 1
      }

      detect_build_dir() {
        local explicit="''${1:-}"
        if [[ -n "$explicit" ]]; then
          echo "$explicit"
          return 0
        fi
        for candidate in build/audit build/debug build/coverage build; do
          if [[ -d "$candidate" ]]; then
            echo "$candidate"
            return 0
          fi
        done
        echo "No build directory found (pass one explicitly, e.g. 'cmake-audit trace build/debug')." >&2
        exit 1
      }

      cmd="''${1:-}"
      case "$cmd" in
        trace)
          bdir="$(detect_build_dir "''${2:-}")"
          summary="$bdir/instrumentation/latest-summary.txt"
          if [[ ! -f "$summary" ]]; then
            echo "No instrumentation data yet in $bdir/instrumentation/." >&2
            echo "Triggering manual collection via 'ctest --collect-instrumentation $bdir'..." >&2
            ctest --collect-instrumentation "$bdir" || true
          fi
          if [[ -f "$summary" ]]; then
            cat "$summary"
          else
            echo "Still no instrumentation snippets in $bdir (run a CMake build or ctest first)." >&2
            exit 1
          fi
          ;;

        sarif | emacs)
          bdir="$(detect_build_dir "''${2:-}")"
          if [[ -f "$bdir/compile_commands.json" ]]; then
            echo "==> Running cppcheck SARIF scan against $bdir/compile_commands.json..." >&2
            cppcheck \
              --project="$bdir/compile_commands.json" \
              --enable=warning,style,performance,portability \
              --inline-suppr \
              --quiet \
              --output-format=sarif \
              --output-file="$bdir/cppcheck.sarif" || true
          fi

          mapfile -t sarif_files < <(find "$bdir" -type f -name '*.sarif' | sort)
          if [[ ''${#sarif_files[@]} -eq 0 ]]; then
            echo "No *.sarif files found under $bdir (ensure CMAKE_EXPORT_SARIF=ON or run '--preset audit')." >&2
            exit 1
          fi

          echo "==> Found ''${#sarif_files[@]} SARIF file(s) under $bdir:" >&2
          printf '    - %s\n' "''${sarif_files[@]}" >&2

          if [[ "$cmd" == "emacs" ]]; then
            sarif emacs "''${sarif_files[@]}"
          else
            sarif summary "''${sarif_files[@]}"
            sarif html --output "$bdir/audit-report.html" "''${sarif_files[@]}"
            echo "==> Offline HTML SARIF report: $bdir/audit-report.html"
          fi
          ;;

        coverage)
          bdir="$(detect_build_dir "''${2:-build/coverage}")"
          gcovr -r . --object-directory "$bdir" --exclude 'tests/.*' --exclude 'build/.*' \
            --html-details "$bdir/coverage.html"
          echo "==> Offline HTML coverage report: $bdir/coverage.html"
          ;;

        cdash)
          bdir="$(detect_build_dir "''${2:-}")"
          # Workaround: CMake 4.1.6 requires the experimental instrumentation UUID for CTest CDash XML.
          export CTEST_USE_INSTRUMENTATION=1
          export CTEST_EXPERIMENTAL_INSTRUMENTATION="a37d1069-1972-4901-b9c9-f194aaf2b6e0"
          export CTEST_USE_VERBOSE_INSTRUMENTATION=1
          if [[ "''${3:-}" == "--submit" ]]; then
            ctest --test-dir "$bdir" -M Experimental -T Start -T Configure -T Build -T Test -T Submit
          else
            echo "==> Running local offline CTest Dashboard with instrumentation (pass --submit for CDash)..."
            ctest --test-dir "$bdir" -M Experimental -T Start -T Configure -T Build -T Test
          fi
          ;;

        lint)
          target="''${2:-CMakeLists.txt}"
          cmake-lint "$target"
          ;;

        *)
          usage
          ;;
      esac
    '';
  };
in
{
  home.packages = toolchains.homePackages ++ [
    devInit
    devSyncRust
    cmakeInstrumentCallback
    cmakeAudit
  ];

  # User-level CMake Build Instrumentation queries (automatic timing + memory capture across all
  # user CMake projects; ignored inside Nix sandboxes).
  # Workaround: CMake 4.1.6 (nixos-26.05) looks under the experimental UUID directory
  # `instrumentation-a37d1069-1972-4901-b9c9-f194aaf2b6e0/v1/query/`, while CMake 4.3+ uses the
  # stable `instrumentation/v1/query/` path. Installing both keeps this working across upgrades.
  xdg.configFile = {
    "cmake/instrumentation-a37d1069-1972-4901-b9c9-f194aaf2b6e0/v1/query/workstation.json".text =
      cmakeInstrumentationQuery;
    "cmake/instrumentation/v1/query/workstation.json".text = cmakeInstrumentationQuery;
  };

  # Workaround: rust-analyzer needs RUST_SRC_PATH pointing at Nix's rustLibSrc so std/core/alloc
  # completion, hover docs, and jump-to-definition work 100% offline in Emacs Eglot.
  home.sessionVariables = {
    RUST_SRC_PATH = "${pkgs.rustPlatform.rustLibSrc}";
  };
}
