;;; my-agent-dash-test.el --- agent dashboard tests -*- lexical-binding: t; -*-
;; Runs without agent-shell installed: every agent-shell entry point the
;; dashboard touches is stubbed, so these test our logic, not agent-shell's.
(require 'ert)
(require 'cl-lib)
(load (expand-file-name "../lisp/my-agent-dash.el"
                        (file-name-directory (or load-file-name buffer-file-name)))
      nil t)

(defmacro my/agent-dash-test-with-state (&rest body)
  "Run BODY with sticky state isolated in a temporary file."
  (declare (indent 0))
  `(let* ((my/agent-dash--loaded t)
          (my/agent-dash-state-file (make-temp-file "agent-dash-state"))
          (my/agent-dash-who nil)
          (my/agent-dash-where nil)
          (my/agent-dash--rows nil))
     (unwind-protect (progn ,@body)
       (delete-file my/agent-dash-state-file))))

(ert-deftest my/agent-dash-ranks-attention-first ()
  (should (equal '(blocked busy ready dead)
                 (seq-sort-by #'my/agent-dash--rank #'<
                              '(ready dead blocked busy)))))

(ert-deftest my/agent-dash-entries-put-blocked-first-and-number-rows ()
  (let* ((ready (generate-new-buffer "ready"))
         (blocked (generate-new-buffer "blocked"))
         (busy (generate-new-buffer "busy"))
         (statuses (list (cons ready 'ready)
                         (cons blocked 'blocked)
                         (cons busy 'busy))))
    (unwind-protect
        (my/agent-dash-test-with-state
          (cl-letf (((symbol-function 'agent-shell-buffers)
                     (lambda () (list ready blocked busy)))
                    ((symbol-function 'my/agent-dash--status)
                     (lambda (buffer) (alist-get buffer statuses))))
            (let ((entries (my/agent-dash--entries)))
              ;; Blocked, then working, then ready -- herd dash's order.
              (should (equal (list blocked busy ready) (mapcar #'car entries)))
              (should (equal (list blocked busy ready) my/agent-dash--rows))
              ;; Row numbers follow display order, so the digit keys match.
              (should (equal '("1" "2" "3")
                             (mapcar (lambda (entry)
                                       (substring-no-properties (aref (cadr entry) 0)))
                                     entries)))
              (should (string-match-p "blocked"
                                      (substring-no-properties
                                       (aref (cadr (car entries)) 1)))))))
      (mapc #'kill-buffer (list ready blocked busy)))))

(ert-deftest my/agent-dash-entries-keep-recency-within-a-status ()
  (let* ((first (generate-new-buffer "first"))
         (second (generate-new-buffer "second")))
    (unwind-protect
        (my/agent-dash-test-with-state
          (cl-letf (((symbol-function 'agent-shell-buffers)
                     (lambda () (list first second)))
                    ((symbol-function 'my/agent-dash--status)
                     (lambda (_buffer) 'ready)))
            (should (equal (list first second)
                           (mapcar #'car (my/agent-dash--entries))))))
      (mapc #'kill-buffer (list first second)))))

(ert-deftest my/agent-dash-project-keeps-last-two-components ()
  (let ((buffer (generate-new-buffer "shell")))
    (unwind-protect
        (cl-letf (((symbol-function 'agent-shell-cwd)
                   (lambda () "/home/user/src/deep/project/")))
          (should (equal "deep/project" (my/agent-dash--project buffer)))
          (cl-letf (((symbol-function 'agent-shell-cwd) (lambda () "/srv/")))
            (should (equal "srv" (my/agent-dash--project buffer)))))
      (kill-buffer buffer))))

(ert-deftest my/agent-dash-state-round-trips ()
  (my/agent-dash-test-with-state
    (setq my/agent-dash-who 'codex)
    (setq my/agent-dash-where "/tmp/work/")
    (my/agent-dash--save-state)
    (setq my/agent-dash-who nil
          my/agent-dash-where nil
          my/agent-dash--loaded nil)
    (my/agent-dash--load-state)
    (should (eq 'codex my/agent-dash-who))
    (should (equal "/tmp/work/" my/agent-dash-where))))

(ert-deftest my/agent-dash-spawn-starts-in-where-and-submits-task ()
  (my/agent-dash-test-with-state
    (let ((started nil)
          (inserted nil)
          (shell (generate-new-buffer "spawned")))
      (unwind-protect
          (cl-letf (((symbol-function 'agent-shell-buffers) (lambda () nil))
                    ((symbol-function 'agent-shell--new-shell)
                     (lambda (&rest arguments) (setq started arguments) shell))
                    ((symbol-function 'agent-shell-insert)
                     (lambda (&rest arguments) (setq inserted arguments))))
            (setq my/agent-dash-where temporary-file-directory)
            (my/agent-dash-spawn "  fix the parser  ")
            (should (equal (file-name-as-directory temporary-file-directory)
                           (plist-get started :location)))
            (should (plist-get started :no-display))
            (should (null (plist-get started :config)))
            ;; Task is trimmed, sent to the new shell, and submitted.
            (should (equal "fix the parser" (plist-get inserted :text)))
            (should (eq shell (plist-get inserted :shell-buffer)))
            (should (plist-get inserted :submit))
            (should (plist-get inserted :no-focus)))
        (kill-buffer shell)))))

(ert-deftest my/agent-dash-spawn-refuses-empty-task-and-missing-directory ()
  (my/agent-dash-test-with-state
    (cl-letf (((symbol-function 'agent-shell-buffers) (lambda () nil))
              ((symbol-function 'agent-shell--new-shell)
               (lambda (&rest _) (error "Should not start a shell")))
              ((symbol-function 'agent-shell-insert) (lambda (&rest _) nil)))
      (should (string-match-p
               "No task given"
               (cadr (should-error (my/agent-dash-spawn "   ") :type 'user-error))))
      (setq my/agent-dash-where "/nonexistent-agent-dash-dir/")
      (should (string-match-p
               "not a directory"
               (cadr (should-error (my/agent-dash-spawn "do a thing")
                                   :type 'user-error)))))))

(ert-deftest my/agent-dash-cycle-where-advances-and-wraps ()
  (my/agent-dash-test-with-state
    (cl-letf (((symbol-function 'agent-shell-buffers) (lambda () nil))
              ((symbol-function 'project-known-project-roots)
               (lambda () '("/a/one/" "/a/two/"))))
      (my/agent-dash-cycle-where)
      (should (equal "/a/one/" my/agent-dash-where))
      (my/agent-dash-cycle-where)
      (should (equal "/a/two/" my/agent-dash-where))
      (my/agent-dash-cycle-where)
      (should (equal "/a/one/" my/agent-dash-where)))))

(ert-deftest my/agent-dash-digit-visits-that-row ()
  (let ((first (generate-new-buffer "first"))
        (second (generate-new-buffer "second"))
        (visited nil))
    (unwind-protect
        (cl-letf (((symbol-function 'pop-to-buffer)
                   (lambda (buffer &rest _) (setq visited buffer))))
          (let ((my/agent-dash--rows (list first second)))
            (let ((last-command-event ?2))
              (my/agent-dash-visit-nth))
            (should (eq second visited))
            (let ((last-command-event ?9))
              (should-error (my/agent-dash-visit-nth) :type 'user-error))))
      (mapc #'kill-buffer (list first second)))))

(ert-deftest my/agent-dash-header-counts-every-status ()
  (my/agent-dash-test-with-state
    (let ((blocked (generate-new-buffer "blocked"))
          (busy (generate-new-buffer "busy")))
      (unwind-protect
          (cl-letf (((symbol-function 'my/agent-dash--status)
                     (lambda (buffer) (if (eq buffer blocked) 'blocked 'busy))))
            (setq my/agent-dash--rows (list blocked busy))
            (let ((header (substring-no-properties (my/agent-dash--header))))
              (should (string-match-p "2  agents" header))
              (should (string-match-p "1  working" header))
              (should (string-match-p "1  blocked" header))
              (should (string-match-p "0  ready" header))))
        (mapc #'kill-buffer (list blocked busy))))))

;;; my-agent-dash-test.el ends here
