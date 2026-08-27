# reviewer-agent-first-synthesis-items-tracker.md — Epic-A-I-fixes (retrospective audit remediation)

This tracker holds every item the retrospective adversarial audit (2026-08-19) of
Epics A through I-02 surfaced, with an explicit disposition for each — nothing
from that audit is left unaddressed or silently dropped. Origin: a `Workflow`
orchestration ran the `adversarial-reviewer` subagent against each epic, then had
3 independent skeptics vote on every flagged finding. Full report: `synthesis.md`
(gitignored, local-only, corrected version — the workflow's own synthesis text
had an inflated count due to an orchestration bug; `synthesis.md` explains it).

**25 items total: 14 requiring action, 11 already closed** (already
remediated same-commit, explicitly deferred to a later epic, or a content-free
reviewer placeholder with nothing to fix). The original retrospective audit
surfaced 10 action items (R-01..R-10); R-06's own re-verification work then
surfaced 4 MORE genuine gaps (R-22..R-25, added 2026-08-26) that the original
audit's mutation testing had not caught — see R-06's row for how.

**Gate:** `Epic-A-I-fixes` must be fully Done (all 14 action rows Done) before
resuming Epic I at I-03. See `CLAUDE.md`'s "Backlog: Epic-A-I-fixes" section for
current status.

**Convention:** same as `Tracker.md` — atomic items, TDD-first, `terraform test`
with `mock_provider`, adversarial-reviewer sign-off, one git commit per item.
Work this backlog with `/next-backlog-v1-items`, not `/next`.

## EPIC Epic-A-I-fixes — Retrospective audit remediation

### Action items

| ID | Task | Deps | Acceptance | Est | Status |
|---|---|---|---|---|---|
| R-01 | Fix G-03: `azurerm_role_assignment` ignores `identity.roleAssignments[]` (hardcodes one Network Contributor assignment) and lacks `principal_type="ServicePrincipal"` / `skip_service_principal_aad_check=true` | G-03 | Role assignment(s) driven by `identity.roleAssignments[]`; `principal_type`/`skip_service_principal_aad_check` set; existing `identity.tftest.hcl` + new positive/negative coverage green | 2 | Done |
| R-02 | Fix B-08: no negative test for `sshPublicKeyPath` readability; every fixture hardcodes a real `~/.ssh/id_ed25519.pub` path instead of committed mock data | B-08 | Negative fixture for unreadable/missing key added; all existing fixtures reference a committed dummy key under `tests/data/`, not a real home-directory path | 2 | Done |
| R-03 | Fix B-04: 5 of 7 CIDR validation rules (vnet-containment, dnsServiceIp-in-range, pod/vnet overlap, service/vnet overlap, parse-failure) have no negative fixture | B-04 | One `bad-*.yaml` fixture + test run per uncovered violation type; mutation-test proof (disable the guard, confirm red) | 3 | Done |
| R-04 | Fix B-06: cross-reference existence checks (nodeSubnet/apiServerSubnet/dnsResolver.inboundSubnet) have no negative test | B-06 | Fixture(s) with a dangling subnet reference; test asserts failure; mutation-test proof | 2 | Done |
| R-05 | Fix B-02: `outbound_type` (UDR vs loadBalancer) has zero test coverage | B-02 | Test asserts `outbound_type` resolves correctly for both egress-enabled and egress-disabled cases | 1 | Done |
| R-06 | Close out B-10: re-verify "each negative asserts its failure" is now met once R-02..R-05 land; document the test-after-implementation lesson (no code change expected) | B-10, R-02, R-03, R-04, R-05 | Full `validation.tftest.hcl` suite covers every implemented rule; memory entry records the TDD-ordering lesson | 1 | Done |
| R-07 | Fix E-01/E-02: root-level dispatch (`count = enabled ? 1 : 0`) untested for 6 of 7 modules; no fixture disables network/identity/aks; "disabled ⇒ zero resources" proven only for egress | E-01, E-02 | Root-level test(s) proving enabled AND disabled paths for network/identity/aks (mirroring the existing egress dispatch test); documented note that bastion/access/remote_dns stay unfalsifiable until they gain real resources (J/K/L) | 3 | Done — **note: the "bastion/access/remote_dns unfalsifiable" premise was wrong**, caught by adversarial review; those modules' MOCK string outputs ARE genuinely gated by `count`, so all 7 modules ended up covered, not just 3 |
| R-08 | Docs refresh: `providers.tf` comment overstates live preflight wiring (no `preflight` task exists yet); README Status section stale ("scaffolding only"); README Quickstart missing `task backend:bootstrap` | A-02, A-05, C-05 | `providers.tf` comment reflects actual current wiring state; README Status reflects real build progress; Quickstart includes `task backend:bootstrap` | 1 | Backlog |
| R-09 | Optional: strengthen `tests/test_report.sh` into a true golden-file diff against a separately committed expected-output fixture (currently re-derives expected values from the same input, not a literal golden-file compare) | D-04 | A committed expected-output fixture exists; test does a literal diff against it | 1 | Backlog |
| R-10 | Optional: add a root-level apply-mode test with egress enabled asserting `firewall_subnet_id`/`associate_subnet_ids` resolve to correct real subnet IDs (currently only mitigated by a `validation.tf` precondition, no direct test) | H-06 | Root-level test proves egress-enabled wiring end-to-end | 2 | Backlog |
| R-22 | Fix B-03: 7 "required keys per enabled level" preconditions (config.*, network, egress, aks, bastion, access, dnsResolver) have ZERO negative-fixture coverage — confirmed via bulk mutation test (all 7 stubbed simultaneously, full suite stayed green) | B-03, R-06 | One `bad-*.yaml` fixture + test run per level (7 total), each removing exactly one already-required key from that level's block while it's enabled; mutation-test proof per fixture | 4 | Backlog |
| R-23 | Fix B-05: the `AzureFirewallSubnet` reserved-name precondition (companion to the already-tested `AzureBastionSubnet` one) has ZERO negative-fixture coverage — no fixture renames/removes it | B-05, R-06 | `bad-*.yaml` fixture renaming `AzureFirewallSubnet` while `egress.enabled = true`; test asserts failure; mutation-test proof | 1 | Backlog |
| R-24 | Fix B-06: 2 cross-level enablement preconditions genuinely have ZERO negative-fixture coverage (`access.enabled⇒aks.enabled`, `egress.enabled⇒network.enabled`) — confirmed via bulk mutation test. A 3rd, `aks.useUserAssignedIdentity⇒identity.enabled`, is not a coverage gap at all: it is **logically subsumed** by `aks.enabled⇒(network.enabled&&identity.enabled)` for every possible input (whenever `identity.enabled=false` and `aks.enabled=true`, the broader rule's `network.enabled&&identity.enabled` clause is false regardless of `network.enabled`, so the broader rule always fires too — there is no reachable state where the narrower rule fires alone) | B-06, R-06 | For the 2 genuine gaps, one cleanly-isolated `bad-*.yaml` fixture + test run each: (1) isolate access⇒aks — `access.enabled=true, aks.enabled=false`, everything else unchanged from `valid.yaml` (network/identity/bastion/egress all stay at their `valid.yaml` defaults since none of them are touched, so no other guard can fire). (2) isolate egress⇒network — **not just `egress.enabled=true` with `network.enabled=false`** — `valid.yaml`'s defaults (`identity.enabled=true`, `aks.enabled=true`, `bastion.enabled=true`) would ALL also independently violate their own `⇒network.enabled` rules the moment `network.enabled=false`, contaminating the isolation with 3 unrelated failures; the full, correctly-isolated spec is `egress.enabled=true, network.enabled=false, identity.enabled=false, aks.enabled=false, access.enabled=false, bastion.enabled=false` (the last two both false because `aks.enabled=false` would otherwise trip `access⇒aks` too). Mutation-test proof per fixture. For `useUserAssignedIdentity`: no isolated fixture is possible or required — instead, add a code comment on the precondition (validation.tf:211-214) documenting the subsumption, so a future reader doesn't waste time trying to isolate it, and note this in Tracker.md/PRD as a candidate for removal or explicit "defense in depth, not independently testable" documentation | 2 | Backlog |
| R-25 | Fix B-06: 3 preconditions are each individually UNVERIFIED because `bad-cross-level.yaml` trips all 3 simultaneously (it only disables `network.enabled` while leaving `aks.enabled`, `identity.enabled`, and `bastion.enabled` all true) — disabling any ONE of the 3 alone still leaves that fixture passing via the other two, masking a real regression in whichever one was actually broken: `identity.enabled⇒network.enabled`, `aks.enabled⇒(network.enabled&&identity.enabled)`, and `bastion.enabled⇒network.enabled` | B-06, R-06 | Three new cleanly-isolated fixtures. **Important:** `valid.yaml` also has `access.enabled: true`, and `access.enabled⇒aks.enabled` is a separate, still-live precondition — any fixture below that sets `aks.enabled=false` MUST also set `access.enabled=false`, or it will trip that unrelated guard too and stop being isolated. (1) isolate identity⇒network — `identity.enabled=true, network.enabled=false, aks.enabled=false, bastion.enabled=false, access.enabled=false`; (2) isolate aks⇒network+identity — `aks.enabled=true, network.enabled=true, identity.enabled=false, aks.useUserAssignedIdentity=false, bastion.enabled=false` (network is deliberately left ON here so identity's own guard, which only fires when identity.enabled=true, stays satisfied; the aks rule fires purely because identity.enabled=false; access.enabled can stay true since aks.enabled=true here); (3) isolate bastion⇒network — `bastion.enabled=true, network.enabled=false, aks.enabled=false, identity.enabled=false, access.enabled=false`. Fixtures (1) and (3) disable `aks`, so — unlike every other fixture in this suite — they do NOT inherit the `check.aks_apiserver_subnet_size` advisory in `expect_failures` (that check's own guard is `!aks.enabled \|\| ...`, trivially satisfied when aks is off); fixture (2) keeps `aks.enabled=true` with the unchanged `/28` apiServerSubnet, so it DOES still need that advisory in `expect_failures`, same as the rest of the suite. Mutation-test proof each of the 3 guards is now individually load-bearing (disable it alone, confirm only its own fixture goes red) | 3 | Backlog |

### Already closed (no action needed — tracked here so nothing from the audit is unaccounted for)

| ID | Task | Deps | Disposition | Status |
|---|---|---|---|---|
| R-11 | D-01 process note: `naming.tf` was implemented before its native test was committed (test-after) | D-01 | N/A — already remediated (test exists and passes); Tracker item-splitting made this a documented, accepted sequencing; no code change | Done |
| R-12 | D-03 process note: same test-after ordering as D-01 (`report.sh` before its golden-file test) | D-03 | N/A — same as R-11 | Done |
| R-13 | F-01 process note: `azurerm_resource_group` implemented before its test, self-remediated in the same commit with a genuine `mock_provider` test | F-01 | N/A — already remediated same-commit | Done |
| R-14 | H-01 process note: the H-01 commit was a re-verification of an already-wired count guard (from E-01), not new test-first work | H-01 | N/A — no defect, just a note for commit-message clarity going forward | Done |
| R-15 | B-11 note: `cue vet`'s rejection of a malformed fixture was verified manually only; no committed script/task exercises it yet | B-11 | N/A — wiring `cue vet` into a lint task is explicitly Epic M's job (M-12); revisit there, not here | Done |
| R-16 | D-05 note: OPA policy pack isn't wired into a Taskfile `policy` task yet | D-05 | N/A — explicitly out of scope for D-05, M-12's job; revisit there | Done |
| R-17 | G-01 reviewer placeholder: no issue found | G-01 | N/A — reviewer verdict was PASS with a content-free placeholder finding ("nothing wrong found"); no action | Done |
| R-18 | G-02 reviewer placeholder: no issue found | G-02 | N/A — same as R-17 | Done |
| R-19 | G-04 reviewer placeholder: no issue found | G-04 | N/A — same as R-17 | Done |
| R-20 | G-05 reviewer placeholder: no issue found | G-05 | N/A — same as R-17 | Done |
| R-21 | I-01 reviewer placeholder: no issue found | I-01 | N/A — same as R-17 | Done |
