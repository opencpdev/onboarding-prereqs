# =============================================================================
# modules/network/outputs.tf — rg_name (F-01) and vnet_id (F-02) are REAL.
# subnet_ids remains MOCK (temporary, per operator request) until F-03 builds
# the actual subnets — see ../../../prd-and-tracker-files/terraform/Tracker.md.
# =============================================================================
output "rg_name" {
  value = azurerm_resource_group.this.name
}

output "vnet_id" {
  value = azurerm_virtual_network.this.id
}

output "subnet_ids" {
  value = { "MOCK-subnet" = "MOCK-subnet_id" }
}

