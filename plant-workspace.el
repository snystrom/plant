;;; plant-workspace.el --- Workspace lifecycle management for plant -*- lexical-binding: t; -*-

;; Copyright (C) 2026

;;; Commentary:

;; Manages plant workspaces: creation, listing, navigation, registration
;; (moving to/from projects), and spin-out (promoting a subdirectory to
;; its own workspace).

;;; Code:

(require 'plant)
(require 'plant-store)
(require 'plant-format)
(require 'cl-lib)

;;;; Helpers

(defun plant-workspace--slug (name)
  "Derive a workspace slug (id) from NAME.
Downcases and replaces non-alphanumeric characters with hyphens."
  (replace-regexp-in-string
   "^-\\|-$" ""
   (replace-regexp-in-string
    "-+" "-"
    (replace-regexp-in-string
     "[^a-z0-9-]" "-"
     (downcase (string-trim name))))))

(defun plant-workspace--current ()
  "Return the workspace plist for the current buffer's workspace, or nil.
Looks up the workspace by matching `plant-workspace-dir' against
registered workspace paths in the store."
  (when-let* ((ws-dir (bound-and-true-p plant-workspace-dir))
              (project-root (and (fboundp 'projectile-project-root)
                                 (projectile-project-root)))
              (abs-ws-dir (expand-file-name ws-dir project-root)))
    (cl-find-if (lambda (ws)
                  (file-equal-p (plist-get ws :path) abs-ws-dir))
                (plant-store-workspace-list))))

(defun plant-workspace--content-dir-workspaces ()
  "Return a list of workspace directory names in the content directory.
Only returns immediate subdirectories."
  (let ((content-dir (plant--require-content-dir)))
    (when (file-directory-p content-dir)
      (cl-remove-if-not
       (lambda (f)
         (file-directory-p (expand-file-name f content-dir)))
       (directory-files content-dir nil "^[^.]")))))

;;;; Interactive commands

(defun plant-workspace--create (name)
  "Create workspace NAME without visiting the initial file.
Returns the file path.  Use `plant-workspace-create' for interactive
use that also opens the file."
  (let* ((content-dir (plant--require-content-dir))
         (slug (plant-workspace--slug name))
         (ws-dir (expand-file-name slug content-dir)))
    (when (file-exists-p ws-dir)
      (user-error "Workspace directory already exists: %s" ws-dir))
    (make-directory ws-dir t)
    (let ((file (plant-format-create-file slug ws-dir)))
      (plant-store-workspace-save
       (list :id slug
             :name name
             :path ws-dir
             :registered-to nil
             :format nil
             :created (format-time-string "%Y-%m-%d")
             :metadata ()))
      file)))

;;;###autoload
(defun plant-workspace-create (name)
  "Create a new plant workspace named NAME and open the initial file.
Creates a directory under `plant-workspace-content-dir', generates
an initial document using the format backend, saves a record to the
store, and opens the new file."
  (interactive "sWorkspace name: ")
  (find-file (plant-workspace--create name)))

;;;###autoload
(defun plant-workspace-list ()
  "List all known plant workspaces.
Prompts with `completing-read' and opens the selected workspace directory."
  (interactive)
  (let ((workspaces (plant-store-workspace-list)))
    (unless workspaces
      (user-error "No plant workspaces found"))
    (let* ((candidates
            (mapcar (lambda (ws)
                      (let ((name (plist-get ws :name))
                            (id (plist-get ws :id))
                            (reg (plist-get ws :registered-to)))
                        (cons (format "%s%s"
                                      name
                                      (if reg
                                          (format " [registered: %s]" reg)
                                        ""))
                              id)))
                    workspaces))
           (choice (completing-read "Workspace: " candidates nil t))
           (id (cdr (assoc choice candidates #'equal)))
           (ws (plant-store-workspace-get id))
           (path (plist-get ws :path)))
      (if (file-directory-p path)
          (dired path)
        (user-error "Workspace directory does not exist: %s" path)))))

;;;###autoload
(defun plant-workspace-find-file ()
  "Find a file within the current plant workspace.
Uses `plant-workspace-dir' to determine the workspace, then
delegates to projectile or built-in file finding."
  (interactive)
  (let* ((ws-dir (or (bound-and-true-p plant-workspace-dir)
                     (user-error "No plant workspace active in this buffer")))
         (project-root (and (fboundp 'projectile-project-root)
                            (projectile-project-root)))
         (abs-dir (if project-root
                      (expand-file-name ws-dir project-root)
                    (expand-file-name ws-dir))))
    (unless (file-directory-p abs-dir)
      (user-error "Workspace directory does not exist: %s" abs-dir))
    (if (fboundp 'projectile-find-file-in-directory)
        (projectile-find-file-in-directory abs-dir)
      (let ((default-directory abs-dir))
        (call-interactively #'find-file)))))

;;;###autoload
(defun plant-workspace-register (workspace-id project-dir)
  "Register workspace WORKSPACE-ID to PROJECT-DIR.
Moves the workspace directory from the content directory into the
project.  The destination within the project is determined by
`plant-workspace-dir' in the project's dir-locals.

When called interactively, prompts for both the workspace and project."
  (interactive
   (let* ((workspaces (cl-remove-if
                       (lambda (ws) (plist-get ws :registered-to))
                       (plant-store-workspace-list)))
          (_ (unless workspaces
               (user-error "No unregistered workspaces available")))
          (candidates (mapcar (lambda (ws)
                                (cons (plist-get ws :name)
                                      (plist-get ws :id)))
                              workspaces))
          (choice (completing-read "Register workspace: " candidates nil t))
          (ws-id (cdr (assoc choice candidates #'equal)))
          (project (read-directory-name "Target project: ")))
     (list ws-id project)))
  (let* ((ws (plant-store-workspace-get workspace-id))
         (_ (unless ws (user-error "Workspace not found: %s" workspace-id)))
         (src-path (plist-get ws :path))
         ;; Read plant-workspace-dir from the project's dir-locals
         (dest-rel (plant-workspace--read-project-ws-dir project-dir))
         (dest-path (directory-file-name (expand-file-name dest-rel project-dir)))
         (expanded-project-dir (expand-file-name project-dir))
         (new-ws (list :id (plist-get ws :id)
                       :name (plist-get ws :name)
                       :path dest-path
                       :registered-to expanded-project-dir
                       :format (plist-get ws :format)
                       :created (plist-get ws :created)
                       :metadata (plist-get ws :metadata))))
    (when (file-exists-p dest-path)
      (unless (yes-or-no-p (format "Destination exists: %s. Overwrite? " dest-path))
        (user-error "Registration cancelled")))
    ;; Update store first so a crash after copy leaves a recoverable state
    (plant-store-workspace-save new-ws)
    (condition-case err
        (progn
          (copy-directory src-path dest-path nil nil t)
          (delete-directory src-path t))
      (error
       ;; Rollback store to original state
       (plant-store-workspace-save ws)
       (signal (car err) (cdr err))))
    (message "Workspace '%s' registered to %s" (plist-get ws :name) project-dir)))

;;;###autoload
(defun plant-workspace-unregister (workspace-id)
  "Unregister workspace WORKSPACE-ID, removing it from plant tracking.
The workspace directory is left in place.  Use `plant-workspace-ingest'
to move the files into the content directory instead.
When called interactively, prompts for a registered workspace."
  (interactive
   (list (plant-workspace--read-registered-id "Unregister workspace: ")))
  (let* ((ws (plant-store-workspace-get workspace-id))
         (_ (unless ws (user-error "Workspace not found: %s" workspace-id)))
         (name (plist-get ws :name))
         (path (plist-get ws :path)))
    (plant-store-workspace-delete workspace-id)
    (message "Unregistered '%s' — files left at %s" name path)))

;;;###autoload
(defun plant-workspace-ingest (workspace-id)
  "Ingest workspace WORKSPACE-ID into the content directory.
Moves the workspace files from their current location into
`plant-workspace-content-dir' and updates the store record.
When called interactively, prompts for a registered workspace."
  (interactive
   (list (plant-workspace--read-registered-id "Ingest workspace: ")))
  (let* ((content-dir (plant--require-content-dir))
         (ws (plant-store-workspace-get workspace-id))
         (_ (unless ws (user-error "Workspace not found: %s" workspace-id)))
         (src-path (plist-get ws :path))
         (dest-path (expand-file-name (plist-get ws :id) content-dir))
         (new-ws (list :id (plist-get ws :id)
                       :name (plist-get ws :name)
                       :path dest-path
                       :registered-to nil
                       :format (plist-get ws :format)
                       :created (plist-get ws :created)
                       :metadata (plist-get ws :metadata))))
    (when (file-exists-p dest-path)
      (user-error "Cannot ingest: directory already exists in content dir: %s" dest-path))
    (unless (file-directory-p content-dir)
      (make-directory content-dir t))
    ;; Update store first so a crash after copy leaves a recoverable state
    (plant-store-workspace-save new-ws)
    (condition-case err
        (progn
          (copy-directory src-path dest-path nil nil t)
          (delete-directory src-path t))
      (error
       ;; Rollback store to original state
       (plant-store-workspace-save ws)
       (signal (car err) (cdr err))))
    (message "Ingested '%s' into %s" (plist-get ws :name) dest-path)))

;;;###autoload
(defun plant-workspace-adopt (directory &optional name)
  "Adopt DIRECTORY as a plant workspace without moving it.
The directory is tracked in the store as a registered workspace.
NAME defaults to the directory basename."
  (interactive
   (let* ((dir (read-directory-name "Directory to adopt: "))
          (default-name (file-name-nondirectory
                         (directory-file-name dir)))
          (name (read-string (format "Workspace name (default %s): "
                                     default-name)
                             nil nil default-name)))
     (list dir name)))
  (let* ((abs-dir (directory-file-name (expand-file-name directory)))
         (ws-name (or name (file-name-nondirectory abs-dir)))
         (slug (plant-workspace--slug ws-name))
         (parent (file-name-directory abs-dir)))
    (unless (file-directory-p abs-dir)
      (user-error "Directory does not exist: %s" abs-dir))
    (when (plant-store-workspace-get slug)
      (user-error "Workspace with id '%s' already exists" slug))
    (plant-store-workspace-save
     (list :id slug
           :name ws-name
           :path abs-dir
           :registered-to parent
           :format nil
           :created (format-time-string "%Y-%m-%d")
           :metadata ()))
    (message "Adopted '%s' as plant workspace" ws-name)))

;;;###autoload
(defun plant-workspace-new-file (name)
  "Create a new file named NAME in the current workspace and open it.
The workspace is determined from `plant-workspace-dir' and the project root."
  (interactive "sNew file name: ")
  (let* ((ws (or (plant-workspace--current)
                 (user-error "No active plant workspace in this buffer")))
         (ws-path (plist-get ws :path)))
    (find-file (plant-format-create-file name ws-path))))

;;;###autoload
(defun plant-workspace-rename (workspace-id new-name)
  "Rename workspace WORKSPACE-ID to NEW-NAME.
Updates the store record's :name and :id (slug).  If the workspace is
unregistered (in the content directory), also renames the directory on disk.
If registered, the directory stays where it is — the new id is used when
the workspace is later ingested."
  (interactive
   (let* ((workspaces (plant-store-workspace-list))
          (_ (unless workspaces (user-error "No workspaces")))
          (candidates (mapcar (lambda (ws)
                                (cons (plist-get ws :name)
                                      (plist-get ws :id)))
                              workspaces))
          (choice (completing-read "Rename workspace: " candidates nil t))
          (id (cdr (assoc choice candidates #'equal)))
          (new (read-string "New name: ")))
     (list id new)))
  (let* ((ws (or (plant-store-workspace-get workspace-id)
                 (user-error "Workspace not found: %s" workspace-id)))
         (new-slug (plant-workspace--slug new-name))
         (old-id (plist-get ws :id))
         (registered (plist-get ws :registered-to)))
    (when (and (not (equal old-id new-slug))
               (plant-store-workspace-get new-slug))
      (user-error "Workspace with id '%s' already exists" new-slug))
    (let ((new-path (if registered
                        ;; Registered: directory stays, just update record
                        (plist-get ws :path)
                      ;; Unregistered: rename directory on disk
                      (let* ((old-path (plist-get ws :path))
                             (content-dir (plant--require-content-dir))
                             (dest (expand-file-name new-slug content-dir)))
                        (when (and (not (equal old-path dest))
                                   (file-exists-p dest))
                          (user-error "Directory already exists: %s" dest))
                        (when (and (not (equal old-path dest))
                                   (file-directory-p old-path))
                          (rename-file old-path dest))
                        dest))))
      ;; Delete old record if id changed, save new one
      (unless (equal old-id new-slug)
        (plant-store-workspace-delete old-id))
      (plant-store-workspace-save
       (list :id new-slug
             :name new-name
             :path new-path
             :registered-to registered
             :format (plist-get ws :format)
             :created (plist-get ws :created)
             :metadata (plist-get ws :metadata)))
      (message "Renamed '%s' to '%s'" (plist-get ws :name) new-name))))

(defun plant-workspace--do-spin-out (ws subdir new-name)
  "Move SUBDIR from workspace WS into a new workspace named NEW-NAME.
WS is a workspace plist.  This is the non-interactive core of `plant-workspace-spin-out'."
  (let* ((ws-path (plist-get ws :path))
         (content-dir (plant--require-content-dir))
         (slug (plant-workspace--slug new-name))
         (src (expand-file-name subdir ws-path))
         (dest (expand-file-name slug content-dir)))
    (unless (file-directory-p src)
      (user-error "Subdirectory does not exist: %s" src))
    (when (file-exists-p dest)
      (user-error "Workspace already exists: %s" dest))
    (rename-file src dest)
    (plant-store-workspace-save
     (list :id slug
           :name new-name
           :path dest
           :registered-to nil
           :format nil
           :created (format-time-string "%Y-%m-%d")
           :metadata ()))
    (message "Spun out '%s' as new workspace '%s'" subdir new-name)))

;;;###autoload
(defun plant-workspace-spin-out (subdir new-name)
  "Promote SUBDIR of the current workspace into its own workspace named NEW-NAME.
When called interactively, prompts for the subdirectory and new name."
  (interactive
   (let* ((ws (plant-workspace--current))
          (_ (unless ws (user-error "No active plant workspace")))
          (ws-path (plist-get ws :path))
          (subdirs (cl-remove-if-not
                    (lambda (f)
                      (file-directory-p (expand-file-name f ws-path)))
                    (directory-files ws-path nil "^[^.]")))
          (_ (unless subdirs (user-error "No subdirectories to spin out")))
          (subdir (completing-read "Spin out subdirectory: " subdirs nil t))
          (name (read-string "New workspace name: " subdir)))
     (list subdir name)))
  (let ((ws (or (plant-workspace--current)
                (user-error "No active plant workspace"))))
    (plant-workspace--do-spin-out ws subdir new-name)))

;;;; Internal helpers

(defun plant-workspace--read-registered-id (prompt)
  "Prompt for a registered workspace and return its id.
PROMPT is the string shown to the user."
  (let* ((workspaces (cl-remove-if-not
                      (lambda (ws) (plist-get ws :registered-to))
                      (plant-store-workspace-list)))
         (_ (unless workspaces
              (user-error "No registered workspaces")))
         (candidates (mapcar (lambda (ws)
                               (cons (format "%s [at %s]"
                                             (plist-get ws :name)
                                             (plist-get ws :registered-to))
                                     (plist-get ws :id)))
                             workspaces))
         (choice (completing-read prompt candidates nil t)))
    (cdr (assoc choice candidates #'equal))))

(defun plant-workspace--read-project-ws-dir (project-dir)
  "Read `plant-workspace-dir' from PROJECT-DIR's dir-locals.
Returns the relative path string, or signals an error if not configured."
  (let* ((dir-locals-file (expand-file-name ".dir-locals.el" project-dir))
         (result nil))
    (when (file-exists-p dir-locals-file)
      (let ((dir-local-vars
             (with-temp-buffer
               (insert-file-contents dir-locals-file)
               (goto-char (point-min))
               (ignore-errors (read (current-buffer))))))
        ;; dir-locals format: ((MODE-OR-NIL . ((VAR . VAL) ...)) ...)
        (dolist (entry dir-local-vars)
          (when (null (car entry))
            (let ((vars (cdr entry)))
              (when-let ((pair (assq 'plant-workspace-dir vars)))
                (setq result (cdr pair))))))))
    (unless result
      (user-error
       "Target project has no plant-workspace-dir in .dir-locals.el.
Configure it first, e.g.:
  ((nil . ((plant-workspace-dir . \"specs/\"))))"))
    result))

(provide 'plant-workspace)
;;; plant-workspace.el ends here
