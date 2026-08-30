# =============================================================================
# modules/access/outputs.tf — all real as of K-04 (PRD §8.6 Exports: RBAC
# assignment ids; CA policy id if created), plus the K-02/K-03 pass-through
# wiring output below.
#
# (This header previously still carried the A-03 "MOCK outputs … do not build
# on these values" text, which was false once K-04 landed — root outputs.tf
# does build on them. Every sibling dropped that header on going real:
# network F-04, identity G-04, egress H-04, aks I-12, bastion J-04. Only
# modules/remote_dns legitimately still carries it, pending Epic L.)
# =============================================================================
# K-04: real resource attribute references (PRD §8.6 Exports: "RBAC assignment
# ids; CA policy id (if created)") — replaces the "MOCK-rbac_assignment_id"
# literal that stood here from A-03 until K-02/K-03 gave this module real
# resources.
#
# A LIST, matching the plural name and the shape root outputs.tf already
# consumes, ordered by the content key.
#
# Correction (adversarial review): the `sort()` is REDUNDANT and the reason
# first recorded here was wrong. Terraform's `keys()` already returns keys in
# lexical order, so removing `sort()` is a no-op — it stays only as
# belt-and-braces, and it is NOT what makes the ordering deterministic. The
# earlier claim that "map iteration order is unspecified" is false for HCL.
output "rbac_assignment_ids" {
  value = [for k in sort(keys(azurerm_role_assignment.aks_rbac)) : azurerm_role_assignment.aks_rbac[k].id]
}

# "if created" per PRD §8.6 — null rather than an error when CA is off, the
# same soft-absence shape as I-04's apiServerSubnet and I-09's oms_agent.
#
# RESIDUAL (review finding 4, disclosed rather than guessed): azuread 3.9.0
# exposes BOTH `id` and `object_id` on this resource. `id` is what PRD §8.6
# names, and a wrong-attribute mutation is caught — but which of the two is the
# bare GUID an operator pastes into Entra/Graph CANNOT be verified under
# mock_provider, and the test overrides `id` with a GUID-shaped literal, which
# bakes that assumption in without validating it. If an operator reports the
# reported id is unusable, export `object_id` instead (or as well); the fix is
# one line and the tests will still hold.
output "ca_policy_id" {
  value = try(azuread_conditional_access_policy.this[0].id, null)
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
