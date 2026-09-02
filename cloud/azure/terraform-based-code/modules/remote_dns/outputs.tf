# =============================================================================
# modules/remote_dns/outputs.tf
#
# `resolver_id` and `inbound_private_ip` are still MOCK literals. That is
# deliberate and matches the J-02/J-03 precedent, where modules/bastion carried
# real resources alongside MOCK outputs until J-04's own row replaced them:
# turning them real is L-04's Acceptance, and doing it here would leave that row
# with nothing to do while making this commit's scope untrue. Do not build on
# these two values yet.
#
# The `wiring` map below IS real, because it is what makes L-02's four new root
# passthroughs falsifiable — see the R-10/R-29 note on it.
# =============================================================================
output "resolver_id" {
  value = "MOCK-resolver_id"
}

output "inbound_private_ip" {
  value = "MOCK-inbound_private_ip"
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
