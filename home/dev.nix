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

      find_package(fmt REQUIRED)
      find_package(Catch2 3 REQUIRED)

      add_executable(app src/main.cpp)
      target_link_libraries(app PRIVATE fmt::fmt)

      enable_testing()
      add_executable(tests tests/test_main.cpp)
      target_link_libraries(tests PRIVATE Catch2::Catch2WithMain fmt::fmt)
      add_test(NAME unit_tests COMMAND tests)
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
          echo "Scaffolded C++23 project in $dir"
          echo "Next:"
          echo "  cd \"$dir\" && direnv allow"
          echo "  cmake -B build -G Ninja && ln -sf build/compile_commands.json . && cmake --build build && ctest --test-dir build --output-on-failure"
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
in
{
  home.packages = toolchains.homePackages ++ [
    devInit
    devSyncRust
  ];

  # Workaround: rust-analyzer needs RUST_SRC_PATH pointing at Nix's rustLibSrc so std/core/alloc
  # completion, hover docs, and jump-to-definition work 100% offline in Emacs Eglot.
  home.sessionVariables = {
    RUST_SRC_PATH = "${pkgs.rustPlatform.rustLibSrc}";
  };
}
