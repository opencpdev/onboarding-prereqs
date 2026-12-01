#!/usr/bin/env bash
# =============================================================================
# tests/test_validate.sh — shell test for M-04's `validate` task
# (scripts/validate.sh). PRD §14 T4 "Static gates: terraform fmt -check,
# terraform validate, tflint"; the row's Acceptance is "static gates pass" and
# it marks tflint OPTIONAL.
#
# DELIBERATELY DISK-CHEAP, and that is a lesson carried from M-02: its suite
# copied the whole project per case, and a populated `.terraform/` is ~646MB
# against a 2GB /tmp — which exhausted the filesystem and produced a FALSE GREEN
# (terraform failed with "...: write", satisfying assertions while the mechanism
# never ran). `validate` is READ-ONLY, so nothing here needs a project copy:
# the branch cases build a MINIMAL scratch tree with stub binaries, and the one
# case that needs the real toolchain runs in place, mutating nothing.
#
# Stub shebangs are absolute `/bin/bash` and stub PATHs are stub-only — see
# tests/test_preflight.sh for why (`env -i PATH=<stubs> bash` cannot find bash,
# and `#!/usr/bin/env bash` stubs cannot execute; both failures are invisible to
# `command -v` and let assertions pass for the wrong reason).
#
# Usage: bash tests/test_validate.sh
# =============================================================================
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VALIDATE="${SELF_DIR}/scripts/validate.sh"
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

# ---- a minimal scratch project: just enough shape for validate.sh to act on --
# scratch_project <dir> <initialised: yes|no>
scratch_project() {
  local d="$1" init="$2"
  rm -rf "$d"; mkdir -p "$d/scripts" "$d/modules/alpha" "$d/modules/beta"
  cp "$VALIDATE" "$d/scripts/validate.sh"
  printf 'terraform {\n  required_version = ">= 1.7.0"\n}\n' > "$d/versions.tf"
  printf 'variable "x" {\n  type = string\n}\n' > "$d/modules/alpha/variables.tf"
  printf 'variable "y" {\n  type = string\n}\n' > "$d/modules/beta/variables.tf"
  printf '# tflint config\n' > "$d/.tflint.hcl"
  [ "$init" = "yes" ] && mkdir -p "$d/.terraform"
  return 0
}

# ---- stubs -------------------------------------------------------------------
# make_stubs <dir> <iac: terraform|tofu|none> <tflint: ok|issue|none> [fmt: ok|dirty] [validate: ok|bad]
make_stubs() {
  local d="$1" iac="$2" tf="$3" fmtmode="${4:-ok}" valmode="${5:-ok}"
  rm -rf "$d"; mkdir -p "$d"
  CALLS="$d/../calls.log"; : > "$CALLS"

  if [ "$iac" != "none" ]; then
    {
      printf '#!/bin/bash\n'
      printf 'printf "%%s | %%s | %%s\\n" "$PWD" "$(basename "$0")" "$*" >> %s\n' "$CALLS"
      printf 'case "$1" in\n'
      # The fmt arm REWRITES versions.tf unless it was given -check. Without
      # that, the "file is byte-identical afterwards" assertion was
      # UNFALSIFIABLE — the stub never wrote, so no mutation could make it fail,
      # and it was being presented as independent proof alongside the ARGV
      # check. Now dropping -check actually mutates the tree and two assertions
      # fire instead of one.
      printf '  fmt)\n'
      printf '    case " $* " in *" -check "*) : ;; *) echo "REFORMATTED BY STUB" > versions.tf ;; esac\n'
      if [ "$fmtmode" = "dirty" ]; then
        printf '    echo "versions.tf"; exit 3 ;;\n'
      else
        printf '    exit 0 ;;\n'
      fi
      if [ "$valmode" = "bad" ]; then
        printf '  validate) echo "Error: Unsupported argument" >&2; exit 1 ;;\n'
      else
        printf '  validate) echo "Success! The configuration is valid."; exit 0 ;;\n'
      fi
      printf '  *) exit 0 ;;\n'
      printf 'esac\n'
    } > "$d/$iac"
    chmod +x "$d/$iac"
  fi

  case "$tf" in
    none) : ;;
    ok)
      { printf '#!/bin/bash\n'
        printf 'printf "%%s | tflint | %%s\\n" "$PWD" "$*" >> %s\n' "$CALLS"
        printf 'exit 0\n'; } > "$d/tflint"; chmod +x "$d/tflint" ;;
    issue)
      { printf '#!/bin/bash\n'
        printf 'printf "%%s | tflint | %%s\\n" "$PWD" "$*" >> %s\n' "$CALLS"
        printf 'echo "Warning: something is wrong (terraform_unused_declarations)"\n'
        printf 'exit 2\n'; } > "$d/tflint"; chmod +x "$d/tflint" ;;
    noisy)
      # exits 0 but PRINTS. tflint does this for output below the failing
      # severity; the script surfaces it without failing, and that branch was
      # dead in the suite until this mode existed.
      { printf '#!/bin/bash\n'
        printf 'printf "%%s | tflint | %%s\\n" "$PWD" "$*" >> %s\n' "$CALLS"
        printf 'echo "Notice: informational output at a lower severity"\n'
        printf 'exit 0\n'; } > "$d/tflint"; chmod +x "$d/tflint" ;;
  esac
}

run_validate() {  # run_validate <projdir> <stubdir> -> OUT, RC
  OUT="$(cd "$1" && env -i PATH="$2" HOME="$WORK" /bin/bash scripts/validate.sh 2>&1)"
  RC=$?
}

# =============================================================================
# CASES: 1-15 — the case set this file declares. check_refs.py asserts that the
# banners it finds EQUAL this set, so a `# CASE n —` the author did not intend —
# inside a heredoc, a jq or awk program, any generated content — is a LOUD
# mismatch rather than a silently-minted extra definition. Scoped honestly:
# that holds for files the checker SCANS (tests/*.sh, scripts/*.sh) and for
# declarations, which are honoured only for files on its DECLARING_SUITES
# allowlist. A suite moved outside those globs is simply unscanned.
# Update it when you add or remove a case; that is the point of declaring it.

# CASE 1 — all three gates clean
# =============================================================================
P1="$WORK/p1"; scratch_project "$P1" yes
make_stubs "$WORK/bin1" terraform ok
run_validate "$P1" "$WORK/bin1"
check "all gates clean => exit 0" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
# COMPLETION MARKERS, not mentions. `grep -qi 'validate'` could never fail —
# every line the script prints is prefixed `validate:` — so deleting the entire
# `terraform validate` invocation still passed it; and `grep -qi 'tflint'` was
# satisfied by the SKIPPED message. Measured, both.
for marker in '\[1/3\] fmt OK' '\[2/3\] validate OK' '\[3/3\] tflint OK'; do
  grep -qE "$marker" <<< "$OUT" \
    && check "the gate reporting '$marker' completed" 0 \
    || check "the gate reporting '$marker' completed" 1
done
# ...cross-checked against what was actually INVOKED, so a marker printed
# without doing the work cannot satisfy the above.
grep -q '| validate' "$WORK/calls.log" \
  && check "terraform validate was actually invoked (recorded)" 0 \
  || check "terraform validate was actually invoked (recorded)" 1

# ---- F3: the ORDER the header and the row both claim (T4's order) ----
# Swapping gates 1 and 2 left the suite green, so the claim was decorative.
# calls.log already records invocations in order, so this is nearly free.
FMT_LINE="$(grep -n '| fmt' "$WORK/calls.log" | sed -n '1p' | cut -d: -f1)"
VAL_LINE="$(grep -n '| validate' "$WORK/calls.log" | sed -n '1p' | cut -d: -f1)"
TFL_LINE="$(grep -n '| tflint' "$WORK/calls.log" | sed -n '1p' | cut -d: -f1)"
[ -n "$FMT_LINE" ] && [ -n "$VAL_LINE" ] && [ "$FMT_LINE" -lt "$VAL_LINE" ] \
  && check "fmt runs BEFORE validate (PRD §14 T4 order)" 0 \
  || check "fmt runs BEFORE validate (PRD §14 T4 order)" 1
[ -n "$VAL_LINE" ] && [ -n "$TFL_LINE" ] && [ "$VAL_LINE" -lt "$TFL_LINE" ] \
  && check "validate runs BEFORE tflint (PRD §14 T4 order)" 0 \
  || check "validate runs BEFORE tflint (PRD §14 T4 order)" 1

# ---- F8: the happy-path validate output is the ONLY route by which
#          `terraform validate` WARNINGS (rc 0 + output) reach the operator.
grep -q 'Success! The configuration is valid.' <<< "$OUT" \
  && check "validate's own output is surfaced on success (the only path warnings take)" 0 \
  || check "validate's own output is surfaced on success (the only path warnings take)" 1

# =============================================================================
# CASE 2 — `fmt -check` must be CHECK-ONLY and must not rewrite anything.
# A `validate` task that reformats the tree would be a silent mutation.
# =============================================================================
P2="$WORK/p2"; scratch_project "$P2" yes
BEFORE="$(cat "$P2/versions.tf")"
make_stubs "$WORK/bin2" terraform ok dirty
run_validate "$P2" "$WORK/bin2"
check "a fmt violation FAILS the run" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
grep -q 'fmt -recursive' <<< "$OUT" \
  && check "the fmt failure names the command that fixes it" 0 \
  || check "the fmt failure names the command that fixes it" 1
[ "$BEFORE" = "$(cat "$P2/versions.tf")" ] \
  && check "validate did NOT rewrite the file (check-only, no silent mutation)" 0 \
  || check "validate did NOT rewrite the file (check-only, no silent mutation)" 1
# FULL ARGV. `grep -q 'fmt -check'` was a PREFIX match, so dropping -recursive
# left the suite green — and that flag is load-bearing: measured, plain
# `fmt -check` returns rc 0 on a misformatted modules/ file while
# `-check -recursive` returns rc 3. It guards 36 of the 45 formattable files
# in this repo (9 root .tf, 21 modules .tf, 15 tests/*.tftest.hcl). This is the
# same silent-nothing class the tflint gate guards against, missed one gate over.
grep -q 'fmt -check -recursive' "$WORK/calls.log" \
  && check "fmt was invoked with -check AND -recursive (full ARGV, recorded)" 0 \
  || check "fmt was invoked with -check AND -recursive (full ARGV, recorded)" 1

# =============================================================================
# CASE 3 — `terraform validate` needs an initialised directory. Uninitialised
# must fail with guidance naming the task that fixes it, and must NOT run
# validate at all (its error would be terraform's, not ours).
# =============================================================================
P3="$WORK/p3"; scratch_project "$P3" no
make_stubs "$WORK/bin3" terraform ok
run_validate "$P3" "$WORK/bin3"
check "uninitialised project FAILS" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
grep -qE 'task install|task init' <<< "$OUT" \
  && check "the failure names the task that initialises providers" 0 \
  || check "the failure names the task that initialises providers" 1
grep -q '| validate' "$WORK/calls.log" \
  && check "validate is NOT invoked on an uninitialised dir" 1 \
  || check "validate is NOT invoked on an uninitialised dir" 0

# =============================================================================
# CASE 4 — tflint is OPTIONAL per the row: absent must SKIP loudly, not fail.
# =============================================================================
P4="$WORK/p4"; scratch_project "$P4" yes
make_stubs "$WORK/bin4" terraform none
run_validate "$P4" "$WORK/bin4"
check "absent tflint does NOT fail the run (the row marks it optional)" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
grep -qi 'tflint.*skip\|skip.*tflint' <<< "$OUT" \
  && check "the tflint skip is reported, not silent" 0 \
  || check "the tflint skip is reported, not silent" 1

# =============================================================================
# CASE 5 — tflint reporting an issue must fail the run
# =============================================================================
P5="$WORK/p5"; scratch_project "$P5" yes
make_stubs "$WORK/bin5" terraform issue
run_validate "$P5" "$WORK/bin5"
check "a tflint issue FAILS the run" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
# The stub's ACTUAL issue text, and the offending directory. `grep -qi 'tflint'`
# was satisfied by the script's own "[3/3] tflint ..." header, so deleting the
# line that surfaces tflint's output left the suite green — the operator would
# have been told "issues" with no idea what or where.
grep -q 'terraform_unused_declarations' <<< "$OUT" \
  && check "tflint's own issue text is surfaced, not swallowed" 0 \
  || check "tflint's own issue text is surfaced, not swallowed" 1
# BOUND ONCE, READ TWICE (R-65). The CONFIG-problem case below requires this
# same wording to be ABSENT; here a real lint failure requires it to be
# PRESENT. One binding, both directions, so a typo cannot leave the absence
# assertion passing against anything at all.
P_ISSUES_IN='issues in'
grep -qE "$P_ISSUES_IN" <<< "$OUT" \
  && check "the failure names the directory tflint objected to" 0 \
  || check "the failure names the directory tflint objected to" 1
grep -qE 'issues in \.' <<< "$OUT" \
  && check "...and names it as '.', the directory it actually linted" 0 \
  || check "...and names it as '.', the directory it actually linted" 1
# ---- F9: every directory is linted even after one fails, so the operator sees
#          all of them in one run instead of re-running per module.
[ "$(grep -c '| tflint' "$WORK/calls.log")" -ge 2 ] \
  && check "linting continues past the first failing directory" 0 \
  || check "linting continues past the first failing directory" 1

# =============================================================================
# CASE 6 — tflint must run in the ROOT **and every module**, with an ABSOLUTE
# --config. CLAUDE.md records both as hard-won: tflint only reads .tflint.hcl
# from the directory it runs IN, and it runs once per directory, so a
# root-only invocation silently lints nothing in the modules.
# =============================================================================
P6="$WORK/p6"; scratch_project "$P6" yes
make_stubs "$WORK/bin6" terraform ok
run_validate "$P6" "$WORK/bin6"
# ROUND-13 FINDING 5 -- THE ROUND-12 EPIPE SWEEP FIXED THE INSTANCE SET, NOT
# THE CLASS, INSIDE A FILE IT WAS ALREADY EDITING.
# Round 12 converted every `printf ... | grep` site in this file because
# SIGPIPE -> 141 under `set -o pipefail` (line 23) made `task test` a
# coin-toss. The five sites below were the SAME HAZARD with a different
# left-hand side -- `grep ... calls.log | grep -q ...` -- and survived the
# sweep because it matched on `printf`, which is what the author remembered
# writing rather than what the hazard actually is. They are safe TODAY only
# because calls.log fits the 64 KiB pipe buffer, and nothing pins that: the
# log grows with every stub invocation a future case adds. Rewritten as
# here-strings, with `|| true` so an empty log cannot take the script down
# under `set -e`. (THREE sites near line 150 -- `FMT_LINE`, `VAL_LINE` and
# `TFL_LINE` -- are the same shape but assign into a variable, which discards
# the pipeline status, so they cannot fire. This sentence said TWO: an
# un-derived enumerative claim inside the comment written to close an
# un-derived enumerative claim, which is round-14 F5 and exactly what R-30
# means by "derived, not estimated". Re-derive with
# `grep -cE '^[A-Z_]+_LINE=.*calls\.log' tests/test_validate.sh`, which is
# ANCHORED on purpose, though NOT for the reason first written here.
# ROUND-15 FINDING 3: this comment claimed "the unanchored form returns
# FOUR and the fourth match is this sentence". MEASURED: every form
# returns THREE. The `^` sits INSIDE the quoted pattern, so the line
# quoting it reads `]+_LINE=`, which the character class rejects -- there
# is no self-match here. The anchored 3 is correct; its justification was
# invented, which is the R-30 defect the sentence was written to close,
# committed one layer down. The anchor stays because it is right in
# principle -- a derivation command SHOULD be unable to count itself,
# and round-12 F5 and round-13 F5 are the two real instances.)
TFLINT_CALLS="$(grep -c '| tflint' "$WORK/calls.log" || true)"
[ "$TFLINT_CALLS" -eq 3 ] \
  && check "tflint ran once per directory: root + 2 modules (3 invocations)" 0 \
  || check "tflint ran once per directory: root + 2 modules (3 invocations)" 1
grep -q 'modules/alpha' <<< "$(grep '| tflint' "$WORK/calls.log" || true)" \
  && check "tflint covered modules/alpha" 0 || check "tflint covered modules/alpha" 1
grep -q 'modules/beta' <<< "$(grep '| tflint' "$WORK/calls.log" || true)" \
  && check "tflint covered modules/beta" 0 || check "tflint covered modules/beta" 1
grep -q -- "--config=$P6/.tflint.hcl" <<< "$(grep '| tflint' "$WORK/calls.log" || true)" \
  && check "tflint got an ABSOLUTE --config (it only reads .tflint.hcl from its own cwd)" 0 \
  || check "tflint got an ABSOLUTE --config (it only reads .tflint.hcl from its own cwd)" 1

# =============================================================================
# CASE 7 — `terraform validate` failing must fail the run and surface its error
# =============================================================================
P7="$WORK/p7"; scratch_project "$P7" yes
make_stubs "$WORK/bin7" terraform ok ok bad
run_validate "$P7" "$WORK/bin7"
check "a validate error FAILS the run" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
grep -q 'Unsupported argument' <<< "$OUT" \
  && check "terraform's own validate error is surfaced, not swallowed" 0 \
  || check "terraform's own validate error is surfaced, not swallowed" 1

# =============================================================================
# CASE 8 — no IaC binary at all
# =============================================================================
P8="$WORK/p8"; scratch_project "$P8" yes
make_stubs "$WORK/bin8" none ok
run_validate "$P8" "$WORK/bin8"
check "no terraform/tofu => FAILS" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
grep -q 'neither terraform nor tofu' <<< "$OUT" \
  && check "the failure states neither terraform nor tofu was found" 0 \
  || check "the failure states neither terraform nor tofu was found" 1

# =============================================================================
# CASE 9 — tofu alone (OpenTofu compatibility is a hard rule)
# =============================================================================
P9="$WORK/p9"; scratch_project "$P9" yes
make_stubs "$WORK/bin9" tofu ok
run_validate "$P9" "$WORK/bin9"
check "tofu alone satisfies the IaC dependency" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
grep -qE 'using tofu' <<< "$OUT" \
  && check "the report names tofu as the binary in use" 0 \
  || check "the report names tofu as the binary in use" 1

# =============================================================================
# CASE 10 — the `validate` TASK, which is the deliverable the row names.
# M-01 and M-02 both shipped with the script tested and the TASK untested;
# review caught it both times. Read-only, so it runs in place.
# =============================================================================
if command -v task >/dev/null 2>&1; then
  TOUT="$(cd "$SELF_DIR" && task validate 2>&1)"; TRC=$?
  check "task validate succeeds against the REAL project (read-only)" "$([ "$TRC" -eq 0 ] && echo 0 || echo 1)"
  grep -qi 'tflint' <<< "$TOUT" \
    && check "task validate reaches the tflint gate on the real project" 0 \
    || check "task validate reaches the tflint gate on the real project" 1
else
  echo "SKIP: task not on PATH — cannot exercise the Taskfile wiring"
  skipped=$((skipped + 1))
fi

# =============================================================================
# CASE 11 — invoked by basename from scripts/ ($0 with no separator)
# =============================================================================
P11="$WORK/p11"; scratch_project "$P11" yes
make_stubs "$WORK/bin11" terraform ok
OUT="$(cd "$P11/scripts" && env -i PATH="$WORK/bin11" HOME="$WORK" /bin/bash validate.sh 2>&1)"; RC=$?
check "basename invocation succeeds (PROJECT_DIR resolves)" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
# PATTERN WITNESS (R-65). Nothing can make the tool EMIT this string -- it is
# the text the tool must never print -- so a disappearance assertion over it
# can only rot one way: a typo in its own pattern, after which it passes
# forever. The sample below is a literal of the forbidden text, and the SAME
# bound pattern must still match it. Bind once, read twice: mistype the
# pattern and this reddens.
P_CD_ERROR='Not a directory|cannot resolve the project directory'
SAMPLE_CD_ERROR='validate.sh: line 11: cd: validate.sh/..: Not a directory'
grep -qE "$P_CD_ERROR" "$SELF_DIR/scripts/validate.sh" \
  && check "...and its 'cannot resolve' branch still matches what validate.sh really prints" 0 \
  || check "...and its 'cannot resolve' branch still matches what validate.sh really prints" 1
grep -qE "$P_CD_ERROR" <<< "$SAMPLE_CD_ERROR" \
  && check "the cd-error pattern still matches a real cd error, so the check below can fail" 0 \
  || check "the cd-error pattern still matches a real cd error, so the check below can fail" 1
grep -qE "$P_CD_ERROR" <<< "$OUT" \
  && check "basename invocation emits no cd error" 1 \
  || check "basename invocation emits no cd error" 0

# =============================================================================
# CASE 12 — tflint exits 0 but PRINTS. Surfacing without failing is the right
# behaviour (exit 0 means nothing at the configured severity, and hiding output
# would recreate exactly the M-13 blindness this gate exists to prevent), but
# the branch was DEAD in the suite: deleting it left everything green.
# =============================================================================
P12="$WORK/p12"; scratch_project "$P12" yes
make_stubs "$WORK/bin12" terraform noisy
run_validate "$P12" "$WORK/bin12"
check "tflint printing at exit 0 does NOT fail the run" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
grep -q 'informational output at a lower severity' <<< "$OUT" \
  && check "tflint's sub-severity output is still SURFACED, not hidden" 0 \
  || check "tflint's sub-severity output is still SURFACED, not hidden" 1

# =============================================================================
# CASE 13 — the RATIONALE for `-recursive`, pinned with the REAL terraform.
# The ARGV assertion in CASE 2 proves the flag is passed; this proves it MATTERS,
# so a future maintainer cannot "simplify" it away believing it redundant.
# Measured here rather than asserted in prose: plain `fmt -check` returns 0 on a
# misformatted file under modules/, while `-check -recursive` returns non-zero.
#
# Uses the real binary but no init and no project copy — `fmt` needs neither.
# =============================================================================
if command -v terraform >/dev/null 2>&1 || command -v tofu >/dev/null 2>&1; then
  REAL_IAC="$(command -v terraform 2>/dev/null || command -v tofu)"
  P13="$WORK/p13"; rm -rf "$P13"; mkdir -p "$P13/modules/alpha"
  printf 'terraform {\n  required_version = ">= 1.7.0"\n}\n' > "$P13/versions.tf"
  printf 'variable "y"   {\n type=string\n}\n' > "$P13/modules/alpha/variables.tf"
  ( cd "$P13" && "$REAL_IAC" fmt -check >/dev/null 2>&1 )
  NONREC_RC=$?
  ( cd "$P13" && "$REAL_IAC" fmt -check -recursive >/dev/null 2>&1 )
  REC_RC=$?
  [ "$NONREC_RC" -eq 0 ] \
    && check "RATIONALE: plain 'fmt -check' MISSES a misformatted modules/ file (rc 0)" 0 \
    || check "RATIONALE: plain 'fmt -check' MISSES a misformatted modules/ file (rc 0)" 1
  [ "$REC_RC" -ne 0 ] \
    && check "RATIONALE: 'fmt -check -recursive' CATCHES it (non-zero)" 0 \
    || check "RATIONALE: 'fmt -check -recursive' CATCHES it (non-zero)" 1
else
  echo "SKIP: no terraform/tofu — cannot pin the -recursive rationale"
  skipped=$((skipped + 1))
fi

# =============================================================================
# CASE 14 — `.tflint.hcl` MISSING while tflint is installed. Probed before
# fixing: the run did fail (the safe direction — it does not silently lint with
# default rules), but it printed "tflint: issues in ." above tflint's real
# "Failed to load TFLint config", misattributing a CONFIG problem to the CODE.
# Untested until the precheck was added and the mutation removing it stayed
# green — i.e. this is my own fix, covered.
# =============================================================================
P14="$WORK/p14"; scratch_project "$P14" yes
rm -f "$P14/.tflint.hcl"
make_stubs "$WORK/bin14" terraform ok
run_validate "$P14" "$WORK/bin14"
check "a missing .tflint.hcl FAILS (never silently lints with default rules)" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
grep -q 'tflint is installed but' <<< "$OUT" \
  && check "the failure is attributed to the missing CONFIG, not to lint issues" 0 \
  || check "the failure is attributed to the missing CONFIG, not to lint issues" 1
grep -qE "$P_ISSUES_IN" <<< "$OUT" \
  && check "it does NOT report 'issues in <dir>' for a config problem" 1 \
  || check "it does NOT report 'issues in <dir>' for a config problem" 0
grep -q '| tflint' "$WORK/calls.log" \
  && check "tflint is not invoked at all when its config is absent" 1 \
  || check "tflint is not invoked at all when its config is absent" 0

# =============================================================================
# CASE 15 — a module directory whose name CONTAINS A SPACE. NFR-2 targets Git
# Bash, where such paths are ordinary. The first version joined the directory
# list into a whitespace-separated string consumed by an unquoted `for`, so such
# a directory split into two bogus paths and was never linted; the array fix was
# itself untested until this case.
# =============================================================================
P15="$WORK/p15"; scratch_project "$P15" yes
mkdir -p "$P15/modules/has space"
printf 'variable "z" {\n  type = string\n}\n' > "$P15/modules/has space/variables.tf"
make_stubs "$WORK/bin15" terraform ok
run_validate "$P15" "$WORK/bin15"
check "a space-containing module directory does not break the run" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
grep -q 'modules/has space' <<< "$(grep '| tflint' "$WORK/calls.log" || true)" \
  && check "tflint linted the space-containing module directory itself" 0 \
  || check "tflint linted the space-containing module directory itself" 1
# R-69 PATTERN WITNESS, AND THE ASSERTION IT GUARDS WAS REBUILT.
#
# THE PATTERN THIS REPLACES COULD NEVER MATCH ANY INPUT AT ALL. It read
# `modules/has$` or else `/has$`, but scripts/validate.sh runs
# `cd "$d" && tflint --config=... --no-color` and make_stubs logs
# `"$PWD" | tflint | "$*"`, so EVERY `| tflint` line ends in `--no-color`.
# Neither alternative could fire whatever validate.sh did. That is why the
# negative-only sweep named this line -- and an earlier version of R-69
# "closed" it by witnessing the same unmatchable pattern, which silenced the
# report without touching the vacuity and would have hidden it for good.
# Round-2 review caught that; the lesson is that a witness proves a pattern
# matches a SAMPLE, never that the sample resembles the real output.
#
# So the samples below are COPIED FROM A REAL RUN's calls.log rather than
# invented, and the pattern anchors on the PWD FIELD, which is where a split
# name would actually appear. Nothing can make tflint be invoked with a split
# name -- proving it never is, is the whole point -- so there is still no
# positive to be had from the tool under test, and the pattern is witnessed.
P_V15_SPLIT='/modules/has \| tflint'
SAMPLE_V15_SPLIT='/tmp/p15/modules/has | tflint | --config=/tmp/p15/.tflint.hcl --no-color'
SAMPLE_V15_WHOLE='/tmp/p15/modules/has space | tflint | --config=/tmp/p15/.tflint.hcl --no-color'
grep -qE "$P_V15_SPLIT" <<< "$SAMPLE_V15_SPLIT" \
  && check "WITNESS: the split-name pattern matches a split invocation" 0 \
  || check "WITNESS: the split-name pattern matches a split invocation" 1
grep -qE "$P_V15_SPLIT" <<< "$SAMPLE_V15_WHOLE" \
  && check "CONTROL: ...and does NOT match the intact directory name" 1 \
  || check "CONTROL: ...and does NOT match the intact directory name" 0
grep -qE "$P_V15_SPLIT" <<< "$(grep '| tflint' "$WORK/calls.log" || true)" \
  && check "the directory name was NOT split on the space" 1 \
  || check "the directory name was NOT split on the space" 0
# ...and a REAL positive beside it, so the case cannot pass against a run that
# invoked tflint not at all. THE EXPECTED COUNT IS DERIVED, NOT TYPED: the
# first version of these two lines asserted "exactly twice" from memory and
# failed on sight, because scratch_project also creates modules/alpha and
# modules/beta, so the root plus three modules is four. A literal here would
# go stale the next time the fixture gains a module; the module count is read
# from the fixture itself.
_v15_n="$(grep -c '| tflint |' "$WORK/calls.log" || true)"
[ "$_v15_n" -ge 1 ] \
  && check "tflint was invoked at all, so this case is not vacuous" 0 \
  || check "tflint was invoked at all, so this case is not vacuous" 1
_v15_mods="$(find "$P15/modules" -mindepth 1 -maxdepth 1 -type d | grep -c .)"
[ "$_v15_n" -eq "$((_v15_mods + 1))" ] \
  && check "tflint ran once per directory: the root and each of $_v15_mods modules" 0 \
  || check "tflint ran once per directory: the root and each module (want $((_v15_mods + 1)), saw $_v15_n)" 1

echo
echo "---------------------------------------------"
echo "$pass passed, $fail failed, $skipped skipped"
if [ "$skipped" -ne 0 ]; then
  echo "SUITE FAILS: $skipped case(s) skipped — a skip is not a pass."
fi
[ "$fail" -eq 0 ] && [ "$skipped" -eq 0 ]
