# =============================================================================
# lifecycle.tf — O-01 (DL-16): resolve lifecycle INTENT per level.
#
# THE CONTRACT (inputs/input.example.yaml:42-43). Two booleans, four intents:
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
  # `inputs/schema.cue:120-125`, but nothing on the PLAN path runs `cue vet`.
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
  #       it: `local.defaults` is a separate local (locals.tf:26) and its own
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
    }
  }

  lifecycle_resolved = {
    for name, pair in local._lifecycle_pairs : name => {
      create = pair.create
      delete = pair.delete
      source = pair.source

      # The intent name, for reports and for O-03's dispatch. CONFLICT is
      # REPORTED here, not rejected; O-02 owns the precondition.
      intent = (
        pair.create
        ? (pair.delete ? "conflict" : "present")
        : (pair.delete ? "decommission" : "retain")
      )
    }
  }
}
