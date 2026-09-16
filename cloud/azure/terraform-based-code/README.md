# opencp-iac-tf — Terraform (HCL) track

Azure prerequisites for the openCP-dev private AKS control plane, built as Terraform (OpenTofu-compatible) IaC driven by a single `input.yaml`. This README is a quickstart stub; see the full spec before building.

- **Spec:** [`../prd-and-tracker-files/terraform/PRD.md`](../prd-and-tracker-files/terraform/PRD.md)
- **Task board:** [`../prd-and-tracker-files/terraform/Tracker.md`](../prd-and-tracker-files/terraform/Tracker.md)
- **Plain-English overview:** [`../prd-and-tracker-files/terraform/README.md`](../prd-and-tracker-files/terraform/README.md)

## Status

_(R-08, Epic-A-I-fixes: refreshed 2026-08-26 — was stale, still said "scaffolding only.")_

**Epics A through L are Done, and Epic M is in progress.** All seven level modules carry real resources — DERIVED from `modules/*/main.tf`: network 3, identity 3, egress 5, aks 1, bastion 2, access 2, remote_dns 2 resource blocks. Everything is exercised by `terraform test` with `mock_provider`; nothing here has been applied against a real subscription.

DERIVE per-item status from `tracker-status.md`, never from this file: of its 104 rows, the ones not `Done` today are **M-11, M-12 and M-13**, plus Epics N and O — M-12 is `Partial` for M-11's own reason (no CI), and an earlier version of this sentence omitted the very item that wrote it. `Tracker.md`'s own Status column is stale by design (every row reads `Backlog`) — do not read status from it.

The retrospective adversarial-audit remediation backlog, `Epic-A-I-fixes` (see this folder's `CLAUDE.md` and `reviewer-agent-first-synthesis-items-tracker.md`), is **Done** — it no longer gates anything. This paragraph previously said it "is currently in progress and gates resuming Epic I at I-03", and the paragraph above it called bastion/access/remote-dns "Epic J/K/L placeholders — no resources yet"; both were false for several epics before anyone re-read them, which is why this section now tells you to derive rather than trust it.

## Quickstart

```bash
task preflight         # verify terraform/tofu, az login+subscription, jq/yq, provider init (M-01)
task backend:bootstrap # one-time: create the azurerm state storage account + container (no-op for local backend)
task init               # terraform init -backend-config (from input.yaml's backend.* section)
task default            # lists the tasks (this is what bare `task` runs)
task install            # providers from the committed lock (M-02)
task validate           # terraform fmt -check -recursive + validate + tflint (M-04)
task lint               # yamllint + cue vet over input.yaml, + check_refs (M-12)
task test               # terraform test (mock_provider) + shell suites + opa test (M-05, M-12)
task plan               # terraform plan -out, with a saved plan (M-06)
task policy             # OPA/Rego guardrails over the SAVED plan (M-12)
task up                 # approve → apply the saved plan (M-07)
task up:<level>         # targeted apply, one level — seven of them (M-10)
task up:incremental     # every level in dependency order, one at a time (M-10)
task test:integration   # Terratest (T3) — needs REAL credentials, not in the gate
task output             # terraform output -json -> report (M-08)
task refresh            # refresh-only plan (M-09)
task destroy            # guarded destroy (M-09)
```

All of the above exist as of M-12 — **23 tasks**, derived from `task --list`. **Still open in Epic M: M-11 (the CI pipeline example, blocked on N-02), M-12 (`Partial` — its own CI clause is M-11's) and M-13 (`Partial`).** DERIVE the real list with `task --list` rather than trusting this one: before M-12 it advertised five shipped tasks as "not yet implemented" and omitted 15 of the 23, and the first rewrite then reproduced three of those omissions (`default`, `up:incremental`, `test:integration`) inside the very sentence documenting them. `task lint validate test policy` is the gate set to run before `up`.

Copy `../prd-and-tracker-files/terraform/input.example.yaml` (or `input.minimal.yaml`) into `inputs/` as your working input before running `task plan` (or `terraform plan` directly).
