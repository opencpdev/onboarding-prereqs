# =============================================================================
# tests/remote_dns_root.tftest.hcl — the ROOT-level proofs for the remote_dns
# level: L-03's DL-9 inbound-subnet resolution AND L-04's two PRD §8.7 export
# pins (each pinned to a value DIFFERENT from the module test's, so no single
# hardcoded literal can satisfy both files).
#
# THIS RUN LIVES IN ITS OWN FILE, and that is load-bearing rather than tidiness.
# `terraform test` shares ONE state per FILE, and `override_resource` only
# supplies values for resources Terraform is CREATING. Placed inside
# root_dispatch.tftest.hcl — after `all_levels_enabled_produces_real_outputs`
# has already APPLIED module.network[0].azurerm_subnet.this[*] — the overrides
# are inert, both reserved resolver subnets fall back to the shared
# `mock_resource` default, and the `!=` guard below fires. That is R-30's third
# answer, HARNESS MASKING, and the same "works for the first few runs per file"
# effect H-05 and R-26/R-27 already record.
#
# Do NOT fold this run into root_dispatch.tftest.hcl, and do not make it that
# file's FIRST run either — that makes all_levels_enabled_produces_real_outputs
# inherit THIS run's state and fail instead.
#
# BOTH reserved resolver subnets are overridden with DISTINCT ids on purpose,
# but NOT for the reason first written here. The original rationale — "with only
# the inbound one overridden the outbound mutation would crash azurerm's Subnet
# ID parser" — is FALSE, and review measured it: with that override deleted, the
# outbound mutation still fails by ASSERTION on both DL-9 clauses, because the
# `mock_resource "azurerm_subnet"` default below is itself a well-formed ARM id.
#
# The true reasons: overriding the outbound subnet makes the `!=` clause compare
# against the REAL outbound id rather than the shared mock default, and keeps
# this run correct if that provider default is ever removed or narrowed.
# =============================================================================

mock_provider "azurerm" {
  # ONE default, and the reason it is one is measured, not assumed.
  #
  # It is load-bearing: removing it produces TWO Subnet-ID parse failures, both
  # in modules/aks — `default_node_pool.vnet_subnet_id` and the API Server VNet
  # Integration `api_server_access_profile.subnet_id` (I-04) — and NOT at the
  # inbound endpoint, whose subnet id this run overrides explicitly. azurerm
  # parses ARM ids CLIENT-SIDE and mock_provider's random 8-char default does
  # not parse. (Review noted the earlier wording named only the first of the two.
  # Consumers are named by ATTRIBUTE rather than line number on purpose — a line
  # number in another module drifts silently.)
  #
  # There WAS a second default here for `azurerm_private_dns_resolver`, added at
  # L-03 when nothing overrode that resource. L-04's review finding 5 added an
  # `override_resource` for it (below), which made this default DEAD — measured:
  # deleting it leaves the suite 121/121, and so does keeping it.
  #
  # It is deleted simply because it is dead. The rationale first written here —
  # that a future second run would make the override inert and a default would
  # mask that SILENTLY — was measured FALSE in both halves by review, and is
  # recorded because it sounded convincing:
  #   - a run added AFTER this one inherits the resolver `id` from state (it
  #     equals this run's override value), so it never reaches a default at all;
  #   - a run inserted BEFORE this one is the only ordering where the override
  #     really is inert, and it is caught either way — WITHOUT a default azurerm
  #     errors loudly ("parsing the DnsResolver ID"), and WITH one the exact pin
  #     below fires instead. No pass/fail count is given for that case on
  #     purpose: it depends entirely on what the hypothetical inserted run
  #     contains, so any number here would be unreproducible by the next reader.
  # A comment here previously called both defaults load-bearing and said
  # "measured both ways" — true when written at L-03, falsified by L-04's own
  # fix, which is exactly the class of claim R-30 requires re-deriving.
  mock_resource "azurerm_subnet" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/mock-rg/providers/Microsoft.Network/virtualNetworks/mock-vnet/subnets/mock-subnet"
    }
  }
}

# K-03: modules/access declares an azuread resource, so the provider is
# configured during plan even when the CA policy is count-gated to zero.
mock_provider "azuread" {}

run "dnsresolver_root_resolves_the_inbound_subnet_name" {
  # L-03's Acceptance at the ROOT: "ip config in `...-resolver-inbound`" (DL-9).
  command = apply

  override_resource {
    target = module.network[0].azurerm_virtual_network.this
    values = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-dnsres-rg/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet" }
  }

  override_resource {
    target = module.network[0].azurerm_subnet.this["opencp-dev-snet-dns-private-resolver-inbound"]
    values = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-dnsres-rg/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-snet-dns-private-resolver-inbound" }
  }

  override_resource {
    target = module.network[0].azurerm_subnet.this["opencp-dev-snet-dns-private-resolver-outbound"]
    values = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-dnsres-rg/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-snet-dns-private-resolver-outbound" }
  }

  override_resource {
    target = module.network[0].azurerm_subnet.this["AzureBastionSubnet"]
    values = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-dnsres-rg/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/AzureBastionSubnet" }
  }

  override_resource {
    target = module.identity[0].azurerm_user_assigned_identity.control_plane
    values = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-dnsres-rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-dnsres-cp-uami" }
  }

  override_resource {
    target = module.identity[0].azurerm_user_assigned_identity.kubelet
    values = {
      id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-dnsres-rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/opencp-dev-dnsres-kubelet-uami"
      client_id    = "11111111-1111-1111-1111-111111111111"
      principal_id = "22222222-2222-2222-2222-222222222222"
    }
  }

  override_resource {
    target = module.aks[0].azurerm_kubernetes_cluster.this
    values = {
      id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-dnsres-rg/providers/Microsoft.ContainerService/managedClusters/opencp-dev-aks"
      private_fqdn = "opencp-dev-aks-12345678.privatelink.eastus2.azmk8s.io"
    }
  }

  override_resource {
    target = module.bastion[0].azurerm_public_ip.this
    values = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-dnsres-rg/providers/Microsoft.Network/publicIPAddresses/opencp-dev-dnsres-bastion-pip" }
  }

  # L-04 review finding 2: a SECOND, DISTINCT private-IP override. The module
  # test pins the value to 10.68.18.132; with only that pin, hardcoding the
  # output to THAT literal left the whole suite green — measured. Two pins with
  # different values in different runs mean no single literal can satisfy both,
  # which closes the hardcode class rather than merely narrowing it.
  #
  # This is NOT the logically-forced residue L-02 and L-03 disclose for
  # rg/location/resolver_name: those are config-sourced and there is only one
  # asserting fixture, whereas `private_ip_address` is COMPUTED and never comes
  # from config, so a second override is free to differ.
  override_resource {
    target = module.remote_dns[0].azurerm_private_dns_resolver_inbound_endpoint.this
    values = {
      ip_configurations = { private_ip_address = "10.99.77.55" }
    }
  }

  # L-04 review finding 5, measured: WITHOUT this override the resolver's `id`
  # came from the file-level `mock_resource "azurerm_private_dns_resolver"`
  # DEFAULT, so hardcoding `wiring.resolver_arm_id` to that default literal left
  # the suite 121/121 green. That is NOT an equivalent mutant — under a real
  # provider the id is not the mock literal, so the exported value really does
  # change; it was a coverage gap masked by both sides of the comparison
  # collapsing to the same default. A DISTINCT id here (and the exact pin below)
  # breaks the collapse. It is also why the earlier claim that this run
  # "overrides that resource" was false when written: nothing overrode it.
  override_resource {
    target = module.remote_dns[0].azurerm_private_dns_resolver.this
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-dnsres-rg/providers/Microsoft.Network/dnsResolvers/opencp-dev-root-l04-resolver"
    }
  }

  variables {
    input_file = "tests/data/dnsresolver-enabled.yaml"
  }

  # NON-VACUITY GUARD, deliberately FIRST. If the two ids were equal — which is
  # exactly what happens when this run is placed in root_dispatch.tftest.hcl —
  # every clause below would pass regardless of which name main.tf resolved.
  assert {
    condition     = module.network[0].subnet_ids["opencp-dev-snet-dns-private-resolver-inbound"] != module.network[0].subnet_ids["opencp-dev-snet-dns-private-resolver-outbound"]
    error_message = "the two reserved resolver subnets must have DISTINCT ids here, or the DL-9 assertions below are vacuous by construction"
  }

  assert {
    condition     = module.remote_dns[0].wiring.inbound_subnet_id == module.network[0].subnet_ids["opencp-dev-snet-dns-private-resolver-inbound"]
    error_message = "main.tf must resolve dnsResolver.inboundSubnet to the RESERVED ...-resolver-inbound subnet id (DL-9) — this fails if it resolves the wrong map key"
  }

  assert {
    condition     = module.remote_dns[0].wiring.inbound_subnet_id != module.network[0].subnet_ids["opencp-dev-snet-dns-private-resolver-outbound"]
    error_message = "the ip config must NOT sit in the reserved ...-resolver-outbound subnet — PRD §8.7 builds only the inbound endpoint"
  }

  # L-04: the two PRD §8.7 exports, proven here because apply resolves the
  # computed values that plan cannot.
  #
  # TWO clauses, and the pairing is the point.
  #
  # The two clauses cover DIFFERENT mutations; neither is "primary" and neither
  # is mere "defence in depth". That vocabulary is deliberately avoided here: it
  # is what made the `inbound_private_ip` note 40 lines below wrong, and review
  # caught it being re-imported here one attribute over.
  #
  # The EXACT pin: the id is this run's override value, which differs from
  # tests/remote_dns.tftest.hcl's L-04 pin, so no single hardcoded literal
  # satisfies both runs. It also catches the PAIRED re-point that the equality
  # clause structurally cannot — both sides of that clause read
  # `azurerm_private_dns_resolver.this.id`, so re-pointing the output AND the
  # wiring key together is invisible to it.
  #
  # DO NOT DELETE THIS PIN. It is the SOLE detector of one mutation class, and an
  # earlier version of this very comment said the opposite — "NEITHER clause here
  # is uniquely load-bearing … deleting this pin opens no hole … do not read the
  # DO-NOT-DELETE note below as applying to this pin as well". That was FALSE and
  # actively dangerous: it authorised deleting the only thing that catches a real
  # defect. Measured both ways, twice:
  #   PAIRED HARDCODE of `output "resolver_id"` AND `wiring.resolver_arm_id` to
  #   the module test's own literal:
  #     with this pin present -> CAUGHT, run "dnsresolver_root_resolves_the_inbound_subnet_name"
  #     with this pin deleted -> the suite goes FULLY GREEN, zero failures.
  #       A REAL HOLE. (Stated as "zero failures", not as a ratio: the ratio was
  #       121/0 when measured at L-04 and L-05 adds runs to the module file.)
  # The distinction the false version missed: the module file's exact pin catches
  # the paired RE-POINT (verified — delete this pin, re-point both at
  # `virtual_network_id`, and it still fails; the module file run in isolation
  # fails on its own), but it cannot catch a paired
  # hardcode to ITS OWN literal, because that literal is exactly what it asserts.
  # Only a second pin holding a DIFFERENT value can. That is the same two-pin
  # mechanism as `inbound_private_ip`, applied to a different mutation.
  #
  # How the false claim got in, recorded because the mechanism matters more than
  # the sentence: a review round asserted it, and I wrote it into the code as
  # fact without measuring it myself. The next round measured it and found it
  # wrong. A reviewer's measurement is evidence, not proof — re-derive anything
  # load-bearing before committing it as a comment. `tests/remote_dns.tftest.hcl`'s exact
  # pin already caught it and predates L-04's round 3: with THIS pin deleted the
  # paired re-point still fails, and the module file run in isolation
  # (`-filter=tests/remote_dns.tftest.hcl`) fails 2 passed / 1 failed on its own.
  assert {
    condition     = output.resolver_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-dnsres-rg/providers/Microsoft.Network/dnsResolvers/opencp-dev-root-l04-resolver"
    error_message = "resolver_id must export azurerm_private_dns_resolver.this.id (PRD §8.7 Exports) — pinned to a value distinct from the module test's, so no one literal can satisfy both"
  }

  # The equality clause stays: it is what keeps `wiring.resolver_arm_id` itself
  # falsifiable. With the override above, hardcoding that key to
  # ".../resourceGroups/mock-rg/.../dnsResolvers/mock-resolver" — the literal the
  # `mock_resource "azurerm_private_dns_resolver"` DEFAULT used to supply, before
  # this round deleted that block as dead, so the anchor is quoted here rather
  # than named — now fails here — and also in
  # run "exports_are_real_resource_attributes_not_placeholders" — since round 5
  # gave that key a second oracle. (That citation is deliberately on ONE comment
  # line: check_refs.py's RUN_REF matches per-line, so a citation split across
  # two lines is invisible to it — its own KNOWN GAP at check_refs.py:57, and a
  # gap this very comment fell into on the first attempt.) This comment said "measured, 120/1" and was the
  # copy that round 5's de-counting MISSED: BOTH runs fail, not one. Third time a
  # count in this row went stale before it was ever committed, which is why the verdicts name
  # runs now.
  assert {
    condition     = module.remote_dns[0].wiring.resolver_arm_id == output.resolver_id
    error_message = "wiring.resolver_arm_id must be the resolver's own id, not a literal (a hardcode to the mock_resource default used to pass here)"
  }

  # DO NOT DELETE THIS PIN AS REDUNDANT, and do not delete the one in
  # tests/remote_dns.tftest.hcl either. The two are JOINTLY the proof; NEITHER
  # closes the hardcode class alone. Measured, each literal caught by exactly
  # one run — the OTHER file's pin:
  #   hardcode the output to "10.68.18.132" (the MODULE test's pin)
  #     -> caught only by run "dnsresolver_root_resolves_the_inbound_subnet_name"
  #   hardcode the output to "10.99.77.55" (THIS pin)
  #     -> caught only by run "exports_are_real_resource_attributes_not_placeholders"
  # And with only the module pin present, deleting this block leaves the
  # "10.68.18.132" hardcode completely undetected — review measured that too.
  #
  # An earlier version of this comment called the module pin "the primary proof"
  # that "subsumes the placeholder/hardcode class" and these clauses mere
  # "defence in depth". Both halves were FALSE, and the sentence contradicted
  # this file's own note ~90 lines above recording that one pin alone left the
  # own-literal hardcode green. It is the exact failure mode guarded against at
  # modules/remote_dns/outputs.tf's DO-NOT-RE-POINT note: prose that labels a
  # load-bearing assertion redundant is an invitation to delete it.
  #
  # Correction worth keeping: an earlier version of this file claimed Terraform
  # "refuses to reshape a nested block" via both override_resource and
  # mock_resource, and shipped discrimination-only proof on that basis. FALSE —
  # the list/tuple shapes fail, but a bare OBJECT
  # (`ip_configurations = { private_ip_address = ... }`) works for a
  # `max_items = 1` NestingList block. Review found it. Measured consequence of
  # the weaker form: `"PLACEHOLDER-..."` and `"10.0.0.4"` both passed it.
  assert {
    condition     = output.inbound_private_ip == "10.99.77.55"
    error_message = "inbound_private_ip must be the endpoint's ip_configurations[0].private_ip_address — a value pinned differently here than in the module test, so no single hardcoded literal can satisfy both"
  }

  assert {
    condition = (
      output.inbound_private_ip != output.resolver_id &&
      output.inbound_private_ip != module.remote_dns[0].wiring.inbound_endpoint_name &&
      output.inbound_private_ip != module.remote_dns[0].wiring.inbound_subnet_id &&
      !startswith(output.inbound_private_ip, "MOCK")
    )
    error_message = "inbound_private_ip must be the endpoint's ip_configurations[0].private_ip_address (PRD §8.7 Exports) — not the resolver id, the endpoint name, or the subnet id"
  }

  # Both advisories are inherited from this fixture: the /28 apiserver floor and
  # the I-09 oms_agent-without-workspace note. `expect_failures` handles them —
  # checks do NOT abort an apply-mode run, so no separate fixture is needed.
  expect_failures = [check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
}
