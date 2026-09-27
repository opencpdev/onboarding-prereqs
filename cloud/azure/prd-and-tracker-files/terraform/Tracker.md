# Tracker — opencp-iac-tf (Terraform track)

Agile/Kanban tracker of **atomic** development items for the **Terraform** implementation. Pairs with this folder's `PRD.md`. Tasks are Terraform-native (HCL modules, `terraform test`, Terratest, `-backend-config`). Every task is TDD-first where a test column exists.

**Workflow states:** `Backlog` → `Todo` → `In Progress` → `Review` → `Done`
**Estimates:** story points (1 = <2h, 2 = ~half day, 3 = ~1 day, 5 = ~2 days).
**Convention:** all items start in `Backlog`. IDs are stable — reference them in commits (e.g. `feat(net): F-03 subnet delegations`).
**Code location:** generate all code into `cloud/azure/terraform-based-code/` (the project root; see PRD §19.1). The specs in `cloud/azure/prd-and-tracker-files/terraform/` are **read-only references** — never write code there.

---

## Kanban board (snapshot — update as you work)

| Backlog | Todo | In Progress | Review | Done |
|---|---|---|---|---|
| all items below | — | — | — | — |

> Keep only ~1–2 items in **In Progress**. Move a card right only when its Acceptance is met and its test (if any) is green.

---

## Sprint plan

| Sprint | Theme | Epics | Exit criteria |
|---|---|---|---|
| **S0** | Foundation | A, B, C, D, E | `terraform validate` clean; locals/backend/report/naming/validation done; root wiring plans an empty config. |
| **S1** | Core infra | F, G | network + identity native tests green; RG/VNet/subnets/UAMIs/role-assignment modeled. |
| **S2** | Cluster + egress | H, I | AKS native test green (private + system DNS + VNet-integ + UAMI + linux_profile); egress optional path modeled. |
| **S3** | Access + optional | J, K, L | bastion/access/remote-dns native tests green; CA report-only + disabled by default. |
| **S4** | Orchestration + CI + hardening | M, N | `task plan` on example matches PRD §7; re-run `task up` = no-change; AC-1..AC-7 pass. |

---

## EPIC A — Scaffolding & foundation (S0)

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| A-01 | Init root config (`versions.tf`: terraform ≥1.7 + `required_providers` azurerm/azuread/azapi) | — | `terraform version` OK; providers declared | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| A-02 | `providers.tf` (`azurerm { features {} }`, `azuread`, `azapi`; subscription wiring) | A-01 | `terraform init` resolves providers | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| A-03 | Skeleton: `modules/{network,identity,egress,aks,bastion,access,remote_dns}` (code) + `inputs/` (input files) + `scripts/` (helpers) + `tests/{terratest,data}` | A-01 | `terraform validate` passes on empty modules; four buckets separated; layout matches PRD §19.1 | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| A-04 | `.gitignore` (`.terraform/`, `*.tfstate*`, `*.tfvars` w/ secrets, `.terraform.lock.hcl` kept) | A-01 | state/secrets never committed; lock file committed | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| A-05 | `README.md` quickstart stub (install, init, plan, up) | A-01 | commands listed; links PRD/Tracker | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| A-06 | Commit `.terraform.lock.hcl` (pinned provider hashes) | A-02 | reproducible provider versions (NFR-6) | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

## EPIC B — Config layer (locals + validation) (S0)

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| B-01 | `locals.tf`: `yamldecode(file(var.input_file))` → typed locals mirroring `input.example.yaml` | A-03 | example + minimal decode without error | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| B-02 | Derived locals: `outbound_type` from `egress.enabled`; subnet-name→cidr maps | B-01 | `outbound_type` = UDR iff egress on | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| B-03 | `precondition` gate: presence of required keys per enabled level | B-01 | missing key → plan fails naming key/level | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| B-04 | `precondition` gate: subnet CIDRs parse+fit VNet+non-overlap; **pod/service CIDRs** non-overlap (each other + VNet); `dnsServiceIp` ∈ serviceCidr | B-01 | each violation → clear plan-time failure (see R-7 for overlap approach) | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| B-05 | `precondition` gate: reserved subnet names unchanged (`AzureFirewallSubnet`/`AzureBastionSubnet`) | B-01 | rename → failure (DL-1) | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| B-06 | `precondition` gate: cross-ref + cross-level (`nodeSubnet`/`apiServerSubnet` exist; `useUAMI`⇒identity; `aks`⇒network+identity; `access`⇒aks; `bastion`/`egress`/`dnsResolver`⇒network; reject UDR w/ egress off) | B-01 | each broken ref/enablement → failure (DL-4/5/6) | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| B-07 | Advisory `check {}` blocks (apiserver subnet size, k8s version EOL) | B-01 | warns (non-blocking) — never fails apply (DL-T3) | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| B-08 | `variable "input_file"` validation + `sshPublicKeyPath` readable + `backend.type` sanity | B-01 | bad file/key/backend → clear error | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| B-09 | Negative test datasets (`tests/data/bad-*.yaml`) authored | B-01 | fixtures exist incl. `bad-podcidr-overlap`, `bad-backend-pg`, `bad-outboundtype`, `bad-cross-level` (PRD §14 T5) | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| B-10 | **Native tests** `validation.tftest.hcl` (valid + all negatives via `expect_failures`) | B-03..B-09 | pass on valid; each negative asserts its failure | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| B-11 | **CUE schema** (`inputs/schema.cue`) + `.yamllint` for `input.yaml` (T6) | B-01 | `cue vet` rejects a malformed fixture; `yamllint` clean on valid | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

## EPIC C — Backend selection (S0)

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| C-01 | `backend.tf` partial `backend "azurerm" {}` + `backend.hcl.example` | A-01 | `init` accepts `-backend-config` | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| C-02 | Local backend path in `backend.hcl.example` (type=local) | C-01 | local init works with `path` | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| C-03 | `init` task builds `-backend-config` from YAML via `yq`; reject type ∉ {azurerm, local} (NG1/B-4) | C-01,C-02,M-01 | `pg`/others → explicit "unsupported backend" error (DL-T2) | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| C-04 | **Native/shell test**: backend-config assembled correctly for azurerm & local; pg rejected | C-03 | assertions pass | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| C-05 | `backend:bootstrap` task: create state storage account + container via `az storage` (R-6) | C-01 | zero→plan possible with azurerm backend; documented | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

## EPIC D — Naming & report utils (S0)

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| D-01 | `naming.tf`: prefix **validation** + reserved-name guard (DL-1) | A-03 | asserts non-reserved names carry prefix (no double-prefix); reserved passed through | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| D-02 | **Native test** `naming.tftest.hcl` | D-01 | reserved untouched; already-prefixed not double-prefixed | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| D-03 | `scripts/report.sh` (jq): `terraform output -json` → {JSON, aligned table} (DL-13) | A-03 | JSON first then table | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| D-04 | **Golden-file test** for `report.sh` (sample output json) | D-03 | valid JSON + table asserted | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| D-05 | **OPA/Rego policy pack** (`policy/*.rego`) over `terraform show -json` + `opa test` cases (T5) | E-01 | policies flag non-private cluster / non-System DNS / non-report-only CA / unexpected deletes; `opa test` green | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

## EPIC E — Root wiring / dispatch (S0)

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| E-01 | `main.tf`: module calls with `count = local.<level>.enabled ? 1 : 0` (DL-T5) | B-01, C-01 | plans; enabled flags honored | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| E-02 | Disabled level ⇒ zero resources | E-01, B-03 | plan shows none for disabled level | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| E-03 | `outputs.tf` aggregates module outputs for the report | E-02 | outputs collected for `report.sh` | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

## EPIC F — Module: network (S1)

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| F-01 | `azurerm_resource_group` from config | E-02 | RG modeled with name/location | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| F-02 | `azurerm_virtual_network` multi-prefix `address_space` (DL-3) | F-01 | both prefixes present | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| F-03 | `azurerm_subnet` (`for_each`) + `delegation {}` only where set | F-02 | apiserver+resolver subnets delegated; others not (DL-5) | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| F-04 | Outputs: subnet-name→id map, vnet id, rg name | F-03 | available to other modules | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| F-05 | **Native test** `network.tftest.hcl` (mock_provider) | F-01..F-04 | asserts subnets/delegations/prefixes | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

## EPIC G — Module: identity (S1)

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| G-01 | Control-plane `azurerm_user_assigned_identity` | E-02 | UAMI modeled | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| G-02 | Kubelet `azurerm_user_assigned_identity` | E-02 | UAMI modeled | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| G-03 | `azurerm_role_assignment` (Network Contributor, principal=cp UAMI, scope=vnet) + `depends_on` for pre-create ordering (DL-4, R-5) | G-01, F-04 | assignment on VNet; effective before AKS | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| G-04 | Outputs: UAMI ids/principal_ids/client_ids | G-01,G-02 | available to AKS | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| G-05 | **Native test** `identity.tftest.hcl` | G-01..G-04 | asserts 2 UAMIs + role assignment scope | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

## EPIC H — Module: egress (optional) (S2)

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| H-01 | `count` guard (no resources when disabled) | E-02 | disabled ⇒ none | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| H-02 | `azurerm_public_ip` (Standard/Static) | H-01, F-04 | PIP modeled | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| H-03 | `azurerm_firewall` in `AzureFirewallSubnet` | H-02 | firewall modeled; private IP output | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| H-04 | `azurerm_route_table` + `azurerm_route` (0.0.0.0/0 → fw private IP) | H-03 | next_hop = firewall IP | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| H-05 | `azurerm_subnet_route_table_association` on node subnets (`egress.associateSubnets`) | H-04, F-03 | subnets associated | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| H-06 | **Native test** `egress.tftest.hcl` | H-01..H-05 | fw/route/assoc only when enabled | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

## EPIC I — Module: aks (S2)

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| I-01 | Base `azurerm_kubernetes_cluster` (dns_prefix, version, sku_tier Standard) | E-02, F-04 | cluster skeleton modeled | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| I-02 | `default_node_pool` (count, vm_size, zones, max_pods, node subnet, autoscaler) | I-01 | pool references node subnet id | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| I-03 | `network_profile` overlay+cilium+cidrs+outbound_type | I-01 | plugin=azure, mode=overlay, data_plane=cilium | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| I-04 | Private cluster + `private_dns_zone_id="System"` + `api_server_access_profile` VNet-integ (DL-2/DL-5); azapi fallback if needed | I-01, F-04 | private; system DNS; integ when apiServerSubnet set | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| I-05 | `azure_active_directory_role_based_access_control` (managed + azure_rbac_enabled + admin groups) | I-01 | Entra + Azure RBAC on | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| I-06 | User-assigned `identity {}` + `kubelet_identity {}` wiring (DL-4, R-5) | I-01, G-04 | control-plane + kubelet UAMIs wired | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| I-07 | `local_account_disabled` + `oidc_issuer_enabled` + `workload_identity_enabled` | I-01 | all three enabled | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| I-08 | `linux_profile` admin_username + SSH key from `config.sshPublicKeyPath` (DL-7) | I-01 | cluster carries `ssh_key.key_data`; enables node SSH | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| I-09 | Addons: `oms_agent` (monitoring) + `monitor_metrics` | I-01 | toggled by config | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| I-10 | `automatic_channel_upgrade` + `node_os_channel_upgrade` | I-01 | channels set | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| I-11 | Cross-module: `outbound_type="userDefinedRouting"` when `egress.enabled` (DL-6) | I-03, H-05 | UDR only when egress on | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| I-12 | Outputs: cluster id, `private_fqdn`, oidc issuer url | I-01 | available to access/remote-dns | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| I-13 | **Native test** `aks.tftest.hcl` (mock_provider) | I-01..I-12 | private+systemDNS+integ+UAMI+RBAC+disableLocal+linux_profile | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

## EPIC J — Module: bastion (optional) (S3)

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| J-01 | `count` guard | E-02 | disabled ⇒ none | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| J-02 | `azurerm_public_ip` (Standard/Static) | J-01, F-04 | PIP modeled | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| J-03 | `azurerm_bastion_host` (SKU Standard/Premium, `tunneling_enabled`, `AzureBastionSubnet`) (DL-7) | J-02 | tunneling on; correct subnet | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| J-04 | Outputs: bastion name/id | J-03 | available | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| J-05 | **Native test** `bastion.tftest.hcl` | J-01..J-04 | SKU + tunneling + subnet | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

## EPIC K — Module: access + zero-trust (S3)

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| K-01 | `count` guard | E-02 | disabled ⇒ none | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| K-02 | AKS RBAC `azurerm_role_assignment`(s) group→cluster scope (DL-8) | K-01, I-12 | scoped to cluster id; principal_type=Group | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| K-03 | Optional `azuread_conditional_access_policy` (report-only default, disabled by default) (DL-8, R-4) | K-01 | created only when enabled; state=report-only; targetAppId param | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| K-04 | Outputs: RBAC ids + CA policy id | K-02,K-03 | available | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| K-05 | **Native test** `access.tftest.hcl` | K-01..K-04 | CA absent when disabled; report-only when enabled | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

## EPIC L — Module: remote-dns (optional) (S3)

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| L-01 | `count` guard | E-02 | disabled ⇒ none | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| L-02 | `azurerm_private_dns_resolver` linked to VNet | L-01, F-04 | resolver modeled | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| L-03 | `azurerm_private_dns_resolver_inbound_endpoint` in reserved inbound subnet (DL-9) | L-02, F-03 | ip config in `...-resolver-inbound` | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| L-04 | Outputs: resolver id + inbound private IP | L-03 | available | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| L-05 | **Native test** `remote_dns.tftest.hcl` | L-01..L-04 | resources only when enabled | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

## EPIC M — Orchestration (Taskfile) (S4)

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| M-01 | `preflight` task (terraform/tofu, az login+subscription, jq/yq) (DL-13) | A-01 | missing tool ⇒ fail-fast + guidance; JSON+table status | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| M-02 | `install` task (provider init + Go deps for terratest) | A-02 | reproducible install | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| M-03 | `init` task (`terraform init -backend-config` from YAML) | C-03 | inits configured backend | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| M-04 | `validate` task (`terraform fmt -check` + `validate` + optional `tflint`) | A-03 | static gates pass | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| M-05 | `test` (native `terraform test`) + `test:integration` (terratest) tasks | B-10,F-05.. | run respective suites | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| M-06 | `plan` task (`terraform plan`) (U1) | E-02 | shows plan | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| M-07 | `up` task (interactive apply; `-auto-approve` in CI) (U1) | M-06 | gated apply | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| M-08 | `output` task (`terraform output -json` → `report.sh`) (U3) | D-03, E-03 | JSON then table | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| M-09 | `refresh` + `destroy` tasks | M-03 | drift refresh; teardown | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| M-10 | Optional `up:<level>` targeted tasks (`-target=module.<level>`) with `deps:` order (U5) | M-07 | incremental bring-up works; documented caveat | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| M-11 | CI pipeline example (PR: preflight+init+lint+validate+test+plan+policy; main: up+output behind approval) (DL-12) | M-01..M-08, M-12, **N-02** | identical local/CI commands; secrets handling resolved (O-1) | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| M-12 | `lint` task (yamllint + `cue vet`) + `policy` task (`opa eval`/`conftest` on `terraform show -json`) (T5/T6/T9) | B-11, D-05, M-05 | both tasks run locally + CI; fail on violation | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| M-13 | Enable `.pre-commit-config.yaml` (`pre-commit install`); it runs the offline slice (hygiene + yamllint + `terraform_fmt`/tflint + `cue vet` + `opa check`) on commit | M-12 | `pre-commit run --all-files` green; hooks fire on commit | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

## EPIC N — Docs & hardening (S4)

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| N-01 | README: quickstart + **backend bootstrap** (storage acct chicken-egg, R-6) | M-03 | operator can go zero→plan | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| N-02 | Secrets handling decision + doc (env vars vs Key Vault data sources, O-1) | — | documented; no plaintext secrets; state not committed | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| N-03 | Provider version pinning + **schema verification pass** (R-3); `azapi` fallbacks where needed | I-13 | every §8 attribute verified vs pinned providers | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| N-04 | Kubelet identity + role-assignment ordering verification (R-5) | I-06 | test + live plan confirms shape/ordering | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| N-05 | Idempotency check: re-run `up` = no-change (AC-4) | all modules | second `up` shows no diff | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| N-06 | OpenTofu compatibility pass (DL-T6) | M-11 | `tofu validate`/`plan` works or gaps documented | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| N-07 | Acceptance-criteria checklist pass (AC-1..AC-10) | all | all AC ticked | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| N-08 | Fill this track's column in the shared `../COMPARISON.md` (authoring, provider coverage, validation, testing, LOC) | N-07 | Terraform data recorded in the comparison doc | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| N-09 | Author **`end-user-guide.md`** at the project root (operator guide, AC-10) | M-07, N-01 | covers install→configure→up→approve→connect→decommission→troubleshoot | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

## EPIC O — Lifecycle & human-in-loop (cross-cutting) (S0/S4)

> Cross-cutting: O-01..O-03 land in S0 with locals/validation/dispatch; O-04..O-08 land in S4 with orchestration. The `approve`/destroy-guard logic lives in `scripts/approve.sh` because HCL cannot inspect its own plan (R-7 data point).

| ID | Task | Deps | Acceptance | Est | Status | Reminder |
|---|---|---|---|---|---|---|
| O-01 | `lifecycle.tf`: resolve `lifecycle.{create,delete}` per scope (item→level→`defaults`) → `count` inputs; `enabled` = sugar (DL-16) | B-01 | correct resolution + precedence | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| O-02 | `precondition` gate: reject `create&&delete` conflict + decommission-dependents | O-01, B-03 | each → plan-time failure | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| O-03 | `count = create ? 1 : 0` across modules; retain via `terraform state rm` in `task retain` (NOT `removed {}` — measured mutually exclusive with a `count`-driven module block at O-03; see PRD DL-16) | O-01, E-01 | present/decommission/retain per DL-16 | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| O-04 | `scripts/approve.sh` (jq): `terraform show -json tfplan` → per-item rows (action/address/diff) | M-06 | rows rendered; JSON-driven (resource-agnostic) | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| O-05 | Prompts `y/n/a/q` + elevated destroy confirm (U8) + CI destroy-guard; `--partial` via `-target` | O-04 | approve/reject/abort; CI fails on unguarded destroy | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| O-06 | `humanInteraction` routing in `up` (approve vs `-auto-approve`); `decommission` task | O-05, M-07 | CI skips prompts; local prompts per item | 2 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| O-07 | `check` block + report surfacing **retained** resources (R-8) | O-03 | retained resources surfaced | 1 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |
| O-08 | Tests: conflict cases in `validation.tftest.hcl` + golden test for `approve.sh` | O-01..O-05 | assertions pass | 3 | Backlog | do not forget to do test-driven-development wherever appropriate and necessary. Also, wherever required/appropriate/necessary, use mock data to do test-driven-development. |

---

## Dependency snapshot (epic-level)

```mermaid
graph TD
    A["A Scaffold"] --> B["B Config/Validation"] --> E["E Root wiring"]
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
    I --> N["N Docs/Hardening/Adoption"]
    K --> N
    M --> N

    classDef normal fill:#8B5A2B,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    classDef pivot fill:#CC5500,stroke:#4A2F17,color:#FFFFFF,stroke-width:2px;
    class A,B,C,D,E,F,G,H,J,K,L,M,N normal; class I pivot;
```

> `bastion (J)`, `egress (H)`, `remote-dns (L)` are optional — implement after the required path (network→identity→aks). `aks (I)` is the pivot everything converges on. Task **N-08** contributes this track's data to the shared comparison (`../COMPARISON.md`).

---

## Definition of Done (project)
Mirror of PRD §18 — tick when all pass:
- [ ] AC-1 `task test` green (native `terraform test`) on all datasets; terratest runnable
- [ ] AC-2 `task plan` on example = PRD §7 resource set for enabled levels
- [ ] AC-3 Level toggles add/remove exactly their resources (egress toggle → `outbound_type` change → cluster **replacement** per DL-6, not a no-op)
- [ ] AC-4 Re-run `task up` = no-change plan
- [ ] AC-5 `task output` = JSON then table
- [ ] AC-6 Backend `azurerm`↔`local` works; `pg`/others rejected
- [ ] AC-7 Every negative dataset fails validation clearly
- [ ] AC-8 Lifecycle: create+delete conflict rejected; `delete:true` decommissions; `enabled:false`/retain does not destroy (DL-16)
- [ ] AC-9 Approval: `humanInteraction:true` prompts per item + aborts on reject; `false` applies non-interactively; destroy blocked without `confirmDestroy:true` (DL-18)
- [ ] AC-10 `end-user-guide.md` exists at the project root (install→configure→up→connect→decommission→troubleshoot)
