# =============================================================================
# lifecycle.tf — O-01 (DL-16): resolve lifecycle INTENT per level.
#
# THE CONTRACT, stated in the `# ---- Lifecycle defaults` note above
# `defaults:` in inputs/input.example.yaml. Two booleans, four intents:
#   create:true,  delete:false -> present      (the default)
#   create:false, delete:true  -> decommission (destroy it)
#   create:false, delete:false -> RETAIN       (stop managing it, leave it up)
#   create:true,  delete:true  -> CONFLICT     (rejected by O-02's precondition,
#                                               NOT here — this file resolves,
#                                               it does not judge)
#
# PRECEDENCE, highest first:
#   1. the level's own `lifecycle.create` / `lifecycle.delete`
#   2. `enabled`, which is SUGAR for `create` only (DL-16) and says nothing
#      about `delete`
#   3. `defaults.lifecycle.*`
# An explicit `lifecycle.create` therefore beats `enabled` on the same level:
# the specific beats the sugar. `#Lifecycle`'s fields are BOTH optional in
# `inputs/schema.cue`, so a level may set one and inherit the other, and each
# boolean resolves independently.
#
# WHY `source` IS EXPORTED ALONGSIDE THE BOOLEANS. Two different precedence
# rules can agree on `true` and disagree on WHY, and a test that only compares
# the booleans cannot tell them apart — it would pass on a resolver that ignored
# the level and read defaults twice. `source` makes the precedence itself
# assertable, which is what this row's Acceptance ("correct resolution +
# precedence") actually asks for.
#
# SCOPE — MEASURED, and narrower than the Tracker row's wording. The row says
# "per scope (item -> level -> `defaults`)". `inputs/schema.cue` gives
# `lifecycle?: #Lifecycle` to the 7 LEVELS only; `#Subnet` and
# `#RoleAssignment` carry no such field, and no module consumes a per-item
# lifecycle (subnets are a `for_each` inside modules/network, with no
# independent count). Item scope is therefore absent from the config contract,
# so this file resolves LEVEL -> DEFAULTS and O-01's row records the gap rather
# than implying three scopes were built.
#
# THIS FILE ONLY RESOLVES. O-03 consumes the result: `main.tf` dispatches
# module `count` on `lifecycle_resolved[<level>].create`, and RETAIN is
# `terraform state rm` via `task retain` -- NOT a `removed {}` block, which
# measured mutually exclusive with a count-driven module block. This header
# previously said wiring "belongs to O-03" and that `main.tf` "still dispatches
# on `enabled` today"; both were true when written and are false as of O-03.
# =============================================================================

locals {
  # The default pair, itself defaulted. `defaults.lifecycle` is required by
  # `inputs/schema.cue`'s `defaults:` block, but nothing on the PLAN path runs
  # `cue vet`.
  #
  # EXACTLY WHAT THESE TWO LINES SURVIVE, measured rather than asserted -- an
  # earlier version of this comment claimed they kept "a hand-written or trimmed
  # input" from crashing the resolver, and that is FALSE for a trimmed one:
  #   `defaults:` present, `lifecycle:` absent -> survived by the outer `try`.
  #       Encoded by tests/data/bad-lifecycle-no-defaults-lifecycle.yaml.
  #   `defaults.lifecycle.create:` present but NULL -> survived by `coalesce`,
  #       which `try` alone cannot do: `try` returns a null unchanged, and a null
  #       here is the LAST argument of every coalesce below, so all three would
  #       be null and the plan would abort with `Call to function "coalesce" failed: no non-null, non-empty-string arguments.`
  #       MEASURED on Terraform v1.15.8 and OpenTofu v1.12.5. An earlier
  #       version of this line quoted "all arguments must not be null" --
  #       a string NO engine emits, invented by me and copy-pasted into
  #       three files. The BEHAVIOUR was right; only the quote was false.
  #       Encoded by tests/data/bad-lifecycle-null-create.yaml.
  #   `defaults:` MISSING ENTIRELY -> NOT survived, and nothing here can survive
  #       it: `local.defaults` is a separate local (`defaults =
  #       local.cfg.defaults`, in locals.tf) and its own
  #       evaluation fails first, with "Unsupported attribute ... does not have
  #       an attribute named defaults" reported AT THAT LINE. Verified by
  #       deleting the section from a fixture on a clean clone.
  #
  # MUTANT COVERAGE, enumerated rather than decomposed. Round 2 ruled the outer
  # `try`s "equivalent mutants"; round 3 disproved that. Round 3 then replaced
  # the ruling with a THREE-part decomposition -- `coalesce`, outer `try`,
  # literal -- proved all six, and was still wrong, because round 4 found a
  # FOURTH mutant the decomposition never named: replace the whole right-hand
  # side with a constant. With every fixture in the repo carrying the identical
  # `defaults.lifecycle: {create: true, delete: false}`, hardcoding
  # `_lifecycle_default_create = true` left the FULL native suite green.
  # "I decomposed the expression" is not "I enumerated its mutants", exactly as
  # "I tested that line" was not "I tested that mutant" one round earlier.
  # The space is now enumerated and measured at 13/13 caught -- six mutant kinds
  # per local (drop-`coalesce`, drop-outer-`try`, flip-literal, whole-RHS->true,
  # whole-RHS->false, wrong-key) plus the cross-local both-hardcoded mutant.
  # NOT "13/13 per local", which an earlier version of this line said: 6x2+1=13
  # in total. The discriminator is tests/data/bad-lifecycle-defaults-inverted.yaml,
  # the only file carrying non-null `defaults.lifecycle` values other than
  # `{true,false}`. DERIVED, because an earlier version of this claim said "the
  # only file in the repo whose `defaults.lifecycle` is not {true,false}" and was
  # wrong twice over: of 67 files under tests/data/, inputs/ and the project
  # root, 64 carry `{true,false}`, ONE is inverted (this one), ONE carries both
  # keys as YAML null (bad-lifecycle-null-create.yaml) and ONE omits the
  # `lifecycle` key entirely (bad-lifecycle-no-defaults-lifecycle.yaml) -- so two
  # other files also differ on that axis, and the supporting "all 30+ files are
  # identical" was both false as an `all` and an estimate where R-30 requires a
  # derived figure.
  _lifecycle_default_create = coalesce(try(local.defaults.lifecycle.create, null), true)
  _lifecycle_default_delete = coalesce(try(local.defaults.lifecycle.delete, null), false)

  # E-2. The fact tier. `false` is the conservative literal: silence must never
  # assert on the operator's behalf that resources exist in Azure.
  _lifecycle_default_deployed = coalesce(try(local.defaults.lifecycle.deployed, null), false)

  # Every level that carries lifecycle intent, keyed by its config section name.
  # KEYED BY MODULE NAME, not by config-section name: the config section is
  # `dnsResolver` and `locals.tf` exposes it as `local.dns_resolver`, but O-03
  # will dispatch `module.remote_dns`, so the key that matters downstream is
  # `remote_dns`. Keying by the config name would force every consumer to
  # translate.
  _lifecycle_levels = {
    network    = local.network
    identity   = local.identity
    egress     = local.egress
    aks        = local.aks
    bastion    = local.bastion
    access     = local.access
    remote_dns = local.dns_resolver
  }

  # TWO STAGES, deliberately. An earlier single-comprehension version re-derived
  # both `try()` chains inside `intent`, so `intent` could silently drift from
  # the `create`/`delete` it claims to describe. Resolving once and reading the
  # result twice makes that impossible.
  #
  # NULL-SAFE, because `try()` and `can()` DISAGREE about a null. YAML `create:`
  # with nothing after it yields a null, which `try()` returns happily while
  # `can()` reports true -- so `source` would say "level" for a value the level
  # never supplied, and `intent`'s conditional would abort the plan with
  # "Null condition". `coalesce` skips nulls, which is the behaviour the
  # precedence actually wants. NOTE this corrects an earlier comment here which
  # claimed `try()` alone kept a hand-written input from crashing the resolver:
  # that held for MISSING keys only, never for null-valued ones, and nothing on
  # the plan path runs `cue vet` to catch them first.
  _lifecycle_pairs = {
    for name, lvl in local._lifecycle_levels : name => {
      create = coalesce(
        try(lvl.lifecycle.create, null),
        try(lvl.enabled, null),
        local._lifecycle_default_create,
      )
      delete = coalesce(
        try(lvl.lifecycle.delete, null),
        local._lifecycle_default_delete,
      )
      # Which rule supplied `create`. Derived from the same null-aware test the
      # value itself uses, so it cannot claim a source that did not supply it.
      # KNOWN UNFALSIFIABLE BRANCH, measured and recorded rather than glossed:
      # the `level` tier's `!= null` IS proven (a mutation to `can()` is caught
      # by tests/data/bad-lifecycle-null-create.yaml), but the `enabled` tier's
      # is NOT. The only input that tells `!= null` from `can()` there is a bare
      # `enabled:`, and every `count` guard in main.tf reads
      # `try(local.<level>.enabled, false) ? 1 : 0`, so a null `enabled` aborts
      # the plan with "Null condition" before any assertion can run. That is a
      # REAL GAP, not an equivalent mutant -- an input distinguishing the two
      # exists, it just cannot be processed yet. Tracked as R-38; O-03 owns the
      # fix, since it rewrites those guards to read `lifecycle_resolved`.
      # The `!= null` form is kept anyway: it is correct, and matching the tier
      # above keeps the two from drifting.
      source = (
        try(lvl.lifecycle.create, null) != null ? "level" :
        try(lvl.enabled, null) != null ? "enabled" :
        "defaults"
      )

      # E-2: the FACT. Two tiers only -- there is no `enabled` sugar for it,
      # because `enabled` is sugar for an INTENT and cannot carry a fact.
      deployed = coalesce(
        try(lvl.lifecycle.deployed, null),
        local._lifecycle_default_deployed,
      )

      # WHETHER THE FACT WAS STATED AT ALL, which is a different question from
      # its value and the one `check "egress_retained_without_prior_deployment"`
      # actually asks. `deployed == false` has two causes -- "the operator told
      # us nothing exists" and "nobody said" -- and conflating them would put
      # the guess back, one level down. `unset` is the second.
      deployed_source = (
        try(lvl.lifecycle.deployed, null) != null ? "level" :
        try(local.defaults.lifecycle.deployed, null) != null ? "defaults" :
        "unset"
      )
    }
  }


  # ---- O-07 (PRD R-8, PRD.md:371): the RETAINED set, surfaced ---------------
  #
  # RETAIN is the one intent that CAN leave resources alive in Azure while
  # Terraform stops knowing about them -- R-8: "it then costs money and drifts
  # silently." ROUND-15 FINDING 9: "can", not "leaves". This local is derived
  # from CONFIG INTENT, so a level that was never deployed is in it too, and
  # stating the harm unconditionally is the sentence round-14 F1 ruled false
  # on four surfaces. This comment restated it in weaker words, which is the
  # same claim with the volume turned down.
  # R-8 names two surfaces, a `check` block and the run report, and
  # both read THESE locals so there is ONE definition of "retained" rather than
  # a copy per R-8 consumer.
  #
  # SCOPED AFTER ROUND-5 FINDING 7: "a copy per consumer" overstated it. A
  # THIRD consumer exists outside R-8 -- `scripts/retain.sh` selects
  # `.value.intent == "retain"` from `lifecycle_resolved` itself, because it
  # already fetches that map through `terraform console` and never evaluates
  # these locals. The two predicates are identical TODAY, and guide §8a tells
  # the operator to cross-check `task retain -- --dry-run` against the report,
  # so a divergence would be operator-visible -- but NOTHING ASSERTS THEY
  # AGREE. That is residue, recorded rather than claimed closed. Re-pointing
  # retain.sh at `local.retained_levels` would close it, and is a change to
  # O-03's script with no measured defect behind it, so it is left to its own
  # item.
  #
  # TWO LISTS, NOT ONE, AND THE SPLIT IS DELIBERATE.
  #
  #   `retained_levels` -- EVERY level resolving to retain. This feeds the
  #       OUTPUT and therefore the run report. A report is READ ON REQUEST, so
  #       completeness costs nothing there: the operator ran `task output` and
  #       wants the whole picture, including the levels that merely sit off.
  #
  #   `retained_levels_explicit` -- only those carrying an explicit `lifecycle`
  #       block. THIS NO LONGER FEEDS A CHECK. It fed the plan-time advisory
  #       until E-2 re-pointed `check "retained_resources_unmanaged"` at the
  #       union below, and R-52 did the same for
  #       `check "egress_retained_without_prior_deployment"`; what reads it
  #       today is `output.retained_resources_explicit` and, through that, the
  #       report's RETAIN WAS column -- which answers its own question ("was
  #       this deliberate?") and is READ ON REQUEST. It is also one of the two
  #       halves of the union. The scoping lesson below is why it was built and
  #       is kept here, because the union inherited the lesson rather than
  #       discarding it. MEASURED LESSON, inherited from
  #       `check "egress_retained_without_prior_deployment"` in validation.tf:
  #       firing on EVERY retain was tried there and is wrong -- plain
  #       `enabled: false` resolves to retain, so it fired on nearly every
  #       ordinary config and broke 10 suites. "An advisory that fires always
  #       is ignored just as fast as one that never fires."
  #
  #       THE EVIDENCE IS INHERITED, NOT RE-DERIVED FOR THIS CHECK. An earlier
  #       version of this comment said round-7b's 240-config enumeration
  #       "measured the explicit-block test as the discriminator that tracks
  #       real risk". It did not. That enumeration measured a DIFFERENT
  #       question -- egress `outboundType` derivation -- and its own
  #       conclusion there is explicitly partial ("0/18 -> partial is an
  #       improvement, not a closure"). Nothing has measured whether the
  #       explicit-block test tracks generic retain-orphaning risk, which is
  #       O-07's question. "10 suites" is the sibling's figure too.
  #
  #       WHAT *IS* MEASURED FOR THIS CHECK: even scoped to explicit retains it
  #       fired undeclared on pre-existing runs in 4 native test files, taking
  #       `task test` from 176/0 to 137 passed / 4 failed / 39 skipped. Scoping
  #       made the advisory NARROWER, not quiet. The split rests on the design
  #       argument above plus the sibling's measurement of a related question.
  #
  # KEYED ON THE KEY'S PRESENCE (`contains(keys(...))`), NOT on
  # `try(lvl.lifecycle, null) != null`. A null-bodied `lifecycle:` is textually
  # present but `try()` returns null for it, so the "block was written" reading
  # goes silent on that spelling -- round-8 F6 against the egress check, found
  # the hard way. `keys()` sees it.
  #
  # RESIDUE, STATED RATHER THAN IMPLIED -- AND NARROWED TWICE SINCE. As
  # written, the checks were silent on every retain reached through the
  # `enabled` sugar or through `defaults`, and those can ALSO be orphaning live
  # resources. E-2 added the fact key and re-pointed the advisories at the
  # union, and R-52 did the same for the egress check, so a sugar- or
  # defaults-reached retain that is STATED AS DEPLOYED is now warned about at
  # plan time. WHAT REMAINS RESIDUE is the one that states nothing: config
  # still cannot tell "it is standing" from "it never existed" when nobody
  # said. The REPORT covers that case (it lists every retain); only the
  # plan-time advisory is scoped. That is a partial close and
  # is recorded as one.
  retained_levels = sort([
    for name, r in local.lifecycle_resolved : name if r.intent == "retain"
  ])

  # THE `try(..., false)` DEFAULT IS REACHABLE AND IS NOW COVERED --
  # tests/retained.tftest.hcl run
  # `a_null_level_body_reaches_the_try_default_and_stays_implicit`, on
  # tests/data/bad-null-level-body.yaml, where `dnsResolver:` has a COMPLETELY NULL
  # BODY so `keys(null)` raises and the default is taken. Mutating it to `true`
  # now FAILS that run (6 passed/1 failed, measured).
  #
  # THIS COMMENT PREVIOUSLY SAID THE OPPOSITE, AND THE CORRECTION IS THE POINT.
  # ROUND-8 FINDING 6 mutated the default to `true`, measured 99 runs still
  # green across every file reaching this local (retained 6/0, lifecycle 9/0,
  # dispatch_lifecycle 10/0, validation 67/0, repoint_gating 7/0), and recorded
  # it as UNREACHABLE-BY-CONSTRUCTION -- asserting that such a config "aborts
  # earlier on a resource precondition". ROUND-9 FINDING 2 falsified BOTH
  # halves by measurement: the default is taken, and the config PLANS CLEANLY.
  # QUALIFIED BY ROUND-14 FINDING 4: "plans cleanly" is true of `terraform
  # plan` and FALSE of the pipeline as a whole -- `cue vet inputs/schema.cue
  # tests/data/bad-null-level-body.yaml` REJECTS it ("dnsResolver: conflicting
  # values null and {...}"), so `task lint` refuses the config before a plan
  # is ever reached. The fixture was renamed to the `bad-` prefix for exactly
  # that reason: round-4 F5 set that convention, and this was the only one of
  # the fixtures that `cue vet` rejects without carrying the prefix. The
  # resolver behaviour it pins is still real and still worth a fixture; what
  # is not true is that an operator could ship this file.
  # R-30 rule (2) is exactly this -- a surviving mutation has three answers
  # (real gap / equivalent mutant / harness masking) and 99 green runs
  # distinguish none of them on their own. What they actually meant was "no
  # COMMITTED FIXTURE reaches it", which is the FIRST answer. Recording the
  # wrong one is itself the defect, and it converted a coverage gap into a
  # claim of proof.
  # E-2: THE SET THE PLAN-TIME ADVISORY ACTUALLY WANTS -- retained AND standing.
  # It replaces `retained_levels_explicit` as the check's scope. That local keyed
  # on BLOCK PRESENCE, which was a proxy for "plausibly deployed" chosen because
  # nothing in input.yaml carried the fact; it was silent on every retain reached
  # through the `enabled` sugar or `defaults`, which are exactly the rows that
  # can be standing and billing unannounced. `retained_levels_explicit` is KEPT:
  # `output.retained_resources_explicit` and the report's RETAIN WAS column read
  # it, and it still answers its own question (was this deliberate).
  retained_levels_deployed = sort([
    for name, r in local.lifecycle_resolved : name if r.intent == "retain" && r.deployed
  ])

  # ROUND-1 FINDING 3. E-2's FIRST ATTEMPT REPLACED the advisory's scope with
  # `retained_levels_deployed`, and that was a NET NARROWING of PRD R-8 /
  # AC-8, not the widening it was described as. MEASURED over every committed
  # fixture: 14 fixtures lost the advisory entirely and 15 level-rows were
  # lost against 2 gained -- and both gains were E-2's own new fixtures. AC-8
  # (PRD.md:384) is unqualified, so a plain explicit retain with no `deployed`
  # key -- i.e. EVERY pre-E-2 config -- would have been surfaced by the report
  # alone. The operator who most needs "run `task retain` BEFORE `task up` or
  # the plan DESTROYS them" is precisely the one who has not yet heard of
  # `deployed`.
  #
  # The advisory therefore fires on the UNION. `deployed` no longer decides
  # WHETHER it fires, only how severely it is worded.
  retained_levels_surfaced = sort(distinct(concat(
    local.retained_levels_explicit,
    local.retained_levels_deployed,
  )))

  retained_levels_explicit = sort([
    for name, r in local.lifecycle_resolved : name
    if r.intent == "retain" && try(contains(keys(local._lifecycle_levels[name]), "lifecycle"), false)
  ])

  lifecycle_resolved = {
    for name, pair in local._lifecycle_pairs : name => {
      create          = pair.create
      delete          = pair.delete
      source          = pair.source
      deployed        = pair.deployed
      deployed_source = pair.deployed_source

      # The intent name, for reports and for O-03's dispatch. CONFLICT is
      # REPORTED here, not rejected; O-02 owns the precondition.
      intent = (
        pair.create
        ? (pair.delete ? "conflict" : "present")
        : (pair.delete ? "decommission" : "retain")
      )
    }
  }

  # ---- O-01 / R-39: THE ITEM TIER (`item -> level -> defaults`) -------------
  #
  # O-01's Acceptance says lifecycle resolves "per scope (ITEM -> level ->
  # defaults)" and PRD DL-16 says the fragment is "reused at any scope, so
  # future resources inherit it for free". Until now it was granted to the 7
  # LEVELS and to no item type, which is the SOLE reason O-01 read `Partial`.
  #
  # KEYED, NOT POSITIONAL, AND THAT IS THE WHOLE SAFETY ARGUMENT. Each list is
  # turned into a map under a CONTENT key before anything is resolved or
  # filtered. A positional key renumbers the survivors the moment one item is
  # removed, so Terraform destroys and recreates resources nobody touched --
  # `modules/access` was deliberately content-keyed at K-02 for exactly that
  # reason, and `modules/identity` was INDEX-keyed with no rationale recorded.
  # Filtering an index-keyed list is not safely possible, so identity is
  # re-keyed to match this map. MEASURED, not assumed: the old form read
  # `for_each = { for idx, ra in var.role_assignments : tostring(idx) => ra }`.
  #
  # THREE LISTS. `access.aksRbacRoleAssignments` is the third and is named
  # neither in O-01's status row nor in R-39's; omitting it would have
  # reproduced the partial delivery both rows exist to close.
  # THE `[*]` IS THE NULL GUARD, NOT DECORATION. `try(x, [])` traps ERRORS only,
  # so a schema-shaped-but-null key (`subnets:` with no value) passes through as
  # null and `for s in null` raises "Iteration over null value" -- the hazard
  # main.tf's `aksRbacRoleAssignments` comment reasoned about. The obvious
  # `cond ? list : []` form does NOT work here: HCL unifies the two branches and
  # rejects "tuple with 10 elements" against "tuple with 0 elements"
  # ("Inconsistent conditional result types", measured, not guessed). A splat on
  # a null yields an empty tuple and is a no-op on a list, which is exactly the
  # normalisation wanted, with no second branch to unify against.
  # R-53(a): `try(x, "")` IS NOT NULL-SAFE, AND THE WHOLE ITEM TIER IS KEYED ON
  # THESE STRINGS. `try()` catches ERRORS, not nulls -- so an ABSENT field is
  # caught and defaulted while an EXPLICIT `scope:` with nothing after it hands
  # the null straight into the template below. MEASURED, all three outcomes,
  # because the R-53 row described only the middle one:
  #   - explicit null  -> `Invalid template interpolation value` against a line
  #     of THIS file. No config key, no remedy. The R-38 opaque class.
  #   - absent key     -> "" here, but `main.tf` passes `try(ra.role, null)`, so
  #     the null arrives at `modules/identity/main.tf`'s own content key and
  #     throws there instead.
  #   - absent key that ALSO breaks DL-4 -> the DL-4 precondition fires first
  #     and says something useful, which is why the fixtures for this keep DL-4
  #     intact; otherwise the good error masks the bad one.
  # `try(coalesce(x, ""), "")` closes all three: coalesce REJECTS null and
  # empty alike, that rejection is an error, and the outer try turns it into
  # "". The point is not the default -- it is that the key BUILDS, so the
  # precondition in validation.tf gets to speak. Exactly the move already
  # recorded below for `Duplicate object key`: let the map build, then let the
  # precondition explain.
  #
  # EVERY ONE OF THESE WRAPPERS IS INDIVIDUALLY FALSIFIABLE, and the sentence
  # that stood here claimed so without having measured it. It said reverting
  # any one of them to a bare `try(x, "")` is "CAUGHT by section 12", and the
  # round-1 reviewer falsified BOTH halves: reverting ONLY the identity `role`
  # wrapper left the whole tree green at 228/0, because `role` had an ABSENT
  # fixture and no EXPLICIT-NULL one, and bare `try` already returns "" for an
  # absent key. The section number was wrong too -- two of the wrappers are
  # caught only by runs in section 14. A one-at-a-time sweep found what a
  # sweep reverting all three at once could not; the coarse mutant is the
  # reason the gap shipped. No cite replaces it: the runs move, and a number
  # here cannot be gated.
  _lifecycle_item_raw = {
    "network.subnets" = {
      level = "network"
      list  = try(local.network.subnets[*], [])
      keys  = [for s in try(local.network.subnets[*], []) : try(coalesce(s.name, ""), "")]
      blank = [for s in try(local.network.subnets[*], []) : try(coalesce(s.name, ""), "") == ""]
    }
    "identity.roleAssignments" = {
      level = "identity"
      list  = try(local.identity.roleAssignments[*], [])
      keys = [for ra in try(local.identity.roleAssignments[*], []) :
      "${try(coalesce(ra.role, ""), "")}|${try(coalesce(ra.assignee, ""), "")}|${try(coalesce(ra.scope, ""), "")}"]
      blank = [for ra in try(local.identity.roleAssignments[*], []) :
      try(coalesce(ra.role, ""), "") == "" || try(coalesce(ra.assignee, ""), "") == "" || try(coalesce(ra.scope, ""), "") == ""]
    }
    "access.aksRbacRoleAssignments" = {
      level = "access"
      list  = try(local.access.aksRbacRoleAssignments[*], [])
      keys = [for ra in try(local.access.aksRbacRoleAssignments[*], []) :
      "${try(coalesce(ra.role, ""), "")}|${try(coalesce(ra.groupObjectId, ""), "")}"]
      blank = [for ra in try(local.access.aksRbacRoleAssignments[*], []) :
      try(coalesce(ra.role, ""), "") == "" || try(coalesce(ra.groupObjectId, ""), "") == ""]
    }
  }

  # THE OFFENDERS FOR R-53(a), reported as `[index] partial-key` so the message
  # names the ENTRY and not merely the list. The empty segment shows WHICH
  # field went missing -- an identity entry reading `[1] Reader||vnet` has lost
  # its assignee.
  #
  # THE INDEX IS LOAD-BEARING, NOT DECORATION (round-1 F6). Keyed on the
  # partial key alone, `network.subnets` is identified by `name` and nothing
  # else, so a blank name reported as `""` told the operator only that SOME
  # entry had no name -- and `distinct()` then collapsed two such entries into
  # one, hiding the second. Prefixing the index makes them distinct by
  # construction, which is why `distinct()` is gone rather than kept.
  item_incomplete_keys = {
    for lname, spec in local._lifecycle_item_raw : lname => sort([
      for i, k in spec.keys : "[${i}] ${k}" if spec.blank[i]
    ])
  }

  # BUILT OVER `distinct(keys)` SO IT CANNOT COLLIDE, and that is a
  # measurement, not a style choice. The obvious `{ for s in list : s.name => s }`
  # raises HCL's own `Duplicate object key` against a line of THIS file the
  # moment two items are identical -- no config file, no key, no remedy -- and
  # MEASURED, that error wins the race against the precondition written to
  # explain it: the map is built while the precondition is still waiting on it.
  # First-wins dedupe lets the map build, so
  # `validation.tf`'s duplicate-item precondition is what the operator actually
  # hears. The collapse is never load-bearing: a config that reaches it is
  # rejected before any resource is planned.
  _lifecycle_item_lists = {
    for lname, spec in local._lifecycle_item_raw : lname => {
      level = spec.level
      items = { for k in distinct(spec.keys) : k => spec.list[index(spec.keys, k)] }
    }
  }

  item_duplicate_keys = {
    for lname, spec in local._lifecycle_item_raw : lname => sort(distinct([
      for k in spec.keys : k if length([for j in spec.keys : j if j == k]) > 1
    ]))
  }

  # THE FALLBACK IS THE LEVEL'S *RESOLVED* VALUE, NOT THE LEVEL'S RAW KEY.
  # That is what makes this a three-tier chain with two lines: the level has
  # already folded `lifecycle.create` -> `enabled` -> `defaults` into one
  # answer, so inheriting it inherits the whole chain. Re-deriving the tiers
  # here would be a second copy that could drift from the first, which is the
  # defect `_lifecycle_pairs` was split into two stages to prevent.
  #
  # `source` HAS EXACTLY TWO VALUES AND THEY MEAN SOMETHING NARROW: "item" ==
  # this item stated it, "level" == it did not. It deliberately does not
  # re-report WHICH tier answered for the level, because an item cannot reach
  # `defaults` except through its level, so a third value would describe a
  # path that does not exist.
  #
  # NULL-SAFE for the same reason the level resolver is: YAML `create:` with
  # nothing after it is a null that `try()` returns and `can()` reports true
  # for, so `coalesce` is what expresses "skip what was not stated".
  item_lifecycle_resolved = {
    for lname, spec in local._lifecycle_item_lists : lname => {
      for k, it in spec.items : k => {
        create = coalesce(
          try(it.lifecycle.create, null),
          local.lifecycle_resolved[spec.level].create,
        )
        delete = coalesce(
          try(it.lifecycle.delete, null),
          local.lifecycle_resolved[spec.level].delete,
        )
        source = try(it.lifecycle.create, null) != null ? "item" : "level"

        # Did this ITEM state anything at all? `source` cannot answer that: an
        # item stating `delete` ONLY leaves `source == "level"` while still
        # having spoken. The rejection below must fire on what the ITEM said,
        # so it needs this and not `source`.
        #
        # LOAD-BEARING AGAINST THE MISTAKE SOMEONE WOULD ACTUALLY MAKE, and
        # NOT against a constant. Writing the rejection as `r.source == "item"`
        # is CAUGHT -- it misses the delete-only item, which is what run
        # "an_item_that_authors_only_delete_still_resolves_to_CONFLICT_and_is_REJECTED"
        # pins (tests/item_lifecycle.tftest.hcl).
        #
        # BUT PINNING `stated` TO `true` SURVIVES THE WHOLE SUITE, and that is
        # recorded as an EQUIVALENT MUTANT rather than as coverage, because the
        # R-30 rule says a survivor has three answers and this one is answer
        # two. The reasoning, which rests on ANOTHER FILE: with the level gate
        # present, a flagged item must sit in a level that IS being created, so
        # `create` is true and the only reachable intents are `present` and
        # `conflict`; `conflict` requires the LEVEL to state `delete: true`,
        # and O-02's level-scope precondition rejects that first. So the
        # second job of this term -- not reporting a LEVEL's conflict twice
        # against an item that never spoke -- is unreachable today.
        # IF O-02's CONFLICT REJECTION EVER WEAKENS, this term becomes live
        # with no test behind it. Same shape, and the same cross-reference
        # rather than a silent "proven", as the `intent == "retain"` term in
        # locals.tf.
        stated = try(it.lifecycle.create, null) != null || try(it.lifecycle.delete, null) != null

        # Same four-state table as DL-16, named with the same words. `retain`
        # and `conflict` are REPORTED here and REJECTED in validation.tf --
        # reporting them rather than silently coercing is what lets the
        # precondition name the offending item back to the operator.
        intent = (
          coalesce(try(it.lifecycle.create, null), local.lifecycle_resolved[spec.level].create)
          ? (coalesce(try(it.lifecycle.delete, null), local.lifecycle_resolved[spec.level].delete) ? "conflict" : "present")
          : (coalesce(try(it.lifecycle.delete, null), local.lifecycle_resolved[spec.level].delete) ? "decommission" : "retain")
        )
      }
    }
  }

  # WHAT THE MODULES ACTUALLY RECEIVE. Filtering here rather than in `main.tf`
  # keeps ONE definition of "is this item built" for the wiring AND for the
  # guards that have to agree with it -- validation.tf's DL-4/R-5 Network
  # Contributor guarantee reads this list, because a raw-list read would pass
  # on an entry that is WRITTEN and never CREATED.
  #
  # THAT SENTENCE WAS FALSE WHEN FIRST WRITTEN, and round-1 finding 1 measured
  # it: three preconditions were re-pointed here and SIX other guards were left
  # reading the authored lists, so three invariants became defeatable from
  # `input.yaml` -- a Bastion planned against a null subnet id, an
  # `aks.nodeSubnet` naming a subnet that is not built, and a VNet built with
  # zero subnets while "requires a non-empty subnets list" passed. All now read
  # this local, directly or through `local.subnet_cidrs`.
  #
  # TWO READS STAY RAW, DELIBERATELY, because for them the AUTHORED list is the
  # right question and using the resolved one would LOOSEN a check:
  #   - `local.cidr_subnet_ranges` (locals.tf), the B-04 overlap arithmetic.
  #     Two authored subnets that overlap are a config error whether or not one
  #     of them is currently switched off, and an operator who re-enables the
  #     second should not discover the clash then.
  #   - `local.naming_unprefixed_subnets` (naming.tf). A badly-named subnet is
  #     badly named whether or not it is built, and reading the resolved set
  #     would let `lifecycle.create: false` silence a naming violation.
  # Both are STRICTER than the resolved set, never looser, which is why they
  # are listed here rather than fixed.
  #
  # THE LEVEL TIER IS DELIBERATELY *NOT* APPLIED HERE, and this is the second
  # thing round-1 finding 1 taught. The obvious form --
  # `if local.item_lifecycle_resolved[lname][k].create` -- folds the level's
  # answer in, so when a LEVEL is switched off every one of its items vanishes
  # from this list and therefore from every guard reading it. MEASURED: that
  # emptied `local.subnet_cidrs` and silenced `check "aks_apiserver_subnet_size"`
  # on two PRE-EXISTING runs that had nothing to do with item scope
  # (`a_level_lifecycle_block_beats_the_enabled_sugar`, `bad_cross_level_fails`).
  # The level tier is already applied where it belongs -- each module's own
  # `count` -- so applying it again here applies it twice, and the second
  # application lands on the GUARDS rather than on the resources.
  #
  # So membership asks exactly one question: did THIS ITEM opt out. The
  # three-tier resolution stays in `item_lifecycle_resolved`, which is what the
  # Acceptance is about and what the rejection rule reads.
  items_kept = {
    for lname, spec in local._lifecycle_item_lists : lname => [
      for k, it in spec.items : it if coalesce(try(it.lifecycle.create, null), true)
    ]
  }

  # The offenders, for the precondition messages. An item-scope `retain` or
  # `conflict` is rejected; naming the keys is what makes the error actionable.
  #
  # TWO GATES, BOTH FOUND BY MEASUREMENT RATHER THAN BY REASONING, and the
  # first one is a defect this local shipped with for one test run:
  #
  #   - THE LEVEL MUST BE BEING CREATED. When a level is off, every item
  #     INHERITS `create: false` with `delete: false`, which is literally
  #     `retain` -- so an unguarded rule rejected any config that merely
  #     switched a level off. Measured: 6 runs across 6 files failed, among
  #     them `all_levels_disabled_produces_null_outputs_everywhere`. An item
  #     inside a level that is not being built is not a decision anyone made.
  #
  #   - THE ITEM MUST HAVE SPOKEN. An item that says nothing and inherits a
  #     level `conflict` is the LEVEL's defect, already rejected by O-02's
  #     precondition; flagging it here would report one fault twice and point
  #     the operator at the wrong line of their file.
  item_lifecycle_unsupported = {
    for lname, spec in local._lifecycle_item_lists : lname => sort([
      for k, r in local.item_lifecycle_resolved[lname] : k
      if local.lifecycle_resolved[spec.level].create && r.stated
      && (r.intent == "retain" || r.intent == "conflict")
    ])
  }

  # R-53(b). AN ITEM CANNOT BUILD A LEVEL THAT IS NOT BEING BUILT.
  # OPERATOR DECISION 2026-11-11, recorded in the R-53 row before this code.
  #
  # The chain is item -> level -> defaults and the ITEM WINS, so an item
  # stating `create: true` resolves to create=true -- but the MODULE's `count`
  # is driven by the LEVEL, so there is no module for that item to live in.
  # The key is accepted and does nothing, which is the sentence the
  # `deployed` rejection below already uses.
  #
  # THE DECOMMISSIONING SHAPE IS WHY THIS IS NOT COSMETIC: level
  # `{create:false, delete:true}` plus item `{create:true}` resolves to
  # `conflict`, which DL-16 REJECTS -- and it escaped, because
  # `item_lifecycle_unsupported` gates on the level being created.
  #
  # KEYED ON `create: true`, NOT ON "the item spoke", AND THAT IS LOAD-BEARING:
  # run "an_item_that_SPEAKS_inside_a_level_that_is_OFF_is_not_rejected" is a
  # deliberate pin that switching a level off must not reject its items, and
  # its speaking item authors `create: FALSE`. Widening this to `r.stated`
  # turns that run red, which is the signal that the rule has overreached.
  item_create_true_under_unbuilt_level = {
    for lname, spec in local._lifecycle_item_lists : lname => sort([
      for k, it in spec.items : k
      if try(it.lifecycle.create, null) == true && !local.lifecycle_resolved[spec.level].create
    ])
  }

  # A `deployed` FACT at item scope would be a key the schema accepts and the
  # code ignores -- which is precisely the defect E-1 had to repair for
  # `aks.outboundType`. Rejected rather than shipped as decoration.
  item_lifecycle_deployed_stated = {
    for lname, spec in local._lifecycle_item_lists : lname => sort([
      for k, it in spec.items : k if try(it.lifecycle.deployed, null) != null
    ])
  }
}
