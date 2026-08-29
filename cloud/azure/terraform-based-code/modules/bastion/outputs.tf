# =============================================================================
# modules/bastion/outputs.tf — MOCK output (temporary, per operator request)
# plus J-02's real pass-through outputs.
#
# bastion_id is still a MOCK placeholder — the real resource attribute
# reference lands in J-04 (see ../../../prd-and-tracker-files/terraform/
# Tracker.md and PRD §8.5's Exports list). Do not build on its value.
# =============================================================================
output "bastion_id" {
  value = "MOCK-bastion_id"
}

# R-10 pattern (same rationale as modules/egress/outputs.tf): a `terraform
# test` assert condition can only read a module's DECLARED outputs, never its
# internal resource attributes, when the module is exercised through root
# main.tf rather than a direct `module { source = ... }` test block. The
# module's own tests hand-supply these values, so they prove the RESOURCE but
# can never prove the root->module WIRING.
#
# These three exist so tests/root_dispatch.tftest.hcl can assert that
# main.tf's public_ip_name/resource_group_name/location actually reach the
# resource. Added after an adversarial review proved the gap was live: swapping
# `local.bastion.publicIp` for `local.bastion.name` at the root left the entire
# suite green while silently misnaming the public IP.
output "public_ip_name" {
  value = azurerm_public_ip.this.name
}

output "public_ip_resource_group_name" {
  value = azurerm_public_ip.this.resource_group_name
}

output "public_ip_location" {
  value = azurerm_public_ip.this.location
}
