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

variable "vnet_name" {
  description = "Virtual network name (from network.vnet.name)."
  type        = string
}

variable "vnet_address_prefixes" {
  description = "VNet address space, one or more CIDR prefixes (from network.vnet.addressPrefixes, DL-3)."
  type        = list(string)
}

variable "subnets" {
  description = "network.subnets[] — delegation is set only for delegated subnets (DL-5)."
  type = list(object({
    name           = string
    address_prefix = string
    delegation     = optional(string)
  }))
  default = []
}
