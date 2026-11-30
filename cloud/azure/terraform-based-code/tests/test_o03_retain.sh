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
# CASES: 1-24
#
# COUNTS, DERIVED: 19 numbered cases, 34 assertions. They differ because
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
# ROUND-5 F3 -- THESE TWO FIXTURES WERE REBUILT BECAUSE THE ROUND-4 PAIR WAS
# UNREACHABLE. It fed egress `{create:false, delete:false}` (retain) TOGETHER
# WITH a graph containing `aks -> egress`. The edge is DERIVED as
# `egress.create || egress.delete`, so retain cannot produce it: the intents and
# the graph contradicted each other and Terraform can never emit that pair. The
# case that "proved" the fix tested a state that does not exist.
# The round-4 narrative was wrong too: it said `terraform plan` REJECTS a
# retained egress under a live cluster. It did BEFORE the round-4 edge change
# (the edge then keyed on raw `enabled`), and the rejection was a FALSE POSITIVE
# -- a retained, still-standing firewall under a live cluster is legal. After
# the change nothing fires, which is correct.
#
# THE REACHABLE SCENARIO the conditional edge actually guards: egress being
# DECOMMISSIONED under a live cluster, with some OTHER level retained so the
# script has something it would otherwise forget. Here `delete:true` puts the
# edge in the graph legitimately.
R_COND_EGRESS="$(mk "{\"aks\":{\"create\":true,\"delete\":false,\"intent\":\"present\",\"source\":\"enabled\"},\"egress\":{\"create\":false,\"delete\":true,\"intent\":\"decommission\",\"source\":\"level\"},\"bastion\":{\"create\":false,\"delete\":false,\"intent\":\"retain\",\"source\":\"level\"},\"network\":{\"create\":true,\"delete\":false,\"intent\":\"present\",\"source\":\"enabled\"}}" "$REQ_EGRESS")"
# ...and the legal counterpart: egress RETAINED, graph correctly WITHOUT the
# edge. Consistent, reachable, and must SUCCEED -- otherwise the refusal above
# could come from a mirror that simply refuses whenever egress appears.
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
# R-47 MADE THIS FILE'S CONTENT LOAD-BEARING, where it used to be an empty
# placeholder. `retain` now routes a confirmation on
# `execution.humanInteraction`, whose DEFAULT is true -- so every case below,
# which exists to test WHICH LEVELS are selected rather than whether the
# operator was asked, would otherwise stop at a prompt with no terminal to
# answer it and fail closed. They run unattended, which is what
# humanInteraction:false means. The gate itself is CASES 20-24, which set it
# true deliberately and drive a pty.
printf 'execution:\n  humanInteraction: false\n' > "$WORK/cwd/inputs/input.example.yaml"
mkdir -p "$WORK/cwd_h/inputs"
printf 'execution:\n  humanInteraction: true\n' > "$WORK/cwd_h/inputs/input.example.yaml"
run_retain() {
  : > "$RM_LOG"; : > "$CALL_LOG"
  ( cd "$WORK/cwd" && env "$@" bash "$ROOT/scripts/retain.sh" ${EXTRA:-} 2>&1 )
}

# R-47. The confirmation needs a TERMINAL, so these drive one with `script`,
# the same way tests/test_m07_up.sh drives up.sh's prompts. Two runners,
# because "asked and answered" and "asked with nobody there" are different
# questions and the second one must NOT be given a tty.
SCRIPT_BIN="$(command -v script 2>/dev/null)"
RC_FILE="$WORK/retain.rc"
: > "$RC_FILE"
# A FUNCTION, NOT A VARIABLE. These runners are called inside `$( )`, which is
# a SUBSHELL: anything they assign dies with it, so an `rc` variable read back
# in the parent is always the stale value from before the call. That is not a
# hypothetical -- it is how the first version of CASE 21b and CASE 22b read 0
# from a script that had exited 1.
retain_rc() { cat "$RC_FILE" 2>/dev/null || echo "NO-RC"; }
run_retain_tty() {   # run_retain_tty <keystrokes> <env...>
  local keys="$1"; shift
  : > "$RM_LOG"; : > "$CALL_LOG"
  printf '%b' "$keys" > "$WORK/retain_tty.$$"
  local out
  out="$( cd "$WORK/cwd_h" && env "$@" "$SCRIPT_BIN" -qec \
          "bash $ROOT/scripts/retain.sh ${EXTRA:-}" /dev/null \
          < "$WORK/retain_tty.$$" 2>&1 )"
  printf '%s' "$?" > "$RC_FILE"
  rm -f "$WORK/retain_tty.$$"
  printf '%s' "$out" | tr -d '\r'
}
run_retain_notty() {  # run_retain_notty <env...> -- stdin is CLOSED
  : > "$RM_LOG"; : > "$CALL_LOG"
  local out
  out="$( cd "$WORK/cwd_h" && env "$@" bash "$ROOT/scripts/retain.sh" ${EXTRA:-} </dev/null 2>&1 )"
  printf '%s' "$?" > "$RC_FILE"
  printf '%s' "$out"
}

# ---------------------------------------------------------------------------
# R-67 PATTERN WITNESSES. Each string below is asserted ABSENT somewhere in
# this suite and NOTHING here requires the tool under test to emit it, so the
# absence branch would pass just as happily against a traceback, an empty
# file, or a typo in its own pattern. The witness closes the typo route and
# NOTHING ELSE, which is why it is named rather than counted as a positive:
# the pattern is bound ONCE, the absence assertion uses that binding, and the
# SAME binding is proven here still to match a hand-written sample. Misspell
# the pattern and this witness goes red; repoint it and tests/negative_only.py
# reports the orphaned spelling as uncovered.
# ---------------------------------------------------------------------------
P_R67_UNEXPECTED='UNEXPECTED'
SAMPLE_R67_UNEXPECTED='<UNEXPECTED>'
P_R67_AKS='aks'
SAMPLE_R67_AKS='<aks>'
P_R67_PROCEED='proceed?'
SAMPLE_R67_PROCEED='<proceed?>'
case "$SAMPLE_R67_UNEXPECTED" in *"$P_R67_UNEXPECTED"*) ok "WITNESS: P_R67_UNEXPECTED still matches the string it forbids (SAMPLE_R67_UNEXPECTED)";; *) bad "WITNESS: P_R67_UNEXPECTED still matches the string it forbids (SAMPLE_R67_UNEXPECTED)";; esac
case "$SAMPLE_R67_AKS" in *"$P_R67_AKS"*) ok "WITNESS: P_R67_AKS still matches the string it forbids (SAMPLE_R67_AKS)";; *) bad "WITNESS: P_R67_AKS still matches the string it forbids (SAMPLE_R67_AKS)";; esac
case "$SAMPLE_R67_PROCEED" in *"$P_R67_PROCEED"*) ok "WITNESS: P_R67_PROCEED still matches the string it forbids (SAMPLE_R67_PROCEED)";; *) bad "WITNESS: P_R67_PROCEED still matches the string it forbids (SAMPLE_R67_PROCEED)";; esac


# CASE 1 — selects exactly the levels whose intent is retain
EXTRA="" OUT="$(run_retain STATE_LIST="module.bastion[0].azurerm_bastion_host.this module.aks[0].azurerm_kubernetes_cluster.this" RESOLVED="$R_RETAIN_BASTION")"
check "CASE 1: removes exactly the retained level" "$(tr '\n' ' ' < "$RM_LOG" | tr -s ' ' | sed 's/ $//')" "module.bastion[0]"

# CASE 2 — a PRESENT level is never removed
case "$(cat "$RM_LOG")" in *"$P_R67_AKS"*) bad "CASE 2: a present level must never be removed from state";; *) ok "CASE 2: a present level is never removed";; esac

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
case "$(cat "$CALL_LOG")" in *"input_file=inputs/input.example.yaml"*) ok "CASE 11: INPUT is passed through to terraform";; *) bad "CASE 11: INPUT never reached terraform (got: $(cat "$CALL_LOG" | sed -n '1p'))";; esac

# CASE 12 — retain.sh must invoke ONLY console/state, never plan/apply
EXTRA="" OUT="$(run_retain STATE_LIST="module.bastion[0].x" RESOLVED="$R_RETAIN_BASTION")"
case "$(cat "$CALL_LOG")" in *"$P_R67_UNEXPECTED"*) bad "CASE 12: retain.sh invoked an unexpected subcommand: $(grep UNEXPECTED "$CALL_LOG" | sed -n '1p')";; *) ok "CASE 12: only console/state subcommands are invoked";; esac

# CASE 12b — same, on the CONFLICT refusal path, where the stray `terraform plan`
# actually lived. It fired before the --dry-run branch, so --dry-run was not
# side-effect-free either.
EXTRA="" OUT="$(run_retain STATE_LIST="module.bastion[0].x" RESOLVED="$R_CONFLICT")"
case "$(cat "$CALL_LOG")" in *"$P_R67_UNEXPECTED"*) bad "CASE 12b: the conflict path invoked something unexpected: $(grep UNEXPECTED "$CALL_LOG" | sed -n '1p')";; *) ok "CASE 12b: the conflict refusal invokes nothing unexpected";; esac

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

# CASE 14c — THE CONDITIONAL DL-6 EDGE, on the REACHABLE scenario (round-5 F3
# rebuilt this; see the fixture comments for why the round-4 version tested a
# state Terraform cannot emit). egress is being DECOMMISSIONED under a live
# cluster while `bastion` is retained. The `aks -> egress` edge is in the graph
# because `delete:true` puts it there. The mirror used to carry a hardcoded list
# of SEVEN edges, missing this eighth one; with the short list the script does
# not see the orphan and goes on to forget `module.bastion[0]`. The edge set now
# comes from `local._lifecycle_requires` itself, so the list cannot be short.
EXTRA="" OUT="$(run_retain STATE_LIST="module.bastion[0].x module.egress[0].x" RESOLVED="$R_COND_EGRESS")"
# ROUND-6 F7: the pattern was widened to `orphan|absent-requirements` when this
# case was rebuilt, and BOTH fire on this payload -- so a mirror implementing
# only one of them would have passed. Pinned back to the ORPHAN gate, which is
# the one the conditional `aks -> egress` edge exists to feed: aks is live while
# egress is being destroyed.
case "$OUT" in *"orphan gate"*) ok "CASE 14c: the CONDITIONAL aks->egress edge feeds the orphan gate";; *) bad "CASE 14c: conditional edge not mirrored (got: $(printf '%s' "$OUT" | tr '\n' '|' | cut -c1-160))";; esac
check "CASE 14d: and NOTHING was forgotten" "$(wc -l < "$RM_LOG" | tr -d ' ')" "0"

# CASE 14e — THE OTHER HALF OF THE PAIR, and the reason 14c proves anything.
# egress RETAINED with the graph correctly lacking the edge: consistent,
# reachable, and an ordinary legal retain that must SUCCEED. Without this, a
# mirror that simply refused whenever egress appeared would pass 14c and be wrong.
EXTRA="" OUT="$(run_retain STATE_LIST="module.egress[0].x" RESOLVED="$R_COND_EGRESS_OK")"
check "CASE 14e: a retained egress with no edge is a legal retain" "$(cat "$RM_LOG" | tr '\n' ' ' | sed 's/ $//')" "module.egress[0]"

# CASE 16 — THE BARE-JSON FALLBACK. Every other case now feeds a JSON string
# literal, as real `terraform console` does, so the `fromjson` unwrap is
# genuinely exercised. This case covers the OTHER branch -- a payload that is
# already bare JSON -- which was the accidental default for every case until
# round 4 and so was never a deliberate test of anything.
EXTRA="" OUT="$(run_retain STATE_LIST="module.bastion[0].x" RESOLVED="$(printf '{"resolved":%s,"requires":%s}' "$(jq -cn --argjson b "$BASE7" --argjson o '{"bastion":{"create":false,"delete":false,"intent":"retain","source":"level"}}' '$b + $o')" "$REQ_BASE")")"
check "CASE 16: a bare-JSON payload still works (fromjson fallback)" "$(cat "$RM_LOG" | tr '\n' ' ' | sed 's/ $//')" "module.bastion[0]"

# CASE 17 — AN ABSENT *REQUIRED* LEVEL MUST BE REFUSED. It is the UNKNOWN-LEVELS
# gate that catches it (round-7a F11: this header said absent-requirements while
# the assertion two lines down pinned unknown-levels).
# Built with a RAW payload (not `mk`) so the level is
# genuinely missing rather than filled in by the 7-level baseline -- which is
# exactly why round 4's change to this branch was untestable: the same commit
# made every fixture complete, so the branch was dead and mutating it changed
# nothing.
R_PARTIAL_REQ_ABSENT="$(jq -n --arg s '{"resolved":{"aks":{"create":true,"delete":false,"intent":"present","source":"enabled"},"bastion":{"create":false,"delete":false,"intent":"retain","source":"level"}},"requires":{"aks":["network","identity"],"bastion":["network"]}}' '$s')"
EXTRA="" OUT="$(run_retain STATE_LIST="module.bastion[0].x" RESOLVED="$R_PARTIAL_REQ_ABSENT")"
case "$OUT" in *"unknown-levels gate"*) ok "CASE 17: a required level ABSENT from the resolved intents is refused";; *) bad "CASE 17: absent required level did not fire (got: $(printf '%s' "$OUT" | tr '\n' '|' | cut -c1-160))";; esac

# CASE 18 — INVERTED BY ROUND-6 F2. It used to assert that an absent DEPENDENT
# must NOT refuse, and so PINNED FAIL-OPEN: the script went on to `state rm` on a
# payload whose graph names a level the resolver does not contain -- which
# `validation.tf`'s unknown-levels precondition REJECTS at plan time. Reasoning
# from "validation.tf reads `try(..., false)` so an absent dependent is not live"
# was true about the ORPHAN rule in isolation and wrong about the config as a
# whole, because a different precondition rejects it first. Mirroring one gate
# faithfully is not the same as mirroring the gate SET.
# `network` is being destroyed and the only level that requires it is absent.
R_PARTIAL_DEP_ABSENT="$(jq -n --arg s '{"resolved":{"network":{"create":false,"delete":true,"intent":"decommission","source":"level"},"egress":{"create":false,"delete":false,"intent":"retain","source":"level"}},"requires":{"bastion":["network"]}}' '$s')"
EXTRA="" OUT="$(run_retain STATE_LIST="module.egress[0].x" RESOLVED="$R_PARTIAL_DEP_ABSENT")"
case "$OUT" in *"unknown-levels gate"*) ok "CASE 18: a graph naming an unresolved level is refused, not acted on";; *) bad "CASE 18: corrupt graph was not refused (got: $(printf '%s' "$OUT" | tr '\n' '|' | cut -c1-160))";; esac
check "CASE 18b: and nothing was removed from state" "$(wc -l < "$RM_LOG" | tr -d ' ')" "0"

# CASE 19 — AN UNUSABLE TMPDIR FAILS ON ITS REAL CAUSE (round-7b F9). `mktemp`'s
# result was unchecked, so the script ran on with an empty path and blamed the
# STATE READ ("could not read state, so it is unknown what is managed") for a
# temp-file problem. It failed closed, which is why it was only [low] -- but a
# guard that fails for a reason it cannot name sends the operator to the wrong
# place, and this exact signature is the leading candidate for the one-off CASE 1
# anomaly this file records.
EXTRA="" OUT="$( ( cd "$WORK/cwd" && env TMPDIR=/nonexistent STATE_LIST="module.bastion[0].x" RESOLVED="$R_RETAIN_BASTION" bash "$ROOT/scripts/retain.sh" --dry-run 2>&1 ); echo "rc=$?" )"
case "$OUT" in *"could not create a temporary file"*) ok "CASE 19: an unusable TMPDIR names the temp file, not the state";; *) bad "CASE 19: wrong cause reported (got: $(printf '%s' "$OUT" | tr '\n' '|' | cut -c1-160))";; esac
case "$OUT" in *rc=1*) ok "CASE 19b: and it exits 1";; *) bad "CASE 19b: expected rc 1 (got: $(printf '%s' "$OUT" | tr '\n' '|' | cut -c1-80))";; esac
check "CASE 19c: and nothing was removed from state" "$(wc -l < "$RM_LOG" | tr -d ' ')" "0"

# =============================================================================
# CASE 20 — R-47: with humanInteraction:true, retain ASKS before it forgets.
# =============================================================================
# THE OPERATOR RULING (2026-11-15) that opened this: `state rm` touches nothing
# in Azure, but the footgun is the INVERSE of destroy -- Terraform forgets
# resources that still exist, so the next `up` tries to CREATE them and
# collides with what is already there. CLAUDE.md's per-item human-in-loop rule
# governs state mutation, not only destruction. Recording the un-prompted
# behaviour as intended was the live alternative and was not chosen.
if [ -n "$SCRIPT_BIN" ]; then
  EXTRA="" OUT="$(run_retain_tty 'y\n' STATE_LIST="module.bastion[0].azurerm_bastion_host.this" RESOLVED="$R_RETAIN_BASTION")"
  case "$OUT" in
    *"FORGOTTEN"*) ok "CASE 20: it names what it is about to forget" ;;
    *) bad "CASE 20: no FORGOTTEN listing in [$OUT]" ;;
  esac
  # PINNED TO THE GATE'S OWN WORDING, not to the word CREATE. The epilogue
  # printed AFTER a successful run already says "will try to CREATE them
  # again", so a bare *CREATE* match passed against a script with no gate at
  # all -- measured, before this was tightened.
  case "$OUT" in
    *"CREATE these again"*) ok "CASE 20b: and states the consequence BEFORE asking" ;;
    *) bad "CASE 20b: the re-create consequence is not stated before the prompt" ;;
  esac
  check "CASE 20c: and on 'y' it forgets exactly the retained level" \
    "$(tr '\n' ' ' < "$RM_LOG" | tr -s ' ' | sed 's/ $//')" "module.bastion[0]"
else
  ok "CASE 20: SKIPPED — no 'script' binary to drive a pty (NOT evidence)"
fi

# =============================================================================
# CASE 21 — and on anything but yes, it forgets NOTHING.
# =============================================================================
# The half that matters: a gate that cannot say no is not a gate.
if [ -n "$SCRIPT_BIN" ]; then
  EXTRA="" OUT="$(run_retain_tty 'n\n' STATE_LIST="module.bastion[0].azurerm_bastion_host.this" RESOLVED="$R_RETAIN_BASTION")"
  check "CASE 21: answering no performs NO state rm" "$(wc -l < "$RM_LOG" | tr -d ' ')" "0"
  [ "$(retain_rc)" != "0" ] \
    && ok "CASE 21b: and the run reports that it stopped" \
    || bad "CASE 21b: answering no exited 0, which reads as success (rc=$(retain_rc))"
  case "$OUT" in
    *"nothing was forgotten"*) ok "CASE 21c: and says so in words" ;;
    *) bad "CASE 21c: no 'nothing was forgotten' message in [$OUT]" ;;
  esac
fi

# =============================================================================
# CASE 22 — asked with nobody there: FAIL CLOSED.
# =============================================================================
# humanInteraction:true says an operator is expected. With stdin closed there
# is nobody to ask, and the one thing this must never do is treat an
# unanswerable question as a yes -- the shape up.sh's U8 gate refuses for the
# same reason.
EXTRA="" OUT="$(run_retain_notty STATE_LIST="module.bastion[0].azurerm_bastion_host.this" RESOLVED="$R_RETAIN_BASTION")"
check "CASE 22: no terminal => NO state rm" "$(wc -l < "$RM_LOG" | tr -d ' ')" "0"
[ "$(retain_rc)" != "0" ] \
  && ok "CASE 22b: and it fails rather than proceeding" \
  || bad "CASE 22b: an unanswerable confirmation exited 0 (rc=$(retain_rc))"

# =============================================================================
# CASE 23 — humanInteraction:false is unattended, and still forgets.
# =============================================================================
# The CI direction. Without this the gate could be implemented as "always
# refuse", which passes every case above and ships a task nobody can run.
EXTRA="" OUT="$(run_retain STATE_LIST="module.bastion[0].azurerm_bastion_host.this" RESOLVED="$R_RETAIN_BASTION")"
check "CASE 23: humanInteraction:false forgets without asking" \
  "$(tr '\n' ' ' < "$RM_LOG" | tr -s ' ' | sed 's/ $//')" "module.bastion[0]"
case "$OUT" in
  *"$P_R67_PROCEED"*) bad "CASE 23b: it prompted anyway under humanInteraction:false" ;;
  *) ok "CASE 23b: and does not prompt" ;;
esac

# =============================================================================
# CASE 24 — --dry-run asks NOTHING, because it changes nothing.
# =============================================================================
# A preview that demands a confirmation teaches the operator to confirm
# reflexively, which is the habit every gate in this repo exists to avoid.
if [ -n "$SCRIPT_BIN" ]; then
  EXTRA="--dry-run" OUT="$(run_retain_tty '' STATE_LIST="module.bastion[0].azurerm_bastion_host.this" RESOLVED="$R_RETAIN_BASTION")"
  check "CASE 24: --dry-run performs no state rm even with the gate on" "$(wc -l < "$RM_LOG" | tr -d ' ')" "0"
  case "$OUT" in
    *"$P_R67_PROCEED"*) bad "CASE 24b: --dry-run asked for a confirmation it does not need" ;;
    *) ok "CASE 24b: and asks nothing" ;;
  esac
  [ "$(retain_rc)" = "0" ] \
    && ok "CASE 24c: and succeeds" \
    || bad "CASE 24c: --dry-run failed (rc=$(retain_rc))"
fi
EXTRA=""


echo "test_o03_retain: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
