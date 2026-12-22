;;; prrr-core.el --- What every part of prrr shares  -*- lexical-binding: t -*-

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

;; The customization group, the pull request at point, and the commands
;; that the Review Queue and the Review Buffer share.  The other files
;; build on this one; prrr.el loads them all.

;;; Code:

(require 'forge)

(defgroup prrr nil
  "Review GitHub pull requests with magit and forge."
  :group 'tools
  :prefix "prrr-")

(defun prrr-current-pullreq ()
  "Return forge's pull request at point or being visited.
Signal a `user-error' when there is none."
  (or (forge-current-pullreq)
      (user-error "No pull request here")))

;;;###autoload
(defun prrr-open-topic ()
  "Show the current pull request in forge's topic buffer."
  (interactive)
  (forge-visit-topic (prrr-current-pullreq)))

;;;###autoload
(defun prrr-browse ()
  "Open the current pull request on GitHub."
  (interactive)
  (forge-browse-pullreq (prrr-current-pullreq)))

;;;###autoload
(defun prrr-checkout ()
  "Check out the current pull request's branch with forge."
  (interactive)
  (forge-checkout-pullreq (prrr-current-pullreq)))

(provide 'prrr-core)
;;; prrr-core.el ends here
