#!/usr/bin/env bash
# =============================================================================
# tests/test_preflight.sh — shell test for M-01's `preflight` task
# (scripts/preflight.sh), PRD §10 U4 + DL-13.
#
# U4 is the acceptance source: "a `preflight` task verifies `terraform` (or
# `tofu`), `az` (logged in, subscription set), `jq`/`yq`, and provider init;
# prints an install/status report (JSON + table). Missing tools fail fast with
# guidance."
#
# HOW THIS IS MADE DETERMINISTIC, and why it dictated the script's design: each
# case runs preflight with PATH set to a STUB DIRECTORY ONLY, so tool presence,
# `az login` state and the reported subscription are all controlled by the test
# rather than by whatever the dev container happens to have installed. Two
# consequences for scripts/preflight.sh, both deliberate:
#   1. It must detect tools with `command -v` BEFORE using them — a dependency
#      checker that needs `jq` to report that `jq` is missing is useless.
#   2. It must format its own JSON and table with bash builtins only, never by
#      shelling out to jq/column, for the same reason.
# Neither is stylistic: violate either and the missing-tool cases below cannot
# be written at all.
#
# Runs against the real scripts/preflight.sh; touches no Azure resource and
# needs no `az login` (the stub `az` supplies the account JSON).
#
# Usage: bash tests/test_preflight.sh
# =============================================================================
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PREFLIGHT="${SELF_DIR}/scripts/preflight.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

pass=0
fail=0
check() {
  local desc="$1" result="$2"
  if [ "$result" -eq 0 ]; then
    echo "PASS: $desc"; pass=$((pass + 1))
  else
    echo "FAIL: $desc"; fail=$((fail + 1))
  fi
}

SUB_ID="11111111-2222-3333-4444-555555555555"

# ---- a config the script can read -------------------------------------------
CONFIG="$WORK/input.yaml"
cat > "$CONFIG" <<YAML
config:
  subscriptionId: $SUB_ID
YAML

# ---- stub factory ------------------------------------------------------------
# make_stubs <dir> <iac: terraform|tofu|none> <az: ok|nologin|none|wrongsub> <jq: yes|no> <yq: yes|no>
#
# The `az` stubs emulate `az account show --query id --output tsv`, i.e. they
# print the BARE subscription id. That is the contract preflight uses on
# purpose: asking az to project the field means preflight never has to parse
# JSON, and so never needs `jq` — which it cannot rely on, since `jq` is one of
# the dependencies it exists to check (see CASE 7).
# NOTE the stubs' shebang is `#!/bin/bash`, ABSOLUTE. `#!/usr/bin/env bash`
# cannot work here: PATH contains only the stub dir, so `env` cannot find
# `bash` and the stub fails to EXECUTE. That failure is invisible to
# `command -v` (which only needs an executable file to exist), so the presence
# checks all passed while every stub that preflight actually RAN — `az`, `yq` —
# silently produced nothing. Diagnosed by running a case by hand.
make_stubs() {
  local d="$1" iac="$2" azmode="$3" want_jq="$4" want_yq="$5"
  rm -rf "$d"; mkdir -p "$d"

  if [ "$iac" != "none" ]; then
    # No `version` branch: preflight only does `command -v` and never INVOKES the
    # binary, so a stub that answers `version` would imply a version check this
    # script does not perform. (PRD §16's "terraform >= 1.7" is verified nowhere
    # — noted on M-01's row as a scope call, not smuggled in via a stub.)
    printf '#!/bin/bash\nexit 0\n' > "$d/$iac"
    chmod +x "$d/$iac"
  fi

  case "$azmode" in
    none) : ;;
    nologin)
      printf '#!/bin/bash\necho "ERROR: Please run az login" >&2\nexit 1\n' > "$d/az"; chmod +x "$d/az" ;;
    wrongsub)
      # emulates: az account show --query id -o tsv  (bare id on stdout)
      printf '#!/bin/bash\necho "99999999-9999-9999-9999-999999999999"\nexit 0\n' > "$d/az"; chmod +x "$d/az" ;;
    ok)
      printf '#!/bin/bash\necho "%s"\nexit 0\n' "$SUB_ID" > "$d/az"; chmod +x "$d/az" ;;
  esac

  [ "$want_jq" = "yes" ] && { printf '#!/bin/bash\ncat\n' > "$d/jq"; chmod +x "$d/jq"; }
  if [ "$want_yq" = "yes" ]; then
    printf '#!/bin/bash\necho "%s"\n' "$SUB_ID" > "$d/yq"; chmod +x "$d/yq"
  fi
}

run_preflight() {  # run_preflight <stubdir> -> sets OUT, RC
  local d="$1"
  # `/bin/bash` absolute, not `bash`: `env` resolves the command against the PATH
  # it is setting, and that PATH deliberately contains only the stubs — so a bare
  # `bash` fails with "env: 'bash': No such file or directory" and the script
  # never runs at all. Left as a comment because that failure is silent in the
  # worst way: every "non-zero exit" case still PASSES, for the wrong reason.
  OUT="$(env -i PATH="$d" HOME="$WORK" /bin/bash "$PREFLIGHT" "$CONFIG" 2>&1)"
  RC=$?
}

# =============================================================================
# CASES: 1-22 — the case set this file declares. check_refs.py asserts that the
# banners it finds EQUAL this set, so a `# CASE n —` the author did not intend —
# inside a heredoc, a jq or awk program, any generated content — is a LOUD
# mismatch rather than a silently-minted extra definition. Scoped honestly:
# that holds for files the checker SCANS (tests/*.sh, scripts/*.sh) and for
# declarations, which are honoured only for files on its DECLARING_SUITES
# allowlist. A suite moved outside those globs is simply unscanned.
# Update it when you add or remove a case; that is the point of declaring it.

# CASE 1 — everything present and healthy
# =============================================================================
make_stubs "$WORK/bin1" terraform ok yes yes
run_preflight "$WORK/bin1"
check "all deps healthy => exit 0" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
grep -q '"ok": true' <<< "$OUT" && check "JSON section reports ok:true" 0 || check "JSON section reports ok:true" 1
grep -qE '^NAME[[:space:]]+STATUS' <<< "$OUT" && check "table section has a NAME/STATUS header" 0 || check "table section has a NAME/STATUS header" 1
# ANCHORED to the row name. `grep -q "$dep"` over the whole output was vacuous
# for az/jq/yq (their DETAIL text says "jq found at ...") and for `input` (the
# JSON's own `"input":` key, plus the fixture path `$WORK/input.yaml`), so
# renaming those rows left the suite green. `input` was not even in the list.
for dep in iac az input subscription jq yq provider-init; do
  grep -qE "^${dep}[[:space:]]+" <<< "$OUT" \
    && check "table has a row NAMED '$dep'" 0 || check "table has a row NAMED '$dep'" 1
done
grep -q "ARM_SUBSCRIPTION_ID=$SUB_ID" <<< "$OUT" \
  && check "emits ARM_SUBSCRIPTION_ID for the operator (PRD §16 (PRD.md:357))" 0 \
  || check "emits ARM_SUBSCRIPTION_ID for the operator (PRD §16 (PRD.md:357))" 1

# JSON must be the FIRST section, per report.sh's "JSON first, then table"
grep -q '^{' <<< "$(head -1 <<< "$OUT")" \
  && check "JSON comes first, matching scripts/report.sh's convention" 0 \
  || check "JSON comes first, matching scripts/report.sh's convention" 1

# ...and it must actually PARSE. The first version of this suite asserted the
# JSON only by its opening brace, which review pointed out proves almost
# nothing — and it let a real bug through: the hand-rolled escaper emitted raw
# control characters for multi-line yq output, which `jq` rejects. `jq` is
# available to the TEST (only the SCRIPT's PATH is stubbed), so this is free.
json_of() { printf '%s\n' "$1" | awk 'NR==1,/^}$/'; }
JSON="$(json_of "$OUT")"
printf '%s\n' "$JSON" | jq -e . >/dev/null 2>&1 \
  && check "the JSON section is VALID JSON (parsed by jq, not just brace-matched)" 0 \
  || check "the JSON section is VALID JSON (parsed by jq, not just brace-matched)" 1
printf '%s\n' "$JSON" | jq -e '.preflight.ok == true' >/dev/null 2>&1 \
  && check "parsed JSON verdict is ok:true" 0 || check "parsed JSON verdict is ok:true" 1
# The exact SET, sorted — so a renamed, dropped or silently added check row is
# caught. An `index("provider-init") != null` membership test (the first version)
# proves one row exists and nothing about the rest.
printf '%s\n' "$JSON" | jq -e '[.preflight.checks[].name] | sort == ["az","iac","input","jq","provider-init","subscription","yq"]' >/dev/null 2>&1 \
  && check "parsed JSON carries EXACTLY the expected set of named checks" 0 \
  || check "parsed JSON carries EXACTLY the expected set of named checks" 1

# =============================================================================
# CASE 2 — tofu instead of terraform: U4 says "terraform (or tofu)"
# =============================================================================
make_stubs "$WORK/bin2" tofu ok yes yes
run_preflight "$WORK/bin2"
check "tofu alone satisfies the IaC dependency (OpenTofu-compatible, U4)" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
grep -q 'tofu' <<< "$OUT" && check "the report names tofu as the IaC binary found" 0 || check "the report names tofu as the IaC binary found" 1

# =============================================================================
# CASE 3 — missing tool: fail fast WITH guidance (the row's Acceptance)
# =============================================================================
make_stubs "$WORK/bin3" terraform ok yes no   # no yq
run_preflight "$WORK/bin3"
check "missing yq => non-zero exit (fail fast)" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
grep -qi 'yq' <<< "$OUT" && check "missing yq is named in the report" 0 || check "missing yq is named in the report" 1
# ANCHORED to yq's own table row. The first version grepped the whole output for
# /install|apt|brew|.../ and was VACUOUS: the subscription row's guidance
# ("install yq and re-run ...") satisfied it, so replacing yq's real guidance
# with "get yq somehow" left the suite fully green. Review measured that.
grep -qE '^yq[[:space:]]+missing.*mikefarah' <<< "$OUT" \
  && check "missing yq comes with install GUIDANCE on ITS OWN ROW" 0 \
  || check "missing yq comes with install GUIDANCE on ITS OWN ROW" 1

# =============================================================================
# CASE 4 — no IaC binary at all
# =============================================================================
make_stubs "$WORK/bin4" none ok yes yes
run_preflight "$WORK/bin4"
check "neither terraform nor tofu => non-zero exit" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
# ANCHORED likewise. `grep -qiE 'terraform|tofu'` over the whole output was
# vacuous twice over: the provider-init row says "(.terraform present)", and when
# run from this repo the JSON's "input" path contains "terraform-based-code".
grep -qE '^iac[[:space:]]+missing.*(developer\.hashicorp\.com|opentofu\.org)' <<< "$OUT" \
  && check "the IaC failure names what to install, on ITS OWN ROW" 0 \
  || check "the IaC failure names what to install, on ITS OWN ROW" 1

# =============================================================================
# CASE 5 — az present but not logged in
# =============================================================================
make_stubs "$WORK/bin5" terraform nologin yes yes
run_preflight "$WORK/bin5"
check "az not logged in => non-zero exit" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
grep -q 'az login' <<< "$OUT" && check "not-logged-in guidance says 'az login'" 0 || check "not-logged-in guidance says 'az login'" 1

# =============================================================================
# CASE 6 — logged in, but the active subscription is NOT config.subscriptionId
# =============================================================================
make_stubs "$WORK/bin6" terraform wrongsub yes yes
run_preflight "$WORK/bin6"
check "active subscription != config.subscriptionId => non-zero exit" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
grep -q 'az account set' <<< "$OUT" \
  && check "subscription-mismatch guidance says 'az account set'" 0 \
  || check "subscription-mismatch guidance says 'az account set'" 1
grep -q "$SUB_ID" <<< "$OUT" \
  && check "subscription-mismatch report shows the EXPECTED id" 0 \
  || check "subscription-mismatch report shows the EXPECTED id" 1

# =============================================================================
# CASE 7 — the report must not depend on the tools it is checking.
# jq absent AND yq absent: preflight must still emit a well-formed report.
# =============================================================================
make_stubs "$WORK/bin7" terraform ok no no
run_preflight "$WORK/bin7"
grep -q '^{' <<< "$(head -1 <<< "$OUT")" \
  && check "still emits its JSON section with BOTH jq and yq absent" 0 \
  || check "still emits its JSON section with BOTH jq and yq absent" 1
grep -qE '^NAME[[:space:]]+STATUS' <<< "$OUT" \
  && check "still emits its table section with BOTH jq and yq absent" 0 \
  || check "still emits its table section with BOTH jq and yq absent" 1

# =============================================================================
# CASE 8 — az absent entirely. Distinct from CASE 5 (present but not logged in):
# a different status, different guidance, and the subscription check must
# DEGRADE rather than report a bogus login failure.
# =============================================================================
make_stubs "$WORK/bin8" terraform none yes yes
run_preflight "$WORK/bin8"
check "az absent => non-zero exit" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
grep -q 'install the Azure CLI' <<< "$OUT" \
  && check "az absent gives Azure CLI install guidance" 0 \
  || check "az absent gives Azure CLI install guidance" 1
grep -qE 'subscription[[:space:]]+skipped' <<< "$OUT" \
  && check "subscription check DEGRADES to skipped when az is absent (not a false login failure)" 0 \
  || check "subscription check DEGRADES to skipped when az is absent (not a false login failure)" 1

# =============================================================================
# CASE 9 — jq absent. CASE 7 proves the report still RENDERS without jq; this
# proves jq's own absence is actually REPORTED, which is a different claim.
# =============================================================================
make_stubs "$WORK/bin9" terraform ok no yes
run_preflight "$WORK/bin9"
check "jq absent => non-zero exit" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
grep -qE 'jq[[:space:]]+missing' <<< "$OUT" \
  && check "jq's absence is reported as missing, not silently tolerated" 0 \
  || check "jq's absence is reported as missing, not silently tolerated" 1
grep -q 'jqlang.github.io' <<< "$OUT" && check "jq absent gives install guidance" 0 || check "jq absent gives install guidance" 1

# =============================================================================
# CASE 10 — subscription check degrades to `skipped` when yq is absent, rather
# than guessing. Distinct from CASE 3, which only asserts yq's own row.
# =============================================================================
make_stubs "$WORK/bin10" terraform ok yes no
run_preflight "$WORK/bin10"
grep -qE 'subscription[[:space:]]+skipped' <<< "$OUT" \
  && check "subscription DEGRADES to skipped when config.subscriptionId is unreadable" 0 \
  || check "subscription DEGRADES to skipped when config.subscriptionId is unreadable" 1
# BOUND ONCE, READ TWICE (R-65). CASE 13 below requires preflight to EMIT this
# very line when the id IS known, so a typo here reddens there instead of
# quietly turning this disappearance assertion into decoration.
#
# THE ANCHOR NARROWED THIS ASSERTION, AND SAYING SO IS THE POINT (R-65 round-1
# finding F9). Before the binding, CASE 10 asked whether the name appeared at
# all; `^export ` asks only whether a line STARTS that way, so an indented or
# otherwise-shaped emission of an empty id would now slip past the very check
# written to forbid it. The anchor is still right for CASE 13 -- what preflight
# must emit is a line that can be `eval`-ed -- so the fix is not to unanchor it
# but to assert the WIDER absence alongside it. Both must hold.
P_ARM_EXPORT='^export ARM_SUBSCRIPTION_ID='
P_ARM_ASSIGN='ARM_SUBSCRIPTION_ID='
grep -qE "$P_ARM_EXPORT" <<< "$OUT" \
  && check "ARM_SUBSCRIPTION_ID is OMITTED when the id is unknown (must not emit an empty export)" 1 \
  || check "ARM_SUBSCRIPTION_ID is OMITTED when the id is unknown (must not emit an empty export)" 0
grep -qF "$P_ARM_ASSIGN" <<< "$OUT" \
  && check "...and no ASSIGNMENT of it escapes under any indentation either" 1 \
  || check "...and no ASSIGNMENT of it escapes under any indentation either" 0

# =============================================================================
# CASE 11 — provider-init WARN, and the rule that a warn must NOT fail the run.
# This is a deliberate design decision (the remedy is `task init`, the very next
# pipeline step, so failing here would block the command that fixes it) and it
# was UNTESTED until the surface was enumerated by hand — `new_surface.py` reads
# HCL only and cannot see a shell script.
#
# Needs a project dir WITHOUT .terraform, and PROJECT_DIR is derived from the
# script's own location, so the script is copied into a throwaway tree.
# =============================================================================
PROJ="$WORK/proj"; mkdir -p "$PROJ/scripts"
cp "$PREFLIGHT" "$PROJ/scripts/preflight.sh"
make_stubs "$WORK/bin11" terraform ok yes yes
OUT="$(env -i PATH="$WORK/bin11" HOME="$WORK" /bin/bash "$PROJ/scripts/preflight.sh" "$CONFIG" 2>&1)"; RC=$?
grep -qE 'provider-init[[:space:]]+warn' <<< "$OUT" \
  && check "uninitialised providers report as warn" 0 \
  || check "uninitialised providers report as warn" 1
grep -q 'task init' <<< "$OUT" && check "provider-init warn tells the operator to run task init" 0 || check "provider-init warn tells the operator to run task init" 1
check "a warn does NOT fail the run (exit stays 0) — the remedy is the next pipeline step" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
grep -q '"ok": true' <<< "$OUT" \
  && check "a warn leaves the JSON verdict ok:true" 0 \
  || check "a warn leaves the JSON verdict ok:true" 1

# =============================================================================
# CASE 12 — provider-init with `.terraform.lock.hcl` PRESENT and `.terraform/`
# ABSENT. This is the state of every fresh clone, because the lock file is
# deliberately git-TRACKED (CLAUDE.md: "commit `.terraform.lock.hcl`"), and the
# first version of preflight accepted it as proof of init — so this check
# reported `ok` before `init` had ever run, on every clone. CASE 11 could not
# catch that: it uses a tree with NEITHER file, a state no clone is in.
# =============================================================================
PROJ2="$WORK/proj2"; mkdir -p "$PROJ2/scripts"
cp "$PREFLIGHT" "$PROJ2/scripts/preflight.sh"
: > "$PROJ2/.terraform.lock.hcl"
make_stubs "$WORK/bin12" terraform ok yes yes
OUT="$(env -i PATH="$WORK/bin12" HOME="$WORK" /bin/bash "$PROJ2/scripts/preflight.sh" "$CONFIG" 2>&1)"; RC=$?
grep -qE 'provider-init[[:space:]]+warn' <<< "$OUT" \
  && check "lock file WITHOUT .terraform/ still reports provider-init warn (a pin is not an init)" 0 \
  || check "lock file WITHOUT .terraform/ still reports provider-init warn (a pin is not an init)" 1

# =============================================================================
# CASE 13 — the documented ARM_SUBSCRIPTION_ID idiom must actually RUN.
# The first version printed the value unquoted, so on the shipped default config
# (`subscriptionId: "<your-subscription-id>"`) the documented
# `eval "$(... | grep '^export ARM_SUBSCRIPTION_ID=')"` died with
# "parse error near `>'" and left the variable UNSET — a documented command that
# cannot run. Unquoted values were also injectable. Asserted by EVALUATING it,
# not by grepping for the substring.
# =============================================================================
make_stubs "$WORK/bin13" terraform ok yes yes
run_preflight "$WORK/bin13"
# THE CONTROL FOR CASE 10's omission assertion: with the id KNOWN, the same
# bound pattern must match something. Asserted, not merely used -- `$(grep ...
# || true)` yields the empty string on no match and the eval below would then
# be checking that an empty line fails to set the variable.
grep -qE "$P_ARM_EXPORT" <<< "$OUT" \
  && check "the export line IS emitted when the id is known (the control for CASE 10)" 0 \
  || check "the export line IS emitted when the id is known (the control for CASE 10)" 1
# ...and the WIDER pattern CASE 10 now also forbids needs its own control, or
# that second assertion is decoration: nothing would require this spelling to
# be emitted anywhere, and a typo in it would pass forever. tests/negative_only.py
# reported exactly that the moment the assertion was added, which is the gate
# doing its job on the author of the gate.
grep -qF "$P_ARM_ASSIGN" <<< "$OUT" \
  && check "...and the assignment spelling CASE 10 forbids is one preflight really emits" 0 \
  || check "...and the assignment spelling CASE 10 forbids is one preflight really emits" 1
EXPORT_LINE="$(grep -E "$P_ARM_EXPORT" <<< "$OUT" || true)"
( eval "$EXPORT_LINE" >/dev/null 2>&1; [ "${ARM_SUBSCRIPTION_ID:-}" = "$SUB_ID" ] ) \
  && check "the documented eval idiom RUNS and sets ARM_SUBSCRIPTION_ID to the configured id" 0 \
  || check "the documented eval idiom RUNS and sets ARM_SUBSCRIPTION_ID to the configured id" 1

# a hostile id must survive the same idiom without executing
HOSTILE="$WORK/hostile.yaml"
printf 'config:\n  subscriptionId: %s\n' "'aaa; touch $WORK/PWNED'" > "$HOSTILE"
printf '#!/bin/bash\necho "aaa; touch %s/PWNED"\n' "$WORK" > "$WORK/bin13/yq"; chmod +x "$WORK/bin13/yq"
OUT="$(env -i PATH="$WORK/bin13" HOME="$WORK" /bin/bash "$PREFLIGHT" "$HOSTILE" 2>&1)"
HOSTILE_LINE="$(grep  '^export ARM_SUBSCRIPTION_ID=' <<< "$OUT" || true)"
( eval "$HOSTILE_LINE" >/dev/null 2>&1 || true )
[ ! -f "$WORK/PWNED" ] \
  && check "a shell-metacharacter subscriptionId does NOT execute under the documented eval (%q quoting)" 0 \
  || check "a shell-metacharacter subscriptionId does NOT execute under the documented eval (%q quoting)" 1

# =============================================================================
# CASE 14 — the placeholder that ships in inputs/*.yaml must be REPORTED, and
# must not produce an export line at all.
# =============================================================================
PLACE="$WORK/placeholder.yaml"
printf 'config:\n  subscriptionId: "<your-subscription-id>"\n' > "$PLACE"
make_stubs "$WORK/bin14" terraform ok yes yes
printf '#!/bin/bash\necho "<your-subscription-id>"\n' > "$WORK/bin14/yq"; chmod +x "$WORK/bin14/yq"
OUT="$(env -i PATH="$WORK/bin14" HOME="$WORK" /bin/bash "$PREFLIGHT" "$PLACE" 2>&1)"; RC=$?
check "the shipped placeholder subscriptionId fails the run" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
grep -qE 'subscription-id[[:space:]]+failed' <<< "$OUT" \
  && check "the placeholder gets its own reported check row" 0 \
  || check "the placeholder gets its own reported check row" 1
grep -q '^export ARM_SUBSCRIPTION_ID=' <<< "$OUT" \
  && check "no export line is emitted for the placeholder" 1 \
  || check "no export line is emitted for the placeholder" 0

# =============================================================================
# CASE 15 — the input FILE is absent, with yq installed. The first version
# reported `subscription skipped` with verdict ok:true, exit 0, and guidance
# telling the operator to "install yq" while yq was on PATH — so U4's
# "subscription set" verification was silently bypassed by a typo in the path.
# =============================================================================
make_stubs "$WORK/bin15" terraform ok yes yes
OUT="$(env -i PATH="$WORK/bin15" HOME="$WORK" /bin/bash "$PREFLIGHT" "$WORK/does-not-exist.yaml" 2>&1)"; RC=$?
check "a nonexistent input file FAILS the run rather than passing green" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
grep -qE '^input[[:space:]]+(missing|failed)' <<< "$OUT" \
  && check "a nonexistent input file gets its own reported check row" 0 \
  || check "a nonexistent input file gets its own reported check row" 1
# POSITIVE and row-anchored. The first version asserted the ABSENCE of the wrong
# guidance, which review pointed out is satisfied by deleting the guidance
# mechanism altogether — the same vacuity class as the two greps fixed above.
grep -qE '^subscription[[:space:]]+skipped.*does not exist.*-> pass the right input path' <<< "$OUT" \
  && check "subscription DETAIL and GUIDANCE both name the missing file, not yq" 0 \
  || check "subscription DETAIL and GUIDANCE both name the missing file, not yq" 1

# The table must actually RENDER guidance for a `skipped` row — dropping
# `skipped` from the table's guidance arm was otherwise invisible.
grep -qE '^subscription[[:space:]]+skipped.*->' <<< "$OUT" \
  && check "a skipped row shows its guidance in the table (not only in the JSON)" 0 \
  || check "a skipped row shows its guidance in the table (not only in the JSON)" 1

# =============================================================================
# CASE 16 — a MULTI-LINE value must not break the JSON. `yq 4` legitimately
# emits multiple lines for a sequence (`subscriptionId: [a, b]`), a block
# scalar, or a multi-doc file, and a raw newline inside a JSON string is invalid
# ("control characters from U+0000 through U+001F must be escaped"). Added
# because a mutation removing the newline escaping left the suite fully green —
# i.e. this was an uncovered branch of my own fix, not an equivalent mutant.
# =============================================================================
make_stubs "$WORK/bin16" terraform ok yes yes
printf '#!/bin/bash\nprintf "a\\nb\\n"\n' > "$WORK/bin16/yq"; chmod +x "$WORK/bin16/yq"
OUT="$(env -i PATH="$WORK/bin16" HOME="$WORK" /bin/bash "$PREFLIGHT" "$CONFIG" 2>&1)"
printf '%s\n' "$(json_of "$OUT")" | jq -e . >/dev/null 2>&1 \
  && check "a multi-line config value still yields VALID JSON (control chars escaped)" 0 \
  || check "a multi-line config value still yields VALID JSON (control chars escaped)" 1

# =============================================================================
# CASE 17 — logged in, but NO DEFAULT SUBSCRIPTION set. U4 names "logged in" and
# "subscription set" as separate conditions and they need separate remedies:
# `az login` is the wrong advice for a principal that is already logged in.
# Added for the same reason as CASE 16 — reconflating the two branches left the
# suite green, so the distinction was unproven.
# =============================================================================
make_stubs "$WORK/bin17" terraform ok yes yes
cat > "$WORK/bin17/az" <<'AZ'
#!/bin/bash
# `account show` yields nothing (no default subscription), while `account list`
# proves the principal IS logged in.
if [ "${2:-}" = "show" ]; then exit 1; fi
if [ "${2:-}" = "list" ]; then echo "11111111-2222-3333-4444-555555555555"; exit 0; fi
exit 0
AZ
chmod +x "$WORK/bin17/az"
OUT="$(env -i PATH="$WORK/bin17" HOME="$WORK" /bin/bash "$PREFLIGHT" "$CONFIG" 2>&1)"; RC=$?
check "logged in without a default subscription => non-zero exit" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
grep -qE 'subscription[[:space:]]+failed.*no default subscription' <<< "$OUT" \
  && check "reports 'no default subscription', not a bogus 'not logged in'" 0 \
  || check "reports 'no default subscription', not a bogus 'not logged in'" 1
grep -qE 'subscription[[:space:]]+failed.*az account set' <<< "$OUT" \
  && check "gives 'az account set' as the remedy, not 'az login'" 0 \
  || check "gives 'az account set' as the remedy, not 'az login'" 1

# =============================================================================
# CASE 18 — every arm of the "cannot read config.subscriptionId" guidance, each
# asserted POSITIVELY and anchored to its row. Review measured that all four
# arms were unasserted: garbling any of them left the suite fully green.
# =============================================================================
# (a) malformed YAML — must FAIL, not skip green, and must blame the YAML
make_stubs "$WORK/bin18" terraform ok yes yes
ln -sf "$(command -v yq)" "$WORK/bin18/yq"          # the REAL yq, to get real parse behaviour
BAD_YAML="$WORK/malformed.yaml"; printf 'config:\n  subscriptionId: "unclosed\n   bad: [\n' > "$BAD_YAML"
OUT="$(env -i PATH="$WORK/bin18" HOME="$WORK" /bin/bash "$PREFLIGHT" "$BAD_YAML" 2>&1)"; RC=$?
check "malformed YAML FAILS the run (it used to pass green with exit 0)" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
grep -qE '^input[[:space:]]+failed.*not parseable' <<< "$OUT" \
  && check "malformed YAML is reported on the input row as unparseable" 0 \
  || check "malformed YAML is reported on the input row as unparseable" 1
grep -qE '^subscription[[:space:]]+skipped.*does not parse' <<< "$OUT" \
  && check "subscription guidance blames the YAML, not a missing key or missing yq" 0 \
  || check "subscription guidance blames the YAML, not a missing key or missing yq" 1
printf '%s\n' "$(json_of "$OUT")" | jq -e . >/dev/null 2>&1 \
  && check "malformed-YAML report is still VALID JSON" 0 || check "malformed-YAML report is still VALID JSON" 1

# (b) parses, but the REQUIRED key is absent — must FAIL (schema.cue types it string)
NOKEY="$WORK/nokey.yaml"; printf 'config:\n  location: eastus\n' > "$NOKEY"
OUT="$(env -i PATH="$WORK/bin18" HOME="$WORK" /bin/bash "$PREFLIGHT" "$NOKEY" 2>&1)"; RC=$?
check "an absent REQUIRED config.subscriptionId FAILS the run (it used to merely skip)" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
grep -qE '^subscription[[:space:]]+failed.*absent from' <<< "$OUT" \
  && check "absent subscriptionId is reported as failed on its own row" 0 \
  || check "absent subscriptionId is reported as failed on its own row" 1

# (c) yq missing — the guidance must point at yq and nothing else
make_stubs "$WORK/bin18c" terraform ok yes no
run_preflight "$WORK/bin18c"
# Asserts the GUIDANCE (after the "->"), not the DETAIL. The first version
# matched "without yq", which is in the detail column, so garbling the actual
# guidance string left the suite green.
grep -qE '^subscription[[:space:]]+skipped.*-> install yq' <<< "$OUT" \
  && check "subscription GUIDANCE points at yq when yq is what is missing" 0 \
  || check "subscription GUIDANCE points at yq when yq is what is missing" 1

# =============================================================================
# CASE 19 — the `\` and `"` escapes, which the escaper header names as its
# motivating case and which were untested (dropping either left the suite green).
# =============================================================================
make_stubs "$WORK/bin19" terraform ok yes yes
# NB `a\zb`, not `a\b`: `\b` is a LEGAL JSON escape (backspace), so a raw
# backslash there still parses and the fixture could not detect a dropped
# escape — measured, it left the suite green. `\z` is not a valid escape.
for val in 'a"b' 'a\zb'; do
  printf '#!/bin/bash\nprintf "%%s\\n" %s\n' "'$val'" > "$WORK/bin19/yq"; chmod +x "$WORK/bin19/yq"
  OUT="$(env -i PATH="$WORK/bin19" HOME="$WORK" /bin/bash "$PREFLIGHT" "$CONFIG" 2>&1)"
  printf '%s\n' "$(json_of "$OUT")" | jq -e . >/dev/null 2>&1 \
    && check "a config value containing [$val] still yields VALID JSON" 0 \
    || check "a config value containing [$val] still yields VALID JSON" 1
done

# (c) a residual C0 byte — reachable: the real yq rejects one inside the FILE,
# but a value can still carry one through to esc() (verified with a stub
# returning \f), and only the residual-C0 strip keeps the JSON parseable.
printf '#!/bin/bash\nprintf "a\\fb\\n"\n' > "$WORK/bin19/yq"; chmod +x "$WORK/bin19/yq"
OUT="$(env -i PATH="$WORK/bin19" HOME="$WORK" /bin/bash "$PREFLIGHT" "$CONFIG" 2>&1)"
printf '%s\n' "$(json_of "$OUT")" | jq -e . >/dev/null 2>&1 \
  && check "a residual C0 byte in a config value still yields VALID JSON" 0 \
  || check "a residual C0 byte in a config value still yields VALID JSON" 1

# =============================================================================
# CASE 20 — invoked by BASENAME from inside scripts/, i.e. with no path
# separator in $0. `%/*` strips nothing then, so the guard is what stops the
# script running `cd preflight.sh/..`, emptying PROJECT_DIR and reporting
# provider-init `warn` falsely and silently. Untested until review said so.
# =============================================================================
PROJ3="$WORK/proj3"; mkdir -p "$PROJ3/scripts" "$PROJ3/.terraform"
cp "$PREFLIGHT" "$PROJ3/scripts/preflight.sh"
make_stubs "$WORK/bin20" terraform ok yes yes
OUT="$(cd "$PROJ3/scripts" && env -i PATH="$WORK/bin20" HOME="$WORK" /bin/bash preflight.sh "$CONFIG" 2>&1)"; RC=$?
# PATTERN WITNESS (R-65). Nothing can make the tool EMIT this string -- it is
# the text the tool must never print -- so a disappearance assertion over it
# can only rot one way: a typo in its own pattern, after which it passes
# forever. The sample below is a literal of the forbidden text, and the SAME
# bound pattern must still match it. Bind once, read twice: mistype the
# pattern and this reddens.
P_CD_ERROR='cd:|Not a directory|cannot resolve the project directory'
SAMPLE_CD_ERROR='preflight.sh: line 12: cd: preflight.sh/..: Not a directory'
grep -qE "$P_CD_ERROR" <<< "$OUT" \
  && check "basename invocation does NOT emit a cd error" 1 \
  || check "basename invocation does NOT emit a cd error" 0
grep -qE "$P_CD_ERROR" "$SELF_DIR/scripts/preflight.sh" \
  && check "...and its 'cannot resolve' branch still matches what preflight.sh really prints" 0 \
  || check "...and its 'cannot resolve' branch still matches what preflight.sh really prints" 1
grep -qE "$P_CD_ERROR" <<< "$SAMPLE_CD_ERROR" \
  && check "...and that pattern still matches a real cd error, so the check can fail" 0 \
  || check "...and that pattern still matches a real cd error, so the check can fail" 1
grep -qE '^provider-init[[:space:]]+ok' <<< "$OUT" \
  && check "basename invocation still resolves PROJECT_DIR (finds .terraform/)" 0 \
  || check "basename invocation still resolves PROJECT_DIR (finds .terraform/)" 1

# =============================================================================
# CASE 21 — logged in, az account list SUCCEEDS but reports NO subscriptions.
# The zero-subscription discriminator: dropping the second condition of the
# login/no-default-subscription split left the suite green, so the branch that
# distinguishes them was only half-proven.
# =============================================================================
make_stubs "$WORK/bin21" terraform ok yes yes
cat > "$WORK/bin21/az" <<'AZ'
#!/bin/bash
# `show` fails AND `list` yields nothing => genuinely not logged in.
if [ "${2:-}" = "show" ]; then exit 1; fi
if [ "${2:-}" = "list" ]; then exit 0; fi
exit 0
AZ
chmod +x "$WORK/bin21/az"
OUT="$(env -i PATH="$WORK/bin21" HOME="$WORK" /bin/bash "$PREFLIGHT" "$CONFIG" 2>&1)"
grep -qE '^subscription[[:space:]]+failed.*not logged in' <<< "$OUT" \
  && check "az list returning NO subscriptions is reported as not-logged-in (az login)" 0 \
  || check "az list returning NO subscriptions is reported as not-logged-in (az login)" 1

# =============================================================================
# CASE 22 — the `preflight` TASK, which is the deliverable the Tracker row
# actually names. The suite otherwise only ever invoked the script directly, so
# Taskfile.yml's {{.INPUT}} plumbing was unverified by any gate.
# tests/test_backend.sh sets this precedent by driving `task init INPUT=...`.
# Runs against the REAL toolchain (this machine is not az-logged-in, so a
# non-zero exit is expected and is not what is being asserted).
# =============================================================================
if command -v task >/dev/null 2>&1; then
  TOUT="$(cd "$SELF_DIR" && task preflight 2>&1 || true)"
  grep -qE '^NAME[[:space:]]+STATUS' <<< "$TOUT" \
    && check "task preflight produces the report (default INPUT)" 0 \
    || check "task preflight produces the report (default INPUT)" 1
  grep -qE '^input[[:space:]]+ok.*inputs/input\.example\.yaml' <<< "$TOUT" \
    && check "task preflight defaults INPUT to inputs/input.example.yaml" 0 \
    || check "task preflight defaults INPUT to inputs/input.example.yaml" 1
  TOUT2="$(cd "$SELF_DIR" && task preflight INPUT=inputs/input.minimal.yaml 2>&1 || true)"
  grep -qE '^input[[:space:]]+ok.*inputs/input\.minimal\.yaml' <<< "$TOUT2" \
    && check "task preflight honours INPUT=<path>" 0 \
    || check "task preflight honours INPUT=<path>" 1
else
  echo "SKIP: task not on PATH — cannot exercise the Taskfile wiring"
fi

echo
echo "---------------------------------------------"
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
