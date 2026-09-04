# =============================================================================
# tests/remote_dns.tftest.hcl — native mock_provider test for modules/remote_dns
# (Epic L, PRD §8.7, DL-9). No real Azure credentials needed.
#
# L-01 is a `count`-guard row and ships no standalone code, following the
# H-01/J-01/K-01 precedent: the guard is `count` on the module CALL in root
# main.tf, not inside the module, so "disabled => no resources" is a ROOT
# property, proven in tests/remote_dns_disabled.tftest.hcl and supported by the
# dispatch runs in tests/root_dispatch.tftest.hcl — not here, because a
# module-level test cannot see a guard that lives on its own call site.
# `remote_dns_disabled_while_five_other_levels_are_on` exists because an
# all-levels-off run alone could not tell which key the guard reads. No run
# count is quoted here: this sentence said "two" in four separate files, and it
# was ALREADY wrong before L-05 — one of the two it named is inert, as this
# header records below — after which L-05 added a third. Saying it "went stale
# when L-05 added a run" would imply it had been accurate.
#
# L-05 IS CLOSED, BUT NOT BY THIS FILE — and the Tracker row naming this file is
# the reason that has to be said explicitly. L-05's Acceptance is "resources only
# when enabled". The guard it must exercise is `count` on the module CALL in root
# main.tf, which a module-level test cannot reach: every run below supplies its
# own inputs directly to `module { source = "./modules/remote_dns" }`, so the
# module is instantiated unconditionally here BY CONSTRUCTION. No run in this
# file can ever fail because the guard is broken. Adding one that appeared to
# would be theatre.
#
# L-05's proof is therefore a ROOT property, and it lives in its OWN file:
# run "disabled_dns_resolver_creates_no_resources" in
# tests/remote_dns_disabled.tftest.hcl, asserting `length(module.remote_dns) == 0`
# against tests/data/valid.yaml — which already has the level switched OFF with
# every dnsResolver field populated, so a broken guard instantiates the module
# cleanly and only a count assertion can see it.
#
# Why its own file, which is the substance of L-05 and was learned the hard way:
# L-05's first attempt put that run at the END of tests/root_dispatch.tftest.hcl.
# It passed in isolation, so it was recorded as proof — but `terraform test`
# SKIPS every run after a failure in the same file, so under an actual broken
# guard the earlier runs failed first and this one was reported `skip`. Measured:
# `count = 1` gave 62 passed / 4 failed / 58 skipped with BOTH remote_dns
# disabled-side runs among the skipped. The proof existed only when a human
# extracted it. Review caught that.
#
# The dispatch runs in tests/root_dispatch.tftest.hcl support it, and their two
# `length(module.remote_dns) == 0` clauses have OPPOSITE, measured statuses,
# recorded at each clause: the one in
# run "remote_dns_disabled_while_five_other_levels_are_on" is a real detector
# (with it, `count = 1` gives "Test assertion failed"; without it, only "Unknown
# condition value" — an error), while the one in
# run "all_levels_disabled_produces_null_outputs_everywhere" is INERT, because
# that run aborts earlier on a missing `virtual_network_id` (network is off in
# its fixture). An earlier version of this header called both "defence in depth",
# which was wrong in both directions.
#
# Corrected here too: that version said the older runs' fixtures "omit the
# dnsResolver fields entirely". In fact every fixture that switches the level
# off POPULATES those fields except `minimal.yaml`. No count is quoted: the
# first correction of this sentence did quote them, and the same commit's
# deletion of a redundant fixture made both figures wrong before they shipped.
# Derive with
#   yq '.dnsResolver.enabled' tests/data/*.yaml | sort | uniq -c
#
# What this file DOES own is L-02/L-03/L-04: the resources themselves and the
# exports, proven per-attribute below.
#
# Fixture-distinctness (R-01): every value below is deliberately DIFFERENT from
# the ones tests/data/dnsresolver-enabled.yaml carries (that fixture uses
# `opencp-dev-dnsres-rg` / `eastus2` / `opencp-dev-dnsres-resolver` — the last of
# those was itself made distinct from the conventional `opencp-dev-dnsresolver`
# after review measured that a root hardcode to the conventional string survived
# the entire suite). Hardcoding an
# attribute to either set therefore fails the other test. Values distinct on the
# axis under test from EVERY fixture reaching the same code path is the standard;
# "distinct from valid.yaml" is not enough.
# =============================================================================

mock_provider "azurerm" {}

run "resolver_is_named_placed_and_linked_to_the_vnet" {
  # L-02: written BEFORE modules/remote_dns has any resource — expected red.
  # R-3 schema probe against azurerm 4.81.0 — mandatory: first use of the
  # `azurerm_private_dns_resolver*` resource family in this track (only the
  # resolver itself exists at this commit; the inbound endpoint arrives at
  # L-03). NO drift from PRD §8.7. Verified attribute
  # names on `azurerm_private_dns_resolver` are name / location /
  # resource_group_name / virtual_network_id, all four REQUIRED. The PRD's
  # "linked to the vnet" is expressed as `virtual_network_id`, not a nested
  # block, so no azapi fallback is needed.
  command = plan

  module {
    source = "./modules/remote_dns"
  }

  variables {
    resource_group_name = "opencp-dev-l02-rg"
    location            = "northeurope"
    resolver_name       = "opencp-dev-l02-resolver"
    vnet_id             = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-l02-rg/providers/Microsoft.Network/virtualNetworks/opencp-dev-l02-vnet"

    # L-03 made these REQUIRED, so this L-02 run must supply them even though it
    # asserts nothing about them. Values deliberately DIFFER from the L-03 run's,
    # so neither run can mask a hardcode in the other (R-01, per-axis).
    inbound_endpoint_name = "opencp-dev-l02-unused-ep"
    inbound_subnet_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-l02-rg/providers/Microsoft.Network/virtualNetworks/opencp-dev-l02-vnet/subnets/opencp-dev-l02-unused-subnet"
  }

  assert {
    condition     = azurerm_private_dns_resolver.this.name == "opencp-dev-l02-resolver"
    error_message = "resolver name must come from var.resolver_name (dnsResolver.name), not a hardcoded or conventional value"
  }

  assert {
    condition     = azurerm_private_dns_resolver.this.resource_group_name == "opencp-dev-l02-rg"
    error_message = "resolver resource_group_name must come from var.resource_group_name (config.resourceGroup)"
  }

  assert {
    condition     = azurerm_private_dns_resolver.this.location == "northeurope"
    error_message = "resolver location must come from var.location (config.location)"
  }

  assert {
    condition     = azurerm_private_dns_resolver.this.virtual_network_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-l02-rg/providers/Microsoft.Network/virtualNetworks/opencp-dev-l02-vnet"
    error_message = "resolver must be linked to the VNet id passed in var.vnet_id (PRD §8.7 \"linked to the vnet\"), not to a different or null id"
  }
}

run "inbound_endpoint_sits_in_the_reserved_inbound_subnet" {
  # L-03: written BEFORE modules/remote_dns has an inbound endpoint — expected red.
  #
  # Acceptance is "ip config in `...-resolver-inbound`" (DL-9), so the sharp
  # assertion is the ip_configurations SUBNET, not merely that a resource exists.
  # No R-3 re-probe: L-02 already probed this resource type against azurerm
  # 4.81.0 — `ip_configurations` is a LIST block, min 1 / max 1, `subnet_id`
  # REQUIRED, `private_ip_address` optional+COMPUTED (which is why L-04's
  # inbound-IP output will need an override), `private_ip_allocation_method`
  # optional.
  #
  # PRD §8.7 builds only the inbound ENDPOINT. The reserved
  # `...-resolver-outbound` SUBNET is still created by the network level — the
  # fixtures declare it under `network.subnets` — so its id is a legal,
  # same-typed, semantically WRONG value, and that is what the mutations use.
  command = plan

  module {
    source = "./modules/remote_dns"
  }

  # The resolver's `id` is Optional+Computed, so the linkage assertion below
  # cannot be evaluated at plan without this.
  override_resource {
    target          = azurerm_private_dns_resolver.this
    override_during = plan
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-l02-rg/providers/Microsoft.Network/dnsResolvers/opencp-dev-l02-resolver"
    }
  }

  variables {
    resource_group_name   = "opencp-dev-l02-rg"
    location              = "northeurope"
    resolver_name         = "opencp-dev-l02-resolver"
    vnet_id               = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-l02-rg/providers/Microsoft.Network/virtualNetworks/opencp-dev-l02-vnet"
    inbound_endpoint_name = "opencp-dev-l03-inbound-ep"
    inbound_subnet_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-l02-rg/providers/Microsoft.Network/virtualNetworks/opencp-dev-l02-vnet/subnets/opencp-dev-snet-dns-private-resolver-inbound"
  }

  assert {
    condition     = azurerm_private_dns_resolver_inbound_endpoint.this.name == "opencp-dev-l03-inbound-ep"
    error_message = "inbound endpoint name must come from var.inbound_endpoint_name (dnsResolver.inboundEndpointName)"
  }

  assert {
    condition     = azurerm_private_dns_resolver_inbound_endpoint.this.location == "northeurope"
    error_message = "inbound endpoint location must come from var.location"
  }

  assert {
    condition     = azurerm_private_dns_resolver_inbound_endpoint.this.private_dns_resolver_id == azurerm_private_dns_resolver.this.id
    error_message = "inbound endpoint must attach to THIS module's resolver, not some other resolver id"
  }

  # DL-9 itself.
  assert {
    condition     = azurerm_private_dns_resolver_inbound_endpoint.this.ip_configurations[0].subnet_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-l02-rg/providers/Microsoft.Network/virtualNetworks/opencp-dev-l02-vnet/subnets/opencp-dev-snet-dns-private-resolver-inbound"
    error_message = "ip_configurations[0].subnet_id must be the reserved ...-resolver-inbound subnet (DL-9), not the outbound one"
  }

  assert {
    condition     = length(azurerm_private_dns_resolver_inbound_endpoint.this.ip_configurations) == 1
    error_message = "the schema allows exactly one ip_configurations block (min 1, max 1)"
  }
}

run "exports_are_real_resource_attributes_not_placeholders" {
  # L-04: written BEFORE outputs.tf stops returning MOCK literals — expected red.
  # Acceptance is "available", and PRD §8.7's Exports line is "resolver id,
  # inbound endpoint private IP", so both must be the REAL attributes.
  #
  # `private_ip_address` is Optional+COMPUTED (L-02's schema probe), so it is
  # unknown at plan and needs an override. L-03's lesson applies: that override
  # must be MEASURED load-bearing rather than assumed, and it must not make the
  # assertion vacuous. Both are checked in the mutation battery — re-pointing
  # either output at a sibling attribute is CAUGHT.
  command = plan

  module {
    source = "./modules/remote_dns"
  }

  override_resource {
    target          = azurerm_private_dns_resolver.this
    override_during = plan
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-l04-rg/providers/Microsoft.Network/dnsResolvers/opencp-dev-l04-resolver"
    }
  }

  # L-04: the OBJECT shape works, where list/tuple shapes do not. Terraform wants
  # a bare object for a `max_items = 1` NestingList block — `[{...}]`,
  # `tolist([{...}])` and the full-attribute variants all fail with "expected an
  # object type for attribute .ip_configurations[0]". An earlier version of this
  # run recorded that as "Terraform refuses to reshape a nested block" and shipped
  # a weaker discrimination-only proof on the strength of it. That was FALSE, and
  # review found the working shape.
  override_resource {
    target          = azurerm_private_dns_resolver_inbound_endpoint.this
    override_during = plan
    values = {
      ip_configurations = { private_ip_address = "10.68.18.132" }
    }
  }

  variables {
    resource_group_name   = "opencp-dev-l04-rg"
    location              = "swedencentral"
    resolver_name         = "opencp-dev-l04-resolver"
    vnet_id               = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-l04-rg/providers/Microsoft.Network/virtualNetworks/opencp-dev-l04-vnet"
    inbound_endpoint_name = "opencp-dev-l04-inbound-ep"
    inbound_subnet_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-l04-rg/providers/Microsoft.Network/virtualNetworks/opencp-dev-l04-vnet/subnets/opencp-dev-snet-dns-private-resolver-inbound"
  }

  # Exact values, not `!= null` — the I-12 lesson: a non-null assertion is
  # satisfied by a placeholder string just as well as by a real attribute, which
  # is exactly how these two outputs stayed MOCK through three items.
  assert {
    condition     = output.resolver_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-l04-rg/providers/Microsoft.Network/dnsResolvers/opencp-dev-l04-resolver"
    error_message = "resolver_id must be azurerm_private_dns_resolver.this.id, not a MOCK literal or another attribute"
  }

  # Round-3 review finding 1. The `wiring.resolver_arm_id` key had exactly ONE
  # oracle — the root run — so hardcoding it to THAT run's override literal
  # stayed green, and I recorded it as a forced equivalent mutant needing "a
  # second positive root fixture". Review measured that claim FALSE: this run
  # already overrides the resolver with a DIFFERENT id, so one clause here is
  # enough. That makes the key's two oracles disagree by construction, and no
  # single literal satisfies both — the same two-pin mechanism that closed
  # `inbound_private_ip`. Measured: the root-literal hardcode goes from GREEN
  # 121/121 to CAUGHT.
  assert {
    condition     = output.wiring.resolver_arm_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-l04-rg/providers/Microsoft.Network/dnsResolvers/opencp-dev-l04-resolver"
    error_message = "wiring.resolver_arm_id must be the resolver's own id — pinned here to a value distinct from the root run's, so a hardcode to either literal fails the other run"
  }

  # DO NOT DELETE THIS PIN, and do not delete the one in
  # tests/remote_dns_root.tftest.hcl either. The two are JOINTLY the proof and
  # NEITHER closes the hardcode class alone. Measured — each literal is caught by
  # exactly one run, the OTHER file's pin:
  #   hardcode the output to "10.68.18.132" (the literal pinned HERE)
  #     -> caught only by run "dnsresolver_root_resolves_the_inbound_subnet_name"
  #   hardcode it to "10.99.77.55" (the literal pinned THERE)
  #     -> caught only by run "exports_are_real_resource_attributes_not_placeholders"
  #
  # What an exact pin DOES close, which is why it replaced the original form: a
  # discrimination-only formulation shipped first and review measured that
  # `"PLACEHOLDER-..."` and even a plausible `"10.0.0.4"` both passed it, with
  # only a literal `"MOCK"` prefix caught — a spot-patch on one string rather
  # than a guard on the class.
  #
  # This comment used to say the pin "subsumes the placeholder/hardcode class
  # entirely" and "catches all of them". FALSE by construction — the pin IS
  # `== "10.68.18.132"`, so a hardcode to that same literal satisfies it. The
  # retraction was written into the root file and NOT swept to this copy, so the
  # false sentence outlived its own correction by a full review round. That is
  # the R-30 "grep for it" rule: a claim is copy-pasted more often than it is
  # written, and fixing one copy fixes nothing.
  assert {
    condition     = output.inbound_private_ip == "10.68.18.132"
    error_message = "inbound_private_ip must be the endpoint's ip_configurations[0].private_ip_address (PRD §8.7 Outputs) — not a placeholder, not another attribute, not a plausible-looking hardcoded IP"
  }

}
