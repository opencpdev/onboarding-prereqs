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
#
# R-62 SPLIT `terraform_data.naming` INTO ONE OBJECT PER RULE, and every
# `expect_failures` below now names the RULE it is written for. The entries were
# taken from a MEASURED map (one probe per fixture, planned with no
# `expect_failures`, failing objects read out of Terraform's own diagnostics),
# never from what makes a run green.
#
# THAT MAP IS ALSO WHY `unprefixed_subnet_name_fails` EXISTS. It measured that
# the subnet-prefix rule had never been shown to fire -- not in this suite, not
# anywhere -- because every fixture that tripped a DL-1 rule tripped the
# resource-name one. While both rules hung off a single object that was
# invisible: the one run naming `terraform_data.naming` was satisfied by
# whichever of the two fired. R-27 counted the two rules on one object and did
# not action it; this is what the count was hiding.
#
# THE FIGURES ARE DELIBERATELY NOT WRITTEN HERE. Read them from the run:
# `/home/ubuntu/.claude-bg/r62_fixmap.log`. An earlier draft of this comment
# quoted the fixture total and the number tripping a rule, and BOTH were stale
# inside this item's own commit -- adding `unprefixed_subnet_name_fails` moved
# each by one. That is CLAUDE.md's STOPPING RULE 3 exactly: a number that is
# not asserted by a live check must not be written down at all, and the record
# of a measurement is the log that measured it, cited by path.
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
  expect_failures = [check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace, terraform_data.n_resource_names]
}

run "unprefixed_subnet_name_fails" {
  # violates: network.subnets[].name must carry the "opencp-dev-" prefix unless
  # it is one of the two Azure-reserved names (D-01, DL-1).
  #
  # DISTINCT ON THE AXIS UNDER TEST, not merely distinct from valid.yaml (R-30):
  # the fixture ADDS an unprefixed subnet rather than renaming one, so every
  # existing reference still resolves and `aks.name` stays prefixed. The
  # measured failing set therefore names terraform_data.n_subnet_names and NOT
  # terraform_data.n_resource_names -- which is the proof that the split bought
  # something: before it, one object answered for both rules and this run could
  # not have told them apart.
  command = plan
  variables {
    input_file = "tests/data/bad-naming-unprefixed-subnet.yaml"
  }
  expect_failures = [check.aks_apiserver_subnet_size, terraform_data.n_subnet_names]
}
