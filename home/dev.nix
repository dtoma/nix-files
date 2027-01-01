{
  pkgs,
  ...
}:

let
  toolchains = import ../lib/dev-toolchains.nix pkgs;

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
      echo "      mkdir -p ~/learning/my-app && cd ~/learning/my-app"
      echo "      nix flake init -t /etc/nixos#rust --offline"
      echo "      mkdir -p .cargo && cp $mirror/vendor-config.toml .cargo/config.toml"
      echo "    (See $mirror/Cargo.toml for exact cached crate versions.)"
    '';
  };
in
{
  home.packages = toolchains.homePackages ++ [
    devSyncRust
  ];

  # Workaround: rust-analyzer needs RUST_SRC_PATH pointing at Nix's rustLibSrc so std/core/alloc
  # completion, hover docs, and jump-to-definition work 100% offline in Emacs Eglot.
  home.sessionVariables = {
    RUST_SRC_PATH = "${pkgs.rustPlatform.rustLibSrc}";
  };
}
