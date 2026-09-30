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
  # derived cross-module (from root local.egress_present via local.outbound_type,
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

  # I-04: private cluster + system-managed private DNS (DL-2). private_dns_zone_id
  # is the fixed decision "System" — Azure manages this zone; we never create
  # a privatelink zone here.
  private_cluster_enabled = true
  private_dns_zone_id     = "System"

  # API Server VNet Integration (DL-5) — only when apiServerSubnet is set
  # ("" deliberately disables it, enforced at validation.tf). Emitted as a
  # dynamic block: azurerm requires api_server_access_profile to be entirely
  # ABSENT, not present-with-integration-false, when no subnet is given.
  #
  # R-3 provider-drift note: PRD §8.4 names this attribute
  # "vnet_integration_enabled" — empirically verified against the pinned
  # azurerm 4.81.0 schema (via `terraform providers schema -json` in an
  # isolated scratch dir, since the real attribute name mattered enough to
  # check rather than assume) that the actual name is
  # "virtual_network_integration_enabled". azapi fallback was NOT needed:
  # azurerm genuinely supports the feature, just under a different name.
  dynamic "api_server_access_profile" {
    for_each = var.apiserver_subnet_id != null && var.apiserver_subnet_id != "" ? [var.apiserver_subnet_id] : []
    content {
      subnet_id                           = api_server_access_profile.value
      virtual_network_integration_enabled = true
    }
  }

  # I-05: managed Azure AD RBAC. R-3 note: PRD §8.4 describes this as
  # "(managed AAD)" but the pinned azurerm 4.81.0 schema has no "managed"
  # attribute at all (verified via terraform providers schema -json) — only
  # admin_group_object_ids/azure_rbac_enabled/tenant_id, which is exactly
  # what PRD's own attribute list names; "(managed AAD)" just describes the
  # feature, it isn't naming an extra attribute to set.
  azure_active_directory_role_based_access_control {
    azure_rbac_enabled     = var.enable_azure_rbac
    admin_group_object_ids = var.admin_group_object_ids
  }

  # I-06: user-assigned identity + kubelet identity (DL-4, R-5). Replaces the
  # I-01 SystemAssigned placeholder. Kubelet identity wiring is the classic
  # Terraform-on-AKS failure mode (R-5) — object_id is Azure AD's term for
  # the kubelet UAMI's principal_id.
  identity {
    type         = "UserAssigned"
    identity_ids = [var.control_plane_uami_id]
  }

  kubelet_identity {
    user_assigned_identity_id = var.kubelet_uami_id
    client_id                 = var.kubelet_uami_client_id
    object_id                 = var.kubelet_uami_object_id
  }

  # I-07: local accounts / OIDC issuer / workload identity.
  local_account_disabled    = var.local_account_disabled
  oidc_issuer_enabled       = var.oidc_issuer_enabled
  workload_identity_enabled = var.workload_identity_enabled

  # I-08 (DL-7): required for the node-SSH-over-Bastion path — no key means
  # no user to SSH as. The caller resolves config.sshPublicKeyPath via
  # file(); this module only ever sees the resulting key content.
  linux_profile {
    admin_username = var.admin_username
    ssh_key {
      key_data = var.ssh_public_key
    }
  }

  # I-09: oms_agent requires log_analytics_workspace_id (verified via
  # terraform providers schema -json), but no resource in this mapping
  # creates that workspace (PRD §16) — monitoring_enabled alone is not
  # enough; a missing workspace id here produces no oms_agent block at the
  # RESOURCE level (unlike apiServerSubnet's hard validation.tf
  # precondition, this alone is silent) — but it is NOT silent overall:
  # validation.tf's check "aks_oms_agent_requires_workspace" advisory
  # (B-07/DL-T3 pattern) surfaces exactly this condition as a warning.
  dynamic "oms_agent" {
    for_each = var.monitoring_enabled && var.log_analytics_workspace_id != null && var.log_analytics_workspace_id != "" ? [var.log_analytics_workspace_id] : []
    content {
      log_analytics_workspace_id = oms_agent.value
    }
  }

  # monitor_metrics has no required attributes, so it's a plain toggle —
  # independent of oms_agent/monitoring_enabled.
  dynamic "monitor_metrics" {
    for_each = var.azure_monitor_metrics_enabled ? [1] : []
    content {}
  }

  # I-10: R-3 provider-drift note — PRD §8.4 names these
  # "automatic_channel_upgrade"/"node_os_channel_upgrade"; empirically
  # verified against the pinned azurerm 4.81.0 schema that neither attribute
  # exists under those names — the real names swap the word order. Both are
  # genuinely optional (adversarial-review correction: null passes through
  # cleanly to Azure's own default of no automatic channel, not an error).
  automatic_upgrade_channel = var.upgrade_channel
  node_os_upgrade_channel   = var.node_os_upgrade_channel
}
