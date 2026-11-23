# =============================================================================
# tests/repoint_gating.tftest.hcl -- ROUND-4 F4: every shape precondition gates
# on the RESOLVED lifecycle intent, not the raw `enabled` flag.
#
# WHY THIS FILE EXISTS. O-03 re-pointed 47 predicates in validation.tf from
# `try(local.<lvl>.enabled, false)` to `local.lifecycle_resolved["<lvl>"].create`.
# MEASURED by round-4 review: reverting ALL 47 left the full native suite green.
# Not an equivalent mutant -- the two predicates differ on a reachable,
# schema-legal input -- but NO committed fixture carried `enabled:false` with
# `lifecycle.create:true`, so nothing could see the difference. The probe that
# found it was run in a terminal and never encoded, which is the exact defect
# R-30 exists to prevent.
#
# ONE FIXTURE PER LEVEL, DELIBERATELY. A single fixture setting the disagreement
# on all seven levels would leave `expect_failures` satisfied by any ONE level's
# precondition, so reverting the other six would stay green -- an isolation
# boundary too broad to prove anything (the R-27 mistake). Each fixture here
# breaks exactly one level's required keys.
#
# WHAT THIS PROVES, precisely: that each LEVEL's shape precondition reads its own
# resolved `create`. It does NOT prove all 47 sites individually -- several sites
# share a level and a fixture cannot separate them. Stated rather than implied.
# =============================================================================

mock_provider "azurerm" {}
mock_provider "azuread" {}

run "network_shape_precondition_gates_on_RESOLVED_create_not_raw_enabled" {
  command = plan

  variables {
    input_file = "tests/data/bad-lifecycle-create-true-enabled-false-network.yaml"
  }

  # `network` resolves create:true (explicit block beats `enabled:false`) with its
  # required keys blanked. The purpose-built precondition must fire. Revert this
  # level's predicates to `try(local.network.enabled, false)` and it goes silent.
  # The B-07 subnet advisory is NOT declared here: this fixture blanks
  # `network.subnets` to `[]`, so there is no apiServerSubnet prefix to measure
  # and the check is vacuously true. Declaring it fails with "Missing expected
  # failure". Every OTHER fixture keeps valid.yaml's /28 and so must declare it.
  # ROUND-1 FINDING 3 RESTORED THIS ENTRY. E-2 briefly re-scoped
  # `check.retained_resources_unmanaged` to stated-deployed retains only,
  # which silenced it here and on 13 other committed fixtures -- a net
  # NARROWING of AC-8. The check now fires on the UNION of explicit and
  # deployed retains, so this explicit retain is warned about again.
  expect_failures = [terraform_data.v_network_shape, check.retained_resources_unmanaged]
}

run "identity_shape_precondition_gates_on_RESOLVED_create_not_raw_enabled" {
  command = plan

  variables {
    input_file = "tests/data/bad-lifecycle-create-true-enabled-false-identity.yaml"
  }

  # `identity` resolves create:true (explicit block beats `enabled:false`) with its
  # required keys blanked. The purpose-built precondition must fire. Revert this
  # level's predicates to `try(local.identity.enabled, false)` and it goes silent.
  # aks and access are RETAINED in this fixture (see its comments), so the B-07
  # advisory is vacuous and must not be declared.
  # ROUND-1 FINDING 3 RESTORED THIS ENTRY. E-2 briefly re-scoped
  # `check.retained_resources_unmanaged` to stated-deployed retains only,
  # which silenced it here and on 13 other committed fixtures -- a net
  # NARROWING of AC-8. The check now fires on the UNION of explicit and
  # deployed retains, so this explicit retain is warned about again.
  expect_failures = [terraform_data.v_identity_shape, check.retained_resources_unmanaged]
}

run "egress_shape_precondition_gates_on_RESOLVED_create_not_raw_enabled" {
  command = plan

  variables {
    input_file = "tests/data/bad-lifecycle-create-true-enabled-false-egress.yaml"
  }

  # `egress` resolves create:true (explicit block beats `enabled:false`) with its
  # required keys blanked. The purpose-built precondition must fire. Revert this
  # level's predicates to `try(local.egress.enabled, false)` and it goes silent.
  expect_failures = [terraform_data.v_egress_shape, check.aks_apiserver_subnet_size]
}

run "aks_shape_precondition_gates_on_RESOLVED_create_not_raw_enabled" {
  command = plan

  variables {
    input_file = "tests/data/bad-lifecycle-create-true-enabled-false-aks.yaml"
  }

  # `aks` resolves create:true (explicit block beats `enabled:false`) with its
  # required keys blanked. The purpose-built precondition must fire. Revert this
  # level's predicates to `try(local.aks.enabled, false)` and it goes silent.
  expect_failures = [
    terraform_data.v_cidr_parse,
    terraform_data.v_aks_node_subnet_exists,
    check.aks_apiserver_subnet_size,
  ]
}

run "bastion_shape_precondition_gates_on_RESOLVED_create_not_raw_enabled" {
  command = plan

  variables {
    input_file = "tests/data/bad-lifecycle-create-true-enabled-false-bastion.yaml"
  }

  # `bastion` resolves create:true (explicit block beats `enabled:false`) with its
  # required keys blanked. The purpose-built precondition must fire. Revert this
  # level's predicates to `try(local.bastion.enabled, false)` and it goes silent.
  expect_failures = [terraform_data.v_bastion_sku, check.aks_apiserver_subnet_size]
}

run "access_shape_precondition_gates_on_RESOLVED_create_not_raw_enabled" {
  command = plan

  variables {
    input_file = "tests/data/bad-lifecycle-create-true-enabled-false-access.yaml"
  }

  # `access` resolves create:true (explicit block beats `enabled:false`) with its
  # required keys blanked. The purpose-built precondition must fire. Revert this
  # level's predicates to `try(local.access.enabled, false)` and it goes silent.
  expect_failures = [terraform_data.v_access_shape, check.aks_apiserver_subnet_size]
}

run "remote_dns_shape_precondition_gates_on_RESOLVED_create_not_raw_enabled" {
  command = plan

  variables {
    input_file = "tests/data/bad-lifecycle-create-true-enabled-false-dnsresolver.yaml"
  }

  # `remote_dns` resolves create:true (explicit block beats `enabled:false`) with its
  # required keys blanked. The purpose-built precondition must fire. Revert this
  # level's predicates to `try(local.dns_resolver.enabled, false)` and it goes silent.
  expect_failures = [
    terraform_data.v_dns_resolver_requires_network,
    check.aks_apiserver_subnet_size,
  ]
}
