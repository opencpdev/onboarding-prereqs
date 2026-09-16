# =============================================================================
# modules/remote_dns/outputs.tf — all real as of L-04.
#
# PRD §8.7 Outputs: "resolver id, inbound endpoint private IP". Both were MOCK
# literals from A-03 until this row, matching the J-02/J-03/J-04 precedent where
# modules/bastion carried real resources alongside MOCK outputs until J-04
# replaced them.
#
# I-12's lesson is why the tests assert EXACT values rather than `!= null`: a
# non-null assertion is satisfied by a placeholder string just as well as by a
# real attribute, which is precisely how these two survived three items.
# =============================================================================
output "resolver_id" {
  value = azurerm_private_dns_resolver.this.id
}

# L-04. `private_ip_address` is Optional+COMPUTED per L-02's schema probe of
# azurerm 4.81.0 — Azure allocates it dynamically, the module does not set it —
# so this is unknown at plan and any test asserting it needs an
# `override_resource`. The endpoint's `ip_configurations` is a list block with
# max_items = 1, so index 0 is the only element there can be.
output "inbound_private_ip" {
  value = azurerm_private_dns_resolver_inbound_endpoint.this.ip_configurations[0].private_ip_address
}

# R-10 / R-29 pattern. Six modules now declare a `wiring` MAP —
# network, identity, aks, access, egress (where R-10 introduced it) and this
# one; modules/bastion/outputs.tf implements the same pattern as discrete
# per-passthrough outputs instead, because J-02 established that style there
# before R-29 introduced the map.
# A `terraform test` assert condition can only read a module's DECLARED outputs,
# never its internal resource attributes, when the module is exercised through
# root main.tf rather than a direct `module { source = ... }` block. This
# module's own test hand-supplies its inputs, so it proves the RESOURCE and can
# never prove the root->module WIRING.
#
# R-29 measured that gap live: 30 of 57 root passthroughs silently accepted a
# wrong value, and R-31 later found three more that were only half-proven. Every
# value here is read back off the REAL resource, so an assertion in
# tests/root_dispatch.tftest.hcl fails if main.tf sources any of them from the
# wrong config key. `vnet_id` is the one that matters most: it is a cross-module
# id, and PRD §8.7's whole purpose is that the resolver be linked to THIS VNet.
output "wiring" {
  value = {
    resolver_name       = azurerm_private_dns_resolver.this.name
    resource_group_name = azurerm_private_dns_resolver.this.resource_group_name
    location            = azurerm_private_dns_resolver.this.location
    vnet_id             = azurerm_private_dns_resolver.this.virtual_network_id
    # L-04. Measured coverage, stated per-mutation. Each verdict names the RUNS
    # that fire rather than a pass/fail COUNT: two of the counts written here in
    # round 4 (`120/1`) were already wrong when WRITTEN (this row has never been
    # committed), because round 4's own
    # fix added a second oracle and took them to 119/2. A count is stale the
    # moment any run is added anywhere in the suite, so a run name is the more
    # durable citation.
    #
    # HOW check_refs.py ENFORCES THIS — which citation forms it matches — AND
    # the per-mutation coverage ledger that followed it, moved to
    # tests/check_refs.py's own docstring (M-12, parked at L-04): the mechanics
    # belong where the pattern lives, not in front of a one-line map key. This
    # file was 89% comment for three outputs and one map (176/197 = 89.34%;
    # this pointer said 88% — the SAME figure the relocation corrected in two
    # other places and then re-introduced here, which is R-30's "grep for it"
    # rule exactly).
    resolver_arm_id = azurerm_private_dns_resolver.this.id

    # L-03. Three keys, all read off the endpoint resource.
    #
    # `inbound_endpoint_location` is here because the endpoint's own location had
    # NO falsifiable coverage in the first attempt at this item: `wiring.location`
    # above is the RESOLVER's, and both module-test runs supply the same value, so
    # hardcoding the endpoint's region left the suite fully green. A resolver
    # endpoint in the wrong region would have shipped silently.
    inbound_endpoint_name = azurerm_private_dns_resolver_inbound_endpoint.this.name
    # DO NOT re-point this key, and do NOT delete the module-level location
    # assert as redundant — they cover different things, and the precise
    # statement matters:
    #   - hardcoding the endpoint's location to ANY off value (e.g. "westus3")
    #     is caught by TWO runs, including the module-level
    #     `inbound_endpoint_sits_in_the_reserved_inbound_subnet`. Measured.
    #   - this key is the only coverage that survives a hardcode to the MODULE
    #     TEST'S OWN location ("northeurope"), because that run supplies the
    #     value it asserts.
    # An earlier version of this note said "SOLE coverage for the region", which
    # is false as written and would invite deleting the module assert. That
    # narrow gap is why re-pointing this key AND hardcoding the location to
    # "northeurope" is a composite the suite does not catch — re-pointing alone
    # is an equivalent mutant, since both attributes read `var.location`.
    inbound_endpoint_location = azurerm_private_dns_resolver_inbound_endpoint.this.location
    inbound_subnet_id         = azurerm_private_dns_resolver_inbound_endpoint.this.ip_configurations[0].subnet_id
  }
}
