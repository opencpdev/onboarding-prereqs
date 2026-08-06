# openCP-dev AKS prerequisites — Pulumi vs Terraform (tool comparison)

This is the **neutral, cross-track** document. The two implementation packages — [`pulumi/`](./pulumi/) and [`terraform/`](./terraform/) — are each **fully self-contained**: you can read and build either one without opening the other. This file exists only for the deliberate side-by-side comparison; neither package depends on it.

---

## 1. Why two implementations

The Azure prerequisites for a private AKS control-plane cluster are specified once and implemented **twice** — once in Pulumi (Python), once in Terraform (HCL) — so the team can evaluate the two IaC tools on identical, real work and decide which to adopt. Plan: build the Pulumi track first, the Terraform track next, then compare.

To keep the comparison **fair**, everything except the engine is held constant:

- **Same input contract** — both read the same `input.yaml` shape (same keys, same meaning). Only the tool-shaped bits differ (`backend` fields; Pulumi `stack` vs Terraform `workspace` mapping).
- **Same 7-level decomposition** — network, identity, egress, aks, bastion, access, remote-dns.
- **Same naming rules and decisions** — the decision log (DL-1…DL-18) is the same set of conclusions in both packages.
- **Same operator UX** — plan/preview → per-item approval → apply; JSON+table reports; dependency preflight.
- **Same orchestration** — a `Taskfile.yml` with the **same task names**, so `task preflight`, `task plan`/`preview`, `task up`, `task output` mean the same thing in both, local and in CI.

Only the IaC engine changes. That isolation is the whole point: any difference you observe in authoring effort, provider coverage, validation, testing, or state handling is attributable to the **tool**, not to how the two were specified.

---

## 2. Side-by-side (at a glance)

| Topic | Pulumi track | Terraform track |
|---|---|---|
| Language | Python | HCL (declarative), OpenTofu-compatible |
| Config input | `input.yaml` → typed Python dataclasses | Same `input.yaml` → `yamldecode` into `locals` (`*.tfvars` alternative documented) |
| Validation | Rich, imperative Python in `config.py` | `precondition` gates (hard-fail) + `check` blocks (advisory) + `terraform test`; some cross-field checks are harder to express in HCL |
| Backend config | Built freely from YAML by `backend.py` | Cannot use variables → supplied via `-backend-config`, assembled from YAML by the Taskfile |
| State backends | Azure Blob (primary) / local file — no SQL backend exists | azurerm/Azure Blob (primary) / local — `pg` backend exists but is deliberately excluded |
| Provider(s) | `pulumi_azure_native` (ARM-direct) + `pulumi_azuread` | `azurerm` + `azuread` + `azapi` (escape hatch for preview/GA-gap resources) |
| Preview-feature gaps | ARM-direct coverage is broad | fall back to `azapi` where `azurerm` lags |
| Enable/disable a level | dispatch in code (register or not) | module `count = create ? 1 : 0` |
| Lifecycle / decommission | `lifecycle.{create,delete}`; retain via `retain_on_delete` / `pulumi state delete` | `lifecycle.{create,delete}`; retain via `removed { lifecycle { destroy = false } }` |
| Per-item approval / destroy guard | `opencp/approval.py` over `pulumi preview --json` | `scripts/approve.sh` over `terraform show -json` (HCL can't inspect its own plan) |
| Unit/mock testing | `pulumi.runtime.set_mocks` + pytest | `terraform test` with `mock_provider` |
| Integration testing | Pulumi integration testing (Go) | Terratest (Go) |
| Orchestration | Taskfile (same task names) | Taskfile (same task names) |

---

## 3. Known engine-level differences worth weighing

- **Validation expressiveness.** Pulumi validates config in ordinary Python (`config.py`) — pairwise CIDR-overlap, cross-field rules, and custom errors are straightforward. In Terraform, hard checks live in `precondition` gates and `terraform test`; `check` blocks are advisory only, and some list-wide checks (e.g. every-CIDR-against-every-other) are awkward in pure HCL. This is the sharpest authoring difference.
- **Backend configuration.** Pulumi builds its backend login URL from the YAML directly. Terraform backend blocks cannot read variables, so backend settings must be passed as `-backend-config` from the Taskfile — an extra indirection unique to Terraform.
- **Per-item approval + destroy guard.** In Pulumi this can live in-language (`approval.py`); in Terraform it must live in an external wrapper (`approve.sh`) because HCL cannot introspect its own plan.
- **State backends.** Terraform technically offers more backends (incl. `pg`); both tracks restrict to Azure Blob + local for parity and single-writer safety.
- **Licensing.** Terraform core is BUSL; the Terraform track targets OpenTofu-compatibility to stay fully open. Pulumi's SDK is Apache-2.0. (Not a blocker for this project — noted for completeness.)

---

## 4. How to decide (evaluation criteria)

When both tracks reach a working `task plan`, score them on the same axes and record the result here:

- **Authoring ergonomics** — lines of code, boilerplate, readability, how naturally the 7 levels + lifecycle/approval express.
- **Provider coverage** — how many resources needed the `azapi` escape hatch (Terraform) vs worked directly.
- **Validation** — how much of §9's validation contract each expressed cleanly vs pushed into tests.
- **Testing** — speed and clarity of the mock/unit layer; effort of the integration layer.
- **State & safety** — locking, drift, decommission/approval UX in practice.
- **Team fluency & adoption** — how quickly contributors get productive.

Each track's Tracker has a task to contribute its own numbers to this document (see the `N-08`-class item). Fill the table below when the data is in.

| Axis | Pulumi | Terraform | Notes |
|---|---|---|---|
| Authoring / LOC | _tbd_ | _tbd_ | |
| Provider coverage | _tbd_ | _tbd_ | |
| Validation cleanliness | _tbd_ | _tbd_ | |
| Testing effort | _tbd_ | _tbd_ | |
| State & safety UX | _tbd_ | _tbd_ | |
| Team fluency | _tbd_ | _tbd_ | |

---

## 5. Pointers

- Pulumi package: [`pulumi/README.md`](./pulumi/README.md) → `PRD.md` → `Tracker.md`.
- Terraform package: [`terraform/README.md`](./terraform/README.md) → `PRD.md` → `Tracker.md`.

Both packages are standalone; start with whichever track you are building.
