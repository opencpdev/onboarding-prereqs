# =============================================================================
# tests/root_egress_dispatch.tftest.hcl — R-10 (Epic-A-I-fixes, optional,
# fixes H-06): the egress-enabled root-level WIRING (main.tf's
# `firewall_subnet_id = try(module.network[0].subnet_ids["AzureFirewallSubnet"],
# null)` and the `associate_subnet_ids` for-map keyed off
# `egress.associateSubnets`) was previously only mitigated by a validation.tf
# precondition (AzureFirewallSubnet must exist when egress.enabled) — no test
# proved the ACTUAL ids reaching the egress module's resources are the real,
# correctly-keyed subnet ids from the network module, as opposed to e.g. a
# swapped/null/stale value. modules/egress's own tests (egress.tftest.hcl,
# egress_associations.tftest.hcl) test the module in isolation with
# hand-supplied ids — they can't catch a root-level wiring bug (wrong key,
# wrong module reference, etc.).
#
# Deliberately its own file (only 1 run) — H-05's lesson: override_resource
# stops reliably taking effect past the first few runs sharing a file.
#
# Forward-looking note (adversarial review, R-10): the override_resource set
# below is minimal-and-sufficient ONLY because bastion/access are still
# empty stub modules (Epic J/K) and aks (Epic I) hasn't yet reached I-03/I-04
# (network_profile, private-cluster VNet integration consuming
# apiServerSubnet). Once those land, this fixture's other enabled levels may
# start needing their own overrides (e.g. AzureBastionSubnet,
# opencp-dev-snet-apiserver) — if this test starts failing for reasons
# unrelated to egress wiring, that's likely why.
# =============================================================================

mock_provider "azurerm" {}

# K-03: modules/access now declares an azuread resource, so the provider is
# configured during plan even when the CA policy is count-gated to zero.
# Without this mock, every root-level run fails on Azure CLI authentication.
mock_provider "azuread" {}

run "egress_enabled_wiring_resolves_to_real_network_subnet_ids" {
  # tests/data/egress-enabled.yaml (from R-05): valid.yaml with egress.enabled
  # flipped to true; associateSubnets = [nodepool1, nodepool2]. It ALSO carries
  # distinct config.location/resourceGroup (R-29 discriminator — see the
  # fixture's own NOTE); egress's rg/location passthroughs are reachable only
  # here, so this file is where their hardcode detection lives.
  # Uses apply — the ids under test are all Optional+Computed.
  command = apply

  # Chained cross-module ids need override_resource here, same root cause as
  # H-03/R-07: mock_provider's default random-string id for a computed
  # attribute isn't a real Azure resource-id shape, and azurerm_firewall's
  # ip_configuration.subnet_id / azurerm_subnet_route_table_association's
  # subnet_id both do client-side ID-format validation on whatever id they
  # receive.
  override_resource {
    target = module.network[0].azurerm_virtual_network.this
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-egress-rg/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet"
    }
  }

  override_resource {
    target = module.network[0].azurerm_subnet.this["AzureFirewallSubnet"]
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-egress-rg/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/AzureFirewallSubnet"
    }
  }

  override_resource {
    target = module.network[0].azurerm_subnet.this["opencp-dev-aks-nodepool1"]
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-egress-rg/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
    }
  }

  override_resource {
    target = module.network[0].azurerm_subnet.this["opencp-dev-aks-nodepool2"]
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-egress-rg/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool2"
    }
  }

  # I-04: aks's api_server_access_profile.subnet_id = network's apiserver
  # subnet id — same chained cross-module id issue as the node subnets above.
  override_resource {
    target = module.network[0].azurerm_subnet.this["opencp-dev-snet-apiserver"]
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-egress-rg/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-snet-apiserver"
    }
  }

  # I-06: aks's identity.identity_ids / kubelet_identity.* = identity
  # module's UAMI ids/client_id/principal_id — same chained id issue.
  override_resource {
    target = module.identity[0].azurerm_user_assigned_identity.control_plane
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-egress-rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-cp-uami"
    }
  }

  override_resource {
    target = module.identity[0].azurerm_user_assigned_identity.kubelet
    values = {
      id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-egress-rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-kubelet-uami"
      client_id    = "11111111-1111-1111-1111-111111111111"
      principal_id = "22222222-2222-2222-2222-222222222222"
    }
  }

  override_resource {
    target = module.egress[0].azurerm_public_ip.firewall
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-egress-rg/providers/Microsoft.Network/publicIPAddresses/opencp-dev-fw-pip"
    }
  }

  override_resource {
    target = module.egress[0].azurerm_route_table.this
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-egress-rg/providers/Microsoft.Network/routeTables/opencp-dev-rt-egress"
    }
  }

  # J-03: the bastion host consumes two chained ids — network's
  # AzureBastionSubnet and its own public IP — so both need realistic
  # override values or azurerm's client-side ID parser rejects
  # mock_provider's random strings (same H-03 root cause as every other
  # cross-module id in this run).
  # K-02: access's role-assignment scope = the aks cluster id, a computed
  # attribute — mock_provider's random string is rejected by azurerm's
  # scope parser ("Root scope (/) is invalid"). Same H-03 chained-id cause
  # as every other cross-module id in this run.
  override_resource {
    target = module.aks[0].azurerm_kubernetes_cluster.this
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-egress-rg/providers/Microsoft.ContainerService/managedClusters/opencp-dev-aks"
    }
  }

  override_resource {
    target = module.network[0].azurerm_subnet.this["AzureBastionSubnet"]
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-egress-rg/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/AzureBastionSubnet"
    }
  }

  override_resource {
    target = module.bastion[0].azurerm_public_ip.this
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-egress-rg/providers/Microsoft.Network/publicIPAddresses/opencp-dev-bastion-pip"
    }
  }

  variables {
    input_file = "tests/data/egress-enabled.yaml"
  }

  assert {
    condition     = module.egress[0].firewall_subnet_id == module.network[0].subnet_ids["AzureFirewallSubnet"]
    error_message = "firewall_subnet_id wiring must resolve to the REAL AzureFirewallSubnet id from module.network, not a stale/wrong/null value"
  }

  assert {
    condition     = module.egress[0].associated_subnet_ids["opencp-dev-aks-nodepool1"] == module.network[0].subnet_ids["opencp-dev-aks-nodepool1"]
    error_message = "associate_subnet_ids wiring must resolve 'opencp-dev-aks-nodepool1' to its own real subnet id, not a swapped/null value"
  }

  assert {
    condition     = module.egress[0].associated_subnet_ids["opencp-dev-aks-nodepool2"] == module.network[0].subnet_ids["opencp-dev-aks-nodepool2"]
    error_message = "associate_subnet_ids wiring must resolve 'opencp-dev-aks-nodepool2' to its own real subnet id, not swapped with nodepool1's — proves the for-map isn't hardcoded/swapped"
  }

  # R-29 (Epic-A-I-fixes): egress's own root->module passthrough wiring. The
  # 57-arg mutation sweep found 5 of egress's 7 passthroughs silently accepted
  # a wrong value — including `firewall_public_ip_name`, the exact instance the
  # J-02 adversarial review flagged as still-live in already-Done H-02. R-10
  # created this pattern for egress but only ever closed the subnet-id half.
  assert {
    condition = (
      # round-2 finding 1: these two were hardcodable undetected until this
      # fixture was given distinct values (every fixture shared the same pair).
      module.egress[0].wiring.resource_group_name == "opencp-dev-egress-rg" &&
      module.egress[0].wiring.location == "eastus2" &&
      module.egress[0].wiring.firewall_public_ip_name == "opencp-dev-fw-pip" &&
      module.egress[0].wiring.firewall_name == "opencp-dev-fw" &&
      module.egress[0].wiring.route_table_name == "opencp-dev-rt-egress"
    )
    error_message = "egress module wiring (rg/location/firewall PIP name/firewall name/route table name) must come from the configured values in main.tf"
  }

  # I-11 (DL-6): egress.enabled=true here (egress-enabled.yaml) — the REAL
  # azurerm_kubernetes_cluster.network_profile.outbound_type must reflect
  # "userDefinedRouting" end-to-end through root main.tf's
  # local.outbound_type wiring, not just at the locals/module-in-isolation
  # level (R-05/I-03 already proved those separately; this is the full
  # root-to-resource chain with a real apply that neither of those covers —
  # I-06's own adversarial review explicitly flagged this as still missing).
  # K-02 (adversarial-review finding 1): the root passthrough of `role` and
  # `groupObjectId` was completely unproven — both root fixtures carried the
  # identical conventional pair, so hardcoding either (or replacing the whole
  # for-comprehension with a literal list) stayed 88/0 green. This fixture now
  # carries DISTINCT values, making all three mutations detectable.
  assert {
    condition = (
      module.access[0].wiring.assignment_count == 1 &&
      module.access[0].wiring.roles["Azure Kubernetes Service RBAC Reader|44444444-4444-4444-4444-444444444444"] == "Azure Kubernetes Service RBAC Reader" &&
      module.access[0].wiring.principal_ids["Azure Kubernetes Service RBAC Reader|44444444-4444-4444-4444-444444444444"] == "44444444-4444-4444-4444-444444444444" &&
      module.access[0].wiring.scopes["Azure Kubernetes Service RBAC Reader|44444444-4444-4444-4444-444444444444"] == module.aks[0].cluster_id
    )
    error_message = "access role/groupObjectId must READ their config keys — this fixture's values are distinct precisely so a hardcoded passthrough fails here"
  }

  assert {
    condition     = module.aks[0].outbound_type == "userDefinedRouting"
    error_message = "module.aks[0].outbound_type must be \"userDefinedRouting\" end-to-end when egress.enabled=true (DL-6)"
  }

  # + the same expected /28 advisory as every other valid.yaml-derived
  # fixture — its apiServerSubnet is deliberately /28 (Azure's minimum).
  # + the I-09 oms_agent-without-workspace advisory (egress-enabled.yaml
  # predates the logAnalyticsWorkspaceId field and was never retrofitted).
  expect_failures = [check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
}
