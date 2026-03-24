;;; plant-store-test.el --- Tests for plant-store -*- lexical-binding: t; -*-

;;; Commentary:

;; ERT tests for the plant store interface and elisp backend.

;;; Code:

(require 'ert)
(require 'plant-store)

;;;; Test helpers

(defmacro plant-store-test-with-temp-store (&rest body)
  "Execute BODY with a temporary store directory.
Sets up a fresh store and tears it down after."
  (declare (indent 0))
  `(let* ((plant-store-directory (make-temp-file "plant-store-test-" t))
          (plant-store--elisp-cache nil)
          (plant-store-backend 'elisp))
     (unwind-protect
         (progn ,@body)
       (delete-directory plant-store-directory t))))

;;;; Workspace CRUD tests

(ert-deftest plant-store-test-workspace-save-and-get ()
  "Saving a workspace and retrieving it by id should return the same data."
  (plant-store-test-with-temp-store
    (let ((ws '(:id "test-ws" :name "test-ws" :path "/tmp/test-ws"
                :registered-to nil :format nil :created "2026-03-24"
                :metadata ())))
      (plant-store-workspace-save ws)
      (let ((result (plant-store-workspace-get "test-ws")))
        (should result)
        (should (equal (plist-get result :id) "test-ws"))
        (should (equal (plist-get result :name) "test-ws"))
        (should (equal (plist-get result :path) "/tmp/test-ws"))))))

(ert-deftest plant-store-test-workspace-get-nonexistent ()
  "Getting a non-existent workspace should return nil."
  (plant-store-test-with-temp-store
    (should (null (plant-store-workspace-get "does-not-exist")))))

(ert-deftest plant-store-test-workspace-list ()
  "Listing workspaces should return all saved workspaces."
  (plant-store-test-with-temp-store
    (plant-store-workspace-save '(:id "ws-1" :name "ws-1" :path "/tmp/ws-1"))
    (plant-store-workspace-save '(:id "ws-2" :name "ws-2" :path "/tmp/ws-2"))
    (let ((result (plant-store-workspace-list)))
      (should (= 2 (length result)))
      (should (cl-find "ws-1" result :key (lambda (ws) (plist-get ws :id)) :test #'equal))
      (should (cl-find "ws-2" result :key (lambda (ws) (plist-get ws :id)) :test #'equal)))))

(ert-deftest plant-store-test-workspace-list-empty ()
  "Listing workspaces on an empty store should return nil."
  (plant-store-test-with-temp-store
    (should (null (plant-store-workspace-list)))))

(ert-deftest plant-store-test-workspace-save-overwrite ()
  "Saving a workspace with an existing id should overwrite it."
  (plant-store-test-with-temp-store
    (plant-store-workspace-save '(:id "ws-1" :name "ws-1" :path "/tmp/old"))
    (plant-store-workspace-save '(:id "ws-1" :name "ws-1" :path "/tmp/new"))
    (let ((result (plant-store-workspace-get "ws-1")))
      (should (equal (plist-get result :path) "/tmp/new")))
    (should (= 1 (length (plant-store-workspace-list))))))

(ert-deftest plant-store-test-workspace-delete ()
  "Deleting a workspace should remove it from the store."
  (plant-store-test-with-temp-store
    (plant-store-workspace-save '(:id "ws-1" :name "ws-1" :path "/tmp/ws-1"))
    (plant-store-workspace-delete "ws-1")
    (should (null (plant-store-workspace-get "ws-1")))
    (should (null (plant-store-workspace-list)))))

(ert-deftest plant-store-test-workspace-delete-nonexistent ()
  "Deleting a non-existent workspace should not error."
  (plant-store-test-with-temp-store
    (plant-store-workspace-delete "does-not-exist")
    (should (null (plant-store-workspace-list)))))

(ert-deftest plant-store-test-workspace-requires-id ()
  "Saving a workspace without :id should signal an error."
  (plant-store-test-with-temp-store
    (should-error (plant-store-workspace-save '(:name "no-id" :path "/tmp/no-id")))))

;;;; Generic key-value tests

(ert-deftest plant-store-test-get-put ()
  "Putting and getting a value should round-trip."
  (plant-store-test-with-temp-store
    (plant-store-put "my-key" "my-value")
    (should (equal (plant-store-get "my-key") "my-value"))))

(ert-deftest plant-store-test-get-nonexistent ()
  "Getting a non-existent key should return nil."
  (plant-store-test-with-temp-store
    (should (null (plant-store-get "no-such-key")))))

(ert-deftest plant-store-test-put-overwrite ()
  "Putting a key that already exists should overwrite the value."
  (plant-store-test-with-temp-store
    (plant-store-put "key" "old")
    (plant-store-put "key" "new")
    (should (equal (plant-store-get "key") "new"))))

(ert-deftest plant-store-test-put-complex-value ()
  "Putting a complex value (list, plist) should round-trip."
  (plant-store-test-with-temp-store
    (let ((val '(:a 1 :b (2 3) :c "hello")))
      (plant-store-put "complex" val)
      (should (equal (plant-store-get "complex") val)))))

;;;; Persistence tests

(ert-deftest plant-store-test-persistence-survives-cache-clear ()
  "Data should persist on disk and survive a cache clear."
  (plant-store-test-with-temp-store
    (plant-store-workspace-save '(:id "persistent" :name "persistent" :path "/tmp/p"))
    (plant-store-put "persist-key" "persist-val")
    ;; Clear the in-memory cache to force re-read from disk
    (setq plant-store--elisp-cache nil)
    (let ((ws (plant-store-workspace-get "persistent")))
      (should ws)
      (should (equal (plist-get ws :id) "persistent")))
    (should (equal (plant-store-get "persist-key") "persist-val"))))

(ert-deftest plant-store-test-store-file-created ()
  "The store file should be created on first write."
  (plant-store-test-with-temp-store
    (should-not (file-exists-p (plant-store--elisp-file)))
    (plant-store-put "trigger" "write")
    (should (file-exists-p (plant-store--elisp-file)))))

;;;; Directory auto-creation test

(ert-deftest plant-store-test-directory-auto-created ()
  "The store directory should be auto-created if missing."
  (let* ((parent (make-temp-file "plant-store-parent-" t))
         (plant-store-directory (expand-file-name "nested/store" parent))
         (plant-store--elisp-cache nil)
         (plant-store-backend 'elisp))
    (unwind-protect
        (progn
          (should-not (file-directory-p plant-store-directory))
          (plant-store-put "trigger" "create-dir")
          (should (file-directory-p plant-store-directory)))
      (delete-directory parent t))))

;;;; Backend registry tests

(ert-deftest plant-store-test-missing-backend-errors ()
  "Using an unregistered backend should signal an error."
  (let ((plant-store-backend 'nonexistent)
        (plant-store--elisp-cache nil))
    (should-error (plant-store-workspace-list))))

(ert-deftest plant-store-test-register-incomplete-backend-errors ()
  "Registering a backend with missing keys should signal an error."
  (should-error
   (plant-store-register-backend 'incomplete
     :workspace-get #'ignore
     :workspace-list #'ignore)))

;;;; Nil value semantics tests

(ert-deftest plant-store-test-put-nil-value ()
  "Putting nil as a value should round-trip as nil.
Note: nil values are indistinguishable from missing keys via `plant-store-get'."
  (plant-store-test-with-temp-store
    (plant-store-put "key" nil)
    (should (null (plant-store-get "key")))))

;;;; Corrupted store recovery tests

(ert-deftest plant-store-test-corrupted-file-recovers ()
  "A corrupted store file should warn and initialize an empty store."
  (plant-store-test-with-temp-store
    ;; Write garbage to the store file
    (plant-store--ensure-directory)
    (with-temp-file (plant-store--elisp-file)
      (insert "(((:broken malformed"))
    ;; Loading should recover gracefully, not signal an error
    (setq plant-store--elisp-cache nil)
    (plant-store-put "after-corruption" "works")
    (should (equal (plant-store-get "after-corruption") "works"))))

(provide 'plant-store-test)
;;; plant-store-test.el ends here
