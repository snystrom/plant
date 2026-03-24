;;; plant-note-test.el --- Tests for plant-note -*- lexical-binding: t; -*-

;;; Commentary:

;; ERT tests for the plant note (annotation) system.

;;; Code:

(require 'ert)
(require 'plant-note)
(require 'plant-format-org)
(require 'plant-format-markdown)

;;;; Test helpers

(defmacro plant-note-test-with-env (&rest body)
  "Execute BODY with a clean note environment."
  (declare (indent 0))
  `(let ((plant-note--buffer-target nil)
         (plant-note--project-targets nil)
         (plant-format-default "org")
         (plant-format nil))
     ,@body))

;;;; Keyword registry tests

(ert-deftest plant-note-test-builtin-keywords-registered ()
  "Built-in keywords should be registered at load time."
  (should (plant-note--keyword-get "question"))
  (should (plant-note--keyword-get "blocking"))
  (should (plant-note--keyword-get "response"))
  (should (plant-note--keyword-get "todo")))

(ert-deftest plant-note-test-keyword-register-custom ()
  "Custom keywords should be registerable."
  (let ((plant-note-keywords (copy-alist plant-note-keywords)))
    (plant-note-keyword-register :name "approved" :keyword "APPROVED")
    (let ((kw (plant-note--keyword-get "approved")))
      (should kw)
      (should (equal (plist-get kw :keyword) "APPROVED")))))

(ert-deftest plant-note-test-keyword-register-requires-fields ()
  "Keyword registration without :name or :keyword should error."
  (should-error (plant-note-keyword-register :name "test"))
  (should-error (plant-note-keyword-register :keyword "TEST")))

(ert-deftest plant-note-test-keyword-subsection ()
  "Response keyword should have :subsection t."
  (let ((kw (plant-note--keyword-get "response")))
    (should (plist-get kw :subsection))))

(ert-deftest plant-note-test-keyword-names ()
  "Should list all registered keyword names."
  (let ((names (plant-note--keyword-names)))
    (should (member "question" names))
    (should (member "blocking" names))
    (should (member "response" names))
    (should (member "todo" names))))

;;;; Target resolution tests

(ert-deftest plant-note-test-target-buffer-local ()
  "Buffer-local target should take precedence."
  (with-temp-buffer
    (setq plant-note--buffer-target "/tmp/buf-target.org")
    (should (equal "/tmp/buf-target.org" (plant-note--resolve-target)))))

(ert-deftest plant-note-test-target-no-target-errors ()
  "Resolving target with nothing set should error."
  (plant-note-test-with-env
    (with-temp-buffer
      (should-error (plant-note--resolve-target) :type 'user-error))))

;;;; Note insertion tests (org)

(ert-deftest plant-note-test-insert-org-question ()
  "Inserting a QUESTION note should produce correct org output."
  (plant-note-test-with-env
    (with-temp-buffer
      (let ((target (current-buffer))
            (target-file (make-temp-file "plant-note-target-" nil ".org")))
        (unwind-protect
            (progn
              (setq plant-note--buffer-target target-file)
              ;; Write to the temp buffer directly for testing
              (plant-format-note-insert
               '(:keyword (:name "question" :keyword "QUESTION")
                 :body "Why is this needed?")
               target 'org)
              (let ((content (buffer-string)))
                (should (string-match-p "\\*\\* QUESTION Why is this needed?" content))))
          (delete-file target-file))))))

(ert-deftest plant-note-test-insert-org-response-subsection ()
  "Inserting a RESPONSE note should produce a deeper heading."
  (plant-note-test-with-env
    (with-temp-buffer
      (plant-format-note-insert
       '(:keyword (:name "response" :keyword "RESPONSE" :subsection t)
         :body "Addressed in commit abc123")
       (current-buffer) 'org)
      (should (string-match-p "\\*\\*\\* RESPONSE" (buffer-string))))))

(ert-deftest plant-note-test-insert-with-crossref ()
  "Inserting a note with crossref should include the reference."
  (plant-note-test-with-env
    (with-temp-buffer
      (let ((ref (plant-format-crossref "src/foo.el" 10 20 'org)))
        (plant-format-note-insert
         `(:keyword (:name "blocking" :keyword "BLOCKING")
           :body "Needs refactor"
           :crossref ,ref)
         (current-buffer) 'org)
        (let ((content (buffer-string)))
          (should (string-match-p "BLOCKING" content))
          (should (string-match-p "file:src/foo\\.el" content)))))))

;;;; Note insertion tests (markdown)

(ert-deftest plant-note-test-insert-markdown-question ()
  "Inserting a QUESTION note in markdown should produce ## heading."
  (plant-note-test-with-env
    (with-temp-buffer
      (plant-format-note-insert
       '(:keyword (:name "question" :keyword "QUESTION")
         :body "Why?")
       (current-buffer) 'markdown)
      (should (string-match-p "## QUESTION Why?" (buffer-string))))))

;;;; Crossref path computation tests

(ert-deftest plant-note-test-crossref-org-format ()
  "Org crossref should format correctly."
  (let ((ref (plant-format-crossref "src/main.el" 5 15 'org)))
    (should (string-match-p "file:src/main\\.el::5" ref))
    (should (string-match-p "L5-15" ref))))

(ert-deftest plant-note-test-crossref-markdown-format ()
  "Markdown crossref should format correctly."
  (let ((ref (plant-format-crossref "src/main.el" 5 15 'markdown)))
    (should (string-match-p "`src/main\\.el:L5-15`" ref))))

;;;; Crossref-source tests

(ert-deftest plant-note-test-crossref-source-includes-text ()
  "Crossref-source should include the source text."
  (let ((ref (plant-format-crossref-source
              "src/foo.el" 1 3
              "(defun foo ()\n  (bar))\n"
              'org)))
    (should (string-match-p "(defun foo" ref))
    (should (string-match-p "BEGIN_SRC" ref))))

(ert-deftest plant-note-test-crossref-source-markdown ()
  "Markdown crossref-source should use fenced code blocks."
  (let ((ref (plant-format-crossref-source
              "src/foo.py" 1 3
              "def foo():\n    bar()\n"
              'markdown)))
    (should (string-match-p "```py" ref))
    (should (string-match-p "def foo" ref))))

(provide 'plant-note-test)
;;; plant-note-test.el ends here
