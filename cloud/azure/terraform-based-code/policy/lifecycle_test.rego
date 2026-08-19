package opencp.policy

test_deny_when_delete_planned if {
	fixture := {"resource_changes": [{
		"address": "module.network.azurerm_subnet.example",
		"type": "azurerm_subnet",
		"change": {"actions": ["delete"], "after": null},
	}]}
	msgs := deny with input as fixture
	count(msgs) == 1
}

test_allow_when_no_deletes if {
	fixture := {"resource_changes": [{
		"address": "module.network.azurerm_subnet.example",
		"type": "azurerm_subnet",
		"change": {"actions": ["create"], "after": {}},
	}]}
	msgs := deny with input as fixture
	count(msgs) == 0
}
