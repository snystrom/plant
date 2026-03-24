;;; plant-format-test.el --- Tests for plant-format -*- lexical-binding: t; -*-

;;; Commentary:

;; ERT tests for the plant format registry, dispatch, and backends.

;;; Code:

(require 'ert)
(require 'plant-format)
(require 'plant-format-org)
(require 'plant-format-markdown)

;;;; Test helpers

(defmacro plant-format-test-with-temp-dir (&rest body)
  "Execute BODY with a temporary directory bound to `test-dir'."
  (declare (indent 0))
  `(let ((test-dir (make-temp-file "plant-format-test-" t)))
     (unwind-protect
         (progn ,@body)
       (delete-directory test-dir t))))

;;;; Registry tests

(ert-deftest plant-format-test-register-validates-keys ()
  "Registering a backend with missing keys should signal an error."
  (should-error
   (plant-format-register 'incomplete
     :create-file #'ignore
     :note-insert #'ignore)))

(ert-deftest plant-format-test-register-complete-succeeds ()
  "Registering a backend with all required keys should succeed."
  (let ((plant-format-backends nil))
    (plant-format-register 'test-backend
      :create-file     #'ignore
      :note-insert     #'ignore
      :crossref        #'ignore
      :crossref-source #'ignore
      :keyword-format  #'ignore)
    (should (alist-get 'test-backend plant-format-backends))))

(ert-deftest plant-format-test-override ()
  "Overriding a single handler should replace just that handler."
  (let ((plant-format-backends nil)
        (called nil))
    (plant-format-register 'test-backend
      :create-file     #'ignore
      :note-insert     #'ignore
      :crossref        #'ignore
      :crossref-source #'ignore
      :keyword-format  #'ignore)
    (plant-format-override 'test-backend :crossref
                           (lambda (_fp _sl _el) (setq called t) "overridden"))
    (let ((plant-format-default "test-backend"))
      (plant-format-crossref "test.el" 1 10)
      (should called))))

(ert-deftest plant-format-test-override-unregistered-errors ()
  "Overriding a handler on an unregistered backend should signal an error."
  (let ((plant-format-backends nil))
    (should-error
     (plant-format-override 'nonexistent :crossref #'ignore))))

(ert-deftest plant-format-test-override-invalid-key-errors ()
  "Overriding with an invalid key should signal an error."
  (let ((plant-format-backends nil))
    (plant-format-register 'test-backend
      :create-file     #'ignore
      :note-insert     #'ignore
      :crossref        #'ignore
      :crossref-source #'ignore
      :keyword-format  #'ignore)
    (should-error
     (plant-format-override 'test-backend :not-a-key #'ignore))))

;;;; Resolution tests

(ert-deftest plant-format-test-resolve-explicit ()
  "Explicit backend should override all other settings."
  (let ((plant-format-default "org")
        (plant-format "markdown"))
    (should (eq 'org (plant-format--resolve-backend 'org)))))

(ert-deftest plant-format-test-resolve-dir-local ()
  "Buffer-local plant-format should override the global default."
  (let ((plant-format-default "org")
        (plant-format "markdown"))
    (should (eq 'markdown (plant-format--resolve-backend)))))

(ert-deftest plant-format-test-resolve-global-default ()
  "Global default should be used when no override is present."
  (let ((plant-format-default "org")
        (plant-format nil))
    (should (eq 'org (plant-format--resolve-backend)))))

(ert-deftest plant-format-test-resolve-unregistered-errors ()
  "Resolving to an unregistered backend should signal an error."
  (let ((plant-format-default "nonexistent")
        (plant-format nil)
        (plant-format-backends nil))
    (should-error (plant-format--resolve-backend))))

;;;; Org backend tests

(ert-deftest plant-format-test-org-create-file ()
  "Org create-file should produce a .org file with a title header."
  (plant-format-test-with-temp-dir
    (let ((file (plant-format-create-file "my-spec" test-dir 'org)))
      (should (string-suffix-p ".org" file))
      (should (file-exists-p file))
      (with-temp-buffer
        (insert-file-contents file)
        (should (string-match-p "^#\\+TITLE: my-spec" (buffer-string)))))))

(ert-deftest plant-format-test-org-create-file-creates-dir ()
  "Org create-file should create the directory if it doesn't exist."
  (plant-format-test-with-temp-dir
    (let* ((subdir (expand-file-name "nested/dir" test-dir))
           (file (plant-format-create-file "spec" subdir 'org)))
      (should (file-exists-p file)))))

(ert-deftest plant-format-test-org-crossref ()
  "Org crossref should produce an org link with file path and line range."
  (let ((result (plant-format-crossref "src/main.el" 10 20 'org)))
    (should (stringp result))
    (should (string-match-p "file:src/main\\.el" result))
    (should (string-match-p "L10-20" result))))

(ert-deftest plant-format-test-org-crossref-source ()
  "Org crossref-source should include both a link and a source block."
  (let ((result (plant-format-crossref-source
                 "src/main.el" 10 20
                 "(defun foo ()\n  (bar))\n"
                 'org)))
    (should (string-match-p "file:src/main\\.el" result))
    (should (string-match-p "#\\+BEGIN_SRC el" result))
    (should (string-match-p "(defun foo" result))
    (should (string-match-p "#\\+END_SRC" result))))

(ert-deftest plant-format-test-org-keyword-format ()
  "Org keyword-format should produce an org heading with the keyword."
  (should (equal "** QUESTION"
                 (plant-format-keyword-format
                  '(:name "question" :keyword "QUESTION") 'org)))
  (should (equal "*** RESPONSE"
                 (plant-format-keyword-format
                  '(:name "response" :keyword "RESPONSE" :subsection t) 'org))))

(ert-deftest plant-format-test-org-note-insert ()
  "Org note-insert should insert a heading with keyword into the target buffer."
  (with-temp-buffer
    (let ((target (current-buffer)))
      (plant-format-note-insert
       '(:keyword (:name "question" :keyword "QUESTION")
         :body "Why does this work?")
       target 'org)
      (should (string-match-p "\\*\\* QUESTION Why does this work?"
                              (buffer-string))))))

(ert-deftest plant-format-test-org-note-insert-with-crossref ()
  "Org note-insert with crossref should include the reference."
  (with-temp-buffer
    (let ((target (current-buffer))
          (ref (plant-format-crossref "src/foo.el" 5 15 'org)))
      (plant-format-note-insert
       `(:keyword (:name "blocking" :keyword "BLOCKING")
         :body "This needs fixing"
         :crossref ,ref)
       target 'org)
      (let ((content (buffer-string)))
        (should (string-match-p "\\*\\* BLOCKING" content))
        (should (string-match-p "file:src/foo\\.el" content))))))

(ert-deftest plant-format-test-org-note-insert-subsection ()
  "Org note-insert with a subsection keyword should use deeper heading."
  (with-temp-buffer
    (let ((target (current-buffer)))
      (plant-format-note-insert
       '(:keyword (:name "response" :keyword "RESPONSE" :subsection t)
         :body "Agreed, will fix.")
       target 'org)
      (should (string-match-p "\\*\\*\\* RESPONSE" (buffer-string))))))

;;;; Markdown backend tests

(ert-deftest plant-format-test-markdown-create-file ()
  "Markdown create-file should produce a .md file with a title header."
  (plant-format-test-with-temp-dir
    (let ((file (plant-format-create-file "my-spec" test-dir 'markdown)))
      (should (string-suffix-p ".md" file))
      (should (file-exists-p file))
      (with-temp-buffer
        (insert-file-contents file)
        (should (string-match-p "^# my-spec" (buffer-string)))))))

(ert-deftest plant-format-test-markdown-crossref ()
  "Markdown crossref should produce an inline code reference."
  (let ((result (plant-format-crossref "src/main.el" 10 20 'markdown)))
    (should (stringp result))
    (should (string-match-p "`src/main\\.el:L10-20`" result))))

(ert-deftest plant-format-test-markdown-crossref-source ()
  "Markdown crossref-source should include both a ref and a fenced code block."
  (let ((result (plant-format-crossref-source
                 "src/main.el" 10 20
                 "(defun foo ()\n  (bar))\n"
                 'markdown)))
    (should (string-match-p "`src/main\\.el:L10-20`" result))
    (should (string-match-p "```el" result))
    (should (string-match-p "(defun foo" result))
    (should (string-match-p "```" result))))

(ert-deftest plant-format-test-markdown-keyword-format ()
  "Markdown keyword-format should produce a markdown heading."
  (should (equal "## QUESTION"
                 (plant-format-keyword-format
                  '(:name "question" :keyword "QUESTION") 'markdown)))
  (should (equal "### RESPONSE"
                 (plant-format-keyword-format
                  '(:name "response" :keyword "RESPONSE" :subsection t) 'markdown))))

(ert-deftest plant-format-test-markdown-note-insert ()
  "Markdown note-insert should insert a heading into the target buffer."
  (with-temp-buffer
    (let ((target (current-buffer)))
      (plant-format-note-insert
       '(:keyword (:name "question" :keyword "QUESTION")
         :body "Why does this work?")
       target 'markdown)
      (should (string-match-p "## QUESTION Why does this work?"
                              (buffer-string))))))

;;;; Dispatch routing test

(ert-deftest plant-format-test-dispatch-routes-to-correct-backend ()
  "Dispatch should route to the correct backend based on resolution."
  (let ((plant-format-default "org")
        (plant-format nil))
    ;; Default should go to org
    (should (string-match-p "file:" (plant-format-crossref "test.el" 1 5)))
    ;; Explicit markdown override
    (should (string-match-p "`test\\.el" (plant-format-crossref "test.el" 1 5 'markdown)))))

(provide 'plant-format-test)
;;; plant-format-test.el ends here
