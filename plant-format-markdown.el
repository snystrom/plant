;;; plant-format-markdown.el --- Markdown format backend for plant -*- lexical-binding: t; -*-

;; Copyright (C) 2026

;;; Commentary:

;; Markdown format backend for plant.  Provides document creation,
;; note insertion, and crossref formatting using markdown syntax.

;;; Code:

(require 'plant-format)

;;;; Handlers

(defun plant-format-markdown-create-file (name dir)
  "Create a markdown document named NAME in DIR.
Returns the file path."
  (let* ((file (expand-file-name (concat name ".md") dir))
         (parent (file-name-directory file)))
    (unless (file-directory-p parent)
      (make-directory parent t))
    (with-temp-file file
      (insert (format "# %s\n\n" name)))
    file))

(defun plant-format-markdown-note-insert (note target-buffer)
  "Insert NOTE into TARGET-BUFFER using markdown syntax.
NOTE is a plist with:
  :keyword    - a keyword plist (:name, :keyword, :subsection)
  :body       - optional body text
  :crossref   - optional crossref string (already formatted)"
  (let* ((kw-plist (plist-get note :keyword))
         (keyword-str (plist-get kw-plist :keyword))
         (subsection-p (plist-get kw-plist :subsection))
         (body (plist-get note :body))
         (crossref (plist-get note :crossref))
         (heading-level (if subsection-p "###" "##")))
    (with-current-buffer target-buffer
      (goto-char (point-max))
      (unless (bolp) (insert "\n"))
      (insert (format "%s %s" heading-level keyword-str))
      (when body
        (insert (format " %s" body)))
      (insert "\n\n")
      (when crossref
        (insert crossref)
        (unless (string-suffix-p "\n" crossref)
          (insert "\n"))
        (insert "\n")))))

(defun plant-format-markdown-crossref (file-path start-line end-line)
  "Return a markdown crossref string for FILE-PATH:START-LINE-END-LINE."
  (format "`%s:L%d-%d`" file-path start-line end-line))

(defun plant-format-markdown-crossref-source (file-path start-line end-line source-text)
  "Return a markdown crossref with inline source block.
FILE-PATH, START-LINE, END-LINE identify the code; SOURCE-TEXT is the content."
  (let ((ref (plant-format-markdown-crossref file-path start-line end-line))
        (ext (or (file-name-extension file-path) "")))
    (concat ref "\n"
            (format "```%s\n" ext)
            source-text
            (unless (string-suffix-p "\n" source-text) "\n")
            "```\n")))

(defun plant-format-markdown-keyword-format (keyword-plist)
  "Return the formatted markdown keyword string for KEYWORD-PLIST.
KEYWORD-PLIST has :name, :keyword, and optional :subsection."
  (let ((keyword-str (plist-get keyword-plist :keyword))
        (subsection-p (plist-get keyword-plist :subsection)))
    (format "%s %s" (if subsection-p "###" "##") keyword-str)))

;;;; Registration

(plant-format-register 'markdown
  :create-file     #'plant-format-markdown-create-file
  :note-insert     #'plant-format-markdown-note-insert
  :crossref        #'plant-format-markdown-crossref
  :crossref-source #'plant-format-markdown-crossref-source
  :keyword-format  #'plant-format-markdown-keyword-format)

(provide 'plant-format-markdown)
;;; plant-format-markdown.el ends here
