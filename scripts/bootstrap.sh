#!/usr/bin/env bash
set -euo pipefail

# Bootstrap & symlink ~/nix-files -> /etc/nixos so canonical NixOS paths and
# `sudo nixos-rebuild switch` work seamlessly straight from this Git repository.
#
# Usage:
#   ./scripts/bootstrap.sh [thinkpad|desktop] [--test|--switch|--link-only]
#   ./scripts/bootstrap.sh --test             # defaults host to thinkpad

HOST="thinkpad"
MODE="--test"
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

usage() {
  cat <<'EOF'
Usage:
  ./scripts/bootstrap.sh [thinkpad|desktop] [--test|--switch|--link-only]

Examples:
  ./scripts/bootstrap.sh                  # thinkpad, --test (safe)
  ./scripts/bootstrap.sh --test           # thinkpad, --test (safe)
  ./scripts/bootstrap.sh --switch         # thinkpad, --switch (permanent)
  ./scripts/bootstrap.sh desktop --test   # desktop, --test
EOF
}

for arg in "$@"; do
  case "$arg" in
    --test|--switch|--link-only)
      MODE="$arg"
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    -*)
      echo "Unknown option: $arg" >&2
      usage >&2
      exit 1
      ;;
    *)
      HOST="$arg"
      ;;
  esac
done

echo "==> Repository: $REPO_DIR"
echo "==> Target host: $HOST"
echo "==> Mode: $MODE"

# 1. Symlink /etc/nixos -> $REPO_DIR cleanly (backing up any existing non-symlink directory).
if [[ -L /etc/nixos ]] && [[ "$(readlink -f /etc/nixos)" == "$REPO_DIR" ]]; then
  echo "==> /etc/nixos is already symlinked to $REPO_DIR"
else
  if [[ -e /etc/nixos || -L /etc/nixos ]]; then
    BACKUP="/etc/nixos.bak.$(date +%Y%m%d-%H%M%S)"
    echo "==> Backing up existing /etc/nixos -> $BACKUP"
    sudo mv /etc/nixos "$BACKUP"
  fi
  echo "==> Creating symlink: /etc/nixos -> $REPO_DIR"
  sudo ln -sfn "$REPO_DIR" /etc/nixos
fi

# 2. Allow root (`sudo nixos-rebuild`) to inspect this user-owned Git repo cleanly.
echo "==> Adding $REPO_DIR to root git safe.directory"
sudo git config --global --add safe.directory "$REPO_DIR"

# 3. Verify Home Manager live-symlink path expectation.
if [[ "$REPO_DIR" != "$HOME/nix-files" ]]; then
  echo "NOTE: home/niri.nix expects this repo at $HOME/nix-files for live Niri hot-reload."
  echo "      Consider moving/cloning to $HOME/nix-files (or updating home/niri.nix)."
fi

case "$MODE" in
  --link-only)
    echo "==> Symlink setup complete. Run:"
    echo "    sudo nixos-rebuild test --flake /etc/nixos#$HOST"
    ;;
  --test)
    echo "==> Running safe test activation (reverts automatically on reboot if anything feels off)..."
    sudo nixos-rebuild test --flake "/etc/nixos#$HOST"
    # Workaround: `sudo nixos-rebuild` creates root-owned flake.lock / .git/objects entries
    # that would otherwise cause Permission denied when running `nh os switch` as your user.
    sudo chown -R "$(id -u):$(id -g)" "$REPO_DIR"
    echo "==> Test succeeded! To make it permanent, run:"
    echo "    ./scripts/bootstrap.sh $HOST --switch"
    echo "    (or: nh os switch)"
    ;;
  --switch)
    echo "==> Switching system to /etc/nixos#$HOST..."
    sudo nixos-rebuild switch --flake "/etc/nixos#$HOST"
    # Keep repo files user-owned for future `nh os switch` runs (see --test comment above).
    sudo chown -R "$(id -u):$(id -g)" "$REPO_DIR"
    ;;
esac
