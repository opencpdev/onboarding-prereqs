# PRD — opencp-iac (openCP-dev AKS Prerequisites as Pulumi IaC)

**Status:** Draft for implementation · **Owner:** Platform Engineering (openCP) · **Target tool:** Pulumi (Python) · **Consumed by:** Claude Code CLI for development.

> This PRD is the single implementation spec. It ports the previously hand-built, YAML-driven Bash level scripts to Pulumi Python, preserving the same UX (human-in-loop, idempotency, JSON+table reporting, dependency preflight) and the same `input.yaml` configuration approach. Every requirement traces to a decision recorded in §12.
>
> _This package is self-contained. A neutral side-by-side with an alternative IaC implementation lives in [`../COMPARISON.md`](../COMPARISON.md); nothing here depends on it._

---

## Table of contents
1. Summary
2. Background & rationale (why Pulumi)
3. Goals / Non-goals
4. Scope
5. Personas & primary use case
6. Architecture overview (+ diagrams)
7. Resource dependency model (+ diagram)
8. Detailed level specifications
9. Configuration schema (YAML)
10. UX requirements (parity with the Bash tool)
11. Backend & state management
12. Decision log (authoritative conclusions)
13. Orchestration (Taskfile pipeline, +diagram)
14. Testing strategy (TDD)
15. Non-functional requirements
16. Prerequisites & assumptions
17. Risks, caveats & open items
18. Milestones & acceptance criteria
19. Appendix: repository layout, glossary, references

---

## 1. Summary

`opencp-iac` provisions the Azure prerequisites for a **private AKS cluster** used as the openCP-dev control plane, as declarative Pulumi (Python) IaC driven entirely by a single `input.yaml`. It creates, in dependency order (computed by Pulumi): networking, user-assigned identities + role assignments, optional egress (firewall + UDR), the AKS cluster (private, system-managed DNS, API Server VNet Integration, Entra + Azure RBAC, workload identity), Azure Bastion, access controls (Azure RBAC for Kubernetes + optional report-only Conditional Access), and an optional DNS Private Resolver inbound endpoint.

The end goal the infra serves: connect to the private API and worker nodes **securely and privately**, restricted to a specific Entra group from compliant devices, with no public exposure.

## 2. Background & rationale (why Pulumi)

The provisioning logic began as idempotent Bash + Azure CLI, split into per-level scripts sharing one `input.yaml`. Bash lacked real state, drift detection, and dependency graphing — it faked idempotency with per-item existence checks. The decision (DL-10) is to move to **Pulumi (Python)** for real state, `preview` (plan) previews, drift detection, and an automatically computed dependency graph, while keeping the same operator UX and YAML-driven approach. Python was chosen for its expressiveness and team fluency. Other IaC tools were evaluated before selecting Pulumi as the go-forward tool (see `../COMPARISON.md`).

## 3. Goals / Non-goals

**Goals**
- G1. Full parity of provisioned resources with the Bash level scripts.
- G2. 100% configuration-driven via one `input.yaml` (no hard-coded resource values).
- G3. Native idempotency + drift detection (Pulumi state), replacing hand-rolled existence checks.
- G4. Preserve operator UX: preview→confirm gate, JSON+table run reports, dependency preflight.
- G5. Self-managed Pulumi state backend: **Azure Blob** (primary) and **local file** (fallback).
- G6. Taskfile-driven pipeline that runs identically locally and in any CI.
- G7. TDD with a finalized toolchain: `pytest` (unit) + Pulumi mock tests + OPA/Rego policy checks + CUE & yamllint config validation, over shared test datasets.

**Non-goals**
- NG1. SQLite/PGlite state backends (not a Pulumi capability — see §11).
- NG2. Entra Private Access / GSA provisioning (deferred; not required — DL-7).
- NG3. The full openCP platform stack (ArgoCD/Crossplane/etc.) — out of scope; this is prerequisites only.
- NG4. Enforcing (non-report-only) Conditional Access by default (lockout risk — DL-8).
- NG5. Building a jumpbox VM (not needed with Bastion native tunneling — DL-7).

## 4. Scope

**In scope (levels):** network, identity, egress (optional), aks, bastion, access, remote-dns (optional).
**Out of scope:** cluster workloads/add-on apps beyond the AKS-native monitoring add-ons; multi-region; multi-subscription; the platform stack.

## 5. Personas & primary use case

- **Onboarding/Platform Engineer (single operator).** Runs the pipeline locally or via CI to stand up (and later maintain) one environment. Per DL-11/DL-13, a single human performs onboarding and maintenance, serially — no concurrent writers.
- **Primary use case:** `task up` (with preview→confirm) brings the environment from zero to a reachable private cluster; later `task up` runs apply diffs (updates/upgrades) idempotently.

## 6. Architecture overview

Layered Python package. The Pulumi program reads config, selects a backend, and instantiates only the **enabled** levels; Pulumi computes the resource dependency graph automatically from resource references.

```mermaid
graph TD
    YAML["input.yaml<br/>(single source of truth)"]
    CFG["opencp/config.py<br/>YAML -> typed config + validation"]
    BK["opencp/backend.py<br/>azblob:// | file:// selection"]
    MAIN["__main__.py<br/>entry: dispatch enabled levels"]
    subgraph LV["opencp/levels/*"]
      NET["network.py"]; IDN["identity.py"]; EG["egress.py"]
      AKS["aks.py"]; BAS["bastion.py"]; ACC["access.py"]; DNS["remote_dns.py"]
    end
    REP["opencp/report.py<br/>pulumi outputs (json) -> json + table"]
    AZ["Providers:<br/>pulumi_azure_native + pulumi_azuread"]

    YAML --> CFG --> MAIN
    BK --> MAIN
    MAIN --> NET & IDN & EG & AKS & BAS & ACC & DNS
    NET & IDN & EG & AKS & BAS & ACC & DNS --> AZ
    MAIN --> REP

    classDef normal fill:#8B5A2B,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    classDef pivot fill:#CC5500,stroke:#4A2F17,color:#FFFFFF,stroke-width:2px;
    class YAML,CFG,BK,LV,NET,IDN,EG,AKS,BAS,ACC,DNS,REP,AZ normal;
    class MAIN pivot;
```

**Key design shift from Bash:** in Bash we ordered levels by hand and faked idempotency. In Pulumi, **resource ordering is automatic** (derived from references, e.g. a Subnet references its VNet, the cluster references the node subnet id and the UAMI ids), and idempotency/drift is the engine's job. "Levels" become logical modules + `enabled` flags, not manually sequenced deploys.

## 7. Resource dependency model

The graph Pulumi computes (and which the code must express through references, not manual ordering):

```mermaid
graph TD
    RG["ResourceGroup"]
    VNET["VirtualNetwork"]
    SUBS["Subnets (x N)<br/>incl. delegated apiserver + resolver subnets"]
    CPU["UAMI: control-plane"]
    KUB["UAMI: kubelet"]
    RA["RoleAssignment:<br/>Network Contributor on VNet"]
    FW["(opt) AzureFirewall + PublicIP"]
    RT["(opt) RouteTable + Route"]
    AKS["ManagedCluster (AKS)"]
    BAS["BastionHost + PublicIP"]
    RBAC["RoleAssignment:<br/>AKS RBAC (group -> cluster)"]
    CA["(opt) ConditionalAccessPolicy"]
    DNSR["(opt) DnsResolver + InboundEndpoint"]

    RG --> VNET --> SUBS
    RG --> CPU & KUB
    CPU --> RA
    VNET --> RA
    VNET --> FW --> RT
    SUBS --> AKS
    CPU --> AKS
    KUB --> AKS
    RA --> AKS
    RT -. outbound-type=UDR .-> AKS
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
- The cluster **must** reference the control-plane + kubelet UAMI ids and the node/API subnet ids → guarantees identity + subnets exist first (mirrors the hard prereq in DL-4/DL-5).
- The Network Contributor role assignment references the UAMI principal id and the VNet id.
- When egress is enabled, the route table is associated on the node subnets and the cluster's `outboundType` is set to `userDefinedRouting` (create-time — DL-6).
- Bastion depends only on the VNet/subnet (independent of AKS — DL-7).
- The DNS resolver inbound endpoint references the reserved inbound subnet (DL-9).

## 8. Detailed level specifications

For each level: the config it reads, the Pulumi resources to create, references (dependencies), and notes. **Resource class names below are the intended `pulumi_azure_native` / `pulumi_azuread` types; pin the provider version and verify exact import paths and property names against that version (§17, R-3).**

### 8.1 network (`levels/network.py`)
- Reads: `config`, `network`.
- Resources: `resources.ResourceGroup`; `network.VirtualNetwork` (address prefixes from `network.vnet.addressPrefixes`); one `network.Subnet` per `network.subnets[]` (with `delegations` when `delegation` set). **Do not** declare subnets inline on the VirtualNetwork and also as separate `Subnet` resources — pick separate `Subnet` resources (avoids the known ARM/Pulumi inline-vs-child subnet conflict).
- Exports (outputs): rg name, vnet id/name, map of subnet name → subnet id.
- Notes: reserved names `AzureFirewallSubnet`/`AzureBastionSubnet` passed through verbatim. The `...-resolver-outbound` subnet is reserved and delegated but **not provisioned** by any level (only the inbound endpoint is built — §8.7); keep it only if you later add a DNS outbound endpoint, otherwise it is dead address space.

### 8.2 identity (`levels/identity.py`)
- Reads: `config`, `identity`, references vnet id from network.
- Resources: two `managedidentity.UserAssignedIdentity` (control-plane, kubelet); per `identity.roleAssignments[]` a `authorization.RoleAssignment` (roleDefinition resolved by role name → role definition id; `principalId` = UAMI principalId; `principalType=ServicePrincipal`; `scope` keyword `vnet` → vnet id). Use a deterministic `name` (GUID) to keep assignments idempotent.
- Exports: cp UAMI {id, principalId, clientId}, kubelet UAMI {id, principalId, clientId}.
- Notes: user-assigned identities are mandatory (secretless design, DL-4); this level MUST be enabled when `aks.useUserAssignedIdentity: true`.

### 8.3 egress — optional (`levels/egress.py`)
- Reads: `config`, `egress`, references vnet + node subnets.
- Guard: no-op unless `egress.enabled`.
- Resources: `network.PublicIPAddress` (Standard, Static); `network.AzureFirewall` (in `AzureFirewallSubnet`); `network.RouteTable`; `network.Route` (0.0.0.0/0 → firewall private IP, `nextHopType=VirtualAppliance`); associate route table by setting `route_table` on the node `Subnet` resources listed in `egress.associateSubnets`.
- Effect on AKS: sets cluster `outboundType=userDefinedRouting` (create-time; DL-6).
- Exports: firewall private IP, route table id.

### 8.4 aks (`levels/aks.py`)
- Reads: `config`, `aks`, references identity UAMIs + node/API subnet ids + (optional) egress.
- Resource: `containerservice.ManagedCluster` with (intended properties):
  - `dnsPrefix` (required even for private), `kubernetesVersion`, `sku {name: Base, tier: Standard}`.
  - `agentPoolProfiles`: one System pool — name, `count`, `vmSize`, `availabilityZones`, `maxPods`, `vnetSubnetID`=node subnet id, `mode=System`, `type=VirtualMachineScaleSets`, `enableAutoScaling`, `minCount`, `maxCount`.
  - `networkProfile`: `networkPlugin=azure`, `networkPluginMode=overlay`, `networkDataplane=cilium`, `podCidr`, `serviceCidr`, `dnsServiceIP`, `outboundType`.
  - `apiServerAccessProfile`: `enablePrivateCluster=true`, `privateDNSZone="system"`, and when `apiServerSubnet` set: `enableVnetIntegration=true`, `subnetId`=apiserver subnet id.
  - `aadProfile`: `managed=true`, `enableAzureRBAC=true`, `adminGroupObjectIDs`.
  - `identity`: `type=UserAssigned`, `userAssignedIdentities={<cp uami id>: {}}`.
  - `identityProfile.kubeletidentity`: `{resourceId, clientId, objectId}` of the kubelet UAMI.
  - `disableLocalAccounts=true`; `oidcIssuerProfile.enabled=true`; `securityProfile.workloadIdentity.enabled=true`.
  - `addonProfiles.omsagent` when `addons.monitoring`; `azureMonitorProfile.metrics.enabled` when `addons.azureMonitorMetrics`.
  - `autoUpgradeProfile`: `upgradeChannel`, `nodeOSUpgradeChannel`.
  - `linuxProfile`: `adminUsername` + `ssh.publicKeys[0].keyData` read from `config.sshPublicKeyPath`. **Required** for the DL-7 node-SSH-over-Bastion access path — without a key there is no user/key to SSH into the node VMSS as, so that access story is unbuildable.
- Exports: cluster id, name, `privateFqdn`, oidc issuer url, node resource group.
- Notes: kubelet identity wiring has known ordering subtlety (needs the UAMI's ids) — reference the identity level outputs. System DNS zone is created/managed by AKS (DL-2); do not create a privatelink zone here. `outboundType` is **derived from egress** (§9), not authored; because it is a create-time property (DL-6), changing it on an existing cluster forces a **replacement**, not an in-place update.

### 8.5 bastion (`levels/bastion.py`)
- Reads: `config`, `bastion`, references vnet (`AzureBastionSubnet`).
- Guard: no-op unless `bastion.enabled`.
- Resources: `network.PublicIPAddress` (Standard, Static); `network.BastionHost` (`sku` Standard/Premium, `enableTunneling=true`, ipConfiguration in `AzureBastionSubnet`).
- Notes: never place a VM in `AzureBastionSubnet`; no jumpbox (DL-7). Independent of AKS.
- Exports: bastion name, id.

### 8.6 access (`levels/access.py`)
- Reads: `config`, `access`, references cluster id.
- Guard: no-op unless `access.enabled`.
- Resources: per `access.aksRbacRoleAssignments[]` a `authorization.RoleAssignment` (group object id → role → scope = cluster id). When `access.conditionalAccess.enabled`: `azuread.ConditionalAccessPolicy` (state defaults to `enabledForReportingButNotEnforced`; conditions include the group + `targetAppId`; grant control `compliantDevice`).
- Notes: CA is **disabled and report-only by default** (DL-8). `targetAppId` must be verified per tenant. GSA app segments intentionally not created (DL-7).
- Exports: RBAC assignment ids; CA policy id (if created).

### 8.7 remote-dns — optional (`levels/remote_dns.py`)
- Reads: `config`, `dnsResolver`, references vnet + inbound subnet.
- Guard: no-op unless `dnsResolver.enabled`.
- Resources: `network.DnsResolver` (linked to the vnet); `network.InboundEndpoint` (ip configuration in the reserved `...-resolver-inbound` subnet).
- Notes: only needed so off-VNet clients (VPN/GSA/remote) resolve the system private DNS zone (DL-9). **Only the inbound endpoint is built** — off-VNet resolution needs nothing else. The reserved `...-resolver-outbound` subnet is intentionally NOT provisioned here (an outbound endpoint + forwarding ruleset is for sending VNet queries *out* to on-prem DNS, which is out of scope).
- Exports: resolver id, inbound endpoint private IP.

## 9. Configuration schema (YAML)

Authoritative example: `input.example.yaml` (full) and `input.minimal.yaml` (minimal). Top-level sections: `project`, `backend`, `config`, and one block per level (`network`, `identity`, `egress`, `aks`, `bastion`, `access`, `dnsResolver`). Rules:
- `project.{name, stack}`: informational only. Pulumi's real project name comes from `Pulumi.yaml` and the active stack from `pulumi stack select`. If `project.stack` disagrees with the selected stack, `config.py` warns (does not fail) and the **selected stack wins**.
- `backend.{type, azblob, local}`: `type` is `azblob` or `local` only (§11); any other value is rejected.
- `config.*` global — includes `prefix`, `location`, `subscriptionId`, `resourceGroup`, and `sshPublicKeyPath`.
- `execution.*` global run controls (DL-17/DL-18): `humanInteraction` (bool, default **true**) — per-item review+approve before apply; CI sets **false**. `confirmDestroy` (bool, default **false**) — any delete/replace requires this true (or an interactive elevated confirm); guards against silent nukes.
- `defaults.lifecycle.{create, delete}` global lifecycle intent (DL-16): defaults `create: true`, `delete: false`. Every level (and, by design, every item) may override with its own `lifecycle` block. Resolution: item `lifecycle` → level `lifecycle` → `defaults.lifecycle`.
- `<level>.enabled` is **sugar for `lifecycle.create`** — `enabled: true` ≡ `{create: true}`, `enabled: false` ≡ `{create: false}`. An explicit `<level>.lifecycle` block wins over `enabled`. The four states: `create:true,delete:false` = **present** (default); `create:false,delete:true` = **decommission** (destroy); `create:false,delete:false` = **retain** (stop managing, do NOT destroy — via `pulumi.ResourceOptions(retain_on_delete=True)` / `pulumi state delete`); `create:true,delete:true` = **CONFLICT** (rejected).
- `network.vnet.addressPrefixes` is a list (address-space expansion). Each subnet: `name`, `addressPrefix`, optional `delegation`.
- `identity.roleAssignments[].{role, assignee, scope}` with keyword resolution (`controlPlaneUami`/`kubeletUami`; `vnet`).
- `aks.*` full cluster spec incl. `apiServerSubnet` ("" disables VNet Integration), `privateDnsZone: system`, `useUserAssignedIdentity`. `outboundType` is **derived, not authored**: `loadBalancer` when `egress.enabled: false`, forced to `userDefinedRouting` when `egress.enabled: true` (see validation).
- `access.conditionalAccess.*` optional, disabled + report-only default.
- `config.py` MUST validate:
  - **Presence** — required keys present for each *enabled* level; a missing key errors naming the exact key and level.
  - **Subnet CIDRs** — every subnet `addressPrefix` parses, sits inside one `vnet.addressPrefixes` entry, and no two subnets overlap.
  - **Cluster CIDRs (AKS-critical)** — `aks.podCidr` and `aks.serviceCidr` parse, do **not** overlap each other, and do **not** overlap any `vnet.addressPrefixes` entry; `aks.dnsServiceIp` lies **inside** `aks.serviceCidr`. (These three are the most common real-world `az aks create` failures and are not caught by the subnet check above.)
  - **Reserved names** — `AzureFirewallSubnet`/`AzureBastionSubnet` appear verbatim when a level consumes them; a rename errors (DL-1).
  - **Cross-references** — `aks.nodeSubnet` and `aks.apiServerSubnet` exist in `network.subnets`.
  - **Cross-level enablement** — `aks.useUserAssignedIdentity` ⇒ `identity.enabled`; `aks.enabled` ⇒ `network.enabled` + `identity.enabled`; `access.enabled` ⇒ `aks.enabled`; `bastion.enabled` ⇒ `network.enabled`; `egress.enabled` ⇒ `network.enabled`; `dnsResolver.enabled` ⇒ `network.enabled` and its inbound subnet exists.
  - **Egress/outbound coherence** — reject an authored `aks.outboundType: userDefinedRouting` while `egress.enabled: false` (routes through a firewall that was never built); when `egress.enabled: true`, set `outboundType=userDefinedRouting` (create-time — DL-6).
  - **SSH** — `config.sshPublicKeyPath` resolves to a readable public key (feeds `aks.linuxProfile`); without it the DL-7 node-SSH path is unreachable.
  - **Lifecycle conflict** — reject any resolved `lifecycle` where `create: true` AND `delete: true` (ambiguous intent); error names the scope (DL-16).
  - **Destroy guard in CI** — if `execution.humanInteraction: false` and the resolved plan contains any delete/replace, fail unless `execution.confirmDestroy: true` (DL-18) — CI must never destroy implicitly.
  - **Decommission dependents** — reject `delete: true` on a level while an enabled level still references it (e.g. deleting `network` while `aks` is present); guide the operator to decommission dependents first.

## 10. UX requirements (parity with the Bash tool)

- **U1 — Plan-level gate:** `pulumi preview` shows the whole plan; `pulumi up` requires interactive `yes` (default). CI uses `--yes` behind an explicit pipeline gate. This is the coarse gate; **U6 adds an optional finer per-item gate on top.**
- **U6 — Per-item human-in-loop (DL-17):** when `execution.humanInteraction: true` (default), before applying, `opencp/approval.py` parses `pulumi preview --json` into a per-item change list — each row showing the **op** (create / update / replace / delete), resource type, name, and key diffs — and prompts the operator per item: `y` (approve), `n` (reject), `a` (approve all remaining), `q` (quit). Delete/replace rows are highlighted and, per U8, need elevated confirmation. Default behaviour on any rejection is **abort the whole run** (safe, keeps apply atomic); an advanced `--partial` mode applies only approved items via `pulumi up --target` (documented with the steady-state caveat from U5). The approval walker is **data-driven from the preview JSON**, so new resource types are covered with no code change (extensibility).
- **U7 — CI skip:** `execution.humanInteraction: false` (or the `--yes` pipeline flag) skips all per-item prompts and applies the full approved plan non-interactively. Local default true, CI default false.
- **U8 — Destroy safety (DL-18):** any delete/replace requires `execution.confirmDestroy: true` **or** an interactive elevated confirmation (re-type the resource name). With `humanInteraction: false` and `confirmDestroy: false`, a plan containing destroys **fails fast** rather than nuking silently.
- **U2 — Idempotency:** native (Pulumi state); re-runs apply only diffs. No hand-written existence checks.
- **U3 — JSON + table reporting:** after apply, `pulumi stack output --json` is piped to `report.py`, which prints the run report **JSON first, then a table** (same convention as the Bash tool). `report.py` must be pure-Python and unit-tested.
- **U4 — Dependency preflight:** a `preflight` task verifies `pulumi`, `az` (logged in, subscription set), and the Python venv/deps; prints an install/status report (JSON + table). Missing tools fail fast with guidance. (Auto-install is out of scope for Pulumi; document install steps.)
- **U5 — Optional per-feature bring-up:** provide `up:<level>` tasks using `pulumi up --target <urn-selector>` with `deps:` enforcing order, for incremental/surgical bring-up and debugging — documented with the caveat that steady-state deploys the full graph (targeted applies are for initial bring-up/repair, not routine use).

## 11. Backend & state management

- **B1 — Azure Blob (primary):** `pulumi login azblob://<container>?storage_account=<account>`; encryption at rest + blob-lease locking come for free; identical for local and CI.
- **B2 — Local file (fallback):** `pulumi login file://<path>`; zero infra, works everywhere.
- **B3 — Selection:** `backend.type` in YAML → `backend.py` builds the login URL; a `task backend:init` runs `pulumi login` accordingly.
- **B4 — NO SQLite/PGlite (NG1):** Pulumi has no SQL state backend; the interface does not exist. `backend.py` MUST reject any `backend.type` other than `azblob`/`local` with a clear error.
- **B5 — Single-writer model (DL-11):** one human, serialized runs; no concurrent applies. Blob-lease locking still protects against accidental overlap.
- Secrets: use Pulumi's secret provider (passphrase or Azure KeyVault via `--secrets-provider`), never commit plaintext secrets; the state file itself lives in the backend (Blob), not in git.

## 12. Decision log (authoritative conclusions)

| ID | Decision |
|---|---|
| DL-1 | Naming: `opencp-dev-` prefix on all resources EXCEPT Azure-reserved subnet names (`AzureFirewallSubnet`, `AzureBastionSubnet`) and DNS domain names. Resource names in `input.yaml` are authoritative and already carry the prefix; `naming.py` **validates** the prefix is present and guards reserved names — it does NOT blindly prepend (which would double-prefix, e.g. `opencp-dev-opencp-dev-vnet`). |
| DL-2 | DNS: use Azure **system-managed** private DNS for the API (`--private-dns-zone system`, i.e. `privatelink.<region>.azmk8s.io`). Workload zone `dev.<your-domain-name>.opencp.internal` is a separate subdomain, not created here. |
| DL-3 | Address space: original `10.68.18.0/24` is full; add a second prefix `10.68.19.0/24` for the API-server delegated subnet + a management subnet. |
| DL-4 | Identity: **user-assigned** (UAMI) control-plane + kubelet identities (secretless); Network Contributor on the VNet assigned **before** cluster create. System-assigned is explicitly rejected. |
| DL-5 | API access model: **API Server VNet Integration** (GA) using a subnet delegated to `Microsoft.ContainerService/managedClusters`. |
| DL-6 | Egress: optional Azure Firewall + UDR; `outboundType=userDefinedRouting` is a **create-time** decision — must be set at cluster creation when egress is enabled. |
| DL-7 | Access path: **Azure Bastion native tunneling** (no jumpbox; `az aks bastion` Preview for API, Bastion SSH to node VMSS). Entra Private Access / GSA **not required** for a single cluster — deferred. Never place a VM in `AzureBastionSubnet`. |
| DL-8 | Zero-trust enforcement is identity-layer: AKS Entra integration + Azure RBAC for Kubernetes + Conditional Access (require compliant device, scope to group). CA automated but **disabled by default** and **report-only** (lockout risk). |
| DL-9 | Remote DNS: DNS Private Resolver inbound endpoint is **optional**, only for off-VNet clients to resolve the system private DNS zone; the reserved inbound subnet already exists for it. |
| DL-10 | IaC tool: **Pulumi (Python)** going forward (replacing the Bash scripts), for state, plan previews, drift detection, and expressiveness. |
| DL-11 | State backend: self-managed **Azure Blob** (primary) + **local file** (fallback). **No** SQLite/PGlite. Single-writer operating model. |
| DL-12 | Orchestration: **Taskfile.dev**, dependency-ordered pipeline, identical local & CI. |
| DL-13 | Preserve operator UX: preview→confirm gate, native idempotency, JSON+table reports, dependency preflight. |
| DL-14 | NSGs are **not** a gating prerequisite (AKS auto-manages its NSG); optional defense-in-depth, not built here. |
| DL-15 | TDD, finalized toolchain: **pytest** (unit) + **Pulumi mock tests** (`pulumi.runtime.set_mocks`); **OPA/Rego** policy-as-code over `pulumi preview --json`; **CUE** (`cue vet`) + **yamllint** to validate `input.yaml`. (Pulumi endorses any standard general-purpose-language test framework — Python ⇒ pytest.) |
| DL-16 | **Lifecycle is intent-driven** per scope via `lifecycle.{create, delete}` (default `create:true, delete:false`). States: present / decommission(destroy) / retain(keep, unmanaged) / conflict(rejected). `enabled` is sugar for `lifecycle.create`. Set globally in `defaults.lifecycle`, overridable per level and (by design) per item — the same schema fragment reused at any scope, so future resources inherit it for free. |
| DL-17 | **Per-item human-in-loop.** With `execution.humanInteraction:true` (default) the operator reviews+approves EACH planned change (create/update/replace/delete) before apply; `false` (CI) applies the full approved plan non-interactively. Driven from `pulumi preview --json`, so resource-agnostic and extensible. |
| DL-18 | **Destroy safety.** Any delete/replace requires `execution.confirmDestroy:true` or an interactive elevated confirm; CI (`humanInteraction:false`) cannot destroy unless `confirmDestroy:true`. Prevents silent nukes. |

## 13. Orchestration (Taskfile pipeline)

`Taskfile.yml` provides the developer/CI pipeline. Same commands run locally and in CI. Dev-lifecycle stages run in dependency order via `deps:`.

```mermaid
flowchart TD
    PF["preflight<br/>(pulumi, az login, venv/deps)"]
    BI["backend:init<br/>(pulumi login azblob:// | file://)"]
    UT["test:unit<br/>(pure-Python unittest)"]
    MT["test:pulumi<br/>(pulumi mock tests)"]
    PV["preview<br/>(pulumi preview --json)"]
    AP["approve<br/>(per-item gate — U6; skipped if humanInteraction:false)"]
    UP["up<br/>(pulumi up — confirm/--yes)"]
    OUT["output<br/>(pulumi stack output --json -> report.py)"]

    PF --> BI --> UT --> MT --> PV --> AP --> UP --> OUT

    classDef normal fill:#8B5A2B,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    classDef pivot fill:#CC5500,stroke:#4A2F17,color:#FFFFFF,stroke-width:2px;
    class PF,BI,UT,MT,PV,OUT normal; class AP,UP pivot;
```

Required tasks (minimum): `preflight`, `install` (venv + `pip install -r requirements.txt` + provider plugins), `backend:init`, `lint` (**yamllint** + **`cue vet`** on `input.yaml`), `test:unit` (pytest), `test:pulumi` (mock tests), `test` (both), `preview`, `policy` (**OPA/Rego** over `pulumi preview --json`), `approve` (U6 per-item gate; no-op when `humanInteraction:false`), `up`, `output`, `refresh`, `destroy` (whole stack), `decommission` (apply the `lifecycle.delete:true` set with U8 guard), and optional `up:<level>` targets (U5). The `up` task routes through `approve` when `execution.humanInteraction:true`, else applies non-interactively (`--yes`). CI job = `task preflight backend:init lint test preview policy` on PR; `task up output` on protected branch behind approval. Taskfile must be OS-agnostic (no bash-only constructs in `cmds:` where avoidable).

## 14. Testing strategy (TDD)

**Finalized toolchain:** `pytest` (unit) + Pulumi mock tests (`pulumi.runtime.set_mocks`) + **OPA/Rego** (policy) + **CUE** & **yamllint** (config validation). Pulumi endorses any standard general-purpose-language test framework, so Python ⇒ **pytest** (pin it in `requirements.txt` dev deps).

- **T1 — Unit tests (`pytest`):** `config.py` (valid/invalid datasets, CIDR overlap, reserved-name enforcement, cross-references, lifecycle-conflict), `backend.py` (URL construction; rejects sqlite/postgres), `report.py` (JSON→table), `approval.py` (per-item rendering from sample preview JSON), `lifecycle.py` (create/delete/retain resolution). No cloud, no Pulumi engine.
- **T2 — Pulumi mock tests (`pulumi.runtime.set_mocks`, run under pytest):** per level, assert resources are registered with the expected inputs (subnet delegations only on delegated subnets; cluster `enablePrivateCluster=true`, `privateDNSZone=system`, VNet-integration when `apiServerSubnet` set, UAMI wired, `linuxProfile` ssh key present; CA created only when enabled and report-only). No real Azure calls.
- **T3 — Policy-as-code (OPA / Rego):** `policy/*.rego` evaluated against `pulumi preview --json` (via `opa eval`/`conftest`) — asserts guardrails that must hold on the *plan* (e.g. cluster is private, no public IP on the API path, CA is report-only, `outboundType` coherent with egress, no unexpected deletes). Run in the `policy` task; unit-tested with `opa test`.
- **T4 — Config schema + YAML lint (CUE + yamllint):** a **CUE** schema (`inputs/schema.cue`) validates `input.yaml` structure/types/required keys via `cue vet` (a fast, declarative gate ahead of `config.py`'s semantic checks); **yamllint** enforces YAML style/syntax. Both run in the `lint` task.
- **T5 — Test datasets (`tests/data/`):** `valid.yaml` (= example), `minimal.yaml`, and negative fixtures `bad-cidr-overlap.yaml`, `bad-podcidr-overlap.yaml`, `bad-missing-identity.yaml`, `bad-reserved-renamed.yaml`, `bad-backend-sqlite.yaml`, `bad-outboundtype.yaml`, `bad-cross-level.yaml`, `bad-lifecycle-conflict.yaml`.
- **T6 — Coverage/DoD:** every level module has ≥1 mock test; every negative dataset asserts a clear error; `report.py` output asserted valid JSON + table; Rego policies have `opa test` cases; the CUE schema rejects a malformed fixture.
- **T7 — CI gate:** `task lint policy test` must all pass before `preview`/`up`.

> Note for the implementer: the environment used to author this PRD could not execute Pulumi or pytest (no package index). The Pulumi mock tests are specified but must be run where Pulumi + providers are installed. The pure-Python tests are runnable immediately.

## 15. Non-functional requirements

- NFR-1 Idempotent & drift-aware (Pulumi state).
- NFR-2 Cross-platform: Linux/macOS/WSL/Git Bash + any CI. (Taskfile + Python; no PowerShell target.)
- NFR-3 Deterministic resource names (from `input.yaml`); stable logical names for clean diffs.
- NFR-4 Least-privilege identities (UAMIs; scoped role assignments).
- NFR-5 No secrets in git; state in the configured backend; Pulumi secret provider for any secret config.
- NFR-6 Reproducible: pinned Pulumi provider versions in `requirements.txt`/`Pulumi.yaml`.
- NFR-7 Readable operator output: JSON + aligned table, same convention as the Bash tool.

## 16. Prerequisites & assumptions

- `pulumi` CLI installed; Python 3.11+ venv; `az` CLI logged in with the target subscription set (`az account set`).
- Provider plugins installed (`pulumi_azure_native`, `pulumi_azuread`), versions pinned.
- The operator principal has rights to create the resources and role assignments (Owner or a tailored role incl. `Microsoft.Authorization/roleAssignments/write`), and for CA: Graph `Policy.ReadWrite.ConditionalAccess` + `Policy.Read.All`.
- For the Azure Blob backend: a storage account + container exist (or a bootstrap task creates them) — this is a chicken-and-egg to document (bootstrap with `local` backend or `az storage` first).
- Single operator, serialized runs (DL-11).
- **Subscription wiring:** `config.subscriptionId` reaches the provider via `ARM_SUBSCRIPTION_ID` (env, exported by `preflight`/`backend:init`) or an explicit `pulumi_azure_native.Provider(subscription_id=...)`; pick one and set it before any `preview`.
- **Node SSH key:** `config.sshPublicKeyPath` points to an existing public key (e.g. `~/.ssh/id_ed25519.pub`), generated out-of-band; it feeds `aks.linuxProfile` for the DL-7 node-SSH path.
- **Azure Monitor metrics:** when `addons.azureMonitorMetrics: true`, managed Prometheus needs an Azure Monitor Workspace (+ data collection rule); reference an existing one or provision it (not in the current §8.4 mapping — resolve before enabling).

## 17. Risks, caveats & open items

- **R-1 (Preview feature):** `az aks bastion` direct-to-API tunneling is Preview; if GA-only is required, keep a jumpbox in the management subnet. Access path is operational, not provisioned by this IaC.
- **R-2 (Preview/limits):** API Server VNet Integration is GA but has SKU/region and virtual-network-encryption limitations; validate westus2 capacity.
- **R-3 (Provider drift):** exact `pulumi_azure_native`/`pulumi_azuread` class paths and property names shift across versions. Implementer MUST verify every resource/property against the pinned provider version; treat §8 as the intended mapping, not verbatim API.
- **R-4 (CA lockout):** Conditional Access is tenant-wide; keep report-only until validated, maintain break-glass accounts, verify `targetAppId`.
- **R-5 (Kubelet identity wiring):** setting `identityProfile.kubeletidentity` correctly (resourceId/clientId/objectId) is fiddly; cover with a mock test.
- **R-6 (Backend bootstrap):** the Blob backend's storage account is itself infra; document the bootstrap path.
- **R-7 (Retain orphans resources):** `lifecycle` `create:false,delete:false` = **retain** drops the resource from Pulumi's management (via `retain_on_delete` / `pulumi state delete`) but leaves it live in Azure — it then costs money and drifts silently. Report retained resources in the run report so they are never forgotten.
- **R-8 (Per-item partial apply):** U6 `--partial` mode uses `pulumi up --target`, which Pulumi warns is for exceptional bring-up/repair, not steady state; default to review-all-then-apply-atomically, and log when targeting is used (no silent partial state).
- **Open items:** O-1 secrets provider choice (passphrase vs KeyVault) — **blocks M-10**, since non-interactive CI `up` cannot run until it is chosen; O-2 whether to pin exact `kubernetesVersion` or track a channel; O-3 CI platform specifics (GitHub Actions vs Azure DevOps runner image).

## 18. Milestones & acceptance criteria

**Milestones** (map to Tracker sprints): M0 scaffold+config+backend; M1 network+identity; M2 aks(+egress); M3 bastion+access+remote-dns; M4 orchestration+CI+hardening.

**Acceptance criteria (Definition of Done for the project):**
- AC-1 `task test` green (unit + pulumi mock tests) on all datasets.
- AC-2 `task preview` on `input.example.yaml` produces a plan with exactly the resources in §7 for the enabled levels; disabled levels produce none.
- AC-3 Setting a level's `enabled: true` (or `lifecycle.create: true`) adds exactly its resources; **`enabled: false` retains** (does not destroy) an existing resource; only `lifecycle.delete: true` removes it (DL-16). Toggling `egress` on changes the cluster's `outboundType`; because it is create-time (DL-6), Pulumi **replaces** the cluster (expected, not a no-op). Validate on a throwaway stack.
- AC-8 **Lifecycle:** `lifecycle.create:true+delete:true` is rejected with a clear error; `create:false,delete:true` decommissions exactly that scope's resources; `create:false,delete:false` retains them (present in Azure, absent from the plan) and lists them as retained in the report.
- AC-9 **Approval:** with `execution.humanInteraction:true`, `task up` prompts per planned item (create/update/replace/delete) and aborts on rejection; with `false` it applies non-interactively; a destroy in the plan is blocked unless `execution.confirmDestroy:true` (DL-18).
- AC-10 **End-user guide:** `end-user-guide.md` exists at the project root and covers prerequisites, quickstart (zero→cluster), configuring `input.yaml`, backend bootstrap, the task pipeline, per-item approval + CI mode, lifecycle/decommission, connecting via Bastion, reports, and troubleshooting.
- AC-4 `task up` then re-run `task up` shows a **no-change** diff (idempotency/drift-clean).
- AC-5 `task output` prints the run report as JSON then table.
- AC-6 Backend switch `azblob`↔`local` works via `backend.type`; `sqlite`/`postgres` are rejected with a clear error.
- AC-7 Config validation fails clearly on every negative dataset.

## 19. Appendix

### 19.1 Repository layout

> **Target directory (for code generation):** put **all** generated code in `cloud/azure/pulumi-based-code/`. That folder **is** the project root shown below as `opencp-iac/` — i.e. create `pulumi-based-code/Pulumi.yaml`, `pulumi-based-code/opencp/`, `pulumi-based-code/inputs/`, etc. The planning docs in `cloud/azure/prd-and-tracker-files/pulumi/` (this PRD, the Tracker, and the two `input.*.yaml`) are **read-only references** — never write code there. Copy `input.example.yaml` / `input.minimal.yaml` into `pulumi-based-code/inputs/` as the working inputs.

Four clearly separated buckets: **`inputs/`** (input YAMLs), **`scripts/`** (operational helpers), the **`opencp/`** package (IaC code), and **`tests/`** (test cases).
```
opencp-iac/
  Pulumi.yaml                      # project + runtime python + provider versions
  Pulumi.<stack>.yaml              # per-stack config: secrets-provider selection (O-1), any stack settings
  requirements.txt                 # pulumi, pulumi_azure_native, pulumi_azuread (pinned) + dev tools (pytest)
  .yamllint                        # yamllint config for input.yaml (T4)
  .pre-commit-config.yaml          # git pre-commit hooks: hygiene + yamllint + ruff (fmt) + cue vet + opa check
  Taskfile.yml                     # orchestration pipeline (§13)
  __main__.py                      # entry: load config -> select backend context -> dispatch enabled levels -> exports
  inputs/                          # INPUTS (single source of truth) — no code, no state
    input.example.yaml
    input.minimal.yaml
    schema.cue                     # CUE schema for input.yaml (`cue vet`) — structural gate (T4)
  policy/                          # POLICY-AS-CODE — OPA/Rego guardrails over the preview JSON (T3)
    *.rego                         # + *_test.rego (`opa test`)
  opencp/                          # IaC CODE (Python package, importable + unit-tested)
    __init__.py
    config.py                      # YAML -> typed dataclasses + validation
    backend.py                     # azblob:// | file:// login URL builder (+ reject others)
    report.py                      # stack outputs JSON -> {json, table} (kept in-package: pure-Python, unit-tested)
    approval.py                    # preview JSON -> per-item review + prompts (U6/U8); pure-Python, unit-tested
    lifecycle.py                   # resolve lifecycle.{create,delete} per scope + conflict check (DL-16)
    naming.py                      # prefix rules (DL-1), reserved-name guards
    levels/
      __init__.py
      network.py identity.py egress.py aks.py bastion.py access.py remote_dns.py
  scripts/                         # CUSTOM SCRIPTS (operational shell helpers, not imported)
    bootstrap_backend.sh           # create the azblob state storage account + container (R-6)
  tests/                           # TEST CASES
    unit/     test_config.py test_backend.py test_report.py test_naming.py test_approval.py test_lifecycle.py
    pulumi/   test_network.py test_identity.py test_egress.py test_aks.py test_bastion.py test_access.py test_remote_dns.py
    data/     valid.yaml minimal.yaml bad-{cidr-overlap,podcidr-overlap,missing-identity,reserved-renamed,backend-sqlite,outboundtype,cross-level,lifecycle-conflict}.yaml
  README.md
  end-user-guide.md                # OPERATOR GUIDE — how an end-user runs the tool (Tracker N-07)
```

**`end-user-guide.md` (required deliverable, project root).** A task-oriented guide for the operator/end-user (distinct from the README overview and this PRD). It MUST cover: prerequisites & install; quickstart (zero → running private cluster); configuring `input.yaml` (the sections they actually change); backend bootstrap; the `task` pipeline (`preflight`→`backend:init`→`test`→`preview`→`approve`→`up`→`output`); per-item approval & CI mode (`execution.humanInteraction`, `confirmDestroy`); lifecycle usage (create / **decommission** / retain) and the `decommission` task; connecting to the private cluster (Bastion native tunneling); reading the JSON+table report; and troubleshooting the common failures. Keep it in plain English with copy-pasteable commands.
> `config.py`'s default input path is `inputs/input.example.yaml` (override via CLI/env). `report.py` stays inside the package (not `scripts/`) because it is imported and unit-tested; `scripts/` holds only non-imported shell helpers.

### 19.2 Glossary
UAMI (User-Assigned Managed Identity); WIF/Workload Identity; API Server VNet Integration; Private cluster; System-managed private DNS zone (`privatelink.<region>.azmk8s.io`); Conditional Access (Entra sign-in policy engine); GSA / Entra Private Access (ZTNA); UDR (User-Defined Routing); Bastion native tunneling.

### 19.3 References (verify at implementation time)
Pulumi self-managed backends (azblob/file); `pulumi_azure_native` containerservice.ManagedCluster; `pulumi_azuread` ConditionalAccessPolicy; AKS API Server VNet Integration; AKS Entra integration + Azure RBAC for Kubernetes; Azure Bastion native client tunneling / `az aks bastion`; Azure DNS Private Resolver. (Facts are current as of the design conversation, July 2026; confirm preview/GA status and provider schemas at build time.)
