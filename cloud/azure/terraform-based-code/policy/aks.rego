# =============================================================================
# policy/aks.rego — guardrails on the AKS cluster resource, evaluated against
# `terraform show -json` (D-05, PRD §14 T5). Real end-to-end coverage of
# these two rules needs Epic I's `azurerm_kubernetes_cluster` to actually
# exist in a plan — until then they're proven correct via opa test with
# synthetic fixtures (aks_test.rego) shaped like a real future plan.
# =============================================================================
package opencp.policy

# DL-2/DL-5: the cluster must be a private cluster.
deny contains msg if {
	rc := input.resource_changes[_]
	rc.type == "azurerm_kubernetes_cluster"
	"create" in rc.change.actions
	rc.change.after.private_cluster_enabled != true
	msg := sprintf("azurerm_kubernetes_cluster %q must have private_cluster_enabled = true (DL-2/DL-5)", [rc.address])
}

# DL-2: system-managed private DNS only — never a custom/privatelink zone.
deny contains msg if {
	rc := input.resource_changes[_]
	rc.type == "azurerm_kubernetes_cluster"
	rc.change.after.private_dns_zone_id
	rc.change.after.private_dns_zone_id != "System"
	msg := sprintf("azurerm_kubernetes_cluster %q must use private_dns_zone_id = \"System\" (DL-2)", [rc.address])
}
