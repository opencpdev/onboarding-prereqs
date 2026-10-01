#!/usr/bin/env bash
# =============================================================================
# tests/test_n09_guide.sh — N-09 (AC-10): end-user-guide.md is an OPERATOR guide
# whose commands are real.
#
# WHY A CHECKER FOR A DOCUMENT. A guide is a dense pile of CLAIMS: every `task`
# it names, every script it cites, every file path it tells an operator to edit.
# Prose rots faster than code because nothing runs it. The two failure modes
# that matter here are opposite and both silent:
#   * it names something that does NOT exist (an operator follows it and hits
#     "task: not found"), and
#   * it describes an UNBUILT feature as though it worked, which is worse — the
#     operator plans around a capability the project does not have.
# CASES 3-6 and 10-12 police the first; CASES 7-9 police the second, which matters for
# THIS item specifically because CLAUDE.md's required contents list two features
# that are not built yet (the `y/n/a/q` per-item PROMPTS = O-05, the
# `decommission` task = O-06; `approve.sh` itself shipped with O-04)
# (retain shipped at O-03 via `task retain`; `removed {}` is a rejected
#  mechanism, not an unbuilt one -- see CASE 7).
#
# STANDING RULE FOR THIS FILE, adopted after the third escape: EVERY assertion
# names the MUTANT THAT MAKES IT RED, in a comment. Three assertions here were
# added as whole-file greps for a token that already appeared elsewhere in the
# document (CASE 5's script count, CASE 10's REQUIRED, CASE 12's summary) and all
# three were unfalsifiable on arrival. They were not three coincidences; they
# were one authoring habit. A comment naming the mutant is the cheapest thing
# that breaks it, because writing it forces the question "what would make this
# fail?" before the assertion ships.
#
# CASES: 1-13 — see the banners below. CASES 4, 6, 8 and 11 are SELF-PROOFS: each
# plants a defect in a COPY of the guide and requires the check above it to
# report. A checker that has never been shown to fire is not evidence.
#
# The real guide is never written to; plants go to a temp copy.
# =============================================================================
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$SELF_DIR" || exit 99
pass=0; fail=0
ok()    { pass=$((pass+1)); printf '  PASS  %s\n' "$1"; }
bad()   { fail=$((fail+1)); printf '  FAIL  %s -- %s\n' "$1" "${2:-}"; }
die()   { echo "FATAL: $*" >&2; exit 99; }
case_() { printf '\nCASE %s: %s\n' "$1" "$2"; }
has()   { case "$2" in *"$1"*) return 0 ;; *) return 1 ;; esac; }

GUIDE="end-user-guide.md"
WORK="$(mktemp -d)"
[ -n "${WORK:-}" ] && [ -d "$WORK" ] || die "mktemp -d failed"
trap 'rm -rf "$WORK"' EXIT INT TERM HUP
GUIDE_SUM_BEFORE="$(md5sum "$GUIDE" 2>/dev/null || echo absent)"

# Every `task <name>` cited by a file must be a real task in Taskfile.yml.
# Taskfile task names are top-level 2-space keys; `task test:integration` is
# spelled `testintegration` there, so compare on a normalised form.
real_tasks() { grep -oE '^  [a-z][a-z0-9:_-]*:' Taskfile.yml | tr -d ' :' | tr -d ':'; }
# A CITATION is `task x` in backticks, or a line that STARTS with `task x`
# inside a fenced block -- i.e. something an operator would copy and run.
# A bare `\btask ` match also caught running prose: this guide's own sentence
# "names a task or script that does not exist" scored `or` as a task name, which
# is a checker defect, not a guide defect. Anchoring to a backtick or a line
# start is what distinguishes a command from the English word.
cited_tasks() { grep -oE '(^|`)task [a-z][a-z0-9:_-]*' "$1" | sed -e 's/^`//' -e 's/^task //' | tr -d ':' | sort -u; }
cited_scripts() { grep -oE 'scripts/[a-z0-9_]+\.sh' "$1" | sort -u; }

printf 'tests/test_n09_guide.sh — N-09 (AC-10) operator guide\n'

# ---------------------------------------------------------------------------
# CASE 1 — the deliverable exists at the project root, as CLAUDE.md requires
case_ 1 "end-user-guide.md exists at the project root and is substantial"
[ -f "$GUIDE" ] && ok "$GUIDE exists" || { bad "$GUIDE exists" 'CLAUDE.md requires this deliverable (AC-10)'; printf '\ntest_n09_guide: %d passed, %d failed\n' "$pass" "$fail"; exit 1; }
n_lines="$(grep -c . "$GUIDE")"
[ "$n_lines" -ge 120 ] && ok "it has real content ($n_lines non-blank lines)" \
  || bad 'it has real content (>= 120 non-blank lines)' "only $n_lines"

# ---------------------------------------------------------------------------
# CASE 2 — it covers every topic CLAUDE.md names for this row
case_ 2 "every topic CLAUDE.md requires has a section"
missing=""
for topic in 'Prerequisites' 'Quickstart' 'input.yaml' 'backend' 'preflight' \
             'plan' 'CI' 'Bastion' 'report' 'Troubleshooting'; do
  grep -qi "$topic" "$GUIDE" || missing="$missing $topic"
done
[ -z "$missing" ] && ok 'all required topics are present' || bad 'all required topics are present' "missing:$missing"

# ---------------------------------------------------------------------------
# CASE 3 — every `task X` it tells an operator to run actually exists
case_ 3 "every task the guide cites exists in Taskfile.yml"
unknown=""
for t in $(cited_tasks "$GUIDE"); do
  real_tasks | grep -qx "$t" || unknown="$unknown $t"
done
[ -z "$unknown" ] && ok "every cited task exists ($(cited_tasks "$GUIDE" | grep -c .) distinct)" \
  || bad 'every cited task exists' "not in Taskfile.yml:$unknown"

# ---------------------------------------------------------------------------
# CASE 4 — SELF-PROOF for CASE 3
case_ 4 "SELF-PROOF: a cited task that does not exist IS reported"
cp "$GUIDE" "$WORK/g.md"
printf '\nRun `task definitelynotareal` to finish.\n' >> "$WORK/g.md"
planted=""
for t in $(cited_tasks "$WORK/g.md"); do
  real_tasks | grep -qx "$t" || planted="$planted $t"
done
has 'definitelynotareal' "$planted" && ok 'a planted fake task is reported' \
  || bad 'a planted fake task is reported' "detector returned:[$planted]"

# ---------------------------------------------------------------------------
# CASE 5 — every scripts/*.sh it cites exists
case_ 5 "every script path the guide cites exists on disk"
missing_s=""
for s in $(cited_scripts "$GUIDE"); do
  [ -f "$s" ] || missing_s="$missing_s $s"
done
n_s="$(cited_scripts "$GUIDE" | grep -c .)"
# ANTI-VACUITY: with zero citations this assertion cannot fail. The guide is
# expected to name the scripts its tasks delegate to, so an operator can read
# them; if it names none, CASE 5 and CASE 6 are decoration.
[ "$n_s" -gt 0 ] && ok "the guide cites $n_s script path(s), so this check is not vacuous" \
  || bad 'the guide cites at least one scripts/*.sh path' 'zero cited -- CASE 5 would be vacuous'
[ -z "$missing_s" ] && ok "every cited script exists ($n_s distinct)" \
  || bad 'every cited script exists' "not on disk:$missing_s"

# ---------------------------------------------------------------------------
# CASE 6 — SELF-PROOF for CASE 5
case_ 6 "SELF-PROOF: a cited script that does not exist IS reported"
cp "$GUIDE" "$WORK/g2.md"
printf '\nSee `scripts/not_a_real_script.sh` for details.\n' >> "$WORK/g2.md"
missing_p=""
for s in $(cited_scripts "$WORK/g2.md"); do [ -f "$s" ] || missing_p="$missing_p $s"; done
has 'not_a_real_script.sh' "$missing_p" && ok 'a planted missing script is reported' \
  || bad 'a planted missing script is reported' "detector returned:[$missing_p]"

# ---------------------------------------------------------------------------
# CASE 7 — THE ONE THAT MATTERS MOST FOR THIS ROW. ONE probed feature is NOT
#          BUILT: the `decommission` task (O-06). Retain SHIPPED at O-03 and
#          `scripts/approve.sh` SHIPPED at O-04, so neither is probed. (This
#          said "Three ... " and then NAMED TWO, one of which had shipped —
#          a miscount that outlived two corrections of the same shape
#          elsewhere.) The guide may
#          mention them, but only as not-yet-available. Anything else tells an
#          operator to plan around a capability that does not exist.
case_ 7 "unbuilt features are marked unavailable, never described as working"
# ONE probe now, matching this file's header. An earlier version claimed to
# police three unbuilt features and looped over TWO -- retain/`removed` was
# never probed, so the guide's own loudest warning had no assertion behind it
# and deleting that paragraph left the suite green.
# `removed {}` WAS on this list and is deliberately off it as of O-03. It was
# an UNBUILT feature ("retain lands with O-03"); it is now a REJECTED
# mechanism -- measured mutually exclusive with a count-driven module block
# on both engines -- and retain ships via `task retain` instead. Marking it
# "not yet available" would now be the false statement, which is the exact
# thing this case exists to prevent. The guide names it only to say why it is
# not used, and PRD DL-16 carries the measurement.
# RETAIN IS NOW BUILT, so instead of probing it as unavailable, assert its
# PROCEDURE is present. Dropping `removed {}` from the probe list above left the
# guide's retain section pinned by nothing -- deleting §9 would have kept the
# suite green.
#
# ANCHORED ON SECTION 9, NOT ON THE WHOLE FILE. Round-4 review measured the
# previous two assertions as HOLLOW: deleting the entire retain section left the
# suite at 24 passed. `grep -q 'task retain'` was satisfied by the pipeline table
# row, and the ordering regex was satisfied by the sentence "Validate before you
# plan." -- an unrelated line about `task validate`. A whole-file grep cannot
# pin a section; it pins the union of every section.
RETAIN_SECTION="$(awk '/^## 9\./{f=1} f&&/^## /&&!/^## 9\./{exit} f' "$GUIDE")"
[ -n "$RETAIN_SECTION" ] \
  && ok "the guide has a retain section (## 9)" \
  || bad "the guide has a retain section (## 9)" "retain shipped at O-03; §9 is where it is documented"

# The THREE commands of the two-step, each required INSIDE §9.
for cmd in 'task retain -- --dry-run' 'task retain' 'task plan'; do
  printf '%s' "$RETAIN_SECTION" | grep -qF "$cmd" \
    && ok "§9 carries \`$cmd\`" \
    || bad "§9 carries \`$cmd\`" "the retain procedure is incomplete without it"
done

# THE ORDERING, checked by POSITION rather than by prose. `task retain` must
# appear before `task plan` inside §9 -- running plan first proposes the destroy
# the whole section exists to avoid, so the order IS the correctness.
# EXCLUDE THE DRY-RUN LINE. `task retain -- --dry-run` at step 2 also contains
# "task retain", so matching the first occurrence made this check pass even with
# steps 3 and 4 SWAPPED -- measured: the swap left the suite at 28 passed. It is
# the first STATE-MUTATING retain that must precede the plan.
_r="$(printf '%s' "$RETAIN_SECTION" | grep -nF 'task retain' | grep -vF -- '--dry-run' | head -1 | cut -d: -f1)"
_p="$(printf '%s' "$RETAIN_SECTION" | grep -nF 'task plan' | head -1 | cut -d: -f1)"
{ [ -n "$_r" ] && [ -n "$_p" ] && [ "$_r" -lt "$_p" ]; } \
  && ok "§9 orders retain BEFORE plan (line $_r < $_p)" \
  || bad "§9 orders retain BEFORE plan" "retain=$_r plan=$_p -- plan-before-retain proposes a DESTROY"

# And the warning that makes the order make sense.
printf '%s' "$RETAIN_SECTION" | grep -qiE 'propose a DESTROY|plans a \*\*destroy\*\*|plans a destroy' \
  && ok "§9 warns that planning first proposes a destroy" \
  || bad "§9 warns that planning first proposes a destroy" "without the why, the ordering reads as arbitrary"

# ROUND-3 F2: `approve.sh` was in this list and SHIPPED at O-04, so the probe
# required every guide line naming it to carry a not-yet-available marker —
# which MECHANICALLY BLOCKED the guide from documenting a script that exists,
# while CLAUDE.md requires the guide to cover "per-item approval + CI mode".
# The unbuilt half is the `y`/`n`/`a`/`q` PROMPTS (O-05) and the `decommission`
# task (O-06), not the script.
for probe in decommission; do
  if grep -qi "$probe" "$GUIDE"; then
    # every line naming it must also carry the not-implemented marker
    bare="$(grep -in "$probe" "$GUIDE" | grep -viE 'NOT YET|not implemented|unavailable|Tracker O-0|planned' | head -3)"
    [ -z "$bare" ] && ok "'$probe' appears only alongside a not-yet-available marker" \
      || bad "'$probe' appears only alongside a not-yet-available marker" "unmarked: $bare"
  else
    # NOT a pass: acceptable, but it asserts nothing. Counting it inflated the
    # tally with an unearned PASS -- review caught `approve.sh`, which the guide
    # never names, scoring green on this branch. CASE 8 proves the detector
    # fires; this branch only notes that there was nothing to detect.
    printf '  note  %s is not mentioned at all (nothing to check)\n' "'$probe'"
  fi
done
# and the unbuilt set must be stated somewhere, so the operator learns the limits
grep -qiE 'not yet implemented|not available yet' "$GUIDE" \
  && ok 'the guide states which pipeline features are not built yet' \
  || bad 'the guide states which pipeline features are not built yet' 'no such section found'

# ---------------------------------------------------------------------------
# CASE 8 — SELF-PROOF for CASE 7
case_ 8 "SELF-PROOF: describing an unbuilt feature as working IS reported"
# THIS CASE WAS HOLLOW (round-5 F2). It planted `approve.sh` -- but `approve.sh`
# SHIPPED, left CASE 7's probe list, and the real guide now carries many
# legitimate unmarked mentions of it. So the detector fired on the COPY whatever
# the plant did: measured, DELETING the planted line left this case reporting
# PASS. A self-proof that passes with its own plant removed proves nothing.
# Fixed two ways: plant the token CASE 7 ACTUALLY probes (`decommission`), and
# -- the part that was missing -- assert the detector is SILENT on the unplanted
# copy FIRST. Without that negative control a self-proof cannot distinguish
# "the detector works" from "the detector always fires".
_det() { grep -in 'decommission' "$1" | grep -viE 'NOT YET|not implemented|unavailable|Tracker O-0|planned' | head -3; }
grep -ivE 'decommission' "$GUIDE" > "$WORK/g3_clean.md"
[ -z "$(_det "$WORK/g3_clean.md")" ] \
  && ok 'NEGATIVE CONTROL: the detector is silent with nothing to find' \
  || bad 'NEGATIVE CONTROL: the detector is silent with nothing to find' "fires on a clean copy"
cp "$WORK/g3_clean.md" "$WORK/g3.md"
printf '\nRun `task decommission` to tear the environment down.\n' >> "$WORK/g3.md"
[ -n "$(_det "$WORK/g3.md")" ] && ok 'an unmarked mention of an unbuilt feature is reported' \
  || bad 'an unmarked mention of an unbuilt feature is reported' 'detector stayed silent'

# ---------------------------------------------------------------------------
# CASE 9 — the destruction warning must be PRESENT, not merely unrefuted.
#          CASE 7 only checks that unbuilt features are marked; it would stay
#          green if the whole retain paragraph were deleted, because the other
#          two rows satisfy the "not yet implemented" grep.
# MUTANT THAT MAKES IT RED: delete both warning sentences from the
# "Not yet implemented" section (keeping the surviving `confirmDestroy` advice) --
# measured FAIL with the token strip below, PASS without it.
case_ 9 "the guide warns that enabled:false plans DESTRUCTION, and names the egress replacement"
# FLATTENED FIRST: `grep` is line-based and markdown wraps, so the sentence
# "setting `enabled: false` ... will plan to destroy it" spans two lines and a
# line-anchored pattern missed it -- a false red on a warning that was present.
# `confirmDestroy` CONTAINS the substring "destroy", so a guide with the whole
# warning deleted still matched on the surviving advice sentence. Review measured
# four mutants and found one where BOTH assertions stayed green with both
# warnings gone. Strip the token before matching -- verified: base PASS, and the
# mutant that deletes both sentences now FAILS.
FLAT="$(tr '\n' ' ' < "$GUIDE" | sed 's/confirmDestroy//g')"
case "$FLAT" in
  *"enabled: \`false\`"*|*'enabled: false'*)
    has_en=1 ;;
  *) has_en=0 ;;
esac
if [ "$has_en" = "1" ] && printf '%s' "$FLAT" | grep -qiE 'enabled: *.?false.?[^.]{0,220}(destroy|destruction)'; then
  ok 'the guide states that enabled:false plans destruction'
else
  bad 'the guide states that enabled:false plans destruction' 'missing -- an operator would lose a level silently'
fi
# and B must tie the replacement to the CLUSTER, not merely to the word
printf '%s' "$FLAT" | grep -qiE 'egress[^.]{0,220}(replace|replacement)[^.]{0,120}(cluster|AKS)|egress[^.]{0,220}(cluster|AKS)[^.]{0,120}(replace|replacement)' \
  && ok 'and that toggling egress REPLACES the cluster (outbound_type is create-time)' \
  || bad 'the guide names the egress cluster-replacement' 'the worst instance of the warning is missing'

# ---------------------------------------------------------------------------
# CASE 10 — THE DEFECT THAT WOULD HAVE COST AN OPERATOR THE MOST. Every task
#           defaults to `inputs/input.example.yaml` (Taskfile.yml, scripts/plan.sh
#           and variables.tf alike), so a guide that omits INPUT= sends the
#           operator off silently configuring the shipped example. The first
#           version of this guide did exactly that, and no assertion here saw it.
# MUTANTS THAT MAKE IT RED: (a) drop the `export INPUT=inputs/...` line;
# (b) move REQUIRED away from it -- which is why the check is `grep -B1 -A1`
# coupled rather than a whole-file scan; (c) plant `cp ... input.yaml` at the
# repo root -- measured DETECTED.
case_ 10 "the guide tells the operator to set INPUT, and not to use a root input.yaml"
grep -q 'INPUT=inputs/' "$GUIDE" && ok 'the guide sets INPUT=inputs/...' \
  || bad 'the guide sets INPUT=inputs/...' 'without it every task reads inputs/input.example.yaml'
# COUPLED to the INPUT line. A bare whole-file grep for REQUIRED stayed green
# only because the word happens to occur twice, both on INPUT lines -- a fixture
# accident of exactly the shape as the CASE 5 vacuity fixed earlier.
grep -B1 -A1 'INPUT=inputs/' "$GUIDE" | grep -qi 'REQUIRED' \
  && ok 'and REQUIRED appears next to the INPUT line itself' \
  || bad 'REQUIRED appears next to the INPUT line' 'an operator will read it as optional'
# a ROOT input.yaml is NOT gitignored; inputs/input.yaml is. Steering a
# subscription id to the committable path violates "no secrets in git".
if grep -qE '^\s*(cp|\$EDITOR|vim|nano)[^#]*[^/]input\.yaml' "$GUIDE"; then
  bad 'the guide never steers config to a ROOT input.yaml' 'root input.yaml is not gitignored'
else
  ok 'the guide never steers config to a ROOT input.yaml (that path is not gitignored)'
fi

# ---------------------------------------------------------------------------
# CASE 11 — `task output` takes NO arguments (scripts/output.sh refuses them and
#           exits 1). A `$(task output -- rg_name)` substitution expands to
#           EMPTY and the surrounding az command runs with a blank --name. The
#           first version of this guide shipped exactly that.
case_ 11 "the guide never calls 'task output' with an argument"
if grep -qE 'task output +(--|[a-z_]+)' "$GUIDE"; then
  bad "the guide never passes arguments to 'task output'" "$(grep -nE 'task output +(--|[a-z_]+)' "$GUIDE" | head -2)"
else
  ok "no 'task output <arg>' anywhere (scripts/output.sh rejects positional args)"
fi
# AND it must not be piped into jq. Measured: scripts/report.sh emits JSON, a
# blank line, THEN an aligned table, so `task output | jq` exits 5 with a parse
# error. A fix for the argument form introduced exactly this pipeline, which is
# why it is asserted rather than trusted.
if grep -nE 'task output *\| *jq' "$GUIDE" | grep -qv 'not.*pipeable\|parse error'; then
  bad "the guide never pipes 'task output' into jq" "$(grep -nE 'task output *\| *jq' "$GUIDE" | head -2)"
else
  ok "no 'task output | jq' recommendation (the report is JSON + a table, jq exits 5)"
fi

# SELF-PROOF: the detector above must actually fire
cp "$GUIDE" "$WORK/g4.md"
printf '\nRun `task output -- rg_name` to read it.\n' >> "$WORK/g4.md"
grep -qE 'task output +(--|[a-z_]+)' "$WORK/g4.md" && ok 'SELF-PROOF: a planted "task output <arg>" IS reported' \
  || bad 'SELF-PROOF: a planted "task output <arg>" IS reported' 'detector stayed silent'

# ---------------------------------------------------------------------------
# CASE 12 — the quickstart must not strand a zero operator. `task init` fails
#           with no state storage account, so `backend:bootstrap` has to come
#           first. The README (this row's dependency) gets this right; the first
#           draft of this guide omitted it, which is the same divergence as the
#           INPUT defect.
case_ 12 "the quickstart runs backend:bootstrap BEFORE init"
qs="$(awk '/^task preflight/,/^task output/' "$GUIDE")"
bb="$(printf '%s' "$qs" | grep -n 'task backend:bootstrap' | head -1 | cut -d: -f1)"
ti="$(printf '%s' "$qs" | grep -n 'task init' | head -1 | cut -d: -f1)"
if [ -n "$bb" ] && [ -n "$ti" ] && [ "$bb" -lt "$ti" ]; then
  ok "backend:bootstrap (line $bb of the quickstart) precedes init (line $ti)"
else
  bad 'backend:bootstrap precedes init in the quickstart' "bootstrap=[$bb] init=[$ti] -- a zero operator fails at init"
fi
# SCOPED TO THE ARROW LINE. A whole-file grep could not fire: `backend:bootstrap`
# also appears in the quickstart, §4 and Troubleshooting, so deleting it from the
# summary left this green. MUTANT THAT MAKES IT RED: remove `backend:bootstrap → `
# from the `preflight → ...` line -- measured BAD with this scoping, OK without.
sed -n '/^preflight →/p' "$GUIDE" | grep -q 'backend:bootstrap' \
  && ok 'and the pipeline summary line names it too' \
  || bad 'the pipeline summary line names backend:bootstrap' 'the arrow line omits it'
# ---------------------------------------------------------------------------
# ---------------------------------------------------------------------------
# CASE 13 — THE APPROVE SECTION IS PINNED POSITIVELY (round-5 F1).
# `approve.sh` SHIPPED at O-04, so round-3 F2 correctly removed it from CASE 7's
# unbuilt-probe list -- and replaced it with NOTHING. MEASURED: deleting the
# entire "What you see before an apply" block (the captured table, the
# ACTION/CHANGED prose, the U1 paragraph -- the whole round-4 F3 deliverable,
# and what CLAUDE.md requires the guide to cover under "per-item approval + CI
# mode") left this suite at 28 passed, 0 failed.
# THIS IS THE SAME MISTAKE AS THE RETAIN ONE, ONE FEATURE OVER AND IN THE SAME
# COMMIT: the comment 40 lines above already says "RETAIN IS NOW BUILT, so
# instead of probing it as unavailable, assert its PROCEDURE is present.
# Dropping `removed {}` from the probe list left the guide's retain section
# pinned by nothing." Writing that sentence did not stop me repeating it.
# So: anchor on §6 and require the SUBSTANCE, the way §9 requires the retain
# procedure.
case_ 13 "the approve section documents the shipped script, not nothing"
APPROVE_SECTION="$(awk '/^## 6\./{f=1} f&&/^## /&&!/^## 6\./{exit} f' "$GUIDE")"
[ -n "$APPROVE_SECTION" ] \
  && ok "the guide has an interactive/CI section (## 6)" \
  || bad "the guide has an interactive/CI section (## 6)" "approve.sh shipped at O-04; §6 is where it is documented"
# `O-05` WAS IN THIS LIST AND HAD TO COME OUT. It was required while the
# per-item prompts were unbuilt and §6 had to say whose row they were. O-05
# SHIPPED them, so the deferral notice became false -- and because this check
# only asked whether the STRING was present, the suite stayed green at 37/37
# while §6 told the operator that y/n/a/q "is Tracker O-05". A fragment list is
# a presence test, not a truth test; that is the same shape as round-3 F2
# (probing `approve.sh` as UNBUILT after it shipped), caught here one feature
# later. The replacements below assert the SHIPPED behaviour instead.
for frag in 'scripts/approve.sh' 'ACTION' 'ADDRESS' 'CHANGED'; do
  printf '%s' "$APPROVE_SECTION" | grep -qF -- "$frag" \
    && ok "§6 carries \`$frag\`" \
    || bad "§6 carries \`$frag\`" "the approve listing is undocumented without it"
done
# The rendered table must be SHOWN, not merely described -- §6 advertises the
# block as the script's ACTUAL captured output, so an empty fence is a lie.
printf '%s' "$APPROVE_SECTION" | grep -qE '^ +(create|update|replace) +[a-z_]+\.' \
  && ok '§6 shows at least one real rendered row' \
  || bad '§6 shows at least one real rendered row' 'the captured table is missing or empty'
# THE SHIPPED WALK MUST BE DOCUMENTED. All four answers, because an operator
# who does not know `q` exists will reach for ctrl-C.
for ans in 'y' 'n' 'a' 'q'; do
  printf '%s' "$APPROVE_SECTION" | grep -qE "\`$ans\`" \
    && ok "§6 documents the '$ans' answer" \
    || bad "§6 documents the '$ans' answer" 'an undocumented answer is an unusable one'
done
# --partial AND THE REASON IT RE-PLANS. The hazard is the whole point: a
# targeted apply handed the saved plan silently ignores -target and applies the
# SKIPPED items, measured on both binaries. A guide that offers --partial
# without that warning is worse than one that omits the feature.
printf '%s' "$APPROVE_SECTION" | grep -qF -- '--partial' \
  && ok '§6 documents --partial' \
  || bad '§6 documents --partial' 'the only way to apply part of a plan is undocumented'
printf '%s' "$APPROVE_SECTION" | grep -qiE 'silently ignores .*-target|ignores `-target`' \
  && ok '§6 warns that a saved plan SILENTLY IGNORES -target' \
  || bad '§6 warns that a saved plan SILENTLY IGNORES -target' 'the measured hazard behind --partial is undocumented'

GUIDE_SUM_AFTER="$(md5sum "$GUIDE" 2>/dev/null || echo absent)"
[ "$GUIDE_SUM_BEFORE" = "$GUIDE_SUM_AFTER" ] && ok 'the real guide was never written to' \
  || bad 'the real guide was never written to' 'checksum moved'

printf '\ntest_n09_guide: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
