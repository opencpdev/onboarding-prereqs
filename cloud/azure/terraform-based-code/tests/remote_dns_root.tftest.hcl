# =============================================================================
# tests/remote_dns_root.tftest.hcl — L-03's ROOT-level DL-9 proof.
#
# THIS RUN LIVES IN ITS OWN FILE, and that is load-bearing rather than tidiness.
# `terraform test` shares ONE state per FILE, and `override_resource` only
# supplies values for resources Terraform is CREATING. Placed inside
# root_dispatch.tftest.hcl — after `all_levels_enabled_produces_real_outputs`
# has already APPLIED module.network[0].azurerm_subnet.this[*] — the overrides
# are inert, both reserved resolver subnets fall back to the shared
# `mock_resource` default, and the `!=` guard below fires. That is R-30's third
# answer, HARNESS MASKING, and the same "works for the first few runs per file"
# effect H-05 and R-26/R-27 already record.
#
# Do NOT fold this run into root_dispatch.tftest.hcl, and do not make it that
# file's FIRST run either — that makes all_levels_enabled_produces_real_outputs
# inherit THIS run's state and fail instead.
#
# BOTH reserved resolver subnets are overridden with DISTINCT ids on purpose,
# but NOT for the reason first written here. The original rationale — "with only
# the inbound one overridden the outbound mutation would crash azurerm's Subnet
# ID parser" — is FALSE, and review measured it: with that override deleted, the
# outbound mutation still fails by ASSERTION on both DL-9 clauses, because the
# `mock_resource "azurerm_subnet"` default below is itself a well-formed ARM id.
#
# The true reasons: overriding the outbound subnet makes the `!=` clause compare
# against the REAL outbound id rather than the shared mock default, and keeps
# this run correct if that provider default is ever removed or narrowed.
# =============================================================================

mock_provider "azurerm" {
  # Both defaults are load-bearing here, but note WHICH consumer fails first:
  # removing the subnet default fails at modules/aks/main.tf's
  # `vnet_subnet_id = var.node_subnet_id`, NOT at the inbound endpoint (whose
  # subnet id this run overrides explicitly). Removing the resolver default fails
  # at the endpoint's `private_dns_resolver_id` ("parsing the DnsResolver ID").
  # Measured both ways.
  mock_resource "azurerm_subnet" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/mock-rg/providers/Microsoft.Network/virtualNetworks/mock-vnet/subnets/mock-subnet"
    }
  }

  mock_resource "azurerm_private_dns_resolver" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/mock-rg/providers/Microsoft.Network/dnsResolvers/mock-resolver"
    }
  }
}

# K-03: modules/access declares an azuread resource, so the provider is
# configured during plan even when the CA policy is count-gated to zero.
mock_provider "azuread" {}

run "dnsresolver_root_resolves_the_inbound_subnet_name" {
  # L-03's Acceptance at the ROOT: "ip config in `...-resolver-inbound`" (DL-9).
  command = apply

  override_resource {
    target = module.network[0].azurerm_virtual_network.this
    values = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-dnsres-rg/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet" }
  }

  override_resource {
    target = module.network[0].azurerm_subnet.this["opencp-dev-snet-dns-private-resolver-inbound"]
    values = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-dnsres-rg/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-snet-dns-private-resolver-inbound" }
  }

  override_resource {
    target = module.network[0].azurerm_subnet.this["opencp-dev-snet-dns-private-resolver-outbound"]
    values = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-dnsres-rg/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-snet-dns-private-resolver-outbound" }
  }

  override_resource {
    target = module.network[0].azurerm_subnet.this["AzureBastionSubnet"]
    values = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-dnsres-rg/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/AzureBastionSubnet" }
  }

  override_resource {
    target = module.identity[0].azurerm_user_assigned_identity.control_plane
    values = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-dnsres-rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-dnsres-cp-uami" }
  }

  override_resource {
    target = module.identity[0].azurerm_user_assigned_identity.kubelet
    values = {
      id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-dnsres-rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-dnsres-kubelet-uami"
      client_id    = "11111111-1111-1111-1111-111111111111"
      principal_id = "22222222-2222-2222-2222-222222222222"
    }
  }

  override_resource {
    target = module.aks[0].azurerm_kubernetes_cluster.this
    values = {
      id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-dnsres-rg/providers/Microsoft.ContainerService/managedClusters/opencp-dev-aks"
      private_fqdn = "opencp-dev-aks-12345678.privatelink.eastus2.azmk8s.io"
    }
  }

  override_resource {
    target = module.bastion[0].azurerm_public_ip.this
    values = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-dnsres-rg/providers/Microsoft.Network/publicIPAddresses/opencp-dev-dnsres-bastion-pip" }
  }

  variables {
    input_file = "tests/data/dnsresolver-enabled.yaml"
  }

  # NON-VACUITY GUARD, deliberately FIRST. If the two ids were equal — which is
  # exactly what happens when this run is placed in root_dispatch.tftest.hcl —
  # every clause below would pass regardless of which name main.tf resolved.
  assert {
    condition     = module.network[0].subnet_ids["opencp-dev-snet-dns-private-resolver-inbound"] != module.network[0].subnet_ids["opencp-dev-snet-dns-private-resolver-outbound"]
    error_message = "the two reserved resolver subnets must have DISTINCT ids here, or the DL-9 assertions below are vacuous by construction"
  }

  assert {
    condition     = module.remote_dns[0].wiring.inbound_subnet_id == module.network[0].subnet_ids["opencp-dev-snet-dns-private-resolver-inbound"]
    error_message = "main.tf must resolve dnsResolver.inboundSubnet to the RESERVED ...-resolver-inbound subnet id (DL-9) — this fails if it resolves the wrong map key"
  }

  assert {
    condition     = module.remote_dns[0].wiring.inbound_subnet_id != module.network[0].subnet_ids["opencp-dev-snet-dns-private-resolver-outbound"]
    error_message = "the ip config must NOT sit in the reserved ...-resolver-outbound subnet — PRD §8.7 builds only the inbound endpoint"
  }

  # Both advisories are inherited from this fixture: the /28 apiserver floor and
  # the I-09 oms_agent-without-workspace note. `expect_failures` handles them —
  # checks do NOT abort an apply-mode run, so no separate fixture is needed.
  expect_failures = [check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
}
