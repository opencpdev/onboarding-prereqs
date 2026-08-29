# =============================================================================
# modules/aks/outputs.tf — I-12: real outputs (PRD §8.4 Exports: cluster id,
# private_fqdn, oidc issuer url — "available to access/remote-dns", the two
# still-stub modules that will consume these once their own epics land).
# =============================================================================
output "cluster_id" {
  value = azurerm_kubernetes_cluster.this.id
}

output "private_fqdn" {
  value = azurerm_kubernetes_cluster.this.private_fqdn
}

output "oidc_issuer_url" {
  value = azurerm_kubernetes_cluster.this.oidc_issuer_url
}

output "cluster_name" {
  value = azurerm_kubernetes_cluster.this.name
}

output "node_resource_group" {
  value = azurerm_kubernetes_cluster.this.node_resource_group
}

# I-11 (DL-6): the one REAL output landing ahead of I-12's own general
# output pass — needed specifically to let a root-level apply-mode test
# assert on the actual resource's network_profile.outbound_type (a module's
# internal resource attributes aren't otherwise readable through a root
# `terraform test` run — only its declared outputs are, per R-10's finding).
output "outbound_type" {
  value = azurerm_kubernetes_cluster.this.network_profile[0].outbound_type
}

# R-29 (Epic-A-I-fixes): root->module passthrough wiring proof — see the same
# comment in modules/network/outputs.tf. aks was by far the largest exposure:
# round 1 found 17 of its 36 root passthroughs silently accepting a wrong
# value; the round-2 review proved 16 more were only "caught" because an
# invalid mutant crashed the plan, so 33 fields are echoed here in total. Every value
# below is read back OFF THE REAL RESOURCE, not off var.*, so asserting it at
# root proves main.tf's wiring actually reached the cluster. The two addon
# entries are booleans (block present or not) because the blocks are `dynamic`.
output "wiring" {
  value = {
    resource_group_name           = azurerm_kubernetes_cluster.this.resource_group_name
    location                      = azurerm_kubernetes_cluster.this.location
    dns_prefix                    = azurerm_kubernetes_cluster.this.dns_prefix
    kubernetes_version            = azurerm_kubernetes_cluster.this.kubernetes_version
    node_vm_size                  = azurerm_kubernetes_cluster.this.default_node_pool[0].vm_size
    zones                         = azurerm_kubernetes_cluster.this.default_node_pool[0].zones
    max_pods                      = azurerm_kubernetes_cluster.this.default_node_pool[0].max_pods
    autoscaling_enabled           = azurerm_kubernetes_cluster.this.default_node_pool[0].auto_scaling_enabled
    enable_azure_rbac             = azurerm_kubernetes_cluster.this.azure_active_directory_role_based_access_control[0].azure_rbac_enabled
    kubelet_uami_client_id        = azurerm_kubernetes_cluster.this.kubelet_identity[0].client_id
    kubelet_uami_object_id        = azurerm_kubernetes_cluster.this.kubelet_identity[0].object_id
    local_account_disabled        = azurerm_kubernetes_cluster.this.local_account_disabled
    oidc_issuer_enabled           = azurerm_kubernetes_cluster.this.oidc_issuer_enabled
    workload_identity_enabled     = azurerm_kubernetes_cluster.this.workload_identity_enabled
    ssh_public_key                = azurerm_kubernetes_cluster.this.linux_profile[0].ssh_key[0].key_data
    monitoring_enabled            = length(azurerm_kubernetes_cluster.this.oms_agent) > 0
    azure_monitor_metrics_enabled = length(azurerm_kubernetes_cluster.this.monitor_metrics) > 0
    node_count                    = azurerm_kubernetes_cluster.this.default_node_pool[0].node_count
    node_subnet_id                = azurerm_kubernetes_cluster.this.default_node_pool[0].vnet_subnet_id
    autoscaling_min_count         = azurerm_kubernetes_cluster.this.default_node_pool[0].min_count
    autoscaling_max_count         = azurerm_kubernetes_cluster.this.default_node_pool[0].max_count
    network_plugin                = azurerm_kubernetes_cluster.this.network_profile[0].network_plugin
    network_plugin_mode           = azurerm_kubernetes_cluster.this.network_profile[0].network_plugin_mode
    network_data_plane            = azurerm_kubernetes_cluster.this.network_profile[0].network_data_plane
    pod_cidr                      = azurerm_kubernetes_cluster.this.network_profile[0].pod_cidr
    service_cidr                  = azurerm_kubernetes_cluster.this.network_profile[0].service_cidr
    dns_service_ip                = azurerm_kubernetes_cluster.this.network_profile[0].dns_service_ip
    apiserver_subnet_id           = try(azurerm_kubernetes_cluster.this.api_server_access_profile[0].subnet_id, null)
    admin_group_object_ids        = azurerm_kubernetes_cluster.this.azure_active_directory_role_based_access_control[0].admin_group_object_ids
    control_plane_uami_ids        = azurerm_kubernetes_cluster.this.identity[0].identity_ids
    kubelet_uami_id               = azurerm_kubernetes_cluster.this.kubelet_identity[0].user_assigned_identity_id
    log_analytics_workspace_id    = try(azurerm_kubernetes_cluster.this.oms_agent[0].log_analytics_workspace_id, null)
    upgrade_channel               = azurerm_kubernetes_cluster.this.automatic_upgrade_channel
    node_os_upgrade_channel       = azurerm_kubernetes_cluster.this.node_os_upgrade_channel
  }
}
