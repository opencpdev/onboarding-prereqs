# =============================================================================
# tests/aks.tftest.hcl — native mock_provider test for modules/aks
# (I-13, PRD §14 T1, DL-15). No real Azure credentials needed.
# =============================================================================

mock_provider "azurerm" {}

run "cluster_skeleton_has_dns_prefix_version_sku_tier" {
  # I-01: written BEFORE the resource/variables exist — expected red first.
  command = plan

  module {
    source = "./modules/aks"
  }

  variables {
    resource_group_name = "opencp-dev-control-plane-opencp"
    location            = "westus2"
    cluster_name        = "opencp-dev-aks"
    dns_prefix          = "opencp-dev-aks"
    kubernetes_version  = "1.36.2"
    sku_tier            = "Standard"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.dns_prefix == "opencp-dev-aks"
    error_message = "dns_prefix must equal var.dns_prefix"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.kubernetes_version == "1.36.2"
    error_message = "kubernetes_version must equal var.kubernetes_version"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.sku_tier == "Standard"
    error_message = "sku_tier must equal var.sku_tier"
  }
}
