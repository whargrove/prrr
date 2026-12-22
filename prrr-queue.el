;;; prrr-queue.el --- The Review Queue section in magit-status  -*- lexical-binding: t -*-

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

;; The Review Queue (SPEC section 5): a section in magit-status listing
;; the open PRs that need the viewer, in two Queue Groups, For Me and
;; Mine, ordered and stacked by `prrr-state'.  It renders only from
;; the database and forge's objects; `prrr-sync' pulls in the
;; background when the inputs are stale.
;;
;; A row is a section of type `pullreq' whose value is forge's
;; `forge-pullreq', so forge's commands work on it.  Its keymap
;; `prrr-queue-row-map' puts prrr's keys (`prrr-queue-section-map') in
;; front of forge's.  `prrr-queue--rows' maps each row
;; section to its `prrr-queue-entry' for Stack navigation.

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'subr-x)
(require 'parse-time)
(require 'magit)
(require 'forge)
(require 'prrr-db)
(require 'prrr-github)
(require 'prrr-state)
(require 'prrr-sync)
(require 'prrr-core)

;;;; Options

(defcustom prrr-queue-show-drafts t
  "Whether the Review Queue shows draft pull requests."
  :type 'boolean
  :group 'prrr)

(defcustom prrr-queue-show-served t
  "Whether the Review Queue shows the Served partition of For Me."
  :type 'boolean
  :group 'prrr)

(defcustom prrr-queue-show-muted nil
  "Whether the Review Queue shows the pull requests you muted, dimmed."
  :type 'boolean
  :group 'prrr)

(defcustom prrr-queue-only-pending nil
  "Whether the Review Queue shows only the pull requests with a Pending Review.
That is a review in progress: a Pending Review on GitHub, pending
comments, or unsent comments in the Outbox."
  :type 'boolean
  :group 'prrr)

;;;; Faces

(defface prrr-queue-state-new-commits '((t :inherit warning))
  "Review State badge: new commits since my review."
  :group 'prrr)
(defface prrr-queue-state-requested '((t :inherit font-lock-keyword-face :weight bold))
  "Review State badge: my review is requested."
  :group 'prrr)
(defface prrr-queue-state-team-requested '((t :inherit font-lock-function-name-face))
  "Review State badge: one of my Teams is requested."
  :group 'prrr)
(defface prrr-queue-state-teammate-reviewed '((t :inherit shadow))
  "Review State badge: a teammate reviewed in my place."
  :group 'prrr)
(defface prrr-queue-state-changes-requested '((t :inherit error))
  "Review State or Mine state badge: changes requested."
  :group 'prrr)
(defface prrr-queue-state-approved '((t :inherit success))
  "Review State or Mine state badge: approved."
  :group 'prrr)
(defface prrr-queue-state-commented '((t :inherit font-lock-doc-face))
  "Review State badge: I commented."
  :group 'prrr)
(defface prrr-queue-state-assigned '((t :inherit font-lock-type-face))
  "Review State badge: assigned to me."
  :group 'prrr)
(defface prrr-queue-state-awaiting-review '((t :inherit font-lock-keyword-face))
  "Mine state badge: no review yet."
  :group 'prrr)
(defface prrr-queue-state-reviewed '((t :inherit font-lock-doc-face))
  "Mine state badge: reviewed with comments only."
  :group 'prrr)
(defface prrr-queue-state-draft '((t :inherit shadow))
  "Mine state badge: draft."
  :group 'prrr)
(defface prrr-queue-dimmed '((t :inherit magit-dimmed))
  "A row shown only for context: a Stack member that does not qualify, or a draft."
  :group 'prrr)

;;;; Keymaps

;; Commands quoted with a plain "'" live in files that require this one.

(defvar-keymap prrr-queue-heading-map
  :doc "Keys on the Review Queue heading and its group headings."
  "G" #'prrr-pull
  "C-o" 'prrr-queue-menu)

(defvar-keymap prrr-queue-section-map
  :doc "Keys on a Review Queue row (SPEC section 9)."
  :parent prrr-queue-heading-map
  "RET" 'prrr-review
  "o" #'prrr-open-topic
  "b" #'prrr-browse
  "B" #'prrr-checkout
  ">" 'prrr-stack-up
  "<" 'prrr-stack-down
  "x" 'prrr-withdraw
  "M" #'prrr-mute)

(defvar prrr-queue-row-map
  (make-composed-keymap (list prrr-queue-section-map) forge-pullreq-section-map)
  "The keymap of a Review Queue row.
`prrr-queue-section-map' first, then forge's `forge-pullreq-section-map',
so forge's own pull request keys keep working on rows.")

;;;; Formatting

(defconst prrr-queue--badge-width
  (apply #'max (mapcar (lambda (state) (length (symbol-name state)))
                       (append prrr-state-for-me-order prrr-state-mine-order)))
  "Width of the state badge column.")

(defun prrr-queue--ago (timestamp now)
  "Return how long before NOW TIMESTAMP was, such as \"5m\" or \"2d\".
The units are \"now\", minutes, hours, days, months (\"mo\", 30 days)
and years.  Both are ISO 8601 strings.  Return \"\" when TIMESTAMP is nil; a
TIMESTAMP after NOW is \"now\"."
  (if (not (and timestamp now))
      ""
    (let ((seconds (max 0 (float-time (time-subtract (parse-iso8601-time-string now)
                                                     (parse-iso8601-time-string timestamp))))))
      (cond ((< seconds 60) "now")
            ((< seconds 3600) (format "%dm" (/ seconds 60)))
            ((< seconds 86400) (format "%dh" (/ seconds 3600)))
            ((< seconds (* 30 86400)) (format "%dd" (/ seconds 86400)))
            ((< seconds (* 365 86400)) (format "%dmo" (/ seconds (* 30 86400))))
            (t (format "%dy" (/ seconds (* 365 86400))))))))

(defun prrr-queue--status-text (status me)
  "Return the heading suffix for sync STATUS and viewer ME.
STATUS is a `prrr-sync-status' plist or nil.  The empty string when
there is nothing to say."
  (let ((text (if (null me) prrr-sync-no-login (prrr-sync-describe status))))
    (if text
        (propertize (format " (%s)" text) 'font-lock-face 'magit-dimmed)
      "")))

(defun prrr-queue--stats (added deleted)
  "Return the counts ADDED and DELETED as +N -M in magit's diffstat faces."
  (concat (propertize (format "+%d" added) 'font-lock-face 'magit-diffstat-added)
          " "
          (propertize (format "-%d" deleted) 'font-lock-face 'magit-diffstat-removed)))

(defun prrr-queue--line (entry number-width depth unresolved pending now width)
  "Return the text of ENTRY's row, without a newline.
NUMBER-WIDTH is the width of the PR number column, DEPTH the row's
depth among the visible rows of its Stack, UNRESOLVED its count of
unresolved Threads, PENDING its count of Pending Review comments or
nil without a Pending Review, NOW the current ISO timestamp and WIDTH
the columns to fit.  The PR's added and deleted line counts follow the
author when prrr has them.  The title is truncated so the row fits
WIDTH whenever WIDTH leaves it at least ten columns.  The Stack marker
shows the row's true position, which may skip hidden rows (prrr-knu.5)."
  (let* ((pr (prrr-queue-entry-pr entry))
         (state (prrr-queue-entry-state entry))
         (muted (prrr-queue-entry-muted-p entry))
         (dimmed (or (prrr-queue-entry-dimmed-p entry) muted))
         (size (prrr-queue-entry-stack-size entry))
         (ago (prrr-queue--ago (prrr-pr-updated-at pr) now))
         (number (string-pad (format "#%d" (prrr-pr-number pr)) number-width))
         (badge (propertize (string-pad (cond (muted "muted") (state (symbol-name state)) (t ""))
                                        prrr-queue--badge-width)
                            'font-lock-face
                            (and state (not muted)
                                 (intern (format "prrr-queue-state-%s" state)))))
         (prefix (concat (propertize number 'font-lock-face 'forge-topic-slug-open)
                         "  " (make-string (* 2 depth) ?\s) badge "  "))
         (suffix (concat "  " (propertize (or (prrr-pr-author pr) "")
                                          'font-lock-face 'magit-log-author)
                         (and (prrr-pr-additions pr) (prrr-pr-deletions pr)
                              (concat "  " (prrr-queue--stats (prrr-pr-additions pr)
                                                              (prrr-pr-deletions pr))))
                         (and size (> size 1)
                              (format "  ⟰ %d/%d" (prrr-queue-entry-stack-pos entry) size))
                         (and (> unresolved 0) (format "  %d unresolved" unresolved))
                         (and pending (if (> pending 0) (format "  %d pending" pending) "  pending"))
                         (and (not (string-empty-p ago))
                              (concat "  " (propertize ago 'font-lock-face 'magit-log-date)))))
         (title-width (max 10 (- width (string-width prefix) (string-width suffix))))
         (title (truncate-string-to-width (or (prrr-pr-title pr) "") title-width nil nil "…"))
         (line (concat prefix title suffix)))
    (if dimmed
        (propertize line 'font-lock-face 'prrr-queue-dimmed)
      line)))

;;;; Insertion

(defvar-local prrr-queue--rows nil
  "The Review Queue rows of this buffer as (SECTION . ENTRY), in display order.")

(defun prrr-queue--count (entries)
  "Return how many ENTRIES qualify: have a state and are not muted."
  (seq-count (lambda (entry)
               (and (prrr-queue-entry-state entry) (not (prrr-queue-entry-muted-p entry))))
             entries))

(defun prrr-queue--stack-runs (entries)
  "Split ENTRIES into runs of consecutive entries of the same Stack."
  (let ((runs nil))
    (dolist (entry entries)
      (if (and runs (equal (prrr-queue-entry-stack-id entry)
                           (prrr-queue-entry-stack-id (caar runs))))
          (push entry (car runs))
        (push (list entry) runs)))
    (nreverse (mapcar #'reverse runs))))

(defun prrr-queue--insert-rows (entries pullreqs inputs number-width)
  "Insert one row section per entry of ENTRIES.
The visible rows of a Stack after its first are child sections of the
first, one level in, so TAB on the first row folds them away.
PULLREQS maps PR ids to forge objects; INPUTS and NUMBER-WIDTH are as
in `prrr-queue-insert'."
  (let ((unresolved (plist-get inputs :unresolved))
        (pending (plist-get inputs :pending)))
    (cl-labels ((insert-row (entry depth members)
                  (let* ((id (prrr-pr-id (prrr-queue-entry-pr entry)))
                         (line (prrr-queue--line entry number-width depth
                                                 (or (and unresolved (gethash id unresolved)) 0)
                                                 (and pending (gethash id pending))
                                                 (plist-get inputs :now)
                                                 (plist-get inputs :width))))
                    (magit-insert-section row (pullreq (gethash id pullreqs))
                      (oset row keymap 'prrr-queue-row-map)
                      (push (cons row entry) prrr-queue--rows)
                      (if (null members)
                          (insert line "\n")
                        (magit-insert-heading line)
                        (dolist (member members)
                          (insert-row member 1 nil)))))))
      (dolist (run (prrr-queue--stack-runs entries))
        (insert-row (car run) 0 (cdr run))))))

(defun prrr-queue-insert (inputs)
  "Insert the Review Queue section described by INPUTS at point.
INPUTS is a plist: :pairs, a list of (FORGE-PULLREQ . PRRR-PR) for the
repository's open PRs; :metas, their `prrr-pr-meta' rows; :teams, the
viewer's Team slugs; :me, the viewer's login or nil; :default-branch;
:unresolved, a hash table from PR id to unresolved Thread count, or
nil; :pending, a hash table from the id of each PR with a Pending
Review to its pending comment count, or nil; :muted, the ids of the
PRs the viewer muted; :status, a
`prrr-sync-status' plist or nil; :now, an ISO timestamp; :width, the
columns rows should fit.  Without a login only
the heading is inserted.  The groups are collapsed when both are
empty.  Sets `prrr-queue--rows'."
  (let* ((me (plist-get inputs :me))
         (pairs (plist-get inputs :pairs))
         (pullreqs (make-hash-table :test #'equal))
         (queue (and me (prrr-state-queue (mapcar #'cdr pairs) (plist-get inputs :metas)
                                          me (plist-get inputs :teams)
                                          (plist-get inputs :default-branch))))
         (groups (mapcar (lambda (group)
                           (list (car group) (cdr group)
                                 (prrr-state-filter-queue
                                  (plist-get queue (if (eq (car group) 'for-me) :for-me :mine))
                                  :show-drafts prrr-queue-show-drafts
                                  :show-served prrr-queue-show-served
                                  :muted (plist-get inputs :muted)
                                  :show-muted prrr-queue-show-muted
                                  :pending (and (plist-get inputs :pending)
                                                (hash-table-keys (plist-get inputs :pending)))
                                  :only-pending prrr-queue-only-pending)))
                         '((for-me . "For me") (mine . "Mine"))))
         (empty (seq-every-p (lambda (group) (null (nth 2 group))) groups))
         (number-width (apply #'max 2 (mapcar (lambda (pair)
                                                (length (format "#%d" (prrr-pr-number (cdr pair)))))
                                              pairs))))
    (dolist (pair pairs)
      (puthash (prrr-pr-id (cdr pair)) (car pair) pullreqs))
    (setq prrr-queue--rows nil)
    (magit-insert-section root (prrr-queue)
      (oset root keymap 'prrr-queue-heading-map)
      (magit-insert-heading
        (propertize "Review Queue" 'font-lock-face 'magit-section-heading)
        (prrr-queue--status-text (plist-get inputs :status) me))
      (when me
        (pcase-dolist (`(,group ,title ,entries) groups)
          (magit-insert-section section (prrr-queue-group group empty)
            (oset section keymap 'prrr-queue-heading-map)
            (magit-insert-heading
              (propertize (format "%s (%d)" title (prrr-queue--count entries))
                          'font-lock-face 'magit-section-secondary-heading))
            (prrr-queue--insert-rows entries pullreqs inputs number-width))))
      (insert "\n"))
    (setq prrr-queue--rows (nreverse prrr-queue--rows))))

;;;; From forge

(defun prrr-queue-pr (pullreq &optional meta)
  "Return the `prrr-pr' the Review Queue rules see for forge's PULLREQ.
META is the PR's `prrr-pr-meta' row, or nil.  ASSIGNEES, ADDITIONS and
DELETIONS come from META, which prrr's queue query fills: reading
assignees from forge costs a join per PR (SPEC section 12).  HEAD-OID
is forge's head-rev; the Review State prefers the head stored with the
PR's meta row (`prrr-state--head-oid'), so forge's matters only for a
PR prrr has not pulled yet."
  (prrr-pr-create :id (oref pullreq their-id)
                  :number (oref pullreq number)
                  :title (oref pullreq title)
                  :author (oref pullreq author)
                  :draft-p (and (oref pullreq draft-p) t)
                  :assignees (and meta (prrr-pr-meta-assignees meta))
                  :additions (and meta (prrr-pr-meta-additions meta))
                  :deletions (and meta (prrr-pr-meta-deletions meta))
                  :created-at (oref pullreq created)
                  :updated-at (oref pullreq updated)
                  :head-oid (oref pullreq head-rev)
                  :base-ref (oref pullreq base-ref)
                  :head-ref (oref pullreq head-ref)
                  :cross-repo-p (and (oref pullreq cross-repo-p) t)))

(defun prrr-queue-open-pullreqs (repo metas)
  "Return forge's open pull requests of REPO that have a row in METAS.
METAS are REPO's `prrr-pr-meta' rows; each is looked up in forge by
number.  A row whose PR forge does not know or no longer has open is
dropped.  A forge PR without a row waits for the next prrr pull: this
keeps the cost bounded by the open PRs instead of the repository's
whole history, which `(oref repo pullreqs)' would load.  Stack
navigation in the Review Buffer uses it too."
  (seq-filter (lambda (pullreq) (and pullreq (eq (oref pullreq state) 'open)))
              (mapcar (lambda (meta) (forge-get-pullreq repo (prrr-pr-meta-number meta)))
                      (seq-filter (lambda (meta) (numberp (prrr-pr-meta-number meta)))
                                  metas))))

(defvar-local prrr-queue--last-width nil
  "The width of this buffer's window when the queue last rendered in one.")

(defun prrr-queue--width ()
  "Return the columns rows should fit.
The buffer's window when it has one, remembered in
`prrr-queue--last-width'.  Hidden, as during a refresh behind a Review
Buffer, the width it was last shown at, else the frame's: rows must
not come back squished to a guess once the buffer is shown again."
  (if-let* ((window (get-buffer-window (current-buffer))))
      (setq prrr-queue--last-width (window-body-width window))
    (or prrr-queue--last-width (frame-width))))

(defun prrr-queue--inputs (repo)
  "Gather the `prrr-queue-insert' INPUTS of REPO from forge and the database.
The meta rows show queued Withdraws and Submits already
\(`prrr-state-queued-meta')."
  (let* ((id (oref repo id))
         (outbox (prrr-db-outbox-rows))
         (teams (mapcar #'prrr-team-combined-slug (prrr-db-select 'team)))
         (metas (mapcar (lambda (meta) (prrr-state-queued-meta meta outbox teams))
                        (prrr-db-select 'pullreq-meta :forge-repo-id id)))
         (by-number (make-hash-table))
         (pairs (progn
                  (dolist (meta metas)
                    (puthash (prrr-pr-meta-number meta) meta by-number))
                  (mapcar (lambda (pullreq)
                            (cons pullreq
                                  (prrr-queue-pr pullreq (gethash (oref pullreq number) by-number))))
                          (prrr-queue-open-pullreqs repo metas)))))
    (list :pairs pairs
          :metas metas
          :teams teams
          :me (prrr-github-viewer)
          :default-branch (oref repo default-branch)
          :unresolved (prrr-db-unresolved-thread-counts
                       (mapcar (lambda (pair) (prrr-pr-id (cdr pair))) pairs))
          :pending (prrr-state-add-outbox-pending
                    (prrr-db-pending-review-counts
                     (mapcar (lambda (pair) (prrr-pr-id (cdr pair))) pairs))
                    outbox)
          :muted (mapcar #'prrr-mute-pr-id (prrr-db-select 'mute))
          :status (prrr-sync-status id)
          :now (format-time-string "%Y-%m-%dT%H:%M:%SZ" nil t)
          :width (prrr-queue--width))))

;;;; The magit-status section

(defun prrr-queue--announce-preserved-outbox ()
  "Warn once about Outbox rows kept across a database schema reset."
  (when-let* ((rows (prrr-db-take-preserved-outbox)))
    (display-warning
     'prrr
     (format (concat "prrr's database was reset for a new layout; "
                     "%d unsent write(s) are kept in the Outbox: %s")
             (length rows)
             (mapconcat (lambda (row)
                          (format "%s on %s" (prrr-outbox-kind row) (prrr-outbox-pr-id row)))
                        rows ", "))
     :warning)))

(defun prrr-queue--insert-error (err)
  "Insert a Review Queue heading that reports ERR."
  (magit-insert-section (prrr-queue)
    (magit-insert-heading
      (propertize "Review Queue" 'font-lock-face 'magit-section-heading)
      (propertize (format " (error: %s)" (error-message-string err)) 'font-lock-face 'error))
    (insert "\n")))

(defun prrr-queue-insert-section ()
  "Insert the Review Queue into a `magit-status' buffer.
A `magit-status-sections-hook' function.  Inserts nothing outside a
GitHub repository tracked by forge.  Starts a background pull when the
stored inputs are stale (`prrr-sync-queue-due-p').  Any error becomes a
one-line section, so the rest of the status buffer still renders; text
inserted before the error is removed first."
  (when-let* (((forge-db t))
              (repo (forge-get-repository :tracked?))
              ((cl-typep repo 'forge-github-repository)))
    (let ((start (point)))
      (condition-case err
          (let ((inputs (prrr-queue--inputs repo))
                (id (oref repo id)))
            (prrr-queue--announce-preserved-outbox)
            (when (prrr-sync-queue-due-p id (plist-get inputs :metas))
              (prrr-sync-pull repo (current-buffer)))
            (prrr-queue-insert (plist-put inputs :status (prrr-sync-status id))))
        (error
         (message "Review Queue failed: %s" (error-message-string err))
         (delete-region start (point))
         (setq prrr-queue--rows nil)
         (prrr-queue--insert-error err))))))

(defun prrr-queue--refresh-listing (pr-id)
  "Refresh, from a timer, every buffer whose Review Queue lists PR-ID.
A timer, so a command run in a Review Buffer never redraws the status
buffer while it runs."
  (dolist (buffer (buffer-list))
    (when (and (local-variable-p 'prrr-queue--rows buffer)
               (seq-some (lambda (row)
                           (equal (prrr-pr-id (prrr-queue-entry-pr (cdr row))) pr-id))
                         (buffer-local-value 'prrr-queue--rows buffer)))
      (run-at-time 0 nil #'prrr-sync--refresh buffer))))

(defun prrr-queue--refresh-for-write (pr-id kind)
  "Refresh every buffer whose Review Queue lists PR-ID after a write of KIND.
A `prrr-sync-outbox-changed-functions' function.  Only a Submit or a
Withdraw changes a row's Review State, so only those refresh."
  (when (memq kind '(submit withdraw))
    (prrr-queue--refresh-listing pr-id)))

;;;###autoload
(defun prrr-mute ()
  "Mute the current pull request, or unmute it when it is muted.
A muted pull request stays out of the Review Queue for good, whatever
happens to it on GitHub, until you unmute it: turn on showing muted
rows in the queue's menu (`C-o -m'), then press `M' on the row.  Muting
is local to prrr; GitHub is not told."
  (interactive)
  (let* ((pullreq (prrr-current-pullreq))
         (pr-id (oref pullreq their-id))
         (number (oref pullreq number)))
    (cond ((prrr-db-get 'mute pr-id)
           (prrr-db-delete 'mute :pr-id pr-id)
           (message "Unmuted #%d" number))
          (t
           (prrr-db-insert (prrr-mute-create
                            :pr-id pr-id
                            :muted-at (format-time-string "%Y-%m-%dT%H:%M:%SZ" nil t)))
           (message "Muted #%d: out of the Review Queue until you unmute it (C-o -m shows muted rows)"
                    number)))
    (prrr-queue--refresh-listing pr-id)))

;;;; magit-dispatch

(defvar prrr-queue-mode)

(defun prrr-queue--dispatch-p ()
  "Non-nil when `magit-dispatch' should list the Review Queue's keys.
That is on the queue's heading, a Queue Group heading or a row, while
`prrr-queue-mode' is on."
  (and prrr-queue-mode
       (when-let* ((section (magit-current-section)))
         (or (memq (oref section type) '(prrr-queue prrr-queue-group))
             (prrr-queue-entry-at-point)))
       t))

(defun prrr-queue--dispatch-row-p ()
  "Non-nil when `magit-dispatch' should list the keys of a Review Queue row."
  (and prrr-queue-mode (prrr-queue-entry-at-point) t))

(defconst prrr-queue--dispatch-group
  ["Review Queue" :if prrr-queue--dispatch-p
   ["Pull request" :if prrr-queue--dispatch-row-p
    ("RET" "review" prrr-review)
    ("o" "open topic" prrr-open-topic)
    ("b" "browse on GitHub" prrr-browse)
    ("B" "checkout" prrr-checkout)
    ("x" "withdraw" prrr-withdraw)
    ("M" "mute or unmute" prrr-mute)]
   ["Stack" :if prrr-queue--dispatch-row-p
    (">" "up" prrr-stack-up)
    ("<" "down" prrr-stack-down)]
   ["Queue"
    ("G" "pull" prrr-pull)
    ("C-o" "menu" prrr-queue-menu)]]
  "The group `prrr-queue--extend-dispatch' adds to `magit-dispatch'.
The keys of `prrr-queue-section-map' and `prrr-queue-heading-map'.")

(defvar prrr-queue--dispatch-extended nil
  "Non-nil once `prrr-queue--extend-dispatch' has run.")

(defun prrr-queue--extend-dispatch ()
  "Add `prrr-queue--dispatch-group' to `magit-dispatch', once.
On a row, magit's `b', `B', `o' and `M' give way to the row's keys,
which shadow them in the buffer too (SPEC section 9).  The group and
the four suffixes test `prrr-queue-mode', so turning the mode off
restores magit's menu without editing it again."
  (unless prrr-queue--dispatch-extended
    (dolist (key '("b" "B" "o" "M"))
      (transient-suffix-put 'magit-dispatch key :if-not #'prrr-queue--dispatch-row-p))
    (transient-append-suffix 'magit-dispatch '(-1) prrr-queue--dispatch-group)
    (setq prrr-queue--dispatch-extended t)))

;;;###autoload
(define-minor-mode prrr-queue-mode
  "Show the Review Queue in the `magit-status' buffer of GitHub repositories.
The section goes right before forge's list of pull requests.  A Submit
or Withdraw redraws the queue as soon as it is queued."
  :global t
  :group 'prrr
  (cond (prrr-queue-mode
         (magit-add-section-hook 'magit-status-sections-hook #'prrr-queue-insert-section
                                 #'forge-insert-pullreqs)
         (add-hook 'prrr-sync-outbox-changed-functions #'prrr-queue--refresh-for-write)
         (prrr-queue--extend-dispatch))
        (t
         (remove-hook 'magit-status-sections-hook #'prrr-queue-insert-section)
         (remove-hook 'prrr-sync-outbox-changed-functions #'prrr-queue--refresh-for-write))))

;;;###autoload
(defun prrr-queue ()
  "Show the Review Queue of the current repository.
Turns on `prrr-queue-mode' when it is off, opens the repository's
`magit-status' buffer and moves point to the Review Queue."
  (interactive)
  (unless prrr-queue-mode
    (prrr-queue-mode 1))
  (magit-status-setup-buffer)
  (if-let* ((section (magit-get-section '((prrr-queue) (status)))))
      (magit-section-goto section)
    (user-error "No Review Queue here: prrr needs a GitHub repository tracked by forge")))

;;;; Rows

(defun prrr-queue-entry-at-point ()
  "Return the `prrr-queue-entry' of the Review Queue row at point, or nil."
  (cdr (assq (magit-current-section) prrr-queue--rows)))

(defun prrr-queue-move-in-stack (direction)
  "Move point to the next row of the current row's Stack in DIRECTION.
DIRECTION is `up' or `down'.  Only the displayed rows of the current
Queue Group are considered.  Return non-nil when point moved; signal a
`user-error' when point is not on a Review Queue row."
  (let* ((entry (or (prrr-queue-entry-at-point)
                    (user-error "Not on a Review Queue row")))
         (group (prrr-queue-entry-group entry))
         (target (prrr-state-stack-neighbour
                  (mapcar #'cdr (seq-filter (lambda (row)
                                              (eq (prrr-queue-entry-group (cdr row)) group))
                                            prrr-queue--rows))
                  entry direction)))
    (when target
      (magit-section-goto (car (rassq target prrr-queue--rows)))
      t)))

(provide 'prrr-queue)
;;; prrr-queue.el ends here
