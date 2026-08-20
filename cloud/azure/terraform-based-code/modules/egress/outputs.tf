# =============================================================================
# modules/egress/outputs.tf — firewall_private_ip is REAL as of H-03.
# route_table_id remains MOCK (temporary, per operator request) until H-04
# builds the route table — see ../../../prd-and-tracker-files/terraform/Tracker.md.
# =============================================================================
output "firewall_private_ip" {
  value = azurerm_firewall.this.ip_configuration[0].private_ip_address
}

output "route_table_id" {
  value = "MOCK-route_table_id"
}

