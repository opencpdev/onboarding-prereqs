#!/usr/bin/env bash
# =============================================================================
# tests/test_o06_routing.sh — O-06: `humanInteraction` routing (approve vs
# `-auto-approve`) and the `decommission` task.
#
# ACCEPTANCE (Tracker O-06): "CI skips prompts; local prompts per item".
#
# WHAT WAS ALREADY BUILT, AND IS NOT RE-IMPLEMENTED HERE: `scripts/up.sh`
# already routes on `execution.humanInteraction` (M-07) and the per-item walk
# shipped at O-05. tests/test_m07_up.sh covers the routing inside `up`.
# What O-06 actually owes are the two Taskfile targets PRD.md:325 lists and
# that have never existed:
#   `approve`      — "U6 per-item gate; no-op when humanInteraction:false"
#   `decommission` — "apply the lifecycle.delete:true set with the U8 guard"
#
# THE SAFETY DECISION THAT SHAPES THE approve ROUTING: when the flag cannot be
# read -- no yq, no input file, a malformed value -- this routes to PROMPTING,
# never to the no-op. The no-op direction is the fail-OPEN one: it exits 0,
# and `scripts/up.sh` treats exit 0 from approve.sh as "approved". So an
# unreadable config must behave like `humanInteraction: true`.
#
# CASES: 1-20
#
# COUNTS, DERIVED -- re-derive, do not trust:
#   grep -oE '^# CASE [0-9]+' tests/test_o06_routing.sh | sort -u | wc -l
#   bash tests/test_o06_routing.sh | grep -cE '^(PASS|FAIL)'
# =============================================================================
set -uo pipefail

PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "PASS: $1"; }
bad()  { FAIL=$((FAIL+1)); echo "FAIL: $1"; }
check(){ if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got [$2], want [$3])"; fi; }
has()  { case "$2" in *"$1"*) ok "$3";; *) bad "$3 (missing [$1] in: $(printf '%s' "$2" | tr '\n' '|' | cut -c1-220))";; esac; }
hasnt(){ case "$2" in *"$1"*) bad "$3 (found [$1])";; *) ok "$3";; esac; }

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/o06routing.XXXXXX")" || { echo "cannot mktemp"; exit 1; }
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/bin" "$WORK/cwd/inputs" "$WORK/cwd/scripts"
export CALL_LOG="$WORK/calls.log"; : > "$CALL_LOG"

cat > "$WORK/bin/terraform" <<'STUB'
#!/usr/bin/env bash
echo "$*" >> "${CALL_LOG:-/dev/null}"
case "$1 ${2:-}" in
  "show -json") printf '%s\n' "${PLAN_JSON:-}" ;;
  "console "*|"console") printf '%s\n' "${CONSOLE_OUT:-}" ;;
  *) echo "UNEXPECTED: $*" >> "${CALL_LOG:-/dev/null}"; echo "stub: unexpected: $*" >&2; exit 97 ;;
esac
STUB
chmod +x "$WORK/bin/terraform"
# `rm` IS IN THIS LIST DELIBERATELY: approve.sh clears a stale targets file
# with `rm -f`, and without it on PATH the script fails CLOSED (correctly) --
# which made CASE 19 red for a harness reason, not a product one.
for b in bash env printf grep sed tail head column script jq yq cat tr awk cut rm; do
  r="$(command -v "$b" 2>/dev/null)"; case "$r" in /*) ln -sf "$r" "$WORK/bin/$b";; esac
done
export PATH="$WORK/bin:$PATH"
cp "$ROOT/scripts/approve.sh" "$WORK/cwd/scripts/approve.sh"
touch "$WORK/cwd/tfplan"

mkinput() { printf 'execution:\n  humanInteraction: %s\n  confirmDestroy: false\n' "$1" > "$WORK/cwd/inputs/input.example.yaml"; }
FV='"format_version":"1.2"'
P_ONE="$(printf '{%s,"resource_changes":[{"address":"a.one","change":{"actions":["create"],"before":null,"after":{"k":1}}}]}' "$FV")"

run_approve_tty() { # answer, [extra args] -> stdout, rc=N
  local ans="$1"; shift
  local out rc
  out="$( cd "$WORK/cwd" && printf '%b\n' "$ans" \
          | PATH="$WORK/bin" PLAN_JSON="$P_ONE" script -qec "bash scripts/approve.sh $* tfplan" /dev/null 2>&1 )"
  rc=$?
  printf '%s\nrc=%s\n' "$(printf '%s' "$out" | tr -d '\r')" "$rc"
}
run_approve_pipe() { # answer, [extra args]
  local ans="$1"; shift
  ( cd "$WORK/cwd" && printf '%b\n' "$ans" | PATH="$WORK/bin" PLAN_JSON="$P_ONE" bash scripts/approve.sh "$@" tfplan 2>&1 ); echo "rc=$?"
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
P_R67_PLAN=' plan '
SAMPLE_R67_PLAN='< plan >'
P_R67_APPLY='apply'
SAMPLE_R67_APPLY='<apply>'
P_R67_HAVE_BEEN_DESTROYED='have been destroyed'
SAMPLE_R67_HAVE_BEEN_DESTROYED='<have been destroyed>'
P_R67_NETWORK='network'
SAMPLE_R67_NETWORK='<network>'
P_R67_NO_SAVED_PLAN='no saved plan'
SAMPLE_R67_NO_SAVED_PLAN='<no saved plan>'
P_R67_NOT_A_TERMINAL='not a terminal'
SAMPLE_R67_NOT_A_TERMINAL='<not a terminal>'
P_R67_PLAN_OUT='plan -out'
SAMPLE_R67_PLAN_OUT='<plan -out>'
P_R67_SET_LIFECYCLE_DELETE_TRUE='set lifecycle.delete: true'
SAMPLE_R67_SET_LIFECYCLE_DELETE_TRUE='<set lifecycle.delete: true>'
P_R67_TASK_PLAN='task plan'
SAMPLE_R67_TASK_PLAN='<task plan>'
case "$SAMPLE_R67_PLAN" in *"$P_R67_PLAN"*) ok "WITNESS: P_R67_PLAN still matches the string it forbids (SAMPLE_R67_PLAN)";; *) bad "WITNESS: P_R67_PLAN still matches the string it forbids (SAMPLE_R67_PLAN)";; esac
case "$SAMPLE_R67_APPLY" in *"$P_R67_APPLY"*) ok "WITNESS: P_R67_APPLY still matches the string it forbids (SAMPLE_R67_APPLY)";; *) bad "WITNESS: P_R67_APPLY still matches the string it forbids (SAMPLE_R67_APPLY)";; esac
case "$SAMPLE_R67_HAVE_BEEN_DESTROYED" in *"$P_R67_HAVE_BEEN_DESTROYED"*) ok "WITNESS: P_R67_HAVE_BEEN_DESTROYED still matches the string it forbids (SAMPLE_R67_HAVE_BEEN_DESTROYED)";; *) bad "WITNESS: P_R67_HAVE_BEEN_DESTROYED still matches the string it forbids (SAMPLE_R67_HAVE_BEEN_DESTROYED)";; esac
case "$SAMPLE_R67_NETWORK" in *"$P_R67_NETWORK"*) ok "WITNESS: P_R67_NETWORK still matches the string it forbids (SAMPLE_R67_NETWORK)";; *) bad "WITNESS: P_R67_NETWORK still matches the string it forbids (SAMPLE_R67_NETWORK)";; esac
case "$SAMPLE_R67_NO_SAVED_PLAN" in *"$P_R67_NO_SAVED_PLAN"*) ok "WITNESS: P_R67_NO_SAVED_PLAN still matches the string it forbids (SAMPLE_R67_NO_SAVED_PLAN)";; *) bad "WITNESS: P_R67_NO_SAVED_PLAN still matches the string it forbids (SAMPLE_R67_NO_SAVED_PLAN)";; esac
case "$SAMPLE_R67_NOT_A_TERMINAL" in *"$P_R67_NOT_A_TERMINAL"*) ok "WITNESS: P_R67_NOT_A_TERMINAL still matches the string it forbids (SAMPLE_R67_NOT_A_TERMINAL)";; *) bad "WITNESS: P_R67_NOT_A_TERMINAL still matches the string it forbids (SAMPLE_R67_NOT_A_TERMINAL)";; esac
case "$SAMPLE_R67_PLAN_OUT" in *"$P_R67_PLAN_OUT"*) ok "WITNESS: P_R67_PLAN_OUT still matches the string it forbids (SAMPLE_R67_PLAN_OUT)";; *) bad "WITNESS: P_R67_PLAN_OUT still matches the string it forbids (SAMPLE_R67_PLAN_OUT)";; esac
case "$SAMPLE_R67_SET_LIFECYCLE_DELETE_TRUE" in *"$P_R67_SET_LIFECYCLE_DELETE_TRUE"*) ok "WITNESS: P_R67_SET_LIFECYCLE_DELETE_TRUE still matches the string it forbids (SAMPLE_R67_SET_LIFECYCLE_DELETE_TRUE)";; *) bad "WITNESS: P_R67_SET_LIFECYCLE_DELETE_TRUE still matches the string it forbids (SAMPLE_R67_SET_LIFECYCLE_DELETE_TRUE)";; esac
case "$SAMPLE_R67_TASK_PLAN" in *"$P_R67_TASK_PLAN"*) ok "WITNESS: P_R67_TASK_PLAN still matches the string it forbids (SAMPLE_R67_TASK_PLAN)";; *) bad "WITNESS: P_R67_TASK_PLAN still matches the string it forbids (SAMPLE_R67_TASK_PLAN)";; esac


# ---------------------------------------------------------------------------
# CASE 1 — humanInteraction:false makes approve a NO-OP that SUCCEEDS.
# This is the whole point of the `approve` task existing: a CI pipeline runs
# plan -> approve -> up unconditionally, and `approve` must simply step aside.
mkinput false
OUT="$(run_approve_pipe '')"
has "rc=0" "$OUT" "CASE 1: humanInteraction:false exits 0 (no-op)"
has "humanInteraction" "$OUT" "CASE 1b: and says WHY it did nothing"
hasnt "y/n/a/q" "$OUT" "CASE 1c: and never prompts"

# CASE 2 — AND IT DOES THAT OVER A PIPE. The U7 tty gate must not fire first:
# a CI runner has no terminal, and if the tty refusal won the race the task
# would fail every CI run. CASE 1 already pipes; this pins the ORDER explicitly.
hasnt "$P_R67_NOT_A_TERMINAL" "$OUT" "CASE 2: the no-op precedes the tty gate (CI has no terminal)"

# CASE 3 — humanInteraction:true still prompts, at a terminal
mkinput true
OUT="$(run_approve_tty 'y')"
has "y/n/a/q" "$OUT" "CASE 3: humanInteraction:true still runs the per-item walk"
has "rc=0" "$OUT" "CASE 3b: and 'y' approves"

# CASE 4 — THE UNREADABLE CONFIG MUST PROMPT, NOT NO-OP. The no-op direction
# exits 0, and up.sh reads exit 0 as "approved", so defaulting the wrong way
# turns a missing input file into a silent apply.
rm -f "$WORK/cwd/inputs/input.example.yaml"
OUT="$(run_approve_pipe 'y')"
hasnt "rc=0" "$OUT" "CASE 4: a MISSING input file must not no-op into exit 0"
hasnt "nothing to approve here" "$OUT" "CASE 4b: and it did NOT take the no-op path (rc!=0 alone would pass on ANY crash)"

# CASE 5 — a malformed flag value likewise prompts rather than no-ops
printf 'execution:\n  humanInteraction: "maybe"\n' > "$WORK/cwd/inputs/input.example.yaml"
OUT="$(run_approve_pipe 'y')"
hasnt "rc=0" "$OUT" "CASE 5: a malformed humanInteraction value does not no-op"
hasnt "nothing to approve here" "$OUT" "CASE 5b: and it did NOT take the no-op path (rc!=0 alone would pass on ANY crash)"

# CASE 6 — yq ABSENT must prompt, not no-op (same fail-closed direction)
mkinput false
mkdir -p "$WORK/noyq"; rm -f "$WORK/noyq"/*
for b in bash env printf grep sed tail head column script jq cat tr awk cut rm; do
  r="$(command -v "$b" 2>/dev/null)"; case "$r" in /*) ln -sf "$r" "$WORK/noyq/$b";; esac
done
ln -sf "$WORK/bin/terraform" "$WORK/noyq/terraform"
OUT="$( ( cd "$WORK/cwd" && printf 'y\n' | PATH="$WORK/noyq" PLAN_JSON="$P_ONE" bash scripts/approve.sh tfplan 2>&1 ); echo "rc=$?" )"
hasnt "rc=0" "$OUT" "CASE 6: without yq it must NOT no-op into exit 0"
hasnt "nothing to approve here" "$OUT" "CASE 6b: and it did NOT take the no-op path (rc!=0 alone would pass on ANY crash)"

# CASE 7 — INPUT=<path> is honoured, so a CI pipeline can point at its own file
mkdir -p "$WORK/cwd/inputs"
printf 'execution:\n  humanInteraction: false\n' > "$WORK/cwd/inputs/ci.yaml"
printf 'execution:\n  humanInteraction: true\n' > "$WORK/cwd/inputs/input.example.yaml"
OUT="$( ( cd "$WORK/cwd" && printf '' | PATH="$WORK/bin" INPUT=inputs/ci.yaml PLAN_JSON="$P_ONE" bash scripts/approve.sh tfplan 2>&1 ); echo "rc=$?" )"
has "rc=0" "$OUT" "CASE 7: INPUT=<path> selects THAT file's humanInteraction"

# ---------------------------------------------------------------------------
# `decommission` — PRD.md:325 "apply the lifecycle.delete:true set with the
# U8 guard". The module count is already driven by the resolved intent (DL-16,
# O-03), so a decommission IS a plan+apply; what this task adds is refusing to
# run when there is nothing to decommission, refusing a config `terraform plan`
# would reject, and naming the levels before anything is applied.
cp "$ROOT/scripts/decommission.sh" "$WORK/cwd/scripts/decommission.sh" 2>/dev/null || true
mk_console() { printf '"%s"' "$(printf '%s' "$1" | sed 's/"/\\"/g')" > "$WORK/console.json"; CONSOLE_OUT="$(cat "$WORK/console.json")"; export CONSOLE_OUT; }
run_decom() { # -> stdout, rc
  ( cd "$WORK/cwd" && PATH="$WORK/bin" CONSOLE_OUT="$CONSOLE_OUT" bash scripts/decommission.sh "$@" </dev/null 2>&1 ); echo "rc=$?"
}
# THE BARE `lifecycle_resolved` MAP, NOT retain.sh's {resolved,requires}
# WRAPPER. These fixtures were first written in the wrapper shape, and every
# one of them then parsed as a valid object whose entries were "resolved" and
# "requires" -- so `.value.delete` was null throughout, no conflict matched,
# no level matched, and all three cases collapsed into "nothing to
# decommission". A fixture in the wrong shape does not fail loudly; it answers
# a different question and looks like a verdict. `decommission.sh` asks
# console for `jsonencode(local.lifecycle_resolved)` directly, so that is what
# these must be.
RESOLVED_NONE='{"network":{"create":true,"delete":false,"intent":"present"},"aks":{"create":true,"delete":false,"intent":"present"}}'
RESOLVED_ONE='{"network":{"create":true,"delete":false,"intent":"present"},"aks":{"create":false,"delete":true,"intent":"decommission"}}'
RESOLVED_CONFLICT='{"aks":{"create":true,"delete":true,"intent":"conflict"}}'

# CASE 8 — NOTHING TO DECOMMISSION IS A REFUSAL, NOT A SILENT SUCCESS.
# `retain.sh` learned this (its F1): a state-changing task that exits 0 having
# done nothing reads to the operator exactly like one that worked.
mkinput true
mk_console "$RESOLVED_NONE"
OUT="$(run_decom)"
hasnt "rc=0" "$OUT" "CASE 8: no level with delete:true => refuses"
has "lifecycle" "$OUT" "CASE 8b: and tells the operator which key to set"
hasnt "$P_R67_TASK_PLAN" "$OUT" "CASE 8c: and it refuses BEFORE delegating (rc!=0 alone is satisfied by a CRASH on a missing plan.sh -- the same shape CASE 11/12/18e fix by name, applied to three cases and not to these two)"
case "$(cat "$CALL_LOG")" in *"$P_R67_APPLY"*) bad "CASE 8c: and applies nothing";; *) ok "CASE 8c: and applies nothing";; esac

# CASE 9 — a DL-16 conflict is refused, for the reason retain.sh records:
# `terraform console` evaluates locals only, so it does NOT run the validation
# resource, and this script would otherwise act on a config `plan` REJECTS.
mk_console "$RESOLVED_CONFLICT"
OUT="$(run_decom)"
hasnt "rc=0" "$OUT" "CASE 9: a create&&delete conflict is refused"
has "conflict" "$OUT" "CASE 9b: and names it"
hasnt "$P_R67_TASK_PLAN" "$OUT" "CASE 9c: and it refuses BEFORE delegating (see CASE 8c)"

# CASE 10 — with a real decommission set it NAMES the levels before acting
mk_console "$RESOLVED_ONE"
OUT="$(run_decom --dry-run)"
has "aks" "$OUT" "CASE 10: the decommission set is named"
hasnt "$P_R67_NETWORK" "$OUT" "CASE 10b: and a level that is NOT being decommissioned is not listed"

# CASE 11 — --dry-run STOPS BEFORE DELEGATING. The first version of this case
# only asserted that no `apply` reached the stub, and it SURVIVED mutation:
# with the --dry-run branch removed the script ran on to scripts/plan.sh, which
# does not exist in this sandbox, so bash failed and the stub was never asked
# to apply. The case passed for the wrong reason -- "apply did not happen"
# was true because the delegation CRASHED, not because --dry-run stopped it.
# Assert the delegation never STARTS, which is what --dry-run actually claims.
case "$(cat "$CALL_LOG")" in *"$P_R67_APPLY"*) bad "CASE 11: --dry-run must not apply";; *) ok "CASE 11: --dry-run applies nothing";; esac
hasnt "$P_R67_TASK_PLAN" "$OUT" "CASE 11b: and --dry-run does not even reach the plan/up delegation"
has "dry-run" "$OUT" "CASE 11c: and says it stopped there"

# CASE 12 — THE DELEGATION ITSELF, WHICH CARRIES THE ENTIRE SAFETY ARGUMENT.
# THESE WERE HOLLOW AND A REVIEW PROVED IT BY EXECUTION. The sandbox contained
# no scripts/plan.sh, so `bash scripts/plan.sh` exited 127 and NOTHING after it
# ever ran. Measured: deleting BOTH delegations -- leaving a script that prints
# the level names and exits 0 having destroyed nothing -- left this suite at
# 23/0; and replacing the up.sh call with `terraform apply -auto-approve`,
# which bypasses U8 and the U6 walk outright, ALSO left it at 23/0 while
# printing "CASE 13: decommission never calls apply itself".
# CASE 12's `has "task plan"` was matching the ECHO in decommission.sh, not the
# CALL. This is the identical "passed for the wrong reason" shape fixed one
# case earlier in CASE 11 -- the fix was applied to one case and not to the two
# beside it, which is exactly what R-30 says to grep for.
# REAL STUBS, so the delegation is observable.
cat > "$WORK/cwd/scripts/plan.sh" <<'PSTUB'
#!/usr/bin/env bash
echo "DELEGATED plan.sh" >> "${CALL_LOG:-/dev/null}"
exit "${PLAN_RC:-0}"
PSTUB
cat > "$WORK/cwd/scripts/up.sh" <<'USTUB'
#!/usr/bin/env bash
echo "DELEGATED up.sh" >> "${CALL_LOG:-/dev/null}"
exit "${UP_RC:-0}"
USTUB
chmod +x "$WORK/cwd/scripts/plan.sh" "$WORK/cwd/scripts/up.sh"
run_decom_env() { # VAR=val ... -> stdout, rc
  ( cd "$WORK/cwd" && PATH="$WORK/bin" CONSOLE_OUT="$CONSOLE_OUT" env "$@" bash scripts/decommission.sh </dev/null 2>&1 ); echo "rc=$?"
}

: > "$CALL_LOG"
mk_console "$RESOLVED_ONE"
OUT="$(run_decom_env PLAN_RC=0 UP_RC=0)"
has "DELEGATED plan.sh" "$(cat "$CALL_LOG")" "CASE 12: it actually INVOKES scripts/plan.sh"
has "DELEGATED up.sh" "$(cat "$CALL_LOG")" "CASE 12b: and scripts/up.sh"
check "CASE 12c: in that order — plan BEFORE up" \
  "$(grep -n 'DELEGATED' "$CALL_LOG" | sed -n '1p' | cut -d: -f2-)" "DELEGATED plan.sh"
has "rc=0" "$OUT" "CASE 12d: and a clean delegation succeeds"

# CASE 12e — A FAILING plan ABORTS BEFORE up IS REACHED. Planning is what
# decides what will be destroyed; running `up` after a failed plan would apply
# whatever stale plan happened to be on disk.
: > "$CALL_LOG"
OUT="$(run_decom_env PLAN_RC=3)"
hasnt "rc=0" "$OUT" "CASE 12e: a failing plan aborts"
hasnt "DELEGATED up.sh" "$(cat "$CALL_LOG")" "CASE 12f: and up is NEVER reached"

# CASE 12g — a failing `up` is reported as ABORTED, not as a completed teardown
: > "$CALL_LOG"
OUT="$(run_decom_env UP_RC=1)"
hasnt "rc=0" "$OUT" "CASE 12g: a refused/failed up is a failure here too"
has "ABORTED" "$OUT" "CASE 12h: and says nothing was destroyed"

# CASE 13 — it NEVER calls terraform apply ITSELF, on a run that COMPLETES the
# delegation. The old version could not tell "never called apply" from "died
# before it could".
: > "$CALL_LOG"
OUT="$(run_decom_env PLAN_RC=0 UP_RC=0)"
case "$(cat "$CALL_LOG")" in
  *"DELEGATED up.sh"*) : ;;
  *) bad "CASE 13: PRECONDITION — the delegation must have completed";;
esac
case "$(cat "$CALL_LOG")" in *"$P_R67_APPLY"*) bad "CASE 13: decommission must not call apply itself";; *) ok "CASE 13: decommission never calls apply itself (on a COMPLETED delegation)";; esac

# CASE 14 — an unreadable console payload FAILS CLOSED
CONSOLE_OUT=""; export CONSOLE_OUT
OUT="$(run_decom)"
hasnt "rc=0" "$OUT" "CASE 14: an unreadable lifecycle payload fails closed"

# CASE 15 — PLAN_OUT IS HONOURED (round-1 F4). The Taskfile's `approve`
# description promised this override and nothing read it, so an operator using
# PLAN_OUT=plans/prod.tfplan reviewed `tfplan` -- a different, possibly stale
# plan from the one `task up` would apply -- with no warning. The fixture uses
# a NON-DEFAULT name, because a case pointing at `tfplan` passes either way.
mkinput true
cp "$WORK/cwd/tfplan" "$WORK/cwd/other.tfplan"
rm -f "$WORK/cwd/tfplan"
OUT="$( cd "$WORK/cwd" && printf 'q\n' | PATH="$WORK/bin" PLAN_OUT=other.tfplan PLAN_JSON="$P_ONE" \
        script -qec "bash scripts/approve.sh" /dev/null 2>&1 | tr -d '\r' )"
has "other.tfplan" "$OUT" "CASE 15: PLAN_OUT selects THAT plan file"
hasnt "$P_R67_NO_SAVED_PLAN" "$OUT" "CASE 15b: and it is not looking for the default tfplan"
touch "$WORK/cwd/tfplan"

# CASE 16 — A RENAMED LIFECYCLE KEY IS A SHAPE ERROR, NOT "nothing to
# decommission" (round-1 F9). Without the shape assertion a future rename in
# lifecycle.tf (`delete` -> `destroy`) still parses, selects nothing, and sends
# the operator to edit a config that is already correct.
mk_console '{"aks":{"create":false,"destroy":true,"intent":"decommission"}}'
OUT="$(run_decom)"
hasnt "rc=0" "$OUT" "CASE 16: a renamed key is refused"
has "SHAPE" "$OUT" "CASE 16b: and it is reported as a shape/code mismatch"
hasnt "$P_R67_SET_LIFECYCLE_DELETE_TRUE" "$OUT" "CASE 16c: and does NOT send the operator to edit a correct config"

# CASE 17 — the full-converge warning is PRESENT. PRD.md:325 says "the
# delete:true set", but this applies the whole plan, so `present` levels may be
# created or updated in the same run (round-1 F6). The operator is told.
mk_console "$RESOLVED_ONE"
OUT="$(run_decom --dry-run)"
has "WHOLE plan" "$OUT" "CASE 17: it warns that the whole plan is applied"
has "confirmDestroy" "$OUT" "CASE 17b: and that unattended runs need confirmDestroy (round-1 F13)"

# ---------------------------------------------------------------------------
# CASE 18 — THE TASKFILE BODIES THEMSELVES (round-2 F1). Everything above runs
# `bash scripts/...` directly, so the two targets THIS ITEM EXISTS TO ADD had
# ZERO coverage of their `cmds:`. Measured by review: replacing the `approve`
# body with `true`, the `decommission` body with `true`, or the `approve` body
# with `bash scripts/plan.sh` left EVERY suite green.
# That is this repo's oldest recurring gap, twice recorded.
# CASE 24 in tests/test_m07_up.sh: "exactly how M-06 shipped a Taskfile that
# silently ignored INPUT= and swallowed -- -target=x".
# CASE 31 in tests/test_m05_tasks.sh: "a path typo in Taskfile.yml's cmds would
# have passed all of them ... fixed there for one task and reintroduced here
# for the second". Both were cited by line number until R-49; the first had by then
# drifted onto an unrelated assertion about a NUL-addressed destroy. O-06 adds the first new targets
# since, and did not apply the lesson. go-task CLI args set template VARIABLES,
# not env vars, and `--` args vanish unless the body references {{.CLI_ARGS}} —
# wiring no script-level test can see.
TASK_BIN="$(command -v task 2>/dev/null)"
if [ -z "$TASK_BIN" ]; then
  ok "CASE 18: SKIPPED — go-task not on PATH (wiring unverified, NOT verified-good)"
else
  TP="$WORK/taskproj"; rm -rf "$TP"; mkdir -p "$TP/scripts" "$TP/inputs"
  cp "$ROOT/Taskfile.yml" "$TP/Taskfile.yml"
  cp "$ROOT/scripts/approve.sh" "$ROOT/scripts/decommission.sh" "$TP/scripts/"
  printf 'execution:\n  humanInteraction: false\n' > "$TP/inputs/input.example.yaml"
  printf 'execution:\n  humanInteraction: false\n' > "$TP/inputs/ci.yaml"
  touch "$TP/tfplan"
  mkdir -p "$WORK/tbin"; rm -f "$WORK/tbin"/*
  # `rm` and `script` for the same reason as $WORK/bin above (round-3 F7):
  # the lesson was applied to one of this file's two stub lists, not both.
  for b in bash env printf grep sed tail head column jq yq cat tr awk cut sh rm script; do
    r="$(command -v "$b" 2>/dev/null)"; case "$r" in /*) ln -sf "$r" "$WORK/tbin/$b";; esac
  done
  ln -sf "$TASK_BIN" "$WORK/tbin/task"; ln -sf "$WORK/bin/terraform" "$WORK/tbin/terraform"
  _task() { ( cd "$TP" && env -i PATH="$WORK/tbin" HOME="$WORK" CALL_LOG="$CALL_LOG" \
                CONSOLE_OUT="${CONSOLE_OUT:-}" PLAN_JSON="$P_ONE" "$TASK_BIN" "$@" </dev/null 2>&1 ); }

  # (a) `task approve` reaches approve.sh's OWN output, not a go-task error
  OUT="$(_task approve)"
  has "humanInteraction" "$OUT" "CASE 18: 'task approve' actually reaches scripts/approve.sh"

  # (b) `task approve` NEVER plans — Taskfile.yml promises "it only REVIEWS"
  : > "$CALL_LOG"; _task approve >/dev/null 2>&1
  case "$(cat "$CALL_LOG")" in *"$P_R67_PLAN"*|*"$P_R67_PLAN_OUT"*) bad "CASE 18b: 'task approve' must never plan";; *) ok "CASE 18b: 'task approve' never plans";; esac

  # (c) {{.CLI_ARGS}} really flows: -- --dry-run must reach decommission.sh
  mk_console "$RESOLVED_ONE"
  OUT="$(_task decommission -- --dry-run)"
  has "dry-run" "$OUT" "CASE 18c: 'task decommission -- --dry-run' passes the flag through"
  has "aks" "$OUT" "CASE 18d: and names the decommission set"

  # (d) a bogus flag is REFUSED through the task, not silently dropped
  # ASSERT THE REFUSAL MESSAGE, not merely a non-zero rc (round-3 F4). With
  # {{.CLI_ARGS}} deleted -- the very defect this case claims to detect -- the
  # flag is silently dropped, the un-flagged run then dies on a missing
  # scripts/plan.sh, and `rc!=0` was satisfied by the CRASH. Same shape as
  # CASE 11/12 in this file.
  OUT="$(_task decommission -- --bogus)"
  has "unknown argument" "$OUT" "CASE 18e: a bogus flag is REFUSED by name through the task"

  # (e) INPUT= is a go-task VARIABLE, not an env var — the exact M-06 defect.
  # The two files differ, so reading the wrong one is observable.
  # DISCRIMINATING TEXT, not a word that appears in BOTH outcomes (round-3 F3).
  # This asserted `has "humanInteraction"` -- which the TTY-REFUSAL message also
  # contains ("U7 routes non-interactive runs through
  # execution.humanInteraction: false"). Measured: deleting `env: INPUT:` from
  # the task left the suite at 50/0, because reading the WRONG file produced a
  # refusal that still matched. The two outcomes must not share the oracle.
  printf 'execution:\n  humanInteraction: true\n' > "$TP/inputs/input.example.yaml"
  OUT="$(_task approve INPUT=inputs/ci.yaml)"
  has "nothing to approve here" "$OUT" "CASE 18f: INPUT= reaches approve.sh through the task (no-op text, not the refusal)"
  has "inputs/ci.yaml" "$OUT" "CASE 18g: and the no-op names THAT file"

  # CASE 18h — INPUT= on `decommission` too; the same env line was unproven
  # there (round-3 F3, mutant G).
  printf 'execution:\n  humanInteraction: true\n' > "$TP/inputs/dec.yaml"
  mk_console "$RESOLVED_ONE"
  OUT="$(_task decommission INPUT=inputs/dec.yaml -- --dry-run)"
  has "inputs/dec.yaml" "$OUT" "CASE 18h: INPUT= reaches decommission.sh through the task"

  # CASE 18i — PLAN_OUT REACHES approve.sh THROUGH THE TASK (round-3 F1, HIGH).
  # The target shipped without `env: PLAN_OUT:`, so `task approve
  # PLAN_OUT=other.tfplan` reviewed `tfplan` while `task up PLAN_OUT=...`
  # applied the other file. BOTH files must exist with DIFFERENT content, or
  # the case passes whichever one is read.
  printf 'execution:\n  humanInteraction: true\n' > "$TP/inputs/input.example.yaml"
  touch "$TP/other.tfplan"
  OUT="$(_task approve PLAN_OUT=other.tfplan)"
  has "other.tfplan" "$OUT" "CASE 18i: PLAN_OUT reaches approve.sh through the task"
  # CASE 18j — DISCRIMINATING NOW (round-4 F5). It asserted `hasnt "no saved
  # plan"`, which passed even under the mutant that broke 18i, because $TP
  # always contains a `tfplan` for the fallback to find. Removing the default
  # makes the absence of that message mean something: it appears IFF the
  # fallback happened.
  mv "$TP/tfplan" "$TP/tfplan.hidden"
  OUT="$(_task approve PLAN_OUT=other.tfplan)"
  hasnt "$P_R67_NO_SAVED_PLAN" "$OUT" "CASE 18j: and with NO default tfplan present it still finds PLAN_OUT"
  mv "$TP/tfplan.hidden" "$TP/tfplan"

  # CASE 18k — PLAN_OUT REACHES decommission's CHILDREN (round-4 F2). The env
  # line was added on this target with no case naming it: removing it left the
  # suite at 54/0. Measured with echoing stubs, the override is silently
  # dropped and BOTH children fall back to `tfplan` -- clobbering the saved
  # plan the operator may be holding, then applying it.
  cat > "$TP/scripts/plan.sh" <<'PSTUB'
#!/usr/bin/env bash
echo "PLAN_SH_SAW=[${PLAN_OUT:-<unset>}]"
PSTUB
  cat > "$TP/scripts/up.sh" <<'USTUB'
#!/usr/bin/env bash
echo "UP_SH_SAW=[${PLAN_OUT:-<unset>}]"
USTUB
  chmod +x "$TP/scripts/plan.sh" "$TP/scripts/up.sh"
  mk_console "$RESOLVED_ONE"
  OUT="$(_task decommission PLAN_OUT=teardown.tfplan)"
  has "PLAN_SH_SAW=[teardown.tfplan]" "$OUT" "CASE 18k: PLAN_OUT reaches decommission's plan.sh"
  has "UP_SH_SAW=[teardown.tfplan]" "$OUT" "CASE 18l: and its up.sh"
  rm -f "$TP/scripts/plan.sh" "$TP/scripts/up.sh"
fi

# CASE 19 — THE NO-OP PATH STILL CLEARS A STALE TARGETS FILE (round-2 F3).
# Round 1 moved the targets-clear above the U7 no-op; nothing asserted it, and
# moving it back left every suite green. `up.sh` decides between an atomic and
# a targeted apply by whether `<plan>.targets` exists, so a file surviving from
# an earlier --partial run is a previous selection waiting to be applied.
mkinput false
printf 'module.stale.ghost\n' > "$WORK/cwd/tfplan.targets"
OUT="$(run_approve_pipe '')"
has "rc=0" "$OUT" "CASE 19: the no-op still succeeds"
[ -e "$WORK/cwd/tfplan.targets" ] \
  && bad "CASE 19b: and a STALE targets file is removed on the no-op path" \
  || ok "CASE 19b: and a STALE targets file is removed on the no-op path"

# CASE 20 — THE COMPLETION MESSAGE DOES NOT OVERCLAIM (round-2 F6). Round 1
# reworded it because "complete — the marked levels have been destroyed" is an
# outcome this script cannot observe: a level already gone yields a no-change
# plan that `up` applies happily. Nothing asserted the new wording, so
# reverting to the overclaim left the suite green.
mkinput true
mk_console "$RESOLVED_ONE"
: > "$CALL_LOG"
OUT="$(run_decom_env PLAN_RC=0 UP_RC=0)"
hasnt "$P_R67_HAVE_BEEN_DESTROYED" "$OUT" "CASE 20: the final message does not claim an outcome it cannot observe"
has "may have" "$OUT" "CASE 20b: and says the plan MAY have destroyed nothing"

echo "test_o06_routing: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
