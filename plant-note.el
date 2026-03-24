;;; plant-note.el --- Structured annotation system for plant -*- lexical-binding: t; -*-

;; Copyright (C) 2026

;;; Commentary:

;; Structured annotation system for human feedback on code and documents.
;; Independent of the workspace subsystem — works in any project — but
;; defaults to workspace context when available.
;;
;; Notes are typed entries (with keywords like QUESTION, BLOCKING, etc.)
;; that can reference code via crossrefs.  Notes are inserted into a
;; "target" buffer/file that the user designates.

;;; Code:

(require 'plant)
(require 'plant-format)
(require 'cl-lib)

;;;; Keyword registry

(defvar plant-note-keywords nil
  "Alist mapping keyword name symbols to keyword plists.
Each plist has keys :name (string), :keyword (string),
and optionally :subsection (boolean).")

(defun plant-note-keyword-register (&rest args)
  "Register a note keyword.
ARGS is a plist with :name (string), :keyword (string),
and optional :subsection (boolean).

Example:
  (plant-note-keyword-register
   :name \"question\"
   :keyword \"QUESTION\")"
  (let ((name (plist-get args :name))
        (keyword (plist-get args :keyword)))
    (unless (and name keyword)
      (error "plant-note: keyword registration requires :name and :keyword"))
    (let ((name-sym (if (symbolp name) name (intern name))))
      (setf (alist-get name-sym plant-note-keywords) args))))

(defun plant-note--keyword-get (name)
  "Return the keyword plist for NAME (string or symbol), or nil."
  (let ((sym (if (symbolp name) name (intern name))))
    (alist-get sym plant-note-keywords)))

(defun plant-note--keyword-names ()
  "Return a list of registered keyword name strings."
  (mapcar (lambda (entry)
            (plist-get (cdr entry) :name))
          plant-note-keywords))

;;;; Register built-in keywords

(plant-note-keyword-register :name "question" :keyword "QUESTION")
(plant-note-keyword-register :name "blocking" :keyword "BLOCKING")
(plant-note-keyword-register :name "response" :keyword "RESPONSE" :subsection t)
(plant-note-keyword-register :name "todo" :keyword "TODO")

;;;; Target management

(defvar-local plant-note--buffer-target nil
  "Buffer-local note target file path.")

(defvar plant-note--project-targets nil
  "Alist mapping project root strings to note target file paths.")

(defun plant-note--resolve-target ()
  "Resolve the current note target file path.
Resolution order:
  1. Buffer-local target (`plant-note--buffer-target')
  2. Project-local target (`plant-note--project-targets')
  3. If a plant workspace is active: prompt to create a new target
Returns the file path or signals an error if no target can be resolved."
  (or plant-note--buffer-target
      (when-let* ((root (and (fboundp 'projectile-project-root)
                             (projectile-project-root)))
                  (target (cdr (assoc root plant-note--project-targets #'equal))))
        target)
      (user-error
       "No note target set.  Use `plant-note-target-set-for-project' or `plant-note-target-set-for-buffer'")))

(defun plant-note--ensure-target-buffer (target-file)
  "Return a buffer visiting TARGET-FILE, opening it if needed."
  (or (find-buffer-visiting target-file)
      (find-file-noselect target-file)))

;;;###autoload
(defun plant-note-target-set-for-project (file)
  "Set FILE as the note target for the current project.
When called interactively, prompts for a file."
  (interactive
   (list (read-file-name "Note target file for project: ")))
  (let ((root (or (and (fboundp 'projectile-project-root)
                       (projectile-project-root))
                  (user-error "Not in a projectile project"))))
    (setf (alist-get root plant-note--project-targets nil nil #'equal)
          (expand-file-name file))
    (message "Note target for %s: %s" root file)))

;;;###autoload
(defun plant-note-target-set-for-buffer (file)
  "Set FILE as the note target for the current buffer.
When called interactively, prompts for a file."
  (interactive
   (list (read-file-name "Note target file for this buffer: ")))
  (setq plant-note--buffer-target (expand-file-name file))
  (message "Buffer note target: %s" file))

;;;###autoload
(defun plant-note-target-new (name)
  "Create a new note target file named NAME using the format backend.
Sets it as the project target.  The file is created in the current
workspace directory if available, otherwise in the project root."
  (interactive "sNew note target name: ")
  (let* ((dir (or (when-let ((ws-dir (bound-and-true-p plant-workspace-dir)))
                    (let ((root (and (fboundp 'projectile-project-root)
                                     (projectile-project-root))))
                      (when root (expand-file-name ws-dir root))))
                  (and (fboundp 'projectile-project-root)
                       (projectile-project-root))
                  default-directory))
         (file (plant-format-create-file name dir)))
    (plant-note-target-set-for-project file)
    (message "Created and set note target: %s" file)))

;;;; Note insertion commands

;;;###autoload
(defun plant-note-insert (keyword-name &optional body)
  "Insert a note with KEYWORD-NAME into the current target.
KEYWORD-NAME is a string matching a registered keyword.
Optional BODY is text to include with the note.
When called interactively, prompts for keyword and body."
  (interactive
   (let* ((names (plant-note--keyword-names))
          (_ (unless names (user-error "No note keywords registered")))
          (name (completing-read "Keyword: " names nil t))
          (body (read-string "Note body (empty for none): ")))
     (list name (unless (string-empty-p body) body))))
  (let* ((kw (or (plant-note--keyword-get keyword-name)
                 (user-error "Unknown keyword: %s" keyword-name)))
         (target-file (plant-note--resolve-target))
         (target-buf (plant-note--ensure-target-buffer target-file))
         (note (list :keyword kw)))
    (when body
      (setq note (plist-put note :body body)))
    (plant-format-note-insert note target-buf)
    (message "Inserted %s note into %s"
             (plist-get kw :keyword) (buffer-name target-buf))))

;;;###autoload
(defun plant-note-crossref ()
  "Insert a crossref to the selected code region into the current note target.
Requires an active region.  The crossref uses the file path relative
to the project root and the line number range of the selection."
  (interactive)
  (unless (use-region-p)
    (user-error "No region selected — select code to crossref"))
  (let* ((file (or (buffer-file-name)
                   (user-error "Buffer is not visiting a file")))
         (root (or (and (fboundp 'projectile-project-root)
                        (projectile-project-root))
                   (user-error "Not in a projectile project")))
         (rel-path (file-relative-name file root))
         (start-line (line-number-at-pos (region-beginning)))
         (end-line (line-number-at-pos (region-end)))
         (target-file (plant-note--resolve-target))
         (target-buf (plant-note--ensure-target-buffer target-file))
         (ref-str (plant-format-crossref rel-path start-line end-line)))
    (with-current-buffer target-buf
      (goto-char (point-max))
      (unless (bolp) (insert "\n"))
      (insert ref-str)
      (unless (string-suffix-p "\n" ref-str)
        (insert "\n")))
    (message "Crossref inserted into %s" (buffer-name target-buf))))

;;;###autoload
(defun plant-note-crossref-source ()
  "Insert a crossref with source to the selected region into the note target.
Like `plant-note-crossref' but also includes an inline copy of the
selected source code."
  (interactive)
  (unless (use-region-p)
    (user-error "No region selected — select code to crossref"))
  (let* ((file (or (buffer-file-name)
                   (user-error "Buffer is not visiting a file")))
         (root (or (and (fboundp 'projectile-project-root)
                        (projectile-project-root))
                   (user-error "Not in a projectile project")))
         (rel-path (file-relative-name file root))
         (start-line (line-number-at-pos (region-beginning)))
         (end-line (line-number-at-pos (region-end)))
         (source-text (buffer-substring-no-properties (region-beginning) (region-end)))
         (target-file (plant-note--resolve-target))
         (target-buf (plant-note--ensure-target-buffer target-file))
         (ref-str (plant-format-crossref-source rel-path start-line end-line source-text)))
    (with-current-buffer target-buf
      (goto-char (point-max))
      (unless (bolp) (insert "\n"))
      (insert ref-str)
      (unless (string-suffix-p "\n" ref-str)
        (insert "\n")))
    (message "Crossref with source inserted into %s" (buffer-name target-buf))))

(provide 'plant-note)
;;; plant-note.el ends here
