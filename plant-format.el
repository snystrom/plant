;;; plant-format.el --- Format backend registry and dispatch for plant -*- lexical-binding: t; -*-

;; Copyright (C) 2026

;;; Commentary:

;; Provides format-specific document creation and rendering.  Each format
;; backend (org, markdown, etc.) registers handler functions via
;; `plant-format-register'.  Dispatch functions resolve the active backend
;; and delegate to the appropriate handler.
;;
;; Users can register custom backends and override individual handlers
;; of existing backends.

;;; Code:

(require 'plant)
(require 'cl-lib)

;;;; Backend registry

(defvar plant-format-backends nil
  "Alist mapping format symbols to plists of handler functions.
Each backend must provide the following keys:
  :create-file      (fn name dir) → file path
  :note-insert      (fn note target-buffer)
  :crossref         (fn file-path start-line end-line) → string
  :crossref-source  (fn file-path start-line end-line source-text) → string
  :keyword-format   (fn keyword-plist) → string")

(defconst plant-format--required-keys
  '(:create-file :note-insert :crossref :crossref-source :keyword-format)
  "Keys that every format backend must provide.")

(defun plant-format-register (name &rest fns)
  "Register format backend NAME with handler functions FNS.
FNS is a plist with keys from `plant-format--required-keys'.
NAME should be a symbol (e.g., \\='org, \\='markdown).

Example:
  (plant-format-register \\='org
    :create-file     #\\='my-org-create-file
    :note-insert     #\\='my-org-note-insert
    :crossref        #\\='my-org-crossref
    :crossref-source #\\='my-org-crossref-source
    :keyword-format  #\\='my-org-keyword-format)"
  (let ((missing (cl-remove-if (lambda (key) (plist-member fns key))
                               plant-format--required-keys)))
    (when missing
      (error "plant-format: backend `%s' is missing required keys: %s" name missing)))
  (setf (alist-get name plant-format-backends) fns))

(defun plant-format-override (name key fn)
  "Override handler KEY in existing backend NAME with FN.
KEY must be one of `plant-format--required-keys'.

Example:
  (plant-format-override \\='org :crossref #\\='my-custom-crossref)"
  (let ((backend-fns (alist-get name plant-format-backends)))
    (unless backend-fns
      (error "plant-format: backend `%s' is not registered" name))
    (unless (memq key plant-format--required-keys)
      (error "plant-format: `%s' is not a valid format handler key" key))
    (setf (alist-get name plant-format-backends)
          (plist-put backend-fns key fn))))

;;;; Backend resolution

(defun plant-format--workspace-format ()
  "Return the format string from the current workspace's store record, or nil.
Requires `plant-store' to be loaded and `plant-workspace-dir' to be set.
Matches the current buffer's workspace by resolving `plant-workspace-dir'
against the project root and comparing to store records."
  (when (and (featurep 'plant-store)
             (bound-and-true-p plant-workspace-dir))
    (when-let* ((project-root (and (fboundp 'projectile-project-root)
                                   (projectile-project-root)))
                (abs-ws-dir (expand-file-name plant-workspace-dir project-root))
                (ws (cl-find-if
                     (lambda (ws)
                       (let ((ws-path (plist-get ws :path)))
                         (and ws-path
                              (file-exists-p ws-path)
                              (file-equal-p ws-path abs-ws-dir))))
                     (plant-store-workspace-list))))
      (plist-get ws :format))))

(defun plant-format--resolve-backend (&optional explicit)
  "Resolve the active format backend symbol.
EXPLICIT overrides all other settings.
Otherwise: buffer-local `plant-format' > workspace store `:format' > `plant-format-default'."
  (let ((name (or explicit
                  (and (bound-and-true-p plant-format) plant-format)
                  (plant-format--workspace-format)
                  plant-format-default)))
    (unless name
      (error "plant-format: no format backend configured"))
    (let ((sym (if (symbolp name) name (intern name))))
      (unless (alist-get sym plant-format-backends)
        (error "plant-format: backend `%s' is not registered" sym))
      sym)))

;;;; Dispatch helpers

(defun plant-format--dispatch (key args &optional backend)
  "Dispatch to the resolved format backend's handler for KEY with ARGS.
Optional BACKEND overrides the resolution logic."
  (let* ((resolved (plant-format--resolve-backend backend))
         (backend-fns (alist-get resolved plant-format-backends))
         (fn (plist-get backend-fns key)))
    (unless fn
      (error "plant-format: backend `%s' does not provide %s" resolved key))
    (apply fn args)))

;;;; Public dispatch functions

(defun plant-format-create-file (name dir &optional backend)
  "Create a new document named NAME in DIR using the format backend.
Returns the file path.  Optional BACKEND overrides resolution."
  (plant-format--dispatch :create-file (list name dir) backend))

(defun plant-format-note-insert (note target-buffer &optional backend)
  "Insert NOTE into TARGET-BUFFER using the format backend.
NOTE is a plist with at least :keyword (a keyword plist).
Optional BACKEND overrides resolution."
  (plant-format--dispatch :note-insert (list note target-buffer) backend))

(defun plant-format-crossref (file-path start-line end-line &optional backend)
  "Return a formatted crossref string for FILE-PATH from START-LINE to END-LINE.
Optional BACKEND overrides resolution."
  (plant-format--dispatch :crossref (list file-path start-line end-line) backend))

(defun plant-format-crossref-source (file-path start-line end-line source-text &optional backend)
  "Return a formatted crossref-with-source string.
FILE-PATH, START-LINE, END-LINE identify the code; SOURCE-TEXT is the content.
Optional BACKEND overrides resolution."
  (plant-format--dispatch :crossref-source (list file-path start-line end-line source-text) backend))

(defun plant-format-keyword-format (keyword-plist &optional backend)
  "Return the formatted keyword string for KEYWORD-PLIST.
KEYWORD-PLIST is a plist with :name, :keyword, and optional :subsection.
Optional BACKEND overrides resolution."
  (plant-format--dispatch :keyword-format (list keyword-plist) backend))

(provide 'plant-format)
;;; plant-format.el ends here
