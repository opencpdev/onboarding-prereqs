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

  # I-03: network_profile. plugin/mode/data_plane are real config passthroughs
  # (aks.networkPlugin/networkPluginMode/networkDataplane) whose variable
  # defaults just happen to match the PRD §8.4 architecture decision (Azure
  # CNI Overlay + Cilium) — unlike sku_tier, these values need no transform
  # to match azurerm's schema, so there's no reason to hardcode them and
  # silently ignore the matching config field. outbound_type IS genuinely
  # derived cross-module (from egress.enabled via root local.outbound_type,
  # B-02) — I-11 covers proving that cross-module wiring end-to-end.
  network_profile {
    network_plugin      = var.network_plugin
    network_plugin_mode = var.network_plugin_mode
    network_data_plane  = var.network_data_plane
    pod_cidr            = var.pod_cidr
    service_cidr        = var.service_cidr
    dns_service_ip      = var.dns_service_ip
    outbound_type       = var.outbound_type
  }

  # PLACEHOLDER — replaced by I-06 (UserAssigned + real UAMI wiring, DL-4).
  identity {
    type = "SystemAssigned"
  }
}
