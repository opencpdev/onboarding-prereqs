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
    # It is only GATE-ENFORCED in one exact form, and that distinction is not
    # cosmetic: a round-5 version of this comment claimed check_refs.py "fails
    # the commit if a named run stops existing", and review DISPROVED it by
    # renaming both runs while the citations stood — the scan exited 0. Only the
    # form `run` + the name in DOUBLE QUOTES, on ONE comment line, matches its
    # RUN_REF pattern (check_refs.py:78). The same-line part is load-bearing:
    # RUN_REF matches per line, so a citation wrapped across two lines is
    # invisible (check_refs.py:57's own KNOWN GAP) — which is what happened to
    # the citation in tests/remote_dns_root.tftest.hcl on the first attempt.
    # Spelling the pattern out literally here would itself register as a citation
    # of a run called "name", which also happened on the first attempt; a bare
    # name is
    # validated only when it ends `_fails`/`_passes`/`_clean_for_now`
    # (RUN_REF_BARE, :84), which neither of these does, and `.md` is not scanned
    # for references AT ALL (:60). Hence the quoted form below — verified to make
    # the gate actually fire: renaming both runs turns a clean scan into DANGLING
    # errors naming the citation sites. DERIVE the sites; do not trust a tally.
    # Three successive tallies here were wrong, each invalidated by the same
    # round's own fix, so the recipe replaces the number permanently. It globs
    # `*.tf` (not just main.tf) because check_refs.py scans every root `.tf`,
    # every `modules/*/*.tf` and every `tests/*.tftest.hcl` — a citation added to
    # validation.tf or locals.tf would be enforced, and a main.tf-only recipe
    # would not see it. One line it returns is this recipe echoing itself:
    #   grep -n '#.*run "' *.tf modules/*/*.tf tests/*.tftest.hcl
    #
    # Scope, stated because BOTH obvious summaries are false — a universal
    # negative ("citations elsewhere are not enforced") and an enumeration ("and
    # the one at :207") each failed review in the same wrong-action direction, by
    # implying a site is unenforced and thereby inviting the re-wrap that would
    # actually un-enforce it. ENFORCED, stated as a RULE because every attempt to
    # state it as a file list has been invalidated by its own round's fix — three
    # rounds running, most recently when finding 1's mirror added two more quoted
    # citations to tests/remote_dns.tftest.hcl and the list said that file had
    # none: **any citation using the quoted form (the `run` keyword plus a
    # double-quoted name) on a single comment line, in any root
    # `*.tf`, any `modules/*/*.tf`, or any `tests/*.tftest.hcl`, is enforced.**
    # That is check_refs.py's scan set; derive the current sites with the grep
    # above rather than trusting any list, including this one. NOT enforced for
    # RUN REFERENCES: `.md` (the tracker rows) and `.py` (tests/mutation_sweep.py).
    # Note the qualifier — tracked `.md` IS scanned, for markdown table arity;
    # it is only run references it never reads, and a shortened version of this
    # sentence lost that distinction and implied the tracker rows are ungated
    # entirely; and the BARE, backticked citation of
    # `inbound_endpoint_sits_in_the_reserved_inbound_subnet` in the
    # `inbound_endpoint_location` note below, which has neither the quotes nor a
    # RUN_REF_BARE suffix. (Cited by anchor, not by line number: an earlier
    # version said ":127", which was prose — check_refs.py's own docstring warns
    # about exactly this, having had its line cites moved by later edits.)
    #   - re-point at a sibling (`virtual_network_id`)            -> CAUGHT, in
    #     BOTH run "exports_are_real_resource_attributes_not_placeholders" and
    #     run "dnsresolver_root_resolves_the_inbound_subnet_name"
    #   - hardcode to ".../mock-rg/.../dnsResolvers/mock-resolver" (the literal
    #     the deleted `mock_resource` default used to supply — quoted, not named,
    #     because that block no longer exists) -> CAUGHT, in those same two runs
    #     (GREEN until tests/remote_dns_root.tftest.hcl gained an
    #     `override_resource` on the resolver — historically how it was closed,
    #     though round 5's module-run pin now catches it too, so closure no
    #     longer rests on that override alone. That was a real gap, NOT an
    #     equivalent mutant: under a real provider the id is not the mock
    #     literal, so the exported value does change — both sides of the
    #     comparison merely collapsed to the same default.)
    #   - PAIRED re-point of this key AND `resolver_id` together  -> CAUGHT,
    #     by tests/remote_dns.tftest.hcl's exact pin, which PREDATES L-04's
    #     round 3. An earlier version of this note claimed the mutation was
    #     "structurally invisible" until the root exact pin was added; review
    #     measured that false (delete the root pin and it is still caught; the
    #     module file run in isolation fails on its own). The root pin is
    #     defence in depth FOR THIS MUTATION — accurate here, and do NOT
    #     generalise the phrase: for `inbound_private_ip` the same wording was
    #     measured FALSE (neither of its two pins is redundant; each catches the
    #     other's literal and nothing else does). What the equality clause ALONE
    #     cannot see is any change applied to BOTH of its sides — that much is
    #     true.
    #   - hardcode to the ROOT run's own override literal         -> CAUGHT, in
    #     run "exports_are_real_resource_attributes_not_placeholders"
    #   - hardcode to the MODULE run's own override literal       -> CAUGHT, in
    #     run "dnsresolver_root_resolves_the_inbound_subnet_name"
    #   - PAIRED HARDCODE of this key AND `resolver_id` to the MODULE run's own
    #     literal -> CAUGHT only in
    #     run "dnsresolver_root_resolves_the_inbound_subnet_name", whose exact
    #     pin is its SOLE DETECTOR: delete that pin and the suite goes fully
    #     green. See the DO-NOT-DELETE note at that pin.
    #
    # THREE of these six have a single detecting assert, not one — measured, and
    # an earlier version of this note claimed the sixth was "the only one with a
    # single point of failure", which is false and self-contradicted by bullets 4
    # and 5 two lines above, each of which names one run:
    #   mutation 4 -> only tests/remote_dns.tftest.hcl's exact
    #                 `wiring.resolver_arm_id` pin. NOT its `resolver_id` pin —
    #                 measured both ways: delete the `resolver_id` pin and
    #                 mutation 4 is STILL caught; delete the
    #                 `wiring.resolver_arm_id` pin and the suite goes fully
    #                 green. An earlier version of this very line named the
    #                 `resolver_id` pin, crediting an assert that is the sole
    #                 detector of NOTHING in this set while leaving the real
    #                 sole detector off a list whose entire purpose is to stop
    #                 someone deleting one. The identical phrase IS correct on
    #                 the next line, for the root file — which is why this read
    #                 as shorthand rather than as the misattribution it was.
    #   mutation 5 -> only tests/remote_dns_root.tftest.hcl's equality clause
    #   mutation 6 -> only tests/remote_dns_root.tftest.hcl's exact `resolver_id` pin
    # Do NOT read "the sixth is the load-bearing one" out of this ledger: delete
    # any ONE of those three asserts and a whole mutation class stops being
    # detected. What is distinctive about the sixth is not uniqueness — it is
    # that its sole detector is the pin an earlier comment explicitly authorised
    # deleting.
    #     These last two were the disclosed residue, and the disclosure was
    #     WRONG: I recorded them as a forced equivalent mutant needing "a second
    #     positive root fixture". Review measured that one extra assert clause in
    #     the EXISTING module run closes it, because that run already overrides
    #     the resolver with a different id. Two oracles pinned to different
    #     values leave no literal that satisfies both. NO residue remains on this
    #     key — do not re-add the deferral.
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
