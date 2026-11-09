---
description: Work through the Epic-A-I-fixes backlog (retrospective audit remediation) — same TDD + adversarial-review discipline as /next, re-pointed at reviewer-agent-first-synthesis-items-tracker.md instead of Tracker.md.
---

You are working through the **Epic-A-I-fixes** backlog — remediation items found
by a retrospective adversarial audit of every previously-completed Tracker item
(Epics A through I-02). Your working directory decides which track you're in;
if this track has no `reviewer-agent-first-synthesis-items-tracker.md`, this
command does not apply — stop and say so.

**Only the "Action items" table gates anything.** It gates the
`## Backlog: <name>` status line in this track's `CLAUDE.md` — READ that line
for whether the gate is open or closed rather than assuming. An earlier version
of this file hardcoded "must be fully Done before this track resumes Epic I at
I-03", which went stale the moment Epic I completed and then stayed wrong for
six more epics; derive the position from the track's `tracker-status.md`.

That tracker file may hold **several tables**, and they are not interchangeable:
- **Action items** (`R-NN`) — audit remediation. The default target. Gates the CLAUDE.md line.
- **Already closed** (`R-NN`) — pre-set to Done with a recorded disposition.
- **Manual validations** (`MV-n`) — operator-run checks that need live cloud credentials. **NOT yours to run or tick.** Report them; never mark one Done from a mocked run.
- **Enhancements Required** (`E-n`) — design changes the operator approved but deferred. Each changes the CONFIG CONTRACT. Valid targets, but **only when named explicitly** (see step 2).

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

   **The explicit-ID branch spans EVERY table in that file; the auto-pick
   branch does not.** `$ARGUMENTS` naming an `E-n` row targets that row and is
   the ONLY way to reach one — the auto-pick deliberately walks the Action
   items table alone, so an untargeted run will never wander into an
   enhancement. An `E-n` row is a feature, not a remediation: treat its
   `Acceptance` cell as the definition of done, and honour any "NOT in scope"
   clause written there rather than widening it.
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
7. **Mark the row Done** in `reviewer-agent-first-synthesis-items-tracker.md`
   — set its `Status` cell, and close against the row's own **`Acceptance`**
   cell, not against a reviewer's verdict (see the STOPPING RULE in `CLAUDE.md`).
   If a row you are asked to build has no `Acceptance` cell, STOP and write one
   with the operator before any code: an item with no acceptance criterion has
   nothing to close against, which is how one item once ran 59 gates.
   These `R-NN` rows are NOT rows in `tracker-status.md`, so that file normally
   needs no edit here. The exception: if the fix changes the true state of a
   **main Tracker** item (e.g. it exposes that a `Done` row is really only
   `Partial`), correct that row in `tracker-status.md` in the same turn and say
   so — a remediation finding must never leave the status record overstating
   progress.
8. **Commit message:** end your reply with a git commit message in **less than
   50 words**, referencing the row's OWN id — `R-NN (Epic-A-I-fixes)` for an
   action item, the bare id (e.g. `E-2`) for an enhancement, which is not audit
   remediation and must not be labelled as such — single line, `--`-joined, no
   internal line breaks.
9. **When the last ACTION-ITEM row goes Done:** update `CLAUDE.md`'s
   "Backlog: Epic-A-I-fixes" status line to Done and say so explicitly — that
   is what clears the gate for `/next`. Rows in the other three tables
   (`MV-n`, `E-n`, Already closed) **never** move this line in either
   direction: finishing an `E-n` does not re-open the gate, and leaving one
   open does not hold it shut.

$ARGUMENTS
