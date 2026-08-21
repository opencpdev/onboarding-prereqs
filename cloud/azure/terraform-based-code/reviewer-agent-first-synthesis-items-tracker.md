# reviewer-agent-first-synthesis-items-tracker.md — Epic-A-I-fixes (retrospective audit remediation)

This tracker holds every item the retrospective adversarial audit (2026-08-19) of
Epics A through I-02 surfaced, with an explicit disposition for each — nothing
from that audit is left unaddressed or silently dropped. Origin: a `Workflow`
orchestration ran the `adversarial-reviewer` subagent against each epic, then had
3 independent skeptics vote on every flagged finding. Full report: `synthesis.md`
(gitignored, local-only, corrected version — the workflow's own synthesis text
had an inflated count due to an orchestration bug; `synthesis.md` explains it).

**21 items total: 10 requiring action (Backlog), 11 already closed** (already
remediated same-commit, explicitly deferred to a later epic, or a content-free
reviewer placeholder with nothing to fix).

**Gate:** `Epic-A-I-fixes` must be fully Done (all 10 action rows Done) before
resuming Epic I at I-03. See `CLAUDE.md`'s "Backlog: Epic-A-I-fixes" section for
current status.

**Convention:** same as `Tracker.md` — atomic items, TDD-first, `terraform test`
with `mock_provider`, adversarial-reviewer sign-off, one git commit per item.
Work this backlog with `/next-backlog-v1-items`, not `/next`.

## EPIC Epic-A-I-fixes — Retrospective audit remediation

### Action items

| ID | Task | Deps | Acceptance | Est | Status |
|---|---|---|---|---|---|
| R-01 | Fix G-03: `azurerm_role_assignment` ignores `identity.roleAssignments[]` (hardcodes one Network Contributor assignment) and lacks `principal_type="ServicePrincipal"` / `skip_service_principal_aad_check=true` | G-03 | Role assignment(s) driven by `identity.roleAssignments[]`; `principal_type`/`skip_service_principal_aad_check` set; existing `identity.tftest.hcl` + new positive/negative coverage green | 2 | Backlog |
| R-02 | Fix B-08: no negative test for `sshPublicKeyPath` readability; every fixture hardcodes a real `~/.ssh/id_ed25519.pub` path instead of committed mock data | B-08 | Negative fixture for unreadable/missing key added; all existing fixtures reference a committed dummy key under `tests/data/`, not a real home-directory path | 2 | Backlog |
| R-03 | Fix B-04: 5 of 7 CIDR validation rules (vnet-containment, dnsServiceIp-in-range, pod/vnet overlap, service/vnet overlap, parse-failure) have no negative fixture | B-04 | One `bad-*.yaml` fixture + test run per uncovered violation type; mutation-test proof (disable the guard, confirm red) | 3 | Backlog |
| R-04 | Fix B-06: cross-reference existence checks (nodeSubnet/apiServerSubnet/dnsResolver.inboundSubnet) have no negative test | B-06 | Fixture(s) with a dangling subnet reference; test asserts failure; mutation-test proof | 2 | Backlog |
| R-05 | Fix B-02: `outbound_type` (UDR vs loadBalancer) has zero test coverage | B-02 | Test asserts `outbound_type` resolves correctly for both egress-enabled and egress-disabled cases | 1 | Backlog |
| R-06 | Close out B-10: re-verify "each negative asserts its failure" is now met once R-02..R-05 land; document the test-after-implementation lesson (no code change expected) | B-10, R-02, R-03, R-04, R-05 | Full `validation.tftest.hcl` suite covers every implemented rule; memory entry records the TDD-ordering lesson | 1 | Backlog |
| R-07 | Fix E-01/E-02: root-level dispatch (`count = enabled ? 1 : 0`) untested for 6 of 7 modules; no fixture disables network/identity/aks; "disabled ⇒ zero resources" proven only for egress | E-01, E-02 | Root-level test(s) proving enabled AND disabled paths for network/identity/aks (mirroring the existing egress dispatch test); documented note that bastion/access/remote_dns stay unfalsifiable until they gain real resources (J/K/L) | 3 | Backlog |
| R-08 | Docs refresh: `providers.tf` comment overstates live preflight wiring (no `preflight` task exists yet); README Status section stale ("scaffolding only"); README Quickstart missing `task backend:bootstrap` | A-02, A-05, C-05 | `providers.tf` comment reflects actual current wiring state; README Status reflects real build progress; Quickstart includes `task backend:bootstrap` | 1 | Backlog |
| R-09 | Optional: strengthen `tests/test_report.sh` into a true golden-file diff against a separately committed expected-output fixture (currently re-derives expected values from the same input, not a literal golden-file compare) | D-04 | A committed expected-output fixture exists; test does a literal diff against it | 1 | Backlog |
| R-10 | Optional: add a root-level apply-mode test with egress enabled asserting `firewall_subnet_id`/`associate_subnet_ids` resolve to correct real subnet IDs (currently only mitigated by a `validation.tf` precondition, no direct test) | H-06 | Root-level test proves egress-enabled wiring end-to-end | 2 | Backlog |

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
