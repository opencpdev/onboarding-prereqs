# =============================================================================
# modules/access/variables.tf — module inputs (Epic K).
# =============================================================================

variable "cluster_id" {
  description = "AKS cluster resource id (from the aks module's cluster_id output, I-12). RBAC assignments are scoped to this — PRD §8.6."
  type        = string
}

variable "aks_rbac_role_assignments" {
  description = "AKS RBAC assignments (from access.aksRbacRoleAssignments[]): each entry grants an Entra group a role on the cluster. At the ROOT an empty list is NOT legal — validation.tf hard-fails access.enabled with one (fixture bad-access-empty-rbac.yaml, R-22). The `default = []` here is a module-reuse affordance, not the config contract."
  type = list(object({
    role            = string
    group_object_id = string
  }))
  default = []
}
