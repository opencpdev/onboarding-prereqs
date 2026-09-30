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

# ---- I-03: network_profile ---------------------------------------------

variable "network_plugin" {
  description = "Azure CNI (from aks.networkPlugin); defaults to the PRD §8.4 architecture decision (\"azure\") when the config omits it."
  type        = string
  default     = "azure"
}

variable "network_plugin_mode" {
  description = "CNI Overlay mode (from aks.networkPluginMode); defaults to the PRD §8.4 decision (\"overlay\") when the config omits it."
  type        = string
  default     = "overlay"
}

variable "network_data_plane" {
  description = "Data plane (from aks.networkDataplane); defaults to the PRD §8.4 decision (\"cilium\") when the config omits it."
  type        = string
  default     = "cilium"
}

variable "pod_cidr" {
  description = "Pod CIDR (from aks.podCidr)."
  type        = string
}

variable "service_cidr" {
  description = "Service CIDR (from aks.serviceCidr)."
  type        = string
}

variable "dns_service_ip" {
  description = "Cluster DNS service IP, must lie inside service_cidr (from aks.dnsServiceIp)."
  type        = string
}

variable "outbound_type" {
  description = "DERIVED from local.egress_present (B-02/local.outbound_type), not authored — I-11 wires the cross-module value."
  type        = string
}

# ---- I-04: private cluster + system DNS + API Server VNet Integration ---

variable "apiserver_subnet_id" {
  description = "API server subnet id (from aks.apiServerSubnet, resolved to a real subnet id); null/empty deliberately disables VNet Integration (PRD §9)."
  type        = string
  default     = null
}

# ---- I-05: managed Azure AD RBAC -----------------------------------------

variable "enable_azure_rbac" {
  description = "Enable Azure RBAC for Kubernetes authorization (from aks.enableAzureRbac); defaults to the PRD §8.4 decision (true) when the config omits it."
  type        = bool
  default     = true
}

variable "admin_group_object_ids" {
  description = "Entra group object ids granted cluster-admin via managed AAD (from aks.aadAdminGroupObjectIds)."
  type        = list(string)
  default     = []
}

# ---- I-06: user-assigned identity + kubelet identity (DL-4, R-5) --------

variable "control_plane_uami_id" {
  description = "Control-plane UAMI id (from the identity module's cp_uami_id output)."
  type        = string
}

variable "kubelet_uami_id" {
  description = "Kubelet UAMI id (from the identity module's kubelet_uami_id output)."
  type        = string
}

variable "kubelet_uami_client_id" {
  description = "Kubelet UAMI client id (from the identity module's kubelet_uami_client_id output)."
  type        = string
}

variable "kubelet_uami_object_id" {
  description = "Kubelet UAMI object id — Azure AD's term for the UAMI's principal_id (from the identity module's kubelet_uami_principal_id output)."
  type        = string
}

# ---- I-07: local accounts / OIDC issuer / workload identity --------------

variable "local_account_disabled" {
  description = "Disable local (non-AAD) cluster accounts (from aks.disableLocalAccounts); defaults to the PRD §8.4 decision (true) when the config omits it."
  type        = bool
  default     = true
}

variable "oidc_issuer_enabled" {
  description = "Enable the OIDC issuer, required for workload identity federation (from aks.enableOidcIssuer); defaults to the PRD §8.4 decision (true) when the config omits it."
  type        = bool
  default     = true
}

variable "workload_identity_enabled" {
  description = "Enable Azure AD Workload Identity (from aks.enableWorkloadIdentity); defaults to the PRD §8.4 decision (true) when the config omits it."
  type        = bool
  default     = true
}

# ---- I-08: linux_profile (node SSH over Bastion, DL-7) -------------------

variable "admin_username" {
  description = "Node OS admin username. No matching config field exists (unlike other aks.* fields) — this is a genuine fixed default, not a passthrough."
  type        = string
  default     = "azureuser"
}

variable "ssh_public_key" {
  description = "Node SSH public key CONTENTS (the caller reads config.sshPublicKeyPath via file(), this variable takes the resulting string, not a path)."
  type        = string
}

# ---- I-09: monitoring addons ----------------------------------------------

variable "monitoring_enabled" {
  description = "Enable the oms_agent (Container Insights) addon (from addons.monitoring)."
  type        = bool
  default     = false
}

variable "log_analytics_workspace_id" {
  description = "Existing Log Analytics workspace id, referenced not created (PRD §16, from addons.logAnalyticsWorkspaceId). oms_agent requires this — null/empty silently produces no oms_agent block, even if monitoring_enabled = true."
  type        = string
  default     = null
}

variable "azure_monitor_metrics_enabled" {
  description = "Enable the monitor_metrics (managed Prometheus) addon (from addons.azureMonitorMetrics)."
  type        = bool
  default     = false
}

# ---- I-10: cluster/node OS upgrade channels -------------------------------

variable "upgrade_channel" {
  description = "Cluster automatic upgrade channel (from aks.upgradeChannel). Genuinely optional in both the config schema and azurerm's own schema (adversarial-review correction: was wrongly treated as required, silently producing no channel when the config omits it) — null means Azure's own default (no automatic channel)."
  type        = string
  default     = null
}

variable "node_os_upgrade_channel" {
  description = "Node OS automatic upgrade channel (from aks.nodeOsUpgradeChannel). Genuinely optional, same as upgrade_channel — null means Azure's own default."
  type        = string
  default     = null
}
