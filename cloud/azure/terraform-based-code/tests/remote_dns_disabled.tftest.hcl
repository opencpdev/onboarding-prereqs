# =============================================================================
# tests/remote_dns_disabled.tftest.hcl — L-05's proof: "resources only when
# enabled" (Tracker L-05, Epic L).
#
# THIS RUN LIVES IN ITS OWN FILE, and that is the whole point of the file. It
# follows the same PRECEDENT as tests/remote_dns_root.tftest.hcl — a root run
# that needs a file to itself — but for a DIFFERENT per-file-isolation reason,
# and conflating the two was a false citation review had to catch: that file
# exists because `override_resource` only supplies values for resources being
# CREATED, so after an earlier apply run in the same file its overrides go inert.
# This file exists because `terraform test` SKIPS every run after the first
# failure in a file. Both are per-file effects; neither is the other, and
# skip-after-failure is not a consequence of the shared-per-file state. L-05's first attempt put this run at
# the END of tests/root_dispatch.tftest.hcl, where it passed in isolation and
# was therefore recorded as proof — but under an actual broken guard the earlier
# runs in that file fail first and this one is reported `skip`. Measured: with
# `count = 1` the full suite gave 62 passed / 4 failed / 58 skipped, and BOTH
# remote_dns disabled-side runs were among the skipped. The proof existed only
# when a human extracted it. Review caught that; do not move this run back.
#
# The guard under test is `count` on the module CALL in root main.tf, so this is
# a ROOT property. tests/remote_dns.tftest.hcl cannot prove it: every run there
# feeds inputs straight to `module { source = "./modules/remote_dns" }`, so the
# module is instantiated by construction and no run in it can fail because the
# guard is broken.
#
# Fixture: tests/data/valid.yaml, chosen rather than authored. It already has
# `dnsResolver.enabled: false` with `name`/`inboundEndpointName`/`inboundSubnet`
# fully populated and `network.enabled: true` — which is what this proof needs,
# because a broken guard must instantiate the module CLEANLY here. An earlier
# attempt at L-05 added a new fixture for this and it was redundant: EVERY
# fixture that switches the level off populates those fields EXCEPT
# `minimal.yaml`. Stated that way on purpose — the first version of this sentence
# quoted counts ("49 ... 48 of them"), and deleting that redundant fixture in the
# same commit decremented both, so the figures were false on the tree that
# shipped them. Derive, do not restate:
#   yq '.dnsResolver.enabled' tests/data/*.yaml | sort | uniq -c
# =============================================================================

mock_provider "azurerm" {}
mock_provider "azuread" {}

run "disabled_dns_resolver_creates_no_resources" {
  # Asserted as the Acceptance words it: no RESOURCES, not merely no outputs.
  # modules/remote_dns holds both of PRD §8.7's resources unconditionally, so
  # zero module instances is exactly zero resources.
  #
  # Why the count and not the outputs. Measured, with the guard mutated to
  # `count = 1`:
  #   `output.resolver_id == null` -> "Unknown condition value" — an ERROR, not
  #      a firing assertion, because once the module exists its outputs are
  #      COMPUTED and unknown at plan.
  #   `length(module.remote_dns) == 0` -> "Test assertion failed" — a real
  #      assertion. `length()` is plan-knowable for a count-gated module in
  #      either state, so this needs no override and no apply.
  # That distinction is the item: before L-05 a broken guard was caught only by
  # crashes, and R-30's Trap 1 says a plan that aborts proves nothing.
  command = plan

  variables {
    input_file = "tests/data/valid.yaml"
  }

  # NON-VACUITY FIRST: without this, `== 0` would also pass against a config
  # that dispatched nothing at all.
  assert {
    condition     = length(module.network) == 1
    error_message = "valid.yaml must still dispatch the network level, or the assertion below passes vacuously against an all-levels-off config"
  }

  assert {
    condition     = length(module.remote_dns) == 0
    error_message = "dnsResolver.enabled=false must create NO remote_dns resources — valid.yaml populates every other dnsResolver field, so a guard that reads the wrong key, or ignores the key entirely, instantiates the module cleanly and only this count assertion can see it"
  }

  expect_failures = [check.aks_apiserver_subnet_size]
}
