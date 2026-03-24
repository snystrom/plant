;;; plant.el --- Emacs framework for spec documents -*- lexical-binding: t; -*-

;; Copyright (C) 2026

;; Author: Spencer Nystrom
;; Version: 0.1.0
;; Package-Requires: ((emacs "28.1") (projectile "2.0"))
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
  "Active plant workspace path, relative to the project root.
Set via .dir-locals.el for project-specific workspaces.
When set, `plant-mode' auto-activates in buffers under this project."
  :type '(choice (const :tag "None" nil)
                 (string :tag "Relative path"))
  :group 'plant-workspace
  :safe #'stringp)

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

(provide 'plant)
;;; plant.el ends here
