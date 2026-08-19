# =============================================================================
# modules/identity/outputs.tf — MOCK outputs (temporary, per operator request).
# Real outputs (resource attribute references) land here in the module's own
# Tracker epic — see ../../../prd-and-tracker-files/terraform/Tracker.md and
# PRD §8's per-level Exports list, which these names/shapes mirror. Replace
# entirely once the module has real resources; do not build on these values.
# =============================================================================
output "cp_uami_principal_id" {
  value = "MOCK-cp_uami_principal_id"
}

output "kubelet_uami_principal_id" {
  value = "MOCK-kubelet_uami_principal_id"
}

