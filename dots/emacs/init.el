;;; init.el --- Slim, fast, modern Emacs 30 config -*- lexical-binding: t; -*-

;;; Commentary:
;; Modern vanilla Emacs 30 setup using built-in Tree-sitter, Eglot, Flymake,
;; and which-key, paired with Vertico/Orderless/Marginalia/Consult/Embark,
;; Corfu/Cape, Apheleia, and envrc.  Packages and grammars are supplied by Nix
;; (see home/emacs.nix).

;;; Code:

(require 'use-package)

;;;; Performance & Clean State Directory

;; Larger IPC buffer makes LSP (eglot) responses noticeably snappier.
(setq read-process-output-max (* 4 1024 1024)
      process-adaptive-read-buffering nil)

;; Keep ~/.config/emacs/ clean by storing backups, history, and state under
;; ~/.local/state/emacs/.
(defconst my/state-dir (expand-file-name "emacs/" (or (getenv "XDG_STATE_HOME") "~/.local/state")))
(defconst my/backup-dir (expand-file-name "backups/" my/state-dir))
(defconst my/autosave-dir (expand-file-name "autosaves/" my/state-dir))
(dolist (dir (list my/state-dir my/backup-dir my/autosave-dir))
  (make-directory dir t))

(setq custom-file (expand-file-name "custom.el" my/state-dir)
      backup-directory-alist `(("." . ,my/backup-dir))
      auto-save-file-name-transforms `((".*" ,my/autosave-dir t))
      auto-save-list-file-prefix (expand-file-name "autosave-" my/autosave-dir)
      recentf-save-file (expand-file-name "recentf" my/state-dir)
      savehist-file (expand-file-name "history" my/state-dir)
      save-place-file (expand-file-name "places" my/state-dir)
      project-list-file (expand-file-name "projects" my/state-dir)
      create-lockfiles nil
      version-control t
      kept-new-versions 6
      kept-old-versions 2
      delete-old-versions t)

;;;; Emacs 30 Core Defaults

(setq standard-indent 2
      indent-tabs-mode nil
      tab-width 4
      require-final-newline t
      use-short-answers t
      ring-bell-function #'ignore
      sentence-end-double-space nil
      scroll-conservatively 101
      scroll-margin 3
      tab-always-indent 'complete
      truncate-lines nil)

(global-auto-revert-mode 1)
(savehist-mode 1)
(recentf-mode 1)
(save-place-mode 1)
(electric-pair-mode 1)
(delete-selection-mode 1)
(pixel-scroll-precision-mode 1)
(repeat-mode 1)
(column-number-mode 1)
(xterm-mouse-mode 1)

(setq show-paren-context-when-offscreen 'overlay)
(show-paren-mode 1)

;; Line numbers and subtle current-line highlight in programming buffers.
(add-hook 'prog-mode-hook #'display-line-numbers-mode)
(add-hook 'prog-mode-hook #'hl-line-mode)

;; Built-in which-key (Emacs 30+).
(use-package which-key
  :init
  (setq which-key-idle-delay 0.4)
  (which-key-mode 1))

;; Faster split-pane switching than `C-x o`.
(global-set-key (kbd "M-o") #'other-window)

;; Recognize common project roots even before `git init` or inside monorepos.
(use-package project
  :init
  (setq project-vc-extra-root-markers
        '("flake.nix" "Cargo.toml" "pyproject.toml" "cabal.project" "CMakeLists.txt" "go.mod")))

;; Render ANSI colors in *compilation* buffers and stop at the first error.
(use-package compile
  :init
  (setq compilation-scroll-output 'first-error)
  :config
  (require 'ansi-color)
  (add-hook 'compilation-filter-hook #'ansi-color-compilation-filter))

;; Dynamic Wayland clipboard bridge for TTY (`emacsclient -nw`) frames.
;; Checks `(display-graphic-p)` at call time so GUI frames in the same daemon
;; keep using native PGTK clipboard integration untouched.
(defvar my/wl-copy-process nil)

(defun my/clipboard-cut (text)
  "Copy TEXT via wl-copy on Wayland TTY frames, else native GUI clipboard."
  (if (and (not (display-graphic-p))
           (getenv "WAYLAND_DISPLAY")
           (executable-find "wl-copy"))
      (let ((process-connection-type nil))
        (setq my/wl-copy-process
              (start-process "wl-copy" nil "wl-copy" "-f" "-n"))
        (process-send-string my/wl-copy-process text)
        (process-send-eof my/wl-copy-process))
    (gui-select-text text)))

(defun my/clipboard-paste ()
  "Paste via wl-paste on Wayland TTY frames, else native GUI clipboard."
  (if (and (not (display-graphic-p))
           (getenv "WAYLAND_DISPLAY")
           (executable-find "wl-paste"))
      (let ((out (shell-command-to-string "wl-paste -n 2>/dev/null")))
        (if (or (string-empty-p out)
                (and my/wl-copy-process
                     (process-live-p my/wl-copy-process)))
            nil
          out))
    (gui-selection-value)))

(defun my/setup-wayland-tty-clipboard ()
  "Enable Wayland clipboard bridge when running in a TTY frame."
  (when (and (not (display-graphic-p))
             (getenv "WAYLAND_DISPLAY")
             (executable-find "wl-copy"))
    (setq interprogram-cut-function #'my/clipboard-cut
          interprogram-paste-function #'my/clipboard-paste)))

(add-hook 'tty-setup-hook #'my/setup-wayland-tty-clipboard)
(my/setup-wayland-tty-clipboard)

;;;; Theme, Typography & Layout (NANO-inspired)

(setq modus-themes-mixed-fonts t
      modus-themes-italic-constructs t
      modus-themes-bold-constructs t
      modus-themes-headings
      '((1 . (variable-pitch semibold 1.45 overline))
        (2 . (variable-pitch semibold 1.25))
        (3 . (variable-pitch medium 1.12))
        (t . (variable-pitch 1.05))))

(set-face-attribute 'fixed-pitch nil :family "FiraCode Nerd Font" :height 110)
(set-face-attribute 'variable-pitch nil :family "IBM Plex Serif" :height 125)

(load-theme 'modus-vivendi-tinted t)

(defun my/toggle-theme ()
  "Toggle between dark (modus-vivendi-tinted) and warm paper light (modus-operandi-tinted)."
  (interactive)
  (let ((next (if (memq 'modus-vivendi-tinted custom-enabled-themes)
                  'modus-operandi-tinted
                'modus-vivendi-tinted)))
    (mapc #'disable-theme custom-enabled-themes)
    (load-theme next t)
    (message "Theme: %s" next)))

(global-set-key (kbd "C-c t") #'my/toggle-theme)

;; NANO-style subtle wrap/truncation markers and cleaner underline placement.
(setq x-underline-at-descent-line t)
(require 'disp-table)
(unless standard-display-table
  (setq standard-display-table (make-display-table)))
(set-display-table-slot standard-display-table 'truncation (make-glyph-code ?…))
(set-display-table-slot standard-display-table 'wrap (make-glyph-code ?↩))

(use-package spacious-padding
  :init
  (setq spacious-padding-widths
        '(:internal-border-width 16
          :header-line-width 4
          :mode-line-width 4
          :right-divider-width 20
          :scroll-bar-width 0
          :fringe-width 8))
  (spacious-padding-mode 1))

(use-package ligature
  :config
  (ligature-set-ligatures
   'prog-mode
   '("www" "**" "***" "**/" "*>" "*/" "\\\\" "\\\\\\"
     "{-" "[]" "::" ":::" ":=" "!!" "!=" "!==" "-}"
     "--" "---" "-->" "->" "->>" "-<" "-<<" "-~"
     "#{" "#[" "##" "###" "####" "#(" "#?" "#_" "#_("
     ".-" ".=" ".." "..<" "..." "?=" "??" ";;" "/*"
     "/**" "/=" "/==" "/>" "//" "///" "&&" "||" "||="
     "|=" "|>" "^=" "$>" "++" "+++" "+>" "=:=" "=="
     "===" "==>" "=>" "=>>" "<=" "=<<" "=/=" ">-" ">="
     ">=>" ">>" ">>-" ">>=" ">>>" "<*" "<*>" "<|" "<|>"
     "<$" "<$>" "<!--" "<-" "<--" "<->" "<+" "<+>" "<="
     "<==" "<=>" "<=<" "<>" "<<" "<<-" "<<=" "<<<" "<~"
     "<~~" "</" "</>" "~@" "~-" "~=" "~>" "~~" "~~>" "%%"))
  (global-ligature-mode t))

;;;; Minibuffer Completion & Navigation

(use-package vertico
  :init
  (setq vertico-cycle t)
  (vertico-mode 1))

(use-package vertico-directory
  :after vertico
  :bind (:map vertico-map
              ("RET" . vertico-directory-enter)
              ("DEL" . vertico-directory-delete-char)
              ("M-DEL" . vertico-directory-delete-word))
  :hook (rfn-eshadow-update-overlay . vertico-directory-tidy))

(use-package orderless
  :init
  (setq completion-styles '(orderless basic)
        completion-category-defaults nil
        completion-category-overrides
        '((file (styles basic partial-completion))
          (eglot (styles orderless))
          (eglot-capf (styles orderless)))))

(use-package marginalia
  :init
  (marginalia-mode 1))

(use-package nerd-icons)

(use-package nerd-icons-completion
  :after (marginalia nerd-icons)
  :hook (marginalia-mode . nerd-icons-completion-marginalia-setup)
  :init
  (nerd-icons-completion-mode 1))

(use-package consult
  :bind (("C-x b" . consult-buffer)
         ("C-x p b" . consult-project-buffer)
         ("M-y" . consult-yank-pop)
         ("M-g g" . consult-goto-line)
         ("M-g M-g" . consult-goto-line)
         ("M-g i" . consult-imenu)
         ("M-g o" . consult-outline)
         ("M-s r" . consult-ripgrep)
         ("M-s f" . consult-fd)
         ("M-s l" . consult-line))
  :init
  (setq xref-show-xrefs-function #'consult-xref
        xref-show-definitions-function #'consult-xref))

(use-package embark
  :bind (("C-." . embark-act)
         ("C-;" . embark-dwim)
         ("C-h B" . embark-bindings)))

(use-package embark-consult
  :after (embark consult)
  :hook (embark-collect-mode . consult-preview-at-point-mode))

(use-package wgrep
  :commands wgrep-change-to-wgrep-mode)

;;;; In-Buffer Completion

(use-package corfu
  :init
  (setq corfu-auto t
        corfu-auto-delay 0.15
        corfu-auto-prefix 2
        corfu-cycle t
        corfu-preselect 'prompt
        corfu-quit-no-match 'separator
        corfu-popupinfo-delay '(0.4 . 0.2))
  (global-corfu-mode 1)
  (corfu-popupinfo-mode 1)
  (corfu-history-mode 1))

;; Uses terminal popups only in non-graphic frames; GUI frames keep native child frames.
(use-package corfu-terminal
  :after corfu
  :init
  (corfu-terminal-mode +1))

(use-package nerd-icons-corfu
  :after (corfu nerd-icons)
  :config
  (add-to-list 'corfu-margin-formatters #'nerd-icons-corfu-formatter))

(use-package cape
  :init
  (add-hook 'completion-at-point-functions #'cape-file)
  (add-hook 'completion-at-point-functions #'cape-dabbrev))

;;;; Tree-sitter & Language Modes

(setq treesit-font-lock-level 4)

(setq major-mode-remap-alist
      '((c-mode . c-ts-mode)
        (c++-mode . c++-ts-mode)
        (c-or-c++-mode . c-or-c++-ts-mode)
        (python-mode . python-ts-mode)
        (sh-mode . bash-ts-mode)
        (bash-mode . bash-ts-mode)
        (js-mode . js-ts-mode)
        (javascript-mode . js-ts-mode)
        (js-json-mode . json-ts-mode)
        (css-mode . css-ts-mode)
        (conf-toml-mode . toml-ts-mode)
        (yaml-mode . yaml-ts-mode)))

(dolist (entry '(("\\.rs\\'" . rust-ts-mode)
                 ("\\.go\\'" . go-ts-mode)
                 ("/go\\.mod\\'" . go-mod-ts-mode)
                 ("\\.ts\\'" . typescript-ts-mode)
                 ("\\.tsx\\'" . tsx-ts-mode)
                 ("\\.ya?ml\\'" . yaml-ts-mode)
                 ("\\.toml\\'" . toml-ts-mode)
                 ("\\.json\\'" . json-ts-mode)
                 ("CMakeLists\\.txt\\'" . cmake-ts-mode)
                 ("\\.cmake\\'" . cmake-ts-mode)
                 ("\\(?:Dockerfile\\(?:\\..*\\)?\\|\\.dockerfile\\)\\'" . dockerfile-ts-mode)))
  (add-to-list 'auto-mode-alist entry))

(use-package nix-ts-mode
  :mode "\\.nix\\'")

(use-package haskell-ts-mode
  :mode "\\.hs\\'")

(use-package markdown-mode
  :mode (("\\.md\\'" . markdown-mode)
         ("\\.markdown\\'" . markdown-mode))
  :init
  (setq markdown-fontify-code-blocks-natively t))

;;;; LSP (Eglot) & Diagnostics (Flymake)

(use-package eglot
  :hook ((c-ts-mode . eglot-ensure)
         (c++-ts-mode . eglot-ensure)
         (python-ts-mode . eglot-ensure)
         (rust-ts-mode . eglot-ensure)
         (haskell-ts-mode . eglot-ensure)
         (nix-ts-mode . eglot-ensure)
         (go-ts-mode . eglot-ensure)
         (typescript-ts-mode . eglot-ensure)
         (tsx-ts-mode . eglot-ensure)
         (js-ts-mode . eglot-ensure)
         (bash-ts-mode . eglot-ensure)
         (yaml-ts-mode . eglot-ensure)
         (toml-ts-mode . eglot-ensure)
         (json-ts-mode . eglot-ensure)
         (css-ts-mode . eglot-ensure)
         (html-ts-mode . eglot-ensure))
  :bind (:map eglot-mode-map
              ("C-c l a" . eglot-code-actions)
              ("C-c l r" . eglot-rename)
              ("C-c l f" . eglot-format)
              ("C-c l d" . eldoc)
              ("C-c l i" . eglot-inlay-hints-mode)
              ("C-c l o" . eglot-code-action-organize-imports)
              ("C-c l R" . eglot-reconnect))
  :init
  (setq eglot-autoshutdown t
        eglot-sync-connect nil
        eglot-extend-to-xref t
        eglot-events-buffer-config '(:size 0 :format full)
        ;; Let Apheleia handle formatting cleanly without fighting LSP on-type edits.
        eglot-ignored-server-capabilities '(:documentOnTypeFormattingProvider))
  :config
  (dolist (server
           '(((c-ts-mode c++-ts-mode c-mode c++-mode)
              . ("clangd"
                 "--background-index"
                 "--clang-tidy"
                 "--completion-style=detailed"
                 "--header-insertion=iwyu"))
             ((python-ts-mode python-mode)
              . ("basedpyright-langserver" "--stdio"))
             ((rust-ts-mode rust-mode)
              . ("rust-analyzer"))
             ((haskell-ts-mode haskell-mode)
              . ("haskell-language-server-wrapper" "--lsp"))
             ((nix-ts-mode nix-mode)
              . ("nil"))
             ((go-ts-mode go-mode)
              . ("gopls"))
             ((typescript-ts-mode tsx-ts-mode js-ts-mode js-mode)
              . ("typescript-language-server" "--stdio"))
             ((bash-ts-mode sh-mode)
              . ("bash-language-server" "start"))
             ((yaml-ts-mode yaml-mode)
              . ("yaml-language-server" "--stdio"))
             ((toml-ts-mode conf-toml-mode)
              . ("taplo" "lsp" "stdio"))
             ((json-ts-mode js-json-mode)
              . ("vscode-json-language-server" "--stdio"))
             ((css-ts-mode css-mode)
              . ("vscode-css-language-server" "--stdio"))
             ((html-ts-mode html-mode mhtml-mode)
              . ("vscode-html-language-server" "--stdio"))
             ((markdown-mode org-mode text-mode)
              . ("harper-ls" "--stdio"))))
    (add-to-list 'eglot-server-programs server))

  (setq-default eglot-workspace-configuration
                '(:rust-analyzer (:check (:command "clippy"))
                  :nil (:formatting (:command ["nixfmt"])))))

(use-package flymake
  :bind (:map flymake-mode-map
              ("C-c ! n" . flymake-goto-next-error)
              ("C-c ! p" . flymake-goto-prev-error)
              ("C-c ! l" . consult-flymake)))

;;;; Async Format-on-Save (Apheleia)

(use-package apheleia
  :init
  (apheleia-global-mode +1)
  :config
  (dolist (formatter
           '((ruff . ("ruff" "format" "--stdin-filename" filepath "-"))
             (nixfmt . ("nixfmt"))
             (ormolu . ("ormolu" "--stdin-input-file" filepath))
             (gofumpt . ("gofumpt"))
             (shfmt . ("shfmt" "-i" "2" "-ci"))
             (taplo . ("taplo" "fmt" "-"))))
    (setf (alist-get (car formatter) apheleia-formatters) (cdr formatter)))

  (dolist (mapping
           '((c-ts-mode . clang-format)
             (c++-ts-mode . clang-format)
             (python-ts-mode . ruff)
             (rust-ts-mode . rustfmt)
             (haskell-ts-mode . ormolu)
             (nix-ts-mode . nixfmt)
             (go-ts-mode . gofumpt)
             (typescript-ts-mode . prettier)
             (tsx-ts-mode . prettier)
             (js-ts-mode . prettier)
             (json-ts-mode . prettier)
             (yaml-ts-mode . prettier)
             (css-ts-mode . prettier)
             (html-ts-mode . prettier)
             (markdown-mode . prettier)
             (bash-ts-mode . shfmt)
             (toml-ts-mode . taplo)))
    (setf (alist-get (car mapping) apheleia-mode-alist) (cdr mapping))))

;;;; Org & Editing

(use-package org
  :init
  (setq org-startup-indented t
        org-hide-emphasis-markers t
        org-pretty-entities t
        org-ellipsis " …"
        org-hidden-keywords '(title author date subtitle)
        org-src-fontify-natively t
        org-src-tab-acts-natively t
        org-edit-src-content-indentation 0))

(use-package expreg
  :bind (("C-=" . expreg-expand)
         ("C--" . expreg-contract)))

(use-package iedit
  :init
  ;; Prevent iedit from overriding `C-;` (`embark-dwim`).
  (setq iedit-toggle-key-default nil)
  :bind ("C-c i" . iedit-mode))

(use-package avy
  :bind ("M-j" . avy-goto-char-timer)
  :init
  (setq avy-timeout-seconds 0.35
        avy-all-windows t)
  :config
  (defun my/avy-action-embark (pt)
    "Run `embark-act' at PT and return to the original window/position."
    (unwind-protect
        (save-excursion
          (goto-char pt)
          (embark-act))
      (select-window
       (cdr (ring-ref avy-ring 0))))
    t)
  (setf (alist-get ?o avy-dispatch-alist) #'my/avy-action-embark))

(use-package vundo
  :bind ("C-x u" . vundo)
  :config
  (setq vundo-glyph-alist vundo-unicode-symbols))

;;;; Prose Writing (NANO-inspired)

(use-package org-modern
  :hook (org-mode . org-modern-mode)
  :init
  (setq org-modern-star 'replace
        org-modern-table t
        org-modern-block-fringe nil))

(use-package olivetti
  :commands olivetti-mode
  :init
  (setq olivetti-body-width 76
        olivetti-minimum-body-width 60))

(use-package mixed-pitch
  :commands mixed-pitch-mode
  :init
  (setq mixed-pitch-set-height t))

(use-package jinx
  :commands jinx-mode
  :bind (("M-$" . jinx-correct)
         ("C-M-$" . jinx-languages))
  :init
  (setq jinx-languages "en_GB en_US"))

;; Lightweight NANO-style document header-line (cached word count updated only on
;; mode entry, save, and idle time so typing stays zero-lag).
(defvar-local my/writing-word-count 0)
(defvar-local my/writing--saved-mode-line nil)
(defvar-local my/writing--saved-header-line nil)
(defvar-local my/writing--saved-line-spacing nil)
(defvar my/writing--wc-timer nil)

(defun my/writing-update-word-count ()
  "Refresh cached word count for the current buffer if `my/writing-mode' is active."
  (when (bound-and-true-p my/writing-mode)
    (let ((count (count-words (point-min) (point-max))))
      (unless (= count my/writing-word-count)
        (setq my/writing-word-count count)
        (force-mode-line-update)))))

(defun my/writing--format-count (n)
  "Format integer N with thousands separators (e.g., 1240 -> \"1,240\")."
  (let ((s (number-to-string n)))
    (while (string-match "\\([0-9]+\\)\\([0-9]\\{3\\}\\)" s)
      (setq s (replace-match "\\1,\\2" t nil s)))
    s))

(defun my/writing-header-line ()
  "Return a minimal, NANO-inspired document header-line string."
  (let* ((status (cond (buffer-read-only "RO")
                       ((buffer-modified-p) "MOD")
                       (t "RW")))
         (status-face (cond (buffer-read-only 'shadow)
                            ((buffer-modified-p) 'warning)
                            (t 'success)))
         (left (concat " "
                       (propertize status 'face status-face)
                       "  "
                       (propertize (buffer-name) 'face 'bold)))
         (pos (format-mode-line "%p"))
         (right (format "%s words  %s "
                        (my/writing--format-count my/writing-word-count)
                        pos))
         (pad (propertize " " 'display `(space :align-to (- right ,(length right))))))
    (concat left pad (propertize right 'face 'shadow))))

(unless my/writing--wc-timer
  (setq my/writing--wc-timer
        (run-with-idle-timer 1.0 t #'my/writing-update-word-count)))

(define-minor-mode my/writing-mode
  "Distraction-free, NANO-inspired minor mode for writing prose."
  :init-value nil
  :lighter " Write"
  (if my/writing-mode
      (progn
        (setq my/writing--saved-mode-line mode-line-format
              my/writing--saved-header-line header-line-format
              my/writing--saved-line-spacing line-spacing)
        (olivetti-mode 1)
        (visual-line-mode 1)
        (when (fboundp 'visual-wrap-prefix-mode)
          (visual-wrap-prefix-mode 1))
        (jinx-mode 1)
        (electric-quote-local-mode 1)
        (when (display-graphic-p)
          (mixed-pitch-mode 1)
          (setq-local line-spacing 0.22))
        (when (bound-and-true-p display-line-numbers-mode)
          (display-line-numbers-mode -1))
        (when (bound-and-true-p hl-line-mode)
          (hl-line-mode -1))
        (setq-local header-line-format '(:eval (my/writing-header-line)))
        (setq-local mode-line-format nil)
        (my/writing-update-word-count)
        (add-hook 'after-save-hook #'my/writing-update-word-count nil t)
        (when (and buffer-file-name
                   (derived-mode-p 'markdown-mode 'org-mode 'text-mode)
                   (executable-find "harper-ls"))
          (eglot-ensure)))
    (olivetti-mode -1)
    (when (bound-and-true-p mixed-pitch-mode)
      (mixed-pitch-mode -1))
    (visual-line-mode -1)
    (when (fboundp 'visual-wrap-prefix-mode)
      (visual-wrap-prefix-mode -1))
    (when (bound-and-true-p jinx-mode)
      (jinx-mode -1))
    (electric-quote-local-mode -1)
    (remove-hook 'after-save-hook #'my/writing-update-word-count t)
    (setq-local mode-line-format my/writing--saved-mode-line
                header-line-format my/writing--saved-header-line
                line-spacing my/writing--saved-line-spacing)))

(add-hook 'org-mode-hook #'my/writing-mode)
(add-hook 'markdown-mode-hook #'my/writing-mode)

(defun my/pandoc-export (format)
  "Export the current file asynchronously via Pandoc to FORMAT."
  (interactive
   (list (completing-read "Export format: " '("pdf" "docx" "epub" "html") nil t)))
  (unless buffer-file-name
    (user-error "Save the buffer to a file before exporting"))
  (when (and (buffer-modified-p) (y-or-n-p "Save buffer before exporting? "))
    (save-buffer))
  (let* ((src buffer-file-name)
         (out (concat (file-name-sans-extension src) "." format))
         (buf (get-buffer-create "*pandoc-export*")))
    (with-current-buffer buf (erase-buffer))
    (make-process
     :name "pandoc-export"
     :buffer buf
     :command (list "pandoc" src "-o" out)
     :sentinel
     (lambda (proc _event)
       (when (eq (process-status proc) 'exit)
         (if (= (process-exit-status proc) 0)
             (message "Exported: %s" out)
           (message "Pandoc export failed (see *pandoc-export*)")))))))

(defvar my/writing-command-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "w") #'my/writing-mode)
    (define-key map (kbd "t") #'my/toggle-theme)
    (define-key map (kbd "e") #'my/pandoc-export)
    (define-key map (kbd "s") #'jinx-correct)
    map)
  "Prefix keymap for writing commands under `C-c w'.")
(global-set-key (kbd "C-c w") my/writing-command-map)

;;;; Per-Project Direnv (must stay LAST so buffer-local PATH wins before Eglot)

(use-package envrc
  :bind-keymap ("C-c e" . envrc-command-map)
  :init
  (envrc-global-mode +1))

(provide 'init)
;;; init.el ends here
