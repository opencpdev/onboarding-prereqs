#!/usr/bin/env bash
# =============================================================================
# tests/test_o05_prompts.sh — O-05: per-item `y`/`n`/`a`/`q` prompts in
# `scripts/approve.sh`, and `--partial` via `-target`.
#
# ACCEPTANCE (Tracker O-05): "approve/reject/abort; CI fails on unguarded
# destroy". The CI destroy-guard and the elevated re-type confirmation (U8)
# already shipped in `scripts/up.sh` at M-07 and are covered by
# tests/test_m07_up.sh; this suite owns the per-item walk and `--partial`.
#
# THE MEASURED FACT THAT SHAPES `--partial` (2026-10-01, and the whole reason
# this is not a two-line change):
#   `terraform apply -target=X <saved-plan>` SILENTLY IGNORES -target.
#   Measured on Terraform v1.15.8 AND OpenTofu v1.12.5 with two resources and
#   -target naming ONE of them: "Apply complete! Resources: 2 added", both in
#   state, NO warning and NO error on either binary.
# So the obvious implementation of --partial -- hand the saved plan to apply
# with -target flags -- would apply EVERY item in the plan INCLUDING the ones
# the operator just REJECTED, while printing that only the approved ones were
# applied. That is strictly worse than having no --partial at all.
# Therefore --partial applies FROM CONFIGURATION (no plan file argument) and
# the saved plan is discarded. PRD R-9 ("uses `terraform apply -target`") and
# the U5 targeting caveat both describe that shape.
#
# THE ORACLE is the exit code, the rendered text, the targets file, and the
# argument log -- a walk that approves without being told to is the defect
# this exists to catch, and only the log can see what was finally applied.
#
# CASES: 1-23
#
# COUNTS, DERIVED -- re-derive, do not trust:
#   grep -oE '^# CASE [0-9]+' tests/test_o05_prompts.sh | sort -u | wc -l
#   bash tests/test_o05_prompts.sh | grep -cE '^(PASS|FAIL)'
# =============================================================================
set -uo pipefail

PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "PASS: $1"; }
bad()  { FAIL=$((FAIL+1)); echo "FAIL: $1"; }
check(){ if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got [$2], want [$3])"; fi; }
has()  { case "$2" in *"$1"*) ok "$3";; *) bad "$3 (missing [$1] in: $(printf '%s' "$2" | tr '\n' '|' | cut -c1-220))";; esac; }
hasnt(){ case "$2" in *"$1"*) bad "$3 (found [$1])";; *) ok "$3";; esac; }

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/o05prompts.XXXXXX")" || { echo "cannot mktemp"; exit 1; }
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/bin" "$WORK/cwd"
export CALL_LOG="$WORK/calls.log"; : > "$CALL_LOG"

cat > "$WORK/bin/terraform" <<'STUB'
#!/usr/bin/env bash
echo "$*" >> "${CALL_LOG:-/dev/null}"
case "$1 ${2:-}" in
  "show -json") printf '%s\n' "$PLAN_JSON" ;;
  *) echo "UNEXPECTED: $*" >> "${CALL_LOG:-/dev/null}"
     echo "stub: unexpected subcommand: $*" >&2; exit 97 ;;
esac
STUB
chmod +x "$WORK/bin/terraform"
export PATH="$WORK/bin:$PATH"

FV='"format_version":"1.2"'
mkplan() { printf '{%s,"resource_changes":[%s]}' "$FV" "$1"; }
rc() { printf '{"address":"%s","change":{"actions":%s,"before":%s,"after":%s}}' "$2" "$1" "$3" "$4"; }

TARGETS="$WORK/cwd/tfplan.targets"
# A REAL PTY. approve.sh refuses when stdin is not a terminal (U7), so every
# case that expects the walk to RUN must drive it through `script -qec`.
# Answers are fed one per line.
run_walk() { # answers(\n-separated), plan-json, [extra args] -> stdout, rc=N
  : > "$CALL_LOG"; rm -f "$TARGETS"
  local out rc ans="$1" pj="$2"; shift 2
  out="$( cd "$WORK/cwd" && printf '%b' "$ans" \
          | PLAN_JSON="$pj" script -qec "bash '$ROOT/scripts/approve.sh' $* tfplan" /dev/null 2>&1 )"
  rc=$?
  printf '%s\nrc=%s\n' "$(printf '%s' "$out" | tr -d '\r')" "$rc"
}
touch "$WORK/cwd/tfplan"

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
P_R67_PLAN=' plan'
SAMPLE_R67_PLAN='< plan>'
P_R67_REFUSED='REFUSED'
SAMPLE_R67_REFUSED='<REFUSED>'
P_R67_APPLY='apply'
SAMPLE_R67_APPLY='<apply>'
case "$SAMPLE_R67_PLAN" in *"$P_R67_PLAN"*) ok "WITNESS: P_R67_PLAN still matches the string it forbids (SAMPLE_R67_PLAN)";; *) bad "WITNESS: P_R67_PLAN still matches the string it forbids (SAMPLE_R67_PLAN)";; esac
case "$SAMPLE_R67_REFUSED" in *"$P_R67_REFUSED"*) ok "WITNESS: P_R67_REFUSED still matches the string it forbids (SAMPLE_R67_REFUSED)";; *) bad "WITNESS: P_R67_REFUSED still matches the string it forbids (SAMPLE_R67_REFUSED)";; esac
case "$SAMPLE_R67_APPLY" in *"$P_R67_APPLY"*) ok "WITNESS: P_R67_APPLY still matches the string it forbids (SAMPLE_R67_APPLY)";; *) bad "WITNESS: P_R67_APPLY still matches the string it forbids (SAMPLE_R67_APPLY)";; esac


P_ONE="$(mkplan "$(rc '["create"]' 'module.network.azurerm_virtual_network.vnet' 'null' '{"name":"v"}')")"
P_TWO="$(mkplan "$(rc '["create"]' 'a.first' 'null' '{"k":1}'),$(rc '["update"]' 'b.second' '{"k":1}' '{"k":2}')")"
P_THREE="$(mkplan "$(rc '["create"]' 'a.one' 'null' '{"k":1}'),$(rc '["update"]' 'b.two' '{"k":1}' '{"k":2}'),$(rc '["create"]' 'c.three' 'null' '{"k":1}')")"

# ---------------------------------------------------------------------------
# CASE 1 — `y` on the only item approves the plan
OUT="$(run_walk 'y\n' "$P_ONE")"
has "rc=0" "$OUT" "CASE 1: a single 'y' approves"
has "module.network.azurerm_virtual_network.vnet" "$OUT" "CASE 1b: and the item was shown before being asked about"

# CASE 2 — the prompt offers all four answers, so the operator knows they exist
has "y/n/a/q" "$OUT" "CASE 2: the prompt names y/n/a/q"

# CASE 3 — `n` with no --partial ABORTS the whole apply (PRD U6: a saved plan
#          is atomic, so the default on rejection is abort, not partial)
OUT="$(run_walk 'n\n' "$P_ONE")"
hasnt "rc=0" "$OUT" "CASE 3: 'n' without --partial aborts (non-zero)"
has "atomic" "$OUT" "CASE 3b: and it says WHY the whole apply aborts"
[ -f "$TARGETS" ] && bad "CASE 3c: no targets file is written without --partial" \
  || ok "CASE 3c: no targets file is written without --partial"

# CASE 4 — `q` quits immediately, even with items left unanswered
OUT="$(run_walk 'q\n' "$P_THREE")"
hasnt "rc=0" "$OUT" "CASE 4: 'q' aborts"
# NOT "c.three is absent from the output": the overview table lists EVERY item
# before the walk starts, and that is an O-04 invariant (the operator sees what
# they are being asked about). What `q` must stop is the PROMPTING.
check "CASE 4b: and it stops the walk -- one prompt, not three" \
  "$(printf '%s\n' "$OUT" | grep -c 'y/n/a/q')" "1"

# CASE 5 — `a` approves this item AND every remaining one
OUT="$(run_walk 'a\n' "$P_THREE")"
has "rc=0" "$OUT" "CASE 5: 'a' approves all remaining items"
check "CASE 5b: and it asked exactly once (a prompt per item would ask 3 times)" \
  "$(printf '%s\n' "$OUT" | grep -c 'y/n/a/q')" "1"

# CASE 6 — every item is walked when answered one at a time
OUT="$(run_walk 'y\ny\ny\n' "$P_THREE")"
has "rc=0" "$OUT" "CASE 6: three 'y' answers approve a three-item plan"
check "CASE 6b: and it prompted once per item" \
  "$(printf '%s\n' "$OUT" | grep -c 'y/n/a/q')" "3"

# CASE 7 — AN UNRECOGNISED ANSWER IS NOT APPROVAL. It re-asks. This is the
# fail-open shape this repo keeps finding: anything that is not an explicit
# refusal quietly counting as consent.
OUT="$(run_walk 'maybe\ny\n' "$P_ONE")"
has "rc=0" "$OUT" "CASE 7: an unrecognised answer re-asks, then 'y' approves"
check "CASE 7b: and it asked TWICE (once rejected, once answered)" \
  "$(printf '%s\n' "$OUT" | grep -c 'y/n/a/q')" "2"

# CASE 8 — EOF mid-walk FAILS CLOSED. Running out of answers is not consent.
OUT="$(run_walk 'y\n' "$P_THREE")"
hasnt "rc=0" "$OUT" "CASE 8: EOF before the walk ends fails closed"
has "nobody" "$OUT" "CASE 8b: and it says there was nobody left to ask"

# CASE 9 — an empty answer (bare ENTER) is NOT approval
OUT="$(run_walk '\nq\n' "$P_ONE")"
hasnt "rc=0" "$OUT" "CASE 9: a bare ENTER is not approval"

# ---------------------------------------------------------------------------
# CASE 10 — --partial with a rejection writes ONLY the approved addresses
OUT="$(run_walk 'y\nn\n' "$P_TWO" --partial)"
has "rc=0" "$OUT" "CASE 10: --partial with one rejection proceeds"
[ -f "$TARGETS" ] && ok "CASE 10b: and it writes a targets file" || bad "CASE 10b: and it writes a targets file" "absent"
check "CASE 10c: holding exactly the approved address" "$(cat "$TARGETS" 2>/dev/null)" "a.first"

# CASE 11 — the R-9 targeting caveat is LOGGED, not silent
has "-target" "$OUT" "CASE 11: --partial names the targeting mechanism"
has "R-9" "$OUT" "CASE 11b: and cites R-9, so the exceptional path is auditable"

# CASE 12 — --partial with EVERYTHING rejected aborts; an empty target list is
#           not 'apply nothing', it is a mistake waiting to apply everything
OUT="$(run_walk 'n\nn\n' "$P_TWO" --partial)"
hasnt "rc=0" "$OUT" "CASE 12: --partial with nothing approved aborts"
[ -s "$TARGETS" ] && bad "CASE 12b: and writes no non-empty targets file" || ok "CASE 12b: and writes no non-empty targets file"

# CASE 13 — all approved WITHOUT --partial writes NO targets file, so up.sh
#           applies the saved plan ATOMICALLY (PRD R-9's default)
OUT="$(run_walk 'y\ny\n' "$P_TWO")"
has "rc=0" "$OUT" "CASE 13: all approved, no --partial, proceeds"
[ -f "$TARGETS" ] && bad "CASE 13b: and writes NO targets file (atomic apply)" || ok "CASE 13b: and writes NO targets file (atomic apply)"

# CASE 14 — all approved WITH --partial also stays atomic: nothing was
#           rejected, so there is nothing to target and the saved plan is the
#           safer instrument.
OUT="$(run_walk 'y\ny\n' "$P_TWO" --partial)"
has "rc=0" "$OUT" "CASE 14: --partial with nothing rejected proceeds"
[ -f "$TARGETS" ] && bad "CASE 14b: and still writes no targets file -- an atomic apply beats targeting" \
  || ok "CASE 14b: and still writes no targets file -- an atomic apply beats targeting"

# CASE 15 — A STALE TARGETS FILE FROM AN EARLIER RUN MUST NOT LEAK. If run N
# wrote targets and run N+1 approves everything, a leftover file would make
# up.sh do a targeted apply of the PREVIOUS run's selection.
# R-69 PATTERN WITNESS. The assertion below is an absence test, so nothing in
# it requires approve.sh to emit anything -- a typo in the plant or in the
# pattern leaves it passing whatever approve.sh does. The marker is therefore
# bound once and the pattern proven, at run time, still to match the line this
# case plants.
#
# IT IS A WITNESS AND NOT A POSITIVE, and the first version of this got that
# wrong (round-1 review of R-69, finding 8): it grepped "$TARGETS", a file
# this case had just written from the same variable, so nothing approve.sh
# does could redden it -- apparatus-grade cover recorded as positive-grade,
# which is the very shape this row closes as finding (b) in
# tests/test_n09_guide.sh. Subjecting the grep to the SAMPLE_ literal instead
# makes negative_only.py count it in the witness route, where it belongs.
P_O05_GHOST='ghost'
SAMPLE_O05_GHOST='ghost.address'
printf '%s\n' "$SAMPLE_O05_GHOST" > "$TARGETS"
grep -q "$P_O05_GHOST" <<< "$SAMPLE_O05_GHOST" \
  && ok "WITNESS: the stale-marker pattern still matches the line CASE 15 plants" \
  || bad "WITNESS: the stale-marker pattern still matches the line CASE 15 plants"
OUT="$( cd "$WORK/cwd" && printf 'y\ny\n' | PLAN_JSON="$P_TWO" script -qec "bash '$ROOT/scripts/approve.sh' tfplan" /dev/null 2>&1; echo "rc=$?" )"
if [ -f "$TARGETS" ] && grep -q "$P_O05_GHOST" "$TARGETS" 2>/dev/null; then
  bad "CASE 15: a stale targets file from a previous run is removed"
else
  ok "CASE 15: a stale targets file from a previous run is removed"
fi

# CASE 16 — THE WALK NEVER SHELLS OUT TO plan OR apply. It reviews; up.sh applies.
run_walk 'a\n' "$P_THREE" >/dev/null
case "$(cat "$CALL_LOG")" in
  *"$P_R67_APPLY"*|*"$P_R67_PLAN"*) bad "CASE 16: the walk must not invoke plan or apply";;
  *) ok "CASE 16: the walk invokes neither plan nor apply";;
esac

# CASE 17 — THE TTY GATE SURVIVES O-05 (U7). A piped 'y' is still not approval;
# O-04 closed this twice and a rewrite of the prompt block is exactly where it
# would reopen.
OUT="$( cd "$WORK/cwd" && printf 'y\ny\ny\n' | PLAN_JSON="$P_THREE" bash "$ROOT/scripts/approve.sh" tfplan 2>&1; echo "rc=$?" )"
hasnt "rc=0" "$OUT" "CASE 17: a piped 'y' is still refused (U7 preserved)"
has "not a terminal" "$OUT" "CASE 17b: and it still says why"

# CASE 18 — --partial is REFUSED over a pipe too, so the exceptional path
#           cannot become the unattended one.
OUT="$( cd "$WORK/cwd" && printf 'y\nn\n' | PLAN_JSON="$P_TWO" bash "$ROOT/scripts/approve.sh" --partial tfplan 2>&1; echo "rc=$?" )"
hasnt "rc=0" "$OUT" "CASE 18: --partial over a pipe is refused"

# CASE 19 — --partial MAY TARGET A DESTROY, AND SAYS SO (R-58, amended).
# O-05 REFUSED this, and the reason was true when written: U8's elevated
# re-type ran in up.sh against THE SAVED PLAN, --partial discarded that plan
# and applied -target from CONFIGURATION, so a destroy on that path met
# nothing but terraform's generic "Enter a value:" -- the reflex keystroke
# U8's address re-type exists to defeat.
# R-46 ENDED THAT. --partial plans to a FILE, `destroy_gate` runs on THAT
# file, and that file is applied (CASE 38 in tests/test_m07_up.sh drives a
# destroy that exists ONLY in the re-plan and proves it is gated). The
# refusal was kept one row longer as defence in depth and then LIFTED by
# operator ruling, which is this row.
# THESE CASES ARE AMENDED, NOT DELETED, and that is the point of them. They
# pinned the refusal; they now pin the NOTICE and the exit status, so the
# lift is a decision the suite records rather than a behaviour that quietly
# stopped happening. A deleted case would have left nothing to notice if the
# refusal came back, or if the notice went silent.
# THE FIXTURE NEEDS THREE ITEMS AND A SKIP. With everything approved,
# --partial degrades to the ATOMIC saved-plan apply (nothing to target), so
# only an approved destroy PLUS a skip actually builds a targeted apply --
# which is the shape this case has to exercise.
P_DESTROY="$(mkplan "$(rc '["create"]' 'a.safe' 'null' '{"k":1}'),$(rc '["delete"]' 'b.gone' '{"k":1}' 'null'),$(rc '["create"]' 'c.third' 'null' '{"k":1}')")"
OUT="$(run_walk 'y\ny\nn\n' "$P_DESTROY" --partial)"
has "rc=0" "$OUT" "CASE 19: approving a DELETE under --partial is ALLOWED"
has "U8" "$OUT" "CASE 19b: and it still cites U8, now as a notice not a refusal"
has "NOT refused" "$OUT" "CASE 19c: and it says in words that it is not refusing"
has "b.gone" "$OUT" "CASE 19d: and it NAMES the destructive address it let through"
hasnt "$P_R67_REFUSED" "$OUT" "CASE 19e: and the old refusal wording is gone"
check "CASE 19f: and the destroy IS in the targeted set" \
  "$(tr '\n' ' ' < "$TARGETS" 2>/dev/null)" "a.safe b.gone "

# CASE 20 — a REPLACE is a destroy (`scripts/up.sh`'s "A REPLACE IS A DESTROY"
# header note records this), so it takes the same path: allowed, and named.
P_REPL2="$(mkplan "$(rc '["create"]' 'a.safe' 'null' '{"k":1}'),$(rc '["delete","create"]' 'b.rebuilt' '{"k":1}' '{"k":2}'),$(rc '["create"]' 'c.third' 'null' '{"k":1}')")"
OUT="$(run_walk 'y\ny\nn\n' "$P_REPL2" --partial)"
has "rc=0" "$OUT" "CASE 20: approving a REPLACE under --partial is ALLOWED"
has "b.rebuilt" "$OUT" "CASE 20b: and the replace is named in the notice too"

# CASE 21 — SKIPPING the destroy is fine: the targeted set is then destroy-free,
# so the reason to refuse does not apply. This is the case that stops the guard
# being a blanket ban on --partial for any plan that happens to destroy.
OUT="$(run_walk 'y\nn\ny\n' "$P_DESTROY" --partial)"
has "rc=0" "$OUT" "CASE 21: skipping the DELETE lets --partial proceed"
check "CASE 21b: and only the non-destructive addresses are targeted" \
  "$(tr '\n' ' ' < "$TARGETS" 2>/dev/null)" "a.safe c.third "

# CASE 22 — WITHOUT --partial a destroy is NOT refused here: U8 in up.sh gates
# it against the saved plan, which is the path that still works. The guard must
# be scoped to --partial or it would break the normal atomic apply.
OUT="$(run_walk 'y\ny\ny\n' "$P_DESTROY")"
has "rc=0" "$OUT" "CASE 22: approving a DELETE WITHOUT --partial is allowed (U8 gates it in up.sh)"

# CASE 22c — approving EVERYTHING under --partial degrades to the atomic
# apply, and that is SAFE: nothing is skipped, so no targeted apply is built
# and U8 in up.sh gates the destroy against the saved plan. Pinned so the
# round-1 F6 guard cannot later be widened into a blanket ban.
OUT="$(run_walk 'y\ny\ny\n' "$P_DESTROY" --partial)"
has "rc=0" "$OUT" "CASE 22c: approving ALL under --partial is allowed (degrades to atomic)"
[ -f "$TARGETS" ] && bad "CASE 22d: and builds no targeted apply" || ok "CASE 22d: and builds no targeted apply"

# CASE 23 — AN ADDRESS WITH A SPACE SURVIVES THE TARGETS FILE (round-1 F9).
# `module.access.azurerm_role_assignment.this["my key"]` is legal, and every
# other fixture here uses a bare identifier -- so a regression to building the
# target list by string concatenation would not be caught.
P_SPACED="$(mkplan "$(rc '["create"]' 'module.access.azurerm_role_assignment.this[\"my key\"]' 'null' '{"k":1}'),$(rc '["create"]' 'z.other' 'null' '{"k":1}')")"
OUT="$(run_walk 'y\nn\n' "$P_SPACED" --partial)"
has "rc=0" "$OUT" "CASE 23: a quoted/spaced address is approvable under --partial"
check "CASE 23b: and reaches the targets file intact, on ONE line" \
  "$(cat "$TARGETS" 2>/dev/null)" 'module.access.azurerm_role_assignment.this["my key"]'

echo "test_o05_prompts: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
