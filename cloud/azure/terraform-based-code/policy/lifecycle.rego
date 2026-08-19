# =============================================================================
# policy/lifecycle.rego — flags unexpected deletes, evaluated against
# `terraform show -json` (D-05, PRD §14 T5, DL-18). Unlike aks.rego/
# access.rego, this rule is generic over any resource type, so it's
# meaningfully checkable against the CURRENT real plan today, not only
# synthetic fixtures — see D-05's verification notes.
# =============================================================================
package opencp.policy

# DL-18: any planned delete needs explicit human review + confirmDestroy —
# never silent. This flags every delete/replace for that review; it does not
# itself decide whether the destroy is approved (scripts/approve.sh, Epic O).
deny contains msg if {
	rc := input.resource_changes[_]
	"delete" in rc.change.actions
	msg := sprintf("%q is planned for deletion — requires explicit human review + execution.confirmDestroy (DL-18)", [rc.address])
}
