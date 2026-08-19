# =============================================================================
# modules/network/outputs.tf — all real as of F-04.
# =============================================================================
output "rg_name" {
  value = azurerm_resource_group.this.name
}

output "vnet_id" {
  value = azurerm_virtual_network.this.id
}

output "subnet_ids" {
  value = { for name, s in azurerm_subnet.this : name => s.id }
}

