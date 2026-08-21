---
description: Continue the active track — refresh rules, pick the next unblocked Tracker item, TDD it, run an independent adversarial review, update memory, output a <50-word single-line commit message.
---

You are continuing the **current track** — your working directory decides which
track you're in. The standing rules (this track's `CLAUDE.md` Hard rules +
Session memory, the active epic's Tracker rows, and the current sprint's exit
criteria) were just re-injected by the `UserPromptSubmit` hook; honor them.

## Steps
1. **Refresh (do not skip):** re-read this track's `CLAUDE.md` (Hard rules +
   Session memory) and the relevant epic's rows in the track's `Tracker.md`
   (auto-discovered; conventionally at `../prd-and-tracker-files/<track>/Tracker.md`).
   State in one line what the rules are before writing any code. Also check
   `CLAUDE.md` for any `## Backlog: <name>` gate section — if one exists and
   its status line isn't marked Done, stop here and route to that backlog's
   own dedicated command instead of continuing with the main Tracker.
2. **Pick the item:** if `$ARGUMENTS` names a Tracker ID (e.g. `G-04`), do that
   one; otherwise take the next item whose dependencies are all Done, in Tracker
   order. Keep only ~1–2 items In Progress. Do not cross the sprint boundary —
   stop for review when the current sprint's exit criteria are met.
3. **TDD:** write the FAILING test first (native `terraform test` / `pytest`
   with mocks, per the track). Show it red, implement to the row's Acceptance,
   then green.
4. **Gates:** run `task lint validate test policy` (or the track equivalent).
   All must pass before you call the item done.
5. **Adversarial review (independent):** once gates are green, launch the
   `adversarial-reviewer` subagent (Task tool), passing it the Tracker ID, the
   changed files (`git diff --name-only`), and your one-line summary. Wait for
   its verdict.
   - If **CHANGES-REQUIRED**: address each finding (write/adjust the failing test
     first, per TDD), re-run gates, and re-review until PASS.
   - If you consciously reject a finding, record why in the memory entry.
   - Only proceed once it returns PASS (or a recorded, justified override).
6. **Memory:** append a new dated entry to this track's `claude-chat-memory.md`
   — the prompt, the full substance of what you found/decided/created/ran, the
   reviewer's verdict + any findings, and the next item. (The Stop hook refuses
   to finish otherwise.)
7. **Commit message:** end your reply with a git commit message in **less than
   50 words**, referencing the Tracker ID, presented as a **single line** —
   subject and details on one line joined by ` -- ` (space, two hyphens, space),
   with no internal line breaks or wrapping, so it can be copy-pasted from the
   terminal in one action.

$ARGUMENTS
