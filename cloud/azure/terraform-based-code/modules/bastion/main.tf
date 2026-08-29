# =============================================================================
# modules/bastion/main.tf — bastion level, optional (PRD §8.5). J-02: bastion
# public IP only; azurerm_bastion_host (J-03) and real outputs (J-04) land
# next.
#
# J-01 (`count` guard, Acceptance "disabled => none"): this module is only ever
# instantiated when `bastion.enabled` — the guard is `count` on the module CALL
# in ../../main.tf, NOT an internal count on each resource. Same decision, and
# same wording, as modules/egress/main.tf records for H-01. Consequences:
#   - no internal count guards are needed or wanted here;
#   - "disabled => none" is therefore a ROOT-level property, and is covered by
#     tests/root_dispatch.tftest.hcl (bastion outputs null when disabled, real
#     when enabled) rather than by this module's own test file.
# Until J-02 below, that guard gated a module with zero resources, so the
# acceptance held only trivially; it now gates a real resource.
# =============================================================================

resource "azurerm_public_ip" "this" {
  name                = var.public_ip_name
  resource_group_name = var.resource_group_name
  location            = var.location

  # Both values are hard Azure requirements for Bastion, not preferences:
  # azurerm_bastion_host rejects a Basic-SKU or Dynamically-allocated public IP
  # at create time. Fixed decisions, so no config passthrough (the I-03 test:
  # there is no matching bastion.* field, and no valid alternative value).
  allocation_method = "Static"
  sku               = "Standard"
}
