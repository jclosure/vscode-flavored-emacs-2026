;;; my-agent-dash.el --- herd-dash-style dashboard for agent-shell -*- lexical-binding: t; -*-

;;; Commentary:
;; An attention queue for `agent-shell' sessions, modelled on `herd dash'
;; (see ~/dotfiles/herd): a count header, every live agent sorted
;; blocked-first, and a task line that spawns a fresh agent and sends it the
;; task in one step.  "who" (which agent) and "where" (which directory) are
;; sticky across restarts, like herd's state.json.
;;
;; Status comes from the public `agent-shell-status'.  Spawning needs
;; `agent-shell--new-shell', which is private: it resolves the agent config,
;; forces a new session rather than honouring a `prompt' session strategy,
;; and returns the buffer.  Both are checked at call time so a breaking
;; agent-shell update degrades to a clear message instead of a backtrace.

;;; Code:
(require 'cl-lib)
(require 'map)
(require 'seq)
(require 'subr-x)
(require 'tabulated-list)

;; Declared so `let' binds them dynamically even when this file is loaded
;; before agent-shell.
(defvar agent-shell--state)
(defvar agent-shell-prefer-viewport-interaction)

(defgroup my/agent-dash nil
  "Dashboard for `agent-shell' sessions."
  :group 'agent-shell)

(defcustom my/agent-dash-refresh-seconds 2
  "Seconds between refreshes while the dashboard is on screen."
  :type 'number)

(defcustom my/agent-dash-state-file
  (expand-file-name "var/my-agent-dash.eld" user-emacs-directory)
  "File holding the sticky \"who\" and \"where\" selections."
  :type 'file)

(defconst my/agent-dash-buffer-name "*agent dash*"
  "Name of the dashboard buffer.")

(defconst my/agent-dash-help-text "\
 n/p, up/down     select an agent        RET      jump to selected agent
 <number>         jump to agent #N       o        jump in another window
 s                spawn an agent with a task you type
 w                set who (claude, codex, gemini, ...)
 W                set where (working dir for new agents)
 TAB              cycle where through known project dirs
 x                close selected agent   i        interrupt selected agent
 g                refresh                q        quit                     ? help"
  "Key summary, mirroring herd dash's own help.")

(defvar my/agent-dash-who nil
  "Identifier of the agent config new agents use, or nil to be asked.")

(defvar my/agent-dash-where nil
  "Working directory new agents start in, or nil for the current project.")

(defvar my/agent-dash--rows nil
  "Buffers in display order, so a digit can select the Nth one.")

(defvar my/agent-dash--timer nil
  "Repeating refresh timer, live only while the dashboard buffer exists.")

(defvar my/agent-dash--loaded nil
  "Non-nil once `my/agent-dash-state-file' has been read this session.")

(defun my/agent-dash--require ()
  "Load agent-shell, or explain what's missing.
Loaded with `noerror' so this file stays loadable (and testable) without
agent-shell installed."
  (unless (featurep 'agent-shell)
    (require 'agent-shell nil t))
  (unless (fboundp 'agent-shell-buffers)
    (user-error "agent-shell is not available")))

;;; Sticky state

(defun my/agent-dash--load-state ()
  "Read \"who\" and \"where\" from `my/agent-dash-state-file', once."
  (unless my/agent-dash--loaded
    (setq my/agent-dash--loaded t)
    (when (file-readable-p my/agent-dash-state-file)
      (ignore-errors
        (let ((state (with-temp-buffer
                       (insert-file-contents my/agent-dash-state-file)
                       (read (current-buffer)))))
          (setq my/agent-dash-who (map-elt state :who))
          (setq my/agent-dash-where (map-elt state :where)))))))

(defun my/agent-dash--save-state ()
  "Write \"who\" and \"where\" to `my/agent-dash-state-file'."
  (ignore-errors
    (make-directory (file-name-directory my/agent-dash-state-file) t)
    (with-temp-file my/agent-dash-state-file
      (prin1 (list (cons :who my/agent-dash-who)
                   (cons :where my/agent-dash-where))
             (current-buffer)))))

;;; Agents

(defun my/agent-dash--configs ()
  "Return resolved agent configs, or nil when agent-shell won't say."
  (when (fboundp 'agent-shell--resolved-agent-configs)
    (agent-shell--resolved-agent-configs)))

(defun my/agent-dash--config ()
  "Return the config for `my/agent-dash-who', or nil to let agent-shell pick."
  (when my/agent-dash-who
    (seq-find (lambda (config)
                (eq (map-elt config :identifier) my/agent-dash-who))
              (my/agent-dash--configs))))

(defun my/agent-dash--config-name (config)
  "Return a short display name for CONFIG."
  (or (map-elt config :mode-line-name)
      (map-elt config :buffer-name)
      (when-let* ((id (map-elt config :identifier))) (symbol-name id))
      "agent"))

(defun my/agent-dash-who-name ()
  "Return the display name of the selected agent, or \"ask\"."
  (if-let* ((config (my/agent-dash--config)))
      (my/agent-dash--config-name config)
    (if my/agent-dash-who (symbol-name my/agent-dash-who) "ask")))

(defun my/agent-dash-where-directory ()
  "Return the directory new agents start in."
  (file-name-as-directory
   (expand-file-name
    (or my/agent-dash-where
        (condition-case nil (agent-shell-cwd) (error default-directory))))))

(defun my/agent-dash--status (buffer)
  "Return BUFFER's status: `blocked', `busy', `ready' or `dead'."
  (if (not (and (buffer-live-p buffer)
                (process-live-p (get-buffer-process buffer))))
      'dead
    (condition-case nil
        (agent-shell-status :shell-buffer buffer)
      (error 'dead))))

(defun my/agent-dash--rank (status)
  "Return the sort rank of STATUS: what needs you comes first."
  (pcase status ('blocked 0) ('busy 1) ('ready 2) (_ 3)))

(defun my/agent-dash--status-cell (status)
  "Return the table cell for STATUS, in herd dash's vocabulary."
  (pcase status
    ('blocked (propertize "◉ blocked" 'face 'error))
    ('busy    (propertize "◐ working" 'face 'warning))
    ('ready   (propertize "● ready"   'face 'success))
    (_        (propertize "✕ dead"    'face 'shadow))))

(defun my/agent-dash--project (buffer)
  "Return a short label for BUFFER's working directory."
  (let* ((directory (with-current-buffer buffer
                      (condition-case nil (agent-shell-cwd)
                        (error default-directory))))
         (parts (seq-remove #'string-empty-p
                            (split-string (abbreviate-file-name directory) "/"))))
    (if (<= (length parts) 2)
        (string-join parts "/")
      (string-join (last parts 2) "/"))))

(defun my/agent-dash--state (buffer)
  "Return BUFFER's agent-shell state, or nil when there is none."
  (and (boundp 'agent-shell--state)
       (buffer-live-p buffer)
       (buffer-local-value 'agent-shell--state buffer)))

(defun my/agent-dash--session (buffer)
  "Return BUFFER's session title, falling back to its buffer name."
  (let ((state (my/agent-dash--state buffer)))
    (or (when-let* ((title (map-nested-elt state '(:session :title))))
          (car (split-string (string-trim title) "\n")))
        (string-trim (buffer-name buffer) "\\*" "\\*"))))

(defun my/agent-dash--agent (buffer)
  "Return the name of the agent running in BUFFER."
  (my/agent-dash--config-name
   (map-elt (my/agent-dash--state buffer) :agent-config)))

;;; Rendering

(defun my/agent-dash--entries ()
  "Return `tabulated-list-entries' for every agent-shell buffer."
  (let* ((buffers (seq-filter #'buffer-live-p (agent-shell-buffers)))
         (rows (mapcar (lambda (buffer)
                         (cons buffer (my/agent-dash--status buffer)))
                       buffers))
         ;; `sort' is stable, so agents keep their recency order within a status.
         (rows (seq-sort-by (lambda (row) (my/agent-dash--rank (cdr row))) #'< rows))
         (index 0))
    (setq my/agent-dash--rows (mapcar #'car rows))
    (mapcar (lambda (row)
              (setq index (1+ index))
              (list (car row)
                    (vector (propertize (number-to-string index) 'face 'shadow)
                            (my/agent-dash--status-cell (cdr row))
                            (my/agent-dash--agent (car row))
                            (my/agent-dash--project (car row))
                            (my/agent-dash--session (car row)))))
            rows)))

(defun my/agent-dash--count (label count face)
  "Return a stat box showing COUNT of LABEL, numbers in FACE."
  (concat (propertize (format " %d " count) 'face (list 'bold face))
          (propertize (concat " " label) 'face 'shadow)))

(defun my/agent-dash--header ()
  "Return the header line: counts, then who and where."
  (let ((counts (seq-group-by (lambda (buffer) (my/agent-dash--status buffer))
                              my/agent-dash--rows)))
    (cl-flet ((tally (&rest states)
                (seq-reduce (lambda (total state)
                              (+ total (length (map-elt counts state))))
                            states 0)))
      (string-join
       (list (my/agent-dash--count "agents" (length my/agent-dash--rows) 'default)
             (my/agent-dash--count "working" (tally 'busy) 'warning)
             (my/agent-dash--count "blocked" (tally 'blocked) 'error)
             (my/agent-dash--count "ready" (tally 'ready 'dead) 'success)
             (concat (propertize "who " 'face 'shadow)
                     (my/agent-dash-who-name))
             (concat (propertize "where " 'face 'shadow)
                     (abbreviate-file-name (my/agent-dash-where-directory))))
       "  "))))

(defun my/agent-dash-refresh (&optional _arg _noconfirm)
  "Rebuild the agent list and header."
  (interactive)
  (setq tabulated-list-entries (my/agent-dash--entries))
  ;; `remember-pos' keeps point on the same agent across a redraw.  Set the
  ;; header afterwards: `tabulated-list-print' calls
  ;; `tabulated-list-init-header', which would otherwise claim this line.
  (tabulated-list-print t)
  (setq header-line-format (my/agent-dash--header))
  (when (and (null my/agent-dash--rows) (called-interactively-p 'interactive))
    (message "No agents yet — press s and type a task")))

(defun my/agent-dash--refresh-if-visible ()
  "Refresh the dashboard when it exists, or stop the timer when it doesn't."
  (if-let* ((buffer (get-buffer my/agent-dash-buffer-name)))
      (when (get-buffer-window buffer t)
        (with-current-buffer buffer
          (my/agent-dash-refresh)))
    (when my/agent-dash--timer
      (cancel-timer my/agent-dash--timer)
      (setq my/agent-dash--timer nil))))

;;; Commands

(defun my/agent-dash--selected ()
  "Return the agent buffer on the current line, or signal an error."
  (or (tabulated-list-get-id)
      (user-error "No agent on this line")))

(defun my/agent-dash-visit ()
  "Jump to the selected agent."
  (interactive)
  (pop-to-buffer (my/agent-dash--selected)))

(defun my/agent-dash-visit-other-window ()
  "Show the selected agent in another window, staying in the dashboard."
  (interactive)
  (display-buffer (my/agent-dash--selected)))

(defun my/agent-dash-visit-nth ()
  "Jump to the agent whose number is the digit just typed."
  (interactive)
  (let* ((index (- last-command-event ?0))
         (buffer (nth (1- index) my/agent-dash--rows)))
    (unless buffer
      (user-error "No agent #%d" index))
    (pop-to-buffer buffer)))

(defun my/agent-dash-spawn (task)
  "Start an agent in the \"where\" directory and send it TASK."
  (interactive
   (list (read-string (format "Task (%s in %s): "
                              (my/agent-dash-who-name)
                              (abbreviate-file-name (my/agent-dash-where-directory))))))
  (my/agent-dash--require)
  (my/agent-dash--load-state)
  (unless (fboundp 'agent-shell--new-shell)
    (user-error "This agent-shell has no `agent-shell--new-shell'; update my-agent-dash"))
  (let ((task (string-trim task))
        (where (my/agent-dash-where-directory)))
    (when (string-empty-p task)
      (user-error "No task given"))
    (unless (file-directory-p where)
      (user-error "where: %s is not a directory" where))
    (let* ((default-directory where)
           (buffer (agent-shell--new-shell :location where
                                           :config (my/agent-dash--config)
                                           :no-display t)))
      ;; Insert once the shell has a prompt; `agent-shell-insert' waits on
      ;; `prompt-ready' itself when the ACP session is still starting.
      (let ((agent-shell-prefer-viewport-interaction nil))
        (agent-shell-insert :text task :submit t :no-focus t :shell-buffer buffer))
      (my/agent-dash--refresh-if-visible)
      (message "%s is on it: %s" (my/agent-dash-who-name) task)
      buffer)))

(defun my/agent-dash-set-who ()
  "Choose which agent new agents use."
  (interactive)
  (let ((config (agent-shell-select-config :prompt "Spawn which agent: ")))
    (setq my/agent-dash-who (map-elt config :identifier))
    (my/agent-dash--save-state)
    (my/agent-dash--refresh-if-visible)
    (message "who: %s" (my/agent-dash-who-name))))

(defun my/agent-dash-set-where (directory)
  "Set DIRECTORY as the working directory for new agents."
  (interactive (list (read-directory-name "Spawn agents in: "
                                          (my/agent-dash-where-directory))))
  (setq my/agent-dash-where (file-name-as-directory (expand-file-name directory)))
  (my/agent-dash--save-state)
  (my/agent-dash--refresh-if-visible)
  (message "where: %s" (abbreviate-file-name my/agent-dash-where)))

(defun my/agent-dash--known-directories ()
  "Return directories worth spawning in: running agents' dirs, then projects."
  (let ((directories nil))
    (dolist (buffer (agent-shell-buffers))
      (when (buffer-live-p buffer)
        (push (with-current-buffer buffer
                (condition-case nil (agent-shell-cwd) (error default-directory)))
              directories)))
    ;; Reverse what the loop pushed, before appending the project roots:
    ;; reversing afterwards would flip those too (and `nreverse' would
    ;; mutate the list `project-known-project-roots' handed us).
    (setq directories (nreverse (delq nil directories)))
    (when (fboundp 'project-known-project-roots)
      (setq directories (append directories (project-known-project-roots))))
    (seq-uniq (mapcar (lambda (directory)
                        (file-name-as-directory (expand-file-name directory)))
                      directories)
              #'string-equal)))

(defun my/agent-dash-cycle-where ()
  "Cycle \"where\" through the directories agents are already running in."
  (interactive)
  (let* ((directories (my/agent-dash--known-directories))
         (current (my/agent-dash-where-directory))
         (position (seq-position directories current #'string-equal)))
    (unless directories
      (user-error "No known project directories yet"))
    (my/agent-dash-set-where
     (nth (if position
              (mod (1+ position) (length directories))
            0)
          directories))))

(defun my/agent-dash-interrupt ()
  "Interrupt the selected agent."
  (interactive)
  (with-current-buffer (my/agent-dash--selected)
    (call-interactively #'agent-shell-interrupt))
  (my/agent-dash--refresh-if-visible))

(defun my/agent-dash-kill ()
  "Close the selected agent."
  (interactive)
  (let ((buffer (my/agent-dash--selected)))
    (when (yes-or-no-p (format "Close %s? " (my/agent-dash--session buffer)))
      (kill-buffer buffer)
      (my/agent-dash-refresh)
      (message "closed"))))

(defun my/agent-dash-help ()
  "Show the dashboard's keys."
  (interactive)
  (message "%s" my/agent-dash-help-text))

(defvar my/agent-dash-mode-map
  (let ((map (make-sparse-keymap)))
    (set-keymap-parent map tabulated-list-mode-map)
    (keymap-set map "RET" #'my/agent-dash-visit)
    (keymap-set map "<mouse-1>" #'my/agent-dash-visit)
    (keymap-set map "o" #'my/agent-dash-visit-other-window)
    (keymap-set map "n" #'next-line)
    (keymap-set map "p" #'previous-line)
    (keymap-set map "j" #'next-line)
    (keymap-set map "k" #'previous-line)
    (keymap-set map "s" #'my/agent-dash-spawn)
    (keymap-set map "w" #'my/agent-dash-set-who)
    (keymap-set map "W" #'my/agent-dash-set-where)
    (keymap-set map "TAB" #'my/agent-dash-cycle-where)
    (keymap-set map "i" #'my/agent-dash-interrupt)
    (keymap-set map "x" #'my/agent-dash-kill)
    (keymap-set map "g" #'my/agent-dash-refresh)
    (keymap-set map "q" #'quit-window)
    (keymap-set map "?" #'my/agent-dash-help)
    (dolist (digit (number-sequence 1 9))
      (keymap-set map (number-to-string digit) #'my/agent-dash-visit-nth))
    map)
  "Keymap for `my/agent-dash-mode'.")

(define-derived-mode my/agent-dash-mode tabulated-list-mode "Agent Dash"
  "Attention queue for `agent-shell' sessions.

\\{my/agent-dash-mode-map}"
  (setq tabulated-list-format
        [("#" 3 nil)
         ("Status" 11 nil)
         ("Agent" 16 nil)
         ("Project" 24 nil)
         ("Session" 48 nil)])
  (setq tabulated-list-padding 1)
  ;; Column names go in the buffer's first line, leaving the header line
  ;; free for the counts.
  (setq-local tabulated-list-use-header-line nil)
  ;; Rows are ordered blocked-first by `my/agent-dash--entries'; column
  ;; sorting would fight that, and the digit keys count display order.
  (setq tabulated-list-sort-key nil)
  (setq-local revert-buffer-function #'my/agent-dash-refresh)
  (setq-local truncate-lines t)
  (hl-line-mode 1)
  (tabulated-list-init-header))

;;;###autoload
(defun my/agent-dash ()
  "Open the agent dashboard: every agent-shell session, blocked first."
  (interactive)
  (my/agent-dash--require)
  (my/agent-dash--load-state)
  (let ((buffer (get-buffer-create my/agent-dash-buffer-name)))
    (with-current-buffer buffer
      (unless (derived-mode-p 'my/agent-dash-mode)
        (my/agent-dash-mode))
      (my/agent-dash-refresh))
    (pop-to-buffer buffer)
    (unless my/agent-dash--timer
      (setq my/agent-dash--timer
            (run-at-time my/agent-dash-refresh-seconds
                         my/agent-dash-refresh-seconds
                         #'my/agent-dash--refresh-if-visible)))
    buffer))

(provide 'my-agent-dash)
;;; my-agent-dash.el ends here
