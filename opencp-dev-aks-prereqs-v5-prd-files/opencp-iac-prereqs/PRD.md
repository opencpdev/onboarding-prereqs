# PRD — opencp-iac (openCP-dev AKS Prerequisites as Pulumi IaC)

**Status:** Draft for implementation · **Owner:** Platform Engineering (openCP) · **Target tool:** Pulumi (Python) · **Consumed by:** Claude Code CLI for development.

> This PRD is the single implementation spec. It ports the previously hand-built, YAML-driven Bash level scripts to Pulumi Python, preserving the same UX (human-in-loop, idempotency, JSON+table reporting, dependency preflight) and the same `input.yaml` configuration approach. Every requirement traces to a decision recorded in §12.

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

The provisioning logic began as idempotent Bash + Azure CLI, split into per-level scripts sharing one `input.yaml`. Bash lacked real state, drift detection, and dependency graphing — it faked idempotency with per-item existence checks. The decision (DL-10) is to move to **Pulumi (Python)** for real state, `preview` (plan) previews, drift detection, and an automatically computed dependency graph, while keeping the same operator UX and YAML-driven approach. Python was chosen over HCL for expressiveness and team fluency. OpenTofu/Terraform were viable; Pulumi was selected as the go-forward IaC tool.

## 3. Goals / Non-goals

**Goals**
- G1. Full parity of provisioned resources with the Bash level scripts.
- G2. 100% configuration-driven via one `input.yaml` (no hard-coded resource values).
- G3. Native idempotency + drift detection (Pulumi state), replacing hand-rolled existence checks.
- G4. Preserve operator UX: preview→confirm gate, JSON+table run reports, dependency preflight.
- G5. Self-managed Pulumi state backend: **Azure Blob** (primary) and **local file** (fallback).
- G6. Taskfile-driven pipeline that runs identically locally and in any CI.
- G7. TDD: Pulumi mock tests + pure-Python unit tests + test datasets.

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
- Notes: reserved names `AzureFirewallSubnet`/`AzureBastionSubnet` passed through verbatim.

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
- Exports: cluster id, name, `privateFqdn`, oidc issuer url, node resource group.
- Notes: kubelet identity wiring has known ordering subtlety (needs the UAMI's ids) — reference the identity level outputs. System DNS zone is created/managed by AKS (DL-2); do not create a privatelink zone here.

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
- Notes: only needed so off-VNet clients (VPN/GSA/remote) resolve the system private DNS zone (DL-9).
- Exports: resolver id, inbound endpoint private IP.

## 9. Configuration schema (YAML)

Authoritative example: `input.example.yaml` (full) and `input.minimal.yaml` (minimal). Rules:
- `config.*` global; every level gated by `<level>.enabled`.
- `network.vnet.addressPrefixes` is a list (address-space expansion). Each subnet: `name`, `addressPrefix`, optional `delegation`.
- `identity.roleAssignments[].{role, assignee, scope}` with keyword resolution (`controlPlaneUami`/`kubeletUami`; `vnet`).
- `aks.*` full cluster spec incl. `apiServerSubnet` ("" disables VNet Integration), `privateDnsZone: system`, `useUserAssignedIdentity`.
- `access.conditionalAccess.*` optional, disabled + report-only default.
- `config.py` MUST validate: required keys present; CIDRs parseable and non-overlapping within the VNet; reserved subnet names unchanged; `aks.nodeSubnet`/`apiServerSubnet` exist in `network.subnets`; when `aks.useUserAssignedIdentity` then `identity.enabled`; when `egress.enabled` then `outboundType` becomes UDR.

## 10. UX requirements (parity with the Bash tool)

- **U1 — Human-in-loop gate:** `pulumi preview` shows the plan; `pulumi up` requires interactive `yes` (default). CI uses `--yes` behind an explicit pipeline gate. (Replaces the per-item y/N prompts with one plan-level confirmation — an improvement, since the whole diff is shown before any change.)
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
| DL-1 | Naming: `opencp-dev-` prefix on all resources EXCEPT Azure-reserved subnet names (`AzureFirewallSubnet`, `AzureBastionSubnet`) and DNS domain names. |
| DL-2 | DNS: use Azure **system-managed** private DNS for the API (`--private-dns-zone system`, i.e. `privatelink.<region>.azmk8s.io`). Workload zone `dev.bhhc.opencp.internal` is a separate subdomain, not created here. |
| DL-3 | Address space: original `10.68.18.0/24` is full; add a second prefix `10.68.19.0/24` for the API-server delegated subnet + a management subnet. |
| DL-4 | Identity: **user-assigned** (UAMI) control-plane + kubelet identities (secretless); Network Contributor on the VNet assigned **before** cluster create. System-assigned is explicitly rejected. |
| DL-5 | API access model: **API Server VNet Integration** (GA) using a subnet delegated to `Microsoft.ContainerService/managedClusters`. |
| DL-6 | Egress: optional Azure Firewall + UDR; `outboundType=userDefinedRouting` is a **create-time** decision — must be set at cluster creation when egress is enabled. |
| DL-7 | Access path: **Azure Bastion native tunneling** (no jumpbox; `az aks bastion` Preview for API, Bastion SSH to node VMSS). Entra Private Access / GSA **not required** for a single cluster — deferred. Never place a VM in `AzureBastionSubnet`. |
| DL-8 | Zero-trust enforcement is identity-layer: AKS Entra integration + Azure RBAC for Kubernetes + Conditional Access (require compliant device, scope to group). CA automated but **disabled by default** and **report-only** (lockout risk). |
| DL-9 | Remote DNS: DNS Private Resolver inbound endpoint is **optional**, only for off-VNet clients to resolve the system private DNS zone; the reserved inbound subnet already exists for it. |
| DL-10 | IaC tool: **Pulumi (Python)** going forward (over Bash/Terraform), for state, plan previews, drift detection, and expressiveness. |
| DL-11 | State backend: self-managed **Azure Blob** (primary) + **local file** (fallback). **No** SQLite/PGlite. Single-writer operating model. |
| DL-12 | Orchestration: **Taskfile.dev**, dependency-ordered pipeline, identical local & CI. |
| DL-13 | Preserve operator UX: preview→confirm gate, native idempotency, JSON+table reports, dependency preflight. |
| DL-14 | NSGs are **not** a gating prerequisite (AKS auto-manages its NSG); optional defense-in-depth, not built here. |
| DL-15 | TDD: Pulumi mock tests (`pulumi.runtime.set_mocks`) + pure-Python unit tests + test datasets. |

## 13. Orchestration (Taskfile pipeline)

`Taskfile.yml` provides the developer/CI pipeline. Same commands run locally and in CI. Dev-lifecycle stages run in dependency order via `deps:`.

```mermaid
flowchart TD
    PF["preflight<br/>(pulumi, az login, venv/deps)"]
    BI["backend:init<br/>(pulumi login azblob:// | file://)"]
    UT["test:unit<br/>(pure-Python unittest)"]
    MT["test:pulumi<br/>(pulumi mock tests)"]
    PV["preview<br/>(pulumi preview)"]
    UP["up<br/>(pulumi up — confirm/--yes)"]
    OUT["output<br/>(pulumi stack output --json -> report.py)"]

    PF --> BI --> UT --> MT --> PV --> UP --> OUT

    classDef normal fill:#8B5A2B,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    classDef pivot fill:#CC5500,stroke:#4A2F17,color:#FFFFFF,stroke-width:2px;
    class PF,BI,UT,MT,PV,OUT normal; class UP pivot;
```

Required tasks (minimum): `preflight`, `install` (venv + `pip install -r requirements.txt` + provider plugins), `backend:init`, `test:unit`, `test:pulumi`, `test` (both), `preview`, `up`, `output`, `refresh`, `destroy`, and optional `up:<level>` targets (U5). CI job = `task preflight backend:init test preview` on PR; `task up output` on protected branch behind approval. Taskfile must be OS-agnostic (no bash-only constructs in `cmds:` where avoidable).

## 14. Testing strategy (TDD)

- **T1 — Pure-Python unit tests (stdlib `unittest` or `pytest`):** `config.py` (valid/invalid datasets, CIDR overlap, reserved-name enforcement, cross-references), `backend.py` (URL construction; rejects sqlite/postgres), `report.py` (JSON→table rendering from sample stack-output JSON). These run with no cloud and no Pulumi engine.
- **T2 — Pulumi mock tests (`pulumi.runtime.set_mocks`):** per level, assert the intended resources are registered with the expected inputs (e.g. subnet delegations only on delegated subnets; cluster has `enablePrivateCluster=true`, `privateDNSZone=system`, VNet-integration set when `apiServerSubnet` present, user-assigned identity wired; CA policy created only when enabled and in report-only state). No real Azure calls.
- **T3 — Test datasets (`tests/data/`):** `valid.yaml` (= example), `minimal.yaml`, and negative fixtures `bad-cidr-overlap.yaml`, `bad-missing-identity.yaml` (aks.useUserAssignedIdentity with identity disabled), `bad-reserved-renamed.yaml`, `bad-backend-sqlite.yaml`.
- **T4 — Coverage/DoD:** every level module has ≥1 mock test; every negative dataset has a test asserting a clear validation error; `report.py` output asserted to be valid JSON + a table.
- **T5 — CI gate:** `task test` must pass before `preview`/`up`.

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

## 17. Risks, caveats & open items

- **R-1 (Preview feature):** `az aks bastion` direct-to-API tunneling is Preview; if GA-only is required, keep a jumpbox in the management subnet. Access path is operational, not provisioned by this IaC.
- **R-2 (Preview/limits):** API Server VNet Integration is GA but has SKU/region and virtual-network-encryption limitations; validate westus2 capacity.
- **R-3 (Provider drift):** exact `pulumi_azure_native`/`pulumi_azuread` class paths and property names shift across versions. Implementer MUST verify every resource/property against the pinned provider version; treat §8 as the intended mapping, not verbatim API.
- **R-4 (CA lockout):** Conditional Access is tenant-wide; keep report-only until validated, maintain break-glass accounts, verify `targetAppId`.
- **R-5 (Kubelet identity wiring):** setting `identityProfile.kubeletidentity` correctly (resourceId/clientId/objectId) is fiddly; cover with a mock test.
- **R-6 (Backend bootstrap):** the Blob backend's storage account is itself infra; document the bootstrap path.
- **Open items:** O-1 secrets provider choice (passphrase vs KeyVault); O-2 whether to pin exact `kubernetesVersion` or track a channel; O-3 CI platform specifics (GitHub Actions vs Azure DevOps runner image).

## 18. Milestones & acceptance criteria

**Milestones** (map to Tracker sprints): M0 scaffold+config+backend; M1 network+identity; M2 aks(+egress); M3 bastion+access+remote-dns; M4 orchestration+CI+hardening.

**Acceptance criteria (Definition of Done for the project):**
- AC-1 `task test` green (unit + pulumi mock tests) on all datasets.
- AC-2 `task preview` on `input.example.yaml` produces a plan with exactly the resources in §7 for the enabled levels; disabled levels produce none.
- AC-3 Toggling `egress.enabled`/`dnsResolver.enabled`/`access.conditionalAccess.enabled` adds/removes exactly the corresponding resources and (for egress) flips cluster `outboundType`.
- AC-4 `task up` then re-run `task up` shows a **no-change** diff (idempotency/drift-clean).
- AC-5 `task output` prints the run report as JSON then table.
- AC-6 Backend switch `azblob`↔`local` works via `backend.type`; `sqlite`/`postgres` are rejected with a clear error.
- AC-7 Config validation fails clearly on every negative dataset.

## 19. Appendix

### 19.1 Repository layout
```
opencp-iac/
  Pulumi.yaml                      # project + runtime python + provider versions
  requirements.txt                 # pulumi, pulumi_azure_native, pulumi_azuread (pinned) + dev tools
  __main__.py                      # entry: load config -> select backend context -> dispatch enabled levels -> exports
  opencp/
    __init__.py
    config.py                      # YAML -> typed dataclasses + validation
    backend.py                     # azblob:// | file:// login URL builder (+ reject others)
    report.py                      # stack outputs JSON -> {json, table}
    naming.py                      # prefix rules (DL-1), reserved-name guards
    levels/
      __init__.py
      network.py identity.py egress.py aks.py bastion.py access.py remote_dns.py
  tests/
    unit/     test_config.py test_backend.py test_report.py test_naming.py
    pulumi/   test_network.py test_identity.py test_egress.py test_aks.py test_bastion.py test_access.py test_remote_dns.py
    data/     valid.yaml minimal.yaml bad-cidr-overlap.yaml bad-missing-identity.yaml bad-reserved-renamed.yaml bad-backend-sqlite.yaml
  Taskfile.yml
  input.example.yaml
  input.minimal.yaml
  README.md
```

### 19.2 Glossary
UAMI (User-Assigned Managed Identity); WIF/Workload Identity; API Server VNet Integration; Private cluster; System-managed private DNS zone (`privatelink.<region>.azmk8s.io`); Conditional Access (Entra sign-in policy engine); GSA / Entra Private Access (ZTNA); UDR (User-Defined Routing); Bastion native tunneling.

### 19.3 References (verify at implementation time)
Pulumi self-managed backends (azblob/file); `pulumi_azure_native` containerservice.ManagedCluster; `pulumi_azuread` ConditionalAccessPolicy; AKS API Server VNet Integration; AKS Entra integration + Azure RBAC for Kubernetes; Azure Bastion native client tunneling / `az aks bastion`; Azure DNS Private Resolver. (Facts are current as of the design conversation, July 2026; confirm preview/GA status and provider schemas at build time.)
