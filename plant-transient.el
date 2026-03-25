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
(declare-function plant-buffer-workspace-ingest-at-point "plant-buffer" ())
(declare-function plant-buffer-adopt-workspace "plant-buffer" ())
(declare-function plant-buffer-workspace-rename-at-point "plant-buffer" (new-name))

;;;###autoload (autoload 'plant-dispatch "plant-transient" nil t)
(transient-define-prefix plant-dispatch ()
  "Plant dispatch menu."
  ["Workspace"
   ("c" "Create workspace"      plant-buffer-create-workspace)
   ("i" "Import/adopt directory" plant-buffer-adopt-workspace)
   ("R" "Rename workspace"      plant-buffer-workspace-rename-at-point)
   ("r" "Register workspace"    plant-buffer-workspace-register-at-point)
   ("u" "Unregister..."         plant-transient-unregister)
   ("d" "Delete workspace"      plant-buffer-workspace-delete-at-point)]
  ["File"
   ("a" "Add file to workspace" plant-buffer-create-file-at-point)]
  ["Buffer"
   ("g" "Refresh"               plant-buffer-refresh)
   ("q" "Quit"                  transient-quit-one)])

;;;###autoload (autoload 'plant-transient-unregister "plant-transient" nil t)
(transient-define-prefix plant-transient-unregister ()
  "Unregister workspace menu."
  ["Unregister"
   ("u" "Unregister (leave files in place)" plant-buffer-workspace-unregister-at-point)
   ("i" "Ingest (move to content dir)"      plant-buffer-workspace-ingest-at-point)])

(provide 'plant-transient)
;;; plant-transient.el ends here
