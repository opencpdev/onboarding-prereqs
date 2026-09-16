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

## Prerequisites

Install these before you start. `task preflight` checks `terraform`/`tofu`,
`az`, `jq` and `yq` — named rather than counted, because a positional claim
goes stale the moment a row moves. It does **not** check the rest, and
`task lint`, `task test` and `task policy` each refuse to run without theirs —
so an operator who skips this section meets them as a late failure halfway
through the pipeline (noted for M-11/N-08). A tool
marked **optional** is one whose absence makes its gate SKIP and exit 0, not
fail. In the "Needed by" column, anything in backticks is a real task name.

| Tool | Needed by | Install |
| --- | --- | --- |
| `terraform` (or `tofu`) | everything | <https://developer.hashicorp.com/terraform/install> |
| `az` | `preflight`, `backend:bootstrap` | <https://learn.microsoft.com/cli/azure/install-azure-cli> |
| `jq` | `policy`, `up`, `output`, `preflight` | `apt install jq` / `brew install jq` |
| `yq` | `init`, `up`, `backend:bootstrap`, `preflight` | `pipx install yq` |
| `yamllint` | `lint` gate [1/3] | `pipx install yamllint` |
| `cue` | `lint` gate [2/3] | `go install cuelang.org/go/cmd/cue@latest` |
| `python3` | `lint` gate [3/3], which runs tests/check_refs.py | your platform's package manager |
| `opa` | `test` (T8 layer) and `policy` | <https://www.openpolicyagent.org/docs/latest/#running-opa> |
| `tflint` | `validate` gate [3/3] — **optional** there (it SKIPS and exits 0 when absent), but the pre-commit hook does hard-require it | `GOBIN=~/.local/bin go install github.com/terraform-linters/tflint@latest` |
| `column` | `output` (the report table) | `util-linux` / `bsdmainutils` |
| `go` | `install` (optional Go deps), `test:integration` | <https://go.dev/dl/> |

`timeout` (coreutils) is **not** required: without it `task test` warns and runs
the suites unbounded.

## Quickstart — zero to plan

From a fresh clone to a reviewed plan. Step 1 is purely local; steps 6 and 8
run offline against local files (the suites use mocked providers, and `policy`
reads the plan already saved on disk). Steps 2-5 and 7 talk to the real
subscription.

```bash
# 1. give it an input. THIS IS THE ONE FILE YOU EDIT. No credentials needed.
cp inputs/input.example.yaml inputs/input.yaml
$EDITOR inputs/input.yaml       # at minimum: project, config.prefix, backend.*, network.*
export INPUT=inputs/input.yaml  # REQUIRED: without it every task below reads
                                # inputs/input.example.yaml, the Taskfile default

# 2. authenticate
az login && az account set --subscription <SUBSCRIPTION_ID>

# 3. prove the toolchain and the config are both present
task preflight         # terraform/tofu, az login+subscription, jq/yq, provider init (M-01)

# 4. THE BACKEND CHICKEN-AND-EGG (R-6). Do this before `init`.
task backend:bootstrap # az storage account + container for the azurerm backend

# 5. initialise providers and the backend
task init              # terraform init -backend-config, from input.yaml's backend.* section

# 6. the offline gates
task lint validate test

# 7. the plan itself — saved, so what you review is what gets applied
task plan              # writes tfplan; then `task up` applies THAT file

# 8. the guardrails, which read the SAVED plan and so must follow `plan`
task policy            # OPA/Rego over `terraform show -json tfplan`
```

Step 1 comes before `task preflight` deliberately: preflight validates the
config as well as the toolchain, and it FAILS on the shipped example's
placeholder subscription id. Run it after you have an input, not before.

### The backend chicken-and-egg (R-6), explained

The `azurerm` backend stores state in an Azure storage account **that must
already exist before `terraform init` runs**. Terraform cannot create it,
because creating it would itself need a backend. That is the chicken-and-egg
R-6 records, and `task backend:bootstrap` is the answer: it calls
`az group create` / `az storage account create` directly — plain CLI, no
Terraform state involved for that step — reading the names from `input.yaml`'s
`backend.azurerm.*` section (plus `config.location` for the region) so there is
one source of truth.

If `backend.type` is **`local`**, the task is a deliberate **no-op** and exits
0: a local backend needs no storage account, and you should not be sent to
create Azure infrastructure you do not need. PRD §12 allows the other route
too — bootstrap with the `local` backend first, then migrate — but the task is
the supported path and the only one this repo tests.

## The task set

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
task up:<level>         # targeted apply, one level (M-10)
task up:incremental     # every level in dependency order, one at a time (M-10)
task test:integration   # Terratest (T3) — needs REAL credentials, not in the gate
task output             # terraform output -json -> report (M-08)
task refresh            # refresh-only plan (M-09)
task destroy            # guarded destroy (M-09)
```

All of the above exist as of M-12. **Still open in Epic M: M-11 (the CI
pipeline example, blocked on N-02), M-12 (`Partial` — its own CI clause is
M-11's) and M-13 (`Partial`).** DERIVE the real list with `task --list` rather
than trusting this one: no total is quoted here on purpose, because every count
this README has carried went stale. Before M-12 it advertised shipped tasks as
"not yet implemented" and omitted most of the set, and the first rewrite then
reproduced three of those omissions (`default`, `up:incremental`,
`test:integration`) inside the very sentence documenting them.

CLAUDE.md requires `task lint validate test policy` to pass before `up`.
Because `policy` reads the saved plan, the order that actually works is steps
6-8 above: gates, then `plan`, then `policy`.

`input.minimal.yaml` is the smaller starting point if the example is more than
you need. Either way the file you edit is `inputs/input.yaml` — and you must
point the tasks at it, with `export INPUT=inputs/input.yaml` for the session or
`INPUT=<path> task <name>` per run. Without that they read
`inputs/input.example.yaml`, which is the Taskfile's default.

`tests/test_n01_readme.sh` checks this file against the tree: every task named
here must exist in `Taskfile.yml` and vice versa, every tool the gates refuse
to run without must appear in Prerequisites with an install command, every task
its "Needed by" column names must be real, and the steps above must stay in
PRD §13's order with `policy` after `plan`. It exists because this README
repeatedly went stale without anything noticing.
