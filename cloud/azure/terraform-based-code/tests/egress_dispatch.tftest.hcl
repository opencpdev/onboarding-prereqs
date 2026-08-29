# =============================================================================
# tests/egress_dispatch.tftest.hcl — H-06's actual acceptance: "fw/route/
# assoc only when enabled". This is a genuinely different angle from
# tests/egress*.tftest.hcl (which test the module directly, bypassing the
# root's `count` gate entirely) — this tests the ROOT config's dispatch.
#
# Scope note: only the "disabled -> none" half is tested here, via `plan`
# (a disabled module's output is a definite `null`, not a computed value, so
# no apply/mocking of chained resource ids is needed — cheap and reliable).
# The "enabled -> real fw/route/assoc" half is intentionally NOT re-tested
# via a full root-level apply: that would require overriding every chained
# computed id (vnet -> subnet -> firewall -> route table) across modules,
# which is fragile (see egress_associations.tftest.hcl's cross-run
# override_resource bug) and redundant — tests/egress.tftest.hcl +
# tests/egress_associations.tftest.hcl already thoroughly prove the egress
# module produces correct fw/route/assoc given real inputs.
# =============================================================================

mock_provider "azurerm" {}

# K-03: modules/access now declares an azuread resource, so the provider is
# configured during plan even when the CA policy is count-gated to zero.
# Without this mock, every root-level run fails on Azure CLI authentication.
mock_provider "azuread" {}

run "egress_disabled_produces_no_egress_outputs" {
  command = plan

  variables {
    input_file = "tests/data/valid.yaml"
  }

  assert {
    condition     = output.firewall_private_ip == null
    error_message = "egress.enabled=false must not produce a firewall_private_ip output"
  }

  assert {
    condition     = output.route_table_id == null
    error_message = "egress.enabled=false must not produce a route_table_id output"
  }

  # known B-10 quirk: terraform test treats a failed check{} as a hard
  # failure; valid.yaml's apiServerSubnet is deliberately /28 (Azure's
  # documented minimum), which always trips this advisory.
  expect_failures = [check.aks_apiserver_subnet_size]
}
