# CLAUDE.md — openCP-dev AKS prerequisites · Pulumi (Python) implementation

You are working in the **Pulumi track**. This folder (`pulumi-based-code/`) is the **project root**: all generated code lives here. Run this session with your working directory set to this folder so only this file loads (keeps it isolated from the Terraform session).

## What you are building
The Azure prerequisites for a **private AKS cluster** (the openCP-dev control plane), as declarative **Pulumi (Python)** IaC driven by a single `input.yaml`. Seven logical levels: network, identity, egress (optional), aks, bastion, access, remote-dns (optional).

## Where the spec is (READ-ONLY references)
Read these before writing code — do **not** edit them:
- `../prd-and-tracker-files/pulumi/PRD.md` — the implementation spec (architecture, per-level resources §8, config schema + validation §9, decisions §12, backend §11, testing §14, acceptance §18, repo layout §19.1).
- `../prd-and-tracker-files/pulumi/Tracker.md` — atomic, TDD-first tasks (A-01 … O-08) in build order. **Build in Tracker order: S0 → S4.**
- `../prd-and-tracker-files/pulumi/README.md` — plain-English overview.
- `../prd-and-tracker-files/pulumi/input.example.yaml` and `input.minimal.yaml` — the config contract. **Copy these into `./inputs/`** as the working inputs.

## Where code goes (HERE)
Follow PRD §19.1. Create, in this folder:
```
Pulumi.yaml  Pulumi.<stack>.yaml  requirements.txt  Taskfile.yml  __main__.py
inputs/      # input.example.yaml, input.minimal.yaml (copied from the spec)
opencp/      # config.py backend.py report.py approval.py lifecycle.py naming.py + levels/
scripts/     # bootstrap_backend.sh (non-imported helpers)
tests/       # unit/  pulumi/  data/
README.md    # overview
end-user-guide.md   # REQUIRED operator guide (see below)
```

## Required deliverable: `end-user-guide.md`
Produce `end-user-guide.md` at this project root (Tracker N-07, AC-10) — a plain-English, task-oriented **operator guide** (distinct from the README overview). It must cover: prerequisites & install; quickstart (zero → running private cluster); configuring `input.yaml`; backend bootstrap; the `task` pipeline (`preflight`→`backend:init`→`test`→`preview`→`approve`→`up`→`output`); per-item approval + CI mode (`execution.humanInteraction`, `confirmDestroy`); lifecycle (create / decommission / retain) and the `decommission` task; connecting to the private cluster via Bastion; reading the JSON+table report; and troubleshooting common failures. Use copy-pasteable commands.

## Hard rules (decided — do not re-litigate; full list in PRD §12)
- **Pulumi (Python)**; state backend **Azure Blob** (primary) or **local file** only — never SQLite/Postgres. — do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development.
- **User-assigned identities** (control-plane + kubelet); Network Contributor on the VNet **before** the cluster. — do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development.
- **Private cluster** + **system-managed private DNS** + **API Server VNet Integration**. — do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development.
- **Conditional Access** automated but **disabled by default** and **report-only**. — do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development.
- Lifecycle is intent-driven: `lifecycle.{create,delete}` (present / decommission / retain / conflict); `enabled` is sugar for `create`. `enabled:false` retains — only `delete:true` destroys. — do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development.
- **Per-item human-in-loop**: `execution.humanInteraction:true` prompts per change; CI sets false; destroys need `confirmDestroy:true` (PRD §10 U6–U8). — do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development.
- **TDD** with the finalized toolchain (PRD §14): `pytest` (unit) + Pulumi mock tests (`pulumi.runtime.set_mocks`); **OPA/Rego** policies over `pulumi preview --json`; **CUE** (`cue vet`) + **yamllint** validate `input.yaml`. Write the failing test first, then implement to the task's Acceptance. `task lint policy test` must pass before `up`. Treat PRD §8 provider mappings as *intended* — pin `pulumi_azure_native`/`pulumi_azuread` versions and verify (PRD R-3). — do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development.
- **pre-commit** (`.pre-commit-config.yaml` here): run `pre-commit install` once; on each commit it runs the offline slice (hygiene + yamllint + `ruff`/`ruff-format` + `cue vet` + `opa check`). It's scoped to this folder and stays decoupled from the Terraform track. — do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development.
- No secrets in git; state lives in the backend, not the repo. — do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development.
- After every conversation turn, follow the `Session memory` section - do not forget to update the claude chat/conversation memory record markdown file; never forget it
- do not forget to provide git commit message, in `less than 50 words`, presented as a **single line** — subject and details on one line joined by ` -- ` (space, two hyphens, space), with no internal line breaks or wrapping, so it can be copy-pasted from the terminal in one action

## Session memory (`claude-chat-memory.md`) — REQUIRED, maintain continuously
Maintain a `claude-chat-memory.md` file at this project root (HERE, in `pulumi-based-code/`) as the **living transcript of this track's Claude Code conversation** — every operator prompt, in order, and the full substance of your response (what you found, decided, created, ran, and what you proposed next). Purpose: the operator can resume work on this track from any machine or in a brand-new session without re-explaining context.
- **One file per track, never shared.** This file belongs only to the Pulumi track. Never read, write, or merge content with `../terraform-based-code/claude-chat-memory.md` — that belongs to the separate, parallel Terraform session (same isolation as the scope boundary below).
- **Append-only.** After every exchange that changes context, decisions, or files, add a new dated/numbered entry with the prompt and a full-detail response summary. Never rewrite, compress, or delete prior entries — this file's value is its completeness across sessions.
- If it doesn't exist yet in this folder, create it the first time this instruction applies (backfill prior turns from your available context if the file is new but the conversation isn't).
- **Local-only — never commit it.** `claude-chat-memory.md` is repo-wide `.gitignore`d on purpose (the operator keeps their own backup, e.g. OneDrive, of the whole working tree). Keep maintaining it on disk every session, but never `git add`/stage it, and if you ever see it tracked, untrack it (`git rm --cached`) rather than committing further changes to it.

## Scope boundary
Stay in this folder. **Do NOT** read from or write to `../terraform-based-code/` or `../prd-and-tracker-files/terraform/` — that is a separate, parallel session. The optional cross-tool comparison lives in `../prd-and-tracker-files/COMPARISON.md` and is not needed here.
