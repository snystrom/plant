;;; plant.el --- Emacs framework for spec documents -*- lexical-binding: t; -*-

;; Copyright (C) 2026

;; Author: Spencer Nystrom
;; Version: 0.1.0
;; Package-Requires: ((emacs "28.1") (projectile "2.0") (magit-section "4.0.0") (transient "0.5.0"))
;; Keywords: tools, docs
;; URL: https://github.com/snystrom/plant

;; This file is not part of GNU Emacs.

;;; Commentary:

;; plant is an Emacs framework for authoring, organizing, and sharing spec
;; documents.  It provides a workspace system for managing collections of
;; documents, a structured annotation system for human feedback on code and
;; specs, and a modular format backend so users can work in org-mode,
;; markdown, or any supported format.
;;
;; See ARCHITECTURE.md for full design documentation.

;;; Code:

(require 'cl-lib)

;;;; Customization

(defgroup plant nil
  "Framework for authoring and organizing spec documents."
  :group 'tools
  :prefix "plant-")

(defgroup plant-workspace nil
  "Workspace management for plant."
  :group 'plant
  :prefix "plant-workspace-")

(defgroup plant-format nil
  "Format backend configuration for plant."
  :group 'plant
  :prefix "plant-format-")

(defgroup plant-store nil
  "Metadata storage configuration for plant."
  :group 'plant
  :prefix "plant-store-")

(defgroup plant-note nil
  "Structured annotation system for plant."
  :group 'plant
  :prefix "plant-note-")

;;;; User-facing configuration variables

(defcustom plant-workspace-content-dir nil
  "Root directory for unregistered plant workspaces.
This must be set by the user before using plant.  A typical value
would be \"~/plant/\" but plant will not create directories without
explicit user configuration.

Example:
  (setq plant-workspace-content-dir \"~/plant/\")"
  :type '(choice (const :tag "Not configured" nil)
                 (directory :tag "Directory"))
  :group 'plant-workspace)

(defcustom plant-workspace-dir nil
  "Default relative path for plant workspace registration.
Used as the default value when registering a workspace to a project.
For example, setting this to \"specs/\" means `plant-workspace-register'
will default to placing workspaces in a \"specs/\" subdirectory."
  :type '(choice (const :tag "None" nil)
                 (string :tag "Relative path"))
  :group 'plant-workspace)

(defcustom plant-format-default "org"
  "Default document format for plant.
Must correspond to a registered format backend (e.g., \"org\", \"markdown\")."
  :type 'string
  :group 'plant-format)

(defcustom plant-format nil
  "Buffer-local or dir-local format override.
When set, takes precedence over `plant-format-default'.
Set via .dir-locals.el for project or workspace-specific formats."
  :type '(choice (const :tag "Use default" nil)
                 (string :tag "Format name"))
  :group 'plant-format
  :safe #'stringp)

(defcustom plant-store-directory
  (expand-file-name "plant" user-emacs-directory)
  "Directory for plant metadata storage.
Contains the store file that tracks workspaces, registrations,
and other plant internal state."
  :type 'directory
  :group 'plant-store)

(defcustom plant-note-default-keywords
  '(question blocking response todo)
  "List of built-in note keyword symbols.
These are registered automatically when `plant-note' is loaded.
Users can register additional keywords via `plant-note-keyword-register'."
  :type '(repeat symbol)
  :group 'plant-note)

;;;; Validation helpers

(defun plant--require-content-dir ()
  "Return `plant-workspace-content-dir' or signal an error if unset."
  (if plant-workspace-content-dir
      (expand-file-name plant-workspace-content-dir)
    (user-error
     "plant-workspace-content-dir is not configured.  Set it in your Emacs config, e.g.:
  (setq plant-workspace-content-dir \"~/plant/\")")))

;;;; .plant.el config discovery

(defun plant--find-config ()
  "Find the nearest .plant.el by walking up from `default-directory'.
Returns (DIR . PLIST) where DIR is the directory containing .plant.el,
or nil if not found."
  (when-let* ((dir (locate-dominating-file default-directory ".plant.el")))
    (let ((file (expand-file-name ".plant.el" dir)))
      (condition-case nil
          (cons (file-name-as-directory dir)
                (with-temp-buffer
                  (insert-file-contents file)
                  (goto-char (point-min))
                  (read (current-buffer))))
        (error nil)))))

(defun plant--write-config (dir plist)
  "Write PLIST to .plant.el in DIR."
  (let ((file (expand-file-name ".plant.el" dir)))
    (with-temp-file file
      (let ((print-level nil)
            (print-length nil))
        (insert ";;; .plant.el — plant workspace marker (auto-generated)\n")
        (pp plist (current-buffer))))))

(defun plant-workspace--resolve-dir ()
  "Resolve the plant workspace directory to an absolute path.
Finds the nearest .plant.el and resolves :workspace-dir relative to it."
  (when-let* ((config (plant--find-config))
              (base-dir (car config))
              (ws-dir (plist-get (cdr config) :workspace-dir)))
    (expand-file-name ws-dir base-dir)))

;;;; Minor mode
;;
;; Loading plant.el installs `plant-mode--maybe-activate' on
;; `find-file-hook' so plant-mode auto-activates in buffers
;; under a directory with a .plant.el ancestor.

(defvar plant-mode-map (make-sparse-keymap)
  "Keymap for `plant-mode'.  Empty by default — users define their own bindings.

Example configuration:
  (define-key plant-mode-map (kbd \"C-c p n\") #\\='plant-note-insert)
  (define-key plant-mode-map (kbd \"C-c p c\") #\\='plant-note-crossref)
  (define-key plant-mode-map (kbd \"C-c p C\") #\\='plant-note-crossref-source)
  (define-key plant-mode-map (kbd \"C-c p t\") #\\='plant-note-target-set-dwim)
  (define-key plant-mode-map (kbd \"C-c p f\") #\\='plant-workspace-find-file)
  (define-key plant-mode-map (kbd \"C-c p l\") #\\='plant-workspace-list)")

(defun plant-mode--lighter ()
  "Compute the modeline lighter for `plant-mode'.
Returns a string like \" Plant:workspace-name\" or \" Plant\" if
the workspace name cannot be determined."
  (let* ((ws-dir (plant-workspace--resolve-dir))
         (name (when ws-dir
                 (file-name-nondirectory (directory-file-name ws-dir)))))
    (if (and name (not (string-empty-p name)))
        (format " Plant:%s" name)
      " Plant")))

;;;###autoload
(define-minor-mode plant-mode
  "Minor mode for buffers in a plant workspace.
Provides a keymap (empty by default, user-configured) and a
modeline indicator showing the active workspace name.

This mode auto-activates in buffers under a directory with a
.plant.el ancestor."
  :lighter (:eval (plant-mode--lighter))
  :keymap plant-mode-map)

(defun plant-mode--maybe-activate ()
  "Activate `plant-mode' if a .plant.el ancestor is found."
  (when (and (not plant-mode)
             (buffer-file-name)
             (plant--find-config))
    (plant-mode 1)))

;; Auto-activate when opening files under a .plant.el ancestor
(add-hook 'find-file-hook #'plant-mode--maybe-activate)

;; Provide plant before requiring submodules to break circular requires
;; (submodules do (require 'plant) at their top).
(provide 'plant)

;;;; Load submodules
(require 'plant-store)
(require 'plant-format)
(require 'plant-format-org)
(require 'plant-format-markdown)
(require 'plant-workspace)
(require 'plant-note)
;; Buffer and transient modules require magit-section and transient.
;; Soft-load so the core subsystems work even if these deps aren't installed
;; (e.g., in batch test environments without package-initialize).
(condition-case nil
    (progn
      (require 'plant-buffer)
      (require 'plant-transient))
  (file-missing nil))

;;;###autoload
(defun plant-status ()
  "Open the Plant status buffer.
Creates the buffer if it doesn't exist, loads all workspaces,
and displays the dashboard.
Requires `magit-section' and `transient' packages."
  (interactive)
  (unless (featurep 'plant-buffer)
    (require 'plant-buffer))
  (let ((buf (get-buffer-create plant-buffer-name)))
    (with-current-buffer buf
      (unless (derived-mode-p 'plant-buffer-mode)
        (plant-buffer-mode))
      (plant-buffer-refresh))
    (pop-to-buffer-same-window buf)))

;;; plant.el ends here
