;;; plant-format-org.el --- Org-mode format backend for plant -*- lexical-binding: t; -*-

;; Copyright (C) 2026

;;; Commentary:

;; Org-mode format backend for plant.  Provides document creation,
;; note insertion, and crossref formatting using org-mode syntax.

;;; Code:

(require 'plant-format)

;;;; Handlers

(defun plant-format-org-create-file (name dir)
  "Create an org-mode document named NAME in DIR.
Returns the file path."
  (let* ((file (expand-file-name (concat name ".org") dir))
         (parent (file-name-directory file)))
    (unless (file-directory-p parent)
      (make-directory parent t))
    (with-temp-file file
      (insert (format "#+TITLE: %s\n\n" name)))
    file))

(defun plant-format-org-note-insert (note target-buffer)
  "Insert NOTE into TARGET-BUFFER using org-mode syntax.
NOTE is a plist with:
  :keyword    - a keyword plist (:name, :keyword, :subsection)
  :body       - optional body text
  :crossref   - optional crossref string (already formatted)"
  (let* ((kw-plist (plist-get note :keyword))
         (keyword-str (plist-get kw-plist :keyword))
         (subsection-p (plist-get kw-plist :subsection))
         (body (plist-get note :body))
         (crossref (plist-get note :crossref))
         (heading-level (if subsection-p "***" "**")))
    (with-current-buffer target-buffer
      (goto-char (point-max))
      (unless (bolp) (insert "\n"))
      (insert (format "%s %s" heading-level keyword-str))
      (when body
        (insert (format " %s" body)))
      (insert "\n")
      (when crossref
        (insert crossref)
        (unless (string-suffix-p "\n" crossref)
          (insert "\n"))))))

(defun plant-format-org-crossref (file-path start-line end-line)
  "Return an org-mode crossref string for FILE-PATH:START-LINE-END-LINE."
  (format "[[file:%s::%d][%s:L%d-%d]]"
          file-path start-line file-path start-line end-line))

(defun plant-format-org-crossref-source (file-path start-line end-line source-text)
  "Return an org crossref with inline source block.
FILE-PATH, START-LINE, END-LINE identify the code; SOURCE-TEXT is the content."
  (let ((ref (plant-format-org-crossref file-path start-line end-line))
        (ext (file-name-extension file-path)))
    (concat ref "\n"
            (format "#+BEGIN_SRC %s\n" (or ext ""))
            source-text
            (unless (string-suffix-p "\n" source-text) "\n")
            "#+END_SRC\n")))

(defun plant-format-org-keyword-format (keyword-plist)
  "Return the formatted org keyword string for KEYWORD-PLIST.
KEYWORD-PLIST has :name, :keyword, and optional :subsection."
  (let ((keyword-str (plist-get keyword-plist :keyword))
        (subsection-p (plist-get keyword-plist :subsection)))
    (format "%s %s" (if subsection-p "***" "**") keyword-str)))

;;;; Registration

(plant-format-register 'org
  :create-file     #'plant-format-org-create-file
  :note-insert     #'plant-format-org-note-insert
  :crossref        #'plant-format-org-crossref
  :crossref-source #'plant-format-org-crossref-source
  :keyword-format  #'plant-format-org-keyword-format)

(provide 'plant-format-org)
;;; plant-format-org.el ends here
