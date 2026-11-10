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
  # lifecycle.{create,delete} defaults, consumed by `lifecycle.tf:93-94` as of
  # O-01. The previous comment here ended "No lifecycle.tf exists at any level
  # yet", which THIS commit made false; the `terraform_unused_declarations`
  # ignore it carried is likewise obsolete and is removed rather than left to
  # suppress a future real finding. `local.defaults` is read by those two lines
  # and nothing else (derived by grep over all *.tf).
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
  # aks.outboundType is DERIVED, not authored (DL-6): userDefinedRouting only
  # when the egress firewall is actually BUILT (create-time cluster property),
  # else loadBalancer. Never read local.aks.outboundType verbatim — this is the
  # value modules must use.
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

  outbound_type = local.egress_present ? "userDefinedRouting" : "loadBalancer"

  # subnet name -> CIDR, keyed off network.subnets[]. Feeds the CIDR-overlap
  # validation (B-04) and any module that needs a subnet's prefix by name
  # ahead of the network module's own id outputs.
  subnet_cidrs = { for s in local.network.subnets : s.name => s.addressPrefix }

  # R-32: subnet name -> delegation (null when the subnet has none). Same shape
  # and same guarantees as subnet_cidrs above — `network.subnets` is required by
  # inputs/schema.cue, so neither needs a `try()` around the comprehension.
  # Feeds the DL-9 delegation precondition in validation.tf: Azure requires the
  # DNS-resolver inbound endpoint's subnet to be delegated to
  # Microsoft.Network/dnsResolvers, which nothing validated before R-32.
  subnet_delegations = { for s in local.network.subnets : s.name => try(s.delegation, null) }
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

  cidr_subnet_ranges = [
    for s in try(local.network.subnets, []) : {
      name  = s.name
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
