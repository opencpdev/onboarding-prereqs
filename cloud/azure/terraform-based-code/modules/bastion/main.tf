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

# J-03: the Bastion host itself (PRD §8.5, DL-7). R-3 verified against the
# pinned azurerm 4.81.0 schema (isolated scratch-dir probe): `sku`,
# `tunneling_enabled`, and `ip_configuration { name, subnet_id,
# public_ip_address_id }` all match PRD's stated names exactly — no drift,
# no azapi fallback needed.
#
# sku and tunneling_enabled are real config passthroughs, NOT hardcodes: both
# `sku?` and `enableTunneling?` exist in inputs/schema.cue and need no value
# transform (the I-03 test). Their variable defaults happen to match PRD's
# stated values, which is why the test file also supplies Premium/false to
# prove they are genuinely read (R-01 lesson).
#
# The subnet MUST be the reserved AzureBastionSubnet — Azure rejects any other
# name. The root resolves that by name from the network module; validation.tf
# already guards that the reserved name is never renamed (B-05).
resource "azurerm_bastion_host" "this" {
  name                = var.bastion_name
  resource_group_name = var.resource_group_name
  location            = var.location
  sku                 = var.sku
  tunneling_enabled   = var.tunneling_enabled

  ip_configuration {
    name                 = "configuration"
    subnet_id            = var.bastion_subnet_id
    public_ip_address_id = azurerm_public_ip.this.id
  }
}
