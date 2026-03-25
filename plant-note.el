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
;;
;; Target-setting functions come in strict and dwim variants:
;;   - `plant-note-target-set-for-project' / `plant-note-target-set-for-buffer'
;;     are strict primitives that error on bad input.
;;   - `plant-note-target-set-dwim' / `plant-note-target-new-dwim' are
;;     interactive commands that fall back gracefully (project → buffer).
;; Keybindings should wire to the dwim variants.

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
Returns the file path or signals an error if no target can be resolved."
  (or plant-note--buffer-target
      (when-let* ((root (plant-note--project-root))
                  (target (cdr (assoc root plant-note--project-targets #'equal))))
        target)
      (user-error
       "No note target set.  Use `plant-note-target-set-dwim' or `plant-note-target-new-dwim'")))

(defun plant-note--ensure-target-buffer (target-file)
  "Return a buffer visiting TARGET-FILE, opening it if needed."
  (or (find-buffer-visiting target-file)
      (find-file-noselect target-file)))

(defun plant-note--project-root ()
  "Return the plant project root, or nil.
Prefers the .plant.el directory, falls back to `projectile-project-root'."
  (or (when-let* ((config (plant--find-config)))
        (car config))
      (and (fboundp 'projectile-project-root)
           (projectile-project-root))))

;;;###autoload
(defun plant-note-target-set-for-project (file)
  "Set FILE as the note target for the current project.
Requires projectile; signals an error if not in a project.
When called interactively, prompts for a file."
  (interactive
   (list (read-file-name "Note target file for project: ")))
  (let ((root (or (plant-note--project-root)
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
(defun plant-note-target-set-dwim (file)
  "Set FILE as the note target, choosing the best scope automatically.
If in a projectile project, sets the project-level target.
Otherwise, sets the buffer-local target and logs the fallback.
When called interactively, prompts for a file."
  (interactive
   (let ((dir (or (plant-workspace--resolve-dir)
                  (plant-note--project-root))))
     (list (read-file-name "Note target file: " dir))))
  (if (plant-note--project-root)
      (plant-note-target-set-for-project file)
    (plant-note-target-set-for-buffer file)
    (message "plant-note: no project detected, set as buffer-local target: %s" file)))

;;;###autoload
(defun plant-note-target-new (name dir)
  "Create a new note target file named NAME in DIR using the format backend.
Returns the file path.  Does not set it as a target — callers are
responsible for that (see `plant-note-target-new-dwim')."
  (plant-format-create-file name dir))

;;;###autoload
(defun plant-note-target-new-dwim (name)
  "Create a new note target file named NAME and set it as the active target.
The file is created in the current workspace directory if available,
otherwise in the project root, otherwise in `default-directory'.
Sets as project target if in a project, buffer target otherwise."
  (interactive "sNew note target name: ")
  (let* ((root (plant-note--project-root))
         (dir (or (plant-workspace--resolve-dir)
                  root
                  default-directory))
         (file (plant-note-target-new name dir)))
    (if root
        (plant-note-target-set-for-project file)
      (plant-note-target-set-for-buffer file)
      (message "plant-note: no project detected, set as buffer-local target: %s" file))))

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

;;;; Crossref commands

(defun plant-note--crossref-context ()
  "Gather crossref context from the current buffer state.
Requires an active region and a file-visiting buffer under a .plant.el
root or projectile project.  Crossref paths are relative to the .plant.el
directory (preferred) or projectile project root.
Returns a plist with :rel-path, :start-line, :end-line, :target-buf.
Signals `user-error' if preconditions are not met."
  (unless (use-region-p)
    (user-error "No region selected — select code to crossref"))
  (let* ((file (or (buffer-file-name)
                   (user-error "Buffer is not visiting a file")))
         (root (or (plant-note--project-root)
                   (user-error "Not in a plant workspace or project")))
         (rel-path (file-relative-name file root))
         (start-line (line-number-at-pos (region-beginning)))
         (end-line (let ((end (region-end)))
                     (if (and (> end (region-beginning))
                              (= (save-excursion (goto-char end) (current-column)) 0))
                         (line-number-at-pos (1- end))
                       (line-number-at-pos end))))
         (target-file (plant-note--resolve-target))
         (target-buf (plant-note--ensure-target-buffer target-file)))
    (list :rel-path rel-path
          :start-line start-line
          :end-line end-line
          :target-buf target-buf)))

(defun plant-note--insert-into-target (target-buf text)
  "Insert TEXT into TARGET-BUF.
If TARGET-BUF is displayed in a window, inserts at the cursor position.
Otherwise, appends at the end of the buffer."
  (with-current-buffer target-buf
    (unless (get-buffer-window target-buf)
      (goto-char (point-max)))
    (unless (bolp) (insert "\n"))
    (insert text)
    (unless (string-suffix-p "\n" text)
      (insert "\n"))))

;;;###autoload
(defun plant-note-crossref ()
  "Insert a crossref to the selected code region into the current note target.
Requires an active region.  The crossref uses the file path relative
to the project root and the line number range of the selection."
  (interactive)
  (let* ((ctx (plant-note--crossref-context))
         (ref-str (plant-format-crossref
                   (plist-get ctx :rel-path)
                   (plist-get ctx :start-line)
                   (plist-get ctx :end-line)))
         (target-buf (plist-get ctx :target-buf)))
    (plant-note--insert-into-target target-buf ref-str)
    (message "Crossref inserted into %s" (buffer-name target-buf))))

;;;###autoload
(defun plant-note-crossref-source ()
  "Insert a crossref with source to the selected region into the note target.
Like `plant-note-crossref' but also includes an inline copy of the
selected source code."
  (interactive)
  (let* ((ctx (plant-note--crossref-context))
         (source-text (buffer-substring-no-properties (region-beginning) (region-end)))
         (ref-str (plant-format-crossref-source
                   (plist-get ctx :rel-path)
                   (plist-get ctx :start-line)
                   (plist-get ctx :end-line)
                   source-text))
         (target-buf (plist-get ctx :target-buf)))
    (plant-note--insert-into-target target-buf ref-str)
    (message "Crossref with source inserted into %s" (buffer-name target-buf))))

(provide 'plant-note)
;;; plant-note.el ends here
