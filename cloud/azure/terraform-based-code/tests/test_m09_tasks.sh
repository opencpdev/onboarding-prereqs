#!/usr/bin/env bash
# =============================================================================
# tests/test_m09_tasks.sh — shell test for M-09's `refresh` and `destroy` tasks
# (scripts/refresh.sh, scripts/destroy.sh). Tracker M-09: "`refresh` +
# `destroy` tasks", dep M-03, Acceptance **"drift refresh; teardown"**.
# PRD §13 lists them as `refresh` and `destroy` (whole state).
#
# THE DESIGN BOTH TASKS REST ON: neither re-implements the U8 destroy gate.
# Each builds a PLAN in its own mode (`-refresh-only` / `-destroy`) and hands
# it to `scripts/up.sh`, which already carries the gate — the one a long series
# of review rounds hardened, each closing one more route to an ungated apply.
# No ROUTE count is given here: the records disagree — seven in
# tracker-status.md's M-07 row, eight in commit db3f6b3 — while both give
# twelve review rounds. This sentence also cited `up.sh` by line number for a
# scope decision made "after nine review rounds"; M-10 retired that figure from
# the note being quoted and the line number drifted onto an unrelated
# error-message line, so R-49 removed the citation rather than re-pointing it.
# Five successive attempts to state a number here were each wrong in a
# different way, one of them RAISING the claim while appearing to drop it, and
# the last of them citing a quotation that no longer existed. The enumeration
# lives in that M-07 row.
# A second copy of that logic is the single most dangerous thing this item
# could contain, so the tests below assert DELEGATION, not a re-implementation.
#
# THE HAZARD THAT DICTATES THE PLAN FILENAMES: `scripts/up.sh` applies whatever
# `PLAN_OUT` names, defaulting to `tfplan`. If `destroy` wrote its plan there,
# an interrupted `task destroy` would leave a DESTROY plan at the path a later
# `task up` applies — turning a routine apply into a teardown. Each task
# therefore uses its own file (`refresh.tfplan`, `destroy.tfplan`, both covered
# by .gitignore's `*.tfplan`), and CASES 6 and 14 assert that a pending
# `tfplan` is neither written nor disturbed. (This cited CASE 12 for a round;
# CASE 12 is OpenTofu compatibility and the rc-0 arms, and says nothing about
# `tfplan`. check_refs.py verifies that a cited CASE EXISTS, not that it says
# what the citing comment claims — that half is still on the author.)
#
# DISK-CHEAP (M-02's lesson): no case copies the project. Stub PATHs hold the
# stubs plus symlinked real binaries — withholding one the case is not about
# produces a FALSE NEGATIVE, which cost an hour in M-06.
#
# NO ASSERTION USES A PIPELINE (R-34): `printf | grep -q` under `pipefail`
# returns 141 when grep exits first and printf takes SIGPIPE, so the assertion
# fails while the string is present.
#
# Usage: bash tests/test_m09_tasks.sh
# =============================================================================
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

pass=0
fail=0
skipped=0
check() {
  local desc="$1" result="$2"
  if [ "$result" -eq 0 ]; then echo "PASS: $desc"; pass=$((pass + 1))
  else echo "FAIL: $desc"; fail=$((fail + 1)); fi
}
skip_check() { skipped=$((skipped + 1)); echo "SKIP: $1"; }
die() { echo "FATAL: $*" >&2; exit 99; }

has() { [[ $1 == *"$2"* ]]; }
file_has() {
  local c=''
  [ -r "$1" ] || die "file_has: cannot read '$1'"
  IFS= read -r -d '' 2>/dev/null c < "$1"
  [[ $c == *"$2"* ]]
}

# ---- a minimal scratch project ----------------------------------------------
# scratch_project <dir> <init: yes|providers|no> <confirmDestroy: true|false>
scratch_project() {
  local d="$1" init="$2" cd_="$3"
  rm -rf "$d"; mkdir -p "$d/scripts" "$d/inputs"
  for s in refresh.sh destroy.sh up.sh; do
    [ -f "$SELF_DIR/scripts/$s" ] && cp "$SELF_DIR/scripts/$s" "$d/scripts/$s"
  done
  printf 'terraform {\n  required_version = ">= 1.7.0"\n}\n' > "$d/versions.tf"
  printf 'execution:\n  humanInteraction: false\n  confirmDestroy: %s\n' "$cd_" \
    > "$d/inputs/input.example.yaml"
  case "$init" in
    yes)       mkdir -p "$d/.terraform"; : > "$d/.terraform/terraform.tfstate" ;;
    providers) mkdir -p "$d/.terraform" ;;
    no)        : ;;
  esac
  return 0
}

# ---- stubs -------------------------------------------------------------------
# make_stubs <dir> <iac: terraform|tofu|none> <planrc: 2|0|1|1w|130|slow>
#
#   2  — the default: something to do (drift found / resources to destroy).
#   0  — NOTHING to do. Both scripts have an rc-0 arm ("no drift", "nothing to
#        destroy") and no test executed it: the stub exited 2 unconditionally,
#        so replacing both `0)` arms with `exit 77` left the suite fully green.
#
#   130  — exits 130 directly, as a plan killed by a signal does. This is the
#          ONLY falsifier of the `PLAN_RC >= 128` arm, and for a reason worth
#          stating precisely: under a real Ctrl-C that arm is NOT the code
#          under test — the shell's INT trap fires first and exits 130 before
#          the arm is reached (measured). The arm covers the residual case
#          where the CHILD is signalled but the shell is not, e.g. terraform
#          being OOM-killed. Do not "upgrade" this into a signal test and
#          delete the arm's coverage; they guard different things.
#   slow — WRITES the -out file and then lingers, so a signal can be delivered
#          while the plan exists on disk. The only way to exercise the INT/TERM
#          trap: an interrupted run is otherwise unreachable from a test, and
#          the trap was carried as "reasoned, not measured" until this existed.
#   1w — WRITES the -out file and THEN fails. terraform can leave a partial
#        artifact behind, and it is the only shape under which the failure
#        arm's `rm -f` is reachable at all: with `1` the stub never writes, so
#        removing the cleanup changed nothing and read as an equivalent mutant.
#
# `plan` honours `-out=` and records its MODE, so the tests can assert that
# `refresh` planned in refresh-only mode and `destroy` in destroy mode — the
# thing that distinguishes these two tasks from each other and from `task plan`.
# `show -json` then reports a destroy for a destroy plan and no changes for a
# refresh plan, which is what drives up.sh's U8 gate.
make_stubs() {
  # DEFAULT 2 — "there is something to do" — which is what every call site
  # without an explicit mode has always meant. It read `${3:-0}` while no `0`
  # branch existed, so the default fell through to the `exit 2` else-arm; the
  # moment a `0` branch was added it captured every one of those call sites and
  # silently flipped them to "nothing to do". The literal was harmless until it
  # wasn't, which is the argument for naming the default you actually intend.
  local d="$1" iac="$2" planrc="${3:-2}"
  rm -rf "$d"; mkdir -p "$d"
  CALLS="$d/../calls.log"; : > "$CALLS"
  ALL_CALLS="$d/../all_calls.log"; : >> "$ALL_CALLS"

  local real
  # `sleep` is here for the `slow` mode, which is what makes the INT/TERM trap
  # testable at all. Without it the stub could not linger, the run completed
  # before a signal could be delivered, and the interrupt case failed for a
  # reason that had nothing to do with the trap — the withheld-binary false
  # negative this suite's header warns about, produced by my own fixture.
  for b in rm jq yq cat bash head sed grep sleep; do
    real="$(command -v "$b")" || die "make_stubs: no $b on PATH to link"
    ln -sf "$real" "$d/$b"
  done

  if [ "$iac" != "none" ]; then
    {
      printf '#!/bin/bash\n'
      # SIGNAL-REALISTIC. Real terraform catches SIGINT/SIGTERM, reports the
      # interrupt and exits NON-ZERO. The stub previously ignored signals: on
      # SIGINT its `sleep` died, it carried on to `exit 2`, and the script saw
      # a SUCCESSFUL plan and applied — which read as "Ctrl-C does not cancel a
      # destroy". That was the stub, not the script, and believing it would
      # have sent me chasing a defect that does not exist.
      printf 'trap %s INT\n' "'echo \"Interrupt received.\" >&2; exit 130'"
      printf 'trap %s TERM\n' "'echo \"Terminated.\" >&2; exit 143'"
      printf 'printf "%%s | %%s | %%s\\n" "$PWD" "${0##*/}" "$*" >> %s\n' "$CALLS"
      printf 'printf "%%s | %%s | %%s\\n" "$PWD" "${0##*/}" "$*" >> %s\n' "$ALL_CALLS"
      printf 'case "$1" in\n'
      printf '  plan)\n'
      printf '    OUT=""; MODE="apply"; DETAILED=0\n'
      printf '    for a in "$@"; do\n'
      printf '      case "$a" in\n'
      printf '        -out=*) OUT="${a#-out=}" ;;\n'
      printf '        -destroy) MODE="destroy" ;;\n'
      printf '        -refresh-only) MODE="refresh" ;;\n'
      printf '        -detailed-exitcode) DETAILED=1 ;;\n'
      printf '      esac\n'
      printf '    done\n'
      if [ "$planrc" = "slow" ]; then
        printf '    [ -n "$OUT" ] && echo "$MODE" > "$OUT"\n'
        printf '    sleep 20; exit 2 ;;\n'
      elif [ "$planrc" = "130" ]; then
        printf '    echo "Interrupt received." >&2; exit 130 ;;\n'
      elif [ "$planrc" = "0" ]; then
        printf '    echo "Plan mode: $MODE"\n'
        printf '    [ -n "$OUT" ] && echo "$MODE" > "$OUT"\n'
        printf '    exit 0 ;;\n'
      elif [ "$planrc" = "1" ]; then
        printf '    echo "Error: planning failed" >&2; exit 1 ;;\n'
      elif [ "$planrc" = "1w" ]; then
        printf '    [ -n "$OUT" ] && echo "$MODE" > "$OUT"\n'
        printf '    echo "Error: planning failed after writing" >&2; exit 1 ;;\n'
      else
        printf '    echo "Plan mode: $MODE"\n'
        printf '    [ -n "$OUT" ] && echo "$MODE" > "$OUT"\n'
        # WITHOUT `-detailed-exitcode` a successful plan exits 0 whatever it
        # found — that is the whole reason the flag exists. The stub exited 2
        # unconditionally, so removing the flag from either script changed
        # nothing and both survived: on the destroy path that means printing
        # "nothing to destroy — the state is already empty" immediately before
        # handing a full teardown to the gate.
        printf '    [ "$DETAILED" = "1" ] && exit 2\n'
        printf '    exit 0 ;;\n'
      fi
      printf '  show)\n'
      printf '    M="apply"; [ -f "$3" ] && M="$(cat "$3")"\n'
      printf '    if [ "$M" = "destroy" ]; then\n'
      printf '      echo %s\n' "'{\"format_version\":\"1.2\",\"resource_changes\":[{\"address\":\"module.aks.azurerm_kubernetes_cluster.this\",\"change\":{\"actions\":[\"delete\"]}}]}'"
      printf '    else\n'
      # DERIVED, not assumed: a refresh-only plan OMITS `resource_changes`
      # entirely — with no drift AND with drift, where the changes appear under
      # `resource_drift` instead. Measured with real terraform 1.15.8. The
      # ABSENCE is the load-bearing fact; an earlier version of this comment
      # also listed the document's keys and got the list wrong, which added a
      # false claim without adding anything the code relies on. The stub
      # previously emitted `"resource_changes":[]`, a shape terraform does not
      # produce; up.sh handles the absent key (M-07's round-4 fix), but the
      # suite was testing a fiction.
      printf '      echo %s\n' "'{\"format_version\":\"1.2\",\"applyable\":true,\"complete\":true}'"
      printf '    fi ;;\n'
      printf '  apply) echo "Apply complete!" ; exit 0 ;;\n'
      printf '  *) exit 0 ;;\n'
      printf 'esac\n'
    } > "$d/$iac"
    chmod +x "$d/$iac"
  fi
}

run_task() {  # run_task <script> <projdir> <stubdir> [args...] -> OUT, RC
  local script="$1" proj="$2" stub="$3"; shift 3
  OUT="$(cd "$proj" && env -i PATH="$stub" HOME="$WORK" \
        /bin/bash "scripts/$script" "$@" </dev/null 2>&1)"
  RC=$?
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
P_R67_OUT_TFPLAN='-out=tfplan '
SAMPLE_R67_OUT_TFPLAN='<-out=tfplan >'
P_R67_FAILED='FAILED'
SAMPLE_R67_FAILED='<FAILED>'
P_R67_DESTROY_AUTO_APPROVE='destroy -auto-approve'
SAMPLE_R67_DESTROY_AUTO_APPROVE='<destroy -auto-approve>'
P_R67_INPUT_FILE_INPUTS_INPUT_EX='input_file=inputs/input.example.yaml'
SAMPLE_R67_INPUT_FILE_INPUTS_INPUT_EX='<input_file=inputs/input.example.yaml>'
P_R67_NO_SAVED_PLAN='no saved plan'
SAMPLE_R67_NO_SAVED_PLAN='<no saved plan>'
P_R67_NOT_YET_BUILT='not yet built'
SAMPLE_R67_NOT_YET_BUILT='<not yet built>'
P_R67_PLAN='plan'
SAMPLE_R67_PLAN='<plan>'
P_R67_APPLY='| apply'
SAMPLE_R67_APPLY='<| apply>'
case "$SAMPLE_R67_OUT_TFPLAN" in *"$P_R67_OUT_TFPLAN"*) check "WITNESS: P_R67_OUT_TFPLAN still matches the string it forbids (SAMPLE_R67_OUT_TFPLAN)" 0;; *) check "WITNESS: P_R67_OUT_TFPLAN still matches the string it forbids (SAMPLE_R67_OUT_TFPLAN)" 1;; esac
case "$SAMPLE_R67_FAILED" in *"$P_R67_FAILED"*) check "WITNESS: P_R67_FAILED still matches the string it forbids (SAMPLE_R67_FAILED)" 0;; *) check "WITNESS: P_R67_FAILED still matches the string it forbids (SAMPLE_R67_FAILED)" 1;; esac
case "$SAMPLE_R67_DESTROY_AUTO_APPROVE" in *"$P_R67_DESTROY_AUTO_APPROVE"*) check "WITNESS: P_R67_DESTROY_AUTO_APPROVE still matches the string it forbids (SAMPLE_R67_DESTROY_AUTO_APPROVE)" 0;; *) check "WITNESS: P_R67_DESTROY_AUTO_APPROVE still matches the string it forbids (SAMPLE_R67_DESTROY_AUTO_APPROVE)" 1;; esac
case "$SAMPLE_R67_INPUT_FILE_INPUTS_INPUT_EX" in *"$P_R67_INPUT_FILE_INPUTS_INPUT_EX"*) check "WITNESS: P_R67_INPUT_FILE_INPUTS_INPUT_EX still matches the string it forbids (SAMPLE_R67_INPUT_FILE_INPUTS_INPUT_EX)" 0;; *) check "WITNESS: P_R67_INPUT_FILE_INPUTS_INPUT_EX still matches the string it forbids (SAMPLE_R67_INPUT_FILE_INPUTS_INPUT_EX)" 1;; esac
case "$SAMPLE_R67_NO_SAVED_PLAN" in *"$P_R67_NO_SAVED_PLAN"*) check "WITNESS: P_R67_NO_SAVED_PLAN still matches the string it forbids (SAMPLE_R67_NO_SAVED_PLAN)" 0;; *) check "WITNESS: P_R67_NO_SAVED_PLAN still matches the string it forbids (SAMPLE_R67_NO_SAVED_PLAN)" 1;; esac
case "$SAMPLE_R67_NOT_YET_BUILT" in *"$P_R67_NOT_YET_BUILT"*) check "WITNESS: P_R67_NOT_YET_BUILT still matches the string it forbids (SAMPLE_R67_NOT_YET_BUILT)" 0;; *) check "WITNESS: P_R67_NOT_YET_BUILT still matches the string it forbids (SAMPLE_R67_NOT_YET_BUILT)" 1;; esac
case "$SAMPLE_R67_PLAN" in *"$P_R67_PLAN"*) check "WITNESS: P_R67_PLAN still matches the string it forbids (SAMPLE_R67_PLAN)" 0;; *) check "WITNESS: P_R67_PLAN still matches the string it forbids (SAMPLE_R67_PLAN)" 1;; esac
case "$SAMPLE_R67_APPLY" in *"$P_R67_APPLY"*) check "WITNESS: P_R67_APPLY still matches the string it forbids (SAMPLE_R67_APPLY)" 0;; *) check "WITNESS: P_R67_APPLY still matches the string it forbids (SAMPLE_R67_APPLY)" 1;; esac


# =============================================================================
# CASES: 1-15 — the case set this file declares. check_refs.py asserts that the
# banners it finds EQUAL this set, so a `# CASE n —` the author did not intend
# is a LOUD mismatch rather than a silently-minted extra definition. Scoped
# honestly: that holds for files the checker SCANS (tests/*.sh, scripts/*.sh)
# and for declarations, honoured only for files on its DECLARING_SUITES
# allowlist. Update it when you add or remove a case.

# CASE 1 — refresh plans in REFRESH-ONLY mode. This is what makes it a drift
# refresh rather than a plan: without the flag it would build an ordinary
# change plan and hand it to up.sh, which would then offer to APPLY it.
# =============================================================================
P="$WORK/p1"; scratch_project "$P" yes false
make_stubs "$WORK/bin1" terraform
run_task refresh.sh "$P" "$WORK/bin1"
check "refresh succeeds" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "-refresh-only" \
  && check "refresh plans with -refresh-only" 0 \
  || check "refresh plans with -refresh-only" 1
# AND IT REACHES THE APPLY. The acceptance clause is a DRIFT REFRESH — state
# actually reconciled — and the plan alone reconciles nothing. This was
# asserted only indirectly (rc 0, plus "up: " in the output) while the destroy
# side had four direct `apply` assertions: mirrored code, unmirrored coverage,
# the class CASE 15's sweep exists to abolish.
file_has "$WORK/calls.log" "apply" \
  && check "refresh reaches the apply, so the drift is reconciled" 0 \
  || check "refresh reaches the apply, so the drift is reconciled" 1
file_has "$WORK/calls.log" "-destroy" \
  && check "refresh does NOT plan in destroy mode" 1 \
  || check "refresh does NOT plan in destroy mode" 0

# CASE 2 — and it DELEGATES to up.sh rather than applying by itself. The whole
# point: up.sh carries the U8 gate, and a
# second copy of it here would be the most dangerous thing in this item.
# =============================================================================
has "$OUT" "up: " && check "refresh delegates to scripts/up.sh" 0 \
                  || check "refresh delegates to scripts/up.sh" 1
# up.sh's prompt says "apply the saved plan", which is generic; refresh labels
# what is actually being approved. Deleting the label left the suite green.
has "$OUT" "STATE update only" \
  && check "refresh labels the approval as state-only" 0 \
  || check "refresh labels the approval as state-only" 1

# CASE 3 — destroy plans in DESTROY mode.
# =============================================================================
P="$WORK/p3"; scratch_project "$P" yes true
make_stubs "$WORK/bin3" terraform
run_task destroy.sh "$P" "$WORK/bin3"
file_has "$WORK/calls.log" "-destroy" \
  && check "destroy plans with -destroy" 0 \
  || check "destroy plans with -destroy" 1
has "$OUT" "up: " && check "destroy delegates to scripts/up.sh" 0 \
                  || check "destroy delegates to scripts/up.sh" 1

# CASE 4 — and with confirmDestroy:true it reaches the apply.
# =============================================================================
check "destroy with confirmDestroy:true succeeds" \
  "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "apply" \
  && check "destroy reaches the apply" 0 \
  || check "destroy reaches the apply" 1

# CASE 5 — U8 STILL GOVERNS, through the delegation. humanInteraction:false and
# confirmDestroy:false must fail fast — a `destroy` task that bypassed its own
# gate would be the worst possible defect in this repo.
# =============================================================================
P="$WORK/p5"; scratch_project "$P" yes false
make_stubs "$WORK/bin5" terraform
run_task destroy.sh "$P" "$WORK/bin5"
check "destroy with confirmDestroy:false FAILS (U8)" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "apply" \
  && check "a refused destroy does NOT apply" 1 \
  || check "a refused destroy does NOT apply" 0
# THE REFUSAL'S OWN WORDS. `has "$OUT" "confirmDestroy"` was satisfied by
# up.sh's UNCONDITIONAL status line (`up: execution.humanInteraction=...
# execution.confirmDestroy=...`), which prints on successful runs too — so the
# assertion could not tell a refusal from a status echo.
has "$OUT" "set execution.confirmDestroy: true to allow it" \
  && check "the refusal names the setting that permits it" 0 \
  || check "the refusal names the setting that permits it" 1
# AND THE REFUSED PLAN IS GONE. up.sh consumes the plan only after approval,
# so a U8-refused destroy left `destroy.tfplan` on disk — and
# `task up PLAN_OUT=destroy.tfplan` applies it verbatim, tearing down from a
# plan built against older state once confirmDestroy is flipped later.
[ -f "$P/destroy.tfplan" ] \
  && check "a U8-REFUSED destroy leaves no plan file behind" 1 \
  || check "a U8-REFUSED destroy leaves no plan file behind" 0

# CASE 6 — NEITHER TASK TOUCHES `tfplan`. up.sh applies whatever PLAN_OUT
# names, defaulting to `tfplan`, so a destroy plan written there would be
# applied by the next `task up`. Asserted for the pending-plan case too: an
# existing tfplan must survive both tasks untouched.
# =============================================================================
P="$WORK/p6"; scratch_project "$P" yes true
echo "PENDING APPLY PLAN" > "$P/tfplan"
make_stubs "$WORK/bin6" terraform
run_task destroy.sh "$P" "$WORK/bin6"
[ -f "$P/tfplan" ] && file_has "$P/tfplan" "PENDING APPLY PLAN" \
  && check "destroy leaves a pending tfplan untouched" 0 \
  || check "destroy leaves a pending tfplan untouched" 1
file_has "$WORK/calls.log" "-out=destroy.tfplan" \
  && check "destroy writes its own plan file" 0 \
  || check "destroy writes its own plan file" 1

P="$WORK/p6b"; scratch_project "$P" yes false
echo "PENDING APPLY PLAN" > "$P/tfplan"
make_stubs "$WORK/bin6b" terraform
run_task refresh.sh "$P" "$WORK/bin6b"
[ -f "$P/tfplan" ] && file_has "$P/tfplan" "PENDING APPLY PLAN" \
  && check "refresh leaves a pending tfplan untouched" 0 \
  || check "refresh leaves a pending tfplan untouched" 1
file_has "$WORK/calls.log" "-out=refresh.tfplan" \
  && check "refresh writes its own plan file" 0 \
  || check "refresh writes its own plan file" 1

# CASE 7 — a FAILING plan fails the task, in both modes. Without this the task
# would hand a missing or stale plan file to up.sh.
# =============================================================================
P="$WORK/p7"; scratch_project "$P" yes true
make_stubs "$WORK/bin7" terraform 1
run_task destroy.sh "$P" "$WORK/bin7"
check "a failing destroy-plan FAILS the task" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "apply" \
  && check "a failing destroy-plan does NOT apply" 1 \
  || check "a failing destroy-plan does NOT apply" 0
# THE TASK'S OWN DIAGNOSIS. Without the catch-all arm the run still fails, but
# downstream in up.sh — which reports "no saved plan ... run: task plan", and
# `task plan` builds an APPLY plan. Wrong advice after a failed teardown, and
# both assertions above stayed green through it.
has "$OUT" "plan exited" \
  && check "the failure is diagnosed by destroy, not by up.sh" 0 \
  || check "the failure is diagnosed by destroy, not by up.sh" 1
has "$OUT" "$P_R67_NO_SAVED_PLAN" \
  && check "it does NOT mis-advise 'task plan' after a failed destroy" 1 \
  || check "it does NOT mis-advise 'task plan' after a failed destroy" 0
# (An "a failed destroy-plan leaves no plan file behind" assertion stood here
# and was DELETED in round 11 as structurally vacuous: the `1` stub fails
# WITHOUT ever writing its -out file, so the plan can never exist and no
# mutation of destroy.sh can fire the assertion. The non-vacuous twin is the
# `1w` fixture below, whose stub writes the artifact and then fails — which is
# the only shape that makes the refusal arm's `rm -f` reachable at all.)

# The same, for a plan that WRITES its artifact and then fails — the only
# shape in which the failure arm's cleanup is reachable. A partial destroy
# plan left on disk is not applied by anything today, so this is hygiene
# rather than a live hazard; it is asserted so that stays true if something
# later starts reading that path.
P="$WORK/p7c"; scratch_project "$P" yes true
make_stubs "$WORK/bin7c" terraform 1w
run_task destroy.sh "$P" "$WORK/bin7c"
check "a plan that writes THEN fails still FAILS the task" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
[ -f "$P/destroy.tfplan" ] \
  && check "the partially-written destroy plan is removed" 1 \
  || check "the partially-written destroy plan is removed" 0

P="$WORK/p7b"; scratch_project "$P" yes false
make_stubs "$WORK/bin7b" terraform 1
run_task refresh.sh "$P" "$WORK/bin7b"
check "a failing refresh-plan FAILS the task" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "plan exited" \
  && check "the refresh failure is diagnosed by refresh, not by up.sh" 0 \
  || check "the refresh failure is diagnosed by refresh, not by up.sh" 1

# CASE 8 — terraform's own error is surfaced, not hidden behind a summary.
# =============================================================================
has "$OUT" "planning failed" \
  && check "the plan's own error reaches the operator" 0 \
  || check "the plan's own error reaches the operator" 1

# CASE 9 — preconditions, named in this repo's terms rather than relayed.
# =============================================================================
P="$WORK/p9a"; scratch_project "$P" no false
make_stubs "$WORK/bin9a" terraform
run_task refresh.sh "$P" "$WORK/bin9a"
check "refresh with no .terraform fails" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "task install" && check "it names 'task install'" 0 \
                          || check "it names 'task install'" 1
P="$WORK/p9b"; scratch_project "$P" providers true
make_stubs "$WORK/bin9b" terraform
run_task destroy.sh "$P" "$WORK/bin9b"
check "destroy with no backend fails" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "task init" && check "it names 'task init'" 0 \
                       || check "it names 'task init'" 1
# AND IT REFUSES BEFORE PLANNING. Deleting destroy's own backend guard left
# both assertions above green, because up.sh has one too and says "task init"
# as well — so the task still failed, having first built and written a DESTROY
# PLAN on a tree that cannot be applied. The guard's value is refusing early,
# and that is what has to be asserted.
file_has "$WORK/calls.log" "$P_R67_PLAN" \
  && check "a backend-less destroy does NOT even plan" 1 \
  || check "a backend-less destroy does NOT even plan" 0
# (An "and writes no plan file" assertion stood here and was DELETED in round
# 7. With destroy's backend guard removed only the "does NOT even plan" line
# above fires; this one stayed green because the up.sh-failure arm deletes the
# plan, so it read the cleanup rather than the guard. Its twin in the CASE 15
# sweep had already been removed for the same reason, and that sweep's comment
# claimed it was gone everywhere while this copy survived.)

# CASE 10 — a missing scripts/up.sh fails loudly rather than silently skipping
# the gate. This is the delegation's single point of failure.
# =============================================================================
P="$WORK/p10"; scratch_project "$P" yes true
rm -f "$P/scripts/up.sh"
make_stubs "$WORK/bin10" terraform
run_task destroy.sh "$P" "$WORK/bin10"
check "a missing up.sh FAILS the destroy" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "apply" \
  && check "a missing up.sh does NOT apply" 1 \
  || check "a missing up.sh does NOT apply" 0
has "$OUT" "M-07" && check "the failure names the row that owns up.sh" 0 \
                  || check "the failure names the row that owns up.sh" 1

# CASE 11 — positional arguments are refused rather than silently dropped, in
# both tasks. `task destroy -- -target=x` must not quietly become a full
# teardown; targeted work is M-10/U5, which now exists as its own tasks.
# =============================================================================
P="$WORK/p11"; scratch_project "$P" yes true
make_stubs "$WORK/bin11" terraform
run_task destroy.sh "$P" "$WORK/bin11" -target=module.network
check "destroy refuses a positional argument" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
# AND THE REFUSAL POINTS AT THE TASKS THAT NOW EXIST. This message said
# targeted work was "not yet built" until M-10 built it; the rewording was
# unfalsifiable because both versions contain "M-10".
has "$OUT" "task up:" \
  && check "the refusal points at the up:<level> tasks" 0 \
  || check "the refusal points at the up:<level> tasks" 1
has "$OUT" "$P_R67_NOT_YET_BUILT" \
  && check "and does NOT still say targeting is unbuilt" 1 \
  || check "and does NOT still say targeting is unbuilt" 0
file_has "$WORK/calls.log" "$P_R67_PLAN" \
  && check "a refused destroy does NOT even plan" 1 \
  || check "a refused destroy does NOT even plan" 0

P="$WORK/p11b"; scratch_project "$P" yes false
make_stubs "$WORK/bin11b" terraform
run_task refresh.sh "$P" "$WORK/bin11b" -target=module.network
check "refresh refuses a positional argument" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
# AND IT POINTS AT THE TASKS THAT NOW EXIST — the refresh half of the same gap
# the destroy case ABOVE covers. Reverting refresh.sh to "not yet built" left
# every suite green until this existed.
has "$OUT" "task up:" \
  && check "the refresh refusal points at the up:<level> tasks" 0 \
  || check "the refresh refusal points at the up:<level> tasks" 1
has "$OUT" "$P_R67_NOT_YET_BUILT" \
  && check "and refresh does NOT still say targeting is unbuilt" 1 \
  || check "and refresh does NOT still say targeting is unbuilt" 0

# (The MISSING-INPUT fixtures that stood here — one per task, and asymmetric:
# three assertions on destroy, two on refresh — moved into the CASE 15 sweep in
# round 11. The asymmetry was not cosmetic: the message assertion existed only
# on the destroy side, so deleting refresh's `"$INPUT" does not exist` text
# survived the whole battery.)

# (The refresh half of the same guard stood here, and its banner claimed to
# have closed the mirrored-code/unmirrored-coverage class. It had not: it
# carried two of destroy's three assertions, and the missing one was the
# message. Both halves are now in the CASE 15 sweep, which is the only
# structure that makes the claim true rather than asserted.)

# refresh's up.sh-failure arm, reached with humanInteraction:true and no tty:
# up.sh refuses to prompt, and the plan it was handed must not survive.
P="$WORK/p11e"; scratch_project "$P" yes false
printf 'execution:\n  humanInteraction: true\n  confirmDestroy: false\n' \
  > "$P/inputs/input.example.yaml"
make_stubs "$WORK/bin11e" terraform
run_task refresh.sh "$P" "$WORK/bin11e"
check "refresh fails when up.sh cannot prompt" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
# up.sh's OWN exit code, not a flattened 1: a caller must be able to tell a
# refusal from a broken run, which M-11's CI wiring will depend on. Asserted
# with a STUB up.sh exiting a distinctive code, because the real one exits 1
# for the reachable failures — against which `exit 1` and `exit "$UP_RC"` are
# indistinguishable, and the mutation survived.
P="$WORK/p11f"; scratch_project "$P" yes false
printf '#!/bin/bash\necho "stub up.sh refusing"\nexit 42\n' > "$P/scripts/up.sh"
chmod +x "$P/scripts/up.sh"
make_stubs "$WORK/bin11f" terraform
run_task refresh.sh "$P" "$WORK/bin11f"
[ "$RC" -eq 42 ] && check "up.sh's exit code is propagated, not collapsed" 0 \
                 || check "up.sh's exit code is propagated, not collapsed" 1
[ -f "$P/refresh.tfplan" ] \
  && check "a non-1 up.sh failure also drops the plan" 1 \
  || check "a non-1 up.sh failure also drops the plan" 0

# THE SAME, ON DESTROY. Asserting this on refresh alone is precisely the
# mirrored-code-unmirrored-coverage mistake this round exists to fix, and I
# made it again here before the battery caught it.
P="$WORK/p11g"; scratch_project "$P" yes true
printf '#!/bin/bash\necho "stub up.sh refusing"\nexit 42\n' > "$P/scripts/up.sh"
chmod +x "$P/scripts/up.sh"
make_stubs "$WORK/bin11g" terraform
run_task destroy.sh "$P" "$WORK/bin11g"
[ "$RC" -eq 42 ] && check "destroy propagates up.sh's exit code too" 0 \
                 || check "destroy propagates up.sh's exit code too" 1

# (THE `setsid` INTERRUPT FIXTURE THAT STOOD HERE WAS DELETED in round 9, and
# how it failed is worth more than the fixture was. It could not tell a
# delivered signal from NO signal: replacing its `kill` with `:` left the suite
# at 160/0 — because with no signal the run simply completes, up.sh applies the
# full destroy, and up.sh CONSUMES the plan, so "an INTERRUPTED destroy leaves
# no plan file behind" passed by reading the consumption rather than the trap.
# The only observable difference was wall-clock. That is the exact class this
# file documents twice elsewhere, and it had been sitting in the fixture whose
# whole purpose was to prove the trap.
#
# It was also redundant: it detected nothing its twin in the CASE 15 sweep does
# not. The twin is immune to the same mutation because it asserts the EXIT
# STATUS (128+signo) as well as the plan file — removing both sweep kills fails
# 12 assertions. `setsid` was the root cause: it double-forks and orphans the
# child, so `wait` returns 0 and the status could never be asserted. The sweep
# uses job control (`set -m`) instead, and says so.)

# CASE 12 — OpenTofu compatibility (hard rule), and no binary at all fails.
# =============================================================================
P="$WORK/p12"; scratch_project "$P" yes true
make_stubs "$WORK/bin12" none
run_task destroy.sh "$P" "$WORK/bin12"
check "no terraform and no tofu => destroy fails" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"

P="$WORK/p12b"; scratch_project "$P" yes true
make_stubs "$WORK/bin12b" tofu
run_task destroy.sh "$P" "$WORK/bin12b"
check "tofu alone is sufficient for destroy" \
  "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "| tofu | plan" \
  && check "the destroy plan actually ran under tofu" 0 \
  || check "the destroy plan actually ran under tofu" 1

# CASE 12 (continued) — THE rc-0 ARMS, which no test executed. A plan with
# nothing to do is an ordinary outcome for both tasks, and each has a branch
# saying so; the stub exited 2 unconditionally, so both branches could be
# replaced with `exit 77` and the suite stayed green.
P="$WORK/p12c"; scratch_project "$P" yes false
make_stubs "$WORK/bin12c" terraform 0
run_task refresh.sh "$P" "$WORK/bin12c"
check "refresh with NO drift succeeds" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
has "$OUT" "no drift" && check "refresh says there is no drift" 0 \
                      || check "refresh says there is no drift" 1

P="$WORK/p12d"; scratch_project "$P" yes true
make_stubs "$WORK/bin12d" terraform 0
run_task destroy.sh "$P" "$WORK/bin12d"
check "destroy with an EMPTY state succeeds" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
has "$OUT" "nothing to destroy" \
  && check "destroy says there is nothing to destroy" 0 \
  || check "destroy says there is nothing to destroy" 1

# CASE 13 — THE TASKS, not just the scripts. go-task drops `--` arguments
# unless the body references {{.CLI_ARGS}} — the defect review found in both
# M-06's and M-07's Taskfiles, because every case drove the script directly.
# =============================================================================
TASK_BIN="$(command -v task 2>/dev/null)"
if [ -z "$TASK_BIN" ]; then
  # ONE SKIP PER ASSERTION THAT DOES NOT RUN. This branch declared 3 while
  # the taken branch runs 11, so a go-task-less runner saw a footer
  # reporting 3 skips while 8 further assertions silently did not run —
  # the footer's whole purpose is to stop skips reading as evidence.
  # Derived from the taken branch, not typed from memory.
  skip_check "task refresh succeeds (go-task not on PATH)"
  skip_check "task destroy with the DEFAULT input is refused by U8 (go-task not on PATH)"
  skip_check "it is U8 that refuses the default-input destroy (go-task not on PATH)"
  skip_check "task destroy INPUT=<path> reads THAT file (U8 permits) (go-task not on PATH)"
  skip_check "the named input reaches the PLANNER (go-task not on PATH)"
  skip_check "it does NOT fall back to the default input (go-task not on PATH)"
  skip_check "task refresh INPUT=<path> succeeds (go-task not on PATH)"
  skip_check "the named input reaches the refresh PLANNER (go-task not on PATH)"
  skip_check "refresh does NOT fall back to the default input (go-task not on PATH)"
  skip_check "task destroy -- -target=x is REFUSED (go-task not on PATH)"
  skip_check "a refused task destroy does NOT plan (go-task not on PATH)"
else
  P="$WORK/p13"; scratch_project "$P" yes false
  cp "$SELF_DIR/Taskfile.yml" "$P/Taskfile.yml"
  make_stubs "$WORK/bin13" terraform
  ln -sf "$TASK_BIN" "$WORK/bin13/task"
  OUT="$(cd "$P" && env -i PATH="$WORK/bin13" HOME="$WORK" \
        "$TASK_BIN" refresh </dev/null 2>&1)"
  RC=$?
  check "task refresh succeeds" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"

  # INPUT THROUGH THE TASK, asserted by behaviour rather than by argv. This is
  # the gap that hid a silent unattended teardown: `task destroy INPUT=x` sets
  # a go-task VARIABLE, not an environment variable, so the script read the
  # DEFAULT input — and up.sh reads execution.confirmDestroy from the same
  # variable, so U8 permitted a destroy the operator's own file forbade. The
  # two inputs differ ONLY in confirmDestroy, so nothing weaker separates them.
  # NO permissive.yaml here: this arm is the control showing the DEFAULT input
  # refuses. Writing one made the pair read as though this arm chose between
  # two files, when only the arm below does.
  P="$WORK/p13i"; scratch_project "$P" yes false
  cp "$SELF_DIR/Taskfile.yml" "$P/Taskfile.yml"
  make_stubs "$WORK/bin13i" terraform
  ln -sf "$TASK_BIN" "$WORK/bin13i/task"
  OUT="$(cd "$P" && env -i PATH="$WORK/bin13i" HOME="$WORK" \
        "$TASK_BIN" destroy </dev/null 2>&1)"
  RC=$?
  check "task destroy with the DEFAULT input is refused by U8" \
    "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
  # THE REFUSAL, not merely a non-zero rc — any unrelated failure in this arm
  # (a Taskfile typo, a binary missing from the stub PATH) would otherwise read
  # as a U8 refusal. The same weakness CASE 5 already had corrected.
  has "$OUT" "set execution.confirmDestroy: true to allow it" \
    && check "it is U8 that refuses the default-input destroy" 0 \
    || check "it is U8 that refuses the default-input destroy" 1

  P="$WORK/p13j"; scratch_project "$P" yes false
  cp "$SELF_DIR/Taskfile.yml" "$P/Taskfile.yml"
  printf 'execution:\n  humanInteraction: false\n  confirmDestroy: true\n' \
    > "$P/inputs/permissive.yaml"
  make_stubs "$WORK/bin13j" terraform
  ln -sf "$TASK_BIN" "$WORK/bin13j/task"
  OUT="$(cd "$P" && env -i PATH="$WORK/bin13j" HOME="$WORK" \
        "$TASK_BIN" destroy INPUT=inputs/permissive.yaml </dev/null 2>&1)"
  RC=$?
  check "task destroy INPUT=<path> reads THAT file (U8 permits)" \
    "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
  file_has "$WORK/calls.log" "input_file=inputs/permissive.yaml" \
    && check "the named input reaches the PLANNER" 0 \
    || check "the named input reaches the PLANNER" 1
  file_has "$WORK/calls.log" "$P_R67_INPUT_FILE_INPUTS_INPUT_EX" \
    && check "it does NOT fall back to the default input" 1 \
    || check "it does NOT fall back to the default input" 0

  # THE REFRESH TWIN of the INPUT pair above. `task refresh INPUT=x` resolves
  # terraform variables from x; without the passthrough it refreshed state
  # using a file nobody named — the same defect as destroy's, one blast radius
  # smaller, and it survived because only destroy's half was asserted.
  P="$WORK/p13r"; scratch_project "$P" yes false
  cp "$SELF_DIR/Taskfile.yml" "$P/Taskfile.yml"
  printf 'execution:\n  humanInteraction: false\n  confirmDestroy: false\n' \
    > "$P/inputs/other.yaml"
  make_stubs "$WORK/bin13r" terraform
  ln -sf "$TASK_BIN" "$WORK/bin13r/task"
  OUT="$(cd "$P" && env -i PATH="$WORK/bin13r" HOME="$WORK" \
        "$TASK_BIN" refresh INPUT=inputs/other.yaml </dev/null 2>&1)"
  RC=$?
  check "task refresh INPUT=<path> succeeds" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
  file_has "$WORK/calls.log" "input_file=inputs/other.yaml" \
    && check "the named input reaches the refresh PLANNER" 0 \
    || check "the named input reaches the refresh PLANNER" 1
  file_has "$WORK/calls.log" "$P_R67_INPUT_FILE_INPUTS_INPUT_EX" \
    && check "refresh does NOT fall back to the default input" 1 \
    || check "refresh does NOT fall back to the default input" 0

  P="$WORK/p13b"; scratch_project "$P" yes true
  cp "$SELF_DIR/Taskfile.yml" "$P/Taskfile.yml"
  make_stubs "$WORK/bin13b" terraform
  ln -sf "$TASK_BIN" "$WORK/bin13b/task"
  OUT="$(cd "$P" && env -i PATH="$WORK/bin13b" HOME="$WORK" \
        "$TASK_BIN" destroy -- -target=module.network </dev/null 2>&1)"
  RC=$?
  check "task destroy -- -target=x is REFUSED" \
    "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
  file_has "$WORK/calls.log" "$P_R67_PLAN" \
    && check "a refused task destroy does NOT plan" 1 \
    || check "a refused task destroy does NOT plan" 0
fi

# CASE 15 — THE SYMMETRY SWEEP. Every guard below exists in BOTH scripts, and
# twice now they were asserted against only one: round 2 found four
# refresh-side guards unfalsifiable, round 3 found six more plus one in the
# reverse direction (destroy's providers guard). Patching case by case produced
# that twice, so the symmetry is STRUCTURAL here — each fixture runs against
# both tasks.
#
# SCOPED HONESTLY, because the first version of this sentence claimed that a
# guard added to one script and not the other "now fails a test", and round 4
# falsified it: the claim holds only for guards someone remembers to put INSIDE
# this loop, and the Taskfile layer was not in it at all — which is exactly how
# `refresh`'s {{.CLI_ARGS}} stayed unfalsifiable while destroy's was caught.
# The task bodies are now driven here too. The loop reduces the class; it does
# not abolish it, and saying otherwise is how it came back the second time.
#
# `destroy` needs confirmDestroy:true to reach a success path; `refresh` does
# not care. That is the only asymmetry, and it is a parameter rather than a
# reason to split the cases apart again.
# =============================================================================
plan_file_for() { case "$1" in refresh) echo "refresh.tfplan" ;; *) echo "destroy.tfplan" ;; esac; }
cd_for()        { case "$1" in refresh) echo "false" ;; *) echo "true" ;; esac; }

for t in refresh destroy; do
  PF="$(plan_file_for "$t")"; CD="$(cd_for "$t")"; B="$WORK/sweep_$t"

  P="$WORK/sw_${t}_np"; scratch_project "$P" no "$CD"
  make_stubs "$B" terraform
  run_task "$t.sh" "$P" "$B"
  check "[$t] no .terraform => fails" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
  has "$OUT" "task install" && check "[$t] it names 'task install'" 0 \
                            || check "[$t] it names 'task install'" 1
  # AND EXACTLY ONE REMEDY. The guard's own comment says it earns its place by
  # naming the RIGHT remedy first — so that is the property to assert, and it
  # is the sole detector of the guard's `exit 1`. Deleting that exit leaves the
  # run failing anyway (no `.terraform/` implies no backend state, so the next
  # guard always fires), which is why every other assertion stayed green and
  # why an earlier version of this suite recorded the survivor as an
  # unassertable redundancy. It was not unassertable; it was unasserted.
  has "$OUT" "task init" \
    && check "[$t] the providers failure does NOT also name 'task init'" 1 \
    || check "[$t] the providers failure does NOT also name 'task init'" 0

  P="$WORK/sw_${t}_nb"; scratch_project "$P" providers "$CD"
  make_stubs "$B" terraform
  run_task "$t.sh" "$P" "$B"
  check "[$t] no backend => fails" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
  has "$OUT" "task init" && check "[$t] it names 'task init'" 0 \
                         || check "[$t] it names 'task init'" 1
  file_has "$WORK/calls.log" "$P_R67_PLAN" \
    && check "[$t] a backend-less run does NOT plan" 1 \
    || check "[$t] a backend-less run does NOT plan" 0
  # (An "and writes no plan file" assertion is deliberately absent here AND in
  # CASE 9: it stayed green under the guard's own removal, because up.sh
  # deletes the plan after applying. It was reading the consumption, not the
  # guard. The "does NOT plan" line above is the real detector. This comment
  # used to say "removed from the destroy side", which read as if the deletion
  # were complete while CASE 9 still carried a live copy — it does not now.)

  P="$WORK/sw_${t}_nu"; scratch_project "$P" yes "$CD"
  rm -f "$P/scripts/up.sh"
  make_stubs "$B" terraform
  run_task "$t.sh" "$P" "$B"
  check "[$t] a missing up.sh FAILS" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
  has "$OUT" "M-07" && check "[$t] it names the row that owns up.sh" 0 \
                    || check "[$t] it names the row that owns up.sh" 1
  # AND IT REFUSES BEFORE PLANNING, which is the guard's whole stated value and
  # was the one precondition of the three without this line. Deleting the
  # guard's `exit 1` left the suite at 162/0 while the script went on to build
  # and ANNOUNCE a full teardown before failing on the missing up.sh.
  file_has "$WORK/calls.log" "$P_R67_PLAN" \
    && check "[$t] a missing up.sh means it does NOT even plan" 1 \
    || check "[$t] a missing up.sh means it does NOT even plan" 0

  P="$WORK/sw_${t}_nobin"; scratch_project "$P" yes "$CD"
  make_stubs "$B" none
  run_task "$t.sh" "$P" "$B"
  check "[$t] no terraform and no tofu => fails" \
    "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
  # AND IT FAILS AT THE BINARY CHECK, with guidance. A permissive arm that
  # set IAC="terraform" anyway still failed — later, when the missing binary
  # broke the plan — so "it fails" alone could not tell the guard from its
  # absence. The install hint is what pins it.
  #
  # A "does NOT reach the planner" assertion sat here too and was
  # STRUCTURALLY VACUOUS: in this fixture no stub binary exists, so nothing
  # can ever append to calls.log and no mutation could fire it. The comment
  # above it claimed it as half the detector set, which made the coverage look
  # twice as strong as it was.
  has "$OUT" "install terraform" \
    && check "[$t] the no-binary failure offers install guidance" 0 \
    || check "[$t] the no-binary failure offers install guidance" 1

  P="$WORK/sw_${t}_tofu"; scratch_project "$P" yes "$CD"
  make_stubs "$B" tofu
  run_task "$t.sh" "$P" "$B"
  check "[$t] tofu alone is sufficient" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
  file_has "$WORK/calls.log" "| tofu | plan" \
    && check "[$t] the plan actually ran under tofu" 0 \
    || check "[$t] the plan actually ran under tofu" 1

  # THE rc-2 ARM: the last thing the operator reads before the gate. Its rc-0
  # sibling got coverage last round and this did not — and it is also what
  # makes `-detailed-exitcode` falsifiable, since without the flag the stub
  # exits 0 and the script announces the WRONG outcome.
  P="$WORK/sw_${t}_rc2"; scratch_project "$P" yes "$CD"
  make_stubs "$B" terraform
  run_task "$t.sh" "$P" "$B"
  if [ "$t" = "destroy" ]; then
    has "$OUT" "DESTROYS everything in the state" \
      && check "[$t] the rc-2 arm warns what is about to happen" 0 \
      || check "[$t] the rc-2 arm warns what is about to happen" 1
    has "$OUT" "nothing to destroy" \
      && check "[$t] it does NOT announce an empty state" 1 \
      || check "[$t] it does NOT announce an empty state" 0
  else
    has "$OUT" "DRIFT FOUND" \
      && check "[$t] the rc-2 arm reports drift" 0 \
      || check "[$t] the rc-2 arm reports drift" 1
    has "$OUT" "no drift" \
      && check "[$t] it does NOT announce 'no drift' when there is drift" 1 \
      || check "[$t] it does NOT announce 'no drift' when there is drift" 0
  fi
  # AND A SUCCESSFUL RUN SAYS NOTHING ABOUT FAILURE. Deleting the
  # `if [ "$UP_RC" -ne 0 ]` test gives a run that applies successfully, prints
  # "FAILED — scripts/up.sh exited 0", exits 0 — and scored 162/0.
  has "$OUT" "$P_R67_FAILED" \
    && check "[$t] a SUCCESSFUL run does not announce a failure" 1 \
    || check "[$t] a SUCCESSFUL run does not announce a failure" 0

  # THE PLAN INVOCATION ITSELF, pinned as one string. A bare
  # `file_has "-input=false"` scans the WHOLE log and was satisfied by up.sh's
  # own `apply -input=false`, so dropping the flag from the PLAN survived. The
  # mode and both flags are asserted together, in order, against the plan line.
  if [ "$t" = "destroy" ]; then
    PLAN_ARGV="| terraform | plan -destroy -input=false -detailed-exitcode"
  else
    PLAN_ARGV="| terraform | plan -refresh-only -input=false -detailed-exitcode"
  fi
  file_has "$WORK/calls.log" "$PLAN_ARGV" \
    && check "[$t] the plan is invoked with its mode and both flags" 0 \
    || check "[$t] the plan is invoked with its mode and both flags" 1
  # AND THE INPUT FILE IT WAS TOLD TO USE. PLAN_ARGV stops at
  # `-detailed-exitcode`, and the announced-vs-real comparison below is the
  # script against ITSELF — so dropping `-var input_file=` from both the echo
  # and the command survived everything outside the go-task branch, leaving the
  # property unproven on any runner without go-task installed.
  file_has "$WORK/calls.log" "-var input_file=inputs/input.example.yaml" \
    && check "[$t] the plan is told which input file to read" 0 \
    || check "[$t] the plan is told which input file to read" 1
  # AND THE ANNOUNCED COMMAND IS THAT COMMAND — pinned against the REAL argv
  # read back from the call log, not against a prefix. Pinning the prefix
  # covered only as far as `-detailed-exitcode`, so two drifts survived:
  # dropping ` -var input_file=...` from the echo (one of the exact omissions
  # the fix claimed to close), and echoing `-out=tfplan` while writing
  # `destroy.tfplan` — an operator-facing lie about the very filename this
  # item's hazard narrative is built on.
  REAL_ARGV=''
  while IFS= read -r _l; do
    case "$_l" in *"| terraform | plan "*) REAL_ARGV="${_l#*| terraform | }" ;; esac
  done < "$WORK/calls.log"
  [ -n "$REAL_ARGV" ] \
    && check "[$t] the call log holds a plan invocation to compare against" 0 \
    || check "[$t] the call log holds a plan invocation to compare against" 1
  has "$OUT" "$REAL_ARGV" \
    && check "[$t] the announced command matches the one run, in full" 0 \
    || check "[$t] the announced command matches the one run, in full" 1

  # THE PLAIN PLAN-FAILURE ARM. The sweep carried `1w` (writes then fails) but
  # not `1`, so refresh's `exit 1` in the catch-all was unfalsifiable while
  # destroy's was caught — without it a failed refresh-plan falls THROUGH into
  # up.sh, which then reports "no saved plan ... run: task plan", advice that
  # builds an apply plan.
  P="$WORK/sw_${t}_1"; scratch_project "$P" yes "$CD"
  make_stubs "$B" terraform 1
  run_task "$t.sh" "$P" "$B"
  check "[$t] a failing plan FAILS the task" \
    "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
  has "$OUT" "plan exited" \
    && check "[$t] the failure is diagnosed by the task itself" 0 \
    || check "[$t] the failure is diagnosed by the task itself" 1
  has "$OUT" "$P_R67_NO_SAVED_PLAN" \
    && check "[$t] it does NOT fall through to up.sh's advice" 1 \
    || check "[$t] it does NOT fall through to up.sh's advice" 0
  # TERRAFORM'S OWN ERROR TEXT, not just this task's summary of it. This began
  # as a refresh-only assertion in CASE 8 and review round 7 measured the cost
  # of that: appending `2>/dev/null` to DESTROY's plan invocation survived the
  # whole suite, while the identical mutation on refresh was caught — the
  # silently-swallowed error was unfalsifiable on the more destructive of the
  # two tasks. It is parameterised here for the reason the sweep exists.
  has "$OUT" "planning failed" \
    && check "[$t] the plan's own error reaches the operator" 0 \
    || check "[$t] the plan's own error reaches the operator" 1

  # THE MISSING-INPUT GUARD, on both tasks and with its MESSAGE asserted. This
  # guard sat outside the sweep until round 11, asserted in full on destroy and
  # only half on refresh — and the consequence was measurable: deleting the
  # `"$INPUT" does not exist` text from refresh.sh survived the entire battery.
  # A guard that fires with the wrong message is the failure mode this guard
  # exists to prevent, since without it a typo'd INPUT= surfaces as a raw
  # terraform variable error after a plan has already been built.
  P="$WORK/sw_${t}_input"; scratch_project "$P" yes "$CD"
  rm -f "$P/inputs/input.example.yaml"
  make_stubs "$B" terraform
  run_task "$t.sh" "$P" "$B"
  check "[$t] a missing input file FAILS" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
  # THE FILENAME AND THE OWNER, not just the phrase. Greping `does not exist`
  # asserted neither: rewriting the message to drop "$INPUT" scored 162/0, and
  # scripts/up.sh emits the same sentence apart from its owner prefix — which
  # is precisely the difference this assertion now exploits — so the old one
  # could not tell which script had refused. This was round-11 finding 4's
  # overclaiming-name defect, reintroduced inside the fixture written to close
  # round-11 finding 3.
  has "$OUT" "$t: FAILED — the input file \"inputs/input.example.yaml\" does not exist" \
    && check "[$t] the missing-input failure NAMES the file, and owns it" 0 \
    || check "[$t] the missing-input failure NAMES the file, and owns it" 1
  file_has "$WORK/calls.log" "$P_R67_PLAN" \
    && check "[$t] a missing input file means it does NOT even plan" 1 \
    || check "[$t] a missing input file means it does NOT even plan" 0

  # INVOKED FROM INSIDE scripts/, a real operator path and the last
  # unfalsifiable branch in either script. Both resolve PROJECT_DIR from
  # $BASH_SOURCE, and `${BASH_SOURCE[0]%/*}` returns the string UNCHANGED when
  # it holds no slash (measured: `destroy.sh` stays `destroy.sh`, where
  # `scripts/destroy.sh` yields `scripts`) — so `cd scripts && bash destroy.sh`
  # needs the `_src_dir="."` fallback. Deleting that fallback left the whole
  # suite green, because every other fixture invokes the scripts as
  # `scripts/<name>.sh`. What the mutant actually does, measured rather than
  # reasoned: `$_src_dir` stays `destroy.sh`, so the script runs
  # `cd destroy.sh/..` — "Not a directory" — and exits 2. The failing component
  # is the SCRIPT NAME standing in for a directory, not a wrong base.
  P="$WORK/sw_${t}_cwd"; scratch_project "$P" yes "$CD"
  make_stubs "$B" terraform
  OUT="$(cd "$P/scripts" && env -i PATH="$B" HOME="$WORK" \
        /bin/bash "$t.sh" </dev/null 2>&1)"; RC=$?
  [ "$RC" -eq 0 ] \
    && check "[$t] runs when invoked from inside scripts/ (no slash in \$0)" 0 \
    || check "[$t] runs when invoked from inside scripts/ (no slash in \$0)" 1
  # AND IT PLANS FROM THE PROJECT ROOT, which is the point of the fallback —
  # asserted from the $PWD the stub logs, not from the -out= argument. An
  # earlier version of this assertion read `-out=$PF` and was named "writes its
  # plan at the PROJECT root", which the argv cannot show: the filename is
  # relative, so it says nothing about the directory it resolves against.
  file_has "$WORK/calls.log" "$P | " \
    && check "[$t] and plans with the PROJECT root as its cwd" 0 \
    || check "[$t] and plans with the PROJECT root as its cwd" 1

  # PLAN_OUT IS PINNED, and the header calls that a safety property — so it
  # needs an assertion rather than a sentence. Softening the assignment to
  # `PLAN_OUT="${PLAN_OUT:-destroy.tfplan}"` survived the battery as it stood
  # before this fixture existed (review round 7 found it), yet that mutant
  # makes `PLAN_OUT=tfplan task destroy` write a DESTROY plan to the very path
  # `task up` applies by default — and exporting PLAN_OUT is a documented usage
  # of the sibling script (scripts/up.sh). The environment is hostile here on
  # purpose, and a pending `tfplan` is planted to prove the second half of the
  # claim: that it is left untouched.
  P="$WORK/sw_${t}_po"; scratch_project "$P" yes "$CD"
  make_stubs "$B" terraform
  printf 'PENDING-APPLY-PLAN\n' > "$P/tfplan"
  OUT="$(cd "$P" && env -i PATH="$B" HOME="$WORK" PLAN_OUT=tfplan \
        /bin/bash "scripts/$t.sh" </dev/null 2>&1)"; RC=$?
  file_has "$WORK/calls.log" "-out=$PF" \
    && check "[$t] a hostile PLAN_OUT does not move the plan file" 0 \
    || check "[$t] a hostile PLAN_OUT does not move the plan file" 1
  [ "$(cat "$P/tfplan" 2>/dev/null)" = "PENDING-APPLY-PLAN" ] \
    && check "[$t] a pending tfplan is left untouched" 0 \
    || check "[$t] a pending tfplan is left untouched" 1

  # A SIGNAL-CODED plan failure: the task must propagate 130 rather than
  # flatten it to 1, so a cancelled run stays distinguishable from a broken
  # one. The CODE is simulated here — the branch is what is under test, not
  # the delivery; real signal delivery is covered by the two interrupt sweeps
  # at the end of this loop.
  P="$WORK/sw_${t}_sig"; scratch_project "$P" yes "$CD"
  make_stubs "$B" terraform 130
  run_task "$t.sh" "$P" "$B"
  [ "$RC" -eq 130 ] \
    && check "[$t] a signal-killed plan propagates 130, not 1" 0 \
    || check "[$t] a signal-killed plan propagates 130, not 1" 1

  P="$WORK/sw_${t}_1w"; scratch_project "$P" yes "$CD"
  make_stubs "$B" terraform 1w
  run_task "$t.sh" "$P" "$B"
  check "[$t] a plan that writes THEN fails still FAILS" \
    "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
  [ -f "$P/$PF" ] \
    && check "[$t] the partially-written plan is removed" 1 \
    || check "[$t] the partially-written plan is removed" 0

  P="$WORK/sw_${t}_ref"; scratch_project "$P" yes "$CD"
  printf '#!/bin/bash\necho "stub up.sh refusing"\nexit 42\n' > "$P/scripts/up.sh"
  chmod +x "$P/scripts/up.sh"
  make_stubs "$B" terraform
  run_task "$t.sh" "$P" "$B"
  [ "$RC" -eq 42 ] && check "[$t] up.sh's exit code is propagated" 0 \
                   || check "[$t] up.sh's exit code is propagated" 1
  # AND THE DIAGNOSIS NAMES up.sh AND ITS CODE. The last operator-facing line
  # in either script with no assertion behind it: deleting it left the suite
  # green, so a refused run could report the refusal with no indication of
  # WHICH step refused or with what status — the one thing an operator needs
  # to tell "the gate said no" from "the tool broke".
  has "$OUT" "$t: FAILED — scripts/up.sh exited 42" \
    && check "[$t] the failure names up.sh and its exit code" 0 \
    || check "[$t] the failure names up.sh and its exit code" 1
  [ -f "$P/$PF" ] \
    && check "[$t] a refused run leaves no plan file behind" 1 \
    || check "[$t] a refused run leaves no plan file behind" 0
  # AND IT NEVER APPLIED ANYTHING ITSELF. This is the item's central invariant
  # — the scripts PLAN and delegate; the decision to apply lives in up.sh — and
  # until round 12 it had exactly one detector, CASE 5, on the destroy side
  # only. Injecting `"$IAC" apply "$PLAN_OUT"` immediately before refresh's
  # delegation scored a clean 162/0. The stub up.sh here refuses without ever
  # applying, so any `apply` in this log was issued by the task itself.
  file_has "$WORK/calls.log" "$P_R67_APPLY" \
    && check "[$t] the rc-2 task does not apply by itself — up.sh decides" 1 \
    || check "[$t] the rc-2 task does not apply by itself — up.sh decides" 0

  # THE SAME INVARIANT ON THE rc-0 ARM, which is a SECOND route and was covered
  # by nothing. The fixture above pins it only for rc 2, yet the assertion it
  # first carried was named "NEVER applies" — a universal proved on one path.
  # Measured: injecting an apply into the `0)` arm of either script scored a
  # clean 168/0, and so did making that arm `exit 0` without delegating at all.
  # The only other rc-0 fixtures run the REAL up.sh, which applies, so an
  # injected apply is indistinguishable there BY CONSTRUCTION — a refusing stub
  # is what makes the arm observable.
  P="$WORK/sw_${t}_ref0"; scratch_project "$P" yes "$CD"
  printf '#!/bin/bash\necho "stub up.sh refusing"\nexit 42\n' > "$P/scripts/up.sh"
  chmod +x "$P/scripts/up.sh"
  make_stubs "$B" terraform 0
  run_task "$t.sh" "$P" "$B"
  file_has "$WORK/calls.log" "$P_R67_APPLY" \
    && check "[$t] the rc-0 task does not apply by itself either" 1 \
    || check "[$t] the rc-0 task does not apply by itself either" 0
  [ "$RC" -eq 42 ] \
    && check "[$t] and the rc-0 arm DOES still delegate to up.sh" 0 \
    || check "[$t] and the rc-0 arm DOES still delegate to up.sh" 1

  # PROJECT_DIR RESOLUTION, uncovered in both scripts — the same gap M-08's
  # review found and closed in a peer suite. Every other fixture cds into the
  # project first, so the resolution is never exercised.
  P="$WORK/sw_${t}_dir"; scratch_project "$P" yes "$CD"
  make_stubs "$B" terraform
  OUT="$(cd "$WORK" && env -i PATH="$B" HOME="$WORK" \
        /bin/bash "$P/scripts/$t.sh" </dev/null 2>&1)"
  RC=$?
  check "[$t] invoked by absolute path from elsewhere, it succeeds" \
    "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
  has "$OUT" "task install" \
    && check "[$t] it does NOT misreport the project as uninstalled" 1 \
    || check "[$t] it does NOT misreport the project as uninstalled" 0

  # THE TASKFILE LAYER, which the sweep did not reach at all — so `refresh`'s
  # {{.CLI_ARGS}} was unfalsifiable while destroy's was caught, the very class
  # this loop exists to close. The sentence below about the loop closing it was
  # false as written until this block existed.
  if [ -n "${TASK_BIN:-}" ]; then
    P="$WORK/sw_${t}_task"; scratch_project "$P" yes "$CD"
    cp "$SELF_DIR/Taskfile.yml" "$P/Taskfile.yml"
    make_stubs "$B" terraform
    ln -sf "$TASK_BIN" "$B/task"
    OUT="$(cd "$P" && env -i PATH="$B" HOME="$WORK" \
          "$TASK_BIN" "$t" -- -target=module.network </dev/null 2>&1)"
    RC=$?
    check "[$t] task $t -- -target=x is REFUSED" \
      "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
    has "$OUT" "takes no positional arguments" \
      && check "[$t] the task-level refusal is the POSITIONAL-ARG guard" 0 \
      || check "[$t] the task-level refusal is the POSITIONAL-ARG guard" 1
    file_has "$WORK/calls.log" "$P_R67_PLAN" \
      && check "[$t] a refused task invocation does NOT plan" 1 \
      || check "[$t] a refused task invocation does NOT plan" 0
  else
    skip_check "[$t] task-level positional-arg refusal (go-task not on PATH)"
    skip_check "[$t] task-level refusal is the guard (go-task not on PATH)"
    skip_check "[$t] refused task invocation does not plan (go-task not on PATH)"
  fi

  # THE INTERRUPT TRAP, on both scripts AND BOTH SIGNALS. The trap was split
  # into INT/TERM arms to carry 128+signo, and every fixture then sent TERM
  # only — so the INT arm, the one Ctrl-C actually delivers and the one the
  # script's own comment calls the real-world path, was unfalsifiable on both
  # scripts. Deleting it, or making it exit 0, or dropping its `rm`, all
  # survived. The signal is a loop variable for the same reason the task is.
  # BOTH SIGNALS, under JOB CONTROL. An earlier version skipped INT on the
  # measured-but-wrong premise that it could not be delivered: a job started
  # with `&` does have SIGINT set to IGNORE (SigIgn 0x6), but only because the
  # harness ran WITHOUT job control. `set -m` gives the job its own process
  # group and a clean signal mask (SigIgn 0x0, measured), and `kill -INT` then
  # arrives normally. `setsid` is deliberately NOT used here: it double-forks,
  # orphaning the child, which is why `wait` returned 0 and made the signal
  # look undeliverable.
  #
  # That mattered: with INT skipped, deleting both INT trap lines left the
  # suite fully green — so Ctrl-C during `task destroy` leaving destroy.tfplan
  # for a later `task up` to apply was asserted by nothing. INT is the signal
  # Ctrl-C actually sends, so it is the one that most needed covering.
  set -m
  for sig in TERM INT; do
    case "$sig" in TERM) want_rc=143 ;; *) want_rc=130 ;; esac
    P="$WORK/sw_${t}_int_$sig"; scratch_project "$P" yes "$CD"
    make_stubs "$B" terraform slow
    ( cd "$P" && exec env -i PATH="$B" HOME="$WORK" \
      /bin/bash "scripts/$t.sh" </dev/null >/dev/null 2>&1 ) &
    SW_PID=$!
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
      [ -f "$P/$PF" ] && break
      sleep 0.25
    done
    [ -f "$P/$PF" ] && check "[$t/$sig] the plan exists before the interrupt" 0 \
                    || check "[$t/$sig] the plan exists before the interrupt" 1
    SW_PGID="$(ps -o pgid= -p "$SW_PID" 2>/dev/null | tr -d ' ')"
    [ -n "$SW_PGID" ] && kill -"$sig" -"$SW_PGID" 2>/dev/null
    wait "$SW_PID" 2>/dev/null
    SW_RC=$?
    for _ in 1 2 3 4 5 6 7 8; do
      [ -f "$P/$PF" ] || break
      sleep 0.25
    done
    [ -f "$P/$PF" ] \
      && check "[$t/$sig] an INTERRUPTED run leaves no plan file behind" 1 \
      || check "[$t/$sig] an INTERRUPTED run leaves no plan file behind" 0
    # AND IT REPORTS FAILURE, with the code that says which signal arrived.
    # The fixture read only the plan file, so `exit 143` -> `exit 0` survived:
    # an interrupted teardown could report SUCCESS and nothing would notice —
    # in M-11's CI, a cancelled destroy reading as a pass.
    [ "$SW_RC" -eq "$want_rc" ] \
      && check "[$t/$sig] an INTERRUPTED run exits $want_rc (128+signo)" 0 \
      || check "[$t/$sig] an INTERRUPTED run exits $want_rc (128+signo)" 1
  done

  # THE SIGNAL ARRIVING OUTSIDE THE PLAN CALL — the case the fixtures above
  # cannot reach, and the one that makes the INT trap load-bearing.
  #
  # Every fixture above signals while the `slow` PLAN stub is running. In that
  # window the trap is redundant: the signal reaches the plan child, the plan
  # exits non-zero, and the plan-failure arm's own `rm -f` removes the file —
  # so DELETING the INT trap outright stayed green through the whole
  # battery, and was very nearly recorded as "defence in depth, equivalent
  # mutant". It is not. Review round 7 measured the reachable case and it is
  # the LIKELIEST Ctrl-C window in real operation, not an exotic one:
  # scripts/up.sh has no trap of its own, and with humanInteraction:true it
  # BLOCKS on a human re-typing the destroy address. Interrupting there with
  # the trap deleted leaves destroy.tfplan on disk — exactly the hazard this
  # file's header is built around, since `task up PLAN_OUT=destroy.tfplan`
  # then applies a teardown nobody re-approved.
  #
  # So the plan stub here is the DEFAULT (completes, rc 2) and up.sh is a stub
  # that lingers: the signal can only land while up.sh holds the foreground.
  for sig in TERM INT; do
    case "$sig" in TERM) want_rc=143 ;; *) want_rc=130 ;; esac
    P="$WORK/sw_${t}_up_$sig"; scratch_project "$P" yes "$CD"
    make_stubs "$B" terraform
    # `: >` rather than touch: the stub PATH carries no touch (see make_stubs).
    printf '%s\n' '#!/bin/bash' ': > "$PWD/up_started"' 'sleep 20' \
      > "$P/scripts/up.sh"
    ( cd "$P" && exec env -i PATH="$B" HOME="$WORK" \
      /bin/bash "scripts/$t.sh" </dev/null >/dev/null 2>&1 ) &
    SW_PID=$!
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
      [ -f "$P/up_started" ] && break
      sleep 0.25
    done
    # THE PRECONDITION IS THE WHOLE POINT: if up.sh has not started, the signal
    # lands in the plan window again and this fixture silently becomes a
    # duplicate of the one above. Asserted, not assumed.
    { [ -f "$P/up_started" ] && [ -f "$P/$PF" ]; } \
      && check "[$t/$sig] up.sh is running, and the plan exists, before the signal" 0 \
      || check "[$t/$sig] up.sh is running, and the plan exists, before the signal" 1
    SW_PGID="$(ps -o pgid= -p "$SW_PID" 2>/dev/null | tr -d ' ')"
    [ -n "$SW_PGID" ] && kill -"$sig" -"$SW_PGID" 2>/dev/null
    wait "$SW_PID" 2>/dev/null
    SW_RC=$?
    for _ in 1 2 3 4 5 6 7 8; do
      [ -f "$P/$PF" ] || break
      sleep 0.25
    done
    [ -f "$P/$PF" ] \
      && check "[$t/$sig] interrupted DURING up.sh: no plan file is left behind" 1 \
      || check "[$t/$sig] interrupted DURING up.sh: no plan file is left behind" 0
    # WHAT THIS ASSERTION DOES AND DOES NOT DETECT, because a maintainer would
    # reasonably assume the stronger thing. It detects a mutated trap BODY
    # (`exit 143` -> `exit 0` fails only these two). It does NOT detect trap
    # DELETION: bash's default action yields the same 128+signo, so a deleted
    # trap leaves this green and the plan-file assertion above is the sole
    # detector of that. Both are kept because each is the only detector of its
    # own mutation class.
    [ "$SW_RC" -eq "$want_rc" ] \
      && check "[$t/$sig] interrupted DURING up.sh: exits $want_rc" 0 \
      || check "[$t/$sig] interrupted DURING up.sh: exits $want_rc" 1
  done
  set +m
done

# CASE 14 — NARROWER THAN IT READS, and the banner now says so. What these
# assertions actually check is that no run ever issued a bare
# `destroy -auto-approve` and that nothing ever wrote the DEFAULT `tfplan`.
# They do NOT prove every apply went through up.sh: an `apply` injected
# immediately before the delegation left all of CASE 14 green, and the only
# detector was CASE 5's single assertion. The earlier banner claimed the
# stronger property. Placed last and read from the never-truncated log,
# because an invariant over every run has to run after every run — M-06 put
# its equivalent mid-file and left seven cases outside it.
#
# IT WAS DOING THE SAME THING. Until round 9 this block sat BEFORE the CASE
# 15 sweep, so roughly HALF the file's logged invocations — including the
# deliberately hostile PLAN_OUT=tfplan fixture, which is the likeliest
# producer of the very `-out=tfplan` write the second assertion looks for —
# happened after the invariant had already been checked. Moved to the true
# end of the file. The lesson is that "placed last" is a property of the
# file that has to be re-checked whenever anything is appended, not a
# property of the comment. NO INVOCATION COUNT IS QUOTED, in either direction:
# the total moves whenever a fixture is added or removed, and every attempt to
# pin it went stale — the first within the same round that wrote it, the second
# by the very fixture added later in that round. The block reads the whole log,
# so the number it sees is derived at run time, which is the only version that
# cannot rot.
# =============================================================================
EVERY_CALL=''
[ -r "$WORK/all_calls.log" ] && IFS= read -r -d '' 2>/dev/null EVERY_CALL < "$WORK/all_calls.log"
[ -n "$EVERY_CALL" ] || die "the accumulated call log is empty — nothing was verified"
has "$EVERY_CALL" "$P_R67_DESTROY_AUTO_APPROVE" \
  && check "neither task runs a bare 'destroy -auto-approve'" 1 \
  || check "neither task runs a bare 'destroy -auto-approve'" 0
has "$EVERY_CALL" "$P_R67_OUT_TFPLAN" \
  && check "neither task ever writes the default tfplan" 1 \
  || check "neither task ever writes the default tfplan" 0
has "$EVERY_CALL" "-refresh-only" \
  && check "the accumulated log really holds refresh plans" 0 \
  || check "the accumulated log really holds refresh plans" 1
has "$EVERY_CALL" "-destroy" \
  && check "the accumulated log really holds destroy plans" 0 \
  || check "the accumulated log really holds destroy plans" 1

# =============================================================================
echo
echo "test_m09_tasks: $pass passed, $fail failed, $skipped skipped"
[ "$skipped" -eq 0 ] || echo "  NOTE: skipped assertions are NOT evidence — see the SKIP lines above."
[ "$fail" -eq 0 ] || exit 1
