;;; prrr.el --- Review GitHub pull requests with magit and forge  -*- lexical-binding: t -*-

;; Copyright (C) 2026  Wesley Hargrove

;; Author: Wesley Hargrove <wesleyhargrove@gmail.com>
;; Assisted-by: Claude:claude-opus-5-5
;; Version: 0.1.2
;; Package-Requires: ((emacs "29.1") (magit "4.7") (forge "0.5") (emacsql "4.4") (transient "0.13") (compat "31"))
;; URL: https://github.com/whargrove/prrr
;; Keywords: vc, tools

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

;; prrr reviews GitHub pull requests inside Emacs on top of magit and
;; forge: a Review Queue in magit-status, a Review Buffer with Threads
;; inline, and a server-side Pending Review with batched Submit.
;;
;; This file loads the whole package.  Turn the Review Queue on with
;; `prrr-queue-mode'; `prrr-review' is the way into the Review Buffer.

;;; Code:

(require 'prrr-core)
(require 'prrr-db)
(require 'prrr-github)
(require 'prrr-state)
(require 'prrr-sync)
(require 'prrr-queue)
(require 'prrr-thread)
(require 'prrr-diff)
(require 'prrr-review)
(require 'prrr-range)
(require 'prrr-stack)
(require 'prrr-treesit)
(require 'prrr-transient)
(require 'prrr-api)
(require 'prrr-agent)

(provide 'prrr)
;;; prrr.el ends here
