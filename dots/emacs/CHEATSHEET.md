# Emacs 30 Quick Reference

Printable desk cheat sheet for the NixOS + Home Manager Emacs 30 setup in `dtoma/nix-files`.
Designed to fit cleanly on two printed pages.

---

## Launch, Daemon & Theme

| Key / Command | Action |
| :--- | :--- |
| `em` | Open terminal frame in Ghostty (`emacsclient -nw -a ''`) |
| `emc` | Open native Wayland GUI frame (`emacsclient -c -n -a ''`) |
| `C-c t` / `C-c w t` | Toggle dark (`modus-vivendi-tinted`) ↔ paper light (`modus-operandi-tinted`) |
| `M-x emacs-init-time` | Show Emacs startup time |
| `systemctl --user restart emacs.service` | Restart background Emacs daemon |

> **Mark / Input note:** Fcitx5 Chinese Pinyin is bound to `Alt+Space` (in `modules/nixos/common.nix`), so `C-SPC` (`set-mark-command`) works natively in both GUI and terminal frames. `which-key` pops up automatically after `0.4s`.

---

## Selection & Multi-Edit (The 4 Shapes)

| Shape | Key | Action |
| :--- | :--- | :--- |
| Grow / shrink syntax or prose | `C-=` / `C--` | `expreg-expand` / `expreg-contract` (native tree-sitter + prose) |
| Edit all matches in buffer | `C-c i` | Toggle `iedit-mode` on symbol/region (`C-c i` again exits) |
| Edit matches in current function | `C-u C-c i` | Narrowed `iedit-mode` (`TAB`/`S-TAB` jump, `M-F` function, `M-H` toggle) |
| Jump anywhere visible | `M-j` | `avy-goto-char-timer` (1–3 chars across all windows) |
| Select to anywhere visible | `C-SPC`, then `M-j` | Sets mark, jumps to target label, selects full range |
| Remote action without moving | `M-j` + chars + `o` + label | Run `embark-act` at target and return (`my/avy-action-embark`) |
| Built-in Avy dispatch keys | `m` / `n` / `X` / `t` | Mark / copy / kill-in-place / teleport target (before label) |
| Column / rectangle block | `C-x SPC` | `rectangle-mark-mode` (`C-t` insert/replace column, `C-w` cut) |
| Built-in structural marks | `M-h` / `C-M-h` / `C-M-SPC` / `M-@` | Paragraph / function / balanced expr / word (repeatable) |
| Visual undo tree | `C-x u` | `vundo` (`h`/`j`/`k`/`l` or arrows navigate, `q` accept, `C-g` cancel) |

---

## Navigation, Search & Minibuffer

Vertico + Orderless + Marginalia + Consult + Embark + Wgrep.

| Key | Action |
| :--- | :--- |
| `M-o` | Switch to next split pane (`other-window`) |
| `C-x b` / `C-x p b` | Switch buffer / project buffer (`consult-buffer` / `consult-project-buffer`) |
| `C-x p f` / `C-x p c` | Find project file / compile project (ANSI colors + scroll to first error) |
| `M-s r` | Project-wide ripgrep search (`consult-ripgrep`) |
| `M-s f` | Project-wide filename search (`consult-fd`) |
| `M-s l` | Search lines in current buffer (`consult-line`) |
| `M-g i` / `M-g o` / `M-g g` | Imenu symbols / headings outline / goto line (`M-g M-g` also works) |
| `M-y` | Browse and paste from kill ring (`consult-yank-pop`) |
| `C-.` / `C-;` / `C-h B` | `embark-act` / `embark-dwim` / inspect active bindings |
| `DEL` / `M-DEL` (in Vertico) | Delete char / parent directory segment (`vertico-directory`) |

- **Orderless filtering:** space-separated terms match in any order (`foo bar`), `!term` excludes, `^prefix` anchors start.
- **Project-wide search & replace:** `M-s r` → `C-.` then `E` (`embark-export`) → `C-c C-p` (`wgrep`) → edit directly (or use `C-c i`) → `C-c C-c` to save all files.

---

## LSP, Autocomplete & Formatting

Eglot + Corfu + Cape + Flymake + Apheleia (async format-on-save).

| Key | Action |
| :--- | :--- |
| `TAB` / `C-n` / `C-p` / `RET` | Complete / cycle / accept Corfu candidate (`M-SPC` Orderless separator) |
| `M-h` (in Corfu popup) | Toggle docs popup (auto-shows after `0.4s`) |
| `M-.` / `M-,` / `M-?` | Go to definition / jump back / find references (`xref`) |
| `C-c l a` / `C-c l r` | Code actions / semantic rename across project (`eglot`) |
| `C-c l f` / `C-c l o` | Format buffer / organize imports (`eglot`) |
| `C-c l i` / `C-c l d` / `C-c l R` | Toggle inlay hints / eldoc docs / reconnect LSP server |
| `C-c ! n` / `C-c ! p` / `C-c ! l` | Next error / previous error / list diagnostics (`consult-flymake`) |
| `M-x apheleia-mode` | Toggle async format-on-save for the current buffer |

---

## Prose Writing (`my/writing-mode`)

Auto-enabled in `.org` and `.md` buffers: `olivetti` (76-col centered), `visual-line-mode` + `visual-wrap-prefix-mode`, `IBM Plex Serif` (`mixed-pitch` in GUI), NANO-style top header-line with cached word count, `jinx`, `electric-quote-local-mode`, and `harper-ls` grammar LSP (on saved files).

| Key | Action |
| :--- | :--- |
| `C-c w w` | Toggle distraction-free `my/writing-mode` |
| `C-c w t` / `C-c t` | Toggle dark ↔ warm paper light theme |
| `C-c w s` / `M-$` | Fix spelling at point (`jinx-correct`; `C-u M-$` checks whole buffer) |
| `C-M-$` | Switch active dictionaries (`en_GB en_US`) |
| `C-c l a` | Apply `harper-ls` grammar / style quick-fix |
| `C-c w e` | Export current draft via Pandoc (`pdf` / `docx` / `epub` / `html`; `pdf` uses LaTeX — provide TeXLive globally or via project flake/`envrc`) |

---

## Nix & Direnv (`envrc`)

`envrc` loads **last** in `init.el` so project `flake.nix` / `.envrc` devShells override global baseline LSPs and formatters per buffer.

| Key | Action |
| :--- | :--- |
| `C-c e a` | Allow `.envrc` in current project |
| `C-c e r` | Reload direnv environment (picks up updated flake tools) |
| `C-c e l` | View direnv output log |

- **New project tip:** run `direnv allow` before opening files (or `C-c e a` then `C-c l R` to reconnect Eglot with the flake's LSP).
- **Project roots:** `project.el` recognizes `flake.nix`, `Cargo.toml`, `pyproject.toml`, `cabal.project`, `CMakeLists.txt`, and `go.mod` even before `git init`.

---

## Configured Languages, LSPs & Formatters

| Language | Major Mode | Baseline LSP (`eglot`) | Formatter (`apheleia`) |
| :--- | :--- | :--- | :--- |
| C / C++ | `c-ts-mode` / `c++-ts-mode` | `clangd` | `clang-format` |
| Python | `python-ts-mode` | `basedpyright-langserver` | `ruff` |
| Rust | `rust-ts-mode` | `rust-analyzer` (clippy) | `rustfmt` |
| Haskell | `haskell-ts-mode` | `haskell-language-server-wrapper` | `ormolu` |
| Nix | `nix-ts-mode` | `nil` (`nixfmt`) | `nixfmt` |
| Go | `go-ts-mode` | `gopls` | `gofumpt` |
| TS / TSX / JS | `typescript-ts-mode` / `tsx-ts-mode` / `js-ts-mode` | `typescript-language-server` | `prettier` |
| Bash | `bash-ts-mode` | `bash-language-server` | `shfmt` |
| YAML / TOML | `yaml-ts-mode` / `toml-ts-mode` | `yaml-language-server` / `taplo` | `prettier` / `taplo` |
| JSON / CSS / HTML | `json-ts-mode` / `css-ts-mode` / `html-ts-mode` | `vscode-*-language-server` | `prettier` |
| Markdown / Org | `markdown-mode` / `org-mode` | `harper-ls` (in writing mode) | `prettier` (md) |

---

## Config Map & Printing

| Path | Purpose |
| :--- | :--- |
| `home/emacs.nix` | Emacs 30 PGTK, 21 tree-sitter grammars, Elisp packages, LSPs, formatters, Hunspell dicts |
| `dots/emacs/early-init.el` | GC/handler deferral, disables `package.el`, chrome-free PGTK frame defaults |
| `dots/emacs/init.el` | Live-symlinked config (`~/.config/emacs/init.el` — edit without rebuilding) |
| `~/.local/state/emacs/` | Backups, autosaves, `custom.el`, `recentf`, `history`, `places`, `projects` |

- **To print:** open this file in Emacs and press `C-c w e` → `html` (then print from Firefox) or `pdf`, or print directly from GitHub.
- **After Nix changes:** `cd ~/nix-files && git pull && nh os switch && systemctl --user restart emacs.service`
