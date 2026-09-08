# opencp-iac-tf — Terraform (HCL) track

Azure prerequisites for the openCP-dev private AKS control plane, built as Terraform (OpenTofu-compatible) IaC driven by a single `input.yaml`. This README is a quickstart stub; see the full spec before building.

- **Spec:** [`../prd-and-tracker-files/terraform/PRD.md`](../prd-and-tracker-files/terraform/PRD.md)
- **Task board:** [`../prd-and-tracker-files/terraform/Tracker.md`](../prd-and-tracker-files/terraform/Tracker.md)
- **Plain-English overview:** [`../prd-and-tracker-files/terraform/README.md`](../prd-and-tracker-files/terraform/README.md)

## Status

_(R-08, Epic-A-I-fixes: refreshed 2026-08-26 — was stale, still said "scaffolding only.")_

Epics A through I-02 are implemented and tested (`terraform test`, `mock_provider`): config/validation, backend selection, naming/report utils, root wiring, and the network/identity/egress modules are complete with real resources; the aks module has its cluster skeleton and node pool so far, with the rest of Epic I (network profile, private cluster, RBAC, identity wiring, etc.) still to come. bastion/access/remote-dns remain Epic J/K/L placeholders — no resources yet.

A retrospective adversarial-audit remediation backlog, `Epic-A-I-fixes` (see this folder's `CLAUDE.md` and `reviewer-agent-first-synthesis-items-tracker.md`), is currently in progress and gates resuming Epic I at I-03. See the Tracker for exact per-item build status.

## Quickstart (once the pipeline exists)

```bash
task preflight         # verify terraform/tofu, az login+subscription, jq/yq, provider init (M-01)
task backend:bootstrap # one-time: create the azurerm state storage account + container (no-op for local backend)
task init               # terraform init -backend-config (from input.yaml's backend.* section)
task validate           # terraform fmt -check + validate + tflint [not yet implemented — Epic M]
task test               # terraform test (mock_provider) [not yet implemented — Epic M]
task plan               # terraform plan [not yet implemented — Epic M]
task up                 # approve → terraform apply [not yet implemented — Epic M]
task output             # terraform output -json -> report [not yet implemented — Epic M]
```

Today, `init` and `backend:bootstrap` (Epic C) and `preflight` (M-01) exist — the rest of this pipeline lands in Epic M. Derive what is actually there with `task --list` rather than trusting this list, which has now gone stale twice. Until then, run the underlying tools directly: `terraform fmt -check && terraform validate`, `terraform test`, `terraform plan`, etc.

Copy `../prd-and-tracker-files/terraform/input.example.yaml` (or `input.minimal.yaml`) into `inputs/` as your working input before running `task plan` (or `terraform plan` directly).
