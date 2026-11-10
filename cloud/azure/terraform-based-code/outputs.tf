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

# O-07 (PRD R-8, PRD.md:371): the levels this config does not manage -- intent
# RETAIN, i.e. create:false and delete:false.
#
# WHAT THIS LIST IS NOT (ROUND-14 F1). It is not "resources alive in Azure".
# This comment used to say they "are still running in Azure, still billing",
# and the output description below said "left running in Azure". Both assert a
# state of Azure that a CONFIG-derived local cannot observe: a level that was
# never deployed is in this list too. The harm is real only for a level that
# WAS deployed, and nothing here can tell the two apart (E-1/E-2). Round-13 F1
# ruled this sentence false on scripts/report.sh and did not grep for it; this
# file carried two more copies.
#
# WHY THIS EXISTS WHEN `lifecycle_resolved` ALREADY CARRIES THE INTENTS: that
# output is a 7-level object of 4-field objects, which `scripts/report.sh`
# renders as a single unreadable blob. "The data is technically present" is not
# "surfaced", and R-8 asks for the latter. This is the flat, sorted list a
# report can print and a test can assert.
#
# READ FROM STATE, SO IT IS AS FRESH AS THE LAST APPLY. `terraform output`
# returns what was recorded at the last apply, NOT what `input.yaml` says now
# -- measured at O-03, where `scripts/retain.sh` had to switch to
# `terraform console` for exactly this reason. That is CORRECT for a RUN
# report (it describes the run that happened), and wrong for answering "what
# would retain if I applied now". `scripts/report.sh` says so where it prints.
# NEITHER OF THE TWO RETAINED OUTPUTS MAY BE MARKED `sensitive`, AND THIS IS
# THE ONLY PLACE A FUTURE EDITOR WOULD LOOK. Under `OUTPUT_JSON=masked`,
# `scripts/output.sh` rewrites a sensitive entry's VALUE to the string
# `<sensitive>`; `scripts/report.sh` then sees a string where it expects a
# list and prints its "unexpected shape -- has type string" banner, so R-8's
# RETAINED RESOURCES section would vanish at rc 0 -- the silent-loss failure
# that whole section exists to prevent. Raised as a latent coupling by O-07
# round 27 and re-measured UNREACHABLE by round 30: no output in this file
# declares `sensitive`, and neither `local.retained_levels` nor
# `local.retained_levels_explicit` derives from a sensitive value, so nothing
# reaches it today. It is unreachable by that absence ALONE, which is why the
# warning belongs here rather than only in the tracker row: adding one word
# to either block below is all it would take, and no test would fail.
output "retained_resources" {
  description = "Levels whose resolved lifecycle intent is RETAIN: Terraform does not manage them (PRD R-8). If such a level WAS deployed it keeps running and billing in Azure once `task retain` removes it from state; if it was never deployed, nothing is running. Config cannot tell the two apart. Sorted. Reflects the last apply, not unapplied edits to input.yaml."
  value       = local.retained_levels
}

# O-07: the subset of `retained_resources` that carries an EXPLICIT `lifecycle`
# block -- the deliberate "stop managing this" act, as opposed to a level that
# merely sits off via the `enabled` sugar.
#
# WHY IT IS AN OUTPUT AND NOT JUST A LOCAL. `check "retained_resources_unmanaged"`
# fires on exactly this list, and a check's scope is otherwise unfalsifiable
# from a test: `expect_failures` proves THAT it fired, never WHICH rows it
# considered. Exposing the subset makes the scoping decision assertable, which
# is what tests/retained.tftest.hcl pins in both directions.
# E-2: the subset of `retained_resources` the operator states is actually
# DEPLOYED in Azure. This -- not the explicit-block subset -- is what
# `check "retained_resources_unmanaged"` warns on, because "stop managing a
# thing that exists" is the case that costs money and drifts silently, and
# block presence was only ever a proxy for it.
#
# EXPOSED FOR THE SAME REASON THE EXPLICIT SUBSET IS: a check's scope is
# otherwise unfalsifiable from a test -- `expect_failures` proves THAT it
# fired, never WHICH rows it considered. tests/deployed.tftest.hcl pins both
# directions against this output.
output "retained_resources_deployed" {
  description = "The subset of retained_resources whose level states `lifecycle.deployed: true` -- retained AND standing in Azure. This is the set the plan-time advisory warns on (PRD R-8, E-2). Unlike retained_resources_explicit it is keyed on the stated FACT, not on whether a `lifecycle` block was authored, so a retain reached through the `enabled` sugar or through `defaults` lands here too. Sorted."
  value       = local.retained_levels_deployed
}

output "retained_resources_explicit" {
  description = "The subset of retained_resources whose level authored an explicit `lifecycle` block -- whether or not that block is what supplied `create`. This is the set the plan-time advisory warns on (PRD R-8). NOTE it is keyed on the BLOCK's presence, not on which tier won: `enabled: false` plus `lifecycle: {delete: null}` lands here with source=enabled (tests/data/bad-lifecycle-null-create.yaml)."
  value       = local.retained_levels_explicit
}
