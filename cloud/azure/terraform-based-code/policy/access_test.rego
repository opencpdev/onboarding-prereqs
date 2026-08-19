package opencp.policy

test_deny_when_ca_enforced if {
	fixture := {"resource_changes": [{
		"address": "module.access.azuread_conditional_access_policy.this",
		"type": "azuread_conditional_access_policy",
		"change": {"actions": ["create"], "after": {"state": "enabled"}},
	}]}
	msgs := deny with input as fixture
	count(msgs) == 1
}

test_allow_when_ca_report_only if {
	fixture := {"resource_changes": [{
		"address": "module.access.azuread_conditional_access_policy.this",
		"type": "azuread_conditional_access_policy",
		"change": {"actions": ["create"], "after": {"state": "enabledForReportingButNotEnforced"}},
	}]}
	msgs := deny with input as fixture
	count(msgs) == 0
}
