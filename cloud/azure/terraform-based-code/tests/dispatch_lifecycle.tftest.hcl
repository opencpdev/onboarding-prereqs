# =============================================================================
# tests/dispatch_lifecycle.tftest.hcl — O-03: module `count` reads the RESOLVED
# lifecycle intent, not the raw `enabled` flag.
#
# O-01 computes `local.lifecycle_resolved`; O-02 rejects the illegal intents;
# until this item, `main.tf` ignored both and dispatched on `enabled`.
#
# WHAT THESE RUNS PROVE is that `count` follows the RESOLVED intent -- i.e.
# precedence (an explicit `lifecycle.create` beats the `enabled` sugar) and
# null-safety. They do NOT prove that `enabled: false` retains, and an earlier
# version of this header said they did. MEASURED: `count = 0` plans a DESTROY
# either way; retention comes from `task retain` forgetting the level first.
#
# WRITTEN BEFORE THE IMPLEMENTATION and expected to FAIL.
# =============================================================================

mock_provider "azurerm" {}
mock_provider "azuread" {}

run "an_explicit_lifecycle_create_false_suppresses_the_module_even_when_enabled_is_true" {
  command = plan

  variables {
    input_file = "tests/data/lifecycle-retain-bastion-only.yaml"
  }

  # bastion authors `enabled: true` AND `lifecycle: {create:false, delete:false}`.
  # DL-16 says the explicit block wins, so the resolved intent is RETAIN and the
  # module must NOT be instantiated. Dispatching on `enabled` builds it anyway --
  # which is the defect this run exists to catch.
  assert {
    condition     = output.lifecycle_resolved["bastion"].create == false
    error_message = "precondition for this run: bastion must resolve create:false (retain)"
  }

  assert {
    condition     = length(module.bastion) == 0
    error_message = "module.bastion must have count 0 when the resolved intent is retain -- dispatching on `enabled` gives count 1 and destroys on the next apply instead of retaining"
  }

  expect_failures = [check.aks_apiserver_subnet_size]
}

run "a_bare_enabled_no_longer_aborts_the_plan_with_Null_condition" {
  command = plan

  variables {
    input_file = "tests/data/bad-lifecycle-null-enabled.yaml"
  }

  # R-38, closed as a side effect of this item rather than by a separate fix.
  # The old guards read `try(local.<level>.enabled, false) ? 1 : 0`. `try()`
  # handles a MISSING key but returns a NULL one unchanged, so a bare
  # `enabled:` -- an ordinary typo -- gave `null ? 1 : 0` and stopped the plan
  # with `Error: Null condition`, naming no input file, key or remedy.
  # Routing count through O-01's null-safe resolver removes the hazard: the
  # null falls through to `defaults.lifecycle.create`, which is `true` here.
  assert {
    condition     = output.lifecycle_resolved["bastion"].source == "defaults"
    error_message = "a bare `enabled:` must fall through to the defaults tier, not be read as an authored value"
  }

  assert {
    condition     = length(module.bastion) == 1
    error_message = "R-38: a bare `enabled:` must resolve via defaults (create:true) and dispatch normally, not abort the plan"
  }

  expect_failures = [check.aks_apiserver_subnet_size]
}

run "each_level_count_reads_its_OWN_resolved_key_not_a_siblings" {
  command = plan

  variables {
    input_file = "tests/data/lifecycle-retain-identity-network-present.yaml"
  }

  # CLOSES A MEASURED GAP. Review found that replacing
  # `local.lifecycle_resolved["identity"].create` with `...["network"].create`
  # in main.tf left the FULL suite at 159 passed, 0 failed -- reproduced twice,
  # once on a fresh clone, so not harness masking. The other six levels' 
  # wrong-key mutants were all caught; identity's was not, because no fixture
  # made network and identity resolve DIFFERENTLY while remaining legal.
  # Here network is PRESENT and identity RETAINED, so the two keys disagree.
  # aks and access are retained as well, otherwise the present-requires-present
  # gate would reject the input before these assertions could run.
  assert {
    condition     = output.lifecycle_resolved["network"].create == true && output.lifecycle_resolved["identity"].create == false
    error_message = "precondition: network must be present and identity retained, or this run cannot distinguish the keys"
  }

  assert {
    condition     = length(module.identity) == 0
    error_message = "module.identity must read identity's OWN resolved key -- reading network's gives count 1 here"
  }

  assert {
    condition     = length(module.network) == 1
    error_message = "network is present in this fixture and must still be instantiated"
  }

  # The B-07 subnet advisory no longer fires here: O-03 re-pointed the `check`
  # blocks at the RESOLVED intent too, so an advisory about a level that will
  # not be created is correctly silent. There is no other expected failure, so the list is removed entirely; declaring it fails with
  # "Missing expected failure".

}

run "outbound_type_follows_the_RESOLVED_egress_intent_not_the_raw_enabled_flag" {
  command = plan

  variables {
    input_file = "tests/data/lifecycle-egress-create-true-enabled-false.yaml"
  }

  # ROUND-4 F2 -- A CLEAN-PLANNING BROKEN CLUSTER. `main.tf` dispatches
  # module.egress on the RESOLVED `create`, but `locals.tf` derived
  # `outbound_type` from the RAW `local.egress.enabled`. With the two
  # disagreeing -- legal under DL-16, and `cue vet` accepts it -- the firewall,
  # public IP and route table were BUILT and associated to the node subnets,
  # forcing 0.0.0.0/0 at a firewall, while the cluster was created with
  # `outbound_type = loadBalancer`. No precondition fired; the plan was clean.
  # `outbound_type` is CREATE-TIME, so the cluster is wrong until it is replaced.
  assert {
    condition     = output.lifecycle_resolved["egress"].create == true
    error_message = "precondition for this run: egress must RESOLVE create:true while `enabled` is false, or the two predicates cannot be told apart"
  }

  assert {
    condition     = length(module.egress) == 1
    error_message = "egress must be instantiated -- lifecycle.create:true beats enabled:false (DL-16)"
  }

  assert {
    condition     = local.outbound_type == "userDefinedRouting"
    error_message = "local.outbound_type must follow the RESOLVED egress intent: the firewall IS built here, so routing through it is the only coherent outbound type. Reading the raw `enabled` gives loadBalancer and silently builds a broken cluster."
  }

  # THE DEPENDENCY GRAPH ITSELF IS ASSERTED, not just the behaviour it drives.
  # The `aks -> egress` edge condition is `create || delete`. Its `delete` arm is
  # proven by run `decommissioning_egress_under_a_UDR_cluster_is_rejected`; its
  # `create` arm is NOT reachable through either precondition, because when
  # egress IS created neither rule can fire (the absent-requirements rule needs
  # `!required.create`, the orphan rule needs `required.delete`). MEASURED:
  # dropping the `create` arm left the whole 72-run suite green -- an equivalent
  # mutant with respect to the two RULES.
  # It is NOT equivalent with respect to the GRAPH, and the graph is now a real
  # output: `retain.sh` walks `local._lifecycle_requires` verbatim instead of
  # carrying its own edge list. So the edge is asserted where it actually
  # differs. Recording this as "covered" without this assert would have been the
  # false claim R-30 warns about; deleting the arm instead would have left the
  # emitted graph wrong for every future consumer.
  assert {
    condition     = contains(local._lifecycle_requires["aks"], "egress")
    error_message = "the aks -> egress edge must be present in the emitted dependency graph when egress is CREATED -- `retain.sh` consumes this map directly, and an edge missing here is an edge that script will never enforce"
  }

  expect_failures = [check.aks_apiserver_subnet_size]
}

run "a_bare_enabled_on_EGRESS_no_longer_aborts_the_plan" {
  command = plan

  variables {
    input_file = "tests/data/bad-lifecycle-null-enabled-egress.yaml"
  }

  # ROUND-4 F3 -- R-38 WAS NOT ACTUALLY CLOSED. The existing bare-`enabled:`
  # run nulls only `bastion`, the one level with no raw read left anywhere, so
  # it could not see this. A bare `enabled:` on EGRESS still aborted with
  # `Error: Null condition` at locals.tf (outbound_type) and again at
  # validation.tf (the conditional aks->egress edge, where `try()` passes a
  # null straight through). Fixture distinctness is per-AXIS, not per-file.
  assert {
    condition     = output.lifecycle_resolved["egress"].source == "defaults"
    error_message = "a bare `enabled:` must fall through to the defaults tier"
  }

  assert {
    condition     = local.outbound_type == "userDefinedRouting"
    error_message = "defaults resolve egress create:true here, so outbound_type must be userDefinedRouting -- and computing it must not abort on the null"
  }

  expect_failures = [check.aks_apiserver_subnet_size]
}
