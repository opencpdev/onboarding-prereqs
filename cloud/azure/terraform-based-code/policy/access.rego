# =============================================================================
# policy/access.rego — guardrail on Conditional Access, evaluated against
# `terraform show -json` (D-05, PRD §14 T5, DL-8). Real coverage needs
# Epic K's `azuread_conditional_access_policy` to exist in a plan — proven
# correct for now via opa test with a synthetic fixture (access_test.rego).
# =============================================================================
package opencp.policy

# DL-8: Conditional Access must stay report-only until explicitly validated
# — never silently go enforced.
deny contains msg if {
	rc := input.resource_changes[_]
	rc.type == "azuread_conditional_access_policy"
	rc.change.after.state
	rc.change.after.state != "enabledForReportingButNotEnforced"
	msg := sprintf("azuread_conditional_access_policy %q must stay report-only (state = \"enabledForReportingButNotEnforced\") until validated (DL-8)", [rc.address])
}
