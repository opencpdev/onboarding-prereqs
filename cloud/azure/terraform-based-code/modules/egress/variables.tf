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

variable "firewall_name" {
  description = "Azure Firewall name (from egress.firewallName)."
  type        = string
}

variable "firewall_subnet_id" {
  description = "Id of the reserved AzureFirewallSubnet (from the network module)."
  type        = string
}

variable "route_table_name" {
  description = "Egress route table name (from egress.routeTable)."
  type        = string
}

variable "associate_subnet_ids" {
  description = "Map of subnet name -> subnet id to associate with the egress route table (from egress.associateSubnets)."
  type        = map(string)
  default     = {}
}
