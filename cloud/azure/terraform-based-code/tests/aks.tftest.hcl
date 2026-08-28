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
    resource_group_name       = "opencp-dev-control-plane-opencp"
    location                  = "westus2"
    cluster_name              = "opencp-dev-aks"
    dns_prefix                = "opencp-dev-aks"
    kubernetes_version        = "1.36.2"
    sku_tier                  = "Standard"
    node_vm_size              = "Standard_D4s_v7"
    node_count                = 3
    zones                     = ["1", "2", "3"]
    max_pods                  = 250
    node_subnet_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
    pod_cidr                  = "172.16.0.0/13"
    service_cidr              = "172.24.0.0/14"
    dns_service_ip            = "172.24.0.10"
    outbound_type             = "loadBalancer"
    control_plane_uami_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-cp-uami"
    kubelet_uami_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-kubelet-uami"
    kubelet_uami_client_id    = "11111111-1111-1111-1111-111111111111"
    kubelet_uami_object_id    = "22222222-2222-2222-2222-222222222222"
    local_account_disabled    = true
    oidc_issuer_enabled       = true
    workload_identity_enabled = true
    admin_username            = "azureuser"
    ssh_public_key            = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDUMMYKEYFORTESTFIXTURESONLYDONOTUSE00 dummy-test-key@opencp-dev-tests"
    upgrade_channel           = "stable"
    node_os_upgrade_channel   = "NodeImage"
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
    resource_group_name       = "opencp-dev-control-plane-opencp"
    location                  = "westus2"
    cluster_name              = "opencp-dev-aks"
    dns_prefix                = "opencp-dev-aks"
    kubernetes_version        = "1.36.2"
    node_vm_size              = "Standard_D4s_v7"
    node_count                = 3
    zones                     = ["1", "2", "3"]
    max_pods                  = 250
    node_subnet_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
    autoscaling_enabled       = true
    autoscaling_min_count     = 3
    autoscaling_max_count     = 10
    pod_cidr                  = "172.16.0.0/13"
    service_cidr              = "172.24.0.0/14"
    dns_service_ip            = "172.24.0.10"
    outbound_type             = "loadBalancer"
    control_plane_uami_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-cp-uami"
    kubelet_uami_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-kubelet-uami"
    kubelet_uami_client_id    = "11111111-1111-1111-1111-111111111111"
    kubelet_uami_object_id    = "22222222-2222-2222-2222-222222222222"
    local_account_disabled    = true
    oidc_issuer_enabled       = true
    workload_identity_enabled = true
    admin_username            = "azureuser"
    ssh_public_key            = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDUMMYKEYFORTESTFIXTURESONLYDONOTUSE00 dummy-test-key@opencp-dev-tests"
    upgrade_channel           = "stable"
    node_os_upgrade_channel   = "NodeImage"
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

run "network_profile_overlay_cilium_cidrs_outbound_type" {
  # I-03: written BEFORE network_profile exists on the resource — expected
  # red first. All fields here are plain Required attributes driven directly
  # by module variables (adversarial-review correction: network_plugin/mode/
  # data_plane are real config passthroughs whose defaults happen to match
  # PRD §8.4's architecture decision, NOT hardcoded like sku_tier), so `plan`
  # is enough — nothing here is Optional+Computed the way the node pool's
  # autoscaler fields are.
  command = plan

  module {
    source = "./modules/aks"
  }

  variables {
    resource_group_name       = "opencp-dev-control-plane-opencp"
    location                  = "westus2"
    cluster_name              = "opencp-dev-aks"
    dns_prefix                = "opencp-dev-aks"
    kubernetes_version        = "1.36.2"
    node_vm_size              = "Standard_D4s_v7"
    node_count                = 3
    zones                     = ["1", "2", "3"]
    max_pods                  = 250
    node_subnet_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
    pod_cidr                  = "172.16.0.0/13"
    service_cidr              = "172.24.0.0/14"
    dns_service_ip            = "172.24.0.10"
    outbound_type             = "userDefinedRouting"
    control_plane_uami_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-cp-uami"
    kubelet_uami_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-kubelet-uami"
    kubelet_uami_client_id    = "11111111-1111-1111-1111-111111111111"
    kubelet_uami_object_id    = "22222222-2222-2222-2222-222222222222"
    local_account_disabled    = true
    oidc_issuer_enabled       = true
    workload_identity_enabled = true
    admin_username            = "azureuser"
    ssh_public_key            = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDUMMYKEYFORTESTFIXTURESONLYDONOTUSE00 dummy-test-key@opencp-dev-tests"
    upgrade_channel           = "stable"
    node_os_upgrade_channel   = "NodeImage"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.network_profile[0].network_plugin == "azure"
    error_message = "network_profile.network_plugin must equal var.network_plugin (defaults to the PRD §8.4 decision \"azure\")"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.network_profile[0].network_plugin_mode == "overlay"
    error_message = "network_profile.network_plugin_mode must equal var.network_plugin_mode (defaults to the PRD §8.4 decision \"overlay\")"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.network_profile[0].network_data_plane == "cilium"
    error_message = "network_profile.network_data_plane must equal var.network_data_plane (defaults to the PRD §8.4 decision \"cilium\")"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.network_profile[0].pod_cidr == "172.16.0.0/13"
    error_message = "network_profile.pod_cidr must equal var.pod_cidr"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.network_profile[0].service_cidr == "172.24.0.0/14"
    error_message = "network_profile.service_cidr must equal var.service_cidr"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.network_profile[0].dns_service_ip == "172.24.0.10"
    error_message = "network_profile.dns_service_ip must equal var.dns_service_ip"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.network_profile[0].outbound_type == "userDefinedRouting"
    error_message = "network_profile.outbound_type must equal var.outbound_type (derived cross-module, not authored — I-11)"
  }
}

run "network_profile_plugin_fields_read_var_not_hardcoded" {
  # I-03, adversarial-review finding #1: a single run using network_plugin/
  # mode/data_plane's own default values (as the run above does) can't
  # distinguish "reads var.network_plugin etc." from "hardcoded to match the
  # one value everyone configures" — the same R-01 lesson applied here.
  # Supplies deliberately different, non-default values to prove the module
  # genuinely reads them from config rather than always emitting the PRD
  # §8.4 defaults regardless of input.
  command = plan

  module {
    source = "./modules/aks"
  }

  variables {
    resource_group_name       = "opencp-dev-control-plane-opencp"
    location                  = "westus2"
    cluster_name              = "opencp-dev-aks"
    dns_prefix                = "opencp-dev-aks"
    kubernetes_version        = "1.36.2"
    node_vm_size              = "Standard_D4s_v7"
    node_count                = 3
    zones                     = ["1", "2", "3"]
    max_pods                  = 250
    node_subnet_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
    network_plugin            = "kubenet"
    network_data_plane        = "azure"
    pod_cidr                  = "172.16.0.0/13"
    service_cidr              = "172.24.0.0/14"
    dns_service_ip            = "172.24.0.10"
    outbound_type             = "loadBalancer"
    control_plane_uami_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-cp-uami"
    kubelet_uami_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-kubelet-uami"
    kubelet_uami_client_id    = "11111111-1111-1111-1111-111111111111"
    kubelet_uami_object_id    = "22222222-2222-2222-2222-222222222222"
    local_account_disabled    = true
    oidc_issuer_enabled       = true
    workload_identity_enabled = true
    admin_username            = "azureuser"
    ssh_public_key            = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDUMMYKEYFORTESTFIXTURESONLYDONOTUSE00 dummy-test-key@opencp-dev-tests"
    upgrade_channel           = "stable"
    node_os_upgrade_channel   = "NodeImage"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.network_profile[0].network_plugin == "kubenet"
    error_message = "network_profile.network_plugin must reflect a non-default var.network_plugin, not always emit \"azure\""
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.network_profile[0].network_data_plane == "azure"
    error_message = "network_profile.network_data_plane must reflect a non-default var.network_data_plane, not always emit \"cilium\""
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
    resource_group_name       = "opencp-dev-control-plane-opencp"
    location                  = "westus2"
    cluster_name              = "opencp-dev-aks"
    dns_prefix                = "opencp-dev-aks"
    kubernetes_version        = "1.36.2"
    node_vm_size              = "Standard_D4s_v7"
    node_count                = 3
    zones                     = ["1", "2", "3"]
    max_pods                  = 250
    node_subnet_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
    autoscaling_enabled       = false
    autoscaling_min_count     = 3
    autoscaling_max_count     = 10
    pod_cidr                  = "172.16.0.0/13"
    service_cidr              = "172.24.0.0/14"
    dns_service_ip            = "172.24.0.10"
    outbound_type             = "loadBalancer"
    control_plane_uami_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-cp-uami"
    kubelet_uami_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-kubelet-uami"
    kubelet_uami_client_id    = "11111111-1111-1111-1111-111111111111"
    kubelet_uami_object_id    = "22222222-2222-2222-2222-222222222222"
    local_account_disabled    = true
    oidc_issuer_enabled       = true
    workload_identity_enabled = true
    admin_username            = "azureuser"
    ssh_public_key            = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDUMMYKEYFORTESTFIXTURESONLYDONOTUSE00 dummy-test-key@opencp-dev-tests"
    upgrade_channel           = "stable"
    node_os_upgrade_channel   = "NodeImage"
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

run "private_cluster_system_dns_and_vnet_integration_when_apiserver_subnet_set" {
  # I-04: written BEFORE private_cluster_enabled/private_dns_zone_id/
  # api_server_access_profile exist on the resource — expected red first.
  # DL-2 (system-managed private DNS) + DL-5 (API Server VNet Integration).
  command = plan

  module {
    source = "./modules/aks"
  }

  variables {
    resource_group_name       = "opencp-dev-control-plane-opencp"
    location                  = "westus2"
    cluster_name              = "opencp-dev-aks"
    dns_prefix                = "opencp-dev-aks"
    kubernetes_version        = "1.36.2"
    node_vm_size              = "Standard_D4s_v7"
    node_count                = 3
    zones                     = ["1", "2", "3"]
    max_pods                  = 250
    node_subnet_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
    pod_cidr                  = "172.16.0.0/13"
    service_cidr              = "172.24.0.0/14"
    dns_service_ip            = "172.24.0.10"
    outbound_type             = "loadBalancer"
    control_plane_uami_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-cp-uami"
    kubelet_uami_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-kubelet-uami"
    kubelet_uami_client_id    = "11111111-1111-1111-1111-111111111111"
    kubelet_uami_object_id    = "22222222-2222-2222-2222-222222222222"
    local_account_disabled    = true
    oidc_issuer_enabled       = true
    workload_identity_enabled = true
    admin_username            = "azureuser"
    ssh_public_key            = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDUMMYKEYFORTESTFIXTURESONLYDONOTUSE00 dummy-test-key@opencp-dev-tests"
    upgrade_channel           = "stable"
    node_os_upgrade_channel   = "NodeImage"
    apiserver_subnet_id       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-snet-apiserver"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.private_cluster_enabled == true
    error_message = "private_cluster_enabled must be true (DL-2)"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.private_dns_zone_id == "System"
    error_message = "private_dns_zone_id must be the fixed decision \"System\" (DL-2) — Azure system-managed private DNS, not a privatelink zone we create"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.api_server_access_profile[0].virtual_network_integration_enabled == true
    error_message = "api_server_access_profile.virtual_network_integration_enabled must be true when var.apiserver_subnet_id is set (DL-5). NOTE: PRD §8.4 names this attribute \"vnet_integration_enabled\" — empirically verified against the pinned azurerm 4.81.0 schema (R-3) that the real name is \"virtual_network_integration_enabled\"; azapi fallback was NOT needed since azurerm genuinely supports the feature, just under a different name."
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.api_server_access_profile[0].subnet_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-snet-apiserver"
    error_message = "api_server_access_profile.subnet_id must equal var.apiserver_subnet_id"
  }
}

run "vnet_integration_skipped_when_apiserver_subnet_empty" {
  # I-04: apiServerSubnet: "" deliberately disables VNet Integration (PRD
  # §9, already enforced at the validation.tf level for the root config) —
  # the module itself must not emit api_server_access_profile at all in
  # that case, not emit it with vnet_integration_enabled = false (Azure
  # rejects the block without a subnet_id when enabled would otherwise be
  # implied). Private cluster + system DNS still apply regardless.
  command = plan

  module {
    source = "./modules/aks"
  }

  variables {
    resource_group_name       = "opencp-dev-control-plane-opencp"
    location                  = "westus2"
    cluster_name              = "opencp-dev-aks"
    dns_prefix                = "opencp-dev-aks"
    kubernetes_version        = "1.36.2"
    node_vm_size              = "Standard_D4s_v7"
    node_count                = 3
    zones                     = ["1", "2", "3"]
    max_pods                  = 250
    node_subnet_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
    pod_cidr                  = "172.16.0.0/13"
    service_cidr              = "172.24.0.0/14"
    dns_service_ip            = "172.24.0.10"
    outbound_type             = "loadBalancer"
    control_plane_uami_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-cp-uami"
    kubelet_uami_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-kubelet-uami"
    kubelet_uami_client_id    = "11111111-1111-1111-1111-111111111111"
    kubelet_uami_object_id    = "22222222-2222-2222-2222-222222222222"
    local_account_disabled    = true
    oidc_issuer_enabled       = true
    workload_identity_enabled = true
    admin_username            = "azureuser"
    ssh_public_key            = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDUMMYKEYFORTESTFIXTURESONLYDONOTUSE00 dummy-test-key@opencp-dev-tests"
    upgrade_channel           = "stable"
    node_os_upgrade_channel   = "NodeImage"
    apiserver_subnet_id       = null
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.private_cluster_enabled == true
    error_message = "private_cluster_enabled must stay true regardless of apiserver_subnet_id"
  }

  assert {
    condition     = length(azurerm_kubernetes_cluster.this.api_server_access_profile) == 0
    error_message = "api_server_access_profile must be entirely absent when var.apiserver_subnet_id is null/empty (DL-5, PRD §9)"
  }
}

run "aad_rbac_managed_with_admin_groups" {
  # I-05: written BEFORE azure_active_directory_role_based_access_control
  # exists on the resource — expected red first. R-3-style verification:
  # PRD §8.4 says "(managed AAD)" descriptively but the pinned azurerm
  # 4.81.0 schema for this block has no "managed" attribute at all (verified
  # via terraform providers schema -json in an isolated scratch dir) — only
  # admin_group_object_ids/azure_rbac_enabled/tenant_id, exactly matching
  # what PRD actually lists as attributes (the "(managed AAD)" is just
  # describing what this whole feature IS, not naming an extra attribute).
  command = plan

  module {
    source = "./modules/aks"
  }

  variables {
    resource_group_name       = "opencp-dev-control-plane-opencp"
    location                  = "westus2"
    cluster_name              = "opencp-dev-aks"
    dns_prefix                = "opencp-dev-aks"
    kubernetes_version        = "1.36.2"
    node_vm_size              = "Standard_D4s_v7"
    node_count                = 3
    zones                     = ["1", "2", "3"]
    max_pods                  = 250
    node_subnet_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
    pod_cidr                  = "172.16.0.0/13"
    service_cidr              = "172.24.0.0/14"
    dns_service_ip            = "172.24.0.10"
    outbound_type             = "loadBalancer"
    control_plane_uami_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-cp-uami"
    kubelet_uami_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-kubelet-uami"
    kubelet_uami_client_id    = "11111111-1111-1111-1111-111111111111"
    kubelet_uami_object_id    = "22222222-2222-2222-2222-222222222222"
    local_account_disabled    = true
    oidc_issuer_enabled       = true
    workload_identity_enabled = true
    admin_username            = "azureuser"
    ssh_public_key            = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDUMMYKEYFORTESTFIXTURESONLYDONOTUSE00 dummy-test-key@opencp-dev-tests"
    upgrade_channel           = "stable"
    node_os_upgrade_channel   = "NodeImage"
    enable_azure_rbac         = true
    admin_group_object_ids    = ["11111111-1111-1111-1111-111111111111"]
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.azure_active_directory_role_based_access_control[0].azure_rbac_enabled == true
    error_message = "azure_active_directory_role_based_access_control.azure_rbac_enabled must equal var.enable_azure_rbac"
  }

  assert {
    condition     = toset(azurerm_kubernetes_cluster.this.azure_active_directory_role_based_access_control[0].admin_group_object_ids) == toset(["11111111-1111-1111-1111-111111111111"])
    error_message = "azure_active_directory_role_based_access_control.admin_group_object_ids must equal var.admin_group_object_ids, not hardcoded (R-01 lesson: uses a non-placeholder-matching value)"
  }
}

run "aad_rbac_disabled_when_config_says_false" {
  # I-05, R-01 lesson applied proactively: a single run using true/non-empty
  # values can't distinguish "reads var.enable_azure_rbac" from "hardcoded
  # to true regardless of input" — supplies false + an empty admin group
  # list to prove both fields are genuinely wired.
  command = plan

  module {
    source = "./modules/aks"
  }

  variables {
    resource_group_name       = "opencp-dev-control-plane-opencp"
    location                  = "westus2"
    cluster_name              = "opencp-dev-aks"
    dns_prefix                = "opencp-dev-aks"
    kubernetes_version        = "1.36.2"
    node_vm_size              = "Standard_D4s_v7"
    node_count                = 3
    zones                     = ["1", "2", "3"]
    max_pods                  = 250
    node_subnet_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
    pod_cidr                  = "172.16.0.0/13"
    service_cidr              = "172.24.0.0/14"
    dns_service_ip            = "172.24.0.10"
    outbound_type             = "loadBalancer"
    control_plane_uami_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-cp-uami"
    kubelet_uami_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-kubelet-uami"
    kubelet_uami_client_id    = "11111111-1111-1111-1111-111111111111"
    kubelet_uami_object_id    = "22222222-2222-2222-2222-222222222222"
    local_account_disabled    = true
    oidc_issuer_enabled       = true
    workload_identity_enabled = true
    admin_username            = "azureuser"
    ssh_public_key            = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDUMMYKEYFORTESTFIXTURESONLYDONOTUSE00 dummy-test-key@opencp-dev-tests"
    upgrade_channel           = "stable"
    node_os_upgrade_channel   = "NodeImage"
    enable_azure_rbac         = false
    admin_group_object_ids    = []
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.azure_active_directory_role_based_access_control[0].azure_rbac_enabled == false
    error_message = "azure_active_directory_role_based_access_control.azure_rbac_enabled must reflect a false var.enable_azure_rbac, not always emit true"
  }

  assert {
    condition     = length(azurerm_kubernetes_cluster.this.azure_active_directory_role_based_access_control[0].admin_group_object_ids) == 0
    error_message = "azure_active_directory_role_based_access_control.admin_group_object_ids must reflect an empty var.admin_group_object_ids, not always emit a hardcoded group"
  }
}

run "identity_is_user_assigned_with_control_plane_and_kubelet_uami" {
  # I-06: written BEFORE identity/kubelet_identity carry real UAMI wiring —
  # expected red first (the I-01 placeholder hardcodes type=SystemAssigned
  # with no identity_ids/kubelet_identity at all). DL-4/R-5: kubelet identity
  # wiring is the classic Terraform-on-AKS failure mode, hence the dedicated
  # native test coverage this row explicitly calls for.
  command = plan

  module {
    source = "./modules/aks"
  }

  variables {
    resource_group_name       = "opencp-dev-control-plane-opencp"
    location                  = "westus2"
    cluster_name              = "opencp-dev-aks"
    dns_prefix                = "opencp-dev-aks"
    kubernetes_version        = "1.36.2"
    node_vm_size              = "Standard_D4s_v7"
    node_count                = 3
    zones                     = ["1", "2", "3"]
    max_pods                  = 250
    node_subnet_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
    pod_cidr                  = "172.16.0.0/13"
    service_cidr              = "172.24.0.0/14"
    dns_service_ip            = "172.24.0.10"
    outbound_type             = "loadBalancer"
    control_plane_uami_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-cp-uami"
    kubelet_uami_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-kubelet-uami"
    kubelet_uami_client_id    = "33333333-3333-3333-3333-333333333333"
    kubelet_uami_object_id    = "44444444-4444-4444-4444-444444444444"
    local_account_disabled    = true
    oidc_issuer_enabled       = true
    workload_identity_enabled = true
    admin_username            = "azureuser"
    ssh_public_key            = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDUMMYKEYFORTESTFIXTURESONLYDONOTUSE00 dummy-test-key@opencp-dev-tests"
    upgrade_channel           = "stable"
    node_os_upgrade_channel   = "NodeImage"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.identity[0].type == "UserAssigned"
    error_message = "identity.type must be \"UserAssigned\" (DL-4) — the I-01 placeholder used SystemAssigned"
  }

  assert {
    condition     = toset(azurerm_kubernetes_cluster.this.identity[0].identity_ids) == toset(["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-cp-uami"])
    error_message = "identity.identity_ids must equal [var.control_plane_uami_id], not hardcoded (R-01 lesson: uses a non-placeholder id)"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.kubelet_identity[0].user_assigned_identity_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-kubelet-uami"
    error_message = "kubelet_identity.user_assigned_identity_id must equal var.kubelet_uami_id (R-5)"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.kubelet_identity[0].client_id == "33333333-3333-3333-3333-333333333333"
    error_message = "kubelet_identity.client_id must equal var.kubelet_uami_client_id, not hardcoded (R-01 lesson: uses a non-placeholder value)"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.kubelet_identity[0].object_id == "44444444-4444-4444-4444-444444444444"
    error_message = "kubelet_identity.object_id must equal var.kubelet_uami_object_id (the kubelet UAMI's principal_id), not hardcoded (R-01 lesson: uses a non-placeholder value)"
  }
}

run "local_account_oidc_and_workload_identity_all_enabled" {
  # I-07: written BEFORE these 3 attributes exist on the resource — expected
  # red first (mock_provider defaults them to null/false-ish garbage until
  # explicitly wired).
  command = plan

  module {
    source = "./modules/aks"
  }

  variables {
    resource_group_name       = "opencp-dev-control-plane-opencp"
    location                  = "westus2"
    cluster_name              = "opencp-dev-aks"
    dns_prefix                = "opencp-dev-aks"
    kubernetes_version        = "1.36.2"
    node_vm_size              = "Standard_D4s_v7"
    node_count                = 3
    zones                     = ["1", "2", "3"]
    max_pods                  = 250
    node_subnet_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
    pod_cidr                  = "172.16.0.0/13"
    service_cidr              = "172.24.0.0/14"
    dns_service_ip            = "172.24.0.10"
    outbound_type             = "loadBalancer"
    control_plane_uami_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-cp-uami"
    kubelet_uami_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-kubelet-uami"
    kubelet_uami_client_id    = "55555555-5555-5555-5555-555555555555"
    kubelet_uami_object_id    = "66666666-6666-6666-6666-666666666666"
    local_account_disabled    = true
    oidc_issuer_enabled       = true
    workload_identity_enabled = true
    admin_username            = "azureuser"
    ssh_public_key            = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDUMMYKEYFORTESTFIXTURESONLYDONOTUSE00 dummy-test-key@opencp-dev-tests"
    upgrade_channel           = "stable"
    node_os_upgrade_channel   = "NodeImage"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.local_account_disabled == true
    error_message = "local_account_disabled must equal var.local_account_disabled"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.oidc_issuer_enabled == true
    error_message = "oidc_issuer_enabled must equal var.oidc_issuer_enabled"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.workload_identity_enabled == true
    error_message = "workload_identity_enabled must equal var.workload_identity_enabled"
  }
}

run "local_account_oidc_and_workload_identity_read_var_not_hardcoded" {
  # I-07, R-01 lesson: a same-as-PRD-default (all true) test can't
  # distinguish "reads config" from "hardcoded to true" — supplies false to
  # prove all 3 are genuinely wired, not always emitting PRD's stated values.
  command = plan

  module {
    source = "./modules/aks"
  }

  variables {
    resource_group_name       = "opencp-dev-control-plane-opencp"
    location                  = "westus2"
    cluster_name              = "opencp-dev-aks"
    dns_prefix                = "opencp-dev-aks"
    kubernetes_version        = "1.36.2"
    node_vm_size              = "Standard_D4s_v7"
    node_count                = 3
    zones                     = ["1", "2", "3"]
    max_pods                  = 250
    node_subnet_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
    pod_cidr                  = "172.16.0.0/13"
    service_cidr              = "172.24.0.0/14"
    dns_service_ip            = "172.24.0.10"
    outbound_type             = "loadBalancer"
    control_plane_uami_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-cp-uami"
    kubelet_uami_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-kubelet-uami"
    kubelet_uami_client_id    = "77777777-7777-7777-7777-777777777777"
    kubelet_uami_object_id    = "88888888-8888-8888-8888-888888888888"
    local_account_disabled    = false
    oidc_issuer_enabled       = false
    workload_identity_enabled = false
    admin_username            = "azureuser"
    ssh_public_key            = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDUMMYKEYFORTESTFIXTURESONLYDONOTUSE00 dummy-test-key@opencp-dev-tests"
    upgrade_channel           = "stable"
    node_os_upgrade_channel   = "NodeImage"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.local_account_disabled == false
    error_message = "local_account_disabled must reflect a false var.local_account_disabled, not always emit true"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.oidc_issuer_enabled == false
    error_message = "oidc_issuer_enabled must reflect a false var.oidc_issuer_enabled, not always emit true"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.workload_identity_enabled == false
    error_message = "workload_identity_enabled must reflect a false var.workload_identity_enabled, not always emit true"
  }
}

run "linux_profile_carries_admin_username_and_ssh_key" {
  # I-08 (DL-7): written BEFORE linux_profile exists on the resource —
  # expected red first. Required for the node-SSH-over-Bastion path (no key
  # => no user to SSH as). Uses a non-default admin_username/key value (R-01
  # lesson) since there's no matching config field for admin_username at all
  # (unlike I-03/I-05/I-07's fields) — a plain default-value test here could
  # never distinguish "reads the variable" from "hardcoded", so this run
  # deliberately supplies values that do NOT match modules/aks's own
  # var.admin_username default ("azureuser").
  command = plan

  module {
    source = "./modules/aks"
  }

  variables {
    resource_group_name       = "opencp-dev-control-plane-opencp"
    location                  = "westus2"
    cluster_name              = "opencp-dev-aks"
    dns_prefix                = "opencp-dev-aks"
    kubernetes_version        = "1.36.2"
    node_vm_size              = "Standard_D4s_v7"
    node_count                = 3
    zones                     = ["1", "2", "3"]
    max_pods                  = 250
    node_subnet_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
    pod_cidr                  = "172.16.0.0/13"
    service_cidr              = "172.24.0.0/14"
    dns_service_ip            = "172.24.0.10"
    outbound_type             = "loadBalancer"
    control_plane_uami_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-cp-uami"
    kubelet_uami_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-kubelet-uami"
    kubelet_uami_client_id    = "99999999-9999-9999-9999-999999999999"
    kubelet_uami_object_id    = "88888888-8888-8888-8888-888888888888"
    local_account_disabled    = true
    oidc_issuer_enabled       = true
    workload_identity_enabled = true
    admin_username            = "opencp-node-admin"
    ssh_public_key            = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5NOT-THE-DEFAULT-KEY opencp-non-default-test-key"
    upgrade_channel           = "stable"
    node_os_upgrade_channel   = "NodeImage"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.linux_profile[0].admin_username == "opencp-node-admin"
    error_message = "linux_profile.admin_username must equal var.admin_username, not hardcoded (R-01 lesson: uses a non-default value)"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.linux_profile[0].ssh_key[0].key_data == "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5NOT-THE-DEFAULT-KEY opencp-non-default-test-key"
    error_message = "linux_profile.ssh_key.key_data must equal var.ssh_public_key, not hardcoded (R-01 lesson: uses a non-default value)"
  }
}

run "addons_emit_oms_agent_and_monitor_metrics_when_enabled" {
  # I-09: written BEFORE oms_agent/monitor_metrics exist on the resource —
  # expected red first. oms_agent requires log_analytics_workspace_id
  # (verified via terraform providers schema -json — no drift from PRD, but
  # PRD's own §16 flags that no resource creates this workspace in the
  # current mapping) — an operator must reference an existing one.
  command = plan

  module {
    source = "./modules/aks"
  }

  variables {
    resource_group_name           = "opencp-dev-control-plane-opencp"
    location                      = "westus2"
    cluster_name                  = "opencp-dev-aks"
    dns_prefix                    = "opencp-dev-aks"
    kubernetes_version            = "1.36.2"
    node_vm_size                  = "Standard_D4s_v7"
    node_count                    = 3
    zones                         = ["1", "2", "3"]
    max_pods                      = 250
    node_subnet_id                = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
    pod_cidr                      = "172.16.0.0/13"
    service_cidr                  = "172.24.0.0/14"
    dns_service_ip                = "172.24.0.10"
    outbound_type                 = "loadBalancer"
    control_plane_uami_id         = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-cp-uami"
    kubelet_uami_id               = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-kubelet-uami"
    kubelet_uami_client_id        = "11111111-1111-1111-1111-111111111111"
    kubelet_uami_object_id        = "22222222-2222-2222-2222-222222222222"
    ssh_public_key                = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDUMMYKEYFORTESTFIXTURESONLYDONOTUSE00 dummy-test-key@opencp-dev-tests"
    upgrade_channel               = "stable"
    node_os_upgrade_channel       = "NodeImage"
    monitoring_enabled            = true
    log_analytics_workspace_id    = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.OperationalInsights/workspaces/opencp-dev-law"
    azure_monitor_metrics_enabled = true
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.oms_agent[0].log_analytics_workspace_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.OperationalInsights/workspaces/opencp-dev-law"
    error_message = "oms_agent.log_analytics_workspace_id must equal var.log_analytics_workspace_id when var.monitoring_enabled and a workspace id are both set"
  }

  assert {
    condition     = length(azurerm_kubernetes_cluster.this.monitor_metrics) == 1
    error_message = "monitor_metrics must be present when var.azure_monitor_metrics_enabled = true"
  }
}

run "oms_agent_absent_without_workspace_id" {
  # I-09: monitoring_enabled=true alone must NOT be enough to emit oms_agent
  # — azurerm rejects the block without a real log_analytics_workspace_id,
  # and no resource in this mapping creates one (PRD §16). Soft-disable on
  # missing input, same pattern as aks.apiServerSubnet: "".
  command = plan

  module {
    source = "./modules/aks"
  }

  variables {
    resource_group_name        = "opencp-dev-control-plane-opencp"
    location                   = "westus2"
    cluster_name               = "opencp-dev-aks"
    dns_prefix                 = "opencp-dev-aks"
    kubernetes_version         = "1.36.2"
    node_vm_size               = "Standard_D4s_v7"
    node_count                 = 3
    zones                      = ["1", "2", "3"]
    max_pods                   = 250
    node_subnet_id             = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
    pod_cidr                   = "172.16.0.0/13"
    service_cidr               = "172.24.0.0/14"
    dns_service_ip             = "172.24.0.10"
    outbound_type              = "loadBalancer"
    control_plane_uami_id      = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-cp-uami"
    kubelet_uami_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-kubelet-uami"
    kubelet_uami_client_id     = "33333333-3333-3333-3333-333333333333"
    kubelet_uami_object_id     = "44444444-4444-4444-4444-444444444444"
    ssh_public_key             = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDUMMYKEYFORTESTFIXTURESONLYDONOTUSE00 dummy-test-key@opencp-dev-tests"
    upgrade_channel            = "stable"
    node_os_upgrade_channel    = "NodeImage"
    monitoring_enabled         = true
    log_analytics_workspace_id = null
  }

  assert {
    condition     = length(azurerm_kubernetes_cluster.this.oms_agent) == 0
    error_message = "oms_agent must be entirely absent when var.log_analytics_workspace_id is null/empty, even if var.monitoring_enabled = true"
  }
}

run "monitor_metrics_toggles_independently_of_oms_agent" {
  # I-09: proves the two addon toggles are genuinely independent, not
  # accidentally coupled — monitoring off (and no workspace) but
  # azureMonitorMetrics on should still emit monitor_metrics alone.
  command = plan

  module {
    source = "./modules/aks"
  }

  variables {
    resource_group_name           = "opencp-dev-control-plane-opencp"
    location                      = "westus2"
    cluster_name                  = "opencp-dev-aks"
    dns_prefix                    = "opencp-dev-aks"
    kubernetes_version            = "1.36.2"
    node_vm_size                  = "Standard_D4s_v7"
    node_count                    = 3
    zones                         = ["1", "2", "3"]
    max_pods                      = 250
    node_subnet_id                = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
    pod_cidr                      = "172.16.0.0/13"
    service_cidr                  = "172.24.0.0/14"
    dns_service_ip                = "172.24.0.10"
    outbound_type                 = "loadBalancer"
    control_plane_uami_id         = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-cp-uami"
    kubelet_uami_id               = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-kubelet-uami"
    kubelet_uami_client_id        = "55555555-5555-5555-5555-555555555555"
    kubelet_uami_object_id        = "66666666-6666-6666-6666-666666666666"
    ssh_public_key                = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDUMMYKEYFORTESTFIXTURESONLYDONOTUSE00 dummy-test-key@opencp-dev-tests"
    upgrade_channel               = "stable"
    node_os_upgrade_channel       = "NodeImage"
    monitoring_enabled            = false
    azure_monitor_metrics_enabled = true
  }

  assert {
    condition     = length(azurerm_kubernetes_cluster.this.oms_agent) == 0
    error_message = "oms_agent must be absent when var.monitoring_enabled = false"
  }

  assert {
    condition     = length(azurerm_kubernetes_cluster.this.monitor_metrics) == 1
    error_message = "monitor_metrics must still be present when var.azure_monitor_metrics_enabled = true, independent of oms_agent"
  }
}

run "upgrade_channels_carry_config_values" {
  # I-10: written BEFORE automatic_upgrade_channel/node_os_upgrade_channel
  # exist on the resource — expected red first. R-3 provider-drift note:
  # PRD §8.4 names these "automatic_channel_upgrade"/"node_os_channel_upgrade"
  # — empirically verified against the pinned azurerm 4.81.0 schema that the
  # real names swap the word order: "automatic_upgrade_channel"/
  # "node_os_upgrade_channel". Neither attribute exists under PRD's stated
  # name at all (confirmed via terraform providers schema -json).
  command = plan

  module {
    source = "./modules/aks"
  }

  variables {
    resource_group_name     = "opencp-dev-control-plane-opencp"
    location                = "westus2"
    cluster_name            = "opencp-dev-aks"
    dns_prefix              = "opencp-dev-aks"
    kubernetes_version      = "1.36.2"
    node_vm_size            = "Standard_D4s_v7"
    node_count              = 3
    zones                   = ["1", "2", "3"]
    max_pods                = 250
    node_subnet_id          = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
    pod_cidr                = "172.16.0.0/13"
    service_cidr            = "172.24.0.0/14"
    dns_service_ip          = "172.24.0.10"
    outbound_type           = "loadBalancer"
    control_plane_uami_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-cp-uami"
    kubelet_uami_id         = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-kubelet-uami"
    kubelet_uami_client_id  = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"
    kubelet_uami_object_id  = "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"
    ssh_public_key          = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDUMMYKEYFORTESTFIXTURESONLYDONOTUSE00 dummy-test-key@opencp-dev-tests"
    upgrade_channel         = "stable"
    node_os_upgrade_channel = "NodeImage"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.automatic_upgrade_channel == "stable"
    error_message = "automatic_upgrade_channel must equal var.upgrade_channel"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.node_os_upgrade_channel == "NodeImage"
    error_message = "node_os_upgrade_channel must equal var.node_os_upgrade_channel"
  }
}

run "upgrade_channels_read_var_not_hardcoded" {
  # I-10, R-01 lesson: a same-as-default (stable/NodeImage) test alone can't
  # distinguish "reads config" from "hardcoded to PRD's example values" —
  # supplies different, still-valid azurerm enum values to prove genuine
  # wiring.
  command = plan

  module {
    source = "./modules/aks"
  }

  variables {
    resource_group_name     = "opencp-dev-control-plane-opencp"
    location                = "westus2"
    cluster_name            = "opencp-dev-aks"
    dns_prefix              = "opencp-dev-aks"
    kubernetes_version      = "1.36.2"
    node_vm_size            = "Standard_D4s_v7"
    node_count              = 3
    zones                   = ["1", "2", "3"]
    max_pods                = 250
    node_subnet_id          = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
    pod_cidr                = "172.16.0.0/13"
    service_cidr            = "172.24.0.0/14"
    dns_service_ip          = "172.24.0.10"
    outbound_type           = "loadBalancer"
    control_plane_uami_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-cp-uami"
    kubelet_uami_id         = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-kubelet-uami"
    kubelet_uami_client_id  = "cccccccc-cccc-cccc-cccc-cccccccccccc"
    kubelet_uami_object_id  = "dddddddd-dddd-dddd-dddd-dddddddddddd"
    ssh_public_key          = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDUMMYKEYFORTESTFIXTURESONLYDONOTUSE00 dummy-test-key@opencp-dev-tests"
    upgrade_channel         = "rapid"
    node_os_upgrade_channel = "Unmanaged"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.automatic_upgrade_channel == "rapid"
    error_message = "automatic_upgrade_channel must reflect a non-default var.upgrade_channel, not always emit \"stable\""
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.node_os_upgrade_channel == "Unmanaged"
    error_message = "node_os_upgrade_channel must reflect a non-default var.node_os_upgrade_channel, not always emit \"NodeImage\""
  }
}

run "upgrade_channels_null_when_config_omits_them" {
  # I-10, adversarial-review finding: both channels are genuinely OPTIONAL
  # in the config schema (inputs/schema.cue) and in azurerm's own schema —
  # they were wrongly treated as required-with-no-default, which silently
  # produced no channel at all for any real config that legitimately omits
  # them (zero diagnostic). Variables now default to null; this run omits
  # both entirely (relying on the defaults) to prove null passes through
  # cleanly rather than erroring, mirroring the established
  # vnet_integration_skipped_when_apiserver_subnet_empty /
  # oms_agent_absent_without_workspace_id soft-disable pattern.
  command = plan

  module {
    source = "./modules/aks"
  }

  variables {
    resource_group_name    = "opencp-dev-control-plane-opencp"
    location               = "westus2"
    cluster_name           = "opencp-dev-aks"
    dns_prefix             = "opencp-dev-aks"
    kubernetes_version     = "1.36.2"
    node_vm_size           = "Standard_D4s_v7"
    node_count             = 3
    zones                  = ["1", "2", "3"]
    max_pods               = 250
    node_subnet_id         = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
    pod_cidr               = "172.16.0.0/13"
    service_cidr           = "172.24.0.0/14"
    dns_service_ip         = "172.24.0.10"
    outbound_type          = "loadBalancer"
    control_plane_uami_id  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-cp-uami"
    kubelet_uami_id        = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-kubelet-uami"
    kubelet_uami_client_id = "eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee"
    kubelet_uami_object_id = "ffffffff-ffff-ffff-ffff-ffffffffffff"
    ssh_public_key         = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDUMMYKEYFORTESTFIXTURESONLYDONOTUSE00 dummy-test-key@opencp-dev-tests"
    # upgrade_channel / node_os_upgrade_channel deliberately OMITTED here.
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.automatic_upgrade_channel == null
    error_message = "automatic_upgrade_channel must be null when var.upgrade_channel is omitted, not error and not a hardcoded default"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.node_os_upgrade_channel == null
    error_message = "node_os_upgrade_channel must be null when var.node_os_upgrade_channel is omitted, not error and not a hardcoded default"
  }
}

run "full_acceptance_private_systemdns_vnetinteg_uami_rbac_disablelocal_linuxprofile" {
  # I-13: the Tracker row's own Acceptance text names 7 features together —
  # "private+systemDNS+integ+UAMI+RBAC+disableLocal+linux_profile" — and every
  # prior I-01..I-12 run above ASSERTS exactly ONE (or one narrow pair) of
  # those. None of them asserts all 7 hold SIMULTANEOUSLY on a single resource
  # instance, which is what catches a cross-feature interaction bug (e.g. one
  # dynamic block's for_each condition accidentally keying off another
  # feature's variable) that no single-feature run could ever see. This run is
  # that consolidated proof.
  #
  # Precision on that claim (adversarial-review finding, round 1): the
  # isolation above is in the ASSERTIONS, not the fixtures — several prior
  # runs already SET most of the 7 features' variables jointly (run
  # "private_cluster_system_dns_and_vnet_integration_when_apiserver_subnet_set"
  # sets disableLocal/OIDC/workload-identity/admin/ssh too, and
  # var.enable_azure_rbac defaults to true everywhere). The genuinely new
  # CONFIGURATION combination here is enable_azure_rbac +
  # admin_group_object_ids together with apiserver_subnet_id. The review
  # confirmed this run's marginal fault-detection power is real and non-zero:
  # a cross-feature mutation making admin_group_object_ids depend on
  # apiserver_subnet_id is caught by this run alone and by none of the 19.
  #
  # All 7 features are implemented already (I-04..I-08); this run is
  # expected to be green on first execution — its TDD value is as a
  # regression guard against future cross-feature breakage, not as a driver
  # of new implementation (same "verification consolidation" shape as the
  # D-02/F-05/G-05 native-test items elsewhere in the Tracker). Mutation
  # testing, not a red phase, is therefore this run's correctness proof.
  #
  # R-01 lesson, applied per-attribute (adversarial-review findings 1 and 2):
  # every literal below that could otherwise be hardcoded in the module is
  # deliberately DISTINCT from the value every other run uses — the "-i13"
  # apiserver subnet suffix, admin_username, and the ssh key. The review
  # proved this mattered: the apiserver subnet literal had been byte-identical
  # across this file AND both root test files, so hardcoding
  # api_server_access_profile.subnet_id to it left all 20 runs green — an
  # R-01-class hole no run in the suite could see until this one varied it.
  command = plan

  module {
    source = "./modules/aks"
  }

  variables {
    resource_group_name       = "opencp-dev-control-plane-opencp"
    location                  = "westus2"
    cluster_name              = "opencp-dev-aks"
    dns_prefix                = "opencp-dev-aks"
    kubernetes_version        = "1.36.2"
    node_vm_size              = "Standard_D4s_v7"
    node_count                = 3
    zones                     = ["1", "2", "3"]
    max_pods                  = 250
    node_subnet_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-aks-nodepool1"
    pod_cidr                  = "172.16.0.0/13"
    service_cidr              = "172.24.0.0/14"
    dns_service_ip            = "172.24.0.10"
    outbound_type             = "loadBalancer"
    apiserver_subnet_id       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-snet-apiserver-i13"
    enable_azure_rbac         = true
    admin_group_object_ids    = ["99999999-9999-9999-9999-999999999999"]
    control_plane_uami_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-cp-uami"
    kubelet_uami_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-kubelet-uami"
    kubelet_uami_client_id    = "aaaaaaaa-1111-2222-3333-444444444444"
    kubelet_uami_object_id    = "bbbbbbbb-1111-2222-3333-444444444444"
    local_account_disabled    = true
    oidc_issuer_enabled       = true
    workload_identity_enabled = true
    admin_username            = "opencp-i13-node-admin"
    ssh_public_key            = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5I13-CONSOLIDATED-RUN-KEY opencp-i13-test-key"
    upgrade_channel           = "stable"
    node_os_upgrade_channel   = "NodeImage"
  }

  # private + systemDNS (I-04)
  assert {
    condition     = azurerm_kubernetes_cluster.this.private_cluster_enabled == true && azurerm_kubernetes_cluster.this.private_dns_zone_id == "System"
    error_message = "full-acceptance: private_cluster_enabled must be true with private_dns_zone_id \"System\" (private + systemDNS)"
  }

  # integ — API Server VNet Integration (I-04)
  assert {
    condition     = azurerm_kubernetes_cluster.this.api_server_access_profile[0].subnet_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-snet-apiserver-i13" && azurerm_kubernetes_cluster.this.api_server_access_profile[0].virtual_network_integration_enabled == true
    error_message = "full-acceptance: api_server_access_profile must carry the apiserver subnet id with virtual_network_integration_enabled = true (integ)"
  }

  # UAMI — control-plane + kubelet identity (I-06)
  assert {
    condition     = azurerm_kubernetes_cluster.this.identity[0].type == "UserAssigned" && toset(azurerm_kubernetes_cluster.this.identity[0].identity_ids) == toset(["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-cp-uami"]) && azurerm_kubernetes_cluster.this.kubelet_identity[0].user_assigned_identity_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-aks-kubelet-uami" && azurerm_kubernetes_cluster.this.kubelet_identity[0].client_id == "aaaaaaaa-1111-2222-3333-444444444444" && azurerm_kubernetes_cluster.this.kubelet_identity[0].object_id == "bbbbbbbb-1111-2222-3333-444444444444"
    error_message = "full-acceptance: identity must be UserAssigned with the control-plane UAMI, and kubelet_identity must carry the kubelet UAMI's id/client_id/object_id (UAMI)"
  }

  # RBAC — managed Azure AD RBAC (I-05)
  assert {
    condition     = azurerm_kubernetes_cluster.this.azure_active_directory_role_based_access_control[0].azure_rbac_enabled == true && toset(azurerm_kubernetes_cluster.this.azure_active_directory_role_based_access_control[0].admin_group_object_ids) == toset(["99999999-9999-9999-9999-999999999999"])
    error_message = "full-acceptance: azure_active_directory_role_based_access_control must have azure_rbac_enabled = true with the configured admin group (RBAC)"
  }

  # disableLocal (I-07)
  assert {
    condition     = azurerm_kubernetes_cluster.this.local_account_disabled == true
    error_message = "full-acceptance: local_account_disabled must be true (disableLocal)"
  }

  # linux_profile (I-08, DL-7)
  assert {
    condition     = azurerm_kubernetes_cluster.this.linux_profile[0].admin_username == "opencp-i13-node-admin" && azurerm_kubernetes_cluster.this.linux_profile[0].ssh_key[0].key_data == "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5I13-CONSOLIDATED-RUN-KEY opencp-i13-test-key"
    error_message = "full-acceptance: linux_profile must carry admin_username and the ssh_key key_data (linux_profile)"
  }
}
