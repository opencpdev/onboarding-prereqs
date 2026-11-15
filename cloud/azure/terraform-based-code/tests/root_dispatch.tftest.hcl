# =============================================================================
# tests/root_dispatch.tftest.hcl — R-07 (Epic-A-I-fixes, fixes E-01/E-02):
# root-level count-dispatch (`count = enabled ? 1 : 0`, main.tf) was proven
# for only 1 of 7 modules (egress, via tests/egress_dispatch.tftest.hcl) —
# network/identity/aks/bastion/access/remote_dns had NO root-level test at
# all; a fully broken count-gate for any of them would have gone undetected.
#
# Correction (adversarial review, round 1): this file originally claimed
# bastion/access/remote_dns couldn't be tested this way because their
# modules are still Epic J/K/L placeholders with zero real resources. That
# claim was FALSE and disproven by the reviewer via its own mutation test:
# modules/{bastion,access,remote_dns}/outputs.tf returned literal MOCK string
# outputs (e.g. "MOCK-bastion_id") at the time — all three have since been
# replaced by real attributes (J-04, K-04, L-04); derived: zero module outputs
# return a "MOCK-" literal today. The dispatch argument survives that change,
# and for a stronger reason than the original: outputs.tf's own root-level
# `try(module.X[0].output, null)` wrapper yields a DEFINITE null at count 0 for a
# COMPUTED attribute just as it did for a literal string, so the gate for all 7
# modules is testable either way.
#
# What did NOT survive is the original "with zero override_resource complexity
# (literal strings, not computed provider ids)": L-04 made remote_dns's exports
# computed provider ids, which is why three plan-mode `!= null` sites in this
# file had to be rewritten — each one, mutated back individually, errors with
# "Unknown condition value" (verified per-site, not inferred from the group).
# It is NOT why this file carries a `mock_resource "azurerm_subnet"` default.
# That block predates L-04, arriving in L-03's commit e793379 at line 41
# (`git show e793379:cloud/azure/terraform-based-code/tests/root_dispatch.tftest.hcl`)
# and absent one commit earlier — verified both ways, after a first draft of this
# very citation named the wrong commit. It exists for L-03's own reason: azurerm
# parses SUBNET ids client-side and mock_provider's random default does not
# parse. So the paragraph retracting one false claim asserted another; both are
# now measured.
#
# SIX of the seven levels are covered by the runs below. EGRESS is not, and the
# line this replaced ("All 7 are now covered below") was false the same way:
# egress is disabled in every fixture this file reaches, because enabling it
# breaks `command = plan` (route-table `for_each` over cross-module subnet ids
# unknown at plan — the H-03 issue). Its root dispatch lives in
# tests/egress_dispatch.tftest.hcl and tests/root_egress_dispatch.tftest.hcl,
# as this file's own note further down already says.
#
# Same angle as egress_dispatch.tftest.hcl: this tests the ROOT config's
# dispatch (module count + outputs.tf's try(...) null-safety), not the
# modules themselves — those already have their own thorough per-module
# test suites (network.tftest.hcl, identity.tftest.hcl, aks.tftest.hcl).
# =============================================================================

mock_provider "azurerm" {
  # L-03: azurerm parses the inbound endpoint's `ip_configurations.subnet_id`
  # CLIENT-SIDE, and mock_provider's default for a computed id is an
  # 8-character random string, so every dnsResolver-enabled run dies with
  # "parsing the Subnet ID: the number of segments didn't match". A well-formed
  # default at the PROVIDER level fixes it once for the whole file — measured as
  # load-bearing: removing it reproduces that error.
  #
  # This is a SHAPE, not an identity: every subnet not separately overridden gets
  # the SAME id. Runs that need to tell two subnets apart must override both —
  # `all_levels_enabled_produces_real_outputs` already overrides three, and those
  # comparisons are live.
  #
  # HAZARD: a comparison between two subnets where NEITHER side is overridden in
  # the consuming run is vacuous by construction.
  mock_resource "azurerm_subnet" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/mock-rg/providers/Microsoft.Network/virtualNetworks/mock-vnet/subnets/mock-subnet"
    }
  }
}

# K-03: modules/access now declares an azuread resource, so the provider is
# configured during plan even when the CA policy is count-gated to zero.
# Without this mock, every root-level run fails on Azure CLI authentication.
mock_provider "azuread" {}

run "all_levels_disabled_produces_null_outputs_everywhere" {
  # tests/data/all-levels-disabled.yaml: every one of the 7 top-level
  # `enabled` flags is false. Plan-only is enough — a disabled module's
  # output is a definite `null`, not a computed value needing apply/mocking.
  # No check.aks_apiserver_subnet_size advisory expected here (unlike every
  # other fixture in this suite): that check's own guard is `!aks.enabled ||
  # ...`, trivially satisfied when aks.enabled=false.
  command = plan

  variables {
    input_file = "tests/data/all-levels-disabled.yaml"
  }

  assert {
    condition     = output.rg_name == null && output.vnet_id == null && output.subnet_ids == null
    error_message = "network.enabled=false must not produce any network outputs"
  }

  assert {
    condition     = output.cp_uami_id == null && output.cp_uami_principal_id == null && output.cp_uami_client_id == null && output.kubelet_uami_id == null && output.kubelet_uami_principal_id == null && output.kubelet_uami_client_id == null
    error_message = "identity.enabled=false must not produce any identity outputs"
  }

  assert {
    condition     = output.cluster_id == null && output.private_fqdn == null && output.oidc_issuer_url == null && output.cluster_name == null && output.node_resource_group == null
    error_message = "aks.enabled=false must not produce any aks outputs"
  }

  assert {
    condition     = output.bastion_id == null && output.bastion_name == null
    error_message = "bastion.enabled=false must not produce any bastion outputs"
  }

  assert {
    condition     = output.rbac_assignment_ids == null && output.ca_policy_id == null
    error_message = "access.enabled=false must not produce any access outputs"
  }

  assert {
    # L-05: the `length(...) == 0` clause here is INERT, and that is measured, not
    # assumed. Under a broken guard this run aborts EARLIER with "Missing required
    # argument ... virtual_network_id" — network is off in this fixture, so
    # `try(module.network[0].vnet_id, null)` is null and the plan never reaches an
    # assertion. Kept because it is the correct thing to assert and costs nothing;
    # NOT counted as coverage. The live proof is
    # run "disabled_dns_resolver_creates_no_resources" in its own file.
    condition     = output.resolver_id == null && output.inbound_private_ip == null && length(module.remote_dns) == 0
    error_message = "dnsResolver.enabled=false must not produce any remote_dns outputs"
  }
}

run "all_levels_enabled_produces_real_outputs" {
  # tests/data/valid.yaml: network/identity/aks/bastion/access all enabled
  # (dnsResolver is off in valid.yaml — covered separately below since it
  # needs its own fixture). Uses apply — network/identity/aks's outputs are
  # Optional+Computed (real resource ids), unknown at plan time even under
  # mock_provider (learned in F-04/G-03/I-02). This used to add "bastion/access's
  # MOCK string outputs don't strictly need apply" — STALE since J-04/K-04/L-04
  # replaced every MOCK literal with a real attribute (derived: zero module
  # outputs return a "MOCK-" literal), and contradicted by this file's own header.
  # What does NOT follow from that: "all seven levels' outputs are computed now,
  # so apply is required for all of them" — claimed here once and FALSE. But the
  # first correction of it was ALSO false, in the more dangerous direction, and
  # both are recorded because the second is the subtler mistake.
  #
  # Measured from a CLEAN state (a plan-only run in its own file, checks absorbed
  # via `expect_failures`, so no prior apply can seed it):
  #   `rg_name`, `cluster_name`  -> KNOWN at plan ("Test assertion failed"),
  #      because they resolve to `azurerm_resource_group.this.name` and
  #      `azurerm_kubernetes_cluster.this.name`, which are CONFIGURED.
  #   `bastion_id`               -> UNKNOWN at plan ("Unknown condition value").
  #   `vnet_id`, `resolver_id`, `inbound_private_ip` -> UNKNOWN at plan.
  #
  # So the correction's claim that `bastion_id` "is still plan-evaluable under
  # mock_provider" was FALSE. It evaluates in the plan-mode run near the bottom
  # of this file ONLY because the two `command = apply` runs above it have
  # already created `module.bastion[0].azurerm_bastion_host.this` with an
  # override-supplied id — the value comes from this FILE'S SHARED STATE, not
  # from mock_provider. That is the identical ordering dependency already
  # recorded further down this file; the false sentence invoked that hazard in
  # its own last line while being an instance of it.
  #
  # Consequences for anyone editing this file: apply is required for
  # network/identity/aks's computed ids and for remote_dns's two exports; only
  # `rg_name` and `cluster_name` are plan-safe ON THEIR OWN when read for a
  # NON-NULL value; reading ANY output for `== null` on a level that is switched
  # off is also plan-safe, since `try(module.X[0].out, null)` at count 0 is a
  # definite null (proven: the bastion run extracted into its own file passes
  # while asserting `bastion_id == null`). The distinction matters because it is
  # what makes the disabled-side dispatch proofs plan-mode-able at all; and the
  # plan-mode
  # clauses reading `bastion_id` must stay BELOW the apply runs and must not be
  # split into another file.
  #
  # (Also corrected: the false version said this file "asserts all three
  # non-null" in those runs. Neither run does. Each asserts exactly TWO of the
  # three non-null — the ones belonging to levels it leaves ENABLED — plus SOME
  # of the nulls for the level it switches off. "Some", not all, and the
  # imprecision was flagged rather than left: it is all 2 of bastion's root
  # outputs in the bastion run, but only 3 of aks's 5 in the aks run
  # (`oidc_issuer_url` and `node_resource_group` are not null-asserted there).
  # Do not read this as a completeness guarantee — the risk it carries is
  # someone NOT adding coverage they believe already exists. Which two are
  # non-null differs per run. Derive rather than re-enumerate, since a
  # first attempt at this sentence listed one null per run and each run asserts
  # more than one:
  #   grep -A45 'run .bastion_disabled_while_every_other_level_is_on.' \
  #     tests/root_dispatch.tftest.hcl | grep -o 'output\.[a-z_]* [!=]= null'
  # -A45 because the asserts sit ~40 lines into the run; a first version of this
  # recipe used -A6 and returned NOTHING, which is the failure mode to watch for
  # in any shipped recipe — an empty result reads like "no matches" and is
  # indistinguishable from a real answer of zero unless you check.)
  #
  # Chained cross-module ids need override_resource here: mock_provider's
  # default random-string id for a computed attribute isn't a real Azure
  # resource-id shape, and downstream resources that consume it across a
  # module boundary (identity's role assignment scope = network's vnet_id;
  # aks's default_node_pool.vnet_subnet_id = network's subnet id) hit
  # azurerm's client-side ID-format parser, same root cause as H-03. Safe
  # to use here (only the 2nd run in this file — well inside the "works for
  # the first few runs per file" window from the H-05 cross-run bug).
  command = apply

  override_resource {
    target = module.network[0].azurerm_virtual_network.this
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet"
    }
  }

  override_resource {
    target = module.network[0].azurerm_subnet.this["opencp-dev-aks-nodepool1"]
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
    }
  }

  # I-04: aks's api_server_access_profile.subnet_id = network's apiserver
  # subnet id — same chained cross-module id issue as the node subnet above.
  override_resource {
    target = module.network[0].azurerm_subnet.this["opencp-dev-snet-apiserver"]
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-snet-apiserver"
    }
  }

  # I-06: aks's identity.identity_ids / kubelet_identity.user_assigned_identity_id
  # = identity module's UAMI ids — same chained cross-module id issue.
  override_resource {
    target = module.identity[0].azurerm_user_assigned_identity.control_plane
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-cp-uami"
    }
  }

  override_resource {
    target = module.identity[0].azurerm_user_assigned_identity.kubelet
    values = {
      id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-kubelet-uami"
      client_id    = "11111111-1111-1111-1111-111111111111"
      principal_id = "22222222-2222-2222-2222-222222222222"
    }
  }

  # I-12: cluster_id/private_fqdn/oidc_issuer_url are now REAL resource
  # attribute references (modules/aks/outputs.tf), not MOCK strings — same
  # chained-id override need as every other cross-module computed value in
  # this run, so the strengthened asserts below can check exact values
  # instead of just non-null.
  override_resource {
    target = module.aks[0].azurerm_kubernetes_cluster.this
    values = {
      id                  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ContainerService/managedClusters/opencp-dev-aks"
      private_fqdn        = "opencp-dev-aks-12345678.privatelink.westus2.azmk8s.io"
      oidc_issuer_url     = "https://westus2.oic.prod-aks.azure.com/00000000-0000-0000-0000-000000000000/11111111-1111-1111-1111-111111111111/"
      node_resource_group = "MC_opencp-dev-control-plane-opencp_opencp-dev-aks_westus2"
    }
  }

  # J-03: the bastion host consumes two chained ids — network's
  # AzureBastionSubnet and its own public IP — so both need realistic
  # override values or azurerm's client-side ID parser rejects
  # mock_provider's random strings (same H-03 root cause as every other
  # cross-module id in this run).
  override_resource {
    target = module.network[0].azurerm_subnet.this["AzureBastionSubnet"]
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/AzureBastionSubnet"
    }
  }

  # K-04: the access role-assignment id is computed, so the exact-value
  # assertion below needs a realistic override (same H-03 chained-id cause).
  override_resource {
    target = module.access[0].azurerm_role_assignment.aks_rbac["Azure Kubernetes Service RBAC Cluster Admin|00000000-0000-0000-0000-000000000000"]
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ContainerService/managedClusters/opencp-dev-aks/providers/Microsoft.Authorization/roleAssignments/dddddddd-0000-0000-0000-000000000009"
    }
  }

  override_resource {
    target = module.bastion[0].azurerm_bastion_host.this
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/bastionHosts/opencp-dev-bastion"
    }
  }

  override_resource {
    target = module.bastion[0].azurerm_public_ip.this
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/publicIPAddresses/opencp-dev-bastion-pip"
    }
  }

  variables {
    input_file = "tests/data/valid.yaml"
  }

  assert {
    condition     = output.rg_name != null && output.vnet_id != null && output.subnet_ids != null
    error_message = "network.enabled=true must produce real network outputs"
  }

  assert {
    condition     = output.cp_uami_id != null && output.cp_uami_principal_id != null && output.cp_uami_client_id != null && output.kubelet_uami_id != null && output.kubelet_uami_principal_id != null && output.kubelet_uami_client_id != null
    error_message = "identity.enabled=true must produce real identity outputs"
  }

  assert {
    # I-12: strengthened from a weak != null check (which passed trivially
    # against the old MOCK-string outputs) to exact-value equality against
    # the overridden REAL resource attributes, proving the root output ->
    # module output -> resource attribute chain is genuinely wired, not
    # just non-null by coincidence.
    condition     = output.cluster_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ContainerService/managedClusters/opencp-dev-aks" && output.private_fqdn == "opencp-dev-aks-12345678.privatelink.westus2.azmk8s.io" && output.oidc_issuer_url == "https://westus2.oic.prod-aks.azure.com/00000000-0000-0000-0000-000000000000/11111111-1111-1111-1111-111111111111/" && output.cluster_name == "opencp-dev-aks" && output.node_resource_group == "MC_opencp-dev-control-plane-opencp_opencp-dev-aks_westus2"
    error_message = "aks.enabled=true must produce real aks outputs matching the actual azurerm_kubernetes_cluster resource's id/private_fqdn/oidc_issuer_url/name/node_resource_group (PRD §8.4 full Exports list), not MOCK placeholders"
  }

  # J-04: strengthened from a weak != null check (trivially true against the old
  # "MOCK-bastion_id" literal, and still trivially true under a wiring bug) to
  # exact-value equality against the overridden real resource — the I-12
  # precedent. Also asserts bastion_name, PRD §8.5's other stated Export.
  assert {
    condition     = output.bastion_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/bastionHosts/opencp-dev-bastion" && output.bastion_name == "opencp-dev-bastion"
    error_message = "bastion.enabled=true must produce real bastion_id/bastion_name outputs from the actual azurerm_bastion_host resource, not MOCK placeholders"
  }

  # J-03 (R-29 discipline): the root->module passthroughs added with J-03 —
  # bastion.name / bastion.sku / bastion.enableTunneling, and the reserved
  # AzureBastionSubnet resolved by name from the network module. The subnet is
  # asserted against network's own real output so a wrong-subnet wiring bug is
  # caught, not merely a non-null one.
  assert {
    condition = (
      module.bastion[0].bastion_name == "opencp-dev-bastion" &&
      module.bastion[0].sku == "Standard" &&
      module.bastion[0].tunneling_enabled == true &&
      module.bastion[0].bastion_subnet_id == module.network[0].subnet_ids["AzureBastionSubnet"]
    )
    error_message = "bastion module wiring (name/sku/tunneling/AzureBastionSubnet) must come from the configured values in main.tf"
  }

  # R-29 (Epic-A-I-fixes): root->module passthrough WIRING proof. A 57-arg
  # mutation sweep over main.tf found 49 passthroughs in its two rounds (30, then
  # 19 more once the round-1 mutants were corrected to be semantically legal),
  # plus several more surfaced by adversarial review — see R-29's row in
  # reviewer-agent-first-synthesis-items-tracker.md for the authoritative
  # tally, kept there so this comment does not churn — where a wrong value was
  # silently accepted by the whole suite — each module's own tests hand-supply
  # these values, so they prove the RESOURCE and never main.tf's wiring. The
  # `wiring` outputs read the values back off the REAL resources, so these
  # assertions fail if main.tf sources any of them from the wrong config key.
  assert {
    condition = (
      module.network[0].wiring.resource_group_name == "opencp-dev-control-plane-opencp" &&
      module.network[0].wiring.location == "westus2" &&
      module.network[0].wiring.vnet_name == "opencp-dev-vnet" &&
      join(",", module.network[0].wiring.vnet_address_prefixes) == "10.68.18.0/24,10.68.19.0/24" &&
      module.network[0].wiring.subnet_delegations["opencp-dev-snet-dns-private-resolver-inbound"] == "Microsoft.Network/dnsResolvers" &&
      module.network[0].wiring.subnet_delegations["opencp-dev-aks-nodepool1"] == null &&
      module.network[0].wiring.subnet_prefixes["AzureFirewallSubnet"] == "10.68.18.0/26" &&
      module.network[0].wiring.subnet_prefixes["AzureBastionSubnet"] == "10.68.18.64/26" &&

      # R-29 round 3 (review findings 1+2): asserting only a couple of map
      # entries left two holes — the SET of subnets created was never checked
      # (silently dropping opencp-dev-snet-management or the outbound resolver
      # subnet stayed 79/0 green; only subnets some OTHER assert happened to
      # index were incidentally protected), and the load-bearing delegation was
      # not among the entries asserted. Dropping the apiserver subnet's
      # Microsoft.ContainerService/managedClusters delegation — the one DL-5 /
      # API Server VNet Integration actually requires — also stayed green.
      # Assert the whole collection: exact key set, then every delegation.
      join(",", sort(keys(module.network[0].subnet_ids))) == "AzureBastionSubnet,AzureFirewallSubnet,opencp-dev-aks-nodepool1,opencp-dev-aks-nodepool2,opencp-dev-snet-apiserver,opencp-dev-snet-dns-private-resolver-inbound,opencp-dev-snet-dns-private-resolver-outbound,opencp-dev-snet-management" &&
      length(module.network[0].wiring.subnet_delegations) == 8 &&
      module.network[0].wiring.subnet_delegations["opencp-dev-snet-apiserver"] == "Microsoft.ContainerService/managedClusters" &&
      module.network[0].wiring.subnet_delegations["opencp-dev-snet-dns-private-resolver-outbound"] == "Microsoft.Network/dnsResolvers" &&
      module.network[0].wiring.subnet_delegations["AzureFirewallSubnet"] == null
    )
    error_message = "network module wiring (rg/location/vnet name/vnet address prefixes/per-subnet delegations/per-subnet prefixes) must come from the configured values in main.tf"
  }

  assert {
    condition = (
      module.identity[0].wiring.resource_group_name == "opencp-dev-control-plane-opencp" &&
      module.identity[0].wiring.location == "westus2" &&
      module.identity[0].wiring.control_plane_uami_name == "opencp-dev-aks-cp-uami" &&
      module.identity[0].wiring.kubelet_uami_name == "opencp-dev-aks-kubelet-uami" &&
      module.identity[0].wiring.role_assignment_roles["Network Contributor|controlPlaneUami|vnet"] == "Network Contributor" &&
      module.identity[0].wiring.role_assignment_scopes["Network Contributor|controlPlaneUami|vnet"] == module.network[0].vnet_id &&
      module.identity[0].wiring.role_assignment_principal_ids["Network Contributor|controlPlaneUami|vnet"] == module.identity[0].cp_uami_principal_id
    )
    error_message = "identity module wiring (rg/location/both UAMI names/role-assignment scope, role and principal) must come from the configured values in main.tf"
  }

  assert {
    condition = (
      module.aks[0].wiring.resource_group_name == "opencp-dev-control-plane-opencp" &&
      module.aks[0].wiring.location == "westus2" &&
      module.aks[0].wiring.dns_prefix == "opencp-dev-aks" &&
      module.aks[0].wiring.kubernetes_version == "1.36.2" &&
      module.aks[0].wiring.node_vm_size == "Standard_D4s_v7" &&
      join(",", module.aks[0].wiring.zones) == "1,2,3" &&
      module.aks[0].wiring.max_pods == 250 &&
      module.aks[0].wiring.autoscaling_enabled == true &&
      module.aks[0].wiring.enable_azure_rbac == true &&
      module.aks[0].wiring.kubelet_uami_client_id == "11111111-1111-1111-1111-111111111111" &&
      module.aks[0].wiring.kubelet_uami_object_id == "22222222-2222-2222-2222-222222222222" &&
      module.aks[0].wiring.local_account_disabled == true &&
      module.aks[0].wiring.oidc_issuer_enabled == true &&
      module.aks[0].wiring.workload_identity_enabled == true &&
      module.aks[0].wiring.ssh_public_key == file("tests/data/dummy_id_ed25519.pub") &&
      module.aks[0].wiring.monitoring_enabled == true &&
      module.aks[0].wiring.azure_monitor_metrics_enabled == true &&
      module.aks[0].wiring.node_count == 3 &&
      module.aks[0].wiring.autoscaling_min_count == 3 &&
      module.aks[0].wiring.autoscaling_max_count == 10 &&
      module.aks[0].wiring.network_plugin == "azure" &&
      module.aks[0].wiring.network_plugin_mode == "overlay" &&
      module.aks[0].wiring.network_data_plane == "cilium" &&
      module.aks[0].wiring.pod_cidr == "172.16.0.0/13" &&
      module.aks[0].wiring.service_cidr == "172.24.0.0/14" &&
      module.aks[0].wiring.dns_service_ip == "172.24.0.10" &&
      module.aks[0].wiring.upgrade_channel == "stable" &&
      module.aks[0].wiring.node_os_upgrade_channel == "NodeImage" &&
      module.aks[0].wiring.log_analytics_workspace_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.OperationalInsights/workspaces/opencp-dev-law" &&
      join(",", module.aks[0].wiring.admin_group_object_ids) == "00000000-0000-0000-0000-000000000000" &&

      # Cross-module id wiring — asserted against the OTHER module's real
      # output, so swapping node<->apiserver subnet or cp<->kubelet UAMI is
      # caught. The UAMI pair is the DL-4/R-5 guarantee I-06 exists to protect;
      # the adversarial review proved a straight swap of the two left the whole
      # 79-test suite green before these four lines existed.
      module.aks[0].wiring.node_subnet_id == module.network[0].subnet_ids["opencp-dev-aks-nodepool1"] &&
      module.aks[0].wiring.apiserver_subnet_id == module.network[0].subnet_ids["opencp-dev-snet-apiserver"] &&
      join(",", module.aks[0].wiring.control_plane_uami_ids) == module.identity[0].cp_uami_id &&
      module.aks[0].wiring.kubelet_uami_id == module.identity[0].kubelet_uami_id
    )
    error_message = "aks module wiring (33 fields; the R-29 sweep proved these root passthroughs were silently accepting wrong values, incl. a cp<->kubelet UAMI swap) must come from the configured values in main.tf"
  }

  # J-02 (adversarial-review finding, round 1): the root->module passthroughs
  # added with J-02 (main.tf: public_ip_name/resource_group_name/location) had
  # ZERO coverage — modules/bastion's own tests hand-supply those values, so
  # they prove the module, never the WIRING. Proven live: swapping
  # `local.bastion.publicIp` for `local.bastion.name` at the root left the
  # whole suite green, silently creating the PIP under the Bastion HOST's name
  # (and colliding with J-03's host). Same class R-10 was created to close for
  # egress; same fix — module pass-through outputs asserted from the root.
  # valid.yaml deliberately has distinct values (name: opencp-dev-bastion vs
  # publicIp: opencp-dev-bastion-pip), so this assertion discriminates the swap.
  assert {
    condition     = module.bastion[0].public_ip_name == "opencp-dev-bastion-pip"
    error_message = "bastion public IP name must come from bastion.publicIp, not bastion.name or a hardcoded value"
  }

  assert {
    condition     = module.bastion[0].public_ip_resource_group_name == "opencp-dev-control-plane-opencp" && module.bastion[0].public_ip_location == "westus2"
    error_message = "bastion public IP must be wired to config.resourceGroup/config.location from the root (hardcode detection for these two lives in the dnsresolver discriminator run, whose fixture carries distinct values)"
  }

  # K-04: strengthened from a weak != null check (trivially true against the old
  # "MOCK-rbac_assignment_id" literal, and STILL trivially true under a real
  # wiring bug once the output became real) to exact-value equality against the
  # overridden resource — the I-12 precedent. valid.yaml has CA off, so
  # ca_policy_id must be null here; the enabled path is asserted in the
  # ca-enabled run below.
  assert {
    condition     = output.rbac_assignment_ids == ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ContainerService/managedClusters/opencp-dev-aks/providers/Microsoft.Authorization/roleAssignments/dddddddd-0000-0000-0000-000000000009"] && output.ca_policy_id == null
    error_message = "access.enabled=true must expose the REAL role-assignment id (not a MOCK literal), and ca_policy_id must be null while CA is off"
  }

  # K-02 (R-29 discipline, applied up front rather than retrofitted): the
  # root->module passthroughs added with K-02. `scopes` is asserted against the
  # aks module's OWN cluster_id output, not a literal, so wiring the scope to
  # the wrong resource is caught. Role/principal/type/count are asserted from
  # valid.yaml's single configured assignment.
  assert {
    condition = (
      module.access[0].wiring.assignment_count == 1 &&
      module.access[0].wiring.scopes["Azure Kubernetes Service RBAC Cluster Admin|00000000-0000-0000-0000-000000000000"] == module.aks[0].cluster_id &&
      module.access[0].wiring.roles["Azure Kubernetes Service RBAC Cluster Admin|00000000-0000-0000-0000-000000000000"] == "Azure Kubernetes Service RBAC Cluster Admin" &&
      module.access[0].wiring.principal_ids["Azure Kubernetes Service RBAC Cluster Admin|00000000-0000-0000-0000-000000000000"] == "00000000-0000-0000-0000-000000000000" &&
      module.access[0].wiring.principal_types["Azure Kubernetes Service RBAC Cluster Admin|00000000-0000-0000-0000-000000000000"] == "Group"
    )
    error_message = "access module wiring (assignment count, cluster scope, role, group principal id, principal_type) must come from the configured values in main.tf"
  }

  # K-03 (DL-8), the safety-critical assertion: valid.yaml has
  # conditionalAccess.enabled = false, so NO policy may exist. This is the
  # end-to-end version of the module-level test — it proves the root's own
  # `try(..., false)` default is safe, not just the module's.
  assert {
    condition     = module.access[0].wiring.ca_policy_count == 0
    error_message = "conditionalAccess.enabled=false must create NO Conditional Access policy end-to-end (DL-8: disabled by default)"
  }

  # I-11 (DL-6): egress.enabled=false here (valid.yaml) — the REAL
  # azurerm_kubernetes_cluster.network_profile.outbound_type must reflect
  # "loadBalancer" end-to-end through root main.tf's local.outbound_type
  # wiring, not just at the locals/module-in-isolation level (R-05/I-03
  # already proved those separately, but never the full root-to-resource
  # chain with a real apply).
  assert {
    condition     = module.aks[0].outbound_type == "loadBalancer"
    error_message = "module.aks[0].outbound_type must be \"loadBalancer\" end-to-end when egress.enabled=false (DL-6)"
  }

  # + the same expected /28 advisory as every other valid.yaml-derived run —
  # its apiServerSubnet is deliberately /28 (Azure's documented minimum).
  expect_failures = [check.aks_apiserver_subnet_size]
}

run "ca_policy_id_is_exposed_at_root_when_policy_exists" {
  # K-04 (review finding 1). Needs the FULL override set that
  # all_levels_enabled_produces_real_outputs carries — a bare apply run fails
  # earlier, on identity's role-assignment scope.
  #
  # DO NOT "clean up" these ten inherited blocks on the evidence of a green
  # suite (round-2 reviewer measured this, and nearly mis-called it): in this
  # run's current POSITION, `terraform test` shares one state per file and the
  # preceding apply run has already populated it, so dropping any block — or
  # all ten — still passes. They are load-bearing only in isolation or if this
  # run is reordered, both of which were verified. The suite therefore cannot
  # detect their accidental deletion; that gap is stated here rather than
  # papered over.
  command = apply

  # K-04 (review finding 1): the root `ca_policy_id` output added in this round
  # was itself UNCOVERED — hardcoding it to null left the suite 111/111 green,
  # because every root assertion expected `== null` (valid.yaml has CA off).
  # Third recurrence of the class that bit twice in K-03. This override makes an
  # exact-value assertion possible on the only fixture where a policy exists.
  override_resource {
    target = module.access[0].azuread_conditional_access_policy.this[0]
    values = {
      id = "eeeeeeee-0000-0000-0000-00000000000a"
    }
  }

  override_resource {
    target = module.network[0].azurerm_virtual_network.this
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet"
    }
  }
  override_resource {
    target = module.network[0].azurerm_subnet.this["opencp-dev-aks-nodepool1"]
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
    }
  }
  override_resource {
    target = module.network[0].azurerm_subnet.this["opencp-dev-snet-apiserver"]
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-snet-apiserver"
    }
  }
  override_resource {
    target = module.identity[0].azurerm_user_assigned_identity.control_plane
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-cp-uami"
    }
  }
  override_resource {
    target = module.identity[0].azurerm_user_assigned_identity.kubelet
    values = {
      id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-kubelet-uami"
      client_id    = "11111111-1111-1111-1111-111111111111"
      principal_id = "22222222-2222-2222-2222-222222222222"
    }
  }
  override_resource {
    target = module.aks[0].azurerm_kubernetes_cluster.this
    values = {
      id                  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ContainerService/managedClusters/opencp-dev-aks"
      private_fqdn        = "opencp-dev-aks-12345678.privatelink.westus2.azmk8s.io"
      oidc_issuer_url     = "https://westus2.oic.prod-aks.azure.com/00000000-0000-0000-0000-000000000000/11111111-1111-1111-1111-111111111111/"
      node_resource_group = "MC_opencp-dev-control-plane-opencp_opencp-dev-aks_westus2"
    }
  }
  override_resource {
    target = module.network[0].azurerm_subnet.this["AzureBastionSubnet"]
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/AzureBastionSubnet"
    }
  }
  override_resource {
    target = module.access[0].azurerm_role_assignment.aks_rbac["Azure Kubernetes Service RBAC Cluster Admin|00000000-0000-0000-0000-000000000000"]
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ContainerService/managedClusters/opencp-dev-aks/providers/Microsoft.Authorization/roleAssignments/dddddddd-0000-0000-0000-000000000009"
    }
  }
  override_resource {
    target = module.bastion[0].azurerm_bastion_host.this
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/bastionHosts/opencp-dev-bastion"
    }
  }
  override_resource {
    target = module.bastion[0].azurerm_public_ip.this
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/publicIPAddresses/opencp-dev-bastion-pip"
    }
  }

  variables {
    input_file = "tests/data/ca-enabled.yaml"
  }

  assert {
    condition     = output.ca_policy_id == "eeeeeeee-0000-0000-0000-00000000000a"
    error_message = "root ca_policy_id must expose the REAL policy id when a policy exists — a hardcoded null or a wrong module attribute must fail here"
  }

  # + the same expected /28 advisory as every other valid.yaml-derived fixture.
  expect_failures = [check.aks_apiserver_subnet_size]
}

run "access_level_gate_beats_conditional_access_subfeature_gate" {
  # K-05: the Acceptance ("CA absent when disabled; report-only when enabled")
  # was already met by the K-03 runs, so a consolidated run would have been
  # ceremony with zero marginal detection — the J-05 outcome, which the
  # adversarial review made me disclose. Auditing for what was NOT covered
  # instead turned up a genuine gap: TWO independent gates exist — K-01's
  # module-level `count` on access.enabled and K-03's internal `count` on
  # conditionalAccess.enabled — and no fixture pinned which one wins when they
  # disagree. The level gate must, or a disabled access level could still
  # create the repo's highest-blast-radius resource.
  command = plan

  variables {
    input_file = "tests/data/ca-on-access-off.yaml"
  }

  assert {
    condition = output.rbac_assignment_ids == null && output.ca_policy_id == null
    # NOTE (review finding 5): these two clauses are NOT independently
    # falsifiable — both outputs are gated by the same module `count`, so any
    # gate leak moves them together. The session rule is "check every clause
    # individually"; this assertion cannot satisfy it by construction, which is
    # stated here rather than left implied.
    error_message = "access.enabled=false must suppress the whole level, including a conditionalAccess block that is itself enabled (K-01 gate beats the K-03 sub-feature gate)"
  }

  # + the same expected /28 advisory as every other valid.yaml-derived fixture.
  expect_failures = [check.aks_apiserver_subnet_size]
}

run "conditional_access_defaults_off_when_config_omits_the_block" {
  # K-03 (DL-8), safety-critical default path. Mutation-proven at the time:
  # flipping the ROOT fallback `try(..., false)` to `true` stayed fully green,
  # because every other fixture sets `enabled` explicitly. That default is the
  # single line standing between "CA is opt-in" and "CA is created for any
  # config that never mentions it" — exactly the J-03 enableTunneling lesson,
  # here on the resource that can lock admins out of the cluster's Entra app.
  command = plan

  variables {
    input_file = "tests/data/ca-omitted.yaml"
  }

  assert {
    condition     = module.access[0].wiring.ca_policy_count == 0
    error_message = "omitting the conditionalAccess block entirely must create NO policy — the root default must be false (DL-8)"
  }

  expect_failures = [check.aks_apiserver_subnet_size]
}

run "conditional_access_state_defaults_to_report_only" {
  # K-03 (DL-8), the other half of the same class: with `state` omitted the
  # ROOT fallback must yield report-only. Mutation-proven when written: changing
  # that fallback stayed green before this run existed. (The specific mutation
  # used then — to "enabled" — is now itself illegal per the narrowed enum; the
  # live regression value is against any other fallback drift, e.g. to
  # "disabled", which this run still catches.)
  command = plan

  variables {
    input_file = "tests/data/ca-state-omitted.yaml"
  }

  assert {
    condition     = module.access[0].wiring.ca_policy_count == 1 && module.access[0].wiring.ca_state == "enabledForReportingButNotEnforced"
    error_message = "omitting conditionalAccess.state must default to REPORT-ONLY, never to an enforced policy (DL-8)"
  }

  # K-03 (review finding 4): hardcoding a root passthrough to ca-enabled.yaml's
  # own values was undetectable — "distinct from valid.yaml" is not the R-01
  # standard once a second fixture reaches the same path. Each enabled-path
  # fixture is distinct on the AXIS it exists to falsify: this one carries
  # valid.yaml's CA ids (discriminating policyName/group/targetAppId against
  # ca-enabled.yaml), while ca-state-disabled.yaml discriminates `state`.
  assert {
    condition = (
      module.access[0].wiring.ca_display_name == "openCP-AKS-require-compliant-device" &&
      join(",", module.access[0].wiring.ca_target_app) == "6dae42f8-4368-4678-94ff-3960e28e3630" &&
      join(",", module.access[0].wiring.ca_group) == "00000000-0000-0000-0000-000000000000"
    )
    error_message = "CA policyName/targetAppId/includeGroupObjectId must READ their config keys — hardcoding to ca-enabled.yaml's values must fail here"
  }

  expect_failures = [check.aks_apiserver_subnet_size]
}

run "conditional_access_state_passthrough_is_read_not_defaulted" {
  # K-03 (review finding 4a/b/c): with every fixture carrying the report-only
  # value, hardcoding the root `state` passthrough to that literal — or
  # deleting the line so the default supplied it — was undetectable. This
  # fixture uses the other LEGAL non-enforcing state, so both mutations fail.
  command = plan

  variables {
    input_file = "tests/data/ca-state-disabled.yaml"
  }

  assert {
    condition     = module.access[0].wiring.ca_policy_count == 1 && module.access[0].wiring.ca_state == "disabled"
    error_message = "conditionalAccess.state must be READ from config — a hardcoded or dropped passthrough would yield the report-only default and fail here"
  }

  expect_failures = [check.aks_apiserver_subnet_size]
}

run "conditional_access_enabled_is_report_only_end_to_end" {
  # K-03 (DL-8) Acceptance, enabled half: "created only when enabled;
  # state=report-only; targetAppId param". valid.yaml has CA off (proven absent
  # in the run above). THREE fixtures reach the enabled path — this one,
  # ca-state-omitted.yaml and ca-state-disabled.yaml — and each is distinct on
  # the AXIS it exists to falsify, not across the board: ca-state-omitted
  # carries valid.yaml's ids (so it discriminates policyName/group/targetAppId
  # against this one), and ca-state-disabled differs from this one ONLY in
  # `state` (so it discriminates that). Per-axis distinctness, not "distinct
  # from valid.yaml", is what makes each root passthrough falsifiable.
  command = plan

  variables {
    input_file = "tests/data/ca-enabled.yaml"
  }

  assert {
    condition     = module.access[0].wiring.ca_policy_count == 1
    error_message = "conditionalAccess.enabled=true must create exactly one policy"
  }

  assert {
    condition     = module.access[0].wiring.ca_state == "enabledForReportingButNotEnforced"
    error_message = "CA must be created REPORT-ONLY (DL-8) — an enforced policy can lock admins out of the cluster's Entra app"
  }

  assert {
    condition     = module.access[0].wiring.ca_display_name == "opencp-ca-fixture-policy"
    error_message = "CA display_name must READ access.conditionalAccess.policyName, not emit a hardcoded name"
  }

  assert {
    condition     = join(",", module.access[0].wiring.ca_target_app) == "bbbbbbbb-1111-2222-3333-444444444444"
    error_message = "CA included_applications must READ access.conditionalAccess.targetAppId (the Acceptance's \"targetAppId param\"), not a hardcoded app id"
  }

  assert {
    condition     = join(",", module.access[0].wiring.ca_group) == "aaaaaaaa-1111-2222-3333-444444444444"
    error_message = "CA included_groups must READ access.conditionalAccess.includeGroupObjectId, not a hardcoded group"
  }

  # + the same expected /28 advisory as every other valid.yaml-derived fixture.
  expect_failures = [check.aks_apiserver_subnet_size]
}

run "bastion_tunneling_defaults_on_when_config_omits_it" {
  # J-03, review round-2 finding 2: `enableTunneling` is OPTIONAL in
  # inputs/schema.cue and is NOT in the required-keys precondition, so an
  # operator may legally omit it — yet every other fixture sets it explicitly,
  # leaving the DEFAULT path with zero coverage. Mutation-proven at the time:
  # flipping either the root fallback (main.tf) or the module default
  # (modules/bastion/variables.tf) from true to false stayed fully green.
  # A tunneling-disabled Bastion cannot do the one thing it exists for —
  # DL-7 specifies no jumpbox, and there is no VM anywhere in this repo.
  command = plan

  variables {
    input_file = "tests/data/bastion-default-tunneling.yaml"
  }

  assert {
    condition     = module.bastion[0].tunneling_enabled == true
    error_message = "omitting bastion.enableTunneling must still yield a tunneling-ENABLED bastion (J-03 Acceptance \"tunneling on\", default case)"
  }

  # + the same expected /28 advisory as every other valid.yaml-derived fixture.
  expect_failures = [check.aks_apiserver_subnet_size]
}

run "dnsresolver_enabled_produces_real_outputs" {
  # tests/data/dnsresolver-enabled.yaml: started life as a copy of valid.yaml
  # with only dnsResolver.enabled flipped to true. It has since become this
  # suite's R-01 DISCRIMINATOR fixture: it deliberately carries values distinct
  # from every other fixture (config.location/resourceGroup, bastion
  # name/publicIp/sku/enableTunneling, identity UAMI names, aks dnsPrefix and
  # four aks booleans) precisely so that a root passthrough which is HARDCODED
  # or silently DROPPED is detectable — neither is catchable against fixtures
  # that all share the conventional values. Do not "normalise" it back.
  # L-04 made remote_dns's two EXPORTS real computed attributes, so the
  # null/non-null checks that used to be plan-safe here no longer are — see the
  # clause below, which is why this run now asserts module instantiation instead.
  #
  # L-02: the added `wiring.vnet_id == module.network[0].vnet_id` clause compares
  # two COMPUTED attributes, which plain plan cannot evaluate. It first shipped
  # relying on an earlier `command = apply` run in this file having populated
  # state — an R-26/R-27 ordering dependency documented only in a comment. Review
  # rightly preferred a mechanical guarantee over a comment, and an
  # `override_resource ... override_during = plan` on the VNet was tried. It was
  # REMOVED again after measurement, because it did not do the job and quietly
  # made things worse:
  #   - in situ it is INERT — deleting the whole override block leaves the suite
  #     116/116, so the compared value still comes from the earlier apply run;
  #   - in an ISOLATED file the override does supply the id, but then
  #     `module.network[0].vnet_id` IS exactly the override literal, so
  #     hardcoding main.tf's passthrough to that literal PASSES. It converted an
  #     ordering error into a silently weaker assertion.
  # `command = apply` without an override is not an alternative either: azurerm's
  # ARM-id parser rejects mock_provider's generated vnet id at
  # modules/remote_dns/main.tf ("Segment 0 - not found").
  #
  # So the honest statement is the one the tree actually supports: this clause
  # depends on an earlier `command = apply` run in THIS file having populated
  # state. Two apply runs precede it, so which one supplies the value is not
  # proven — but `all_levels_enabled_produces_real_outputs` is the FIRST, at the
  # top of the file, which is what makes the directive below sufficient. Do not move this run above it, and do not
  # assume the clause survives a file split — the failure mode is a LOUD
  # "Unknown condition value" error, never a silent pass.
  #
  # Load-bearing note: `vnet_id`'s coverage does NOT rest on this clause.
  # `mutation_sweep --module remote_dns` proves it one-sidedly (4/4), and
  # mutating the passthrough to a different legal ARM id is CAUGHT here.
  command = plan

  variables {
    input_file = "tests/data/dnsresolver-enabled.yaml"
  }

  assert {
    # L-04 changed what is provable HERE. Both exports are now COMPUTED resource
    # attributes, so at plan they are unknown and `!= null` errors with "Unknown
    # condition value" — measured. The enabled-side proof therefore moved to the
    # apply-mode tests/remote_dns_root.tftest.hcl, which asserts `resolver_id`
    # against the resolver's own attribute and discriminates
    # `inbound_private_ip` from every sibling it could be mis-pointed at.
    #
    # What remains plan-safe and worth asserting here is the level's own
    # dispatch: with dnsResolver ENABLED the module is instantiated, which the
    # wiring clauses below prove. The disabled-side `== null` proofs are
    # unaffected — outputs.tf's `try(module.remote_dns[0]...)` yields a DEFINITE
    # null at count = 0, not an unknown.
    condition     = length(module.remote_dns) == 1
    error_message = "dnsResolver.enabled=true must instantiate the remote_dns module"
  }

  # L-02: remote_dns's four root passthroughs, asserted through the module's
  # `wiring` output (R-10/R-29 — a root test cannot read a module's internal
  # resource attributes). This fixture is the R-01 discriminator, so its
  # resourceGroup and location are deliberately NOT the conventional values: a
  # hardcoded or dropped passthrough fails here.
  assert {
    condition = (
      module.remote_dns[0].wiring.resolver_name == "opencp-dev-dnsres-resolver" &&
      module.remote_dns[0].wiring.resource_group_name == "opencp-dev-dnsres-rg" &&
      module.remote_dns[0].wiring.location == "eastus2" &&
      module.remote_dns[0].wiring.vnet_id == module.network[0].vnet_id &&

      # L-03. Both are plain strings, so they are plan-safe here, and this
      # fixture makes the endpoint NAME distinct (R-01) so a hardcode to the
      # conventional value fails. The endpoint LOCATION is asserted because
      # otherwise it has no falsifiable coverage anywhere — the key above is the
      # RESOLVER's location, and the module tests supply one value for both.
      #
      # DL-9's SUBNET assertion is NOT here: the `mock_resource` default gives
      # every non-overridden subnet one id, and a per-instance override cannot
      # fix that in THIS file because an earlier apply run has already CREATED
      # those subnets — `override_resource` only supplies values for resources
      # being created. That is harness masking, not a limit of the mechanism.
      # DL-9 is proven in tests/remote_dns_root.tftest.hcl instead.
      module.remote_dns[0].wiring.inbound_endpoint_name == "opencp-dev-dnsres-inbound-ep" &&
      module.remote_dns[0].wiring.inbound_endpoint_location == "eastus2"
    )
    error_message = "remote_dns wiring (resolver name/rg/location, the VNet it is linked to, and the inbound endpoint name + location) must come from the configured values in main.tf"
  }

  # J-02, R-01 lesson applied at the ROOT boundary (self-caught while verifying
  # the round-1 fix): the assertion added to the run above uses valid.yaml,
  # whose bastion.publicIp IS the conventional "opencp-dev-bastion-pip" — so it
  # catches a publicIp->name SWAP but could never catch the root being hardcoded
  # to that same conventional string (mutation-confirmed: that one stayed
  # green). This fixture's publicIp is deliberately distinct from every other
  # fixture in the suite, making the passthrough genuinely falsifiable.
  assert {
    condition     = module.bastion[0].public_ip_name == "opencp-dev-dnsres-bastion-pip"
    error_message = "bastion public IP name must READ bastion.publicIp, not emit a hardcoded conventional name"
  }

  # R-29 (adversarial-review finding 3): the wiring assertions in the run above
  # compare against valid.yaml's CONVENTIONAL literals, so they catch a SWAP
  # but not a HARDCODE — the same R-01 trap that bit J-02's own fix. This
  # fixture carries deliberately DISTINCT values for a representative subset,
  # making those seven (3 names + 4 booleans) genuinely hardcode-proof. The remaining fields asserted
  # off valid.yaml stay swap-proof but hardcode-vulnerable; that residual is
  # disclosed explicitly in R-29's row rather than left silent.
  assert {
    condition = (
      module.identity[0].wiring.control_plane_uami_name == "opencp-dev-dnsres-cp-uami" &&
      module.identity[0].wiring.kubelet_uami_name == "opencp-dev-dnsres-kubelet-uami" &&
      module.aks[0].wiring.dns_prefix == "opencp-dev-dnsres-aks" &&

      # R-29 round 2 (reviewer's tier-3 residual): these four aks args have a
      # module default EQUAL to valid.yaml's value, so simply DELETING the
      # passthrough line from main.tf left the suite green — the sharpest form
      # of the hardcode class. This fixture sets all four to their non-default
      # value, so a dropped or hardcoded arg now fails here.
      module.aks[0].wiring.enable_azure_rbac == false &&
      module.aks[0].wiring.local_account_disabled == false &&
      module.aks[0].wiring.oidc_issuer_enabled == false &&
      module.aks[0].wiring.workload_identity_enabled == false &&

      # J-03: same dropped-arg class — bastion's `sku` and `tunneling_enabled`
      # module defaults ("Standard"/true) equal valid.yaml's values, so
      # deleting either passthrough from main.tf was undetectable. This fixture
      # sets both non-default, so a dropped or hardcoded arg now fails here.
      module.bastion[0].sku == "Premium" &&
      module.bastion[0].tunneling_enabled == false &&

      # J-03 (review finding 1): `bastion_name` is a NEW root passthrough with
      # the same tier-3 property — every other fixture uses the identical
      # "opencp-dev-bastion", so a pure hardcode was undetectable. Caught here.
      module.bastion[0].bastion_name == "opencp-dev-dnsres-bastion" &&

      # J-02/J-03 (review findings 3 + round-2 finding 1): config.resourceGroup
      # and config.location are passed to EVERY module (10 passthroughs across
      # network/identity/egress/aks/bastion) and every fixture used the same two
      # values, so hardcoding either at the root was undetectable despite the
      # error message claiming otherwise. This fixture carries distinct values
      # and the clauses below cover all 8 of them that this fixture reaches;
      # egress's 2 are covered in root_egress_dispatch.tftest.hcl, which uses
      # its own fixture (egress is disabled in this one).
      module.bastion[0].public_ip_resource_group_name == "opencp-dev-dnsres-rg" &&
      module.bastion[0].public_ip_location == "eastus2" &&
      module.network[0].wiring.resource_group_name == "opencp-dev-dnsres-rg" &&
      module.network[0].wiring.location == "eastus2" &&
      module.aks[0].wiring.location == "eastus2" &&
      module.aks[0].wiring.resource_group_name == "opencp-dev-dnsres-rg" &&
      module.identity[0].wiring.resource_group_name == "opencp-dev-dnsres-rg" &&
      module.identity[0].wiring.location == "eastus2"
    )
    error_message = "identity UAMI names + rg/location, aks dns_prefix + rg/location, the four default-equal aks booleans, bastion name/sku/tunneling, and network rg/location must READ their config keys — not emit hardcoded conventional values, and not be silently droppable from main.tf"
  }

  # + the same expected /28 advisory as every other valid.yaml-derived run,
  # + the I-09 oms_agent-without-workspace advisory (this fixture predates
  # the logAnalyticsWorkspaceId field and was never retrofitted with it).
  expect_failures = [check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
}

run "aks_addon_and_autoscaler_booleans_are_read_not_hardcoded_on" {
  # R-31. The three root passthroughs `autoscaling_enabled`, `monitoring_enabled`
  # and `azure_monitor_metrics_enabled` were only ever asserted `== true`, on
  # valid.yaml. Proven by one-sided mutation of main.tf: hardcoding any of the
  # three to `false` was CAUGHT, but hardcoding to `true` — i.e. IGNORING the
  # operator's input.yaml and always enabling — left the whole suite green.
  # Reading each of the three is not sufficient on its own: they are wired from
  # three DIFFERENT config keys, so reading the WRONG one must fail too. Three
  # axes over two values means one pair always collides inside any single
  # fixture, so this is split across two — aks-addons-off.yaml (monitoring=false
  # vs metrics=true) and aks-addons-mixed.yaml (autoscaler=true vs the other
  # two false). All six wrong-key pairings are mutation-proven CAUGHT.
  #
  # `autoscaler.enabled` was the worse of the two cases: pre-change it was `true`
  # in every fixture that carries the key (49 of 49, derived; now 50 of 51, this
  # fixture being the sole false), so its off-path had no ROOT-LEVEL coverage. Scoped deliberately: the MODULE does cover the
  # off-path, at aks.tftest.hcl's run
  # `default_node_pool_autoscaling_disabled_nulls_min_max`.
  #
  # The module's OWN tests do cover the false direction — the run that sets
  # `monitoring_enabled = false` is `monitor_metrics_toggles_independently_of_oms_agent`
  # (NOT `oms_agent_absent_without_workspace_id`, which sets it TRUE; an earlier
  # version of this comment cited that one, the K-03 imprecise-citation class,
  # and check_refs.py cannot catch a bare run name without a convention suffix).
  # But those runs hand-supply `variables {}` directly and so prove the RESOURCE,
  # never main.tf's wiring — the exact gap the `wiring` outputs exist to close.
  #
  # Impact if left: an operator who sets `monitoring: false` to control cost or
  # data residency would still get the oms_agent addon, and one who disables the
  # autoscaler would still get an autoscaling node pool.
  command = plan

  variables {
    input_file = "tests/data/aks-addons-off.yaml"
  }

  assert {
    condition = (
      module.aks[0].wiring.autoscaling_enabled == false &&
      module.aks[0].wiring.monitoring_enabled == false &&
      module.aks[0].wiring.azure_monitor_metrics_enabled == true
    )
    error_message = "aks.autoscaler.enabled / addons.monitoring / addons.azureMonitorMetrics must be READ from input.yaml — turning them off in config must turn them off on the cluster, not be overridden by a hardcoded `true` in main.tf"
  }

  # + the same expected /28 advisory as every other valid.yaml-derived fixture.
  expect_failures = [check.aks_apiserver_subnet_size]
}

run "aks_addon_booleans_are_read_from_their_OWN_config_key" {
  # R-31 review finding 1. Companion to
  # `aks_addon_and_autoscaler_booleans_are_read_not_hardcoded_on`: that run
  # proves each of the three booleans is READ rather than hardcoded, but with
  # all three set to the same value it could not detect main.tf reading the
  # WRONG one of the three keys. Measured at the time: pointing
  # monitoring_enabled at `addons.azureMonitorMetrics`, or autoscaling_enabled
  # at `addons.monitoring`, left the suite fully green.
  #
  # tests/data/aks-addons-mixed.yaml sets autoscaler=true with BOTH addons
  # false, which separates the autoscaler axis from the other two; the
  # monitoring-vs-metrics pair is separated in aks-addons-off.yaml. Between the
  # two fixtures all six wrong-key pairings fail.
  #
  # This fixture keeps valid.yaml's addons.logAnalyticsWorkspaceId, which is
  # load-bearing: wiring.monitoring_enabled reads oms_agent PRESENCE, and
  # oms_agent is suppressed without a workspace (I-09), so a workspace-less
  # fixture reports monitoring false whatever the config says.
  command = plan

  variables {
    input_file = "tests/data/aks-addons-mixed.yaml"
  }

  assert {
    condition = (
      module.aks[0].wiring.autoscaling_enabled == true &&
      module.aks[0].wiring.monitoring_enabled == false &&
      module.aks[0].wiring.azure_monitor_metrics_enabled == false
    )
    error_message = "each of aks.autoscaler.enabled / addons.monitoring / addons.azureMonitorMetrics must be read from its OWN config key — reading a sibling key must fail here"
  }

  # + the same expected /28 advisory as every other valid.yaml-derived fixture.
  expect_failures = [check.aks_apiserver_subnet_size]
}

run "remote_dns_disabled_while_five_other_levels_are_on" {
  # L-01, added after adversarial review proved the guard was NOT falsifiable.
  # Measured before this run existed: replacing the remote_dns guard with
  # `count = try(local.bastion.enabled, false) ? 1 : 0` left the entire suite
  # 115/115 green. The only oracle was
  # `all_levels_disabled_produces_null_outputs_everywhere`, where EVERY level is
  # off — so it cannot distinguish which key the guard reads, and `count = 1`
  # was caught only by a plan CRASH (network is off there too, so
  # virtual_network_id goes missing), which proves nothing about wiring.
  #
  # Operator impact of the bug this closes: someone with `bastion.enabled: true`
  # and `dnsResolver.enabled: false` would silently get a Private DNS Resolver —
  # and, once L-03 lands, an inbound endpoint occupying the reserved
  # `...-resolver-inbound` subnet they never asked to fill.
  #
  # Shape mirrors tests/egress_dispatch.tftest.hcl's
  # `egress_disabled_produces_no_egress_outputs`, the established precedent for
  # "this level off while the others are on". valid.yaml is exactly that input:
  # dnsResolver.enabled=false with network/identity/aks/bastion/access all true.
  # Note egress is ALSO false there, which is why this run is named "five other
  # levels" and not "every other level" — the earlier name overstated it.
  # Plan-only is enough — outputs.tf's `try(module.remote_dns[0]...)` wrapper
  # resolves to a definite null at count=0, not a computed value.
  command = plan

  variables {
    input_file = "tests/data/valid.yaml"
  }

  assert {
    # L-05: this clause is the REAL detector, and review measured that I had it
    # backwards. WITH it, a `count = 1` guard gives "Test assertion failed";
    # WITHOUT it, the same mutation gives only "Unknown condition value" — an error,
    # because once the module exists its outputs are computed and unknown at plan.
    # So this one line converts a crash into an assertion. I had recorded both this
    # and the clause ~950 lines above as mere "defence in depth"; that was wrong in
    # both directions — the other one is inert, this one closes the property.
    # It is still SKIP-MASKED in this shared-state file, which is why the
    # standalone tests/remote_dns_disabled.tftest.hcl exists.
    condition     = output.resolver_id == null && output.inbound_private_ip == null && length(module.remote_dns) == 0
    error_message = "dnsResolver.enabled=false must produce no remote_dns outputs even when every other level is enabled — the guard must read dnsResolver.enabled, not some other level's flag"
  }

  # + the same expected /28 advisory as every other valid.yaml-derived run.
  expect_failures = [check.aks_apiserver_subnet_size]
}

run "bastion_disabled_while_every_other_level_is_on" {
  # M-12 guard-key coverage, same class as
  # `remote_dns_disabled_while_five_other_levels_are_on` above. Measured before
  # this run existed: rewriting main.tf's bastion guard to
  # `count = try(local.access.enabled, false) ? 1 : 0` left the suite 116/116
  # green. No fixture had bastion.enabled differing from every other level's flag
  # — minimal.yaml has bastion=false but access=false too, and its two runs carry
  # ZERO assert blocks, so it was never an oracle.
  #
  # tests/data/bastion-off.yaml has bastion false with network/identity/aks/access/
  # dnsResolver all true, so a guard reading any of THOSE yields count=1 and these
  # assertions fail. The remaining key, egress, is discriminated by valid.yaml
  # instead (bastion true there, egress false, so a guard reading egress.enabled
  # gives count=0 and all_levels_enabled_produces_real_outputs fails on a null
  # bastion_id). Coverage is the COMBINATION of the two fixtures — egress is kept
  # false here because enabling it needs apply + override_resource (H-03).
  #
  # NOTE this is coverage, not a live bug: the guard in main.tf is correct today.
  # What was missing was any test that would fail if it were edited to read the
  # wrong key.
  command = plan

  variables {
    input_file = "tests/data/bastion-off.yaml"
  }

  assert {
    condition     = output.bastion_id == null && output.bastion_name == null
    error_message = "bastion.enabled=false must produce no bastion outputs even when all six other levels are enabled — the guard must read bastion.enabled, not another level's flag"
  }

  # Every other level IS on here, so their outputs must be present. Without this
  # the run would also pass if the guard were stuck at count=0 for everything.
  assert {
    # L-04 note: `output.resolver_id` was used here as the dnsResolver liveness
    # signal, but it is now a COMPUTED attribute and unknown at plan. Swapped for
    # the module-instantiation check, which is plan-safe and proves the same
    # thing this clause needed: that the run is not passing vacuously against an
    # all-levels-off dispatch.
    condition     = output.rg_name != null && output.cluster_name != null && length(module.remote_dns) == 1
    error_message = "bastion-off.yaml enables network/aks/dnsResolver, so rg_name and cluster_name must be produced and remote_dns must be INSTANTIATED (its own outputs are computed, hence the count check rather than a non-null one) — this clause stops the run passing vacuously on an all-levels-off dispatch"
  }

  # Both advisories are inherited from dnsresolver-enabled.yaml, which this
  # fixture derives from: the /28 apiserver-subnet floor, and the I-09 oms_agent
  # advisory (that fixture predates addons.logAnalyticsWorkspaceId and was never
  # retrofitted with it). aks is ENABLED here, so both are reachable.
  expect_failures = [check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
}

run "aks_disabled_while_the_other_enabled_levels_are_on" {
  # M-12 guard-key coverage. Measured before this run existed: rewriting main.tf's
  # aks guard to `count = try(local.network.enabled, false) ? 1 : 0` left the
  # suite 116/116 green — NO fixture had aks.enabled false at all.
  #
  # access is false in this fixture and that is FORCED by validation.tf's DL-16
  # `_lifecycle_absent_requirements` gate (the access -> aks edge), so `aks <- access` remains
  # indistinguishable. That is a constraint-forced equivalent mutant, not a gap:
  # the two flags cannot differ in a valid config. Every other key
  # (network/identity/bastion/dnsResolver, all true here) is discriminated, and
  # the last one, egress, by valid.yaml (aks true there, egress false). egress is
  # kept false here because enabling it needs apply + override_resource (H-03).
  command = plan

  variables {
    input_file = "tests/data/aks-off.yaml"
  }

  assert {
    condition     = output.cluster_id == null && output.cluster_name == null && output.private_fqdn == null
    error_message = "aks.enabled=false must produce no aks outputs while network/identity/bastion/dnsResolver are enabled — the guard must read aks.enabled. (egress is deliberately NOT in that list: it is false in aks-off.yaml and in every fixture this file reaches, per the H-03 plan issue. An earlier version of this message claimed it was enabled — pre-existing from M-12, swept here because it sits five lines from a line L-04 rewrote and is the same class as the 'All 7 are now covered' error this diff fixed.)"
  }

  assert {
    # L-04: same swap as above — resolver_id is computed and unknown at plan.
    condition     = output.rg_name != null && output.bastion_id != null && length(module.remote_dns) == 1
    error_message = "aks-off.yaml enables network/bastion/dnsResolver, so rg_name and bastion_id must be produced and remote_dns must be INSTANTIATED (its own outputs are computed, hence the count check rather than a non-null one) — this clause stops the run passing vacuously"
  }
}
