#!/usr/bin/env bash
# =============================================================================
# tests/test_m08_output.sh — shell test for M-08's `output` task
# (scripts/output.sh). Tracker M-08: "`output` task (`terraform output -json`
# -> `report.sh`) (U3)", deps D-03 + E-03, Acceptance **"JSON then table"**.
# PRD §10 U3 (PRD.md:253): "`terraform output -json` is piped to a `report`
# script ... that prints **JSON first, then a table**".
#
# TWO TRAPS THIS SUITE EXISTS FOR, both measured before the script was written:
#
#   1. A PIPELINE MASKS THE PRODUCER. `terraform output -json | report.sh`
#      takes its exit status from report.sh, so a FAILED `terraform output`
#      (no state, bad credentials) exits 0 having reported nothing —
#      measured: rc 0. The task must not be a pipeline, and must check both
#      commands. This is the same class as M-06's sentinel defect.
#   2. THE JSON SECTION IS UNMASKED BY DESIGN. report.sh (D-03) masks
#      sensitive values in the TABLE but passes the JSON through verbatim,
#      because `terraform output -json` does not mask either — measured: a
#      sensitive value prints in full. That is the documented convention, NOT
#      a defect, but it is the section an operator pastes into a ticket, so
#      the task has to SAY so when the plan contains sensitive outputs.
#
# DISK-CHEAP (M-02's lesson): no case copies the project. Stub PATHs hold the
# stubs plus symlinked real `jq`/`column`/`bash`/`cat`/`rm` — those are not
# under test, and withholding a binary the case is not about produces a FALSE
# NEGATIVE (M-06 lost an hour to exactly that).
#
# NO ASSERTION USES A PIPELINE (R-34): `printf | grep -q` under `pipefail`
# returns 141 when grep exits first and printf takes SIGPIPE, so the assertion
# fails while the string is present. The helpers below are fork-free.
#
# Usage: bash tests/test_m08_output.sh
# =============================================================================
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUTPUT="${SELF_DIR}/scripts/output.sh"
REPORT="${SELF_DIR}/scripts/report.sh"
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
has_i() { local h=${1,,} n=${2,,}; [[ $h == *"$n"* ]]; }
file_has() {
  local c=''
  [ -r "$1" ] || die "file_has: cannot read '$1'"
  IFS= read -r -d '' 2>/dev/null c < "$1"
  [[ $c == *"$2"* ]]
}
# Index of a needle, or -1. Used to assert ORDERING (U3's whole point is that
# JSON comes FIRST), which no substring test can express.
idx_of() {
  local hay="$1" nee="$2" pre="${1%%"$2"*}"
  [[ $hay == *"$nee"* ]] || { echo -1; return; }
  echo "${#pre}"
}

# ---- a minimal scratch project ----------------------------------------------
# scratch_project <dir> <init: yes|providers|no> [report: yes|no]
scratch_project() {
  local d="$1" init="$2" report="${3:-yes}"
  rm -rf "$d"; mkdir -p "$d/scripts"
  cp "$OUTPUT" "$d/scripts/output.sh"
  [ "$report" = "yes" ] && cp "$REPORT" "$d/scripts/report.sh"
  printf 'terraform {\n  required_version = ">= 1.7.0"\n}\n' > "$d/versions.tf"
  case "$init" in
    yes)       mkdir -p "$d/.terraform"; : > "$d/.terraform/terraform.tfstate" ;;
    providers) mkdir -p "$d/.terraform" ;;
    no)        : ;;
  esac
  return 0
}

# ---- stubs -------------------------------------------------------------------
# make_stubs <dir> <iac: terraform|tofu|none> <mode> [withhold: ""|jq|column]
#
#   ok        — two outputs, one of them sensitive
#   plain     — one non-sensitive output only
#   empty     — `{}` (nothing applied yet); a REAL state, not an error
#   fail      — `output -json` exits non-zero (no state / bad credentials)
#   failjson  — exits non-zero WHILE printing a valid JSON object (a lost state
#               lock). The only shape that isolates the exit-status check, since
#               `fail` prints nothing and the JSON validation refuses anyway.
#   notjson   — exits 0 but prints something that is not JSON
#   array     — valid JSON that is not an OBJECT
#   twodocs   — TWO concatenated JSON objects. `jq -e 'type == "object"'`
#               ACCEPTS this (it evaluates per document and exits 0), which is
#               how O-07's report came to render a FABRICATED table at rc 0.
#               CASE 19.
#
# `withhold` takes "", "jq" or "column" — and all three are USED (CASES 13 and
# 13-continued). An earlier version documented a value no case exercised,
# which is the same defect class as a mode the list omitted.
# ROUND-20 FINDING 5: and then round 19 ADDED `twodocs` without listing it,
# committing the defect this very sentence names. The list is derived now,
# not remembered -- re-derive with
#   sed -n '/case "$mode" in/,/esac/p' tests/test_m08_output.sh | grep -oE '^ *[a-z]+\)' | tr -d ' )'
# and check it against these lines whenever a mode is added.
make_stubs() {
  local d="$1" iac="$2" mode="$3" withhold="${4:-}"
  rm -rf "$d"; mkdir -p "$d"
  CALLS="$d/../calls.log"; : > "$CALLS"
  ALL_CALLS="$d/../all_calls.log"; : >> "$ALL_CALLS"

  local real
  for b in rm jq column cat bash head sed; do
    [ "$b" = "$withhold" ] && continue
    real="$(command -v "$b")" || die "make_stubs: no $b on PATH to link"
    ln -sf "$real" "$d/$b"
  done

  local json
  case "$mode" in
    ok)      json='{"kubeconfig":{"sensitive":true,"value":"SUPER-SECRET-TOKEN","type":"string"},"vnet_id":{"sensitive":false,"value":"/subscriptions/x/vnet-1","type":"string"}}' ;;
    plain)   json='{"vnet_id":{"sensitive":false,"value":"/subscriptions/x/vnet-1","type":"string"}}' ;;
    empty)   json='{}' ;;
    array)   json='[1,2,3]' ;;
    # Exits NON-ZERO while printing a perfectly valid JSON object. This is the
    # only shape that isolates the exit-status check: with `fail` (which prints
    # nothing) the downstream JSON validation refuses anyway, so ignoring the
    # status changed no outcome and the mutation survived.
    failjson) json='{"vnet_id":{"sensitive":false,"value":"partial","type":"string"}}' ;;
    # ROUND-19 FINDING 1 (O-07): TWO concatenated JSON documents. `jq -e
    # 'type == "object"'` ACCEPTS this -- it evaluates its filter per
    # document and exits 0 -- which is how scripts/report.sh came to render
    # a FABRICATED report at rc 0 (O-07 round-18 F2): the real levels were
    # dropped and a level named `absent` was invented. output.sh guards the
    # same shape so report.sh never sees it, and that guard shipped with NO
    # COVERAGE AT ALL until this mode existed.
    twodocs) json='{"vnet_id":{"sensitive":false,"value":"/subscriptions/x/vnet-1","type":"string"}}
{}' ;;
  esac

  if [ "$iac" != "none" ]; then
    {
      printf '#!/bin/bash\n'
      printf 'printf "%%s | %%s | %%s\\n" "$PWD" "${0##*/}" "$*" >> %s\n' "$CALLS"
      printf 'printf "%%s | %%s | %%s\\n" "$PWD" "${0##*/}" "$*" >> %s\n' "$ALL_CALLS"
      printf 'case "$1" in\n'
      case "$mode" in
        fail)    printf '  output) echo "Error: no state file found" >&2; exit 1 ;;\n' ;;
        failjson) printf '  output) cat <<%s\n%s\n%s\n  echo "Error: state lock lost" >&2; exit 1 ;;\n' "'JEOF'" "$json" "JEOF" ;;
        notjson) printf '  output) echo "not json at all" ;;\n' ;;
        *)       printf '  output) cat <<%s\n%s\n%s\n  ;;\n' "'JEOF'" "$json" "JEOF" ;;
      esac
      printf '  *) exit 0 ;;\n'
      printf 'esac\n'
    } > "$d/$iac"
    chmod +x "$d/$iac"
  fi
}

run_output() {  # run_output <projdir> <stubdir> [env...] -> OUT, RC
  local proj="$1" stub="$2"; shift 2
  OUT="$(cd "$proj" && env -i PATH="$stub" HOME="$WORK" "$@" \
        /bin/bash scripts/output.sh </dev/null 2>&1)"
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
P_R67_CANNOT_RESOLVE_THE_PROJECT='cannot resolve the project directory'
SAMPLE_R67_CANNOT_RESOLVE_THE_PROJECT='<cannot resolve the project directory>'
P_R67_NO_OUTPUTS_ARE_DEFINED='no outputs are defined'
SAMPLE_R67_NO_OUTPUTS_ARE_DEFINED='<no outputs are defined>'
P_R67_OUTPUT='output'
SAMPLE_R67_OUTPUT='<output>'
P_R67_THE_INPUT_HOLDS='the input holds'
SAMPLE_R67_THE_INPUT_HOLDS='<the input holds>'
case "$SAMPLE_R67_CANNOT_RESOLVE_THE_PROJECT" in *"$P_R67_CANNOT_RESOLVE_THE_PROJECT"*) check "WITNESS: P_R67_CANNOT_RESOLVE_THE_PROJECT still matches the string it forbids (SAMPLE_R67_CANNOT_RESOLVE_THE_PROJECT)" 0;; *) check "WITNESS: P_R67_CANNOT_RESOLVE_THE_PROJECT still matches the string it forbids (SAMPLE_R67_CANNOT_RESOLVE_THE_PROJECT)" 1;; esac
case "$SAMPLE_R67_NO_OUTPUTS_ARE_DEFINED" in *"$P_R67_NO_OUTPUTS_ARE_DEFINED"*) check "WITNESS: P_R67_NO_OUTPUTS_ARE_DEFINED still matches the string it forbids (SAMPLE_R67_NO_OUTPUTS_ARE_DEFINED)" 0;; *) check "WITNESS: P_R67_NO_OUTPUTS_ARE_DEFINED still matches the string it forbids (SAMPLE_R67_NO_OUTPUTS_ARE_DEFINED)" 1;; esac
case "$SAMPLE_R67_OUTPUT" in *"$P_R67_OUTPUT"*) check "WITNESS: P_R67_OUTPUT still matches the string it forbids (SAMPLE_R67_OUTPUT)" 0;; *) check "WITNESS: P_R67_OUTPUT still matches the string it forbids (SAMPLE_R67_OUTPUT)" 1;; esac
case "$SAMPLE_R67_THE_INPUT_HOLDS" in *"$P_R67_THE_INPUT_HOLDS"*) check "WITNESS: P_R67_THE_INPUT_HOLDS still matches the string it forbids (SAMPLE_R67_THE_INPUT_HOLDS)" 0;; *) check "WITNESS: P_R67_THE_INPUT_HOLDS still matches the string it forbids (SAMPLE_R67_THE_INPUT_HOLDS)" 1;; esac


# =============================================================================
# CASES: 1-19 — the case set this file declares. check_refs.py asserts that the
# banners it finds EQUAL this set, so a `# CASE n —` the author did not intend
# is a LOUD mismatch rather than a silently-minted extra definition. Scoped
# honestly: that holds for files the checker SCANS (tests/*.sh, scripts/*.sh)
# and for declarations, honoured only for files on its DECLARING_SUITES
# allowlist. Update it when you add or remove a case.

# CASE 1 — the Acceptance, literally: JSON first, THEN the table.
# =============================================================================
P="$WORK/p1"; scratch_project "$P" yes
make_stubs "$WORK/bin1" terraform ok
run_output "$P" "$WORK/bin1"
check "a normal run succeeds" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
has "$OUT" '"vnet_id"' && check "the JSON section is present" 0 \
                       || check "the JSON section is present" 1
has "$OUT" "SENSITIVE" && check "the TABLE section is present" 0 \
                      || check "the TABLE section is present" 1

# CASE 2 — the ORDER, which is the whole of U3's convention and which no
# substring assertion can express. A task that printed the table first would
# satisfy every other assertion here.
#
# `J` and `T` are computed HERE and reused by CASE 5's ordering assertion
# below, so all three orderings are measured against the SAME run. Recomputing
# them after a later `run_output` would silently compare positions in
# different outputs — the state-leak that bit M-06 and M-07, each of which had
# a case silently asserting against a later run's output. (Written without a
# `CASE n in <item>` form on purpose: check_refs reads that as a qualified
# citation whose target must be a .sh file, and "M-06" is not one. It caught
# this comment.)
# =============================================================================
J=$(idx_of "$OUT" '"type": "string"')
T=$(idx_of "$OUT" "SENSITIVE")
[ "$J" -ge 0 ] && [ "$T" -ge 0 ] && [ "$J" -lt "$T" ] \
  && check "the JSON section comes BEFORE the table (U3)" 0 \
  || check "the JSON section comes BEFORE the table (U3)" 1

# CASE 3 — the table masks sensitive values (D-03's contract, asserted here
# because this task is what an operator actually runs).
# =============================================================================
has "$OUT" "<sensitive>" && check "the table masks the sensitive value" 0 \
                         || check "the table masks the sensitive value" 1

# CASE 4 — and the JSON section does NOT mask it. This is the documented
# convention, not a defect — `terraform output -json` does not mask either —
# so the assertion pins the BEHAVIOUR, and CASE 5 pins the warning that makes
# it safe to hand to an operator.
# =============================================================================
has "$OUT" "SUPER-SECRET-TOKEN" \
  && check "the JSON section passes sensitive values through verbatim" 0 \
  || check "the JSON section passes sensitive values through verbatim" 1

# CASE 5 — so the task WARNS when any output is sensitive. Without this the
# operator learns it only by reading the JSON they already pasted somewhere.
# =============================================================================
# THE NOTICE'S OWN WORDS. `has_i "$OUT" "sensitive"` was satisfied by the
# table's SENSITIVE column header, and `has "$OUT" "kubeconfig"` by the JSON
# section and the table row — so deleting the entire notice left both green.
has "$OUT" "Treat the JSON section as secret material" \
  && check "the run warns that the JSON is unmasked" 0 \
  || check "the run warns that the JSON is unmasked" 1
has "$OUT" "the JSON section below is UNMASKED" \
  && check "the warning says WHICH section is unmasked" 0 \
  || check "the warning says WHICH section is unmasked" 1
# The named list is what makes the notice actionable; asserted by counting the
# notice's own indented entry, which nothing else in the output produces.
has "$OUT" "    kubeconfig" \
  && check "the warning names which outputs are sensitive" 0 \
  || check "the warning names which outputs are sensitive" 1
# AND IT COMES FIRST. Presence alone is not the property: the script's own
# rationale is "named BEFORE the report, so the operator reads it before
# scrolling past the JSON rather than after pasting it somewhere". Moving the
# entire notice to AFTER the report left the suite fully green — a notice
# printed after the secret is precisely the failure it claims to prevent.
N=$(idx_of "$OUT" "Treat the JSON section as secret material")
[ "$N" -ge 0 ] && [ "$J" -ge 0 ] && [ "$N" -lt "$J" ] \
  && check "the sensitive NOTICE precedes the JSON section" 0 \
  || check "the sensitive NOTICE precedes the JSON section" 1

# CASE 6 — and it does NOT warn when nothing is sensitive. A warning that
# always fires is one an operator learns to ignore.
# =============================================================================
P="$WORK/p6"; scratch_project "$P" yes
make_stubs "$WORK/bin6" terraform plain
run_output "$P" "$WORK/bin6"
check "a plain run succeeds" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
has "$OUT" "Treat the JSON section as secret material" \
  && check "no sensitive-output warning when none exist" 1 \
  || check "no sensitive-output warning when none exist" 0
# THE NEGATIVE DIRECTION of the empty-state explanation, which CASE 10 only
# tests positively. Forcing its guard true left the suite green while every
# normal run printed "no outputs are defined in the current state" directly
# under a table listing two of them — a flatly false statement to the operator.
has "$OUT" "$P_R67_NO_OUTPUTS_ARE_DEFINED" \
  && check "a run WITH outputs does not claim there are none" 1 \
  || check "a run WITH outputs does not claim there are none" 0

# CASE 7 — A FAILED `terraform output` MUST FAIL THE TASK. As a pipeline the
# exit status comes from report.sh, so this exits 0 having reported nothing —
# measured before the script existed.
# =============================================================================
P="$WORK/p7"; scratch_project "$P" yes
make_stubs "$WORK/bin7" terraform fail
run_output "$P" "$WORK/bin7"
check "a failed 'terraform output' FAILS the task" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "no state file found" \
  && check "terraform's own error reaches the operator" 0 \
  || check "terraform's own error reaches the operator" 1

# CASE 7 (continued) — and a NON-ZERO exit with VALID JSON on stdout must
# still fail. This is the shape that isolates the status check: when the
# failing command prints nothing, the JSON validation refuses anyway, so
# ignoring the status changes no outcome. terraform can print partial output
# and then fail (a lost state lock), and applying the "it parsed, so it's
# fine" rule there would report a truncated view of the infrastructure as
# complete.
P="$WORK/p7b"; scratch_project "$P" yes
make_stubs "$WORK/bin7b" terraform failjson
run_output "$P" "$WORK/bin7b"
check "a non-zero exit with VALID JSON still FAILS the task" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "state lock lost" \
  && check "that failure surfaces terraform's error" 0 \
  || check "that failure surfaces terraform's error" 1

# CASE 8 — non-JSON on stdout is refused rather than handed to the formatter.
# =============================================================================
P="$WORK/p8"; scratch_project "$P" yes
make_stubs "$WORK/bin8" terraform notjson
run_output "$P" "$WORK/bin8"
check "non-JSON output FAILS the task" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
# The MESSAGE, because that is what the pre-validation buys. Without it the run
# still fails — report.sh's jq dies on the same input — but the operator gets a
# jq parse error from inside the formatter instead of a sentence naming the
# command that misbehaved. Verdict unchanged, diagnosis much worse.
has "$OUT" "did not produce a JSON object" \
  && check "the failure names the command, not jq internals" 0 \
  || check "the failure names the command, not jq internals" 1

# CASE 9 — valid JSON that is not an OBJECT is also refused. `terraform output
# -json` always emits an object; an array would make report.sh's `keys[]`
# behave in ways the operator cannot read.
# =============================================================================
P="$WORK/p9"; scratch_project "$P" yes
make_stubs "$WORK/bin9" terraform array
run_output "$P" "$WORK/bin9"
check "a non-object JSON document FAILS the task" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "did not produce a JSON object" \
  && check "the non-object failure names the command too" 0 \
  || check "the non-object failure names the command too" 1

# CASE 10 — an EMPTY output set is a success, not an error. A zero-resource
# deployment (every level `lifecycle.create:false`, or after `decommission`)
# has no outputs, and PRD §13's CI job runs `task up output` in exactly that
# state — the same trap M-07 hit when it refused a legitimate empty plan.
# =============================================================================
P="$WORK/p10"; scratch_project "$P" yes
make_stubs "$WORK/bin10" terraform empty
run_output "$P" "$WORK/bin10"
check "an empty output set SUCCEEDS" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
# THE TASK'S OWN EXPLANATION, not report.sh's "(no outputs)" line — which is
# what `has_i "$OUT" "no outputs"` was matching, so deleting this task's
# explanation entirely left the assertion green.
has "$OUT" "That is normal" \
  && check "it explains WHY there are no outputs" 0 \
  || check "it explains WHY there are no outputs" 1
has "$OUT" "lifecycle.create:false" \
  && check "the explanation names the configuration that causes it" 0 \
  || check "the explanation names the configuration that causes it" 1

# CASE 11 — preconditions, named in this repo's terms rather than relayed.
# =============================================================================
P="$WORK/p11a"; scratch_project "$P" no
make_stubs "$WORK/bin11a" terraform ok
run_output "$P" "$WORK/bin11a"
check "no .terraform => fails" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "task install" && check "it names 'task install'" 0 \
                          || check "it names 'task install'" 1
P="$WORK/p11b"; scratch_project "$P" providers
make_stubs "$WORK/bin11b" terraform ok
run_output "$P" "$WORK/bin11b"
check "no backend => fails" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "task init" && check "it names 'task init'" 0 \
                       || check "it names 'task init'" 1

# CASE 12 — a missing scripts/report.sh fails naming the row that owns it,
# rather than producing a bare "No such file".
# =============================================================================
P="$WORK/p12"; scratch_project "$P" yes no
make_stubs "$WORK/bin12" terraform ok
run_output "$P" "$WORK/bin12"
check "a missing report.sh FAILS the task" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
# NOT bare "D-03": the sensitive-output notice cites D-03 as well, so that
# string was satisfied on a completely different code path and deleting this
# whole precondition left the assertion green.
has "$OUT" "scripts/report.sh is missing" \
  && check "the failure says report.sh is missing" 0 \
  || check "the failure says report.sh is missing" 1
has "$OUT" "Tracker D-03's deliverable" \
  && check "the failure names the row that owns report.sh" 0 \
  || check "the failure names the row that owns report.sh" 1

# CASE 13 — report.sh's own dependencies are checked HERE, because that is
# where the operator can act on them. Without jq, report.sh dies mid-format
# with a bare "command not found" after the task has already declared success.
# =============================================================================
P="$WORK/p13"; scratch_project "$P" yes
make_stubs "$WORK/bin13" terraform ok jq
run_output "$P" "$WORK/bin13"
check "jq absent => FAILS the task" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "jq" && check "the jq-absent failure names jq" 0 \
                || check "the jq-absent failure names jq" 1

# CASE 13 (continued) — the OTHER half of the dependency precondition.
# `for _bin in jq column` narrowed to `jq` survived the whole suite, because no
# case ever withheld `column` — the harness has supported it since it was
# written (`withhold` is documented as `""|jq|column`) and nothing used it.
# The behaviour difference is real: guarded, the task fails fast having printed
# nothing; unguarded, it prints the JSON and then report.sh dies mid-format.
P="$WORK/p13b"; scratch_project "$P" yes
make_stubs "$WORK/bin13b" terraform ok column
run_output "$P" "$WORK/bin13b"
check "column absent => FAILS the task" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "column is not on PATH" \
  && check "the column-absent failure names column" 0 \
  || check "the column-absent failure names column" 1
has "$OUT" '"vnet_id"' \
  && check "it fails BEFORE printing the JSON" 1 \
  || check "it fails BEFORE printing the JSON" 0

# CASE 14 — a FAILING report.sh fails the task. The formatter is the half that
# produces the deliverable; a task that ignored its status would print a JSON
# blob, lose the table, and report success.
# =============================================================================
P="$WORK/p14"; scratch_project "$P" yes
make_stubs "$WORK/bin14" terraform ok
printf '#!/bin/bash\necho "report: exploded" >&2\nexit 3\n' > "$P/scripts/report.sh"
chmod +x "$P/scripts/report.sh"
run_output "$P" "$WORK/bin14"
check "a FAILING report.sh fails the task" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "report: exploded" \
  && check "the formatter's own error reaches the operator" 0 \
  || check "the formatter's own error reaches the operator" 1

# CASE 15 — positional arguments are refused, not silently dropped; and
# OpenTofu is accepted in terraform's absence (hard rule).
# =============================================================================
P="$WORK/p15"; scratch_project "$P" yes
make_stubs "$WORK/bin15" terraform ok
OUT="$(cd "$P" && env -i PATH="$WORK/bin15" HOME="$WORK" \
      /bin/bash scripts/output.sh -json </dev/null 2>&1)"
RC=$?
check "a positional argument is refused" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"

P="$WORK/p15b"; scratch_project "$P" yes
make_stubs "$WORK/bin15b" none ok
run_output "$P" "$WORK/bin15b"
check "no terraform and no tofu => fails" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"

P="$WORK/p15c"; scratch_project "$P" yes
make_stubs "$WORK/bin15c" tofu ok
run_output "$P" "$WORK/bin15c"
check "tofu alone is sufficient" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "| tofu | output" \
  && check "the output actually ran under tofu" 0 \
  || check "the output actually ran under tofu" 1

# CASE 17 — THE TASK, not just the script. Every case above drives
# scripts/output.sh directly, and that is exactly how M-06 and M-07 each
# shipped a Taskfile defect their suites could not see: go-task drops `--`
# arguments unless the body references {{.CLI_ARGS}}, and CLI arguments set
# template VARIABLES rather than environment variables. Both were found by
# review rather than by the tests. Asserted here up front.
# =============================================================================
TASK_BIN="$(command -v task 2>/dev/null)"
if [ -z "$TASK_BIN" ]; then
  skip_check "task output succeeds (go-task not on PATH)"
  skip_check "task output renders the report (go-task not on PATH)"
  skip_check "task output -- -json is refused (go-task not on PATH)"
  skip_check "the task-level refusal is the POSITIONAL-ARG guard (no go-task)"
  skip_check "a refused task invocation does not reach terraform (no go-task)"
else
  P="$WORK/p17"; scratch_project "$P" yes
  cp "$SELF_DIR/Taskfile.yml" "$P/Taskfile.yml"
  make_stubs "$WORK/bin17" terraform ok
  ln -sf "$TASK_BIN" "$WORK/bin17/task"
  OUT="$(cd "$P" && env -i PATH="$WORK/bin17" HOME="$WORK" \
        "$TASK_BIN" output </dev/null 2>&1)"
  RC=$?
  check "task output succeeds" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
  has "$OUT" "SENSITIVE" && check "task output renders the report" 0 \
                        || check "task output renders the report" 1

  P="$WORK/p17b"; scratch_project "$P" yes
  cp "$SELF_DIR/Taskfile.yml" "$P/Taskfile.yml"
  make_stubs "$WORK/bin17b" terraform ok
  ln -sf "$TASK_BIN" "$WORK/bin17b/task"
  OUT="$(cd "$P" && env -i PATH="$WORK/bin17b" HOME="$WORK" \
        "$TASK_BIN" output -- -json </dev/null 2>&1)"
  RC=$?
  check "task output -- -json is REFUSED (not silently dropped)" \
    "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
  has "$OUT" "takes no positional arguments" \
    && check "the task-level refusal is the POSITIONAL-ARG guard" 0 \
    || check "the task-level refusal is the POSITIONAL-ARG guard" 1
  file_has "$WORK/calls.log" "$P_R67_OUTPUT" \
    && check "a refused task invocation does NOT reach terraform" 1 \
    || check "a refused task invocation does NOT reach terraform" 0
fi

# CASE 18 — PROJECT_DIR RESOLUTION, which every other case reaches only by
# accident: `run_output` cds into the project first, so neither the `cd
# "$PROJECT_DIR"` nor the bare-basename fallback is exercised. Both deletions
# left the suite fully green, and both change real behaviour:
#   * without the `cd`, running from an unrelated directory reports
#     "providers are not initialised" and sends the operator to `task install`
#     — a flatly wrong diagnosis of a correctly-installed project;
#   * without `_src_dir="."`, `cd scripts && bash output.sh` dies with
#     "cd: output.sh/..: Not a directory".
# tests/test_install.sh and tests/test_preflight.sh already cover exactly this
# for their scripts; this suite simply had not.
# =============================================================================
P="$WORK/p18"; scratch_project "$P" yes
make_stubs "$WORK/bin18" terraform ok
# From an unrelated cwd, by absolute path: the script must still find ITS OWN
# project, not the caller's.
OUT="$(cd "$WORK" && env -i PATH="$WORK/bin18" HOME="$WORK" \
      /bin/bash "$P/scripts/output.sh" </dev/null 2>&1)"
RC=$?
check "invoked from an unrelated cwd, it still succeeds" \
  "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
has "$OUT" "SENSITIVE" \
  && check "it resolves its own project dir (the report renders)" 0 \
  || check "it resolves its own project dir (the report renders)" 1
has "$OUT" "task install" \
  && check "it does NOT misreport the project as uninstalled" 1 \
  || check "it does NOT misreport the project as uninstalled" 0

# By BARE BASENAME from inside scripts/, where `${BASH_SOURCE[0]%/*}` yields
# the filename itself rather than a directory.
OUT="$(cd "$P/scripts" && env -i PATH="$WORK/bin18" HOME="$WORK" \
      /bin/bash output.sh </dev/null 2>&1)"
RC=$?
check "invoked as a bare basename from scripts/, it still succeeds" \
  "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
has "$OUT" "$P_R67_CANNOT_RESOLVE_THE_PROJECT" \
  && check "the basename invocation does not fail to resolve" 1 \
  || check "the basename invocation does not fail to resolve" 0

# CASE 16 — this task READS ONLY, in every arm. Placed last and read from the
# never-truncated log, because an invariant over every run has to run after
# every run — M-06 put its equivalent mid-file and left seven cases outside it.
# =============================================================================
EVERY_CALL=''
[ -r "$WORK/all_calls.log" ] && IFS= read -r -d '' 2>/dev/null EVERY_CALL < "$WORK/all_calls.log"
[ -n "$EVERY_CALL" ] || die "the accumulated call log is empty — nothing was verified"
for verb in " apply" " destroy" " plan" " init"; do
  has "$EVERY_CALL" "$verb" \
    && check "the output task NEVER invokes$verb, in ANY arm" 1 \
    || check "the output task NEVER invokes$verb, in ANY arm" 0
done
has "$EVERY_CALL" "output -json" \
  && check "the accumulated log really holds output invocations" 0 \
  || check "the accumulated log really holds output invocations" 1

# =============================================================================
# CASE 19 — TWO JSON DOCUMENTS are refused before the formatter sees them.
#           O-07 ROUND-19 FINDING 1, and the reason it is a finding rather
#           than an enhancement: the guard it covers was added to
#           scripts/output.sh by O-07 round 18 and shipped with ZERO
#           coverage. Proven by the reviewer's mutation -- replacing the
#           guard's condition with `if false` left this suite at 57/0/0 and
#           test_o07_retained at 207/0. A guard no test can distinguish from
#           its own absence is not covered, and the CLAUDE.md TDD rule asks
#           for the failing test FIRST.
#           WHY IT MATTERS HERE RATHER THAN ONLY IN report.sh: `jq -e 'type
#           == "object"'` accepts a concatenated stream at rc 0, so without
#           this guard output.sh hands report.sh exactly the input that made
#           it print a fabricated table (O-07 round-18 F2). Both ends are
#           guarded on purpose; this case pins THIS end.
# =============================================================================
P="$WORK/p19"; scratch_project "$P" yes
make_stubs "$WORK/bin19" terraform twodocs
run_output "$P" "$WORK/bin19"
check "TWO JSON documents FAIL the task" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
# THE SENTENCE MUST BE output.sh'S OWN, NOT report.sh'S.
# FIRST VERSION OF THIS ASSERTION MATCHED "JSON documents, not one", AND
# THAT SUBSTRING OCCURS IN BOTH SCRIPTS' MESSAGES -- so with output.sh's
# guard disabled the stream fell through to report.sh, which refused it with
# its OWN count guard, and this case still passed. Measured: the mutation
# survived at 61/0/0. A case written to close a coverage gap, reproducing
# the gap. The discriminator is the verb: output.sh says the COMMAND
# "produced N JSON documents"; report.sh says "the input holds N".
has "$OUT" "output: FAILED" \
  && check "the failure is output.sh's own, not the formatter's" 0 \
  || check "the failure is output.sh's own, not the formatter's" 1
has "$OUT" "produced 2 JSON documents, not one" \
  && check "the failure says how many documents the COMMAND produced" 0 \
  || check "the failure says how many documents the COMMAND produced" 1
has "$OUT" "$P_R67_THE_INPUT_HOLDS" \
  && check "the refusal did NOT come from report.sh's count guard downstream" 1 \
  || check "the refusal did NOT come from report.sh's count guard downstream" 0
# SELF-PROOF: the stub's output really is multi-document AND really does pass
# the type check that used to be the only gate -- otherwise this case would
# be re-testing the not-JSON guard rather than the count guard.
printf '%s\n{}' '{"vnet_id":{"sensitive":false,"value":"x","type":"string"}}' > "$WORK/twodocs.json"
jq -e 'type == "object"' < "$WORK/twodocs.json" >/dev/null 2>&1 \
  && check "SELF-PROOF: \`jq -e type\` ACCEPTS the two-document stream, so the count guard is what refuses it" 0 \
  || check "SELF-PROOF: \`jq -e type\` ACCEPTS the two-document stream, so the count guard is what refuses it" 1
# ...and the regression this guard could cause: ONE object must still pass.
make_stubs "$WORK/bin19b" terraform plain
run_output "$P" "$WORK/bin19b"
check "SELF-PROOF: a SINGLE JSON object still succeeds under the count guard" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"

# =============================================================================
echo
echo "test_m08_output: $pass passed, $fail failed, $skipped skipped"
[ "$skipped" -eq 0 ] || echo "  NOTE: skipped assertions are NOT evidence — see the SKIP lines above."
[ "$fail" -eq 0 ] || exit 1
