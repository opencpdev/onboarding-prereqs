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
    node_vm_size        = "Standard_D4s_v7"
    node_count          = 3
    zones               = ["1", "2", "3"]
    max_pods            = 250
    node_subnet_id      = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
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

run "default_node_pool_references_node_subnet_and_autoscaler" {
  # I-02: written BEFORE the real node pool variables exist — expected red
  # first (the I-01 placeholder pool hardcodes name/vm_size/node_count and
  # has no zones/max_pods/vnet_subnet_id/autoscaling at all). Uses apply:
  # several of these are Optional+Computed and show as unknown at plan time
  # until the resource is actually (mock-)applied.
  command = apply

  module {
    source = "./modules/aks"
  }

  variables {
    resource_group_name   = "opencp-dev-control-plane-opencp"
    location              = "westus2"
    cluster_name          = "opencp-dev-aks"
    dns_prefix            = "opencp-dev-aks"
    kubernetes_version    = "1.36.2"
    node_vm_size          = "Standard_D4s_v7"
    node_count            = 3
    zones                 = ["1", "2", "3"]
    max_pods              = 250
    node_subnet_id        = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
    autoscaling_enabled   = true
    autoscaling_min_count = 3
    autoscaling_max_count = 10
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.default_node_pool[0].vm_size == "Standard_D4s_v7"
    error_message = "node pool vm_size must equal var.node_vm_size"
  }

  assert {
    condition     = toset(azurerm_kubernetes_cluster.this.default_node_pool[0].zones) == toset(["1", "2", "3"])
    error_message = "node pool zones must equal var.zones"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.default_node_pool[0].max_pods == 250
    error_message = "node pool max_pods must equal var.max_pods"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.default_node_pool[0].vnet_subnet_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
    error_message = "node pool vnet_subnet_id must equal var.node_subnet_id"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.default_node_pool[0].auto_scaling_enabled == true
    error_message = "node pool auto_scaling_enabled must equal var.autoscaling_enabled"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.default_node_pool[0].min_count == 3 && azurerm_kubernetes_cluster.this.default_node_pool[0].max_count == 10
    error_message = "node pool min_count/max_count must equal var.autoscaling_min_count/max_count"
  }
}

run "default_node_pool_autoscaling_disabled_nulls_min_max" {
  # I-02, adversarial-review finding #1: the autoscaling_enabled=false
  # branch (min_count/max_count forced to null) had zero test coverage.
  #
  # Re-review finding: the first attempt at this test was HOLLOW — it left
  # autoscaling_min_count/max_count unset (defaulting to null already), so
  # the assertion passed trivially whether or not the ternary in main.tf
  # existed at all. Confirmed via mutation testing (removing the ternary
  # still passed). Fixed by supplying non-null min/max here too, so the
  # assertion can only pass if the ternary genuinely nulls them out despite
  # non-null inputs.
  command = apply

  module {
    source = "./modules/aks"
  }

  variables {
    resource_group_name   = "opencp-dev-control-plane-opencp"
    location              = "westus2"
    cluster_name          = "opencp-dev-aks"
    dns_prefix            = "opencp-dev-aks"
    kubernetes_version    = "1.36.2"
    node_vm_size          = "Standard_D4s_v7"
    node_count            = 3
    zones                 = ["1", "2", "3"]
    max_pods              = 250
    node_subnet_id        = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
    autoscaling_enabled   = false
    autoscaling_min_count = 3
    autoscaling_max_count = 10
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.default_node_pool[0].auto_scaling_enabled == false
    error_message = "node pool auto_scaling_enabled must be false when var.autoscaling_enabled is false"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.default_node_pool[0].min_count == null && azurerm_kubernetes_cluster.this.default_node_pool[0].max_count == null
    error_message = "node pool min_count/max_count must be null when autoscaling is disabled (Azure rejects non-null values here)"
  }
}
