# =============================================================================
# modules/identity/variables.tf — module inputs (Epic G).
# =============================================================================

variable "resource_group_name" {
  description = "Resource group for the identities (from config.resourceGroup)."
  type        = string
}

variable "location" {
  description = "Azure region (from config.location)."
  type        = string
}

variable "control_plane_uami_name" {
  description = "Control-plane UAMI name (from identity.controlPlaneUami)."
  type        = string
}

variable "kubelet_uami_name" {
  description = "Kubelet UAMI name (from identity.kubeletUami)."
  type        = string
}

variable "vnet_id" {
  description = "VNet resource id to scope the Network Contributor assignment to (from the network module, DL-4)."
  type        = string
}
