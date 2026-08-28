---
description: Work through the Epic-A-I-fixes backlog (retrospective audit remediation) — same TDD + adversarial-review discipline as /next, re-pointed at reviewer-agent-first-synthesis-items-tracker.md instead of Tracker.md.
---

You are working through the **Epic-A-I-fixes** backlog — remediation items found
by a retrospective adversarial audit of every previously-completed Tracker item
(Epics A through I-02). This backlog must be fully Done before this track
resumes Epic I at I-03. Your working directory decides which track you're in;
if this track has no `reviewer-agent-first-synthesis-items-tracker.md`, this
command does not apply — stop and say so.

## Steps
1. **Refresh (do not skip):** re-read this track's `CLAUDE.md` (Hard rules +
   Session memory + the "Backlog: Epic-A-I-fixes" section) and every row in
   `reviewer-agent-first-synthesis-items-tracker.md`. State in one line what
   the rules are before writing any code.
2. **Pick the item:** if `$ARGUMENTS` names an item ID (e.g. `R-03`), do that
   one; otherwise take the next **action-item** row (the "Action items" table)
   whose Deps are all Done, in file order. There is no sprint boundary here —
   keep going until every action-item row is Done. Rows in the "Already
   closed" table are pre-set to Done with a recorded disposition — they need
   no work; skip them without ceremony (do not re-open or re-review them
   unless the user explicitly asks).
3. **TDD:** write the FAILING test first (native `terraform test` with
   `mock_provider`), show it red, implement to the row's Acceptance, then green.
4. **Gates:** run `task lint validate test policy` (or the track equivalent).
   All must pass before you call the item done.
5. **Adversarial review (independent):** once gates are green, launch the
   `adversarial-reviewer` subagent, passing it: the item ID, the changed files
   (`git diff --name-only`), your one-line summary, AND an explicit note that
   this ID's Acceptance/Deps live in `reviewer-agent-first-synthesis-items-tracker.md`,
   **not** `Tracker.md` (that subagent defaults to the main tracker; it does not
   know about this backlog file unless told). Wait for its verdict.
   - If **CHANGES-REQUIRED**: address each finding (test-first), re-run gates,
     re-review until PASS.
   - If you consciously reject a finding, record why in the memory entry.
6. **Memory:** append a new dated entry to this track's `claude-chat-memory.md`,
   same as `/next`.
7. **Mark the row Done** in `reviewer-agent-first-synthesis-items-tracker.md`.
   These `R-NN` rows are NOT rows in `tracker-status.md`, so that file normally
   needs no edit here. The exception: if the fix changes the true state of a
   **main Tracker** item (e.g. it exposes that a `Done` row is really only
   `Partial`), correct that row in `tracker-status.md` in the same turn and say
   so — a remediation finding must never leave the status record overstating
   progress.
8. **Commit message:** end your reply with a git commit message in **less than
   50 words**, referencing the item ID as `R-NN (Epic-A-I-fixes)`, single line,
   `--`-joined, no internal line breaks.
9. **When the last action-item row goes Done:** update `CLAUDE.md`'s "Backlog:
   Epic-A-I-fixes" status line to Done, and say so explicitly — this is what
   clears the gate to resume `/next` at I-03.

$ARGUMENTS
