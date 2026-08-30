# =============================================================================
# tests/access.tftest.hcl — native mock_provider test for modules/access
# (Epic K, PRD §14 T1). No real Azure credentials needed.
#
# K-01 (`count` guard) is proven at the ROOT, not here: the guard lives on the
# module CALL (`count = try(local.access.enabled, false) ? 1 : 0`, main.tf) —
# the module has no internal count guard, the same decision modules/egress
# records for H-01 and modules/bastion for J-01. Root-level coverage is in
# tests/root_dispatch.tftest.hcl (disabled => access outputs null; enabled =>
# real). This file covers the module's own resources, starting with K-02's
# AKS RBAC role assignments.
# =============================================================================

mock_provider "azurerm" {}
mock_provider "azuread" {}

run "aks_rbac_role_assignments_scoped_to_cluster_with_group_principal" {
  # K-02: written BEFORE azurerm_role_assignment.aks_rbac exists — expected red
  # first. PRD §8.6: one assignment per access.aksRbacRoleAssignments[], with
  # principal_id = the Entra GROUP object id, principal_type = "Group",
  # role_definition_name = the configured role, and scope = the CLUSTER id.
  #
  # principal_type = "Group" is a genuine fixed decision, not a passthrough:
  # inputs/schema.cue's #AksRbacRoleAssignment declares only `role` and
  # `groupObjectId`, so there is no config field for it and no other valid
  # value — these assignments are group-based by construction (the I-03 test).
  # Contrast modules/identity, which sets "ServicePrincipal" for UAMIs and
  # additionally needs skip_service_principal_aad_check; that flag is for
  # service principals only and is deliberately NOT set here.
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    cluster_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ContainerService/managedClusters/opencp-dev-aks"
    aks_rbac_role_assignments = [
      {
        role            = "Azure Kubernetes Service RBAC Cluster Admin"
        group_object_id = "11111111-1111-1111-1111-111111111111"
      },
    ]
  }

  assert {
    condition     = length(azurerm_role_assignment.aks_rbac) == 1
    error_message = "one azurerm_role_assignment must be created per access.aksRbacRoleAssignments[] entry"
  }

  assert {
    condition     = azurerm_role_assignment.aks_rbac["Azure Kubernetes Service RBAC Cluster Admin|11111111-1111-1111-1111-111111111111"].scope == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ContainerService/managedClusters/opencp-dev-aks"
    error_message = "scope must be the AKS CLUSTER id (PRD §8.6), not the resource group or subscription"
  }

  assert {
    condition     = azurerm_role_assignment.aks_rbac["Azure Kubernetes Service RBAC Cluster Admin|11111111-1111-1111-1111-111111111111"].role_definition_name == "Azure Kubernetes Service RBAC Cluster Admin"
    error_message = "role_definition_name must equal the configured role"
  }

  assert {
    condition     = azurerm_role_assignment.aks_rbac["Azure Kubernetes Service RBAC Cluster Admin|11111111-1111-1111-1111-111111111111"].principal_id == "11111111-1111-1111-1111-111111111111"
    error_message = "principal_id must equal the configured groupObjectId"
  }

  assert {
    condition     = azurerm_role_assignment.aks_rbac["Azure Kubernetes Service RBAC Cluster Admin|11111111-1111-1111-1111-111111111111"].principal_type == "Group"
    error_message = "principal_type must be \"Group\" — these are Entra group assignments, not service principals (PRD §8.6)"
  }
}

run "multiple_role_assignments_each_get_their_own_values" {
  # K-02, R-01 lesson: a single-entry list cannot distinguish "iterates the
  # configured list" from "emits one hardcoded assignment". Two entries with
  # deliberately DIFFERENT roles and group ids prove the for_each is real and
  # that values are not swapped between entries.
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    cluster_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-k02-rg/providers/Microsoft.ContainerService/managedClusters/opencp-k02-aks"
    aks_rbac_role_assignments = [
      {
        role            = "Azure Kubernetes Service RBAC Cluster Admin"
        group_object_id = "22222222-2222-2222-2222-222222222222"
      },
      {
        role            = "Azure Kubernetes Service RBAC Reader"
        group_object_id = "33333333-3333-3333-3333-333333333333"
      },
    ]
  }

  assert {
    condition     = length(azurerm_role_assignment.aks_rbac) == 2
    error_message = "two configured assignments must produce two resources"
  }

  assert {
    condition     = azurerm_role_assignment.aks_rbac["Azure Kubernetes Service RBAC Cluster Admin|22222222-2222-2222-2222-222222222222"].role_definition_name == "Azure Kubernetes Service RBAC Cluster Admin" && azurerm_role_assignment.aks_rbac["Azure Kubernetes Service RBAC Cluster Admin|22222222-2222-2222-2222-222222222222"].principal_id == "22222222-2222-2222-2222-222222222222"
    error_message = "entry 0 must carry ITS OWN role and group id, not another entry's or a hardcoded pair"
  }

  assert {
    condition     = azurerm_role_assignment.aks_rbac["Azure Kubernetes Service RBAC Reader|33333333-3333-3333-3333-333333333333"].role_definition_name == "Azure Kubernetes Service RBAC Reader" && azurerm_role_assignment.aks_rbac["Azure Kubernetes Service RBAC Reader|33333333-3333-3333-3333-333333333333"].principal_id == "33333333-3333-3333-3333-333333333333"
    error_message = "entry 1 must carry ITS OWN role and group id — proves the for_each is not hardcoded to the first entry"
  }

  assert {
    condition     = azurerm_role_assignment.aks_rbac["Azure Kubernetes Service RBAC Reader|33333333-3333-3333-3333-333333333333"].scope == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-k02-rg/providers/Microsoft.ContainerService/managedClusters/opencp-k02-aks"
    error_message = "scope must reflect a non-default var.cluster_id, not a hardcoded cluster id"
  }
}

run "empty_role_assignment_list_creates_no_assignments" {
  # K-02, contract corrected per adversarial review (finding 3): at the ROOT an
  # empty list is NOT legal — validation.tf hard-fails `access.enabled` with an
  # empty aksRbacRoleAssignments (negative fixture bad-access-empty-rbac.yaml,
  # run bad_access_empty_rbac_fails, added under R-22). So this run does NOT
  # describe the config contract; it pins a MODULE-REUSE property: the module
  # itself tolerates an empty list and emits zero resources rather than
  # erroring, which keeps it composable outside this root. Distinct from K-01's
  # count guard, which switches the whole module off.
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    cluster_id                = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ContainerService/managedClusters/opencp-dev-aks"
    aks_rbac_role_assignments = []
  }

  assert {
    condition     = length(azurerm_role_assignment.aks_rbac) == 0
    error_message = "an empty aksRbacRoleAssignments list must create no role assignments, not error"
  }
}

run "wiring_output_faithfully_echoes_the_real_resources" {
  # K-02, adversarial-review finding 2: the R-29 `wiring` output is the thing
  # root-level assertions read, so if IT lies, those assertions prove nothing.
  # Proven live at the time: hardcoding `assignment_count = 1`, or emitting a
  # literal "Group" for principal_types, or echoing `var.cluster_id` instead of
  # `ra.scope`, all left the full suite green — the root assertions could not
  # tell the difference. This run compares every wiring field against the REAL
  # resource attributes, so the indirection is no longer load-bearing on trust.
  #
  # HONEST LIMIT (measured across two review rounds; the first statement of it
  # here was itself incomplete and is corrected below).
  #
  # **No wiring field can be proven to come from the RESOURCE rather than from
  # an equal config-derived expression.** That is inherent to a plan-time mock
  # harness, not a weakness of these assertions: the reviewer tried to break it
  # with `command = apply` + `override_resource` forcing the real attribute away
  # from the config value, and Terraform kept the config-derived value in both
  # cases (`scope` is Required non-computed; `principal_type` is
  # Optional+Computed but config still wins). So these are genuine EQUIVALENT
  # MUTANTS — unkillable by construction.
  #
  # What IS proven: `assignment_count`, `roles` and `principal_ids` are not
  # CONSTANTS (mutating them to literals is caught). What is NOT provable:
  # `scopes` and `principal_types` cannot even be shown non-constant, because
  # the real value genuinely IS a constant (`var.cluster_id` / "Group"); and
  # `roles`/`principal_ids` can equally be sourced from `split("|", k)` on the
  # content key rather than from the resource, undetectably.
  #
  # Causality worth recording: the F5 content-key change (`"${role}|${group}"`)
  # is what widened this residual from 2 fields to 4 — a fix in one dimension
  # enlarged an equivalent-mutant class in another. Safety still wins (a
  # positional key risks destroying live cluster-admin assignments on reorder),
  # but the trade is real and should be visible, not discovered a third time.
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    cluster_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-k02-wiring-rg/providers/Microsoft.ContainerService/managedClusters/opencp-k02-wiring-aks"
    aks_rbac_role_assignments = [
      {
        role            = "Azure Kubernetes Service RBAC Admin"
        group_object_id = "55555555-5555-5555-5555-555555555555"
      },
      {
        role            = "Azure Kubernetes Service RBAC Writer"
        group_object_id = "66666666-6666-6666-6666-666666666666"
      },
    ]
  }

  assert {
    condition     = output.wiring.assignment_count == length(azurerm_role_assignment.aks_rbac)
    error_message = "wiring.assignment_count must be derived from the real resource count, not a literal"
  }

  assert {
    condition     = output.wiring.scopes == { for k, ra in azurerm_role_assignment.aks_rbac : k => ra.scope }
    error_message = "wiring.scopes must echo the real resources' scope attribute — NOTE: cannot discriminate the var.cluster_id substitution (equivalent mutant, see HONEST LIMIT above); kept for symmetry and for regression value if scope ever stops equalling the input"
  }

  assert {
    condition     = output.wiring.roles == { for k, ra in azurerm_role_assignment.aks_rbac : k => ra.role_definition_name }
    error_message = "wiring.roles must echo the real resources' role_definition_name"
  }

  assert {
    condition     = output.wiring.principal_ids == { for k, ra in azurerm_role_assignment.aks_rbac : k => ra.principal_id }
    error_message = "wiring.principal_ids must echo the real resources' principal_id"
  }

  assert {
    condition     = output.wiring.principal_types == { for k, ra in azurerm_role_assignment.aks_rbac : k => ra.principal_type }
    error_message = "wiring.principal_types must echo the real resources' principal_type — NOTE: cannot discriminate a literal \"Group\" (equivalent mutant, see HONEST LIMIT above); kept for symmetry and for regression value if principal_type ever becomes configurable"
  }
}

run "conditional_access_absent_when_disabled" {
  # K-03 (DL-8, the safety-critical half): CA is automated but **disabled by
  # default**. Written BEFORE azuread_conditional_access_policy.this exists —
  # expected red first. This run is the one that matters most: a CA policy
  # created when the operator did not ask for it can lock every admin out of
  # the cluster's Entra app.
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    cluster_id                 = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ContainerService/managedClusters/opencp-dev-aks"
    aks_rbac_role_assignments  = []
    conditional_access_enabled = false
  }

  assert {
    condition     = length(azuread_conditional_access_policy.this) == 0
    error_message = "conditionalAccess.enabled=false must create NO policy (DL-8: disabled by default)"
  }
}

run "conditional_access_is_report_only_with_target_app_and_group" {
  # K-03: R-3 verified against the pinned azuread 3.9.0 (isolated scratch-dir
  # probe) — display_name/state are required attributes; conditions requires
  # client_app_types plus min-1 `applications` and `users` blocks;
  # grant_controls takes operator + built_in_controls. Every name PRD §8.6
  # states matches the real schema; no drift, no azapi fallback.
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    cluster_id                       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ContainerService/managedClusters/opencp-dev-aks"
    aks_rbac_role_assignments        = []
    conditional_access_enabled       = true
    conditional_access_policy_name   = "openCP-AKS-require-compliant-device"
    conditional_access_state         = "enabledForReportingButNotEnforced"
    conditional_access_group_id      = "77777777-7777-7777-7777-777777777777"
    conditional_access_target_app_id = "6dae42f8-4368-4678-94ff-3960e28e3630"
  }

  assert {
    condition     = length(azuread_conditional_access_policy.this) == 1
    error_message = "conditionalAccess.enabled=true must create exactly one policy"
  }

  assert {
    condition     = azuread_conditional_access_policy.this[0].state == "enabledForReportingButNotEnforced"
    error_message = "state must be report-only (DL-8) — an enforced policy can lock admins out of the cluster's Entra app"
  }

  assert {
    condition     = azuread_conditional_access_policy.this[0].display_name == "openCP-AKS-require-compliant-device"
    error_message = "display_name must equal the configured policyName"
  }

  assert {
    condition     = join(",", azuread_conditional_access_policy.this[0].conditions[0].applications[0].included_applications) == "6dae42f8-4368-4678-94ff-3960e28e3630"
    error_message = "conditions.applications.included_applications must be exactly [targetAppId] (PRD §8.6)"
  }

  assert {
    condition     = join(",", azuread_conditional_access_policy.this[0].conditions[0].users[0].included_groups) == "77777777-7777-7777-7777-777777777777"
    error_message = "conditions.users.included_groups must be exactly [includeGroupObjectId]"
  }

  assert {
    condition     = join(",", azuread_conditional_access_policy.this[0].conditions[0].client_app_types) == "all"
    error_message = "conditions.client_app_types must be [\"all\"] (PRD §8.6)"
  }

  assert {
    condition     = azuread_conditional_access_policy.this[0].grant_controls[0].operator == "OR" && join(",", azuread_conditional_access_policy.this[0].grant_controls[0].built_in_controls) == "compliantDevice"
    error_message = "grant_controls must be operator=OR with built_in_controls=[\"compliantDevice\"] (PRD §8.6)"
  }
}

run "conditional_access_fields_read_vars_not_hardcoded" {
  # K-03, R-01 lesson applied per-attribute: the run above uses PRD's own stated
  # values (the report-only state, the documented AKS server app id), so it
  # cannot distinguish "reads config" from "hardcoded to PRD's values". This
  # run supplies deliberately DISTINCT values for every one of the five
  # config-driven fields.
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    cluster_id                       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-k03-rg/providers/Microsoft.ContainerService/managedClusters/opencp-k03-aks"
    aks_rbac_role_assignments        = []
    conditional_access_enabled       = true
    conditional_access_policy_name   = "opencp-k03-distinct-policy"
    conditional_access_state         = "disabled"
    conditional_access_group_id      = "88888888-8888-8888-8888-888888888888"
    conditional_access_target_app_id = "99999999-9999-9999-9999-999999999999"
  }

  assert {
    condition     = azuread_conditional_access_policy.this[0].display_name == "opencp-k03-distinct-policy" && azuread_conditional_access_policy.this[0].state == "disabled"
    error_message = "display_name and state must reflect non-default config values, not always emit PRD's stated ones"
  }

  assert {
    condition     = join(",", azuread_conditional_access_policy.this[0].conditions[0].applications[0].included_applications) == "99999999-9999-9999-9999-999999999999" && join(",", azuread_conditional_access_policy.this[0].conditions[0].users[0].included_groups) == "88888888-8888-8888-8888-888888888888"
    error_message = "targetAppId and includeGroupObjectId must reflect non-default values, not be hardcoded"
  }
}

run "conditional_access_state_defaults_to_report_only_at_module_level" {
  # K-03 (adversarial-review finding 2): the MODULE's own report-only default
  # had zero coverage — every other run passes `conditional_access_state`
  # explicitly, so mutating the default to the enforcing "enabled" left the
  # whole suite green. On the repo's highest-blast-radius resource that is the
  # one default that must never drift. This run omits it entirely.
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    cluster_id                       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-k03-default-rg/providers/Microsoft.ContainerService/managedClusters/opencp-k03-default-aks"
    aks_rbac_role_assignments        = []
    conditional_access_enabled       = true
    conditional_access_policy_name   = "opencp-k03-default-policy"
    conditional_access_group_id      = "cccccccc-1111-2222-3333-444444444444"
    conditional_access_target_app_id = "dddddddd-1111-2222-3333-444444444444"
    # conditional_access_state DELIBERATELY OMITTED — relying on the default.
  }

  assert {
    condition     = azuread_conditional_access_policy.this[0].state == "enabledForReportingButNotEnforced"
    error_message = "omitting conditional_access_state must default to REPORT-ONLY, never to an enforced policy (DL-8)"
  }
}

run "module_rejects_conditional_access_with_null_ids" {
  # K-03 (review finding 8): proves the module-level guard, not the root's.
  # A standalone reuse with CA on and null ids used to plan cleanly, because
  # the azuread provider accepts `included_applications = [null]`.
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    cluster_id                 = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-k03-null-rg/providers/Microsoft.ContainerService/managedClusters/opencp-k03-null-aks"
    aks_rbac_role_assignments  = []
    conditional_access_enabled = true
    # policy_name / group_id / target_app_id deliberately OMITTED (all null).
  }

  expect_failures = [azuread_conditional_access_policy.this]
}

run "module_rejects_the_enforcing_state" {
  # K-03 (review round-2 finding 1): the module's own `validation {}` on
  # conditional_access_state had ZERO coverage — neutering it, or widening it
  # to admit "enabled", left the suite fully green, because no module run ever
  # passed an illegal state and at root validation.tf fires first. This is the
  # MODULE-boundary half of the DL-8 guarantee that "enabled" is unreachable.
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    cluster_id                       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-k03-enum-rg/providers/Microsoft.ContainerService/managedClusters/opencp-k03-enum-aks"
    aks_rbac_role_assignments        = []
    conditional_access_enabled       = true
    conditional_access_policy_name   = "opencp-k03-enum-policy"
    conditional_access_group_id      = "eeeeeeee-1111-2222-3333-444444444444"
    conditional_access_target_app_id = "ffffffff-1111-2222-3333-444444444444"
    conditional_access_state         = "enabled"
  }

  expect_failures = [var.conditional_access_state]
}

run "module_rejects_ca_missing_group_id_only" {
  # K-03 (review round-2 finding 2): the lifecycle precondition's three clauses
  # were only ever tested JOINTLY — the null-ids run omits all three, so any one
  # surviving clause still fires and each could be dropped individually with the
  # suite green. R-22's precedent is one negative case per required key; these
  # three runs each supply two ids and omit exactly one.
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    cluster_id                       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-k03-g-rg/providers/Microsoft.ContainerService/managedClusters/opencp-k03-g-aks"
    aks_rbac_role_assignments        = []
    conditional_access_enabled       = true
    conditional_access_policy_name   = "opencp-k03-g-policy"
    conditional_access_target_app_id = "ffffffff-1111-2222-3333-444444444444"
    # conditional_access_group_id deliberately OMITTED (null).
  }

  expect_failures = [azuread_conditional_access_policy.this]
}

run "module_rejects_ca_missing_target_app_only" {
  # K-03 (review round-2 finding 2): second of three.
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    cluster_id                     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-k03-a-rg/providers/Microsoft.ContainerService/managedClusters/opencp-k03-a-aks"
    aks_rbac_role_assignments      = []
    conditional_access_enabled     = true
    conditional_access_policy_name = "opencp-k03-a-policy"
    conditional_access_group_id    = "eeeeeeee-1111-2222-3333-444444444444"
    # conditional_access_target_app_id deliberately OMITTED (null).
  }

  expect_failures = [azuread_conditional_access_policy.this]
}

run "module_rejects_ca_missing_policy_name_only" {
  # K-03 (review round-2 finding 2): third of three.
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    cluster_id                       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-k03-p-rg/providers/Microsoft.ContainerService/managedClusters/opencp-k03-p-aks"
    aks_rbac_role_assignments        = []
    conditional_access_enabled       = true
    conditional_access_group_id      = "eeeeeeee-1111-2222-3333-444444444444"
    conditional_access_target_app_id = "ffffffff-1111-2222-3333-444444444444"
    # conditional_access_policy_name deliberately OMITTED (null).
  }

  expect_failures = [azuread_conditional_access_policy.this]
}

run "outputs_expose_real_rbac_ids_and_ca_policy_id" {
  # K-04: written BEFORE the real outputs exist — expected red first. Replaces
  # the "MOCK-rbac_assignment_id" literal that has stood since A-03. PRD §8.6
  # Exports: "RBAC assignment ids; CA policy id (if created)".
  #
  # rbac_assignment_ids is a LIST (matching its plural name and the MOCK shape
  # the root output already consumes), ordered by the content key.
  #
  # NOTE: the `sort()` in the output is REDUNDANT — Terraform's `keys()` already
  # returns keys in lexical order, so removing it is an equivalent mutant, not a
  # coverage gap. It stays as belt-and-braces. (An earlier version of this
  # comment claimed sort() was what made the ordering deterministic and that
  # "unordered map iteration would churn the report output"; both are false for
  # HCL.)
  #
  # apply + override_resource because resource ids are computed and unknown at
  # plan time even under mock_provider (same H-03/I-12 chained-id situation),
  # and these assertions check EXACT ids rather than merely non-null — the
  # I-12 lesson that a `!= null` output assertion stays trivially true under a
  # real wiring bug.
  command = apply

  override_resource {
    target = azurerm_role_assignment.aks_rbac["Azure Kubernetes Service RBAC Cluster Admin|55555555-aaaa-bbbb-cccc-666666666666"]
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-k04-rg/providers/Microsoft.ContainerService/managedClusters/opencp-k04-aks/providers/Microsoft.Authorization/roleAssignments/aaaaaaaa-0000-0000-0000-000000000001"
    }
  }

  override_resource {
    target = azurerm_role_assignment.aks_rbac["Azure Kubernetes Service RBAC Reader|77777777-aaaa-bbbb-cccc-888888888888"]
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-k04-rg/providers/Microsoft.ContainerService/managedClusters/opencp-k04-aks/providers/Microsoft.Authorization/roleAssignments/aaaaaaaa-0000-0000-0000-000000000002"
    }
  }

  override_resource {
    target = azuread_conditional_access_policy.this[0]
    values = {
      id = "cccccccc-0000-0000-0000-000000000003"
    }
  }

  module {
    source = "./modules/access"
  }

  variables {
    cluster_id                       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-k04-rg/providers/Microsoft.ContainerService/managedClusters/opencp-k04-aks"
    conditional_access_enabled       = true
    conditional_access_policy_name   = "opencp-k04-policy"
    conditional_access_group_id      = "11111111-aaaa-bbbb-cccc-222222222222"
    conditional_access_target_app_id = "33333333-aaaa-bbbb-cccc-444444444444"
    aks_rbac_role_assignments = [
      {
        role            = "Azure Kubernetes Service RBAC Cluster Admin"
        group_object_id = "55555555-aaaa-bbbb-cccc-666666666666"
      },
      {
        role            = "Azure Kubernetes Service RBAC Reader"
        group_object_id = "77777777-aaaa-bbbb-cccc-888888888888"
      },
    ]
  }

  assert {
    condition     = length(output.rbac_assignment_ids) == 2
    error_message = "rbac_assignment_ids must expose one id per created role assignment"
  }

  assert {
    condition = output.rbac_assignment_ids == [
      "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-k04-rg/providers/Microsoft.ContainerService/managedClusters/opencp-k04-aks/providers/Microsoft.Authorization/roleAssignments/aaaaaaaa-0000-0000-0000-000000000001",
      "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-k04-rg/providers/Microsoft.ContainerService/managedClusters/opencp-k04-aks/providers/Microsoft.Authorization/roleAssignments/aaaaaaaa-0000-0000-0000-000000000002",
    ]
    error_message = "rbac_assignment_ids must be the REAL resource ids, in deterministic content-key order (Cluster Admin before Reader), not MOCK literals"
  }

  assert {
    condition     = output.ca_policy_id == "cccccccc-0000-0000-0000-000000000003"
    error_message = "ca_policy_id must be the real azuread_conditional_access_policy id"
  }
}

run "ca_policy_id_is_null_when_no_policy_is_created" {
  # K-04: PRD §8.6 says "CA policy id (**if created**)". With CA off the output
  # must be null rather than erroring on an empty count index — the same
  # soft-absence shape as I-04's apiServerSubnet and I-09's oms_agent.
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    cluster_id                 = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-k04-rg/providers/Microsoft.ContainerService/managedClusters/opencp-k04-aks"
    aks_rbac_role_assignments  = []
    conditional_access_enabled = false
  }

  assert {
    condition     = output.ca_policy_id == null
    error_message = "ca_policy_id must be null when no policy is created, not an error"
  }

  assert {
    condition     = output.rbac_assignment_ids == []
    error_message = "rbac_assignment_ids must be an empty list when no assignments exist, not null or a MOCK literal"
  }
}
