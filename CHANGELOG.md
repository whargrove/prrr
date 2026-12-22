# Changelog

All notable changes to prrr. Versions follow
[Semantic Versioning](https://semver.org); before 1.0, a minor version may
change behavior and drop what prrr fetched from GitHub, to fetch it again.
Your queued writes, Bookmarks and mutes are always kept.

## 0.1.3 (2026-12-22)

- `(require 'prrr)` loads the whole package, forge and magit included,
  instead of setting up autoloads by hand. An installed package still
  loads on first use, through its generated autoloads, which now include
  `prrr-mark-seen` and the `prrr-show-*` commands.

## 0.1.2 (2026-12-04)

- Loading prrr changes nothing global. A Review Buffer advises magit
  when it opens, and killing the last one removes the advice; before,
  loading prrr's Review Buffer code advised three magit functions for
  the rest of the session. `unload-feature` removes the advice too.

## 0.1.1 (2026-12-04)

- `prrr.el`'s header credits the AI assistance prrr was written with
  (`Assisted-by`), as MELPA asks.

## 0.1.0 (2026-12-04)

The first release. Milestones 1 to 7 of [`SPEC.md`](SPEC.md#15-milestones).

### Review Queue

- A Review Queue section in magit-status (`prrr-queue-mode`) lists the PRs
  that want you, in two Queue Groups: **For Me**, split into Awaiting me
  and Served, and **Mine**. Each row shows its Review State, its author,
  its age and its `+added -deleted` lines.
- Oldest first, with Stacks of dependent PRs kept together and folded under
  their first row.
- Review States come from GitHub's review requests, your Teams, assignment,
  your latest review and new commits since it; assignment outranks a
  request.
- A background pull keeps the queue fresh without blocking Emacs (`G` pulls
  now). It asks forge for the PRs that want you when a selective forge
  repository has not fetched them.
- Withdraw from a PR (`x`), mute it for good (`M`), and filter drafts,
  Served PRs or those with a Pending Review (`prrr-queue-menu`).

### Review Buffer

- `RET` on a queue row, or `prrr-review`, opens a PR's Review Buffer: the
  diff from its merge base to its head, washed lazily so large PRs open
  quickly, with Threads and File Comments inline and outdated or
  not-in-range Threads grouped apart.
- A header with the PR's state, its description as GitHub renders it, Jira
  links (`t`), and the discussion: Discussion Comments and Submitted
  Reviews in order.
- Files fold away once marked Viewed (`v`), and `V` hides them; jump keys
  move between files and Threads.
- Ranges (`D`): since your last review, since you last opened the PR, one
  commit, or between two commits; `.` returns to the default. Commits are
  pinned under `refs/prrr` so a force-push does not lose them, and the
  header says when the head moved.
- Stack navigation with `>` and `<`, and a Bookmark of what you last saw.
- Tree-sitter syntax highlighting of the diff, on idle for large files
  (`L` toggles).

### Commenting and reviewing

- Comment on a line, a region or a whole file, reply, edit, delete,
  resolve, and suggest changes, in a capture buffer with `@`-mention
  completion.
- A server-side Pending Review, submitted with a Verdict (`S`) or
  discarded; Immediate Publish for a single comment.
- Every write is optimistic: it shows at once and goes through the Outbox
  (`O`), which survives restarts, retries failures and never loses what
  you wrote.

### Agents

- An Agent API (`prrr-api-*`), callable through `emacsclient -e`, reads a
  PR, its Threads, diff and Pending Review, and adds, edits, replies to,
  deletes and submits agent comments, which are flagged as the agent's.
- Agent comments can be held as proposals, accepted with `a` or rejected
  with `k`.
- Send a review to an agent (`@`), export a review as JSON and import
  comments from it, and hooks on comments, replies, submits and opened
  buffers.
