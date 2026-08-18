# opencp-iac-tf — Terraform (HCL) track

Azure prerequisites for the openCP-dev private AKS control plane, built as Terraform (OpenTofu-compatible) IaC driven by a single `input.yaml`. This README is a quickstart stub; see the full spec before building.

- **Spec:** [`../prd-and-tracker-files/terraform/PRD.md`](../prd-and-tracker-files/terraform/PRD.md)
- **Task board:** [`../prd-and-tracker-files/terraform/Tracker.md`](../prd-and-tracker-files/terraform/Tracker.md)
- **Plain-English overview:** [`../prd-and-tracker-files/terraform/README.md`](../prd-and-tracker-files/terraform/README.md)

## Status

Scaffolding only (Tracker Epic A). No modules have resources yet — see the Tracker for build order (S0 → S4).

## Quickstart (once the pipeline exists)

```bash
task preflight   # verify terraform/tofu, az login, jq/yq
task init        # terraform init -backend-config (from input.yaml's backend.* section)
task validate    # terraform fmt -check + validate + tflint
task test         # terraform test (mock_provider)
task plan        # terraform plan
task up          # approve → terraform apply
task output      # terraform output -json -> report
```

Copy `../prd-and-tracker-files/terraform/input.example.yaml` (or `input.minimal.yaml`) into `inputs/` as your working input before running `task plan`.
