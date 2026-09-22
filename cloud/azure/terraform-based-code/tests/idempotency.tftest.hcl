# =============================================================================
# tests/idempotency.tftest.hcl — N-05 (AC-4): a second run must show no drift.
#
# THE ORACLE. Run 1 APPLIES tests/data/valid.yaml. Run 2 re-PLANS the same
# config against the state run 1 left behind and asserts every root output is
# BYTE-IDENTICAL to the applied value. A value that is recomputed on each
# evaluation -- `timestamp()`, `uuid()`, a `random_*` without `keepers` -- is
# exactly what makes `up` non-idempotent, and it changes between those two
# evaluations. `terraform test` shares one state per FILE, which is what makes
# the second run a genuine re-plan rather than a fresh one.
#
# WHAT THIS CANNOT DO, STATED RATHER THAN IMPLIED:
#  1. It is MOCKED. It proves the CONFIGURATION is deterministic; it cannot
#     prove Azure returns what it accepted. Server-side normalisation (a name
#     lower-cased, a CIDR reformatted, a default injected) is the OTHER half of
#     AC-4 and is invisible here -- that half needs a real subscription and is
#     recorded in `Manual validations` in the backlog tracker.
#  2. Its surface is the 22 ROOT OUTPUTS. Drift in an attribute that reaches no
#     output -- a tag, say -- is NOT visible to these assertions. That gap is
#     covered from the other side by tests/test_n05_idempotency.sh, which scans
#     every .tf for non-deterministic constructs whether or not they surface.
#  3. tests/data/valid.yaml has egress and remote_dns DISABLED, so five outputs
#     are null on both runs. `null == null` is a vacuous comparison, so the
#     anti-vacuity run below asserts the non-null set really is non-null --
#     without it, deleting every module could leave this file green.
# =============================================================================

mock_provider "azurerm" {
  # Same reason as tests/root_dispatch.tftest.hcl: azurerm parses subnet ids
  # CLIENT-SIDE and mock_provider's 8-char random default does not parse.
  mock_resource "azurerm_subnet" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/mock-rg/providers/Microsoft.Network/virtualNetworks/mock-vnet/subnets/mock-subnet"
    }
  }
}
mock_provider "azuread" {}

variables {
  input_file = "tests/data/valid.yaml"
}

run "first_apply" {
  command = apply

  # The SAME 10 overrides tests/root_dispatch.tftest.hcl's apply run needs, and
  # for its reason: azurerm parses several ids CLIENT-SIDE, and
  # mock_provider's 8-char random default is not a parseable Azure id (measured:
  # without them this run dies on `cannot parse "scope" as a resource id`).
  #
  # THEY NARROW WHAT THIS FILE CAN PROVE, so say it plainly: a pinned attribute
  # is deterministic BY CONSTRUCTION, and comparing it across two runs cannot
  # fail. What survives the pinning is the thing AC-4 is actually about -- a
  # CONFIG EXPRESSION that re-evaluates differently on the second pass
  # (`timestamp()`, `uuid()`, an unkeyed `random_*`) anywhere between those
  # pinned attributes and the outputs. That is the class proven falsifiable by
  # CASE 8 in tests/test_n05_idempotency.sh, which plants exactly such an
  # expression and requires this file to go red.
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
  # valid.yaml trips the advisory `check` on apiserver subnet size, exactly as
  # it does in tests/root_dispatch.tftest.hcl:505/611. Declared, not silenced:
  # without this the run aborts on "Check block assertion failed" and the
  # idempotency assertions never execute.
  expect_failures = [check.aks_apiserver_subnet_size]
}

run "anti_vacuity_the_compared_values_are_really_populated" {
  # Guards the comparison below from being null==null. If this file's only
  # assertions were equalities, a config that produced NOTHING would pass them
  # all. Deliberately asserts only what valid.yaml actually enables.
  command = plan

  assert {
    condition     = run.first_apply.rg_name != null && run.first_apply.vnet_id != null && run.first_apply.subnet_ids != null
    error_message = "valid.yaml must produce real network outputs, else the idempotency equalities below are vacuous"
  }

  assert {
    condition     = run.first_apply.cp_uami_id != null && run.first_apply.kubelet_uami_id != null && run.first_apply.cp_uami_principal_id != null && run.first_apply.kubelet_uami_principal_id != null
    error_message = "valid.yaml must produce real identity outputs, else the idempotency equalities below are vacuous"
  }

  assert {
    condition     = run.first_apply.cluster_id != null && run.first_apply.cluster_name != null && run.first_apply.private_fqdn != null && run.first_apply.oidc_issuer_url != null
    error_message = "valid.yaml must produce real aks outputs, else the idempotency equalities below are vacuous"
  }

  # Review found this run guarded 11 of the 17 non-null outputs, leaving six
  # compared-but-unguarded: cp_uami_client_id, kubelet_uami_client_id,
  # node_resource_group, bastion_id, bastion_name, rbac_assignment_ids. If any
  # of those ever went null its equality would silently become null==null and
  # keep passing. All 17 are guarded now.
  assert {
    condition     = run.first_apply.cp_uami_client_id != null && run.first_apply.kubelet_uami_client_id != null && run.first_apply.node_resource_group != null
    error_message = "valid.yaml must produce both UAMI client_ids and the node RG, else those equalities are vacuous"
  }

  assert {
    condition     = run.first_apply.bastion_id != null && run.first_apply.bastion_name != null && run.first_apply.rbac_assignment_ids != null
    error_message = "valid.yaml must produce real bastion and access outputs, else those equalities are vacuous"
  }

  # Restored after a splice dropped it: valid.yaml trips the advisory check in
  # EVERY run of this file, so each run must declare it or abort before its own
  # assertions run.
  expect_failures = [check.aks_apiserver_subnet_size]
}

run "replan_after_apply_shows_no_output_drift" {
  # THE ACTUAL AC-4 ASSERTION. Re-plan against run.first_apply's state; every
  # output must be unchanged. Split by level so a failure names the level.
  command = plan

  assert {
    condition     = output.rg_name == run.first_apply.rg_name && output.vnet_id == run.first_apply.vnet_id && output.subnet_ids == run.first_apply.subnet_ids
    error_message = "IDEMPOTENCY (network): a re-plan changed rg_name/vnet_id/subnet_ids -- a second `up` would show a diff"
  }

  assert {
    condition     = output.cp_uami_id == run.first_apply.cp_uami_id && output.cp_uami_principal_id == run.first_apply.cp_uami_principal_id && output.cp_uami_client_id == run.first_apply.cp_uami_client_id
    error_message = "IDEMPOTENCY (identity, control plane): a re-plan changed the control-plane UAMI outputs"
  }

  assert {
    condition     = output.kubelet_uami_id == run.first_apply.kubelet_uami_id && output.kubelet_uami_principal_id == run.first_apply.kubelet_uami_principal_id && output.kubelet_uami_client_id == run.first_apply.kubelet_uami_client_id
    error_message = "IDEMPOTENCY (identity, kubelet): a re-plan changed the kubelet UAMI outputs"
  }

  assert {
    condition     = output.cluster_id == run.first_apply.cluster_id && output.cluster_name == run.first_apply.cluster_name && output.private_fqdn == run.first_apply.private_fqdn && output.oidc_issuer_url == run.first_apply.oidc_issuer_url && output.node_resource_group == run.first_apply.node_resource_group
    error_message = "IDEMPOTENCY (aks): a re-plan changed the cluster outputs"
  }

  assert {
    condition     = output.bastion_id == run.first_apply.bastion_id && output.bastion_name == run.first_apply.bastion_name
    error_message = "IDEMPOTENCY (bastion): a re-plan changed the bastion outputs"
  }

  assert {
    condition     = output.rbac_assignment_ids == run.first_apply.rbac_assignment_ids && output.ca_policy_id == run.first_apply.ca_policy_id
    error_message = "IDEMPOTENCY (access): a re-plan changed the access outputs"
  }

  # NOT A DRIFT ASSERTION, and review was right to call the original framing out:
  # all four comparands are null on BOTH runs under valid.yaml (egress and
  # remoteDns disabled), so as a drift check this is `null == null` and can never
  # be false. What it DOES assert is the stays-absent property -- a disabled level
  # must not begin producing outputs on a re-plan -- which is real but weaker.
  # Genuine egress idempotency is NOT reachable offline at all: enabling egress
  # breaks `command = plan` (the H-03 route-table for_each over cross-module
  # subnet ids, unknown at plan). Delegated to MV-2.
  # It IS proven REACHED rather than merely never-false: CASE 9 in
  # tests/test_n05_idempotency.sh plants a wrong comparand here and requires this
  # message, which is what distinguishes the two.
  assert {
    condition     = output.firewall_private_ip == run.first_apply.firewall_private_ip && output.route_table_id == run.first_apply.route_table_id && output.resolver_id == run.first_apply.resolver_id && output.inbound_private_ip == run.first_apply.inbound_private_ip
    error_message = "IDEMPOTENCY (egress/remote_dns, disabled in valid.yaml): a re-plan changed a disabled level's outputs"
  }
  # valid.yaml trips the advisory `check` on apiserver subnet size, exactly as
  # it does in tests/root_dispatch.tftest.hcl:505/611. Declared, not silenced:
  # without this the run aborts on "Check block assertion failed" and the
  # idempotency assertions never execute.
  expect_failures = [check.aks_apiserver_subnet_size]
}
