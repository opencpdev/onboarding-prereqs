# =============================================================================
# modules/bastion/outputs.tf — all real as of J-04 (PRD §8.5 Exports: bastion
# name, id), plus the J-02/J-03 pass-through wiring outputs below.
# =============================================================================
# J-04: real resource attribute references — replaces the MOCK placeholder that
# stood here from A-03 until J-03 gave this module an actual host.
output "bastion_id" {
  value = azurerm_bastion_host.this.id
}

output "bastion_name" {
  value = azurerm_bastion_host.this.name
}

# R-10 pattern (same rationale as modules/egress/outputs.tf): a `terraform
# test` assert condition can only read a module's DECLARED outputs, never its
# internal resource attributes, when the module is exercised through root
# main.tf rather than a direct `module { source = ... }` test block. The
# module's own tests hand-supply these values, so they prove the RESOURCE but
# can never prove the root->module WIRING.
#
# These exist so tests/root_dispatch.tftest.hcl can assert that main.tf's
# passthroughs actually reach the resources. J-03's four were added under the
# same rule (R-29 proved 30 of 57 root passthroughs were silently accepting
# wrong values); this module keeps individual outputs rather than the `wiring`
# map the other four modules use, because J-02 established that style here
# before R-29 introduced the map.
#
# J-02's three were added after an adversarial review proved the gap was live:
# swapping `local.bastion.publicIp` for `local.bastion.name` at the root left
# the entire suite green while silently misnaming the public IP.
output "public_ip_name" {
  value = azurerm_public_ip.this.name
}

output "public_ip_resource_group_name" {
  value = azurerm_public_ip.this.resource_group_name
}

output "public_ip_location" {
  value = azurerm_public_ip.this.location
}

# J-03 passthroughs, same R-10/R-29 rule as the three above. (The host's own
# name needs no separate output — J-04's `bastion_name` above already exposes
# exactly that attribute and is asserted at root.)
output "sku" {
  value = azurerm_bastion_host.this.sku
}

output "tunneling_enabled" {
  value = azurerm_bastion_host.this.tunneling_enabled
}

output "bastion_subnet_id" {
  value = azurerm_bastion_host.this.ip_configuration[0].subnet_id
}
