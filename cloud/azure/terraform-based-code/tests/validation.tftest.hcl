# =============================================================================
# tests/validation.tftest.hcl — native terraform test coverage for the
# validation gates built in B-03..B-09 (PRD §14 T1/T2).
#
# mock_provider "azurerm" added once Epic F/G's modules started calling real
# azurerm resources from the root config — without it, `command = plan` here
# tries to configure the real provider and fails on missing az login,
# regardless of whether the validation logic itself is correct. This file
# tests validation.tf/naming.tf's logic, not any specific resource, so a
# blanket mock is enough (no per-resource assertions needed here).
#
# expect_failures references the OBJECT carrying the failing
# precondition/validation — Terraform's test framework confirms THAT object
# failed, not WHICH precondition inside it did, so every negative run below
# documents in a comment exactly which rule the fixture is meant to violate.
# =============================================================================

mock_provider "azurerm" {}

# K-03: modules/access now declares an azuread resource, so the provider is
# configured during plan even when the CA policy is count-gated to zero.
# Without this mock, every root-level run fails on Azure CLI authentication.
mock_provider "azuread" {}

run "valid_example_plans_clean" {
  # `terraform test` treats a failed check{} assertion as a run failure (even
  # though plan/apply only warn) — valid.yaml's apiServerSubnet is /28
  # on purpose (Azure's documented minimum, "do not shrink" in the YAML's own
  # comment), so the advisory subnet-size check (B-07) is expected to fire
  # here. That's not a config defect, so it's explicitly expected rather than
  # left to fail the run.
  command = plan
  variables {
    input_file = "tests/data/valid.yaml"
  }
  expect_failures = [check.aks_apiserver_subnet_size]
}

run "minimal_plans_clean" {
  # same expected advisory as above — minimal.yaml also uses the /28 floor.
  command = plan
  variables {
    input_file = "tests/data/minimal.yaml"
  }
  expect_failures = [check.aks_apiserver_subnet_size]
}

run "outbound_type_is_loadbalancer_when_egress_disabled" {
  # ROUND-7b F5 — READ THIS BEFORE "FIXING" A FAILURE HERE. This run asserts
  # loadBalancer on tests/data/valid.yaml, whose egress is `enabled: false` with
  # NO lifecycle block. Round 7b's 240-row enumeration classes that row among the
  # 22 where the derivation is WRONG on the spec's own reading (`enabled: false`
  # IS the retain intent, PRD AC-3), so this assertion currently PINS the open
  # defect: a correct fix will make this run FAIL and will look like a regression.
  # That is exactly the trap validation.tf records from an earlier round ("a
  # positive control was written that PINNED the contradiction").
  # It is kept, deliberately, because on GREENFIELD -- no firewall ever deployed,
  # which is this project's situation -- loadBalancer IS the right answer, and
  # deleting the run would leave that behaviour unpinned in the meantime.
  # When E-1/E-2 land (see reviewer-agent-first-synthesis-items-tracker.md),
  # re-aim this at a fixture that declares no firewall exists, rather than
  # "correcting" the expectation.
  # R-05 (Epic-A-I-fixes, fixes B-02): local.outbound_type (locals.tf) had
  # ZERO test coverage in either direction — proven via mutation testing in
  # the retrospective audit (invert the ternary, full suite stays green,
  # because nothing reads or asserts on this local yet: I-03 hasn't wired it
  # into the aks module's network_profile). `terraform test` assertions can
  # reference a root-module local directly (confirmed empirically), so no
  # new fixture or module wiring is needed to close this gap.
  command = plan
  variables {
    input_file = "tests/data/valid.yaml"
  }
  expect_failures = [check.aks_apiserver_subnet_size]
  assert {
    condition     = local.outbound_type == "loadBalancer"
    error_message = "local.outbound_type must be loadBalancer when egress.enabled is false"
  }
}

run "outbound_type_is_userdefinedrouting_when_egress_enabled" {
  # R-05 (Epic-A-I-fixes, fixes B-02): the other half of the same coverage
  # gap — uses a new positive fixture (egress-enabled.yaml, a copy of
  # valid.yaml with egress.enabled flipped to true PLUS distinct
  # config.location/resourceGroup (R-29 discriminator — see the fixture's NOTE); every required
  # egress.* key is already present in valid.yaml so this plans cleanly).
  command = plan
  variables {
    input_file = "tests/data/egress-enabled.yaml"
  }
  expect_failures = [check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
  assert {
    condition     = local.outbound_type == "userDefinedRouting"
    error_message = "local.outbound_type must be userDefinedRouting when egress.enabled is true"
  }
}

run "missing_input_file_fails" {
  # violates: var.input_file must exist/be readable (B-08)
  command = plan
  variables {
    input_file = "tests/data/does-not-exist.yaml"
  }
  expect_failures = [var.input_file]
}

run "bad_cidr_overlap_fails" {
  # violates: network.subnets[] must not overlap each other (B-04)
  command = plan
  variables {
    input_file = "tests/data/bad-cidr-overlap.yaml"
  }
  # + the same expected /28 advisory as the "clean" runs above — every
  # fixture here derives from valid.yaml, so it inherits that subnet size.
  expect_failures = [
    terraform_data.v_subnets_no_overlap,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

run "bad_podcidr_overlap_fails" {
  # violates: aks.podCidr and aks.serviceCidr must not overlap (B-04)
  command = plan
  variables {
    input_file = "tests/data/bad-podcidr-overlap.yaml"
  }
  # + the same expected /28 advisory as the "clean" runs above — every
  # fixture here derives from valid.yaml, so it inherits that subnet size.
  expect_failures = [
    terraform_data.v_podcidr_servicecidr_no_overlap,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

run "bad_missing_identity_fails" {
  # violates: creating identity requires controlPlaneUami/kubeletUami/roleAssignments (B-03)
  command = plan
  variables {
    input_file = "tests/data/bad-missing-identity.yaml"
  }
  # + the same expected /28 advisory as the "clean" runs above — every
  # fixture here derives from valid.yaml, so it inherits that subnet size.
  expect_failures = [
    terraform_data.v_identity_shape,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

run "bad_config_missing_location_fails" {
  # R-22 (Epic-A-I-fixes, fixes B-03): the config.* required-keys
  # precondition existed since B-03 but had ZERO negative-test coverage of
  # its own — proven via bulk mutation testing in R-06 (stub 12 preconditions
  # including this one, full suite stayed green).
  # violates: config.{prefix,location,subscriptionId,resourceGroup,
  # sshPublicKeyPath} are all required (B-03).
  command = plan
  variables {
    input_file = "tests/data/bad-config-missing-location.yaml"
  }
  expect_failures = [
    terraform_data.v_config_required,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

run "bad_network_missing_vnetname_fails" {
  # R-22 (Epic-A-I-fixes, fixes B-03): network.enabled's required-keys
  # precondition had ZERO negative-test coverage.
  # violates: creating network requires network.vnet.name (B-03).
  command = plan
  variables {
    input_file = "tests/data/bad-network-missing-vnetname.yaml"
  }
  expect_failures = [
    terraform_data.v_network_shape,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

run "bad_egress_missing_firewallname_fails" {
  # R-22 (Epic-A-I-fixes, fixes B-03): egress.enabled's required-keys
  # precondition had ZERO negative-test coverage (every prior fixture left
  # egress.enabled=false, so this precondition never got a chance to fire).
  # violates: creating egress requires firewallName (B-03).
  command = plan
  variables {
    input_file = "tests/data/bad-egress-missing-firewallname.yaml"
  }
  expect_failures = [
    terraform_data.v_egress_shape,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

run "bad_aks_missing_dnsprefix_fails" {
  # R-22 (Epic-A-I-fixes, fixes B-03): aks.enabled's required-keys
  # precondition had ZERO negative-test coverage.
  # violates: creating aks requires dnsPrefix (B-03).
  command = plan
  variables {
    input_file = "tests/data/bad-aks-missing-dnsprefix.yaml"
  }
  expect_failures = [
    terraform_data.v_aks_shape,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

run "bad_bastion_missing_sku_fails" {
  # R-22 (Epic-A-I-fixes, fixes B-03): bastion.enabled's required-keys
  # precondition had ZERO negative-test coverage.
  # violates: creating bastion requires sku (B-03).
  command = plan
  variables {
    input_file = "tests/data/bad-bastion-missing-sku.yaml"
  }
  expect_failures = [
    terraform_data.v_bastion_shape,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

run "bad_bastion_sku_not_standard_or_premium_fails" {
  # J-03 (adversarial-review finding 2): the new bastion.sku enum precondition.
  # Without a negative fixture the guard would be implemented-but-unproven —
  # exactly the R-03/R-22 class this backlog was created to eliminate.
  # bad-bastion-sku.yaml is valid.yaml with ONLY bastion.sku flipped to Basic,
  # so nothing else can be the cause of the failure.
  command = plan

  variables {
    input_file = "tests/data/bad-bastion-sku.yaml"
  }

  # + the same expected /28 advisory as every other valid.yaml-derived fixture.
  expect_failures = [terraform_data.v_bastion_sku, check.aks_apiserver_subnet_size]
}

run "bad_access_empty_rbac_fails" {
  # R-22 (Epic-A-I-fixes, fixes B-03): access.enabled's required-keys
  # precondition had ZERO negative-test coverage.
  # violates: creating access requires a non-empty aksRbacRoleAssignments (B-03).
  command = plan
  variables {
    input_file = "tests/data/bad-access-empty-rbac.yaml"
  }
  expect_failures = [
    terraform_data.v_access_shape,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

run "bad_access_null_rbac_fails" {
  # K-02 (adversarial-review round 2, finding 1): companion to the empty-list
  # fixture above. Here the key is PRESENT but VALUELESS, which YAML decodes as
  # null rather than []. `try(x, [])` traps only ERRORS, so null flowed through
  # and produced a raw "Invalid function argument" from length(null) instead of
  # this level's friendly message. The normalisation was implemented but had
  # ZERO regression coverage — exactly the R-01..R-10 "implemented guard,
  # missing test" class this backlog existed to eliminate. This run closes it:
  # reverting either half of the normalisation (main.tf or validation.tf) must
  # turn it red.
  command = plan

  variables {
    input_file = "tests/data/bad-access-null-rbac.yaml"
  }

  # + the same expected /28 advisory as every other valid.yaml-derived fixture.
  expect_failures = [terraform_data.v_access_shape, check.aks_apiserver_subnet_size]
}

run "bad_ca_state_not_a_legal_value_fails" {
  # K-03 (DL-8): the CA state enum precondition. Single-field diff from
  # valid.yaml apart from flipping conditionalAccess.enabled on (the guard
  # cannot fire while CA is off), so nothing else can be the cause.
  command = plan

  variables {
    input_file = "tests/data/bad-ca-state.yaml"
  }

  # + the same expected /28 advisory as every other valid.yaml-derived fixture.
  expect_failures = [terraform_data.v_conditional_access_state, check.aks_apiserver_subnet_size]
}

run "bad_ca_enabled_without_targetappid_fails" {
  # K-03 (DL-8): enabling CA without the ids it targets would apply the policy
  # to a null app. Same shape as the required-keys guards from R-22.
  command = plan

  variables {
    input_file = "tests/data/bad-ca-missing-appid.yaml"
  }

  expect_failures = [terraform_data.v_conditional_access_fields, check.aks_apiserver_subnet_size]
}

# N-04 / R-5 — THE GRANT ITSELF, one fixture per clause of the precondition.
# The pre-existing identity precondition required only a NON-EMPTY
# roleAssignments list, so a list granting the wrong role, on the wrong scope,
# or to the wrong identity passed every gate in the repo and produced a cluster
# with no Network Contributor on the VNet. One fixture per clause follows this
# repo's R-22/K-03 precedent: a single fixture would leave the others deletable
# with the suite still green, which is the one-copy-of-N residue that keeps
# recurring here.
#
# THE FOUR CLAUSES AND THE RUN THAT GUARDS EACH — this list is the map, and it
# is written out because an earlier version of this header claimed "three
# clauses, three fixtures" while the condition had five, two of them untested:
#   * role == "Network Contributor"      -> bad_roleassignment_wrong_role_fails
#   * scope is the VNet                  -> bad_roleassignment_wrong_scope_fails
#   * assignee == "controlPlaneUami"     -> bad_roleassignment_wrong_assignee_fails
#   * !aks.enabled (the deliberate gate) -> wrong_role_is_permitted_when_aks_is_disabled
# Each was measured as the SOLE detector of its own run (clause stubbed to
# `true`, or the gate deleted; 4 for 4). A fifth clause, `!identity.enabled`,
# was deleted rather than tested: the DL-16 `_lifecycle_absent_requirements`
# gate in validation.tf, which carries the aks -> network+identity edge
# (asserted by `bad_aks_without_identity_fails`), already makes
# `aks.enabled` imply `identity.enabled`, so it could not decide any reachable
# case — an equivalent mutant under R-30's three-answer rule, not a gap.
#
# TWO SEPARATE OVER-REFUSAL CONTROLS, which an editing artifact had previously
# run together into one paragraph with two competing definitions:
#   1. BROADLY — every other run in this file and in root_dispatch uses an
#      input whose grant IS correct, so a precondition that refused too much
#      would turn the suite red rather than green.
#   2. SPECIFICALLY for the scope clause — `roleassignment_literal_vnet_scope_is_accepted`
#      below. `modules/identity/main.tf`'s `azurerm_role_assignment.this` sets
#      `scope = each.value.scope == "vnet" ? var.vnet_id : each.value.scope`,
#      which passes any non-"vnet" scope through
#      as a literal resource id, so a grant written with the VNet's own id is a
#      correct R-5 grant, and the first version of the clause refused it.
#      Without that run, widening the clause would have been a claim with no
#      test, since none of the negative fixtures uses a VNet id.
# THE aks GATE ITSELF, which had NO test until review measured it: deleting
# `!try(local.aks.enabled, false) ||` from the precondition left the whole
# native suite 128/0 green. The reason I first gave for that — "every fixture
# in the tree enables aks" — is FALSE and was itself the kind of claim this
# item keeps catching: derived, SEVEN fixtures disable aks (`aks-off`,
# `all-levels-disabled`, `bad-access-without-aks`,
# `bad-{bastion,egress,identity}-without-network`, and the new one below).
# The true reason is narrower: every aks-disabled fixture that existed also
# carried a CORRECT grant, so the gate could decide nothing either way.
# Re-derive with:
#   for f in tests/data/*.yaml; do awk '/^aks:/{g=1;next} /^[a-zA-Z]/{g=0}
#     g && /^  enabled:/{print FILENAME, $2; exit}' "$f"; done | grep false
# The
# gate is the deliberate narrowing argued in `validation.tf` — the R-5 grant
# orders CLUSTER creation, so an identity-only run must not be refused for
# lacking it — and an untested deliberate narrowing is just an assertion about
# intent. This fixture is identity-ON, aks-OFF, with a WRONG role: it must PASS,
# and deleting the gate turns it red.
#
# No `expect_failures` here, unlike its siblings: with aks disabled,
# `check.aks_apiserver_subnet_size` is vacuously true, so nothing is expected to
# fail at all.
run "wrong_role_is_permitted_when_aks_is_disabled" {
  command = plan

  variables {
    input_file = "tests/data/roleassignment-wrong-role-but-aks-disabled.yaml"
  }
}

run "roleassignment_literal_vnet_scope_is_accepted" {
  command = plan

  variables {
    input_file = "tests/data/roleassignment-literal-vnet-scope.yaml"
  }

  # ONLY the pre-existing, unrelated check may fail: every fixture in this
  # family derives from input.example.yaml, whose apiserver subnet is a /28,
  # so `check.aks_apiserver_subnet_size` fails for all of them (which is why
  # the other THREE fixtures in this four-fixture family list it too — the
  # family being this run plus bad-roleassignment-wrong-{role,scope,assignee},
  # and "other two / three-fixture" was simply miscounted here — not
  # every negative run in the file, which is what this said until review
  # derived it: 10 of the 48 `expect_failures` ASSIGNMENT lines in this file
  # carry this pair. NO OCCURRENCE COUNT IS GIVEN, and that is the third state
  # of this sentence: it said "51" (matching nothing), then "52 occurrences,
  # four in comments" — which my own fix falsified in the act of applying it,
  # because adding the recipe below ADDED a comment occurrence. A number that
  # counts the text it lives in cannot be written down correctly; the recipe
  # can. Re-derive either figure with
  # `grep -cE '^\s*expect_failures\s*=' tests/validation.tftest.hcl` and
  # `grep -c expect_failures tests/validation.tftest.hcl`. And
  # several list `terraform_data.validation` alone because the apiserver
  # advisory is vacuous for their input). `terraform_data.validation` — the
  # preconditions, including the new R-5 grant clause — must NOT be among the
  # failures, and that is exactly what makes this an over-refusal control: if
  # the scope clause refused a literal VNet id, this run would report an
  # unexpected failure and go red.
  expect_failures = [check.aks_apiserver_subnet_size]
}

run "bad_roleassignment_wrong_role_fails" {
  command = plan

  variables {
    input_file = "tests/data/bad-roleassignment-wrong-role.yaml"
  }

  expect_failures = [

    terraform_data.v_identity_network_contributor_grant,

    check.aks_apiserver_subnet_size,

  ]
}

run "bad_roleassignment_wrong_scope_fails" {
  command = plan

  variables {
    input_file = "tests/data/bad-roleassignment-wrong-scope.yaml"
  }

  expect_failures = [

    terraform_data.v_identity_network_contributor_grant,

    check.aks_apiserver_subnet_size,

  ]
}

run "bad_roleassignment_wrong_assignee_fails" {
  command = plan

  variables {
    input_file = "tests/data/bad-roleassignment-wrong-assignee.yaml"
  }

  expect_failures = [

    terraform_data.v_identity_network_contributor_grant,

    check.aks_apiserver_subnet_size,

  ]
}

run "bad_ca_enabled_without_group_fails" {
  # K-03 (review finding 5): R-22's precedent is one negative fixture per
  # required key. Only targetAppId was covered — dropping the group clause left
  # the suite green. Single-field deletion from ca-enabled.yaml.
  command = plan

  variables {
    input_file = "tests/data/bad-ca-missing-group.yaml"
  }

  expect_failures = [terraform_data.v_conditional_access_fields, check.aks_apiserver_subnet_size]
}

run "bad_ca_enabled_without_policyname_fails" {
  # K-03 (review finding 5): the third required key, same reasoning.
  command = plan

  variables {
    input_file = "tests/data/bad-ca-missing-policyname.yaml"
  }

  expect_failures = [terraform_data.v_conditional_access_fields, check.aks_apiserver_subnet_size]
}

run "bad_ca_enforcing_state_is_rejected" {
  # K-03 (DL-8/NG-4, review finding 3): the ENFORCING state "enabled" is now
  # unreachable by configuration — schema.cue and validation.tf both admit only
  # the two non-enforcing states, and policy/access.rego denies it outright.
  # This pins that guarantee: an enforced policy is the one outcome that can
  # lock every admin out of the cluster's Entra app.
  command = plan

  variables {
    input_file = "tests/data/bad-ca-state-enabled.yaml"
  }

  expect_failures = [terraform_data.v_conditional_access_state, check.aks_apiserver_subnet_size]
}

run "bad_dnsresolver_missing_inboundendpointname_fails" {
  # R-22 (Epic-A-I-fixes, fixes B-03): dnsResolver.enabled's required-keys
  # precondition had ZERO negative-test coverage (distinct from R-04's
  # dnsResolver.inboundSubnet CROSS-REFERENCE test — this is the separate
  # "are the required keys present at all" precondition, B-03 not B-06).
  # violates: creating dnsResolver requires inboundEndpointName (B-03).
  command = plan
  variables {
    input_file = "tests/data/bad-dnsresolver-missing-inboundendpointname.yaml"
  }
  expect_failures = [
    terraform_data.v_dns_resolver_shape,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

run "bad_reserved_renamed_fails" {
  # violates: reserved subnet name AzureBastionSubnet must appear verbatim (B-05, DL-1)
  command = plan
  variables {
    input_file = "tests/data/bad-reserved-renamed.yaml"
  }
  # + the same expected /28 advisory as the "clean" runs above — every
  # fixture here derives from valid.yaml, so it inherits that subnet size.
  expect_failures = [
    terraform_data.v_bastion_subnet,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

run "bad_firewallsubnet_renamed_fails" {
  # R-23 (Epic-A-I-fixes, fixes B-05): the AzureFirewallSubnet reserved-name
  # precondition — companion to the AzureBastionSubnet one just above, which
  # already had coverage — had ZERO negative-fixture coverage. Needs
  # egress.enabled = true for the guard to fire at all (unlike bastion's
  # guard, which fires under valid.yaml's default bastion.enabled = true);
  # based on egress-enabled.yaml, not valid.yaml, so egress is on. NOTE: the
  # parent now also differs from valid.yaml in config.location/resourceGroup
  # (R-29 discriminator), so the diff vs valid.yaml is 3 fields, not 1 — the
  # isolation that matters is vs its OWN parent, which is still single-field.
  # violates: creating egress requires a subnet named exactly "AzureFirewallSubnet"
  # in network.subnets (B-05, DL-1).
  command = plan
  variables {
    input_file = "tests/data/bad-firewallsubnet-renamed.yaml"
  }
  expect_failures = [
    terraform_data.v_egress_firewall_subnet,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

run "bad_backend_pg_fails" {
  # violates: backend.type must be azurerm or local (B-08, DL-T2)
  command = plan
  variables {
    input_file = "tests/data/bad-backend-pg.yaml"
  }
  # + the same expected /28 advisory as the "clean" runs above — every
  # fixture here derives from valid.yaml, so it inherits that subnet size.
  expect_failures = [
    terraform_data.v_backend_type,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

run "bad_cidr_parse_failure_fails" {
  # R-03 (Epic-A-I-fixes, fixes B-04): the parse-validity precondition
  # (validation.tf's "One or more CIDRs failed to parse...") existed since
  # B-04 but had ZERO negative-test coverage — proven via mutation testing
  # in the retrospective audit (disable the guard, full suite stays green).
  # violates: every network.subnets[].addressPrefix must parse as valid IPv4
  # CIDR (B-04) — this fixture's nodepool2 subnet has an invalid /33 prefix.
  command = plan
  variables {
    input_file = "tests/data/bad-cidr-parse-failure.yaml"
  }
  expect_failures = [
    terraform_data.v_cidr_parse,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

run "bad_vnet_containment_fails" {
  # R-03 (Epic-A-I-fixes, fixes B-04): the vnet-containment precondition
  # ("Every network.subnets[].addressPrefix must fit entirely inside one of
  # network.vnet.addressPrefixes") had ZERO negative-test coverage.
  # violates: nodepool2 subnet moved to 10.68.20.0/26, outside both
  # network.vnet.addressPrefixes entries (B-04).
  command = plan
  variables {
    input_file = "tests/data/bad-vnet-containment.yaml"
  }
  expect_failures = [
    terraform_data.v_subnets_within_vnet,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

run "bad_cidr_pod_vnet_overlap_fails" {
  # R-03 (Epic-A-I-fixes, fixes B-04): the podCidr-vs-vnet overlap
  # precondition had ZERO negative-test coverage.
  # violates: aks.podCidr must not overlap any network.vnet.addressPrefixes
  # entry (B-04) — this fixture's podCidr exactly equals the first vnet prefix.
  command = plan
  variables {
    input_file = "tests/data/bad-cidr-pod-vnet-overlap.yaml"
  }
  expect_failures = [
    terraform_data.v_podcidr_vnet_no_overlap,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

run "bad_cidr_service_vnet_overlap_fails" {
  # R-03 (Epic-A-I-fixes, fixes B-04): the serviceCidr-vs-vnet overlap
  # precondition had ZERO negative-test coverage.
  # violates: aks.serviceCidr must not overlap any network.vnet.addressPrefixes
  # entry (B-04) — this fixture's serviceCidr exactly equals the second vnet
  # prefix; dnsServiceIp was moved along with it so ONLY this rule fires
  # (not also the dnsServiceIp-in-range rule).
  command = plan
  variables {
    input_file = "tests/data/bad-cidr-service-vnet-overlap.yaml"
  }
  expect_failures = [
    terraform_data.v_servicecidr_vnet_no_overlap,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

run "bad_dnsserviceip_out_of_range_fails" {
  # R-03 (Epic-A-I-fixes, fixes B-04): the dnsServiceIp-inside-serviceCidr
  # precondition had ZERO negative-test coverage.
  # violates: aks.dnsServiceIp must lie inside aks.serviceCidr (B-04) — this
  # fixture's dnsServiceIp (172.30.0.10) falls outside the unchanged
  # serviceCidr (172.24.0.0/14 = .24.0.0-.27.255.255).
  command = plan
  variables {
    input_file = "tests/data/bad-dnsserviceip-out-of-range.yaml"
  }
  expect_failures = [
    terraform_data.v_dns_service_ip_in_servicecidr,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

run "bad_nodesubnet_missing_fails" {
  # R-04 (Epic-A-I-fixes, fixes B-06): the aks.nodeSubnet cross-reference
  # precondition existed since B-06 but had ZERO negative-test coverage —
  # proven via mutation testing in the retrospective audit (disable the
  # guard, full suite stays green).
  # violates: aks.nodeSubnet must reference an existing entry in
  # network.subnets (B-06).
  command = plan
  variables {
    input_file = "tests/data/bad-nodesubnet-missing.yaml"
  }
  expect_failures = [
    terraform_data.v_aks_node_subnet_exists,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

run "bad_apiserversubnet_missing_fails" {
  # R-04 (Epic-A-I-fixes, fixes B-06): the aks.apiServerSubnet cross-reference
  # precondition (non-empty case) had ZERO negative-test coverage.
  # violates: aks.apiServerSubnet, when not "", must reference an existing
  # entry in network.subnets (B-06).
  #
  # Unlike every other fixture in this file, this one does NOT also trigger
  # the /28 apiserver-subnet-size advisory: that check derives the subnet's
  # prefix length by looking apiServerSubnet up in subnet_cidrs (locals.tf),
  # which is null here precisely because the reference doesn't resolve — the
  # check correctly has no size to warn about. This also caught a real,
  # previously-dormant bug: the check's error_message used to interpolate
  # that null value directly into a string template, which is a hard
  # Terraform evaluation error (not a caught one, try() doesn't help) rather
  # than a soft advisory — fixed in validation.tf with an explicit
  # null-to-string coalesce. It never surfaced before because no prior
  # fixture left apiServerSubnet unresolvable.
  command = plan
  variables {
    input_file = "tests/data/bad-apiserversubnet-missing.yaml"
  }
  expect_failures = [
    terraform_data.v_aks_apiserver_subnet_exists,
    check.aks_oms_agent_requires_workspace,
  ]
}

run "bad_dnsresolver_subnet_missing_fails" {
  # R-04 (Epic-A-I-fixes, fixes B-06): the dnsResolver.inboundSubnet
  # cross-reference precondition had ZERO negative-test coverage (it can
  # only fire when dnsResolver.enabled = true, which every prior fixture
  # left false).
  # violates: creating dnsResolver requires dnsResolver.inboundSubnet to
  # reference an existing network.subnets entry (B-06, DL-9).
  command = plan
  variables {
    input_file = "tests/data/bad-dnsresolver-subnet-missing.yaml"
  }
  expect_failures = [
    terraform_data.v_dns_resolver_requires_network,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

run "bad_dnsresolver_subnet_not_delegated_fails" {
  # R-32 (Epic-A-I-fixes amendment, extends B-05/B-06 for DL-9). Written BEFORE
  # the precondition exists — expected red.
  #
  # Azure requires the DNS-resolver inbound endpoint's subnet to be DELEGATED to
  # Microsoft.Network/dnsResolvers. Nothing validated that: B-06 only requires
  # the name to EXIST in network.subnets, so pointing `inboundSubnet` at any
  # subnet at all passed plan and failed later, at apply, against real Azure.
  # violates: dnsResolver.inboundSubnet must name a subnet delegated to
  # Microsoft.Network/dnsResolvers (R-32).
  command = plan
  variables {
    input_file = "tests/data/bad-dnsresolver-subnet-not-delegated.yaml"
  }
  expect_failures = [
    terraform_data.v_dns_inbound_subnet_delegated,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

run "bad_dnsresolver_subnet_is_outbound_fails" {
  # R-32, second axis. Written BEFORE the precondition exists — expected red.
  #
  # This is the mistake NOTHING caught, at plan or at apply: the reserved
  # `...-resolver-outbound` subnet exists AND is delegated to
  # Microsoft.Network/dnsResolvers, so B-06 passes, the delegation precondition
  # above passes, and real Azure ACCEPTS it. The inbound endpoint then lands in
  # the subnet PRD §8.7 reserves for the outbound endpoint — which PRD §8.7
  # keeps out of scope only FOR NOW, so the two would collide if it is ever
  # added.
  #
  # Deliberately a NEGATIVE-name check, not a positive one: unlike B-05's
  # `AzureBastionSubnet`/`AzureFirewallSubnet`, `...-resolver-inbound` is a
  # PROJECT convention and not an Azure-mandated literal, and DL-9 says the
  # reserved inbound subnet "already exists" — it may be pre-existing and named
  # by someone else. Rejecting the known-wrong name imposes no naming scheme;
  # requiring the known-right one would.
  # violates: dnsResolver.inboundSubnet must not name the reserved outbound
  # subnet (R-32, DL-9, PRD §8.7).
  command = plan
  variables {
    input_file = "tests/data/bad-dnsresolver-subnet-is-outbound.yaml"
  }
  expect_failures = [
    terraform_data.v_dns_inbound_subnet_not_reserved,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

run "bad_sshkey_unreadable_fails" {
  # R-02 (Epic-A-I-fixes, fixes B-08): the sshPublicKeyPath-readable
  # precondition (validation.tf, the fileexists(pathexpand(...)) check) has
  # existed since B-08 but had ZERO negative-test coverage — the retrospective
  # audit proved this via mutation testing (disable the guard, full suite
  # stays green). violates: config.sshPublicKeyPath must exist/be readable
  # (B-08, PRD §16, DL-7).
  command = plan
  variables {
    input_file = "tests/data/bad-sshkey-unreadable.yaml"
  }
  # + the same expected /28 advisory as the "clean" runs above — every
  # fixture here derives from valid.yaml, so it inherits that subnet size.
  expect_failures = [
    terraform_data.v_ssh_public_key_path,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

run "bad_outboundtype_fails" {
  # violates: outboundType=userDefinedRouting requires egress to be created (B-06, DL-6)
  command = plan
  variables {
    input_file = "tests/data/bad-outboundtype.yaml"
  }
  # + the same expected /28 advisory as the "clean" runs above — every
  # fixture here derives from valid.yaml, so it inherits that subnet size.
  expect_failures = [
    terraform_data.v_outbound_udr_requires_firewall,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

run "bad_cross_level_fails" {
  # violates: aks -> network+identity (DL-4/DL-5), now enforced by the DL-16
  # `_lifecycle_absent_requirements` gate -- R-43 deleted the hand-written B-06
  # clause that duplicated it. This run is also the SOLE pin on that gate:
  # neutralising the gate's condition fails exactly this run (~/.claude-bg/r43_gatepin1.log).
  command = plan
  variables {
    input_file = "tests/data/bad-cross-level.yaml"
  }
  # + the same expected /28 advisory as the "clean" runs above — every
  # fixture here derives from valid.yaml, so it inherits that subnet size.
  expect_failures = [
    terraform_data.v_lifecycle_absent_requirement,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

run "bad_access_without_aks_fails" {
  # R-24 (Epic-A-I-fixes, fixes B-06): access.enabled => aks.enabled had ZERO
  # negative-fixture coverage — bad-cross-level.yaml (above) only exercises
  # the network.enabled-driven guards, never this one in isolation.
  # Isolated from valid.yaml by flipping ONLY aks.enabled to false — network/
  # identity/bastion/egress all stay at their valid.yaml defaults, so no
  # other B-06 guard can fire.
  # violates: access -> aks, now enforced by the DL-16
  # `_lifecycle_absent_requirements` gate -- R-43 deleted the hand-written
  # B-06 clause that duplicated it.
  command = plan
  variables {
    input_file = "tests/data/bad-access-without-aks.yaml"
  }
  # No advisory to expect: the B-07 check is `!lifecycle_resolved["aks"].create
  # || ...`, and aks is not created in this fixture, so it is trivially true.
  expect_failures = [terraform_data.v_lifecycle_absent_requirement]
}

run "bad_egress_without_network_fails" {
  # R-24 (Epic-A-I-fixes, fixes B-06): egress.enabled => network.enabled had
  # ZERO negative-fixture coverage. Isolating it needs more than just
  # network.enabled = false: valid.yaml's other defaults (identity/aks/bastion
  # all enabled) would each independently trip their OWN "=> network.enabled"
  # guards the moment network.enabled = false, contaminating the isolation.
  # Built from all-levels-disabled.yaml (every level already off) with ONLY
  # egress.enabled flipped to true, so egress's guard fires alone.
  # violates: egress -> network, now enforced by the DL-16
  # `_lifecycle_absent_requirements` gate -- R-43 deleted the hand-written
  # B-06 clause that duplicated it.
  command = plan
  variables {
    input_file = "tests/data/bad-egress-without-network.yaml"
  }
  # aks.enabled = false here too, same reasoning as the run above.
  expect_failures = [terraform_data.v_lifecycle_absent_requirement]
}

run "bad_identity_without_network_fails" {
  # R-25 (Epic-A-I-fixes, fixes B-06): identity.enabled => network.enabled was
  # individually UNVERIFIED — bad-cross-level.yaml (above) trips this guard
  # AND aks=>network+identity AND bastion=>network simultaneously (it only
  # flips network.enabled off, leaving aks/identity/bastion all on), so a
  # regression in this guard specifically would go unnoticed behind the other
  # two. Isolated from valid.yaml: aks.enabled/bastion.enabled/access.enabled
  # all forced off too (access off because aks off would otherwise trip the
  # unrelated access=>aks guard) — identity.enabled stays the only enabled
  # level left standing against network.enabled = false.
  # violates: identity -> network (DL-4), now enforced by the DL-16
  # `_lifecycle_absent_requirements` gate -- R-43 deleted the hand-written
  # B-06 clause that duplicated it.
  command = plan
  variables {
    input_file = "tests/data/bad-identity-without-network.yaml"
  }
  # No advisory to expect: the B-07 check is `!lifecycle_resolved["aks"].create
  # || ...`, and aks is not created in this fixture, so it is trivially true.
  expect_failures = [terraform_data.v_lifecycle_absent_requirement]
}

run "bad_aks_without_identity_fails" {
  # R-25 (Epic-A-I-fixes, fixes B-06): aks.enabled => (network.enabled &&
  # identity.enabled) was individually UNVERIFIED for the same reason as the
  # run above. Isolated from valid.yaml: network.enabled stays TRUE
  # (deliberately — this fixture proves the aks rule fires purely because
  # identity.enabled is false, not because network is also off), only
  # identity.enabled flips off; aks.useUserAssignedIdentity is also forced
  # false so the separate, subsumed useUserAssignedIdentity=>identity.enabled
  # guard (R-24) doesn't ALSO fire and mask whether this guard alone is
  # load-bearing; bastion.enabled forced off to stay clear of bastion=>network
  # (irrelevant here since network stays on, but kept off per spec anyway).
  # access.enabled stays true — aks.enabled is still true here, so access=>aks
  # is unaffected.
  # violates: aks -> network+identity (DL-4/DL-5), now enforced by the DL-16
  # `_lifecycle_absent_requirements` gate -- R-43 deleted the hand-written
  # B-06 clause that duplicated it.
  command = plan
  variables {
    input_file = "tests/data/bad-aks-without-identity.yaml"
  }
  # aks.enabled stays true here with the unchanged /28 apiServerSubnet, so
  # this DOES still need the advisory, same as the rest of the suite.
  expect_failures = [
    terraform_data.v_lifecycle_absent_requirement,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

run "bad_bastion_without_network_fails" {
  # R-25 (Epic-A-I-fixes, fixes B-06): bastion.enabled => network.enabled was
  # individually UNVERIFIED for the same reason as the two runs above.
  # Isolated from valid.yaml: aks.enabled/identity.enabled/access.enabled all
  # forced off (access off because aks off would otherwise trip access=>aks)
  # — bastion.enabled stays the only enabled level left standing against
  # network.enabled = false.
  # violates: bastion -> network, now enforced by the DL-16
  # `_lifecycle_absent_requirements` gate -- R-43 deleted the hand-written
  # B-06 clause that duplicated it.
  command = plan
  variables {
    input_file = "tests/data/bad-bastion-without-network.yaml"
  }
  # aks.enabled = false here too, same reasoning as the identity run above.
  expect_failures = [terraform_data.v_lifecycle_absent_requirement]
}

run "bad_lifecycle_conflict_is_rejected" {
  # THE TRIPWIRE FIRED, AS DESIGNED. This run was added before O-02 existed and
  # deliberately pinned the UNGUARDED behaviour, with a comment saying it
  # "should start failing once O-02 lands, which is the signal to add
  # `expect_failures = [terraform_data.validation]` here". O-02 landed, it
  # failed, and this is that edit. R-41 then split that one resource into a
  # rule-per-object, so the list below names the rules this fixture actually
  # trips; the quoted address above is history, not an instruction.
  # RENAMED at O-02, because the previous name asserted that this fixture plans
  # cleanly -- the opposite of what it now tests. A test name is a claim (R-30),
  # so it is corrected rather than left to mislead a reader scanning names. The
  # old name is deliberately NOT spelled out here: `check_refs.py` reads a
  # backticked run name in a comment as a CITATION and fails on one that no
  # longer exists, which is correct behaviour and caught this very line. The
  # rename is recorded in O-08's row in tracker-status.md, where history belongs.
  # egress authors `lifecycle: { create: true, delete: true }` in FLOW style.
  command = plan
  variables {
    input_file = "tests/data/bad-lifecycle-conflict.yaml"
  }
  # + the I-09 oms_agent-without-workspace advisory (this fixture predates
  # the logAnalyticsWorkspaceId field and was never retrofitted).
  expect_failures = [
    terraform_data.v_lifecycle_conflict,
    terraform_data.v_lifecycle_orphaned_dependent,
    check.aks_apiserver_subnet_size,
    check.aks_oms_agent_requires_workspace,
  ]
}

# =============================================================================
# O-02 — the DL-16 lifecycle gates: reject a create&&delete CONFLICT, and
# reject DECOMMISSIONING a level that a still-present level depends on.
#
# O-01 built the resolver and deliberately only REPORTS `intent = "conflict"`;
# rejecting it is this item's job. These runs are written FIRST and are
# expected to FAIL until validation.tf gains the two preconditions.
# =============================================================================

# (A run named `a_lifecycle_conflict_is_rejected_at_plan_time` was written here
#  first, then removed: it used the SAME fixture as
#  run "bad_lifecycle_conflict_is_rejected" above, which O-02 upgraded in
#  place. Two runs asserting the same thing on the same input is not extra
#  coverage. The single-level conflict case lives there; the multi-level
#  case is the run below.)

run "a_lifecycle_conflict_is_rejected_on_any_level_not_just_the_first" {
  command = plan

  variables {
    input_file = "tests/data/bad-lifecycle-level-override.yaml"
  }

  # DISTINCT FROM THE RUN ABOVE: that fixture conflicts on EGRESS alone; this
  # one conflicts on BASTION and ACCESS and not on egress.
  # THIS COMMENT USED TO CLAIM THE PAIR PINNED "over ALL levels". MEASURED
  # FALSE: hardcoding the conflict gate to `egress` left this file at 64
  # passed, 0 failed, because BOTH fixtures also trip the ORPHAN gate and
  # `expect_failures` names the RESOURCE, not the condition (R-41) -- so the
  # expectation was satisfied by a different precondition entirely. The
  # "over ALL levels" property is pinned by
  # run "a_conflict_on_a_level_nothing_depends_on_is_rejected" below, which uses
  # the only fixture that trips the conflict gate and NOTHING else.
  # This fixture ALSO decommissions identity while aks is present, which the
  # second precondition rejects -- both gates fire here, which is why this run
  # cannot distinguish them on its own and the dedicated runs below exist.
  # O-07: this fixture authors an EXPLICIT retaining `lifecycle` block, so
  # `check "retained_resources_unmanaged"` (PRD R-8) correctly fires here too.
  # ROUND-1 FINDING 3 RESTORED THIS ENTRY. E-2 briefly re-scoped
  # `check.retained_resources_unmanaged` to stated-deployed retains only,
  # which silenced it here and on 13 other committed fixtures -- a net
  # NARROWING of AC-8. The check now fires on the UNION of explicit and
  # deployed retains, so this explicit retain is warned about again.
  expect_failures = [
    terraform_data.v_aks_uami_requires_identity,
    terraform_data.v_lifecycle_conflict,
    terraform_data.v_lifecycle_absent_requirement,
    terraform_data.v_lifecycle_orphaned_dependent,
    check.aks_apiserver_subnet_size,
    check.retained_resources_unmanaged,
  ]
}

run "decommissioning_a_level_a_present_level_depends_on_is_rejected" {
  command = plan

  variables {
    input_file = "tests/data/bad-lifecycle-decommission-dependents.yaml"
  }

  # identity resolves to `decommission` (create:false + delete:true) while
  # aks is still present. Destroying the identities the cluster runs on, in the
  # same apply that keeps the cluster, is not a state an operator can have
  # meant. `enabled: true` in the fixture keeps B-03's older enabled-based
  # precondition satisfied. THE "ONLY" THIS COMMENT ONCE CLAIMED -- that a
  # failure here can come from nothing but the intent-based gate -- WAS TRUE
  # WHEN WRITTEN AND IS FALSE NOW: O-03 added `_lifecycle_absent_requirements`,
  # this fixture violates that gate too, and `expect_failures` names
  # `terraform_data.validation` (the RESOURCE), so either gate satisfies it.
  # Measured -- deleting aks -> identity from the orphan consumer leaves this
  # run GREEN (~/.claude-bg/r42_orphan1.log). The run that PINS that edge is
  # `decommissioning_identity_under_a_retained_aks_alone_is_rejected` (R-55).
  # This run is kept for what it uniquely covers: a dependent in CREATE, with
  # both gates firing at once.
  expect_failures = [
    terraform_data.v_aks_uami_requires_identity,
    terraform_data.v_lifecycle_absent_requirement,
    terraform_data.v_lifecycle_orphaned_dependent,
    check.aks_apiserver_subnet_size,
  ]
}

run "retaining_a_level_a_present_level_depends_on_is_REJECTED_since_O_03" {
  command = plan

  variables {
    input_file = "tests/data/lifecycle-retain-with-dependents.yaml"
  }

  # FLIPPED AT O-03, AND THE FLIP WAS PRE-AUTHORISED BY R-40's ACCEPTANCE.
  # This ran as a POSITIVE control through O-02: retaining a REQUIRED level was
  # allowed because the retained resource stays alive in Azure, so a present
  # dependent still has what it needs. True of AZURE, false of the TERRAFORM
  # GRAPH once O-03 wires `count`: a retained level has `count = 0`, so
  # `try(module.<level>[0].<out>, null)` yields NULL and the present dependent
  # is planned with a null attribute -- measured, and SILENT: the suite stayed
  # green at 157/157 while aks would have been built with a null control-plane
  # UAMI id. R-40 predicted exactly this and required the outcome be measured
  # and the gate tightened in the same commit.
  # What follows is the original rationale, kept because the `delete`-vs-`create`
  # distinction it explains is still the basis of the ORPHAN gate:
  # THE POSITIVE CONTROL, and the reason that gate keys off `delete` and not
  # `create`. RETAIN (create:false, delete:false) stops MANAGING the identity
  # but leaves it in Azure, so the cluster's dependency is still satisfied and
  # this MUST plan cleanly. This fixture is identical to the decommission one
  # except for `delete`.
  # Without this run a gate written against `create` would pass every other
  # test in this file while silently rejecting a legitimate config -- a guard
  # that is too STRICT fails no test unless something asserts the allowed case.
  # O-07: this fixture authors an EXPLICIT retaining `lifecycle` block, so
  # `check "retained_resources_unmanaged"` (PRD R-8) correctly fires here too.
  # ROUND-1 FINDING 3 RESTORED THIS ENTRY. E-2 briefly re-scoped
  # `check.retained_resources_unmanaged` to stated-deployed retains only,
  # which silenced it here and on 13 other committed fixtures -- a net
  # NARROWING of AC-8. The check now fires on the UNION of explicit and
  # deployed retains, so this explicit retain is warned about again.
  expect_failures = [
    terraform_data.v_aks_uami_requires_identity,
    terraform_data.v_lifecycle_absent_requirement,
    check.aks_apiserver_subnet_size,
    check.retained_resources_unmanaged,
  ]
}

run "decommissioning_network_while_aks_is_present_is_rejected" {
  command = plan

  variables {
    input_file = "tests/data/bad-lifecycle-decommission-network-with-aks.yaml"
  }

  # TRAVERSES `aks -> network`; does NOT isolate it, and cannot. The edge fires
  # here (it appears among the orphan clauses), but deleting it still leaves the
  # full suite green, because other edges fire on the same input. An earlier
  # version of this comment claimed it "CLOSES A MEASURED GAP" -- measured
  # false, and it contradicted O-02's own row, which admits the edge is
  # unisolable. Round-3 review enumerated all 4^7 x 2 = 32768
  # (create,delete)-per-level configurations and found ZERO whose orphan set is
  # exactly `aks -> network`: identity is always either live (identity->network
  # fires) or being destroyed (aks->identity fires).
  expect_failures = [
    terraform_data.v_lifecycle_absent_requirement,
    terraform_data.v_lifecycle_orphaned_dependent,
    check.aks_apiserver_subnet_size,
  ]
}

run "decommissioning_aks_while_access_is_present_is_rejected" {
  command = plan

  variables {
    input_file = "tests/data/bad-lifecycle-decommission-aks-with-access.yaml"
  }

  # Same shape, the OTHER untraversed edge: re-pointing `access` at `network`
  # instead of `aks` also left the suite green. This run and the one above are
  # distinct CONFIGURATIONS -- different edges, different levels. But "distinct
  # on the axis under test", which this comment used to claim, OVERSTATED what
  # they prove and is corrected rather than repeated: neither run pins its own
  # edge, because each fixture also violates the absent-requirements gate while
  # `expect_failures` names the RESOURCE. Deleting access -> aks from the orphan
  # consumer leaves this run GREEN (~/.claude-bg/r42_orphan1.log). The pin is
  # `decommissioning_aks_under_a_retained_access_alone_is_rejected` (R-55).
  expect_failures = [
    terraform_data.v_lifecycle_absent_requirement,
    terraform_data.v_lifecycle_orphaned_dependent,
  ]
}

run "decommissioning_a_whole_stack_together_is_ALLOWED" {
  command = plan

  variables {
    input_file = "tests/data/lifecycle-decommission-whole-stack.yaml"
  }

  # THE SECOND POSITIVE CONTROL, and the one that tests this item's own advice.
  # The decommission-dependents error message tells the operator to
  # "Decommission the dependent in the same apply" -- and NOTHING verified that
  # the remedy actually passes. Dropping the dependent guard entirely
  # (`if true`) left the suite green, proving the guard was never load-bearing.
  # identity, aks and access are decommissioned together here: the required
  # levels are going away, but so is everything that depends on them, so there
  # is nothing to orphan.
  # THE NAME OVERSTATES THE CONTENT: this is not an all-seven teardown. network
  # and bastion resolve to PRESENT and egress/remote_dns to retain; only those
  # three are decommissioned. A genuine all-7 decommission is untested here
  # (probed during round-3 review: it plans clean, which is the right answer). `terraform_data.validation` is deliberately ABSENT
  # from expect_failures -- if this run ever needs it, the gate has started
  # rejecting the remedy it recommends.
}

run "decommissioning_a_level_under_a_RETAINED_dependent_is_rejected" {
  command = plan

  variables {
    input_file = "tests/data/bad-lifecycle-decommission-under-retained-dependent.yaml"
  }

  # REVIEW FINDING 2 — a real correctness bug, and an asymmetry that was mine.
  # The gate's whole rationale is "RETAIN leaves the level live in Azure", which
  # is why retaining a REQUIRED level is allowed. The same sentence applies to
  # the DEPENDENT: a retained cluster is still running, so destroying the VNet
  # under it orphans it just as surely. Keying the dependent side on `create`
  # made this plan CLEAN. It must key on `!delete` -- present OR retain.
  # bastion is disabled here so `bastion -> network` cannot do the catching.
  # ROUND-1 FINDING 3 RESTORED THIS ENTRY. E-2 briefly re-scoped
  # `check.retained_resources_unmanaged` to stated-deployed retains only,
  # which silenced it here and on 13 other committed fixtures -- a net
  # NARROWING of AC-8. The check now fires on the UNION of explicit and
  # deployed retains, so this explicit retain is warned about again.
  expect_failures = [
    terraform_data.v_lifecycle_absent_requirement,
    terraform_data.v_lifecycle_orphaned_dependent,
    check.retained_resources_unmanaged,
  ]
}

# -----------------------------------------------------------------------------
# PER-EDGE NEGATIVE RUNS (O-02 review finding 1). Three of the map's edges were
# measured DEAD -- deleting `bastion -> network`, `egress -> network` or
# `remote_dns -> network`, individually AND all three together, left the whole
# suite at 147 passed, 0 failed. A fourth, `identity -> network`, was missing
# from the map altogether. By this item's own standard -- "an edge nothing
# traverses is decoration" -- the defect class it claimed to close was open for
# most of the map. One negative fixture per edge was added here -- but NOT an
# isolating one, which this header claimed until R-55 measured it: three of the
# runs below (live_identity, live_bastion, UDR_cluster) leave the suite GREEN
# when their own edge is deleted from the orphan consumer, because each fixture
# also violates the absent-requirements gate. The isolating runs are in the
# R-55 block further down. Before/after: ~/.claude-bg/r42_orphan1.log.
# -----------------------------------------------------------------------------

run "decommissioning_network_under_a_live_identity_is_rejected" {
  command = plan
  variables {
    input_file = "tests/data/bad-lifecycle-orphan-identity-on-network.yaml"
  }
  # THE MISSING EDGE. main.tf wires identity to module.network's vnet_id and the
  # enabled-based precondition already required network for identity, but the
  # INTENT map omitted it -- so this exact config planned clean.
  # THE B-07 SUBNET ADVISORY IS CORRECTLY SILENT HERE, and must NOT be declared.
  # aks is DECOMMISSIONED in this fixture (create:false), and O-03 re-pointed the
  # `check` blocks at the RESOLVED intent, so an advisory about a cluster that
  # will not be created is vacuous. This comment said the opposite -- "fires too
  # -- declared, not silenced" -- in the same diff that removed it from the list
  # below: the fourth instance in this item of a comment asserting the reverse of
  # its own code.
  expect_failures = [
    terraform_data.v_lifecycle_absent_requirement,
    terraform_data.v_lifecycle_orphaned_dependent,
  ]
}

run "decommissioning_network_under_a_live_bastion_is_rejected" {
  command = plan
  variables {
    input_file = "tests/data/bad-lifecycle-orphan-bastion-on-network.yaml"
  }
  # THE B-07 SUBNET ADVISORY IS CORRECTLY SILENT HERE, and must NOT be declared.
  # aks is DECOMMISSIONED in this fixture (create:false), and O-03 re-pointed the
  # `check` blocks at the RESOLVED intent, so an advisory about a cluster that
  # will not be created is vacuous. This comment said the opposite -- "fires too
  # -- declared, not silenced" -- in the same diff that removed it from the list
  # below: the fourth instance in this item of a comment asserting the reverse of
  # its own code.
  expect_failures = [
    terraform_data.v_lifecycle_absent_requirement,
    terraform_data.v_lifecycle_orphaned_dependent,
  ]
}

run "decommissioning_network_under_a_live_egress_is_rejected" {
  command = plan
  variables {
    input_file = "tests/data/bad-lifecycle-orphan-egress-on-network.yaml"
  }
  # THE B-07 SUBNET ADVISORY IS CORRECTLY SILENT HERE, and must NOT be declared.
  # aks is DECOMMISSIONED in this fixture (create:false), and O-03 re-pointed the
  # `check` blocks at the RESOLVED intent, so an advisory about a cluster that
  # will not be created is vacuous. This comment said the opposite -- "fires too
  # -- declared, not silenced" -- in the same diff that removed it from the list
  # below: the fourth instance in this item of a comment asserting the reverse of
  # its own code.
  expect_failures = [terraform_data.v_lifecycle_orphaned_dependent]
}

run "decommissioning_network_under_a_live_remote_dns_is_rejected" {
  command = plan
  variables {
    input_file = "tests/data/bad-lifecycle-orphan-remotedns-on-network.yaml"
  }
  # THE B-07 SUBNET ADVISORY IS CORRECTLY SILENT HERE, and must NOT be declared.
  # aks is DECOMMISSIONED in this fixture (create:false), and O-03 re-pointed the
  # `check` blocks at the RESOLVED intent, so an advisory about a cluster that
  # will not be created is vacuous. This comment said the opposite -- "fires too
  # -- declared, not silenced" -- in the same diff that removed it from the list
  # below: the fourth instance in this item of a comment asserting the reverse of
  # its own code.
  expect_failures = [terraform_data.v_lifecycle_orphaned_dependent]
}

run "decommissioning_egress_under_a_UDR_cluster_is_rejected" {
  command = plan
  variables {
    input_file = "tests/data/bad-lifecycle-orphan-aks-on-egress.yaml"
  }
  # THE CONDITIONAL EDGE (DL-6). It exists only while egress is enabled, because
  # that is when locals.tf derives outboundType = userDefinedRouting.
  expect_failures = [
    terraform_data.v_lifecycle_absent_requirement,
    terraform_data.v_lifecycle_orphaned_dependent,
    check.aks_apiserver_subnet_size,
  ]
}

run "decommissioning_under_an_EXPLICITLY_RETAINED_dependent_is_rejected" {
  command = plan
  variables {
    input_file = "tests/data/bad-lifecycle-orphan-retained-aks-only.yaml"
  }
  # ISOLATES THE LIVE-DEPENDENT RULE. Every other level here is being
  # destroyed, so no other edge has a live dependent and only the explicitly
  # retained aks can catch this. A gate keyed on `create` alone sees nothing.
  # ROUND-1 FINDING 3 RESTORED THIS ENTRY. E-2 briefly re-scoped
  # `check.retained_resources_unmanaged` to stated-deployed retains only,
  # which silenced it here and on 13 other committed fixtures -- a net
  # NARROWING of AC-8. The check now fires on the UNION of explicit and
  # deployed retains, so this explicit retain is warned about again.
  expect_failures = [
    terraform_data.v_lifecycle_orphaned_dependent,
    check.retained_resources_unmanaged,
  ]
}

run "decommissioning_under_a_DISABLED_dependent_is_REJECTED" {
  command = plan
  variables {
    input_file = "tests/data/bad-lifecycle-decommission-under-disabled-dependent.yaml"
  }
  # THIS RUN ASSERTED THE OPPOSITE ONE ROUND AGO, AND THE SPEC SAYS IT WAS
  # WRONG. It was written as a POSITIVE control claiming `enabled: false` means
  # "never built", so destroying the requirement orphans nothing.
  # PRD.md:382 (AC-3): "`enabled: false` RETAINS (does not destroy) an existing
  # resource; only `lifecycle.delete: true` removes it". CLAUDE.md repeats it as
  # a hard rule. A disabled level is LIVE, so this config orphans it and must be
  # REJECTED.
  # Recorded rather than quietly flipped, because a positive control pinning a
  # spec violation is worse than no control: it makes restoring the spec look
  # like a regression, and it was written by the same hand that invented the
  # reading it defends.
  expect_failures = [terraform_data.v_lifecycle_orphaned_dependent]
}

run "decommissioning_network_under_a_retained_aks_alone_is_rejected" {
  command = plan
  variables {
    input_file = "tests/data/bad-lifecycle-orphan-aks-on-network.yaml"
  }
  # NOT ISOLATING, and that is now a structural fact rather than an oversight.
  # Under the corrected `!delete` rule a level is live unless it is being
  # destroyed, so `identity` is always either LIVE (catching this via
  # identity->network) or BEING DESTROYED (catching it via aks->identity).
  # There is no reachable config in which `aks -> network` is the only edge
  # that fires, which makes that edge REDUNDANT-but-harmless: kept as defence
  # in depth, and recorded in O-02's row as an equivalent mutant rather than
  # reported as covered.
  # (An earlier version of this comment claimed the fixture DID isolate the
  # edge. That was true only under the `source == "level"` rule the PRD has
  # since overruled.)
  # ROUND-1 FINDING 3 RESTORED THIS ENTRY. E-2 briefly re-scoped
  # `check.retained_resources_unmanaged` to stated-deployed retains only,
  # which silenced it here and on 13 other committed fixtures -- a net
  # NARROWING of AC-8. The check now fires on the UNION of explicit and
  # deployed retains, so this explicit retain is warned about again.
  expect_failures = [
    terraform_data.v_lifecycle_orphaned_dependent,
    check.retained_resources_unmanaged,
  ]
}

# -----------------------------------------------------------------------------
# R-55: ONE ISOLATING RUN PER ORPHAN EDGE.
#
# The orphan runs ABOVE reject the same class of configuration, but most do not
# PIN their own edge. Each of their fixtures ALSO violates the absent-
# requirements gate, and `expect_failures` names `terraform_data.validation` --
# the RESOURCE, not a precondition -- so ANY surviving precondition on it
# satisfies the expectation. Remove an edge from the orphan consumer's view of
# `_lifecycle_requires` and those runs stay green. Measured both before and
# after: ~/.claude-bg/r42_orphan1.log and ~/.claude-bg/r55_green1.log.
#
# WHY EVERY FIXTURE BELOW RETAINS ITS DEPENDENT, as a property of the gates and
# not a preference: the absent gate reads `dependent.create`, the orphan gate
# needs `required.delete`, and create+delete together on the required level is a
# CONFLICT that its own precondition rejects. The only configuration that
# orphans an edge while the absent gate stays silent is therefore one whose
# dependent is RETAINED. That is also why these are NEW runs rather than edits
# to the ones above: two of those are named for a PRESENT dependent, and
# retaining it would have made their own names false.
#
# `aks -> network` deliberately has no run here and can never have one: no
# configuration orphans it alone -- enumerated exhaustively under R-42, and
# re-derived independently by this change's review.
#
# WHAT THE MEASUREMENT SHOWS, STATED NO STRONGER: deleting an edge turns ITS
# OWN run RED. It does NOT establish that no OTHER run would also have gone
# red -- `terraform test` skips every later run in a file once one fails
# (R-26), so the runs after the failure never execute.
# -----------------------------------------------------------------------------

run "decommissioning_network_under_a_retained_identity_alone_is_rejected" {
  command = plan
  variables {
    input_file = "tests/data/bad-lifecycle-orphan-retained-identity-on-network.yaml"
  }
  # PINS identity -> network. Every other level is being destroyed, so identity is
  # the only live dependent and this edge is the only orphan.
  expect_failures = [terraform_data.v_lifecycle_orphaned_dependent]
}

run "decommissioning_network_under_a_retained_bastion_alone_is_rejected" {
  command = plan
  variables {
    input_file = "tests/data/bad-lifecycle-orphan-retained-bastion-on-network.yaml"
  }
  # PINS bastion -> network, the same shape with the retained level moved.
  expect_failures = [terraform_data.v_lifecycle_orphaned_dependent]
}

run "decommissioning_identity_under_a_retained_aks_alone_is_rejected" {
  command = plan
  variables {
    input_file = "tests/data/bad-lifecycle-orphan-retained-aks-on-identity.yaml"
  }
  # PINS aks -> identity (DL-4/DL-5): the cluster outlives the identities it runs
  # on. Every level but identity is RETAINED, so no other edge has a destroyed
  # requirement.
  expect_failures = [terraform_data.v_lifecycle_orphaned_dependent]
}

run "decommissioning_egress_under_a_retained_aks_alone_is_rejected" {
  command = plan
  variables {
    input_file = "tests/data/bad-lifecycle-orphan-retained-aks-on-egress.yaml"
  }
  # PINS aks -> egress, the CONDITIONAL edge (DL-6). It exists here because egress
  # is being destroyed, which is one of the two states that create it.
  expect_failures = [terraform_data.v_lifecycle_orphaned_dependent]
}

run "decommissioning_aks_under_a_retained_access_alone_is_rejected" {
  command = plan
  variables {
    input_file = "tests/data/bad-lifecycle-orphan-retained-access-on-aks.yaml"
  }
  # PINS access -> aks: role assignments outliving the cluster they are scoped to.
  expect_failures = [terraform_data.v_lifecycle_orphaned_dependent]
}

run "a_conflict_on_a_level_nothing_depends_on_is_rejected" {
  command = plan
  variables {
    input_file = "tests/data/bad-lifecycle-conflict-only-bastion.yaml"
  }
  # ISOLATES THE CONFLICT GATE. bastion is a dependent of network and a
  # requirement of nothing, so a conflict on it cannot orphan anything: this is
  # the only fixture in the repo where the conflict gate is the sole precondition
  # that fires. Without it, hardcoding the gate to any single level went
  # undetected by this whole file.
  expect_failures = [terraform_data.v_lifecycle_conflict, check.aks_apiserver_subnet_size]
}

run "a_present_access_cannot_depend_on_a_retained_aks" {
  command = plan
  variables {
    input_file = "tests/data/bad-lifecycle-absent-req-access-on-aks.yaml"
  }
  # SECOND edge for the O-03 present-requires-present gate. It shipped with one
  # fixture (aks -> identity) against the 7-of-8 standard O-02 set for the
  # adjacent orphan gate; this and the next close two more.
  # ROUND-1 FINDING 3 RESTORED THIS ENTRY. E-2 briefly re-scoped
  # `check.retained_resources_unmanaged` to stated-deployed retains only,
  # which silenced it here and on 13 other committed fixtures -- a net
  # NARROWING of AC-8. The check now fires on the UNION of explicit and
  # deployed retains, so this explicit retain is warned about again.
  expect_failures = [
    terraform_data.v_lifecycle_absent_requirement,
    check.retained_resources_unmanaged,
  ]
}

run "a_present_bastion_cannot_depend_on_a_retained_network" {
  command = plan
  variables {
    input_file = "tests/data/bad-lifecycle-absent-req-bastion-on-network.yaml"
  }
  # Everything except bastion and network is retained here, so bastion->network
  # is the only live edge of this gate.
  # ROUND-1 FINDING 3 RESTORED THIS ENTRY. E-2 briefly re-scoped
  # `check.retained_resources_unmanaged` to stated-deployed retains only,
  # which silenced it here and on 13 other committed fixtures -- a net
  # NARROWING of AC-8. The check now fires on the UNION of explicit and
  # deployed retains, so this explicit retain is warned about again.
  expect_failures = [
    terraform_data.v_lifecycle_absent_requirement,
    check.retained_resources_unmanaged,
  ]
}
