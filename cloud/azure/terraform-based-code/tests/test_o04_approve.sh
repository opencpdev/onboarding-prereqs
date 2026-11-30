#!/usr/bin/env bash
# =============================================================================
# tests/test_o04_approve.sh — O-04: `scripts/approve.sh` renders per-item rows
# from the plan JSON.
#
# THE ROW'S ACCEPTANCE IS "rows rendered; JSON-driven (resource-agnostic)", and
# the scope boundary matters because the neighbouring rows own the rest:
#   O-04 (here) — render one row per `resource_changes[]` entry: action,
#                 address, key diffs. Data-driven, so a resource type nobody
#                 anticipated still renders (PRD U6/DL-17: "new resource types
#                 need no wrapper change").
#   O-05        — the `y`/`n`/`a`/`q` per-item prompts, the elevated destroy
#                 confirm (U8), the CI destroy-guard, and `--partial` via
#                 `-target`. NOT tested here.
#   O-06        — `humanInteraction` routing inside `up`. NOT tested here.
#
# WHY THIS SCRIPT STILL ASKS SOMETHING, even though prompting is O-05's row.
# `scripts/up.sh` delegates the moment this FILE EXISTS and treats exit 0 as
# "approved". A pure renderer would therefore DELETE U1's whole-plan gate the
# day it landed: `task up` would print rows and apply without asking anybody.
# Creating the file would make the repo LESS safe. So this keeps U1's coarse
# whole-plan confirmation and says plainly that per-item prompts arrive with
# O-05 — it does not pretend to be O-05, and it does not silently drop a gate.
#
# THE ORACLE IS THE RENDERED TEXT AND THE EXIT CODE, plus an argument log: a
# renderer that shells out to `plan` or `apply` would be a far worse defect than
# a wrong column, and only the log can see it.
#
# CASES: 1-43
#
# COUNTS, DERIVED — re-derive, do not trust:
#   grep -oE '^# CASE [0-9]+' tests/test_o04_approve.sh | sort -u | wc -l
#   bash tests/test_o04_approve.sh | grep -cE '^(PASS|FAIL)'
# =============================================================================
set -uo pipefail

PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "PASS: $1"; }
bad()  { FAIL=$((FAIL+1)); echo "FAIL: $1"; }
check(){ if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got [$2], want [$3])"; fi; }
has()  { case "$2" in *"$1"*) ok "$3";; *) bad "$3 (missing [$1] in: $(printf '%s' "$2" | tr '\n' '|' | cut -c1-200))";; esac; }
# A REGEX ORACLE. `has` is a substring test, which cannot pin a rendered TOKEN:
# "import" matches the fallback's "import+no-op" too, so CASE 19 passed without
# its branch existing (round-4 F7). Use this where the exact field matters.
hasre(){ if printf '%s' "$2" | grep -E "$1" >/dev/null; then ok "$3"; else bad "$3 (no match /$1/ in: $(printf '%s' "$2" | tr '\n' '|' | cut -c1-200))"; fi; }

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/o04approve.XXXXXX")" || { echo "cannot mktemp"; exit 1; }
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/bin" "$WORK/cwd"
export CALL_LOG="$WORK/calls.log"; : > "$CALL_LOG"

# A stub `terraform` whose `show -json` prints whatever $PLAN_JSON holds.
# ANY OTHER SUBCOMMAND IS A FAILURE, not a silent success — the round-3 lesson
# from retain.sh, where `*) exit 0` hid a live `terraform plan`.
cat > "$WORK/bin/terraform" <<'STUB'
#!/usr/bin/env bash
echo "$*" >> "${CALL_LOG:-/dev/null}"
case "$1 ${2:-}" in
  "show -json") printf '%s\n' "$PLAN_JSON" ;;
  *) echo "UNEXPECTED: $*" >> "${CALL_LOG:-/dev/null}"
     echo "stub: approve.sh invoked an unexpected subcommand: $*" >&2; exit 97 ;;
esac
STUB
chmod +x "$WORK/bin/terraform"
cp "$WORK/bin/terraform" "$WORK/terraform.good"
mkstub_restore() { cp "$WORK/terraform.good" "$WORK/bin/terraform"; chmod +x "$WORK/bin/terraform"; }
export PATH="$WORK/bin:$PATH"

FV='"format_version":"1.2"'
mkplan() { printf '{%s,"resource_changes":[%s]}' "$FV" "$1"; }
rc() { # action-json, address, before, after
  printf '{"address":"%s","change":{"actions":%s,"before":%s,"after":%s}}' "$2" "$1" "$3" "$4"
}

# A REAL PTY, not a pipe. `approve.sh` refuses when stdin is not a terminal
# (U7's routing — see its header), so any case expecting APPROVAL must drive it
# through `script -qec`, the technique tests/test_m07_up.sh uses for up.sh's own
# U1 prompt. Piping INTO `script` is what makes the child see a terminal —
# piping inside it does not, and that distinction is the whole point: a piped
# "yes" is deliberately NOT approval, which CASE 16 pins.
run_approve_tty() { # answer(s), plan-json -> stdout (CR-stripped), then rc=N
  # `%b`, not `%s`: O-05's walk asks once PER ITEM, so a multi-item case needs
  # several answers and passes them as 'y\nn'. With %s that arrives as the
  # literal four characters and the walk sees ONE unparseable answer.
  : > "$CALL_LOG"
  local out rc
  out="$( cd "$WORK/cwd" && printf '%b\n' "$1" \
          | PLAN_JSON="$2" script -qec "bash '$ROOT/scripts/approve.sh' tfplan" /dev/null 2>&1 )"
  rc=$?
  printf '%s\nrc=%s\n' "$(printf '%s' "$out" | tr -d '\r')" "$rc"
}

run_approve() { # stdin-answer, plan-json  -> stdout+stderr, then rc=N
  : > "$CALL_LOG"
  ( cd "$WORK/cwd" && printf '%s\n' "$1" | env PLAN_JSON="$2" bash "$ROOT/scripts/approve.sh" tfplan 2>&1 ); echo "rc=$?"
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
P_R67_UNEXPECTED='UNEXPECTED'
SAMPLE_R67_UNEXPECTED='<UNEXPECTED>'
P_R67_AZURERM_SUBNET_QUIET='azurerm_subnet.quiet'
SAMPLE_R67_AZURERM_SUBNET_QUIET='<azurerm_subnet.quiet>'
P_R67_NAME='name'
SAMPLE_R67_NAME='<name>'
P_R67_SKU_UNKNOWN='sku(unknown)'
SAMPLE_R67_SKU_UNKNOWN='<sku(unknown)>'
P_R67_TAGS_UNKNOWN='tags(unknown)'
SAMPLE_R67_TAGS_UNKNOWN='<tags(unknown)>'
P_R67_TIER='tier'
SAMPLE_R67_TIER='<tier>'
P_R67_TYPE_YES='type yes'
SAMPLE_R67_TYPE_YES='<type yes>'
case "$SAMPLE_R67_UNEXPECTED" in *"$P_R67_UNEXPECTED"*) ok "WITNESS: P_R67_UNEXPECTED still matches the string it forbids (SAMPLE_R67_UNEXPECTED)";; *) bad "WITNESS: P_R67_UNEXPECTED still matches the string it forbids (SAMPLE_R67_UNEXPECTED)";; esac
case "$SAMPLE_R67_AZURERM_SUBNET_QUIET" in *"$P_R67_AZURERM_SUBNET_QUIET"*) ok "WITNESS: P_R67_AZURERM_SUBNET_QUIET still matches the string it forbids (SAMPLE_R67_AZURERM_SUBNET_QUIET)";; *) bad "WITNESS: P_R67_AZURERM_SUBNET_QUIET still matches the string it forbids (SAMPLE_R67_AZURERM_SUBNET_QUIET)";; esac
case "$SAMPLE_R67_NAME" in *"$P_R67_NAME"*) ok "WITNESS: P_R67_NAME still matches the string it forbids (SAMPLE_R67_NAME)";; *) bad "WITNESS: P_R67_NAME still matches the string it forbids (SAMPLE_R67_NAME)";; esac
case "$SAMPLE_R67_SKU_UNKNOWN" in *"$P_R67_SKU_UNKNOWN"*) ok "WITNESS: P_R67_SKU_UNKNOWN still matches the string it forbids (SAMPLE_R67_SKU_UNKNOWN)";; *) bad "WITNESS: P_R67_SKU_UNKNOWN still matches the string it forbids (SAMPLE_R67_SKU_UNKNOWN)";; esac
case "$SAMPLE_R67_TAGS_UNKNOWN" in *"$P_R67_TAGS_UNKNOWN"*) ok "WITNESS: P_R67_TAGS_UNKNOWN still matches the string it forbids (SAMPLE_R67_TAGS_UNKNOWN)";; *) bad "WITNESS: P_R67_TAGS_UNKNOWN still matches the string it forbids (SAMPLE_R67_TAGS_UNKNOWN)";; esac
case "$SAMPLE_R67_TIER" in *"$P_R67_TIER"*) ok "WITNESS: P_R67_TIER still matches the string it forbids (SAMPLE_R67_TIER)";; *) bad "WITNESS: P_R67_TIER still matches the string it forbids (SAMPLE_R67_TIER)";; esac
case "$SAMPLE_R67_TYPE_YES" in *"$P_R67_TYPE_YES"*) ok "WITNESS: P_R67_TYPE_YES still matches the string it forbids (SAMPLE_R67_TYPE_YES)";; *) bad "WITNESS: P_R67_TYPE_YES still matches the string it forbids (SAMPLE_R67_TYPE_YES)";; esac


# ---------------------------------------------------------------------------
# CASE 1 — one row per resource change, carrying ACTION and ADDRESS
P_TWO="$(mkplan "$(rc '["create"]' 'module.network.azurerm_virtual_network.vnet' 'null' '{"name":"vnet"}'),$(rc '["update"]' 'module.aks.azurerm_kubernetes_cluster.this' '{"node_count":3}' '{"node_count":5}')")"
OUT="$(run_approve no "$P_TWO")"
has "create" "$OUT" "CASE 1: the create action is rendered"
has "module.network.azurerm_virtual_network.vnet" "$OUT" "CASE 1b: its address is rendered"
has "update" "$OUT" "CASE 1c: the update action is rendered"
has "module.aks.azurerm_kubernetes_cluster.this" "$OUT" "CASE 1d: its address is rendered"

# CASE 2 — a REPLACE is ["delete","create"] and must read as one replace row,
# not as two rows or as a bare delete. DL-6 makes this the common case.
P_REP="$(mkplan "$(rc '["delete","create"]' 'module.aks.azurerm_kubernetes_cluster.this' '{"a":1}' '{"a":2}')")"
OUT="$(run_approve no "$P_REP")"
has "replace" "$OUT" "CASE 2: [delete,create] renders as 'replace'"
check "CASE 2b: and as exactly ONE row" "$(printf '%s' "$OUT" | grep -c 'azurerm_kubernetes_cluster')" "1"

# CASE 3 — RESOURCE-AGNOSTIC. A type this repo never creates must still render.
P_ALIEN="$(mkplan "$(rc '["delete"]' 'module.zzz.some_provider_totally_unknown_thing.x' '{"k":1}' 'null')")"
OUT="$(run_approve no "$P_ALIEN")"
has "some_provider_totally_unknown_thing" "$OUT" "CASE 3: an unanticipated resource type still renders"
has "delete" "$OUT" "CASE 3b: with its action"

# CASE 4 — the DIFF column names the attributes that changed
P_DIFF="$(mkplan "$(rc '["update"]' 'module.aks.azurerm_kubernetes_cluster.this' '{"node_count":3,"tier":"free"}' '{"node_count":5,"tier":"free"}')")"
OUT="$(run_approve no "$P_DIFF")"
has "node_count" "$OUT" "CASE 4: the changed attribute is named in the diff"
case "$OUT" in *"$P_R67_TIER"*) bad "CASE 4b: an UNCHANGED attribute must not be listed as a diff";; *) ok "CASE 4b: an unchanged attribute is not listed";; esac

# CASE 5 — an EMPTY plan approves trivially and asks nothing
OUT="$(run_approve_tty "" "$(mkplan '')")"
has "rc=0" "$OUT" "CASE 5: an empty plan exits 0 AT A TERMINAL"
case "$OUT" in *"$P_R67_TYPE_YES"*) bad "CASE 5b: an empty plan must not prompt";; *) ok "CASE 5b: and does not prompt";; esac

# CASE 6 — THE GATE IS PRESERVED: an affirmative approves, anything else
# refuses. THE ANSWER VOCABULARY CHANGED AT O-05: this said `yes` because
# O-04 held U1's single whole-plan question as a placeholder. O-05 replaced it
# with the per-item y/n/a/q walk that PRD U6 specifies, so `a` (apply this and
# all remaining) is the one-keystroke equivalent. The INVARIANT under test is
# unchanged and is what matters: an affirmative at a TERMINAL exits 0.
OUT="$(run_approve_tty a "$P_TWO")"
has "rc=0" "$OUT" "CASE 6: an affirmative at a TERMINAL approves (exit 0)"
OUT="$(run_approve n "$P_TWO")"
case "$OUT" in *rc=0*) bad "CASE 6b: a non-yes answer must REFUSE";; *) ok "CASE 6b: a non-yes answer refuses (non-zero)";; esac

# CASE 7 — a missing plan file fails CLOSED, AND for that reason.
# IT MUST SUPPLY A VALID ANSWER. Written without one, this case passed even with
# the guard deleted (`if false`): the script simply fell through, found stdin
# unreadable, and aborted there instead. Both paths exit non-zero, so the case
# could not tell them apart and pinned nothing — the "passing for the wrong
# reason" defect this repo has now recorded several times. Feeding `yes` removes
# the other exit, so only the missing file can abort, and the message is
# asserted so a future rewording cannot silently re-open the hole.
OUT="$( ( cd "$WORK/cwd" && printf 'yes\n' | env PLAN_JSON="$P_TWO" bash "$ROOT/scripts/approve.sh" no-such-plan 2>&1 ); echo "rc=$?" )"
case "$OUT" in *rc=0*) bad "CASE 7: a missing plan file must not be approved";; *) ok "CASE 7: a missing plan file fails closed";; esac
has "no saved plan" "$OUT" "CASE 7b: and it aborts on the MISSING PLAN, not on some other path"

# CASE 8 — a document that is not a plan fails CLOSED.
# AT A PTY, NOT A PIPE (round-4 F2). This case used `run_approve`, so the tty
# gate refused first and the shape validator was never the reason for the
# non-zero exit: dropping `and has("format_version")` left the suite at 63/63
# while, at a real terminal, the SAME document went from rc=1 "that is not a
# plan document I can read" to rc=0 "the plan changes nothing" -- i.e. up.sh
# applies on a non-plan. This is round-2 F3 (CASE 6b dead because it piped)
# recurring in a sibling the fix did not sweep, which is why R-30 says to grep
# for the pattern rather than fix the one instance you were shown.
OUT="$(run_approve_tty yes '{"hello":"world"}')"
case "$OUT" in *rc=0*) bad "CASE 8: a non-plan document must not be approved";; *) ok "CASE 8: a non-plan document fails closed";; esac
has "not a plan document" "$OUT" "CASE 8b: and it aborts on the SHAPE guard, not on some other path"

# CASE 9 — junk on stdout from `show` fails CLOSED (also at a pty, same reason)
OUT="$(run_approve_tty yes 'not json at all')"
case "$OUT" in *rc=0*) bad "CASE 9: unparseable show output must not be approved";; *) ok "CASE 9: unparseable show output fails closed";; esac

# CASE 10 — it NEVER invokes plan or apply. A renderer that mutates is the worst
# possible defect here, and only the argument log can see it.
run_approve yes "$P_TWO" >/dev/null
case "$(cat "$CALL_LOG")" in
  *"$P_R67_UNEXPECTED"*) bad "CASE 10: approve.sh invoked an unexpected subcommand: $(grep UNEXPECTED "$CALL_LOG" | sed -n '1p')";;
  *) ok "CASE 10: only 'show -json' is invoked";;
esac
has "show -json" "$(cat "$CALL_LOG")" "CASE 10b: and it really did call the IaC binary"

# CASE 11 — STDIN CLOSED also fails closed. NOTE WHAT THIS DOES AND DOES NOT
# PIN (round-2 F8): `</dev/null` is not a terminal either, so the tty gate fires
# FIRST and the read-EOF branch below it is never reached. Round 1 renamed this
# case once and still got it wrong. It is kept because "closed stdin must not
# approve" is worth asserting, but it does NOT cover the read-failure path —
# that branch is unreachable while the tty gate precedes it, and is retained
# only as defence if the gate is ever moved. CASE 16 is the real
# not-a-terminal case.
OUT="$( ( cd "$WORK/cwd" && env PLAN_JSON="$P_TWO" bash "$ROOT/scripts/approve.sh" tfplan </dev/null 2>&1 ); echo "rc=$?" )"
case "$OUT" in *rc=0*) bad "CASE 11: with no answer available it must not approve";; *) ok "CASE 11: no answer available fails closed";; esac

# CASE 12 — rows are rendered BEFORE the question, or the operator is being
# asked to approve something they have not been shown.
# AT A PTY, AND MATCHING THE REAL PROMPT (round-1/O-05 F10). This used
# `run_approve` (a pipe) and grepped for `yes` -- but O-05 removed the last
# `type yes` prompt, so the only line containing "yes" became the TTY-GATE
# REFUSAL. The case was then asserting "rows precede the refusal message",
# which is not what its name says and is true for an uninteresting reason.
# A pty run and the actual prompt string restore the meaning.
OUT="$(run_approve_tty q "$P_TWO")"
ROW_LINE="$(printf '%s' "$OUT" | grep -n 'azurerm_virtual_network' | sed -n '1p' | cut -d: -f1)"
ASK_LINE="$(printf '%s' "$OUT" | grep -n 'y/n/a/q' | sed -n '1p' | cut -d: -f1)"
{ [ -n "$ROW_LINE" ] && [ -n "$ASK_LINE" ] && [ "$ROW_LINE" -lt "$ASK_LINE" ]; } \
  && ok "CASE 12: rows are shown before the approval question" \
  || bad "CASE 12: rows must precede the question (row=$ROW_LINE ask=$ASK_LINE)"

# CASE 13 — IT IS U6 NOW, SO IT SAYS SO. This asserted the string "O-05",
# because O-04 shipped a whole-plan placeholder and had to say the per-item
# prompts were somebody else's row. O-05 BUILT them, so that notice would now
# be false; asserting it would have mechanically blocked the feature from
# landing -- the same trap tests/test_n09_guide.sh fell into when it probed
# `approve.sh` as UNBUILT after it shipped (round-3 F2). The replacement
# asserts the thing that is now true: the walk offers the four U6 answers.
OUT="$(run_approve_tty q "$P_TWO")"
has "y/n/a/q" "$OUT" "CASE 13: the per-item walk offers U6's four answers"

# CASE 14 — a plan with NO resource_changes key at all (terraform omits it when
# empty) is still a valid plan, not a parse failure.
OUT="$(run_approve_tty "" "{$FV}")"
has "rc=0" "$OUT" "CASE 14: a plan omitting resource_changes is valid and exits 0"

# CASE 15 — a pure `no-op` entry is NOT a change and must not be offered for
# approval. terraform's own plan output omits them; an approval list padded with
# resources nobody is touching trains the operator to skim, which is the failure
# this whole gate exists to prevent.
P_NOOP="$(mkplan "$(rc '["no-op"]' 'module.network.azurerm_subnet.quiet' '{"k":1}' '{"k":1}'),$(rc '["create"]' 'module.network.azurerm_virtual_network.vnet' 'null' '{"name":"v"}')")"
OUT="$(run_approve no "$P_NOOP")"
case "$OUT" in *"$P_R67_AZURERM_SUBNET_QUIET"*) bad "CASE 15: a no-op must not be listed for approval";; *) ok "CASE 15: no-op entries are not offered for approval";; esac
has "azurerm_virtual_network.vnet" "$OUT" "CASE 15b: while the real change beside it still renders"

# CASE 16 — A PIPED "yes" IS NOT APPROVAL (review F3, the gate this item
# dropped and restored). up.sh delegates here BEFORE its own `[ ! -t 0 ]`
# check, so once this file exists that check is unreachable and this script
# owns it. Without the guard, `yes | task up` APPLIED unattended on a config
# where it had previously FAILED — measured both ways by review. U7 routes
# non-interactive runs through `humanInteraction: false`, which is auditable in
# the config; a pipe that happens to contain "yes" is not.
OUT="$(run_approve yes "$P_TWO")"
case "$OUT" in *rc=0*) bad "CASE 16: a PIPED yes must NOT approve (U7 routing)";; *) ok "CASE 16: a piped yes is refused — not a terminal";; esac
has "not a terminal" "$OUT" "CASE 16b: and it says why, citing the U7 route"

# CASE 17 — CREATE-BEFORE-DESTROY ordering. terraform emits `["create","delete"]`
# for `create_before_destroy`, and the script's comment claimed to handle it
# while NO test did (review F5): narrowing the check to `["delete","create"]`
# left the suite green. An operator scanning for "replace" would miss a rebuild.
P_CBD="$(mkplan "$(rc '["create","delete"]' 'module.aks.azurerm_kubernetes_cluster.this' '{"a":1}' '{"a":2}')")"
OUT="$(run_approve no "$P_CBD")"
has "replace" "$OUT" "CASE 17: [create,delete] also renders as 'replace'"

# CASE 18 — `show` EXITING NON-ZERO fails closed (review F5). CASE 9 only makes
# it print junk at rc=0, so deleting the SHOW_RC guard left the suite green
# while the script would approve a plan it never successfully read.
cat > "$WORK/bin/terraform" <<'STUB2'
#!/usr/bin/env bash
echo "$*" >> "${CALL_LOG:-/dev/null}"
case "$1 ${2:-}" in
  "show -json") printf '%s
' "$PLAN_JSON"; exit 1 ;;
  *) echo "UNEXPECTED: $*" >> "${CALL_LOG:-/dev/null}"; exit 97 ;;
esac
STUB2
OUT="$(run_approve_tty yes "$P_TWO")"
case "$OUT" in *rc=0*) bad "CASE 18: a failing 'show' must not be approved";; *) ok "CASE 18: a non-zero 'show' fails closed even with valid JSON";; esac
mkstub_restore

# CASE 19 — AN IMPORT IS A REAL CHANGE WEARING A no-op ACTION (review F1).
# Measured against a real `terraform plan -out`: importing emits
# `{"actions":["no-op"],"importing":{"id":...}}` while the CLI prints
# "1 to import". Dropping it made an import-only plan render EMPTY, so the
# script said "changes nothing" and exited 0 — up.sh would then apply it.
P_IMP="$(mkplan '{"address":"module.network.azurerm_subnet.adopted","change":{"actions":["no-op"],"before":null,"after":{"name":"s"},"importing":{"id":"/subscriptions/x/resourceGroups/y"}}}')"
OUT="$(run_approve no "$P_IMP")"
hasre '^ *import +module\.network\.azurerm_subnet\.adopted' "$OUT" "CASE 19: an importing no-op is rendered as EXACTLY 'import'"
has "azurerm_subnet.adopted" "$OUT" "CASE 19b: with its address"
case "$OUT" in *"changes nothing"*) bad "CASE 19c: an import-only plan must NOT read as 'changes nothing'";; *) ok "CASE 19c: and the plan is not reported as empty";; esac

# CASE 20 — A MOVE IS ALSO A REAL CHANGE WEARING no-op (review F1).
P_MOV="$(mkplan '{"address":"module.network.azurerm_subnet.new","previous_address":"module.network.azurerm_subnet.old","change":{"actions":["no-op"],"before":{"name":"s"},"after":{"name":"s"}}}')"
OUT="$(run_approve no "$P_MOV")"
has "move" "$OUT" "CASE 20: a moved no-op is rendered as 'move'"
case "$OUT" in *"changes nothing"*) bad "CASE 20b: a move-only plan must NOT read as 'changes nothing'";; *) ok "CASE 20b: and the plan is not reported as empty";; esac

# CASE 21 — A COMPUTED ATTRIBUTE MUST APPEAR IN THE DIFF (review F2). terraform
# OMITS not-yet-known values from `after` and lists them in `after_unknown`, so
# a key comparison alone renders `update <addr>  -` — an action naming nothing.
# That is the common shape here (AKS values derived from UAMI ids, FQDNs).
P_UNK="$(printf '{%s,"resource_changes":[{"address":"module.aks.azurerm_kubernetes_cluster.this","change":{"actions":["update"],"before":{"id":"i1"},"after":{"id":"i1"},"after_unknown":{"fqdn":true}}}]}' "$FV")"
OUT="$(run_approve no "$P_UNK")"
has "fqdn" "$OUT" "CASE 21: an unknown-after attribute is named in the diff"
has "unknown" "$OUT" "CASE 21b: and marked as not-yet-known rather than as a value change"

# CASE 22 — AN OUTPUT-ONLY PLAN IS NOT "NOTHING" (review F9). terraform applies
# output changes; telling the operator the plan "changes nothing" is false.
P_OUT="$(printf '{%s,"resource_changes":[],"output_changes":{"kube_fqdn":{"actions":["update"],"before":"a","after":"b"}}}' "$FV")"
OUT="$(run_approve_tty "" "$P_OUT")"
has "rc=0" "$OUT" "CASE 22: an output-only plan exits 0 AT A TERMINAL (nothing to approve per-item)"
has "kube_fqdn" "$OUT" "CASE 22b: but it NAMES the changing output"
case "$OUT" in *"changes nothing"*) bad "CASE 22c: and does not claim the plan changes nothing";; *) ok "CASE 22c: and does not claim the plan changes nothing";; esac

# CASE 23 — ROUND-2 F2: THE EARLY EXIT MUST NOT BYPASS THE TTY GATE. The first
# fix put `[ ! -t 0 ]` below the empty/output-only branch, so `yes | task up` on
# such a plan still approved with nobody asked — on the very path the
# output-only fix had just created. Measured by review against HEAD, where the
# same input FAILED. A gate that only guards the interesting branch is not a gate.
OUT="$(run_approve yes "$(mkplan '')")"
case "$OUT" in *rc=0*) bad "CASE 23: an EMPTY plan piped must not approve (F2 regression)";; *) ok "CASE 23: an empty plan over a pipe is still refused";; esac
OUT="$(run_approve yes "$P_OUT")"
case "$OUT" in *rc=0*) bad "CASE 23b: an OUTPUT-ONLY plan piped must not approve (F2 regression)";; *) ok "CASE 23b: an output-only plan over a pipe is still refused";; esac

# CASE 24 — ROUND-2 F3: U1's REFUSAL BRANCH MUST BE REACHED. CASE 6b pipes, so
# it stops at the tty gate and never reaches the answer check — mutation-proven
# dead: `if false` for the answer test left the suite green while a real pty
# answering `n` flipped rc 1 -> 0.
# O-05 NOTE: `P_TWO` has two items and the walk asks once per item, so a lone
# `n` now leaves the second item unanswered -- which fails closed for a
# DIFFERENT reason (nobody left to ask) and would let this case pass without
# the answer check it exists to prove. Both answers are supplied so the
# refusal is attributed to the `n`, not to the EOF.
OUT="$(run_approve_tty 'n
n' "$P_TWO")"
case "$OUT" in *rc=0*) bad "CASE 24: answering 'n' AT A TERMINAL must refuse";; *) ok "CASE 24: answering 'n' at a terminal refuses";; esac
has "REFUSED" "$OUT" "CASE 24b: and says so"

# CASE 25 — THE DIFF MUST DISTINGUISH unknown / changed / unchanged IN ONE ROW.
# CASE 21 could not: its fixture has exactly one unknown and one unchanged key,
# so it passes under BOTH the correct implementation and the jq closure bug
# (`$unk | index(.)` is `index($unk)`, which returns 0 for every key whenever
# $unk is non-empty, labelling EVERYTHING "(unknown)"). Round 2 measured that
# bug shipping: a `sku` that really moved free->paid was reported as
# not-yet-known, and an unchanged `name` was listed as changed. Fixture
# distinctness is per-AXIS: this one carries all three kinds at once.
P_MIX="$(printf '{%s,"resource_changes":[{"address":"a.b","change":{"actions":["update"],"before":{"sku":"free","name":"n"},"after":{"sku":"paid","name":"n"},"after_unknown":{"fqdn":true}}}]}' "$FV")"
OUT="$(run_approve no "$P_MIX")"
has "fqdn(unknown)" "$OUT" "CASE 25: a genuinely unknown attribute is marked (unknown)"
case "$OUT" in *"$P_R67_SKU_UNKNOWN"*) bad "CASE 25b: a CHANGED attribute must NOT be marked (unknown)";; *) ok "CASE 25b: a changed attribute is not mislabelled as unknown";; esac
has "sku" "$OUT" "CASE 25c: and the changed attribute IS named"
case "$OUT" in *"$P_R67_NAME"*) bad "CASE 25d: an UNCHANGED attribute must not appear at all";; *) ok "CASE 25d: the unchanged attribute is omitted";; esac

# CASE 26 — after_unknown IS A DEEP MIRROR. terraform reports a KNOWN
# collection as {} / [] / [{k:false}], never false, so `select(.value != false)`
# marks every row carrying `tags` or a nested block as unknown. Measured by
# review on a real plan.
P_DEEP="$(printf '{%s,"resource_changes":[{"address":"a.c","change":{"actions":["update"],"before":{"x":1},"after":{"x":2},"after_unknown":{"tags":{},"fqdn":true}}}]}' "$FV")"
OUT="$(run_approve no "$P_DEEP")"
has "fqdn(unknown)" "$OUT" "CASE 26: a truly unknown key is marked"
case "$OUT" in *"$P_R67_TAGS_UNKNOWN"*) bad "CASE 26b: a KNOWN collection mirrored as {} must not read as unknown";; *) ok "CASE 26b: a known collection mirrored as {} is not marked unknown";; esac

# CASE 27 — AN IMPORT THAT ALSO CHANGES SOMETHING. Round 2 measured a real
# `import {}` plan emitting `{"actions":["update"],"importing":{...}}`; gating
# the label on `$a == ["no-op"]` rendered a plain `update`, so the operator was
# never told the resource is being ADOPTED from an existing object.
P_IMPUPD="$(mkplan '{"address":"module.network.azurerm_subnet.adopted","change":{"actions":["update"],"before":{"k":1},"after":{"k":2},"importing":{"id":"/subscriptions/x"}}}')"
OUT="$(run_approve no "$P_IMPUPD")"
has "import" "$OUT" "CASE 27: an importing UPDATE still announces the import"

# CASE 28 — A CONTROL CHARACTER IN AN ADDRESS MUST NOT SPLIT THE ROW OR INFLATE
# THE COUNT (round-2 F7). Measured before the fix: two resource changes rendered
# as "3 item(s)" with CHANGED appearing under ADDRESS on a continuation line.
# `scripts/up.sh` settled this family once already ("free of CONTROL
# CHARACTERS"); round 1 patched TAB alone, which is one member of it.
P_CTRL="$(mkplan "$(rc '["delete"]' 'm.a[\"x\ny\"]' '{"k":1}' 'null'),$(rc '["create"]' 'm.b' 'null' '{"k":2}')")"
OUT="$(run_approve no "$P_CTRL")"
has "2 item(s)" "$OUT" "CASE 28: the item COUNT matches the resource changes, not the line count"
case "$OUT" in *'m.a["x y"]'*) ok "CASE 28b: the newline is neutralised in the address";; *) bad "CASE 28b: the address should render on one line (got: $(printf '%s' "$OUT" | tr '\n' '|' | cut -c1-140))";; esac

# CASE 29 — OUTPUT CHANGES ALONGSIDE RESOURCE CHANGES (round-2 F11). Outputs
# were surfaced only when there were ZERO resource rows, so a plan with both
# applied output changes the operator was never shown.
P_BOTH="$(printf '{%s,"resource_changes":[{"address":"m.c","change":{"actions":["create"],"before":null,"after":{"k":1}}}],"output_changes":{"kube_fqdn":{"actions":["update"],"before":"a","after":"b"}}}' "$FV")"
OUT="$(run_approve no "$P_BOTH")"
has "kube_fqdn" "$OUT" "CASE 29: outputs are shown even when resource rows exist"

# CASE 30 — A RENDERER CRASH IS NOT "NO CHANGES" (round-3 F1, a real fail-open).
# The shape validator deliberately does not constrain `.address`'s TYPE, so a
# document it ACCEPTS can still crash the row-building jq. Unchecked, that left
# the rows empty and the script announced "the plan changes nothing" and exited
# 0 — measured at a terminal on a plan containing a DELETE, which `up.sh` then
# treats as APPROVED. The same trigger exists for any jq built without regex
# support, which would make EVERY real plan a silent approval.
P_CRASH="$(printf '{%s,"resource_changes":[{"address":12345,"change":{"actions":["delete"],"before":{"k":1},"after":null}}]}' "$FV")"
OUT="$(run_approve_tty yes "$P_CRASH")"
case "$OUT" in *rc=0*) bad "CASE 30: a renderer crash must NOT be approved";; *) ok "CASE 30: a renderer crash fails closed even at a terminal";; esac
case "$OUT" in *"changes nothing"*) bad "CASE 30b: and must NOT be reported as 'the plan changes nothing'";; *) ok "CASE 30b: and is not reported as an empty plan";; esac

# CASE 31 — A MOVE THAT ALSO CHANGES SOMETHING (round-3 F5). CASE 27 covers only
# the import half; mutating the `move+` branch to `false` left the suite at
# 54/0, so a `moved` resource that also updates rendered as a bare `update` and
# the operator was never told it moved.
P_MOVUPD="$(mkplan '{"address":"module.network.azurerm_subnet.new","previous_address":"module.network.azurerm_subnet.old","change":{"actions":["update"],"before":{"k":1},"after":{"k":2}}}')"
OUT="$(run_approve no "$P_MOVUPD")"
has "move+" "$OUT" "CASE 31: a moved resource that also updates announces the move"

# CASE 32 — THE actions-ARRAY CLAUSE OF THE SHAPE VALIDATOR (round-3 F7).
# OUTCOME-EQUIVALENT WITH CASE 30's GUARD, and recorded as such: dropping this
# clause lets a string `actions` reach the renderer, where `join` errors and the
# renderer-rc guard (CASE 30) refuses — so the suite stays green and the config
# still fails closed. The two are redundant BY DESIGN, which is the point of
# defence in depth; what this case pins is the OUTCOME, not which layer produced
# it. Before CASE 30 existed, this clause was the only thing standing between a
# malformed document and an approval.
P_BADACT="$(printf '{%s,"resource_changes":[{"address":"a.b","change":{"actions":"delete","before":null,"after":{}}}]}' "$FV")"
OUT="$(run_approve_tty yes "$P_BADACT")"
case "$OUT" in *rc=0*) bad "CASE 32: a non-array actions must be rejected as not-a-plan";; *) ok "CASE 32: a non-array 'actions' fails closed";; esac

# CASE 33 — EMPTY actions renders a placeholder, not a blank column (F7/F8).
P_EMPTYACT="$(mkplan '{"address":"a.empty","change":{"actions":[],"before":{"k":1},"after":{"k":2}}}')"
OUT="$(run_approve no "$P_EMPTYACT")"
has "a.empty" "$OUT" "CASE 33: a row with empty actions still renders its address"

# CASE 34 — THE `read` ACTION (F7). A data-source read is not a change to apply
# but must not be mislabelled.
# EQUIVALENT MUTANT, RECORDED NOT CLAIMED: deleting the `["read"]` branch leaves
# the suite green because the fallback `$a | join("+")` yields the identical
# string "read". There is nothing to fix and this case must not be described as
# proving that branch (R-30: a surviving mutation is a question, and the answer
# here is "equivalent", not "gap").
P_READ="$(mkplan '{"address":"data.azurerm_client_config.current","change":{"actions":["read"],"before":null,"after":{"id":"x"}}}')"
OUT="$(run_approve no "$P_READ")"
has "read" "$OUT" "CASE 34: a read action is labelled 'read'"

# CASE 35 — THE jq-MISSING GUARD (F7). Withholding jq must fail closed, not
# render nothing and approve. `test_m07_up.sh` uses the same withhold technique.
mkdir -p "$WORK/nojq"
for b in bash env printf grep sed tail head column script terraform; do
  r="$(command -v "$b" 2>/dev/null)" && ln -sf "$r" "$WORK/nojq/$b"
done
OUT="$( ( cd "$WORK/cwd" && PATH="$WORK/nojq" PLAN_JSON="$P_TWO" bash "$ROOT/scripts/approve.sh" tfplan </dev/null 2>&1 ); echo "rc=$?" )"
case "$OUT" in *rc=0*) bad "CASE 35: without jq it must not approve";; *) ok "CASE 35: a missing jq fails closed";; esac

# CASE 36 — THE CONTROL-CHARACTER FAMILY, ONE COLUMN OVER (round-3 F10). CASE 28
# closed it for ADDRESS and the comment claimed the family was closed; a control
# character in an ATTRIBUTE NAME still split the table. Not reachable from a real
# provider schema, but a half-closed family described as closed is the claim this
# repo keeps catching.
P_CTRLKEY="$(mkplan "$(rc '["update"]' 'a.k' '{"we\nird":1}' '{"we\nird":2}'),$(rc '["create"]' 'a.m' 'null' '{"z":1}')")"
OUT="$(run_approve no "$P_CTRLKEY")"
has "2 item(s)" "$OUT" "CASE 36: a control character in an ATTRIBUTE NAME does not inflate the count"
# COUNT THE TABLE BODY, not the action-prefixed lines: a split continuation does
# NOT start with an action word, so counting those cannot see the defect — the
# first version of this assertion passed with the sanitising removed.
check "CASE 36b: and the table body is exactly 2 lines (a split would make 3)" "$(printf '%s\n' "$OUT" | awk '/ACTION +ADDRESS/{f=1;next} f&&/^[[:space:]]*$/{exit} f&&NF{n++} END{print n+0}')" "2"

# ---------------------------------------------------------------------------
# CASE 37 — THE UNREADABLE ROW-COUNT FAIL-OPEN (round-4 F1). This is the
# `ROWS_RC` defect ONE STAGE LATER: the renderer's exit status is checked, and
# then its OUTPUT was split with `head -1` / `tail -n +2` whose statuses were
# NOT checked, through `${ROW_COUNT:-0}` which defaults an unreadable count to
# THE PERMISSIVE VALUE, with `2>/dev/null` discarding the evidence. MEASURED at
# a real pty, operator pressing ENTER and never typing `yes`: with `head`
# withheld a REPLACE of the cluster printed "the plan changes nothing", printed
# the replace row anyway (self-contradictory), asked nothing, and exited 0 --
# which `scripts/up.sh` treats as APPROVED, at its `if ! bash
# scripts/approve.sh ...` branch. (It cited a LINE of up.sh until R-49, by
# which time that line was the `confirmDestroy=true` message -- a DIFFERENT
# gate, still reading coherently, which is the failure mode a resolver cannot
# catch. The number is not repeated here: quoting it would make this comment a
# citation again.)
# These cases must run at a PTY: at a pipe the tty gate refuses first and would
# mask the hole entirely (round-4 F2's lesson, applied pre-emptively).
mkpath() { # dir, tools-to-OMIT...  -> a PATH dir holding the usual tools minus those
  local d="$1"; shift; mkdir -p "$d"; rm -f "$d"/* 2>/dev/null
  local b r o skip
  for b in bash env printf grep sed tail head column script terraform jq cat tr awk cut; do
    skip=""; for o in "$@"; do [ "$b" = "$o" ] && skip=1; done
    [ -n "$skip" ] && continue
    if [ "$b" = terraform ]; then ln -sf "$WORK/bin/terraform" "$d/terraform"; continue; fi
    # ONLY ABSOLUTE PATHS, AND NEVER SILENTLY (round-5 F8). `command -v printf`
    # returns the bare word `printf` for a shell BUILTIN, so `ln -sf printf
    # "$d/printf"` created a SELF-REFERENTIAL symlink (ELOOP). Harmless while
    # approve.sh uses the builtin, but it meant this list was not self-checking:
    # a tool that failed to resolve was omitted with NO diagnostic, which is
    # exactly how a withhold case comes to fail closed for the WRONG reason --
    # "rc!=0 because grep is missing" reads identical to "rc!=0 because the
    # count is unreadable". The omit-list is honoured first, so a deliberately
    # withheld tool is never reported as a resolution failure.
    r="$(command -v "$b" 2>/dev/null)"
    case "$r" in
      /*) ln -sf "$r" "$d/$b" ;;
      "") bad "mkpath: '$b' resolved to nothing -- a withhold case built on this PATH would fail closed for the WRONG reason" ;;
      *)  : ;;   # a shell builtin: nothing to link, and nothing is missing
    esac
  done
}
run_approve_path() { # dir, answer, plan-json -> stdout (CR-stripped), rc=N ; AT A PTY
  : > "$CALL_LOG"
  local out rc
  out="$( cd "$WORK/cwd" && printf '%s\n' "$2" \
          | PLAN_JSON="$3" script -qec "PATH='$1' bash '$ROOT/scripts/approve.sh' tfplan" /dev/null 2>&1 )"
  rc=$?
  printf '%s\nrc=%s\n' "$(printf '%s' "$out" | tr -d '\r')" "$rc"
}
P_REPL="$(rc '["delete","create"]' 'module.aks.azurerm_kubernetes_cluster.this' '{"name":"a"}' '{"name":"b"}')"
mkpath "$WORK/nohead" head
OUT="$(run_approve_path "$WORK/nohead" "" "$(mkplan "$P_REPL")")"
case "$OUT" in *rc=0*) bad "CASE 37: an unreadable row count must NOT approve a REPLACE";; *) ok "CASE 37: an unreadable row count fails closed";; esac
case "$OUT" in *"changes nothing"*) bad "CASE 37b: and a plan with a REPLACE in it is never 'changes nothing'";; *) ok "CASE 37b: and it is not misreported as an empty plan";; esac

# CASE 38 — the same hole through the OTHER unchecked pipeline. With `tail`
# withheld a create-only plan rendered an EMPTY table -- header and no rows --
# said "changes nothing", asked nothing and exited 0. up.sh's U8 does not fire
# on a create-only plan, so the apply proceeded with ZERO gates.
mkpath "$WORK/notail" tail
OUT="$(run_approve_path "$WORK/notail" "" "$(mkplan "$(rc '["create"]' 'module.network.azurerm_virtual_network.vnet' 'null' '{"name":"vnet"}')")")"
case "$OUT" in *rc=0*) bad "CASE 38: an unreadable row list must NOT approve a CREATE";; *) ok "CASE 38: an unreadable row list fails closed";; esac
case "$OUT" in *"changes nothing"*) bad "CASE 38b: and a plan with a CREATE in it is never 'changes nothing'";; *) ok "CASE 38b: and it is not misreported as an empty plan";; esac

# CASE 39 — ROWS MUST NOT INHERIT THE COUNT WHEN THERE ARE NO ROWS. The obvious
# rewrite of the F1 fix -- `${VAR#*$'\n'}` -- returns THE WHOLE STRING when the
# string holds no newline, which is exactly the zero-change case: the count line
# "0" would become the single rendered ROW. Pinned because the fix introduces
# this, not the bug it replaces.
OUT="$(run_approve no "$(mkplan '')")"
has "changes nothing" "$OUT" "CASE 39: a zero-change plan still reads as empty"
check "CASE 39b: and renders NO table rows (a naive fix renders the count '0' as a row)" \
  "$(printf '%s\n' "$OUT" | awk '/ACTION +ADDRESS/{f=1;next} f&&/^[[:space:]]*$/{exit} f&&NF{n++} END{print n+0}')" "0"

# CASE 40 — `show`'s STDERR REACHES THE OPERATOR (round-4 F4). `scripts/up.sh`
# records this decision for the identical call, in its note beginning "stderr
# is NOT captured and NOT redirected"; approve.sh had `2>/dev/null`, so a
# failing `show` produced only "exited 1" with the cause thrown away.
cat > "$WORK/bin/terraform" <<'STUB'
#!/usr/bin/env bash
echo "$*" >> "${CALL_LOG:-/dev/null}"
echo "Error: state snapshot was created by Terraform v9.9.9" >&2; exit 1
STUB
chmod +x "$WORK/bin/terraform"
OUT="$(run_approve no "$(mkplan "$P_REPL")")"
case "$OUT" in *rc=0*) bad "CASE 40: a failing show must not be approved";; *) ok "CASE 40: a failing show fails closed";; esac
has "created by Terraform v9.9.9" "$OUT" "CASE 40b: and the REASON reaches the operator, not just an exit code"
mkstub_restore

# CASE 41 — WITHHOLDING `sed` MUST NOT SWALLOW THE ROWS (round-4 F5). `column`'s
# absence was handled and `sed`'s was not, so with it withheld the table printed
# nothing and the script still went on to ask "apply all 1 item(s)?" -- asking
# the operator to approve items they were never shown. ADDED BECAUSE THE FIX
# SURVIVED MUTATION: reintroducing `| sed 's/^/  /'` left the suite green, which
# is a coverage gap, not an equivalent mutant -- F5 had been fixed with no test.
mkpath "$WORK/nosed" sed
OUT="$(run_approve_path "$WORK/nosed" "" "$(mkplan "$P_REPL")")"
has "module.aks.azurerm_kubernetes_cluster.this" "$OUT" "CASE 41: without sed the rows are STILL rendered"
has "replace" "$OUT" "CASE 41b: with their action"
case "$OUT" in *rc=0*) bad "CASE 41c: and a non-yes answer still refuses";; *) ok "CASE 41c: and a non-yes answer still refuses";; esac
# CASE 41d — BOTH branches of the render need the invariant. CASE 41 keeps
# `column`, so it only ever exercises the aligned branch; reintroducing `sed`
# into the OTHER branch survived mutation until this case existed. Withhold both.
mkpath "$WORK/nosedcol" sed column
OUT="$(run_approve_path "$WORK/nosedcol" "" "$(mkplan "$P_REPL")")"
has "module.aks.azurerm_kubernetes_cluster.this" "$OUT" "CASE 41d: without sed OR column the rows are still rendered"

# CASE 42 — THE CONTROL-CHARACTER FAMILY, THE THIRD AND LAST COLUMN (round-5 F5).
# CASE 28 closed ADDRESS and the comment claimed the family was closed; CASE 36
# closed the ATTRIBUTE NAME and the comment claimed it again. Both claims were
# false, because the ACTION label -- built by `join("+")` -- was never sanitised.
# MEASURED: actions `["cre\nate"]` plus a normal create renders "2 item(s)" and
# THREE table body lines, with the address and CHANGED cells shifted onto the
# continuation row. Unreachable from a real provider, exactly like the other two,
# and fixed for exactly the same reason: this repo keeps catching half-closed
# families described as closed.
P_CTRLACT="$(mkplan '{"address":"a.x","change":{"actions":["cre\nate"],"before":null,"after":{"k":1}}},{"address":"a.y","change":{"actions":["create"],"before":null,"after":{"k":1}}}')"
OUT="$(run_approve no "$P_CTRLACT")"
has "2 item(s)" "$OUT" "CASE 42: a control character in the ACTION label does not inflate the count"
check "CASE 42b: and the table body is exactly 2 lines (a split would make 3)" \
  "$(printf '%s\n' "$OUT" | awk '/ACTION +ADDRESS/{f=1;next} f&&/^[[:space:]]*$/{exit} f&&NF{n++} END{print n+0}')" "2"

# CASE 43 — THE RENDERED INDENT IS PINNED (round-5 F7). `indent`'s two-space
# prefix survived mutation: dropping it left the suite green. That matters here
# and nowhere else, because end-user-guide.md advertises its §6 block as the
# script's ACTUAL captured output, so a cosmetic change to this function
# silently falsifies a REQUIRED deliverable (CLAUDE.md: the guide must cover
# per-item approval). Pin the two spaces so the guide cannot drift from reality.
OUT="$(run_approve no "$(mkplan "$(rc '["create"]' 'a.b' 'null' '{"k":1}')")")"
hasre '^  ACTION +ADDRESS +CHANGED$' "$OUT" "CASE 43: the table header carries the documented 2-space indent"
hasre '^  create +a\.b' "$OUT" "CASE 43b: and so does a row"

echo "test_o04_approve: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
