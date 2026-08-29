# =============================================================================
# tests/naming.tftest.hcl — native terraform test coverage for naming.tf's
# prefix validation + reserved-name guard (D-01, D-02, DL-1).
#
# Every run inherits the same `check.aks_apiserver_subnet_size` advisory as
# tests/validation.tftest.hcl's runs (B-10) — every fixture here derives from
# valid.yaml's deliberate /28 apiserver subnet, and `terraform test` treats a
# failed check{} assertion as a hard run failure.
#
# mock_provider "azurerm" added once Epic F/G's modules started calling real
# azurerm resources from the root config (same reason as validation.tftest.hcl).
# =============================================================================

mock_provider "azurerm" {}

# K-03: modules/access now declares an azuread resource, so the provider is
# configured during plan even when the CA policy is count-gated to zero.
# Without this mock, every root-level run fails on Azure CLI authentication.
mock_provider "azuread" {}

run "valid_names_all_prefixed" {
  # valid.yaml's names are all correctly prefixed (DL-1), and the two
  # reserved subnet names (AzureFirewallSubnet/AzureBastionSubnet) are
  # present and correctly exempted from the prefix rule.
  command = plan
  variables {
    input_file = "tests/data/valid.yaml"
  }
  expect_failures = [check.aks_apiserver_subnet_size]
}

run "minimal_names_all_prefixed" {
  # minimal.yaml has no reserved subnets at all — confirms the naming check
  # doesn't require their presence, only exempts them when present.
  command = plan
  variables {
    input_file = "tests/data/minimal.yaml"
  }
  expect_failures = [check.aks_apiserver_subnet_size]
}

run "unprefixed_aks_name_fails" {
  # violates: aks.name must carry the "opencp-dev-" prefix (D-01, DL-1)
  command = plan
  variables {
    input_file = "tests/data/bad-naming-unprefixed.yaml"
  }
  expect_failures = [terraform_data.naming, check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
}
