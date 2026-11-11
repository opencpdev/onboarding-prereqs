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

  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size]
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

  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size]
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

  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size]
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

  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size]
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

  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size]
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

  expect_failures = [terraform_data.validation]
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

  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size]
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

  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size]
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

  expect_failures = [terraform_data.validation]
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

  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size]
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

  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size]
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

  expect_failures = [terraform_data.validation]
}
