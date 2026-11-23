# =============================================================================
# tests/item_lifecycle.tftest.hcl — O-01's SOLE unmet clause, tracked as R-39:
# lifecycle resolved "per scope (ITEM -> level -> defaults)".
#
# PRD DL-16 says lifecycle is "overridable per level and (by design) per item --
# same schema fragment reused at any scope". O-01 shipped level -> defaults
# only: `inputs/schema.cue` granted `lifecycle?: #Lifecycle` to the 7 LEVELS and
# to no item type, and `lifecycle.tf` hardcoded a 7-key map. That is the only
# reason O-01's row reads `Partial`.
#
# WRITTEN BEFORE THE IMPLEMENTATION AND EXPECTED TO FAIL: `local.items_kept`,
# `local.item_lifecycle_resolved` and the item-scope preconditions do not exist
# yet, and nothing filters the three item lists, so every "is gone" assertion
# below is currently false.
#
# THREE ITEM LISTS, NOT TWO. R-39's row and O-01's status row both name only
# `#Subnet` and `#RoleAssignment`; `access.aksRbacRoleAssignments` is a third
# and is covered here, because leaving one list un-lifecycled would reproduce
# exactly the partial delivery those rows exist to close.
# =============================================================================

mock_provider "azurerm" {}
mock_provider "azuread" {}
mock_provider "azapi" {}

# ---------------------------------------------------------------------------
# 1. THE FEATURE. One item says `create: false`; ONLY that item disappears.
#    `spare-b` is the control and differs from `spare-a` on the lifecycle key
#    ALONE, so "a is gone" cannot pass because the whole list broke.
# ---------------------------------------------------------------------------
run "an_item_create_false_removes_THAT_item_and_leaves_its_neighbour" {
  command = plan

  variables {
    input_file = "tests/data/item-lifecycle-subnet-skipped.yaml"
  }

  assert {
    condition     = !contains(keys(module.network[0].wiring.subnet_prefixes), "opencp-dev-snet-spare-a")
    error_message = "a subnet stating `lifecycle.create: false` must not be built -- this is the whole feature, and without it the item tier is decoration"
  }

  assert {
    condition     = contains(keys(module.network[0].wiring.subnet_prefixes), "opencp-dev-snet-spare-b")
    error_message = "the neighbouring subnet states NOTHING and must still be built -- if it is gone too, the filter is dropping the list rather than the item"
  }

  assert {
    condition     = contains(keys(module.network[0].wiring.subnet_prefixes), "AzureFirewallSubnet")
    error_message = "the pre-existing reserved subnets must be untouched by an item-scope statement about a different subnet"
  }

  # The RESOLVER, pinned separately from the wiring. Wiring alone cannot tell a
  # correctly-resolved item from a hardcoded name filter.
  assert {
    condition     = local.item_lifecycle_resolved["network.subnets"]["opencp-dev-snet-spare-a"].intent == "decommission"
    error_message = "`create:false, delete:true` is DECOMMISSION in DL-16's state table and the resolver must name it, not merely drop the item"
  }

  # `source` has exactly two values at item scope and the contract is stated
  # here rather than inferred: "item" means this item spoke, "level" means it
  # did not and inherited the LEVEL's resolved value -- whichever tier produced
  # that. It deliberately does NOT re-report the level's own tier, because an
  # item cannot inherit from `defaults` without passing through the level.
  assert {
    condition     = local.item_lifecycle_resolved["network.subnets"]["opencp-dev-snet-spare-b"].source == "level"
    error_message = "an item that states nothing must resolve from the LEVEL and must SAY so -- `source` is what distinguishes an authored item statement from an inherited one"
  }

  expect_failures = [check.aks_apiserver_subnet_size]
}

# ---------------------------------------------------------------------------
# 2. PRECEDENCE, against an EXPLICIT level statement rather than an inherited
#    default. `item -> level -> defaults` is the clause under test; beating
#    `defaults` alone would leave the middle tier unproven.
# ---------------------------------------------------------------------------
run "the_ITEM_tier_beats_an_EXPLICIT_level_tier" {
  command = plan

  variables {
    input_file = "tests/data/item-lifecycle-item-beats-level.yaml"
  }

  assert {
    condition     = local.lifecycle_resolved["network"].create && local.lifecycle_resolved["network"].source == "level"
    error_message = "this fixture must state network's create at LEVEL scope explicitly -- if it does not, the run is testing item-beats-defaults, which run 1 already covers"
  }

  assert {
    condition     = !contains(keys(module.network[0].wiring.subnet_prefixes), "opencp-dev-snet-spare-a")
    error_message = "the ITEM statement must win over an explicit LEVEL statement -- that is the precedence DL-16 promises and O-01's Acceptance names"
  }

  assert {
    condition     = local.item_lifecycle_resolved["network.subnets"]["opencp-dev-snet-spare-a"].source == "item"
    error_message = "`source` must name the tier that actually supplied the value, or it cannot be used to tell an authored item statement from an inherited one"
  }

  expect_failures = [check.aks_apiserver_subnet_size]
}

# ---------------------------------------------------------------------------
# 3. ITEM-SCOPE RETAIN IS REJECTED. At LEVEL scope `create:false` yields
#    `count = 0`, which PLANS A DESTROY, and the whole retain path exists so
#    that is never silent: `task retain`, the RETAINED RESOURCES report section
#    and the plan-time advisory. Every one of those is LEVEL-addressed. An item
#    resolving to retain would therefore be a silent destroy.
# ---------------------------------------------------------------------------
run "an_item_scope_RETAIN_is_REJECTED_rather_than_silently_destroying" {
  command = plan

  variables {
    input_file = "tests/data/bad-item-lifecycle-retain.yaml"
  }

  # The subnet-size advisory is PRE-EXISTING noise, unrelated to item scope:
  # every fixture here inherits valid.yaml's /28 apiServerSubnet, which is
  # Azure's hard minimum. Declared so this run fails on the rejection it is
  # testing and not on an advisory it never set out to exercise. Same
  # convention as tests/deployed.tftest.hcl.
  # DISCRIMINATING ASSERT (round-1 finding 7). `expect_failures` names the
  # RESOURCE, not the clause, and ~40 preconditions hang off
  # `terraform_data.validation` (R-41), so on its own this run is satisfied by
  # ANY of them firing -- the R-27/R-28 lesson. This pins the local the clause
  # under test actually reads.
  assert {
    condition     = contains(local.item_lifecycle_unsupported["network.subnets"], "opencp-dev-snet-spare-a")
    error_message = "the retain-spelled subnet must be the item this run's rejection is about; if it is not in the unsupported set, some other precondition is what failed"
  }

  expect_failures = [terraform_data.v_item_lifecycle_keys, check.aks_apiserver_subnet_size]
}

# ---------------------------------------------------------------------------
# 4. identity.roleAssignments. ALSO pins the re-keying: the module keyed its
#    `for_each` by INDEX, so dropping an entry renumbered the survivors and
#    Terraform would destroy and recreate them. `access` was deliberately
#    content-keyed at K-02 for this hazard; `identity` carried no rationale.
# ---------------------------------------------------------------------------
run "a_skipped_roleAssignment_does_not_renumber_the_survivors" {
  command = plan

  variables {
    input_file = "tests/data/item-lifecycle-roleassignment-skipped.yaml"
  }

  assert {
    condition     = length(keys(module.identity[0].wiring.role_assignment_roles)) == 1
    error_message = "the second assignment states `create: false` and must not be created; two keys here means the item tier is not reaching identity"
  }

  assert {
    condition     = !contains(keys(module.identity[0].wiring.role_assignment_roles), "0")
    error_message = "the surviving assignment must NOT be keyed by its list INDEX -- index keys renumber on every removal, so filtering one entry would destroy and recreate the others"
  }

  expect_failures = [check.aks_apiserver_subnet_size]
}

# ---------------------------------------------------------------------------
# 5. THE GUARANTEE THAT MUST NOT BE SKIPPABLE. DL-4/R-5: the control-plane UAMI
#    holds Network Contributor on the VNet BEFORE the cluster is created. The
#    precondition enforcing it reads the roleAssignments list, so it has to read
#    the RESOLVED one -- a raw-list read would pass on an entry that is written
#    and never created, which is the guarantee broken silently.
# ---------------------------------------------------------------------------
run "lifecycling_away_the_DL4_Network_Contributor_entry_is_REJECTED" {
  command = plan

  variables {
    input_file = "tests/data/bad-item-lifecycle-drops-network-contributor.yaml"
  }

  expect_failures = [

    terraform_data.v_identity_network_contributor_grant,

    check.aks_apiserver_subnet_size,

  ]
}

# ---------------------------------------------------------------------------
# 6. THE THIRD LIST.
# ---------------------------------------------------------------------------
run "a_skipped_aksRbacRoleAssignment_is_not_created" {
  command = plan

  variables {
    input_file = "tests/data/item-lifecycle-rbac-skipped.yaml"
  }

  assert {
    condition     = module.access[0].wiring.assignment_count == 1
    error_message = "the second RBAC assignment states `create: false` and must not be created -- this list is the one neither R-39 nor O-01's row names, and is exactly where a partial delivery would hide"
  }

  expect_failures = [check.aks_apiserver_subnet_size]
}

# ---------------------------------------------------------------------------
# 7. A `deployed` FACT AT ITEM SCOPE IS REJECTED. `lifecycle.deployed` tells a
#    retained-and-standing LEVEL from one that never existed (E-2); nothing
#    reads it at item scope. Accepting it would ship a key `schema.cue` takes
#    and no code reads -- which is the defect E-1 existed to repair for
#    `aks.outboundType`, an already-accepted key that `main.tf` ignored.
# ---------------------------------------------------------------------------
run "a_deployed_FACT_at_item_scope_is_REJECTED_rather_than_ignored" {
  command = plan

  variables {
    input_file = "tests/data/bad-item-lifecycle-deployed.yaml"
  }

  # DISCRIMINATING ASSERT (round-1 finding 7). `expect_failures` names the
  # RESOURCE, not the clause, and ~40 preconditions hang off
  # `terraform_data.validation` (R-41), so on its own this run is satisfied by
  # ANY of them firing -- the R-27/R-28 lesson. This pins the local the clause
  # under test actually reads.
  assert {
    condition     = contains(local.item_lifecycle_deployed_stated["network.subnets"], "opencp-dev-snet-spare-a")
    error_message = "the subnet stating `deployed` must be the item this run's rejection is about"
  }

  expect_failures = [terraform_data.v_item_lifecycle_deployed, check.aks_apiserver_subnet_size]
}

# ---------------------------------------------------------------------------
# 8. AN ITEM-SCOPE CONFLICT IS REJECTED -- and this run is the reason the
#    rejection keys off `stated` rather than off `source`. The item authors
#    `delete: true` and NOTHING ELSE, so `create` inherits the level's `true`
#    and the pair is a conflict, while `source` still reads "level" because
#    only `create` feeds `source`. A rule written against `source` would miss
#    this entirely.
# ---------------------------------------------------------------------------
run "an_item_that_authors_only_delete_still_resolves_to_CONFLICT_and_is_REJECTED" {
  command = plan

  variables {
    input_file = "tests/data/bad-item-lifecycle-conflict.yaml"
  }

  # DISCRIMINATING ASSERT (round-1 finding 7). `expect_failures` names the
  # RESOURCE, not the clause, and ~40 preconditions hang off
  # `terraform_data.validation` (R-41), so on its own this run is satisfied by
  # ANY of them firing -- the R-27/R-28 lesson. This pins the local the clause
  # under test actually reads.
  assert {
    condition     = contains(local.item_lifecycle_unsupported["network.subnets"], "opencp-dev-snet-spare-a")
    error_message = "the delete-only subnet must be the item this run's rejection is about"
  }

  assert {
    condition     = local.item_lifecycle_resolved["network.subnets"]["opencp-dev-snet-spare-a"].source == "level"
    error_message = "`source` must still read \"level\" here -- that is what makes this the case a rule written against `source` would miss"
  }

  expect_failures = [terraform_data.v_item_lifecycle_keys, check.aks_apiserver_subnet_size]
}

# ---------------------------------------------------------------------------
# 9. THE NON-EMPTY GUARDS MUST READ THE RESOLVED SET TOO. Lifecycling away
#    every RBAC binding leaves `access.aksRbacRoleAssignments` written and
#    resolving to nothing, so a raw-list read would pass while the cluster
#    gets no bindings at all.
# ---------------------------------------------------------------------------
run "lifecycling_away_EVERY_rbac_binding_is_REJECTED" {
  command = plan

  variables {
    input_file = "tests/data/bad-item-lifecycle-drops-all-rbac.yaml"
  }

  # DISCRIMINATING ASSERT (round-1 finding 7). `expect_failures` names the
  # RESOURCE, not the clause, and ~40 preconditions hang off
  # `terraform_data.validation` (R-41), so on its own this run is satisfied by
  # ANY of them firing -- the R-27/R-28 lesson. This pins the local the clause
  # under test actually reads.
  assert {
    condition     = length(local.items_kept["access.aksRbacRoleAssignments"]) == 0 && local.lifecycle_resolved["access"].create
    error_message = "access must be CREATED with an EMPTY resolved binding list, or the non-empty clause is not what rejects this file"
  }

  expect_failures = [terraform_data.v_access_shape, check.aks_apiserver_subnet_size]
}

# ---------------------------------------------------------------------------
# 10. AN ITEM INSIDE A LEVEL THAT IS NOT BEING BUILT IS NOT A DECISION.
#     `access` is off and an item inside it states `create: false` -- RETAIN,
#     the spelling rejected at item scope. It must be ACCEPTED here.
#
#     THIS RUN EXISTS BECAUSE A MUTATION SURVIVED. Deleting the level gate from
#     `local.item_lifecycle_unsupported` left the entire suite green, which is
#     a real coverage gap and not an equivalent mutant: the first version of
#     that local had no level gate and rejected any config that merely switched
#     a level off.
# ---------------------------------------------------------------------------
run "an_item_that_SPEAKS_inside_a_level_that_is_OFF_is_not_rejected" {
  command = plan

  variables {
    input_file = "tests/data/item-lifecycle-level-off-item-speaks.yaml"
  }

  assert {
    condition     = !local.lifecycle_resolved["access"].create
    error_message = "this fixture must have access switched OFF, or it is not testing the level gate at all"
  }

  # WHAT AN ITEM THAT SAYS NOTHING INHERITS, pinned on the entry that says
  # NOTHING. The first entry authors `create: false`, so `coalesce` returns the
  # authored value and the level fallback is never reached -- asserting on it
  # proved nothing, and a mutation replacing that fallback with a constant
  # `true` survived the whole suite twice before this assertion moved here.
  # That is the middle link of `item -> level -> defaults`; without this it is
  # untested.
  assert {
    condition     = !local.item_lifecycle_resolved["access.aksRbacRoleAssignments"]["Azure Kubernetes Service RBAC Reader|22222222-2222-2222-2222-222222222222"].create
    error_message = "an item that STATES NOTHING inside a level that is not being created must inherit create:false from that level -- if it resolves true, the level fallback is not being read and the chain is two tiers, not three"
  }

  assert {
    condition     = local.item_lifecycle_resolved["access.aksRbacRoleAssignments"]["Azure Kubernetes Service RBAC Reader|22222222-2222-2222-2222-222222222222"].source == "level"
    error_message = "the silent entry must report `source == \"level\"`, or the resolver is claiming an item spoke when it did not"
  }

  expect_failures = [check.aks_apiserver_subnet_size]
}

# ---------------------------------------------------------------------------
# 11. THE NON-EMPTY GUARD FOR identity, ISOLATED. See the fixture header for
#     why `aks` is off: it is the only way to make this clause the sole
#     possible cause of the rejection.
# ---------------------------------------------------------------------------
run "lifecycling_away_EVERY_roleAssignment_is_REJECTED_on_the_nonempty_clause" {
  command = plan

  variables {
    input_file = "tests/data/bad-item-lifecycle-drops-all-roleassignments.yaml"
  }

  assert {
    condition     = !local.lifecycle_resolved["aks"].create
    error_message = "this fixture must have aks OFF, or the DL-4 clause fires too and the non-empty clause cannot be isolated"
  }

  expect_failures = [terraform_data.v_identity_shape]
}

# ===========================================================================
# ROUND-1 FINDING 1 (high). THE RESOLVED SET MUST BE WHAT THE GUARDS READ.
#
# The three preconditions re-pointed in the first pass were the ones I happened
# to think of. SIX MORE kept reading the RAW lists, so an item statement was
# invisible to them and the plan's own invariants disagreed with what was
# built. `lifecycle.tf`'s comment claimed "ONE definition of 'is this item
# built' for the wiring AND for the preconditions that have to agree with it",
# and that claim was FALSE as written.
#
# This is the same silent-misconfiguration class the item-retain rejection
# exists to prevent, reintroduced by the feature itself. Each run below is a
# config that PLANNED CLEANLY before the fix.
# ===========================================================================

run "lifecycling_away_a_RESERVED_subnet_a_level_needs_is_REJECTED" {
  command = plan

  variables {
    input_file = "tests/data/bad-item-lifecycle-drops-bastion-subnet.yaml"
  }

  assert {
    condition     = local.lifecycle_resolved["bastion"].create
    error_message = "bastion must be CREATED in this fixture, or the DL-1 guard is not reached and the run proves nothing"
  }

  expect_failures = [terraform_data.v_bastion_subnet, check.aks_apiserver_subnet_size]
}

run "lifecycling_away_the_subnet_aks_nodeSubnet_names_is_REJECTED" {
  command = plan

  variables {
    input_file = "tests/data/bad-item-lifecycle-drops-node-subnet.yaml"
  }

  assert {
    condition     = local.lifecycle_resolved["aks"].create
    error_message = "aks must be CREATED in this fixture, or the nodeSubnet guard is not reached"
  }

  expect_failures = [terraform_data.v_aks_node_subnet_exists, check.aks_apiserver_subnet_size]
}

run "lifecycling_away_EVERY_subnet_is_REJECTED" {
  command = plan

  variables {
    input_file = "tests/data/bad-item-lifecycle-drops-all-subnets.yaml"
  }

  assert {
    condition     = length(local.items_kept["network.subnets"]) == 0
    error_message = "every subnet must resolve to create:false here -- if any survives, the non-empty guard is not the clause under test"
  }

  expect_failures = [

    terraform_data.v_network_shape,

    terraform_data.v_bastion_subnet,

    terraform_data.v_aks_node_subnet_exists,

    terraform_data.v_aks_apiserver_subnet_exists,

  ]
}

# ---------------------------------------------------------------------------
# ROUND-1 FINDING 5. TWO IDENTICAL ITEMS ARE ONE ITEM WRITTEN TWICE.
#     Content keys mean two byte-identical entries collide. Under the old INDEX
#     keys this planned, silently creating the resource twice; after the re-key
#     HCL raises its own `Duplicate object key` against a line of lifecycle.tf,
#     naming no config file, no key and no remedy -- the R-38 opaque-failure
#     class, new in this diff for identity.
# ---------------------------------------------------------------------------
run "two_IDENTICAL_items_in_one_list_are_REJECTED" {
  command = plan

  variables {
    input_file = "tests/data/bad-item-duplicate-roleassignment.yaml"
  }

  # DISCRIMINATING ASSERT (round-1 finding 7). `expect_failures` names the
  # RESOURCE, not the clause, and ~40 preconditions hang off
  # `terraform_data.validation` (R-41), so on its own this run is satisfied by
  # ANY of them firing -- the R-27/R-28 lesson. This pins the local the clause
  # under test actually reads.
  assert {
    condition     = contains(local.item_duplicate_keys["identity.roleAssignments"], "Network Contributor|controlPlaneUami|vnet")
    error_message = "the duplicated key must be the one this run's rejection is about"
  }

  expect_failures = [terraform_data.v_items_unique, check.aks_apiserver_subnet_size]
}

# ---------------------------------------------------------------------------
# ROUND-1 FINDING 1, the two clauses the first fixtures could not isolate.
# Both runs exist because a mutation SURVIVED: reverting the egress guard and
# reverting the non-empty guard each left the whole suite green, since another
# clause on the same `terraform_data.validation` fired instead (R-41).
# ---------------------------------------------------------------------------
run "lifecycling_away_AzureFirewallSubnet_while_egress_is_created_is_REJECTED" {
  command = plan

  variables {
    input_file = "tests/data/bad-item-lifecycle-drops-firewall-subnet.yaml"
  }

  assert {
    condition     = local.lifecycle_resolved["egress"].create && !contains([for s in local.items_kept["network.subnets"] : s.name], "AzureFirewallSubnet")
    error_message = "egress must be created AND the firewall subnet must be resolved away, or this run is not exercising the egress clause"
  }

  expect_failures = [terraform_data.v_egress_firewall_subnet, check.aks_apiserver_subnet_size]
}

run "an_EMPTY_resolved_subnet_list_is_REJECTED_on_the_nonempty_clause_alone" {
  command = plan

  variables {
    input_file = "tests/data/bad-item-lifecycle-only-network-no-subnets.yaml"
  }

  assert {
    condition     = local.lifecycle_resolved["network"].create && length(local.items_kept["network.subnets"]) == 0
    error_message = "network must be CREATED with an empty resolved subnet list, or the non-empty clause is not what rejects this file"
  }

  assert {
    condition     = !local.lifecycle_resolved["aks"].create && !local.lifecycle_resolved["bastion"].create && !local.lifecycle_resolved["egress"].create
    error_message = "every level that reads a subnet must be OFF here, or another clause fires and the non-empty clause is masked again"
  }

  expect_failures = [terraform_data.v_network_shape]
}

# ---------------------------------------------------------------------------
# 12. R-53(a). A MISSING OR NULL IDENTITY FIELD MUST BE NAMED, NOT THROWN.
#     O-01 keyed the three item lists BY CONTENT, which means the key is built
#     from the item's own fields -- so an absent or null field is no longer a
#     value problem, it is a KEY problem, and HCL reports key problems against
#     a line of THIS repo with no config key and no remedy. That is the R-38
#     opaque-failure class.
#
#     WRITTEN BEFORE THE FIX AND EXPECTED TO FAIL. There is no precondition
#     yet; today these fixtures die inside `locals` or inside the module.
#
#     THREE OUTCOMES WERE MEASURED, NOT ONE -- the R-53 row claimed only the
#     middle one, and recording the difference is the point of these runs:
#       - EXPLICIT null (`scope:` with nothing after it) dies at `lifecycle.tf`,
#         a ROOT file, because `try()` catches ERRORS and not nulls, so
#         `try(ra.scope, "")` hands the null straight to the key template;
#       - an ABSENT key with DL-4 otherwise satisfied dies at
#         `modules/identity/main.tf`, which is what the row described;
#       - an ABSENT key that ALSO breaks DL-4 never reaches either, because
#         the DL-4 precondition fires first and says something useful. That
#         third case is why every fixture here keeps DL-4 SATISFIED: otherwise
#         the actionable error masks the opaque one and these runs would pass
#         for the wrong reason.
# ---------------------------------------------------------------------------

run "a_NULL_identity_field_is_REJECTED_by_name_not_thrown_from_a_locals_line" {
  command = plan

  variables {
    input_file = "tests/data/bad-item-null-scope.yaml"
  }

  # SELF-PROOF: DL-4 must be satisfied, or the DL-4 precondition is what
  # rejects this file and the null is never the cause.
  assert {
    condition = length([
      for ra in local.items_kept["identity.roleAssignments"] : ra
      if try(ra.role, "") == "Network Contributor" && try(ra.assignee, "") == "controlPlaneUami"
    ]) > 0
    error_message = "this fixture must keep the DL-4 entry intact, or the DL-4 precondition masks the null and this run proves nothing"
  }

  assert {
    condition     = length(local.item_incomplete_keys["identity.roleAssignments"]) == 1
    error_message = "the entry with a null `scope` must be reported as incomplete, naming it back to the operator"
  }

  expect_failures = [terraform_data.v_item_identity_fields, check.aks_apiserver_subnet_size]
}

run "an_ABSENT_identity_field_is_REJECTED_by_name_not_thrown_from_the_module" {
  command = plan

  variables {
    input_file = "tests/data/bad-item-absent-role.yaml"
  }

  assert {
    condition     = length(local.item_incomplete_keys["identity.roleAssignments"]) == 1
    error_message = "the entry whose `role` key is ABSENT must be reported as incomplete -- absent and null are different HCL paths and both have to land here"
  }

  expect_failures = [terraform_data.v_item_identity_fields, check.aks_apiserver_subnet_size]
}

run "a_NULL_subnet_name_is_REJECTED_by_name" {
  command = plan

  variables {
    input_file = "tests/data/bad-item-null-subnet-name.yaml"
  }

  assert {
    condition     = length(local.item_incomplete_keys["network.subnets"]) == 1
    error_message = "network.subnets is keyed on `name` alone, so a null name must be reported here too -- a per-list fix that covered only identity would leave this open"
  }

  expect_failures = [terraform_data.v_item_identity_fields, check.aks_apiserver_subnet_size]
}

run "a_NULL_rbac_groupObjectId_is_REJECTED_by_name" {
  command = plan

  variables {
    input_file = "tests/data/bad-item-null-rbac-group.yaml"
  }

  assert {
    condition     = length(local.item_incomplete_keys["access.aksRbacRoleAssignments"]) == 1
    error_message = "the third list must be covered too -- O-01 shipped all three, so a guard on two of them is the same partial delivery R-39 existed to close"
  }

  expect_failures = [terraform_data.v_item_identity_fields, check.aks_apiserver_subnet_size]
}

# ---------------------------------------------------------------------------
# 13. R-53(b). AN ITEM CANNOT BUILD A LEVEL THAT IS NOT BEING BUILT.
#     OPERATOR DECISION 2026-11-11, recorded in the R-53 row BEFORE this code:
#     REJECT BOTH shapes.
#
#     The resolution order is item -> level -> defaults and the ITEM WINS, so
#     an item stating `create: true` resolves to create=true. But the module's
#     own `count` is driven by the LEVEL, so there is no module for the item to
#     live in: the key is accepted and does nothing. That is the sentence
#     `validation.tf` already uses to reject item-scope `deployed`.
#
#     THE DECOMMISSIONING SHAPE IS THE SHARPER ONE: level `{create:false,
#     delete:true}` plus item `{create:true}` resolves to `conflict`, which
#     DL-16 says is REJECTED -- and it escaped, because
#     `item_lifecycle_unsupported` gates on the level being created.
#
#     WRITTEN BEFORE THE FIX AND EXPECTED TO FAIL: both fixtures plan clean
#     today, which is the defect.
#
#     WHAT THIS MUST NOT BREAK, and the reason the rule is keyed on `create:
#     true` rather than on "the item spoke": run
#     "an_item_that_SPEAKS_inside_a_level_that_is_OFF_is_not_rejected" above is
#     a DELIBERATE pin that switching a level off must not reject its items.
#     Its speaking item authors `create: FALSE`, so this rule cannot reach it.
#     If that run ever goes red, this rule has overreached.
# ---------------------------------------------------------------------------

run "an_item_create_TRUE_inside_a_level_that_is_OFF_is_REJECTED" {
  command = plan

  variables {
    input_file = "tests/data/bad-item-create-true-level-off.yaml"
  }

  assert {
    condition     = !local.lifecycle_resolved["access"].create
    error_message = "this fixture must have access switched OFF, or it is not testing the level gate at all"
  }

  assert {
    condition     = length(local.item_create_true_under_unbuilt_level["access.aksRbacRoleAssignments"]) == 1
    error_message = "an item stating `create: true` inside a level resolving `create: false` must be named -- otherwise the key is accepted and does nothing"
  }

  expect_failures = [terraform_data.v_item_create_within_level, check.aks_apiserver_subnet_size]
}

run "an_item_create_TRUE_inside_a_DECOMMISSIONING_level_is_REJECTED" {
  command = plan

  variables {
    input_file = "tests/data/bad-item-create-true-level-decommissioning.yaml"
  }

  # SELF-PROOF: this must really be the CONFLICT state, not merely an off
  # level, or this run duplicates the one above instead of covering the
  # escape.
  assert {
    condition     = local.item_lifecycle_resolved["access.aksRbacRoleAssignments"]["Azure Kubernetes Service RBAC Cluster Admin|00000000-0000-0000-0000-000000000000"].intent == "conflict"
    error_message = "the item must resolve to CONFLICT here, or this run is not covering the escape that `item_lifecycle_unsupported`'s level gate opened"
  }

  assert {
    condition     = length(local.item_create_true_under_unbuilt_level["access.aksRbacRoleAssignments"]) == 1
    error_message = "a DL-16 `conflict` at item scope must be rejected -- the level gate on item_lifecycle_unsupported let it through"
  }

  expect_failures = [terraform_data.v_item_create_within_level, check.aks_apiserver_subnet_size]
}

# ---------------------------------------------------------------------------
# 14. THE THREE RUNS BELOW CLOSE MEASURED SURVIVORS, not anticipated ones.
#     The R-53 mutation sweep (~/.claude-bg/r53_mut1.log) ran 13 mutants
#     against sections 12-13 and two lived:
#
#       - dropping the `assignee` clause from identity's blank-check stayed
#         GREEN, because section 12 covers a null SCOPE and an ABSENT ROLE and
#         nothing covered a blank ASSIGNEE. A real gap, R-30's answer one, not
#         an equivalent: with that clause gone the null reaches
#         `local.uami_principal_ids[each.value.assignee]` and throws from the
#         module, which is the opaque failure R-53 exists to remove.
#       - dropping the LEVEL GATE from the clause-(b) rule stayed GREEN,
#         because no fixture stated `create: true` inside a level that IS
#         built. That is the worse of the two: it means OVER-rejection was
#         invisible, and over-rejection breaks working configs.
#
#     The access list's `role` half is covered here for the same reason the
#     assignee half is -- it is the identical shape, and leaving it out would
#     have been a gap waiting for the next sweep to find.
# ---------------------------------------------------------------------------

run "a_NULL_identity_assignee_is_REJECTED_by_name" {
  command = plan

  variables {
    input_file = "tests/data/bad-item-null-assignee.yaml"
  }

  assert {
    condition     = length(local.item_incomplete_keys["identity.roleAssignments"]) == 1
    error_message = "a blank `assignee` must be reported -- each field of the identity needs its own clause, and a sweep proved the assignee clause was load-free until this run existed"
  }

  expect_failures = [terraform_data.v_item_identity_fields, check.aks_apiserver_subnet_size]
}

run "a_NULL_rbac_role_is_REJECTED_by_name" {
  command = plan

  variables {
    input_file = "tests/data/bad-item-null-rbac-role.yaml"
  }

  assert {
    condition     = length(local.item_incomplete_keys["access.aksRbacRoleAssignments"]) == 1
    error_message = "the access list is keyed role|groupObjectId, so BOTH halves need a clause and both need a fixture"
  }

  expect_failures = [terraform_data.v_item_identity_fields, check.aks_apiserver_subnet_size]
}

# THE OVER-REJECTION GUARD. Everything else in sections 12-14 proves the new
# preconditions FIRE. This one proves they stay QUIET on a legal config, which
# no other run does: an item stating `create: true` inside a level that is
# being built is simply the explicit spelling of the default and must plan
# clean. Without this, deleting the level gate from
# `item_create_true_under_unbuilt_level` is invisible -- MEASURED, it was.
run "an_item_create_TRUE_inside_a_level_that_IS_built_is_ACCEPTED" {
  command = plan

  variables {
    input_file = "tests/data/item-create-true-level-on.yaml"
  }

  assert {
    condition     = local.lifecycle_resolved["access"].create
    error_message = "access must be ON here, or this run is not testing the level gate from the permissive side"
  }

  assert {
    condition     = length(local.item_create_true_under_unbuilt_level["access.aksRbacRoleAssignments"]) == 0
    error_message = "an item stating `create: true` inside a level that IS built must NOT be flagged -- that is the legal, explicit spelling of the default"
  }

  assert {
    condition     = local.item_lifecycle_resolved["access.aksRbacRoleAssignments"]["Azure Kubernetes Service RBAC Cluster Admin|00000000-0000-0000-0000-000000000000"].create
    error_message = "and it must still resolve to create=true, or the rule has silenced the item instead of allowing it"
  }

  # `terraform_data.validation` IS DELIBERATELY ABSENT FROM THIS LIST, and its
  # absence is the whole assertion: this config must NOT be rejected. The one
  # entry here is a PRE-EXISTING advisory that every fixture derived from
  # `valid.yaml` trips -- its `aks.apiServerSubnet` is a /28, Azure's hard
  # minimum -- and it has nothing to do with R-53. Listing it is how the run
  # tolerates that advisory without also tolerating a rejection.
  expect_failures = [check.aks_apiserver_subnet_size]
}

# ---------------------------------------------------------------------------
# 15. ROUND-1 FINDINGS 1 AND 2. Both were REPRODUCED before being fixed, and
#     both were mine.
#
#     F1: an ABSENT `network.subnets[].name` threw `Unsupported attribute` from
#     `locals.tf`'s `cidr_subnet_ranges` -- which reads the AUTHORED list on
#     purpose and read `s.name` raw -- and `terraform_data.validation` never
#     reported at all. The precondition written to replace an opaque failure
#     was being pre-empted by one, three locals away from the reads that WERE
#     normalised. The identity list had an absent-key fixture from the start;
#     subnets had only an explicit-null one.
#
#     F2: reverting ONLY the identity `role` wrapper to a bare `try(x, "")`
#     left the whole tree green at 228/0, because `role` had an ABSENT fixture
#     and no EXPLICIT-NULL one -- and for an absent key a bare `try` already
#     returns "". The sweep that missed it reverted all three identity wrappers
#     at once; a coarse mutant credits the two fields that ARE covered for the
#     one that is not.
# ---------------------------------------------------------------------------

run "an_ABSENT_subnet_name_is_REJECTED_by_name" {
  command = plan

  variables {
    input_file = "tests/data/bad-item-absent-subnet-name.yaml"
  }

  assert {
    condition     = length(local.item_incomplete_keys["network.subnets"]) == 1
    error_message = "an ABSENT subnet `name` must reach the precondition -- it used to throw from locals.tf's cidr_subnet_ranges first, so the guard never spoke"
  }

  expect_failures = [terraform_data.v_item_identity_fields, check.aks_apiserver_subnet_size]
}

run "a_NULL_identity_role_is_REJECTED_by_name" {
  command = plan

  variables {
    input_file = "tests/data/bad-item-null-role.yaml"
  }

  assert {
    condition     = length(local.item_incomplete_keys["identity.roleAssignments"]) == 1
    error_message = "an EXPLICIT null `role` must be reported -- absent and null are different HCL paths and `role` had a fixture for only one of them"
  }

  expect_failures = [terraform_data.v_item_identity_fields, check.aks_apiserver_subnet_size]
}

# THE INDEX PREFIX IS ASSERTED, NOT ASSUMED (round-1 F6). Without it,
# `network.subnets` offenders all report as the same empty key and `distinct()`
# collapsed two of them into one. This run pins both halves: the entry is
# identified, and two DIFFERENT offenders stay two.
run "two_blank_named_subnets_are_reported_SEPARATELY_with_their_indices" {
  command = plan

  variables {
    input_file = "tests/data/bad-item-two-blank-subnet-names.yaml"
  }

  assert {
    condition     = length(local.item_incomplete_keys["network.subnets"]) == 2
    error_message = "two blank-named subnets must report as TWO offenders -- keyed on the partial key alone they collapse to one and the operator never learns about the second"
  }

  assert {
    condition     = alltrue([for k in local.item_incomplete_keys["network.subnets"] : startswith(k, "[")])
    error_message = "each offender must carry its [index], or the message names the list without naming the entry"
  }

  expect_failures = [

    terraform_data.v_items_unique,

    terraform_data.v_item_identity_fields,

    terraform_data.v_aks_node_subnet_exists,

    check.aks_apiserver_subnet_size,

  ]
}

# ---------------------------------------------------------------------------
# 16. R-54. AN ITEM-SCOPE DELETE UNDER A LEVEL THAT IS NOT BEING BUILT IS AN
#     INTENTIONAL NO-OP. OPERATOR LEANING recorded 2026-11-11 in the R-54 row
#     BEFORE this code, and confirmed 2026-11-16: DOCUMENT it, do not reject
#     it.
#
#     THE MIRROR OF SECTION 13, AND DELIBERATELY NOT THE SAME ANSWER. There,
#     an item's `create: true` under an unbuilt level is REJECTED, because an
#     operator who asks for a thing and gets neither the thing nor an error has
#     been misled. A `delete` that does nothing misleads nobody: the resource
#     is absent, which is what was asked for. And a config legitimately KEEPS
#     `delete: true` sitting in it after the resource is gone -- the `rm -f`
#     argument -- so rejecting this shape would break every run after the first
#     successful one.
#
#     WHAT THE ASSERTION ACTUALLY IS, and it is an OMISSION: this run does not
#     list `terraform_data.validation` in `expect_failures`. If any precondition
#     ever fires on this fixture, the run FAILS. That is the whole mechanism --
#     the same one section 13 of R-53 uses for the legal `create` case -- and it
#     means a future narrowing of item-scope lifecycle turns this RED instead of
#     silently reversing an operator decision.
#
#     FALSIFIED, NOT ASSUMED. Adding the delete quadrant to
#     `item_create_true_under_unbuilt_level` in `lifecycle.tf` makes this run
#     fail; the evidence is the gate log cited in the R-54 row. Without that
#     check this run would pass just as happily against a tree where the
#     precondition could never fire at all.
#
#     THE ASSERTS BELOW ARE DISCRIMINATING. `expect_failures` alone would be
#     satisfied by a fixture that never reached the quadrant -- the R-27/R-28
#     lesson -- so the state under test is pinned directly: the level is off,
#     both items resolve to `decommission`, and NEITHER appears in either
#     item-scope rejection list.
# ---------------------------------------------------------------------------
run "an_item_scope_DELETE_inside_a_level_that_is_OFF_is_ACCEPTED_and_inert" {
  command = plan

  variables {
    input_file = "tests/data/item-delete-true-level-off.yaml"
  }

  assert {
    condition     = !local.lifecycle_resolved["access"].create
    error_message = "this fixture must have access switched OFF, or it is not testing the unbuilt-level quadrant at all"
  }

  # THE FULL SPELLING, the one validation.tf's own message tells the operator
  # to write.
  assert {
    condition     = local.item_lifecycle_resolved["access.aksRbacRoleAssignments"]["Azure Kubernetes Service RBAC Cluster Admin|00000000-0000-0000-0000-000000000000"].intent == "decommission"
    error_message = "`create: false, delete: true` at item scope must resolve to DECOMMISSION -- if it resolves to retain or conflict this run is covering a different square than R-54"
  }

  # THE DELETE-ONLY SPELLING. `source` reads "level" although the item plainly
  # spoke, which is the exact trap `stated` exists for in lifecycle.tf; pinning
  # `stated` here is what keeps this entry from being mistaken for a silent one.
  assert {
    condition     = local.item_lifecycle_resolved["access.aksRbacRoleAssignments"]["Azure Kubernetes Service RBAC Reader|22222222-2222-2222-2222-222222222222"].intent == "decommission" && local.item_lifecycle_resolved["access.aksRbacRoleAssignments"]["Azure Kubernetes Service RBAC Reader|22222222-2222-2222-2222-222222222222"].stated
    error_message = "`delete: true` alone must ALSO resolve to decommission and must register as STATED -- if `stated` is false the resolver thinks this item said nothing"
  }

  # ...AND NEITHER ITEM IS NAMED BY EITHER ITEM-SCOPE REJECTION. This is the
  # clause that would change if someone narrowed the rule, and it names both
  # lists so a narrowing on either side is caught.
  assert {
    condition     = length(local.item_lifecycle_unsupported["access.aksRbacRoleAssignments"]) == 0 && length(local.item_create_true_under_unbuilt_level["access.aksRbacRoleAssignments"]) == 0
    error_message = "an item-scope DELETE under an unbuilt level must be named by NEITHER rejection list -- R-54 records this as an intentional no-op, so a narrowing must be a deliberate change here, not a side effect"
  }

  # NOTHING IS BUILT FROM EITHER ENTRY -- the "inert" half of the claim, and it
  # is NOT implied by the asserts above.
  #
  # WHAT MAKES IT INERT IS THE LEVEL'S `count`, NOT A PER-ITEM FILTER, and the
  # first version of this run asserted the wrong mechanism: `items_kept` reads
  # the AUTHORED `lifecycle.create` with a default of `true`, so the
  # delete-ONLY entry -- which never writes a `create` key -- is still IN that
  # list. It stays there harmlessly because the `access` module has no
  # instance for it to be built into. Measured, not reasoned: the assert read
  # `length(...) == 0` and the suite answered 1.
  #
  # So the no-op is pinned where it actually lives, on the module output.
  assert {
    condition     = output.rbac_assignment_ids == null
    error_message = "the access module must have NO instance, so its output is null -- that, and not the kept-list, is what makes an item-scope delete under an unbuilt level inert"
  }

  # ...and the authored-create entry IS filtered, which keeps the sentence
  # above honest about WHICH of the two lists does what.
  assert {
    condition     = length(local.items_kept["access.aksRbacRoleAssignments"]) == 1
    error_message = "exactly one entry must survive items_kept -- the one that authors `create: false` is filtered, the delete-only one is not, because items_kept reads the AUTHORED key"
  }

  # THE OMISSION IS THE ASSERTION: `terraform_data.validation` is NOT listed.
  # The subnet-size advisory is pre-existing noise unrelated to item scope.
  expect_failures = [check.aks_apiserver_subnet_size]
}
