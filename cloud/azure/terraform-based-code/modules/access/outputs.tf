# =============================================================================
# modules/access/outputs.tf — MOCK outputs (temporary, per operator request).
# Real outputs (resource attribute references) land here in the module's own
# Tracker epic — see ../../../prd-and-tracker-files/terraform/Tracker.md and
# PRD §8's per-level Exports list, which these names/shapes mirror. Replace
# entirely once the module has real resources; do not build on these values.
# =============================================================================
output "rbac_assignment_ids" {
  value = ["MOCK-rbac_assignment_id"]
}

# R-29 pattern: a `terraform test` assert can only read a module's DECLARED
# outputs, never its internal resource attributes, when the module is exercised
# through root main.tf. This module's own tests hand-supply cluster_id and the
# assignment list, so they prove the RESOURCES but can never prove main.tf's
# WIRING. These echo the config-derived values back off the REAL resources so
# root_dispatch.tftest.hcl can assert the wiring — added up front here rather
# than retrofitted, since R-29 found 30 of 57 root passthroughs silently
# accepting wrong values when this was left until later.
#
# GUARANTEE LIMIT — read this before trusting the phrase "off the REAL
# resources": several fields here cannot be proven to come from the resource
# rather than from an equal config-derived expression, because the two values
# are identical by construction. See the HONEST LIMIT note in
# tests/access.tftest.hcl's `wiring_output_faithfully_echoes_the_real_resources`
# for exactly which fields and why.
output "wiring" {
  value = {
    scopes           = { for k, ra in azurerm_role_assignment.aks_rbac : k => ra.scope }
    roles            = { for k, ra in azurerm_role_assignment.aks_rbac : k => ra.role_definition_name }
    principal_ids    = { for k, ra in azurerm_role_assignment.aks_rbac : k => ra.principal_id }
    principal_types  = { for k, ra in azurerm_role_assignment.aks_rbac : k => ra.principal_type }
    assignment_count = length(azurerm_role_assignment.aks_rbac)

    # K-03 (DL-8): `ca_policy_count` is the end-to-end proof that CA is absent
    # when disabled — the root cannot see the count-gated resource otherwise.
    ca_policy_count = length(azuread_conditional_access_policy.this)
    ca_state        = try(azuread_conditional_access_policy.this[0].state, null)
    ca_display_name = try(azuread_conditional_access_policy.this[0].display_name, null)
    ca_target_app   = try(azuread_conditional_access_policy.this[0].conditions[0].applications[0].included_applications, null)
    ca_group        = try(azuread_conditional_access_policy.this[0].conditions[0].users[0].included_groups, null)
  }
}
