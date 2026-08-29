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

# ---- J-03: the Bastion host ------------------------------------------------

variable "bastion_name" {
  description = "Bastion host name (from bastion.name)."
  type        = string
}

variable "sku" {
  description = "Bastion SKU (from bastion.sku). Standard or Premium — Basic/Developer do not support tunneling (DL-7). Default matches the PRD §8.5 decision when the config omits it."
  type        = string
  default     = "Standard"
}

variable "tunneling_enabled" {
  description = "Enable native client tunneling (from bastion.enableTunneling) — required for the node-SSH-over-Bastion path (DL-7). Default matches the PRD §8.5 decision when the config omits it."
  type        = bool
  default     = true
}

variable "bastion_subnet_id" {
  description = "Id of the reserved AzureBastionSubnet (from the network module). Azure rejects any other subnet name for a Bastion host."
  type        = string
}
