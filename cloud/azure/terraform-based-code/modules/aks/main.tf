# =============================================================================
# modules/aks/main.tf — aks level, the pivot everything converges on
# (PRD §8.4). I-01: cluster skeleton (dns_prefix, kubernetes_version,
# sku_tier). `default_node_pool` and `identity`/`service_principal` are hard
# schema requirements of azurerm_kubernetes_cluster (not deferrable) — both
# blocks below are deliberate PLACEHOLDERS (minimal valid values only):
# I-02 replaces the node pool with the real config-driven one (vm_size,
# zones, max_pods, node subnet, autoscaler); I-06 replaces SystemAssigned
# with the real UserAssigned identity + UAMI wiring (DL-4). Every other real
# attribute (private cluster, network_profile, RBAC, etc.) lands in I-03..I-13.
# =============================================================================

resource "azurerm_kubernetes_cluster" "this" {
  name                = var.cluster_name
  resource_group_name = var.resource_group_name
  location            = var.location
  dns_prefix          = var.dns_prefix
  kubernetes_version  = var.kubernetes_version
  sku_tier            = var.sku_tier

  # I-02: real config-driven node pool. `type` is explicit per PRD §8.4 even
  # though azurerm/Azure would default it to VirtualMachineScaleSets anyway
  # (adversarial-review finding: cheap, defensive against provider drift).
  default_node_pool {
    name                 = "systempool"
    type                 = "VirtualMachineScaleSets"
    node_count           = var.node_count
    vm_size              = var.node_vm_size
    zones                = var.zones
    max_pods             = var.max_pods
    vnet_subnet_id       = var.node_subnet_id
    auto_scaling_enabled = var.autoscaling_enabled
    min_count            = var.autoscaling_enabled ? var.autoscaling_min_count : null
    max_count            = var.autoscaling_enabled ? var.autoscaling_max_count : null
  }

  # PLACEHOLDER — replaced by I-06 (UserAssigned + real UAMI wiring, DL-4).
  identity {
    type = "SystemAssigned"
  }
}
