;;; plant-store.el --- Metadata persistence layer for plant -*- lexical-binding: t; -*-

;; Copyright (C) 2026

;;; Commentary:

;; Abstract persistence layer for plant metadata.  All subsystems access
;; metadata through the store interface, never directly reading/writing
;; the backing storage.
;;
;; The default backend is an elisp file that stores an alist.  The
;; interface is designed so a sqlite or other backend can be swapped in
;; later without changing callers.

;;; Code:

(require 'plant)
(require 'cl-lib)

;;;; Backend registry

(defvar plant-store-backends nil
  "Alist mapping backend symbols to plists of handler functions.
Each backend must provide the following keys:
  :workspace-get    (fn id) → plist or nil
  :workspace-list   (fn) → list of plists
  :workspace-save   (fn workspace-plist)
  :workspace-delete (fn id)
  :get              (fn key) → value
  :put              (fn key value)")

(defcustom plant-store-backend 'elisp
  "Symbol naming the active store backend.
Must match a backend registered via `plant-store-register-backend'."
  :type 'symbol
  :group 'plant-store)

(defconst plant-store--required-keys
  '(:workspace-get :workspace-list :workspace-save :workspace-delete :get :put)
  "Keys that every store backend must provide.")

(defun plant-store-register-backend (name &rest fns)
  "Register store backend NAME with handler functions FNS.
FNS is a plist with keys from `plant-store--required-keys'."
  (let ((missing (cl-remove-if (lambda (key) (plist-member fns key))
                               plant-store--required-keys)))
    (when missing
      (error "plant-store: backend %s is missing required keys: %s" name missing)))
  (setf (alist-get name plant-store-backends) fns))

(defun plant-store--dispatch (key &rest args)
  "Dispatch to the active store backend's handler for KEY with ARGS."
  (let ((backend-fns (alist-get plant-store-backend plant-store-backends)))
    (unless backend-fns
      (error "plant-store: backend `%s' is not registered" plant-store-backend))
    (let ((fn (plist-get backend-fns key)))
      (unless fn
        (error "plant-store: backend `%s' does not provide %s" plant-store-backend key))
      (apply fn args))))

;;;; Public interface

(defun plant-store-workspace-get (id)
  "Return the workspace plist for ID, or nil if not found."
  (plant-store--dispatch :workspace-get id))

(defun plant-store-workspace-list ()
  "Return a list of all workspace plists."
  (plant-store--dispatch :workspace-list))

(defun plant-store-workspace-save (workspace)
  "Persist WORKSPACE plist to the store.
WORKSPACE must have an :id key."
  (unless (plist-get workspace :id)
    (error "plant-store: workspace must have an :id"))
  (plant-store--dispatch :workspace-save workspace))

(defun plant-store-workspace-delete (id)
  "Remove the workspace record with ID from the store."
  (plant-store--dispatch :workspace-delete id))

(defun plant-store-get (key)
  "Return the value associated with KEY in the store."
  (plant-store--dispatch :get key))

(defun plant-store-put (key value)
  "Persist KEY-VALUE pair in the store."
  (plant-store--dispatch :put key value))

;;;; Elisp file backend

(defvar plant-store--elisp-cache nil
  "In-memory cache of the store contents for the elisp backend.
An alist with keys :workspaces (alist of id → plist) and :data (alist of key → value).")

(defun plant-store--elisp-file ()
  "Return the path to the elisp store file."
  (expand-file-name "store.eld" plant-store-directory))

(defun plant-store--ensure-directory ()
  "Create `plant-store-directory' if it does not exist."
  (unless (file-directory-p plant-store-directory)
    (make-directory plant-store-directory t)))

(defun plant-store--elisp-load ()
  "Load the store from disk into the in-memory cache.
If the file does not exist, initialize an empty cache.
If the file is corrupted, warn the user and initialize an empty cache."
  (let ((file (plant-store--elisp-file)))
    (setq plant-store--elisp-cache
          (if (file-exists-p file)
              (condition-case err
                  (with-temp-buffer
                    (insert-file-contents file)
                    (goto-char (point-min))
                    (read (current-buffer)))
                (error
                 (display-warning 'plant-store
                                  (format "Failed to read store file %s: %s\nInitializing empty store."
                                          file (error-message-string err))
                                  :error)
                 (list (list :workspaces) (list :data))))
            (list (list :workspaces) (list :data))))))

(defun plant-store--elisp-save ()
  "Write the in-memory cache to disk."
  (plant-store--ensure-directory)
  (let ((file (plant-store--elisp-file)))
    (with-temp-file file
      (let ((print-level nil)
            (print-length nil))
        (insert ";;; plant store — auto-generated, do not edit manually\n")
        (pp plant-store--elisp-cache (current-buffer))))))

(defun plant-store--elisp-ensure-loaded ()
  "Ensure the store cache is loaded."
  (unless plant-store--elisp-cache
    (plant-store--elisp-load)))

(defun plant-store--elisp-workspaces ()
  "Return the workspaces alist from the cache."
  (plant-store--elisp-ensure-loaded)
  (cdr (assq :workspaces plant-store--elisp-cache)))

(defun plant-store--elisp-data ()
  "Return the data alist from the cache."
  (plant-store--elisp-ensure-loaded)
  (cdr (assq :data plant-store--elisp-cache)))

;; Workspace operations

(defun plant-store--elisp-workspace-get (id)
  "Get workspace plist by ID."
  (cdr (assoc id (plant-store--elisp-workspaces) #'equal)))

(defun plant-store--elisp-workspace-list ()
  "Return all workspace plists."
  (mapcar #'cdr (plant-store--elisp-workspaces)))

(defun plant-store--elisp-workspace-save (workspace)
  "Save WORKSPACE plist.  Overwrites any existing record with the same :id."
  (plant-store--elisp-ensure-loaded)
  (let* ((id (plist-get workspace :id))
         (ws-alist (assq :workspaces plant-store--elisp-cache))
         (existing (assoc id (cdr ws-alist) #'equal)))
    (if existing
        (setcdr existing workspace)
      (setcdr ws-alist (cons (cons id workspace) (cdr ws-alist)))))
  (plant-store--elisp-save))

(defun plant-store--elisp-workspace-delete (id)
  "Delete workspace record with ID."
  (plant-store--elisp-ensure-loaded)
  (let ((ws-alist (assq :workspaces plant-store--elisp-cache)))
    (setcdr ws-alist (cl-remove id (cdr ws-alist) :key #'car :test #'equal)))
  (plant-store--elisp-save))

;; Generic key-value operations

(defun plant-store--elisp-get (key)
  "Get value for KEY."
  (cdr (assoc key (plant-store--elisp-data) #'equal)))

(defun plant-store--elisp-put (key value)
  "Set KEY to VALUE."
  (plant-store--elisp-ensure-loaded)
  (let* ((data-alist (assq :data plant-store--elisp-cache))
         (existing (assoc key (cdr data-alist) #'equal)))
    (if existing
        (setcdr existing value)
      (setcdr data-alist (cons (cons key value) (cdr data-alist)))))
  (plant-store--elisp-save))

;; Register the elisp backend

(plant-store-register-backend 'elisp
  :workspace-get    #'plant-store--elisp-workspace-get
  :workspace-list   #'plant-store--elisp-workspace-list
  :workspace-save   #'plant-store--elisp-workspace-save
  :workspace-delete #'plant-store--elisp-workspace-delete
  :get              #'plant-store--elisp-get
  :put              #'plant-store--elisp-put)

(provide 'plant-store)
;;; plant-store.el ends here
