# =============================================================================
# modules/egress/variables.tf — module inputs (Epic H).
# =============================================================================

variable "resource_group_name" {
  description = "Resource group for egress resources (from config.resourceGroup)."
  type        = string
}

variable "location" {
  description = "Azure region (from config.location)."
  type        = string
}

variable "firewall_public_ip_name" {
  description = "Firewall public IP name (from egress.firewallPublicIp)."
  type        = string
}
