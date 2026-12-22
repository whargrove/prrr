EMACS    ?= emacs
DEPS_DIR := $(CURDIR)/.deps
SRC      := prrr-core.el prrr-db.el prrr-github.el prrr-state.el prrr-sync.el prrr-queue.el prrr-thread.el prrr-diff.el prrr-review.el prrr-range.el prrr-stack.el prrr-treesit.el prrr-transient.el prrr-api.el prrr-agent.el prrr.el
TESTS    ?= test/prrr-db-test.el test/prrr-github-test.el test/prrr-state-test.el test/prrr-sync-test.el test/prrr-queue-test.el test/prrr-diff-test.el test/prrr-thread-test.el test/prrr-review-test.el test/prrr-range-test.el test/prrr-stack-test.el test/prrr-treesit-test.el test/prrr-api-test.el test/prrr-agent-test.el test/prrr-test.el
SELECTOR ?= t

# load-prefer-newer: an editor may leave .elc files in the tree (Emacs 31's
# user-lisp-directory compiles a symlinked checkout in place), and a stale
# one must not shadow its newer source.
BATCH := $(EMACS) -Q --batch \
  --eval '(setq load-prefer-newer t)' \
  --eval '(setq package-user-dir "$(DEPS_DIR)")' \
  --eval '(package-initialize)' \
  -L . -L test

# Like BATCH but without -L ., so a compiled copy on load-path wins.
BENCH := $(EMACS) -Q --batch \
  --eval '(setq package-user-dir "$(DEPS_DIR)")' \
  --eval '(package-initialize)'

.PHONY: deps compile lint test bench clean

deps:
	$(EMACS) -Q --batch --eval '(setq package-user-dir "$(DEPS_DIR)")' \
	  -l scripts/install-deps.el

compile:
	$(BATCH) --eval '(setq byte-compile-error-on-warn t)' \
	  -f batch-byte-compile $(wildcard $(SRC)) $(wildcard test/*.el) $(wildcard bench/*.el); \
	  status=$$?; rm -f *.elc test/*.elc bench/*.elc; exit $$status

lint:
	$(BATCH) -l package-lint \
	  --eval '(setq package-lint-main-file "prrr.el")' \
	  -f package-lint-batch-and-exit $(wildcard $(SRC))
	$(BATCH) --eval '(progn (require (quote checkdoc)) (setq checkdoc-verb-check-experimental-flag nil) (defvar prrr-checkdoc-failed nil) (setq checkdoc-create-error-function (lambda (text start _end &optional _unfixable) (setq prrr-checkdoc-failed t) (message "%s:%d: %s" (buffer-file-name) (line-number-at-pos start) text) nil)) (dolist (file command-line-args-left) (checkdoc-file file)) (kill-emacs (if prrr-checkdoc-failed 1 0)))' \
	  $(wildcard $(SRC)) $(wildcard test/*.el) $(wildcard bench/*.el)

# Test files are required, not loaded: one that requires another (as
# prrr-range-test requires prrr-diff-test) must not define its tests twice.
test:
	$(BATCH) -l test/prrr-test-helper.el \
	  $(foreach file,$(wildcard $(TESTS)),--eval "(require '$(basename $(notdir $(file))))") \
	  --eval '(ert-run-tests-batch-and-exit (quote $(SELECTOR)))'

# The budget is for the byte-compiled package, which is what users run.
# Build a throwaway compiled copy so the working tree stays free of .elc.
bench:
	@dir=$$(mktemp -d) && trap 'rm -rf "$$dir"' EXIT && \
	  cp $(SRC) bench/*.el bench/*.sh "$$dir" && \
	  $(BENCH) -L "$$dir" -f batch-byte-compile $(addprefix "$$dir"/,$(SRC)) \
	    "$$dir"/prrr-queue-bench.el "$$dir"/prrr-diff-bench.el && \
	  status=0; \
	  $(BENCH) -L "$$dir" -l "$$dir"/prrr-queue-bench.elc -f prrr-queue-bench-run || status=1; \
	  $(BENCH) -L "$$dir" -l "$$dir"/prrr-diff-bench.elc -f prrr-diff-bench-run || status=1; \
	  exit $$status

clean:
	rm -f *.elc test/*.elc bench/*.elc
