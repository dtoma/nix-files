;;; early-init.el --- Early startup tuning -*- lexical-binding: t; -*-

;;; Commentary:
;; Runs before frame creation and init.el.  Keep it minimal so both daemon
;; startup and standalone launches are snappy with zero visual flicker.

;;; Code:

;; Defer garbage collection and file-name handler regexes during startup.
(defvar my/default-file-name-handler-alist file-name-handler-alist)
(setq gc-cons-threshold most-positive-fixnum
      gc-cons-percentage 0.6
      file-name-handler-alist nil)

(add-hook 'emacs-startup-hook
          (lambda ()
            (setq gc-cons-threshold (* 32 1024 1024)
                  gc-cons-percentage 0.1
                  file-name-handler-alist my/default-file-name-handler-alist)))

;; Nix manages all Elisp packages and grammars; skip package.el entirely.
(setq package-enable-at-startup nil
      package-archives nil
      use-package-always-ensure nil)

;; Silence native-comp async warnings popping up over work buffers.
(setq native-comp-async-report-warnings-errors 'silent)

;; Suppress startup noise and avoid costly frame resizing during init.
(setq inhibit-startup-screen t
      inhibit-startup-message t
      inhibit-startup-echo-area-message user-login-name
      initial-scratch-message nil
      frame-inhibit-implied-resize t)

;; Configure GUI frame chrome and font before the first frame maps.
(setq default-frame-alist
      '((menu-bar-lines . 0)
        (tool-bar-lines . 0)
        (vertical-scroll-bars . nil)
        (horizontal-scroll-bars . nil)
        (font . "FiraCode Nerd Font-11")
        (alpha-background . 95)
        (internal-border-width . 8)))

(provide 'early-init)
;;; early-init.el ends here
