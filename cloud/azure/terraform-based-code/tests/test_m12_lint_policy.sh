#!/usr/bin/env bash
# =============================================================================
# tests/test_m12_lint_policy.sh — the `lint` and `policy` tasks (M-12,
# PRD §14 T5/T6/T9, Tracker B-11 + D-05).
#
# TWO GATES THAT CAN BOTH PASS WHILE TESTING NOTHING, which is what most of
# this suite is about:
#
#   * `lint` runs two independent tools over the SAME file — yamllint for YAML
#     hygiene, `cue vet` for structure and types — plus check_refs over this
#     repo's own text. Running one and reporting all three is the obvious
#     failure, and so is stopping at the first failure and never reaching the
#     rest. A subtler one: `cue vet` passes against a schema that constrains
#     nothing, so the gate can be green with the schema truncated away (CASE
#     14).
#   * `policy` is worse. `opa eval` exits 0 when a rule is UNDEFINED, when the
#     policy directory is empty, and when the query matches nothing — so the
#     naive implementation reports "no violations" for a tree with no policies
#     at all, or a typo'd query. M-05's `test` task already had to learn this:
#     `terraform test` on zero test files prints "Success!" and exits 0. The
#     same shape, one epic later.
#
# WHAT `policy` READS. `opa eval` is given `terraform show -json <planfile>`
# and the rule set is `data.opencp.policy.deny`, a SET OF MESSAGES (D-05's
# package). A non-empty set is a violation; the messages are the report. The
# plan comes from `task plan` (M-06), so this task runs AFTER it — which is
# what PRD §13's CI job does: preflight, init, lint, validate, test, plan,
# policy.
#
# CASES: 1-15 — see the banners below; check_refs.py asserts the banners equal
# this declared set. Several carry lettered continuations — DERIVE them with
# `grep -o 'c[0-9]\+[a-z]\?"' rather than reading a list here, because the
# hand-written list went stale in the round that wrote it (it said `14b-14c`
# while 14d was being added in the same edit, and listed 5c while omitting 5d).
# They are fixtures under the same banner, not separate cases, and
# check_refs.py verifies banner NUMBERS only — nothing checks such a sentence.
# 13-15 were added in round 6, after review measured that
# `scripts/test.sh`'s copy of the opa-test gate had ZERO coverage (four
# separate mutations of it left the suite at 122/0), that a schema which
# constrains NOTHING passes `cue vet` and no fixture here could tell, and that
# the recursive `**/` in the *_test.rego count was never exercised.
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
  for s in refresh.sh destroy.sh up.sh up_level.sh lint.sh policy.sh; do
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
# THIS HARNESS IS INHERITED FROM tests/test_m09_tasks.sh, and the inheritance
# leaves dead weight that is honest to name rather than to describe as if it
# were used here. `up_level.sh` passes neither `-refresh-only` nor `-destroy`
# (grep: zero hits), so the stub's MODE recording and its `show -json`
# destroy-JSON arm are exercised by the M-09 suite, not this one; the mode the
# stub records here is always "apply". `scratch_project` likewise copies
# `refresh.sh` and `destroy.sh` because the shared helper does, and this suite
# runs neither. Kept rather than forked so the two suites' stubs cannot drift
# apart, which is worth more than the few unused branches cost.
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
  for b in rm jq yq cat bash head sed grep sleep python3; do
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
          # unconditionally, so removing the flag changed nothing and survived.
          # Here that would make every targeted plan report "nothing to do —
          # module.<level> is already converged" while changes were waiting.
        printf '    [ "$DETAILED" = "1" ] && exit 2\n'
        printf '    exit 0 ;;\n'
      fi
      printf '  show)\n'
      printf '    M="apply"; [ -f "$3" ] && M="$(cat "$3")"\n'
      printf '    if [ "$M" = "destroy" ]; then\n'
      printf '      echo %s\n' "'{\"format_version\":\"1.2\",\"configuration\":{},\"planned_values\":{},\"resource_changes\":[{\"address\":\"module.aks.azurerm_kubernetes_cluster.this\",\"change\":{\"actions\":[\"delete\"]}}]}'"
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
      printf '      echo %s\n' "'{\"format_version\":\"1.2\",\"configuration\":{},\"planned_values\":{},\"applyable\":true,\"complete\":true}'"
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
# ---- stubs for the three tools M-12 drives ---------------------------------
# make_tools <dir> <yamllint: ok|fail|none> <cue: ok|fail|none> <opa: ok|deny|error|none>
#
# Each records its argv to the same call log the terraform stub uses, so the
# assertions can read WHAT was linted and WHAT was handed to opa rather than
# trusting that the script said so.
make_tools() {
  local d="$1" yl="${2:-ok}" cu="${3:-ok}" op="${4:-ok}"
  mkdir -p "$d"
  local CALLS="$d/../calls.log" ALL="$d/../all_calls.log"
  [ -f "$CALLS" ] || : > "$CALLS"
  : >> "$ALL"
  if [ "$yl" != "none" ]; then
    {
      printf '#!/bin/bash\n'
      # `$'\n'`, NOT `$(printf "\n")`: command substitution STRIPS the trailing
      # newline, so the first version set NL to the EMPTY string, `${RAW%$NL}`
      # stripped nothing, and the stub reported a missing-newline error for
      # EVERY probe — five assertions red for a reason that had nothing to do
      # with the code under test. The stub is bash, so the ANSI-C quoted form
      # is available.
      printf 'NL=$%s\n' "'\\n'"
      printf 'printf "%%s | %%s | %%s\\n" "$PWD" "yamllint" "$*" >> %s\n' "$CALLS"
      printf 'printf "%%s | %%s | %%s\\n" "$PWD" "yamllint" "$*" >> %s\n' "$ALL"
      # THE CONFIG-LIVENESS PROBE IS A DIFFERENT CALL: `yamllint -c .yamllint -`
      # with a trailing-spaces document on stdin, which this repo's config must
      # flag. Answered before the real invocation, and — like the cue probe —
      # ON THE DOCUMENT rather than on argv alone, so mutating lint.sh's payload
      # is falsifiable. Mode `hollowcfg` models a `.yamllint` reduced to
      # `rules: {}`: it parses the document and reports nothing, which is what
      # real yamllint does with no rules (MEASURED, rc 0).
      printf 'for a in "$@"; do\n'
      printf '  if [ "$a" = "-" ]; then\n'
      # ADDITIVE, LIKE THE REAL TOOL — SHAPE TWENTY-ONE, and the sharpest one
      # in this item. The first version reported `new-line-at-end-of-file`
      # EXCLUSIVELY and exited BEFORE writing its probe log line. That bought a
      # "CAUGHT" verdict for deleting lint.sh's trailing newline on the reject
      # row — and the verdict was FICTIONAL. MEASURED on real yamllint 1.38.0, a
      # 230-char line with no final newline reports BOTH findings:
      #   1:221  error  line too long (230 > 220 characters)  (line-length)
      #   1:231  error  no new line character at the end of file
      # so lint.sh's attribution test matches `line-length`, the probe counts,
      # and the gate PASSES. Re-measured end to end against the REAL tools on a
      # tree copy with that newline deleted: `lint: OK`, rc 0. The mutation is a
      # NO-OP at the real config — the suite was going RED for a `lint.sh` the
      # real tool passes, and reddening 13 assertions including "every declared
      # rule is actually probed", which was FALSE: the rule WAS probed.
      #
      # This is the suite's own standard applied against itself. Probe A's file
      # half is RECORDED as an equivalent mutant precisely because "a stub
      # emitting a shape the tool does not produce would be testing a fiction";
      # holding that here and not there is two dispositions for one situation,
      # which is shape SIXTEEN. So: the model is ADDITIVE, the probe is logged
      # FIRST and unconditionally, and the trailing-newline axis is RE-RECORDED
      # as an equivalent mutant (see scripts/lint.sh) instead of counted caught.
      #
      # The capture is sentinel-guarded because `$(cat)` STRIPS trailing
      # newlines, which is what made the harness blind to this in the first
      # place.
      printf '    RAW="$(cat; printf X)"; RAW="${RAW%%X}"\n'
      printf '    DOC="${RAW%%$NL}"\n'
      printf '    YLCFG=""\n'
      printf '    _prev=""\n'
      printf '    for _a in "$@"; do [ "$_prev" = "-c" ] && YLCFG="$_a"; _prev="$_a"; done\n'
      printf '    printf "YL-PROBE | %%s | %%s\\n" "$YLCFG" "$DOC" >> %s\n' "$CALLS"
      printf '    printf "YL-PROBE | %%s | %%s\\n" "$YLCFG" "$DOC" >> %s\n' "$ALL"
      printf '    NLBAD=0\n'
      printf '    [ "$RAW" = "$DOC" ] && NLBAD=1\n'
      # ONE EMITTER, so every mode reports the way the tool does: the rule
      # finding when there is one, AND the newline finding when the document
      # lacks its final newline.
      printf '    emit() {\n'
      printf '      echo "stdin"\n'
      printf '      [ -n "$1" ] && echo "  1:1       error    probe violation  ($1)"\n'
      printf '      [ "$NLBAD" = "1" ] && echo "  1:231     error    no new line character at the end of file  (new-line-at-end-of-file)"\n'
      printf '      return 0\n'
      printf '    }\n'
      printf '    RULE=""\n'
      printf '    case "$DOC" in\n'
      printf '      *"   ")            RULE="trailing-spaces" ;;\n'
      printf '      *"a: 1"*"a: 2"*)   RULE="key-duplicates" ;;\n'
      printf '      *"a :  1"*)        RULE="colons" ;;\n'
      printf '    esac\n'
      # LENGTH LAST, so the shaped probes above are not mistaken for it, and
      # 220 is the real config's max: over it is a violation, under it is not.
      # `-gt 220`, matching the comment above and the real tool: a 221-char
      # line IS over 220 ("line too long (221 > 220)"). It read `-gt 221`,
      # which no probe sits on today — but this stub is the model every
      # interval claim in this suite is measured against, so an off-by-one
      # here is an off-by-one in the evidence.
      printf '    if [ -z "$RULE" ] && [ "${#DOC}" -gt 220 ]; then RULE="line-length"; fi\n'
      if [ "$yl" = "hollowcfg" ]; then
        printf '    exit 0\n'
      elif [ "$yl" = "onerule" ]; then
        # SHAPE SEVENTEEN's fixture: ONLY trailing-spaces is live. Every other
        # probe is accepted, which is exactly what a `.yamllint` reduced to
        # `rules: {trailing-spaces: enable}` does — MEASURED, and it let gate
        # [1/3] exit 0 on a document the real config rejects with seven
        # findings.
        printf '    if [ "$RULE" = "trailing-spaces" ]; then\n'
        printf '      echo "stdin"; echo "  1:9       error    trailing spaces  (trailing-spaces)"\n'
        printf '      exit 1\n'
        printf '    fi\n'
        printf '    exit 0\n'
      elif [ "$yl" = "shortmax" ]; then
        # THE LINE-LENGTH MAXIMUM LOWERED, which REJECTION ALONE CANNOT SEE: a
        # config with max 80 rejects the 230-char probe exactly as one with 220
        # does. So this mode rejects BOTH the long probe and the 200-char
        # control, and only the accept-side check distinguishes it.
        printf '    if [ "$RULE" = "line-length" ] || [ "${#DOC}" -gt 81 ]; then\n'
        printf '      emit "line-length"; exit 1\n'
        printf '    fi\n'
        # `|| NLBAD` because a document with NO rule violation and no final
        # newline still fails at the real tool. No probe reaches that path
        # today (the accept-side document is printed with a newline), so this
        # is fidelity, not coverage — stated as such.
        printf '    if [ -n "$RULE" ] || [ "$NLBAD" = "1" ]; then\n'
        printf '      emit "$RULE"; exit 1\n'
        printf '    fi\n'
        printf '    exit 0\n'
      elif [ "$yl" = "ylwarn" ]; then
        # THE OTHER HALF — SHAPE FOURTEEN. `trailing-spaces: {level: warning}`
        # is yamllint's documented way to soften a rule, and yamllint exits 0
        # on warnings without `--strict`. So the probe output NAMES THE RULE at
        # rc 0, and a check that reads only the name certifies live a config
        # gate [1/3] can never fail on. The two existing modes covered rc 0 +
        # SILENT (`hollowcfg`) and rc 1 + WRONG RULE (`ylnoattrib`); neither
        # could falsify the rc half, so dropping it left the suite at 180/0.
        # MEASURED on real yamllint 1.38.0, which prints exactly this.
        printf '    emit "trailing-spaces"; exit 0\n'
      elif [ "$yl" = "ylnoattrib" ]; then
        # REJECTS THE PROBE, BUT NOT FOR THE RULE UNDER TEST — a syntax error,
        # say. Without this the rule-name half of the check was unfalsifiable:
        # the only failing fixture also had rc 0, so the rc half answered for
        # both. Real yamllint reports a parse error exactly this way.
        #
        # ONLY THE PROBE DOCUMENTS, NOT THE 200-CHARACTER CONTROL. The first
        # version rejected everything, so the line-length accept-side check
        # ALSO failed and this fixture had two reasons to be red — which made
        # the attribution check's own mutation survive, over-determined in the
        # same way a case in tests/test_m05_tasks.sh once was. A fixture must be
        # red for ONE reason. (Named without a bare CASE token: unqualified, it
        # resolves against THIS file's banners, which stop at 15 — check_refs
        # rejected the first version of this comment for exactly that.)
        printf '    if [ -z "$RULE" ]; then exit 0; fi\n'
        printf '    emit "syntax"; exit 1\n'
      else
        # A LIVE CONFIG: every probed rule rejects its own document AT ERROR
        # LEVEL and names itself; anything else (the 200-char control, and the
        # input file itself) is accepted.
        # `|| NLBAD` because a document with NO rule violation and no final
        # newline still fails at the real tool. No probe reaches that path
        # today (the accept-side document is printed with a newline), so this
        # is fidelity, not coverage — stated as such.
        printf '    if [ -n "$RULE" ] || [ "$NLBAD" = "1" ]; then\n'
        printf '      emit "$RULE"; exit 1\n'
        printf '    fi\n'
        printf '    exit 0\n'
      fi
      printf '  fi\n'
      printf 'done\n'
      if [ "$yl" = "fail" ]; then
        printf 'echo "inputs/input.example.yaml:12:1: [error] too many blank lines (yamllint)" >&2\n'
        printf 'exit 1\n'
      else
        printf 'exit 0\n'
      fi
    } > "$d/yamllint"
    chmod +x "$d/yamllint"
  else
    rm -f "$d/yamllint"
  fi
  if [ "$cu" != "none" ]; then
    {
      printf '#!/bin/bash\n'
      printf 'printf "%%s | %%s | %%s\\n" "$PWD" "cue" "$*" >> %s\n' "$CALLS"
      printf 'printf "%%s | %%s | %%s\\n" "$PWD" "cue" "$*" >> %s\n' "$ALL"
      # THE SCHEMA PROBE IS A DIFFERENT CALL AND THE STUB MUST TELL THEM
      # APART. lint.sh asks `cue vet <schema> yaml: -` with a deliberately
      # invalid document on stdin, to establish that the schema constrains
      # ANYTHING at all; the real call is `cue vet <schema> <input>`. A stub
      # that exits 0 for both says "this schema accepts junk" and fails every
      # fixture — and one that exits 1 for both cannot distinguish a hollow
      # schema from a good one, which is the thing under test.
      #
      # `ok` and `fail` both REJECT the probe: that is what a schema with real
      # constraints does, and `fail` is about the INPUT, not the schema. Mode
      # `hollow` accepts it — a `package inputs`-only or truncated schema.cue,
      # measured against real cue v0.17.1 as exiting 0 on any input.
      #
      # AND IT ANSWERS ON THE DOCUMENT, not merely on the argv. Draining the
      # probe with `cat >/dev/null` and exiting 1 made the PAYLOAD
      # unfalsifiable: review changed it to malformed YAML (`project: [`) and
      # the suite stayed at 147/0, while the real gate then certified a
      # ZERO-BYTE schema as constraining — cue rejects malformed YAML for a
      # PARSE error. Same defect as the `opa test` directory argument one round
      # earlier, one tool over: a stub that ignores the argument under test
      # cannot falsify it.
      #
      # So the stub distinguishes the two rejections real cue makes, MEASURED
      # on v0.17.1:
      #   `project: "…"` against a constraining schema -> `conflicting values`,
      #      and the next line CITES the schema file
      #   `project: [` against anything -> `-:1: did not find expected node
      #      content`, which names no schema
      # It has no YAML parser, so it recognises exactly the one shape it is
      # meant to answer — a `project` key holding a quoted string — and treats
      # everything else as a parse error, which is what cue does with the
      # mutation under test.
      printf 'for a in "$@"; do\n'
      printf '  if [ "$a" = "yaml:" ]; then\n'
      printf '    DOC="$(cat)"\n'
      # THE PROBE DOCUMENT IS RECORDED. All 24 probe invocations have an
      # IDENTICAL command line (`vet <schema> yaml: -`), so the call log could
      # not tell them apart: narrowing REQUIRED_SECTIONS to `project` alone, or
      # deleting the field probe outright, left the suite green. Recorded as
      # CUE-PROBE lines so the assertions can require that every declared
      # section and every declared field was actually probed.
      printf '    printf "CUE-PROBE | %%s\\n" "$DOC" >> %s\n' "$CALLS"
      printf '    printf "CUE-PROBE | %%s\\n" "$DOC" >> %s\n' "$ALL"
      # THE ATTRIBUTION PATH IS DERIVED FROM THE DOCUMENT, not hardcoded to
      # `project`. lint.sh now probes twelve sections and one field inside each
      # (`network: {enabled: "yes"}` -> `network.enabled`,
      # `defaults: {lifecycle: {create: "yes"}}` -> `defaults.lifecycle.create`),
      # so a stub that only knew `project` would answer every other probe
      # wrongly and could not falsify any of them. Walk the nested braces the
      # way the probe writes them.
      printf '    PATHK="${DOC%%%%:*}"\n'
      printf '    REST="${DOC#*:}"\n'
      printf '    while :; do\n'
      printf '      REST="${REST#"${REST%%%%[![:space:]]*}"}"\n'
      printf '      case "$REST" in\n'
      printf '        "{"*)\n'
      printf '          REST="${REST#\\{}"\n'
      printf '          REST="${REST#"${REST%%%%[![:space:]]*}"}"\n'
      printf '          SUB="${REST%%%%:*}"\n'
      printf '          PATHK="$PATHK.$SUB"\n'
      printf '          REST="${REST#*:}" ;;\n'
      printf '        *) break ;;\n'
      printf '      esac\n'
      printf '    done\n'
      if [ "$cu" = "hollow" ]; then
        # A schema with no constraints accepts every document, well-formed or
        # not — measured against a `package inputs`-only and a zero-byte file.
        printf '    exit 0\n'
      elif [ "$cu" = "fieldnoattrib" ]; then
        # SECTION probes attribute correctly; FIELD probes do not. Without
        # this, probe B's attribution check was unfalsifiable: every fixture
        # that broke attribution broke it for BOTH probes, and probe A's own
        # check reported it first. A mode has to isolate the thing under test.
        printf '    case "$PATHK" in\n'
        printf '      *.*)\n'
        printf '        echo "somewhere.else: incomplete value bool:" >&2\n'
        printf '        echo "    ./$2:41:19" >&2\n'
        printf '        exit 1 ;;\n'
        printf '      *)\n'
        printf '        echo "$PATHK: conflicting values (mismatched types) (cue):" >&2\n'
        printf '        echo "    ./$2:89:10" >&2\n'
        printf '        exit 1 ;;\n'
        printf '    esac\n'
      elif [ "$cu" = "otherfield" ]; then
        # SHAPE TWELVE's fixture: the schema rejects the probe and the
        # diagnostic DOES cite the schema file — but for a different field.
        # This is what real cue does when `inputs/schema.cue` still requires
        # other keys but no longer says anything about `project`: the one-key
        # probe document fails on whatever else is required, the citation is
        # present, and a file-only attribution check certifies a schema that
        # has stopped constraining the very thing the probe advertises.
        # MEASURED on a project-less copy of the real schema:
        # `access.enabled: incomplete value bool`, citing the schema, with no
        # `project:` line anywhere.
        printf '    echo "access.enabled: incomplete value bool:" >&2\n'
        printf '    echo "    ./$2:41:19" >&2\n'
        printf '    exit 1\n'
      elif [ "$cu" = "noattrib" ]; then
        # REJECTS THE PROBE, BUT NOT AS A CONSTRAINT VIOLATION — shape eleven's
        # own fixture. This is what a parse or load error looks like: non-zero,
        # and naming no schema. `cue vet` answers exactly this way when the
        # probe payload is malformed YAML, and a hollow schema is then
        # certified as constraining unless the gate attributes the rejection.
        printf '    echo "-:1: did not find expected node content" >&2\n'
        printf '    exit 1\n'
      else
        printf '    case "$DOC" in\n'
        printf '      *:*)\n'
        printf '        echo "$PATHK: conflicting values (mismatched types) (cue):" >&2\n'
        # `$2`, NOT `$1`: the invocation is `cue vet <schema> yaml: -`, so the
        # schema is the SECOND argument. Citing $1 printed "./vet:89:10" and
        # lint.sh's attribution check correctly refused it — the stub was
        # wrong, not the script, and it said so in six assertions at once.
        printf '        echo "    ./$2:89:10" >&2\n'
        printf '        exit 1 ;;\n'
        printf '      *)\n'
        printf '        echo "-:1: did not find expected node content" >&2\n'
        printf '        exit 1 ;;\n'
        printf '    esac\n'
      fi
      printf '  fi\n'
      printf 'done\n'
      if [ "$cu" = "fail" ]; then
        printf 'echo "aks.nodeCount: conflicting values \\"three\\" and int (cue)" >&2\n'
        printf 'exit 1\n'
      else
        printf 'exit 0\n'
      fi
    } > "$d/cue"
    chmod +x "$d/cue"
  else
    rm -f "$d/cue"
  fi
  if [ "$op" != "none" ]; then
    {
      printf '#!/bin/bash\n'
      # ARGV IS RECORDED FIRST, ahead of the `test` branch. It used to be
      # recorded after, so `opa test` returned before writing anything and its
      # ARGUMENT was invisible: point the real gate at a directory that does
      # not exist (`opa test policyy`) and the suite stayed fully green. A stub
      # that does not record the argument under test cannot falsify it — the
      # same lesson `--stdin-input` taught two rounds earlier, in the same stub.
      # Only the argv moves up; the STDIN recording stays below, because
      # `opa test` is handed no stdin and `$(cat)` would block on it.
      printf 'printf "%%s | %%s | %%s\\n" "$PWD" "opa" "$*" >> %s\n' "$CALLS"
      printf 'printf "%%s | %%s | %%s\\n" "$PWD" "opa" "$*" >> %s\n' "$ALL"
      # `opa test` IS A SEPARATE SUBCOMMAND and the stub must answer it, or the
      # gate that runs the pack's own unit tests is unfalsifiable. It takes no
      # stdin and neither flag, so it is answered before both. Mode `testfail`
      # makes it fail; every other mode passes it.
      printf 'if [ "$1" = "test" ]; then\n'
      # AND IT HONOURS THE PATH IT IS GIVEN, the way real opa does: `opa test`
      # on a directory that does not exist exits 1 with a load error (measured
      # against opa 1.19.1). Without this the stub answered PASS for any
      # argument at all, which is what left the argument unfalsifiable even
      # once it was being recorded.
      printf '  if [ ! -d "$2" ]; then\n'
      printf '    echo "error: $2: no such file or directory" >&2\n'
      printf '    exit 1\n'
      printf '  fi\n'
      if [ "$op" = "testfail" ]; then
        printf '  echo "policy/aks.rego:12: FAIL: test_private_cluster_required"\n'
        printf '  echo "FAIL: 2/8"\n'
        printf '  exit 2\n'
      elif [ "$op" = "testzero" ]; then
        # REAL BEHAVIOUR, measured on opa 1.19.1: a pack whose rules are not
        # named `test_*` makes `opa test` exit 0 PRINTING NOTHING. No summary
        # line at all — not "PASS: 0/0". Both gates read the count out of that
        # line, so its ABSENCE is the signal, and a stub that printed a zero
        # summary would test a shape opa never emits.
        printf '  exit 0\n'
      else
        printf '  echo "PASS: 8/8"\n'
        printf '  exit 0\n'
      fi
      printf 'fi\n'
      # THE STDIN IS RECORDED, not just the argv. Without this nothing proved
      # the PLAN ever reaches opa: replacing the here-string with `<<<"{}"`
      # left the suite fully green, because every assertion read only the
      # command line. `policy` could have evaluated an empty document
      # forever. This is the wiring-vs-resource class R-10/R-31 exist for.
      printf 'printf "OPA-STDIN | %%s\\n" "$(cat)" >> %s\n' "$CALLS"
      # THE STUB HONOURS --stdin-input, because the flag is the whole point.
      # Without this the stub answered identically either way, so dropping the
      # flag from the real command was green — while real opa, given no input
      # document, matches nothing and reports no violations on a violating
      # plan. Measured. A stub that ignores the argument under test cannot
      # falsify it.
      # AND THE QUERY, which is the one argument that names WHAT is evaluated
      # and the one the stub never modelled — shape nineteen recurring. MEASURED:
      # `QUERY="data.opencp.policy.deny"` -> `...denyy` left the suite at 232/0,
      # because the only witness was a SUBSTRING match on the call log that
      # `denyy` satisfies, and `_want_pkg` is immune (`${QUERY%.*}` is unchanged
      # by the typo). Real opa returns bare `{}` for the typo, so the UNDEFINED
      # guard fires and the task fails CLOSED — a witness defect, not an
      # operator risk, but this suite states the "a stub that ignores the
      # argument under test cannot falsify it" lesson three times and had not
      # applied it here.
      printf 'QUERY_OK=0\n'
      printf 'for a in "$@"; do [ "$a" = "data.opencp.policy.deny" ] && QUERY_OK=1; done\n'
      printf 'if [ "$QUERY_OK" != "1" ]; then\n'
      printf '  echo "{}"\n'
      printf '  exit 0\n'
      printf 'fi\n'
      printf 'STDIN_FLAG=0\n'
      printf 'for a in "$@"; do [ "$a" = "--stdin-input" ] && STDIN_FLAG=1; done\n'
      # AND --format=json, for the same reason: everything the script parses
      # assumes that shape. A stub that answers JSON whatever it is asked
      # cannot falsify the flag; real opa asked for --format=pretty returns
      # text that fails the parse, so it fails closed but mis-diagnoses.
      printf 'JSON_FLAG=0\n'
      printf 'for a in "$@"; do [ "$a" = "--format=json" ] && JSON_FLAG=1; done\n'
      printf 'if [ "$JSON_FLAG" != "1" ]; then\n'
      printf '  echo "opa: pretty output, not JSON"\n'
      printf '  exit 0\n'
      printf 'fi\n'
      printf 'if [ "$STDIN_FLAG" != "1" ]; then\n'
      printf '  echo %s\n' "'{\"result\":[{\"expressions\":[{\"value\":[],\"text\":\"no-input\"}]}]}'"
      printf '  exit 0\n'
      printf 'fi\n'
      case "$op" in
        deny)
          # opa's real --format=json shape: result[].expressions[].value
          printf '%s\n' 'cat <<'"'"'J'"'"''
          printf '%s\n' '{"result":[{"expressions":[{"value":["azurerm_kubernetes_cluster \"module.aks.this\" must have private_cluster_enabled = true (DL-2/DL-5)"],"text":"data.opencp.policy.deny"}]}]}'
          printf '%s\n' 'J'
          printf 'exit 0\n' ;;
        error)
          # a COMPILE error: opa exits non-zero and prints to stderr
          printf 'echo "1 error occurred: policy/aks.rego:14: rego_parse_error" >&2\n'
          printf 'exit 1\n' ;;
        empty)
          # A RULE THAT FIRES WITH NO TEXT: the set is [""], not []. A bash
          # counter filtering empty lines called that zero — "no violations"
          # on a firing rule. Measured with real opa.
          printf '%s\n' 'cat <<'"'"'J'"'"''
          printf '%s\n' '{"result":[{"expressions":[{"value":[""],"text":"data.opencp.policy.deny"}]}]}'
          printf '%s\n' 'J'
          printf 'exit 0\n' ;;
        scalar)
          # A COMPLETE RULE's value: a bare STRING, not a set. `deny := msg`
          # instead of `deny contains msg` — one token apart, valid Rego,
          # compiles clean. MEASURED against opa 1.19.1 with a real plan: the
          # value comes back as a JSON string holding the denial message, and a
          # counter written as `[.value[]?]` silently yields 0. Without this
          # mode the type-check that catches it was unfalsifiable by this
          # suite; I had only proven it by hand.
          printf '%s\n' 'cat <<'"'"'J'"'"''
          printf '%s\n' '{"result":[{"expressions":[{"value":"cluster \"module.aks.this\" is not private","text":"data.opencp.policy.deny"}]}]}'
          printf '%s\n' 'J'
          printf 'exit 0\n' ;;
        undefined)
          # THE UNDEFINED QUERY, in the shape real opa ACTUALLY produces.
          # RE-MEASURED against opa 1.19.1: an undefined query AND an empty
          # `--data` directory both return the bare document `{}` with rc 0.
          # An earlier version of this stub emitted `{"result":[]}` — a shape
          # opa does not produce — which made the script's informative
          # UNDEFINED diagnosis unreachable in practice while the suite proved
          # it worked. The stub was testing a fiction; review caught it.
          printf '%s\n' 'cat <<'"'"'J'"'"''
          printf '%s\n' '{}'
          printf '%s\n' 'J'
          printf 'exit 0\n' ;;
        *)
          # NO violations: an EMPTY set. opa still exits 0 — which is exactly
          # the shape that makes "exit 0 means clean" a false reading.
          printf '%s\n' 'cat <<'"'"'J'"'"''
          printf '%s\n' '{"result":[{"expressions":[{"value":[],"text":"data.opencp.policy.deny"}]}]}'
          printf '%s\n' 'J'
          printf 'exit 0\n' ;;
      esac
    } > "$d/opa"
    chmod +x "$d/opa"
  else
    rm -f "$d/opa"
  fi
  return 0
}

# A terraform whose `show` FAILS — a plan file from another configuration, or
# a corrupt one. Without it nothing exercised the show-failure arm and deleting
# that arm survived the battery.
make_badshow() {
  local d="$1"
  mkdir -p "$d"
  # TRUNCATES THE CALL LOG, like make_stubs does. It did not, and the log from
  # the previous fixture made "nothing is evaluated after a failed show" fail
  # against a stale `| opa |` line — the assertion was right and the harness
  # was lying to it.
  # THE BASE BINARIES TOO. make_stubs links these; these two stubs did not, so
  # the fixtures using them had no jq — and policy.sh's new jq guard fired
  # first, which was the guard working correctly on an incomplete fixture.
  for b in rm jq yq cat bash head sed grep sleep python3; do
    real="$(command -v "$b" 2>/dev/null)" || continue
    [ -n "$real" ] && ln -sf "$real" "$d/$b"
  done
  : > "$d/../calls.log"
  : >> "$d/../all_calls.log"
  {
    printf '#!/bin/bash\n'
    printf 'printf "%%s | %%s | %%s\\n" "$PWD" "terraform" "$*" >> %s\n' "$d/../calls.log"
    printf 'printf "%%s | %%s | %%s\\n" "$PWD" "terraform" "$*" >> %s\n' "$d/../all_calls.log"
    printf 'case "$1" in\n'
    printf '  show) echo "Error: Failed to read the given file as a state or plan file" >&2; exit 1 ;;\n'
    printf '  *) exit 0 ;;\n'
    printf 'esac\n'
  } > "$d/terraform"
  chmod +x "$d/terraform"
}

# A terraform whose `show -json` emits a SENTINEL key, so the assertion that
# the plan reaches opa is about THIS document rather than about any JSON.
make_sentinelshow() {
  local d="$1"
  mkdir -p "$d"
  # THE BASE BINARIES TOO. make_stubs links these; these two stubs did not, so
  # the fixtures using them had no jq — and policy.sh's new jq guard fired
  # first, which was the guard working correctly on an incomplete fixture.
  for b in rm jq yq cat bash head sed grep sleep python3; do
    real="$(command -v "$b" 2>/dev/null)" || continue
    [ -n "$real" ] && ln -sf "$real" "$d/$b"
  done
  : > "$d/../calls.log"
  : >> "$d/../all_calls.log"
  {
    printf '#!/bin/bash\n'
    printf 'printf "%%s | %%s | %%s\\n" "$PWD" "terraform" "$*" >> %s\n' "$d/../calls.log"
    printf 'printf "%%s | %%s | %%s\\n" "$PWD" "terraform" "$*" >> %s\n' "$d/../all_calls.log"
    printf 'case "$1" in\n'
    printf '  show) echo %s ;;\n' \
      "'"'{"format_version":"1.2","configuration":{},"planned_values":{},"resource_changes":[],"m12_sentinel":"PLAN-REACHED-OPA"}'"'"
    printf '  *) exit 0 ;;\n'
    printf 'esac\n'
  } > "$d/terraform"
  chmod +x "$d/terraform"
}

# A terraform whose `show -json` returns a STATE document — which it does, and
# exits 0, when PLAN_OUT points at a state file. It carries neither
# `configuration` nor `planned_values`, so it evaluates to zero violations and
# reports success unless the shape is checked.
make_stateshow() {
  local d="$1"
  mkdir -p "$d"
  for b in rm jq yq cat bash head sed grep sleep python3; do
    real="$(command -v "$b" 2>/dev/null)" || continue
    [ -n "$real" ] && ln -sf "$real" "$d/$b"
  done
  : > "$d/../calls.log"
  : >> "$d/../all_calls.log"
  {
    printf '#!/bin/bash\n'
    printf 'printf "%%s | %%s | %%s\\n" "$PWD" "terraform" "$*" >> %s\n' "$d/../calls.log"
    printf 'printf "%%s | %%s | %%s\\n" "$PWD" "terraform" "$*" >> %s\n' "$d/../all_calls.log"
    printf 'case "$1" in\n'
    printf '  show) echo %s ;;\n' "'"'{"format_version":"1.0","terraform_version":"1.15.8","values":{}}'"'"
    printf '  *) exit 0 ;;\n'
    printf 'esac\n'
  } > "$d/terraform"
  chmod +x "$d/terraform"
}

# A terraform whose `show -json` prints a JSON SCALAR rather than an object.
make_scalarshow() {
  local d="$1"
  mkdir -p "$d"
  for b in rm jq yq cat bash head sed grep sleep python3; do
    real="$(command -v "$b" 2>/dev/null)" || continue
    [ -n "$real" ] && ln -sf "$real" "$d/$b"
  done
  : > "$d/../calls.log"
  : >> "$d/../all_calls.log"
  {
    printf '#!/bin/bash\n'
    printf 'printf "%%s | %%s | %%s\\n" "$PWD" "terraform" "$*" >> %s\n' "$d/../calls.log"
    printf 'printf "%%s | %%s | %%s\\n" "$PWD" "terraform" "$*" >> %s\n' "$d/../all_calls.log"
    printf 'case "$1" in\n'
    printf '  show) echo %s ;;\n' "'"'"'"not an object"'"'"'"
    printf '  *) exit 0 ;;\n'
    printf 'esac\n'
  } > "$d/terraform"
  chmod +x "$d/terraform"
}

# A project with the things M-12 needs: a schema, a yamllint config, a policy
# pack and (for `policy`) a plan file.
scratch_m12() {  # scratch_m12 <dir> <policies: yes|empty|none|tests> <plan: yes|no> [refs: ok|refsfail]
  local d="$1" pol="${2:-yes}" plan="${3:-yes}"
  scratch_project "$d" yes false
  # MODELS THE REAL .yamllint's DECLARED SHAPE, not just its existence. Gate
  # [1/3] now rot-proofs its rule list against the config the way the schema
  # probe does: `extends: default` is where trailing-spaces, key-duplicates and
  # colons come from, and `line-length` must be configured because this repo's
  # inputs run past yamllint's 80-char default by design (B-11 sets 220). A
  # fixture carrying only `extends: default` is the gutted config that check
  # exists to reject, and every lint fixture failed on it the moment the check
  # landed.
  printf 'extends: default\nrules:\n  line-length:\n    max: 220\n' > "$d/.yamllint"
  # ALL TWELVE TOP-LEVEL SECTIONS, because lint.sh now checks its declared
  # REQUIRED_SECTIONS list against what the schema actually declares before it
  # probes anything — a fixture schema carrying only `project` is exactly the
  # truncated file that check exists to reject, and every lint fixture would
  # fail on it. The bodies stay empty: the STUB decides what cue answers, and
  # what this file has to provide is the DECLARATION the rot-proofing reads.
  # Derived from inputs/schema.cue's own twelve top-level fields.
  {
    printf 'package inputs\n\n'
    for _sec in project backend config execution defaults network identity \
                egress aks bastion access dnsResolver; do
      printf '%s: {}\n' "$_sec"
    done
  } > "$d/inputs/schema.cue"
  # A check_refs.py THE FIXTURE OWNS. lint's third gate runs it, and a missing
  # one is a FAILURE rather than a skip (same reason the linters are), so every
  # fixture needs one. Mode `refs` decides whether it passes or fails.
  mkdir -p "$d/tests"
  # IT HAS TO ANSWER `--selftest` TOO. Gate [3/3] now probes the checker with
  # its own selftest before trusting it, because review truncated the real
  # tests/check_refs.py to ZERO BYTES and the gate reported OK — python3 exits
  # 0 on an empty file while the summary claimed "references and table arity
  # check out". Mode `hollowrefs` is that zero-byte shape: silent, rc 0, for
  # both invocations.
  case "${4:-ok}" in
    refsfail)
      printf '%s\n' \
        'import sys' \
        'if "--selftest" in sys.argv:' \
        '    print("check_refs selftest: 3/3 cases as expected"); sys.exit(0)' \
        'print("check_refs: FAIL — DANGLING case(x) -> 99")' \
        'sys.exit(1)' > "$d/tests/check_refs.py" ;;
    hollowrefs)
      : > "$d/tests/check_refs.py" ;;
    selftestfail)
      # PRINTS THE SUMMARY LINE AND EXITS 1 — which is what the REAL checker
      # does when cases fail: tests/check_refs.py prints
      # "check_refs selftest: N/M cases as expected ..." and only THEN returns
      # 1. So a broken checker satisfies a `*"cases as expected"*` test, and
      # dropping the rc half of the probe left both suites green. The
      # `hollowrefs` mode above covers only the empty-output half.
      printf '%s\n' \
        'import sys' \
        'if "--selftest" in sys.argv:' \
        '    print("check_refs selftest: 2/3 cases as expected")' \
        '    print("FAILED: arity[1]")' \
        '    sys.exit(1)' \
        'print("check_refs: clean")' > "$d/tests/check_refs.py" ;;
    *)
      printf '%s\n' \
        'import sys' \
        'if "--selftest" in sys.argv:' \
        '    print("check_refs selftest: 3/3 cases as expected"); sys.exit(0)' \
        'print("check_refs: clean")' > "$d/tests/check_refs.py" ;;
  esac
  case "$pol" in
    yes)   mkdir -p "$d/policy"
           printf 'package opencp.policy\n\ndeny contains msg if { false; msg := "x" }\n' \
             > "$d/policy/aks.rego" ;;
    empty) mkdir -p "$d/policy" ;;
    tests) mkdir -p "$d/policy"
           # ONLY *_test.rego: opa's own fixtures, which define no guardrails.
           # A directory like this must not count as a policy pack.
           printf 'package opencp.policy\n\ntest_x if { true }\n' \
             > "$d/policy/aks_test.rego" ;;
    none)  : ;;
  esac
  [ "$plan" = "yes" ] && printf 'apply\n' > "$d/tfplan"
  return 0
}

# ---- a scratch project for scripts/test.sh ---------------------------------
# CASE 13 drives `test.sh`, which lint/policy fixtures cannot serve: it needs
# .terraform/, native test files and an IaC binary that answers `test`.
# scratch_testsh <dir> <policy: pack|none>
scratch_testsh() {
  local d="$1" pol="${2:-pack}"
  rm -rf "$d"; mkdir -p "$d/scripts" "$d/tests" "$d/.terraform"
  cp "$SELF_DIR/scripts/test.sh" "$d/scripts/test.sh" \
    || die "scratch_testsh: scripts/test.sh is missing"
  # ONE native test file. With zero, test.sh fails the native layer by design
  # and every rc assertion below would read that failure instead of the opa
  # layer's — two reds under one assertion.
  printf 'run "x" {\n  command = plan\n}\n' > "$d/tests/x.tftest.hcl"
  if [ "$pol" = "pack" ]; then
    mkdir -p "$d/policy"
    printf 'package opencp.policy\n\ndeny contains msg if { false; msg := "x" }\n' \
      > "$d/policy/aks.rego"
    printf 'package opencp.policy\n\ntest_x if { true }\n' > "$d/policy/aks_test.rego"
  fi
  return 0
}

# make_testiac <dir> — an IaC stub that answers `terraform test` successfully.
# make_stubs' terraform answers plan/show/apply and falls through to `exit 0`
# for anything else, which test.sh correctly reads as "exited 0 but reported no
# passing runs" — a red in the NATIVE layer that would mask the opa layer.
make_testiac() {
  local d="$1" real
  mkdir -p "$d"
  local CALLS="$d/../calls.log" ALL="$d/../all_calls.log"
  : > "$CALLS"; : >> "$ALL"
  # `timeout` is what test.sh bounds suites with — absent, it WARNS and runs
  # unbounded, a real difference in behaviour and not one this case is testing.
  # `sed` is linked for nothing test.sh still does: it read opa's PASS count
  # with `sed -n` until review had that replaced by a builtin `[[ =~ ]]`, and
  # this sentence was one of three places the retired justification survived
  # the edit that retired it.
  for b in rm cat bash sed grep timeout; do
    real="$(command -v "$b")" || die "make_testiac: no $b on PATH to link"
    ln -sf "$real" "$d/$b"
  done
  {
    printf '#!/bin/bash\n'
    printf 'printf "%%s | %%s | %%s\\n" "$PWD" "terraform" "$*" >> %s\n' "$CALLS"
    printf 'printf "%%s | %%s | %%s\\n" "$PWD" "terraform" "$*" >> %s\n' "$ALL"
    printf 'case "$1" in\n'
    printf '  test) echo "Success! 3 passed, 0 failed."; exit 0 ;;\n'
    printf '  *) exit 0 ;;\n'
    printf 'esac\n'
  } > "$d/terraform"
  chmod +x "$d/terraform"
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
P_R67_APPLY=' apply'
SAMPLE_R67_APPLY='< apply>'
P_R67_OPA_TEST_PASS='(opa test)              PASS'
SAMPLE_R67_OPA_TEST_PASS='<(opa test)              PASS>'
P_R67_N0_SUITE_S_DID_NOT_PASS='0 suite(s) did not pass'
SAMPLE_R67_N0_SUITE_S_DID_NOT_PASS='<0 suite(s) did not pass>'
P_R67_FAILED='FAILED'
SAMPLE_R67_FAILED='<FAILED>'
P_R67_ALL_SUITES_PASSED='all suites passed'
SAMPLE_R67_ALL_SUITES_PASSED='<all suites passed>'
P_R67_CHECK_REFS_CHECKS_THIS_REP='check_refs checks this REPO'
SAMPLE_R67_CHECK_REFS_CHECKS_THIS_REP='<check_refs checks this REPO>'
P_R67_CUE_VET_CHECKS_STRUCTURE='cue vet checks STRUCTURE'
SAMPLE_R67_CUE_VET_CHECKS_STRUCTURE='<cue vet checks STRUCTURE>'
P_R67_HELPERS_REGO='helpers.rego'
SAMPLE_R67_HELPERS_REGO='<helpers.rego>'
P_R67_LINT_OK='lint: OK'
SAMPLE_R67_LINT_OK='<lint: OK>'
P_R67_PACKAGE_NONE='package=none'
SAMPLE_R67_PACKAGE_NONE='<package=none>'
P_R67_PLAN_OUT='plan -out'
SAMPLE_R67_PLAN_OUT='<plan -out>'
P_R67_POLICY_OK='policy: OK'
SAMPLE_R67_POLICY_OK='<policy: OK>'
P_R67_SHOW_JSON='show -json'
SAMPLE_R67_SHOW_JSON='<show -json>'
P_R67_YAMLLINT_CHECKS_STYLE='yamllint checks STYLE'
SAMPLE_R67_YAMLLINT_CHECKS_STYLE='<yamllint checks STYLE>'
P_R67_OPA_EVAL='| opa | eval'
SAMPLE_R67_OPA_EVAL='<| opa | eval>'
case "$SAMPLE_R67_APPLY" in *"$P_R67_APPLY"*) check "WITNESS: P_R67_APPLY still matches the string it forbids (SAMPLE_R67_APPLY)" 0;; *) check "WITNESS: P_R67_APPLY still matches the string it forbids (SAMPLE_R67_APPLY)" 1;; esac
case "$SAMPLE_R67_OPA_TEST_PASS" in *"$P_R67_OPA_TEST_PASS"*) check "WITNESS: P_R67_OPA_TEST_PASS still matches the string it forbids (SAMPLE_R67_OPA_TEST_PASS)" 0;; *) check "WITNESS: P_R67_OPA_TEST_PASS still matches the string it forbids (SAMPLE_R67_OPA_TEST_PASS)" 1;; esac
case "$SAMPLE_R67_N0_SUITE_S_DID_NOT_PASS" in *"$P_R67_N0_SUITE_S_DID_NOT_PASS"*) check "WITNESS: P_R67_N0_SUITE_S_DID_NOT_PASS still matches the string it forbids (SAMPLE_R67_N0_SUITE_S_DID_NOT_PASS)" 0;; *) check "WITNESS: P_R67_N0_SUITE_S_DID_NOT_PASS still matches the string it forbids (SAMPLE_R67_N0_SUITE_S_DID_NOT_PASS)" 1;; esac
case "$SAMPLE_R67_FAILED" in *"$P_R67_FAILED"*) check "WITNESS: P_R67_FAILED still matches the string it forbids (SAMPLE_R67_FAILED)" 0;; *) check "WITNESS: P_R67_FAILED still matches the string it forbids (SAMPLE_R67_FAILED)" 1;; esac
case "$SAMPLE_R67_ALL_SUITES_PASSED" in *"$P_R67_ALL_SUITES_PASSED"*) check "WITNESS: P_R67_ALL_SUITES_PASSED still matches the string it forbids (SAMPLE_R67_ALL_SUITES_PASSED)" 0;; *) check "WITNESS: P_R67_ALL_SUITES_PASSED still matches the string it forbids (SAMPLE_R67_ALL_SUITES_PASSED)" 1;; esac
case "$SAMPLE_R67_CHECK_REFS_CHECKS_THIS_REP" in *"$P_R67_CHECK_REFS_CHECKS_THIS_REP"*) check "WITNESS: P_R67_CHECK_REFS_CHECKS_THIS_REP still matches the string it forbids (SAMPLE_R67_CHECK_REFS_CHECKS_THIS_REP)" 0;; *) check "WITNESS: P_R67_CHECK_REFS_CHECKS_THIS_REP still matches the string it forbids (SAMPLE_R67_CHECK_REFS_CHECKS_THIS_REP)" 1;; esac
case "$SAMPLE_R67_CUE_VET_CHECKS_STRUCTURE" in *"$P_R67_CUE_VET_CHECKS_STRUCTURE"*) check "WITNESS: P_R67_CUE_VET_CHECKS_STRUCTURE still matches the string it forbids (SAMPLE_R67_CUE_VET_CHECKS_STRUCTURE)" 0;; *) check "WITNESS: P_R67_CUE_VET_CHECKS_STRUCTURE still matches the string it forbids (SAMPLE_R67_CUE_VET_CHECKS_STRUCTURE)" 1;; esac
case "$SAMPLE_R67_HELPERS_REGO" in *"$P_R67_HELPERS_REGO"*) check "WITNESS: P_R67_HELPERS_REGO still matches the string it forbids (SAMPLE_R67_HELPERS_REGO)" 0;; *) check "WITNESS: P_R67_HELPERS_REGO still matches the string it forbids (SAMPLE_R67_HELPERS_REGO)" 1;; esac
case "$SAMPLE_R67_LINT_OK" in *"$P_R67_LINT_OK"*) check "WITNESS: P_R67_LINT_OK still matches the string it forbids (SAMPLE_R67_LINT_OK)" 0;; *) check "WITNESS: P_R67_LINT_OK still matches the string it forbids (SAMPLE_R67_LINT_OK)" 1;; esac
case "$SAMPLE_R67_PACKAGE_NONE" in *"$P_R67_PACKAGE_NONE"*) check "WITNESS: P_R67_PACKAGE_NONE still matches the string it forbids (SAMPLE_R67_PACKAGE_NONE)" 0;; *) check "WITNESS: P_R67_PACKAGE_NONE still matches the string it forbids (SAMPLE_R67_PACKAGE_NONE)" 1;; esac
case "$SAMPLE_R67_PLAN_OUT" in *"$P_R67_PLAN_OUT"*) check "WITNESS: P_R67_PLAN_OUT still matches the string it forbids (SAMPLE_R67_PLAN_OUT)" 0;; *) check "WITNESS: P_R67_PLAN_OUT still matches the string it forbids (SAMPLE_R67_PLAN_OUT)" 1;; esac
case "$SAMPLE_R67_POLICY_OK" in *"$P_R67_POLICY_OK"*) check "WITNESS: P_R67_POLICY_OK still matches the string it forbids (SAMPLE_R67_POLICY_OK)" 0;; *) check "WITNESS: P_R67_POLICY_OK still matches the string it forbids (SAMPLE_R67_POLICY_OK)" 1;; esac
case "$SAMPLE_R67_SHOW_JSON" in *"$P_R67_SHOW_JSON"*) check "WITNESS: P_R67_SHOW_JSON still matches the string it forbids (SAMPLE_R67_SHOW_JSON)" 0;; *) check "WITNESS: P_R67_SHOW_JSON still matches the string it forbids (SAMPLE_R67_SHOW_JSON)" 1;; esac
case "$SAMPLE_R67_YAMLLINT_CHECKS_STYLE" in *"$P_R67_YAMLLINT_CHECKS_STYLE"*) check "WITNESS: P_R67_YAMLLINT_CHECKS_STYLE still matches the string it forbids (SAMPLE_R67_YAMLLINT_CHECKS_STYLE)" 0;; *) check "WITNESS: P_R67_YAMLLINT_CHECKS_STYLE still matches the string it forbids (SAMPLE_R67_YAMLLINT_CHECKS_STYLE)" 1;; esac
case "$SAMPLE_R67_OPA_EVAL" in *"$P_R67_OPA_EVAL"*) check "WITNESS: P_R67_OPA_EVAL still matches the string it forbids (SAMPLE_R67_OPA_EVAL)" 0;; *) check "WITNESS: P_R67_OPA_EVAL still matches the string it forbids (SAMPLE_R67_OPA_EVAL)" 1;; esac


# CASE 1 — `lint` runs BOTH tools, over the input file, and says so.
# =============================================================================
P="$WORK/c1"; scratch_m12 "$P" yes yes
make_stubs "$WORK/bin1" terraform
make_tools "$WORK/bin1" ok ok ok
run_task lint.sh "$P" "$WORK/bin1"
check "lint succeeds when both tools pass" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
# EACH GATE'S OK LINE, AND THE SUCCESS SENTENCE. Review measured five
# operator-facing lines surviving mutation: hardcoding any gate's status line
# to "OK" prints `lint: [1/3] yamllint OK` directly above `lint: FAILED —
# yamllint rejected this tree` — the false-diagnosis class this suite pins at
# the VERDICT level (CASES 2/3/4c) and had never pinned at the GATE level.
# Deleting the success sentence also survived, and THAT sentence's falsity over
# a zero-byte checker is what justified gate [3/3]'s liveness probe.
# The presence assertions here are only half: hardcoding is caught by the
# ABSENCE assertions added to CASES 2 and 3, where the gate must say FAILED.
has "$OUT" "lint: [1/3] yamllint OK" \
  && check "and gate [1/3] reports OK by name" 0 \
  || check "and gate [1/3] reports OK by name" 1
has "$OUT" "lint: [2/3] cue vet OK" \
  && check "and gate [2/3] reports OK by name" 0 \
  || check "and gate [2/3] reports OK by name" 1
has "$OUT" "lint: [3/3] check_refs OK" \
  && check "and gate [3/3] reports OK by name" 0 \
  || check "and gate [3/3] reports OK by name" 1
has "$OUT" "references and table arity check out" \
  && check "and the success sentence states what was checked" 0 \
  || check "and the success sentence states what was checked" 1
file_has "$WORK/calls.log" "| yamllint |" \
  && check "lint runs yamllint" 0 || check "lint runs yamllint" 1
file_has "$WORK/calls.log" "| cue |" \
  && check "lint runs cue" 0 || check "lint runs cue" 1
# PER TOOL, not over the whole log. "both are pointed at the input file" was
# satisfied by the YAMLLINT line alone, so pointing cue at a different file
# entirely (`cue vet "$SCHEMA" /etc/hostname`) left the suite green — the
# structural half of the gate was never proven to read the file under test.
_yl_line=''; _cue_line=''
while IFS= read -r _l; do
  case "$_l" in
    *"| yamllint |"*) _yl_line="$_l" ;;
    *"| cue |"*)      _cue_line="$_l" ;;
  esac
done < "$WORK/calls.log"
has "$_yl_line" "inputs/input.example.yaml" \
  && check "yamllint is pointed at the input file" 0 \
  || check "yamllint is pointed at the input file" 1
has "$_cue_line" "inputs/input.example.yaml" \
  && check "and cue is pointed at the SAME file" 0 \
  || check "and cue is pointed at the SAME file" 1
file_has "$WORK/calls.log" "inputs/schema.cue" \
  && check "cue is given the schema to vet against" 0 \
  || check "cue is given the schema to vet against" 1
has "$OUT" "$P_R67_FAILED" && check "a clean lint does not announce a failure" 1 \
                    || check "a clean lint does not announce a failure" 0

# CASE 2 — a YAML style violation FAILS the task, and the tool's own message
# reaches the operator rather than a summary of it.
# =============================================================================
P="$WORK/c2"; scratch_m12 "$P" yes yes
make_stubs "$WORK/bin2" terraform
make_tools "$WORK/bin2" fail ok ok
run_task lint.sh "$P" "$WORK/bin2"
check "a yamllint violation FAILS lint" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
# AND GATE [1/3]'s OWN LINE SAYS FAILED, NOT OK. Hardcoding that line to "OK"
# survived every earlier assertion, because the presence check in CASE 1 is
# satisfied by a hardcoded line too. Only the absence check here falsifies it.
has "$OUT" "lint: [1/3] yamllint FAILED" \
  && check "and gate [1/3]'s own line says FAILED" 0 \
  || check "and gate [1/3]'s own line says FAILED" 1
has "$OUT" "lint: [1/3] yamllint OK" \
  && check "and never says OK on the same run" 1 \
  || check "and never says OK on the same run" 0
has "$OUT" "too many blank lines" \
  && check "yamllint's own message reaches the operator" 0 \
  || check "yamllint's own message reaches the operator" 1
# AND THE SUMMARY BLAMES ONLY YAMLLINT. Five mutations to lint's diagnosis
# survived because CASE 2 and CASE 3 read only rc and the tool's own message —
# the summary itself was unasserted for every combination except
# check_refs-only. Each of these fails a distinct one of them.
has "$OUT" "yamllint rejected this tree" \
  && check "the summary names yamllint as the failing gate" 0 \
  || check "the summary names yamllint as the failing gate" 1
has "$OUT" "$P_R67_CUE_VET_CHECKS_STRUCTURE" \
  && check "and does NOT blame cue vet, which passed" 1 \
  || check "and does NOT blame cue vet, which passed" 0
has "$OUT" "$P_R67_CHECK_REFS_CHECKS_THIS_REP" \
  && check "and does NOT blame check_refs, which passed" 1 \
  || check "and does NOT blame check_refs, which passed" 0
has "$OUT" "BOTH input-file gates failed" \
  && check "and does NOT claim BOTH input gates failed" 1 \
  || check "and does NOT claim BOTH input gates failed" 0

# CASE 3 — a SCHEMA violation fails too, and — the half a naive implementation
# gets wrong — cue still RUNS when yamllint has already failed. Two independent
# gates over the same file; stopping at the first hides the second.
# =============================================================================
P="$WORK/c3"; scratch_m12 "$P" yes yes
make_stubs "$WORK/bin3" terraform
make_tools "$WORK/bin3" ok fail ok
run_task lint.sh "$P" "$WORK/bin3"
check "a cue violation FAILS lint" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "lint: [2/3] cue vet FAILED" \
  && check "and gate [2/3]'s own line says FAILED" 0 \
  || check "and gate [2/3]'s own line says FAILED" 1
has "$OUT" "lint: [2/3] cue vet OK" \
  && check "and never says OK on the same run" 1 \
  || check "and never says OK on the same run" 0
has "$OUT" "conflicting values" \
  && check "cue's own message reaches the operator" 0 \
  || check "cue's own message reaches the operator" 1
# THE MIRROR OF CASE 2's SUMMARY ASSERTIONS. Without this pair the `&&`->`||`
# mutation on the BOTH-gates condition was indistinguishable: the only fixture
# reading the summary had YL=0 and CUE=0, where the two operators agree.
has "$OUT" "cue-vet rejected this tree" \
  && check "the summary names cue-vet as the failing gate" 0 \
  || check "the summary names cue-vet as the failing gate" 1
has "$OUT" "$P_R67_YAMLLINT_CHECKS_STYLE" \
  && check "and does NOT blame yamllint, which passed" 1 \
  || check "and does NOT blame yamllint, which passed" 0
has "$OUT" "BOTH input-file gates failed" \
  && check "and does NOT claim BOTH input gates failed either" 1 \
  || check "and does NOT claim BOTH input gates failed either" 0
P="$WORK/c3b"; scratch_m12 "$P" yes yes
make_stubs "$WORK/bin3b" terraform
make_tools "$WORK/bin3b" fail fail ok
run_task lint.sh "$P" "$WORK/bin3b"
file_has "$WORK/calls.log" "| cue |" \
  && check "cue still runs when yamllint has already failed" 0 \
  || check "cue still runs when yamllint has already failed" 1
# AND THE BOTH-GATES LINE IS PINNED ON ITS PRESENT SIDE. Its only three
# witnesses were ABSENCE assertions (in fixtures where exactly one input gate
# fails), so deleting the line entirely left the suite green — one-sided witness
# again. This fixture is the one that reaches it: yamllint AND cue both fail.
has "$OUT" "BOTH input-file gates failed" \
  && check "and the summary says BOTH input-file gates failed" 0 \
  || check "and the summary says BOTH input-file gates failed" 1
has "$OUT" "too many blank lines" && has "$OUT" "conflicting values" \
  && check "and BOTH failures are reported, not just the first" 0 \
  || check "and BOTH failures are reported, not just the first" 1

# CASE 4 — a MISSING tool fails loudly. Neither may be skipped: a lint task
# that silently passes because the linter is absent is the worst of both.
# =============================================================================
for _t in yamllint cue; do
  P="$WORK/c4_$_t"; scratch_m12 "$P" yes yes
  make_stubs "$WORK/bin4_$_t" terraform
  case "$_t" in
    yamllint) make_tools "$WORK/bin4_$_t" none ok ok ;;
    cue)      make_tools "$WORK/bin4_$_t" ok none ok ;;
  esac
  run_task lint.sh "$P" "$WORK/bin4_$_t"
  check "[$_t] a missing linter FAILS lint" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
  # PINNED TO THE SCRIPT'S OWN MESSAGE. `has "$OUT" "$_t"` passed for the wrong
  # reason: with the tool absent bash itself prints "yamllint: command not
  # found", which contains the tool name — so the assertion held even with the
  # guard deleted. Measured; it is the vacuity class this repo keeps finding.
  has "$OUT" "lint: FAILED — $_t is not on PATH" \
    && check "[$_t] and the failure is lint's own, naming the tool" 0 \
    || check "[$_t] and the failure is lint's own, naming the tool" 1
  # AND IT REFUSES BEFORE LINTING ANYTHING, which is what distinguishes the
  # guard from the run failing later on its own: deleting the guard's exit left
  # every other assertion green because the absent tool fails anyway.
  # THE *OTHER* TOOL'S ABSENCE. Checking for `| cue |` in the cue iteration is
  # unfalsifiable — the cue stub was deleted, so it can never appear. Each
  # iteration now asserts that the tool which IS present was not run.
  case "$_t" in
    yamllint) _other="| cue |" ;;
    cue)      _other="| yamllint |" ;;
  esac
  file_has "$WORK/calls.log" "$_other" \
    && check "[$_t] and the OTHER linter is not run after the refusal" 1 \
    || check "[$_t] and the OTHER linter is not run after the refusal" 0
done

# CASE 4 (continued) — THE THIRD GATE. M-12's row says "When building `lint`,
# add `check_refs`", so lint runs it over this repo's own text: comments citing
# a check/run/fixture that does not exist, and markdown table rows whose cell
# count disagrees with their header. That second one caught two of my own edits
# during M-10, so it is not hypothetical. A failing check_refs must fail lint,
# and a MISSING one must fail too rather than skip — the same rule the two
# linters follow, for the same reason.
P="$WORK/c4c"; scratch_m12 "$P" yes yes refsfail
make_stubs "$WORK/bin4c" terraform; make_tools "$WORK/bin4c" ok ok ok
run_task lint.sh "$P" "$WORK/bin4c"
check "a failing check_refs FAILS lint" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "DANGLING" \
  && check "and check_refs' own output reaches the operator" 0 \
  || check "and check_refs' own output reaches the operator" 1
has "$OUT" "lint: [3/3]" \
  && check "and it is announced as the third gate" 0 \
  || check "and it is announced as the third gate" 1
# AND ITS OWN STATUS LINE SAYS FAILED, NOT OK. Gates [1/3] and [2/3] are pinned
# BOTH ways; this one had only the prefix `lint: [3/3]`, which the ANNOUNCE line
# satisfies on its own — so hardcoding this gate's status to "OK" left the suite
# at 227/0 while the run printed `lint: [3/3] check_refs OK` directly above
# `lint: FAILED — check_refs rejected this tree`. The N-part fix witnessed N-1
# parts again: two gates of three.
has "$OUT" "lint: [3/3] check_refs FAILED" \
  && check "and gate [3/3]'s own line says FAILED" 0 \
  || check "and gate [3/3]'s own line says FAILED" 1
has "$OUT" "lint: [3/3] check_refs OK" \
  && check "and gate [3/3] never says OK on the same run" 1 \
  || check "and gate [3/3] never says OK on the same run" 0
# AND THE DIAGNOSIS NAMES THE GATE THAT FAILED. With only check_refs failing,
# the summary used to list the two gates that PASSED and point the operator at
# the input file — for a defect in the repo's own text. Measured; a
# false diagnosis, not untidy wording. NOTE this fixture pins only the
# UNCONDITIONAL restore of the BOTH-gates line: here YL=0 and CUE=0, so `&&`
# and `||` are indistinguishable. The `||` form is pinned in CASE 2 and CASE 3,
# where exactly one input gate fails. An earlier version of this comment
# claimed this fixture covered both, which was false.
has "$OUT" "check_refs rejected this tree" \
  && check "the summary names check_refs as the failing gate" 0 \
  || check "the summary names check_refs as the failing gate" 1
has "$OUT" "nothing to do with inputs/input.example.yaml" \
  && check "and says it is not about the input file" 0 \
  || check "and says it is not about the input file" 1
has "$OUT" "$P_R67_YAMLLINT_CHECKS_STYLE" \
  && check "and does NOT blame the gates that passed" 1 \
  || check "and does NOT blame the gates that passed" 0
has "$OUT" "BOTH input-file gates failed" \
  && check "and does NOT claim both gates failed" 1 \
  || check "and does NOT claim both gates failed" 0

P="$WORK/c4d"; scratch_m12 "$P" yes yes
rm -f "$P/tests/check_refs.py"
make_stubs "$WORK/bin4d" terraform; make_tools "$WORK/bin4d" ok ok ok
run_task lint.sh "$P" "$WORK/bin4d"
check "a MISSING check_refs FAILS lint rather than skipping" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
# AND THE FIRST TWO GATES STILL RAN. The third is additional, not a
# replacement: a tree whose references are broken must still be told about its
# YAML and its schema.
file_has "$WORK/calls.log" "| cue |" \
  && check "and the first two gates still ran" 0 \
  || check "and the first two gates still ran" 1
# AND THE VERDICT STILL NAMES THE GATE. This is what "carries on" actually buys
# HERE, and why the assertion above could not witness it: gate [3/3] is the
# LAST gate, so `exit 1` in this branch still leaves [1/3] and [2/3] run — the
# only thing lost is the summary that says WHICH gate rejected the tree.
# Review measured the revert to `exit 1` surviving at 203/0 for exactly that
# reason. WHICH preconditions carry on is enumerated in scripts/lint.sh's
# header with a grep recipe, and is deliberately NOT listed or counted here:
# the version that was, said "four" and named only gate [3/3]'s — omitting
# gate [2/3]'s five CUE_RC=1 sites, which is precisely the omission the record
# claims was corrected everywhere.
has "$OUT" "check_refs rejected this tree" \
  && check "and the verdict still names check_refs as the failing gate" 0 \
  || check "and the verdict still names check_refs as the failing gate" 1

# THE yamllint CONFIG IS PASSED. The reason stated here used to be false, and
# it is worth keeping the correction: it said "dropping `-c .yamllint` is not
# cosmetic … without it the real run fails at the 80-char default". DERIVED and
# MEASURED: `.yamllint` sets line-length 220 and the longest line in the
# shipped input is 195 (line 139), so that much is true — but lint.sh cds to
# PROJECT_DIR and yamllint AUTO-DISCOVERS `.yamllint` from the cwd, so
# `yamllint inputs/input.example.yaml` from the project root exits 0. In the
# real tree `-c` is an EQUIVALENT MUTANT, and this assertion would have gone on
# citing a failure that does not happen.
#
# The flag stays for two reasons that are true: the result does not depend on
# which directory the task was started from (auto-discovery walks up from the
# cwd, not from the file), and gate [1/3] now FAILS when `.yamllint` is absent
# rather than falling back to the defaults (CASE 5c) — passing the config
# explicitly is what makes that failure honest instead of decorative. The m04
# suite pins tflint's --config the same way, and for the first of those reasons.
# MEASURED both ways: from the project root, rc 0 without the flag; from a cwd
# with no `.yamllint`, rc 1 with 30 problems reported about the input.
P="$WORK/c4e"; scratch_m12 "$P" yes yes
make_stubs "$WORK/bin4e" terraform; make_tools "$WORK/bin4e" ok ok ok
run_task lint.sh "$P" "$WORK/bin4e"
_yl=""
while IFS= read -r _l; do case "$_l" in *"| yamllint |"*) _yl="$_l" ;; esac; done < "$WORK/calls.log"
has "$_yl" "-c .yamllint" \
  && check "yamllint is given this repo's config" 0 \
  || check "yamllint is given this repo's config" 1

# python3 IS A TOOL LIKE THE OTHERS: absent, it must FAIL, not skip. The
# absent-tool invariant was fixtured for yamllint and cue but not for the
# interpreter the third gate needs.
P="$WORK/c4f"; scratch_m12 "$P" yes yes
make_stubs "$WORK/bin4f" terraform; make_tools "$WORK/bin4f" ok ok ok
rm -f "$WORK/bin4f/python3"
run_task lint.sh "$P" "$WORK/bin4f"
check "a missing python3 FAILS lint" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "python3 is not on PATH" \
  && check "and the failure names python3" 0 \
  || check "and the failure names python3" 1
# python3 IS A TOOL THAT CARRIES ON — gates [1/3] and [2/3] both complete and
# the verdict is reached. MEASURED with python3 off PATH.
#
# WHICH preconditions exit and which disable only their own gate is ENUMERATED
# in scripts/lint.sh's header, with the grep recipes, and no rule is restated
# here. Two sentences that used to sit at this spot each stated a formulation
# the header records as MEASURED FALSE — first "a missing TOOL or FILE exits"
# (this very fixture falsifies it), then "the real split is OWNERSHIP, python3
# is gate [3/3]'s alone" (the SCHEMA is gate [2/3]'s alone and EXITS, as do
# yamllint and cue). Stating either as settled fact in a test file was the same
# defect one file over.
has "$OUT" "check_refs rejected this tree" \
  && check "and the verdict still names check_refs, so the run carried on" 0 \
  || check "and the verdict still names check_refs, so the run carried on" 1
file_has "$WORK/calls.log" "| cue |" \
  && check "and gate [2/3] ran despite python3 being absent" 0 \
  || check "and gate [2/3] ran despite python3 being absent" 1

# CASE 5 — lint's preconditions: the input file and the schema.
# =============================================================================
P="$WORK/c5a"; scratch_m12 "$P" yes yes
rm -f "$P/inputs/input.example.yaml"
make_stubs "$WORK/bin5a" terraform; make_tools "$WORK/bin5a" ok ok ok
run_task lint.sh "$P" "$WORK/bin5a"
check "a missing input file FAILS lint" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "lint: FAILED — the input file \"inputs/input.example.yaml\" does not exist" \
  && check "the missing-input failure NAMES the file, and owns it" 0 \
  || check "the missing-input failure NAMES the file, and owns it" 1
file_has "$WORK/calls.log" "| yamllint |" \
  && check "and it does NOT lint anything" 1 \
  || check "and it does NOT lint anything" 0
P="$WORK/c5b"; scratch_m12 "$P" yes yes
rm -f "$P/inputs/schema.cue"
make_stubs "$WORK/bin5b" terraform; make_tools "$WORK/bin5b" ok ok ok
run_task lint.sh "$P" "$WORK/bin5b"
check "a missing schema FAILS lint" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "B-11" && check "and it names the row that owns the schema" 0 \
                  || check "and it names the row that owns the schema" 1

# CASE 5 (continued) — A MISSING .yamllint IS A FAILURE, NOT A FALLBACK.
# lint.sh used to fall through to a bare `yamllint "$INPUT"` when the repo's
# config was absent. One script over, scripts/validate.sh makes a missing
# `.tflint.hcl` a hard failure, and tests/test_validate.sh asserts it "never
# silently lints with default rules" with the failure "attributed to the
# missing CONFIG, not to lint issues". Two scripts, one rule. The cost of the
# fallback was measured and is operator-facing: without this repo's config,
# `yamllint inputs/input.example.yaml` reports 30 problems about a file
# that is fine — the shipped inputs carry inline documentation past yamllint's
# 80-char default, which `.yamllint` raises to 220.
P="$WORK/c5c"; scratch_m12 "$P" yes yes
rm -f "$P/.yamllint"
make_stubs "$WORK/bin5c" terraform; make_tools "$WORK/bin5c" ok ok ok
run_task lint.sh "$P" "$WORK/bin5c"
check "a missing .yamllint FAILS lint rather than linting with defaults" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" ".yamllint is missing" \
  && check "and the failure is attributed to the missing CONFIG" 0 \
  || check "and the failure is attributed to the missing CONFIG" 1
file_has "$WORK/calls.log" "| yamllint |" \
  && check "and yamllint is never run with default rules" 1 \
  || check "and yamllint is never run with default rules" 0
# AND THE OTHER TWO GATES STILL REPORT. Round 9 changed BOTH of gate [1/3]'s
# preconditions from `exit 1` to "set the status and carry on", and only the
# PROBE branch got a witness (c5i) — reverting THIS branch to `exit 1` left the
# suite at 194/0. Not an equivalent mutant: an operator with a deleted
# `.yamllint` would lose [2/3]'s and [3/3]'s findings entirely, which is what
# this task's first stated principle exists to prevent.
has "$OUT" "lint: [2/3]" \
  && check "and gate [2/3] still runs when the config is MISSING" 0 \
  || check "and gate [2/3] still runs when the config is MISSING" 1
has "$OUT" "lint: [3/3]" \
  && check "and gate [3/3] too" 0 || check "and gate [3/3] too" 1

# AND THE SAME LIVENESS QUESTION ON THE OTHER TOOL IN THE SAME GATE. Proving
# `.yamllint` EXISTS proves nothing about what it contains: reduced to
# `rules: {}` it leaves yamllint checking YAML SYNTAX only, while gate [1/3]
# goes on telling the operator that THIS REPO's rules are being applied.
# MEASURED against the real tool, both ways: the real config flags a
# trailing-spaces line; `rules: {}` exits 0 on it. Shape ten's mirror, raised
# by review after the cue side was closed and this one was not.
P="$WORK/c5d"; scratch_m12 "$P" yes yes
make_stubs "$WORK/bin5d" terraform; make_tools "$WORK/bin5d" hollowcfg ok ok
run_task lint.sh "$P" "$WORK/bin5d"
check "a .yamllint that constrains NOTHING FAILS lint" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "does not reject documents it must reject" \
  && check "and the diagnosis is about the CONFIG, not the input" 0 \
  || check "and the diagnosis is about the CONFIG, not the input" 1
# ALL FOUR PROBED RULES ARE NAMED, not just the first. A hollow config is dead
# for every rule, and reporting one would send the operator round four times —
# the same reason the schema probe lists every hollow section.
_yl_named=""
for _r in trailing-spaces key-duplicates colons line-length; do
  has "$OUT" "$_r" || _yl_named="$_yl_named $_r"
done
[ -z "$_yl_named" ] \
  && check "and names every rule the gate relies on" 0 \
  || { echo "   unnamed:$_yl_named"; check "and names every rule the gate relies on" 1; }

# PROBE B's ATTRIBUTION, ISOLATED. Every earlier fixture that broke attribution
# broke it for BOTH probes, and probe A reported it first — so dropping probe
# B's own attribution check left the suite green. Mode `fieldnoattrib` makes
# SECTION probes attribute correctly and FIELD probes not.
P="$WORK/c5f"; scratch_m12 "$P" yes yes
make_stubs "$WORK/bin5f" terraform; make_tools "$WORK/bin5f" ok fieldnoattrib ok
run_task lint.sh "$P" "$WORK/bin5f"
check "a FIELD probe rejected without naming that field FAILS lint" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "rejected the field probe for" \
  && check "and the diagnosis names the FIELD probe, not the section one" 0 \
  || check "and the diagnosis names the FIELD probe, not the section one" 1
# AND IT QUOTES THE FIRST FAILING ROW, not the last. All twelve field probes
# fail in this mode, so the two are distinguishable: `project.name` is row one,
# `dnsResolver.enabled` is row twelve. The `[ -n "$_first_unattr_msg" ] ||`
# guard that picks the first was previously unwitnessed — it exists because an
# earlier version printed the LAST probe's message while naming other rows.
has "$OUT" "project.name: " \
  && check "and quotes cue's message for the FIRST failing row" 0 \
  || check "and quotes cue's message for the FIRST failing row" 1

# THE yamllint PROBE'S RULE-NAME HALF, ISOLATED. The only failing config
# fixture also exited 0, so the rc half answered for both and dropping the
# rule-name check was green. Mode `ylnoattrib` rejects with a SYNTAX error:
# non-zero, and naming no rule this gate relies on.
P="$WORK/c5g"; scratch_m12 "$P" yes yes
make_stubs "$WORK/bin5g" terraform; make_tools "$WORK/bin5g" ylnoattrib ok ok
run_task lint.sh "$P" "$WORK/bin5g"
check "a config probe rejected for an UNRELATED reason FAILS lint" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "rejected the probe for" \
  && check "and the diagnosis is the UNATTRIBUTED one, not the dead-rule one" 0 \
  || check "and the diagnosis is the UNATTRIBUTED one, not the dead-rule one" 1
has "$OUT" "does not name that rule" \
  && check "and says the rejection cannot be attributed to the rule" 0 \
  || check "and says the rejection cannot be attributed to the rule" 1
# AND IT QUOTES THE FIRST FAILING RULE, not the last — the THIRD copy of this
# guard, and the only one that had no witness. Its two siblings (probe A's and
# probe B's) are each pinned and each has a battery axis; mutating this one to
# let the last message win left the suite at 229/0. All four rules are
# unattributed in this mode, so first-vs-last is a real difference:
# `trailing-spaces` is row one, `line-length` the last.
has "$OUT" "trailing-spaces: " \
  && check "and quotes yamllint's message for the FIRST failing rule" 0 \
  || check "and quotes yamllint's message for the FIRST failing rule" 1

# THE ROT-PROOFING, which nothing exercised once every fixture schema declared
# all twelve sections. A schema missing one is the truncation case, and the
# check exists so the probe cannot be silently narrowed by the schema itself.
P="$WORK/c5h"; scratch_m12 "$P" yes yes
# Line-wise, with no backslash escapes: the first version of this used a
# Python string containing a newline escape, which the generator turned into a
# REAL newline inside the heredoc — an unterminated literal, a SyntaxError on
# stderr, and an unmodified schema. The fixture then failed for a harness
# reason that looked like a missing gate.
grep -v "^aks: {}$" "$P/inputs/schema.cue" > "$P/inputs/schema.cue.tmp" \
  && mv "$P/inputs/schema.cue.tmp" "$P/inputs/schema.cue"
file_has "$P/inputs/schema.cue" "aks: {}" \
  && die "c5h: the aks declaration was not removed — fixture is inert"
make_stubs "$WORK/bin5h" terraform; make_tools "$WORK/bin5h" ok ok ok
run_task lint.sh "$P" "$WORK/bin5h"
check "a schema missing a REQUIRED_SECTIONS entry FAILS lint" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "declares no top-level field for" \
  && check "and says which section the schema stopped declaring" 0 \
  || check "and says which section the schema stopped declaring" 1
has "$OUT" "aks" \
  && check "and names it" 0 || check "and names it" 1

# SHAPE FOURTEEN — A TWO-PART CHECK WITH ONLY ONE PART WITNESSED. Gate [1/3]'s
# probe requires rc != 0 AND the rule name; the two config fixtures covered
# rc 0 + silent and rc 1 + wrong rule, so nothing could falsify the rc half and
# dropping it stayed green at 180/0. This is the shape the whole item keeps
# producing, one layer up: the CHECK was two-part, the WITNESS was not.
P="$WORK/c5i"; scratch_m12 "$P" yes yes
make_stubs "$WORK/bin5i" terraform; make_tools "$WORK/bin5i" ylwarn ok ok
run_task lint.sh "$P" "$WORK/bin5i"
check "a config whose rule is only a WARNING FAILS lint" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "does not reject documents it must reject" \
  && check "and the diagnosis is about the CONFIG being unable to fail" 0 \
  || check "and the diagnosis is about the CONFIG being unable to fail" 1
has "$OUT" "cannot fail on" \
  && check "and says a softened rule is one the gate cannot fail on" 0 \
  || check "and says a softened rule is one the gate cannot fail on" 1
# AND GATES [2/3] AND [3/3] STILL RAN. Both of gate [1/3]'s preconditions used
# to `exit 1`, which contradicted this file's own first principle ("ALL THREE
# RUN EVEN WHEN AN EARLIER ONE FAILS") and hid whatever the other two had to
# say. Review flagged the header as reading stronger than the code.
has "$OUT" "lint: [2/3]" \
  && check "and gate [2/3] still runs after gate [1/3] fails" 0 \
  || check "and gate [2/3] still runs after gate [1/3] fails" 1
has "$OUT" "lint: [3/3]" \
  && check "and gate [3/3] too" 0 || check "and gate [3/3] too" 1

# THE SAME SHAPE IN THE --selftest PROBE. The real checker PRINTS its summary
# line and only then returns 1, so "cases as expected" appears in the output of
# a checker that has just failed its own tests — and dropping the rc half of
# the probe left both suites green. Mode `selftestfail` is that exact shape.
P="$WORK/c5j"; scratch_m12 "$P" yes yes selftestfail
make_stubs "$WORK/bin5j" terraform; make_tools "$WORK/bin5j" ok ok ok
run_task lint.sh "$P" "$WORK/bin5j"
check "a check_refs.py whose --selftest FAILS while printing its summary FAILS lint" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "does not pass its own --selftest" \
  && check "and the diagnosis is about the CHECKER" 0 \
  || check "and the diagnosis is about the CHECKER" 1

# SHAPE SEVENTEEN — ONE RULE'S LIVENESS CANNOT STAND FOR THE RULESET. This is
# shape THIRTEEN verbatim on the other tool: the config probe checked
# `trailing-spaces` alone, and review MEASURED a `.yamllint` reduced to
# `rules: {trailing-spaces: enable}` passing it while gate [1/3] then exited 0
# on a document the real config rejects with seven findings. The failure text
# claims the gate applies "ITS rules ... notably a longer line-length", which
# one rule establishes for no rule but itself. Four rules are probed now, over
# a DECLARED list, and the probe carried NO stated bound where probe B has one.
P="$WORK/c5k"; scratch_m12 "$P" yes yes
make_stubs "$WORK/bin5k" terraform; make_tools "$WORK/bin5k" onerule ok ok
run_task lint.sh "$P" "$WORK/bin5k"
check "a config where only ONE probed rule is live FAILS lint" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "does not reject documents it must reject" \
  && check "and the diagnosis is about the CONFIG" 0 \
  || check "and the diagnosis is about the CONFIG" 1
has "$OUT" "key-duplicates" \
  && check "and names a rule that went dead while another stayed live" 0 \
  || check "and names a rule that went dead while another stayed live" 1
has "$OUT" "rule's liveness cannot stand for the ruleset" \
  && check "and says why one live rule is not enough" 0 \
  || check "and says why one live rule is not enough" 1

# AND THE line-length MAXIMUM IS PROBED ON BOTH SIDES, because its claim is a
# NUMBER. A config with max 80 rejects the 230-char probe exactly as one with
# 220 does, so rejection alone cannot establish the bound the failure text
# names — only ACCEPTING a 200-character line can. MEASURED against the real
# tool both ways; the shipped input's longest line is 195.
P="$WORK/c5l"; scratch_m12 "$P" yes yes
make_stubs "$WORK/bin5l" terraform; make_tools "$WORK/bin5l" shortmax ok ok
run_task lint.sh "$P" "$WORK/bin5l"
check "a line-length maximum lowered below the inputs' needs FAILS lint" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "REJECTS a 200-character line" \
  && check "and the accept-side probe is what catches it" 0 \
  || check "and the accept-side probe is what catches it" 1
# AND ALL FOUR RULE PROBES REALLY RAN, read from the stub's own record. Without
# this, narrowing the declared list back to one rule is invisible — which is
# exactly how shape seventeen got in.
P="$WORK/c5m"; scratch_m12 "$P" yes yes
make_stubs "$WORK/bin5m" terraform; make_tools "$WORK/bin5m" ok ok ok
run_task lint.sh "$P" "$WORK/bin5m"
check "lint succeeds with a live config" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
# EACH PROBE, WITH THE CONFIG IT USED. The config is part of the recorded line
# so pointing the rule loop at a different `-c` is caught here rather than
# being masked by the accept-side probe's own `-c .yamllint`.
_probed=""
file_has "$WORK/calls.log" "YL-PROBE | .yamllint | probe: 1   " || _probed="$_probed trailing-spaces"
file_has "$WORK/calls.log" "YL-PROBE | .yamllint | a: 1"        || _probed="$_probed key-duplicates"
file_has "$WORK/calls.log" "YL-PROBE | .yamllint | a :  1"      || _probed="$_probed colons"
file_has "$WORK/calls.log" "YL-PROBE | .yamllint | k: xxxxxxxxxx" || _probed="$_probed line-length"
# THE ACCEPT SIDE TOO — SHAPE EIGHTEEN. The reject side is a ROW in
# YAMLLINT_RULE_PROBES and this loop enumerates that table, so the accept-side
# probe — the one part that cannot be a row — had NO witness: pointing it at
# another config left the suite at 227/0, while against real yamllint it exits
# 1 and `lint` would fail EVERY correct tree with a false diagnosis. The two
# documents use different filler so the log tells them apart: 'x' must be
# REJECTED at 230+, 'y' must be ACCEPTED at 200.
file_has "$WORK/calls.log" "YL-PROBE | .yamllint | k: yyyyyyyyyy" \
  || _probed="$_probed line-length-accept-side"
# AND THE PROBE DOCUMENTS ARE THE RIGHT LENGTH — SHAPE NINETEEN. The assertions
# above match a 10-character prefix, so they pin WHICH probe ran and not WHAT it
# proves: shortening the accept document from 200 to 150 left the suite at
# 229/0, while on a `max: 160` config the diagnosis flips from "REJECTS a
# 200-character line" to blaming the INPUT file for a config defect — the
# mis-diagnosis class this gate exists to prevent. The LENGTH is the quantity
# the probe establishes, so the length is what has to be asserted.
# EXACT lengths, not `>=` — SHAPE TWENTY. `>= 230` bounded the quantity on the
# side where nothing could go wrong: the loop that builds the reject document
# overshoots to 233, so deleting the truncation that makes it 230 SATISFIED the
# assertion and left the suite green. The guard's detection window silently
# widened from "max >= 230 is dead" to "max >= 233 is dead", which is the
# [200, 233) state the previous round called arithmetically false. An interval
# claim needs both endpoints pinned, so both lengths are pinned exactly.
_ylen_bad=""
while IFS= read -r _l; do
  case "$_l" in
    *"YL-PROBE | .yamllint | k: yyyy"*)
      _doc="${_l#*YL-PROBE | .yamllint | }"
      [ "${#_doc}" -eq 200 ] || _ylen_bad="$_ylen_bad accept-side(${#_doc}!=200)" ;;
    *"YL-PROBE | .yamllint | k: xxxx"*)
      _doc="${_l#*YL-PROBE | .yamllint | }"
      [ "${#_doc}" -eq 230 ] || _ylen_bad="$_ylen_bad reject-side(${#_doc}!=230)" ;;
  esac
done < "$WORK/calls.log"
[ -z "$_ylen_bad" ] \
  && check "and both line-length probes carry the length they claim" 0 \
  || { echo "   wrong length:$_ylen_bad"; \
       check "and both line-length probes carry the length they claim" 1; }
[ -z "$_probed" ] \
  && check "and every declared rule is actually probed" 0 \
  || { echo "   unprobed:$_probed"; check "and every declared rule is actually probed" 1; }

# THE ROT-PROOFING, BOTH DIRECTIONS. Three of the four probed rules come from
# `extends: default`, and `line-length` must be configured because this repo's
# inputs run past yamllint's 80-char default by design. If either declaration
# goes, the probes would fail for a reason this gate would mis-report — so the
# config is checked against the rule list before anything is probed, the way
# REQUIRED_SECTIONS is checked against the schema. Both checks were unwitnessed
# until review measured them surviving.
P="$WORK/c5n"; scratch_m12 "$P" yes yes
grep -v "^extends: default$" "$P/.yamllint" > "$P/.yamllint.tmp" \
  && mv "$P/.yamllint.tmp" "$P/.yamllint"
file_has "$P/.yamllint" "extends: default" \
  && die "c5n: extends was not removed — fixture is inert"
make_stubs "$WORK/bin5n" terraform; make_tools "$WORK/bin5n" ok ok ok
run_task lint.sh "$P" "$WORK/bin5n"
check "a .yamllint that stops extending 'default' FAILS lint" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "does not 'extends: default'" \
  && check "and says which declaration the rule list depends on" 0 \
  || check "and says which declaration the rule list depends on" 1

P="$WORK/c5o"; scratch_m12 "$P" yes yes
grep -v "line-length\|max: 220" "$P/.yamllint" > "$P/.yamllint.tmp" \
  && mv "$P/.yamllint.tmp" "$P/.yamllint"
file_has "$P/.yamllint" "line-length" \
  && die "c5o: line-length was not removed — fixture is inert"
make_stubs "$WORK/bin5o" terraform; make_tools "$WORK/bin5o" ok ok ok
run_task lint.sh "$P" "$WORK/bin5o"
check "a .yamllint that stops configuring line-length FAILS lint" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "does not configure line-length" \
  && check "and names the rule this repo's inputs depend on" 0 \
  || check "and names the rule this repo's inputs depend on" 1

# CASE 5 (continued) — GATE [3/3]'s CHECKER MUST BE LIVE TOO. Review truncated
# the real tests/check_refs.py to ZERO BYTES and gate [3/3] reported OK —
# python3 exits 0 on an empty file — while the summary went on claiming
# "references and table arity check out". Verbatim shape ten, in the gate this
# item added itself, and the fixtures could not see it because scratch_m12
# wrote a one-line stub that always printed clean. The gate now runs the
# checker's own `--selftest` first (MEASURED at 0.035s on the real one) and
# requires its summary line; a zero-byte file prints NOTHING at rc 0, so the
# empty output is the signal — the same shape as `opa test` running no cases.
P="$WORK/c5e"; scratch_m12 "$P" yes yes hollowrefs
make_stubs "$WORK/bin5e" terraform; make_tools "$WORK/bin5e" ok ok ok
run_task lint.sh "$P" "$WORK/bin5e"
check "a check_refs.py that fails its own --selftest FAILS lint" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "does not pass its own --selftest" \
  && check "and the diagnosis is about the CHECKER, not the tree" 0 \
  || check "and the diagnosis is about the CHECKER, not the tree" 1
has "$OUT" "references and table arity check out" \
  && check "and lint never claims references check out" 1 \
  || check "and lint never claims references check out" 0

# THE ZERO-CASE GUARD IN policy.sh, which nothing exercised. Its twin in
# scripts/test.sh is covered by CASE 13c and the stub mode already existed —
# this script simply had no fixture using it, so replacing the guard with
# `if false` left both suites green while the comment claimed MEASURED (it had
# been measured by hand, which is not a test).
P="$WORK/c6z"; scratch_m12 "$P" yes yes
# THE PACK NEEDS A *_test.rego OR THE GATE IS NEVER REACHED. scratch_m12's
# `yes` mode writes only aks.rego, so `_test_count` is 0 and policy.sh takes
# the "no unit tests" WARNING branch — the first version of this fixture was
# INERT for exactly that reason and reported the guard as uncovered when it had
# simply not been run. A fixture that cannot reach the code under test proves
# nothing, whichever way it reads.
printf 'package opencp.policy\n\ntest_x if { true }\n' > "$P/policy/aks_test.rego"
make_stubs "$WORK/bin6z" terraform; make_tools "$WORK/bin6z" ok ok testzero
run_task policy.sh "$P" "$WORK/bin6z"
check "opa test running ZERO cases FAILS task policy" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "ZERO test cases" \
  && check "and policy says so rather than evaluating the plan" 0 \
  || check "and policy says so rather than evaluating the plan" 1
file_has "$WORK/calls.log" "$P_R67_SHOW_JSON" \
  && check "and never reaches the plan at all" 1 \
  || check "and never reaches the plan at all" 0

# AN INDENTED *REFERENCE* TO deny IS NOT A DEFINITION. With the old
# `^[[:space:]]*deny`, a `deny` mentioned inside another rule's body matched,
# so a same-package file that merely references the rule was credited as a
# contributor — a narrow re-opening of shape eight. Rego rule heads sit at
# column 0 under `opa fmt`, so the regex is anchored there now.
P="$WORK/c6r"; scratch_m12 "$P" yes yes
printf 'package opencp.policy\n\nhelper if {\n  deny contains "x"\n}\n' \
  > "$P/policy/refs_only.rego"
make_stubs "$WORK/bin6r" terraform; make_tools "$WORK/bin6r" ok ok ok
run_task policy.sh "$P" "$WORK/bin6r"
check "a file that only REFERENCES deny FAILS policy" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "define no 'deny'" \
  && check "and is reported as contributing no deny rule" 0 \
  || check "and is reported as contributing no deny rule" 1
has "$OUT" "refs_only.rego" \
  && check "and is named" 0 || check "and is named" 1

# A PACKAGE LINE WITH A TRAILING COMMENT is legal Rego, and the trim that makes
# it parse was untested: deleting `_pkg="${_pkg%%[![:alnum:]_.]*}"` left both
# suites green while a correct pack would be reported `(package=none)` — the
# false-accusation class the grep/sed removal was made to eliminate.
P="$WORK/c6c"; scratch_m12 "$P" yes yes
printf 'package opencp.policy  # DL-2 guardrails\n\ndeny contains msg if { false; msg := "x" }\n' \
  > "$P/policy/aks.rego"
make_stubs "$WORK/bin6c" terraform; make_tools "$WORK/bin6c" ok ok ok
run_task policy.sh "$P" "$WORK/bin6c"
check "a package line with a trailing comment still parses" \
  "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
has "$OUT" "$P_R67_PACKAGE_NONE" \
  && check "and is never reported as having no package" 1 \
  || check "and is never reported as having no package" 0

# EVERY ALTERNATIVE OF policy.sh's deny-definition REGEX IS WITNESSED — which
# is a narrower and truer claim than the one that stood here. That one said
# "ALL FOUR SPELLINGS ARE RECOGNISED ... every real policy file uses exactly
# one of them", and review measured both halves wrong: the loop three lines
# below already used more than one spelling, and of the regex's four
# alternatives (`[[:space:]]`, `\[`, `:=`, `$`) only TWO were reachable from
# the loop, because `deny := msg` and `deny contains msg if` BOTH match via
# `[[:space:]]`. Deleting the `:=` alternative, or the `$` alternative, was
# green. (The second expression that used to sit beside this regex was dead
# outright and is gone — see policy.sh.)
#
# FIVE ROWS OVER FOUR ALTERNATIVES, stated as it is rather than as one-to-one:
# `deny contains msg if` and `deny := msg` BOTH reach `[[:space:]]` (the second
# is kept because it is the spelling a reader expects to see covered, not
# because it reaches anything the first does not — the redundancy round 9
# claimed to have removed is still here, one level down, and is recorded rather
# than hidden); `deny[msg]` reaches `\[`; `deny:=msg` with NO space reaches
# `:=`; a bare `deny` line reaches `$`.
#
# AND TWO OF THOSE FOUR ARE PARSER COVERAGE ONLY, not evidence about real
# packs: MEASURED on opa 1.19.1, `deny[msg] { ... }` and a bare `deny` are both
# `rego_parse_error` under v1 syntax, so they cannot reach this gate from a
# loadable pack (only with `--v0-compatible`). They exercise policy.sh's own
# parsing with opa stubbed, which is what this loop is for; the distinction is
# recorded at the regex in policy.sh.
for _spell in 'deny := msg' 'deny[msg]' 'deny contains msg if' 'deny:=msg' 'deny'; do
  P="$WORK/c6s"; scratch_m12 "$P" yes yes
  {
    printf 'package opencp.policy\n\n'
    case "$_spell" in
      'deny := msg')       printf 'msg := "x"\ndeny := msg\n' ;;
      'deny:=msg')         printf 'msg := "x"\ndeny:=msg\n' ;;
      'deny')              printf 'deny\n' ;;
      'deny[msg]')         printf 'deny[msg] {\n  false\n  msg := "x"\n}\n' ;;
      'deny contains msg if') printf 'deny contains msg if { false; msg := "x" }\n' ;;
    esac
  } > "$P/policy/aks.rego"
  make_stubs "$WORK/bin6s" terraform; make_tools "$WORK/bin6s" ok ok ok
  run_task policy.sh "$P" "$WORK/bin6s"
  has "$OUT" "define no 'deny'" \
    && check "policy recognises '$_spell' as defining deny" 1 \
    || check "policy recognises '$_spell' as defining deny" 0
done

# CASE 6 — `policy` evaluates the PLAN, and hands opa what it claims to.
# =============================================================================
P="$WORK/c6"; scratch_m12 "$P" yes yes
make_stubs "$WORK/bin6" terraform; make_tools "$WORK/bin6" ok ok ok
run_task policy.sh "$P" "$WORK/bin6"
check "policy succeeds on a clean plan" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "show -json tfplan" \
  && check "policy converts the PLAN with show -json" 0 \
  || check "policy converts the PLAN with show -json" 1
file_has "$WORK/calls.log" "| opa |" \
  && check "and evaluates it with opa" 0 || check "and evaluates it with opa" 1
file_has "$WORK/calls.log" "data.opencp.policy.deny" \
  && check "against the deny rule set D-05 defines" 0 \
  || check "against the deny rule set D-05 defines" 1
# THE FLAG, NOT THE WORD. `file_has calls.log "policy"` matched the literal
# "policy" inside `data.opencp.policy.deny`, so pointing --data at a
# non-existent directory left the assertion green. Measured.
file_has "$WORK/calls.log" "--data policy " \
  && check "and is given the policy directory by --data" 0 \
  || check "and is given the policy directory by --data" 1

# AND THE PLAN ITSELF REACHES OPA. Every assertion above reads the command
# line; none of them saw the document. Replacing the here-string that feeds opa
# with `<<<"{}"` left the whole suite green — `policy` could have evaluated an
# empty document forever and this gate would still have reported success.
P="$WORK/c6b"; scratch_m12 "$P" yes yes
make_sentinelshow "$WORK/bin6b"; make_tools "$WORK/bin6b" ok ok ok
run_task policy.sh "$P" "$WORK/bin6b"
check "policy succeeds on the sentinel plan" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "OPA-STDIN |" \
  && check "opa is fed something on stdin at all" 0 \
  || check "opa is fed something on stdin at all" 1
file_has "$WORK/calls.log" "PLAN-REACHED-OPA" \
  && check "and what it is fed is THIS PLAN's show -json document" 0 \
  || check "and what it is fed is THIS PLAN's show -json document" 1

# CASE 7 — a VIOLATION fails the task and prints the policy's own message.
# This is the acceptance clause "fail on violation".
# =============================================================================
P="$WORK/c7"; scratch_m12 "$P" yes yes
make_stubs "$WORK/bin7" terraform; make_tools "$WORK/bin7" ok ok deny
run_task policy.sh "$P" "$WORK/bin7"
check "a policy violation FAILS the task" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "private_cluster_enabled" \
  && check "and the deny message itself is printed" 0 \
  || check "and the deny message itself is printed" 1
has "$OUT" "DL-2" && check "including the decision it cites" 0 \
                  || check "including the decision it cites" 1

# CASE 8 — THE TRAP THIS TASK IS MOST LIKELY TO FALL INTO. `opa eval` exits 0
# when the query is undefined or the policy set is empty, so "exit 0 means
# clean" is a false reading. A policy gate that passes with NO policies is
# worse than no gate: it reports a guarantee nobody is checking.
# =============================================================================
P="$WORK/c8a"; scratch_m12 "$P" empty yes
make_stubs "$WORK/bin8a" terraform; make_tools "$WORK/bin8a" ok ok ok
run_task policy.sh "$P" "$WORK/bin8a"
check "an EMPTY policy directory FAILS rather than passing" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "no policies" && check "and says there were no policies to apply" 0 \
                         || check "and says there were no policies to apply" 1
P="$WORK/c8t"; scratch_m12 "$P" tests yes
make_stubs "$WORK/bin8t" terraform; make_tools "$WORK/bin8t" ok ok ok
run_task policy.sh "$P" "$WORK/bin8t"
check "a directory of only *_test.rego FAILS" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "| opa |" \
  && check "and it does NOT evaluate opa's own fixtures as policy" 1 \
  || check "and it does NOT evaluate opa's own fixtures as policy" 0

P="$WORK/c8b"; scratch_m12 "$P" none yes
make_stubs "$WORK/bin8b" terraform; make_tools "$WORK/bin8b" ok ok ok
run_task policy.sh "$P" "$WORK/bin8b"
check "a MISSING policy directory FAILS" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "D-05" && check "and names the row that owns the policies" 0 \
                  || check "and names the row that owns the policies" 1
has "$OUT" "there is no policy/ directory" \
  && check "and the message is the MISSING-dir one, not the empty-dir one" 0 \
  || check "and the message is the MISSING-dir one, not the empty-dir one" 1

# CASE 9 — opa's own failure is a FAILURE, not "no violations". A Rego compile
# error exits non-zero with no result document; reading that as an empty deny
# set would turn a broken policy pack into a green gate.
# =============================================================================
P="$WORK/c9"; scratch_m12 "$P" yes yes
make_stubs "$WORK/bin9" terraform; make_tools "$WORK/bin9" ok ok error
run_task policy.sh "$P" "$WORK/bin9"
check "an opa error FAILS the task" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "rego_parse_error" && check "and opa's own error reaches the operator" 0 \
                              || check "and opa's own error reaches the operator" 1
# PINNED TO THE SUCCESS LINE, not to the words "no violations": the failure
# message legitimately uses that phrase to say the result is NOT one, and the
# first version of this assertion flagged the script's own correct wording.
has "$OUT" "$P_R67_POLICY_OK" && check "it does NOT report a clean result" 1 \
                        || check "it does NOT report a clean result" 0
has "$OUT" "opa exited" \
  && check "and it is diagnosed as an opa FAILURE, not an empty result" 0 \
  || check "and it is diagnosed as an opa FAILURE, not an empty result" 1

# AN UNDEFINED QUERY, which is the trap with the sharpest edge: opa exits ZERO
# and returns an EMPTY result array, so a gate reading the exit status calls it
# clean. Measured against the real opa — `data.opencp.policy.notarule` over the
# real pack gives `.result | length == 0`, rc 0.
P="$WORK/c9b"; scratch_m12 "$P" yes yes
make_stubs "$WORK/bin9b" terraform; make_tools "$WORK/bin9b" ok ok undefined
run_task policy.sh "$P" "$WORK/bin9b"
check "an UNDEFINED query FAILS rather than reporting clean" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "UNDEFINED" && check "and says the query was undefined" 0 \
                       || check "and says the query was undefined" 1
has "$OUT" "$P_R67_POLICY_OK" && check "and does NOT report success" 1 \
                        || check "and does NOT report success" 0

# A FAILED `show -json` is a failure too, not an empty plan. Nothing exercised
# this arm, and deleting it survived the battery.
P="$WORK/c9c"; scratch_m12 "$P" yes yes
make_badshow "$WORK/bin9c"; make_tools "$WORK/bin9c" ok ok ok
run_task policy.sh "$P" "$WORK/bin9c"
check "a failed 'show -json' FAILS policy" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "state or plan file" \
  && check "and terraform's own error reaches the operator" 0 \
  || check "and terraform's own error reaches the operator" 1
# AND IT IS DIAGNOSED AS A FAILED SHOW, not as malformed JSON. The two guards
# are redundant on OUTCOME — delete the rc check and the JSON check catches the
# empty document, so the task still fails — but not on DIAGNOSIS, and that is
# the difference an operator acts on: "the plan may be from a different
# configuration or corrupt" sends them to re-plan, while "did not produce a
# JSON object" reads like a terraform bug. Asserted because the outcome-only
# version survived the battery.
has "$OUT" "show -json tfplan' exited" \
  && check "and the diagnosis is the failed SHOW, not malformed JSON" 0 \
  || check "and the diagnosis is the failed SHOW, not malformed JSON" 1
has "$OUT" "did not produce a JSON object" \
  && check "and it does NOT mis-diagnose it as malformed JSON" 1 \
  || check "and it does NOT mis-diagnose it as malformed JSON" 0
file_has "$WORK/calls.log" "| opa |" \
  && check "and nothing is evaluated after a failed show" 1 \
  || check "and nothing is evaluated after a failed show" 0

# CASE 9 (continued) — A DENY THAT IS NOT A SET. D-05's contract is a PARTIAL
# rule (`deny contains msg`), whose value is an array. A COMPLETE rule
# (`deny := msg`) is one token away, compiles clean, and yields a bare string —
# which an `[.value[]?]` counter swallows, reporting "no violations" while
# opa's own document holds the denial. Measured end-to-end with real opa.
P="$WORK/c9d"; scratch_m12 "$P" yes yes
make_stubs "$WORK/bin9d" terraform; make_tools "$WORK/bin9d" ok ok scalar
run_task policy.sh "$P" "$WORK/bin9d"
check "a NON-SET deny FAILS rather than counting zero" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "SET of messages" \
  && check "and says the rule must be a set" 0 \
  || check "and says the rule must be a set" 1
has "$OUT" "$P_R67_POLICY_OK" && check "and does NOT report success" 1 \
                        || check "and does NOT report success" 0

# A STATE FILE IS NOT A PLAN. `show -json` reads one and exits 0, and the
# resulting document evaluates to zero violations — a green gate over nothing.
P="$WORK/c9e"; scratch_m12 "$P" yes yes
make_stateshow "$WORK/bin9e"; make_tools "$WORK/bin9e" ok ok ok
run_task policy.sh "$P" "$WORK/bin9e"
check "a STATE document FAILS policy" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "is not a PLAN" && check "and says it is not a plan" 0 \
                           || check "and says it is not a plan" 1
file_has "$WORK/calls.log" "| opa |" \
  && check "and nothing is evaluated against it" 1 \
  || check "and nothing is evaluated against it" 0

# jq IS A HARD DEPENDENCY, and an absent one used to be mis-diagnosed as
# terraform producing bad JSON.
P="$WORK/c9f"; scratch_m12 "$P" yes yes
make_stubs "$WORK/bin9f" terraform; make_tools "$WORK/bin9f" ok ok ok
rm -f "$WORK/bin9f/jq"
run_task policy.sh "$P" "$WORK/bin9f"
check "a missing jq FAILS policy" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "policy: FAILED — jq is not on PATH" \
  && check "and the failure is policy's own, naming jq" 0 \
  || check "and the failure is policy's own, naming jq" 1

# ONE MIS-PACKAGED POLICY silently disables its own guardrails, and nothing
# else notices: `deny` is still defined by the surviving files, so the
# UNDEFINED guard does not fire and the file count is unchanged. Measured with
# real opa against the real pack — `opencp.policyy`, one typed character, and
# a violating plan reported "no violations". The file count was never a count
# of CONTRIBUTORS.
P="$WORK/c9g"; scratch_m12 "$P" yes yes
printf 'package opencp.policyy\n\ndeny contains msg if { false; msg := "x" }\n' \
  > "$P/policy/stray.rego"
make_stubs "$WORK/bin9g" terraform; make_tools "$WORK/bin9g" ok ok ok
run_task policy.sh "$P" "$WORK/bin9g"
check "a MIS-PACKAGED policy file FAILS" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "silently skipped" \
  && check "and says its rules would be silently skipped" 0 \
  || check "and says its rules would be silently skipped" 1
has "$OUT" "stray.rego" && check "and names the offending file" 0 \
                       || check "and names the offending file" 1
file_has "$WORK/calls.log" "| opa |" \
  && check "and it refuses BEFORE evaluating anything" 1 \
  || check "and it refuses BEFORE evaluating anything" 0

# A NON-OBJECT `show -json` result. Claim [14] last round said this guard had a
# fixture; it did not, and the mutation survived. It does now.
P="$WORK/c9h"; scratch_m12 "$P" yes yes
make_scalarshow "$WORK/bin9h"; make_tools "$WORK/bin9h" ok ok ok
run_task policy.sh "$P" "$WORK/bin9h"
check "a NON-OBJECT show result FAILS policy" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "did not produce a JSON object" \
  && check "and is diagnosed as malformed JSON, not as a non-plan" 0 \
  || check "and is diagnosed as malformed JSON, not as a non-plan" 1

# A DENY THAT FIRES WITH NO TEXT still fires. `[""]` is a non-empty set; a
# counter that filtered empty strings reported no violations.
P="$WORK/c9i"; scratch_m12 "$P" yes yes
make_stubs "$WORK/bin9i" terraform; make_tools "$WORK/bin9i" ok ok empty
run_task policy.sh "$P" "$WORK/bin9i"
check "an EMPTY deny message still FAILS" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "empty message" \
  && check "and is printed as an empty message rather than vanishing" 0 \
  || check "and is printed as an empty message rather than vanishing" 1

# A MIS-PACKAGED FILE IN A SUBDIRECTORY. `opa eval --data` loads recursively,
# so a one-level glob missed it while opa still loaded it — measured both ways.
P="$WORK/c9j"; scratch_m12 "$P" yes yes
mkdir -p "$P/policy/extra"
printf 'package opencp.policyy\n\ndeny contains msg if { false; msg := "x" }\n' \
  > "$P/policy/extra/stray.rego"
make_stubs "$WORK/bin9j" terraform; make_tools "$WORK/bin9j" ok ok ok
run_task policy.sh "$P" "$WORK/bin9j"
check "a mis-packaged file in a SUBDIRECTORY FAILS" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "extra/stray.rego" && check "and names it with its path" 0 \
                             || check "and names it with its path" 1

# A LEGITIMATE SUBPACKAGE MUST NOT BE REJECTED. `opencp.policy.helpers` is a
# helper library a real deny rule imports; the first version of the membership
# check rejected it and advised flattening the pack — failing closed, but on
# wrong advice.
P="$WORK/c9k"; scratch_m12 "$P" yes yes
printf 'package opencp.policy.helpers\n\nis_cluster(t) if { t == "azurerm_kubernetes_cluster" }\n' \
  > "$P/policy/helpers.rego"
make_stubs "$WORK/bin9k" terraform; make_tools "$WORK/bin9k" ok ok ok
run_task policy.sh "$P" "$WORK/bin9k"
check "a legitimate SUBPACKAGE is accepted" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
has "$OUT" "$P_R67_HELPERS_REGO" && check "and is not named as an offender" 1 \
                          || check "and is not named as an offender" 0

# THE PACK'S OWN UNIT TESTS ARE A GATE (PRD §14 T5/T8). Nothing in this repo
# ran `opa test` until M-12: `.pre-commit-config.yaml` runs `opa check`, which
# only COMPILES. Measured with real opa 1.19.1: rename one rule
# `deny` -> `denyy` and `opa check` exits 0 while `opa test` exits 2 with
# FAIL 2/8 — and without the test gate the run reported "no violations" on a
# plan violating the renamed rule, because the package was still right, the
# file count unchanged, and `deny` still defined by the other files. That is
# the sixth distinct shape of "green while checking nothing" found in this
# task, and the only one the pack's own tests catch.
P="$WORK/c9l"; scratch_m12 "$P" yes yes
printf 'package opencp.policy\n\ntest_x if { true }\n' > "$P/policy/aks_test.rego"
make_stubs "$WORK/bin9l" terraform; make_tools "$WORK/bin9l" ok ok testfail
run_task policy.sh "$P" "$WORK/bin9l"
check "a policy pack failing its OWN tests FAILS the task" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "does not pass its own unit tests" \
  && check "and says so" 0 || check "and says so" 1
has "$OUT" "FAIL: 2/8" && check "and opa test's own output reaches the operator" 0 \
                       || check "and opa test's own output reaches the operator" 1
file_has "$WORK/calls.log" "$P_R67_OPA_EVAL" \
  && check "and NO plan is evaluated after the tests fail" 1 \
  || check "and NO plan is evaluated after the tests fail" 0

# AND A PACK WITH NO UNIT TESTS AT ALL is warned about rather than silently
# accepted — it is the state in which the rename shape is invisible again.
P="$WORK/c9m"; scratch_m12 "$P" yes yes
make_stubs "$WORK/bin9m" terraform; make_tools "$WORK/bin9m" ok ok ok
run_task policy.sh "$P" "$WORK/bin9m"
has "$OUT" "no *_test.rego" \
  && check "a pack with no unit tests is warned about" 0 \
  || check "a pack with no unit tests is warned about" 1

# SHAPE SEVEN — a `deny` rule in an ACCEPTED SUBPACKAGE. Widening the
# membership check to allow `opencp.policy.*` fixed a false positive on helper
# libraries and RE-OPENED the hole it existed to close: opa does not fold a
# subpackage's `deny` into $QUERY, so the rule is silently skipped. Measured
# with real opa — a firing subpackage deny gave "no violations" rc 0 — and
# `opa test` does not notice, because the subpackage's own tests exercise its
# own rule. A subpackage is welcome as a HELPER and refused the moment it
# defines deny.
P="$WORK/c9n"; scratch_m12 "$P" yes yes
printf 'package opencp.policy.extra\n\ndeny contains msg if { false; msg := "x" }\n' \
  > "$P/policy/extra.rego"
make_stubs "$WORK/bin9n" terraform; make_tools "$WORK/bin9n" ok ok ok
run_task policy.sh "$P" "$WORK/bin9n"
check "a deny rule in a SUBPACKAGE FAILS" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "SUBPACKAGE" && check "and says the rule would be skipped" 0 \
                       || check "and says the rule would be skipped" 1
has "$OUT" "extra.rego" && check "and names the file" 0 || check "and names the file" 1

# SHAPE EIGHT — a rule renamed away while its test is deleted. Gating on the
# file being in the right PACKAGE let `deny` -> `denyy` through (it compiles,
# and opa check does not care); blanking its *_test.rego then let the unit-test
# gate pass too, because that gate counted test FILES. "Counting FILES was
# never a proxy for counting CONTRIBUTORS" — the lesson this task learned one
# gate earlier, repeated.
P="$WORK/c9o"; scratch_m12 "$P" yes yes
printf 'package opencp.policy\n\ndenyy contains msg if { false; msg := "x" }\n' \
  > "$P/policy/aks.rego"
make_stubs "$WORK/bin9o" terraform; make_tools "$WORK/bin9o" ok ok ok
run_task policy.sh "$P" "$WORK/bin9o"
check "a file in the package that defines NO deny FAILS" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "define no" && check "and says it contributes nothing" 0 \
                       || check "and says it contributes nothing" 1
has "$OUT" "denyy" && check "and names the renamed-rule shape" 0 \
                   || check "and names the renamed-rule shape" 1

# A VALID POLICY IN A SUBDIRECTORY must pass and be counted — the recursion is
# load-bearing in BOTH directions and the only subdirectory fixture so far was
# wrong-packaged, exercising one axis only (R-30: fixture distinctness is
# per-axis). With a one-level loop this run fails with "contains no policies".
P="$WORK/c9p"; scratch_m12 "$P" yes yes
mkdir -p "$P/policy/sub"
printf 'package opencp.policy\n\ndeny contains msg if { false; msg := "sub" }\n' \
  > "$P/policy/sub/extra.rego"
make_stubs "$WORK/bin9p" terraform; make_tools "$WORK/bin9p" ok ok ok
run_task policy.sh "$P" "$WORK/bin9p"
check "a VALID policy in a subdirectory passes" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
has "$OUT" "2 .rego file(s)" \
  && check "and is COUNTED (2, not 1)" 0 || check "and is COUNTED (2, not 1)" 1

# CASE 10 — policy's preconditions: the plan, and opa itself.
# =============================================================================
P="$WORK/c10a"; scratch_m12 "$P" yes no
make_stubs "$WORK/bin10a" terraform; make_tools "$WORK/bin10a" ok ok ok
run_task policy.sh "$P" "$WORK/bin10a"
check "a missing plan file FAILS policy" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "task plan" && check "and it names 'task plan'" 0 \
                       || check "and it names 'task plan'" 1
file_has "$WORK/calls.log" "| opa |" \
  && check "and it does NOT evaluate anything" 1 \
  || check "and it does NOT evaluate anything" 0

# THE UNIT TESTS RUN BEFORE THE PLAN IS READ — SHAPE TWENTY-FOUR, a stated
# property of the task with no witness. The Taskfile promises it ("The unit
# tests run FIRST, before the plan is read: … gating them behind the plan would
# make them unreachable on a fresh clone"), and review MEASURED the whole
# `opa test` block moved to AFTER the absent-plan check: 232/0 and 124/0, fully
# green. Not an equivalent mutant — on the commonest path (a fresh clone with no
# plan) the mutant prints only the absent-plan failure while the original runs
# the pack's tests first.
#
# CASE 10a above cannot witness it: its pack has no `*_test.rego`, so the gate
# is skipped with a warning and there is nothing to order. This fixture gives
# the pack tests AND withholds the plan, which is exactly the fresh-clone shape.
P="$WORK/c10d"; scratch_m12 "$P" yes no
printf 'package opencp.policy\n\ntest_x if { true }\n' > "$P/policy/aks_test.rego"
make_stubs "$WORK/bin10d" terraform; make_tools "$WORK/bin10d" ok ok ok
run_task policy.sh "$P" "$WORK/bin10d"
check "with tests but no plan, policy still FAILS on the plan" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "opa test OK" \
  && check "and the pack's unit tests DID run" 0 \
  || check "and the pack's unit tests DID run" 1
# THE SPLIT ANCHOR IS PINNED FIRST. The order check below slices $OUT at the
# plan diagnosis, so if that wording ever changes the slice silently becomes the
# WHOLE output and the assertion passes whatever the order. MEASURED: rewording
# policy.sh's "does not exist" to "is missing" left the suite at 235/0 with the
# order assertion vacuous. Nothing else in this file pinned that string for
# policy (the one other occurrence pins LINT's input-file message).
# ONE LITERAL, used by BOTH the pin and the slice, so they cannot diverge. The
# first version of this pin asserted a DIFFERENT substring of the same message
# ("policy: FAILED — the saved plan"), which survives the rewording that breaks
# the slice — so it pinned nothing that mattered. MEASURED: it stayed 236/0.
_anchor="does not exist"
has "$OUT" "$_anchor" \
  && check "and the plan diagnosis still carries the order check's anchor" 0 \
  || check "and the plan diagnosis still carries the order check's anchor" 1
# AND THE TWO HALVES ARE A MASKING PAIR, recorded as one — the same disposition
# as entry (9) in the row's ledger. MEASURED, each survives its own deletion:
# with the gate moved past the plan check, deleting the order assertion still
# gives 233/1 (the DID-run assertion catches it) and deleting the DID-run
# assertion still gives 233/1 (the order assertion catches it). No mutation of
# policy.sh can separate them, because the plan-exists check EXITS — so this is
# ONE witness expressed twice, not an order measurement plus a presence
# measurement, and describing it as the latter would overstate it.
_pre="${OUT%%"$_anchor"*}"
has "$_pre" "opa test OK" \
  && check "and they ran BEFORE the plan was read" 0 \
  || check "and they ran BEFORE the plan was read" 1
P="$WORK/c10b"; scratch_m12 "$P" yes yes
make_stubs "$WORK/bin10b" terraform; make_tools "$WORK/bin10b" ok ok none
run_task policy.sh "$P" "$WORK/bin10b"
check "a missing opa FAILS policy" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
# PINNED TO THE SCRIPT'S OWN MESSAGE, for the same reason CASE 4 is: with opa
# absent the shell's own "opa: command not found" contains "opa", so the bare
# substring held even with the guard deleted.
has "$OUT" "policy: FAILED — opa is not on PATH" \
  && check "and the failure is policy's own, naming opa" 0 \
  || check "and the failure is policy's own, naming opa" 1
file_has "$WORK/calls.log" "$P_R67_SHOW_JSON" \
  && check "and it refuses BEFORE converting the plan" 1 \
  || check "and it refuses BEFORE converting the plan" 0

# OPENTOFU (DL-T6/NFR-8). `policy` discovers terraform-or-tofu like every other
# task here, and that arm was never exercised.
P="$WORK/c10c"; scratch_m12 "$P" yes yes
make_stubs "$WORK/bin10c" tofu; make_tools "$WORK/bin10c" ok ok ok
run_task policy.sh "$P" "$WORK/bin10c"
check "policy works with tofu and no terraform" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "| tofu | show -json" \
  && check "and it is TOFU that converts the plan" 0 \
  || check "and it is TOFU that converts the plan" 1

# CASE 11 — both tasks refuse positional arguments, like every other task in
# this repo, and honour INPUT / PLAN_OUT.
# =============================================================================
P="$WORK/c11"; scratch_m12 "$P" yes yes
make_stubs "$WORK/bin11" terraform; make_tools "$WORK/bin11" ok ok ok
run_task lint.sh "$P" "$WORK/bin11" --strict
check "lint refuses a positional argument" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
run_task policy.sh "$P" "$WORK/bin11" policy/aks.rego
check "policy refuses a positional argument" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
P="$WORK/c11b"; scratch_m12 "$P" yes yes
printf 'project: {}\n' > "$P/inputs/named.yaml"
make_stubs "$WORK/bin11b" terraform; make_tools "$WORK/bin11b" ok ok ok
OUT="$(cd "$P" && env -i PATH="$WORK/bin11b" HOME="$WORK" INPUT=inputs/named.yaml \
      /bin/bash scripts/lint.sh </dev/null 2>&1)"; RC=$?
file_has "$WORK/calls.log" "inputs/named.yaml" \
  && check "lint honours INPUT=<path>" 0 || check "lint honours INPUT=<path>" 1
P="$WORK/c11c"; scratch_m12 "$P" yes yes
printf 'apply\n' > "$P/alt.tfplan"
make_stubs "$WORK/bin11c" terraform; make_tools "$WORK/bin11c" ok ok ok
OUT="$(cd "$P" && env -i PATH="$WORK/bin11c" HOME="$WORK" PLAN_OUT=alt.tfplan \
      /bin/bash scripts/policy.sh </dev/null 2>&1)"; RC=$?
file_has "$WORK/calls.log" "show -json alt.tfplan" \
  && check "policy honours PLAN_OUT=<path>" 0 || check "policy honours PLAN_OUT=<path>" 1

# CASE 12 — THE TASK LAYER, and an invariant over every run in this file.
# go-task sets template VARIABLES, not environment variables, so each task
# needs its own `env:` block — the defect review found in M-06's, M-09's and
# M-10's Taskfiles in turn.
# =============================================================================
TASK_BIN="$(command -v task 2>/dev/null)"
if [ -z "$TASK_BIN" ]; then
  skip_check "task lint exists (go-task not on PATH)"
  skip_check "task policy exists (go-task not on PATH)"
  skip_check "task lint INPUT=<path> reads THAT file (go-task not on PATH)"
  skip_check "task policy PLAN_OUT=<path> reads THAT plan (go-task not on PATH)"
else
  P="$WORK/c12"; scratch_m12 "$P" yes yes
  cp "$SELF_DIR/Taskfile.yml" "$P/Taskfile.yml"
  printf 'project: {}\n' > "$P/inputs/named.yaml"
  printf 'apply\n' > "$P/alt.tfplan"
  make_stubs "$WORK/bin12" terraform; make_tools "$WORK/bin12" ok ok ok
  ln -sf "$TASK_BIN" "$WORK/bin12/task"
  TL="$(cd "$P" && env -i PATH="$WORK/bin12" HOME="$WORK" task --list 2>&1)"
  # MATCHED AS TASK NAMES. `has "$TL" "lint"` could not fail: `task --list`
  # already contains "lint" from validate's "tflint" text and "policy" from
  # up:access's "Conditional Access policy". Renaming both tasks away left
  # both assertions green.
  has "$TL" "* lint:" && check "task lint exists" 0 || check "task lint exists" 1
  has "$TL" "* policy:" && check "task policy exists" 0 || check "task policy exists" 1
  make_stubs "$WORK/bin12" terraform; make_tools "$WORK/bin12" ok ok ok
  ln -sf "$TASK_BIN" "$WORK/bin12/task"
  (cd "$P" && env -i PATH="$WORK/bin12" HOME="$WORK" task lint INPUT=inputs/named.yaml >/dev/null 2>&1)
  file_has "$WORK/calls.log" "inputs/named.yaml" \
    && check "task lint INPUT=<path> reads THAT file" 0 \
    || check "task lint INPUT=<path> reads THAT file" 1
  make_stubs "$WORK/bin12" terraform; make_tools "$WORK/bin12" ok ok ok
  ln -sf "$TASK_BIN" "$WORK/bin12/task"
  (cd "$P" && env -i PATH="$WORK/bin12" HOME="$WORK" task policy PLAN_OUT=alt.tfplan >/dev/null 2>&1)
  file_has "$WORK/calls.log" "show -json alt.tfplan" \
    && check "task policy PLAN_OUT=<path> reads THAT plan" 0 \
    || check "task policy PLAN_OUT=<path> reads THAT plan" 1
fi

# =============================================================================
# CASE 13 — THE OTHER HOME OF `opa test`: scripts/test.sh's T8 layer.
# =============================================================================
# M-12 added the Rego unit-test layer to `task test` as well as `task policy`
# (PRD §14 T8 puts it in the TEST layer), and NOTHING drove it. Review measured
# four separate mutations of that block, all of them green at 122/0:
#   - delete the whole block, keeping OPA_TEST_RC=0
#   - flip OPA_TEST_RC=1 to 0 in the failure arm
#   - drop `|| [ "$OPA_TEST_RC" -ne 0 ]` from the final verdict
#   - point the `[ -d policy ]` guard at a directory that does not exist
# A gate with no coverage at all is not a gate. The five sub-cases below are
# NOT one-per-mutation — DERIVED from what each actually drives: 13 is the
# positive case (and is what catches the `-d policy` mutation — the guard is
# INVERTED now (`if [ ! -d policy ]`), so mis-pointing it makes the layer FAIL
# rather than skip, and 13, 13c and 13d go red together. An earlier version of
# this sentence said "the gate then skips", which described the pre-M-12 code);
# 13b covers `OPA_TEST_RC=1`->`0`. It does NOT cover "the dropped verdict
# clause", which an earlier version of this comment claimed on the premise that
# both are "only visible with `failed` at 0" — a premise that became IMPOSSIBLE
# the moment the T8 layer became a COUNTED row, since a failing layer now
# increments `failed`. MEASURED: dropping that clause leaves 232/0 and 124/0.
# It is a recorded equivalent mutant in scripts/test.sh, not a covered mutation; 13c the zero-case shape; 13d the absent-opa arm, which is
# a fifth thing and not in review's list at all; 13e the missing-policy/ arm.
# An earlier version of this comment claimed one-per-mutation, which the file
# below does not support.
#
# The NATIVE layer is made to pass in every one of them, so an rc assertion
# here can only be reading the opa layer. That is the whole reason
# make_testiac exists rather than reusing make_stubs.
P="$WORK/c13"; scratch_testsh "$P" pack
make_testiac "$WORK/bin13"; make_tools "$WORK/bin13" ok ok ok
run_task test.sh "$P" "$WORK/bin13"
check "test.sh succeeds with a passing native layer and a passing pack" \
  "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
has "$OUT" "opa test OK (8 case(s) passed)" \
  && check "and reports the Rego layer with the COUNT opa returned" 0 \
  || check "and reports the Rego layer with the COUNT opa returned" 1
# THE ARGUMENT, not just the call. The stub records argv before answering
# `test` and fails on a directory that does not exist, so `opa test policyy`
# is now a red here — it was green in every earlier round.
file_has "$WORK/calls.log" "| opa | test policy" \
  && check "and runs opa test against the policy/ directory" 0 \
  || check "and runs opa test against the policy/ directory" 1

# A FAILING PACK FAILS THE TASK — kills `OPA_TEST_RC=1`->`0`. It does NOT kill
# the dropped verdict clause: that was true only while the T8 layer was
# uncounted, and it is now a recorded equivalent mutant (see scripts/test.sh).
P="$WORK/c13b"; scratch_testsh "$P" pack
make_testiac "$WORK/bin13b"; make_tools "$WORK/bin13b" ok ok testfail
run_task test.sh "$P" "$WORK/bin13b"
check "a pack that fails its own unit tests FAILS task test" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "Rego unit-test layer" \
  && check "and the verdict NAMES that layer, not a suite count" 0 \
  || check "and the verdict NAMES that layer, not a suite count" 1
# UNFALSIFIABLE BY DESIGN, and recorded as such rather than left looking like
# coverage: no mutation of scripts/test.sh can make the string "0 suite(s) did
# not pass" appear, because the T8 layer is a COUNTED row and a failing layer
# increments `failed`. Kept because it pins the operator-facing wording that
# motivated the counting, and it would become load-bearing again if the
# counting were removed.
has "$OUT" "$P_R67_N0_SUITE_S_DID_NOT_PASS" \
  && check "and does not claim 0 suites failed" 1 \
  || check "and does not claim 0 suites failed" 0
# AND THE SUMMARY ROW SAYS FAIL. tests/test_m05_tasks.sh pins the PASS row;
# this is the only fixture in the repo where the pack itself fails, so the FAIL
# row can only be pinned here. Without both, a row hardcoded to "PASS" would be
# green everywhere.
has "$OUT" "policy/*_test.rego (opa test)" \
  && check "the Rego layer appears in the summary table when it fails" 0 \
  || check "the Rego layer appears in the summary table when it fails" 1
# BOTH ARMS, and not both `0`: I first wrote this with `0` on each side, which
# passes whatever the output says — the vacuous-assertion class this suite has
# caught four times. Spacing comes from row()'s `printf '  %-42s %s'`: the
# label is 29 chars, so 13 pad + 1 separator = 14 spaces before the status.
has "$OUT" "(opa test)              FAIL" \
  && check "and its row reads FAIL, not PASS" 0 \
  || check "and its row reads FAIL, not PASS" 1
has "$OUT" "$P_R67_OPA_TEST_PASS" \
  && check "and never reads PASS on the same run" 1 \
  || check "and never reads PASS on the same run" 0

# ZERO CASES IS A FAILURE. `opa test` exits 0 printing nothing when no rule is
# named test_*; without the PASS-count read this was a green gate over a pack
# that ran nothing.
P="$WORK/c13c"; scratch_testsh "$P" pack
make_testiac "$WORK/bin13c"; make_tools "$WORK/bin13c" ok ok testzero
run_task test.sh "$P" "$WORK/bin13c"
check "opa test running ZERO cases FAILS task test" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "ZERO cases" \
  && check "and says so rather than reporting a pass" 0 \
  || check "and says so rather than reporting a pass" 1

# ABSENT opa IS A FAILURE, NOT A SKIP. This one shipped green: OPA_TEST_RC
# stayed 0 and `task test` said "all suites passed" with T8 never run.
P="$WORK/c13d"; scratch_testsh "$P" pack
make_testiac "$WORK/bin13d"; make_tools "$WORK/bin13d" ok ok none
run_task test.sh "$P" "$WORK/bin13d"
check "a MISSING opa FAILS task test rather than skipping T8" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "opa is not on PATH" \
  && check "and names the missing tool" 0 \
  || check "and names the missing tool" 1

# AND A MISSING policy/ IS A FAILED LAYER, NOT AN ABSENT ONE — the `-d policy`
# mutation. policy/ is D-05's committed deliverable; if it is gone, T8 checked
# nothing, and the guard that skipped the block was the one thing that could
# never detect its own subject.
P="$WORK/c13e"; scratch_testsh "$P" none
make_testiac "$WORK/bin13e"; make_tools "$WORK/bin13e" ok ok ok
run_task test.sh "$P" "$WORK/bin13e"
check "a MISSING policy/ FAILS task test" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "no policy/ directory" \
  && check "and says the Rego layer ran nothing" 0 \
  || check "and says the Rego layer ran nothing" 1
has "$OUT" "$P_R67_ALL_SUITES_PASSED" \
  && check "and never claims all suites passed" 1 \
  || check "and never claims all suites passed" 0

# =============================================================================
# CASE 14 — SHAPE TEN: a schema that constrains nothing passes `cue vet`.
# =============================================================================
# `cue vet` exits 0 against a schema that is `package inputs` and nothing else,
# and against a ZERO-BYTE file, whatever YAML it is handed — measured on cue
# v0.17.1, both. So gate [2/3] was green over a truncated inputs/schema.cue
# while validating nothing, and no assertion in this suite could tell: EVERY
# fixture's schema is `package inputs\n\nproject: {}\n`, so the hollow case and
# the real case were the same file. `-f "$SCHEMA"` was never enough — the file
# existed in both.
#
# lint.sh now probes the schema with a document the real one must reject
# (`project` as a STRING, which B-11's schema types as a struct) and fails if
# the schema accepts it.
P="$WORK/c14"; scratch_m12 "$P" yes yes
make_stubs "$WORK/bin14" terraform; make_tools "$WORK/bin14" ok hollow ok
run_task lint.sh "$P" "$WORK/bin14"
check "a schema that accepts a KNOWN-BAD document FAILS lint" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
# "FOR SECTION(S)", not just the shared prefix. Both probes print "ACCEPTS a
# wrong-typed value", so matching the prefix let probe B's message answer for
# probe A's: deleting probe A's rc check stayed green because probe B still
# printed a sentence starting the same way. Measured — the one mutation that
# survived the round-8 battery until this assertion named the half it tests.
has "$OUT" "ACCEPTS a wrong-typed value for SECTION(S)" \
  && check "and the diagnosis is about the SCHEMA, not the input" 0 \
  || check "and the diagnosis is about the SCHEMA, not the input" 1
has "$OUT" "ACCEPTS a wrong-typed value for FIELD(S)" \
  && check "and the FIELD probe reports separately from the SECTION probe" 0 \
  || check "and the FIELD probe reports separately from the SECTION probe" 1
# AND IT NAMES EVERY SECTION, not just the first. The probe loop accumulates,
# so a hollow schema is hollow for all twelve; reporting one would send the
# operator round twelve times.
has "$OUT" "dnsResolver" \
  && check "and lists the LAST section as well as the first" 0 \
  || check "and lists the LAST section as well as the first" 1
has "$OUT" "$P_R67_LINT_OK" \
  && check "and lint does not also report OK" 1 \
  || check "and lint does not also report OK" 0

# AND THE PROBE ACTUALLY RUNS ON THE PASSING PATH. Without this, deleting the
# probe leaves CASE 14 above red-for-the-right-reason-by-accident: nothing
# would prove the probe is reached when the schema is good. It is a SEPARATE
# cue invocation — `cue vet <schema> yaml: -` — so the call log distinguishes
# it from the real one.
P="$WORK/c14b"; scratch_m12 "$P" yes yes
make_stubs "$WORK/bin14b" terraform; make_tools "$WORK/bin14b" ok ok ok
run_task lint.sh "$P" "$WORK/bin14b"
check "lint still succeeds when the schema rejects the probe" \
  "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "yaml: -" \
  && check "and the probe is a real, separate cue invocation" 0 \
  || check "and the probe is a real, separate cue invocation" 1
file_has "$WORK/calls.log" "inputs/schema.cue yaml: -" \
  && check "and it probes THE SCHEMA lint validates against" 0 \
  || check "and it probes THE SCHEMA lint validates against" 1
# THE SAME FOR THE yamllint PROBE, which was added a round later and did not
# get this assertion: pointing it at `-c /nonexistent.yamllint` left the suite
# at 159/0, so "the probe probes the config THIS GATE uses" was unproven — any
# other config that happens to flag trailing spaces would have satisfied it.
file_has "$WORK/calls.log" "-c .yamllint -" \
  && check "and the config probe uses THE CONFIG gate [1/3] applies" 0 \
  || check "and the config probe uses THE CONFIG gate [1/3] applies" 1

# EVERY DECLARED SECTION AND EVERY DECLARED FIELD IS ACTUALLY PROBED. All 24
# probe invocations share one command line, so until the stub recorded the
# DOCUMENT nothing could tell them apart: narrowing REQUIRED_SECTIONS to
# `project` alone left the suite at 167/0, and so did deleting the field probe
# outright — the two mutations that most directly restore shape thirteen.
# The list here is the same declared contract lint.sh carries; if the two ever
# disagree, this fails, which is the point.
_probe_misses=""
for _sec in project backend config execution defaults network identity \
            egress aks bastion access dnsResolver; do
  file_has "$WORK/calls.log" "CUE-PROBE | $_sec: \"this should be a struct" \
    || _probe_misses="$_probe_misses $_sec"
done
[ -z "$_probe_misses" ] \
  && check "all twelve sections are probed for liveness" 0 \
  || { echo "   unprobed sections:$_probe_misses"; \
       check "all twelve sections are probed for liveness" 1; }

_field_misses=""
while IFS= read -r _fdoc; do
  [ -n "$_fdoc" ] || continue
  file_has "$WORK/calls.log" "CUE-PROBE | $_fdoc" || _field_misses="$_field_misses [$_fdoc]"
done <<'FIELDDOCS'
project: {name: true}
backend: {type: "nope"}
config: {prefix: true}
execution: {humanInteraction: "yes"}
defaults: {lifecycle: {create: "yes"}}
network: {enabled: "yes"}
identity: {enabled: "yes"}
egress: {enabled: "yes"}
aks: {enabled: "yes"}
bastion: {enabled: "yes"}
access: {enabled: "yes"}
dnsResolver: {enabled: "yes"}
FIELDDOCS
[ -z "$_field_misses" ] \
  && check "and one FIELD inside each section is probed too" 0 \
  || { echo "   unprobed fields:$_field_misses"; \
       check "and one FIELD inside each section is probed too" 1; }

# A REJECTION THAT CANNOT BE ATTRIBUTED PROVES NOTHING — SHAPE ELEVEN. Review
# found the shape-TEN fix defeatable: the probe accepted "cue exited non-zero"
# as proof the schema constrains something, so changing the payload to
# malformed YAML (`project: [`) left the suite at 147/0 while the real gate
# certified a ZERO-BYTE inputs/schema.cue. Measured on real cue v0.17.1: a
# constraint violation's diagnostic CITES the schema file; a parse error names
# only `-`. The gate now requires the citation.
P="$WORK/c14c"; scratch_m12 "$P" yes yes
make_stubs "$WORK/bin14c" terraform; make_tools "$WORK/bin14c" ok noattrib ok
run_task lint.sh "$P" "$WORK/bin14c"
check "a probe rejected WITHOUT naming the schema FAILS lint" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "attribute to the section being" \
  && check "and says the rejection is not attributable to the schema" 0 \
  || check "and says the rejection is not attributable to the schema" 1
has "$OUT" "did not find expected node content" \
  && check "and shows what cue actually said" 0 \
  || check "and shows what cue actually said" 1

# SHAPE TWELVE — ATTRIBUTED TO THE FILE IS NOT ATTRIBUTED TO THE CONSTRAINT.
# Review found shape ELEVEN's fix defeatable in turn. Requiring the diagnostic
# to CITE the schema closes the parse-error hole and nothing else: ANY
# required-or-incomplete field anywhere in the schema makes this one-key probe
# document fail WITH a citation, so a schema that says nothing about `project`
# passes the check. MEASURED on a copy of this tree with the top-level
# `project` block deleted — gate [2/3] reported OK while `project` as a string
# validated clean, the exact violation the probe advertises. The gate now
# requires BOTH halves: the schema is named AND a `project:` error is present.
P="$WORK/c14d"; scratch_m12 "$P" yes yes
make_stubs "$WORK/bin14d" terraform; make_tools "$WORK/bin14d" ok otherfield ok
run_task lint.sh "$P" "$WORK/bin14d"
check "a rejection CITING the schema but about ANOTHER field FAILS lint" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "project" \
  && check "and the diagnosis names the constraint that had to fire" 0 \
  || check "and the diagnosis names the constraint that had to fire" 1
# PROBE A's OWN MESSAGE — SHAPE FIFTEEN. In this mode BOTH probes come back
# unattributed and probe B reports first, so every assertion above is satisfied
# by probe B alone: dropping probe A's section-NAME test (keeping only the file
# citation) left the suite at 194/0 and re-admitted shape TWELVE. This is the
# two-part-check/one-part-witness pattern one level out, and it is the same fix
# round 8 made for the *hollow* pair ("for SECTION(S)" vs "for FIELD(S)") and
# never applied to the *unattributed* pair.
# "rejected the probe for" is NOT a substring of "rejected the field probe
# for" — derived, not assumed — so this distinguishes the two.
has "$OUT" "rejected the probe for" \
  && check "and PROBE A reports it too, not just probe B" 0 \
  || check "and PROBE A reports it too, not just probe B" 1
has "$OUT" "rejected the field probe for" \
  && check "and probe B reports separately" 0 \
  || check "and probe B reports separately" 1
# AND PROBE A QUOTES ITS FIRST FAILING SECTION, not its last — the mirror of
# c5f's assertion for probe B. All twelve section probes fail in this mode, so
# the two are distinguishable: `project` is row one, `dnsResolver` row twelve.
# Probe B's version of this defect was fixed and witnessed a round earlier and
# this identical site was left printing `$_probe_out`, the last probe's output.
has "$OUT" "project: access.enabled" \
  && check "and probe A quotes cue's message for its FIRST failing section" 0 \
  || check "and probe A quotes cue's message for its FIRST failing section" 1
has "$OUT" "$P_R67_LINT_OK" \
  && check "and lint does not also report OK" 1 \
  || check "and lint does not also report OK" 0

# =============================================================================
# CASE 15 — the unit-test gate counts *_test.rego RECURSIVELY.
# =============================================================================
# `opa test` and `opa eval --data` both load a directory recursively, so a pack
# whose tests live in policy/<subdir>/ is a real pack with real tests. The
# `_test_count` loop globs `**/*_test.rego` for that reason and NOTHING proved
# it: every fixture put its test file at the top level, where a one-level glob
# reads identically. Mutate `**/` away and this fixture's count drops to 0,
# policy.sh takes the "no unit tests" WARNING branch, and the gate that catches
# a renamed rule silently stops running.
P="$WORK/c15"; scratch_m12 "$P" yes yes
mkdir -p "$P/policy/extra"
printf 'package opencp.policy\n\ntest_x if { true }\n' > "$P/policy/extra/aks_test.rego"
make_stubs "$WORK/bin15" terraform; make_tools "$WORK/bin15" ok ok ok
run_task policy.sh "$P" "$WORK/bin15"
check "policy succeeds with its only *_test.rego in a SUBDIRECTORY" \
  "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
has "$OUT" "opa test OK" \
  && check "and the unit-test gate RUNS on it" 0 \
  || check "and the unit-test gate RUNS on it" 1
has "$OUT" "no *_test.rego" \
  && check "rather than warning that the pack has no unit tests" 1 \
  || check "rather than warning that the pack has no unit tests" 0


# AN INVARIANT OVER EVERY RUN, read from the never-truncated log and placed
# LAST so it actually covers every run — M-09 and M-10 each learned this the
# hard way, once by putting it mid-file and once by appending a sweep after it.
EVERY_CALL=''
[ -r "$WORK/all_calls.log" ] && IFS= read -r -d '' 2>/dev/null EVERY_CALL < "$WORK/all_calls.log"
[ -n "$EVERY_CALL" ] || die "the accumulated call log is empty — nothing was verified"
has "$EVERY_CALL" "$P_R67_APPLY" \
  && check "neither task ever applies anything" 1 \
  || check "neither task ever applies anything" 0
has "$EVERY_CALL" "$P_R67_PLAN_OUT" \
  && check "neither task ever creates a plan" 1 \
  || check "neither task ever creates a plan" 0
has "$EVERY_CALL" "| opa |" \
  && check "the accumulated log really holds opa evaluations" 0 \
  || check "the accumulated log really holds opa evaluations" 1

# =============================================================================
echo
echo "test_m12_lint_policy: $pass passed, $fail failed, $skipped skipped"
[ "$skipped" -eq 0 ] || echo "  NOTE: skipped assertions are NOT evidence — see the SKIP lines above."
[ "$fail" -eq 0 ] || exit 1
