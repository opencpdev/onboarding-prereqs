# =============================================================================
# modules/network/outputs.tf — rg_name is REAL as of F-01. vnet_id/subnet_ids
# remain MOCK (temporary, per operator request) until F-02/F-03 build the
# actual VNet + subnets — see ../../../prd-and-tracker-files/terraform/Tracker.md.
# =============================================================================
output "rg_name" {
  value = azurerm_resource_group.this.name
}

output "vnet_id" {
  value = "MOCK-vnet_id"
}

output "subnet_ids" {
  value = { "MOCK-subnet" = "MOCK-subnet_id" }
}

