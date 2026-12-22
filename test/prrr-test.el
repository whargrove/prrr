;;; prrr-test.el --- Tests for the prrr entry point  -*- lexical-binding: t -*-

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

;; The package entry point: what loading prrr.el and its
;; autoloads defines, and the shared PR commands.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'forge)          ; loaded before the stubs below replace its functions
(require 'prrr-test-helper)
(require 'prrr)

;; The commands and Agent API functions a user, a key or an agent calls first.
(defconst prrr-test-entry-commands
  '(prrr-queue-mode prrr-queue prrr-pull prrr-refresh-teams prrr-review
    prrr-open-topic prrr-browse prrr-checkout prrr-stack-up prrr-stack-down
    prrr-queue-menu prrr-menu prrr-refetch prrr-refresh prrr-toggle-highlight
    prrr-comment prrr-comment-file prrr-comment-suggest prrr-reply
    prrr-edit-comment prrr-delete-comment prrr-accept-comment
    prrr-discussion-comment prrr-toggle-resolved prrr-withdraw prrr-submit
    prrr-outbox prrr-range prrr-goto-default-range prrr-mark-seen
    prrr-show-since-review prrr-show-since-opened prrr-show-commit
    prrr-show-between prrr-send-to-agent))

(defconst prrr-test-entry-functions
  '(prrr-api-pullreq prrr-api-threads prrr-api-diff prrr-api-pending
    prrr-api-add-comment prrr-api-reply prrr-api-edit-pending-comment
    prrr-api-delete-pending-comment prrr-api-submit prrr-api-export
    prrr-api-import))

(defun prrr-test--read-from-emacs (form)
  "Return the value of FORM, evaluated in a fresh batch Emacs."
  (with-temp-buffer
    (call-process (expand-file-name invocation-name invocation-directory)
                  nil '(t nil) nil
                  "-Q" "--batch"
                  "--eval" "(setq load-prefer-newer t)"
                  "--eval" (format "(progn (setq package-user-dir %S) (package-initialize))"
                                   package-user-dir)
                  "-L" prrr-test-root
                  "--eval" (format "(prin1 %S)" form))
    (goto-char (point-min))
    (read (current-buffer))))

(ert-deftest prrr-test-require-prrr-defines-everything ()
  "`(require \\='prrr)' alone defines every entry point, without autoloads."
  (should-not
   (prrr-test--read-from-emacs
    `(progn
       (require 'prrr)
       (append
        (seq-remove (lambda (command)
                      (and (commandp command)
                           (not (autoloadp (symbol-function command)))))
                    ',prrr-test-entry-commands)
        (seq-remove (lambda (function)
                      (and (fboundp function)
                           (not (autoloadp (symbol-function function)))))
                    ',prrr-test-entry-functions))))))

(ert-deftest prrr-test-package-autoloads-cover-every-entry-point ()
  "The autoloads a package install generates reach every entry point.
Loading them loads neither forge nor magit."
  (let* ((directory (make-temp-file "prrr-autoloads" t))
         (file (expand-file-name "prrr-autoloads.el" directory)))
    (unwind-protect
        (should
         (equal
          '(nil nil nil nil)
          (prrr-test--read-from-emacs
           `(progn
              (loaddefs-generate ,prrr-test-root ,file)
              (load ,file nil t)
              (list (seq-remove #'commandp ',prrr-test-entry-commands)
                    (seq-remove #'fboundp ',prrr-test-entry-functions)
                    (featurep 'forge)
                    (featurep 'magit))))))
      (delete-directory directory t))))

(ert-deftest prrr-test-current-pullreq-signals-without-one ()
  (cl-letf (((symbol-function 'forge-current-pullreq) #'ignore))
    (should-error (prrr-current-pullreq) :type 'user-error)))

(ert-deftest prrr-test-shared-commands-act-on-current-pullreq ()
  (let ((pullreq (forge-pullreq :id "forge-1" :number 1))
        (calls nil))
    (cl-letf (((symbol-function 'forge-current-pullreq) (lambda (&rest _) pullreq))
              ((symbol-function 'forge-visit-topic) (lambda (topic) (push (cons 'visit topic) calls)))
              ((symbol-function 'forge-browse-pullreq) (lambda (pr) (push (cons 'browse pr) calls)))
              ((symbol-function 'forge-checkout-pullreq) (lambda (pr) (push (cons 'checkout pr) calls))))
      (prrr-open-topic)
      (prrr-browse)
      (prrr-checkout))
    (should (equal (list (cons 'checkout pullreq) (cons 'browse pullreq) (cons 'visit pullreq))
                   calls))))

(ert-deftest prrr-test-review-reads-pullreq-without-one-at-point ()
  (let ((pullreq (forge-pullreq :id "forge-9" :number 9))
        (opened nil))
    (cl-letf (((symbol-function 'forge-current-pullreq) #'ignore)
              ((symbol-function 'forge-read-pullreq) (lambda (&rest _) "forge-9"))
              ((symbol-function 'forge-get-pullreq) (lambda (id) (and (equal id "forge-9") pullreq)))
              ((symbol-function 'prrr-diff-open) (lambda (pr) (setq opened pr))))
      (call-interactively #'prrr-review))
    (should (eq pullreq opened))))

(ert-deftest prrr-test-review-uses-pullreq-at-point ()
  (let ((pullreq (forge-pullreq :id "forge-3" :number 3))
        (opened nil))
    (cl-letf (((symbol-function 'forge-current-pullreq) (lambda (&rest _) pullreq))
              ((symbol-function 'forge-read-pullreq) (lambda (&rest _) (ert-fail "prompted")))
              ((symbol-function 'prrr-diff-open) (lambda (pr) (setq opened pr))))
      (call-interactively #'prrr-review))
    (should (eq pullreq opened))))

(provide 'prrr-test)
;;; prrr-test.el ends here
