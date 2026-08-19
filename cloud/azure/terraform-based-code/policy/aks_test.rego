package opencp.policy

test_deny_when_not_private_cluster if {
	fixture := {"resource_changes": [{
		"address": "module.aks.azurerm_kubernetes_cluster.this",
		"type": "azurerm_kubernetes_cluster",
		"change": {"actions": ["create"], "after": {"private_cluster_enabled": false, "private_dns_zone_id": "System"}},
	}]}
	msgs := deny with input as fixture
	count(msgs) == 1
}

test_deny_when_not_system_dns if {
	fixture := {"resource_changes": [{
		"address": "module.aks.azurerm_kubernetes_cluster.this",
		"type": "azurerm_kubernetes_cluster",
		"change": {"actions": ["create"], "after": {"private_cluster_enabled": true, "private_dns_zone_id": "Custom"}},
	}]}
	msgs := deny with input as fixture
	count(msgs) == 1
}

test_allow_when_private_and_system_dns if {
	fixture := {"resource_changes": [{
		"address": "module.aks.azurerm_kubernetes_cluster.this",
		"type": "azurerm_kubernetes_cluster",
		"change": {"actions": ["create"], "after": {"private_cluster_enabled": true, "private_dns_zone_id": "System"}},
	}]}
	msgs := deny with input as fixture
	count(msgs) == 0
}
