# =============================================================================
# tests/outbound_authored.tftest.hcl — E-1: `aks.outboundType` becomes
# LOAD-BEARING.
#
# WHAT E-1 ACTUALLY CHANGES, stated precisely because the one-line summary of
# this row was wrong twice. `aks.outboundType` was ALREADY an accepted key
# before E-1: `inputs/schema.cue` admits it, both shipped inputs write it, and
# validation.tf rejected an authored `userDefinedRouting` when no firewall
# would exist. What it was NOT was load-bearing -- `main.tf` wires the module
# from `local.outbound_type`, so whatever the operator wrote was validated in
# ONE direction and then ignored. E-1 closes the matrix.
#
# IT IS A CROSS-CHECK, NOT AN OVERRIDE, and that distinction is the design:
#   * the WIRED value always comes from the E-2 derivation;
#   * an authored value must AGREE with it, or the plan is rejected;
#   * so an accepted authored value never changes the outcome -- what it buys
#     is a plan-time failure when the operator's belief and the config's
#     implication disagree.
# An override was considered and rejected: `egress.create` associates a
# 0.0.0.0/0 route table to the node subnets, so a cluster that opted out with
# `loadBalancer` while that route table exists has no working egress. Letting
# the authored value win would let an operator build exactly that. And because
# `outbound_type` is CREATE-TIME, the failure mode of a wrong override is a
# REPLACED live cluster, while the failure mode of ignoring a typo is a typo.
# The safer direction is the one where the authored value can only ever
# reject, never steer.
#
# WRITTEN BEFORE THE IMPLEMENTATION AND EXPECTED TO FAIL: `local.outbound_type_
# authored`, `local.outbound_type_derived` and `local.outbound_type_conflict`
# do not exist yet, and neither does the loadBalancer-with-a-firewall arm.
# =============================================================================

mock_provider "azurerm" {}
mock_provider "azuread" {}
mock_provider "azapi" {}

# ---------------------------------------------------------------------------
# 1. THE ARM THAT DID NOT EXIST. Firewall WILL exist + authored loadBalancer.
#    Pre-E-1 this planned CLEAN and built a cluster with no working egress.
# ---------------------------------------------------------------------------
run "authored_loadBalancer_while_the_firewall_WILL_EXIST_is_rejected" {
  command = plan

  variables {
    input_file = "tests/data/bad-outbound-lb-with-firewall.yaml"
  }

  # Two PRE-EXISTING advisories, inherited from egress-enabled.yaml and
  # unrelated to E-1: the /28 apiServerSubnet (Azure's hard minimum) and
  # monitoring-without-a-workspace. Declared so this run fails on the E-1
  # property it tests and not on advisories it never set out to exercise.
  expect_failures = [
    terraform_data.v_outbound_lb_contradicts_firewall,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

# ---------------------------------------------------------------------------
# 2. THE MIRROR, WHICH ALREADY EXISTED. No firewall + authored
#    userDefinedRouting. Kept here so both rejections are read in one file and
#    future edit cannot close one arm while silently opening the other.
# ---------------------------------------------------------------------------
run "authored_userDefinedRouting_with_NO_firewall_is_still_rejected" {
  command = plan

  variables {
    input_file = "tests/data/bad-outboundtype.yaml"
  }

  expect_failures = [

    terraform_data.v_outbound_udr_requires_firewall,

    check.aks_apiserver_subnet_size,

    check.aks_oms_agent_requires_workspace,

  ]
}

# ---------------------------------------------------------------------------
# 3. AGREEMENT IS ACCEPTED (the firewall-exists half).
# ---------------------------------------------------------------------------
run "authored_userDefinedRouting_agreeing_with_a_BUILT_firewall_is_accepted" {
  command = plan

  variables {
    input_file = "tests/data/egress-enabled.yaml"
  }

  assert {
    condition     = local.outbound_type_authored == "userDefinedRouting"
    error_message = "the authored value must be READ -- before E-1 it was parsed and then ignored, which is the defect this row repairs"
  }

  assert {
    condition     = local.outbound_type_conflict == false
    error_message = "an authored value that agrees with the derivation is not a conflict"
  }

  assert {
    condition     = local.outbound_type == "userDefinedRouting"
    error_message = "the firewall is being built, so the wired value is userDefinedRouting"
  }

  # Both advisories are PRE-EXISTING and inherited from egress-enabled.yaml --
  # the /28 apiServerSubnet (Azure's hard minimum) and monitoring without a
  # workspace. Declared so this run fails on its own property, not on an
  # advisory it never set out to exercise.
  expect_failures = [
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

# ---------------------------------------------------------------------------
# 4. AGREEMENT IS ACCEPTED (the no-firewall half). valid.yaml is this case
#    already, which is why no pre-E-1 config starts failing.
# ---------------------------------------------------------------------------
run "authored_loadBalancer_agreeing_with_NO_firewall_is_accepted" {
  command = plan

  variables {
    input_file = "tests/data/valid.yaml"
  }

  assert {
    condition     = local.outbound_type_authored == "loadBalancer" && local.outbound_type_conflict == false
    error_message = "valid.yaml authors loadBalancer with egress disabled -- the agreeing case, which must plan clean"
  }

  expect_failures = [check.aks_apiserver_subnet_size]
}

# ---------------------------------------------------------------------------
# 5. SILENCE STILL DERIVES. The key is OPTIONAL; omitting it is every config
#    written before E-1 and must not become an error.
# ---------------------------------------------------------------------------
run "an_ABSENT_outboundType_still_DERIVES_the_value" {
  command = plan

  variables {
    input_file = "tests/data/outbound-absent-with-firewall.yaml"
  }

  assert {
    condition     = local.outbound_type_authored == null
    error_message = "an absent key must resolve to null, not to a string -- `null` is what separates \"said nothing\" from \"said loadBalancer\", and collapsing the two would make the conflict check fire on silence"
  }

  assert {
    condition     = local.outbound_type == "userDefinedRouting" && local.outbound_type_conflict == false
    error_message = "with nothing authored the E-2 derivation supplies the value and there is nothing to conflict with"
  }

  # Both advisories are PRE-EXISTING and inherited from egress-enabled.yaml --
  # the /28 apiServerSubnet (Azure's hard minimum) and monitoring without a
  # workspace. Declared so this run fails on its own property, not on an
  # advisory it never set out to exercise.
  expect_failures = [
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

# ---------------------------------------------------------------------------
# 5b. A NULL-VALUED KEY IS "UNSTATED", NOT "loadBalancer" (round-1 finding 3).
#     `outboundType:` with no value is a DIFFERENT spelling from an absent key
#     and had no fixture, so `locals.tf`'s claim that it falls through as null
#     was untested -- a reviewer mutation collapsing the null to "loadBalancer"
#     survived the entire suite. Collapsing it would turn silence into a stated
#     contradiction and reject a config that says nothing.
# ---------------------------------------------------------------------------
run "a_NULL_VALUED_outboundType_is_unstated_rather_than_loadBalancer" {
  command = plan

  variables {
    input_file = "tests/data/outbound-null-valued-key.yaml"
  }

  assert {
    condition     = local.outbound_type_authored == null
    error_message = "`outboundType:` with no value must resolve to null (unstated). Defaulting it to a string makes silence contradict a firewall that will exist, and rejects a config that stated nothing -- the mutation that proves this run is `try(local.aks.outboundType, \"loadBalancer\")`"
  }

  assert {
    condition     = local.outbound_type_conflict == false && local.outbound_type == "userDefinedRouting"
    error_message = "a null-valued key states nothing, so there is nothing to conflict with and the E-2 derivation supplies userDefinedRouting here"
  }

  expect_failures = [
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

# ---------------------------------------------------------------------------
# 6. THE RETAIN QUADRANT. A retained, STATED-DEPLOYED firewall is standing, so
#    an authored userDefinedRouting agrees. This is the case whose silent
#    mis-derivation opened E-1 and E-2 in the first place.
# ---------------------------------------------------------------------------
run "authored_userDefinedRouting_for_a_RETAINED_and_STANDING_firewall_is_accepted" {
  command = plan

  variables {
    input_file = "tests/data/lifecycle-egress-retain-udr-authored.yaml"
  }

  assert {
    condition     = local.outbound_type_conflict == false && local.outbound_type == "userDefinedRouting"
    error_message = "a retained firewall that the operator states is DEPLOYED is standing, so routing through it is the coherent value and the authored value agrees"
  }

  # `check.retained_resources_unmanaged` is O-07's advisory and fires on every
  # retain, deployed or not -- this fixture retains egress, so it is expected
  # here and says nothing about E-1.
  expect_failures = [
    check.aks_apiserver_subnet_size,
    check.retained_resources_unmanaged,
  ]
}

# ---------------------------------------------------------------------------
# 7. THE ENUM. Azure names four outbound types; this stack supports two.
# ---------------------------------------------------------------------------
run "an_UNKNOWN_outboundType_is_rejected" {
  command = plan

  variables {
    input_file = "tests/data/bad-outbound-enum.yaml"
  }

  expect_failures = [terraform_data.v_outbound_type_value, check.aks_apiserver_subnet_size]
}

# ---------------------------------------------------------------------------
# 8. THE GUARD IS GATED ON THE CLUSTER BEING CREATED. `outbound_type` is a
#    create-time property of a cluster; with no cluster there is nothing to get
#    wrong, and rejecting here would break every config that disables aks while
#    leaving an egress stanza in place.
# ---------------------------------------------------------------------------
run "a_contradiction_is_NOT_rejected_when_no_cluster_is_being_created" {
  command = plan

  variables {
    input_file = "tests/data/outbound-contradiction-but-aks-not-created.yaml"
  }

  assert {
    condition     = local.outbound_type_conflict == true
    error_message = "the contradiction is still VISIBLE in the local -- it is the precondition that declines to act on it, not the derivation that hides it"
  }
}
