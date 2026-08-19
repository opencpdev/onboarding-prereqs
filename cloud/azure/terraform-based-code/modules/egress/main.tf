# =============================================================================
# modules/egress/main.tf — egress level, optional (PRD §8.3). H-02: firewall
# public IP only; azurerm_firewall (H-03), route table + route (H-04), and
# subnet associations (H-05) land next. This module is only ever
# instantiated when egress.enabled (count on the module call in ../../main.tf,
# H-01) — no internal count guards needed here.
# =============================================================================

resource "azurerm_public_ip" "firewall" {
  name                = var.firewall_public_ip_name
  resource_group_name = var.resource_group_name
  location            = var.location
  allocation_method   = "Static"
  sku                 = "Standard"
}
