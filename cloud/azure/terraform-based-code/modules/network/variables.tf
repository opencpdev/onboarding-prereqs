# =============================================================================
# modules/network/variables.tf — module inputs (Epic F).
# =============================================================================

variable "resource_group_name" {
  description = "Resource group name for all network resources (from config.resourceGroup)."
  type        = string
}

variable "location" {
  description = "Azure region (from config.location)."
  type        = string
}
