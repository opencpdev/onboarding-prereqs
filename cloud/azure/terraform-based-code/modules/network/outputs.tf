# =============================================================================
# modules/network/outputs.tf — MOCK outputs (temporary, per operator request).
# Real outputs (resource attribute references) land here in the module's own
# Tracker epic — see ../../../prd-and-tracker-files/terraform/Tracker.md and
# PRD §8's per-level Exports list, which these names/shapes mirror. Replace
# entirely once the module has real resources; do not build on these values.
# =============================================================================
output "rg_name" {
  value = "MOCK-rg_name"
}

output "vnet_id" {
  value = "MOCK-vnet_id"
}

output "subnet_ids" {
  value = { "MOCK-subnet" = "MOCK-subnet_id" }
}

