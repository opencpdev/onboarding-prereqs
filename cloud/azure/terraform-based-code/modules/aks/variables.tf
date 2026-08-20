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
