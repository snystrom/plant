;;; plant-test.el --- Minor mode and integration tests for plant -*- lexical-binding: t; -*-

;;; Commentary:

;; ERT tests for plant-mode (minor mode) and integration tests spanning
;; multiple subsystems.

;;; Code:

(require 'ert)
(require 'plant)
(require 'plant-store)
(require 'plant-format)
(require 'plant-format-org)
(require 'plant-format-markdown)
(require 'plant-workspace)
(require 'plant-note)

;;;; Test helpers

(defmacro plant-test-with-env (&rest body)
  "Execute BODY with a full temporary plant environment."
  (declare (indent 0))
  `(let* ((plant-workspace-content-dir (make-temp-file "plant-test-content-" t))
          (plant-store-directory (make-temp-file "plant-test-store-" t))
          (plant-store--elisp-cache nil)
          (plant-store-backend 'elisp)
          (plant-format-default "org")
          (plant-format nil)
          (plant-note--buffer-target nil)
          (plant-note--project-targets nil))
     (unwind-protect
         (progn ,@body)
       (delete-directory plant-workspace-content-dir t)
       (delete-directory plant-store-directory t))))

;;;; Minor mode tests

(ert-deftest plant-test-mode-lighter-with-workspace ()
  "Lighter should show workspace name when .plant.el exists."
  (plant-test-with-env
    (let* ((ws-dir (expand-file-name "specs" plant-workspace-content-dir)))
      (make-directory ws-dir t)
      (plant--write-config plant-workspace-content-dir
                           '(:workspace-dir "specs"))
      (let ((test-file (expand-file-name "test.org" ws-dir)))
        (with-temp-file test-file (insert "test"))
        (let ((buf (find-file-noselect test-file)))
          (unwind-protect
              (with-current-buffer buf
                (should (equal " Plant:specs" (plant-mode--lighter))))
            (kill-buffer buf)))))))

(ert-deftest plant-test-mode-lighter-without-workspace ()
  "Lighter should show just Plant when no .plant.el exists."
  (let ((default-directory temporary-file-directory))
    (with-temp-buffer
      (should (equal " Plant" (plant-mode--lighter))))))

(ert-deftest plant-test-mode-activates-with-plant-el ()
  "plant-mode should activate when .plant.el ancestor exists."
  (plant-test-with-env
    (let* ((ws-dir (expand-file-name "specs" plant-workspace-content-dir)))
      (make-directory ws-dir t)
      (plant--write-config plant-workspace-content-dir
                           '(:workspace-dir "specs"))
      (let ((test-file (expand-file-name "test.org" ws-dir)))
        (with-temp-file test-file (insert "test"))
        (let ((buf (find-file-noselect test-file)))
          (unwind-protect
              (with-current-buffer buf
                (plant-mode--maybe-activate)
                (should plant-mode))
            (kill-buffer buf)))))))

(ert-deftest plant-test-mode-does-not-activate-without ()
  "plant-mode should not activate when no .plant.el exists."
  (let ((test-file (make-temp-file "plant-no-config-" nil ".el")))
    (unwind-protect
        (let ((buf (find-file-noselect test-file)))
          (unwind-protect
              (with-current-buffer buf
                (plant-mode--maybe-activate)
                (should-not plant-mode))
            (kill-buffer buf)))
      (delete-file test-file))))

(ert-deftest plant-test-mode-keymap-empty ()
  "plant-mode-map ships with no default bindings.
This is a design assertion: users configure their own bindings."
  (should (equal (make-sparse-keymap) plant-mode-map)))

;;;; Integration tests

(ert-deftest plant-test-integration-create-and-note ()
  "Full flow: create workspace, create note target, insert note."
  (plant-test-with-env
    ;; Create workspace
    (let ((buf (plant-workspace-create "Integration Test")))
      (unwind-protect
          (progn
            ;; Verify workspace exists
            (let ((ws (plant-store-workspace-get "integration-test")))
              (should ws)
              (should (file-directory-p (plist-get ws :path)))

              ;; Create a note target in the workspace
              (let* ((ws-path (plist-get ws :path))
                     (target-file (plant-format-create-file "review" ws-path)))
                (should (file-exists-p target-file))

                ;; Set as buffer target and insert a note
                (with-temp-buffer
                  (setq plant-note--buffer-target target-file)
                  (plant-note-insert "question" "Does this approach scale?")

                  ;; Verify note was inserted
                  (let ((target-buf (find-buffer-visiting target-file)))
                    (should target-buf)
                    (with-current-buffer target-buf
                      (let ((content (buffer-string)))
                        (should (string-match-p "QUESTION" content))
                        (should (string-match-p "Does this approach scale?" content))))
                    (kill-buffer target-buf))))))
        (when (buffer-live-p buf)
          (kill-buffer buf))))))

(ert-deftest plant-test-integration-crossref-format ()
  "Crossref output should be format-backend-specific."
  (plant-test-with-env
    ;; Org crossref
    (let ((org-ref (plant-format-crossref "src/app.el" 10 25 'org)))
      (should (string-match-p "file:" org-ref))
      (should (string-match-p "L10-25" org-ref)))
    ;; Markdown crossref
    (let ((md-ref (plant-format-crossref "src/app.el" 10 25 'markdown)))
      (should (string-match-p "`src/app\\.el:L10-25`" md-ref)))))

(ert-deftest plant-test-integration-workspace-store-roundtrip ()
  "Workspace created via plant-workspace-create should be retrievable from store."
  (plant-test-with-env
    (let ((buf (plant-workspace-create "Store Test")))
      (unwind-protect
          (let ((ws-list (plant-store-workspace-list)))
            (should (= 1 (length ws-list)))
            (should (equal "Store Test" (plist-get (car ws-list) :name))))
        (when (buffer-live-p buf)
          (kill-buffer buf))))))

(provide 'plant-test)
;;; plant-test.el ends here
