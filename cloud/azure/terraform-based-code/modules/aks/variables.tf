# =============================================================================
# modules/aks/variables.tf — module inputs (Epic I).
# =============================================================================

variable "resource_group_name" {
  description = "Resource group for the cluster (from config.resourceGroup)."
  type        = string
}

variable "location" {
  description = "Azure region (from config.location)."
  type        = string
}

variable "cluster_name" {
  description = "AKS cluster name (from aks.name)."
  type        = string
}

variable "dns_prefix" {
  description = "DNS prefix, required even for private clusters (from aks.dnsPrefix)."
  type        = string
}

variable "kubernetes_version" {
  description = "Kubernetes version (from aks.kubernetesVersion)."
  type        = string
}

variable "sku_tier" {
  description = "AKS SKU tier (from aks.tier)."
  type        = string
  default     = "Standard"
}

variable "node_vm_size" {
  description = "System node pool VM size (from aks.nodeVmSize)."
  type        = string
}

variable "node_count" {
  description = "Initial node count (from aks.nodeCount)."
  type        = number
}

variable "zones" {
  description = "Availability zones for the node pool (from aks.zones, as strings)."
  type        = list(string)
}

variable "max_pods" {
  description = "Max pods per node (from aks.maxPods)."
  type        = number
}

variable "node_subnet_id" {
  description = "Node subnet id (from the network module, keyed by aks.nodeSubnet)."
  type        = string
}

variable "autoscaling_enabled" {
  description = "Enable node pool autoscaling (from aks.autoscaler.enabled)."
  type        = bool
  default     = false
}

variable "autoscaling_min_count" {
  description = "Autoscaler minimum node count (from aks.autoscaler.minCount)."
  type        = number
  default     = null
}

variable "autoscaling_max_count" {
  description = "Autoscaler maximum node count (from aks.autoscaler.maxCount)."
  type        = number
  default     = null
}
