# =============================================================================
# modules/aks/outputs.tf — MOCK outputs (temporary, per operator request).
# Real outputs (resource attribute references) land here in the module's own
# Tracker epic — see ../../../prd-and-tracker-files/terraform/Tracker.md and
# PRD §8's per-level Exports list, which these names/shapes mirror. Replace
# entirely once the module has real resources; do not build on these values.
# =============================================================================
output "cluster_id" {
  value = "MOCK-cluster_id"
}

output "private_fqdn" {
  value = "MOCK-private_fqdn"
}

output "oidc_issuer_url" {
  value = "MOCK-oidc_issuer_url"
}

# I-11 (DL-6): the one REAL output landing ahead of I-12's own general
# output pass — needed specifically to let a root-level apply-mode test
# assert on the actual resource's network_profile.outbound_type (a module's
# internal resource attributes aren't otherwise readable through a root
# `terraform test` run — only its declared outputs are, per R-10's finding).
output "outbound_type" {
  value = azurerm_kubernetes_cluster.this.network_profile[0].outbound_type
}

