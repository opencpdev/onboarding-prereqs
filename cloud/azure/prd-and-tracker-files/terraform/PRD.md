# PRD — opencp-iac-tf (openCP-dev AKS Prerequisites as Terraform IaC)

**Status:** Draft for implementation · **Owner:** Platform Engineering (openCP) · **Target tool:** Terraform (HCL, OpenTofu-compatible) · **Consumed by:** Claude Code CLI for development.

> This is the single implementation spec for the **Terraform (HCL)** build of the openCP-dev AKS prerequisites. It ports the previously hand-built, YAML-driven Bash level scripts to Terraform, preserving the operator UX (plan→approve gate, idempotency, JSON+table reporting, dependency preflight) and the `input.yaml` configuration approach. Shared decisions carry ids DL-1…DL-18; Terraform-specific ones are DL-T1…DL-T6. Every §8 resource mapping is **intended**, not verbatim — pin the provider versions and verify each against them (§17, R-3).
>
> _This package is self-contained. A neutral side-by-side with an alternative IaC implementation lives in [`../COMPARISON.md`](../COMPARISON.md); nothing here depends on it._

---

## Table of contents
1. Summary
2. Background & rationale (why a Terraform track)
3. Goals / Non-goals
4. Scope
5. Personas & primary use case
6. Architecture overview (+ diagrams)
7. Resource dependency model (+ diagram)
8. Detailed level specifications
9. Configuration schema (YAML primary, tfvars alternative) + validation
10. UX requirements (parity with the Bash tool)
11. Backend & state management
12. Decision log (authoritative conclusions)
13. Orchestration (Taskfile pipeline, +diagram)
14. Testing strategy (native `terraform test` + Terratest)
15. Non-functional requirements
16. Prerequisites & assumptions
17. Risks, caveats & open items
18. Milestones & acceptance criteria
19. Appendix: repository layout, glossary, references

---

## 1. Summary

`opencp-iac-tf` provisions the Azure prerequisites for a **private AKS cluster** used as the openCP-dev control plane, as declarative **Terraform (HCL)**. It reads a single `input.yaml` (via `yamldecode` into `locals`), and creates, in dependency order (computed by Terraform's graph): networking, user-assigned identities + role assignments, optional egress (firewall + UDR), the AKS cluster (private, system-managed DNS, API Server VNet Integration, Entra + Azure RBAC, workload identity), Azure Bastion, access controls (Azure RBAC for Kubernetes + optional report-only Conditional Access), and an optional DNS Private Resolver inbound endpoint.

The end goal is unchanged: connect to the private API and worker nodes **securely and privately**, restricted to a specific Entra group from compliant devices, with no public exposure.

## 2. Background & rationale (why Terraform)

The provisioning logic began as idempotent Bash + Azure CLI, split into per-level scripts sharing one `input.yaml`. Bash lacked real state, drift detection, and dependency graphing — it faked idempotency with per-item existence checks. This spec moves that logic to **Terraform (HCL)** for real state, `plan` previews, drift detection, and an automatically computed dependency graph, while keeping the same operator UX and YAML-driven approach. Terraform is the primary target, with code kept **OpenTofu-compatible** where practical (DL-T6) since a fully-open deliverable matters.

## 3. Goals / Non-goals

**Goals**
- G1. Full parity of provisioned resources with the prior Bash scripts.
- G2. Driven by the **same `input.yaml`** (via `yamldecode`); an idiomatic `*.tfvars` path documented as an alternative (DL-T1).
- G3. Native idempotency + drift detection (Terraform state + plan).
- G4. Preserve operator UX: plan→confirm gate, JSON+table run reports, dependency preflight.
- G5. Self-managed state backend: **azurerm/Azure Blob** (primary) and **local** (fallback).
- G6. Taskfile-driven pipeline that runs identically locally and in any CI.
- G7. Testing with a finalized toolchain: native `terraform test` + `mock_provider` (unit/plan) + Terratest (integration) + `fmt`/`validate`/`tflint` + OPA/Rego policy checks + CUE & yamllint config validation.

**Non-goals**
- NG1. The Terraform `pg` (Postgres) backend — it exists, but is deliberately excluded for parity (§11, DL-T2).
- NG2. Entra Private Access / GSA provisioning (deferred — DL-7).
- NG3. The full openCP platform stack (ArgoCD/Crossplane/etc.) — prerequisites only.
- NG4. Enforcing (non-report-only) Conditional Access by default (lockout risk — DL-8).
- NG5. A jumpbox VM (not needed with Bastion native tunneling — DL-7).

## 4. Scope

**In scope (levels):** network, identity, egress (optional), aks, bastion, access, remote-dns (optional).
**Out of scope:** cluster workloads/add-on apps beyond the AKS-native monitoring add-ons; multi-region; multi-subscription; the platform stack.

## 5. Personas & primary use case

- **Onboarding/Platform Engineer (single operator).** Runs the pipeline locally or via CI to stand up (and later maintain) one environment. Single human, serialized runs — no concurrent writers (DL-11).
- **Primary use case:** `task up` (`terraform apply` with plan→confirm) brings the environment from zero to a reachable private cluster; later `task up` runs apply diffs idempotently.

## 6. Architecture overview

Root Terraform configuration + one child **module** per level. `locals` load and validate `input.yaml`; modules are instantiated conditionally with `count = local.<level>.enabled ? 1 : 0`; Terraform computes the dependency graph automatically from references (module outputs → inputs).

```mermaid
graph TD
    YAML["input.yaml<br/>(single source of truth)"]
    LOC["locals.tf<br/>yamldecode -> typed locals + derived values"]
    VAL["validation.tf<br/>precondition gates + check blocks"]
    MAIN["main.tf<br/>module calls (count = enabled ? 1 : 0)"]
    BK["backend.tf + -backend-config<br/>azurerm | local (set at init, NOT via vars)"]
    subgraph MODS["modules/*"]
      NET["network"]; IDN["identity"]; EG["egress"]
      AKS["aks"]; BAS["bastion"]; ACC["access"]; DNS["remote_dns"]
    end
    OUT["outputs.tf + report<br/>terraform output -json -> json + table"]
    PROV["Providers:<br/>azurerm + azuread + azapi (escape hatch)"]

    YAML --> LOC --> VAL --> MAIN
    BK --> MAIN
    MAIN --> NET & IDN & EG & AKS & BAS & ACC & DNS
    NET & IDN & EG & AKS & BAS & ACC & DNS --> PROV
    MAIN --> OUT

    classDef normal fill:#8B5A2B,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    classDef pivot fill:#CC5500,stroke:#4A2F17,color:#FFFFFF,stroke-width:2px;
    class YAML,LOC,VAL,BK,MODS,NET,IDN,EG,AKS,BAS,ACC,DNS,OUT,PROV normal;
    class MAIN pivot;
```

**Key engine-specific design points:**
- Config validation is **declarative HCL**, not imperative Python: `variable validation`, `precondition` gates (hard-fail), and advisory `check` blocks — some cross-field checks are less expressive than Python and move into `terraform test` (§9, DL-T3).
- **Backend config is static** (HCL backend blocks can't read variables) — supplied via `-backend-config` by the Taskfile from the YAML `backend.*` section (DL-T1).
- Preview/GA-gap resources fall back to the **`azapi`** provider where `azurerm` lacks coverage (DL-T4).

## 7. Resource dependency model

Terraform derives resource ordering from references (module outputs → module inputs), not manual sequencing:

```mermaid
graph TD
    RG["azurerm_resource_group"]
    VNET["azurerm_virtual_network"]
    SUBS["azurerm_subnet (x N)<br/>incl. delegated apiserver + resolver subnets"]
    CPU["azurerm_user_assigned_identity: control-plane"]
    KUB["azurerm_user_assigned_identity: kubelet"]
    RA["azurerm_role_assignment:<br/>Network Contributor on VNet"]
    FW["(opt) azurerm_firewall + azurerm_public_ip"]
    RT["(opt) azurerm_route_table + azurerm_route (+ association)"]
    AKS["azurerm_kubernetes_cluster"]
    BAS["azurerm_bastion_host + azurerm_public_ip"]
    RBAC["azurerm_role_assignment:<br/>AKS RBAC (group -> cluster)"]
    CA["(opt) azuread_conditional_access_policy"]
    DNSR["(opt) azurerm_private_dns_resolver + inbound_endpoint"]

    RG --> VNET --> SUBS
    RG --> CPU & KUB
    CPU --> RA
    VNET --> RA
    VNET --> FW --> RT
    SUBS --> AKS
    CPU --> AKS
    KUB --> AKS
    RA --> AKS
    RT -. outbound_type=userDefinedRouting .-> AKS
    RG --> BAS
    SUBS --> BAS
    AKS --> RBAC
    AKS --> DNSR
    SUBS --> DNSR

    classDef normal fill:#8B5A2B,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    classDef pivot fill:#CC5500,stroke:#4A2F17,color:#FFFFFF,stroke-width:2px;
    class RG,VNET,SUBS,CPU,KUB,RA,FW,RT,BAS,RBAC,CA,DNSR normal;
    class AKS pivot;
```

Critical ordering facts baked into references:
- The cluster references the control-plane + kubelet UAMI ids and the node/API subnet ids → identity + subnets exist first (DL-4/DL-5). Use `depends_on` on the Network Contributor role assignment where the reference alone doesn't guarantee ordering (role assignment must be effective **before** cluster create — a common Terraform-on-AKS pitfall; see R-5).
- When egress is enabled, `azurerm_subnet_route_table_association` attaches the route table to node subnets and the cluster's `network_profile.outbound_type = "userDefinedRouting"` (create-time — DL-6).
- Bastion depends only on the VNet/subnet (DL-7).
- The DNS resolver inbound endpoint references the reserved inbound subnet (DL-9).

## 8. Detailed level specifications

For each level: config read, Terraform resources, references, notes. **Resource/attribute names below target `hashicorp/azurerm` (+ `azuread`, `azapi`); pin the versions and verify exact names against them (R-3).**

### 8.1 network (`modules/network`)
- Reads: `config`, `network`.
- Resources: `azurerm_resource_group`; `azurerm_virtual_network` (`address_space` from `network.vnet.addressPrefixes`); one `azurerm_subnet` per `network.subnets[]` (`delegation {}` block only when `delegation` set). **Use separate `azurerm_subnet` resources**, not inline `subnet {}` blocks on the VNet (the same inline-vs-child conflict Terraform warns about).
- Outputs: rg name, vnet id/name, `map(subnet name → subnet id)`.
- Notes: reserved names `AzureFirewallSubnet`/`AzureBastionSubnet` verbatim. The `...-resolver-outbound` subnet is reserved/delegated but **not provisioned** by any level (only the inbound endpoint is built — §8.7).

### 8.2 identity (`modules/identity`)
- Reads: `config`, `identity`, vnet id from network.
- Resources: two `azurerm_user_assigned_identity` (control-plane, kubelet); per `identity.roleAssignments[]` an `azurerm_role_assignment` (`role_definition_name` = role; `principal_id` = UAMI principal id; `principal_type = "ServicePrincipal"`; `scope` keyword `vnet` → vnet id). Terraform auto-generates the assignment name (a GUID) for idempotency; do not set `name` unless you supply a stable uuid.
- Outputs: cp UAMI {id, principal_id, client_id}, kubelet UAMI {id, principal_id, client_id}.
- Notes: UAMIs are mandatory (secretless, DL-4); this module MUST be enabled when `aks.useUserAssignedIdentity`. Consider `depends_on` from the AKS module to this role assignment (R-5).

### 8.3 egress — optional (`modules/egress`)
- Reads: `config`, `egress`, vnet + node subnets.
- Guard: `count = local.egress.enabled ? 1 : 0`.
- Resources: `azurerm_public_ip` (Standard, Static); `azurerm_firewall` (in `AzureFirewallSubnet`); `azurerm_route_table`; `azurerm_route` (0.0.0.0/0 → firewall private IP, `next_hop_type = "VirtualAppliance"`); `azurerm_subnet_route_table_association` per subnet in `egress.associateSubnets`.
- Effect on AKS: cluster `outbound_type = "userDefinedRouting"` (create-time; DL-6).
- Outputs: firewall private IP, route table id.

### 8.4 aks (`modules/aks`)
- Reads: `config`, `aks`, identity UAMIs + node/API subnet ids + (optional) egress.
- Resource: `azurerm_kubernetes_cluster` with (intended attributes):
  - `dns_prefix` (required even for private), `kubernetes_version`, `sku_tier = "Standard"`.
  - `default_node_pool`: `name`, `node_count`, `vm_size`, `zones`, `max_pods`, `vnet_subnet_id` = node subnet id, `type = "VirtualMachineScaleSets"`, `enable_auto_scaling`, `min_count`, `max_count`.
  - `network_profile`: `network_plugin = "azure"`, `network_plugin_mode = "overlay"`, `network_data_plane = "cilium"`, `pod_cidr`, `service_cidr`, `dns_service_ip`, `outbound_type`.
  - `private_cluster_enabled = true`, `private_dns_zone_id = "System"`, and `api_server_access_profile { vnet_integration_enabled = true, subnet_id = <apiserver subnet id> }` when `apiServerSubnet` set. **Verify** VNet Integration attribute path against the pinned `azurerm` version; fall back to `azapi` if unsupported (R-3, DL-T4).
  - `azure_active_directory_role_based_access_control { azure_rbac_enabled = true }` (managed AAD) + `admin_group_object_ids` — verify block name/shape per provider version.
  - `identity { type = "UserAssigned", identity_ids = [<cp uami id>] }`; `kubelet_identity { user_assigned_identity_id, client_id, object_id }` of the kubelet UAMI.
  - `local_account_disabled = true`; `oidc_issuer_enabled = true`; `workload_identity_enabled = true`.
  - `linux_profile { admin_username, ssh_key { key_data = file(config.sshPublicKeyPath) } }` — **required** for the DL-7 node-SSH-over-Bastion path (no key ⇒ no user to SSH as).
  - `oms_agent {}` when `addons.monitoring`; `monitor_metrics {}` when `addons.azureMonitorMetrics` (managed Prometheus also needs an Azure Monitor Workspace — §16).
  - `automatic_channel_upgrade` (`upgradeChannel`), `node_os_channel_upgrade` (`nodeOsUpgradeChannel`).
- Outputs: cluster id, name, `private_fqdn`, `oidc_issuer_url`, node resource group.
- Notes: `outbound_type` is **derived** from egress (§9), not authored; it is create-time (DL-6) — changing it forces cluster **replacement**. Kubelet identity wiring is fiddly and order-sensitive (R-5). System DNS zone is managed by AKS (DL-2); do not create a privatelink zone here.

### 8.5 bastion (`modules/bastion`)
- Reads: `config`, `bastion`, vnet (`AzureBastionSubnet`).
- Guard: `count = local.bastion.enabled ? 1 : 0`.
- Resources: `azurerm_public_ip` (Standard, Static); `azurerm_bastion_host` (`sku = "Standard"` or `"Premium"`, `tunneling_enabled = true`, `ip_configuration` in `AzureBastionSubnet`).
- Notes: never place a VM in `AzureBastionSubnet`; no jumpbox (DL-7). Independent of AKS.
- Outputs: bastion name, id.

### 8.6 access (`modules/access`)
- Reads: `config`, `access`, cluster id.
- Guard: `count = local.access.enabled ? 1 : 0`.
- Resources: per `access.aksRbacRoleAssignments[]` an `azurerm_role_assignment` (`principal_id` = group object id, `principal_type = "Group"`, `role_definition_name` = role, `scope` = cluster id). When `access.conditionalAccess.enabled`: `azuread_conditional_access_policy` (`state` default `enabledForReportingButNotEnforced`; `conditions.users.included_groups`, `conditions.applications.included_applications = [targetAppId]`, `conditions.client_app_types = ["all"]`; `grant_controls { operator = "OR", built_in_controls = ["compliantDevice"] }`).
- Notes: CA is **disabled and report-only by default** (DL-8). `targetAppId` verified per tenant. GSA app segments intentionally not created (DL-7). Needs Graph perms on the `azuread` provider principal.
- Outputs: RBAC assignment ids; CA policy id (if created).

### 8.7 remote-dns — optional (`modules/remote_dns`)
- Reads: `config`, `dnsResolver`, vnet + inbound subnet.
- Guard: `count = local.dnsResolver.enabled ? 1 : 0`.
- Resources: `azurerm_private_dns_resolver` (linked to the vnet); `azurerm_private_dns_resolver_inbound_endpoint` (`ip_configurations` in the reserved `...-resolver-inbound` subnet).
- Notes: only for off-VNet clients resolving the system private DNS zone (DL-9). **Only the inbound endpoint is built**; the reserved `...-resolver-outbound` subnet is intentionally not provisioned (outbound endpoint/forwarding ruleset is out of scope).
- Outputs: resolver id, inbound endpoint private IP.

## 9. Configuration schema (YAML primary, tfvars alternative) + validation

**Primary (DL-T1):** a single `input.yaml`, loaded via `local.cfg = yamldecode(file(var.input_file))`. Authoritative examples: `input.example.yaml` (full) and `input.minimal.yaml` (minimal). **Alternative:** an idiomatic `*.tfvars` path is documented in the README for teams that prefer native typed variables; both map to the same module inputs.

Top-level sections: `project`, `backend`, `config`, and one block per level (`network`, `identity`, `egress`, `aks`, `bastion`, `access`, `dnsResolver`). Rules:
- `project.{name, stack}`: `name` is the logical project name (`opencp-iac-tf`); `stack` is the environment name — the `init` task maps `stack` to a `terraform workspace` (runs `terraform workspace select|new`). Informational in YAML; if `stack` disagrees with the selected workspace, the pipeline warns and the selected workspace wins.
- `backend.{type, azurerm, local}`: `type` is `azurerm` or `local` only (§11). **Read by the Taskfile (via `yq`), NOT by `yamldecode`** — Terraform backend blocks cannot use variables, so `init` passes these as `-backend-config` (DL-T1). Any other type is rejected by the `init` task.
- `config.*` global — `prefix`, `location`, `subscriptionId`, `resourceGroup`, `sshPublicKeyPath`.
- `execution.*` global run controls (DL-17/DL-18): `humanInteraction` (bool, default **true**) — per-item review+approve before apply; CI sets **false** (or `-auto-approve`). `confirmDestroy` (bool, default **false**) — any delete/replace requires this true (or an interactive elevated confirm); guards against silent nukes.
- `defaults.lifecycle.{create, delete}` global lifecycle intent (DL-16): defaults `create: true`, `delete: false`. Every level (and every item) may override with its own `lifecycle` block. Resolution: item → level → `defaults`. **AMENDED AT O-01 (2026-11-10, operator-approved):** this read "(and, by design, every item)", which described an intention rather than the code until O-01 built it. Items now carry the narrower `#ItemLifecycle` (`create`/`delete` only, no `deployed`) and admit two of the four states -- see DL-16 for which, and why the other two are rejected.
- `lifecycle.deployed` (optional `bool`, default `false`) — **AMENDED AT E-2 (2026-11-08) WITH OPERATOR APPROVAL.** `create`/`delete` state INTENT; `deployed` states a **FACT**: do this level's resources exist in Azure right now. It exists because `retain` carried two opposite realities in one spelling — "the firewall is standing, stop managing it" and "I never wanted one" — and nothing in `input.yaml` carried the difference, so `aks.outboundType` had to be GUESSED from how the retain happened to be written. Resolution is **level → `defaults` → `false`** (there is no `enabled`-style sugar for it, because `enabled` is sugar for an INTENT and cannot carry a fact). Absent means NOT deployed: silence must never assert on the operator's behalf that resources exist. Consumed today by `local.egress_present` and by the retained-resources advisory; the key is uniform across levels so future consumers inherit it.
- `<level>.enabled` is **sugar for `lifecycle.create`**; an explicit `<level>.lifecycle` block wins. States: `create:true,delete:false` = **present** (default, `count = 1`); `create:false,delete:true` = **decommission** (destroy, `count = 0`); `create:false,delete:false` = **retain** (stop managing without destroying — via `terraform state rm`, driven by `task retain`). **A `removed {}` block CANNOT be used here, measured on Terraform v1.15.8 and OpenTofu v1.12.5 at O-03:** it is mutually exclusive with the `count`-driven module block this design relies on — declaring both is rejected by BOTH engines, with DIFFERENT wording -- Terraform v1.15.8: `Error: Removed module still exists ... but it is still declared in configuration`; OpenTofu v1.12.5: `Error: Removed module block still exists ... Please remove the module block`. (An earlier version of this sentence attributed Terraform's wording to both; the `for_each` rejection text IS byte-identical on both, this one is not.), because `removed {}` describes a config-EDIT workflow (you delete the block) and cannot be driven from `input.yaml`. `removed {}` also rejects `for_each`, so a per-ITEM retain would need one hand-written static block per item address. This clause previously offered `removed {}` first and `terraform state rm` as an alternative; the order is now reversed because only the second works; `create:true,delete:true` = **CONFLICT** (rejected).
- Level sections (`network`/`identity`/`egress`/`aks`/`bastion`/`access`/`dnsResolver`), plus `execution`, `defaults.lifecycle`, and per-level `lifecycle`, are defined by this schema — see `input.example.yaml` for the annotated full set.
- `aks.outboundType` is **AUTHORABLE AND CROSS-CHECKED — AMENDED AT E-1 (2026-11-09) WITH OPERATOR APPROVAL.** This bullet read "**derived, not authored**: `loadBalancer` when `egress.enabled: false`, forced to `userDefinedRouting` when `egress.enabled: true` (see validation)" from the original PRD until E-1, and that single decision was the root cause of four failed rounds of O-03: the code INFERRED the value from the egress intent, and each round's inference was wrong on a spelling the previous round had not tried (round 7b enumerated 240 configs and measured 22 wrong, 18 of them silently accepted, one being `input.example.yaml` itself — re-derive from `tests/enumerate_egress_spellings.py`'s output, never from this sentence). E-2 replaced the guess with a LOOKUP of the stated `lifecycle.deployed` fact; E-1 goes the rest of the way and lets the operator state the value directly. **Resolution: the WIRED value is always the derivation** (`userDefinedRouting` iff the egress firewall will exist after this apply — being created, or retained with `lifecycle.deployed: true` — else `loadBalancer`); **an authored value is a CROSS-CHECK against it, never an override.** Write it and it must AGREE or the plan is rejected, so an accepted authored value never changes the outcome — what authoring buys is a plan-time failure when the operator's belief and the config's implication disagree. An override was considered and REJECTED: `egress` associates a 0.0.0.0/0 route table to the node subnets, so an operator who forced `loadBalancer` past a standing firewall would get a cluster with no working outbound path, and since the attribute is create-time the only remedy is replacing the cluster. The worst case of a cross-check is a rejected typo; the worst case of an override is a replaced production cluster. (This clause said "an authored `aks.outboundType` WINS" when it was first written on 2026-11-09, before the implementation measured what the six-case matrix actually does: because the matrix rejects every disagreement, "wins" describes a case that cannot occur.) An authored value is ACCEPTED or REJECTED against the resolved egress intent per six cases: firewall-will-exist + `userDefinedRouting` → ok, + `loadBalancer` → reject (a firewall built or standing but unused), + absent → derive `userDefinedRouting`; no-firewall + `loadBalancer` → ok, + absent → derive `loadBalancer`, + `userDefinedRouting` → reject (nothing to route through). Rejection is the point: `outbound_type` is **create-time** (DL-6), so a wrong value proposes REPLACING a live cluster, and a hard failure at plan time is strictly better than a silent one at apply time.

**Validation** is split across HCL mechanisms because HCL is less expressive than Python here (DL-T3):
- **`variable validation`** (single-variable, expressible): `var.input_file` exists/readable; `backend.type ∈ {azurerm, local}` (also enforced by the init task).
- **`precondition` gates (HARD-fail the plan)** in a `terraform_data.validation` resource (or per-module `lifecycle.precondition`) — used for cross-field rules that must block:
  - **Presence** of required keys per enabled level.
  - **Subnet CIDRs** parse, sit inside a `vnet.addressPrefixes` entry, and don't overlap (pairwise; expressed with `cidrhost`/`cidrnetmask` helpers or a computed local — see R-7).
  - **Cluster CIDRs (AKS-critical)**: `aks.podCidr` and `aks.serviceCidr` parse, don't overlap each other or any `vnet.addressPrefixes` entry; `aks.dnsServiceIp` ∈ `aks.serviceCidr`.
  - **Reserved names** `AzureFirewallSubnet`/`AzureBastionSubnet` present verbatim when consumed (DL-1).
  - **Cross-references**: `aks.nodeSubnet`/`apiServerSubnet` exist in `network.subnets`.
  - **Cross-level enablement**: `aks.useUserAssignedIdentity` ⇒ `identity.enabled`; `aks.enabled` ⇒ `network.enabled` + `identity.enabled`; `access.enabled` ⇒ `aks.enabled`; `bastion.enabled` ⇒ `network.enabled`; `egress.enabled` ⇒ `network.enabled`; `dnsResolver.enabled` ⇒ `network.enabled` and its inbound subnet exists.
  - **Egress/outbound coherence**: validate an authored `aks.outboundType` against the RESOLVED egress intent per the six-case matrix in this section's `aks.outboundType` bullet (E-1) — rejecting `userDefinedRouting` when no firewall will exist after this apply, and `loadBalancer` when one will. This bullet read "reject authored `aks.outboundType = \"userDefinedRouting\"` while `egress.enabled = false`" before E-1; that is one case of the six, and it tested the RAW `enabled` flag rather than the resolved intent.
  - **SSH**: `config.sshPublicKeyPath` resolves to a readable public key.
  - **Lifecycle conflict**: reject any resolved `lifecycle` with `create = true` AND `delete = true` (DL-16).
  - **Destroy guard in CI**: when `execution.humanInteraction = false`, the `up` task must fail if the plan contains any delete/replace unless `execution.confirmDestroy = true` (DL-18). (Enforced by the `approve` wrapper reading `terraform show -json`, since HCL can't inspect the plan itself.)
  - **Decommission dependents**: reject `delete = true` on a level still referenced by an enabled level (decommission dependents first).
- **`check` blocks (ADVISORY only — do NOT block apply)** for soft warnings (e.g. apiserver subnet smaller than a recommended size, kubernetesVersion nearing EOL, **any resource resolved to `retain`** so orphans are surfaced). Because `check` never fails a run, nothing security- or correctness-critical relies on it (DL-T3).
- **Remaining semantic checks** that are awkward in HCL are asserted in `terraform test` against negative fixtures (§14).

## 10. UX requirements (parity with the Bash tool)

- **U1 — Plan-level gate:** `terraform plan` shows the whole plan; `terraform apply` requires interactive approval (default). CI uses `-auto-approve` behind an explicit pipeline gate. This is the coarse gate; **U6 adds an optional finer per-item gate.**
- **U6 — Per-item human-in-loop (DL-17):** when `execution.humanInteraction: true` (default), the `up` task first runs `terraform plan -out=tfplan`, converts it with `terraform show -json tfplan`, and `scripts/approve.sh` (jq) walks `resource_changes[]` — each row showing the **action** (create / update / replace = `["delete","create"]` / delete), address, and key diffs — prompting per item: `y` / `n` / `a` (all) / `q` (quit). Default on rejection is **abort** (apply stays atomic via the saved `tfplan`); an advanced `--partial` mode applies only approved addresses via `terraform apply -target=...` (with the U5 targeting caveat). Data-driven from the plan JSON, so new resource types need no wrapper change (extensible).
- **U7 — CI skip:** `execution.humanInteraction: false` (or `-auto-approve`) skips per-item prompts and applies the saved `tfplan` non-interactively. Local default true, CI default false.
- **U8 — Destroy safety (DL-18):** any delete/replace requires `execution.confirmDestroy: true` **or** an interactive elevated confirmation (re-type the address). With `humanInteraction: false` and `confirmDestroy: false`, a plan containing destroys **fails fast** instead of nuking silently.
- **U2 — Idempotency:** native (Terraform state); re-runs apply only diffs.
- **U3 — JSON + table reporting:** after apply, `terraform output -json` is piped to a `report` script (jq-based; a small Python formatter is acceptable) that prints **JSON first, then a table** — same convention as the prior Bash tool. The formatter is unit-tested against golden sample output.
- **U4 — Dependency preflight:** a `preflight` task verifies `terraform` (or `tofu`), `az` (logged in, subscription set), `jq`/`yq`, and provider init; prints an install/status report (JSON + table). Missing tools fail fast with guidance.
- **U5 — Optional per-feature bring-up:** `up:<level>` tasks using `terraform apply -target=module.<level>` with `deps:` ordering, for incremental/surgical bring-up — documented with the caveat that steady-state applies the full graph (targeted applies are for bring-up/repair, and Terraform prints a "resources were targeted" warning by design).

## 11. Backend & state management

- **B1 — azurerm/Azure Blob (primary):** `backend "azurerm"` with `resource_group_name`, `storage_account_name`, `container_name`, `key`. **Native state locking via blob lease** (no extra infra — unlike AWS S3+DynamoDB); encryption at rest from the storage account. Same for local and CI.
- **B2 — local (fallback):** `backend "local"` with `path`; zero infra.
- **B3 — Selection:** `backend.type` in YAML → the `init` task builds `-backend-config` args (from `yq`) and runs `terraform init -backend-config=...`. **Backend blocks cannot read variables**, so this indirection is mandatory (DL-T1); a `backend.hcl.example` documents the shape.
- **B4 — NO `pg` backend (NG1):** Terraform *does* offer a Postgres backend, but it is deliberately excluded — self-managed Blob + local only, single-writer; the `init` task rejects any `backend.type` other than `azurerm`/`local` with a clear error (DL-T2).
- **B5 — Single-writer model (DL-11):** one human, serialized runs; blob-lease locking still guards against accidental overlap.
- Secrets: mark sensitive variables/outputs `sensitive`; never commit `*.tfstate` or `*.tfvars` with secrets; state lives in the Blob backend, not git. Reference Key Vault via `data` sources rather than hardcoding secret values.

## 12. Decision log (authoritative conclusions)

Cross-cutting decisions (stable across the project):

| ID | Decision |
|---|---|
| DL-1 | Naming: `opencp-dev-` prefix on all resources EXCEPT Azure-reserved subnet names and DNS domain names. Names in `input.yaml` are authoritative and already carry the prefix; the naming helper **validates** the prefix is present — it does NOT blindly prepend (would double-prefix). |
| DL-2 | DNS: Azure **system-managed** private DNS for the API (`private_dns_zone_id = "System"`). Workload zone `dev.<your-domain-name>.opencp.internal` is separate, not created here. |
| DL-3 | Address space: original `10.68.18.0/24` full; add `10.68.19.0/24` for the API-server delegated subnet + management subnet. |
| DL-4 | Identity: **user-assigned** (UAMI) control-plane + kubelet (secretless); Network Contributor on the VNet effective **before** cluster create. System-assigned rejected. |
| DL-5 | API access model: **API Server VNet Integration** using a subnet delegated to `Microsoft.ContainerService/managedClusters`. |
| DL-6 | Egress: optional Azure Firewall + UDR; `outbound_type = "userDefinedRouting"` is **create-time** — set at cluster creation when egress is enabled; changing it later replaces the cluster. |
| DL-7 | Access path: **Azure Bastion native tunneling** (no jumpbox). Entra Private Access / GSA deferred. Never place a VM in `AzureBastionSubnet`. |
| DL-8 | Zero-trust enforcement is identity-layer: AKS Entra integration + Azure RBAC for Kubernetes + Conditional Access (compliant device, scoped to group). CA automated but **disabled by default** and **report-only**. |
| DL-9 | Remote DNS: DNS Private Resolver inbound endpoint is **optional**, only for off-VNet clients; reserved inbound subnet already exists. |
| DL-12 | Orchestration: **Taskfile.dev**, dependency-ordered, identical local & CI. |
| DL-13 | Preserve operator UX: plan→confirm gate, native idempotency, JSON+table reports, dependency preflight. |
| DL-14 | NSGs are **not** a gating prerequisite; optional defense-in-depth, not built here. |
| DL-16 | **Lifecycle is intent-driven** per scope via `lifecycle.{create, delete}` (default `create:true, delete:false`). States: present / decommission(destroy) / retain(keep, unmanaged) / conflict(rejected). `enabled` is sugar for `lifecycle.create`. Set in `defaults.lifecycle`, overridable per level and (by design) per item — same schema fragment reused at any scope, so future resources inherit it for free. **AMENDED AT E-2 (2026-11-08, operator-approved): the same fragment also carries `deployed` (optional `bool`, default `false`), which is a FACT rather than an intent — whether the level's resources exist in Azure right now. Intent alone could not distinguish a retained-and-standing level from one that never existed, and `aks.outboundType` is create-time, so guessing it proposes replacing a live cluster. Resolution for `deployed` is level → `defaults` → `false`, with no `enabled` sugar.** **AMENDED AT O-01 (2026-11-10, operator-approved): ITEM scope uses a NARROWER FRAGMENT AND ADMITS TWO OF THE FOUR STATES.** The clause above -- "same schema fragment reused at any scope, so future resources inherit it for free" -- is true of every LEVEL and was FALSE of items as soon as items were built, which is why it is corrected here rather than explained in a code comment. `inputs/schema.cue` gives the three item types (`#Subnet`, `#RoleAssignment`, `#AksRbacRoleAssignment`) a separate `#ItemLifecycle` carrying `create` and `delete` only: `deployed` is a LEVEL-scope FACT that nothing reads per item, and accepting a key the code ignores is precisely the E-1 defect, so `cue vet` refuses it at lint rather than the plan refusing it later. Of the four states, items admit **present** and **decommission**; **retain** and **conflict** are computed and NAMED by the resolver and then REJECTED by a precondition that names the offending item. Retain is refused because every surface that makes it safe -- `task retain`, the RETAINED RESOURCES report section, the plan-time advisory -- is LEVEL-addressed, so an item retain would be a destroy with nothing warning about it. RESOLUTION ITSELF IS UNCHANGED AND COMPLETE: all four intents are computed, `item -> level -> defaults`, which is why O-01 closes on "correct resolution + precedence". Item-ADDRESSED retain is the item-scope analogue of O-03 and O-07 and belongs to its own row. |
| DL-17 | **Per-item human-in-loop.** With `execution.humanInteraction:true` (default) the operator reviews+approves EACH planned change before apply; `false` (CI) applies the full approved plan non-interactively. Driven from `terraform show -json`, so resource-agnostic and extensible. |
| DL-18 | **Destroy safety.** Any delete/replace requires `execution.confirmDestroy:true` or an interactive elevated confirm; CI (`humanInteraction:false`) cannot destroy unless `confirmDestroy:true`. |

Terraform-track decisions:

| ID | Decision |
|---|---|
| DL-10 | IaC tool: **Terraform (HCL)**, OpenTofu-compatible where practical. |
| DL-11 | State backend: self-managed **azurerm/Azure Blob** (primary) + **local** (fallback). Single-writer; blob-lease locking. |
| DL-15 | Testing, finalized toolchain: native **`terraform test`** + `mock_provider` (unit/plan) + **Terratest** (integration) + `fmt`/`validate`/`tflint`; **OPA/Rego** policy-as-code over `terraform show -json`; **CUE** (`cue vet`) + **yamllint** to validate `input.yaml`. |
| DL-T1 | Input: **`input.yaml` via `yamldecode`** primary; `*.tfvars` alternative documented. Backend config is the exception — supplied via `-backend-config` (HCL backends can't use variables), driven from the YAML by the Taskfile. |
| DL-T2 | Explicitly exclude the Terraform **`pg` backend** (and all non-azurerm/local backends) — self-managed Blob + local only. |
| DL-T3 | Validation: **`precondition` gates hard-fail**, **`check` blocks are advisory only**; semantics that HCL can't cleanly express move into `terraform test`. |
| DL-T4 | **`azapi`** provider is the escape hatch for preview/GA-gap resources/attributes not covered by `azurerm` at the pinned version. |
| DL-T5 | Conditional level instantiation via module **`count = enabled ? 1 : 0`** (not `for_each`), keeping addresses stable for clean diffs. |
| DL-T6 | Keep code **OpenTofu-compatible** where practical (no Terraform-Cloud-only features on the critical path); licensing matters for a fully-open deliverable. |

## 13. Orchestration (Taskfile pipeline)

`Taskfile.yml` provides the developer/CI pipeline; the same commands run locally and in CI.

```mermaid
flowchart TD
    PF["preflight<br/>(terraform/tofu, az login, jq/yq)"]
    BI["init<br/>(terraform init -backend-config from YAML)"]
    VL["validate<br/>(terraform fmt -check + validate)"]
    TU["test<br/>(terraform test mock_provider)"]
    TT["test:integration<br/>(terratest — gated)"]
    PV["plan<br/>(terraform plan -out=tfplan)"]
    AP["approve<br/>(per-item gate — U6; skipped if humanInteraction:false)"]
    UP["up<br/>(terraform apply tfplan)"]
    OUT["output<br/>(terraform output -json -> report)"]

    PF --> BI --> VL --> TU --> TT --> PV --> AP --> UP --> OUT

    classDef normal fill:#8B5A2B,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    classDef pivot fill:#CC5500,stroke:#4A2F17,color:#FFFFFF,stroke-width:2px;
    class PF,BI,VL,TU,TT,PV,OUT normal; class AP,UP pivot;
```

Required tasks (minimum): `preflight`, `install` (providers + Go deps for terratest), `init`, `backend:bootstrap` (create the state storage account), `lint` (**yamllint** + **`cue vet`** on `input.yaml`), `validate` (`fmt` + `validate` + `tflint`), `test` (native), `test:integration` (terratest), `plan`, `policy` (**OPA/Rego** over `terraform show -json`), `approve` (U6 per-item gate; no-op when `humanInteraction:false`), `up`, `output`, `refresh`, `destroy` (whole state), `decommission` (apply the `lifecycle.delete:true` set with the U8 guard), and optional `up:<level>` targets (U5). The `up` task routes through `approve` when `execution.humanInteraction:true`, else applies the saved plan with `-auto-approve`. CI job = `task preflight init lint validate test plan policy` on PR; `task up output` on protected branch behind approval. Taskfile must be OS-agnostic.

## 14. Testing strategy (native `terraform test` + Terratest)

- **T1 — Native unit/plan tests (`tests/*.tftest.hcl`, `command = plan`)** with **`mock_provider "azurerm"/"azuread"/"azapi"`** (Terraform ≥ 1.7): per module, assert the intended resources/attributes without touching Azure — e.g. subnet `delegation` only on delegated subnets; cluster `private_cluster_enabled = true`, `private_dns_zone_id = "System"`, VNet integration set when `apiServerSubnet` present, UAMI wired, `linux_profile.ssh_key` present; CA policy created only when enabled and in report-only state.
- **T2 — Negative-fixture validation tests:** `run` blocks that pass the `bad-*.yaml` datasets and assert the expected `precondition`/`variable validation` error (`expect_failures`).
- **T3 — Terratest integration layer (`tests/terratest/*.go`):** `terraform.InitAndPlan` (and, behind an explicit opt-in, `InitAndApply` against a scratch subscription) asserting outputs and real provider behavior for the fiddly bits (kubelet identity wiring, VNet integration). Heavier/slower; gated in CI.
- **T4 — Static gates:** `terraform fmt -check`, `terraform validate`, `tflint`.
- **T5 — Policy-as-code (OPA / Rego):** `policy/*.rego` evaluated against `terraform show -json` (via `opa eval`/`conftest`) — asserts guardrails on the *plan* (cluster is private, `private_dns_zone_id = "System"`, CA report-only, `outbound_type` coherent with egress, no unexpected deletes). Run in the `policy` task; unit-tested with `opa test`. (Especially valuable here since HCL's own validation is limited — R-7.)
- **T6 — Config schema + YAML lint (CUE + yamllint):** a **CUE** schema (`inputs/schema.cue`) validates `input.yaml` structure/types/required keys via `cue vet` (a fast declarative gate ahead of the `precondition` semantic checks); **yamllint** enforces YAML style/syntax. Both run in the `lint` task.
- **T7 — Test datasets (`tests/data/`):** `valid.yaml` (= example), `minimal.yaml`, negatives `bad-cidr-overlap.yaml`, `bad-podcidr-overlap.yaml`, `bad-missing-identity.yaml`, `bad-reserved-renamed.yaml`, `bad-backend-pg.yaml`, `bad-outboundtype.yaml`, `bad-cross-level.yaml`, `bad-lifecycle-conflict.yaml`.
- **T8 — Coverage/DoD:** every module has ≥1 native test; every negative dataset asserts a clear failure; the `report` formatter asserted valid JSON + table; Rego policies have `opa test` cases; the CUE schema rejects a malformed fixture.
- **T9 — CI gate:** `task lint policy test` (native) must pass before `plan`/`up`; `test:integration` gated separately.

> Note: `mock_provider` needs Terraform ≥ 1.7 (or the OpenTofu equivalent). Terratest apply-based tests require real Azure credentials and a scratch subscription — keep them out of the fast PR path.

## 15. Non-functional requirements

- NFR-1 Idempotent & drift-aware (Terraform state + plan).
- NFR-2 Cross-platform: Linux/macOS/WSL/Git Bash + any CI (Taskfile; no PowerShell target).
- NFR-3 Deterministic resource names (from `input.yaml`); stable module addresses (`count` index 0) for clean diffs.
- NFR-4 Least-privilege identities (UAMIs; scoped role assignments).
- NFR-5 No secrets in git; state in the configured backend; `sensitive` on secret vars/outputs.
- NFR-6 Reproducible: pinned provider versions in `versions.tf` + committed `.terraform.lock.hcl`.
- NFR-7 Readable operator output: JSON + aligned table, same convention as the other tracks.
- NFR-8 OpenTofu-compatible where practical (DL-T6).

## 16. Prerequisites & assumptions

- `terraform` ≥ 1.7 (or OpenTofu equivalent) installed; `az` CLI logged in with the target subscription set; `jq` + `yq` for the Taskfile.
- Providers pinned in `versions.tf`; `.terraform.lock.hcl` committed. Go toolchain only if running Terratest.
- The operator principal has rights to create the resources and role assignments (Owner or a tailored role incl. `Microsoft.Authorization/roleAssignments/write`), and for CA the `azuread` principal has Graph `Policy.ReadWrite.ConditionalAccess` + `Policy.Read.All`.
- **Subscription wiring:** `config.subscriptionId` reaches the `azurerm` provider via `ARM_SUBSCRIPTION_ID` (env, exported by `preflight`) or the provider `subscription_id` argument; set before any `plan`.
- **Node SSH key:** `config.sshPublicKeyPath` points to an existing public key (generated out-of-band); feeds `linux_profile` (DL-7).
- **Azure Monitor metrics:** when `addons.azureMonitorMetrics: true`, managed Prometheus needs an Azure Monitor Workspace (+ DCR); reference an existing one or provision it (not in the current §8.4 mapping — resolve before enabling).
- **Backend bootstrap:** the azurerm backend's storage account + container must exist before `terraform init`; bootstrap with the `local` backend first or the `backend:bootstrap` task (`az storage account create`) — chicken-and-egg to document (R-6).

## 17. Risks, caveats & open items

- **R-1 (Preview feature):** `az aks bastion` direct-to-API tunneling is Preview; access path is operational, not provisioned by this IaC.
- **R-2 (Preview/limits):** API Server VNet Integration has SKU/region limits; validate westus2 capacity.
- **R-3 (Provider drift):** exact `azurerm`/`azuread`/`azapi` resource + attribute names shift across versions (e.g. `network_data_plane`, `api_server_access_profile` VNet-integration shape, AAD RBAC block). Verify every §8 mapping against the pinned versions; use `azapi` where `azurerm` lags (DL-T4).
- **R-4 (CA lockout):** Conditional Access is tenant-wide; keep report-only until validated; maintain break-glass accounts; verify `targetAppId`.
- **R-5 (Kubelet identity + role-assignment ordering):** kubelet identity wiring and the Network-Contributor-before-create ordering are the classic Terraform-on-AKS failures; use explicit `depends_on` and cover with tests.
- **R-6 (Backend bootstrap):** the azurerm backend's storage account is itself infra; document/bootstrap it.
- **R-7 (HCL validation limits):** pairwise CIDR-overlap and some cross-field checks are awkward in pure HCL; where a `precondition` can't cleanly express it, assert it in `terraform test` and document the gap. The destroy-guard and per-item approval (U6/U8) likewise cannot live in HCL — they run in the `approve` wrapper over `terraform show -json`.
- **R-8 (Retain orphans resources):** `lifecycle` `create:false,delete:false` = **retain** removes the resource from state (via `terraform state rm` (`task retain`) -- NOT `removed {}`, which is mutually exclusive with a count-driven module block; see DL-16) but leaves it live in Azure — it then costs money and drifts silently. Surface retained resources via a `check` block and in the run report.
- **R-9 (Per-item partial apply):** U6 `--partial` uses `terraform apply -target`, which Terraform flags as exceptional (prints a targeting warning); default to review-all-then-apply the saved `tfplan` atomically, and log when targeting is used.
- **Open items:** O-1 secrets handling (env vars vs Key Vault data sources) — **blocks CI `up`**; O-2 pin exact `kubernetes_version` vs channel; O-3 CI platform specifics; O-4 Terraform vs OpenTofu final call (licensing/adoption).

## 18. Milestones & acceptance criteria

**Milestones:** M0 scaffold+locals+backend+validation; M1 network+identity; M2 aks(+egress); M3 bastion+access+remote-dns; M4 orchestration+CI+hardening.

**Acceptance criteria (Definition of Done):**
- AC-1 `task test` green (native `terraform test` mock_provider) on all datasets; `test:integration` documented/runnable.
- AC-2 `task plan` on `input.example.yaml` produces a plan with exactly the resources in §7 for the enabled levels; disabled levels produce none.
- AC-3 Setting a level's `enabled: true` (or `lifecycle.create: true`) adds exactly its resources; **`enabled: false` is the RETAIN intent** — but retention is a TWO-STEP and the order matters. MEASURED at O-03: `enabled: false` (or `lifecycle.create: false`) yields `count = 0`, and `count = 0` PLANS A DESTROY — byte-identically to the pre-O-03 code that dispatched on `enabled`. Run **`task retain` FIRST** (`terraform state rm`, nothing destroyed in Azure); the level is then absent from state and the following `task plan` has nothing to destroy. Only `lifecycle.delete: true` destroys deliberately (DL-16). This clause previously read as though the plan retained by itself; it does not, and `end-user-guide.md` §9 carries the procedure. Toggling `egress` on changes `outbound_type`; because it is create-time (DL-6), Terraform **replaces** the cluster (expected, not a no-op) — validate on a throwaway workspace.
- AC-4 `task up` then re-run `task up` shows a **no-change** plan (idempotency/drift-clean).
- AC-8 **Lifecycle:** `lifecycle.create:true+delete:true` is rejected by a `precondition`; `create:false,delete:true` decommissions exactly that scope; `create:false,delete:false` retains (live in Azure, absent from the plan) and is surfaced by a `check` + the report. **CLARIFIED AT E-2 (2026-11-08, operator-approved), after an attempt to narrow it was caught in review:** the `check` fires on the UNION of retains that author an explicit `lifecycle` block and retains that state `deployed: true`. `deployed` escalates the WORDING (stated-deployed is the severe case — resources that exist keep billing once state-removed); it does **not** gate whether the advisory fires. Scoping the check to stated-deployed retains alone was measured as a net narrowing — 14 committed fixtures lost the warning — and is rejected: an operator who has not yet adopted `deployed` must keep the warning.
- AC-9 **Approval:** with `execution.humanInteraction:true`, `task up` prompts per planned action (create/update/replace/delete) and aborts on rejection; with `false` it applies the saved `tfplan` non-interactively; a destroy is blocked unless `execution.confirmDestroy:true` (DL-18).
- AC-10 **End-user guide:** `end-user-guide.md` exists at the project root and covers prerequisites, quickstart (zero→cluster), configuring `input.yaml`, backend bootstrap, the task pipeline, per-item approval + CI mode, lifecycle/decommission, connecting via Bastion, reports, and troubleshooting.
- AC-5 `task output` prints the run report as JSON then table.
- AC-6 Backend switch `azurerm`↔`local` works via `backend.type` + `init`; `pg`/others rejected with a clear error.
- AC-7 Every negative dataset fails validation clearly (via `precondition`/variable validation, asserted in `terraform test`).

## 19. Appendix

### 19.1 Repository layout

> **Target directory (for code generation):** put **all** generated code in `cloud/azure/terraform-based-code/`. That folder **is** the project root shown below as `opencp-iac-tf/` — i.e. create `terraform-based-code/versions.tf`, `terraform-based-code/modules/`, `terraform-based-code/inputs/`, etc. The planning docs in `cloud/azure/prd-and-tracker-files/terraform/` (this PRD, the Tracker, and the two `input.*.yaml`) are **read-only references** — never write code there. Copy `input.example.yaml` / `input.minimal.yaml` into `terraform-based-code/inputs/` as the working inputs.

Four clearly separated buckets: **`inputs/`** (input files), **`scripts/`** (operational helpers), the root `*.tf` + **`modules/`** (IaC code), and **`tests/`** (test cases).
```
opencp-iac-tf/
  versions.tf                      # terraform >=1.7 + required_providers (azurerm, azuread, azapi) pinned
  providers.tf                     # provider "azurerm"/"azuread"/"azapi" config (features {}, subscription)
  backend.tf                       # backend "azurerm" {} — partial; filled via -backend-config
  variables.tf                     # var.input_file (+ optional overrides)
  locals.tf                        # yamldecode(inputs/input.*.yaml) -> typed locals + derived (outbound_type)
  validation.tf                    # terraform_data.validation + precondition gates (incl. lifecycle conflict); advisory check {} blocks
  lifecycle.tf                     # resolve lifecycle.{create,delete} per scope (item->level->defaults) -> count inputs (DL-16);
                                   # also resolves lifecycle.deployed (the FACT key, level->defaults->false) + deployed_source (E-2)
  main.tf                          # module calls, each count = lifecycle.create ? 1 : 0
  # (no removed.tf — retain is `terraform state rm` via `task retain`; see DL-16. `removed {}` is mutually exclusive with count-driven modules, measured at O-03.)
  outputs.tf                       # aggregated outputs for the report
  naming.tf                        # prefix validation + reserved-name guards (DL-1)
  Taskfile.yml                     # orchestration pipeline (§13)
  .yamllint                        # yamllint config for input.yaml (T6)
  .pre-commit-config.yaml          # git pre-commit hooks: hygiene + yamllint + terraform_fmt/tflint + cue vet + opa check
  inputs/                          # INPUTS (single source of truth) — no code, no state
    input.example.yaml
    input.minimal.yaml
    input.example.tfvars           # documented alternative input path (DL-T1)
    backend.hcl.example            # documented -backend-config shape (read by the init task)
    schema.cue                     # CUE schema for input.yaml (`cue vet`) — structural gate (T6)
  policy/                          # POLICY-AS-CODE — OPA/Rego guardrails over `terraform show -json` (T5)
    *.rego                         # + *_test.rego (`opa test`)
  modules/                         # IaC CODE
    network/  identity/  egress/  aks/  bastion/  access/  remote_dns/
      (each: main.tf  variables.tf  outputs.tf)
  scripts/                         # CUSTOM SCRIPTS (operational helpers)
    report.sh                      # terraform output -json -> {json, table} (jq)
    approve.sh                     # terraform show -json -> per-item review + prompts (U6/U8) + destroy guard
    bootstrap_backend.sh           # create the azurerm state storage account + container (R-6)
  tests/                           # TEST CASES
    network.tftest.hcl identity.tftest.hcl egress.tftest.hcl aks.tftest.hcl
    bastion.tftest.hcl access.tftest.hcl remote_dns.tftest.hcl validation.tftest.hcl
    terratest/            # *.go integration tests (gated)
    data/                 # valid.yaml minimal.yaml bad-*.yaml
  README.md
  end-user-guide.md                # OPERATOR GUIDE — how an end-user runs the tool (Tracker N-09)
```

**`end-user-guide.md` (required deliverable, project root).** A task-oriented guide for the operator/end-user (distinct from the README overview and this PRD). It MUST cover: prerequisites & install; quickstart (zero → running private cluster); configuring `input.yaml` (the sections they actually change); backend bootstrap; the `task` pipeline (`preflight`→`init`→`validate`→`test`→`plan`→`approve`→`up`→`output`); per-item approval & CI mode (`execution.humanInteraction`, `confirmDestroy`); lifecycle usage (create / **decommission** / retain) and the `decommission` task; connecting to the private cluster (Bastion native tunneling); reading the JSON+table report; and troubleshooting the common failures. Keep it in plain English with copy-pasteable commands.
> `inputs/` holds the canonical inputs; `tests/data/` keeps its own fixtures (copies for negative cases). `backend.hcl.example` lives in `inputs/` since it is operator input, while `backend.tf` (code) stays at the root.

### 19.2 Glossary
UAMI (User-Assigned Managed Identity); Workload Identity; API Server VNet Integration; Private cluster; System-managed private DNS zone; Conditional Access; GSA / Entra Private Access (ZTNA); UDR (User-Defined Routing); Bastion native tunneling; `yamldecode`; `mock_provider`; `precondition`/`check`; `azapi`; OpenTofu.

### 19.3 References (verify at implementation time)
`hashicorp/azurerm` `azurerm_kubernetes_cluster` (private cluster, API Server VNet Integration, AAD RBAC, kubelet identity); `hashicorp/azuread` `azuread_conditional_access_policy`; `Azure/azapi`; Terraform `backend "azurerm"` (blob-lease locking); Terraform test framework + `mock_provider`; Gruntwork Terratest; AKS Entra integration + Azure RBAC for Kubernetes; Azure DNS Private Resolver. (Confirm preview/GA status and provider schemas at build time — R-3.)
