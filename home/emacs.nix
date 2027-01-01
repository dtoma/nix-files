{
  config,
  pkgs,
  ...
}:

{
  programs.emacs = {
    enable = true;
    # Native Wayland (PGTK) build; resolves to emacs30-pgtk on nixos-26.05.
    package = pkgs.emacs-pgtk;

    # Intentionally omit `extraConfig` so Home Manager doesn't generate a
    # competing `default.el` alongside our live-symlinked `dots/emacs/`.
    extraPackages =
      epkgs: with epkgs; [
        # Tree-sitter grammars bundled into Emacs's treesit-extra-load-path.
        (treesit-grammars.with-grammars (
          p: with p; [
            tree-sitter-bash
            tree-sitter-c
            tree-sitter-cmake
            tree-sitter-cpp
            tree-sitter-css
            tree-sitter-dockerfile
            tree-sitter-go
            tree-sitter-gomod
            tree-sitter-haskell
            tree-sitter-html
            tree-sitter-javascript
            tree-sitter-json
            tree-sitter-markdown
            tree-sitter-markdown-inline
            tree-sitter-nix
            tree-sitter-python
            tree-sitter-rust
            tree-sitter-toml
            tree-sitter-tsx
            tree-sitter-typescript
            tree-sitter-yaml
          ]
        ))

        # Minibuffer completion & navigation
        vertico
        orderless
        marginalia
        consult
        embark
        embark-consult
        wgrep

        # In-buffer completion (GUI child frames + TTY popup fallback)
        corfu
        corfu-terminal
        cape

        # Icons (pairs with FiraCode Nerd Font)
        nerd-icons
        nerd-icons-corfu
        nerd-icons-completion

        # Ergonomics & tooling
        expreg
        avy
        iedit
        vundo
        envrc
        apheleia
        ligature

        # NANO-inspired writing & aesthetics (actively maintained)
        spacious-padding
        olivetti
        mixed-pitch
        jinx
        org-modern

        # Language modes not built into Emacs 30
        nix-ts-mode
        haskell-ts-mode
        markdown-mode
      ];
  };

  services.emacs = {
    enable = true;
    defaultEditor = true;
    client.enable = true;
    # Start after graphical-session.target so WAYLAND_DISPLAY and XMODIFIERS
    # are inherited by the daemon for native Wayland frames and Fcitx5.
    startWithUserSession = "graphical";
  };

  # Symlink Emacs config directly to the Git checkout (matching home/niri.nix)
  # so Elisp edits take effect immediately without rebuilding NixOS.
  # Also expose UK/US Hunspell dicts under Enchant 2's user dict directory so
  # `jinx` always finds them, including inside systemd --user emacs.service.
  xdg.configFile = {
    "emacs/early-init.el".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nix-files/dots/emacs/early-init.el";
    "emacs/init.el".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nix-files/dots/emacs/init.el";

    "enchant/hunspell/en_GB.dic".source = "${pkgs.hunspellDicts.en_GB-ise}/share/hunspell/en_GB.dic";
    "enchant/hunspell/en_GB.aff".source = "${pkgs.hunspellDicts.en_GB-ise}/share/hunspell/en_GB.aff";
    "enchant/hunspell/en_US.dic".source = "${pkgs.hunspellDicts.en_US}/share/hunspell/en_US.dic";
    "enchant/hunspell/en_US.aff".source = "${pkgs.hunspellDicts.en_US}/share/hunspell/en_US.aff";
  };

  # Global baseline LSP servers, formatters, writing tools, and search tools.
  # Project flakes/direnv environments automatically override these via envrc.
  home.packages = with pkgs; [
    # C / C++
    clang-tools

    # Python
    basedpyright
    ruff

    # Rust
    rust-analyzer
    rustfmt

    # Haskell (single default GHC version to avoid multi-GHC closure bloat;
    # use project devShells + envrc for version-specific GHC/HLS)
    haskellPackages.haskell-language-server
    ormolu

    # Nix
    nil
    nixfmt

    # Go
    gopls
    gofumpt

    # Web / TypeScript / JavaScript
    typescript
    typescript-language-server
    vscode-langservers-extracted
    prettier

    # Shell / Config formats
    bash-language-server
    shfmt
    yaml-language-server
    taplo

    # Prose writing (offline grammar LSP, export, UK/US spell dictionaries)
    harper
    pandoc
    hunspellDicts.en_GB-ise
    hunspellDicts.en_US

    # Search (`ripgrep` is already installed in modules/nixos/common.nix)
    fd
  ];
}
