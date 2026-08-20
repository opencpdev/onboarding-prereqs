# =============================================================================
# modules/egress/outputs.tf — all real as of H-04.
# =============================================================================
output "firewall_private_ip" {
  value = azurerm_firewall.this.ip_configuration[0].private_ip_address
}

output "route_table_id" {
  value = azurerm_route_table.this.id
}

