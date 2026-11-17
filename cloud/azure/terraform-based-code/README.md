# opencp-iac-tf — Terraform (HCL) track

Azure prerequisites for the openCP-dev private AKS control plane, built as Terraform (OpenTofu-compatible) IaC driven by a single `input.yaml`. This README is a quickstart stub; see the full spec before building.

- **Spec:** [`../prd-and-tracker-files/terraform/PRD.md`](../prd-and-tracker-files/terraform/PRD.md)
- **Task board:** [`../prd-and-tracker-files/terraform/Tracker.md`](../prd-and-tracker-files/terraform/Tracker.md)
- **Plain-English overview:** [`../prd-and-tracker-files/terraform/README.md`](../prd-and-tracker-files/terraform/README.md)

## Status

_(R-08, Epic-A-I-fixes: refreshed 2026-08-26 — was stale, still said "scaffolding only.")_

**Epics A through L are Done, and Epic M is in progress.** All seven level modules carry real resources — DERIVED from `modules/*/main.tf`: network 3, identity 3, egress 5, aks 1, bastion 2, access 2, remote_dns 2 resource blocks. Everything is exercised by `terraform test` with `mock_provider`; nothing here has been applied against a real subscription.

DERIVE per-item status from `tracker-status.md`, never from this file — and this sentence no longer lists which rows are outstanding, because every version of that list has gone stale inside the commit that wrote it. The previous one omitted the very item writing it; its replacement named M-11 as open and "blocked on N-02" in the same change that delivered M-11's CI pipeline and closed N-02. Run `grep -E '\| (Backlog|Partial) \|' tracker-status.md` instead. `Tracker.md`'s own Status column is stale by design (every row reads `Backlog`) — do not read status from it.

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
task approve            # review the saved plan per item (y/n/a/q) WITHOUT applying;
                        #   a no-op when execution.humanInteraction:false, so CI can
                        #   run it unconditionally (O-04/O-05/O-06, PRD U6/U7)
task up                 # approve → apply the saved plan (M-07)
task up:<level>         # targeted apply, one level (M-10)
task up:incremental     # every level in dependency order, one at a time (M-10)
task test:integration   # Terratest (T3) — needs REAL credentials, not in the gate
task enum:egress        # enumerate every egress lifecycle spelling and score what the
                        #   code derives (R-44). OPT-IN, not in the gate: it downloads
                        #   providers and runs one `terraform console` per row, measured
                        #   in HOURS. What `task test` gates instead is the script's own
                        #   oracle (`--selftest`) plus tests/test_r44_enumerator.sh.
                        #   `ENUM_MUTATE=<hook> task enum:egress` must report a NON-ZERO
                        #   wrong count; `ROWS=1` prints every row.
task output             # terraform output -json -> report (M-08)
task refresh            # refresh-only plan (M-09)
task retain             # stop managing levels resolved to RETAIN -- `terraform state rm`,
                        #   nothing destroyed (O-03, DL-16). `task retain -- --dry-run` previews.
task decommission       # tear down levels resolved to DECOMMISSION (lifecycle.delete:
                        #   true). Names the set, refuses when nothing is marked, and
                        #   routes through plan/up so U8's destroy guard runs (O-06).
                        #   `task decommission -- --dry-run` previews.
task destroy            # guarded destroy (M-09)
```

All of the above exist. (This read "as of M-12" until O-06 added `approve` and `decommission` to the list above it — a date stamp on a list that keeps growing goes stale the next time the list grows.) For what is still outstanding, read
`tracker-status.md` — this paragraph used to enumerate it and was wrong again
within one commit, so it now points rather than lists. DERIVE the real task
list with `task --list` rather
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

## Secrets and state

**Decision (O-1): credentials reach Terraform through the environment, never
through a Key Vault data source.** PRD §20 left this open as "env vars vs Key
Vault data sources", and it blocked CI `up` (M-11). It is now closed, in favour
of the environment, for three reasons:

1. **A Key Vault data source copies the secret into state.** `data
   "azurerm_key_vault_secret"` resolves at plan time and its value is persisted
   in the state file — in plaintext, on every plan. Reaching for a vault to
   *avoid* plaintext secrets would therefore create the exact exposure it was
   meant to prevent, in a file that is harder to rotate than the secret.
2. **It cannot bootstrap itself.** Reading a vault requires a credential
   Terraform already has, so the first credential can never come from the
   vault. Something has to come from the environment regardless.
3. **There is almost nothing to hold.** This repo is secretless by
   architecture: DL-4 mandates user-assigned managed identities for both the
   control plane and the kubelet, so nothing it creates *mints* a password.
   The one exception worth naming is `azurerm_kubernetes_cluster`, which
   exports `kube_config` — provider-marked sensitive, and written into state
   whenever it exists. It is not a credential here only because
   `main.tf`'s `local_account_disabled = try(local.aks.disableLocalAccounts,
   true)` disables local accounts by default; flip that and this reason
   weakens, which is exactly why it is written down rather than assumed.
   Otherwise the only credential in the picture is the one Terraform
   authenticates *with*.

**Reconciling PRD §11.** Its last bullet reads "Reference Key Vault via `data`
sources rather than hardcoding secret values", which looks like the opposite of
this decision and is not. That advice is relative to **hardcoding** — between a
literal in a `.tf` file and a Key Vault data source, the data source is better.
The environment is a third option §11 does not weigh, and it beats both: the
value reaches the provider without being written to disk *or* to state. So §11's
ranking stands where it applies; this decision simply picks an option outside
it. `tests/test_n02_secrets.sh` hard-fails any `data "azurerm_key_vault_secret"`
accordingly — which means a future requirement that genuinely needs one must
amend **PRD §11 and this section and that test**, not just delete the
assertion.

**How that credential is supplied.** Locally, `az login` — the default path,
and what `task preflight` checks. In CI, **OIDC / workload identity
federation**, so the pipeline holds no long-lived secret at all: the provider
accepts a short-lived federated token via `ARM_USE_OIDC` with `ARM_CLIENT_ID`,
`ARM_TENANT_ID` and `ARM_SUBSCRIPTION_ID`. Those names are not quoted from
memory — they were read out of the pinned provider binary itself
(`azurerm 4.81.0`, resolved by `versions.tf`'s `~> 4.0` and the committed
lock), which also carries `ARM_OIDC_TOKEN`, `ARM_OIDC_TOKEN_FILE_PATH`,
`ARM_OIDC_REQUEST_URL` and `ARM_OIDC_REQUEST_TOKEN` for the token plumbing,
plus `ARM_USE_CLI` and `ARM_USE_MSI` for the other two paths. Re-derive by
grepping the plugin for the specific names, NOT with an open-ended
`ARM_[A-Z_]+` — string literals sit adjacent in the binary with no separator,
so an unbounded pattern returns run-together garbage like
`ARM_CLIENT_IDARM_TENANT_ID` (measured, which is why this recipe is written
the long way):

```bash
grep -aoE 'ARM_(USE_OIDC|USE_CLI|USE_MSI|CLIENT_ID|CLIENT_SECRET|TENANT_ID|SUBSCRIPTION_ID|OIDC_TOKEN|OIDC_TOKEN_FILE_PATH|OIDC_REQUEST_URL|OIDC_REQUEST_TOKEN)' \
  .terraform/providers/*/hashicorp/azurerm/*/*/terraform-provider-azurerm* | sort -u
```
A service principal with
`ARM_CLIENT_SECRET` is supported by the provider but is *not* the path this
repo recommends; if it is ever used, the secret belongs in the CI platform's
own secret store and nowhere else. `task preflight` emits
`export ARM_SUBSCRIPTION_ID=` from `input.yaml` (PRD §16) so the subscription
is never hard-coded in `providers.tf`.

**What is never committed.** State first: it records every attribute of every
resource in plaintext, including anything a provider marked sensitive, which is
why PRD §11 keeps it in the Blob backend (the *primary* option — §11/DL-T2 also
permits a `local` backend, whose state sits on disk and is gitignored the same
way) and `.gitignore` refuses it here, via `**/.terraform/*`, `*.tfstate` and
`*.tfstate.*`. Alongside it: **saved plans** (`tfplan`, `*.tfplan`) — a plan
holds the resolved attribute values, which is why `.gitignore`'s own comment
calls them possibly sensitive — plus `*.tfvars`, `inputs/backend.hcl`, and
`inputs/input.yaml`, your own config, which carries your subscription id and
storage account names.

`.gitignore` also keeps an un-ignore exception for `*.example.tfvars`. No such
file is committed today, and that is an **outstanding deliverable, not a
decision**: PRD §19.1 lists `inputs/input.example.tfvars` ("documented
alternative input path") and G2/DL-T1 require the `*.tfvars` route to be
documented as an alternative to `input.yaml`. The exception is pre-placed so
that adding the example later does not also require amending the ignore rule.
The committed examples and `.terraform.lock.hcl` stay tracked deliberately.

**Sensitive outputs.** NFR-5 requires `sensitive` on secret-bearing variables
and outputs. No declaration in this repo needs it today — the only key-named
one is `ssh_public_key`, which is public by definition — so the requirement is
currently satisfied by there being nothing to mark. That is a fact about today's
tree, not a guarantee, so it is enforced by a derived scan rather than trusted.

**`OUTPUT_JSON` — the CI log control.** `scripts/report.sh` masks sensitive
values in the table but passes the JSON section through verbatim, because
`terraform output -json` does too and the pass-through is what makes it
scriptable (D-03). In PRD §13's protected-branch `up → output` job that JSON
lands in a retained log where no human reads the warning. So `task output`
takes `OUTPUT_JSON`:

```bash
task output                      # OUTPUT_JSON=raw (default): D-03's pass-through
OUTPUT_JSON=masked task output   # sensitive values become <sensitive> in the JSON too
```

The default is deliberately unchanged, so existing `task output | jq` pipelines
keep working; masking automatically on a non-terminal stdout was rejected
because it would make the document depend on whether a pipe is attached. An
unrecognised value is refused rather than treated as `raw` — a security control
must not fail open. **M-11's CI job must set `OUTPUT_JSON=masked`.**

`tests/test_n02_secrets.sh` enforces all of the above: that no state file is
tracked and that git really ignores the paths above (checked with
`git check-ignore`, not by reading `.gitignore`), that no tracked file contains
a secret-shaped *value*, that no `azurerm_key_vault_secret` data source exists,
that secret-shaped declarations are marked `sensitive`, and that `OUTPUT_JSON`
masks, leaves ordinary values alone, and fails closed on both an
unrecognised value and an empty one — the empty case being the realistic
CI shape, where a workflow interpolates a variable that was never defined.

## CI (M-11, DL-12)

`ci/github-actions.yml` is the pipeline example: a **pr** job running PRD §13's
read-only gate, and a **deploy** job running the gates, then `plan`, then
`task up output` on the protected branch behind an approval.

### Activation is four steps, not one

The first draft of this section documented only the copy and left the other
three implicit, which made the workflow read as ready when it was not.

**1. Put it where GitHub looks.** Workflows run only from `.github/workflows/`
at the *repository root*, and this file deliberately is not there: PRD §19.1
puts all generated code under this folder, the root is shared with the parallel
Pulumi track, and `.pre-commit-config.yaml` set the precedent of a config that
lives here and is installed from the root with `-c`. (`ci/` is itself a new
top-level directory, not one of §19.1's named buckets — noted rather than
hidden.)

```bash
# from the repository root
mkdir -p .github/workflows
cp cloud/azure/terraform-based-code/ci/github-actions.yml    .github/workflows/terraform-aks-prereqs.yml
```

**2. Create the `production` environment WITH required reviewers.** This is
the approval PRD §13 asks for, and it does not come from the workflow. An
`environment:` key on an environment that has no protection rules — including
one GitHub auto-creates on first use — does **not** pause the job; it would
apply unattended. In *Settings → Environments*, create `production` and add
required reviewers.

**3. Protect `main`.** The deploy job triggers on a push to `main`. Without a
branch protection rule, anything that reaches `main` applies, which is not
what "protected branch" means.

**4. Give CI its own input, which is not a copy of your local one.** Set four
repository *variables*: `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`,
`AZURE_SUBSCRIPTION_ID`, and `INPUT_YAML`. The last must set
**`execution.humanInteraction: false`** — both committed examples set it
`true`, and `scripts/up.sh` correctly *fails* when it is true with no TTY,
since there is no one to answer the per-item prompt. Note the consequence: with
`humanInteraction: false`, a plan containing destroys also needs
`execution.confirmDestroy: true` to proceed, so leaving `confirmDestroy` false
is the safe default for a create-only pipeline.

No *secret* is required: authentication is OIDC / workload identity federation
per the decision above, so no `ARM_CLIENT_SECRET` appears anywhere and
`tests/test_m11_ci.sh` asserts its absence. `INPUT_YAML` is a variable rather
than a secret because an input carries ids and names; if yours ever holds
something genuinely secret, move it to `secrets.*`. The input is *materialised*
at run time because `inputs/input.yaml` is gitignored and the committed
example's placeholder subscription id is refused by `task preflight` — by
design. It is passed through the step's `env:` rather than interpolated into
the `run:` script, because `${{ … }}` expands *before* the shell runs and would
turn the variable's contents into shell source; the suite asserts that no
`run:` block contains a template expansion.

### What the suite enforces

**Identical local and CI commands** is the point, not an accident (DL-12).
Every pipeline step is a `task` invocation — the same command you run by hand.
CI never calls `terraform`, `opa`, `cue` or `yamllint` directly, because once
it does, the two paths can drift and a green pipeline stops being evidence
about what you will experience. `tests/test_m11_ci.sh` derives the stage list
and its order from PRD §13's own `CI job = …` sentence, requires every task
named to exist in `Taskfile.yml`, and fails on the raw tool subcommands it
enumerates — it names which ones rather than claiming to catch every possible
bypass. It also asserts that the PR job can neither apply nor destroy, that
the deploy job is reachable only from a push to a named branch, that
`permissions.contents` stays `read`, and that the deploy job sets
`OUTPUT_JSON: masked` — checking the *value*, after an earlier version checked
only that the key was present and let `raw` through.

**The deploy job re-runs the gates** before it plans and applies. The PR job is
skipped on a push, so without that the plan being applied would be one no gate
had ever seen — and `task policy` exists precisely to check the change about to
be applied, not a similar change from another job.

**Versions are pinned** in the workflow's `env:` block, because "identical
local and CI" cannot survive a silent upstream bump. Precisely what is
guaranteed: `tests/test_m11_ci.sh` asserts that every task-running job installs
terraform at the shared `${{ env.TF_VERSION }}` pin — `latest` and a per-step
literal both fail — and that `TF_VERSION` equals the terraform these gates
actually run on. The other six values (`task`, `yq`, `opa`, `cue`, `tflint`,
`yamllint`) were verified by hand against this machine's toolchain and are
**not** gated, so treat them as a record of what was known good rather than a
checked invariant. No install line may use a floating `latest`, which *is*
asserted. The `actions/*` and vendor actions are pinned to major tags; pinning
them to commit SHAs is stricter and worth doing, but a SHA must be looked up
rather than guessed, so that is left to whoever activates this.

### Known limits

**Fork pull requests cannot pass the PR gate.** A `pull_request` from a fork
receives a read-only token, so `id-token: write` is not granted and the
federated login cannot succeed. This is platform behaviour, not a choice: treat
the gate as covering branch PRs, and have a maintainer re-run fork
contributions from a branch.

**No saved plan is published.** An earlier draft uploaded `tfplan` as an
artifact; a saved plan holds resolved attribute values — which is why
`.gitignore` refuses it and the secrets section above calls it possibly
sensitive — and it would have been downloadable by anyone with repo read
access. Nothing consumed it either.

**No CI run has executed this file.** There is no runner, no credentials and no
network in the environment it was written in. What is verified is the
*definition*: the stages, their order, that they are the operator's own
commands, that the PR job can neither apply nor destroy, that the deploy job
cannot be reached from a pull request, and that the credential path is the one
the secrets decision settled. GitHub-side semantics — auto-created environments
having no protection rules, the fork token downgrade — are stated from
documentation, not measured here.

## Pre-commit hooks (M-13)

The fast, **offline** half of the gate runs on every `git commit`: hygiene
(trailing whitespace, end-of-file, YAML syntax, merge conflicts,
large files, `detect-private-key`), `yamllint`, `terraform fmt`, `tflint`, `cue vet` over
`input.yaml` and the positive fixtures, `opa check` over the Rego pack, and
`check_refs`. The heavy gates — `terraform test`, Terratest, `policy` over a
saved plan — stay in `task test` / `task policy` and CI.

### Enabling it

```bash
# once per clone, from the REPOSITORY ROOT, and the -c is REQUIRED
pre-commit install -c cloud/azure/terraform-based-code/.pre-commit-config.yaml

# run the whole slice by hand at any time — from anywhere in the repo
task hooks
```

`task hooks` is the same command CI runs, which is the point: it resolves the
git root itself and supplies the `-c`, so there is one spelling of this gate
rather than three that can drift (DL-12). The long form it wraps is
`pre-commit run --all-files -c cloud/azure/terraform-based-code/.pre-commit-config.yaml`,
run from the repository root.

**Why `-c` is not optional.** This config is not at the repository root, so a
plain `pre-commit install` bakes `--config=.pre-commit-config.yaml` into the
hook and then **blocks every commit** with "No .pre-commit-config.yaml file was
found". The same applies to running it: a bare `pre-commit run` fails with
`InvalidConfigError: .pre-commit-config.yaml is not a file`. Both are
reproducible, not theoretical.

**`tflint` must be on PATH**, or the `terraform_tflint` hook exits 127 and
likewise blocks every commit. Install it with
`GOBIN=~/.local/bin go install github.com/terraform-linters/tflint@latest` —
not the GitHub release zip, which fails TLS on a machine whose clock is behind
the certificate's `notBefore`.

**This is machine state, not repo content.** `.git/hooks/` is never committed,
so the hook must be installed once per clone, and the tool itself is a
per-machine install. `tests/test_m13_precommit.sh` therefore tests what *is*
durable: that every hook repo is pinned, that the config's scope covers this
track and nothing outside it, and that no hook can be silently inert — which
it checks by resolving each hook's `files` ∩ `¬exclude` and its effective
`stages` (its own, or the config's `default_stages`). It reports the hook's
absence rather than failing on it; a hook that exists with the *wrong* config
does fail, since that is the commit-blocking case above.

**An inert hook is the failure mode to watch for**, and it has five shapes,
each found by measurement rather than reading. A hook can select nothing via
its own `files:`, via an `exclude:`, via the top-level scope being *narrowed*
rather than emptied, via a top-level `exclude:`, or it can be removed from the
commit stage entirely by its own `stages:` or by the config's
`default_stages`. The first four make pre-commit print
`(no files to check) Skipped` and exit 0 — an inert hook that looks exactly
like a passing one. The last two are worse: the hook vanishes from the output
with no line to notice. Setting `default_stages: [manual]` took a real run
from twelve hooks to three, at exit 0. The suite resolves all six and
additionally requires each local hook to still select a file of every class
its own comments claim it covers.

One bound, stated because it is real: a *remote* hook's `types:` filter is
declared in that hook's own repository, so a remote hook could still select
nothing through a type mismatch the suite cannot see. Everything expressed in
this config is checked.

**CI runs the full slice** on every PR, which is what keeps
`pre-commit run --all-files` green rather than merely having been green once.
