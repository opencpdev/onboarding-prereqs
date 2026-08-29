# =============================================================================
# policy/access.rego — guardrail on Conditional Access, evaluated against
# `terraform show -json` (D-05, PRD §14 T5, DL-8). As of K-03 the resource
# exists in modules/access, so this rule is live against a real plan; the
# synthetic fixtures in access_test.rego still cover it offline (there is no
# `task policy` target yet — that is Epic M's M-12).
# =============================================================================
package opencp.policy

# DL-8: Conditional Access must never silently go ENFORCED.
#
# K-03 correction (adversarial review): this previously denied any state that
# was not exactly "enabledForReportingButNotEnforced", which also denied
# "disabled" — a state strictly SAFER than report-only, since the policy exists
# but does nothing. That over-denial contradicted the config surface. The risk
# DL-8/NG-4 names is ENFORCEMENT (lockout), so the rule now denies exactly
# that. inputs/schema.cue + validation.tf already make "enabled" unreachable by
# configuration; this stays as defense-in-depth against a hand-edited plan.
deny contains msg if {
	rc := input.resource_changes[_]
	rc.type == "azuread_conditional_access_policy"
	rc.change.after.state == "enabled"
	msg := sprintf("azuread_conditional_access_policy %q must not be ENFORCED (state = \"enabled\") — use \"enabledForReportingButNotEnforced\" or \"disabled\" (DL-8/NG-4: lockout risk)", [rc.address])
}
