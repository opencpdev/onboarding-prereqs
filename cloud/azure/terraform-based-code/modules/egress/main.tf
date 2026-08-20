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

# H-03: Azure Firewall in the reserved AzureFirewallSubnet.
resource "azurerm_firewall" "this" {
  name                = var.firewall_name
  resource_group_name = var.resource_group_name
  location            = var.location
  sku_name            = "AZFW_VNet"
  sku_tier            = "Standard"

  ip_configuration {
    name                 = "configuration"
    subnet_id            = var.firewall_subnet_id
    public_ip_address_id = azurerm_public_ip.firewall.id
  }
}

# H-04: default route sending all outbound traffic through the firewall.
resource "azurerm_route_table" "this" {
  name                = var.route_table_name
  resource_group_name = var.resource_group_name
  location            = var.location
}

resource "azurerm_route" "default" {
  name                   = "default-route-to-firewall"
  resource_group_name    = var.resource_group_name
  route_table_name       = azurerm_route_table.this.name
  address_prefix         = "0.0.0.0/0"
  next_hop_type          = "VirtualAppliance"
  next_hop_in_ip_address = azurerm_firewall.this.ip_configuration[0].private_ip_address
}

# H-05: associate the egress route table with each configured node subnet.
resource "azurerm_subnet_route_table_association" "this" {
  for_each       = var.associate_subnet_ids
  subnet_id      = each.value
  route_table_id = azurerm_route_table.this.id
}
