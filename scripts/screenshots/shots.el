;;; shots.el --- Render the README screenshots from example data  -*- lexical-binding: t -*-

;; Copyright (C) 2026  Wesley Hargrove

;; This file is not part of GNU Emacs.

;; This program is free software; you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.
;;
;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.
;;
;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:

;; Renders docs/screenshots/ in a running Emacs with prrr loaded, from
;; example data only: an example repository that make-example.sh builds
;; in a temporary directory, and an in-memory prrr database bound around
;; each render.  Your own database, login and forge are never read or
;; written, and nothing talks to GitHub.
;;
;;   (load "scripts/screenshots/shots.el")
;;   (prrr-shot-queue)    ; queue.png: magit-status with the Review Queue
;;   (prrr-shot-review)   ; review.png: expand Description and Discussion
;;   ;; menu.png: in the Review Buffer, put point on the pending Thread
;;   ;; (line 34) and call `prrr-menu'.
;;   (prrr-shot-cleanup)
;;
;; Each opens in a frame named prrr-shot; capture that window with your
;; screenshot tool (on Wayland, grim -T with its toplevel id).  The
;; README's were taken at 1000x330, 1000x820 and 1000x820 logical pixels.

;;; Code:
(require 'cl-lib)
(require 'magit)
(require 'forge)
(require 'prrr)
(require 'prrr-db)
(require 'prrr-queue)
(require 'prrr-diff)
(require 'prrr-transient)

(defconst prrr-shot--dir (file-name-directory (or load-file-name buffer-file-name)))

(defconst prrr-shot-repo
  (file-name-as-directory (expand-file-name "prrr-example-repo" temporary-file-directory))
  "The example repository, built by make-example.sh when it is loaded.")

(unless (zerop (call-process "sh" nil nil nil (expand-file-name "make-example.sh" prrr-shot--dir)
                             prrr-shot-repo))
  (error "Building the example repository failed"))

(defconst prrr-shot-me "example-me")
(defconst prrr-shot-teams '("example-org/backend"))
(defconst prrr-shot-pr "PR_kwDOexample142")

(defvar prrr-shot-frame nil)

(defun prrr-shot--ago (days &optional hours)
  "ISO time DAYS and HOURS before now."
  (format-time-string "%FT%TZ" (time-subtract nil (+ (* days 86400) (* (or hours 0) 3600))) t))

(defun prrr-shot-frame ()
  "Return the screenshot frame, making it on first use."
  (unless (frame-live-p prrr-shot-frame)
    (setq prrr-shot-frame
          (make-frame-on-display (getenv "WAYLAND_DISPLAY")
                                 '((name . "prrr-shot") (width . 104) (height . 34)
                                   (minibuffer . t)))))
  prrr-shot-frame)

(defmacro prrr-shot--isolated (&rest body)
  "Run BODY with an in-memory prrr database and the example viewer."
  `(let ((prrr-db--connection (emacsql-sqlite-open nil))
         (prrr-github-user prrr-shot-me))
     (prrr-db--init prrr-db--connection)
     (unwind-protect (progn ,@body)
       (emacsql-close prrr-db--connection))))

;;;; Review Queue

(cl-defun prrr-shot--pair (number title author days &key draft head base adds dels assignees)
  (let ((pr (prrr-pr-create :id (format "PR_%d" number) :number number :title title
                            :author author :draft-p draft :assignees assignees
                            :created-at (prrr-shot--ago days) :updated-at (prrr-shot--ago (/ days 3) (+ 2 (% number 7)))
                            :head-oid (format "%040d" number) :base-ref (or base "main")
                            :head-ref (or head (format "topic-%d" number))
                            :additions adds :deletions dels)))
    (cons (forge-pullreq :id (format "forge-%d" number) :number number :title title
                         :their-id (prrr-pr-id pr) :author author :state 'open)
          pr)))

(cl-defun prrr-shot--meta (number days &rest slots)
  (apply #'prrr-pr-meta-create :pr-id (format "PR_%d" number) :forge-repo-id "example"
         :number number :head-oid (format "%040d" number)
         :created-at (prrr-shot--ago days) :fetched-at (prrr-shot--ago 0) slots))

(defun prrr-shot--review (login state days oid &optional teams)
  (list login state (prrr-shot--ago days) oid teams))

(defun prrr-shot--queue-inputs ()
  "The example Review Queue."
  (let ((pairs
         (list (prrr-shot--pair 142 "Retry webhook deliveries with backoff" "example-alice" 2
                                :adds 46 :dels 3)
               (prrr-shot--pair 139 "Cache team membership lookups" "example-bob" 4
                                :adds 88 :dels 21)
               (prrr-shot--pair 151 "Parse the v2 config format" "example-carol" 3
                                :head "config-v2" :adds 210 :dels 12 :assignees '("example-me"))
               (prrr-shot--pair 152 "Move settings to the v2 config" "example-carol" 3
                                :head "config-v2-settings" :base "config-v2" :adds 64 :dels 97)
               (prrr-shot--pair 131 "Fix the flaky timeout in the sync tests" "example-dave" 6
                                :adds 9 :dels 4)
               (prrr-shot--pair 120 "Document the plugin API" "example-erin" 9 :adds 140 :dels 2)
               (prrr-shot--pair 118 "Bump the HTTP client to 2.4" "example-frank" 10 :adds 3 :dels 3)
               (prrr-shot--pair 149 "Add a dark theme" "example-me" 1 :adds 57 :dels 8)
               (prrr-shot--pair 145 "Rework the outbox schema" "example-me" 5 :draft t
                                :adds 301 :dels 188)))
        (metas
         (list (prrr-shot--meta 142 2 :review-requests '((user "example-me")))
               (prrr-shot--meta 139 4 :review-requests '((team "example-org/backend")))
               (prrr-shot--meta 151 3 :assignees '("example-me"))
               (prrr-shot--meta 152 3 :review-requests '((user "example-dave")))
               (prrr-shot--meta 131 6 :viewer-latest-review
                                (list "CHANGES_REQUESTED" (prrr-shot--ago 3) (format "%040d" 1)))
               (prrr-shot--meta 120 9 :viewer-latest-review
                                (list "APPROVED" (prrr-shot--ago 1) (format "%040d" 120)))
               (prrr-shot--meta 118 10 :latest-reviews
                                (list (prrr-shot--review "example-bob" "APPROVED" 2
                                                         (format "%040d" 118) prrr-shot-teams)))
               (prrr-shot--meta 149 1 :review-requests '((user "example-bob")))
               (prrr-shot--meta 145 5)))
        (unresolved (make-hash-table :test #'equal))
        (pending (make-hash-table :test #'equal)))
    (puthash "PR_131" 2 unresolved)
    (puthash "PR_149" 1 unresolved)
    (puthash "PR_142" 1 pending)
    (list :pairs pairs :metas metas :teams prrr-shot-teams :me prrr-shot-me
          :default-branch "main" :unresolved unresolved :pending pending :muted nil
          :now (prrr-shot--ago 0) :width 118)))

(defun prrr-shot-queue ()
  "Show magit-status of the example repository with the example queue."
  (let ((frame (prrr-shot-frame))
        (repo (forge-github-repository :id "example" :owner "example-org" :name "example-repo"
                                       :apihost "api.github.com")))
    (with-selected-frame frame
      (prrr-shot--isolated
       (cl-letf (((symbol-function 'forge-db) (lambda (&rest _) t))
                 ((symbol-function 'forge-get-repository) (lambda (&rest _) repo))
                 ((symbol-function 'prrr-queue--inputs) (lambda (_) (prrr-shot--queue-inputs)))
                 ((symbol-function 'prrr-queue--announce-preserved-outbox) #'ignore)
                 ((symbol-function 'prrr-sync-queue-due-p) #'ignore)
                 ((symbol-function 'prrr-sync-status)
                  (lambda (_) (list :state 'ok :attempted-at (prrr-shot--ago 0 0))))
                 ((symbol-function 'forge-insert-pullreqs) #'ignore)
                 ((symbol-function 'forge-insert-issues) #'ignore)
                 ((symbol-function 'forge-insert-discussions) #'ignore)
                 ((symbol-function 'magit-insert-unpushed-to-upstream-or-recent) #'ignore))
         (let ((default-directory prrr-shot-repo))
           (magit-status-setup-buffer prrr-shot-repo)
           (delete-other-windows)
           (goto-char (point-min))
           (when (re-search-forward "^#142 " nil t)
             (beginning-of-line))
           (set-window-start (selected-window) (point-min))
           (set-window-point (selected-window) (point))))))))

;;;; Review Buffer

(defun prrr-shot--rev (rev)
  (let ((default-directory prrr-shot-repo))
    (car (process-lines "git" "rev-parse" rev))))

(defun prrr-shot--comment (id thread author body days &rest slots)
  ;; A keyword constructor keeps a key's first value: SLOTS go first.
  (apply #'prrr-comment-create
         (append slots
                 (list :comment-id id :thread-id thread :pr-id prrr-shot-pr
                       :author author :body body :created-at (prrr-shot--ago days 2)
                       :state 'submitted :local-state 'sent :database-id id))))

(defun prrr-shot--thread (id path line &rest slots)
  (apply #'prrr-thread-create
         (append slots
                 (list :thread-id id :pr-id prrr-shot-pr :path path :line line
                       :side 'right :subject-type 'line :outdated-p nil :resolved-p nil
                       :resolvable-p t :original-line line :fetched-at (prrr-shot--ago 0)))))

(defun prrr-shot--store-review-data ()
  (let ((head (prrr-shot--rev "refs/pullreqs/142")))
    (prrr-db-replace-pr-metas
     "example"
     (list (prrr-shot--meta 142 2 :review-requests '((user "example-me")))))
    (prrr-db-replace-review-data
     prrr-shot-pr
     (list
      :threads (list (prrr-shot--thread "T1" "src/webhooks/retry.py" 16)
                     (prrr-shot--thread "T2" "src/webhooks/retry.py" 34)
                     (prrr-shot--thread "T3" "tests/test_retry.py" 9 :resolved-p t))
      :comments
      (list (prrr-shot--comment
             "C1" "T1" "example-bob"
             "Should the jitter keep a floor? Full jitter can retry almost at once." 1)
            (prrr-shot--comment
             "C2" "T1" "example-alice"
             "That is deliberate: full jitter spreads a burst of failures best." 0
             :reply-to "C1")
            (prrr-shot--comment
             "C3" "T2" "example-me"
             "`requests.Timeout` is not a `ConnectionError`; catch it too?" 0
             :state 'pending :review-id "R9")
            (prrr-shot--comment "C4" "T3" "example-bob" "Also cover the 4xx case?" 1))
      :pending-review (prrr-pending-review-create :pr-id prrr-shot-pr :review-id "R9"
                                                  :commit-oid head :created-at (prrr-shot--ago 0 1))
      :viewed (list (prrr-viewed-create :pr-id prrr-shot-pr :path "README.md" :state 'viewed
                                        :fetched-at (prrr-shot--ago 0)))
      :reviews (list (prrr-submitted-review-create
                      :review-id "R1" :pr-id prrr-shot-pr :author "example-bob"
                      :state 'commented :submitted-at (prrr-shot--ago 1 2)
                      :body "Two questions inline; the approach looks right to me."))))))

(defun prrr-shot--pullreq ()
  (forge-pullreq :id "forge-142" :number 142 :their-id prrr-shot-pr
                 :title "Retry webhook deliveries with backoff"
                 :state 'open :draft-p nil :author "example-alice"
                 :base-ref "main" :head-ref "retry-backoff"
                 :base-rev (prrr-shot--rev "main") :head-rev (prrr-shot--rev "refs/pullreqs/142")
                 :created (prrr-shot--ago 2) :updated (prrr-shot--ago 0 3)
                 :body "Deliveries fail for good on the first timeout. This retries them \
with exponential backoff and full jitter, up to five attempts.

- A 4xx answer other than 429 is final.
- `sleep` can be passed in, so the tests run at once."))

(defun prrr-shot-review ()
  "Show the example PR's Review Buffer in the screenshot frame."
  (with-selected-frame (prrr-shot-frame)
    (prrr-shot--isolated
     (cl-letf (((symbol-function 'prrr-diff-posts) #'ignore))
       (let ((default-directory prrr-shot-repo))
         (prrr-shot--store-review-data)
         (let ((buffer (prrr-diff-setup-buffer (prrr-shot--pullreq))))
           (switch-to-buffer buffer)
           (delete-other-windows)
           (goto-char (point-min))
           buffer))))))

(defun prrr-shot-cleanup ()
  "Kill the screenshot buffers and frame."
  (dolist (buffer (buffer-list))
    (with-current-buffer buffer
      (when (and default-directory
                 (string-prefix-p prrr-shot-repo (expand-file-name default-directory)))
        (kill-buffer buffer))))
  (when (frame-live-p prrr-shot-frame)
    (delete-frame prrr-shot-frame))
  (setq prrr-shot-frame nil))

;;; shots.el ends here
