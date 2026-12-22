;;; prrr-transient.el --- Transient menus for prrr  -*- lexical-binding: t -*-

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

;; Every transient prefix (SPEC section 9).  Each menu mirrors the keys
;; of the buffer or section it belongs to, so a key works the same with
;; and without the menu.  `prrr-menu' is the Review Buffer's; later
;; milestones add its groups.

;;; Code:

(require 'transient)
(require 'magit-mode)
(require 'prrr-core)
(require 'prrr-queue)
(require 'prrr-stack)
(require 'prrr-diff)
(require 'prrr-sync)
(require 'prrr-review)
(require 'prrr-range)
(require 'prrr-treesit)
(require 'prrr-agent)

(defun prrr-transient--shown (what value)
  "Describe a toggle for WHAT that is on when VALUE is non-nil."
  (concat "show " what " "
          (propertize (if value "[on]" "[off]")
                      'face (if value 'transient-value 'transient-inactive-value))))

(transient-define-suffix prrr-queue-toggle-drafts ()
  "Show or hide draft pull requests in the Review Queue."
  :transient t
  :description (lambda () (prrr-transient--shown "drafts" prrr-queue-show-drafts))
  (interactive)
  (setq prrr-queue-show-drafts (not prrr-queue-show-drafts))
  (magit-refresh))

(transient-define-suffix prrr-queue-toggle-served ()
  "Show or hide the Served partition of the Review Queue."
  :transient t
  :description (lambda () (prrr-transient--shown "Served" prrr-queue-show-served))
  (interactive)
  (setq prrr-queue-show-served (not prrr-queue-show-served))
  (magit-refresh))

(transient-define-suffix prrr-queue-toggle-only-pending ()
  "Show only the pull requests with a Pending Review in the Review Queue, or all."
  :transient t
  :description (lambda () (prrr-transient--shown "only pending" prrr-queue-only-pending))
  (interactive)
  (setq prrr-queue-only-pending (not prrr-queue-only-pending))
  (magit-refresh))

(transient-define-suffix prrr-queue-toggle-muted ()
  "Show or hide the muted pull requests in the Review Queue."
  :transient t
  :description (lambda () (prrr-transient--shown "muted" prrr-queue-show-muted))
  (interactive)
  (setq prrr-queue-show-muted (not prrr-queue-show-muted))
  (magit-refresh))

;;;###autoload (autoload 'prrr-queue-menu "prrr-transient" nil t)
(transient-define-prefix prrr-queue-menu ()
  "Act on the Review Queue (SPEC section 9)."
  ["Show"
   ("-d" prrr-queue-toggle-drafts)
   ("-s" prrr-queue-toggle-served)
   ("-m" prrr-queue-toggle-muted)
   ("-p" prrr-queue-toggle-only-pending)]
  [["Pull request"
    ("RET" "review" prrr-review)
    ("o" "open topic" prrr-open-topic)
    ("b" "browse on GitHub" prrr-browse)
    ("B" "checkout" prrr-checkout)
    ("x" "withdraw" prrr-withdraw)
    ("M" "mute or unmute" prrr-mute)]
   ["Stack"
    (">" "up" prrr-stack-up)
    ("<" "down" prrr-stack-down)]
   ["Sync"
    ("G" "pull" prrr-pull)]])

;;;###autoload (autoload 'prrr-submit "prrr-transient" nil t)
(transient-define-prefix prrr-submit ()
  "Submit your Pending Review with a Verdict, or discard it (SPEC section 9)."
  [["Submit"
    ("a" "approve" prrr-submit-approve)
    ("r" "request changes" prrr-submit-request-changes)
    ("c" "comment" prrr-submit-comment)]
   ["Pending Review"
    ("k" "discard" prrr-discard-pending)]])

;;;###autoload (autoload 'prrr-outbox "prrr-transient" nil t)
(transient-define-prefix prrr-outbox ()
  "Act on this pull request's unsent writes (SPEC section 9)."
  ["Outbox"
   ("r" "retry now" prrr-outbox-retry)
   ("k" "discard one" prrr-outbox-discard)])

;;;###autoload (autoload 'prrr-range "prrr-transient" nil t)
(transient-define-prefix prrr-range ()
  "Choose the Range the Review Buffer shows (SPEC section 8)."
  ["Range"
   ("d" "default: merge base to head" prrr-goto-default-range)
   ("r" "since my last review" prrr-show-since-review)
   ("o" "since I last opened it" prrr-show-since-opened)
   ("c" "one commit" prrr-show-commit)
   ("b" "between two commits" prrr-show-between)])

;;;###autoload (autoload 'prrr-menu "prrr-transient" nil t)
(transient-define-prefix prrr-menu ()
  "Act on the Review Buffer (SPEC section 9)."
  [["Comment"
    ("-i" "publish immediately" "--immediate")
    ("c" "on line or region" prrr-comment)
    ("C" "on file" prrr-comment-file)
    ("r" "reply" prrr-reply)
    ("e" "edit" prrr-edit-comment)
    ("k" "delete" prrr-delete-comment)
    ("d" "discussion" prrr-discussion-comment)
    ("R" "resolve or unresolve" prrr-toggle-resolved)
    ("s" "suggest a change" prrr-comment-suggest)]
   ["Review"
    ("S" "submit or discard…" prrr-submit)
    ("O" "outbox…" prrr-outbox)
    ("x" "withdraw" prrr-withdraw)
    ("M" "mute or unmute" prrr-mute)]
   ["Agent"
    ("@" "send to agent" prrr-send-to-agent)
    ("a" "accept proposed comment" prrr-accept-comment)]]
  [["Navigate"
    ("]" "next Thread" prrr-next-thread)
    ("[" "previous Thread" prrr-previous-thread)
    ("}" "next unresolved" prrr-next-unresolved)
    ("{" "previous unresolved" prrr-previous-unresolved)
    ("J" "next file" prrr-next-file)
    ("K" "previous file" prrr-previous-file)
    ("j" "jump to file" prrr-jump-to-file)]
   ["View"
    ("v" "toggle Viewed" prrr-toggle-viewed)
    ("z" "collapse all" prrr-collapse-all)
    ("Z" "expand all" prrr-expand-all)
    ("L" "toggle highlighting" prrr-toggle-highlight)
    ("V" "hide or show Viewed files" prrr-toggle-hide-viewed)]
   ["Range"
    ("D" "choose…" prrr-range)
    ("." "default Range here" prrr-goto-default-range)
    ("m" "mark seen" prrr-mark-seen)]
   ["Stack"
    (">" "up" prrr-stack-up)
    ("<" "down" prrr-stack-down)]
   ["Open"
    ("o" "topic" prrr-open-topic)
    ("b" "browse on GitHub" prrr-browse)
    ("t" "Jira issue" prrr-browse-jira)
    ("B" "checkout" prrr-checkout)]
   ["Sync"
    ("g" "refresh" prrr-refresh)
    ("G" "refetch" prrr-refetch)]])

(provide 'prrr-transient)
;;; prrr-transient.el ends here
