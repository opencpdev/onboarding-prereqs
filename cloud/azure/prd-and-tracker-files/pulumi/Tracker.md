# Tracker — opencp-iac (Pulumi port)

Agile/Kanban tracker of **atomic** development items. Pairs with `PRD.md`. Use with Claude Code CLI: pick a task, implement to its Acceptance, tick it, move on. Every task is TDD-first where a test column exists — write the test, watch it fail, implement, watch it pass.

**Workflow states:** `Backlog` → `Todo` → `In Progress` → `Review` → `Done`
**Estimates:** story points (1 = <2h, 2 = ~half day, 3 = ~1 day, 5 = ~2 days).
**Convention:** all items start in `Backlog`. Update the Status cell as you go. IDs are stable — reference them in commits (e.g. `feat(net): F-03 subnet delegations`).
**Code location:** generate all code into `cloud/azure/pulumi-based-code/` (the project root; see PRD §19.1). The specs in `cloud/azure/prd-and-tracker-files/pulumi/` are **read-only references** — never write code there.

---

## Kanban board (snapshot — update as you work)

| Backlog | Todo | In Progress | Review | Done |
|---|---|---|---|---|
| all items below | — | — | — | — |

> Tip: keep only ~1–2 items in **In Progress**. Move a card right only when its Acceptance is met and its test (if any) is green.

---

## Sprint plan

| Sprint | Theme | Epics | Exit criteria |
|---|---|---|---|
| **S0** | Foundation | A, B, C, D, E | `task test:unit` green; config/backend/report/naming done; entry dispatch skeleton runs. |
| **S1** | Core infra | F, G | network + identity mock tests green; RG/VNet/subnets/UAMIs/role-assignment modeled. |
| **S2** | Cluster + egress | H, I | AKS mock test green (private + system DNS + VNet-integ + UAMI); egress optional path modeled. |
| **S3** | Access + optional | J, K, L | bastion/access/remote-dns mock tests green; CA report-only + disabled by default. |
| **S4** | Orchestration + CI + hardening | M, N | `task preview` on example matches PRD §7; re-run `task up` = no-change; AC-1..AC-7 pass. |

---

## EPIC A — Scaffolding & foundation (S0)

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| A-01 | Init Pulumi project (`Pulumi.yaml`, python runtime) | — | `pulumi about` recognizes project; runtime=python | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| A-02 | `requirements.txt` with **pinned** `pulumi`, `pulumi_azure_native`, `pulumi_azuread` + dev tools | A-01 | `pip install -r` resolves; versions pinned | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| A-03 | Skeleton: `opencp/` + `opencp/levels/` (code), `inputs/` (input YAMLs), `scripts/` (helpers), `tests/{unit,pulumi,data}` with `__init__.py`s | A-01 | imports resolve; four buckets separated; layout matches PRD §19.1 | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| A-04 | `.gitignore` (`.pulumi/`, `.pulumi-state/`, `venv/`, `__pycache__/`, `*.pyc`) | A-01 | state/venv never committed | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| A-05 | `README.md` quickstart stub (install, login, preview, up) | A-01 | commands listed; links PRD/Tracker | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

## EPIC B — Config layer (S0)

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| B-01 | Typed dataclasses for full schema (`config.py`) | A-03 | dataclasses mirror `input.example.yaml` sections | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| B-02 | YAML loader (yaml.safe_load → dataclasses) | B-01 | loads example + minimal without error | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| B-03 | Validate required keys per enabled level | B-02 | missing key → precise error naming the key/level | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| B-04 | Validate CIDRs: subnets parse + fit a VNet prefix + non-overlapping; **pod/service CIDRs** don't overlap each other or the VNet; `dnsServiceIp` ∈ serviceCidr | B-02 | subnet overlap, pod/svc overlap, and dnsIP-out-of-range each → clear error; uses `ipaddress` stdlib | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| B-05 | Enforce reserved subnet names unchanged (`AzureFirewallSubnet`/`AzureBastionSubnet`) | B-02 | renamed reserved subnet → error (DL-1) | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| B-06 | Cross-ref + cross-level checks: `nodeSubnet`/`apiServerSubnet` exist; `useUserAssignedIdentity`⇒`identity`; `aks`⇒`network`+`identity`; `access`⇒`aks`; `bastion`/`egress`/`dnsResolver`⇒`network`; reject `outboundType=UDR` when `egress.enabled=false` | B-02 | each broken ref/enablement → precise error (DL-4/DL-5/DL-6) | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| B-07 | Negative test datasets (`bad-*.yaml`) authored | B-01 | fixtures exist incl. `bad-podcidr-overlap`, `bad-outboundtype`, `bad-cross-level` (see PRD §14 T3) | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| B-08 | **Unit tests** `test_config.py` (valid + all negatives) | B-03..B-07 | pass on valid; each negative asserts specific error | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| B-09 | **CUE schema** (`inputs/schema.cue`) + `.yamllint` for `input.yaml` (T4) | B-01 | `cue vet` rejects a malformed fixture; `yamllint` clean on valid | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| B-09 | Validate `config.sshPublicKeyPath` readable + `backend.type` sane + warn on `project.stack` mismatch | B-02 | unreadable key → error; bad `backend.type` → error; stack mismatch → warning | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

## EPIC C — Backend selection (S0)

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| C-01 | `backend.py` build `azblob://<container>?storage_account=<acct>` | B-01 | correct URL from config | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| C-02 | `backend.py` build `file://<path>` | B-01 | correct URL; path expanded | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| C-03 | Reject any type != azblob/local with clear error (NG1/B-4) | C-01,C-02 | `sqlite`/`postgres` → explicit "unsupported backend" error | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| C-04 | **Unit tests** `test_backend.py` (azblob, local, rejected) | C-01..C-03 | all assertions pass | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| C-05 | `backend:init` Task wiring (`pulumi login <url>`) | C-01..C-03, M-01 | login succeeds per `backend.type` | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| C-06 | `backend:bootstrap` task: create Blob storage account + container via `az storage` (chicken-egg, R-6) | C-01 | zero→preview possible with `azblob` backend; documented in README | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

## EPIC D — Naming & report utils (S0)

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| D-01 | `naming.py` prefix **validation** + reserved-name guard (DL-1) | A-03 | asserts non-reserved names already carry the prefix (no double-prefix); passes reserved names through unchanged | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| D-02 | **Unit tests** `test_naming.py` | D-01 | reserved names untouched; already-prefixed names not double-prefixed | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| D-03 | `report.py` stack-output JSON → {JSON, aligned table} (DL-13) | A-03 | JSON first then table; uses `tabulate` or manual align | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| D-04 | **Unit tests** `test_report.py` (sample output json) | D-03 | valid JSON + table asserted | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| D-05 | **OPA/Rego policy pack** (`policy/*.rego`) over `pulumi preview --json` + `opa test` cases (T3) | E-03 | policies flag non-private cluster / public API / non-report-only CA / unexpected deletes; `opa test` green | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

## EPIC E — Entry / dispatch (S0)

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| E-01 | `__main__.py` load config + resolve backend context | B-02, C-01 | program starts, config available | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| E-02 | Dispatch only **enabled** levels | E-01, B-03 | disabled level ⇒ no resources | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| E-03 | Aggregate stack exports across levels | E-02 | exports collected for `report.py` | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

## EPIC F — Level: network (S1)

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| F-01 | `ResourceGroup` from config | E-02 | RG modeled with name/location | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| F-02 | `VirtualNetwork` multi-prefix (DL-3) | F-01 | both prefixes present | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| F-03 | `Subnet` loop + `delegations` only where set | F-02 | apiserver+resolver subnets delegated; others not (DL-5) | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| F-04 | Export subnet-name→id map, vnet id, rg name | F-03 | outputs available to other levels | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| F-05 | **Pulumi mock test** `test_network.py` | F-01..F-04 | asserts subnets/delegations/prefixes | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

## EPIC G — Level: identity (S1)

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| G-01 | Control-plane `UserAssignedIdentity` | E-02 | UAMI modeled | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| G-02 | Kubelet `UserAssignedIdentity` | E-02 | UAMI modeled | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| G-03 | `RoleAssignment` (role-name→def id, principalId=UAMI, scope=vnet) (DL-4) | G-01, F-04 | Network Contributor on VNet; deterministic name | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| G-04 | Export UAMI ids/principalIds/clientIds | G-01,G-02 | outputs available to AKS | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| G-05 | **Pulumi mock test** `test_identity.py` | G-01..G-04 | asserts 2 UAMIs + role assignment scope | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

## EPIC H — Level: egress (optional) (S2)

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| H-01 | `enabled` guard (no-op when false) | E-02 | disabled ⇒ no resources | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| H-02 | `PublicIPAddress` (Standard/Static) | H-01, F-04 | PIP modeled | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| H-03 | `AzureFirewall` in `AzureFirewallSubnet` | H-02 | firewall modeled; private IP exported | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| H-04 | `RouteTable` + `Route` (0.0.0.0/0 → fw private IP) | H-03 | route next-hop = firewall IP | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| H-05 | Associate route table on node subnets (`egress.associateSubnets`) | H-04, F-03 | subnets reference route table | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| H-06 | **Pulumi mock test** `test_egress.py` | H-01..H-05 | asserts fw/route/association only when enabled | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

## EPIC I — Level: aks (S2)

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| I-01 | Base `ManagedCluster` (dnsPrefix, version, sku Base/Standard) | E-02, F-04 | cluster skeleton modeled | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| I-02 | System agent pool (count, vmSize, zones, maxPods, node subnet, autoscaler) | I-01 | pool references node subnet id | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| I-03 | `networkProfile` overlay+cilium+cidrs+outboundType | I-01 | plugin=azure, mode=overlay, dataplane=cilium | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| I-04 | `apiServerAccessProfile` private + `privateDNSZone=system` + VNet-integ subnet (DL-2/DL-5) | I-01, F-04 | private cluster; system DNS; integ when apiServerSubnet set | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| I-05 | `aadProfile` managed + `enableAzureRBAC` + admin groups | I-01 | Entra + Azure RBAC on | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| I-06 | User-assigned `identity` + `identityProfile.kubeletidentity` wiring (DL-4, R-5) | I-01, G-04 | control-plane + kubelet UAMIs wired | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| I-07 | `disableLocalAccounts` + oidc issuer + workload identity | I-01 | all three enabled | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| I-08 | Addons: omsagent (monitoring) + azureMonitor metrics | I-01 | toggled by config | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| I-09 | `autoUpgradeProfile` (upgradeChannel, nodeOSUpgradeChannel) | I-01 | channels set | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| I-10 | Cross-level: `outboundType=userDefinedRouting` when `egress.enabled` (DL-6) | I-03, H-05 | UDR only when egress on | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| I-11 | Export cluster id, `privateFqdn`, oidc issuer url | I-01 | outputs available to access/remote-dns | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| I-12 | **Pulumi mock test** `test_aks.py` | I-01..I-13 | asserts private+systemDNS+integ+UAMI+RBAC+disableLocal+linuxProfile | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| I-13 | `linuxProfile` adminUsername + SSH key from `config.sshPublicKeyPath` (DL-7) | I-01 | cluster carries `linuxProfile.ssh` keyData; enables node SSH | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

## EPIC J — Level: bastion (optional) (S3)

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| J-01 | `enabled` guard | E-02 | disabled ⇒ no resources | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| J-02 | `PublicIPAddress` (Standard/Static) | J-01, F-04 | PIP modeled | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| J-03 | `BastionHost` (SKU Standard/Premium, tunneling, `AzureBastionSubnet`) (DL-7) | J-02 | tunneling enabled; correct subnet | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| J-04 | Export bastion name/id | J-03 | outputs available | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| J-05 | **Pulumi mock test** `test_bastion.py` | J-01..J-04 | asserts SKU + tunneling + subnet | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

## EPIC K — Level: access + zero-trust (S3)

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| K-01 | `enabled` guard | E-02 | disabled ⇒ no resources | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| K-02 | AKS RBAC `RoleAssignment`(s) group→cluster scope (DL-8) | K-01, I-11 | assignment scoped to cluster id | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| K-03 | Optional `ConditionalAccessPolicy` (report-only default, disabled by default) (DL-8, R-4) | K-01 | created only when enabled; state=report-only; targetAppId param | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| K-04 | Export RBAC ids + CA policy id | K-02,K-03 | outputs available | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| K-05 | **Pulumi mock test** `test_access.py` | K-01..K-04 | CA absent when disabled; report-only when enabled | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

## EPIC L — Level: remote-dns (optional) (S3)

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| L-01 | `enabled` guard | E-02 | disabled ⇒ no resources | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| L-02 | `DnsResolver` linked to VNet | L-01, F-04 | resolver modeled | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| L-03 | `InboundEndpoint` in reserved inbound subnet (DL-9) | L-02, F-03 | ip config in `...-resolver-inbound` | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| L-04 | Export resolver id + inbound private IP | L-03 | outputs available | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| L-05 | **Pulumi mock test** `test_remote_dns.py` | L-01..L-04 | resources only when enabled | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

## EPIC M — Orchestration (Taskfile) (S4)

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| M-01 | `preflight` task (pulumi, az login+subscription, venv/deps) (DL-13) | A-02 | missing tool ⇒ fail-fast + guidance; prints JSON+table status | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| M-02 | `install` task (venv + pip + provider plugins) | A-02 | reproducible install | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| M-03 | `backend:init` task (login azblob/local) | C-05 | logs into configured backend | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| M-04 | `test:unit`, `test:pulumi`, `test` tasks | B-08,F-05.. | run respective suites | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| M-05 | `preview` task (`pulumi preview`) (U1) | E-02 | shows plan | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| M-06 | `up` task (interactive confirm; `--yes` in CI) (U1) | M-05 | gated apply | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| M-07 | `output` task (`pulumi stack output --json` → `report.py`) (U3) | D-03, E-03 | JSON then table | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| M-08 | `refresh` + `destroy` tasks | M-03 | drift refresh; teardown | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| M-09 | Optional `up:<level>` targeted tasks (`--target`) with `deps:` order (U5) | M-06 | incremental bring-up works; documented caveat | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| M-10 | CI pipeline example (PR: preflight+lint+test+preview+policy; main: up+output behind approval) (DL-12) | M-01..M-07, M-11, **N-02** | identical local/CI commands; secrets provider resolved (O-1) so non-interactive `up` works | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| M-11 | `lint` task (yamllint + `cue vet`) + `policy` task (`opa eval`/`conftest` on `pulumi preview --json`) (T3/T4/T7) | B-09, D-05, M-05 | both tasks run locally + CI; fail on violation | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| M-12 | Enable `.pre-commit-config.yaml` (`pre-commit install`); it runs the offline slice (hygiene + yamllint + ruff-fmt + `cue vet` + `opa check`) on commit | M-11 | `pre-commit run --all-files` green; hooks fire on commit | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

## EPIC N — Docs & hardening (S4)

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| N-01 | README: quickstart + **backend bootstrap** (storage acct chicken-egg, R-6) | M-03 | operator can go zero→preview | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| N-02 | Secrets provider decision + doc (passphrase vs KeyVault, O-1) | — | documented choice; no plaintext secrets | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| N-03 | Provider version pinning + **schema verification pass** (R-3) | I-12 | every §8 resource/property verified vs pinned provider | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| N-04 | Kubelet identity wiring verification (R-5) | I-06 | mock test + live preview confirms shape | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| N-05 | Idempotency check: re-run `up` = no-change (AC-4) | all levels | second `up` shows no diff | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| N-06 | Acceptance-criteria checklist pass (AC-1..AC-10) | all | all AC ticked | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| N-07 | Author **`end-user-guide.md`** at the project root (operator guide, AC-10) | M-07, N-01 | covers install→configure→up→approve→connect→decommission→troubleshoot | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

## EPIC O — Lifecycle & human-in-loop (cross-cutting) (S0/S4)

> Cross-cutting: O-01..O-03 land in S0 with the config/dispatch layer; O-04..O-08 land in S4 with orchestration. Applies to every level, so build the mechanism once.

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| O-01 | `lifecycle.py`: resolve `lifecycle.{create,delete}` per scope (item→level→`defaults`); `enabled` = sugar for `create` (DL-16) | B-01 | correct resolution + precedence; unit-tested | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| O-02 | Validation: reject `create&&delete` conflict; CI destroy-guard; decommission-dependents check | O-01, B-03 | each violation → clear error | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| O-03 | Wire `create` into dispatch (register vs not); `retain` via `retain_on_delete`/`pulumi state delete` | O-01, E-02 | present/decommission/retain behave per DL-16 | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| O-04 | `approval.py`: parse `pulumi preview --json` → per-item rows (op/type/name/diff) | E-03 | rows rendered; JSON-driven (resource-agnostic) | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| O-05 | Interactive prompts `y/n/a/q` + elevated destroy confirm (U8); `--partial` via `--target` | O-04 | approve/reject/abort works; destroy gated | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| O-06 | `humanInteraction` routing in `up` (interactive vs `--yes`); `decommission` task | O-05, M-06 | CI skips prompts; local prompts per item | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| O-07 | Report **retained** resources (R-7) in the run report | O-03, D-03 | retained resources listed | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| O-08 | **Unit tests** `test_lifecycle.py` + `test_approval.py` (conflict, destroy-guard, retain, prompts) | O-01..O-05 | all assertions pass | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

---

## Dependency snapshot (epic-level)

```mermaid
graph TD
    A["A Scaffold"] --> B["B Config"] --> E["E Dispatch"]
    A --> C["C Backend"] --> E
    A --> D["D Naming/Report"]
    E --> F["F network"] --> G["G identity"]
    F --> H["H egress (opt)"]
    G --> I["I aks"]
    H --> I
    I --> J["J bastion (opt)"]
    I --> K["K access"]
    I --> L["L remote-dns (opt)"]
    F --> J
    D --> M["M Taskfile/CI"]
    B --> M
    I --> N["N Docs/Hardening"]
    K --> N
    M --> N

    classDef normal fill:#8B5A2B,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    classDef pivot fill:#CC5500,stroke:#4A2F17,color:#FFFFFF,stroke-width:2px;
    class A,B,C,D,E,F,G,H,J,K,L,M,N normal; class I pivot;
```

> `bastion (J)`, `egress (H)`, `remote-dns (L)` are optional levels — implement after the required path (network→identity→aks) if you want the shortest route to a working cluster. `aks (I)` is the pivot everything converges on.

---

## Definition of Done (project)
Mirror of PRD §18 — tick when all pass:
- [ ] AC-1 `task test` green (unit + pulumi mock) on all datasets
- [ ] AC-2 `task preview` on example = PRD §7 resource set for enabled levels
- [ ] AC-3 Level toggles add/remove exactly their resources (egress toggle changes `outboundType` → cluster **replacement** per DL-6, not a no-op)
- [ ] AC-4 Re-run `task up` = no-change diff
- [ ] AC-5 `task output` = JSON then table
- [ ] AC-6 Backend `azblob`↔`local` works; `sqlite`/`postgres` rejected
- [ ] AC-7 Config validation fails clearly on every negative dataset
- [ ] AC-8 Lifecycle: create+delete conflict rejected; `delete:true` decommissions; `enabled:false`/retain does not destroy (DL-16)
- [ ] AC-9 Approval: `humanInteraction:true` prompts per item + aborts on reject; `false` applies non-interactively; destroy blocked without `confirmDestroy:true` (DL-18)
- [ ] AC-10 `end-user-guide.md` exists at the project root (install→configure→up→connect→decommission→troubleshoot)
