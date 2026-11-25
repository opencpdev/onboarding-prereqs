# =============================================================================
# validation.tf — precondition gates (HARD-fail the plan), PRD §9 / DL-T3.
#
# B-03 scope ONLY: presence of required keys per *enabled* level, via can()
# (true iff the key exists at all, regardless of value — so e.g.
# aks.apiServerSubnet = "" still counts as present, per the schema). Every
# other validation rule (CIDR/overlap = B-04, reserved names = B-05,
# cross-refs/cross-level enablement = B-06, and advisory `check {}` blocks =
# B-07) is added as its own `precondition` in this same resource later, so one
# `terraform plan` surfaces every violation. The lifecycle gates that header
# used to defer to "Epic O" landed in O-02 and are at the bottom of this file.
# =============================================================================

# -----------------------------------------------------------------------------
# O-02 — DL-16 lifecycle gates. `lifecycle.tf` RESOLVES intent and deliberately
# does not judge; the judging is here, because that is what this file is for.
# -----------------------------------------------------------------------------
locals {
  # WHICH LEVELS CANNOT OUTLIVE WHICH. Each key requires every level in its
  # list to exist.
  #
  # DERIVED FROM THE ENABLED-BASED PRECONDITIONS IN THIS FILE, edge by edge, and
  # the first version of this map was NOT that -- it silently omitted
  # `identity -> network` even though validation.tf's own enabled-graph encodes
  # it and main.tf's `module "identity"` block wires `vnet_id` to
  # `module.network[0].vnet_id`. The omission
  # was invisible to every test, and a config that destroys the VNet while
  # keeping the identity and its VNet-scoped role assignment planned CLEAN. The
  # comment here claimed the two graphs "cannot drift apart silently"; they had
  # already drifted, and nothing mechanical ties them -- the tie is this comment
  # plus the per-edge fixtures below, which is weaker and is stated as such.
  #
  # `aks -> egress` is CONDITIONAL (DL-6): locals.tf derives
  # `outbound_type = userDefinedRouting` only when the firewall is actually
  # built, so the cluster depends on the firewall/route table only in that case.
  #
  # `remote_dns` is the module-side key for the `dnsResolver` config section,
  # matching `lifecycle.tf`'s map.
  _lifecycle_requires = {
    identity = ["network"]
    # THE `aks -> egress` EDGE CONDITION IS `create || delete`, NOT `create`, and
    # not the raw `enabled` flag it read for one round. Each rejected form
    # failed for its own measured reason, so all three are recorded:
    #
    #   RAW `enabled` -- what this read until round 4. It tracked what
    #     `locals.tf` tracked, which was the whole justification; but `locals.tf`
    #     was itself reading the raw flag, so the pair was consistently WRONG
    #     rather than correct. DL-16 lets `enabled` and the resolved `create`
    #     disagree, and when they did the edge vanished for a level that WAS
    #     being built. It also aborted the plan on a bare `enabled:` (R-38),
    #     because `try()` passes a null straight through -- see the null-safety
    #     note in lifecycle.tf.
    #   PLAIN `create` -- what a blanket re-point of this file briefly made it.
    #     This DELETES the DL-6 protection outright: `delete:true` implies
    #     `create:false`, so the edge is absent in exactly the decommission case
    #     the edge exists to catch, and the live-dependent rule below can never
    #     fire for it.
    #   `create || delete` -- the edge exists while egress is being BUILT (the
    #     cluster will route through it) or being DESTROYED (a live cluster may
    #     already have been created with `userDefinedRouting`, a CREATE-TIME
    #     attribute). Under RETAIN, both are false and the edge is correctly
    #     absent: nothing happens to egress, so nothing can be orphaned. Null-
    #     safe by construction -- `lifecycle_resolved` always carries both
    #     booleans for all 7 levels, so no `try()` and no null can reach here.
    #
    # Caught by `decommissioning_egress_under_a_UDR_cluster_is_rejected` (the
    # `delete` arm) and `outbound_type_follows_the_RESOLVED_egress_intent_not_the_raw_enabled_flag`
    # (the `create` arm). `locals.tf`'s `outbound_type` is re-pointed in this
    # same commit, as the note it carried demanded.
    aks = concat(["network", "identity"],
      (local.lifecycle_resolved["egress"].create
      || local.lifecycle_resolved["egress"].delete) ? ["egress"] : []
    )
    access     = ["aks"]
    bastion    = ["network"]
    egress     = ["network"]
    remote_dns = ["network"]
  }

  # FAIL CLOSED ON A TYPO. `try(..., false)` below means a misspelled level key
  # on either side silently DELETES that edge rather than erroring. This list is
  # asserted empty by a precondition, so the map cannot reference a level that
  # `lifecycle.tf` does not resolve.
  #
  # COVERAGE (R-61). No FIXTURE can reach this guard: both its inputs are
  # source -- this hand-written map, and the keys the resolver returns, which
  # `lifecycle.tf` hardcodes -- so no `input.yaml` can make them disagree, and
  # disabling its precondition leaves the suite green on an unmutated map. That
  # is why R-41's battery scored it dead. It is proven from the only direction
  # that exists, SOURCE mutation, by `tests/lifecycle_typo_battery.py`: run it,
  # and the log is the record. Every mutation must fail with THIS rule's own
  # message, and the battery's control re-runs each one with the guard
  # neutralised and PRINTS what catches it instead -- which is where the
  # per-edge coverage answer lives, rather than in a sentence here that goes
  # stale. Each of today's edges has an isolating run; this guard is defence
  # for FUTURE edges added without one.
  #
  # AN EARLIER VERSION OF THIS BLOCK SAID THE OPPOSITE AND WAS WRONG. It
  # claimed a misspelled key goes unnoticed without this guard. That came from
  # running ONE filtered test file and calling it "the suite"; over the whole
  # suite a misspelled key reddens `bad_identity_without_network_fails`. The
  # battery now runs the full suite for exactly this reason, and the claim is
  # deleted rather than restated.

  _lifecycle_unknown_levels = setsubtract(
    toset(concat(keys(local._lifecycle_requires), flatten(values(local._lifecycle_requires)))),
    toset(keys(local.lifecycle_resolved)),
  )

  # Levels an operator asked to both build and destroy in one apply.
  _lifecycle_conflicts = [
    for name, r in local.lifecycle_resolved : name if r.intent == "conflict"
  ]

  # WHICH DEPENDENTS ARE LIVE: `!delete`. Straight from the spec, which this
  # rule previously contradicted.
  #
  # PRD.md:382 (AC-3) is explicit that `enabled: false` is the RETAIN intent --
  # NOT that the plan achieves it by itself. MEASURED at O-03: `count = 0`
  # plans a DESTROY, and retention comes from `task retain` forgetting the
  # level from state FIRST. What matters HERE is only the INTENT: a level an
  # operator marked retain is one they expect to keep, so a dependent of it is
  # still live and must not be orphaned. That reasoning is unaffected.
  # The original wording follows:
  # "`enabled: false` RETAINS (does not destroy)
  # an existing resource; only `lifecycle.delete: true` removes it". PRD.md:225
  # says the same structurally -- `enabled` is sugar for `create`, and
  # create:false+delete:false IS retain -- and CLAUDE.md repeats it as a hard
  # rule. So a level disabled via the sugar is LIVE IN AZURE, exactly like one
  # retained by an explicit lifecycle block.
  #
  # THIS CODE PREVIOUSLY USED `create || (!delete && source == "level")`, on the
  # reasoning that the sugar means "never built" while an explicit retain means
  # "keep what exists". That reasoning was INVENTED, not derived from the spec,
  # and the spec says the opposite. It left the round-1 orphan bug reachable
  # through the MOST COMMON authoring path (`enabled: false`), and a positive
  # control was written that PINNED the contradiction -- so restoring the
  # spec's meaning presented as a regression. Two further holes came with it:
  # `source` tracks only the `create` tier, so a level authoring
  # `lifecycle: {delete: false}` alone still read "enabled"; and every
  # defaults-sourced level read "defaults" and so was never live.
  #
  # It was also internally inconsistent: the REQUIRED side below keys on
  # `delete` alone, i.e. it already treats any retain -- sugar included -- as
  # still-live-in-Azure. Same state, two answers, in one expression.
  _lifecycle_live_dependents = {
    for name, r in local.lifecycle_resolved : name => !r.delete
  }

  # PRESENT LEVELS NEED THEIR REQUIREMENTS PRESENT IN CONFIG (O-03, R-40).
  # Distinct from the orphan gate below, which is about DESTROYING. This one is
  # about the Terraform GRAPH: once `count` reads `lifecycle_resolved`, a level
  # that is not `create` has `count = 0`, so `try(module.<level>[0].<out>, null)`
  # in main.tf yields NULL. A present dependent would then be planned with a
  # null attribute -- measured at O-03 and SILENT: the full suite stayed at
  # 157/157 while aks would have been built with a null control-plane UAMI id.
  # Retaining a required level is fine in AZURE (the resource lives on) and
  # impossible in the GRAPH (its outputs are no longer produced). The operator
  # remedy is to retain the dependent too, or supply the id literally.
  _lifecycle_absent_requirements = flatten([
    for dependent, requirements in local._lifecycle_requires : [
      for required in requirements :
      "${dependent} (present) requires ${required} (${try(local.lifecycle_resolved[required].intent, "unknown")}, not created)"
      if try(local.lifecycle_resolved[dependent].create, false)
      && !try(local.lifecycle_resolved[required].create, false)
    ]
  ])

  # Retaining a REQUIREMENT is still allowed by the ORPHAN gate -- the resource
  # survives in Azure. Destroying one under a live dependent is not.
  _lifecycle_orphaned_dependents = flatten([
    for dependent, requirements in local._lifecycle_requires : [
      for required in requirements :
      "${dependent} (${local.lifecycle_resolved[dependent].intent}) requires ${required} (being destroyed)"
      if try(local._lifecycle_live_dependents[dependent], false)
      && try(local.lifecycle_resolved[required].delete, false)
    ]
  ])
}

# O-03: THE SHAPE AND DEPENDENCY PRECONDITIONS GATE ON THE RESOLVED INTENT,
# not on raw `.enabled`. They read `try(local.<level>.enabled, false)` until
# O-03 rewired module `count` to `lifecycle_resolved`, at which point the two
# disagreed and a real hole opened: `enabled: false` + `lifecycle.create: true`
# BUILT the module (count reads the resolver) while every gate stayed SILENT
# (they read `.enabled`). MEASURED -- a bastion with its required keys removed
# reached the provider and died on a raw
# `Error: Missing required argument ... "name" is required`, with the
# purpose-built message bypassed. That is the same defect this file records
# fixing for an unguarded index one item earlier.
# `validation.tf` itself carried an instruction to do this ("Once O-03 rewires
# dispatch to `lifecycle_resolved` ... re-point it"), which O-03 initially did
# not follow.
# =============================================================================
# THE RULES (R-41). Each precondition below is its own resource, so
# `expect_failures` in a test can name exactly the rule a negative run is
# about. The note above applies to ALL of them, not to the first one; the
# aggregator they all feed is at the bottom of this section.
# =============================================================================
# ---- config.* (global; always required) --------------------------------
resource "terraform_data" "v_config_required" {
  input = "opencp-iac-tf input.yaml validation: config_required"

  lifecycle {
    precondition {
      condition = (
        can(local.config.prefix) &&
        can(local.config.location) &&
        can(local.config.subscriptionId) &&
        can(local.config.resourceGroup) &&
        can(local.config.sshPublicKeyPath)
      )
      error_message = "config.{prefix,location,subscriptionId,resourceGroup,sshPublicKeyPath} are all required (PRD §9)."
    }
  }
}

# ---- network -------------------------------------------------------------
resource "terraform_data" "v_network_shape" {
  input = "opencp-iac-tf input.yaml validation: network_shape"

  lifecycle {
    precondition {
      condition = !local.lifecycle_resolved["network"].create || (
        can(local.network.vnet.name) &&
        length(try(local.network.vnet.addressPrefixes, [])) > 0 &&
        # O-01 round-1 finding 1: the RESOLVED set. Lifecycling away every
        # subnet left this clause passing on the authored list while the VNet
        # was built with none.
        length(local.items_kept["network.subnets"]) > 0
      )
      error_message = "creating network requires network.vnet.name, a non-empty network.vnet.addressPrefixes, and a non-empty network.subnets. A level is CREATED when `enabled: true`, or when `lifecycle.create: true`, which WINS over `enabled` (DL-16)."
    }
  }
}

# ---- identity -------------------------------------------------------------
resource "terraform_data" "v_identity_shape" {
  input = "opencp-iac-tf input.yaml validation: identity_shape"

  lifecycle {
    precondition {
      condition = !local.lifecycle_resolved["identity"].create || (
        can(local.identity.controlPlaneUami) &&
        can(local.identity.kubeletUami) &&
        # O-01/R-39: the ITEM-RESOLVED list, not the raw one. An entry
        # carrying `lifecycle.create: false` is WRITTEN but never CREATED,
        # so a raw-list read would pass while nothing exists.
        length(local.items_kept["identity.roleAssignments"]) > 0
      )
      error_message = "creating identity requires controlPlaneUami, kubeletUami, and a non-empty roleAssignments list. A level is CREATED when `enabled: true`, or when `lifecycle.create: true`, which WINS over `enabled` (DL-16)."
    }
  }
}

# ---- identity: the R-5 GRANT ITSELF (N-04) -------------------------------
# The clause above requires roleAssignments to be NON-EMPTY, which is all
# that was ever checked: `roleAssignments: [{role: "Reader", assignee:
# "kubeletUami", scope: "vnet"}]` passed validate, test, policy and cue vet
# and produced a cluster with NO Network Contributor on the VNet — the
# literal R-5 failure the whole item exists to prevent. Nothing else in the
# repo covered it either: `inputs/schema.cue` types role/assignee/scope as
# free strings, and `policy/` contains no rule mentioning role assignments
# (grepped). The only assertion on the role DRIVEN BY THE INPUT FILE was
# `root_dispatch.tftest.hcl`'s run `all_levels_enabled_produces_real_outputs`, which reads it back for the one
# valid fixture — a fixture observation, not a guard. (`identity.tftest.hcl`'s runs
# `network_contributor_role_assignment_on_vnet` and
# `role_assignments_reads_full_list_not_hardcoded` also assert the role, but
# they hand it to the module directly, so
# they test the module and say nothing about what an operator may write. An
# unqualified "only" here was wrong; review caught it.)
#
# DELIBERATELY GATED ON aks.enabled TOO, and this is the narrower claim on
# purpose. The grant is required because the CLUSTER cannot be created
# before it is effective (PRD.md:150, R-5); with no cluster in this
# configuration there is nothing whose creation it orders, and demanding
# the entry anyway would refuse a legitimate identity-only run. The cost is
# stated rather than hidden: a wrong role with `aks.enabled: false` passes
# here and is caught by the first run that enables the cluster.
# THE SCOPE CLAUSE ACCEPTS A LITERAL VNET ID, NOT ONLY THE KEYWORD, because
# `modules/identity/main.tf`'s `azurerm_role_assignment.this` deliberately
# passes any non-"vnet" scope
# through as a literal resource id — so a grant written with the VNet's own
# id is a CORRECT R-5 grant, and refusing it would have been a real
# over-refusal introduced by this guard. Found by review. The pattern is
# anchored at the end so a SUBNET id (".../virtualNetworks/x/subnets/y")
# does not satisfy it: PRD R-5/DL-4 specify the VNet, and a narrower grant
# is a different configuration this precondition does not bless.
#
# IT ALSO REFUSES BROADER SCOPES, and that is deliberate rather than an
# oversight — Azure RBAC inherits downward, so Network Contributor at the
# resource-group or subscription level IS an effective grant on the VNet
# and this clause rejects it anyway. Three reasons, stated so the cost is
# visible: PRD R-5/DL-4 name the VNet specifically; least privilege argues
# against blessing a subscription-wide Network Contributor in a file whose
# job is to catch mistakes; and the operator AUTHORS this grant here rather
# than discovering an inherited one, so "write it at the VNet" is a
# requirement this repo can actually make. An operator who genuinely holds
# the role by inheritance must still write the VNet entry.
resource "terraform_data" "v_identity_network_contributor_grant" {
  input = "opencp-iac-tf input.yaml validation: identity_network_contributor_grant"

  lifecycle {
    precondition {
      # NO `!identity.enabled` CLAUSE, and its absence is the derived result of
      # review finding it untested. Deleting it left the suite 128/0 green, and
      # the R-30 three-answer rule says to classify before recording: it is an
      # EQUIVALENT MUTANT, not a coverage gap. The DL-16
      # `_lifecycle_absent_requirements` gate — which carries the
      # aks -> network+identity edge in `_lifecycle_requires`, and is cited by
      # that name and by its run `bad_aks_without_identity_fails` rather than
      # by a line number, because the line number I first used pointed at the
      # WRONG precondition (prose in the R-24 block, not the rule) and this is
      # the load-bearing justification for a deletion. R-43 deleted the
      # hand-written clause this paragraph used to cite; the gate it duplicated
      # carries the same edge, so the reasoning is unchanged — already
      # requires `aks.enabled` to imply `identity.enabled`, so the only states
      # that clause could have decided are identity-off/aks-off (where the gate
      # fires anyway) and identity-off/aks-on (refused by that rule
      # regardless, asserted by `bad_aks_without_identity_fails`). A clause that
      # cannot decide any reachable case is not a guard, so it is gone rather
      # than kept with a fixture that could not distinguish it.
      condition = !local.lifecycle_resolved["aks"].create || anytrue([
        # O-01/R-39: ITEM-RESOLVED. This is the DL-4/R-5 guarantee -- the
        # control-plane UAMI must HOLD Network Contributor on the VNet before
        # the cluster is created -- so what matters is what gets CREATED.
        # Reading the raw list would let `lifecycle.create: false` on this very
        # entry satisfy the guard while the assignment is never made.
        for ra in local.items_kept["identity.roleAssignments"] :
        try(ra.role, "") == "Network Contributor" &&
        (try(ra.scope, "") == "vnet" ||
        can(regex("/virtualNetworks/[^/]+$", try(ra.scope, "")))) &&
        try(ra.assignee, "") == "controlPlaneUami"
      ])
      error_message = "identity.roleAssignments must include an entry with role \"Network Contributor\", scope \"vnet\" and assignee \"controlPlaneUami\" when aks is enabled: AKS cannot create a private cluster in a BYO VNet until its control-plane identity holds that role on the VNet (PRD R-5/DL-4). A non-empty list is not sufficient — the role, the scope and the assignee each have to be right."
    }
  }
}

# ---- egress (optional) -----------------------------------------------------
resource "terraform_data" "v_egress_shape" {
  input = "opencp-iac-tf input.yaml validation: egress_shape"

  lifecycle {
    precondition {
      condition = !local.lifecycle_resolved["egress"].create || (
        can(local.egress.firewallName) &&
        can(local.egress.firewallPublicIp) &&
        can(local.egress.routeTable) &&
        length(try(local.egress.associateSubnets, [])) > 0
      )
      error_message = "creating egress requires firewallName, firewallPublicIp, routeTable, and a non-empty associateSubnets list. A level is CREATED when `enabled: true`, or when `lifecycle.create: true`, which WINS over `enabled` (DL-16)."
    }
  }
}

# ---- aks --------------------------------------------------------------------
resource "terraform_data" "v_aks_shape" {
  input = "opencp-iac-tf input.yaml validation: aks_shape"

  lifecycle {
    precondition {
      condition = !local.lifecycle_resolved["aks"].create || (
        can(local.aks.name) &&
        can(local.aks.dnsPrefix) &&
        can(local.aks.kubernetesVersion) &&
        can(local.aks.nodeSubnet) &&
        can(local.aks.apiServerSubnet) &&
        can(local.aks.podCidr) &&
        can(local.aks.serviceCidr) &&
        can(local.aks.dnsServiceIp) &&
        can(local.aks.nodeVmSize)
      )
      error_message = "creating aks requires name, dnsPrefix, kubernetesVersion, nodeSubnet, apiServerSubnet (\"\" allowed), podCidr, serviceCidr, dnsServiceIp, and nodeVmSize. A level is CREATED when `enabled: true`, or when `lifecycle.create: true`, which WINS over `enabled` (DL-16)."
    }
  }
}

# ---- bastion ------------------------------------------------------------------
resource "terraform_data" "v_bastion_shape" {
  input = "opencp-iac-tf input.yaml validation: bastion_shape"

  lifecycle {
    precondition {
      condition = !local.lifecycle_resolved["bastion"].create || (
        can(local.bastion.name) &&
        can(local.bastion.publicIp) &&
        can(local.bastion.sku)
      )
      error_message = "creating bastion requires name, publicIp, and sku. A level is CREATED when `enabled: true`, or when `lifecycle.create: true`, which WINS over `enabled` (DL-16)."
    }
  }
}

# J-03 (adversarial-review finding 2): converting PRD §8.5's literal
# `sku = "Standard"` / `tunneling_enabled = true` into config passthroughs
# (correct per the I-03 test — both fields exist in schema.cue) inherited a
# validation obligation the literals used to satisfy implicitly. Without
# this, `sku: Basic` + `enableTunneling: true` passes every offline gate and
# fails only at Azure apply time, and any unlisted SKU does the same.
# Mirrors the established enum-guard precedent (backend.type, outboundType).
resource "terraform_data" "v_bastion_sku" {
  input = "opencp-iac-tf input.yaml validation: bastion_sku"

  lifecycle {
    precondition {
      condition     = !local.lifecycle_resolved["bastion"].create || contains(["Standard", "Premium"], try(local.bastion.sku, "Standard"))
      error_message = "bastion.sku must be \"Standard\" or \"Premium\" — Basic and Developer SKUs do not support the native-client tunneling the node-SSH-over-Bastion path depends on (DL-7)."
    }
  }
}

# K-03 (DL-8/NG-4): CA state is restricted to the TWO NON-ENFORCING values.
# Entra accepts three; the enforcing "enabled" is deliberately excluded so
# it is unreachable by configuration.
#
# Corrected after adversarial review: this comment previously argued that
# PRD §8.6's "default" wording made `state` a free passthrough needing only
# an enum of all three values. That reasoning was overruled — CLAUDE.md's
# hard rule states report-only flatly, NG-4 names the lockout risk, and
# policy/access.rego denies an enforced policy outright, so admitting
# "enabled" here only produced a late, contradictory gate failure.
resource "terraform_data" "v_conditional_access_state" {
  input = "opencp-iac-tf input.yaml validation: conditional_access_state"

  lifecycle {
    precondition {
      condition     = !local.lifecycle_resolved["access"].create || try(local.access.conditionalAccess.enabled, false) != true || contains(["enabledForReportingButNotEnforced", "disabled"], coalesce(try(local.access.conditionalAccess.state, null), "enabledForReportingButNotEnforced"))
      error_message = "access.conditionalAccess.state must be \"enabledForReportingButNotEnforced\" or \"disabled\" — the enforcing state \"enabled\" is deliberately unreachable by configuration (DL-8/NG-4: lockout risk; policy/access.rego denies it outright)."
    }
  }
}

# K-03 (DL-8): CA cannot be created without the two ids it targets —
# otherwise the policy would apply to a null group or a null app.
resource "terraform_data" "v_conditional_access_fields" {
  input = "opencp-iac-tf input.yaml validation: conditional_access_fields"

  lifecycle {
    precondition {
      condition     = !local.lifecycle_resolved["access"].create || try(local.access.conditionalAccess.enabled, false) != true || (try(local.access.conditionalAccess.includeGroupObjectId, "") != "" && try(local.access.conditionalAccess.targetAppId, "") != "" && try(local.access.conditionalAccess.policyName, "") != "")
      error_message = "access.conditionalAccess.enabled requires policyName, includeGroupObjectId, and targetAppId."
    }
  }
}

# ---- O-01 round-1 finding 5: two items cannot share an identity ---------------
#
# Item scope identifies an item by its CONTENT, so two byte-identical
# entries are one item written twice -- and the map that gives each item a
# stable address cannot hold both. Without this, HCL raises its own
# `Duplicate object key` against a line of `lifecycle.tf`, naming no config
# file, no key and no remedy. Under the old INDEX keys the same config
# planned, silently creating the resource twice over.
resource "terraform_data" "v_items_unique" {
  input = "opencp-iac-tf input.yaml validation: items_unique"

  lifecycle {
    precondition {
      condition = alltrue([
        for lname, keys in local.item_duplicate_keys : length(keys) == 0
      ])
      error_message = "two or more items in the same list are identical, and item-scope `lifecycle` identifies an item by its CONTENT, so they cannot be told apart: ${jsonencode({ for lname, keys in local.item_duplicate_keys : lname => keys if length(keys) > 0 })}. For subnets the identity is the `name`; for `identity.roleAssignments` it is role|assignee|scope; for `access.aksRbacRoleAssignments` it is role|groupObjectId. Delete the duplicate, or make the entries differ."
    }
  }
}

# ---- O-01 / R-39: the ITEM tier admits TWO of DL-16's four states --------------
#
# `present` and `decommission` only. `retain` and `conflict` are REPORTED by
# `local.item_lifecycle_resolved` and REJECTED here.
#
# WHY RETAIN IS REJECTED RATHER THAN IMPLEMENTED, stated because it is a
# deliberate limit and not an oversight: at LEVEL scope `create: false`
# yields `count = 0`, which PLANS A DESTROY, and an entire path exists so
# that is never silent -- `task retain` (which runs `terraform state rm`),
# the RETAINED RESOURCES section of the report, and the plan-time advisory
# `check "retained_resources_unmanaged"`. Every one of those is
# LEVEL-addressed. An item resolving to retain would therefore be a destroy
# with no surface warning about it, which is the exact defect class this
# repo exists to catch. Failing closed costs an operator one error message;
# the alternative costs them a resource. Item-ADDRESSED retain is the
# item-scope analogue of O-03 and O-07 and belongs to its own row.
#
# CONFLICT is rejected for the same reason it is at level scope (O-02):
# `create` and `delete` both true states two incompatible intents.
resource "terraform_data" "v_item_lifecycle_keys" {
  input = "opencp-iac-tf input.yaml validation: item_lifecycle_keys"

  lifecycle {
    precondition {
      condition = alltrue([
        for lname, keys in local.item_lifecycle_unsupported : length(keys) == 0
      ])
      error_message = "item-scope `lifecycle` admits `create: true` (build it) and `create: false, delete: true` (do not build it) only. These items resolve to RETAIN or CONFLICT, which are supported at LEVEL scope and not at item scope: ${jsonencode({ for lname, keys in local.item_lifecycle_unsupported : lname => keys if length(keys) > 0 })}. RETAIN means \"it exists, stop managing it\" and is made safe by `task retain`, the RETAINED RESOURCES report section and the plan-time advisory -- all of which address LEVELS, so an item retain would be a SILENT DESTROY. Write `delete: true` if you want the item gone, or move the retain to the whole level."
    }
  }
}

# A `deployed` FACT at item scope would be a key `schema.cue` accepts and no
# code reads -- which is precisely what E-1 had to repair for
# `aks.outboundType`, an already-accepted key that `main.tf` ignored.
# Rejected rather than shipped as decoration.
resource "terraform_data" "v_item_lifecycle_deployed" {
  input = "opencp-iac-tf input.yaml validation: item_lifecycle_deployed"

  lifecycle {
    precondition {
      condition = alltrue([
        for lname, keys in local.item_lifecycle_deployed_stated : length(keys) == 0
      ])
      error_message = "`lifecycle.deployed` is a LEVEL-scope fact and nothing reads it at item scope, so accepting it here would ship a key that silently does nothing. Stated on these items: ${jsonencode({ for lname, keys in local.item_lifecycle_deployed_stated : lname => keys if length(keys) > 0 })}. It exists to tell a retained-and-standing LEVEL from one that never existed (E-2); move it to the level's own `lifecycle` block."
    }
  }
}

resource "terraform_data" "v_item_identity_fields" {
  input = "opencp-iac-tf input.yaml validation: item_identity_fields"

  lifecycle {
    precondition {
      # R-53(a). THE ITEM TIER KEYS ON CONTENT, so a missing or null field is a
      # KEY problem, and HCL reports key problems against a line of this repo
      # with no config key and no remedy -- the R-38 opaque class. The keys are
      # built null-safely in `lifecycle.tf` for the sole purpose of letting
      # this sentence be the one the operator hears instead.
      condition = alltrue([
        for lname, keys in local.item_incomplete_keys : length(keys) == 0
      ])
      error_message = "every item in a lifecycle-aware list is identified by its CONTENT, so each field making up that identity has to be present and non-empty. These entries are missing one: ${jsonencode({ for lname, keys in local.item_incomplete_keys : lname => keys if length(keys) > 0 })}. Each is reported as `[index] partial-key`, counting from 0 in the order the entries appear in your file, and the EMPTY SEGMENT of the key is the missing field -- for `network.subnets` the identity is `name` alone, so a blank one reports as `[3] `; for `identity.roleAssignments` it is role|assignee|scope, so `[1] Reader||vnet` has lost its assignee; for `access.aksRbacRoleAssignments` it is role|groupObjectId. Fill the blank field in, or delete the entry."
    }
  }
}

resource "terraform_data" "v_item_create_within_level" {
  input = "opencp-iac-tf input.yaml validation: item_create_within_level"

  lifecycle {
    precondition {
      # R-53(b). OPERATOR DECISION 2026-11-11: REJECT, rather than accept a key
      # that does nothing. An item's `create` decides membership WITHIN a level
      # that is being built; it cannot bring the level itself into existence,
      # because the module's `count` is LEVEL-driven. The decommissioning shape
      # is a DL-16 `conflict` that escaped `item_lifecycle_unsupported`'s level
      # gate.
      condition = alltrue([
        for lname, keys in local.item_create_true_under_unbuilt_level : length(keys) == 0
      ])
      error_message = "an item's `lifecycle.create: true` cannot build a level that is not being built -- the module's `count` is driven by the LEVEL, so the item would be accepted and do nothing. These items state `create: true` inside a level resolving `create: false`: ${jsonencode({ for lname, keys in local.item_create_true_under_unbuilt_level : lname => keys if length(keys) > 0 })}. Switch the level on (`enabled: true`, or `lifecycle.create: true` at LEVEL scope, which wins over `enabled` -- DL-16), or drop the item's `create: true`. If the level is being DECOMMISSIONED (`create: false, delete: true`) this is a conflict, not an oversight: the level is on its way out and the item cannot opt back in."
    }
  }
}

# ---- access -------------------------------------------------------------------
resource "terraform_data" "v_access_shape" {
  input = "opencp-iac-tf input.yaml validation: access_shape"

  lifecycle {
    precondition {
      # O-01/R-39: ITEM-RESOLVED (see the identity notes above). The explicit
      # null-normalisation that stood here now lives in
      # `local._lifecycle_item_lists`, which feeds this list.
      condition     = !local.lifecycle_resolved["access"].create || length(local.items_kept["access.aksRbacRoleAssignments"]) > 0
      error_message = "creating access requires a non-empty aksRbacRoleAssignments list. A level is CREATED when `enabled: true`, or when `lifecycle.create: true`, which WINS over `enabled` (DL-16)."
    }
  }
}

# ---- dnsResolver (optional) ------------------------------------------------------
resource "terraform_data" "v_dns_resolver_shape" {
  input = "opencp-iac-tf input.yaml validation: dns_resolver_shape"

  lifecycle {
    precondition {
      condition = !local.lifecycle_resolved["remote_dns"].create || (
        can(local.dns_resolver.name) &&
        can(local.dns_resolver.inboundEndpointName) &&
        can(local.dns_resolver.inboundSubnet)
      )
      error_message = "creating dnsResolver requires name, inboundEndpointName, and inboundSubnet. A level is CREATED when `enabled: true`, or when `lifecycle.create: true`, which WINS over `enabled` (DL-16)."
    }
  }
}

# =========================================================================
# B-04 — CIDR validation (PRD §9). Ranges computed in locals.tf's
# "CIDR arithmetic helpers" block. Every check below is gated on the
# relevant level's `enabled` so a disabled/minimal config never trips it.
# =========================================================================

# ---- parse validity -----------------------------------------------------
resource "terraform_data" "v_cidr_parse" {
  input = "opencp-iac-tf input.yaml validation: cidr_parse"

  lifecycle {
    precondition {
      condition = (
        (!local.lifecycle_resolved["network"].create || (
          alltrue([for r in local.cidr_vnet_ranges : r.valid]) &&
          alltrue([for r in local.cidr_subnet_ranges : r.valid])
        )) &&
        (!local.lifecycle_resolved["aks"].create || (
          local.cidr_pod_range.valid &&
          local.cidr_service_range.valid &&
          local.cidr_dns_service_ip_valid
        ))
      )
      error_message = "One or more CIDRs failed to parse as valid IPv4: check network.vnet.addressPrefixes, network.subnets[].addressPrefix, aks.podCidr, aks.serviceCidr, and aks.dnsServiceIp."
    }
  }
}

# ---- every subnet fits entirely inside a vnet address prefix ------------
resource "terraform_data" "v_subnets_within_vnet" {
  input = "opencp-iac-tf input.yaml validation: subnets_within_vnet"

  lifecycle {
    precondition {
      condition = !local.lifecycle_resolved["network"].create || alltrue([
        for s in local.cidr_subnet_ranges : !s.valid || anytrue([
          for v in local.cidr_vnet_ranges : v.valid && s.start >= v.start && s.end <= v.end
        ])
      ])
      error_message = "Every network.subnets[].addressPrefix must fit entirely inside one of network.vnet.addressPrefixes."
    }
  }
}

# ---- no two subnets overlap (pairwise) -----------------------------------
resource "terraform_data" "v_subnets_no_overlap" {
  input = "opencp-iac-tf input.yaml validation: subnets_no_overlap"

  lifecycle {
    precondition {
      condition = !local.lifecycle_resolved["network"].create || alltrue(flatten([
        for i, a in local.cidr_subnet_ranges : [
          for j, b in local.cidr_subnet_ranges : (
            i >= j || !a.valid || !b.valid || a.end < b.start || b.end < a.start
          )
        ]
      ]))
      error_message = "network.subnets[] must not overlap each other."
    }
  }
}

# ---- podCidr and serviceCidr must not overlap each other ----------------
resource "terraform_data" "v_podcidr_servicecidr_no_overlap" {
  input = "opencp-iac-tf input.yaml validation: podcidr_servicecidr_no_overlap"

  lifecycle {
    precondition {
      condition = !local.lifecycle_resolved["aks"].create || !local.cidr_pod_range.valid || !local.cidr_service_range.valid || (
        local.cidr_pod_range.end < local.cidr_service_range.start || local.cidr_service_range.end < local.cidr_pod_range.start
      )
      error_message = "aks.podCidr and aks.serviceCidr must not overlap each other."
    }
  }
}

# ---- podCidr must not overlap any vnet address prefix --------------------
resource "terraform_data" "v_podcidr_vnet_no_overlap" {
  input = "opencp-iac-tf input.yaml validation: podcidr_vnet_no_overlap"

  lifecycle {
    precondition {
      condition = !(local.lifecycle_resolved["aks"].create && local.lifecycle_resolved["network"].create) || !local.cidr_pod_range.valid || alltrue([
        for v in local.cidr_vnet_ranges : !v.valid || local.cidr_pod_range.end < v.start || v.end < local.cidr_pod_range.start
      ])
      error_message = "aks.podCidr must not overlap any network.vnet.addressPrefixes entry."
    }
  }
}

# ---- serviceCidr must not overlap any vnet address prefix ----------------
resource "terraform_data" "v_servicecidr_vnet_no_overlap" {
  input = "opencp-iac-tf input.yaml validation: servicecidr_vnet_no_overlap"

  lifecycle {
    precondition {
      condition = !(local.lifecycle_resolved["aks"].create && local.lifecycle_resolved["network"].create) || !local.cidr_service_range.valid || alltrue([
        for v in local.cidr_vnet_ranges : !v.valid || local.cidr_service_range.end < v.start || v.end < local.cidr_service_range.start
      ])
      error_message = "aks.serviceCidr must not overlap any network.vnet.addressPrefixes entry."
    }
  }
}

# ---- dnsServiceIp must lie inside serviceCidr -----------------------------
resource "terraform_data" "v_dns_service_ip_in_servicecidr" {
  input = "opencp-iac-tf input.yaml validation: dns_service_ip_in_servicecidr"

  lifecycle {
    precondition {
      condition = !local.lifecycle_resolved["aks"].create || !local.cidr_service_range.valid || !local.cidr_dns_service_ip_valid || (
        local.cidr_dns_service_ip_int >= local.cidr_service_range.start && local.cidr_dns_service_ip_int <= local.cidr_service_range.end
      )
      error_message = "aks.dnsServiceIp must lie inside aks.serviceCidr."
    }
  }
}

# =========================================================================
# B-05 — reserved subnet names (DL-1). Azure requires these two names
# verbatim; a rename shows up here as "the reserved name is missing from
# network.subnets", which also naturally catches the rename case.
# =========================================================================
resource "terraform_data" "v_egress_firewall_subnet" {
  input = "opencp-iac-tf input.yaml validation: egress_firewall_subnet"

  lifecycle {
    precondition {
      # O-01 round-1 finding 1: the RESOLVED set, not the authored one. A
      # reserved subnet lifecycled away is NOT there, and this guard exists to
      # say so -- reading the raw list let the plan build the level against a
      # null subnet id.
      condition     = !local.lifecycle_resolved["egress"].create || contains(local.subnet_names_kept, "AzureFirewallSubnet")
      error_message = "creating egress requires a subnet named exactly \"AzureFirewallSubnet\" in network.subnets — this reserved name must not be renamed (DL-1)."
    }
  }
}

resource "terraform_data" "v_bastion_subnet" {
  input = "opencp-iac-tf input.yaml validation: bastion_subnet"

  lifecycle {
    precondition {
      # O-01 round-1 finding 1: the RESOLVED set, not the authored one. A
      # reserved subnet lifecycled away is NOT there, and this guard exists to
      # say so -- reading the raw list let the plan build the level against a
      # null subnet id.
      condition     = !local.lifecycle_resolved["bastion"].create || contains(local.subnet_names_kept, "AzureBastionSubnet")
      error_message = "creating bastion requires a subnet named exactly \"AzureBastionSubnet\" in network.subnets — this reserved name must not be renamed (DL-1)."
    }
  }
}

# =========================================================================
# B-06 — cross-references + cross-level enablement + outbound coherence
# (PRD §9, DL-4/DL-5/DL-6).
# =========================================================================

# ---- cross-references: aks.nodeSubnet / apiServerSubnet must exist -------
resource "terraform_data" "v_aks_node_subnet_exists" {
  input = "opencp-iac-tf input.yaml validation: aks_node_subnet_exists"

  lifecycle {
    precondition {
      condition     = !local.lifecycle_resolved["aks"].create || contains(keys(local.subnet_cidrs), try(local.aks.nodeSubnet, ""))
      error_message = "aks.nodeSubnet must reference an existing entry in network.subnets."
    }
  }
}

resource "terraform_data" "v_aks_apiserver_subnet_exists" {
  input = "opencp-iac-tf input.yaml validation: aks_apiserver_subnet_exists"

  lifecycle {
    precondition {
      # apiServerSubnet: "" deliberately disables VNet Integration (PRD §9) —
      # only a non-empty value is required to reference a real subnet.
      condition     = !local.lifecycle_resolved["aks"].create || try(local.aks.apiServerSubnet, "") == "" || contains(keys(local.subnet_cidrs), local.aks.apiServerSubnet)
      error_message = "aks.apiServerSubnet, when not \"\", must reference an existing entry in network.subnets."
    }
  }
}

# ---- cross-level enablement -----------------------------------------------
resource "terraform_data" "v_aks_uami_requires_identity" {
  input = "opencp-iac-tf input.yaml validation: aks_uami_requires_identity"

  lifecycle {
    precondition {
      # R-24 (Epic-A-I-fixes): this guard is logically SUBSUMED by the DL-16
      # `_lifecycle_absent_requirements` gate, which carries the
      # aks -> network+identity edge in `_lifecycle_requires` — whenever identity
      # is not created and aks is, that broader rule already fires regardless of
      # useUserAssignedIdentity. (R-43 deleted the hand-written clause this
      # paragraph cited as "the precondition below"; the gate it duplicated
      # carries the same edge, so the subsumption argument is unchanged. The
      # `.enabled` wording was stale from O-03 independently of R-43.) There is no reachable
      # state where this narrower rule fires alone, so it cannot be given an
      # isolated negative-fixture test independent of the broader one; treat
      # this as defense-in-depth (a clearer, more specific error message for
      # this exact misconfiguration), not an independently-testable rule. Not
      # removing it — the specific error message is worth keeping — but not
      # chasing fixture coverage for it either.
      condition     = !(local.lifecycle_resolved["aks"].create && try(local.aks.useUserAssignedIdentity, false)) || local.lifecycle_resolved["identity"].create
      error_message = "aks.useUserAssignedIdentity requires identity to be CREATED (DL-4)."
    }
  }
}

# ---- THE FIVE HAND-WRITTEN CROSS-LEVEL CLAUSES WERE DELETED HERE (R-43) ----
#
# They encoded identity->network, aks->network+identity, access->aks,
# bastion->network and egress->network by hand, duplicating the SAME edges
# that `_lifecycle_requires` above already carries and that the
# `_lifecycle_absent_requirements` precondition below already enforces.
#
# WHY DELETED RATHER THAN KEPT AS DEFENCE-IN-DEPTH. Two representations of
# one rule set, with nothing mechanical tying them, is the hazard the header
# comment above `_lifecycle_requires` already records as HAVING HAPPENED --
# the first version of that map silently omitted identity->network. Keeping
# both also made each edge UNFALSIFIABLE: deleting an edge from the table
# left the whole suite green, because the hand-written clause for the same
# edge still fired on the same fixture. Measured, do not re-derive from this
# comment: ~/.claude-bg/r43_red1.log (edge deleted from the table, suite
# stays green) and ~/.claude-bg/r43_edges3.log (per edge, which side catches
# which fixture).
#
# NOT deleted, and why:
#   * the aks.useUserAssignedIdentity clause ABOVE -- R-24 recorded it as
#     subsumed and deliberately unisolatable, kept for its error message.
#   * the remote_dns clause BELOW -- it also asserts dnsResolver.inboundSubnet
#     EXISTS, which the table cannot express, and r43_edges3 measured it as
#     the only side catching its own fixtures.
#   * `_lifecycle_requires` itself -- `_lifecycle_orphaned_dependents` reads
#     the same table, so it is load-bearing independently of this gate.
#
# KNOWN GAP, recorded rather than papered over: no fixture violates
# remote_dns->network as a PURE dependency (both its fixtures violate the
# inboundSubnet rule instead), so that edge is unproven in the
# ABSENT-REQUIREMENT direction only. It IS pinned in the ORPHAN direction, by
# `decommissioning_network_under_a_live_remote_dns_is_rejected` via
# `_lifecycle_orphaned_dependents` -- measured, ~/.claude-bg/r43_whichrun1.log.

resource "terraform_data" "v_dns_resolver_requires_network" {
  input = "opencp-iac-tf input.yaml validation: dns_resolver_requires_network"

  lifecycle {
    precondition {
      condition = !local.lifecycle_resolved["remote_dns"].create || (
        local.lifecycle_resolved["network"].create &&
        contains(keys(local.subnet_cidrs), try(local.dns_resolver.inboundSubnet, ""))
      )
      error_message = "creating dnsResolver requires network to be created and dnsResolver.inboundSubnet to reference an existing network.subnets entry (DL-9)."
    }
  }
}

# ---- R-32: DL-9 inbound-subnet FITNESS, not just existence ---------------
#
# An amendment to B-05/B-06 rather than a reopening: B-06 above proves the
# named subnet EXISTS, and nothing proved it was the RIGHT one. Two distinct
# failure modes, deliberately split into two preconditions so each fixture
# exercises exactly one axis (R-27/R-28: a shared `expect_failures` target is
# satisfied by ANY precondition firing, so an aggregate check would let one
# axis pass via the other's guard).
#
# Why this is NOT a copy of B-05. `AzureFirewallSubnet`/`AzureBastionSubnet`
# are Azure-MANDATED literal names — Azure rejects anything else, so B-05
# merely moves that failure to plan. `...-resolver-inbound` is a PROJECT
# convention: PRD §9's reserved-name list (PRD.md:235) does not include it,
# and DL-9 (PRD.md:280) says the reserved inbound subnet "already exists",
# so it may be pre-existing and named by someone else. Azure's REAL
# requirement is the delegation, which is what the first check enforces.

# (1) The delegation — Azure's actual constraint. Skipped when the subnet is
# absent, because B-06 above already reports that and a second error on the
# same input would only muddy the message.
resource "terraform_data" "v_dns_inbound_subnet_delegated" {
  input = "opencp-iac-tf input.yaml validation: dns_inbound_subnet_delegated"

  lifecycle {
    precondition {
      condition = !local.lifecycle_resolved["remote_dns"].create || (
        !contains(keys(local.subnet_delegations), try(local.dns_resolver.inboundSubnet, "")) ||
        try(local.subnet_delegations[local.dns_resolver.inboundSubnet], null) == "Microsoft.Network/dnsResolvers"
      )
      error_message = "dnsResolver.inboundSubnet must name a subnet delegated to \"Microsoft.Network/dnsResolvers\" — Azure requires the DNS Private Resolver inbound endpoint's subnet to carry that delegation, and would reject this at APPLY (R-32, DL-9)."
    }
  }
}

# (2) The reserved OUTBOUND subnet — the only genuinely SILENT mistake here.
# That subnet exists AND is delegated to Microsoft.Network/dnsResolvers, so
# B-06 and check (1) both pass and real Azure ACCEPTS it; the inbound
# endpoint then lands in the subnet PRD §8.7 reserves for the outbound
# endpoint, which is out of scope only FOR NOW. Phrased as a NEGATIVE
# (reject the known-wrong name) rather than requiring the known-right one,
# so it imposes no naming scheme on an operator whose inbound subnet
# pre-dates this project.
resource "terraform_data" "v_dns_inbound_subnet_not_reserved" {
  input = "opencp-iac-tf input.yaml validation: dns_inbound_subnet_not_reserved"

  lifecycle {
    precondition {
      condition     = !local.lifecycle_resolved["remote_dns"].create || !endswith(try(local.dns_resolver.inboundSubnet, ""), "-resolver-outbound")
      error_message = "dnsResolver.inboundSubnet must not name the reserved outbound subnet — PRD §8.7 builds ONLY the inbound endpoint, and that subnet is reserved for an outbound endpoint that is out of scope. Azure would accept this silently (R-32, DL-9)."
    }
  }
}

# ---- egress / outbound-type coherence (E-1) -------------------------------
# THE SIX-CASE MATRIX, AS TWO REJECTIONS. `outbound_type` is derived from
# `local.egress_present`; an AUTHORED `aks.outboundType` is a CROSS-CHECK
# against that derivation, never an override. Agreement and silence both
# plan clean, so these two preconditions are the whole matrix:
#   firewall will exist  + userDefinedRouting -> accept (agreement)
#   firewall will exist  + loadBalancer       -> REJECT  (second block)
#   firewall will exist  + nothing authored   -> derive userDefinedRouting
#   no firewall          + loadBalancer       -> accept (agreement)
#   no firewall          + nothing authored   -> derive loadBalancer
#   no firewall          + userDefinedRouting -> REJECT  (first block)
# Both are gated on the cluster being CREATED: `outbound_type` is a
# create-time property of a cluster, so with no cluster there is nothing to
# get wrong, and rejecting anyway would break every config that turns aks
# off while leaving an egress stanza in place.
#
# BOTH READ `local.outbound_type_conflict` RATHER THAN RE-DERIVING THE
# COMPARISON, and that local reads `local.egress_present` -- the same
# predicate locals.tf derives `outbound_type` from. These arms tested
# `lifecycle_resolved["egress"].create` for one round, which FALSELY
# REJECTED a retained-and-still-standing egress, the one case where UDR is
# the only correct value. Then they read `egress_present` directly, which
# was equivalent but left the conflict local declared and unused -- `tflint`
# rejected that and `tests/test_validate.sh` failed on it. The complaint was
# right for a better reason than the one it gave: "does the authored value
# contradict the config" is ONE question, and this file's history is a list
# of what happens when one question is answered in two places. Each arm now
# adds only WHICH direction it is, and the enumerator scores the same local
# the plan acts on.
#
# (Two adjacent paragraphs stood here, the older one describing the
# `egress_present` form the newer one had just replaced. Round-1 finding 6.)
resource "terraform_data" "v_outbound_udr_requires_firewall" {
  input = "opencp-iac-tf input.yaml validation: outbound_udr_requires_firewall"

  lifecycle {
    precondition {
      condition     = !local.lifecycle_resolved["aks"].create || !local.outbound_type_conflict || local.outbound_type_authored != "userDefinedRouting"
      error_message = "aks.outboundType: userDefinedRouting requires the egress firewall to EXIST after this apply (DL-6) — either it is being created, or it is RETAINED and still standing (`egress.enabled: true` with `lifecycle: {create: false, delete: false, deployed: true}`). There will be no firewall to route through, so either leave outboundType unset and let it derive, write loadBalancer, or state the firewall's existence with `egress.lifecycle.deployed: true`."
    }
  }
}

# THE OTHER HALF, ADDED AT E-1 -- AND IT IS THE DANGEROUS ONE. Before E-1
# this combination planned CLEAN: the authored value was never read in this
# direction, so `egress.enabled: true` plus `aks.outboundType: loadBalancer`
# built the firewall, associated a 0.0.0.0/0 route table to the node
# subnets, and created a cluster that does not route through it. Nothing
# failed, and `outbound_type` is create-time, so the cluster stayed broken
# until REPLACED. `tests/data/egress-enabled.yaml` carried exactly that
# contradiction as a PASSING fixture until this guard was written.
resource "terraform_data" "v_outbound_lb_contradicts_firewall" {
  input = "opencp-iac-tf input.yaml validation: outbound_lb_contradicts_firewall"

  lifecycle {
    precondition {
      condition     = !local.lifecycle_resolved["aks"].create || !local.outbound_type_conflict || local.outbound_type_authored != "loadBalancer"
      error_message = "aks.outboundType: loadBalancer contradicts an egress firewall that WILL exist after this apply (DL-6, E-1) — `egress` associates a 0.0.0.0/0 route table to the node subnets, so a cluster created with loadBalancer has no working outbound path. Either let outboundType derive (omit it), write userDefinedRouting, or stop creating/retaining egress. outboundType is create-time: fixing it later REPLACES the cluster."
    }
  }
}

# THE ENUM. Azure names four outbound types; this stack maps two. An
# unknown value must fail HERE rather than at apply time, and `cue vet`
# rejects it too -- but the test suite feeds yaml straight to terraform and
# never runs cue, so the guard has to exist in both places. Same enum-guard
# precedent as backend.type and bastion.sku.
resource "terraform_data" "v_outbound_type_value" {
  input = "opencp-iac-tf input.yaml validation: outbound_type_value"

  lifecycle {
    precondition {
      condition     = local.outbound_type_authored == null || contains(["loadBalancer", "userDefinedRouting"], local.outbound_type_authored)
      error_message = "aks.outboundType must be \"loadBalancer\" or \"userDefinedRouting\" — this stack maps those two (DL-6); Azure's managedNATGateway and userAssignedNATGateway are not implemented here. Omit the key to let it derive from the egress intent."
    }
  }
}

# =========================================================================
# B-08 — sshPublicKeyPath readable + backend.type sanity. var.input_file's
# own exists/readable check lives on the variable itself (variables.tf).
# =========================================================================
resource "terraform_data" "v_ssh_public_key_path" {
  input = "opencp-iac-tf input.yaml validation: ssh_public_key_path"

  lifecycle {
    precondition {
      condition     = try(local.config.sshPublicKeyPath, "") != "" && try(fileexists(pathexpand(local.config.sshPublicKeyPath)), false)
      error_message = "config.sshPublicKeyPath (\"${try(local.config.sshPublicKeyPath, "")}\") does not exist or is not readable — generate the keypair out-of-band first (PRD §16, DL-7)."
    }
  }
}

resource "terraform_data" "v_backend_type" {
  input = "opencp-iac-tf input.yaml validation: backend_type"

  lifecycle {
    precondition {
      condition     = contains(["azurerm", "local"], try(local.backend_cfg.type, ""))
      error_message = "backend.type must be \"azurerm\" or \"local\" (DL-T2) — got \"${try(local.backend_cfg.type, "")}\"."
    }
  }
}

# ---- O-02: DL-16 lifecycle gates ---------------------------------------
# CONFLICT. `create` and `delete` both true is not a state an operator can
# have meant -- build it and destroy it in the same apply. O-01 resolves it
# to `intent = "conflict"` and REPORTS it; this is what rejects it.
# STRUCTURALLY over every level (a comprehension across the whole map), so a
# level added to `lifecycle.tf` is covered by construction. The TEST coverage
# is weaker than that reads, and the gap is stated rather than implied:
# excluding a SINGLE level (e.g. `&& name != "remote_dns"`) leaves the suite
# green, because no fixture resolves remote_dns to conflict and the
# network-conflict fixtures conflict on other levels too. What IS proven is
# that the gate cannot be narrowed TO one level -- see
# run "a_conflict_on_a_level_nothing_depends_on_is_rejected".
resource "terraform_data" "v_lifecycle_conflict" {
  input = "opencp-iac-tf input.yaml validation: lifecycle_conflict"

  lifecycle {
    precondition {
      condition     = length(local._lifecycle_conflicts) == 0
      error_message = "lifecycle conflict (DL-16): ${join(", ", local._lifecycle_conflicts)} set BOTH create:true and delete:true, which would build and destroy the same level in one apply. Pick one — create:true/delete:false to keep it, create:false/delete:true to decommission it, or create:false/delete:false to retain it untouched."
    }
  }
}

# DECOMMISSION-DEPENDENTS. Destroying a level while a level that depends on
# it is still present leaves the dependent broken. RETAIN is deliberately
# ALLOWED: it leaves the resource in Azure, so the dependency still holds.
# O-03/R-40: a level being CREATED needs every level it depends on to be
# created too. For most edges that is a GRAPH fact -- main.tf reads the
# required level's module outputs, and a level with count 0 yields null.
# NOT SO FOR `aks -> egress`: main.tf contains NO `module.egress`
# reference (derived -- egress appears only in outputs.tf), so retaining
# egress under a live aks produces no null attribute. That edge is kept
# for the DL-6 reason instead: `outboundType` is derived from egress and
# is a CREATE-TIME attribute, so a cluster routing through a firewall
# that is no longer managed is still wrong -- just wrong for a different
# reason than the others. An earlier version of this comment and of the
# error message below asserted the module-output rationale for all eight
# edges, which was false for this one. Retain and
# decommission both give `count = 0`, hence a null output.
resource "terraform_data" "v_lifecycle_absent_requirement" {
  input = "opencp-iac-tf input.yaml validation: lifecycle_absent_requirement"

  lifecycle {
    precondition {
      condition     = length(local._lifecycle_absent_requirements) == 0
      error_message = "lifecycle: a level being created depends on one that will not be created (DL-16): ${join("; ", local._lifecycle_absent_requirements)}. Terraform reads the required level's module outputs, and a level that is not created has count 0 -- the dependent would be planned with null attributes. Retain or decommission the dependent as well, or set the required level back to create:true. Per-edge rationale, preserved from the clauses R-43 deleted: identity requires network because its Network Contributor assignment must scope to a real VNet (DL-4); aks requires both network and identity (DL-4/DL-5)."
    }
  }
}

# The dependency map may only name levels the resolver actually resolves.
# Without this, a typo deletes an edge instead of erroring.
resource "terraform_data" "v_lifecycle_unknown_levels" {
  input = "opencp-iac-tf input.yaml validation: lifecycle_unknown_levels"

  lifecycle {
    precondition {
      condition     = length(local._lifecycle_unknown_levels) == 0
      error_message = "internal: _lifecycle_requires names level(s) that lifecycle.tf does not resolve: ${join(", ", local._lifecycle_unknown_levels)}. A misspelled key silently deletes a dependency edge rather than failing, so this is a hard error."
    }
  }
}

resource "terraform_data" "v_lifecycle_orphaned_dependent" {
  input = "opencp-iac-tf input.yaml validation: lifecycle_orphaned_dependent"

  lifecycle {
    precondition {
      condition     = length(local._lifecycle_orphaned_dependents) == 0
      error_message = "lifecycle decommission would orphan a dependent (DL-16): ${join("; ", local._lifecycle_orphaned_dependents)}. Decommission the dependent in the same apply, or use retain (create:false, delete:false) to stop managing the required level without destroying it. If a listed dependent was NEVER DEPLOYED, `enabled: false` still counts as RETAIN (PRD AC-3) and so still blocks this — set `lifecycle: {create: false, delete: true}` on it to say it is genuinely gone."
    }
  }
}

# =============================================================================
# THE AGGREGATOR (R-41). Every rule above is its own resource, because
# `expect_failures` names a checkable OBJECT and never a condition: while all
# of them hung off this one resource, a negative run asserted only "something
# in there rejected this input", and O-02 twice had a run pass on a rule it was
# not written for.
#
# This resource is KEPT, with no condition of its own, for two reasons:
#   * every module block in main.tf depends on `terraform_data.validation`,
#     and the ordering contract its own header block documents does not
#     change -- `tests/test_r41_split.sh` asserts that edge module by module;
#   * `depends_on` here makes every rule object a dependency of that contract,
#     so each one is evaluated -- and, on failure, aborts the plan -- before a
#     module is planned. A rule missing from this list is a rule that no longer
#     gates anything; `tests/test_r41_split.sh` asserts the list is complete
#     against the resources actually declared in this file.
# =============================================================================
resource "terraform_data" "validation" {
  input = "opencp-iac-tf input.yaml validation"

  depends_on = [
    terraform_data.v_config_required,
    terraform_data.v_network_shape,
    terraform_data.v_identity_shape,
    terraform_data.v_identity_network_contributor_grant,
    terraform_data.v_egress_shape,
    terraform_data.v_aks_shape,
    terraform_data.v_bastion_shape,
    terraform_data.v_bastion_sku,
    terraform_data.v_conditional_access_state,
    terraform_data.v_conditional_access_fields,
    terraform_data.v_items_unique,
    terraform_data.v_item_lifecycle_keys,
    terraform_data.v_item_lifecycle_deployed,
    terraform_data.v_item_identity_fields,
    terraform_data.v_item_create_within_level,
    terraform_data.v_access_shape,
    terraform_data.v_dns_resolver_shape,
    terraform_data.v_cidr_parse,
    terraform_data.v_subnets_within_vnet,
    terraform_data.v_subnets_no_overlap,
    terraform_data.v_podcidr_servicecidr_no_overlap,
    terraform_data.v_podcidr_vnet_no_overlap,
    terraform_data.v_servicecidr_vnet_no_overlap,
    terraform_data.v_dns_service_ip_in_servicecidr,
    terraform_data.v_egress_firewall_subnet,
    terraform_data.v_bastion_subnet,
    terraform_data.v_aks_node_subnet_exists,
    terraform_data.v_aks_apiserver_subnet_exists,
    terraform_data.v_aks_uami_requires_identity,
    terraform_data.v_dns_resolver_requires_network,
    terraform_data.v_dns_inbound_subnet_delegated,
    terraform_data.v_dns_inbound_subnet_not_reserved,
    terraform_data.v_outbound_udr_requires_firewall,
    terraform_data.v_outbound_lb_contradicts_firewall,
    terraform_data.v_outbound_type_value,
    terraform_data.v_ssh_public_key_path,
    terraform_data.v_backend_type,
    terraform_data.v_lifecycle_conflict,
    terraform_data.v_lifecycle_absent_requirement,
    terraform_data.v_lifecycle_unknown_levels,
    terraform_data.v_lifecycle_orphaned_dependent,
  ]
}

# =============================================================================
# B-07 — advisory `check {}` blocks (DL-T3). These NEVER fail a plan/apply —
# a failed `assert` here surfaces as a warning diagnostic only. Nothing
# security- or correctness-critical may ever rely on a check block; those
# stay in the `precondition` gates above.
# =============================================================================
check "aks_apiserver_subnet_size" {
  assert {
    # /28 is Azure's hard MINIMUM for API Server VNet Integration — warn (not
    # block) when the configured subnet sits at or below that floor, since it
    # leaves no headroom to grow.
    condition = !local.lifecycle_resolved["aks"].create || local.aks_apiserver_subnet_prefix_len == null || local.aks_apiserver_subnet_prefix_len < 28
    # R-04 (Epic-A-I-fixes) discovery: error_message is evaluated regardless
    # of whether the assert condition passes or fails, so `try(...)` alone
    # does NOT protect against a null value reaching the "/${...}" template —
    # null-in-a-template is a hard evaluation error, not a caught exception.
    # This only ever surfaced once a fixture left apiServerSubnet pointing at
    # a nonexistent subnet (prefix_len = null); every prior fixture happened
    # to leave it resolvable. Explicit null-to-string coalesce fixes it.
    error_message = "aks.apiServerSubnet (${try(local.aks.apiServerSubnet, "")}, /${local.aks_apiserver_subnet_prefix_len != null ? tostring(local.aks_apiserver_subnet_prefix_len) : "?"}) is at or below Azure's hard minimum (/28) for API Server VNet Integration — consider a larger prefix (e.g. /27) if address space allows."
  }
}

check "aks_kubernetes_version_currency" {
  assert {
    # aks_latest_known_minor (locals.tf) is a manually-bumped baseline, not
    # live data — warn when the configured version looks 2+ minors behind it.
    condition     = !local.lifecycle_resolved["aks"].create || local.aks_configured_minor == null || (local.aks_latest_known_minor - local.aks_configured_minor) < 2
    error_message = "aks.kubernetesVersion (${try(local.aks.kubernetesVersion, "?")}) looks ${try(local.aks_latest_known_minor - local.aks_configured_minor, "?")} minor version(s) behind this config's last-known-current AKS minor (1.${local.aks_latest_known_minor}.x) — verify it isn't nearing EOL before applying."
  }
}

check "aks_oms_agent_requires_workspace" {
  assert {
    # I-09 adversarial-review finding: oms_agent.log_analytics_workspace_id
    # is REQUIRED by azurerm, but no resource in this mapping creates one
    # (PRD §16, same structural gap PRD only calls out for
    # azureMonitorMetrics) — modules/aks silently omits oms_agent when this
    # is unset (soft-disable, same as apiServerSubnet: ""), which would
    # otherwise be a completely silent no-op. This advisory surfaces it.
    condition     = !local.lifecycle_resolved["aks"].create || !try(local.aks.addons.monitoring, false) || try(local.aks.addons.logAnalyticsWorkspaceId, "") != ""
    error_message = "addons.monitoring is enabled but addons.logAnalyticsWorkspaceId is not set — oms_agent will be silently omitted from the cluster (PRD §16: reference an existing Log Analytics workspace, or provision one; not created by this mapping)."
  }
}

check "egress_retained_without_prior_deployment" {
  assert {
    # DOES ANYONE KNOW WHETHER THE FIREWALL IS ACTUALLY THERE? Nothing in
    # `input.yaml` records what is running in Azure, so when egress resolves to
    # RETAIN the code cannot tell "it is standing, stop managing it" from "it
    # never existed". `local.egress_present` has to pick one, and picking wrong
    # rewrites a CREATE-TIME attribute — see the O-03 row and E-1/E-2 in
    # `reviewer-agent-first-synthesis-items-tracker.md`, which close the question
    # by ASKING the operator instead of inferring.
    #
    # ROUND-7b F3 — THIS FIRED ON EXACTLY THE WRONG ROWS. It used to repeat
    # `intent == "retain" && source == "level"`, making it a THIRD hand-written
    # copy of a predicate whose own stated lesson was "one local". Measured over
    # 240 enumerated configs it fired 40/40 on rows that were already CORRECT
    # and 0/18 on rows that were WRONG. An advisory anti-correlated with risk is
    # worse than no advisory: it teaches the reader to ignore it.
    #
    # WHERE IT FIRES NOW, and the residue, stated rather than implied. Firing on
    # EVERY retain was tried first and is WRONG in the other direction: plain
    # `enabled: false` resolves to retain, so it fired on nearly every ordinary
    # config and broke 10 suites. An advisory that fires always is ignored just
    # as fast as one that never fires.
    # KEYED ON THE KEY'S PRESENCE, not on `try(..., null) == null` (round-8 F6).
    # A null-bodied `lifecycle:` is textually present but `try()` returns null for
    # it, so the block-was-written reading went silent on a spelling the residue
    # sentence did not name — the exact failure shape ("wrong on a spelling the
    # previous round had not tried") that cost four rounds. `keys()` sees it.
    # It fires on a retained egress that carries an EXPLICIT `lifecycle` block —
    # the deliberate "stop managing this" act, where a standing firewall is
    # actually plausible. Keyed on the BLOCK's presence, not on `source`, so it
    # also catches `lifecycle: {delete: false}` and both-keys-null, the spellings
    # round-7a F1 measured `source` missing.
    # RESIDUE, measured against round-7b's 240-row enumeration: of its 18
    # silently-wrong rows this covered the explicit-block ones and stayed SILENT
    # on the plain-sugar (`enabled: false`, no block) and defaults-driven
    # retains. PAST TENSE SINCE R-52, which closed the second half: a retain
    # reached through the sugar now enters this check's scope as soon as a
    # `deployed` fact reaches the level, whatever tier stated it, because the
    # scope term below is the UNION local rather than the explicit-block list.
    # WHAT IS STILL RESIDUE: the plain-sugar retain that states NOTHING. That
    # one stays silent deliberately -- see the closing paragraph below -- so
    # this is a further partial close, not a closure.
    # It deliberately does NOT reuse `local.egress_present`: that local answers
    # "will a firewall exist", this check asks "is that answer knowable". Two
    # different questions, one definition each.
    # RE-POINTED AT THE SHARED LOCAL (O-07). This clause used to re-derive
    # `intent == "retain" && contains(keys(local.egress), "lifecycle")` by hand,
    # which is EXACTLY what `local.retained_levels_explicit` now computes for
    # every level. The round-7b note above records that a hand-written copy of
    # this predicate fired on precisely the wrong rows; keeping a third copy
    # while a shared local existed would have re-armed that. Behaviour is
    # unchanged -- the two forms are the same predicate -- and the O-07 review
    # caught the comment on the sibling check asserting this refactor had
    # happened when it had not.
    # E-2 ADDS AN ESCAPE HATCH: a LEVEL-tier `deployed` statement silences the
    # advisory, because the question is "is the answer knowable" and once the
    # operator states the fact about this level it is. (E-2 left the
    # explicit-block SCOPING in place; R-52 replaced it -- see below.)
    #
    # WIDENING WAS TRIED FIRST AND MEASURED WRONG, recorded because the note
    # above invites exactly that mistake. Dropping the explicit-block term so
    # this fired on EVERY unstated retain made it fire on `tests/data/valid.yaml`
    # -- the ordinary config -- because plain `enabled: false` resolves to
    # retain. That is the "fires on nearly every config and is ignored as fast
    # as one that never fires" failure this check already learned once. And the
    # premise was false: `enabled: false` ALONE is not ambiguous. It says "I do
    # not want egress", so nothing is standing and `loadBalancer` is correct --
    # no guess is being made and there is nothing to warn about. The ambiguity
    # is created by an EXPLICIT `{create:false, delete:false}`, which asserts
    # "it exists, stop managing it" without saying whether it still does.
    #
    # THE ROUND-7B RESIDUE IS NOT CLOSED BY WIDENING THIS CHECK TO EVERY RETAIN
    # -- that is the variant measured wrong just above, and R-52 did not do it.
    # It is closed by the enumerator's WRONG test being re-defined against the
    # stated fact (see tests/enumerate_egress_spellings.py), and by
    # `local.egress_present` reading `deployed` instead of block presence.
    # ROUND-1 FINDING 5: THE HATCH WAS SCOPED TO THE WRONG TIER. It read
    # `deployed_source != "unset"`, which the `defaults` tier satisfies -- so a
    # global `defaults.lifecycle.deployed: false` silenced this warning about
    # an EXPLICIT egress retain that had said nothing about itself. MEASURED:
    # `{"akscreate":true,"d":false,"ds":"defaults","expl":["egress"],"hatch":true,
    # "o":"loadBalancer"}` -- cluster being created, firewall retained, nothing
    # said about it, outbound_type derived from a global default, and the
    # create-time-replacement warning suppressed. Only a statement ABOUT THIS
    # LEVEL can resolve this level's ambiguity.
    # E-1 TRIED TO ADD A FOURTH ARM HERE AND IT WAS WRONG -- recorded because
    # the mistake is instructive and three EXISTING runs caught it. The arm was
    # `|| local.outbound_type_authored != null`, on the reasoning that this
    # warning claims `outboundType` was "DERIVED from a guess", which reads
    # false once the operator has written the value by hand.
    #
    # IT CONFUSES TWO DIFFERENT QUESTIONS. This warning is about a fact in
    # AZURE -- is the retained firewall standing? -- and `aks.outboundType`
    # answers a question about the CLUSTER: what outbound path should it be
    # created with. Authoring the second does not settle the first. Worse, it
    # would have been silenced by BOILERPLATE: most fixtures in this repo and
    # both shipped inputs carry `outboundType: loadBalancer` inherited from the
    # template rather than as a deliberate statement, so the arm would have
    # muted a safety advisory on configs whose author never considered the
    # question. (A figure stood here and was wrong by about fivefold -- an
    # estimate, never derived, exactly what STOPPING RULE 3 forbids. Derive it
    # if you need it: grep -lE '^  outboundType: loadBalancer' tests/data/*.yaml)
    # And the message stays TRUE regardless: an authored value is a CROSS-CHECK
    # that never steers the wired value, so what reaches the cluster is still
    # the derivation -- still the guess.
    #
    # Only a LEVEL-tier `deployed` statement resolves a level's ambiguity, which
    # is what E-2's round-1 finding 5 established when it re-scoped this same
    # condition away from the `defaults` tier. The arm reopened that hole by a
    # different route. Caught by run "a_NULL_valued_deployed_falls_through_
    # rather_than_being_read_as_authored" (tests/deployed.tftest.hcl), run
    # "null_valued_lifecycle_keys_fall_through_instead_of_being_read_as_authored"
    # (tests/lifecycle.tftest.hcl) and run "a_null_bodied_lifecycle_block_still_
    # counts_as_explicit" (tests/retained.tftest.hcl).
    # R-52: THE SCOPE WAS THE OTHER HALF OF THE SAME HOLE, and fixing the
    # hatch alone left it open. Round-1 finding 5 (above) re-scoped the HATCH
    # to the `level` tier, but the SCOPE term still read
    # `local.retained_levels_explicit` -- keyed on an explicit `lifecycle`
    # block. A retain spelled with the `enabled: false` sugar never entered
    # that list, so it never reached the hatch and the advisory was silent
    # HOWEVER the fact was stated. MEASURED on
    # tests/data/lifecycle-deployed-from-defaults.yaml: cluster being created,
    # egress retained through the sugar, `defaults.lifecycle.deployed: true`
    # inherited down to it, `local.outbound_type` derived as
    # `userDefinedRouting` from a sentence that never named egress -- and this
    # check, the one surface whose job is to say "that value rests on a guess",
    # said nothing.
    #
    # THE DECISION, RECORDED BECAUSE R-52's ACCEPTANCE ASKS FOR IT IN WRITING:
    # only a LEVEL-tier `deployed` statement may resolve a level's ambiguity.
    # A `defaults` statement is global -- it is inherited by every level and
    # says nothing about this one -- so it STEERS the derivation (E-2's
    # inheritance contract is deliberately unchanged; it is still the best
    # fact available) but it does not SILENCE the advisory. The alternative,
    # widening the hatch to accept a defaults-tier statement for a
    # sugar-spelled retain, was rejected by the operator on 2026-11-10: it
    # would have made the same global sentence an answer for a sugar retain
    # and not for an explicit one, which is round-1 finding 5 reopened by a
    # different route. Same reasoning as E-1's rejected fourth arm above --
    # a value that arrives by inheritance rather than by deliberate statement
    # must not mute a safety advisory.
    #
    # THE TERM IS `retained_levels_surfaced`, NOT A FOURTH HAND-WRITTEN COPY.
    # That local (lifecycle.tf) is the UNION of "authored a block" and
    # "retained AND deployed", built at E-2 round-1 finding 3 for the sibling
    # advisory. The note above records that a hand-written copy of this
    # predicate once fired on precisely the wrong rows; a union written out
    # again here would re-arm that. Of the four candidate scopes (`explicit`,
    # `surfaced`, every retain, `deployed`) the union is the only one that is
    # right on every spelling-by-tier case. THE THREE REJECTIONS ARE GATED, and
    # the evidence is the LOG, not a figure retyped here: mutants M1, M2 and M3
    # in `~/.claude-bg/r52_mut1.log` are exactly those three scopes, each
    # measured CAUGHT. (A case COUNT stood here, derived by hand and asserted by
    # nothing -- which STOPPING RULE 3 forbids outright. Deleted rather than
    # re-derived.) `explicit` misses R-52, every-retain fires on plain
    # `enabled: false` (the 10-suite failure this check already learned once),
    # and `deployed`
    # drops the pre-E-2 explicit retain that states nothing.
    #
    # WHAT THIS DELIBERATELY DOES *NOT* DO, stated because it is a narrowing
    # against the most literal reading of the rule above: a sugar retain under
    # a `defaults.lifecycle.deployed: FALSE` stays SILENT. Its derivation is
    # byte-identical to saying nothing at all (`loadBalancer`), and this
    # check's own premise -- recorded above when widening was tried and
    # measured wrong -- is that `enabled: false` ALONE is not ambiguous. Under
    # the literal rule, writing out the conservative default would SUMMON a
    # warning about a config where nothing is being guessed. The union gets
    # this right without a special case: `deployed: false` keeps the level out
    # of `retained_levels_deployed`.
    condition = (!local.lifecycle_resolved["aks"].create
      || !contains(local.retained_levels_surfaced, "egress")
    || local.lifecycle_resolved["egress"].deployed_source == "level")
    error_message = "egress resolves to RETAIN while the cluster is being created, so aks.outboundType is DERIVED from a guess: config cannot tell a still-standing firewall from one that never existed. CONFIRM in the portal whether the firewall and route table are deployed. outboundType is create-time — a wrong value proposes REPLACING the cluster (`task up` will refuse without execution.confirmDestroy). Remove this ambiguity by stating the fact ON THIS LEVEL: `egress.lifecycle.deployed: true|false`. A `defaults`-tier statement is inherited and still STEERS the derived value, but it does not settle the question for this level and does not silence this warning; neither does `aks.outboundType`, which is a CROSS-CHECK against the derivation rather than an answer to whether the firewall is standing."
  }
}

check "retained_resources_unmanaged" {
  assert {
    # O-07 (PRD R-8, PRD.md:371). RETAIN removes a level from state via
    # `task retain` but leaves it LIVE in Azure: "it then costs money and
    # drifts silently." This is the plan-time half of R-8's two surfaces; the
    # run report (scripts/report.sh) is the other.
    #
    # THE MESSAGE IS SCOPED TO INTENT, NOT TO A STATE OF AZURE (ROUND-14 F1).
    # It read "RETAINED (left running in Azure ...) ... they keep billing".
    # `local.retained_levels_explicit` is keyed on BLOCK PRESENCE alone, so a
    # level that authors `lifecycle: {create:false, delete:false}` and was
    # NEVER DEPLOYED gets that warning -- on every plan, which is a louder
    # surface than the report. Round-13 F1 ruled exactly this sentence false
    # and fixed it in scripts/report.sh WITHOUT grepping for it, leaving six
    # more copies (here, outputs.tf x2, end-user-guide.md x2,
    # tests/retained.tftest.hcl x2). R-30 names that step explicitly: "when
    # correcting a false claim, GREP FOR IT -- the same sentence is usually
    # copy-pasted across code, tests and the tracker." CASE 24 in
    # tests/test_o07_retained.sh greps EVERY TRACKED FILE for it, case-
    # insensitively, excluding only comment lines and three files that quote
    # it in order to record it.
    # WHAT THAT DOES AND DOES NOT CLOSE, STATED AS THE MATCHER BEHAVES RATHER
    # THAN AS A SLOGAN (ROUND-16 FINDING 2, which measured the slogan): it
    # catches these two phrasings, on one line, in any case. It does NOT catch
    # a reintroduction hard-wrapped across two lines, nor a paraphrase --
    # round-15 F6 and round-16 F9 were both found by a reviewer READING, not
    # by this sweep. The sweep narrows the class; it does not close it, and
    # the wording that stood here ("so the class is closed rather than the
    # instance") claimed more than any grep can deliver.
    #
    # SCOPED TO THE UNION -- see `local.retained_levels_surfaced` in
    # lifecycle.tf, and the measured reason for scoping it at all. (This said
    # "SCOPED TO *EXPLICIT* RETAINS -- see `local.retained_levels_explicit`",
    # which E-2 made false when it re-pointed this check at the union; found
    # while closing R-52, PRE-EXISTING to it. After R-52 no check reads the
    # explicit list.) Firing on every retain was tried on
    # the sibling check above -- `check "egress_retained_without_prior_deployment"`,
    # declared EARLIER IN THIS FILE (search its name; the line number that
    # used to be cited here shifted twice during E-1 alone, once when the
    # new preconditions were inserted above it and again when the comment
    # explaining them grew -- a file:line cite into the SAME file is only
    # as stable as every edit above it) -- and broke 10
    # suites: plain `enabled: false`
    # resolves to retain, so an all-retains advisory fires on nearly every
    # ordinary config and is ignored exactly as fast as one that never fires.
    #
    # ONE LOCAL, NOT A FOURTH COPY. `check "egress_retained_without_prior_deployment"`
    # above records that it was once a THIRD hand-written copy of this
    # predicate and fired on exactly the wrong rows as a result. Both checks now
    # read the same local, so the two cannot drift apart.
    # E-2 + ROUND-1 FINDING 3: THE UNION, NOT THE FACT ALONE.
    # Scoping this to `retained_levels_deployed` was tried first and MEASURED
    # as a NET NARROWING -- 14 committed fixtures lost the advisory, 15
    # level-rows lost against 2 gained. AC-8 (PRD.md:384) is unqualified, so
    # the pre-E-2 explicit-block population must KEEP its warning; `deployed`
    # escalates the wording, it does not gate the firing.
    # The "fires on nearly every ordinary config" failure still does not
    # return: plain `enabled: false` with no block and no stated fact is in
    # NEITHER set, so it stays silent exactly as before.
    condition     = length(local.retained_levels_surfaced) == 0
    error_message = "RETAIN intent (create:false, delete:false), so Terraform will stop managing: ${join(", ", local.retained_levels_surfaced)}. ANY OF THOSE YOU MARKED lifecycle.deployed:true EXIST IN AZURE -- that is the severe case, and the RETAINED RESOURCES section of the report names which. Where you have not stated the fact, whether anything is standing is UNSTATED: set lifecycle.deployed to say so. THIS READS THE `lifecycle.deployed` FACT YOU STATED, NOT AZURE ITSELF -- E-2 replaced the old guess, so this is your statement that these exist rather than an inference, but it is still a statement; confirm in the portal. If they WERE deployed: run `task retain` BEFORE `task up`, because the plan otherwise DESTROYS them; once removed from state they keep running and billing in Azure with their drift no longer tracked, and turning the level back on later makes `task up` try to CREATE them again and collide. If they were never deployed, nothing is running and nothing is billing. This is advisory (PRD R-8) and never blocks a plan."
  }
}
