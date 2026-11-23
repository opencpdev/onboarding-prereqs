# =============================================================================
# locals.tf — yamldecode(input.yaml) -> locals mirroring input.example.yaml's
# top-level sections (PRD §9), plus derived values (B-02). Cross-field
# `precondition` validation gates land in later Tracker items (B-03..B-07).
# =============================================================================
locals {
  cfg = yamldecode(file(var.input_file))

  # Read by the Taskfile with `yq` (project.stack -> `terraform workspace`), never
  # by Terraform itself. Kept so the config contract is visible in one place; M-01.
  # tflint-ignore: terraform_unused_declarations
  project     = local.cfg.project
  backend_cfg = local.cfg.backend
  config      = local.cfg.config
  # humanInteraction/confirmDestroy are consumed by scripts/approve.sh and the
  # per-item approval flow (PRD §10 U6-U8), which land in Epic M — not by any
  # resource here yet.
  # tflint-ignore: terraform_unused_declarations
  execution = local.cfg.execution
  # lifecycle.{create,delete} defaults, consumed as of O-01 by `lifecycle.tf`'s
  # `_lifecycle_default_create` and `_lifecycle_default_delete`. NAMED, not
  # numbered: this comment cited those two by line until R-49, by which time
  # the pair had slid down the file behind an edit to the comment above them. The previous comment here ended "No lifecycle.tf exists at any level
  # yet", which O-01 made false; the `terraform_unused_declarations`
  # ignore it carried is likewise obsolete and is removed rather than left to
  # suppress a future real finding. `local.defaults` is read by those two
  # locals and nothing else (derived by grep over all *.tf).
  defaults = local.cfg.defaults

  network      = local.cfg.network
  identity     = local.cfg.identity
  egress       = local.cfg.egress
  aks          = local.cfg.aks
  bastion      = local.cfg.bastion
  access       = local.cfg.access
  dns_resolver = local.cfg.dnsResolver
}

# ---- Derived values (B-02) -------------------------------------------------
locals {
  # aks.outboundType is DERIVED and CROSS-CHECKED against what the operator
  # wrote (DL-6, E-1): userDefinedRouting only when the egress firewall is
  # actually BUILT or standing (a create-time cluster property), else
  # loadBalancer. `local.outbound_type` is the value modules must use.
  #
  # E-1: `local.aks.outboundType` IS READ NOW, BUT ONLY TO REJECT. This comment
  # used to say "never read it verbatim", and `main.tf` duly wired the module
  # from the derivation -- so the key was admitted by the schema, written in
  # both shipped inputs, validated in ONE direction, and then ignored. It
  # validated and did nothing. E-1 makes it load-bearing as a CROSS-CHECK, not
  # as an override: the wired value still comes from the derivation, and an
  # authored value that DISAGREES with it fails the plan instead of steering
  # it. An override was considered and rejected -- `egress.create` associates a
  # 0.0.0.0/0 route table to the node subnets, so an operator who forced
  # loadBalancer past a standing firewall would get a cluster with no working
  # egress, and `outbound_type` is create-time, so the only fix is REPLACING
  # the cluster. The worst case of a cross-check is a rejected typo; the worst
  # case of an override is a replaced production cluster.
  #
  # READS THE RESOLVED INTENT, NOT THE RAW `enabled` FLAG, and the difference is
  # not cosmetic. `main.tf` dispatches module.egress on
  # `lifecycle_resolved["egress"].create`; this line read `local.egress.enabled`.
  # DL-16 lets the two DISAGREE — `enabled:false` with `lifecycle.create:true`
  # is legal precedence and `cue vet` accepts it — and when they did, the
  # firewall, public IP and route table were built and associated to the node
  # subnets (forcing 0.0.0.0/0 at a firewall) while the cluster was created with
  # `outbound_type = loadBalancer`. No precondition fired and the plan was
  # CLEAN; outbound_type is create-time, so the cluster stayed wrong until
  # replaced. It also aborted the whole plan with `Error: Null condition` on a
  # bare `enabled:` — the R-38 hazard, which main.tf had closed and this line
  # had not. Proven by
  # run "outbound_type_follows_the_RESOLVED_egress_intent_not_the_raw_enabled_flag"
  # and run "a_bare_enabled_on_EGRESS_no_longer_aborts_the_plan".
  # DOES THE FIREWALL EXIST AFTER THIS APPLY? Read by two places — this file's
  # `outbound_type` and validation.tf's DL-6 precondition — and every time those
  # two disagreed, one of them was wrong.
  #
  # "ONE PREDICATE" WOULD BE FALSE AND THIS COMMENT USED TO SAY IT (round-7b
  # F11). THREE expressions decide "is egress in play", for three different
  # questions, and they are SUPPOSED to differ:
  #   main.tf        `create`                  -> do WE build the module?
  #   here           `create || retained-std`  -> will a firewall EXIST?
  #   validation.tf  `create || delete`        -> is the aks->egress dependency
  #                                               edge live for the gates?
  # What must not happen is the same question answered twice. This local is the
  # single answer to the second one.
  #
  # THE DISCRIMINATOR IS `source`, NOT `enabled`, and that took three rounds:
  #   `create` alone (round 4)  -> a RETAINED, still-standing firewall read as
  #      absent, so outbound_type flipped to loadBalancer. That attribute is
  #      CREATE-TIME, so the documented retain procedure proposed REPLACING a
  #      live private cluster.
  #   raw `enabled` (round 5)   -> fixed only the `enabled: true` spelling.
  #      MEASURED at round 6: `enabled: false` and an OMITTED `enabled`, both
  #      with an explicit `{create:false, delete:false}`, still gave
  #      loadBalancer -- and end-user-guide.md offers those as the SAME intent.
  #
  # The two things being told apart are authoring intents, not booleans:
  #   `enabled: false` ALONE            -> "I do not want egress"  -> loadBalancer
  #   EXPLICIT {create:false,delete:false} -> "it exists, stop managing it" -> UDR
  # `source` records exactly which rule supplied `create`, so it separates them;
  # `enabled` cannot, because both spellings can carry either intent.
  #
  # RAW `enabled` IS REDUNDANT HERE, derived rather than assumed: `intent ==
  # "retain"` requires `create == false`, which `enabled: true` cannot produce --
  # so `enabled:true && retain` already IMPLIES `source == "level"`. Dropping the
  # read also removes the `coalesce(try(...))` whose stated justification round 6
  # measured as FALSE (`true && null` yields false on this engine; it does not
  # abort), so there is no longer a construct there to justify.
  #
  # THE `intent == "retain"` TERM IS AN EQUIVALENT MUTANT TODAY, and that rests
  # on ANOTHER FILE (round-7a F6). Replacing it with `!create` — so a
  # decommissioning egress also read as "standing" — leaves the whole suite at
  # 175/0. It is not a coverage gap: validation.tf's `_lifecycle_requires` adds
  # the `aks -> egress` edge on `create || delete`, so a decommissioned egress
  # under a created cluster is rejected by the absent-requirements gate before
  # this local can matter. That edge condition has been rewritten three times.
  # If it ever stops covering the decommission case, this term becomes
  # load-bearing with no test behind it — hence the cross-reference rather than
  # a silent "proven" claim.
  #
  # RESIDUAL AMBIGUITY, STATED NOT HIDDEN: an explicit retain block on a level
  # that was NEVER deployed also reads as standing. Config alone cannot tell that
  # from a real retain. It is the safer direction -- the unsafe one replaces a
  # live cluster -- and `check "egress_retained_without_prior_deployment"` warns.
  #
  # Proven by run "outbound_type_stays_UDR_when_egress_is_RETAINED_and_still_standing",
  # run "a_STATED_deployed_fact_means_standing_however_enabled_is_written",
  # run "a_STATED_deployed_fact_is_read_with_enabled_ABSENT_too",
  # run "outbound_type_follows_the_RESOLVED_egress_intent_not_the_raw_enabled_flag",
  # run "outbound_type_is_loadbalancer_when_egress_disabled" and
  # run "outbound_type_is_userdefinedrouting_when_egress_enabled".
  # E-2 REPLACED THE GUESS WITH A LOOKUP. This read `source == "level"`, i.e.
  # "an explicit lifecycle block was written, so a firewall is probably
  # standing". Round 7b enumerated 240 spellings and measured 22 wrong, 18 of
  # them silently accepted -- `outbound_type` is CREATE-TIME, so a wrong value
  # proposes REPLACING a live private cluster. The operator now states the fact
  # and this local reads it.
  egress_present = (
    local.lifecycle_resolved["egress"].create
    || (local.lifecycle_resolved["egress"].intent == "retain"
    && local.lifecycle_resolved["egress"].deployed)
  )

  outbound_type_derived = local.egress_present ? "userDefinedRouting" : "loadBalancer"

  # NULL IS A THIRD STATE AND MUST STAY ONE. `try(..., null)` keeps "said
  # nothing" distinct from "said loadBalancer"; collapsing them to a string
  # would make the conflict below fire on silence, which is every config
  # written before E-1. A bare `outboundType:` key also lands here as null --
  # the R-38 null hazard -- and is treated as unstated rather than aborting.
  # BOTH HALVES ARE NOW TESTED, and they were not when this comment first
  # claimed them: run "an_ABSENT_outboundType_still_DERIVES_the_value" covers
  # the missing key and run
  # "a_NULL_VALUED_outboundType_is_unstated_rather_than_loadBalancer" covers the
  # null-valued one. The second was added at round-1 finding 3, after a reviewer
  # mutation collapsing the null to "loadBalancer" SURVIVED the whole suite --
  # an untested assertion about a newly-added local, which is precisely what the
  # R-30 new-surface rule exists to catch. Note `cue vet` rejects the bare
  # spelling at `task lint`, so an operator meets that first; the suite feeds
  # yaml straight to terraform and never runs cue, which is why the
  # terraform-level behaviour needs a fixture of its own.
  outbound_type_authored = try(local.aks.outboundType, null)

  # THE WIRED VALUE IS THE DERIVED ONE, ALWAYS. Not `coalesce(authored,
  # derived)`: an accepted authored value is by definition equal to the derived
  # one (that is what the precondition enforces), so a coalesce would be
  # equivalent today and would silently become an override the moment the
  # precondition was weakened. The failure direction matters more than the
  # elegance -- see the header above.
  outbound_type = local.outbound_type_derived

  # The six-case matrix (PRD §9, E-1) reduces to exactly this: an authored
  # value is in conflict when it is present and differs from what the config
  # implies. The two ACCEPT cases are agreement, the two DEFAULT cases are
  # silence, and the two REJECT cases are this boolean. validation.tf acts on
  # it; `tests/enumerate_egress_spellings.py` reads it to score the REJECTED
  # outcome, which `terraform console` cannot observe from a precondition.
  outbound_type_conflict = (local.outbound_type_authored != null
  && local.outbound_type_authored != local.outbound_type_derived)

  # subnet name -> CIDR, keyed off the subnets that are actually BUILT. Feeds
  # the CIDR-overlap validation (B-04) and any module that needs a subnet's
  # prefix by name ahead of the network module's own id outputs.
  #
  # ITEM-RESOLVED SINCE O-01's ROUND-1 FINDING 1, and the bug it fixes was
  # MEASURED, not hypothesised: this read `local.network.subnets` raw, so the
  # guards built on it -- `aks.nodeSubnet` exists, `aks.apiServerSubnet`
  # exists, `dnsResolver.inboundSubnet` exists -- could not see an item-scope
  # `lifecycle.create: false`. A config lifecycling away the subnet named by
  # `aks.nodeSubnet` PLANNED CLEANLY with `node_subnet_id = null`. A guard that
  # reads the authored list while the modules read the resolved one is not a
  # guard; it is a second opinion nobody asked for.
  # R-53(a) NULL-SAFE: a blank subnet `name` is REJECTED by the item-identity
  # precondition in validation.tf, so no ACCEPTED config ever reaches this line
  # with one. All this guard has to do is not THROW first -- an `Invalid object
  # key` here names a line of this file and pre-empts the message written to
  # explain the problem. Excluding blanks cannot loosen anything: the config
  # carrying one is already on its way to being rejected.
  subnet_cidrs = { for s in local.items_kept["network.subnets"] : s.name => s.addressPrefix if try(coalesce(s.name, ""), "") != "" }

  # R-32: subnet name -> delegation (null when the subnet has none). Same shape
  # and same guarantees as subnet_cidrs above, INCLUDING the item resolution --
  # the DL-9 delegation guard is about the subnet the resolver will actually
  # attach to, so a subnet that is not built cannot satisfy it.
  # Feeds the DL-9 delegation precondition in validation.tf: Azure requires the
  # DNS-resolver inbound endpoint's subnet to be delegated to
  # Microsoft.Network/dnsResolvers, which nothing validated before R-32.
  #
  # ITEM-RESOLVED FOR CONSISTENCY, AND THE MUTATION SURVIVES -- recorded as an
  # EQUIVALENT MUTANT rather than as coverage, which is R-30's answer two.
  # Reverting this one line to the raw list leaves the whole suite green, and
  # the reason is MASKING, not a missing fixture: a subnet that is lifecycled
  # away is already absent from `local.subnet_cidrs`, so the EXISTENCE guard
  # for `dnsResolver.inboundSubnet` rejects the config before the DELEGATION
  # guard can be the deciding clause. There is no config in which this line is
  # the only thing standing between the operator and a wrong plan. It is kept
  # resolved anyway so the two sibling maps cannot drift apart, which is the
  # defect that produced finding 1 in the first place -- but it is NOT claimed
  # to be tested.
  # R-53(a) NULL-SAFE: a blank subnet `name` is REJECTED by the item-identity
  # precondition in validation.tf, so no ACCEPTED config ever reaches this line
  # with one. All this guard has to do is not THROW first -- an `Invalid object
  # key` here names a line of this file and pre-empts the message written to
  # explain the problem. Excluding blanks cannot loosen anything: the config
  # carrying one is already on its way to being rejected.
  subnet_delegations = { for s in local.items_kept["network.subnets"] : s.name => try(s.delegation, null) if try(coalesce(s.name, ""), "") != "" }

  # ONE null-safe definition of "the names of the subnets that will be built".
  # R-53 ROUND-1 F1, SECOND INSTANCE: the DL-1 reserved-name preconditions each
  # inlined `[for s in local.items_kept["network.subnets"] : s.name]`, so an
  # ABSENT name threw `Unsupported attribute` from a precondition that the
  # item-identity guard cannot protect: R-41 split the preconditions into one
  # rule object each, so the two are now separate resources with NO ordering
  # edge between them, and before that split they were siblings on one
  # resource -- either way `depends_on` orders a MODULE after the gate, never
  # one rule after another. Fixing the first raw read in
  # `cidr_subnet_ranges` simply moved the throw here. Hence one local the
  # readers share, rather than a third and fourth copy of the same `try()`.
  subnet_names_kept = [for s in local.items_kept["network.subnets"] : try(coalesce(s.name, ""), "")]
}

# ---- CIDR arithmetic helpers (B-04) -----------------------------------------
# Terraform has no native IP<->integer conversion or CIDR-overlap function.
# This builds [start,end] inclusive integer ranges per octet arithmetic, using
# cidrhost(cidr, 0) for the network address and cidrhost(cidr, -1) for the
# last address (Terraform counts negative hostnums from the end of the
# range). validation.tf's preconditions compare these ranges for containment
# (subnet inside vnet) and overlap (subnet vs subnet, pod vs service, etc.) —
# see PRD R-7: pairwise CIDR overlap is awkward in pure HCL, but tractable
# this way rather than punting entirely to terraform test.
locals {
  cidr_vnet_ranges = [
    for p in try(local.network.vnet.addressPrefixes, []) : {
      cidr  = p
      valid = can(cidrhost(p, 0)) && can(cidrhost(p, -1))
      start = can(cidrhost(p, 0)) ? sum([for i, o in split(".", cidrhost(p, 0)) : tonumber(o) * pow(256, 3 - i)]) : -1
      end   = can(cidrhost(p, -1)) ? sum([for i, o in split(".", cidrhost(p, -1)) : tonumber(o) * pow(256, 3 - i)]) : -1
    }
  ]

  # READS THE AUTHORED LIST ON PURPOSE (O-01 round-1 finding 1). Two authored
  # subnets whose CIDRs overlap are a config error whether or not one of them is
  # currently switched off at item scope; using the resolved set would defer the
  # clash to whenever the second one is re-enabled. Stricter, never looser.
  cidr_subnet_ranges = [
    for s in try(local.network.subnets, []) : {
      # R-53 ROUND-1 F1: NULL-SAFE, AND THIS ONE WAS MISSED THE FIRST TIME.
      # The round-1 reviewer measured it on the shipped tree: an ABSENT subnet
      # `name` threw `Unsupported attribute` from THIS line and
      # the gate never reported at all -- so the new item-identity precondition
      # was pre-empted by the very opaque failure it was written to replace.
      # Reproduced before fixing. (R-41 has since split the preconditions into
      # a rule object each, so an expression error in one no longer silences
      # the diagnostics of the others; the null-safety below is what keeps
      # this line from throwing in the first place, and still earns its place.)
      # The sibling reads in this file and in naming.tf were normalised on
      # exactly this reasoning and this one, three locals away, was not. A
      # guard that must be REMEMBERED at each new read of `s.name` is the same
      # single point of failure; what makes this one safe to leave as a local
      # fix is that a blank name is REJECTED, so no accepted config reaches
      # here with one. Pinned by run "an_ABSENT_subnet_name_is_REJECTED_by_name".
      name  = try(coalesce(s.name, ""), "")
      cidr  = s.addressPrefix
      valid = can(cidrhost(s.addressPrefix, 0)) && can(cidrhost(s.addressPrefix, -1))
      start = can(cidrhost(s.addressPrefix, 0)) ? sum([for i, o in split(".", cidrhost(s.addressPrefix, 0)) : tonumber(o) * pow(256, 3 - i)]) : -1
      end   = can(cidrhost(s.addressPrefix, -1)) ? sum([for i, o in split(".", cidrhost(s.addressPrefix, -1)) : tonumber(o) * pow(256, 3 - i)]) : -1
    }
  ]

  cidr_pod_cidr       = try(local.aks.podCidr, "")
  cidr_service_cidr   = try(local.aks.serviceCidr, "")
  cidr_dns_service_ip = try(local.aks.dnsServiceIp, "")

  cidr_pod_range = {
    valid = local.cidr_pod_cidr != "" && can(cidrhost(local.cidr_pod_cidr, 0)) && can(cidrhost(local.cidr_pod_cidr, -1))
    start = (local.cidr_pod_cidr != "" && can(cidrhost(local.cidr_pod_cidr, 0))) ? sum([for i, o in split(".", cidrhost(local.cidr_pod_cidr, 0)) : tonumber(o) * pow(256, 3 - i)]) : -1
    end   = (local.cidr_pod_cidr != "" && can(cidrhost(local.cidr_pod_cidr, -1))) ? sum([for i, o in split(".", cidrhost(local.cidr_pod_cidr, -1)) : tonumber(o) * pow(256, 3 - i)]) : -1
  }

  cidr_service_range = {
    valid = local.cidr_service_cidr != "" && can(cidrhost(local.cidr_service_cidr, 0)) && can(cidrhost(local.cidr_service_cidr, -1))
    start = (local.cidr_service_cidr != "" && can(cidrhost(local.cidr_service_cidr, 0))) ? sum([for i, o in split(".", cidrhost(local.cidr_service_cidr, 0)) : tonumber(o) * pow(256, 3 - i)]) : -1
    end   = (local.cidr_service_cidr != "" && can(cidrhost(local.cidr_service_cidr, -1))) ? sum([for i, o in split(".", cidrhost(local.cidr_service_cidr, -1)) : tonumber(o) * pow(256, 3 - i)]) : -1
  }

  cidr_dns_service_ip_valid = local.cidr_dns_service_ip != "" && can(cidrhost("${local.cidr_dns_service_ip}/32", 0))
  cidr_dns_service_ip_int   = local.cidr_dns_service_ip_valid ? sum([for i, o in split(".", local.cidr_dns_service_ip) : tonumber(o) * pow(256, 3 - i)]) : -1
}

# ---- advisory-check helpers (B-07) ------------------------------------------
# Feeds the `check {}` blocks in validation.tf — soft, non-blocking warnings
# only (DL-T3); nothing here ever fails a plan/apply.
locals {
  # apiServerSubnet's prefix length, when it references a real subnet.
  aks_apiserver_subnet_prefix_len = (
    try(local.aks.apiServerSubnet, "") != "" && contains(keys(local.subnet_cidrs), try(local.aks.apiServerSubnet, ""))
  ) ? tonumber(split("/", local.subnet_cidrs[local.aks.apiServerSubnet])[1]) : null

  # Last known-current AKS minor version, as of authoring this check — NOT
  # live data (no data source available offline); bump this periodically.
  aks_latest_known_minor = 36

  aks_configured_minor = try(tonumber(split(".", local.aks.kubernetesVersion)[1]), null)
}

# R-36 (owned by N-04) — THE RG NAME AS A REFERENCE, NOT A STRING.
#
# `azurerm_resource_group.this` is created inside modules/network, while every
# other module receives `resource_group_name`. Passing
# `local.config.resourceGroup` — a plain string out of the YAML — gave those
# modules' resources NO dependency on the RG, so terraform could create them
# first and the apply would fail with `ResourceGroupNotFound`.
#
# MEASURED on the dependency graph before this local existed, and wider than
# R-36's row recorded (it named the two identity UAMIs as "the clearest
# case"): FIVE resources had no path to the RG — module.identity's two UAMIs,
# module.bastion.azurerm_public_ip.this,
# module.egress.azurerm_public_ip.firewall and
# module.egress.azurerm_route_table.this. Every other RG-scoped resource OUTSIDE `modules/network` was ordered only INCIDENTALLY, through an unrelated reference such as a subnet
# id, which is an edge that disappears the moment that argument changes.
# `tests/test_n04_ordering.sh` CASE 6 now asserts the property for every
# resource whose own body sets `resource_group_name`, derived from source.
#
# Reading the name out of module.network's OUTPUT creates the edge the type
# system was hiding — R-36's Acceptance names this as the alternative to a
# whole-module `depends_on`, and it is preferred because it is a data-flow
# reference rather than a hand-maintained ordering declaration. Reverting THIS
# LOCAL to the plain string is caught by CASE 7.
#
# Two claims stood here and both were false; they are named rather than quietly
# deleted, because each was retracted later in this same file
# while the original sentence went on shipping — the R-30 grep rule missed
# inside the file that documents the correction. (1) "it orders each RESOURCE
# rather than the whole module": wrong in both directions, the edge runs to
# `module.network (close)`. (2) "it cannot be silently dropped ... which CASE 6
# measures": the wrong case (CASE 6 reads the pre-plant baseline), and not true
# of the passthroughs either — R-36's row records `aks` and `remote_dns` as
# measured ordering-EQUIVALENT mutants, so REVERTING those two to the literal
# leaves CASE 6 green.
#
# (3) And this very paragraph then said "DROPPING those two leaves CASE 6
# green", which is also false: `resource_group_name` has NO default in any of
# the five consumer modules (derived), so deleting the line is
# `Error: Missing required argument`, `terraform graph` exits 1, and CASE 1
# fails — loudly, not green. Reverting to the literal and dropping the line are
# different mutations with opposite verdicts, and conflating them put a third
# false statement inside a paragraph whose subject is two earlier false
# statements. Review caught each one; that is three rewrites of the same note,
# and the reason it now distinguishes the two mutations explicitly.
#
# WHAT THE CONDITIONAL ACTUALLY PREVENTS, which is not what this comment first
# said. It claimed the fallback exists so that a `network.enabled: false`
# deployment can point at a pre-existing RG. Unsupported: `validation.tf`
# preconditions make `network.enabled` a hard requirement for every one of the
# five modules that consume `local.rg_name`, so no resource can ever actually
# receive the literal. The operative reason is narrower and measurable — with
# every level disabled, `module.network[0]` on its own is an `Invalid index`
# against an empty tuple, and the guard is what keeps the LOCAL evaluable.
# That is already falsifiable today: removing `length(module.network) > 0 ?`
# makes `root_dispatch`'s `all_levels_disabled_produces_null_outputs_everywhere`
# fail with exactly that error (measured).
#
# modules/network KEEPS THE LITERAL: it creates the RG from that name, so
# feeding it this local would be a dependency cycle.
locals {
  # NO `try()` HERE, AND THAT IS THE POINT. The first version of this line was
  # `try(module.network[0].resource_group_name, local.config.resourceGroup)` —
  # and `resource_group_name` IS NOT AN OUTPUT of modules/network (it declares
  # `rg_name`, `vnet_id`, `subnet_ids`, `wiring`). `try()` swallowed the
  # Unsupported-attribute error, the fallback branch became the ONLY branch
  # ever taken, every module went on receiving the plain string, and the fix
  # was inert while four places claimed it worked. Review caught it; the
  # ordering the tests observed came from an edge terraform happens to emit for
  # a DANGLING module-output reference — and OpenTofu emits no such edge, so on
  # the OpenTofu path this track must support (CLAUDE.md hard rule, N-06) the
  # `ResourceGroupNotFound` hazard was still fully open.
  #
  # `length(module.network) > 0 ? … : …` fails LOUDLY instead — but WHERE it
  # fails is not where I first claimed, and the difference is the whole lesson.
  # Measured on both binaries: `terraform validate` and `tofu validate` accept
  # a nonexistent output here and report "Success", and `graph -type=plan`
  # emits a BYTE-IDENTICAL edge for the right name and a bogus one (both
  # `local.rg_name (expand) -> module.network (close)`). So neither the
  # validate gate nor the graph oracle can tell a live reference from a
  # dangling one. What catches it is EVALUATION: under `terraform test` a bogus
  # name is "Unsupported attribute ... This object does not have an attribute",
  # measured `0 passed, 1 failed, 48 skipped` — the SKIP count being the
  # informative half, since it is the R-26 masking signal. That is why `task test` is the gate protecting this
  # line, and why `tests/test_n04_ordering.sh` CASE 8 plants a bogus output
  # name and requires the native suite to fail: if a `try()` ever comes back,
  # that plant goes quiet and CASE 8 is what notices.
  #
  # The edge runs to module.network's CLOSE node, so this orders each consumer
  # after the WHOLE network module rather than after the RG resource alone. An
  # earlier version of this comment claimed it "orders each RESOURCE rather
  # than the whole module" — wrong in both directions, corrected here.
  rg_name = length(module.network) > 0 ? module.network[0].rg_name : local.config.resourceGroup
}
