# CLAUDE.md — openCP-dev AKS prerequisites · Terraform (HCL) implementation

You are working in the **Terraform track** (Terraform / OpenTofu-compatible). This folder (`terraform-based-code/`) is the **project root**: all generated code lives here. Run this session with your working directory set to this folder so only this file loads (keeps it isolated from the Pulumi session).

## What you are building
The Azure prerequisites for a **private AKS cluster** (the openCP-dev control plane), as declarative **Terraform (HCL)** driven by a single `input.yaml` (via `yamldecode`). Seven logical levels, each a module: network, identity, egress (optional), aks, bastion, access, remote-dns (optional).

## Where the spec is (READ-ONLY references)
Read these before writing code — do **not** edit them:
- `../prd-and-tracker-files/terraform/PRD.md` — the implementation spec (architecture, per-level resources §8, config schema + validation §9, decisions §12, backend §11, testing §14, acceptance §18, repo layout §19.1).
- `../prd-and-tracker-files/terraform/Tracker.md` — atomic, TDD-first tasks (A-01 … O-08) in build order. **Build in Tracker order: S0 → S4.**
- `../prd-and-tracker-files/terraform/README.md` — plain-English overview.
- `../prd-and-tracker-files/terraform/input.example.yaml` and `input.minimal.yaml` — the config contract. **Copy these into `./inputs/`** as the working inputs.

## Item status lives in `tracker-status.md` (HERE) — REQUIRED, keep current
`Tracker.md` is READ-ONLY, so its own `Status` column is never updated and reads
`Backlog` for **all 104 rows** regardless of real progress — **never read status
from it.** The authoritative, committed status record is `tracker-status.md` at
this project root (one row per Tracker ID: `Done` / `Partial` / `Backlog`, plus
the owning commit). It exists because the only complete record used to be
`claude-chat-memory.md`, which is gitignored and never committed.
- **Update the item's row in `tracker-status.md` in the same turn you finish it**,
  alongside the `claude-chat-memory.md` entry — before giving the commit message.
- Unlike `claude-chat-memory.md`, this file **is** committed. Stage it with the
  item's own changes so status and code land together.
- Read it at the start of a session to see what's actually done.

## Where code goes (HERE)
Follow PRD §19.1. Create, in this folder:
```
versions.tf providers.tf backend.tf variables.tf locals.tf validation.tf
lifecycle.tf main.tf outputs.tf naming.tf  Taskfile.yml   # no removed.tf -- retain is `task retain` (state rm); see the hard rule below
inputs/      # input.example.yaml, input.minimal.yaml, input.example.tfvars, backend.hcl.example
modules/     # network identity egress aks bastion access remote_dns
scripts/     # report.sh approve.sh bootstrap_backend.sh
tests/       # *.tftest.hcl  terratest/  data/
README.md    # overview
end-user-guide.md   # REQUIRED operator guide (see below)
```

## Required deliverable: `end-user-guide.md`
Produce `end-user-guide.md` at this project root (Tracker N-09, AC-10) — a plain-English, task-oriented **operator guide** (distinct from the README overview). It must cover: prerequisites & install; quickstart (zero → running private cluster); configuring `input.yaml`; backend bootstrap; the `task` pipeline (`preflight`→`init`→`validate`→`test`→`plan`→`approve`→`up`→`output`); per-item approval + CI mode (`execution.humanInteraction`, `confirmDestroy`); lifecycle (create / decommission / retain) and the `decommission` task; connecting to the private cluster via Bastion; reading the JSON+table report; and troubleshooting common failures. Use copy-pasteable commands.

## Hard rules (decided — do not re-litigate; full list in PRD §12)
- **Terraform (HCL)**, kept **OpenTofu-compatible**; state backend **azurerm/Azure Blob** (primary) or **local** only — never the `pg` backend. — do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development.
- Backend config comes via `-backend-config` from the Taskfile (HCL backends can't read variables), driven from the YAML `backend.*` section. — do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development.
- **User-assigned identities** (control-plane + kubelet); Network Contributor on the VNet **before** the cluster (use explicit `depends_on`). — do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development.
- **Private cluster** + **system-managed private DNS** + **API Server VNet Integration** (`azapi` fallback where `azurerm` lags). — do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development.
- **Conditional Access** automated but **disabled by default** and **report-only**. — do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development.
- Lifecycle is intent-driven: `lifecycle.{create,delete}` → module `count`; `enabled` is sugar for `create`. `enabled:false` retains — only `delete:true` destroys. **Retain is `terraform state rm` via `task retain`, NOT a `removed {}` block.** This rule said `removed{}` until O-03 measured it (2026-09-25, Terraform v1.15.8 and OpenTofu v1.12.5): a `removed {}` block is mutually exclusive with the `count`-driven module block this design needs (Terraform v1.15.8: `Error: Removed module still exists`; OpenTofu v1.12.5: `Error: Removed module block still exists` -- the wording DIFFERS, though an earlier version of this rule quoted Terraform's for both), and it rejects `for_each`, so it cannot be driven from `input.yaml` at all. PRD DL-16 and Tracker O-03 corrected to match. — do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development.
- **Per-item human-in-loop**: `execution.humanInteraction:true` → `scripts/approve.sh` prompts per change; CI sets false; destroys need `confirmDestroy:true` (PRD §10 U6–U8). — do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development.
- **TDD** with the finalized toolchain (PRD §14): native `terraform test` (`mock_provider`) + Terratest (integration) + `fmt`/`validate`/`tflint`; **OPA/Rego** policies over `terraform show -json`; **CUE** (`cue vet`) + **yamllint** validate `input.yaml`. Write the failing test first, then implement. `task lint validate test policy` must pass before `up`. Treat PRD §8 provider mappings as *intended* — pin `azurerm`/`azuread`/`azapi` versions and verify (PRD R-3). — do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development.
- **pre-commit** (`.pre-commit-config.yaml` here): run
  `pre-commit install -c cloud/azure/terraform-based-code/.pre-commit-config.yaml`
  once, **from the repo root**. The `-c` is REQUIRED and was missing from this
  instruction until it was first exercised end-to-end (2026-08-30): this config
  is not at the repo root, so a plain `pre-commit install` bakes
  `--config=.pre-commit-config.yaml` into the hook and then **blocks every
  commit** with "No .pre-commit-config.yaml file was found".
  **`tflint` must be on PATH** — the `terraform_tflint` hook exits 127 without
  it and likewise blocks every commit. Both were found the first time anyone
  actually ran the hook; the instruction had never been tested. **RESOLVED
  (M-13, 2026-08-31): installed and configured.** Install it with
  `GOBIN=~/.local/bin go install github.com/terraform-linters/tflint@latest`
  — NOT the GitHub release zip, which fails TLS here because this machine's
  clock has run behind GitHub's certificate `notBefore` ("certificate is not
  yet valid"); the Go module proxy path is unaffected. Config lives in
  `.tflint.hcl` (bundled `terraform` ruleset, `recommended` preset; two
  module-level provider-pin rules disabled with reasons, since this repo pins
  centrally in `versions.tf`). The hook passes `--config` with an absolute
  path because tflint only reads `.tflint.hcl` from the directory it runs IN,
  and the hook runs once per directory. Verified: 0 issues across all 8
  directories; dropping `--config` reintroduces the warnings.
  Once installed it runs; on each commit it runs the offline slice (hygiene + yamllint + `terraform_fmt`/tflint + `cue vet` + `opa check` + `check_refs`). It's scoped to this folder and stays decoupled from the Pulumi track. — do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development.
- No secrets in git; state lives in the backend; commit `.terraform.lock.hcl`. — do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development.
- **Verification discipline (R-30 — derived from the same three defect classes recurring across I-13, J-02, J-03, K-02 and K-04). These are HARD rules, not guidance:**
  - **Derive the mutation list from the DIFF, never from memory.** Run `python3 tests/new_surface.py` before calling any item done: it prints every root passthrough, module attribute, module output, **wiring-output key**, **module variable**, **variable default**, resource, **data source**, precondition, `validation {}` and `check {}` the item ADDED. (If you change `SURFACE` in that script, re-derive this list rather than assuming it still matches.) Each one must be mutated and proven caught. Every one of the five misses above was a newly-added thing the author forgot was new.
  - **A surviving mutation is a QUESTION with three answers, not a verdict.** (1) a real coverage gap; (2) an **equivalent mutant** — the change didn't alter the value, so there is nothing to fix and it must NOT be recorded as "tested"; (3) **harness masking** — `terraform test` shares one state per file, so an earlier apply run can hide a later one's breakage; re-run that run in isolation. Decide which before writing anything into the record. Recording the wrong one produced both a false "untested" claim and a near-miss deletion of load-bearing overrides.
  - **Fixture distinctness is per-axis, not per-file.** A value must be distinct **on the axis under test** from **every fixture that reaches the same code path** — not merely "distinct from `valid.yaml`". Once a second fixture reaches a path, hardcoding to *its* values becomes undetectable.
  - **Comments and tracker rows are CLAIMS, held to the same standard as code.** Any numeric or enumerative claim ("ten blocks", "17/17 caught", "the only fixture") must be **derived, not estimated**. When correcting a false claim, **grep for it** — the same sentence is usually copy-pasted across code, tests and the tracker. `tests/check_refs.py` (wired into pre-commit) fails on any comment citing a `check`/`run`/fixture that does not exist, AND on any markdown table row in a TRACKED `.md` whose cell count disagrees with its table header — an unescaped pipe inside a cell silently splits the row. Only a header/delimiter mismatch stops GFM recognising the table at all; a DATA row with the wrong count still RENDERS, with cells dropped or shifted — which is precisely why the two instances in this repo's own records went unnoticed through repeated review, and why nothing but a checker will catch the next one. Write a literal pipe as `\|`. It reads only git-TRACKED markdown on purpose, so a stray table in the gitignored `claude-chat-memory.md` can never block a commit you have no legal way to fix. It still cannot verify COUNTS, so those remain on you and the reviewer.
  - **`python3 tests/mutation_sweep.py`** tests each root→module passthrough by mutating it ONE-SIDEDLY with a donor value borrowed from a same-typed sibling, so a CAUGHT verdict credits exactly that arg (an earlier swap-based version was unsound: a failing swap credits both args when it proves only one). Run it whenever `main.tf`'s module blocks change. **It does NOT prove all of them** — some args have no same-typed donor and some mutations abort the plan instead of failing an assertion. Read its `NOT TESTABLE` list and its post-run `COVERAGE:` line; a donor value is type-legal but **not always value-legal**. Two hand-maintained tables in that file carry the residue and MUST be kept current when `main.tf`'s module blocks change: `DONOR_OVERRIDES`, a curated legal-and-different value for each arg the automatic donor search cannot serve (every entry must be legal, so the plan runs and an assertion can fire, and different from the arg's resolved value on AT LEAST ONE fixture the suite reaches — the sweep runs the whole suite, so differing on one reached path is enough, and a boolean override necessarily equals the value on some other path, as do several non-boolean entries. An entry that matches EVERYWHERE is an equivalent mutant and will read as a coverage gap; that is the mistake to avoid, not mere equality somewhere); and `COVERED_ELSEWHERE`, which names the run asserting each multi-line `list(object)`/`map` arg that cannot be mutated in place. As of R-31 the no-same-typed-donor category is measured at ZERO and the only NOT TESTABLE entries are those 4 multi-line args. Treat PROVEN CAUGHT as the only evidence, and treat GREEN as a question with three possible causes, never as "equivalent mutant".
  - **WAIT ON THE ARTEFACT, NEVER ON A PROCESS.** To find out whether background work has finished, read what it WRITES — its log, a completion marker, or the harness's own task-completion notification. Never `pgrep`/`pkill`/`ps | grep` in a `while`/`until` loop, and never kill by command-line pattern. **`pgrep -f` matches the full command line INCLUDING THE CALLER'S OWN**, so `until ! pgrep -f my_job; do sleep 5; done` finds itself and waits forever; that exact line cost the operator ten hours on N-03 while the job's log had said, on line one, that it died two seconds after launch. `pkill -f` self-matches the same way and killed the invoking shell (exit 144). Building the pattern at runtime so it "cannot match itself" does NOT fix it — the literal is still in the waiting command's own argv; that claim was made in this repo and then disproven by demonstration. Polling a process also answers the wrong question: "something is running" is not "the work succeeded", and a crashed job looks identical to a finished one. **Fail closed on the artefact**: a log that is missing, empty, or carries no success marker means "I cannot tell", never "it succeeded" — the same rule `scripts/up.sh` enforces for a plan it cannot read. Before reporting status, READ the log and quote it; if there is no artefact, say so rather than inferring. To stop a process, resolve the PID and kill by PID. A `PreToolUse` hook (`.claude/hooks/no-process-polling.sh`, self-tested with `--selftest`) refuses the loop-and-pattern shapes **WHEN IT RUNS AT ALL — which is conditional, and the rule above stands on its own regardless.** This sentence previously asserted the refusal flatly and explained an observed non-refusal as "hooks are snapshotted at session start". Both were wrong, and the correction is worth more than the original: **the hook refused nothing on this machine until 2026-09-18**, because a managed policy blocked every user-defined hook (`/hooks` reported "Hooks Restricted by Policy ... 0 hooks configured" — user hooks from `~/.claude/settings.json`, `.claude/settings.json` and `.claude/settings.local.json` were all blocked); the operator's admin lifted it. **The snapshot explanation is also contradicted by direct evidence**: the track-level `.claude/settings.json` added that day took effect in the SAME session that created it — the `Stop` hook fired and blocked that very turn. **What does gate the hook is the LAUNCH DIRECTORY**: Claude Code reads hook settings from the folder the session started in, so a session started at the repo root saw 3 hooks while one started in this track saw 0 until this track got its own `.claude/settings.json` plus the `run-root-hook.sh` dispatcher (which resolves the repo root with `git rev-parse --show-toplevel`, so one implementation serves both). **`/hooks` is the only way to know**: it prints the count, and "0 hooks configured" means every hook in this file is decoration. Check it rather than assuming — for months of work these hooks were inert while this file claimed they protected you, which is exactly the class of false claim the R-30 rules above exist to catch, committed into the rules file itself.

## Claim verification: the ledger, the sentinel, and the two Stop gates (2026-09-21)

Built to close ONE recurring defect, which has one shape: **a status claim
sourced from memory or intent instead of from an artefact**, then repeated
because the earlier sentence became the "fact" in context. Measured instances:
"the battery is still running" for ten hours when it had died two seconds after
launch; "round 12 finished" when no response ever arrived; "15 of 15 caught"
when the shipped bytes scored 14; "I softened the README sentence" when the
bytes were identical; "task hooks rc=0" measured before the edit that broke it.

**A watchdog subagent was considered and REJECTED.** Asking "are you sure?"
queries the belief that is already wrong, and in this failure mode confidence
and truth are uncorrelated. It also adds claim surface: this repo's own
reviewers have produced a four-day-stale verdict and a PATH recipe that could
not run on this machine. Anything a reviewer could reliably check, a
deterministic hook checks better and cheaper.

**Four pieces, all repo-root, all reached from this track through
`.claude/hooks/run-root-hook.sh` so there is ONE implementation:**
- `.claude/bin/bg.sh` — run a job so "did it finish and succeed" is a FILE READ
  with THREE outcomes. An `EXIT` trap writes `=== bg.sh EXIT=<rc> ===` however
  the command ends, so the log reads DONE-OK / DONE-FAILED / RUNNING /
  **CANNOT-TELL**. That last state is the one that was silently missing: it is
  what SIGKILL, a full disk or a hypervisor stop look like, and reporting it as
  "finished" is the specific lie this exists to prevent. `bg.sh --status`.
- `.claude/hooks/ledger.sh` — **PostToolUse**. One JSONL line per tool call
  (timestamp, tool, key arg, outcome) under `~/.claude-ledger/<session>.jsonl`.
  Deliberately dumb: recording only, no verdicts, so a bug in the judge can
  never corrupt the evidence. Keyed on `session_id`, which makes it immune to
  the cross-session confound described below.
- `.claude/hooks/inject-state.sh` — **UserPromptSubmit**. Prints the background
  job table and any claim warnings **on every turn, unasked**. The original
  proposal only injected on prompts matching "is it done" — that closes the
  window at the moment the operator thinks to ask, and the ten-hour failure
  happened because nobody asked for ten hours. The bulky ledger tail still
  prints only when the prompt is actually asking.
- `.claude/hooks/check-claims.sh` — **Stop**. Reads the last assistant message
  from `transcript_path`, strips `code spans` and quoted text (so DISCUSSING a
  claim is not making one), matches four claim families (execution, edit,
  job-state, result) and checks each against the ledger slice for THIS TURN —
  entries newer than the marker `inject-rules.sh` stamps.

**`CLAUDE_CLAIM_MODE` = `warn` (DEFAULT) / `block` / `off`.** warn records to
`~/.claude-claims/<session>.warn` and `inject-state.sh` surfaces it next turn,
so warn is **not silent** — which is why L3 was built before L2. **The default
is warn on purpose:** on 2026-09-18 a blocking Stop hook in this repo fired on a
false positive and instructed the model to overwrite a correct, twice-committed
`tracker-status.md` row for M-05. A guard whose failure mode is "corrupt the
thing you protect" must earn `block` with real data first. Flip it only after a
stretch of clean warnings.

**Verify it WORKS, do not assume:** `.claude/hooks/selftest-all.sh` runs every
suite and is the only figure worth quoting — counts hardcoded into prose go
stale inside their own commit, as this file has repeatedly proved. Separately,
`/hooks` is the only way to know the hooks are LOADED; "0 hooks configured"
means every word above is decoration.

**HONEST LIMITS — do not let this section over-promise:**
- `check-claims.sh` **is a grep.** False negatives are guaranteed; a claim
  phrased unusually sails through. It shrinks the class, it does not close it.
  The target is "every claim you would act on cites an artefact", never "no
  hallucination".
- The ledger's `ok` is **best-effort**. PostToolUse carries no POSIX exit status,
  so `ok:false` means the harness reported an error or interrupt, NOT `rc != 0`.
  A command that exits 1 inside a successful tool call records `ok:true`. For a
  real exit code, run it under `bg.sh` and read the sentinel.
- The quote/code-span stripping that prevents false positives can also hide a
  real claim the model happened to quote.
- **Cross-session attribution is UNSOLVED.** The turn marker is per-session but
  `claude-chat-memory.md` and `tracker-status.md` are shared, so a concurrent
  session in this track can satisfy `enforce-memory.sh`'s gate on your behalf.
  That is exactly how the M-05 false positive reached gate 2. Known residual.
- Everything **fails open** except `check-claims.sh` in `block` mode. A guard
  that can wedge the session is worse than a guard that is absent.

## Session memory (`claude-chat-memory.md`) — REQUIRED, maintain continuously
Maintain a `claude-chat-memory.md` file at this project root (HERE, in `terraform-based-code/`) as the **living transcript of this track's Claude Code conversation** — every operator prompt, in order, and the full substance of your response (what you found, decided, created, ran, and what you proposed next). Purpose: the operator can resume work on this track from any machine or in a brand-new session without re-explaining context.
- **One file per track, never shared.** This file belongs only to the Terraform track. Never read, write, or merge content with `../pulumi-based-code/claude-chat-memory.md` — that belongs to the separate, parallel Pulumi session (same isolation as the scope boundary below).
- **Append-only.** After every exchange that changes context, decisions, or files, add a new dated/numbered entry with the prompt and a full-detail response summary. Never rewrite, compress, or delete prior entries — this file's value is its completeness across sessions.
- If it doesn't exist yet in this folder, create it the first time this instruction applies (backfill prior turns from your available context if the file is new but the conversation isn't).
- **Local-only — never commit it.** `claude-chat-memory.md` is repo-wide `.gitignore`d on purpose (the operator keeps their own backup, e.g. OneDrive, of the whole working tree). Keep maintaining it on disk every session, but never `git add`/stage it, and if you ever see it tracked, untrack it (`git rm --cached`) rather than committing further changes to it.

## Backlog: Epic-A-I-fixes (retrospective audit remediation)
A retrospective adversarial audit (2026-08-19) reviewed every Tracker item marked
Done from Epic A through I-02, using the `adversarial-reviewer` subagent per epic
plus a 3-skeptic majority-vote verification pass on every flagged finding. It
surfaced 21 items total: 10 requiring action (one real functional/correctness
bug in G-03; the rest missing regression-test coverage for implemented guards,
plus a few optional/nice-to-have items) and 11 already closed (self-remediated,
explicitly deferred to a later epic, or a content-free reviewer placeholder).
Full report: `synthesis.md` (TRACKED and committed — `.gitignore`'s entry for it is commented out; this matters because `tests/check_refs.py` now checks tracked markdown). Backlog tracker:
`reviewer-agent-first-synthesis-items-tracker.md`. Work it with
`/next-backlog-v1-items`.

**Scope grew mid-backlog (2026-08-26):** R-06's own re-verification work (rigorously
mutation-testing every precondition in `validation.tf`, not just the ones the
original audit flagged) surfaced 4 MORE genuinely-uncovered gaps the original
audit missed — tracked as R-22..R-25. Total action items: 14 at that point (not the original 10) — STALE, and kept only as the record of that moment: the backlog later grew to **20** (R-01..R-10 and R-22..R-31, derived from the action table), all Done, as the gate line below states.
See R-06's row in the backlog tracker for the full finding.

**Gate — do not resume the main Tracker (THE TRACKER IS NOW EXHAUSTED: RE-DERIVED 2026-11-11, and first at 2026-10-19, from `tracker-status.md` — the date is the VM clock's, which this line first gave as 2026-10-21 because the mounted filesystem's mtimes THEN ran about 2.46 days ahead of it (**NEVER QUOTE THAT FIGURE OR ANY OTHER: THE OFFSET IS TIME-VARYING AND THIS LINE HAS CARRIED A WRONG ONE TWICE** -- first a constant ~2.46 d in the present tense, then "the drift is GONE", which round 14 of O-08 falsified by measuring it live. Known points: 212322 s on 2026-10-19, ~0 s during `o08_gates13`/`o08_gates14` where `NTP_SYNC=yes`, and 65681 s at 2026-10-22T22:38Z with `NTPSynchronized: no` and `chronyc tracking` reporting the clock 65680 s SLOW of NTP. Derive it before reading any mtime: `t=$(mktemp -p . .p.XXXX); touch "$t"; expr $(stat -c %Y "$t") - $(date -u +%s); rm -f "$t"`**); dates in these records follow the guest clock so they agree with the `bg.sh` sentinels and commit timestamps beside them, and the O-08 row states the drift with the recipe printed in that file's Summary: **98 Done, 4 Partial, 2 Backlog of 104 rows**, last row `O-08` Done, Partial `N-04 N-05 O-03 O-07`, Backlog `N-07 N-08`. **THIS LINE HAS NOW GONE STALE TWICE AND THE SECOND TIME TOOK ONE DAY, NOT SIX EPICS:** it read `97 / 5 / 2` with `O-01` among the Partials until 2026-11-11, because `R-39` closed O-01's sole unmet clause (per-ITEM lifecycle scope) on 2026-11-10 and flipped that row to `Done` without this sentence or `tracker-status.md`'s own Summary table being re-derived beside it. Nothing gates either copy — `check_refs.py` checks a table's arity, never its arithmetic — so this will happen again to whoever quotes it. Run the recipe in that file's Summary block; do not read the figures here. The figures this line carried — 93/5/6, last Done `O-02`, with `O-08` listed as Partial — were DERIVED 2026-09-29 and went stale across the rest of Epic O, which is the same decay this gate's own retired paragraphs are labelled for; re-derive before quoting. There is no 'next item' left for `/next` to pick: what remains is five deliberate Partials and two Backlog rows, each explained in its own row, plus the separately-gated work in `reviewer-agent-first-synthesis-items-tracker.md` — the post-audit improvements table and the operator-approved-but-deferred `Enhancements Required` section, E-1 `outboundType` and E-2 `lifecycle.deployed`, the latter of which is what keeps O-07 Partial) until this line says Done:**
Status: **Done** (all 21 Epic-A-I audit action items Done. **Post-audit verification improvements are tracked in a SEPARATE table in `reviewer-agent-first-synthesis-items-tracker.md` and are deliberately OUTSIDE this gate** (that file now holds FOUR tables: the audit action items, the post-audit improvements, — added at N-05 — a `Manual validations` operator checklist of clauses only a live Azure subscription can prove, and — added 2026-09-29 — an `Enhancements Required` section for design changes the operator has APPROVED BUT DEFERRED (E-1 authored `outboundType`, E-2 `lifecycle.deployed`), each of which changes the CONFIG CONTRACT and so belongs to its own Tracker item. This sentence read THREE for one turn after the fourth section was added at the operator's request and the count was not updated with it — the exact stale-numeric-claim defect R-30 exists to catch, committed into the file that defines R-30. Only the FIRST feeds this gate. The other three gate nothing, and the claim is DERIVED rather than asserted: `check_refs.py` does read this file — it scans every TRACKED `.md` for table arity, so a malformed MV row fails `task lint` like any other table — and `tests/test_n04_ordering.sh` and `tests/test_n05_idempotency.sh` each cite it in a comment. What nothing does is derive STATUS from it: no script reads an MV row's `☐`, and the rows are keyed `MV-n` with a checkbox, so neither a `| R-` nor a `| Done |` scan can pick them up. An earlier version of this sentence said "no script or task parses that file at all", which was simply false.) — they are scheduled work raised by later reviews, not audit remediation, so they must never make this line read anything but Done or not-Done on the audit's own terms. If a row is ever added to the AUDIT ACTION-ITEMS table that is a genuine audit finding, this line must go back to a non-Done status and the gate must close. An earlier version of this line read "Done for gating purposes" with a paragraph explaining why `/next` should proceed anyway; review called that a dodge — correctly, since `/next` tests whether this line "isn't marked Done", and hedging converted a bright line into a judgment call I had pre-answered for the reader. Original closure: all action items Done — **21** as of 2026-09-01, not the 20 this line carried before: **R-32** was added and closed that day by operator decision, amending B-05/B-06 with two DL-9 inbound-subnet fitness preconditions, delegation and reserved-outbound. **21 IS THE ACTION-ITEM COUNT, AND COUNTING THE TABLE'S ROWS DOES NOT GIVE IT — that instruction stood here and returned the wrong answer (round-8/F9 audit, 2026-09-29).** The table holds **32** rows: `R-01..R-10` and `R-22..R-32` are the **21 action items**, while `R-11..R-21` are the **11 already-closed** findings the audit recorded but did not action (10 + 11 = the 21 the paragraph above calls "21 items total", which is a DIFFERENT 21 — the collision is unfortunate and is why this is spelled out). Re-derive the action items as `R-01..R-10` + `R-22..R-32`, not as a row count. Note 8 of them read `Done — <commentary>` rather than a bare `Done`, so a naive `| Done |` grep undercounts, which is how a first attempt at re-deriving this number got 13. Original closure was 20/20 as of 2026-08-30 — R-31 closed the root-passthrough falsifiability residue: the mutation sweep went from a measured `COVERAGE: 44/68` to `64/68` (as measured at R-31, PRE-Epic-L; Epic L's first passthroughs took the tree to 72 args, and it has moved again since — RE-MEASURED 2026-09-29: **74** passthroughs, 70 with a donor, 4 NOT TESTABLE, 0 no-donor. Re-derive before quoting; `python3 tests/mutation_sweep.py --list` prints it) with 0 GREEN and 0 INVALID (both figures are printed by the tool; reproduced independently by reviewers), the remaining 4 being multi-line `list(object)`/`map` args that cannot be mutated in place and now carry a verified `COVERED_ELSEWHERE` citation naming the run that asserts each. One real operator-facing bug was found and fixed on the way: the three AKS addon/autoscaler booleans were only proven in the ON direction, so `main.tf` ignoring `input.yaml` and always enabling monitoring or autoscaling passed the entire suite. A later adversarial review then found the first fix incomplete for the same underlying reason — all three axes set to one value proves each is READ but not that it is read from its OWN key, and two wrong-key mutations stayed green — closed with a second fixture so all six wrong-key pairings fail. Epic-A-I-fixes is fully closed; `/next` may resume the main Tracker — at **Epic O** as of 2026-09-29, NOT Epic L, which this line said for three epics after L, M and N completed. Derive the position from `tracker-status.md` rather than from this sentence; it has gone stale once per epic.)

Prior history of this gate (RETIRED — superseded by the Status line above; kept
for the reasoning, and for the two of its figures that are still current: its
`68` went stale when Epic L's first passthroughs took the tree to 72 args —
re-measured 2026-08-31 as `COVERAGE: 68/72`, 0 GREEN, 0 INVALID — but
its `4` not-testable and `0` no-donor both still hold — re-derived from
`mutation_sweep.py --list`. **DATED RE-MEASUREMENT (2026-09-29): the tree
now carries 74 passthroughs, 70 with a donor, 4 NOT TESTABLE, 0 no-donor.**
The `72` above is left AS WRITTEN on purpose: this paragraph is retired and
kept as a record of what was true when it was written, and editing a figure
inside a preserved history would falsify the history rather than correct it.
Its `4` and `0` remain accurate at the new total, which is why they were
described as still holding. An earlier version of this line said ALL its
figures were stale, which traded a stale number for a false sentence): R-30 (the
mechanism fixes) is Done, but running the tool it delivered produced a measured
result that opened R-31 — a substantial fraction of the 68 root passthroughs
were not proven falsifiable, some aborting as INVALID (a donor value is
type-legal but not always value-legal), some equivalent mutants, and 12 unable
to be paired at all. That paragraph also said "the exact figure is deliberately
not quoted here", warned that R-31 BLOCKED Epic L, and asked for an operator
decision. All four of those statements are now false: the figure IS quoted above
(44/68 -> 64/68 as measured at R-31, pre-Epic-L), the not-testable residue is 4 and not 12 — and
of those, ZERO are unpairable: `--list` reports 0 no-donor args, the 4 being
multi-line RHS that cannot be mutated in place at all — R-31 is Done and
blocks nothing, and no operator decision is outstanding. The lesson the
paragraph was trying to teach still holds and is why it is labelled rather than
deleted — every number written into this gate went stale within its own commit,
which is exactly what happened to it.

Prior history of this gate (RETIRED — an earlier round of the same work; its
closing line "Epic J may resume at J-03" is long stale, Epics J and K having
since completed): a 57-arg mutation sweep of `main.tf`'s root->module passthroughs found **30 of
57 silently accepted a wrong value** (aks 17, egress 5, network 4, identity 4)
— each module's own tests hand-supply those values, so they prove the resource
but never the WIRING. Closed all 30 with R-10-style `wiring` pass-through
outputs asserted from the root tests. The round-1 adversarial review then found
the sweep itself was flawed — its "wrong" values were semantically invalid, so
24 args scored as caught merely because the plan crashed; re-run with legal
values, **19 were still uncovered**, including a `control_plane_uami_id` <->
`kubelet_uami_id` swap that left the whole suite green (the DL-4/R-5 guarantee).
All 19 closed. A round-2 review then found 2 more (`role_assignments[].assignee`
— which silently gave the VNet role to the kubelet UAMI — and
`subnets[].address_prefix`), both sub-fields of compound args, plus a
dropped-arg class where deleting a passthrough whose module default matched the
fixture left the suite green. All closed and mutation-verified.
Lesson: a mutation proves nothing unless it is both DIFFERENT from the real
value and LEGAL enough to reach the assertion; and compound args need their
SUB-FIELDS covered, not just the arg. Epic J may resume at J-03.

Prior history of this gate (RETIRED — an earlier closure of the same backlog;
its closing directive "`/next` may resume Epic I at I-03" is long stale, Epic I
and Epics J and K having since completed): **Done** (17/17 action items Done as of 2026-08-26 — R-01 through R-10 and R-22 through R-28 all fixed and adversarial-review PASSed. This round included a genuine methodology audit chain: R-26 found `terraform test`'s skip-after-failure artifact had let several earlier "stayed green" claims go unverified; R-27, prompted by the operator directly after a background-agent trust concern, swept the whole suite for the broader class of that mistake (an isolation boundary too broad to prove anything) and found a real, previously-hidden bug in R-28 (`bad_podcidr_overlap_fails` was passing via an unrelated guard, never its claimed one) — fixed and mutation-test-proven. Epic-A-I-fixes is fully closed; `/next` may resume Epic I at I-03.).

## STOPPING RULE — how an item CLOSES (added 2026-11-04 after O-08 ran 59 gates over 16 days)

**This section OVERRIDES the open-ended "re-review until PASS" step in `/next`.**
It exists because O-08 measured its own failure mode: **58 of 59 gate logs
carried `RC_test=0`, all 59 carried `RC_lint=0` and `RC_validate=0`** (derive it:
`grep -h '^RC_test=' ~/.claude-bg/o08_gates*.log | sort | uniq -c`). The row's
Acceptance is "assertions pass". It passed at gate 1 on 2026-10-19 and at 58 of
the 59 gates since. **Sixteen days and fifty-eight of those gates bought nothing
the Acceptance asked for.** What the later rounds found was almost entirely
defects in the author's OWN COMMENTARY — stale figures in a comment block and
stale prose in a `tracker-status.md` row that reached **352 KB on one line**.
That is a loop with no fixed point: every round's "fixes" write new prose, the
next round correctly finds the new prose stale, and a gate plus a round is spent
on it. Closing that loop is worth more than any finding inside it.

**The four rules. They are HARD.**

1. **CLOSE ON THE ACCEPTANCE CRITERION, NOT ON A REVIEWER'S MOOD.** An item is
   Done when the row's own Acceptance text is satisfied and the gates are green.
   A reviewer verdict is INPUT, never the gate. "The reviewer has not returned
   PASS yet" is not a reason to hold an item open; "an assertion fails" is.

2. **TWO REVIEW ROUNDS PER ITEM, MAXIMUM.** Round 1 reviews the code against the
   Acceptance. Round 2 confirms the round-1 fixes. **If a round returns only
   findings about comments, counts in prose, or tracker wording, the fix is to
   DELETE the prose, not to re-verify it — and that deletion needs no new round.**
   A third round requires the OPERATOR to ask for it, in writing, naming what
   they want re-examined. Never propose one.

3. **PROSE IS NOT AN ARTEFACT. A NUMBER IN A COMMENT MUST BE GATED OR GONE.**
   R-30 says a numeric claim must be derived, not estimated. This adds the other
   half: if a figure is not asserted by a live check, it must not be written
   down at all. Do not record measurements "for the record" in a comment or a
   tracker row — they go stale inside their own commit, and this file and that
   row have both proved it repeatedly. **The record of a measurement is the LOG
   that measured it**, cited by path, not a retyped number.

4. **NEVER DESCRIBE A LAUNCH YOU HAVE NOT MADE.** The recurring "did you actually
   trigger it?" failure has exactly one cause: a sentence of intent ("next I will
   launch X") written in one turn and read back in a later turn as if it were a
   fact. Therefore: **launch it in the SAME tool block as the sentence that
   mentions it, then report the log path and PID from the launch result.** If it
   cannot be launched in that block, say NOTHING about it. Phrases like "I will
   trigger", "next I'll run", "then I'll launch" are BANNED in user-facing text.
   Status answers come from `bg.sh --status` and the sentinel, every time.

**What this does NOT relax:** every R-30 rule, every verification-discipline
rule, the bracket digests, `bg.sh`, and "wait on the artefact, never on a
process" all stand unchanged. This section limits how long an item may stay
OPEN. It does not license an unverified claim — it removes the claim surface
that kept producing them.

## Scope boundary
Stay in this folder. **Do NOT** read from or write to `../pulumi-based-code/` or `../prd-and-tracker-files/pulumi/` — that is a separate, parallel session. The optional cross-tool comparison lives in `../prd-and-tracker-files/COMPARISON.md` and is not needed here.
