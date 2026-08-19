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

