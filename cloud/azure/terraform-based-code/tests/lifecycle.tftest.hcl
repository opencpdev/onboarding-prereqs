# =============================================================================
# tests/lifecycle.tftest.hcl — O-01 (DL-16): lifecycle intent resolution.
#
# WHAT THIS PINS. `lifecycle.{create,delete}` is resolved per level with
# precedence LEVEL -> `defaults.lifecycle`, and `enabled` is sugar for
# `lifecycle.create`. The resolved pair is what O-03 will turn into `count` and
# `removed {}`; this file proves the RESOLUTION, which is O-01's whole job.
#
# THE FOUR INTENTS the config contract defines, in the `# ---- Lifecycle
# defaults` note above `defaults:` in inputs/input.example.yaml:
#   create:true,  delete:false -> present      (the default)
#   create:false, delete:true  -> decommission (destroy it)
#   create:false, delete:false -> RETAIN       (stop managing, leave it there)
#   create:true,  delete:true  -> CONFLICT     (rejected — O-02's precondition)
#
# SCOPE NOTE, measured not assumed: the Tracker row says "item -> level ->
# defaults", but `inputs/schema.cue`'s `#Subnet` and `#RoleAssignment` carry NO
# `lifecycle` field — only the 7 LEVELS declare `lifecycle?: #Lifecycle`. Item
# scope is therefore not in the config contract and nothing consumes it, so this
# file proves LEVEL -> DEFAULTS. See O-01's tracker row.
# =============================================================================

mock_provider "azurerm" {}
mock_provider "azuread" {}

run "enabled_is_the_sugar_that_supplies_create_when_no_level_lifecycle_exists" {
  command = plan

  variables {
    input_file = "tests/data/valid.yaml"
  }

  # valid.yaml authors `enabled: true` on every level and NO level-scoped
  # `lifecycle` block, so `create` comes from the sugar and `delete` from
  # defaults. This run pins the sugar path and the defaults path at once.
  assert {
    condition     = output.lifecycle_resolved["network"].create == true
    error_message = "create must come from the `enabled` sugar when the level authors no lifecycle block"
  }

  assert {
    condition     = output.lifecycle_resolved["network"].source == "enabled"
    error_message = "source must name the SUGAR here, not defaults -- a resolver that read defaults twice would agree on the boolean and be wrong about why"
  }

  assert {
    condition     = output.lifecycle_resolved["network"].delete == false
    error_message = "delete has no sugar, so it must fall back to defaults.lifecycle.delete (false in valid.yaml)"
  }

  assert {
    condition     = output.lifecycle_resolved["network"].intent == "present"
    error_message = "create:true + delete:false is the `present` intent"
  }

  # every level resolves, not just the one asserted above
  assert {
    condition     = length(keys(output.lifecycle_resolved)) == 7
    error_message = "all 7 levels must resolve -- a map missing a level would silently skip its dispatch in O-03"
  }

  expect_failures = [check.aks_apiserver_subnet_size]
}

run "a_level_lifecycle_block_beats_the_enabled_sugar" {
  command = plan

  variables {
    input_file = "tests/data/bad-lifecycle-level-override.yaml"
  }

  # (`.pre-commit-config.yaml` is NAMED below, not described. It used to be
  #  described, because `check_refs.py`'s FIXTURE_REF resolved every hyphenated
  #  `*.yaml` against `tests/data/` alone and so reported that real, tracked
  #  dotfile as a dangling fixture -- the checker shaping the prose instead of
  #  checking it. Closed by R-37: a citation now resolves against the project
  #  root too, with its leading dot restored, and a missing dotfile is still
  #  reported WITH its dot. These lines are the live regression instance;
  #  `check_refs.py --selftest` carries the hermetic cases beside them.)
  # NAMED `bad-*` DELIBERATELY, and it is not a contract-valid input: it encodes
  # a DL-16 CONFLICT on bastion (enabled:true + lifecycle.delete:true) and an
  # inconsistent tree (network create:false while aks create:true, i.e. a cluster
  # without its network). Both are fine HERE because resolution happens before
  # any precondition runs, and `bad-*` is excluded from `cue vet` by
  # `.pre-commit-config.yaml`.
  # HANDOFF TO O-02: once the conflict precondition exists, this run will abort
  # at plan and must gain `expect_failures = [<that precondition>]`. O-02's
  # decommission-dependents check does the same for the identity/aks pair.
  # (This note originally said "O-03's decommission-dependents check ... for the
  # network/aks pair". Both halves were wrong: Tracker.md:207 assigns
  # decommission-dependents to O-02, and in this fixture network is RETAINED
  # while identity is decommissioned, so it is the identity/aks edge that
  # fires. Corrected when O-02 landed and the prediction was checked against
  # what actually happened.)
  # Recorded here so the breakage is expected rather than discovered.
  #
  # SEVEN LEVELS, SEVEN DISTINCT (source, intent) TUPLES -- by construction, not
  # by luck. Review round 2 proved the previous version closed the three key
  # swaps it was shown and not the PROPERTY behind them: `aks = local.access`,
  # `access = local.aks` and `remote_dns = local.egress` all still SURVIVED,
  # because those pairs carried identical values in every fixture any test
  # reached. The durable rule (R-30) is that an assertion on a value proves
  # nothing about WHICH key was read unless the keys differ on that value.
  # So this fixture now gives every level a tuple no other level has:
  #
  #   network     (level,   retain)        identity   (level,   decommission)
  #   egress      (enabled, retain)        aks        (enabled, present)
  #   bastion     (enabled, conflict)      access     (level,   conflict)
  #   remote_dns  (enabled, decommission)
  #
  # and asserts all fourteen. Any one-sided swap `X = local.<Y>` now flips at
  # least one of them, whichever pair is chosen -- which is what closes the
  # class rather than the three instances.
  #
  # network authors enabled:true AND lifecycle{create:false,delete:false}.
  # The specific must beat the sugar, otherwise `retain` is unreachable for any
  # level an operator has ever enabled -- which is the whole point of DL-16.
  assert {
    condition     = output.lifecycle_resolved["network"].create == false
    error_message = "lifecycle.create must override enabled:true -- the specific beats the sugar"
  }

  assert {
    condition     = output.lifecycle_resolved["network"].source == "level"
    error_message = "network: source must name the level when the level authored lifecycle.create"
  }

  assert {
    condition     = output.lifecycle_resolved["network"].intent == "retain"
    error_message = "network: create:false + delete:false is RETAIN -- stop managing it, do not destroy it"
  }

  # identity authors create:false, delete:true -> decommission
  assert {
    condition     = output.lifecycle_resolved["identity"].source == "level"
    error_message = "identity: source must name the level -- it authored lifecycle.create"
  }

  assert {
    condition     = output.lifecycle_resolved["identity"].intent == "decommission"
    error_message = "identity: create:false + delete:true is the decommission intent"
  }

  # egress authors enabled:false only -> the sugar, retained
  assert {
    condition     = output.lifecycle_resolved["egress"].source == "enabled"
    error_message = "egress: source must be the sugar -- it authors no lifecycle block here"
  }

  assert {
    condition     = output.lifecycle_resolved["egress"].intent == "retain"
    error_message = "egress: enabled:false with defaults delete:false is retain"
  }

  # aks is untouched by this fixture and must still resolve from the sugar
  assert {
    condition     = output.lifecycle_resolved["aks"].source == "enabled"
    error_message = "aks: source must be the sugar -- a level the fixture does not override still resolves normally"
  }

  assert {
    condition     = output.lifecycle_resolved["aks"].intent == "present"
    error_message = "aks: a level the fixture does not override must keep resolving normally"
  }

  # bastion authors ONLY `delete`, so the two booleans must resolve
  # INDEPENDENTLY: create from the sugar, delete from the level. #Lifecycle
  # makes both fields optional precisely so this is legal.
  assert {
    condition     = output.lifecycle_resolved["bastion"].create == true
    error_message = "a level that authors only `delete` must still take `create` from the enabled sugar"
  }

  assert {
    condition     = output.lifecycle_resolved["bastion"].delete == true
    error_message = "a level that authors only `delete` must take it from the level, not defaults"
  }

  assert {
    condition     = output.lifecycle_resolved["bastion"].source == "enabled"
    error_message = "bastion: source reports where CREATE came from; it authored no lifecycle.create, so it is the sugar"
  }

  # create:true + delete:true is the CONFLICT intent. This file REPORTS it;
  # rejecting it is O-02's precondition, deliberately not here.
  assert {
    condition     = output.lifecycle_resolved["bastion"].intent == "conflict"
    error_message = "bastion: create:true + delete:true must be reported as `conflict` -- O-02 rejects it, O-01 names it"
  }

  # ACCESS reaches the SAME intent as bastion by a DIFFERENT route: it authors
  # lifecycle{create:true,delete:true} outright. Same intent, different source
  # is exactly what separates the two keys, and it is why `source` is exported.
  assert {
    condition     = output.lifecycle_resolved["access"].source == "level"
    error_message = "access must read local.access -- it authors lifecycle.create here, while bastion reaches conflict via the sugar"
  }

  assert {
    condition     = output.lifecycle_resolved["access"].intent == "conflict"
    error_message = "access: an explicit create:true + delete:true is the conflict intent"
  }

  # remote_dns is the one key whose name differs from its config section
  # (`dnsResolver` -> `local.dns_resolver`), i.e. the only place a translation
  # error is possible. It is the sole `decommission` reached via the sugar.
  assert {
    condition     = output.lifecycle_resolved["remote_dns"].source == "enabled"
    error_message = "remote_dns must read local.dns_resolver -- it authors only lifecycle.delete, so create comes from the sugar"
  }

  assert {
    condition     = output.lifecycle_resolved["remote_dns"].intent == "decommission"
    error_message = "remote_dns: enabled:false + level delete:true is decommission -- no other level in this fixture resolves to it"
  }

  # O-02 LANDED: this fixture now resolves to a state validation.tf rejects,
  # so the plan fails at `terraform_data.validation`. PREDICTED by the handoff
  # note above in this same run -- declared, not discovered.
  # ROUND-1 FINDING 3 RESTORED THIS ENTRY. E-2 briefly re-scoped
  # `check.retained_resources_unmanaged` to stated-deployed retains only,
  # which silenced it here and on 13 other committed fixtures -- a net
  # NARROWING of AC-8. The check now fires on the UNION of explicit and
  # deployed retains, so this explicit retain is warned about again.
  expect_failures = [
    terraform_data.v_aks_uami_requires_identity,
    terraform_data.v_lifecycle_conflict,
    terraform_data.v_lifecycle_absent_requirement,
    terraform_data.v_lifecycle_orphaned_dependent,
    check.aks_apiserver_subnet_size,
    check.retained_resources_unmanaged,
  ]
}

run "the_sugar_beats_defaults_when_they_disagree" {
  command = plan

  variables {
    input_file = "tests/data/all-levels-disabled.yaml"
  }

  # FIXTURE DISTINCTNESS ON THE AXIS UNDER TEST (R-30). The runs above use
  # valid.yaml, where `defaults.lifecycle.create` and every level's `enabled`
  # are BOTH true -- so a resolver that skipped the sugar and read defaults
  # instead produces the same answer, and a mutation doing exactly that
  # SURVIVED the suite. It was an equivalent mutant on that fixture and a real
  # gap overall.
  # all-levels-disabled.yaml is the discriminator that already existed:
  # `defaults.lifecycle.create: true` while every level says `enabled: false`.
  # Only a resolver that honours the sugar can answer false here.
  assert {
    condition     = output.lifecycle_resolved["network"].create == false
    error_message = "enabled:false must beat defaults.lifecycle.create:true -- the sugar is more specific than the default"
  }

  assert {
    condition     = output.lifecycle_resolved["network"].source == "enabled"
    error_message = "and the source must say so, not `defaults`"
  }

  assert {
    condition     = output.lifecycle_resolved["network"].intent == "retain"
    error_message = "enabled:false with defaults delete:false is RETAIN -- this is the DL-16 semantic the whole row exists for"
  }

  # every level, not just network: all seven are disabled in this fixture
  assert {
    condition     = length([for k, v in output.lifecycle_resolved : k if v.create]) == 0
    error_message = "no level may resolve create:true when every level says enabled:false"
  }
}

run "every_level_key_maps_to_its_own_level_not_merely_to_seven_keys" {
  command = plan

  variables {
    input_file = "tests/data/valid.yaml"
  }

  # THE CARDINALITY CHECK ABOVE IS HOLLOW ON ITS OWN. `length(keys(...)) == 7`
  # passes on a map whose seven keys point at the WRONG levels; review proved it
  # by swapping `remote_dns = local.access`, `egress = local.aks` and
  # `access = local.bastion` -- all three SURVIVED the suite. valid.yaml makes
  # them separable because egress and dnsResolver are disabled while aks, access
  # and bastion are enabled, so a mis-wired key flips `create`.
  # `remote_dns` matters most: it is the one key whose name differs from its
  # config section (`dnsResolver` -> `local.dns_resolver`), i.e. the one place a
  # translation error is possible, and it had no assertion at all.
  assert {
    condition     = output.lifecycle_resolved["remote_dns"].create == false
    error_message = "remote_dns must read local.dns_resolver (enabled:false here), not some other level"
  }

  assert {
    condition     = output.lifecycle_resolved["egress"].create == false
    error_message = "egress must read local.egress (enabled:false here), not an enabled level"
  }

  assert {
    condition     = output.lifecycle_resolved["egress"].intent == "retain"
    error_message = "a disabled egress with defaults delete:false resolves to retain"
  }

  assert {
    condition     = output.lifecycle_resolved["access"].create == true
    error_message = "access must read local.access (enabled:true here), not a disabled level"
  }

  assert {
    condition     = output.lifecycle_resolved["identity"].create == true && output.lifecycle_resolved["aks"].create == true && output.lifecycle_resolved["bastion"].create == true
    error_message = "the remaining enabled levels must each resolve from their own section"
  }

  expect_failures = [check.aks_apiserver_subnet_size]
}

run "defaults_supply_create_when_a_level_authors_lifecycle_but_no_enabled" {
  command = plan

  variables {
    input_file = "tests/data/bad-lifecycle-no-enabled.yaml"
  }

  # THE THIRD PRECEDENCE TIER, which the first version of this suite left dead.
  # The header note in `inputs/schema.cue` on why `enabled` is required states
  # that DL-16 allows a level authored via `lifecycle` alone with no `enabled`;
  # the CUE gate simply does not model it,
  # and `.pre-commit-config.yaml` excludes `bad-*` from `cue vet` for exactly
  # this kind of contract-legal-but-schema-unmodelled input. So the tier IS
  # reachable, and the earlier claim that testing it "would need an input the
  # schema rejects" was wrong.
  # Here `bastion` authors `lifecycle.delete` only and no `enabled`, so `create`
  # can come from nowhere but `defaults.lifecycle.create` (true in this fixture).
  assert {
    condition     = output.lifecycle_resolved["bastion"].source == "defaults"
    error_message = "with neither lifecycle.create nor enabled, create must resolve from defaults -- this is the tier a mutation of the defaults key survived"
  }

  assert {
    condition     = output.lifecycle_resolved["bastion"].create == true
    error_message = "defaults.lifecycle.create is true in this fixture, so create must be true"
  }

  # FINDING 5 (review round 2): this assertion used to pin `delete == false`
  # while `defaults.lifecycle.delete` was ALSO false, so the sentence calling it
  # a precedence proof could not fail for any resolver choice between the level
  # and defaults -- a value pin wearing a precedence message. The fixture now
  # authors `delete: true`, which differs from the default on the axis the
  # message names.
  assert {
    condition     = output.lifecycle_resolved["bastion"].delete == true
    error_message = "the level authored delete:true; it must beat defaults.lifecycle.delete:false"
  }

  assert {
    condition     = output.lifecycle_resolved["bastion"].intent == "conflict"
    error_message = "create from defaults (true) + delete from the level (true) is the conflict intent"
  }

  # O-02 LANDED: this fixture now resolves to a state validation.tf rejects,
  # so the plan fails at `terraform_data.validation`. DERIVED, not predicted:
  # the handoff note in this file is attached to one other run only, and said
  # nothing about this fixture. Found by tabulating every fixture's resolved
  # intents against the new gates. An earlier version of this comment claimed
  # the handoff note predicted it -- the sentence was copy-pasted to four
  # sites and was true at exactly one of them.
  expect_failures = [terraform_data.v_lifecycle_conflict, check.aks_apiserver_subnet_size]
}

run "a_flow_style_level_lifecycle_is_read_and_reported_as_conflict" {
  command = plan

  variables {
    input_file = "tests/data/bad-lifecycle-conflict.yaml"
  }

  # USES THE FIXTURE THAT ALREADY EXISTED. `tests/data/bad-lifecycle-conflict.yaml`
  # carries `egress: lifecycle: { create: true, delete: true }` in FLOW style and
  # predates this row -- a ready-made conflict discriminator. An earlier version
  # of this suite claimed no level-scoped lifecycle fixture existed; that was
  # false, and the grep behind it matched `defaults.lifecycle` in every file.
  # Flow style also proves the resolver reads the mapping, not a block-indent
  # pattern.
  assert {
    condition     = output.lifecycle_resolved["egress"].intent == "conflict"
    error_message = "create:true + delete:true must be REPORTED as conflict here; O-02 is what rejects it"
  }

  assert {
    condition     = output.lifecycle_resolved["egress"].source == "level"
    error_message = "a flow-style lifecycle block is still a level-authored value"
  }

  # This fixture also enables the monitoring addon without a workspace, so the
  # oms advisory check fires too. Declared rather than silenced: an undeclared
  # check aborts the run before its assertions execute, which is how this run
  # first failed.
  # O-02 LANDED: this fixture now resolves to a state validation.tf rejects,
  # so the plan fails at `terraform_data.validation`. DERIVED, not predicted:
  # the handoff note in this file is attached to one other run only, and said
  # nothing about this fixture. Found by tabulating every fixture's resolved
  # intents against the new gates. An earlier version of this comment claimed
  # the handoff note predicted it -- the sentence was copy-pasted to four
  # sites and was true at exactly one of them.
  expect_failures = [
    terraform_data.v_lifecycle_conflict,
    terraform_data.v_lifecycle_orphaned_dependent,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

run "null_valued_lifecycle_keys_fall_through_instead_of_being_read_as_authored" {
  # ROUND-7b F3: this fixture gives egress an EXPLICIT `lifecycle` block whose
  # keys are null. That is a deliberate retain as far as an operator reading the
  # file is concerned, so the re-aimed advisory correctly fires and is declared.
  command = plan

  variables {
    input_file = "tests/data/bad-lifecycle-null-create.yaml"
  }

  # THE REGRESSION TEST FOR THE NULL-SAFETY REWRITE, which review round 2 found
  # had NONE -- reverting all three parts of the fix left the suite green, so
  # the fix was reasoned about and reproduced in a terminal but never encoded.
  # Under R-30 that is the identical defect the fix itself was closing, so it is
  # recorded here rather than argued away.
  #
  # YAML `create:` with nothing after it is a NULL, not a missing key. `try()`
  # returns it unchanged and `can()` calls it present, so the three surviving
  # mutants were exactly the three places that distinction lives:
  #
  #   create: coalesce(...) -> nested try(...)  -- create becomes null, and
  #       `intent`'s conditional aborts the plan with "Null condition"
  #   source: `!= null` -> can(...)             -- source claims "level" for a
  #       value the level never supplied
  #   delete: coalesce(...) -> try(...)         -- delete becomes null, same abort
  #
  # network authors `lifecycle.create:` as a bare null with `enabled: true`, so
  # every one of those three flips an assertion below.
  assert {
    condition     = output.lifecycle_resolved["network"].source == "enabled"
    error_message = "a NULL lifecycle.create is not an authored value -- source must fall through to the sugar, which is what can() gets wrong"
  }

  assert {
    condition     = output.lifecycle_resolved["network"].create == true
    error_message = "a NULL lifecycle.create must fall through to enabled:true, not resolve to null"
  }

  assert {
    condition     = output.lifecycle_resolved["network"].intent == "present"
    error_message = "create:true + delete:false is present -- a null create aborts the plan instead of reaching this"
  }

  # egress authors `lifecycle.delete:` as a bare null: the delete chain has only
  # two tiers, so this is where a plain try() leaves a null behind.
  assert {
    condition     = output.lifecycle_resolved["egress"].delete == false
    error_message = "a NULL lifecycle.delete must fall through to defaults.lifecycle.delete, not resolve to null"
  }

  assert {
    condition     = output.lifecycle_resolved["egress"].intent == "retain"
    error_message = "egress: enabled:false + delete from defaults is retain"
  }

  # bastion authors NEITHER enabled NOR lifecycle.create, so create resolves
  # from `defaults.lifecycle.create` -- which this fixture also writes as a bare
  # NULL. That makes all three coalesce arguments null and aborts the plan with
  # `Call to function "coalesce" failed: no non-null, non-empty-string arguments.`
  # (measured, not recalled) unless _lifecycle_default_create carries
  # its own belt. This is the deepest tier and the only run that reaches it.
  assert {
    condition     = output.lifecycle_resolved["bastion"].source == "defaults"
    error_message = "with neither lifecycle.create nor enabled, source must be defaults even when the default itself is null"
  }

  assert {
    condition     = output.lifecycle_resolved["bastion"].create == true
    error_message = "a NULL defaults.lifecycle.create must fall back to the built-in true, not abort the plan"
  }

  # ROUND-1 FINDING 3 RESTORED THIS ENTRY. E-2 briefly re-scoped
  # `check.retained_resources_unmanaged` to stated-deployed retains only,
  # which silenced it here and on 13 other committed fixtures -- a net
  # NARROWING of AC-8. The check now fires on the UNION of explicit and
  # deployed retains, so this explicit retain is warned about again.
  expect_failures = [check.aks_apiserver_subnet_size, check.egress_retained_without_prior_deployment, check.retained_resources_unmanaged]
}

run "a_defaults_section_without_a_lifecycle_key_still_resolves_from_the_builtin_fallbacks" {
  command = plan

  variables {
    input_file = "tests/data/bad-lifecycle-no-defaults-lifecycle.yaml"
  }

  # THE OUTER `try()` WRAPPERS, which round 2 ruled equivalent mutants and round
  # 3 proved reachable. Without this run, dropping BOTH wrappers --
  # `coalesce(try(local.defaults.lifecycle.create, null), true)` ->
  # `coalesce(local.defaults.lifecycle.create, true)` -- leaves the suite at
  # 7 passed, 0 failed. It is not equivalent: on an input whose `defaults:`
  # section exists but carries no `lifecycle:` key, the unwrapped form aborts
  # with "Unsupported attribute", while the wrapped form resolves.
  #
  # I had recorded the opposite ("equivalent no longer / now CAUGHT"). That was
  # true of the two LITERALS (`true`/`false`, caught by the null fixture) and
  # false of the two WRAPPERS -- two different mutants collapsed into one
  # sentence. The durable lesson, which is why it is written here and not only
  # in the row: "I tested that line" is not "I tested that MUTANT", and a
  # `coalesce(try(X, null), lit)` has THREE independently mutable parts.
  #
  # bastion authors neither `enabled` nor `lifecycle`, so both fallbacks are
  # read. `inputs/schema.cue`'s `defaults:` block makes `defaults.lifecycle`
  # required, which is why this fixture is `bad-` and skipped by `cue vet`.
  assert {
    condition     = output.lifecycle_resolved["bastion"].source == "defaults"
    error_message = "with no enabled, no level lifecycle and no defaults.lifecycle, create still resolves from the built-in fallback and source must say `defaults`"
  }

  assert {
    condition     = output.lifecycle_resolved["bastion"].create == true
    error_message = "the built-in create fallback is true -- without the outer try() this input aborts with Unsupported attribute instead of reaching here"
  }

  assert {
    condition     = output.lifecycle_resolved["bastion"].delete == false
    error_message = "the built-in delete fallback is false when defaults.lifecycle is ABSENT -- distinct from the inverted-defaults run, which pins the CONFIGURED value"
  }

  assert {
    condition     = output.lifecycle_resolved["bastion"].intent == "present"
    error_message = "create:true + delete:false from the built-in fallbacks is the present intent"
  }

  expect_failures = [check.aks_apiserver_subnet_size]
}

run "the_defaults_tier_reads_its_values_from_config_and_not_from_a_hardcoded_literal" {
  command = plan

  variables {
    input_file = "tests/data/bad-lifecycle-defaults-inverted.yaml"
  }

  # THE FOURTH MUTANT of `coalesce(try(X, null), lit)`: replace the whole RHS
  # with a constant. Rounds 3 and 4 decomposed that expression into three
  # mutable parts -- the `coalesce`, the outer `try`, the literal -- and proved
  # all six (three per local). All six were genuinely caught, and the expression
  # still was not covered, because "I decomposed it" is not "I enumerated its
  # mutants".
  #
  # Measured before this run existed: hardcoding `_lifecycle_default_create =
  # true` left the FULL NATIVE SUITE at 140 passed, 0 failed. The cause is the
  # R-30 per-axis distinctness rule this item's tracker row states TWICE and
  # which was missed a THIRD time here: of 67 files under tests/data/ and
  # inputs/, 64 carry the identical `defaults.lifecycle: {create: true,
  # delete: false}` (one is null-valued, one omits the key), so no assertion
  # could distinguish reading config from returning a constant that happened to
  # match it. DERIVED -- an earlier version of this sentence said "every other
  # fixture", a false universal that outlived the round-5 correction of the same
  # claim in lifecycle.tf because it was fixed where remembered, not grepped.
  #
  # This fixture inverts BOTH, and bastion authors neither `enabled` nor
  # `lifecycle`, so both defaults locals are the only possible source. The
  # operator-facing stake: `defaults.lifecycle.create: false` is documented in
  # inputs/input.example.yaml's `# ---- Lifecycle defaults` note and would have
  # been silently ignored.
  assert {
    condition     = output.lifecycle_resolved["bastion"].source == "defaults"
    error_message = "bastion authors neither enabled nor lifecycle, so create must resolve from defaults"
  }

  assert {
    condition     = output.lifecycle_resolved["bastion"].create == false
    error_message = "defaults.lifecycle.create is FALSE here -- a hardcoded `true` passes every other fixture in the repo and fails only this one"
  }

  assert {
    condition     = output.lifecycle_resolved["bastion"].delete == true
    error_message = "defaults.lifecycle.delete is TRUE here -- a hardcoded `false` passes every other fixture in the repo and fails only this one"
  }

  assert {
    condition     = output.lifecycle_resolved["bastion"].intent == "decommission"
    error_message = "create:false + delete:true from CONFIGURED defaults is the decommission intent"
  }

  # O-02 LANDED: this fixture now resolves to a state validation.tf rejects,
  # so the plan fails at `terraform_data.validation`. DERIVED, not predicted:
  # the handoff note in this file is attached to one other run only, and said
  # nothing about this fixture. Found by tabulating every fixture's resolved
  # intents against the new gates. An earlier version of this comment claimed
  # the handoff note predicted it -- the sentence was copy-pasted to four
  # sites and was true at exactly one of them.
  expect_failures = [
    terraform_data.v_lifecycle_conflict,
    terraform_data.v_lifecycle_absent_requirement,
    check.aks_apiserver_subnet_size,
  ]
}
