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
# modules/{bastion,access,remote_dns}/outputs.tf all return literal MOCK
# string outputs (e.g. "MOCK-bastion_id") even with zero resources —
# outputs.tf's own root-level `try(module.X[0].output, null)` wrapper still
# genuinely suppresses those literals to null when the module's count is 0,
# so the dispatch gate for all 7 modules is fully testable today, with zero
# override_resource complexity (literal strings, not computed provider ids).
# All 7 are now covered below.
#
# Same angle as egress_dispatch.tftest.hcl: this tests the ROOT config's
# dispatch (module count + outputs.tf's try(...) null-safety), not the
# modules themselves — those already have their own thorough per-module
# test suites (network.tftest.hcl, identity.tftest.hcl, aks.tftest.hcl).
# =============================================================================

mock_provider "azurerm" {}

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
    condition     = output.bastion_id == null
    error_message = "bastion.enabled=false must not produce a bastion_id output"
  }

  assert {
    condition     = output.rbac_assignment_ids == null
    error_message = "access.enabled=false must not produce an rbac_assignment_ids output"
  }

  assert {
    condition     = output.resolver_id == null && output.inbound_private_ip == null
    error_message = "dnsResolver.enabled=false must not produce any remote_dns outputs"
  }
}

run "all_levels_enabled_produces_real_outputs" {
  # tests/data/valid.yaml: network/identity/aks/bastion/access all enabled
  # (dnsResolver is off in valid.yaml — covered separately below since it
  # needs its own fixture). Uses apply — network/identity/aks's outputs are
  # Optional+Computed (real resource ids), unknown at plan time even under
  # mock_provider (learned in F-04/G-03/I-02); bastion/access's MOCK string
  # outputs don't strictly need apply, but sharing one run with the others
  # is simpler than splitting them out.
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

  assert {
    condition     = output.bastion_id != null
    error_message = "bastion.enabled=true must produce a real bastion_id output"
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
    error_message = "bastion public IP must be wired to config.resourceGroup/config.location from the root, not hardcoded"
  }

  assert {
    condition     = output.rbac_assignment_ids != null
    error_message = "access.enabled=true must produce a real rbac_assignment_ids output"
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

run "dnsresolver_enabled_produces_real_outputs" {
  # tests/data/dnsresolver-enabled.yaml: copy of valid.yaml with only
  # dnsResolver.enabled flipped to true (every other level unchanged from
  # valid.yaml, including its already-correct inboundSubnet reference).
  # remote_dns's outputs are literal MOCK strings (modules/remote_dns/
  # outputs.tf), not computed provider ids, so plan-only is enough — no
  # apply/override_resource needed for this one.
  command = plan

  variables {
    input_file = "tests/data/dnsresolver-enabled.yaml"
  }

  assert {
    condition     = output.resolver_id != null && output.inbound_private_ip != null
    error_message = "dnsResolver.enabled=true must produce real remote_dns outputs"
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

  # + the same expected /28 advisory as every other valid.yaml-derived run,
  # + the I-09 oms_agent-without-workspace advisory (this fixture predates
  # the logAnalyticsWorkspaceId field and was never retrofitted with it).
  expect_failures = [check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
}
