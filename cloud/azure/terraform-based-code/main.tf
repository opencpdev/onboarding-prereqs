# =============================================================================
# main.tf — root module wiring (E-01, DL-T5). Conditional instantiation via
# `count = enabled ? 1 : 0` (not `for_each`) keeps each module's address
# stable across enable/disable toggles, for clean diffs.
#
# Every module carries `depends_on = [terraform_data.validation,
# terraform_data.naming]`. Discovered while wiring G-03 (bad-missing-
# identity.yaml regressed): Terraform gives no ordering guarantee between
# independent graph nodes, so a malformed config could crash on a raw
# "Missing required argument"/"Unsupported attribute" error from a module's
# own resource evaluation BEFORE validation.tf's friendly precondition ever
# got a chance to run and report first. depends_on forces the validation
# gates to be evaluated (and, on failure, abort the plan) before any module
# is planned at all.
# =============================================================================

# O-03: module `count` reads the RESOLVED lifecycle intent, not raw `enabled`.
# `local.lifecycle_resolved[<level>].create` already folds in DL-16's precedence
# (level `lifecycle` > `enabled` sugar > `defaults`), so an explicit
# `lifecycle.create: false` now suppresses a level even when `enabled: true`.
# The old `try(local.<level>.enabled, false)` also swallowed a bare `enabled:`
# into `false`; the resolver is null-safe (O-01), so R-38 goes with it.
#
# WHAT THIS DOES **NOT** DO, measured and stated because an earlier version of
# this header claimed the opposite: it does NOT make `enabled: false` retain.
# Both the old and new expressions yield `count = 0` for a disabled level, and
# `count = 0` PLANS A DESTROY. Reverting one guard to the pre-O-03 form and
# re-planning on identical state produced a BYTE-IDENTICAL plan. What changed
# here is precedence and null-safety, not retain-vs-destroy.
# RETENTION COMES FROM `task retain` (scripts/retain.sh) removing the level from
# state BEFORE the plan runs -- then there is nothing left for `count = 0` to
# destroy. It is a deliberate two-step, and the order matters.
module "network" {
  source     = "./modules/network"
  count      = local.lifecycle_resolved["network"].create ? 1 : 0
  depends_on = [terraform_data.validation, terraform_data.naming]

  resource_group_name   = local.config.resourceGroup
  location              = local.config.location
  vnet_name             = try(local.network.vnet.name, null)
  vnet_address_prefixes = try(local.network.vnet.addressPrefixes, null)
  # R-31: multi-line RHS — tests/mutation_sweep.py cannot mutate this in place
  # without writing broken HCL, so it is not among the args the sweep can prove
  # (it IS in the denominator — the sweep counts every arg). No figures are
  # quoted here on purpose: L-02 added four passthroughs, which made the figures
  # recorded at R-31 stale on the day it landed. Read the current numbers off
  # `mutation_sweep.py --list` and its post-run COVERAGE line.
  # Its coverage lives in root_dispatch.all_levels_enabled_produces_real_outputs
  # (wiring.subnet_prefixes / subnet_delegations + the subnet SET check), and is
  # recorded in mutation_sweep.COVERED_ELSEWHERE so the sweep prints the citation
  # instead of leaving this arg silently uncounted.
  subnets = [
    # O-01/R-39: the ITEM-RESOLVED set, not the raw list. `local.items_kept`
    # applies `item -> level -> defaults` and drops anything resolving to
    # `create: false`; null-normalisation of the raw key lives there too, so
    # there is ONE definition of "is this item built" shared with the
    # preconditions that must agree with it.
    for s in local.items_kept["network.subnets"] : {
      name           = s.name
      address_prefix = s.addressPrefix
      delegation     = try(s.delegation, null)
    }
  ]
}

module "identity" {
  source     = "./modules/identity"
  count      = local.lifecycle_resolved["identity"].create ? 1 : 0
  depends_on = [terraform_data.validation, terraform_data.naming]

  resource_group_name     = local.rg_name
  location                = local.config.location
  control_plane_uami_name = try(local.identity.controlPlaneUami, null)
  kubelet_uami_name       = try(local.identity.kubeletUami, null)
  vnet_id                 = try(module.network[0].vnet_id, null)
  # R-31: multi-line RHS — not sweep-mutable in place, so not among the args the
  # sweep can prove (still in its denominator). Figures deliberately not quoted
  # here; read them off the tool.
  # Covered by root_dispatch.all_levels_enabled_produces_real_outputs
  # (wiring.role_assignment_roles["0"], wiring.role_assignment_scopes["0"] and
  # wiring.role_assignment_principal_ids["0"] — all three spelled out, because the
  # shorthand "scopes / principal_ids" names REAL BUT DIFFERENT outputs on
  # module.access, and check_refs.py cannot catch that collision); cited in
  # mutation_sweep.COVERED_ELSEWHERE. This is the DL-4/R-5 UAMI surface — the
  # scope must be the VNet and the principal the CONTROL-PLANE UAMI, not kubelet.
  role_assignments = [
    # O-01/R-39: item-resolved, see the `subnets` note above.
    for ra in local.items_kept["identity.roleAssignments"] : {
      role     = try(ra.role, null)
      assignee = try(ra.assignee, null)
      scope    = try(ra.scope, null)
    }
  ]
}

module "egress" {
  source     = "./modules/egress"
  count      = local.lifecycle_resolved["egress"].create ? 1 : 0
  depends_on = [terraform_data.validation, terraform_data.naming]

  resource_group_name     = local.rg_name
  location                = local.config.location
  firewall_public_ip_name = try(local.egress.firewallPublicIp, null)
  firewall_name           = try(local.egress.firewallName, null)
  firewall_subnet_id      = try(module.network[0].subnet_ids["AzureFirewallSubnet"], null)
  route_table_name        = try(local.egress.routeTable, null)
  # R-31: multi-line RHS — not sweep-mutable in place, so not among the args the
  # sweep can prove (still in its denominator). Figures deliberately not quoted
  # here; read them off the tool.
  # Covered by root_egress_dispatch.egress_enabled_wiring_resolves_to_real_network_subnet_ids,
  # which asserts each key against its OWN module.network subnet id (that per-key
  # form, not a bulk check, is what proves the for-map unswapped); cited in
  # mutation_sweep.COVERED_ELSEWHERE.
  associate_subnet_ids = {
    for name in try(local.egress.associateSubnets, []) :
    name => try(module.network[0].subnet_ids[name], null)
  }
}

module "aks" {
  source = "./modules/aks"
  count  = local.lifecycle_resolved["aks"].create ? 1 : 0
  # I-06/R-5/DL-4: explicit whole-module depends_on on identity — referencing
  # only module.identity[0]'s UAMI id OUTPUTS below does NOT wait for the
  # Network Contributor role assignment (a sibling resource inside that
  # module, not something the UAMI outputs depend on) to be effective before
  # cluster create, the classic Terraform-on-AKS ordering failure.
  depends_on = [terraform_data.validation, terraform_data.naming, module.identity]

  resource_group_name = local.rg_name
  location            = local.config.location
  cluster_name        = try(local.aks.name, null)
  dns_prefix          = try(local.aks.dnsPrefix, null)
  kubernetes_version  = try(local.aks.kubernetesVersion, null)
  # sku_tier is a fixed decision (PRD §8.4), not a config passthrough — the
  # YAML's aks.tier is lowercase ("standard") and wouldn't match azurerm's
  # "Standard" enum anyway. Uses the variable's own default.

  node_vm_size          = try(local.aks.nodeVmSize, null)
  node_count            = try(local.aks.nodeCount, null)
  zones                 = [for z in try(local.aks.zones, []) : tostring(z)]
  max_pods              = try(local.aks.maxPods, null)
  node_subnet_id        = try(module.network[0].subnet_ids[local.aks.nodeSubnet], null)
  autoscaling_enabled   = try(local.aks.autoscaler.enabled, false)
  autoscaling_min_count = try(local.aks.autoscaler.minCount, null)
  autoscaling_max_count = try(local.aks.autoscaler.maxCount, null)

  # I-03 adversarial-review finding: unlike sku_tier, aks.networkPlugin/
  # networkPluginMode/networkDataplane match azurerm's expected values
  # exactly (no case-transform barrier) — wiring them for real, with the
  # variables' PRD §8.4 values kept only as defaults for a config that omits
  # them. Leaving them hardcoded would silently ignore a real, matching
  # schema field, unlike outboundType (which has an explicit precondition +
  # "DERIVED, do not hand-set" doc comment for its own hardcode).
  network_plugin      = try(local.aks.networkPlugin, "azure")
  network_plugin_mode = try(local.aks.networkPluginMode, "overlay")
  network_data_plane  = try(local.aks.networkDataplane, "cilium")
  pod_cidr            = try(local.aks.podCidr, null)
  service_cidr        = try(local.aks.serviceCidr, null)
  dns_service_ip      = try(local.aks.dnsServiceIp, null)
  outbound_type       = local.outbound_type

  # apiServerSubnet: "" deliberately disables VNet Integration (PRD §9,
  # enforced at validation.tf) — resolve to a real subnet id only when set.
  apiserver_subnet_id = try(local.aks.apiServerSubnet, "") != "" ? try(module.network[0].subnet_ids[local.aks.apiServerSubnet], null) : null

  enable_azure_rbac      = try(local.aks.enableAzureRbac, true)
  admin_group_object_ids = try(local.aks.aadAdminGroupObjectIds, [])

  control_plane_uami_id  = try(module.identity[0].cp_uami_id, null)
  kubelet_uami_id        = try(module.identity[0].kubelet_uami_id, null)
  kubelet_uami_client_id = try(module.identity[0].kubelet_uami_client_id, null)
  kubelet_uami_object_id = try(module.identity[0].kubelet_uami_principal_id, null)

  local_account_disabled    = try(local.aks.disableLocalAccounts, true)
  oidc_issuer_enabled       = try(local.aks.enableOidcIssuer, true)
  workload_identity_enabled = try(local.aks.enableWorkloadIdentity, true)

  # admin_username has no matching config field (fixed default, see the
  # module variable's own doc). ssh_public_key is the file's CONTENTS —
  # validation.tf's own precondition already guarantees this path is
  # readable before this ever plans.
  ssh_public_key = file(pathexpand(local.config.sshPublicKeyPath))

  monitoring_enabled            = try(local.aks.addons.monitoring, false)
  log_analytics_workspace_id    = try(local.aks.addons.logAnalyticsWorkspaceId, null)
  azure_monitor_metrics_enabled = try(local.aks.addons.azureMonitorMetrics, false)

  upgrade_channel         = try(local.aks.upgradeChannel, null)
  node_os_upgrade_channel = try(local.aks.nodeOsUpgradeChannel, null)
}

module "bastion" {
  source     = "./modules/bastion"
  count      = local.lifecycle_resolved["bastion"].create ? 1 : 0
  depends_on = [terraform_data.validation, terraform_data.naming]

  resource_group_name = local.rg_name
  location            = local.config.location
  public_ip_name      = try(local.bastion.publicIp, null)
  bastion_name        = try(local.bastion.name, null)
  sku                 = try(local.bastion.sku, "Standard")
  tunneling_enabled   = try(local.bastion.enableTunneling, true)
  bastion_subnet_id   = try(module.network[0].subnet_ids["AzureBastionSubnet"], null)
}

module "access" {
  source     = "./modules/access"
  count      = local.lifecycle_resolved["access"].create ? 1 : 0
  depends_on = [terraform_data.validation, terraform_data.naming]

  cluster_id = try(module.aks[0].cluster_id, null)
  # R-31: multi-line RHS — not sweep-mutable in place, so not among the args the
  # sweep can prove (still in its denominator). Figures deliberately not quoted
  # here; read them off the tool.
  # Covered by root_egress_dispatch.egress_enabled_wiring_resolves_to_real_network_subnet_ids
  # — specifically its `wiring.roles[...]` / `wiring.principal_ids[...]` asserts,
  # which are the direct evidence for THIS arg. (An earlier version of this note
  # cited only the `wiring.scopes[...] == cluster_id` assert; that one is evidence
  # for the separate `cluster_id` passthrough — the same imprecise-citation class
  # this item fixed elsewhere.)
  # cited in mutation_sweep.COVERED_ELSEWHERE. K-02: the for_each is CONTENT-keyed,
  # so reordering input.yaml cannot destroy/recreate live cluster-admin bindings.
  aks_rbac_role_assignments = [
    # `try(x, [])` only traps ERRORS, so a schema-shaped-but-null key
    # (`aksRbacRoleAssignments:` with no value) passes through as null and
    # would yield "Iteration over null value" here (adversarial-review round-1
    # finding 4). Normalised explicitly.
    #
    # DEAD ON PLAN/APPLY, deliberately kept (round-2/3 verification): validation.tf's
    # non-empty precondition normalises the same value and fails FIRST, so the
    # plan aborts before this line is ever reached — reverting this half alone
    # stays green, and no fixture can make it reachable while that guard stands.
    # Kept for two cases where that guard is NOT in force (round-3 reviewer
    # refinement — reasoned, not measured, since verifying it needs a real
    # apply): (1) `terraform destroy` plans, which do NOT evaluate precondition
    # blocks, so an operator who blanks this key and destroys would reach this
    # line with the guard silent; (2) module reuse outside this root. The half
    # that is load-bearing on a normal plan is validation.tf's, covered by
    # bad_access_null_rbac_fails. Same shape as J-03's shadowed
    # `try(local.bastion.sku, "Standard")` fallback.
    # O-01/R-39: item-resolved. The null-normalisation reasoned about above now
    # lives in `local._lifecycle_item_lists`, which feeds this list -- the same
    # two cases (destroy plans, module reuse) are still covered, in one place
    # rather than one copy per consumer.
    for ra in local.items_kept["access.aksRbacRoleAssignments"] : {
      role            = ra.role
      group_object_id = ra.groupObjectId
    }
  ]

  # K-03 (DL-8): CA defaults to DISABLED — `try(..., false)` is the safe
  # direction here, and the module's own default is false too, so a missing
  # config block can never switch it on.
  conditional_access_enabled       = try(local.access.conditionalAccess.enabled, false)
  conditional_access_policy_name   = try(local.access.conditionalAccess.policyName, null)
  conditional_access_state         = try(local.access.conditionalAccess.state, "enabledForReportingButNotEnforced")
  conditional_access_group_id      = try(local.access.conditionalAccess.includeGroupObjectId, null)
  conditional_access_target_app_id = try(local.access.conditionalAccess.targetAppId, null)
}

module "remote_dns" {
  source = "./modules/remote_dns"
  # L-01: the level's guard. Same decision as H-01/egress, J-01/bastion and
  # K-01/access — `count` on the module CALL, not inside the module — so
  # "disabled => no resources" is a ROOT property, never provable in
  # tests/remote_dns.tftest.hcl. The LIVE proof is
  # run "disabled_dns_resolver_creates_no_resources" in its own file,
  # tests/remote_dns_disabled.tftest.hcl (L-05) — its own file because
  # `terraform test` skips every run after a failure in the same file, so a run
  # placed later in tests/root_dispatch.tftest.hcl is skip-masked under exactly
  # the mutation it exists to catch. Related dispatch runs live in
  # tests/root_dispatch.tftest.hcl; no count is quoted here because it has
  # already gone stale once.
  #
  # Disclosed residue: the `try(..., false)` DEFAULT is not falsifiable —
  # mutating it to `true` leaves the suite green. Classified, as R-30 requires:
  # an equivalent mutant today, because EVERY fixture in tests/data authors
  # `dnsResolver.enabled` explicitly and `cue vet` rejects its omission
  # (NO COUNT HERE IS LOAD-BEARING. The claim is "every fixture authors it",
  # which is a property of the set, not a tally, so nothing below needs updating
  # when a fixture lands. The stale version of this claim lived in exactly two
  # places, here and tracker-status.md's M-12 row, both reading "51" — a figure
  # that was correct when the sentence was written at 183fe77 and stayed correct
  # until 9312b27 took the set to 53. ("True only at 183fe77", as an earlier
  # draft put it, is a false universal: 51 also held at earlier commits.) An earlier retraction here said "three rows,
  # three different figures", conflating it with the separate `inboundEndpointName`
  # sentence in L-03's row: two different claims, not one claim in three places.
  # Derive the current state — this
  # command derives the CLAIM, not just a total, because a fixture that omitted
  # the key would show up as a `null` line and there are none:
  #   yq '.dnsResolver.enabled' tests/data/*.yaml | sort | uniq -c
  # An earlier recipe here was `grep -c '^  enabled:'`, which was WRONG: it
  # prints one count per level block per file and says nothing about dnsResolver.)
  # ("incomplete value bool"). It becomes REACHABLE, and then untested, if
  # DL-16's lifecycle-only authoring (named in inputs/schema.cue's header note
  # on why `enabled` is required on every level) is ever
  # supported — see the note on tracker-status.md's M-12 row.
  count      = local.lifecycle_resolved["remote_dns"].create ? 1 : 0
  depends_on = [terraform_data.validation, terraform_data.naming]

  resource_group_name = local.rg_name
  location            = local.config.location
  resolver_name       = try(local.dns_resolver.name, null)
  # PRD §8.7 "linked to the vnet". Reaches the resolver as the required
  # `virtual_network_id`; the `try(...)` mirrors every other cross-module id
  # here, since module.network is itself count-gated.
  vnet_id = try(module.network[0].vnet_id, null)

  # L-03 / DL-9: the endpoint's ip_configurations block must sit in the RESERVED
  # `...-resolver-inbound` subnet. Looked up BY NAME from the network level's
  # map, so this carries the operator's `dnsResolver.inboundSubnet` choice —
  # validation.tf already refuses a name absent from that map.
  #
  # The reserved `...-resolver-outbound` subnet IS created here — a pre-existing
  # DEVIATION from PRD.md:163/212, which say it is reserved but not provisioned,
  # because `input.example.yaml` and the fixtures declare it under
  # `network.subnets`. That is why its id is a legal same-typed wrong value, and
  # the DL-9 tests mutate to exactly that.
  inbound_endpoint_name = try(local.dns_resolver.inboundEndpointName, null)
  inbound_subnet_id     = try(module.network[0].subnet_ids[local.dns_resolver.inboundSubnet], null)
}
