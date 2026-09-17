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
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
}

run "bad_podcidr_overlap_fails" {
  # violates: aks.podCidr and aks.serviceCidr must not overlap (B-04)
  command = plan
  variables {
    input_file = "tests/data/bad-podcidr-overlap.yaml"
  }
  # + the same expected /28 advisory as the "clean" runs above — every
  # fixture here derives from valid.yaml, so it inherits that subnet size.
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
}

run "bad_missing_identity_fails" {
  # violates: identity.enabled requires controlPlaneUami/kubeletUami/roleAssignments (B-03)
  command = plan
  variables {
    input_file = "tests/data/bad-missing-identity.yaml"
  }
  # + the same expected /28 advisory as the "clean" runs above — every
  # fixture here derives from valid.yaml, so it inherits that subnet size.
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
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
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
}

run "bad_network_missing_vnetname_fails" {
  # R-22 (Epic-A-I-fixes, fixes B-03): network.enabled's required-keys
  # precondition had ZERO negative-test coverage.
  # violates: network.enabled requires network.vnet.name (B-03).
  command = plan
  variables {
    input_file = "tests/data/bad-network-missing-vnetname.yaml"
  }
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
}

run "bad_egress_missing_firewallname_fails" {
  # R-22 (Epic-A-I-fixes, fixes B-03): egress.enabled's required-keys
  # precondition had ZERO negative-test coverage (every prior fixture left
  # egress.enabled=false, so this precondition never got a chance to fire).
  # violates: egress.enabled requires firewallName (B-03).
  command = plan
  variables {
    input_file = "tests/data/bad-egress-missing-firewallname.yaml"
  }
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
}

run "bad_aks_missing_dnsprefix_fails" {
  # R-22 (Epic-A-I-fixes, fixes B-03): aks.enabled's required-keys
  # precondition had ZERO negative-test coverage.
  # violates: aks.enabled requires dnsPrefix (B-03).
  command = plan
  variables {
    input_file = "tests/data/bad-aks-missing-dnsprefix.yaml"
  }
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
}

run "bad_bastion_missing_sku_fails" {
  # R-22 (Epic-A-I-fixes, fixes B-03): bastion.enabled's required-keys
  # precondition had ZERO negative-test coverage.
  # violates: bastion.enabled requires sku (B-03).
  command = plan
  variables {
    input_file = "tests/data/bad-bastion-missing-sku.yaml"
  }
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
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
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size]
}

run "bad_access_empty_rbac_fails" {
  # R-22 (Epic-A-I-fixes, fixes B-03): access.enabled's required-keys
  # precondition had ZERO negative-test coverage.
  # violates: access.enabled requires a non-empty aksRbacRoleAssignments (B-03).
  command = plan
  variables {
    input_file = "tests/data/bad-access-empty-rbac.yaml"
  }
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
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
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size]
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
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size]
}

run "bad_ca_enabled_without_targetappid_fails" {
  # K-03 (DL-8): enabling CA without the ids it targets would apply the policy
  # to a null app. Same shape as the required-keys guards from R-22.
  command = plan

  variables {
    input_file = "tests/data/bad-ca-missing-appid.yaml"
  }

  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size]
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
# was deleted rather than tested: the precondition whose message is
# "aks.enabled requires network.enabled and identity.enabled" (asserted by
# `bad_aks_without_identity_fails`) already makes
# `aks.enabled` imply `identity.enabled`, so it could not decide any reachable
# case — an equivalent mutant under R-30's three-answer rule, not a gap.
#
# TWO SEPARATE OVER-REFUSAL CONTROLS, which an editing artifact had previously
# run together into one paragraph with two competing definitions:
#   1. BROADLY — every other run in this file and in root_dispatch uses an
#      input whose grant IS correct, so a precondition that refused too much
#      would turn the suite red rather than green.
#   2. SPECIFICALLY for the scope clause — `roleassignment_literal_vnet_scope_is_accepted`
#      below. `modules/identity/main.tf:46` passes any non-"vnet" scope through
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

  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size]
}

run "bad_roleassignment_wrong_scope_fails" {
  command = plan

  variables {
    input_file = "tests/data/bad-roleassignment-wrong-scope.yaml"
  }

  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size]
}

run "bad_roleassignment_wrong_assignee_fails" {
  command = plan

  variables {
    input_file = "tests/data/bad-roleassignment-wrong-assignee.yaml"
  }

  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size]
}

run "bad_ca_enabled_without_group_fails" {
  # K-03 (review finding 5): R-22's precedent is one negative fixture per
  # required key. Only targetAppId was covered — dropping the group clause left
  # the suite green. Single-field deletion from ca-enabled.yaml.
  command = plan

  variables {
    input_file = "tests/data/bad-ca-missing-group.yaml"
  }

  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size]
}

run "bad_ca_enabled_without_policyname_fails" {
  # K-03 (review finding 5): the third required key, same reasoning.
  command = plan

  variables {
    input_file = "tests/data/bad-ca-missing-policyname.yaml"
  }

  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size]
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

  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size]
}

run "bad_dnsresolver_missing_inboundendpointname_fails" {
  # R-22 (Epic-A-I-fixes, fixes B-03): dnsResolver.enabled's required-keys
  # precondition had ZERO negative-test coverage (distinct from R-04's
  # dnsResolver.inboundSubnet CROSS-REFERENCE test — this is the separate
  # "are the required keys present at all" precondition, B-03 not B-06).
  # violates: dnsResolver.enabled requires inboundEndpointName (B-03).
  command = plan
  variables {
    input_file = "tests/data/bad-dnsresolver-missing-inboundendpointname.yaml"
  }
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
}

run "bad_reserved_renamed_fails" {
  # violates: reserved subnet name AzureBastionSubnet must appear verbatim (B-05, DL-1)
  command = plan
  variables {
    input_file = "tests/data/bad-reserved-renamed.yaml"
  }
  # + the same expected /28 advisory as the "clean" runs above — every
  # fixture here derives from valid.yaml, so it inherits that subnet size.
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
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
  # violates: egress.enabled requires a subnet named exactly "AzureFirewallSubnet"
  # in network.subnets (B-05, DL-1).
  command = plan
  variables {
    input_file = "tests/data/bad-firewallsubnet-renamed.yaml"
  }
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
}

run "bad_backend_pg_fails" {
  # violates: backend.type must be azurerm or local (B-08, DL-T2)
  command = plan
  variables {
    input_file = "tests/data/bad-backend-pg.yaml"
  }
  # + the same expected /28 advisory as the "clean" runs above — every
  # fixture here derives from valid.yaml, so it inherits that subnet size.
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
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
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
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
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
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
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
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
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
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
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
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
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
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
  expect_failures = [terraform_data.validation, check.aks_oms_agent_requires_workspace]
}

run "bad_dnsresolver_subnet_missing_fails" {
  # R-04 (Epic-A-I-fixes, fixes B-06): the dnsResolver.inboundSubnet
  # cross-reference precondition had ZERO negative-test coverage (it can
  # only fire when dnsResolver.enabled = true, which every prior fixture
  # left false).
  # violates: dnsResolver.enabled requires dnsResolver.inboundSubnet to
  # reference an existing network.subnets entry (B-06, DL-9).
  command = plan
  variables {
    input_file = "tests/data/bad-dnsresolver-subnet-missing.yaml"
  }
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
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
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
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
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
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
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
}

run "bad_outboundtype_fails" {
  # violates: outboundType=userDefinedRouting requires egress.enabled (B-06, DL-6)
  command = plan
  variables {
    input_file = "tests/data/bad-outboundtype.yaml"
  }
  # + the same expected /28 advisory as the "clean" runs above — every
  # fixture here derives from valid.yaml, so it inherits that subnet size.
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
}

run "bad_cross_level_fails" {
  # violates: aks.enabled requires network.enabled + identity.enabled (B-06, DL-4/DL-5)
  command = plan
  variables {
    input_file = "tests/data/bad-cross-level.yaml"
  }
  # + the same expected /28 advisory as the "clean" runs above — every
  # fixture here derives from valid.yaml, so it inherits that subnet size.
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
}

run "bad_access_without_aks_fails" {
  # R-24 (Epic-A-I-fixes, fixes B-06): access.enabled => aks.enabled had ZERO
  # negative-fixture coverage — bad-cross-level.yaml (above) only exercises
  # the network.enabled-driven guards, never this one in isolation.
  # Isolated from valid.yaml by flipping ONLY aks.enabled to false — network/
  # identity/bastion/egress all stay at their valid.yaml defaults, so no
  # other B-06 guard can fire.
  # violates: access.enabled requires aks.enabled (B-06).
  command = plan
  variables {
    input_file = "tests/data/bad-access-without-aks.yaml"
  }
  # aks.enabled = false here, so check.aks_apiserver_subnet_size's own guard
  # (!aks.enabled || ...) is trivially satisfied — no advisory to expect.
  expect_failures = [terraform_data.validation]
}

run "bad_egress_without_network_fails" {
  # R-24 (Epic-A-I-fixes, fixes B-06): egress.enabled => network.enabled had
  # ZERO negative-fixture coverage. Isolating it needs more than just
  # network.enabled = false: valid.yaml's other defaults (identity/aks/bastion
  # all enabled) would each independently trip their OWN "=> network.enabled"
  # guards the moment network.enabled = false, contaminating the isolation.
  # Built from all-levels-disabled.yaml (every level already off) with ONLY
  # egress.enabled flipped to true, so egress's guard fires alone.
  # violates: egress.enabled requires network.enabled (B-06).
  command = plan
  variables {
    input_file = "tests/data/bad-egress-without-network.yaml"
  }
  # aks.enabled = false here too, same reasoning as the run above.
  expect_failures = [terraform_data.validation]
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
  # violates: identity.enabled requires network.enabled (B-06, DL-4).
  command = plan
  variables {
    input_file = "tests/data/bad-identity-without-network.yaml"
  }
  # aks.enabled = false here, so check.aks_apiserver_subnet_size's own guard
  # is trivially satisfied — no advisory to expect.
  expect_failures = [terraform_data.validation]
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
  # violates: aks.enabled requires network.enabled and identity.enabled (B-06, DL-4/DL-5).
  command = plan
  variables {
    input_file = "tests/data/bad-aks-without-identity.yaml"
  }
  # aks.enabled stays true here with the unchanged /28 apiServerSubnet, so
  # this DOES still need the advisory, same as the rest of the suite.
  expect_failures = [terraform_data.validation, check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
}

run "bad_bastion_without_network_fails" {
  # R-25 (Epic-A-I-fixes, fixes B-06): bastion.enabled => network.enabled was
  # individually UNVERIFIED for the same reason as the two runs above.
  # Isolated from valid.yaml: aks.enabled/identity.enabled/access.enabled all
  # forced off (access off because aks off would otherwise trip access=>aks)
  # — bastion.enabled stays the only enabled level left standing against
  # network.enabled = false.
  # violates: bastion.enabled requires network.enabled (B-06).
  command = plan
  variables {
    input_file = "tests/data/bad-bastion-without-network.yaml"
  }
  # aks.enabled = false here too, same reasoning as the identity run above.
  expect_failures = [terraform_data.validation]
}

run "bad_lifecycle_conflict_plans_clean_for_now" {
  # KNOWN GAP, documented — NOT a bug: create:true+delete:true is not yet
  # rejected because lifecycle resolution is Epic O's job (O-02), not built
  # yet. This run pins TODAY's actual behavior on purpose: once O-02 lands,
  # this run should start failing, which is the signal to add
  # `expect_failures = [terraform_data.validation]` here.
  command = plan
  variables {
    input_file = "tests/data/bad-lifecycle-conflict.yaml"
  }
  # + the I-09 oms_agent-without-workspace advisory (this fixture predates
  # the logAnalyticsWorkspaceId field and was never retrofitted).
  expect_failures = [check.aks_apiserver_subnet_size, check.aks_oms_agent_requires_workspace]
}
