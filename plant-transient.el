;;; plant-transient.el --- Transient menus for plant -*- lexical-binding: t; -*-

;; Copyright (C) 2026

;;; Commentary:

;; Transient dispatch menus for the plant status buffer.

;;; Code:

(require 'transient)

(declare-function plant-buffer-refresh "plant-buffer" ())
(declare-function plant-buffer-create-workspace "plant-buffer" (name))
(declare-function plant-buffer-create-file-at-point "plant-buffer" (name))
(declare-function plant-buffer-workspace-delete-at-point "plant-buffer" ())
(declare-function plant-buffer-workspace-register-at-point "plant-buffer" ())
(declare-function plant-buffer-workspace-unregister-at-point "plant-buffer" ())

;;;###autoload (autoload 'plant-dispatch "plant-transient" nil t)
(transient-define-prefix plant-dispatch ()
  "Plant dispatch menu."
  ["Workspace"
   ("c" "Create workspace"     plant-buffer-create-workspace)
   ("r" "Register workspace"   plant-buffer-workspace-register-at-point)
   ("u" "Unregister workspace" plant-buffer-workspace-unregister-at-point)
   ("d" "Delete workspace"     plant-buffer-workspace-delete-at-point)]
  ["File"
   ("a" "Add file to workspace" plant-buffer-create-file-at-point)]
  ["Buffer"
   ("g" "Refresh"              plant-buffer-refresh)
   ("q" "Quit"                 transient-quit-one)])

(provide 'plant-transient)
;;; plant-transient.el ends here
