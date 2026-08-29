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
    resource_group_name   = azurerm_resource_group.this.name
    location              = azurerm_resource_group.this.location
    vnet_name             = azurerm_virtual_network.this.name
    vnet_address_prefixes = azurerm_virtual_network.this.address_space
    subnet_delegations    = { for n, sn in azurerm_subnet.this : n => try(sn.delegation[0].service_delegation[0].name, null) }
    # R-29 round 2 (review finding 2): subnets[].address_prefix had no root
    # coverage — a legal, non-overlapping prefix change went undetected.
    subnet_prefixes = { for n, sn in azurerm_subnet.this : n => join(",", sn.address_prefixes) }
  }
}
