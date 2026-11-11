# =============================================================================
# tests/deployed.tftest.hcl — E-2: `lifecycle.deployed`, a FACT key.
#
# `create`/`delete` say what the operator WANTS. Nothing in `input.yaml` said
# what is TRUE in Azure, so `retain` carried two opposite realities in one
# spelling -- "the firewall is standing, stop managing it" and "I never wanted
# one" -- and the code had to GUESS which. It guessed from the presence of a
# `lifecycle` block (`source == "level"`). Round 7b enumerated 240 spellings
# and measured 22 wrong, 18 of them silently accepted. `outbound_type` is
# CREATE-TIME, so a wrong value proposes REPLACING a live private cluster.
#
# E-2 replaces the guess with a lookup. This file pins the lookup in both
# directions, because a fact key that is only ever read as `true` proves
# nothing that block presence did not already prove.
#
# WRITTEN BEFORE THE IMPLEMENTATION AND EXPECTED TO FAIL: `lifecycle.deployed`,
# `local.lifecycle_resolved[*].deployed`, `local.retained_levels_deployed` and
# `output.retained_resources_deployed` do not exist yet.
# =============================================================================

mock_provider "azurerm" {}
mock_provider "azuread" {}
mock_provider "azapi" {}

# ---------------------------------------------------------------------------
# 1. THE DEFAULT. Absent means NOT deployed -- the conservative reading of
#    silence, and the one that keeps every pre-E-2 config meaning what it said.
# ---------------------------------------------------------------------------
run "deployed_defaults_to_FALSE_when_nothing_states_it" {
  command = plan

  variables {
    input_file = "tests/data/valid.yaml"
  }

  assert {
    condition     = local.lifecycle_resolved["egress"].deployed == false
    error_message = "a config that never mentions `deployed` must resolve it to false -- defaulting to true would silently assert that resources exist in Azure on the operator's behalf, which is the class of guess E-2 exists to delete"
  }

  # `check.aks_apiserver_subnet_size` is a PRE-EXISTING advisory, unrelated to
  # E-2: every fixture here inherits valid.yaml's /28 apiServerSubnet, which is
  # Azure's hard minimum. It is declared so this run fails on the E-2 property
  # it is testing and not on an advisory it never set out to exercise -- the
  # first red run of this file failed on exactly that and said nothing about
  # `deployed`. Same convention as tests/retained.tftest.hcl.
  expect_failures = [check.aks_apiserver_subnet_size]

}

# ---------------------------------------------------------------------------
# 2. THE LEVEL SPELLING IS READ.
# ---------------------------------------------------------------------------
run "an_explicit_level_deployed_TRUE_is_read" {
  command = plan

  variables {
    input_file = "tests/data/lifecycle-egress-retain-deployed-true.yaml"
  }

  assert {
    condition     = local.lifecycle_resolved["egress"].deployed == true
    error_message = "`egress.lifecycle.deployed: true` must resolve to true -- if this fails the key is being parsed into nothing and every assertion below is vacuous"
  }

  # `check.aks_apiserver_subnet_size` is a PRE-EXISTING advisory, unrelated to
  # E-2: every fixture here inherits valid.yaml's /28 apiServerSubnet, which is
  # Azure's hard minimum. It is declared so this run fails on the E-2 property
  # it is testing and not on an advisory it never set out to exercise -- the
  # first red run of this file failed on exactly that and said nothing about
  # `deployed`. Same convention as tests/retained.tftest.hcl.
  # The retain advisory FIRES here, and that is the feature: this fixture
  # states a retained level is deployed. Declared, not suppressed.
  expect_failures = [check.aks_apiserver_subnet_size, check.retained_resources_unmanaged]

}

# ---------------------------------------------------------------------------
# 3. INHERITANCE. This is the case the pre-E-2 advisory could never see: a
#    level that authors NO `lifecycle` block at all, yet is deployed.
# ---------------------------------------------------------------------------
run "deployed_is_INHERITED_from_defaults_when_the_level_authors_no_block" {
  command = plan

  variables {
    input_file = "tests/data/lifecycle-deployed-from-defaults.yaml"
  }

  assert {
    condition     = local.lifecycle_resolved["egress"].deployed == true
    error_message = "`defaults.lifecycle.deployed` must reach a level that authors no `lifecycle` block -- without inheritance the fact is only expressible by the operators who were already expressing it, and the silent-advisory gap E-2 closes stays open"
  }

  assert {
    condition     = local.lifecycle_resolved["egress"].source != "level"
    error_message = "this fixture must reach retain through the `enabled` sugar, not through a level block -- if `source` says level the fixture has drifted and run 8 below is no longer testing block-independence"
  }

  # `check.aks_apiserver_subnet_size` is a PRE-EXISTING advisory, unrelated to
  # E-2: every fixture here inherits valid.yaml's /28 apiServerSubnet, which is
  # Azure's hard minimum. It is declared so this run fails on the E-2 property
  # it is testing and not on an advisory it never set out to exercise -- the
  # first red run of this file failed on exactly that and said nothing about
  # `deployed`. Same convention as tests/retained.tftest.hcl.
  # The retain advisory FIRES here, and that is the feature: this fixture
  # states a retained level is deployed. Declared, not suppressed.
  # R-52: the EGRESS advisory now fires here too, and this run is one of the
  # two places that proves it. The fixture reaches retain through the
  # `enabled` sugar and inherits its `deployed` fact from `defaults`, so the
  # fact steering `outbound_type` never named egress. Declared rather than
  # suppressed -- the run's own claim is the inheritance asserted above.
  expect_failures = [check.aks_apiserver_subnet_size, check.retained_resources_unmanaged, check.egress_retained_without_prior_deployment]

}

# ---------------------------------------------------------------------------
# 3b. A NULL-VALUED `deployed` FALLS THROUGH -- it is not "authored as null".
#     ROUND-1 FINDING 6: without this run, mutant M12 (swap `coalesce` for a
#     bare `try`) survives the entire 191-run suite. `try` hands the null
#     straight through; `coalesce` skips it. Both assertions are needed: the
#     VALUE alone cannot tell them apart today (null and false are both falsy
#     at the current consumers), so `deployed_source` carries the discrimination.
# ---------------------------------------------------------------------------
run "a_NULL_valued_deployed_falls_through_rather_than_being_read_as_authored" {
  command = plan

  variables {
    input_file = "tests/data/bad-lifecycle-egress-retain-deployed-null.yaml"
  }

  assert {
    condition     = local.lifecycle_resolved["egress"].deployed == false
    error_message = "`deployed:` with no value must resolve to the default false -- a bare `try()` here returns the null itself, which is falsy at today's two consumers and would therefore hide until a third consumer read it as a boolean"
  }

  assert {
    condition     = local.lifecycle_resolved["egress"].deployed_source == "unset"
    error_message = "a null `deployed` must not count as STATED -- this is the assertion that actually kills the `try`-for-`coalesce` mutant, because the resolved VALUE is false either way"
  }

  # Explicit retain with nothing stated: the union advisory fires, and the
  # egress ambiguity warning fires too -- the level said nothing about itself.
  expect_failures = [check.aks_apiserver_subnet_size, check.retained_resources_unmanaged, check.egress_retained_without_prior_deployment]
}

# ---------------------------------------------------------------------------
# 4. PRECEDENCE. Level beats defaults, exactly as it does for create/delete.
# ---------------------------------------------------------------------------
run "a_level_deployed_FALSE_beats_defaults_deployed_TRUE" {
  command = plan

  variables {
    input_file = "tests/data/lifecycle-deployed-level-overrides-defaults.yaml"
  }

  assert {
    condition     = local.lifecycle_resolved["egress"].deployed == false
    error_message = "the level must beat `defaults` on the deployed axis -- a precedence that holds for create/delete but inverts for deployed would be a trap, since the three keys are authored in the same block"
  }

  # `check.aks_apiserver_subnet_size` is a PRE-EXISTING advisory, unrelated to
  # E-2: every fixture here inherits valid.yaml's /28 apiServerSubnet, which is
  # Azure's hard minimum. It is declared so this run fails on the E-2 property
  # it is testing and not on an advisory it never set out to exercise -- the
  # first red run of this file failed on exactly that and said nothing about
  # `deployed`. Same convention as tests/retained.tftest.hcl.
  # The retain advisory FIRES here, and that is the feature: this fixture
  # states a retained level is deployed. Declared, not suppressed.
  expect_failures = [check.aks_apiserver_subnet_size, check.retained_resources_unmanaged]

}

# ---------------------------------------------------------------------------
# 5. THE FACT DRIVES outbound_type -- POSITIVE DIRECTION.
# ---------------------------------------------------------------------------
run "outbound_type_is_UDR_when_egress_is_retained_AND_deployed" {
  command = plan

  variables {
    input_file = "tests/data/lifecycle-egress-retain-deployed-true.yaml"
  }

  assert {
    condition     = local.egress_present == true
    error_message = "a retained egress the operator states is deployed must count as present -- the firewall is standing and the live cluster is routing through it"
  }

  assert {
    condition     = local.outbound_type == "userDefinedRouting"
    error_message = "a standing firewall must yield userDefinedRouting -- loadBalancer here is the severe direction: outbound_type is create-time, so it proposes replacing a live private cluster"
  }

  # `check.aks_apiserver_subnet_size` is a PRE-EXISTING advisory, unrelated to
  # E-2: every fixture here inherits valid.yaml's /28 apiServerSubnet, which is
  # Azure's hard minimum. It is declared so this run fails on the E-2 property
  # it is testing and not on an advisory it never set out to exercise -- the
  # first red run of this file failed on exactly that and said nothing about
  # `deployed`. Same convention as tests/retained.tftest.hcl.
  # The retain advisory FIRES here, and that is the feature: this fixture
  # states a retained level is deployed. Declared, not suppressed.
  expect_failures = [check.aks_apiserver_subnet_size, check.retained_resources_unmanaged]

}

# ---------------------------------------------------------------------------
# 6. THE FALSIFIER. An explicit `lifecycle` block IS present, so the pre-E-2
#    rule (`source == "level"`) derived userDefinedRouting. The operator states
#    deployed:false. If this run yields UDR, the code has gone back to reading
#    block presence instead of the stated fact, and E-2 has been undone.
# ---------------------------------------------------------------------------
run "outbound_type_is_LB_when_egress_is_retained_and_NOT_deployed" {
  command = plan

  variables {
    input_file = "tests/data/lifecycle-egress-retain-deployed-false.yaml"
  }

  assert {
    condition     = local.lifecycle_resolved["egress"].source == "level"
    error_message = "this fixture must carry an explicit level block -- that is the whole point of it: without the block it cannot falsify the block-presence rule it exists to falsify"
  }

  assert {
    condition     = local.egress_present == false
    error_message = "block presence must no longer imply standing -- this config authors a lifecycle block AND states deployed:false, and the stated fact is the one that counts"
  }

  assert {
    condition     = local.outbound_type == "loadBalancer"
    error_message = "a retain the operator states is NOT deployed must yield loadBalancer -- deriving userDefinedRouting would route a new cluster through a firewall that does not exist"
  }

  # `check.aks_apiserver_subnet_size` is a PRE-EXISTING advisory, unrelated to
  # E-2: every fixture here inherits valid.yaml's /28 apiServerSubnet, which is
  # Azure's hard minimum. It is declared so this run fails on the E-2 property
  # it is testing and not on an advisory it never set out to exercise -- the
  # first red run of this file failed on exactly that and said nothing about
  # `deployed`. Same convention as tests/retained.tftest.hcl.
  # ROUND-1 FINDING 3: this fixture authors an EXPLICIT retain block, so the
  # advisory fires on the UNION even though it states `deployed: false`. That is
  # the restored AC-8 behaviour: the explicit-block population keeps its warning,
  # and `deployed` only decides how severely the message is worded. The run's own
  # claim -- that outbound_type is loadBalancer -- is unaffected.
  expect_failures = [check.aks_apiserver_subnet_size, check.retained_resources_unmanaged]

}

# ---------------------------------------------------------------------------
# 7. THE RETAINED-AND-DEPLOYED SET. Both directions: a retain that is not
#    deployed must be ABSENT, or the set is just `retained_levels` renamed.
# ---------------------------------------------------------------------------
run "the_deployed_retained_set_excludes_a_retain_that_is_not_deployed" {
  command = plan

  variables {
    input_file = "tests/data/lifecycle-egress-retain-deployed-false.yaml"
  }

  assert {
    condition     = contains(output.retained_resources, "egress")
    error_message = "egress resolves to retain here, so the FULL retained list must still name it -- the report lists every retain regardless of the deployed fact"
  }

  assert {
    condition     = !contains(output.retained_resources_deployed, "egress")
    error_message = "a retain stated as NOT deployed must be absent from the deployed subset -- if it appears, the subset is tracking intent rather than fact and the advisory will warn about resources that do not exist"
  }

  # `check.aks_apiserver_subnet_size` is a PRE-EXISTING advisory, unrelated to
  # E-2: every fixture here inherits valid.yaml's /28 apiServerSubnet, which is
  # Azure's hard minimum. It is declared so this run fails on the E-2 property
  # it is testing and not on an advisory it never set out to exercise -- the
  # first red run of this file failed on exactly that and said nothing about
  # `deployed`. Same convention as tests/retained.tftest.hcl.
  # ROUND-1 FINDING 3: the UNION advisory fires here -- this fixture authors an
  # EXPLICIT retain block. That is the point of the union: the warning is NOT
  # conditional on the operator having heard of `deployed`. This run's own claim
  # is the SUBSET's membership, asserted positively and negatively above, which
  # `expect_failures` could never have proven on its own.
  expect_failures = [check.aks_apiserver_subnet_size, check.retained_resources_unmanaged]

}

# ---------------------------------------------------------------------------
# 8. THE ACCEPTANCE CLAUSE. The advisory fires on a retained-AND-deployed level
#    REGARDLESS of whether a `lifecycle` block was authored. Before E-2 this
#    exact config was silent, and silence is the failure mode that matters:
#    the resource is standing and billing while the plan says nothing.
# ---------------------------------------------------------------------------
run "the_advisory_FIRES_on_a_retained_deployed_level_that_authored_no_lifecycle_block" {
  command = plan

  variables {
    input_file = "tests/data/lifecycle-deployed-from-defaults.yaml"
  }

  assert {
    condition     = contains(output.retained_resources_deployed, "egress")
    error_message = "a level that is retained and deployed must reach the deployed subset even though it authors no `lifecycle` block -- pinning this positively matters because `expect_failures` alone is satisfied by an advisory that fired on the wrong rows, or on none"
  }

  # The retain advisory is the assertion; the subnet-size advisory is the
  # pre-existing noise described above. Both must be declared or the run
  # fails on whichever fires first.
  # R-52: the EGRESS advisory now fires here too, and this run is one of the
  # two places that proves it. The fixture reaches retain through the
  # `enabled` sugar and inherits its `deployed` fact from `defaults`, so the
  # fact steering `outbound_type` never named egress. Declared rather than
  # suppressed -- the run's own claim is the inheritance asserted above.
  expect_failures = [check.aks_apiserver_subnet_size, check.retained_resources_unmanaged, check.egress_retained_without_prior_deployment]
}

# ---------------------------------------------------------------------------
# 9. R-52. A `defaults`-TIER FACT DOES NOT ANSWER FOR ONE LEVEL.
#
#    This is the OTHER SIDE of round-1 finding 5. That finding found a global
#    `defaults.lifecycle.deployed` SILENCING the ambiguity warning about an
#    EXPLICIT egress retain, and re-scoped the escape hatch to
#    `deployed_source == "level"` -- "only a statement ABOUT THIS LEVEL can
#    resolve this level's ambiguity". The hatch was fixed; the SCOPE was not.
#    A retain spelled with the `enabled: false` sugar never enters
#    `retained_levels_explicit` at all, so the advisory never reached the hatch
#    and stayed silent however the fact was stated.
#
#    WHY IT IS NOT COSMETIC. The global statement is still READ: it reaches
#    the level through `_lifecycle_default_deployed`, so `local.egress_present`
#    turns true and `outbound_type` is derived as `userDefinedRouting` from a
#    sentence that never mentioned egress. `outbound_type` is CREATE-TIME -- a
#    wrong value proposes REPLACING a live private cluster -- and the one
#    surface that exists to say "this value rests on a guess" said nothing.
#
#    THE DERIVATION IS DELIBERATELY UNCHANGED. Inheritance is E-2's contract
#    (section 3 above pins it) and a `defaults` statement is still the best
#    fact available. What changes is that the operator is TOLD the fact came
#    from a global default rather than from a statement about this level.
#
#    WRITTEN BEFORE THE IMPLEMENTATION AND EXPECTED TO FAIL: today
#    `check.egress_retained_without_prior_deployment` does not fire on this
#    config, so declaring it here is an expected failure that never arrives.
# ---------------------------------------------------------------------------
run "a_DEFAULTS_tier_deployed_fact_does_NOT_resolve_a_SUGAR_spelled_retains_ambiguity" {
  command = plan

  variables {
    input_file = "tests/data/lifecycle-deployed-from-defaults.yaml"
  }

  # The fixture is R-52's shape, pinned term by term rather than assumed. Each
  # of these is a term of the check's own condition, so a fixture that drifts
  # on any one of them stops testing R-52 and says so here instead of silently
  # passing on a different config.
  assert {
    condition     = local.lifecycle_resolved["aks"].create
    error_message = "R-52 is about a cluster being CREATED against a retained egress -- with `aks.create` false there is no create-time value to get wrong and the advisory is correctly silent"
  }

  assert {
    condition     = local.lifecycle_resolved["egress"].intent == "retain"
    error_message = "this fixture must reach RETAIN, or there is no ambiguity for a fact to resolve"
  }

  assert {
    condition     = !contains(local.retained_levels_explicit, "egress")
    error_message = "this fixture must reach retain through the `enabled` sugar -- if egress enters the explicit set the advisory already fired before R-52 and this run is testing the case round-1 finding 5 already closed"
  }

  assert {
    condition     = local.lifecycle_resolved["egress"].deployed_source == "defaults"
    error_message = "the fact must arrive from the `defaults` tier -- a `level` source is exactly what the hatch accepts, and `unset` is a different case again"
  }

  # THE HARM, asserted positively. `expect_failures` proves an advisory fired;
  # only this proves there was something to warn ABOUT -- a create-time value
  # steered by a sentence that never named this level.
  assert {
    condition     = local.outbound_type == "userDefinedRouting"
    error_message = "the global `deployed: true` must still STEER the derivation -- if it does not, R-52's harm is gone for a different reason and this run no longer measures the advisory's absence"
  }

  expect_failures = [check.aks_apiserver_subnet_size, check.retained_resources_unmanaged, check.egress_retained_without_prior_deployment]
}
