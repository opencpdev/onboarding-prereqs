# =============================================================================
# tests/retained.tftest.hcl — O-07 (PRD R-8, PRD.md:371): RETAINED resources
# must be SURFACED, because retain is the one intent that CAN leave resources
# alive in Azure while Terraform stops knowing about them -- "can", not
# "does": the set is derived from CONFIG INTENT, so a level that was never
# deployed is in it too (round-14 F1, round-15 F9). R-8's words for the case
# where it was deployed: "it then costs money and drifts silently."
#
# R-8 names TWO surfaces and this item builds both:
#   1. a `check` block          -> plan-time advisory  (asserted here)
#   2. the run report           -> post-apply listing  (tests/test_o07_retained.sh)
#
# WHY AN OUTPUT AND NOT JUST THE EXISTING `lifecycle_resolved`. That output
# already carries the intents, but as a 7-level object of 4-field objects --
# `scripts/report.sh` renders it as one unreadable blob, and "the data is
# technically present" is not "surfaced". A dedicated list is what a report
# can print and what a test can assert.
#
# WHY THE CHECK IS SCOPED AT ALL, and not fired on every retain.
#
# STALE HEADING CORRECTED (found while closing R-52, and PRE-EXISTING to it --
# E-2 made it false, not R-52). This read "SCOPED TO *EXPLICIT* RETAINS". The
# check this file exercises, `retained_resources_unmanaged`, has read
# `local.retained_levels_surfaced` -- the UNION of "authored a lifecycle block"
# and "retained AND stated deployed" -- since E-2 round-1 finding 3, and R-52
# has now pointed the egress advisory at the same union. The design argument
# below is unchanged and is why the union keeps the explicit list as one of its
# halves; what was wrong was describing the union as the explicit list.
# MEASURED LESSON, inherited from `check "egress_retained_without_prior_deployment"`
# (validation.tf): firing on EVERY retain was tried there and is wrong --
# plain `enabled: false` resolves to retain, so it fires on nearly every
# ordinary config and broke 10 suites. "An advisory that fires always is
# ignored just as fast as one that never fires." The discriminator used here is
# the PRESENCE OF AN EXPLICIT `lifecycle` BLOCK -- the deliberate "stop managing
# this" act, where standing resources are actually plausible. This file pins
# BOTH directions, because a check is only as good as the configs it stays
# SILENT on.
#
# THAT DISCRIMINATOR IS A DESIGN ARGUMENT, NOT A MEASUREMENT, and an earlier
# version of this header credited it to "round-7b's 240-config enumeration",
# which measured a different question (egress `outboundType` derivation) and
# reached an explicitly partial conclusion there. See lifecycle.tf's note on
# `retained_levels_explicit` for the measured blast radius of THIS check.
#
# WRITTEN BEFORE THE IMPLEMENTATION AND EXPECTED TO FAIL: neither
# `output.retained_resources` nor `check.retained_resources_unmanaged` exists
# yet, so every run below should error until validation.tf and outputs.tf
# define them.
# =============================================================================

mock_provider "azurerm" {}
mock_provider "azuread" {}
mock_provider "azapi" {}

# ---------------------------------------------------------------------------
# 1. THE OUTPUT EXISTS AND NAMES THE RETAINED LEVEL
# ---------------------------------------------------------------------------
run "a_retained_level_is_named_in_its_own_output" {
  command = plan

  variables {
    input_file = "tests/data/lifecycle-retain-bastion-only.yaml"
  }

  # This fixture authors bastion as `enabled: true` PLUS
  # `lifecycle: {create:false, delete:false}` -- the explicit block beats the
  # sugar (DL-16), so bastion RETAINS. Pinned as a precondition so a fixture
  # edit cannot silently turn this run into a test of nothing.
  assert {
    condition     = output.lifecycle_resolved["bastion"].intent == "retain"
    error_message = "precondition for this run: bastion must resolve to retain, or there is no retained resource to surface"
  }

  assert {
    condition     = contains(output.retained_resources, "bastion")
    error_message = "a level resolving to RETAIN must appear in output.retained_resources -- that output IS the report's surface for R-8, and a retained level missing from it is, if it was ever DEPLOYED, a resource billing silently with nothing naming it"
  }

  # TWO DECLARED FAILURES, FOR TWO DIFFERENT REASONS.
  #   aks_apiserver_subnet_size -- PRE-EXISTING and unrelated to O-07: this
  #     fixture's apiServerSubnet sits at Azure's /28 floor, so B-07's advisory
  #     fires on every run that loads it.
  #   retained_resources_unmanaged -- THIS ITEM'S OWN check, correctly firing:
  #     bastion carries an explicit lifecycle block, so it IS a deliberate
  #     retain. Run 3 is where that firing is the POINT rather than a side
  #     effect; declaring it here keeps this run focused on the output.
  # Both are declared because `terraform test` SKIPS every later run in a file
  # once one fails (R-26's measured artifact) -- leaving either undeclared made
  # runs 2-4 read "skip" and proved nothing.
  expect_failures = [check.aks_apiserver_subnet_size, check.retained_resources_unmanaged]
}

# ---------------------------------------------------------------------------
# 2. THE OUTPUT IS EXACT, NOT MERELY NON-EMPTY
#    `contains` above passes on an output that lists ALL SEVEN levels. This
#    run pins the complement, which is what makes the first one mean anything.
# ---------------------------------------------------------------------------
run "levels_that_are_not_retained_are_absent_from_the_output" {
  command = plan

  variables {
    input_file = "tests/data/lifecycle-retain-bastion-only.yaml"
  }

  assert {
    condition     = !contains(output.retained_resources, "network")
    error_message = "network is PRESENT in this fixture, not retained -- listing it as retained would tell the operator a live, managed resource is unmanaged"
  }

  # The exact set. Derived from the resolver itself rather than hand-counted:
  # every level whose intent is retain, and only those.
  assert {
    condition = toset(output.retained_resources) == toset([
      for name, r in output.lifecycle_resolved : name if r.intent == "retain"
    ])
    error_message = "output.retained_resources must equal EXACTLY the set of levels whose resolved intent is retain -- a hardcoded or filtered list drifts from the resolver the moment a new level is added"
  }

  expect_failures = [check.aks_apiserver_subnet_size, check.retained_resources_unmanaged]
}

# ---------------------------------------------------------------------------
# 3. THE CHECK FIRES ON A DELIBERATE RETAIN
# ---------------------------------------------------------------------------
run "the_check_warns_when_a_level_is_deliberately_retained" {
  command = plan

  variables {
    input_file = "tests/data/lifecycle-retain-bastion-only.yaml"
  }

  # bastion carries an EXPLICIT lifecycle block, so this is the deliberate
  # "stop managing it" act -- exactly the case where resources are plausibly
  # standing and the operator needs the R-8 warning at plan time.

  # PINNED EXACTLY, NOT MERELY "THE CHECK FIRED". Mutation M3 of the R-30
  # battery -- hardcode `output.retained_resources_explicit` to `[]` -- SURVIVED
  # the first version of this file. `expect_failures` proves the advisory fired;
  # it says NOTHING about which rows the advisory considered, and run 4's only
  # assertion on this output is a NEGATIVE one (`!contains(..., "egress")`),
  # which an empty list satisfies. So the subset that drives the whole scoping
  # decision was unpinned in the positive direction. This assertion is the fix.
  assert {
    # `tolist(...)` is REQUIRED, not decoration: `sort()` returns list(string)
    # while a bare `["bastion"]` literal is a TUPLE, and Terraform compares them
    # unequal with "LHS and RHS values are of different types" -- measured, this
    # assertion failed that way before the cast was added.
    condition     = output.retained_resources_explicit == tolist(["bastion"])
    error_message = "the EXPLICIT subset must name exactly the deliberately-retained level -- an empty or wrong list still fires the advisory (so expect_failures stays green) while the operator is told nothing, or the wrong thing, about what is unmanaged"
  }

  # And it must be a SUBSET of the full list, never a disjoint one. Two lists
  # that are each individually plausible can still disagree, and the report
  # prints both.
  assert {
    condition     = length(setsubtract(output.retained_resources_explicit, output.retained_resources)) == 0
    error_message = "every explicitly-retained level must also appear in the full retained list -- the report's RETAIN WAS column reads one against the other, so a level in the explicit set but not the full set would be invisible in the report while still being warned about at plan time"
  }

  expect_failures = [check.aks_apiserver_subnet_size, check.retained_resources_unmanaged]
}

# ---------------------------------------------------------------------------
# 4. THE CHECK STAYS SILENT ON PLAIN `enabled: false`
#    THE DIRECTION THAT MATTERS MOST. Without this run, "fire on every retain"
#    passes every other assertion in this file.
# ---------------------------------------------------------------------------
run "the_check_is_silent_on_a_level_merely_switched_off" {
  command = plan

  variables {
    input_file = "tests/data/valid.yaml"
  }

  # THE FIXTURE CHOICE IS THE TEST. `tests/data/valid.yaml` is the canonical
  # config most suites load, and its egress is `enabled: false` with NO
  # `lifecycle` key at all -- a retain reached purely through the sugar. If the
  # advisory fired here it would fire on nearly every ordinary config, which is
  # the measured failure that broke 10 suites on the sibling check.
  #
  # FIRST ATTEMPT USED THE WRONG FIXTURE AND THE WRONG AXIS, recorded because
  # the mistake is the whole point of this run. It used
  # lifecycle-egress-retain-enabled-false.yaml and pinned
  # `source == "enabled"`. That fixture carries `enabled: false` AND an
  # explicit `lifecycle: {create:false, delete:false}`, so it is a DELIBERATE
  # retain -- the check fired, correctly, and the run failed. `source` answers
  # "which tier supplied `create`"; it does NOT answer "was a lifecycle block
  # written", and the two come apart on exactly the spellings
  # (`lifecycle: {delete: false}`, both-keys-null) that round-7a F1 measured.
  # Pinning block ABSENCE is the axis under test.
  assert {
    condition     = output.lifecycle_resolved["egress"].intent == "retain"
    error_message = "precondition for this run: egress must resolve to retain, or this run cannot test the silent direction"
  }

  assert {
    condition     = output.lifecycle_resolved["egress"].source == "enabled"
    error_message = "precondition for this run: egress's create must come from the `enabled` sugar"
  }

  assert {
    condition     = !contains(output.retained_resources_explicit, "egress")
    error_message = "precondition for this run: egress must carry NO explicit lifecycle block -- `source` alone does not establish that, which is how the first version of this run picked a fixture that had one"
  }

  # THE REPORT STILL LISTS IT. Silence in the advisory is not silence
  # everywhere: a sugar retain is still a retain, and R-8's report surface
  # must name it. This run pins the split that `local.retained_levels` vs
  # `local.retained_levels_explicit` exists to express.
  assert {
    condition     = contains(output.retained_resources, "egress")
    error_message = "the REPORT must list every retain including sugar-driven ones -- only the plan-time advisory is scoped, and a retain absent from both surfaces is invisible"
  }

  # THE ABSENCE OF `check.retained_resources_unmanaged` FROM THIS LIST IS THE
  # ASSERTION. `expect_failures` is exact: an unlisted check that fires reports
  # the run as FAILED. So listing only the pre-existing /28 advisory states,
  # falsifiably, that O-07's advisory stayed SILENT on the canonical config.
  # Widening the check to every retain turns this run red -- verified by
  # mutation, not assumed.
  expect_failures = [check.aks_apiserver_subnet_size]
}

# ---------------------------------------------------------------------------
# 5. A NULL-BODIED `lifecycle:` COUNTS AS AN AUTHORED BLOCK
#    ROUND-3 REVIEW (2026-10-16), FINDING 7. `lifecycle.tf` picks the EXPLICIT
#    subset with
#      try(contains(keys(local._lifecycle_levels[name]), "lifecycle"), false)
#    and its comment calls the `keys()` form load-bearing, learned "the hard
#    way" from round-8 F6. The reviewer measured that claim UNPINNED:
#    substituting `try(lvl.lifecycle, null) != null` left every suite green,
#    because no fixture authored a `lifecycle:` with a null body. A
#    load-bearing comment with nothing under it is exactly the CLAIM-held-to-
#    code-standard case R-30 names.
#
#    The two spellings diverge on this config and nowhere else:
#      keys()                      -> sees the key          -> egress IS explicit
#      try(lvl.lifecycle,null)!=null -> dereferences null   -> egress is NOT
#    so this run fails for the alternative and passes for the shipped form.
#
#    THE FIXTURE IS `bad-*` ON PURPOSE. ROUND-4 FINDING 5: a null-bodied
#    `lifecycle:` is REJECTED by the repo's own input gate --
#    `cue vet inputs/schema.cue` gives "conflicting values null and
#    {create?:bool,delete?:bool}" (schema.cue:147), and it was the ONLY
#    lifecycle-*.yaml of ten that failed. So it is not a configuration an
#    operator may write, and naming it `lifecycle-*` broke the repo's
#    bad-*/valid-* contract. `terraform test` feeds YAML through
#    `yamldecode` and never runs CUE, so the run still exercises the
#    resolver -- which is the point: the `keys()` form is DEFENSIVE
#    handling of a spelling the gate rejects, not support for it.
#    Widening the schema would change the CONFIG CONTRACT and belongs to
#    its own Tracker item (the E-1/E-2 precedent), not to O-07.
# ---------------------------------------------------------------------------
run "a_null_bodied_lifecycle_block_still_counts_as_explicit" {
  command = plan

  variables {
    input_file = "tests/data/bad-lifecycle-null-body.yaml"
  }

  assert {
    condition     = output.lifecycle_resolved["egress"].intent == "retain"
    error_message = "precondition: egress must resolve to retain (the empty block supplies nothing; `enabled: false` supplies the retain)"
  }

  assert {
    condition     = output.lifecycle_resolved["egress"].source == "enabled"
    error_message = "precondition: the null body supplies NO create, so the `enabled` sugar must be what wins -- this is what makes the fixture test block PRESENCE rather than which tier won"
  }

  assert {
    condition     = contains(output.retained_resources_explicit, "egress")
    error_message = "a level authoring `lifecycle:` with a NULL body has still authored the block, so it belongs in the explicit subset -- `keys()` sees the key, while `try(lvl.lifecycle, null) != null` dereferences the null body and silently drops it, taking the plan-time advisory with it"
  }

  # THREE DECLARED FAILURES. The third one is itself evidence: this fixture
  # retains egress while the cluster is created, so the SIBLING advisory
  # `egress_retained_without_prior_deployment` fires too -- and since R-52 that
  # check reads `local.retained_levels_surfaced`, the UNION of the list this run
  # pins and the stated-deployed set. Its firing here is still a second,
  # independent confirmation that a null-bodied block lands in the explicit
  # subset, but the inference now needs one more step, stated rather than
  # glossed: this fixture states no `deployed` fact, so the deployed half of
  # the union is empty for egress and only the explicit half can be putting it
  # there. (Before R-52 that check read the explicit list directly and the
  # inference was immediate.)
  # ROUND-1 FINDING 3 RESTORED THIS ENTRY. E-2 briefly re-scoped
  # `check.retained_resources_unmanaged` to stated-deployed retains only,
  # which silenced it here and on 13 other committed fixtures -- a net
  # NARROWING of AC-8. The check now fires on the UNION of explicit and
  # deployed retains, so this explicit retain is warned about again.
  expect_failures = [
    check.aks_apiserver_subnet_size,
  check.egress_retained_without_prior_deployment, check.retained_resources_unmanaged]
}

# ---------------------------------------------------------------------------
# 6. DECOMMISSION IS NOT RETAIN
#    ROUND-4 REVIEW, FINDING 3. `local.retained_levels` filters on
#    `r.intent == "retain"`, and that comparison was UNFALSIFIABLE: mutating it
#    to `r.intent != "present"` left this whole file at 5 passed, 0 failed,
#    because every fixture it loaded had no DECOMMISSIONING level for the
#    widened predicate to wrongly admit. Run 2's exact-set assertion is
#    self-cancelling there -- it derives the expected set from the same
#    `lifecycle_resolved` the mutant reads, so both sides move together.
#
#    THE HARM THE MUTANT CAUSES, which is why this is not cosmetic: a
#    destroyed level would be printed under the report's RETAINED RESOURCES
#    managed by Terraform" and the advisory would tell the operator to confirm
#    it in the portal. That inverts the single fact R-8 exists to convey.
#
#    This fixture decommissions the whole stack, so the correct answer is the
#    EMPTY list and the widened predicate yields seven levels.
# ---------------------------------------------------------------------------
run "a_decommissioned_level_is_not_reported_as_retained" {
  command = plan

  variables {
    input_file = "tests/data/lifecycle-decommission-whole-stack.yaml"
  }

  assert {
    condition     = length([for name, r in output.lifecycle_resolved : name if r.intent == "decommission"]) > 0
    error_message = "precondition for this run: at least one level must resolve to DECOMMISSION, or the widened-predicate mutation has nothing to wrongly admit and this run proves nothing"
  }

  # NOT `== []`. MEASURED, AND MY FIRST VERSION OF THIS RUN WAS WRONG: this
  # fixture decommissions identity/aks/access but ALSO leaves egress and
  # remote-dns at create:false,delete:false, which is a genuine RETAIN. The
  # correct invariant is not "nothing is retained" but "nothing being
  # DESTROYED is reported as retained" -- which is what the widened predicate
  # `r.intent != "present"` actually breaks, and what R-8 actually promises.
  assert {
    condition = length(setintersection(
      toset(output.retained_resources),
      toset([for name, r in output.lifecycle_resolved : name if r.intent == "decommission"])
    )) == 0
    error_message = "a level being DESTROYED must never appear in retained_resources -- the report prints that list as 'levels this config does not manage', warning that a DEPLOYED one keeps running and billing, so a decommissioned level there states the exact inverse of the truth"
  }

  assert {
    condition = length(setintersection(
      toset(output.retained_resources_explicit),
      toset([for name, r in output.lifecycle_resolved : name if r.intent == "decommission"])
    )) == 0
    error_message = "nor in the explicit subset -- that is the list the plan-time advisory names, so a decommissioned level leaking into it warns the operator to confirm in the portal a resource that is being deleted"
  }
}

# ---------------------------------------------------------------------------
# ROUND-9 FINDING 2 — THE `try(..., false)` DEFAULT IS REACHABLE, AND THIS RUN
# IS WHAT COVERS IT.
#
# Round 8 mutated that default to `true`, measured 99 green runs across five
# files, and recorded the survivor as "UNREACHABLE-BY-CONSTRUCTION". Round 9
# falsified both halves of that by measurement: a level authored with a
# COMPLETELY NULL BODY makes `local._lifecycle_levels[name]` null, `keys(null)`
# raises, the `try()` yields false -- and the config PLANS CLEANLY instead of
# aborting on a resource precondition. Per R-30 rule (2), the three answers to
# a surviving mutation are real gap / equivalent mutant / harness masking, and
# "99 runs stayed green" distinguishes none of them on its own: here it meant
# NO COMMITTED FIXTURE REACHED IT, which is the first answer, not the second.
#
# THE ASSERTIONS ARE A PAIR ON PURPOSE. `remote_dns` must be IN
# `retained_resources` (it resolves to retain via the defaults) and OUT of
# `retained_resources_explicit` (the null body authored no `lifecycle` block
# that `keys()` can see). Flipping the default to `true` moves it into the
# explicit subset and ARMS the plan-time advisory for a level that never asked
# for it -- so the second assertion is the one that fails, and the mutant is
# not equivalent.
# ---------------------------------------------------------------------------
run "a_null_level_body_reaches_the_try_default_and_stays_implicit" {
  command = plan

  variables {
    input_file = "tests/data/bad-null-level-body.yaml"
  }

  assert {
    condition     = contains(output.retained_resources, "remote_dns")
    error_message = "precondition: with defaults.lifecycle.create=false every level resolves to retain, so remote_dns must appear in the full retained list -- if it does not, this run is not exercising what it claims"
  }

  assert {
    condition     = !contains(output.retained_resources_explicit, "remote_dns")
    error_message = "a level whose ENTIRE body is null authored no `lifecycle` block, so `keys(null)` raises and the try() default must keep it OUT of the explicit subset; flipping that default to true arms the plan-time advisory for a level that never asked for it"
  }

  # ROUND-10 FINDING 4 REWROTE THIS COMMENT, WHICH WAS FALSE. It read "the
  # advisory still fires for the levels that DID author a block, which is what
  # makes the exclusion above a scoping result rather than an empty list".
  # Derived: `grep -n lifecycle tests/data/bad-null-level-body.yaml` finds exactly
  # one `lifecycle:` key, at line 67 under `defaults:` -- NO level authors one,
  # so the explicit subset here IS empty, and the `expect_failures` list below
  # (which omits `retained_resources_unmanaged` and still passes) proves it.
  # The assertion is load-bearing anyway, and for a reason the false sentence
  # obscured: 7 > 0 holds now, and the `try(..., true)` mutant puts the
  # null-bodied level into the subset, which makes the two lengths EQUAL.
  assert {
    condition     = length(output.retained_resources) > length(output.retained_resources_explicit)
    error_message = "the implicit set must be strictly larger here -- equal lengths would mean the explicit subset swallowed the null-bodied level after all"
  }

  # DECLARED FAILURES. `aks_apiserver_subnet_size` is valid.yaml's own standing
  # /28 advisory, inherited by this derived fixture and unrelated to O-07. It
  # is the ONLY declared failure, and the rest of this comment used to claim
  # "the retained advisories fire because levels that DID author a `lifecycle`
  # block resolve to retain" -- false, and contradicted by the paragraph
  # directly beneath it (ROUND-10 FINDING 4). No level in this fixture authors
  # one.
  # DERIVED FROM THE RUN, NOT GUESSED: `egress_retained_without_prior_deployment`
  # was listed here first and Terraform rejected it as a MISSING expected
  # failure -- it does not fire on this fixture. Listing a check that does not
  # fire is itself an error, which is the mechanism that keeps this list honest.
  # `retained_resources_unmanaged` is NOT listed, and that is the result, not an
  # omission: no level in this fixture authors a `lifecycle` block AND none
  # states a `deployed` fact, so BOTH halves of the union are empty and the
  # advisory stays silent. (The explicit half alone was the whole story until
  # E-2 re-pointed this check at the union; naming only it was true by accident
  # here, since nothing states `deployed` either.) That is exactly the
  # scoping O-07 ships -- and it is why the mutation matters: flipping the
  # try() default to `true` puts the null-bodied remote_dns INTO that subset,
  # which both fails the assertion above AND makes this check fire, so the
  # run breaks in two independent ways.
  expect_failures = [
    check.aks_apiserver_subnet_size,
  ]
}
