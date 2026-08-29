# =============================================================================
# modules/egress/outputs.tf — all real as of H-04.
# =============================================================================
output "firewall_private_ip" {
  value = azurerm_firewall.this.ip_configuration[0].private_ip_address
}

output "route_table_id" {
  value = azurerm_route_table.this.id
}

# R-10 (Epic-A-I-fixes): a `terraform test` assert condition can only read a
# module's DECLARED outputs, not its internal resource attributes, when the
# module is exercised via root main.tf (not via a direct `module { source =
# ... }` test block) — discovered while writing tests/root_egress_dispatch.
# tftest.hcl, which needs to prove the root's firewall_subnet_id/
# associate_subnet_ids WIRING actually reached these resources correctly,
# not just that the module applied successfully. These two pass-through
# outputs exist for that root-level test to assert against; also generally
# useful for anyone debugging which subnet a given firewall/association
# actually ended up on.
output "firewall_subnet_id" {
  value = azurerm_firewall.this.ip_configuration[0].subnet_id
}

output "associated_subnet_ids" {
  value = { for name, assoc in azurerm_subnet_route_table_association.this : name => assoc.subnet_id }
}

# R-29 (Epic-A-I-fixes): root->module passthrough wiring proof. A `terraform
# test` assert can only read a module's DECLARED outputs, never its internal
# resource attributes, when the module is exercised through root main.tf (the
# R-10 finding). This module's own tests hand-supply these values, so they
# prove the RESOURCE but can never prove the WIRING in main.tf. A 57-arg
# mutation sweep found a wrong value here was silently accepted. These echo
# the config-derived values back OFF THE REAL RESOURCES (not off var.*), so a
# root-level test can assert main.tf wired them correctly.
output "wiring" {
  value = {
    resource_group_name     = azurerm_public_ip.firewall.resource_group_name
    location                = azurerm_public_ip.firewall.location
    firewall_public_ip_name = azurerm_public_ip.firewall.name
    firewall_name           = azurerm_firewall.this.name
    route_table_name        = azurerm_route_table.this.name
  }
}
