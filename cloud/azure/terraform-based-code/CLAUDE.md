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

## Where code goes (HERE)
Follow PRD §19.1. Create, in this folder:
```
versions.tf providers.tf backend.tf variables.tf locals.tf validation.tf
lifecycle.tf main.tf outputs.tf naming.tf removed.tf  Taskfile.yml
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
- Lifecycle is intent-driven: `lifecycle.{create,delete}` → module `count`; `enabled` is sugar for `create`. `enabled:false` retains (`removed{}` block) — only `delete:true` destroys. — do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development.
- **Per-item human-in-loop**: `execution.humanInteraction:true` → `scripts/approve.sh` prompts per change; CI sets false; destroys need `confirmDestroy:true` (PRD §10 U6–U8). — do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development.
- **TDD** with the finalized toolchain (PRD §14): native `terraform test` (`mock_provider`) + Terratest (integration) + `fmt`/`validate`/`tflint`; **OPA/Rego** policies over `terraform show -json`; **CUE** (`cue vet`) + **yamllint** validate `input.yaml`. Write the failing test first, then implement. `task lint validate test policy` must pass before `up`. Treat PRD §8 provider mappings as *intended* — pin `azurerm`/`azuread`/`azapi` versions and verify (PRD R-3). — do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development.
- **pre-commit** (`.pre-commit-config.yaml` here): run `pre-commit install` once; on each commit it runs the offline slice (hygiene + yamllint + `terraform_fmt`/tflint + `cue vet` + `opa check`). It's scoped to this folder and stays decoupled from the Pulumi track. — do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development.
- No secrets in git; state lives in the backend; commit `.terraform.lock.hcl`. — do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development.
- After every conversation turn, follow the `Session memory` section - do not forget to update the claude chat/conversation memory record markdown file; never forget it
- do not forget to provide git commit message, in `less than 50 words`, presented as a **single line** — subject and details on one line joined by ` -- ` (space, two hyphens, space), with no internal line breaks or wrapping, so it can be copy-pasted from the terminal in one action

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
Full report: `synthesis.md` (gitignored). Backlog tracker:
`reviewer-agent-first-synthesis-items-tracker.md`. Work it with
`/next-backlog-v1-items`.

**Scope grew mid-backlog (2026-08-26):** R-06's own re-verification work (rigorously
mutation-testing every precondition in `validation.tf`, not just the ones the
original audit flagged) surfaced 4 MORE genuinely-uncovered gaps the original
audit missed — tracked as R-22..R-25. Total action items: 14 (not the original 10).
See R-06's row in the backlog tracker for the full finding.

**Gate — do not resume Epic I at I-03 or later until this line says Done:**
Status: **In Progress** (15/16 action items Done as of 2026-08-26 — R-01 through R-10, R-22 through R-26 all fixed/redone and adversarial-review PASSed; R-26's own redo was also independently spot-checked live by the operator after a laptop-crash trust concern (R-25's + R-26's background-agent reviews had run suspiciously long) — 3 of R-25's guards and 6 of R-26's guards were personally re-verified with real, visible tool calls, all clean. Remaining: **R-27**, a same-class isolation-boundary gap the operator asked to be swept for genuinely codebase-wide — 7 negative-fixture tests (`bad_cidr_overlap_fails`, `bad_podcidr_overlap_fails`, `bad_missing_identity_fails`, `bad_reserved_renamed_fails`, `bad_backend_pg_fails`, `bad_outboundtype_fails`, `unprefixed_aks_name_fails`) have never been individually mutation-tested to confirm their *specifically claimed* guard — not some other precondition sharing the same `terraform_data` object — is what's actually firing. See R-27's row for the full finding.).

## Scope boundary
Stay in this folder. **Do NOT** read from or write to `../pulumi-based-code/` or `../prd-and-tracker-files/pulumi/` — that is a separate, parallel session. The optional cross-tool comparison lives in `../prd-and-tracker-files/COMPARISON.md` and is not needed here.
