;;; plant-buffer-test.el --- Tests for plant-buffer -*- lexical-binding: t; -*-

;;; Commentary:

;; ERT tests for the plant status buffer, section rendering, and at-point helpers.

;;; Code:

(require 'ert)
(require 'plant-buffer)
(require 'plant-store)
(require 'plant-format-org)

;;;; Test helpers

(defmacro plant-buffer-test-with-env (&rest body)
  "Execute BODY with a temporary plant environment and a plant buffer."
  (declare (indent 0))
  `(let* ((plant-workspace-content-dir (make-temp-file "plant-buf-content-" t))
          (plant-store-directory (make-temp-file "plant-buf-store-" t))
          (plant-store--elisp-cache nil)
          (plant-store-backend 'elisp)
          (plant-format-default "org")
          (plant-format nil)
          (plant-buffer-name "*plant-test*"))
     (unwind-protect
         (progn ,@body)
       (when-let ((buf (get-buffer plant-buffer-name)))
         (kill-buffer buf))
       (delete-directory plant-workspace-content-dir t)
       (delete-directory plant-store-directory t))))

;;;; Refresh and rendering tests

(ert-deftest plant-buffer-test-refresh-empty ()
  "Refreshing with no workspaces should show empty state."
  (plant-buffer-test-with-env
    (with-current-buffer (get-buffer-create plant-buffer-name)
      (plant-buffer-mode)
      (plant-buffer-refresh)
      (let ((content (buffer-string)))
        (should (string-match-p "Plant" content))
        (should (string-match-p "No workspaces found" content))))))

(ert-deftest plant-buffer-test-refresh-with-workspace ()
  "Refreshing with a workspace should show its name and path."
  (plant-buffer-test-with-env
    (let* ((ws-dir (expand-file-name "my-ws" plant-workspace-content-dir)))
      (make-directory ws-dir t)
      (with-temp-file (expand-file-name "spec.org" ws-dir)
        (insert "#+TITLE: test\n"))
      (plant-store-workspace-save
       (list :id "my-ws" :name "My Workspace"
             :path ws-dir :registered-to nil
             :format nil :created "2026-03-24" :metadata ()))
      (with-current-buffer (get-buffer-create plant-buffer-name)
        (plant-buffer-mode)
        (plant-buffer-refresh)
        (let ((content (buffer-string)))
          (should (string-match-p "My Workspace" content))
          (should (string-match-p "spec\\.org" content)))))))

(ert-deftest plant-buffer-test-refresh-shows-registered-badge ()
  "Registered workspaces should show a registration badge."
  (plant-buffer-test-with-env
    (let ((ws-dir (expand-file-name "reg-ws" plant-workspace-content-dir)))
      (make-directory ws-dir t)
      (plant-store-workspace-save
       (list :id "reg-ws" :name "Registered WS"
             :path ws-dir :registered-to "/tmp/project"
             :format "org" :created "2026-03-24" :metadata ()))
      (with-current-buffer (get-buffer-create plant-buffer-name)
        (plant-buffer-mode)
        (plant-buffer-refresh)
        (let ((content (buffer-string)))
          (should (string-match-p "\\[registered:" content))
          (should (string-match-p "\\[org\\]" content)))))))

(ert-deftest plant-buffer-test-refresh-missing-dir ()
  "Workspace with missing directory should show (no files)."
  (plant-buffer-test-with-env
    (plant-store-workspace-save
     (list :id "gone" :name "Gone WS"
           :path "/nonexistent/path" :registered-to nil
           :format nil :created "2026-03-24" :metadata ()))
    (with-current-buffer (get-buffer-create plant-buffer-name)
      (plant-buffer-mode)
      (plant-buffer-refresh)
      (should (string-match-p "(no files)" (buffer-string))))))

;;;; At-point helper tests

(ert-deftest plant-buffer-test-workspace-at-point ()
  "Should return workspace plist when point is on a workspace section."
  (plant-buffer-test-with-env
    (let ((ws-dir (expand-file-name "at-pt" plant-workspace-content-dir)))
      (make-directory ws-dir t)
      (plant-store-workspace-save
       (list :id "at-pt" :name "At Point"
             :path ws-dir :registered-to nil
             :format nil :created "2026-03-24" :metadata ()))
      (with-current-buffer (get-buffer-create plant-buffer-name)
        (plant-buffer-mode)
        (plant-buffer-refresh)
        ;; Move to the workspace heading
        (goto-char (point-min))
        (search-forward "At Point")
        (let ((ws (plant-buffer--workspace-at-point)))
          (should ws)
          (should (equal "at-pt" (plist-get ws :id))))))))

(ert-deftest plant-buffer-test-file-at-point ()
  "Should return (ws . filepath) when point is on a file section."
  (plant-buffer-test-with-env
    (let ((ws-dir (expand-file-name "file-pt" plant-workspace-content-dir)))
      (make-directory ws-dir t)
      (with-temp-file (expand-file-name "notes.org" ws-dir)
        (insert "test\n"))
      (plant-store-workspace-save
       (list :id "file-pt" :name "File Point"
             :path ws-dir :registered-to nil
             :format nil :created "2026-03-24" :metadata ()))
      (with-current-buffer (get-buffer-create plant-buffer-name)
        (plant-buffer-mode)
        (plant-buffer-refresh)
        ;; Move to the file line
        (goto-char (point-min))
        (search-forward "notes.org")
        (let ((data (plant-buffer--file-at-point)))
          (should data)
          (should (string-suffix-p "notes.org" (cdr data))))))))

;;;; Mode tests

(ert-deftest plant-buffer-test-mode-derived ()
  "plant-buffer-mode should be derived from magit-section-mode."
  (plant-buffer-test-with-env
    (with-current-buffer (get-buffer-create plant-buffer-name)
      (plant-buffer-mode)
      (should (derived-mode-p 'magit-section-mode)))))

(ert-deftest plant-buffer-test-revert-buffer ()
  "Revert buffer function should be plant-buffer-refresh."
  (plant-buffer-test-with-env
    (with-current-buffer (get-buffer-create plant-buffer-name)
      (plant-buffer-mode)
      (should (eq revert-buffer-function #'plant-buffer-refresh)))))

(provide 'plant-buffer-test)
;;; plant-buffer-test.el ends here
