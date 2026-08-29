# =============================================================================
# modules/bastion/variables.tf — module inputs (Epic J).
# =============================================================================

variable "resource_group_name" {
  description = "Resource group for bastion resources (from config.resourceGroup)."
  type        = string
}

variable "location" {
  description = "Azure region (from config.location)."
  type        = string
}

variable "public_ip_name" {
  description = "Bastion public IP name (from bastion.publicIp)."
  type        = string
}
