# openCP-dev AKS prerequisites — operator guide

Task-oriented instructions for running this project. The `README.md` explains
what the code *is*; this file explains what *you do*.

Everything here is driven by one file, and **you must point the tasks at it**:

```bash
export INPUT=inputs/input.yaml     # REQUIRED for every task below
```

**Without `INPUT`, every task silently reads the shipped example**
(`inputs/input.example.yaml`) — it is the default in `Taskfile.yml`,
`scripts/plan.sh` and `variables.tf` alike. Nothing warns you; `task lint` will
simply print that it checked the example file.

Put your config at **`inputs/input.yaml`**, not at the repository root: that
path is `.gitignore`d and a root `input.yaml` is **not**, so a root copy puts
your subscription id on a committable path.

Two other environment knobs exist and are occasionally useful: `PLAN_OUT` (where
`task plan` writes the saved plan) and `OUTPUT_JSON`.

> **Scope of this guide.** Three pipeline features described in the project's
> design are **not built yet**; they are listed under
> [Not yet implemented](#not-yet-implemented) rather than documented as working.

---

## 1. Prerequisites

| Tool | Why | Check |
| --- | --- | --- |
| `terraform` (or `tofu`) | the engine | `terraform version` |
| `az` | Azure auth, backend bootstrap, cluster access | `az account show` |
| `task` | the command runner | `task --list` |
| `jq`, `yq` | reading `input.yaml` and plan JSON in the scripts | `jq --version` |
| `opa` | the Rego guardrails in `task policy` | `opa version` |
| `cue`, `yamllint` | `input.yaml` schema and style in `task lint` | `cue version` |
| `tflint` | static analysis in `task validate` | `tflint --version` |

**Azure permissions — not just tools.** The identity you run this as needs more
than Contributor:

- **`Microsoft.Authorization/roleAssignments/write`** on the subscription (or a
  tailored role that includes it, or Owner). The project creates role
  assignments — the VNet grant to the control-plane identity, and the AKS RBAC
  assignments — and they will fail late, after other resources exist, without
  it.
- **Microsoft Graph permissions on the `azuread` principal**, but only if you
  enable Conditional Access (`access.conditionalAccess.enabled`, off by
  default): **`Policy.ReadWrite.ConditionalAccess`** and **`Policy.Read.All`**.
  This is the only `azuread` resource in the project.

Run the dependency check rather than eyeballing the list:

```bash
task preflight
```

It names anything missing and why it is needed. Then install the pinned
providers into `.terraform/`:

```bash
task install
```

**Azure sign-in.** Everything that touches Azure needs a logged-in `az` with the
right subscription selected:

```bash
az login
az account set --subscription <your-subscription-id>
az account show --query '{name:name, id:id}' -o table
```

The subscription you select must match `config.subscriptionId` in `input.yaml`.

---

## 2. Quickstart: zero to a plan

```bash
cp inputs/input.example.yaml inputs/input.yaml   # start from the documented example
$EDITOR inputs/input.yaml                       # at minimum: subscriptionId, region, names
export INPUT=inputs/input.yaml                  # REQUIRED — without it the tasks
                                                # read inputs/input.example.yaml
task preflight                            # tools present?
task install                              # providers pinned and cached
task lint                                 # yamllint + cue vet your input.yaml
task backend:bootstrap                    # REQUIRED ONCE: creates the state
                                          # storage account. `init` fails without
                                          # it. Safe to re-run; skip only if you
                                          # set the backend to `local`.
task init                                 # backend wired from input.yaml
task validate                             # fmt, terraform validate, tflint
task test                                 # the full offline suite (no Azure needed)
task plan                                 # writes the saved plan: tfplan
```

Read the plan. When it says what you expect:

```bash
task up                                   # applies the SAVED plan
task output                               # the report
```

`task up` **applies the plan file, not a fresh plan.** That is deliberate: what
you reviewed is exactly what is applied. If `input.yaml` changed since
`task plan`, re-plan first.

**A minimal first run.** `inputs/input.minimal.yaml` is a smaller, valid config
with the optional levels off. It is the fastest way to prove your credentials
and backend work before enabling everything.

---

## 3. Configuring `input.yaml`

Top-level sections, in the order they appear in `inputs/input.example.yaml`:

| Section | What it controls |
| --- | --- |
| `project` | naming prefix and tags applied to everything |
| `backend` | where Terraform state lives (see §4) |
| `config` | `subscriptionId`, region, resource group |
| `execution` | `humanInteraction`, `confirmDestroy` (see §6) |
| `defaults` | fallbacks inherited by the levels below |
| `network` | VNet and subnets — the foundation every other level needs |
| `identity` | the two user-assigned identities and their role assignments |
| `egress` | optional: firewall and route table for forced tunnelling |
| `aks` | the private cluster itself |
| `bastion` | optional: Azure Bastion host for reaching the private network |
| `access` | RBAC role assignments and Conditional Access |
| `dnsResolver` | optional: private DNS resolver inbound/outbound endpoints |

Each optional level has an `enabled` flag. Turning one off removes it from the
plan.

**Validate before you plan.** The schema is enforced, and the errors are
specific:

```bash
task lint        # yamllint + `cue vet` against inputs/schema.cue
task validate    # then the Terraform-level preconditions
```

Preconditions catch real misconfigurations early — an API-server subnet too
small for the cluster, a pod CIDR overlapping the VNet, a VNet role assignment
pointing at the wrong identity. The message names the key to fix.

---

## 4. Backend bootstrap (the chicken-and-egg)

Terraform state for this project lives in an Azure Storage account — but that
account has to exist *before* Terraform can use it. Create it once:

```bash
task backend:bootstrap
```

It reads the `backend.*` section of `input.yaml` and creates the resource group,
storage account and container if they are missing. It is safe to re-run.

Then:

```bash
task init
```

`init` passes the backend settings through `-backend-config`, because HCL
backend blocks cannot read variables. You never edit `backend.tf` by hand.

**Local state instead.** Set the backend type to `local` in `input.yaml` for a
throwaway trial. Never the `pg` backend — it is not supported here.

---

## 5. The pipeline

```
preflight → install → lint → backend:bootstrap → init → validate → test → plan → up → output
```

| Command | What it does | Needs Azure? |
| --- | --- | --- |
| `task preflight` | verifies the toolchain | no |
| `task install` | resolves and caches pinned providers | no |
| `task lint` | `input.yaml` schema/style, and this repo's own text | no |
| `task backend:bootstrap` | creates the state storage account (once; a no-op on a `local` backend) | yes |
| `task init` | backend init from `input.yaml` | yes (backend) |
| `task validate` | `fmt -check`, `terraform validate`, `tflint` | no |
| `task test` | full offline suite: native tests, shell suites, `opa test` | no |
| `task plan` | writes the saved plan `tfplan` | yes |
| `task policy` | Rego guardrails against the **saved plan** | yes (needs `tfplan`) |
| `task up` | applies the saved plan | yes |
| `task output` | the JSON + table report | yes |
| `task refresh` | reconciles state with reality (drift) | yes |
| `task destroy` | tears down the whole state | yes |

Every task delegates to a script you can read: `scripts/preflight.sh`,
`scripts/install.sh`, `scripts/lint.sh`, `scripts/validate.sh`,
`scripts/test.sh`, `scripts/plan.sh`, `scripts/policy.sh`, `scripts/up.sh`,
`scripts/output.sh`, `scripts/refresh.sh`, `scripts/destroy.sh` and
`scripts/bootstrap_backend.sh`. When a task's output is unclear, the script
is the specification.

**`task policy` needs a plan to exist.** Run `task plan` first, or it stops with
`the saved plan "tfplan" does not exist`. Its Rego unit tests (`opa test`) run
offline and always pass; the guardrail evaluation is the part that needs the
plan.

### Level-by-level convergence

Bring the stack up one level at a time, in dependency order, instead of all at
once:

```bash
task up:incremental
```

Or converge exactly one level:

```bash
task up:network      task up:identity     task up:egress
task up:aks          task up:bastion      task up:access
task up:remote-dns
```

Order matters: `network` and `identity` come first, and the VNet role assignment
must exist before the cluster — that ordering is enforced in the configuration,
not left to you.

---

## 6. Interactive vs CI

Two keys under `execution` in `input.yaml` control safety, but their effect
depends on a third thing — whether stdin is a terminal:

The gate covers plans that **destroy OR REPLACE** anything — a replacement is a
destroy followed by a create, and is treated as one. Behaviour depends on three
things, not two, and the third (whether stdin is a terminal) is the one that
catches CI out:

| `humanInteraction` | `confirmDestroy` | plan destroys/replaces? | result |
| --- | --- | --- | --- |
| `true` | any | no, **on a terminal** | prompts once for the whole plan, then applies |
| `true` | any | no, **no terminal** | **FAILS** — there is nobody to ask; CI must set `humanInteraction: false` |
| `true` | `false` | yes, **on a terminal** | you must **re-type the FIRST destroyed address exactly** (one address, however many the plan destroys), and then still answer the ordinary whole-plan prompt — **two** confirmations, not one |
| `true` | `false` | yes, **no terminal** | **FAILS** — a destroy needs confirmation and stdin is not a tty |
| `true` | `true` | yes, **on a terminal** | destroy permitted (U8); prompts as usual |
| `true` | `true` | yes, **no terminal** | **FAILS** at the approval step — the destroy gate passes, but there is still nobody to confirm the plan |
| `false` | `false` | yes | **FAILS** — refuses to destroy unattended |
| `false` | `false` | no | applies the saved plan without prompting |
| `false` | `true` | yes | applies, destroys included |

So `humanInteraction: false` + `confirmDestroy: false` is the right CI setting:
a destructive plan is rejected rather than applied. **But note the two "no
terminal" rows** —
`humanInteraction: true` in an environment with no terminal does not fall back
to prompting-less apply, it *fails*. CI must set `humanInteraction: false`
explicitly.

`task destroy` is **not** a second, stricter gate: it builds a destroy plan and
hands it to the same `scripts/up.sh` logic above, so the rules in this table are
the rules it obeys.

---

## 7. Reaching the private cluster

The cluster has **no public API endpoint**. `kubectl` from your laptop will not
reach it. Two supported routes:

**A. Run commands without network access to the VNet**

```bash
az aks command invoke \
  --resource-group "$(terraform output -raw rg_name)" \
  --name "$(terraform output -raw cluster_name)" \
  --command "kubectl get nodes"
```

This runs inside the cluster and needs no jumpbox. Good for checks and
one-offs.

(`task output` takes **no arguments** — it prints the whole report, and it is
**not pipeable into `jq`**: the report is JSON *followed by a blank line and an
aligned table*, so `task output | jq ...` emits a parse error and exits non-zero.
For a single value in a script use `terraform output -raw <name>` as above, or
`terraform output -json | jq -r '.<name>.value'`.)

**B. Through Azure Bastion, from a VM in the VNet**

Enabling `bastion` alone is **not enough**. The bastion level provisions only the
**Bastion host and its public IP**; the subnet is part of the network level, and
Azure requires it to be named exactly `AzureBastionSubnet`. You must add it to
`network.subnets` yourself — there is a precondition that will stop the plan
with a clear message if you forget. This project also does **not** create a
jumpbox VM; you supply one in the VNet. Then:

```bash
az network bastion ssh \
  --name <bastion-name> --resource-group <rg> \
  --target-resource-id <your-vm-resource-id> \
  --auth-type ssh-key --username azureuser --ssh-key ~/.ssh/id_ed25519
```

From that VM:

```bash
az aks get-credentials --resource-group <rg> --name <cluster-name>
kubectl get nodes
```

The cluster's private FQDN resolves through the system-managed private DNS zone,
which is why this works from inside the VNet and nowhere else.

---

## 8. Reading the report

```bash
task output
```

It prints the JSON first, then a blank line, then a human-readable table of the
same data. The JSON is the one
to script against; the table is for eyes. Useful values: `rg_name`, `vnet_id`,
`subnet_ids`, `cluster_name`, `private_fqdn`, `oidc_issuer_url`,
`node_resource_group`, the two UAMI id/principal/client triples, and
`bastion_name` when Bastion is on.

A level that is turned off reports `null` for its outputs rather than being
absent — so a `null` means "not enabled", not "failed".

---

## Not yet implemented

These are part of the project's design but are **not built**. Do not plan around
them yet:

| Feature | Status | Tracker |
| --- | --- | --- |
| Per-item approval prompts (`y/n/a/q` per change) | not yet implemented — `task up` confirms once for the whole plan | O-04, O-05 |
| A `decommission` task | not yet implemented — use `task destroy` for a full teardown | O-06 |
| Retain-on-disable (`removed {}` blocks, `lifecycle.create`/`delete`) | not yet implemented — module dispatch currently keys off `enabled`, so disabling a level plans its **destruction** rather than retaining it, and disabling `egress` plans a **replacement of the AKS cluster** | O-01, O-03 |

The third one is the one that can surprise you: **setting `enabled: false` on a
level that already exists will plan to destroy it** — and for one level it is
worse than that. **`egress.enabled` feeds the cluster's `outbound_type`, which
Azure fixes at creation time, so toggling egress plans a REPLACEMENT of the AKS
cluster itself**, not merely the removal of the firewall. Treat that toggle as a
rebuild, not a setting. Until O-01/O-03 land, treat
`enabled: false` as "remove", not "leave alone", and rely on
`confirmDestroy: false` to catch it.

Five further things can only be confirmed against a real subscription: that the
VNet role grant is effective, that a second `up` shows no diff, the Terratest
layer, `task policy`'s plan evaluation, and `tofu plan`.

---

## Troubleshooting

**`task policy` fails with "the saved plan tfplan does not exist"**
Run `task plan` first. `policy` evaluates the plan, not the configuration.

**`AADSTS90002: Tenant ... not found`, or provider auth errors**
`az login` has expired or the wrong subscription is selected. Re-run
`az login` and `az account set --subscription <id>`.

**`task init` fails on the backend**
The storage account does not exist yet. Run `task backend:bootstrap`.

**A precondition rejects your `input.yaml`**
The message names the offending key and the rule. Common ones: the API-server
subnet is too small (needs room for the delegated integration subnet), a pod
CIDR overlaps the VNet address space, or a `roleAssignments` entry does not
grant Network Contributor on the VNet to the control-plane identity.

**`terraform validate` passes but `task lint` fails**
They check different things. `lint` covers `input.yaml` (yamllint, `cue vet`)
and this repo's own comments and markdown tables. Read which of the three
sub-gates failed — the output says.

**The plan wants to destroy something you did not expect**
Check for an `enabled: false` you added — see [Not yet
implemented](#not-yet-implemented). Keep `confirmDestroy: false` so the apply
refuses rather than proceeding.

**Tests pass individually but the aggregate run fails**
Re-run it. `tests/test_n03_schema.sh` is known to be intermittently flaky inside
`task test` while passing standalone; that is a recorded, unresolved issue and
not a fault in your configuration.

**A `task up` was interrupted**
The saved plan is consumed on a failed apply, so there is no stale plan to
re-apply by accident. Re-run `task plan`, read it, then `task up`.
