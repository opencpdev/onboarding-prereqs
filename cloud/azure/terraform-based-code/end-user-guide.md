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

> **Scope of this guide.** Two pipeline features described in the project's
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
preflight → install → lint → backend:bootstrap → init → validate → test → plan → approve → up → output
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
| `task approve` | reviews the saved plan per item (`y`/`n`/`a`/`q`) without applying anything; a **no-op** when `execution.humanInteraction: false`, so CI can run it unconditionally | yes (needs `tfplan`) |
| `task up` | applies the saved plan — runs the same approval again on the way | yes |
| `task output` | the JSON + table report | yes |
| `task refresh` | reconciles state with reality (drift) | yes |
| `task decommission` | tears down the levels resolved to **decommission** (`lifecycle.delete: true`). Names the set first, refuses when nothing is marked, and routes through `plan`/`up` so the U8 destroy guard runs there. `task decommission -- --dry-run` previews | **yes** |
| `task retain` | stops MANAGING levels resolved to RETAIN (`terraform state rm`); destroys nothing in Azure. Lists what it will forget and **asks before doing it** unless `execution.humanInteraction: false`. `task retain -- --dry-run` previews and never asks. Reads the intent from your **config**, so edit `input.yaml` first | **yes** — it reads and writes STATE, which lives in the azurerm backend |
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

**What you see before an apply.** When `execution.humanInteraction: true`,
`task up` hands the saved plan to `scripts/approve.sh`, which prints one row per
change straight from the plan JSON — no resource type is special-cased, so
anything Terraform can plan, this can list:

> **A first apply lists one `terraform_data` row per validation rule, plus one
> per aggregator** (`terraform_data.validation` and `terraform_data.naming`,
> which assert nothing themselves and exist to order the rules ahead of the
> modules). Those are the config gates, not Azure resources: they create nothing in your
> subscription, cost nothing, and never appear again once created. Approve them
> (`a` accepts the rest of the list in one keystroke). They are separate objects
> so a test can name the exact rule that rejected a config -- R-41 for the
> `input.yaml` rules, R-62 for the two DL-1 naming rules; before that each
> group was a single row.

```
approve: 3 item(s) in tfplan (per-item review, U6):

  ACTION   ADDRESS                                      CHANGED
  create   module.network.azurerm_virtual_network.vnet  location, name
  update   module.aks.azurerm_kubernetes_cluster.this   fqdn(unknown), node_count
  replace  module.bastion.azurerm_bastion_host.this     sku

approve: per-item review (U6). y=apply this one, n=skip it,
  a=apply this and all remaining, q=quit and apply nothing.
approve: --partial is off, so a single 'n' aborts the whole apply —
  a saved plan is atomic and cannot be applied in part (PRD R-9).

  [1/3] create module.network.azurerm_virtual_network.vnet
        changes: location, name
approve: apply this item? [y/n/a/q] >
```

That block is the script's ACTUAL output, captured from a run against exactly
the three changes above — not a sketch of it. An earlier version of this section
was written by hand and differed from the shipped script in three ways at once
(it claimed a `U6` gate this script explicitly disclaims, showed `-` for a
create, and listed the attributes unsorted), which is why it is now pasted
rather than described.

`ACTION` is read from the plan, so a rebuild shows as **`replace`** (Terraform
encodes it as delete+create), an adopted resource as **`import`**, and a `moved`
block as **`move`**. `CHANGED` names the attributes that differ, **sorted**; a
value Terraform cannot know until apply is marked **`(unknown)`**, which is
different from a value that changed. A **create lists every attribute it will
set**, because all of them differ from nothing — and so does a **delete**,
because every attribute it had differs from nothing on the way out. `-` means
`before` and `after` carry the same keys and the same values: a **`moved`
block** that relocates a resource without changing it is the usual case.

(This sentence has been wrong twice. It first said `-` was the create case,
then said it was the delete case; both were written from intuition about what
Terraform "should" emit. The answer above was obtained by running the script
against a pure delete and against a move and reading what came out.)

**You answer one item at a time.** `y` applies this one, `n` skips it, `a`
applies this one and every remaining item without asking again, and `q` quits
without applying anything. An answer it does not recognise — including a bare
ENTER — is **not** approval; it asks again. If the input runs out before the
last item, it refuses rather than treating silence as consent.

**Skipping an item aborts the whole apply, by default.** That is not
timidity: a saved plan is a single atomic artefact, so it is all of it or none
(PRD R-9). If you genuinely want only some of it, say so explicitly:

```bash
task up -- --partial
```

With `--partial`, skipped items are excluded and the approved ones are
**re-planned to a file, gated, and then applied**. Terraform treats targeting
as exceptional, so it is logged every time, and the U5 targeting caveat
applies.

> **Why `--partial` re-plans instead of using the plan you just reviewed.**
> `terraform apply -target=… <saved-plan>` **silently ignores `-target`** —
> measured on Terraform v1.15.8 and OpenTofu v1.12.5: a two-resource plan
> applied with `-target` naming one of them reports `Resources: 2 added`, with
> no warning and no error. Had `--partial` been built the obvious way, it
> would have applied the items you just skipped while telling you it had not.
> So it plans afresh from configuration with the approved addresses.

> **What happens to that re-plan before anything is applied (R-46).** The
> targets go on the **plan**, not the apply: `--partial` writes the re-plan to
> `tfplan.partial`, reads it back under the same rules the reviewed plan gets,
> runs U8's destroy gate on it, asks you to confirm, and only then applies
> **that file**. So a destroy that appears only because something **drifted** —
> one that was in no row you walked — still meets the "re-type the address"
> confirmation. Before R-46 the targeted apply ran straight from configuration
> and that case was gated by nothing stronger than Terraform's ordinary
> `Enter a value:`. If the re-plan fails, or writes no file, nothing is
> applied and your reviewed plan is left untouched.

`--partial` needs the walk, so combining it with `humanInteraction: false` is
refused rather than quietly applying everything.

**`--partial` CAN target a destroy or a replace, and it tells you when it
is about to.** If you approve a destroying item *and* skip something else,
`approve` prints a `NOTE` naming every destructive address and carries on.
It used to refuse. It no longer does, because the reason to refuse expired:
the targeted path re-plans to a file and U8's destroy gate runs on *that*
file before anything is applied, so the destroy goes through the same gate
as any other.

**What that gate does depends entirely on `execution.confirmDestroy`, and
it is worth being exact about which way round it is:**

| `confirmDestroy` | what `up` does with the destroy |
| --- | --- |
| `false` (the default) | asks you to **re-type the address**, and refuses outright if there is nobody to ask — `humanInteraction: false`, or no terminal |
| `true` | prints `destroy permitted` and **applies it on sight**, with no question |

So `confirmDestroy: true` is the setting that makes this path quiet. If you
want to be asked, leave it `false`.

**With `confirmDestroy: false` you are asked twice, and that is deliberate:**
once for the plan you reviewed, and again for the re-planned file that is
actually applied. The second question is the one that matters, because the
re-plan can contain things your review never showed you.

If you did not mean to destroy anything, you still have both of the old
options:

- **skip** the destroying items and re-run with `--partial` — the targeted
  set is then destroy-free; or
- drop `--partial` and apply the whole plan atomically — the plan you
  actually read is still the better route for a destroy you meant.

Note that approving *everything* under `--partial` is also fine: nothing is
skipped, so no targeted apply is built and the ordinary atomic path runs.

Routing on `execution.humanInteraction` works throughout: `scripts/up.sh` skips
the prompts when it is `false`, and **`task approve`** (O-06) is a no-op in that
case — which is what lets a CI pipeline run `plan → approve → up` unconditionally.
Running `task approve` by itself reviews the saved plan and applies nothing, so
it is a safe way to see exactly what `task up` will ask about.

If stdin is not a terminal it refuses rather than assuming approval: that is
what `humanInteraction: false` is for, and that choice is visible in your
config instead of hidden in a pipe.



Two keys under `execution` in `input.yaml` control safety, but their effect
depends on a third thing — whether stdin is a terminal:

The gate covers plans that **destroy OR REPLACE** anything — a replacement is a
destroy followed by a create, and is treated as one. Behaviour depends on three
things, not two, and the third (whether stdin is a terminal) is the one that
catches CI out:

| `humanInteraction` | `confirmDestroy` | plan destroys/replaces? | result |
| --- | --- | --- | --- |
| `true` | any | no, **on a terminal** | lists every item, then prompts once for the whole plan, and applies |
| `true` | any | **plan changes nothing**, on a terminal | says so and applies without prompting — there is nothing to approve |
| `true` | any | no, **no terminal** | **FAILS** — there is nobody to ask; CI must set `humanInteraction: false` |
| `true` | `false` | yes, **on a terminal** | you must **re-type the FIRST destroyed address exactly** (one address, however many the plan destroys), and then still answer the ordinary whole-plan prompt — **two** confirmations, not one |
| `true` | `false` | yes, **no terminal** | **FAILS** — a destroy needs confirmation and stdin is not a tty |
| `true` | `true` | yes, **on a terminal** | destroy permitted (U8); prompts as usual |
| `true` | `true` | yes, **no terminal** | **FAILS** at the approval step — the destroy gate passes, but there is still nobody to confirm the plan |
| `false` | `false` | yes | **FAILS** — refuses to destroy unattended |
| `false` | `false` | no | applies the saved plan without prompting |
| `false` | `true` | yes | applies, destroys included |

So `humanInteraction: false` + `confirmDestroy: false` is the right CI setting:
a destructive plan is rejected rather than applied. **But note the three "no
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
same data, and then — **only when something is retained** — a `RETAINED
RESOURCES` section. The JSON is the one
to script against; the table is for eyes. Useful values: `rg_name`, `vnet_id`,
`subnet_ids`, `cluster_name`, `private_fqdn`, `oidc_issuer_url`,
`node_resource_group`, the two UAMI id/principal/client triples, and
`bastion_name` when Bastion is on.

A level that is turned off reports `null` for its outputs rather than being
absent — so a `null` means "not enabled", not "failed".

### 8a. The `RETAINED RESOURCES` section

This section appears when **at least one level resolves to intent `retain`**
— that is, `create:false` and `delete:false`, which a bare `enabled: false`
produces. That is **not rare**: both shipped inputs trigger it.
`inputs/input.example.yaml` retains `egress` and `dnsResolver`, and
`inputs/input.minimal.yaml` retains `egress`, `bastion`, `access` and
`dnsResolver`, so you will see this section on an ordinary run.

**One name changes between your config and this report, and it is the one
that will confuse you:** the `dnsResolver:` block in `input.yaml` is the
`remote_dns` level everywhere Terraform names it — the `LEVEL` column below,
the plan-time advisory, the `retained_resources` output and the
`module.remote_dns` address `task retain` prints. Every other level keeps its
name. So `input.example.yaml` retaining `dnsResolver` shows up here as
`remote_dns`. In the spelling this section prints:

- report spelling for `inputs/input.example.yaml`: `egress`, `remote_dns`.
- report spelling for `inputs/input.minimal.yaml`: `access`, `bastion`,
  `egress`, `remote_dns`.

**It reports your configuration's intent as recorded at the last apply, not
the state of Azure.** (`terraform output` reads STATE, which is why the
footer says so too; the plan-time advisory below is the surface that reads
the config itself.) The
section cannot tell whether a level listed in it was ever deployed, so it does
not claim the resources are alive. If a level here **was** deployed, the
warning below is the one that matters: run `task retain` before `task up`, or
`count = 0` plans a **destroy** (`inputs/input.example.yaml:91` spells this
out — `enabled: false` is not itself a retain). If it was never deployed,
nothing is running and nothing is billing. It looks like this:

```
RETAINED RESOURCES — levels this config does not manage
  Intent `retain` (lifecycle create:false, delete:false; `enabled: false` is
  sugar for it). This is the CONFIG'S INTENT AS RECORDED AT THE LAST APPLY,
  not the state of Azure. If a level below is deployed, run `task retain`
  before your NEXT `task up`: that removes it from state instead of
  DESTROYING it, after which it keeps RUNNING and
  BILLING in Azure with its drift no longer tracked, and turning the level
  back on later will try to CREATE it again and collide. If it was never
  deployed, nothing is running and nothing is billing.

  LEVEL    RETAIN WAS
  bastion  deliberate (a lifecycle block was authored) — the plan-time advisory warns on this
  egress   implied (no lifecycle block, nothing stated about this level) — the plan-time advisory stays SILENT on this

  Reflects the LAST APPLY, not unapplied edits to input.yaml.
```

**Why it exists.** Retain is the one intent that can leave resources *alive*
in Azure while Terraform stops knowing about them. For a level that **was
deployed**, that is the whole harm: once `task retain` takes it out of state it
keeps costing money and its drift stops being tracked, and nothing else in the
pipeline says so out loud. For a level that was **never deployed** there is
nothing running and nothing billing — and neither this list nor the plan-time
advisory can tell the two apart **on its own** — so E-2 stopped making them
guess and gave you a way to say it: write `lifecycle.deployed: true` on a level
whose resources really are standing in Azure. **`deployed` does not decide
whether the advisory fires — it decides how bad the news is.** The advisory
fires on the UNION: every retain that authored a `lifecycle` block, *plus*
every retain you stated as deployed however it was spelled. Narrowing it to the
stated ones was tried and **rejected**, because it silently lost the warning on
ordinary configs that had never said anything either way — which is the whole
population the warning exists for. It is still your statement rather than a reading of Azure,
so confirm in the portal — but nothing is being inferred from how you happened
to spell the retain.

**Read the `RETAIN WAS` column — the three rows mean different things.**

- **deliberate, STATED DEPLOYED** — the severe one. You wrote
  `lifecycle.deployed: true`, so you have told Terraform these resources
  **exist in Azure right now**. Terraform is about to stop managing something
  that is running and billing. This label is independent of how the retain was
  spelled: a level that reached retain through plain `enabled: false` lands
  here too if you stated the fact.
- **deliberate** — the level authored a `lifecycle` block. You get a warning at
  plan time as well (see below), on every plan. (A `lifecycle:` key with an
  *empty* body is **rejected by `task lint`** — the schema requires
  `{create?, delete?}` — so it is not something you can ship; the resolver
  merely handles it defensively.)
- **implied** — the level authored **no `lifecycle` block at all**; its retain
  came from `enabled: false` or from `defaults`. Note the discriminator is the
  BLOCK'S PRESENCE, not which tier supplied `create`: a level with
  `enabled: false` **and** a `lifecycle` block is **deliberate**, even though
  the sugar is what made it retain (`tests/data/bad-lifecycle-null-create.yaml`
  is exactly that config). **The plan-time advisory stays silent on an implied
  retain only while you have stated nothing about it** — say
  `lifecycle.deployed: true` and it warns, block or no block. Silence on the
  rest is deliberate:
  `enabled: false` is how most levels are switched off, so an advisory that
  fired on it would fire on nearly every ordinary config and be ignored within
  a day. This report is the only place these are named, which is exactly why
  the section lists *every* retain and not just the deliberate ones.

**`task plan` also warns — on the deliberate ones AND on anything you stated
as deployed.** The advisory is a
Terraform `check` block, so it is a *warning* and never blocks a plan:

```
Warning: Check block assertion failed

  on validation.tf, in check "retained_resources_unmanaged":

RETAIN intent (create:false, delete:false), so Terraform will stop
managing: bastion. ANY OF THOSE YOU MARKED lifecycle.deployed:true EXIST
IN AZURE -- that is the severe case, and the RETAINED RESOURCES section
of the report names which. Where you have not stated the fact, whether
anything is standing is UNSTATED: set lifecycle.deployed to say so. THIS
READS THE `lifecycle.deployed` FACT YOU STATED, NOT AZURE ITSELF -- E-2
replaced the old guess, so this is your statement that these exist
rather than an inference, but it is still a statement; confirm in the
portal. If they WERE deployed: run `task retain` BEFORE `task up`,
because the plan otherwise DESTROYS them; once removed from state they
keep running and billing in Azure with their drift no longer tracked,
and turning the level back on later makes `task up` try to CREATE them
again and collide. If they were never deployed, nothing is running and
nothing is billing. This is advisory (PRD R-8) and never blocks a plan.
```

(Terraform prints the message on one long line; it is wrapped here to fit, and
the real output also carries the source line number — omitted here because a
number in a document goes stale silently the first time anything above it in
`validation.tf` moves. The `Warning: Check block assertion failed` framing is
Terraform's, not ours — that is what makes it advisory rather than an error.)

**One caveat worth internalising:** this section reflects **the last apply**,
not what `input.yaml` says right now. `terraform output` reads state. If you
edit `input.yaml` to retain something and then run `task output` *without*
applying, the section will not mention it yet.

**And the obvious workaround only covers half the rows.** For a **deliberate**
retain you can run `task plan` and the advisory will tell you, because it reads
the config. For an **implied** retain that states *nothing* the advisory is
silent by design — so
between editing `input.yaml` and the next apply there is **no config-truthful
surface in the report or the plan**. Use one of these instead, both of which
read the config rather than state:

```bash
task retain -- --dry-run      # lists exactly what it would forget, from config

# The same answer straight from the config. NEEDS AN INITIALISED TREE --
# run `task init` first, or this fails with "Backend initialization required".
terraform console -var "input_file=inputs/input.yaml" <<< 'local.retained_levels'

# ...and the subset the plan-time advisory actually warns about. This is the
# UNION of "authored a lifecycle block" and "stated as deployed" -- NOT
# `retained_levels_explicit`, which this recipe named until R-52 and which has
# not been an advisory's scope since E-2:
terraform console -var "input_file=inputs/input.yaml" <<< 'local.retained_levels_surfaced'
```

This is the same reason `scripts/retain.sh` itself uses `terraform console` and
not `terraform output`: measured at O-03, `terraform output` still reported
`present` for a level whose config had already been edited to `retain`.

**If `retained_resources` itself is MALFORMED** — present, but not a list of
strings — the report prints a *different*, deliberately loud banner **in place
of the whole section**: no header, no prose, no table, no last-apply footer.
Its first line reads:

```
RETAINED (unexpected shape) — `retained_resources` has type string, expected a list of strings.
```

(`string` is whatever type was actually found.) A value the report cannot parse
must be loud rather than absent, so this never degrades to silence.

**If only the SIBLING key `retained_resources_explicit` is malformed**, the
section still renders in full — you get the banner *and* the complete level
list, with every `RETAIN WAS` cell reading `unknown`. The banner says so:

```
RETAINED (unexpected shape) — `retained_resources_explicit` has type string, expected a list of strings.
  The levels below are complete; only the deliberate/implied label is unavailable.
```

So the rule is: a malformed PRIMARY key costs you the section; a malformed
SIBLING key costs you only the column. ROUND-8 FINDING 8 and ROUND-9 FINDINGS 3
and 5 are all in this paragraph's history — it once described a banner whose
text appeared nowhere in this guide, then described both cases as if they
behaved like the first, and then sat under §9 while a test asserted §8a carried
it.

---

## 9. Lifecycle: decommission (destroy on purpose) and retain (keep)

> **Tearing a level DOWN is `task decommission`; keeping it is `task retain`.**
> Both are below. The whole section is about telling those two apart, because
> `enabled: false` on its own does neither safely.

### 9a. Decommissioning a level (destroying it on purpose)

A level whose resolved intent is **decommission** (`lifecycle.delete: true`)
has its module count driven to zero, so the plan proposes destroying
everything it owns. `task decommission` is the front door:

```bash
# 1. edit your input: mark the level for deletion
#      bastion:
#        lifecycle:
#          create: false
#          delete: true

# 2. SEE the set and the caveats -- plans nothing, applies nothing
INPUT=inputs/your.yaml task decommission -- --dry-run

# 3. do it -- this routes through `plan` and `up`
INPUT=inputs/your.yaml task decommission

# 4. read the plan `up` shows you BEFORE approving it (see step 2's warning)
```

**Two things to know before you run it, both of which it also prints:**

- **It applies the WHOLE plan, not only the deletions.** `task decommission`
  plans the entire configuration, so levels marked `present` may be **created
  or updated in the same run**. The task names the deletion set up front and
  warns about this, but the plan `task up` shows you is the authority — read it.
- **Unattended runs need `execution.confirmDestroy: true`.** With
  `humanInteraction: false` and `confirmDestroy: false`, U8 fails fast on any
  delete, so a CI teardown refuses rather than proceeding. That is the correct
  default; set `confirmDestroy: true` deliberately when you mean it.

It **refuses** rather than doing nothing surprising: if no level is marked for
deletion it fails and tells you which key to set (a task that succeeds having
destroyed nothing is indistinguishable from one that worked), and it refuses a
`create: true` + `delete: true` conflict that `terraform plan` would reject
anyway.

### 9b. Keeping a level without destroying it (retain)

DL-16 gives each level three intents. Two are automatic; **one is not**.

| you write | intent | what happens |
|---|---|---|
| `enabled: true` (or `lifecycle.create: true`) | **present** | built and managed |
| `lifecycle: {create: false, delete: true}` | **decommission** | destroyed by `task decommission` (O-06), which names the set and routes through `plan`/`up` so the U8 guard runs |
| `enabled: false`, or `lifecycle: {create: false, delete: false}` | **retain** | **two steps — see below** |

> **KNOWN LIMITATION for `egress` only — read this before retaining a firewall.**
> For every other level the two spellings above mean the same thing. For
> `egress` they used to differ, and the reason is worth knowing before you
> retain a firewall. The cluster's `outboundType` is derived from whether a
> firewall exists, and **`input.yaml` used to record only what you WANTED**, so
> the code had to infer existence from the spelling of your intent. That
> inference was wrong for some spellings — it would derive `loadBalancer` for a
> firewall that was still standing. `outboundType` is **create-time**, so the
> next plan proposes **replacing the cluster**.
> `task up` refuses to apply that without `execution.confirmDestroy: true`, so
> you get blocked rather than damaged — but you get blocked.
> **It USED TO get the other direction wrong too, and more loudly.** Writing
> `lifecycle: {create: false, delete: false}` for an egress you never deployed
> was read as "it is standing" and derived `userDefinedRouting` — a cluster told
> to route through a firewall and a route table that do not exist. Azure
> rejected that at apply, so it failed immediately and destroyed nothing. Noisy,
> not dangerous — the opposite of the case above. Since E-2 neither direction is
> guessed: `deployed` defaults to **false**, so an unstated retain derives
> `loadBalancer` rather than asserting a firewall exists on your behalf.
> **FIXED BY E-2 — SAY IT INSTEAD OF SPELLING IT.** Both directions above came
> from the same root cause: the code had to guess whether a retained firewall
> was still standing, because `input.yaml` recorded only what you WANT. It now
> records the fact as well. On a retained `egress`, write:
>
> ```yaml
> egress:
>   lifecycle: { create: false, delete: false, deployed: true }   # it IS standing
> ```
>
> `deployed: true` keeps `outboundType` at `userDefinedRouting`; `deployed:
> false` (or leaving the key out) gives `loadBalancer`. Plain `enabled: false`
> still means "I never wanted a firewall" and is still correct on its own —
> you only need `deployed` when you are RETAINING something that exists.
> Measure it rather than trusting this page — the figures that used to be
> printed here went stale inside the commit that changed the axes, twice:
> `python3 tests/enumerate_egress_spellings.py` reports the current count, and
> `ENUM_MUTATE=egress_present python3 tests/enumerate_egress_spellings.py`
> reverts the derivation so you can see the clean run's zero mean something.
> Greenfield users with no firewall are unaffected.
>
> **AND SINCE E-1 YOU CAN SAY IT TWICE, ON PURPOSE.** `aks.outboundType` is an
> optional key. Leave it out and the value derives as described above. Write it
> and it must **agree** with that derivation, or the plan is rejected with the
> reason. It is a cross-check, not an override — you cannot force a cluster onto
> `loadBalancer` while a firewall and its 0.0.0.0/0 route table stand, because
> that cluster would have no working outbound path. What the key buys you is a
> **plan-time failure instead of a silent wrong value**, on the one attribute
> whose correction replaces the cluster:
>
> ```yaml
> aks:
>   outboundType: userDefinedRouting   # must match what egress implies
> ```
>
> Use it as a belt-and-braces assertion whenever you retain an egress: if your
> `deployed:` statement and your `outboundType:` statement disagree, you find
> out before anything is built rather than after.

**Retain is NOT automatic, and getting the order wrong destroys what you meant
to keep.** Setting `enabled: false` gives the module `count = 0`, and `count = 0`
plans a **destroy**. Retention comes from removing the level from Terraform's
state *first*, so there is nothing left for the plan to destroy.

```bash
# 1. edit your input: set the level to create:false, delete:false
#      bastion:
#        enabled: true
#        lifecycle:
#          create: false
#          delete: false

# 2. SEE what would be forgotten -- changes nothing
INPUT=inputs/your.yaml task retain -- --dry-run

# 3. actually forget it -- removes it from STATE, destroys nothing in Azure.
#    It lists the addresses and asks you to confirm first (R-47). In CI, set
#    execution.humanInteraction: false; with that true and no terminal to ask,
#    it refuses rather than guessing.
INPUT=inputs/your.yaml task retain

# 4. now plan: the level is gone from state, so nothing is destroyed
INPUT=inputs/your.yaml task plan
```

**If you run `task plan` before step 3 it will propose a DESTROY.** That is
expected, not a bug — it is why the order matters. `confirmDestroy` will stop an
accidental apply, but its message ("set confirmDestroy: true") is the wrong
advice here: run `task retain` instead.

**Afterwards.** The resources stay in Azure and Terraform no longer knows about
them. While the level keeps `create: false` nothing is planned for it. If you
later set `create: true`, Terraform will try to **create** them again and
collide with what exists — `terraform import` them first.

**`task retain` refuses to touch state when the LIFECYCLE INTENTS are illegal.**
It mirrors the **four** DL-16 lifecycle gates — a conflict (`create` and
`delete` both true), a live level left orphaned because something it needs is
being destroyed, a level being created whose requirement will not exist, and a
dependency graph naming a level the resolver does not know (`unknown-levels`,
which fails closed on a corrupt payload) — walking the same dependency graph the
preconditions walk. If it refuses, fix the config
and re-run; nothing has been removed.

**It is NOT a substitute for `task plan`.** Those four are the *lifecycle*
rules. Your configuration has many other validation rules — subnet sizes, CIDR
overlaps, required fields — and `task retain` does not check any of them. A
config that `task plan` rejects for one of those reasons will still pass
`task retain`. Run `task validate` and `task plan` too: `retain` answers only
"is it safe to stop managing these levels", never "is this configuration
correct".

> **Retain shipped at O-03** and is documented in §9 above. It used to be listed
> below as unbuilt; it is a TWO-STEP (`task retain`, then plan), not an
> automatic behaviour, which is why the old framing "Retain-on-disable" was
> itself misleading and has been dropped.

### 9c. Skipping ONE item instead of a whole level

Everything in §9 switches a **level** on or off. Since **O-01** you can also do
it to a single **item** inside a level — one subnet, one role assignment, one
RBAC binding — with the same `lifecycle` key:

```yaml
network:
  enabled: true
  subnets:
    - name: opencp-dev-snet-management
      addressPrefix: 10.68.19.16/28
      lifecycle: { create: false, delete: true }   # build the VNet, skip THIS subnet
    - name: opencp-dev-aks-nodepool1               # untouched
      addressPrefix: 10.68.18.128/26
```

It works on the three lists that have items: `network.subnets`,
`identity.roleAssignments` and `access.aksRbacRoleAssignments`.

**An item statement beats the level's**, which beats `defaults` — so a level
that is being created can still have individual items left out.

**These are REJECTED at `task plan`, on purpose:**

- **`create: false` on its own.** That spelling means *retain* ("it exists,
  stop managing it"), and retain is a **level-scope** feature: `task retain`,
  the `RETAINED RESOURCES` report section and the plan-time advisory all work
  on levels, not on items. Allowing it per item would mean a destroy with
  nothing warning you. Write `{ create: false, delete: true }` — "this must not
  exist" — which is the spelling above. If an item was already built, that
  **does** destroy it, exactly as deleting the entry from `input.yaml` would.
- **`deployed` on an item.** It is a level-scope *fact* (see §9b) and nothing
  reads it per item. `cue vet` rejects it at `task lint`, before a plan.
- **Two identical items in one list.** An item is identified by its content —
  a subnet by `name`, a role assignment by role+assignee+scope, an RBAC binding
  by role+groupObjectId — so two identical entries are one item written twice.
- **An item missing one of the fields that identify it.** Because an item *is*
  its content, every field making up that identity has to be present and
  non-empty — a `name` for a subnet, all of role/assignee/scope for a role
  assignment, role and groupObjectId for an RBAC binding. Leaving one out, or
  writing `scope:` with nothing after it, used to fail deep inside Terraform
  against a line of *this project's* code, naming no key of yours; now the
  error names the entry as `[index] partial-key`, counting from 0 in the order
  they appear in your file, with the missing field showing as an empty segment
  — a role assignment reported as `[1] Reader||vnet` has lost its assignee, and
  a subnet reported as `[3] ` has no name.
- **`create: true` on an item whose level is not being built.** An item's
  `lifecycle` decides membership *within* a level that is being built; it
  cannot bring the level itself into existence, because whether the level
  exists at all is decided one tier up. Written under a level that is switched
  off, it would be accepted and do nothing. If the level is being
  **decommissioned** (`create: false, delete: true`) it is a straight
  contradiction — the level is on its way out and the item cannot opt back in.
  Switch the level on, or drop the item's `create: true`.

**And one that is ACCEPTED and does nothing — on purpose.** A `delete` on an
item inside a level you are **not** building is a **no-op by design**:

```yaml
access:
  enabled: false                                   # the LEVEL is off
  aksRbacRoleAssignments:
    - role: Azure Kubernetes Service RBAC Cluster Admin
      groupObjectId: 00000000-0000-0000-0000-000000000000
      lifecycle: { create: false, delete: true }   # accepted; nothing happens
```

Nothing is destroyed, nothing is reported, and **no error is raised**. That is
deliberate, and it is the opposite answer to `create: true` in the bullet above
even though the two look like mirror images. The difference is what each one
costs you when it is ignored:

- A `create` that is silently ignored is **dangerous** — you believe you built
  something, and you did not. You find out later, from something else breaking.
- A `delete` that is silently ignored is **harmless** — the thing is not there,
  which is exactly what you asked for. The outcome you wanted is the outcome
  you get.

There is also a practical reason, and it is the stronger one. A config
legitimately **keeps** `delete: true` sitting in it after the resource is gone
— the same way `rm -f` does not fail on a file that has already been removed.
If this were rejected, the first successful decommission would break every run
after it, and you would have to go back and edit your input to un-say something
you still mean.

So: write it, leave it, and switch the level back on whenever you like. If you
do, the item's `delete: true` becomes live again and that one item stays out
while the rest of the level is built.

This is a **recorded decision, not an accident of the implementation**, and
there is a test pinning it: `tests/item_lifecycle.tftest.hcl` plans the shape
above and asserts that **no** precondition fires. If a future change ever
narrows the rules to reject it, that test turns red first — so the behaviour
you are reading here cannot be reversed quietly.

**The guards see it.** A subnet you skip is genuinely gone as far as the rest
of the config is concerned: if `aks.nodeSubnet` names it, or a level needs
`AzureBastionSubnet` or `AzureFirewallSubnet`, or you skip every subnet, the
plan is **rejected** rather than built against something that will not exist.

## Not yet implemented

These are part of the project's design but are **not built**. Do not plan around
them yet:

| Feature | Status | Tracker |
| --- | --- | --- |

**The table above is EMPTY, and that is a statement rather than an oversight.**
Every row this guide has ever carried here described a feature that then
shipped, and the row outlived it each time. The last one claimed an **authored**
`aks.outboundType` was "not yet implemented". What shipped at E-1 is not quite
what that row described: the key is authorable and **cross-checked**, not an
override — the egress note above is the procedure.

**Five features have come OFF this list and the rows were deleted rather than
reworded.** `aks.outboundType` shipped at E-1 (the egress note above), and
`lifecycle.deployed` shipped at E-2 — §8a and that same note are the
procedure — which was the FOURTH time a row here outlived the feature it
described. Retain shipped at O-03 (§9 is the procedure). The per-item
`y`/`n`/`a`/`q` prompts shipped at O-05 — §6 is the procedure — and that row
stayed here, false, through the whole of O-05; it was caught at O-06 by looking
rather than by any check, which is why the probe in `tests/test_n09_guide.sh`
now points at a key that is genuinely unbuilt. A `decommission` task shipped at
O-06 (§9 covers it). What has not changed is the underlying behaviour: **setting
`enabled: false` on a level that already exists will plan to DESTROY it.**
Retention is the two-step in §9 (`task retain`, then plan), not something
`enabled: false` does on its own.

For one level it is worse than that. **Egress feeds the cluster's
`outbound_type`, which Azure fixes at creation time, so toggling egress plans a
REPLACEMENT of the AKS cluster itself**, not merely the removal of the firewall.
Treat that toggle as a rebuild, not a setting. Keep `confirmDestroy: false` so
an accidental apply refuses rather than proceeding.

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

**`up: FAILED — tfplan.targets names a SELECTION of items`**
`task up` found a target list naming specific items, but this run never chose
them, so it refuses rather than applying a selection nobody made. With the
scripts this repo ships that file cannot be there: `scripts/approve.sh` deletes
it before every walk and fails loudly if it cannot. So treat the message as
what it says — something other than the shipped `approve.sh` wrote that file.
Delete it and re-run:

```bash
rm -f tfplan.targets
task up
```

If you did mean to apply only some items, re-run with `--partial` and choose
them in the walk — `scripts/approve.sh` writes its own list, so the file you
just deleted was never going to be the selection you got.

Note the asymmetry: this refusal is on the interactive path. With
`execution.humanInteraction: false` a stray `tfplan.targets` is ignored
entirely and the saved plan is applied whole, which is why CI never trips here.

**`terraform validate` passes but `task lint` fails**
They check different things. `lint` covers `input.yaml` (yamllint, `cue vet`)
and this repo's own comments and markdown tables. Read which of the three
sub-gates failed — the output says.

**The plan wants to destroy something you did not expect**
Check for an `enabled: false` you added. If you meant to KEEP those resources,
that is retain — follow [§9](#9-lifecycle-keeping-a-level-without-destroying-it-retain),
which removes the level from state first so the plan has nothing to destroy.
Keep `confirmDestroy: false` so the apply refuses rather than proceeding.

**Tests pass individually but the aggregate run fails**
Re-run it. `tests/test_n03_schema.sh` is known to be intermittently flaky inside
`task test` while passing standalone; that is a recorded, unresolved issue and
not a fault in your configuration.

**A `task up` was interrupted**
The saved plan is consumed on a failed apply, so there is no stale plan to
re-apply by accident. Re-run `task plan`, read it, then `task up`.
