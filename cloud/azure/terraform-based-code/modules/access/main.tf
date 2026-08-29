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
