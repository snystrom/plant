;;; plant-buffer.el --- Status buffer for plant -*- lexical-binding: t; -*-

;; Copyright (C) 2026

;;; Commentary:

;; Magit-section-derived major mode buffer for viewing and managing plant
;; workspaces.  Provides collapsible workspace sections with file listings,
;; per-section keymaps, and transient dispatch menus.
;;
;; Entry point: `plant-status' (defined in plant.el).

;;; Code:

(require 'cl-lib)
(require 'magit-section)
(require 'plant)
(require 'plant-store)
(require 'plant-workspace)

(declare-function plant-dispatch "plant-transient" ())

;;;; Customization

(defgroup plant-buffer nil
  "Buffer display settings for plant."
  :group 'plant
  :prefix "plant-buffer-")

(defcustom plant-buffer-name "*plant*"
  "Name of the plant status buffer."
  :type 'string
  :group 'plant-buffer)

;;;; Faces

(defface plant-workspace-heading
  '((t :inherit magit-section-heading))
  "Face for workspace names in the plant buffer."
  :group 'plant-buffer)

(defface plant-file-name
  '((t :inherit magit-branch-local))
  "Face for file names in the plant buffer."
  :group 'plant-buffer)

(defface plant-path
  '((t :inherit font-lock-comment-face))
  "Face for paths in the plant buffer."
  :group 'plant-buffer)

(defface plant-workspace-registered
  '((t :inherit success))
  "Face for the registration badge in the plant buffer."
  :group 'plant-buffer)

(defface plant-workspace-meta
  '((t :inherit shadow))
  "Face for metadata (format, created date) in the plant buffer."
  :group 'plant-buffer)

;;;; Section classes

(defclass plant-root-section (magit-section) ()
  "Top-level root section for the plant buffer.")

(defclass plant-workspace-section (magit-section)
  ((keymap :initform 'plant-workspace-section-map))
  "Section representing a workspace.")

(defclass plant-file-section (magit-section)
  ((keymap :initform 'plant-file-section-map))
  "Section representing a file within a workspace.")

;;;; Section keymaps

(defvar-keymap plant-workspace-section-map
  :doc "Keymap for workspace sections in the plant buffer."
  "RET"   #'plant-buffer-workspace-dired-at-point
  "a"     #'plant-buffer-create-file-at-point
  "d"     #'plant-buffer-workspace-delete-at-point
  "r"     #'plant-buffer-workspace-register-at-point
  "u"     #'plant-buffer-workspace-unregister-at-point)

(defvar-keymap plant-file-section-map
  :doc "Keymap for file sections in the plant buffer."
  "RET"   #'plant-buffer-file-open-at-point)

;;;; Buffer-local state

(defvar-local plant-buffer--workspaces nil
  "List of workspace plists displayed in this buffer.")

;;;; At-point helpers

(defun plant-buffer--workspace-at-point ()
  "Return the workspace plist at point, or nil."
  (when-let* ((section (magit-current-section)))
    (and (plant-workspace-section-p section)
         (oref section value))))

(defun plant-buffer--file-at-point ()
  "Return the (workspace-plist . file-path) cons at point, or nil."
  (when-let* ((section (magit-current-section)))
    (and (plant-file-section-p section)
         (oref section value))))

;;;; Refresh

(defun plant-buffer-refresh (&optional _ignore-auto _noconfirm)
  "Refresh the plant status buffer."
  (interactive)
  (setq plant-buffer--workspaces (plant-store-workspace-list))
  (let ((inhibit-read-only t)
        (pos (point)))
    (erase-buffer)
    (magit-insert-section (plant-root-section)
      (plant-buffer--render))
    (goto-char (min pos (point-max)))))

;;;; Rendering

(defun plant-buffer--render ()
  "Render the workspace list view."
  (insert (propertize "Plant" 'face 'magit-section-heading) "\n")
  (if plant-buffer--workspaces
      (dolist (ws plant-buffer--workspaces)
        (plant-buffer--insert-workspace-section ws))
    (insert "\n")
    (insert (propertize "  No workspaces found. Press " 'face 'shadow))
    (insert (propertize "c" 'face 'transient-key))
    (insert (propertize " to create one, or " 'face 'shadow))
    (insert (propertize "?" 'face 'transient-key))
    (insert (propertize " for help.\n" 'face 'shadow))))

(defun plant-buffer--insert-workspace-section (ws)
  "Insert a magit section for workspace plist WS."
  (let* ((name (plist-get ws :name))
         (path (abbreviate-file-name (plist-get ws :path)))
         (registered (plist-get ws :registered-to))
         (fmt (plist-get ws :format))
         (created (plist-get ws :created)))
    (magit-insert-section (plant-workspace-section ws t)
      (magit-insert-heading
        (concat
         (propertize name 'face 'plant-workspace-heading)
         "  "
         (propertize path 'face 'plant-path)
         (when registered
           (concat "  "
                   (propertize
                    (format "[registered: %s]"
                            (abbreviate-file-name registered))
                    'face 'plant-workspace-registered)))
         (when fmt
           (concat "  " (propertize (format "[%s]" fmt)
                                    'face 'plant-workspace-meta)))
         (when created
           (concat "  " (propertize created 'face 'plant-workspace-meta)))
         "\n"))
      (plant-buffer--insert-workspace-files ws)
      (insert "\n"))))

(defun plant-buffer--insert-workspace-files (ws)
  "Insert file sections for workspace WS."
  (let* ((ws-path (plist-get ws :path))
         (files (when (file-directory-p ws-path)
                  (plant-buffer--list-files ws-path))))
    (if files
        (dolist (file files)
          (let* ((rel-path (file-relative-name file ws-path))
                 (value (cons ws file)))
            (magit-insert-section (plant-file-section value)
              (magit-insert-heading
                (format "    %s\n"
                        (propertize rel-path 'face 'plant-file-name))))))
      (insert (propertize "    (no files)\n" 'face 'shadow)))))

(defun plant-buffer--list-files (directory)
  "Return a list of files in DIRECTORY, recursively.
Excludes hidden files and directories (starting with dot)."
  (let ((files nil))
    (dolist (f (directory-files-recursively directory "." nil))
      (unless (or (file-directory-p f)
                  (string-match-p "/\\." f))
        (push f files)))
    (nreverse files)))

;;;; Section action commands

(defun plant-buffer-workspace-dired-at-point ()
  "Open the workspace at point in dired."
  (interactive)
  (if-let* ((ws (plant-buffer--workspace-at-point)))
      (let ((path (plist-get ws :path)))
        (if (file-directory-p path)
            (dired path)
          (user-error "Workspace directory does not exist: %s" path)))
    (user-error "No workspace at point")))

(defun plant-buffer-file-open-at-point ()
  "Open the file at point."
  (interactive)
  (if-let* ((data (plant-buffer--file-at-point)))
      (let ((file (cdr data)))
        (if (file-exists-p file)
            (find-file file)
          (user-error "File does not exist: %s" file)))
    (user-error "No file at point")))

(defun plant-buffer-open-at-point ()
  "Open the workspace or file at point."
  (interactive)
  (cond
   ((plant-buffer--file-at-point) (plant-buffer-file-open-at-point))
   ((plant-buffer--workspace-at-point) (plant-buffer-workspace-dired-at-point))
   (t (user-error "Nothing at point"))))

(defun plant-buffer-workspace-delete-at-point ()
  "Delete the workspace at point (with confirmation)."
  (interactive)
  (if-let* ((ws (plant-buffer--workspace-at-point)))
      (let* ((name (plist-get ws :name))
             (id (plist-get ws :id))
             (path (plist-get ws :path)))
        (when (yes-or-no-p
               (format "Delete workspace '%s'? " name))
          (plant-store-workspace-delete id)
          (when (and (file-directory-p path)
                     (yes-or-no-p
                      (format "Also delete files from disk at %s? "
                              (abbreviate-file-name path))))
            (delete-directory path t))
          (plant-buffer-refresh)))
    (user-error "No workspace at point")))

(defun plant-buffer-workspace-register-at-point ()
  "Register the workspace at point to a project."
  (interactive)
  (if-let* ((ws (plant-buffer--workspace-at-point)))
      (let ((id (plist-get ws :id)))
        (when (plist-get ws :registered-to)
          (user-error "Workspace '%s' is already registered" (plist-get ws :name)))
        (let ((project-dir (read-directory-name "Target project: ")))
          (plant-workspace-register id project-dir))
        (plant-buffer-refresh))
    (user-error "No workspace at point")))

(defun plant-buffer-workspace-unregister-at-point ()
  "Unregister the workspace at point."
  (interactive)
  (if-let* ((ws (plant-buffer--workspace-at-point)))
      (let ((id (plist-get ws :id)))
        (unless (plist-get ws :registered-to)
          (user-error "Workspace '%s' is not registered" (plist-get ws :name)))
        (when (yes-or-no-p
               (format "Unregister workspace '%s' and move back to content dir? "
                       (plist-get ws :name)))
          (plant-workspace-unregister id)
          (plant-buffer-refresh)))
    (user-error "No workspace at point")))

(defun plant-buffer-create-workspace (name)
  "Create a workspace and refresh the plant buffer without visiting."
  (interactive "sWorkspace name: ")
  (plant-workspace--create name)
  (plant-buffer-refresh))

(defun plant-buffer-create-file-at-point (name)
  "Create a new file named NAME in the workspace at point."
  (interactive "sNew file name: ")
  (if-let* ((ws (plant-buffer--workspace-at-point)))
      (let ((dir (plist-get ws :path)))
        (plant-format-create-file name dir)
        (plant-buffer-refresh))
    (user-error "No workspace at point")))

;;;; Mode definition

(defvar-keymap plant-buffer-mode-map
  :doc "Keymap for `plant-buffer-mode'."
  :parent magit-section-mode-map
  "g"   #'plant-buffer-refresh
  "c"   #'plant-buffer-create-workspace
  "q"   #'quit-window
  "?"   #'plant-dispatch)

(define-derived-mode plant-buffer-mode magit-section-mode "Plant"
  "Major mode for managing plant workspaces.

\\{plant-buffer-mode-map}"
  :group 'plant-buffer
  (setq-local revert-buffer-function #'plant-buffer-refresh))

;;;; Evil integration

(with-eval-after-load 'evil
  (evil-set-initial-state 'plant-buffer-mode 'normal)
  (evil-define-key* 'normal plant-buffer-mode-map
    "?"            #'plant-dispatch
    "gr"           #'plant-buffer-refresh
    "c"            #'plant-buffer-create-workspace
    (kbd "RET")    #'plant-buffer-open-at-point
    "d"            #'plant-buffer-workspace-delete-at-point
    "r"            #'plant-buffer-workspace-register-at-point
    "u"            #'plant-buffer-workspace-unregister-at-point
    "q"            #'quit-window)
  (add-hook 'plant-buffer-mode-hook #'evil-normalize-keymaps))

(provide 'plant-buffer)
;;; plant-buffer.el ends here
