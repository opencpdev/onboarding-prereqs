# Tracker status — openCP-dev AKS prerequisites · Terraform track

_Generated 2026-08-28 from `../prd-and-tracker-files/terraform/Tracker.md` (104 rows) + `git log` + on-disk verification._


## Why this file exists

`Tracker.md` is a **READ-ONLY reference** per `CLAUDE.md`, so its own `Status`
column has never been updated — **all 104 rows there still read `Backlog`**,
including items finished long ago. That column carries no information.

This file is the **durable, committed** status record. It mirrors the pattern
already proven by `reviewer-agent-first-synthesis-items-tracker.md`. It exists
because the only complete record was previously `claude-chat-memory.md`, which
is `.gitignore`d and never committed, so it lives outside git entirely.

**Statuses:** `Done` · `Partial` (artifact exists but the row's full acceptance
is not met — see Notes) · `Backlog` (not started).

**Commit column:** a bare SHA is that item's *own* commit (its subject begins
with the ID). `(bundled)` means no commit is dedicated to the row — the SHA
shown merely references it, so completion was verified **on disk**, not from
git history. `—` means neither exists.

**Maintenance:** update the row here in the same turn the item is finished,
alongside the `claude-chat-memory.md` entry.

## Summary

| Status | Rows |
|---|---|
| Done | 70 |
| Partial | 5 |
| Backlog | 29 |
| **Total** | **104** |

**Epics A–I are complete (A-01 … I-13); Epic J is COMPLETE (J-01 … J-05); Epic K is COMPLETE (K-01 … K-05).** Epic L is untouched. Epics M, N, O are untouched except the incidental items noted below.


## EPIC A — Scaffolding & foundation (S0)

| ID | Task | Status | Commit | Notes |
|---|---|---|---|---|
| A-01 | Init root config (`versions.tf`: terraform ≥1.7 + `required_providers` azurerm/azuread/azapi) | Done | — | `versions.tf` present. |
| A-02 | `providers.tf` (`azurerm { features {} }`, `azuread`, `azapi`; subscription wiring) | Done | `8fc9402` (bundled) |  |
| A-03 | Skeleton: `modules/{network,identity,egress,aks,bastion,access,remote_dns}` (code) + `inputs/` (input files) + `scripts/` (helpers) + `tests/{terratest,data}` | Done | — | All 7 module dirs + `inputs/`, `scripts/`, `tests/` present. |
| A-04 | `.gitignore` (`.terraform/`, `*.tfstate*`, `*.tfvars` w/ secrets, `.terraform.lock.hcl` kept) | Done | — | 11 ignore entries present. |
| A-05 | `README.md` quickstart stub (install, init, plan, up) | Done | `8fc9402` (bundled) |  |
| A-06 | Commit `.terraform.lock.hcl` (pinned provider hashes) | Done | — | `.terraform.lock.hcl` confirmed tracked in git. |

## EPIC B — Config layer (locals + validation) (S0)

| ID | Task | Status | Commit | Notes |
|---|---|---|---|---|
| B-01 | `locals.tf`: `yamldecode(file(var.input_file))` → typed locals mirroring `input.example.yaml` | Done | `2465f0f` |  |
| B-02 | Derived locals: `outbound_type` from `egress.enabled`; subnet-name→cidr maps | Done | `0f72714` (bundled) |  |
| B-03 | `precondition` gate: presence of required keys per enabled level | Done | `03033f4` (bundled) |  |
| B-04 | `precondition` gate: subnet CIDRs parse+fit VNet+non-overlap; **pod/service CIDRs** non-overlap (each other + VNet); `dnsServiceIp` ∈ serviceCidr | Done | `3e5caf5` (bundled) |  |
| B-05 | `precondition` gate: reserved subnet names unchanged (`AzureFirewallSubnet`/`AzureBastionSubnet`) | Done | `4e1f28a` (bundled) |  |
| B-06 | `precondition` gate: cross-ref + cross-level (`nodeSubnet`/`apiServerSubnet` exist; `useUAMI`⇒identity; `aks`⇒network+identity; `access`⇒aks; `bastion`/`egress`/`dnsResolver`⇒network; reject UDR w/ egress off) | Done | `60a62f9` (bundled) |  |
| B-07 | Advisory `check {}` blocks (apiserver subnet size, k8s version EOL) | Done | — | `check {}` blocks live in `validation.tf`. |
| B-08 | `variable "input_file"` validation + `sshPublicKeyPath` readable + `backend.type` sanity | Done | `1b438a4` (bundled) |  |
| B-09 | Negative test datasets (`tests/data/bad-*.yaml`) authored | Done | — | `tests/data/bad-*.yaml` present. |
| B-10 | **Native tests** `validation.tftest.hcl` (valid + all negatives via `expect_failures`) | Done | `44f1005` (bundled) |  |
| B-11 | **CUE schema** (`inputs/schema.cue`) + `.yamllint` for `input.yaml` (T6) | Done | — | `inputs/schema.cue` + yamllint both green. |

## EPIC C — Backend selection (S0)

| ID | Task | Status | Commit | Notes |
|---|---|---|---|---|
| C-01 | `backend.tf` partial `backend "azurerm" {}` + `backend.hcl.example` | Done | — | `backend.tf` + `inputs/backend.hcl.example` present. |
| C-02 | Local backend path in `backend.hcl.example` (type=local) | Done | — | Local-backend stanza documented in `backend.hcl.example`. |
| C-03 | `init` task builds `-backend-config` from YAML via `yq`; reject type ∉ {azurerm, local} (NG1/B-4) | Done | — | `init` task assembles `-backend-config` via `yq`. |
| C-04 | **Native/shell test**: backend-config assembled correctly for azurerm & local; pg rejected | Done | — | `tests/test_backend.sh`. |
| C-05 | `backend:bootstrap` task: create state storage account + container via `az storage` (R-6) | Done | `8fc9402` (bundled) |  |

## EPIC D — Naming & report utils (S0)

| ID | Task | Status | Commit | Notes |
|---|---|---|---|---|
| D-01 | `naming.tf`: prefix **validation** + reserved-name guard (DL-1) | Done | `6f42202` |  |
| D-02 | **Native test** `naming.tftest.hcl` | Done | `5739d3e` |  |
| D-03 | `scripts/report.sh` (jq): `terraform output -json` → {JSON, aligned table} (DL-13) | Done | `fef3768` |  |
| D-04 | **Golden-file test** for `report.sh` (sample output json) | Done | `bc2ad22` |  |
| D-05 | **OPA/Rego policy pack** (`policy/*.rego`) over `terraform show -json` + `opa test` cases (T5) | Done | `3a92a61` |  |

## EPIC E — Root wiring / dispatch (S0)

| ID | Task | Status | Commit | Notes |
|---|---|---|---|---|
| E-01 | `main.tf`: module calls with `count = local.<level>.enabled ? 1 : 0` (DL-T5) | Done | `79c9d34` |  |
| E-02 | Disabled level ⇒ zero resources | Done | `44a2240` (bundled) |  |
| E-03 | `outputs.tf` aggregates module outputs for the report | Done | — | `outputs.tf` aggregates all 7 modules. |

## EPIC F — Module: network (S1)

| ID | Task | Status | Commit | Notes |
|---|---|---|---|---|
| F-01 | `azurerm_resource_group` from config | Done | `c004fc7` |  |
| F-02 | `azurerm_virtual_network` multi-prefix `address_space` (DL-3) | Done | `460fcdc` |  |
| F-03 | `azurerm_subnet` (`for_each`) + `delegation {}` only where set | Done | `2f57a8e` |  |
| F-04 | Outputs: subnet-name→id map, vnet id, rg name | Done | `9543a6e` |  |
| F-05 | **Native test** `network.tftest.hcl` (mock_provider) | Done | `9543a6e` (bundled) |  |

## EPIC G — Module: identity (S1)

| ID | Task | Status | Commit | Notes |
|---|---|---|---|---|
| G-01 | Control-plane `azurerm_user_assigned_identity` | Done | `900bc98` |  |
| G-02 | Kubelet `azurerm_user_assigned_identity` | Done | `51ec525` |  |
| G-03 | `azurerm_role_assignment` (Network Contributor, principal=cp UAMI, scope=vnet) + `depends_on` for pre-create ordering (DL-4, R-5) | Done | `f503c75` |  |
| G-04 | Outputs: UAMI ids/principal_ids/client_ids | Done | `d9a1a10` |  |
| G-05 | **Native test** `identity.tftest.hcl` | Done | `d9a1a10` (bundled) |  |

## EPIC H — Module: egress (optional) (S2)

| ID | Task | Status | Commit | Notes |
|---|---|---|---|---|
| H-01 | `count` guard (no resources when disabled) | Done | `ead08b7` |  |
| H-02 | `azurerm_public_ip` (Standard/Static) | Done | `ead08b7` (bundled) |  |
| H-03 | `azurerm_firewall` in `AzureFirewallSubnet` | Done | `62a1cc1` |  |
| H-04 | `azurerm_route_table` + `azurerm_route` (0.0.0.0/0 → fw private IP) | Done | `f2c5873` |  |
| H-05 | `azurerm_subnet_route_table_association` on node subnets (`egress.associateSubnets`) | Done | `96c4bbb` |  |
| H-06 | **Native test** `egress.tftest.hcl` | Done | `24c28ee` |  |

## EPIC I — Module: aks (S2)

| ID | Task | Status | Commit | Notes |
|---|---|---|---|---|
| I-01 | Base `azurerm_kubernetes_cluster` (dns_prefix, version, sku_tier Standard) | Done | `6ab0f37` |  |
| I-02 | `default_node_pool` (count, vm_size, zones, max_pods, node subnet, autoscaler) | Done | `ebbd58b` |  |
| I-03 | `network_profile` overlay+cilium+cidrs+outbound_type | Done | `e857a60` |  |
| I-04 | Private cluster + `private_dns_zone_id="System"` + `api_server_access_profile` VNet-integ (DL-2/DL-5); azapi fallback if needed | Done | `1ddca24` |  |
| I-05 | `azure_active_directory_role_based_access_control` (managed + azure_rbac_enabled + admin groups) | Done | `aaa19c8` |  |
| I-06 | User-assigned `identity {}` + `kubelet_identity {}` wiring (DL-4, R-5) | Done | `abc2fde` |  |
| I-07 | `local_account_disabled` + `oidc_issuer_enabled` + `workload_identity_enabled` | Done | `be6fc88` |  |
| I-08 | `linux_profile` admin_username + SSH key from `config.sshPublicKeyPath` (DL-7) | Done | `4786a35` |  |
| I-09 | Addons: `oms_agent` (monitoring) + `monitor_metrics` | Done | `077f454` |  |
| I-10 | `automatic_channel_upgrade` + `node_os_channel_upgrade` | Done | `1df0eb0` |  |
| I-11 | Cross-module: `outbound_type="userDefinedRouting"` when `egress.enabled` (DL-6) | Done | `3b91429` |  |
| I-12 | Outputs: cluster id, `private_fqdn`, oidc issuer url | Done | `789eea6` |  |
| I-13 | **Native test** `aks.tftest.hcl` (mock_provider) | Done | `2e13535` |  |

## EPIC J — Module: bastion (optional) (S3)

| ID | Task | Status | Commit | Notes |
|---|---|---|---|---|
| J-01 | `count` guard | Done | _pending — bundled with J-02, backfill SHA at commit_ | Guard is `count` on the module CALL (`main.tf`), not internal — same decision as H-01/egress, documented in `modules/bastion/main.tf`. "disabled => none" is a ROOT property, covered by `root_dispatch.tftest.hcl`; mutation-proven load-bearing only once J-02 gave it a real resource to gate. |
| J-02 | `azurerm_public_ip` (Standard/Static) | Done | _pending — bundled with J-01, backfill SHA at commit_ | Static/Standard are hard Azure requirements for Bastion, so hardcoded (no matching config field); name/rg/location are real passthroughs with a non-default-value proof run. |
| J-03 | `azurerm_bastion_host` (SKU Standard/Premium, `tunneling_enabled`, `AzureBastionSubnet`) (DL-7) | Done | _pending — bundled J-03..J-05, backfill SHA at commit_ | R-3 verified: `sku`/`tunneling_enabled`/`ip_configuration` all match PRD §8.5 in azurerm 4.81.0, no drift. sku + enableTunneling wired as real config passthroughs (both exist in schema.cue), not hardcodes. Adversarial review then required two guards that the PRD literals had implicitly provided: a `bastion.sku` enum precondition in `validation.tf` + a `"Standard" \| "Premium"` constraint in `schema.cue` (negative fixture `bad-bastion-sku.yaml`), and coverage for the reachable `enableTunneling`-omitted default path at both root and module level (fixture `bastion-default-tunneling.yaml`). |
| J-04 | Outputs: bastion name/id | Done | _pending — bundled J-03..J-05, backfill SHA at commit_ | Replaced the `MOCK-bastion_id` placeholder with real attrs; strengthened root `!= null` to exact-value equality (I-12 precedent) and added `bastion_name` at module + root level. |
| J-05 | **Native test** `bastion.tftest.hcl` | Done | _pending — bundled J-03..J-05, backfill SHA at commit_ | Extended to 6 runs incl. the consolidated `full_acceptance_sku_tunneling_and_subnet` run (I-13 shape). **Honest caveat (adversarial review):** unlike I-13, that run adds ZERO unique fault detection — every mutation it catches is already caught by an earlier run. It is a legitimate regression guard, not added coverage; do not read this row as having closed a gap. |

## EPIC K — Module: access + zero-trust (S3)

| ID | Task | Status | Commit | Notes |
|---|---|---|---|---|
| K-01 | `count` guard | Done | _pending — bundled with K-02, backfill SHA at commit_ | Guard is `count` on the module CALL (`main.tf`), not internal — same decision as H-01/J-01, documented in `modules/access/main.tf`. Mutation-proven load-bearing only once K-02 gave it real resources to gate. |
| K-02 | AKS RBAC `azurerm_role_assignment`(s) group→cluster scope (DL-8) | Done | _pending — bundled with K-01, backfill SHA at commit_ | `for_each` over `access.aksRbacRoleAssignments[]`, scoped to the cluster id (not RG/subscription). `principal_type="Group"` correctly hardcoded (no config field, no other valid value); `skip_service_principal_aad_check` deliberately NOT set — an SP-only flag. R-29 `wiring` output added UP FRONT rather than retrofitted. **Correction (adversarial review):** my "9/9 incl. hardcode" claim was FALSE — the battery tested the role/groupObjectId passthrough as a swap and a drop but never as a pure HARDCODE, and both root fixtures carried identical values so no root run could discriminate. Closed by giving `egress-enabled.yaml` distinct RBAC values + a root assertion. Also switched `for_each` from positional to CONTENT keys (a reorder in input.yaml would otherwise destroy/recreate live cluster-admin assignments), normalised an explicit-null `aksRbacRoleAssignments`, and added a wiring-faithfulness run. **Documented residual (corrected round 2):** NO wiring field can be proven to come from the resource rather than an equal config-derived expression — inherent to a plan-time mock harness, and the reviewer confirmed it by failing to break it with `apply` + `override_resource`. `assignment_count`/`roles`/`principal_ids` are proven non-CONSTANT; `scopes`/`principal_types` cannot even be shown non-constant since the real value IS a constant. Note the F5 content-key fix widened this class from 2 fields to 4 — safety still wins, but the trade is recorded. Separately, `main.tf`'s null-normalisation is DEAD ON PLAN/APPLY (validation.tf's guard fires first) but retained for destroy plans — which do NOT evaluate preconditions — and module reuse; the load-bearing half is covered by the new `bad_access_null_rbac_fails`. |
| K-03 | Optional `azuread_conditional_access_policy` (report-only default, disabled by default) (DL-8, R-4) | Done | _pending — backfill SHA at commit_ | First use of the `azuread` provider in this track, so R-3 was probed against pinned **3.9.0** rather than taken from precedent: `display_name`/`state` required, `conditions` needs `client_app_types` + min-1 `applications`/`users`, `grant_controls` takes `operator`+`built_in_controls` — every PRD §8.6 name matches, **no drift**. DL-8 enforced on both axes: internal `count` gate defaulting FALSE (distinct from K-01's module-level guard — CA is a sub-feature, not a level) and `state` defaulting to report-only. `state` wired as a passthrough per PRD's "default" wording, which per the J-03 precedent inherited two validation obligations — added a state enum precondition + a required-ids precondition, each with its own negative fixture. **Correction (adversarial review): my "17/17 mutations caught" claim was FALSE — the reviewer found 9 more survivors.** Root cause: `ca-enabled.yaml` was the only fixture reaching the enabled path, so hardcoding a root passthrough to ITS OWN values was undetectable — "distinct from valid.yaml" is not the R-01 standard once a second enabled fixture exists. Also FALSE: `modules/access` documented an "advisory check warns on departures from report-only" that **did not exist**, and that fiction was the whole justification for treating `state` as an unconstrained passthrough. **Resolved by over-constraining, per the reviewer's ruling:** the enforcing state `"enabled"` is now unreachable by configuration (schema.cue + validation.tf admit only the two non-enforcing states), which also removed a real gate contradiction — `policy/access.rego` had unconditionally denied any non-report-only state, so a config the schema called legal was guaranteed to fail `task policy` later. Corrected that rego rule to deny ENFORCEMENT specifically (it wrongly denied `"disabled"`, which is strictly safer than report-only) and added an OPA case for it. Now 9/9 former survivors caught, both root and module defaults proven, one negative fixture per required key (R-22 precedent), a module-level precondition for standalone reuse (the azuread provider accepts `included_applications = [null]`), and both new preconditions level-gated like every sibling. **Round 2 then found 5 MORE survivors — on the two guards ADDED in round 1**: the module `validation {}` enum had zero coverage (root fires first and shadows it), and the module `lifecycle` precondition's three clauses were only tested jointly. **Both are recurrences of the round-1 findings they were written to fix** — I closed "guard has no coverage" by adding a guard with no coverage, and "clauses tested only jointly" by adding clauses tested only jointly. Closed with 4 more module runs; all 5 verified caught. |
| K-04 | Outputs: RBAC ids + CA policy id | Done | _pending — bundled with K-05, backfill SHA at commit_ | Replaced the `MOCK-rbac_assignment_id` literal (standing since A-03) with real ids, ordered by content key. (`sort()` is redundant — `keys()` is already lexically ordered — so removing it is an equivalent mutant, not a coverage gap; it stays as belt-and-braces. An earlier version of this note claimed `sort()` was what made the order deterministic, which is false for HCL.) Added `ca_policy_id`, null when no policy exists (PRD §8.6 "if created"). Strengthened the root `!= null` assert to exact-value equality with `override_resource` (I-12 precedent). **Correction (adversarial review): the root `ca_policy_id` output added in this very round was ITSELF uncovered** — hardcoding it to null left the suite 111/111 green, since every root assertion expected `== null` (valid.yaml has CA off). Third recurrence of the class that bit twice in K-03, and the reviewer noted it was a LARGER gap than the K-05 one I chose to close. Fixed with an apply-mode root run on `ca-enabled.yaml` carrying the full override set plus a CA-policy override; all 3 mutations now caught. |
| K-05 | **Native test** `access.tftest.hcl` | Done | _pending — bundled with K-04, backfill SHA at commit_ | Acceptance ("CA absent when disabled; report-only when enabled") was ALREADY met by K-03's runs, so a consolidated run would have been ceremony — the J-05 outcome. Audited for what was NOT covered instead and found a real gap: TWO independent gates exist (K-01's module `count`, K-03's internal CA `count`) and nothing pinned which wins when they disagree. Added `ca-on-access-off.yaml` + a run. **Discriminating experiment run PROACTIVELY this time: a gate-leak mutation is caught WITH the run and green WITHOUT it — genuine marginal detection power, unlike J-05.** **Placement note:** the Tracker row names `access.tftest.hcl`, but this run lives in `root_dispatch.tftest.hcl` because what it proves is a ROOT property (which of two gates wins) — consistent with K-01's documented "disabled => none is a ROOT-level property" decision. Reviewer accepted the placement. |

## EPIC L — Module: remote-dns (optional) (S3)

| ID | Task | Status | Commit | Notes |
|---|---|---|---|---|
| L-01 | `count` guard | Done | _pending — bundled with L-02, backfill SHA at commit_ | Guard is `count` on the module CALL (`main.tf`), not internal — same decision as H-01/J-01/K-01, documented in `modules/remote_dns/main.tf` and `variables.tf`. "disabled => none" is therefore a ROOT property, asserted by TWO runs in `root_dispatch` — `all_levels_disabled_produces_null_outputs_everywhere` (every level off) AND `remote_dns_disabled_while_five_other_levels_are_on` (this level off, the other five on) — the second added after review measured that the first ALONE cannot tell which key the guard reads: a guard rewritten to `try(local.bastion.enabled, false)` passed the whole suite — NOT by the module's own test. Ships no standalone code, per that precedent. |
| L-02 | `azurerm_private_dns_resolver` linked to VNet | Done | _pending — bundled with L-01, backfill SHA at commit_ | `azurerm_private_dns_resolver.this` linked via the REQUIRED `virtual_network_id`. R-3 schema probe of azurerm 4.81.0 run because this is the first use of the `azurerm_private_dns_resolver*` family in this track: NO drift from PRD §8.7 — name/location/resource_group_name/virtual_network_id all required, and the inbound endpoint's `ip_configurations` really is that plural name (list block, min 1, max 1, `subnet_id` required, `private_ip_address` Optional+COMPUTED, so L-04 will need `override_resource`). Reviewer independently re-derived the probe and confirmed every attribute. No azapi fallback needed. Four root passthroughs wired and made falsifiable via a `wiring` map output (R-10/R-29). 19 new-surface items derived by `tests/new_surface.py`. **Adversarial review found a REAL hole in my first battery and my claim of "22 mutations, all caught" was FALSE.** I had hardcoded `resolver_name` to a distinct wrong value, but `new_surface.py` prescribes hardcoding to each REACHING FIXTURE's value — and the reaching fixture carried the conventional `opencp-dev-dnsresolver`, so that mutation left the suite 115/115 green (derived: of the 51 tests/data fixtures, 49 carry that conventional value and `minimal.yaml` omits the key — an earlier draft of this row said "all 51", which is impossible and was itself the derived-not-estimated defect). This is the identical trap already fixed for `bastion.publicIp` and documented 15 lines below the new assertion. Closed by making `dnsResolver.name` in `tests/data/dnsresolver-enabled.yaml` distinct (`opencp-dev-dnsres-resolver`); the conventional hardcode now fails that named run, measured. A second harness flaw was self-caught while re-measuring: the `resource_group_name` anchor also matched `module "bastion"`, so its CAUGHT verdict had credited the wrong module — re-run block-scoped. **Measured state, stated precisely rather than as "all caught": every one of the four axes is CAUGHT by a firing assertion against a WRONG value** (conventional-value hardcode for rg/location/resolver_name; a different legal ARM vnet id for vnet_id), and deleting any of the four is caught at `validate` because none of the variables has a default. **Residue, disclosed not hidden:** hardcoding rg/location/resolver_name to the ASSERTING FIXTURE's own value stays green. That is an equivalent mutant by construction — `dnsresolver-enabled.yaml` is the only fixture reaching a remote_dns wiring assert (the other two dnsResolver-enabled fixtures are negative/`expect_failures`), so with one asserting fixture per axis the own-value hardcode is logically indistinguishable from reading config. It is the same repo-wide residue class that affects every level's rg/location, not something L-02 introduces; closing it needs a SECOND positive fixture per level and is not in this row's scope. `mutation_sweep --module remote_dns` = 4/4 PROVEN CAUGHT after adding a `DONOR_OVERRIDES` entry for `vnet_id` (its same-typed siblings are all plain strings and azurerm ARM-id-parses that attribute, so none was value-legal). Root sweep total is now 72 passthroughs / 68 with a donor; R-31's 64/68 is stale and the four in-code copies of it were de-quantified rather than re-numbered. |
| L-03 | `azurerm_private_dns_resolver_inbound_endpoint` in reserved inbound subnet (DL-9) | Backlog | — |  |
| L-04 | Outputs: resolver id + inbound private IP | Backlog | — |  |
| L-05 | **Native test** `remote_dns.tftest.hcl` | Backlog | — |  |

## EPIC M — Orchestration (Taskfile) (S4)

| ID | Task | Status | Commit | Notes |
|---|---|---|---|---|
| M-01 | `preflight` task (terraform/tofu, az login+subscription, jq/yq) (DL-13) | Backlog | — |  |
| M-02 | `install` task (provider init + Go deps for terratest) | Backlog | — |  |
| M-03 | `init` task (`terraform init -backend-config` from YAML) | Done | — | Satisfied as a side-effect of C-03 (the `init` task in `Taskfile.yml`), not as deliberate Epic M work. |
| M-04 | `validate` task (`terraform fmt -check` + `validate` + optional `tflint`) | Backlog | — |  |
| M-05 | `test` (native `terraform test`) + `test:integration` (terratest) tasks | Backlog | — | `tests/terratest/` is empty; no `test` task in `Taskfile.yml`. |
| M-06 | `plan` task (`terraform plan`) (U1) | Backlog | — |  |
| M-07 | `up` task (interactive apply; `-auto-approve` in CI) (U1) | Backlog | — |  |
| M-08 | `output` task (`terraform output -json` → `report.sh`) (U3) | Backlog | — |  |
| M-09 | `refresh` + `destroy` tasks | Backlog | — |  |
| M-10 | Optional `up:<level>` targeted tasks (`-target=module.<level>`) with `deps:` order (U5) | Backlog | — |  |
| M-11 | CI pipeline example (PR: preflight+init+lint+validate+test+plan+policy; main: up+output behind approval) (DL-12) | Backlog | — |  |
| M-12 | `lint` task (yamllint + `cue vet`) + `policy` task (`opa eval`/`conftest` on `terraform show -json`) (T5/T6/T9) | Backlog | — | **R-30 note:** three verification checkers now live at `tests/check_refs.py`, `tests/new_surface.py` and `tests/mutation_sweep.py`. `check_refs` is already wired into `.pre-commit-config.yaml`'s offline slice (12 hooks total); the other two are deliberately NOT wired into `Taskfile.yml` yet because that is this row's job. When building `lint`, add `check_refs`; `mutation_sweep` full-sweep runtime is MACHINE-DEPENDENT and must not be quoted as a single figure: measured ~14 min on one machine, but four full runs during R-31 took ~60-80 min each, and the round-2 reviewer independently measured ~80 min. Far too slow for pre-commit either way so it belongs in a separate on-demand task, never in `lint`.  **R-31 FOLLOW-UPS parked here (raised by adversarial review, judged not worth another review round, none an engineering risk):** (a) `mutation_sweep.classify()` scores CAUGHT whenever the output contains "Test assertion failed" ANYWHERE, so an illegal donor that errors one run while a shared-state artifact fails an assertion in a LATER run of the same file would be over-credited — the `COVERAGE: 64/68` figure rests on this. (b) `.pre-commit-config.yaml`'s `cue-vet` hook globs only `inputs/`, so `tests/data/` fixtures are NOT cue-checked by the hook; the two R-31 fixtures were verified manually. (c) `check_refs.py`'s `MESSAGE_CASES` has no case for a separator finding with `got < want` (header narrower than its delimiter row), so that combination's advice is unexercised. (d) `check_refs.py`'s markdown table-arity check does not see tables written without a leading pipe, blockquoted tables, tables indented inside a list item, or two tables with no blank line between them — all documented in its KNOWN GAPS. **L-01 raised a GENERALISED gap worth its own work, recorded here rather than silently absorbed.** L-01's guard was found not falsifiable: `count = try(local.bastion.enabled, false) ? 1 : 0` on the remote_dns block left the whole suite green, because the only oracle (`all_levels_disabled_produces_null_outputs_everywhere`) has EVERY level off and so cannot distinguish which key a guard reads. Closed for remote_dns by `root_dispatch.remote_dns_disabled_while_five_other_levels_are_on`. **The generalisation was then MEASURED per level rather than reasoned from `valid.yaml` alone — an earlier draft of this note reasoned instead of measuring and was wrong about `access`.** All seven levels, each a wrong-key guard mutation run against the full suite: `remote_dns` <- bastion.enabled -> was GREEN, now CAUGHT (closed by `root_dispatch.remote_dns_disabled_while_five_other_levels_are_on`); `bastion` <- access.enabled -> **116/116 GREEN, hole CONFIRMED**; `aks` <- network.enabled -> **116/116 GREEN, hole CONFIRMED**; `access` <- bastion.enabled -> CAUGHT by an assertion at `root_dispatch.access_level_gate_beats_conditional_access_subfeature_gate`, NO hole (oracle: `tests/data/ca-on-access-off.yaml`, access=false with the other four on); `egress` <- bastion.enabled -> CAUGHT, NO hole (2 runs fail — by ERROR, not by a firing assertion, so the discrimination is real but the mechanism is a plan abort); `network` <- identity.enabled and `identity` <- network.enabled -> both GREEN. **Classification of that last pair, corrected after review: NOT equivalent mutants.** Their `enabled` flags are equal in every fixture that ASSERTS, but three fixtures do differ on the axis — `bad-cross-level.yaml` and `bad-identity-without-network.yaml` (network=false, identity=true) and `bad-aks-without-identity.yaml` (network=true, identity=false), the third of which the review did not list. All three are negative/`expect_failures` runs, so under R-30's three-answer rule this is a GAP MASKED BY THE ABSENCE OF A POSITIVE ORACLE, not "nothing to fix". Actionable residue: TWO confirmed holes (bastion, aks) plus TWO unobserved differences (network, identity), each needing a POSITIVE single-level-off fixture. Also unexercised: the guards' own `try(..., false)` DEFAULTS — mutating remote_dns's to `true` leaves the suite green, currently an equivalent mutant because all 51 fixtures author `dnsResolver.enabled` explicitly and `cue vet` rejects its omission, but reachable once DL-16 lifecycle-only authoring is supported (Epic N/O). **TWO of these sub-items CLOSED 2026-08-31 (operator-directed, ahead of M-12 itself).** (1) The bastion and aks guard-key holes are FIXED. Added two fixtures — `tests/data/bastion-off.yaml` (bastion false, network/identity/aks/access/dnsResolver true) and `tests/data/aks-off.yaml` (aks false, access false, network/identity/bastion/dnsResolver true) — plus root runs `bastion_disabled_while_every_other_level_is_on` and `aks_disabled_while_the_other_enabled_levels_are_on`. Each run also asserts the ENABLED levels' outputs are non-null, so it cannot pass vacuously on an all-off dispatch. Re-measured every wrong key per guard: **bastion 6/6 CAUGHT by assertion**; **aks 5/6 CAUGHT** (network/identity by assertion, bastion/egress/dnsResolver by plan error). `aks <- access` remains GREEN and that is CORRECT and predicted: `validation.tf:277` requires `aks.enabled` when `access.enabled`, so those two flags CANNOT differ in a valid config — a constraint-forced equivalent mutant, documented in the fixture before it was measured. egress is kept FALSE in both fixtures because enabling it breaks `command = plan` (route-table `for_each` over cross-module subnet ids unknown at plan, the H-03 issue); the guard-vs-egress case is instead covered by `valid.yaml`, where each level is TRUE and egress false — coverage is the COMBINATION of fixtures, not either alone. (2) The `cue-vet` hook now also covers `tests/data`'s POSITIVE fixtures. `bad-*` is EXCLUDED deliberately: measured, 6 of the 38 `bad-*` files fail `cue vet` BY DESIGN, so the "one-line widening" would have failed every commit — the naive fix was wrong. All 15 positive fixtures pass. Proven load-bearing by seeding a wrong TYPE (`nodeCount: "three"` -> caught) and proven to actually REACH tests/data. KNOWN GAP recorded at the hook: CUE is open-by-default, so an unknown extra key is NOT rejected (seeded and confirmed) — closing the structs in schema.cue is a separate decision. STILL OPEN on this row: `classify()` over-crediting, and the network/identity guard pair (their flags never differ in an ASSERTING fixture; the three that do differ are all `expect_failures` negatives). **(3) Full-tree sweep RE-MEASURED 2026-08-31 after Epic L's first passthroughs: `COVERAGE: 68/72 args PROVEN CAUGHT`, 0 GREEN, 0 INVALID, 4 not testable, `main.tf restored byte-identical: True`. Supersedes R-31's 64/68, which went stale the day L-02 landed. The 4 unproven are unchanged — the multi-line `list(object)`/`map` args (`network.subnets`, `identity.role_assignments`, `egress.associate_subnet_ids`, `access.aks_rbac_role_assignments`), each carrying a mutation-verified `COVERED_ELSEWHERE` citation. All four new remote_dns args are CAUGHT. Read this figure off the tool, not off prose: it moves whenever a module block gains an arg.** |
| M-13 | Enable `.pre-commit-config.yaml` (`pre-commit install`); it runs the offline slice (hygiene + yamllint + `terraform_fmt`/tflint + `cue vet` + `opa check` + `check_refs`) on commit | Partial | — | `.pre-commit-config.yaml` exists with **12 hooks** (R-30 added `check-refs`); **Now exercised end-to-end (2026-08-30)** — `pre-commit` was installed into a throwaway venv and the hooks run for the first time. Two REAL bugs found, both of which would have blocked every commit for anyone following the documented instruction: **(1)** the config is not at the repo root, so a plain `pre-commit install` bakes `--config=.pre-commit-config.yaml` and fails with "No .pre-commit-config.yaml file was found" — `CLAUDE.md` now documents the required `-c <path>`; **(2)** `terraform_tflint` exits **127** when `tflint` is not on PATH and blocks the commit — now documented as a hard prerequisite. `check_refs` was proven end-to-end in BOTH directions: it blocked a commit carrying a seeded dangling reference and passed once restored. `end-of-file-fixer` also found and fixed one genuine pre-existing defect (`modules/remote_dns/outputs.tf` had a stray trailing blank line). No commit was ever created during testing (git identity is unset in the sandbox, and tflint blocked the rest), the installed hook was uninstalled afterwards, and `.git/hooks/pre-commit` is back to its pre-test state (absent). **tflint prerequisite CLOSED (2026-08-31).** Installed tflint 0.64.0 (+ bundled ruleset.terraform 0.15.0) via `GOBIN=~/.local/bin go install github.com/terraform-linters/tflint@latest`. The GitHub release zip could NOT be used: this machine's clock (Aug 31 2026 12:00 UTC) runs behind GitHub's certificate `notBefore` (Sep 1 2026), so curl fails with "certificate is not yet valid" — diagnosed by reading the cert dates rather than assuming no network. `~/.local/bin` is already on PATH via `~/.profile`. Added `.tflint.hcl`: bundled `terraform` ruleset at the `recommended` preset, with `terraform_required_providers` and `terraform_required_version` DISABLED and reasoned (this repo pins providers centrally in `versions.tf` per CLAUDE.md's hard rule; restating them in 7 child modules would add 7 places for the pin to drift from `.terraform.lock.hcl` — the very failure those rules exist to prevent). `terraform_unused_declarations` deliberately left ENABLED; the three locals it flagged (`project`/`execution`/`defaults`, each verified to have ZERO references) carry per-symbol inline `# tflint-ignore` annotations in `locals.tf` naming the epic that consumes each (M-01, Epic M, O-01), so a genuinely dead declaration added later is still caught. The pre-commit hook now passes `--args=--config=__GIT_WORKING_DIR__/.../.tflint.hcl` because tflint reads `.tflint.hcl` only from the directory it runs IN and the hook runs once per directory — proven load-bearing: dropping it reintroduces 4 warnings in modules/network alone. Verified 0 issues across all 8 directories. |

## EPIC N — Docs & hardening (S4)

| ID | Task | Status | Commit | Notes |
|---|---|---|---|---|
| N-01 | README: quickstart + **backend bootstrap** (storage acct chicken-egg, R-6) | Backlog | — |  |
| N-02 | Secrets handling decision + doc (env vars vs Key Vault data sources, O-1) | Backlog | — |  |
| N-03 | Provider version pinning + **schema verification pass** (R-3); `azapi` fallbacks where needed | Partial | — | Pinning **done** (`versions.tf` + committed `.terraform.lock.hcl`). The R-3 schema-verification *pass* was done ad-hoc per item across Epic I, never as the formal sweep this row asks for. |
| N-04 | Kubelet identity + role-assignment ordering verification (R-5) | Partial | — | Substantively done in I-06: explicit `depends_on = [module.identity]`, proven via `terraform graph` that the role-assignment edge exists with it and vanishes without. Never formally signed off as an N-row. |
| N-05 | Idempotency check: re-run `up` = no-change (AC-4) | Backlog | — |  |
| N-06 | OpenTofu compatibility pass (DL-T6) | Backlog | — |  |
| N-07 | Acceptance-criteria checklist pass (AC-1..AC-10) | Backlog | — |  |
| N-08 | Fill this track's column in the shared `../COMPARISON.md` (authoring, provider coverage, validation, testing, LOC) | Backlog | — |  |
| N-09 | Author **`end-user-guide.md`** at the project root (operator guide, AC-10) | Backlog | — | `end-user-guide.md` does not exist — required deliverable per `CLAUDE.md` / AC-10. **MUST COVER (carried forward from Epic K, review finding 7):** PRD §8.6 states the `azuread` provider principal needs **Microsoft Graph permissions** (e.g. `Policy.ReadWrite.ConditionalAccess`) to create the Conditional Access policy. That is a hard operator prerequisite for the only `azuread` resource in the repo, and as of K-05 it appears nowhere in the code or operator docs (this row is the only mention repo-wide). Epic K had no Acceptance clause to hold it, so it is parked here rather than lost. |

## EPIC O — Lifecycle & human-in-loop (cross-cutting) (S0/S4)

| ID | Task | Status | Commit | Notes |
|---|---|---|---|---|
| O-01 | `lifecycle.tf`: resolve `lifecycle.{create,delete}` per scope (item→level→`defaults`) → `count` inputs; `enabled` = sugar (DL-16) | Backlog | — | `lifecycle.tf` does not exist. **Re-parked here from M-12 (adversarial review, L-02): NO fixture anywhere exercises `enabled: false` RETENTION — the `removed{}` / lifecycle path — for ANY level, remote_dns included. It was briefly recorded as a remote_dns gap; it is not. No `lifecycle.tf`/`removed.tf` exists at any level yet, so this is a repo-wide unimplemented feature belonging to this row, and it must not be lost when M-12 closes. |
| O-02 | `precondition` gate: reject `create&&delete` conflict + decommission-dependents | Backlog | — | Explicitly deferred; documented as a KNOWN GAP at `tests/validation.tftest.hcl:491`. |
| O-03 | `count = create ? 1 : 0` across modules; `removed { lifecycle { destroy = false } }` for retain | Partial | — | `count = enabled ? 1 : 0` dispatch **is** live for all 7 modules (E-01/E-02, covered by `root_dispatch.tftest.hcl`), but it keys off `enabled`, not the `create`/`delete` intent this row specifies, and `removed.tf` does not exist. |
| O-04 | `scripts/approve.sh` (jq): `terraform show -json tfplan` → per-item rows (action/address/diff) | Backlog | — | `scripts/approve.sh` does not exist. |
| O-05 | Prompts `y/n/a/q` + elevated destroy confirm (U8) + CI destroy-guard; `--partial` via `-target` | Backlog | — |  |
| O-06 | `humanInteraction` routing in `up` (approve vs `-auto-approve`); `decommission` task | Backlog | — |  |
| O-07 | `check` block + report surfacing **retained** resources (R-8) | Backlog | — |  |
| O-08 | Tests: conflict cases in `validation.tftest.hcl` + golden test for `approve.sh` | Partial | — | `bad_lifecycle_conflict_plans_clean_for_now` exists in `validation.tftest.hcl` but deliberately pins TODAY's unguarded behaviour, commented to start failing once O-02 lands. Golden report test (D-04) is done. |
