# =============================================================================
# modules/access/main.tf — access + zero-trust level (PRD §8.6). K-02: the AKS
# RBAC role assignments; the optional report-only Conditional Access policy
# lands in K-03.
#
# K-01 (`count` guard, Acceptance "disabled => none"): this module is only ever
# instantiated when `access.enabled` — the guard is `count` on the module CALL
# in ../../main.tf, NOT an internal count on each resource. Same decision, and
# same wording, as modules/egress records for H-01 and modules/bastion for
# J-01. Consequences:
#   - no internal count guards are needed or wanted here;
#   - "disabled => none" is therefore a ROOT-level property, covered by
#     tests/root_dispatch.tftest.hcl rather than this module's own test file.
# Until K-02 below, that guard gated a module with zero resources, so the
# acceptance held only trivially; it now gates real role assignments.
# =============================================================================

# K-02: one assignment per access.aksRbacRoleAssignments[] entry, scoped to the
# CLUSTER (PRD §8.6) — not the resource group or subscription, so cluster-admin
# rights cannot leak beyond the cluster.
#
# principal_type = "Group" is a genuine fixed decision, not an ignored config
# field (the I-03 test): inputs/schema.cue's #AksRbacRoleAssignment declares
# only `role` and `groupObjectId`, and there is no other valid value — these
# assignments are group-based by construction. Deliberately NO
# skip_service_principal_aad_check here: that flag exists to tolerate AAD
# replication lag for freshly-created SERVICE PRINCIPALS (modules/identity sets
# it for exactly that reason, R-01/R-5) and is meaningless for a pre-existing
# Entra group.
resource "azurerm_role_assignment" "aks_rbac" {
  # Keyed on CONTENT, not position (adversarial-review finding 5). A positional
  # key (`tostring(idx)`, the modules/identity precedent) makes assignment
  # identity depend on list ORDER: removing or reordering an entry in
  # input.yaml re-keys every later entry, destroying and recreating unrelated
  # assignments. For cluster-admin RBAC that is a momentary privilege drop on a
  # live cluster, so this module deliberately diverges from that precedent.
  for_each = { for ra in var.aks_rbac_role_assignments : "${ra.role}|${ra.group_object_id}" => ra }

  scope                = var.cluster_id
  role_definition_name = each.value.role
  principal_id         = each.value.group_object_id
  principal_type       = "Group"
}

# K-03 (DL-8): optional Conditional Access policy, **disabled by default and
# report-only**. This is the one resource in the repo that can lock admins out
# of the cluster's Entra app, so both halves of DL-8 are load-bearing:
#
#   - DISABLED BY DEFAULT — `var.conditional_access_enabled` defaults to false
#     and the resource is count-gated on it. Note this is an INTERNAL count,
#     unlike K-01's module-level guard: CA is a sub-feature of an enabled
#     access level, not a level of its own.
#   - NEVER ENFORCED — `var.conditional_access_state` defaults to
#     "enabledForReportingButNotEnforced". It IS a real config passthrough
#     (schema.cue declares `state?`), but the enforcing value "enabled" is
#     deliberately UNREACHABLE by configuration: inputs/schema.cue and
#     validation.tf both admit only the two non-enforcing states, and
#     policy/access.rego denies an enforced policy outright as defense in depth
#     against a hand-edited plan.
#
#     Correction (adversarial review): this comment previously claimed an
#     "advisory check warns whenever it departs from report-only". **No such
#     check existed** — and that fiction was the whole justification for
#     treating `state` as an unconstrained passthrough, while `state: enabled`
#     sailed through validate and test silently AND was guaranteed to fail the
#     OPA gate later. Narrowing the enum is the real guard; the sentence that
#     described a guard that did not exist is gone.
#
# R-3 verified against the pinned azuread 3.9.0 (isolated scratch-dir probe):
# display_name/state required; conditions requires client_app_types plus min-1
# `applications` and `users` blocks; grant_controls takes operator +
# built_in_controls. Every name PRD §8.6 states matches exactly — no drift.
resource "azuread_conditional_access_policy" "this" {
  count = var.conditional_access_enabled ? 1 : 0

  display_name = var.conditional_access_policy_name
  state        = var.conditional_access_state

  conditions {
    # "all" per PRD §8.6 — a narrower set would leave client types unprotected.
    # No config field exists for it and no other value is intended (I-03 test).
    client_app_types = ["all"]

    applications {
      included_applications = [var.conditional_access_target_app_id]
    }

    users {
      included_groups = [var.conditional_access_group_id]
    }
  }

  grant_controls {
    operator          = "OR"
    built_in_controls = ["compliantDevice"]
  }

  # K-03 (review finding 8): cross-variable guard, which a `validation {}` block
  # on a single variable cannot express. The ROOT already rejects this in
  # validation.tf, but a standalone reuse of this module would plan CLEANLY
  # with null ids — the azuread provider does NOT reject
  # `included_applications = [null]` (proven by the reviewer). This makes the
  # module safe on its own terms, matching K-02's module-reuse caveat.
  lifecycle {
    precondition {
      condition     = var.conditional_access_group_id != null && var.conditional_access_target_app_id != null && var.conditional_access_policy_name != null
      error_message = "conditional_access_enabled = true requires conditional_access_policy_name, conditional_access_group_id and conditional_access_target_app_id — a null id would create a policy targeting nothing."
    }
  }
}
