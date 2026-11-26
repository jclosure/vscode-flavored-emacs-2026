;;; my-agent-tools.el --- Lazy, user-local ACP tools -*- lexical-binding: t; -*-

;;; Commentary:
;; Node.js 22+ (including npm) is the only system prerequisite.  Install ACP
;; tools only when selected, never during Emacs startup.  Invoke JavaScript
;; through node directly: Windows .cmd shims are not process executables.

;;; Code:
(require 'cl-lib)
(require 'map)
(require 'subr-x)

(defvar my/agent-tools-directory
  (expand-file-name "var/agent-tools/" user-emacs-directory)
  "Private npm prefix for agent-shell tools; no administrator access needed.")

(defun my/agent-tools-add-path (directory)
  "Add existing DIRECTORY to both executable search paths, without duplicates."
  (when (and directory (file-directory-p directory))
    (add-to-list 'exec-path directory)
    (let ((paths (parse-colon-path (or (getenv "PATH") ""))))
      (unless (member (file-name-as-directory directory)
                      (mapcar #'file-name-as-directory (delq nil paths)))
        (setenv "PATH" (concat directory path-separator (getenv "PATH")))))))

(defun my/agent-tools-node ()
  "Find a supported Node.js runtime, including common GUI installation paths."
  (dolist (directory
           (list (expand-file-name "~/.local/bin")
                 "/opt/homebrew/bin" "/usr/local/bin"
                 (when-let* ((root (getenv "ProgramFiles")))
                   (expand-file-name "nodejs" root))
                 (when-let* ((root (getenv "APPDATA")))
                   (expand-file-name "npm" root))))
    (my/agent-tools-add-path directory))
  (let ((node (executable-find "node")))
    (unless (and node
                 (with-temp-buffer
                   (and (eq 0 (process-file node nil t nil "--version"))
                        (goto-char (point-min))
                        (looking-at "v\\([0-9]+\\)")
                        (>= (string-to-number (match-string 1)) 22))))
      (user-error "Agent tools need Node.js 22+ with npm: install Node LTS from https://nodejs.org and restart Emacs"))
    (my/agent-tools-add-path (file-name-directory node))
    node))

(defun my/agent-tools-npm-cli (node)
  "Find npm's JavaScript entry point relative to NODE or the npm launcher."
  (let* ((npm (or (executable-find "npm") (executable-find "npm.cmd")))
         (node-dir (file-name-directory (file-truename node)))
         (candidates
          (list (and npm (file-truename npm))
                (expand-file-name "node_modules/npm/bin/npm-cli.js" node-dir)
                (expand-file-name "../lib/node_modules/npm/bin/npm-cli.js" node-dir)
                (and npm (expand-file-name "node_modules/npm/bin/npm-cli.js"
                                           (file-name-directory npm))))))
    (or (cl-find-if (lambda (file)
                      (and file (string-suffix-p ".js" file)
                           (file-regular-p file)))
                    candidates)
        (user-error "npm not found: install Node LTS including npm from https://nodejs.org"))))

(defun my/agent-tools-install (node package entry)
  "Install PACKAGE using NODE if its relative ENTRY is missing; return ENTRY."
  (let ((file (expand-file-name (concat "node_modules/" entry)
                                my/agent-tools-directory)))
    (unless (file-regular-p file)
      (let ((npm (my/agent-tools-npm-cli node))
            (buffer (get-buffer-create "*agent-tools-install*"))
            ;; Never run npm in a project (or a TRAMP directory).
            (default-directory (file-name-as-directory
                                (expand-file-name "~"))))
        (with-current-buffer buffer (erase-buffer))
        (message "Installing %s for agent-shell..." package)
        (unless (eq 0 (process-file node nil buffer t npm "install"
                                    "--prefix" my/agent-tools-directory
                                    "--no-audit" "--no-fund" "--engine-strict"
                                    "--" package))
          (display-buffer buffer)
          (user-error "Installing %s failed; see *agent-tools-install*; retry to try again" package))))
    (unless (file-regular-p file)
      (user-error "Package %s did not provide %s" package file))
    file))

(defun my/agent-tools-before-start (&rest arguments)
  "Provision the selected local agent before agent-shell validates ARGUMENTS."
  (let* ((config (plist-get arguments :config))
         (id (map-elt config :identifier))
         (spec (alist-get id
                          '((claude-code agent-shell-anthropic-claude-acp-command
                                         "claude-agent-acp"
                                         "@agentclientprotocol/claude-agent-acp"
                                         "@agentclientprotocol/claude-agent-acp/dist/index.js")
                            (pi agent-shell-pi-acp-command "pi-acp" "pi-acp"
                                "pi-acp/dist/index.js")))))
    ;; Leave custom commands and remote hosts alone.
    (when (and spec (not (file-remote-p (or (plist-get arguments :cwd)
                                           default-directory)))
               (or (equal (symbol-value (nth 0 spec)) (list (nth 1 spec)))
                   (equal (cadr (symbol-value (car spec)))
                          (expand-file-name (concat "node_modules/" (nth 3 spec))
                                            my/agent-tools-directory))))
      (let* ((node (my/agent-tools-node))
             (entry (my/agent-tools-install node (nth 2 spec) (nth 3 spec))))
        (when (eq id 'pi)
          (unless (executable-find "pi")
            (my/agent-tools-install node "@earendil-works/pi-coding-agent"
                                    "@earendil-works/pi-coding-agent/dist/cli.js")))
        (my/agent-tools-add-path
         (expand-file-name "node_modules/.bin" my/agent-tools-directory))
        (set (car spec) (list node entry))))))

(provide 'my-agent-tools)
;;; my-agent-tools.el ends here
