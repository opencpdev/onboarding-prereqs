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

