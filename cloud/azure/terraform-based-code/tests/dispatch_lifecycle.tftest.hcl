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

  expect_failures = [check.aks_apiserver_subnet_size, check.retained_resources_unmanaged]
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
  # not be created is correctly silent. It is therefore absent from the list
  # BELOW -- declaring a check that does not fire fails with "Missing expected
  # failure". ROUND-5 FINDING 6: this sentence used to end "there is no other
  # expected failure, so the list is removed entirely", which O-07 falsified
  # two lines later by adding one. A comment that describes a deleted list
  # while a list sits under it is worse than no comment.

  # O-07: this fixture authors an EXPLICIT retaining `lifecycle` block, so
  # `check "retained_resources_unmanaged"` (PRD R-8) correctly fires here.
  # Declared so the advisory does not report this pre-existing run as failed;
  # `terraform test` skips every LATER run in a file once one fails, so an
  # undeclared check does not cost one run, it costs the rest of the file.
  # ROUND-1 FINDING 3 RESTORED THIS ENTRY. E-2 briefly re-scoped
  # `check.retained_resources_unmanaged` to stated-deployed retains only,
  # which silenced it here and on 13 other committed fixtures -- a net
  # NARROWING of AC-8. The check now fires on the UNION of explicit and
  # deployed retains, so this explicit retain is warned about again.
  expect_failures = [check.retained_resources_unmanaged]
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

run "outbound_type_stays_UDR_when_egress_is_RETAINED_and_still_standing" {
  command = plan

  variables {
    input_file = "tests/data/lifecycle-egress-retain-enabled-true.yaml"
  }

  # ROUND-5 F1 -- THE DEFECT ROUND 4 INTRODUCED, and the reason `create` alone is
  # the wrong predicate. RETAIN covers TWO different worlds that `create` cannot
  # tell apart:
  #   enabled:false + retain -> the firewall NEVER EXISTED     -> loadBalancer
  #   enabled:true  + retain -> it EXISTS, we stop managing it -> userDefinedRouting
  # Round 4 read `create` only, so BOTH resolved to loadBalancer. MEASURED on the
  # shipped commit: intent=retain, egress_count=0, outbound_type=loadBalancer, and
  # NO precondition fires -- `terraform plan` accepts it. `outbound_type` is
  # CREATE-TIME, so §9's retain procedure then proposes REPLACING a live private
  # cluster. Pre-round-4 this quadrant was right and the OTHER one was wrong; the
  # predicate needs both halves, which is what `local.egress_present` now is.
  assert {
    condition     = output.lifecycle_resolved["egress"].intent == "retain"
    error_message = "precondition for this run: egress must RESOLVE to retain, or this run cannot see the quadrant it exists to test"
  }

  assert {
    condition     = length(module.egress) == 0
    error_message = "retain means we stop managing it: the module must not be instantiated"
  }

  assert {
    condition     = local.outbound_type == "userDefinedRouting"
    error_message = "a RETAINED egress is still standing in Azure and the live cluster still routes through it -- flipping outbound_type to loadBalancer rewrites a CREATE-TIME attribute and proposes replacing the cluster"
  }

  # E-2: `check.egress_retained_without_prior_deployment` DROPPED. It asks "is
  # the standing/not-standing answer knowable", and this fixture now states the
  # fact, so it is -- the check is silenced by the statement, which is the
  # feature. `check.retained_resources_unmanaged` is KEPT and now fires for a
  # stated reason: the level is retained AND deployed.
  expect_failures = [check.aks_apiserver_subnet_size, check.retained_resources_unmanaged]
}

run "hand_authored_UDR_is_ACCEPTED_when_egress_is_retained_and_standing" {
  command = plan

  variables {
    input_file = "tests/data/lifecycle-egress-retain-udr-authored.yaml"
  }

  # THE SAME PREDICATE, IN THE DL-6 PRECONDITION. That guard rejects an author
  # writing `userDefinedRouting` while egress "is off". If it keeps testing
  # `egress.create`, it FALSELY REJECTS this config -- egress is retained and
  # still standing, so UDR is the only correct value. Two places deciding
  # "does the firewall exist" must decide it the same way; they are now one
  # local, so they cannot drift.
  assert {
    condition     = local.outbound_type == "userDefinedRouting"
    error_message = "the derived value must be UDR here"
  }

  # E-2: `check.egress_retained_without_prior_deployment` DROPPED. It asks "is
  # the standing/not-standing answer knowable", and this fixture now states the
  # fact, so it is -- the check is silenced by the statement, which is the
  # feature. `check.retained_resources_unmanaged` is KEPT and now fires for a
  # stated reason: the level is retained AND deployed.
  expect_failures = [check.aks_apiserver_subnet_size, check.retained_resources_unmanaged]
}

run "a_STATED_deployed_fact_means_standing_however_enabled_is_written" {
  command = plan

  variables {
    input_file = "tests/data/lifecycle-egress-retain-enabled-false.yaml"
  }

  # ROUND-6 F1 -- ROUND 5 FIXED ONE OF THE TWO AUTHORING PATHS. The guide lists
  # `enabled: false` AND `lifecycle: {create:false, delete:false}` as the same
  # intent, so an operator retaining a STANDING firewall by writing the sugar got
  # the round-4 defect byte for byte: MEASURED `egress_present=false`,
  # `outbound_type=loadBalancer`, no precondition firing, on a CREATE-TIME
  # attribute -- i.e. a proposed replacement of a live private cluster.
  #
  # THE DISCRIMINATOR IS `source`, NOT `enabled`. `enabled: false` on its own
  # means "I do not want egress"; an EXPLICIT `{create:false, delete:false}`
  # means "it exists, stop managing it". Raw `enabled` is redundant here and is
  # no longer read: `intent == "retain"` requires `create == false`, which
  # `enabled: true` cannot produce, so `enabled:true && retain` already IMPLIES
  # `source == "level"`.
  assert {
    condition     = output.lifecycle_resolved["egress"].intent == "retain" && output.lifecycle_resolved["egress"].source == "level"
    error_message = "precondition for this run: the explicit block must win and be recorded as the source"
  }

  assert {
    condition     = local.outbound_type == "userDefinedRouting"
    error_message = "an EXPLICIT retain block means the firewall is standing, whatever `enabled` says -- reading `enabled` here proposes replacing a live cluster"
  }

  # E-2: `check.egress_retained_without_prior_deployment` DROPPED. It asks "is
  # the standing/not-standing answer knowable", and this fixture now states the
  # fact, so it is -- the check is silenced by the statement, which is the
  # feature. `check.retained_resources_unmanaged` is KEPT and now fires for a
  # stated reason: the level is retained AND deployed.
  expect_failures = [check.aks_apiserver_subnet_size, check.retained_resources_unmanaged]
}

run "a_STATED_deployed_fact_is_read_with_enabled_ABSENT_too" {
  command = plan

  variables {
    input_file = "tests/data/bad-lifecycle-egress-retain-enabled-absent.yaml"
  }

  # The third form round 6 measured: no `enabled` key at all. `try()` yields null
  # and the old predicate's coalesce turned that into false -> loadBalancer.
  assert {
    condition     = local.outbound_type == "userDefinedRouting"
    error_message = "omitting `enabled` must not change an explicit retain block's meaning"
  }

  # E-2: `check.egress_retained_without_prior_deployment` DROPPED. It asks "is
  # the standing/not-standing answer knowable", and this fixture now states the
  # fact, so it is -- the check is silenced by the statement, which is the
  # feature. `check.retained_resources_unmanaged` is KEPT and now fires for a
  # stated reason: the level is retained AND deployed.
  expect_failures = [check.aks_apiserver_subnet_size, check.retained_resources_unmanaged]
}

run "the_retain_advisory_is_SILENT_when_no_cluster_is_being_created" {
  command = plan

  variables {
    input_file = "tests/data/lifecycle-egress-retain-aks-not-created.yaml"
  }

  # ROUND-8 F2 — THE `!aks.create` TERM HAD NO FIXTURE THAT COULD SEE IT.
  # Deleting it from `check "egress_retained_without_prior_deployment"` left the
  # whole native suite at 175/0: every fixture with an explicit egress retain
  # block also CREATED the cluster, so the term never decided anything. R-30
  # requires each newly-added surface to be mutated and PROVEN caught, and a
  # surviving mutant to be classified before it is recorded — it had been
  # recorded as neither.
  #
  # Here egress carries an explicit retain block (so the other half of the
  # condition is live) while aks is NOT created. The advisory must stay SILENT:
  # `outboundType` is a CREATE-TIME attribute, so with no cluster being created
  # there is nothing whose outbound path could be got wrong, and warning anyway
  # is the noise that made the fire-on-every-retain version useless.
  assert {
    condition     = output.lifecycle_resolved["egress"].intent == "retain" && !output.lifecycle_resolved["aks"].create
    error_message = "precondition for this run: egress must be RETAINED while aks is NOT created, or this run cannot see the `!aks.create` term at all"
  }

  # The B-07 subnet advisory is also silent with aks uncreated, so it is absent
  # from the list BELOW -- declaring a check that does not fire is itself an
  # error. ROUND-5 FINDING 6: this sentence used to open "No `expect_failures`:"
  # and O-07 then added one directly beneath it.

  # O-07: this fixture authors an EXPLICIT retaining `lifecycle` block, so
  # `check "retained_resources_unmanaged"` (PRD R-8) correctly fires here.
  # Declared so the advisory does not report this pre-existing run as failed;
  # `terraform test` skips every LATER run in a file once one fails, so an
  # undeclared check does not cost one run, it costs the rest of the file.
  # E-2: the retain advisory is DROPPED here and `deployed` is deliberately
  # LEFT UNSTATED in the fixture. Stating it would silence
  # `check.egress_retained_without_prior_deployment` via its new
  # `deployed_source == "level"` term (ROUND-2 FINDING 7 corrected this: it
  # cited `!= "unset"`, which is what the hatch read for ONE round before
  # round-1 F5 re-scoped it to the level tier -- a `defaults`-tier `false` was
  # silencing a warning about an explicit retain. check_refs.py cannot see a
  # stale citation of a CONDITION, only of a named check/run/fixture, so this
  # class stays on the reader), and this run exists to prove the
  # `!aks.create` term is what silences it -- the run would then pass for the
  # wrong reason, which is the failure mode this file keeps catching.
  # ROUND-1 FINDING 3 RESTORED THIS. The retain advisory fires again on this
  # explicit egress retain now that the check reads the UNION. The run's subject
  # is the OTHER advisory -- `check.egress_retained_without_prior_deployment` --
  # which stays silent via its `!aks.create` term, and `deployed` is deliberately
  # left unstated so that term is what does the silencing.
  expect_failures = [check.retained_resources_unmanaged]
}
