#!/usr/bin/env bash
# =============================================================================
# tests/test_o03_retain.sh — O-03: `task retain` / scripts/retain.sh.
#
# WHY A SHELL SUITE AND NOT A .tftest.hcl. `terraform test` cannot exercise a
# script that shells out to `terraform state rm`; the thing under test is the
# script's CONTROL FLOW -- which levels it selects, what it refuses, and whether
# a re-run is safe.
#
# EVERY CASE RUNS AGAINST A STUB `terraform` ON PATH, never the real binary and
# never the real state. The stub is what lets a state-mutating command be tested
# at all: it records the arguments it was called with, so the assertions are
# about what retain.sh DECIDED, not about what Terraform then did.
#
# THE ORACLE IS THE ARGUMENT LOG, not the exit code alone. A script that exits 0
# having selected the WRONG level passes an rc-only check, which is the failure
# mode these cases exist to catch.
#
# CASES: 1-16
#
# COUNTS, DERIVED: 16 numbered cases, 28 assertions. They differ because
# several cases carry sub-assertions (3b, 4b, 5b, 7b/7c/7d, 12b, 13b, 14b,
# 14c/14d/14e) that are counted but not separately numbered.
# THIS HEADER HAS NOW BEEN WRONG TWICE UNDER A "DERIVED" HEADING: it said
# "9 numbered cases, 12 assertions" while the suite printed 17, and then
# "14 numbered cases, 23 assertions" while it printed 24. Writing the word
# DERIVED is not deriving. Both commands, run in THIS directory:
#   grep -oE '^# CASE [0-9]+' tests/test_o03_retain.sh | sort -u | wc -l
#   bash tests/test_o03_retain.sh | grep -cE '^(PASS|FAIL)'
# =============================================================================
set -uo pipefail

PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "PASS: $1"; }
bad()  { FAIL=$((FAIL+1)); echo "FAIL: $1"; }
check(){ if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got [$2], want [$3])"; diag; fi; }

# SELF-DIAGNOSING ON FAILURE, because a one-off was observed and NOT explained.
# In the first O-03 gate run CASE 1 failed with `got []` (the stub's log empty)
# while CASE 6 -- same mechanism, two levels -- passed in the same run. That
# rules out the stub, jq and PATH, since any of those would have failed CASE 6
# too. Five standalone re-runs and a second full gate run were all 11/11, so it
# is not reproducible on demand. Rather than re-run until green and call it
# fixed, this dumps the state the next failure happens in, so the recurrence
# carries its own evidence instead of needing another round of guessing.
diag() {
  echo "  --- diagnostics ---"
  echo "  PATH[0]      : ${PATH%%:*}"
  echo "  which terraform: $(command -v terraform 2>&1)"
  echo "  jq           : $(command -v jq 2>&1)"
  echo "  RM_LOG       : $RM_LOG ($(wc -c < "$RM_LOG" 2>/dev/null || echo missing) bytes)"
  echo "  retain output: $(printf '%s' "${OUT:-<unset>}" | tr '\n' '|' | cut -c1-300)"
  echo "  -------------------"
}

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/o03retain.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# ---- the stub ---------------------------------------------------------------
# $STATE_LIST  : what `terraform state list` prints
# $RESOLVED    : what `terraform output -json lifecycle_resolved` prints
# $RM_LOG      : every `state rm` address, one per line
mkstub() {
  mkdir -p "$WORK/bin"
  cat > "$WORK/bin/terraform" <<'STUB'
#!/usr/bin/env bash
# Every invocation is logged, so "the stub never ran" is distinguishable from
# "retain.sh selected nothing" -- the two produce an identical empty RM_LOG,
# which is the only mechanism anyone found that matches the CASE 1 anomaly.
echo "$*" >> "${CALL_LOG:-/dev/null}"
case "$1" in
  console)
      # retain.sh now derives intents from CONFIG via `terraform console`,
      # not from `terraform output` (which returns the LAST-APPLIED value and
      # so selected nothing exactly when retain was needed).
      printf '%s\n' "$RESOLVED" ;;
  state)
      case "${2:-}" in
        list) if [ "${STATE_FAIL:-0}" = "1" ]; then printf '%s\n' "${STATE_ERRTEXT:-}" >&2; exit 1; fi
              printf '%s\n' $STATE_LIST ;;
        rm)   echo "$3" >> "$RM_LOG" ;;
      esac ;;
  # ANY OTHER SUBCOMMAND IS A TEST FAILURE, not a silent success. The previous
  # `*) exit 0` swallowed everything retain.sh might accidentally invoke -- and
  # it swallowed exactly that: an unescaped backtick made the script run a real
  # `terraform plan`, and no case could see it because the stub said "fine".
  # A stub that succeeds on the unexpected cannot detect the unexpected.
  *)  echo "UNEXPECTED: $*" >> "${CALL_LOG:-/dev/null}"
      echo "stub: retain.sh invoked an unexpected subcommand: $*" >&2
      exit 97 ;;
esac
STUB
  chmod +x "$WORK/bin/terraform"
}
mkstub
export PATH="$WORK/bin:$PATH"
export RM_LOG="$WORK/rm.log"

# VERBATIM `terraform console` OUTPUT: a JSON STRING LITERAL -- the JSON
# escaped and wrapped in double quotes -- not bare JSON. That wrapper is the
# layer retain.sh must unwrap, and for one round these fixtures had it
# hand-trimmed off, so the unwrap code was exercised by ZERO cases while the
# header claimed they were verbatim. Fourth round of the same R-30 defect:
# a fixture that is not distinct on the axis under test.
#
# ROUND-4 SHAPE CHANGE. The payload is now
# `{"resolved": <the intent map>, "requires": <the dependency graph>}`, because
# retain.sh no longer carries its own edge list -- it walks the same
# `local._lifecycle_requires` validation.tf walks. `mk` assembles the two halves
# so each fixture below stays readable as the intent map it is about.
#
# `mk` does three things, each of which was a measured defect:
#   1. MERGES onto a full SEVEN-level baseline. `local.lifecycle_resolved` always
#      carries all 7 levels, so a 2- or 3-key fixture is a shape real
#      `terraform console` never emits. It mattered: retain.sh reads an absent
#      level as `false` (mirroring validation.tf's `try(..., false)`), so the
#      partial fixtures started tripping the absent-requirements gate on levels
#      they simply had not mentioned.
#   2. EMITS A JSON STRING LITERAL, which is what `terraform console` actually
#      prints. The stub used to echo BARE JSON, so `jq fromjson` -- the unwrap
#      retain.sh exists to do -- was exercised by ZERO cases while this header
#      claimed the fixtures were verbatim. That is the SECOND time this exact
#      claim has been false in this file; the bare-JSON fallback now has its own
#      case (CASE 16) instead of being the accidental default.
#   3. Defaults `requires` to the graph WITHOUT the conditional DL-6 edge.
mk() {
  _flat="$(jq -cn --argjson b "$BASE7" --argjson o "$1" '$b + $o')"
  jq -n --arg s "$(printf '{"resolved":%s,"requires":%s}' "$_flat" "${2:-$REQ_BASE}")" '$s'
}

# All seven levels PRESENT. Each fixture overrides only the levels it is about.
_P='{"create":true,"delete":false,"intent":"present","source":"enabled"}'
BASE7="$(jq -cn --argjson p "$_P" '{network:$p,identity:$p,egress:$p,aks:$p,bastion:$p,access:$p,remote_dns:$p}')"

# The dependency graph as `validation.tf` builds it when egress is NOT in play
# (retained or absent): the `aks -> egress` edge is CONDITIONAL on egress being
# created or destroyed, so it is absent here.
REQ_BASE='{"identity":["network"],"aks":["network","identity"],"access":["aks"],"bastion":["network"],"egress":["network"],"remote_dns":["network"]}'
# ...and WITH the conditional DL-6 edge present. This is the graph the hardcoded
# 7-edge list could never produce, which is how a retained egress under a live
# cluster got forgotten from state on a config `terraform plan` rejects.
REQ_EGRESS='{"identity":["network"],"aks":["network","identity","egress"],"access":["aks"],"bastion":["network"],"egress":["network"],"remote_dns":["network"]}'

R_RETAIN_BASTION="$(mk "{\"aks\":{\"create\":true,\"delete\":false,\"intent\":\"present\",\"source\":\"enabled\"},\"bastion\":{\"create\":false,\"delete\":false,\"intent\":\"retain\",\"source\":\"level\"},\"network\":{\"create\":true,\"delete\":false,\"intent\":\"present\",\"source\":\"enabled\"}}")"
R_NONE="$(mk "{\"aks\":{\"create\":true,\"delete\":false,\"intent\":\"present\",\"source\":\"enabled\"},\"network\":{\"create\":true,\"delete\":false,\"intent\":\"present\",\"source\":\"enabled\"}}")"
R_TWO="$(mk "{\"aks\":{\"create\":true,\"delete\":false,\"intent\":\"present\",\"source\":\"enabled\"},\"bastion\":{\"create\":false,\"delete\":false,\"intent\":\"retain\",\"source\":\"level\"},\"egress\":{\"create\":false,\"delete\":false,\"intent\":\"retain\",\"source\":\"enabled\"}}")"
R_CONFLICT="$(mk "{\"bastion\":{\"create\":true,\"delete\":true,\"intent\":\"conflict\",\"source\":\"level\"},\"network\":{\"create\":true,\"delete\":false,\"intent\":\"present\",\"source\":\"enabled\"}}")"
# a nested sub-object sorting BEFORE `intent` -- broke the old HCL parser
R_NESTED="$(mk "{\"bastion\":{\"create\":false,\"delete\":false,\"detail\":{\"scope\":\"level\"},\"intent\":\"retain\",\"source\":\"level\"}}")"
# O-02 ORPHAN: a live dependent while its requirement is destroyed
R_ORPHAN="$(mk "{\"aks\":{\"create\":true,\"delete\":false,\"intent\":\"present\",\"source\":\"enabled\"},\"network\":{\"create\":false,\"delete\":true,\"intent\":\"decommission\",\"source\":\"level\"}}")"
# O-03 ABSENT-REQUIREMENT: a level being created whose requirement is not
R_ABSENT="$(mk "{\"aks\":{\"create\":true,\"delete\":false,\"intent\":\"present\",\"source\":\"enabled\"},\"network\":{\"create\":false,\"delete\":false,\"intent\":\"retain\",\"source\":\"level\"}}")"
# ROUND-4 F1 -- THE CONDITIONAL DL-6 EDGE, the one the hardcoded list omitted.
# A live cluster with egress RETAINED. `terraform plan` rejects this; the old
# mirror printed "forgetting module.egress[0]" and exited 0.
R_COND_EGRESS="$(mk "{\"aks\":{\"create\":true,\"delete\":false,\"intent\":\"present\",\"source\":\"enabled\"},\"egress\":{\"create\":false,\"delete\":false,\"intent\":\"retain\",\"source\":\"level\"},\"network\":{\"create\":true,\"delete\":false,\"intent\":\"present\",\"source\":\"enabled\"}}" "$REQ_EGRESS")"
# ...and the SAME intents with the conditional edge ABSENT, which is a legal
# retain and must SUCCEED. Without this pair the refusal above could be produced
# by a mirror that simply refuses every retained egress.
R_COND_EGRESS_OK="$(mk "{\"aks\":{\"create\":true,\"delete\":false,\"intent\":\"present\",\"source\":\"enabled\"},\"egress\":{\"create\":false,\"delete\":false,\"intent\":\"retain\",\"source\":\"level\"},\"network\":{\"create\":true,\"delete\":false,\"intent\":\"present\",\"source\":\"enabled\"}}")"


# INDEXED, because that is what real Terraform prints for a `count` module --
# MEASURED: `module.bastion[0].terraform_data.x`. The previous fixtures used
# unindexed addresses that Terraform never emits for these modules, which is
# why a grep that could never match in production passed every test.

export CALL_LOG="$WORK/calls.log"

# RUNS IN A SCRATCH CWD, NEVER THE REAL TREE. This suite drives a script whose
# job is `terraform state rm`. The earlier version did `cd "$ROOT"`, so the only
# thing standing between a test run and the real backend was PATH ordering --
# if the stub were ever not first, or not executable, real state would be
# mutated. The script is invoked by absolute path from a throwaway directory
# that contains just enough for it to run: a dummy INPUT file.
mkdir -p "$WORK/cwd/inputs"
: > "$WORK/cwd/inputs/input.example.yaml"
run_retain() {
  : > "$RM_LOG"; : > "$CALL_LOG"
  ( cd "$WORK/cwd" && env "$@" bash "$ROOT/scripts/retain.sh" ${EXTRA:-} 2>&1 )
}

# CASE 1 — selects exactly the levels whose intent is retain
EXTRA="" OUT="$(run_retain STATE_LIST="module.bastion[0].azurerm_bastion_host.this module.aks[0].azurerm_kubernetes_cluster.this" RESOLVED="$R_RETAIN_BASTION")"
check "CASE 1: removes exactly the retained level" "$(tr '\n' ' ' < "$RM_LOG" | tr -s ' ' | sed 's/ $//')" "module.bastion[0]"

# CASE 2 — a PRESENT level is never removed
case "$(cat "$RM_LOG")" in *aks*) bad "CASE 2: a present level must never be removed from state";; *) ok "CASE 2: a present level is never removed";; esac

# CASE 3 — no retained level => no state rm at all
EXTRA="" OUT="$(run_retain STATE_LIST="module.aks[0].azurerm_kubernetes_cluster.this" RESOLVED="$R_NONE")"
check "CASE 3: nothing retained => no state rm" "$(wc -l < "$RM_LOG" | tr -d ' ')" "0"
case "$OUT" in *"nothing to do"*) ok "CASE 3b: says so explicitly";; *) bad "CASE 3b: no 'nothing to do' message";; esac

# CASE 4 — --dry-run mutates nothing
EXTRA="--dry-run" OUT="$(run_retain STATE_LIST="module.bastion[0].azurerm_bastion_host.this" RESOLVED="$R_RETAIN_BASTION")"
check "CASE 4: --dry-run performs no state rm" "$(wc -l < "$RM_LOG" | tr -d ' ')" "0"
case "$OUT" in *"dry-run"*) ok "CASE 4b: dry-run is announced";; *) bad "CASE 4b: dry-run not announced";; esac

# CASE 5 — idempotent — an address absent from state is skipped
EXTRA="" OUT="$(run_retain STATE_LIST="module.aks[0].azurerm_kubernetes_cluster.this" RESOLVED="$R_RETAIN_BASTION")"
check "CASE 5: absent address is skipped, not removed" "$(wc -l < "$RM_LOG" | tr -d ' ')" "0"
case "$OUT" in *"not in state, skipping"*) ok "CASE 5b: skip is explicit";; *) bad "CASE 5b: skip not announced";; esac

# CASE 6 — multiple retained levels are all handled
EXTRA="" OUT="$(run_retain STATE_LIST="module.bastion[0].azurerm_bastion_host.this module.egress[0].azurerm_firewall.this module.aks[0].azurerm_kubernetes_cluster.this" RESOLVED="$R_TWO")"
check "CASE 6: both retained levels removed" "$(sort "$RM_LOG" | tr '\n' ' ' | sed 's/ $//')" "module.bastion[0] module.egress[0]"

# CASE 7 — no state at all is a clean no-op, not an error
EXTRA="" OUT="$( ( cd "$WORK/cwd" && env STATE_FAIL=1 STATE_ERRTEXT="No state file was found!" STATE_LIST="" RESOLVED="$R_RETAIN_BASTION" bash "$ROOT/scripts/retain.sh" 2>&1 ); echo "rc=$?" )"
case "$OUT" in *"no state"*rc=0*) ok "CASE 7: genuinely NO state => clean no-op, rc 0";; *) bad "CASE 7: no-state path (got: $(printf '%s' "$OUT" | tr '\n' ' '))";; esac

# CASE 7b — a state read that ERRORS must NOT look like "nothing to do".
# The previous version of CASE 7 enshrined the fail-open behaviour as correct:
# any `state list` failure printed "no state" and exited 0, discarding stderr.
# A backend timeout or lock contention therefore read as success.
EXTRA="" OUT="$( ( cd "$WORK/cwd" && env STATE_FAIL=1 STATE_ERRTEXT="Error acquiring the state lock" STATE_LIST="" RESOLVED="$R_RETAIN_BASTION" bash "$ROOT/scripts/retain.sh" 2>&1 ); echo "rc=$?" )"
case "$OUT" in *rc=1*) ok "CASE 7b: a state READ ERROR fails loudly, rc 1";; *) bad "CASE 7b: state error was swallowed (got: $(printf '%s' "$OUT" | tr '\n' ' '))";; esac

# CASE 7c — a DL-16 conflict config is refused before any state is touched
EXTRA="" OUT="$(run_retain STATE_LIST="module.bastion[0].x" RESOLVED="$R_CONFLICT")"
case "$OUT" in *CONFLICT*) ok "CASE 7c: a conflict config is refused";; *) bad "CASE 7c: conflict not refused";; esac
check "CASE 7d: and nothing was removed from state" "$(wc -l < "$RM_LOG" | tr -d ' ')" "0"

# CASE 8 — an unknown flag is refused
OUT="$( ( cd "$WORK/cwd" && bash "$ROOT/scripts/retain.sh" --nope >/dev/null 2>&1 ); echo "rc=$?" )"
check "CASE 8: unknown flag refused with rc 2" "$OUT" "rc=2"

# CASE 9 — the stub was actually invoked (guards against a silent no-op)
EXTRA="" OUT="$(run_retain STATE_LIST="module.bastion[0].x" RESOLVED="$R_RETAIN_BASTION")"
case "$(cat "$CALL_LOG")" in *console*) ok "CASE 9: retain.sh really invoked the IaC binary";; *) bad "CASE 9: the stub was never called -- an empty RM_LOG would be meaningless";; esac

# CASE 10 — a nested sub-object must not break the intent filter
EXTRA="" OUT="$(run_retain STATE_LIST="module.bastion[0].x" RESOLVED="$R_NESTED")"
check "CASE 10: a nested sub-object does not break the filter" "$(cat "$RM_LOG" | tr -d ' ')" "module.bastion[0]"

# CASE 11 — the operator's INPUT actually reaches terraform
EXTRA="" OUT="$(run_retain INPUT="inputs/input.example.yaml" STATE_LIST="module.bastion[0].x" RESOLVED="$R_RETAIN_BASTION")"
case "$(cat "$CALL_LOG")" in *"input_file=inputs/input.example.yaml"*) ok "CASE 11: INPUT is passed through to terraform";; *) bad "CASE 11: INPUT never reached terraform (got: $(cat "$CALL_LOG" | head -1))";; esac

# CASE 12 — retain.sh must invoke ONLY console/state, never plan/apply
EXTRA="" OUT="$(run_retain STATE_LIST="module.bastion[0].x" RESOLVED="$R_RETAIN_BASTION")"
case "$(cat "$CALL_LOG")" in *UNEXPECTED*) bad "CASE 12: retain.sh invoked an unexpected subcommand: $(grep UNEXPECTED "$CALL_LOG" | head -1)";; *) ok "CASE 12: only console/state subcommands are invoked";; esac

# CASE 12b — same, on the CONFLICT refusal path, where the stray `terraform plan`
# actually lived. It fired before the --dry-run branch, so --dry-run was not
# side-effect-free either.
EXTRA="" OUT="$(run_retain STATE_LIST="module.bastion[0].x" RESOLVED="$R_CONFLICT")"
case "$(cat "$CALL_LOG")" in *UNEXPECTED*) bad "CASE 12b: the conflict path invoked something unexpected: $(grep UNEXPECTED "$CALL_LOG" | head -1)";; *) ok "CASE 12b: the conflict refusal invokes nothing unexpected";; esac

# CASE 13 — the O-02 orphan gate is mirrored, and refuses before touching state
EXTRA="" OUT="$(run_retain STATE_LIST="module.network[0].x" RESOLVED="$R_ORPHAN")"
case "$OUT" in *"orphan gate"*) ok "CASE 13: an orphaning config is refused";; *) bad "CASE 13: orphan config not refused";; esac
check "CASE 13b: and nothing was removed" "$(wc -l < "$RM_LOG" | tr -d ' ')" "0"

# CASE 14 — the O-03 absent-requirements gate is mirrored too. THIS is the case
# that shipped broken: network=retain + aks=present was forgotten from state
# while `terraform plan` would reject the very same config.
EXTRA="" OUT="$(run_retain STATE_LIST="module.network[0].x" RESOLVED="$R_ABSENT")"
case "$OUT" in *"absent-requirements gate"*) ok "CASE 14: a config the R-40 gate rejects is refused";; *) bad "CASE 14: absent-requirement config not refused (got: $(printf '%s' "$OUT" | tr '\n' '|' | cut -c1-160))";; esac
check "CASE 14b: and network was NOT forgotten" "$(wc -l < "$RM_LOG" | tr -d ' ')" "0"

# CASE 15 — a state read that fails with EMPTY stderr is CANNOT-TELL, not
# "nothing to do". This was the last fail-open hole: rc non-zero with nothing to
# explain it is the least trustworthy outcome, and it used to exit 0.
EXTRA="" OUT="$( ( cd "$WORK/cwd" && env STATE_FAIL=1 STATE_ERRTEXT="" STATE_LIST="" RESOLVED="$R_RETAIN_BASTION" bash "$ROOT/scripts/retain.sh" 2>&1 ); echo "rc=$?" )"
case "$OUT" in *rc=1*) ok "CASE 15: a silent state-read failure is CANNOT-TELL, rc 1";; *) bad "CASE 15: empty-stderr failure still exits 0 (got: $(printf '%s' "$OUT" | tr '\n' '|' | cut -c1-120))";; esac

# CASE 14c — THE CONDITIONAL DL-6 EDGE (round-4 F1). The mirror used to carry a
# hardcoded list of SEVEN edges and the `aks -> egress` edge is the EIGHTH, added
# only when egress is being created or destroyed. With egress RETAINED under a
# live cluster -- a config `terraform plan` REJECTS -- the script announced
# "forgetting module.egress[0]", wrote it to the rm log and exited 0. The edge
# set now comes from `local._lifecycle_requires` itself, so the list cannot be
# short again.
EXTRA="" OUT="$(run_retain STATE_LIST="module.egress[0].x" RESOLVED="$R_COND_EGRESS")"
case "$OUT" in *"absent-requirements gate"*) ok "CASE 14c: the CONDITIONAL aks->egress edge is refused too";; *) bad "CASE 14c: conditional edge not mirrored (got: $(printf '%s' "$OUT" | tr '\n' '|' | cut -c1-160))";; esac
check "CASE 14d: and egress was NOT forgotten" "$(wc -l < "$RM_LOG" | tr -d ' ')" "0"

# CASE 14e — THE OTHER HALF OF THE PAIR, and the reason 14c proves anything.
# IDENTICAL intents, but the graph does NOT carry the conditional edge. This is
# an ordinary legal retain and must SUCCEED. Without this, a mirror that simply
# refused every retained egress would pass 14c and be wrong.
EXTRA="" OUT="$(run_retain STATE_LIST="module.egress[0].x" RESOLVED="$R_COND_EGRESS_OK")"
check "CASE 14e: the same intents WITHOUT the edge are a legal retain" "$(cat "$RM_LOG" | tr '\n' ' ' | sed 's/ $//')" "module.egress[0]"

# CASE 16 — THE BARE-JSON FALLBACK. Every other case now feeds a JSON string
# literal, as real `terraform console` does, so the `fromjson` unwrap is
# genuinely exercised. This case covers the OTHER branch -- a payload that is
# already bare JSON -- which was the accidental default for every case until
# round 4 and so was never a deliberate test of anything.
EXTRA="" OUT="$(run_retain STATE_LIST="module.bastion[0].x" RESOLVED="$(printf '{"resolved":%s,"requires":%s}' "$(jq -cn --argjson b "$BASE7" --argjson o '{"bastion":{"create":false,"delete":false,"intent":"retain","source":"level"}}' '$b + $o')" "$REQ_BASE")")"
check "CASE 16: a bare-JSON payload still works (fromjson fallback)" "$(cat "$RM_LOG" | tr '\n' ' ' | sed 's/ $//')" "module.bastion[0]"

echo "test_o03_retain: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
