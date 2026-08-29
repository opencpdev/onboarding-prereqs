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

# ---- K-03: optional Conditional Access policy (DL-8) -----------------------

variable "conditional_access_enabled" {
  description = "Create the Conditional Access policy (from access.conditionalAccess.enabled). Defaults to FALSE — DL-8 requires CA be automated but disabled by default."
  type        = bool
  default     = false
}

variable "conditional_access_policy_name" {
  description = "CA policy display name (from access.conditionalAccess.policyName)."
  type        = string
  default     = null
}

variable "conditional_access_state" {
  # K-03: the `validation {}` below is the ENUM guard — it is what makes the
  # enforcing state unreachable at the MODULE boundary, independently of
  # validation.tf (which fires first at root and would otherwise shadow it).
  # NOTE: the separate null-id guard lives in main.tf as a resource
  # `lifecycle { precondition }`, because a `validation {}` block cannot see
  # other variables. Do not conflate the two.
  description = "CA policy state (from access.conditionalAccess.state). Defaults to report-only per DL-8. Only the two NON-ENFORCING states are accepted — inputs/schema.cue and validation.tf both exclude the enforcing \"enabled\" value (NG-4 lockout risk), and policy/access.rego denies it outright. (An earlier version of this description claimed an advisory check warned on departures from report-only; no such check existed.)"
  type        = string
  default     = "enabledForReportingButNotEnforced"

  validation {
    condition     = contains(["enabledForReportingButNotEnforced", "disabled"], var.conditional_access_state)
    error_message = "conditional_access_state must be \"enabledForReportingButNotEnforced\" or \"disabled\" — the enforcing \"enabled\" state is deliberately unreachable (DL-8/NG-4 lockout risk)."
  }
}

variable "conditional_access_group_id" {
  description = "Entra group object id the policy applies to (from access.conditionalAccess.includeGroupObjectId)."
  type        = string
  default     = null
}

variable "conditional_access_target_app_id" {
  description = "Target application id — the AKS Entra Server app (from access.conditionalAccess.targetAppId). PRD §8.6: VERIFY this per tenant."
  type        = string
  default     = null
}
