;;; plant-workspace-test.el --- Tests for plant-workspace -*- lexical-binding: t; -*-

;;; Commentary:

;; ERT tests for plant workspace management.

;;; Code:

(require 'ert)
(require 'plant-workspace)
(require 'plant-store)
(require 'plant-format-org)

;;;; Test helpers

(defmacro plant-workspace-test-with-env (&rest body)
  "Execute BODY with a temporary plant environment.
Sets up temp content dir, store dir, and format backend."
  (declare (indent 0))
  `(let* ((plant-workspace-content-dir (make-temp-file "plant-ws-content-" t))
          (plant-store-directory (make-temp-file "plant-ws-store-" t))
          (plant-store--elisp-cache nil)
          (plant-store-backend 'elisp)
          (plant-format-default "org")
          (plant-format nil))
     (unwind-protect
         (progn ,@body)
       (delete-directory plant-workspace-content-dir t)
       (delete-directory plant-store-directory t))))

;;;; Slug tests

(ert-deftest plant-workspace-test-slug ()
  "Slug should downcase and replace non-alphanumeric chars with hyphens."
  (should (equal "my-feature" (plant-workspace--slug "My Feature")))
  (should (equal "hello-world" (plant-workspace--slug "Hello World!")))
  (should (equal "test-123" (plant-workspace--slug "  Test 123  ")))
  (should (equal "a-b-c" (plant-workspace--slug "a---b---c"))))

;;;; Create tests

(ert-deftest plant-workspace-test-create ()
  "Creating a workspace should create directory, file, and store record."
  (plant-workspace-test-with-env
    (let ((buf (plant-workspace-create "Test Feature")))
      (unwind-protect
          (progn
            ;; Directory created
            (should (file-directory-p
                     (expand-file-name "test-feature" plant-workspace-content-dir)))
            ;; File created
            (should (file-exists-p
                     (expand-file-name "test-feature/test-feature.org"
                                       plant-workspace-content-dir)))
            ;; Store record saved
            (let ((ws (plant-store-workspace-get "test-feature")))
              (should ws)
              (should (equal (plist-get ws :name) "Test Feature"))
              (should (null (plist-get ws :registered-to)))))
        (when (buffer-live-p buf)
          (kill-buffer buf))))))

(ert-deftest plant-workspace-test-create-duplicate-errors ()
  "Creating a workspace with a name that already has a directory should error."
  (plant-workspace-test-with-env
    (make-directory (expand-file-name "dupe" plant-workspace-content-dir))
    (should-error (plant-workspace-create "Dupe") :type 'user-error)))

;;;; Register / unregister tests

(ert-deftest plant-workspace-test-register-and-ingest ()
  "Registering should move the workspace; ingesting should move it back."
  (plant-workspace-test-with-env
    (let* ((project-dir (make-temp-file "plant-project-" t))
           (buf nil))
      (unwind-protect
          (progn
            ;; Set up dir-locals in the project
            (with-temp-file (expand-file-name ".dir-locals.el" project-dir)
              (insert "((nil . ((plant-workspace-dir . \"specs/\"))))\n"))
            ;; Create a workspace
            (setq buf (plant-workspace-create "Reg Test"))
            (when (buffer-live-p buf) (kill-buffer buf))
            ;; Register it
            (plant-workspace-register "reg-test" project-dir)
            ;; Verify: moved to project
            (let* ((ws (plant-store-workspace-get "reg-test"))
                   (dest (expand-file-name "specs" project-dir)))
              (should (plist-get ws :registered-to))
              (should (file-directory-p dest))
              (should-not (file-directory-p
                           (expand-file-name "reg-test"
                                             plant-workspace-content-dir))))
            ;; Ingest it back to content dir
            (plant-workspace-ingest "reg-test")
            ;; Verify: moved back, no longer registered
            (let ((ws (plant-store-workspace-get "reg-test")))
              (should ws)
              (should (null (plist-get ws :registered-to)))
              (should (file-directory-p
                       (expand-file-name "reg-test"
                                         plant-workspace-content-dir)))))
        (delete-directory project-dir t)))))

(ert-deftest plant-workspace-test-unregister-leaves-files ()
  "Unregistering should remove store record but leave files in place."
  (plant-workspace-test-with-env
    (let* ((project-dir (make-temp-file "plant-project-unreg-" t))
           (buf nil))
      (unwind-protect
          (progn
            (with-temp-file (expand-file-name ".dir-locals.el" project-dir)
              (insert "((nil . ((plant-workspace-dir . \"specs/\"))))\n"))
            (setq buf (plant-workspace-create "Unreg Test"))
            (when (buffer-live-p buf) (kill-buffer buf))
            (plant-workspace-register "unreg-test" project-dir)
            (let ((dest (expand-file-name "specs" project-dir)))
              (should (file-directory-p dest))
              ;; Unregister — leaves files, removes from store
              (plant-workspace-unregister "unreg-test")
              (should (null (plant-store-workspace-get "unreg-test")))
              (should (file-directory-p dest))))
        (delete-directory project-dir t)))))

(ert-deftest plant-workspace-test-register-no-dir-locals-errors ()
  "Registering to a project without plant-workspace-dir should error."
  (plant-workspace-test-with-env
    (let* ((project-dir (make-temp-file "plant-project-no-dl-" t))
           (buf nil))
      (unwind-protect
          (progn
            (setq buf (plant-workspace-create "No DL Test"))
            (when (buffer-live-p buf) (kill-buffer buf))
            (should-error
             (plant-workspace-register "no-dl-test" project-dir)
             :type 'user-error))
        (delete-directory project-dir t)))))

;;;; Spin-out tests

(ert-deftest plant-workspace-test-spin-out ()
  "Spinning out a subdirectory should create a new workspace and move the subdir."
  (plant-workspace-test-with-env
    (let ((buf nil))
      (unwind-protect
          (progn
            ;; Create workspace with a subdirectory
            (setq buf (plant-workspace-create "Parent"))
            (when (buffer-live-p buf) (kill-buffer buf))
            (let ((subdir (expand-file-name "child"
                                            (expand-file-name "parent"
                                                              plant-workspace-content-dir))))
              (make-directory subdir t)
              (with-temp-file (expand-file-name "child-spec.org" subdir)
                (insert "#+TITLE: Child\n"))
              ;; Call the non-interactive core directly
              (let ((ws (plant-store-workspace-get "parent")))
                (plant-workspace--do-spin-out ws "child" "Child Feature"))
              ;; Verify new workspace exists
              (let ((child-ws (plant-store-workspace-get "child-feature")))
                (should child-ws)
                (should (file-directory-p (plist-get child-ws :path)))
                (should (file-exists-p
                         (expand-file-name "child-spec.org"
                                           (plist-get child-ws :path)))))
              ;; Verify subdir removed from parent
              (should-not (file-directory-p subdir))))))))

;;;; Content dir validation

(ert-deftest plant-workspace-test-require-content-dir ()
  "Operations should error when plant-workspace-content-dir is nil."
  (let ((plant-workspace-content-dir nil))
    (should-error (plant-workspace-create "test") :type 'user-error)))

;;;; List tests

(ert-deftest plant-workspace-test-list-empty-errors ()
  "Listing with no workspaces should error."
  (plant-workspace-test-with-env
    (should-error (plant-workspace-list) :type 'user-error)))

(provide 'plant-workspace-test)
;;; plant-workspace-test.el ends here
