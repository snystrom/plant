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
(declare-function plant-transient-unregister "plant-transient" ())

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

(defclass plant-dir-section (magit-section)
  ((keymap :initform 'plant-dir-section-map))
  "Section representing a subdirectory within a workspace.")

;;;; Section keymaps

(defvar-keymap plant-workspace-section-map
  :doc "Keymap for workspace sections in the plant buffer."
  "RET"   #'plant-buffer-workspace-dired-at-point
  "a"     #'plant-buffer-create-file-at-point
  "R"     #'plant-buffer-workspace-rename-at-point
  "d"     #'plant-buffer-workspace-delete-at-point
  "r"     #'plant-buffer-workspace-register-at-point
  "u"     #'plant-transient-unregister)

(defvar-keymap plant-file-section-map
  :doc "Keymap for file sections in the plant buffer."
  "RET"   #'plant-buffer-file-open-at-point)

(defvar-keymap plant-dir-section-map
  :doc "Keymap for directory sections in the plant buffer."
  "RET"   #'plant-buffer-dir-dired-at-point
  "a"     #'plant-buffer-create-file-at-point
  "s"     #'plant-buffer-spin-out-at-point)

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

(defun plant-buffer--dir-at-point ()
  "Return the (workspace-plist . dir-path) cons at point, or nil."
  (when-let* ((section (magit-current-section)))
    (and (plant-dir-section-p section)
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
  "Insert file and directory sections for workspace WS.
Top-level files render directly.  Files in subdirectories are grouped
under collapsible directory sections."
  (let* ((ws-path (plist-get ws :path))
         (files (when (file-directory-p ws-path)
                  (plant-buffer--list-files ws-path))))
    (if files
        (let ((grouped (plant-buffer--group-files-by-dir files ws-path)))
          ;; Top-level files first
          (dolist (file (alist-get nil grouped))
            (plant-buffer--insert-file-section ws file ws-path "    "))
          ;; Subdirectory sections
          (dolist (entry grouped)
            (when (car entry)  ; skip nil (top-level) group
              (let* ((dir-name (car entry))
                     (dir-files (cdr entry))
                     (abs-dir (expand-file-name dir-name ws-path))
                     (dir-value (cons ws abs-dir)))
                (magit-insert-section (plant-dir-section dir-value t)
                  (magit-insert-heading
                    (format "    %s\n"
                            (propertize (concat dir-name "/")
                                        'face 'plant-workspace-heading)))
                  (dolist (file dir-files)
                    (plant-buffer--insert-file-section ws file ws-path "      ")))))))
      (insert (propertize "    (no files)\n" 'face 'shadow)))))

(defun plant-buffer--insert-file-section (ws file ws-path indent)
  "Insert a file section for FILE in workspace WS.
WS-PATH is the workspace root.  INDENT is the leading whitespace."
  (let* ((rel-path (file-relative-name file ws-path))
         (basename (file-name-nondirectory file))
         (value (cons ws file)))
    (magit-insert-section (plant-file-section value)
      (magit-insert-heading
        (format "%s%s\n" indent
                (propertize basename 'face 'plant-file-name))))))

(defun plant-buffer--group-files-by-dir (files ws-path)
  "Group FILES by their immediate parent directory relative to WS-PATH.
Returns an alist of (DIR-NAME . FILES) where DIR-NAME is nil for
top-level files and a relative directory name for nested files."
  (let ((groups nil))
    (dolist (file files)
      (let* ((rel (file-relative-name file ws-path))
             (dir (let ((parent (file-name-directory rel)))
                    (when parent
                      (directory-file-name parent))))
             ;; Only group by immediate subdirs, not deeply nested
             (group-key (when (and dir (not (string-match-p "/" dir)))
                          dir)))
        ;; For deeply nested files (dir contains /), use the top-level subdir
        (when (and dir (not group-key))
          (setq group-key (car (split-string dir "/"))))
        (let ((existing (assoc group-key groups #'equal)))
          (if existing
              (setcdr existing (append (cdr existing) (list file)))
            (push (cons group-key (list file)) groups)))))
    (nreverse groups)))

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
   ((plant-buffer--dir-at-point) (plant-buffer-dir-dired-at-point))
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
  "Unregister the workspace at point, leaving files in place."
  (interactive)
  (if-let* ((ws (plant-buffer--workspace-at-point)))
      (let ((id (plist-get ws :id)))
        (unless (plist-get ws :registered-to)
          (user-error "Workspace '%s' is not registered" (plist-get ws :name)))
        (when (yes-or-no-p
               (format "Unregister workspace '%s'? (files left in place) "
                       (plist-get ws :name)))
          (plant-workspace-unregister id)
          (plant-buffer-refresh)))
    (user-error "No workspace at point")))

(defun plant-buffer-workspace-ingest-at-point ()
  "Ingest the workspace at point into the content directory."
  (interactive)
  (if-let* ((ws (plant-buffer--workspace-at-point)))
      (let ((id (plist-get ws :id)))
        (unless (plist-get ws :registered-to)
          (user-error "Workspace '%s' is not registered" (plist-get ws :name)))
        (when (yes-or-no-p
               (format "Ingest workspace '%s' into content dir? (moves files) "
                       (plist-get ws :name)))
          (plant-workspace-ingest id)
          (plant-buffer-refresh)))
    (user-error "No workspace at point")))

(defun plant-buffer-create-workspace (name)
  "Create a workspace and refresh the plant buffer without visiting."
  (interactive "sWorkspace name: ")
  (plant-workspace--create name)
  (plant-buffer-refresh))

(defun plant-buffer-workspace-rename-at-point (new-name)
  "Rename the workspace at point."
  (interactive "sNew workspace name: ")
  (if-let* ((ws (plant-buffer--workspace-at-point)))
      (progn
        (plant-workspace-rename (plist-get ws :id) new-name)
        (plant-buffer-refresh))
    (user-error "No workspace at point")))

(defun plant-buffer-adopt-workspace ()
  "Adopt an existing directory as a workspace and refresh."
  (interactive)
  (call-interactively #'plant-workspace-adopt)
  (plant-buffer-refresh))

(defun plant-buffer-create-file-at-point (name)
  "Create a new file in the workspace or subdirectory at point.
When point is on a directory section, creates the file inside that directory.
When point is on a workspace heading, creates at the workspace root."
  (interactive "sNew file name: ")
  (let* ((dir-data (plant-buffer--dir-at-point))
         (ws-data (plant-buffer--workspace-at-point))
         (ws (cond (dir-data (car dir-data))
                   (ws-data ws-data)
                   (t (user-error "No workspace at point"))))
         (base-dir (if dir-data
                       (cdr dir-data)
                     (plist-get ws :path))))
    (plant-format-create-file name base-dir)
    (plant-buffer-refresh)))

(defun plant-buffer-dir-dired-at-point ()
  "Open the directory at point in dired."
  (interactive)
  (if-let* ((data (plant-buffer--dir-at-point)))
      (let ((dir (cdr data)))
        (if (file-directory-p dir)
            (dired dir)
          (user-error "Directory does not exist: %s" dir)))
    (user-error "No directory at point")))

(defun plant-buffer-spin-out-at-point ()
  "Spin out the subdirectory at point into its own workspace."
  (interactive)
  (if-let* ((data (plant-buffer--dir-at-point)))
      (let* ((ws (car data))
             (dir-path (cdr data))
             (subdir-name (file-name-nondirectory dir-path))
             (new-name (read-string "New workspace name: " subdir-name)))
        (plant-workspace--do-spin-out ws subdir-name new-name)
        (plant-buffer-refresh))
    (user-error "No directory at point")))

;;;; Mode definition

(defvar-keymap plant-buffer-mode-map
  :doc "Keymap for `plant-buffer-mode'."
  :parent magit-section-mode-map
  "g"   #'plant-buffer-refresh
  "c"   #'plant-buffer-create-workspace
  "i"   #'plant-buffer-adopt-workspace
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
    "R"            #'plant-buffer-workspace-rename-at-point
    "d"            #'plant-buffer-workspace-delete-at-point
    "r"            #'plant-buffer-workspace-register-at-point
    "u"            #'plant-transient-unregister
    "i"            #'plant-buffer-adopt-workspace
    "q"            #'quit-window)
  (add-hook 'plant-buffer-mode-hook #'evil-normalize-keymaps))

(provide 'plant-buffer)
;;; plant-buffer.el ends here
