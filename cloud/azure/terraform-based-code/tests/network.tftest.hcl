# =============================================================================
# tests/network.tftest.hcl — native mock_provider test for modules/network
# (F-05, PRD §14 T1, DL-15). Tests the module directly (not the root config),
# with `mock_provider "azurerm"` fully faking the provider — no real Azure
# credentials needed, no backend involved at all. This is the correct
# mechanism for module-level TDD going forward; retro-fitted onto F-01 after
# the operator flagged it wasn't used the first time.
# =============================================================================

mock_provider "azurerm" {}

run "resource_group_has_correct_name_and_location" {
  command = plan

  module {
    source = "./modules/network"
  }

  variables {
    resource_group_name  = "opencp-dev-control-plane-opencp"
    location              = "westus2"
    vnet_name             = "opencp-dev-vnet"
    vnet_address_prefixes = ["10.68.18.0/24", "10.68.19.0/24"]
  }

  assert {
    condition     = azurerm_resource_group.this.name == "opencp-dev-control-plane-opencp"
    error_message = "azurerm_resource_group.this.name must equal var.resource_group_name"
  }

  assert {
    condition     = azurerm_resource_group.this.location == "westus2"
    error_message = "azurerm_resource_group.this.location must equal var.location"
  }
}

run "vnet_has_both_address_prefixes" {
  # F-02, DL-3: written BEFORE the VNet resource/variables exist — expected
  # to fail red first (undeclared variable / undeclared resource).
  command = plan

  module {
    source = "./modules/network"
  }

  variables {
    resource_group_name  = "opencp-dev-control-plane-opencp"
    location              = "westus2"
    vnet_name             = "opencp-dev-vnet"
    vnet_address_prefixes = ["10.68.18.0/24", "10.68.19.0/24"]
  }

  assert {
    condition     = contains(azurerm_virtual_network.this.address_space, "10.68.18.0/24")
    error_message = "azurerm_virtual_network.this.address_space must contain 10.68.18.0/24"
  }

  assert {
    condition     = contains(azurerm_virtual_network.this.address_space, "10.68.19.0/24")
    error_message = "azurerm_virtual_network.this.address_space must contain 10.68.19.0/24"
  }

  assert {
    condition     = length(azurerm_virtual_network.this.address_space) == 2
    error_message = "azurerm_virtual_network.this.address_space must have exactly 2 prefixes (DL-3)"
  }
}

run "subnets_delegated_only_where_set" {
  # F-03, DL-5: written BEFORE var.subnets / azurerm_subnet exist — expected
  # to fail red first.
  command = plan

  module {
    source = "./modules/network"
  }

  variables {
    resource_group_name  = "opencp-dev-control-plane-opencp"
    location              = "westus2"
    vnet_name             = "opencp-dev-vnet"
    vnet_address_prefixes = ["10.68.18.0/24", "10.68.19.0/24"]
    subnets = [
      {
        name           = "opencp-dev-aks-nodepool1"
        address_prefix = "10.68.18.128/26"
        delegation     = null
      },
      {
        name           = "opencp-dev-snet-apiserver"
        address_prefix = "10.68.19.0/28"
        delegation     = "Microsoft.ContainerService/managedClusters"
      },
    ]
  }

  assert {
    condition     = length(azurerm_subnet.this["opencp-dev-aks-nodepool1"].delegation) == 0
    error_message = "a subnet with no delegation configured must have no delegation block"
  }

  assert {
    condition     = azurerm_subnet.this["opencp-dev-snet-apiserver"].delegation[0].service_delegation[0].name == "Microsoft.ContainerService/managedClusters"
    error_message = "a delegated subnet must carry the correct service_delegation name"
  }

  assert {
    condition     = azurerm_subnet.this["opencp-dev-aks-nodepool1"].address_prefixes[0] == "10.68.18.128/26"
    error_message = "subnet address_prefixes must match the configured address_prefix"
  }
}

run "outputs_expose_real_subnet_ids_vnet_id_rg_name" {
  # F-04: written BEFORE outputs.tf's subnet_ids is real — expected to fail
  # red first (subnet_ids is still the MOCK map, so the lookups return null).
  # Uses `apply` (fully mocked, no real infra) because .id is unknown at
  # plan time even under mock_provider — it only resolves after apply.
  command = apply

  module {
    source = "./modules/network"
  }

  variables {
    resource_group_name  = "opencp-dev-control-plane-opencp"
    location              = "westus2"
    vnet_name             = "opencp-dev-vnet"
    vnet_address_prefixes = ["10.68.18.0/24", "10.68.19.0/24"]
    subnets = [
      { name = "opencp-dev-aks-nodepool1", address_prefix = "10.68.18.128/26", delegation = null },
      { name = "opencp-dev-snet-apiserver", address_prefix = "10.68.19.0/28", delegation = "Microsoft.ContainerService/managedClusters" },
    ]
  }

  assert {
    condition     = output.subnet_ids["opencp-dev-aks-nodepool1"] == azurerm_subnet.this["opencp-dev-aks-nodepool1"].id
    error_message = "subnet_ids must map each subnet name to its real resource id"
  }

  assert {
    condition     = output.subnet_ids["opencp-dev-snet-apiserver"] == azurerm_subnet.this["opencp-dev-snet-apiserver"].id
    error_message = "subnet_ids must map each subnet name to its real resource id"
  }

  assert {
    condition     = output.vnet_id == azurerm_virtual_network.this.id
    error_message = "vnet_id must reference the real VNet resource id"
  }

  assert {
    condition     = output.rg_name == azurerm_resource_group.this.name
    error_message = "rg_name must reference the real RG resource name"
  }
}
