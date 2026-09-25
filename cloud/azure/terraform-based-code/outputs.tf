# =============================================================================
# outputs.tf — aggregates module outputs for scripts/report.sh (E-03).
#
# Every output is wrapped in `try(..., null)`: when a level is disabled
# (module count = 0), `module.<name>` is an empty list and indexing `[0]`
# errors — try() turns that into a clean `null` rather than a hard failure.
# This is also what makes the count-dispatch (E-01/E-02) genuinely observable
# today: flip a level off and its outputs here resolve to null.
#
# STALE CLAIM RETRACTED. This header used to say "Module outputs today are MOCK
# placeholders (per operator request, pending each module's own Tracker epic)".
# That ceased to be true at J-04/K-04/L-04, which replaced every MOCK literal
# with a real resource attribute. Derive it, do not trust this sentence:
#   grep -rn 'value *= *"MOCK' modules/
# returns nothing. The prediction the sentence made — that these `try()`
# references would keep working unchanged once the outputs became real — held,
# which is presumably why nobody re-read it. Derived, since the first attempt at
# this sentence guessed: `git grep -ln "MOCK placeholders" e793379` names exactly
# two files, this one and tests/root_dispatch.tftest.hcl — so ONE other file,
# carrying two sites, and this one (whose `try()` wrappers are the actual subject
# of those corrections) was the copy missed.
# =============================================================================

output "rg_name" {
  value = try(module.network[0].rg_name, null)
}

output "vnet_id" {
  value = try(module.network[0].vnet_id, null)
}

output "subnet_ids" {
  value = try(module.network[0].subnet_ids, null)
}

output "cp_uami_id" {
  value = try(module.identity[0].cp_uami_id, null)
}

output "cp_uami_principal_id" {
  value = try(module.identity[0].cp_uami_principal_id, null)
}

output "cp_uami_client_id" {
  value = try(module.identity[0].cp_uami_client_id, null)
}

output "kubelet_uami_id" {
  value = try(module.identity[0].kubelet_uami_id, null)
}

output "kubelet_uami_principal_id" {
  value = try(module.identity[0].kubelet_uami_principal_id, null)
}

output "kubelet_uami_client_id" {
  value = try(module.identity[0].kubelet_uami_client_id, null)
}

output "firewall_private_ip" {
  value = try(module.egress[0].firewall_private_ip, null)
}

output "route_table_id" {
  value = try(module.egress[0].route_table_id, null)
}

output "cluster_id" {
  value = try(module.aks[0].cluster_id, null)
}

output "private_fqdn" {
  value = try(module.aks[0].private_fqdn, null)
}

output "oidc_issuer_url" {
  value = try(module.aks[0].oidc_issuer_url, null)
}

output "cluster_name" {
  value = try(module.aks[0].cluster_name, null)
}

output "node_resource_group" {
  value = try(module.aks[0].node_resource_group, null)
}

output "bastion_id" {
  value = try(module.bastion[0].bastion_id, null)
}

output "bastion_name" {
  value = try(module.bastion[0].bastion_name, null)
}

output "rbac_assignment_ids" {
  value = try(module.access[0].rbac_assignment_ids, null)
}

output "ca_policy_id" {
  value = try(module.access[0].ca_policy_id, null)
}

output "resolver_id" {
  value = try(module.remote_dns[0].resolver_id, null)
}

output "inbound_private_ip" {
  value = try(module.remote_dns[0].inbound_private_ip, null)
}

# O-01 (DL-16): the resolved lifecycle intent per level. Exported so the
# resolution and its PRECEDENCE are assertable from tests/lifecycle.tftest.hcl —
# locals alone cannot be reached by `terraform test`. `source` names which rule
# supplied `create`, so a resolver that ignored the level and read defaults
# twice is distinguishable from one that honoured precedence.
output "lifecycle_resolved" {
  description = "Per-level resolved lifecycle intent: create, delete, the source of `create`, and the named intent (present/retain/decommission/conflict)."
  value       = local.lifecycle_resolved
}
