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
# THIS item specifically. (This said CLAUDE.md "lists TWO features that are not
# built yet -- the `y/n/a/q` per-item PROMPTS = O-05, the `decommission` task
# = O-06". BOTH HAVE SINCE SHIPPED -- the prompts at O-05, `decommission` at
# O-06 -- and the sentence sat false in the file whose JOB is to catch exactly
# that, found at O-06 round 5. The probed feature is now a config KEY,
# `lifecycle.deployed` (E-2), because tasks are already covered by the
# "every cited task exists in Taskfile.yml" check.)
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
# CASES: 1-19 — see the banners below. CASES 4, 6, 8, 11, 14b, 14d, 14f, 14g,
# 14j, 14k and 14l carry SELF-PROOFS: each plants a defect and requires the
# check above it to report. A checker that has never been shown to fire is not
# evidence.
# WHERE they plant differs and the distinction matters: 4, 6, 8, 11 and 14d
# plant into a COPY OF THE GUIDE, so they also prove the check survives the
# real document; 14b, 14f and 14g plant into SMALL FIXTURES, which round 6
# made structural for speed -- and that is exactly what hid the hard-wrap
# residual for seven rounds (round-7 F1). This sentence named only the first
# four for eight rounds, while four more self-proofs existed (round-8 F6).
#
# The real guide is never written to; plants go to a temp copy.
# =============================================================================
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$SELF_DIR" || exit 99
# EVERY `printf '%s' "$X" | grep -q ...` IN THIS FILE IS A HERESTRING
# (round-6 F4). With `set -o pipefail`, `grep -q` exits on its FIRST match
# while `printf` still has data to write; printf takes SIGPIPE, the pipeline
# reports 141, and the `&&` arm fails -- so a PASSING assertion randomly
# reports FAIL. Review measured ~2.1% per pipeline over 3000 iterations and
# saw 1 of 5 clean suite runs fail spuriously; 16 such pipelines existed here,
# SEVEN of them added by O-06. `<<<` feeds grep from a temp file, so there is
# no pipe and no signal. This repo already knew the class -- `scripts/up.sh`
# cites it as "R-34's flake, which cost hours in M-05" -- and it was
# reintroduced here anyway, which is why the rule is now written at the top of
# the file rather than left as folklore.
# SCOPE, STATED HONESTLY (round-7 F6): this converted the
# `printf '%s' "$X" | grep -q` shape ONLY. FIVE other `cmd | grep -q`
# pipelines remain in this file, and tests/test_m13_precommit.sh carries the
# same shape. They are not currently flakeable -- every left-hand payload is
# far under the 64 KB pipe buffer, which is also why TWO synthetic attempts
# to reproduce the 2.1% rate failed -- but the fix was scoped by TEXTUAL
# SHAPE, not by the defect, and a banner reading as "class closed" when it
# closed one spelling is precisely the stale-claim defect this file exists
# to catch. Left as-is deliberately, and named here rather than implied.
pass=0; fail=0
ok()    { pass=$((pass+1)); printf '  PASS  %s\n' "$1"; }
bad()   { fail=$((fail+1)); printf '  FAIL  %s -- %s\n' "$1" "${2:-}"; }
die()   { echo "FATAL: $*" >&2; exit 99; }
case_() { printf '\nCASE %s: %s\n' "$1" "$2"; }
has()   { case "$2" in *"$1"*) return 0 ;; *) return 1 ;; esac; }
# `check` WAS NEVER DEFINED IN THIS FILE, and 11 call sites used it (round-5
# F1). This suite defines ok/bad/case_/has/die; `check` exists in 22 SIBLING
# suites and was copy-pasted in. Every call emitted `check: command not found`,
# incremented NOTHING, and the suite still reported "62 passed, 0 failed" --
# so the detector's entire FALSE-POSITIVE direction had ZERO assertions, and
# deleting it would not have failed one of them.
# THOSE 11 ERRORS WERE IN THE GATE LOG, THREE TIMES READ AND NEVER SEEN,
# because the gate is grepped for `^RC_`, `suite(s)`, `Success!` and `^ *FAIL`
# -- a vocabulary that structurally cannot see a shell error. A test that never
# RUNS is invisible to every pass/fail oracle. Gate reads now also grep for
# `command not found`, `No such file` and `syntax error`.
check() {  # <label> <got> <want>
  if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "got [$2] want [$3]"; fi
}

GUIDE="end-user-guide.md"
TASKFILE="Taskfile.yml"   # CASE 14 oracles against the real target list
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
  real_tasks | grep -x "$t" >/dev/null || unknown="$unknown $t"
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
  real_tasks | grep -x "$t" >/dev/null || planted="$planted $t"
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
# CASE 7 — THE ONE THAT MATTERS MOST FOR THIS ROW. ONE probed thing is NOT
#          BUILT: the `lifecycle.deployed` CONFIG KEY (E-2). Retain shipped at
#          O-03, `scripts/approve.sh` at O-04, the prompts at O-05 and
#          `decommission` at O-06 — so none of them is probed. (This banner
#          named `decommission` as unbuilt until O-06 round 5, and before that
#          said "Three ..." while naming TWO. The probe list has gone stale
#          once per epic; keying it to a config KEY rather than a task is the
#          structural fix, since tasks are covered by the Taskfile existence
#          check.) The guide may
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
  grep -qF "$cmd" <<<"$RETAIN_SECTION" \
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
# ANCHORED ON THE RUNNABLE STEPS, NOT ON PROSE (round-3 F2). This scanned the
# whole of §9 and took the FIRST mention of each command, so O-06's new §9
# blockquote ("Tearing a level DOWN is `task decommission`; keeping it is
# `task retain`") became line 3 and won the race — and the check silently went
# hollow. MEASURED: swapping §9b's steps 3 and 4, so `task plan` runs BEFORE
# the state-mutating `task retain` — the inversion that DESTROYS what the
# operator meant to keep — left the suite at 56 passed, 0 failed.
# The comment below already recorded this exact defect being found and fixed
# once (N-09 round 4, "the swap left the suite at 28 passed"), and a prose edit
# three epics later reopened it. Two changes make that much harder: restrict to
# the ### 9b subsection, and to FENCED COMMAND LINES (`^INPUT=`), which prose
# cannot satisfy.
RETAIN_STEPS="$(printf '%s' "$RETAIN_SECTION" | awk '/^### 9b\./{f=1} f&&/^### /&&!/^### 9b\./{exit} f' | grep -E '^INPUT=')"
[ -n "$RETAIN_STEPS" ] \
  && ok "§9b has runnable retain steps to order-check" \
  || bad "§9b has runnable retain steps to order-check" "no ^INPUT= lines found -- the ordering check below would be vacuous"
_r="$(printf '%s' "$RETAIN_STEPS" | grep -nF 'task retain' | grep -vF -- '--dry-run' | sed -n '1p' | cut -d: -f1)"
_p="$(printf '%s' "$RETAIN_STEPS" | grep -nF 'task plan' | sed -n '1p' | cut -d: -f1)"
{ [ -n "$_r" ] && [ -n "$_p" ] && [ "$_r" -lt "$_p" ]; } \
  && ok "§9 orders retain BEFORE plan (line $_r < $_p)" \
  || bad "§9 orders retain BEFORE plan" "retain=$_r plan=$_p -- plan-before-retain proposes a DESTROY"

# And the warning that makes the order make sense.
grep -qiE 'propose a DESTROY|plans a \*\*destroy\*\*|plans a destroy' <<<"$RETAIN_SECTION" \
  && ok "§9 warns that planning first proposes a destroy" \
  || bad "§9 warns that planning first proposes a destroy" "without the why, the ordering reads as arbitrary"

# ONE DETECTOR, CALLED FROM BOTH THE PROBE AND ITS SELF-PROOF (round-1 F8).
# They were two separate expressions -- the probe used `grep -in` (BRE, so the
# `.` in `lifecycle.deployed` matched ANY character) with one marker list, and
# the self-proof used `grep -inF` with that list PLUS `E-2`. A line marked only
# "— E-2" would be flagged by the probe and cleared by the self-proof, so the
# controls did not bound the check that actually runs. `-F` throughout, since
# every probe here is a literal.
_unmarked() {  # <file> <literal> -> lines naming it WITHOUT a not-yet marker
  grep -inF "$2" "$1" \
    | grep -viE 'NOT YET|not implemented|unavailable|Tracker O-0|planned|E-1|E-2' \
    | sed -n '1,3p'
}

# ROUND-3 F2: `approve.sh` was in this list and SHIPPED at O-04, so the probe
# required every guide line naming it to carry a not-yet-available marker —
# which MECHANICALLY BLOCKED the guide from documenting a script that exists,
# while CLAUDE.md requires the guide to cover "per-item approval + CI mode".
# The unbuilt half is the `y`/`n`/`a`/`q` PROMPTS (O-05) and the `decommission`
# task (O-06), not the script.
# `decommission` CAME OFF THIS LIST AT O-06, FOR THE FOURTH TIME IN FOUR ITEMS (ROUND-1 FINDING 8: this read THIRD
# while naming three priors PLUS itself; the same off-by-one it bequeathed to the
# E-2 note below).
# `removed {}` left it at O-03, `approve.sh` at O-04, and the per-item prompts
# at O-05 -- each time the feature SHIPPED and the probe then mechanically
# blocked the guide from documenting it. O-06 built `task decommission`, so
# requiring a "not yet" marker beside the word would have forbidden §9 from
# describing the task it now has.
# THE REPLACEMENT IS A KEY, NOT A TASK, AND THAT IS DELIBERATE. Tasks are
# already covered: the "every cited task exists in Taskfile.yml" check above
# fails on any `task <name>` the Taskfile does not define -- it caught a
# `task approve` citation during O-06 before that target existed. What is NOT
# covered is a CONFIG KEY described as usable before it exists, so the probe
# now points at `lifecycle.deployed` (E-2): approved, deferred, discussed in
# the egress limitation, and genuinely unbuilt. The dotted form is used rather
# than the bare word `deployed`, which appears in ordinary prose ("what is
# actually deployed in Azure") and would false-positive on every line of it.
# `lifecycle.deployed` CAME OFF THIS LIST AT E-2 -- THE FIFTH TIME IN FIVE
# ITEMS (ROUND-1 FINDING 8: this said FOURTH, contradicting its own enumeration
# one paragraph below, which names four priors -- `removed {}` O-03, `approve.sh`
# O-04, the prompts O-05, `decommission` O-06 -- making this the fifth), and the comment above predicted it in general terms while naming this
# key as "genuinely unbuilt". E-2 built it, so requiring a "not yet" marker
# beside the word would now mechanically forbid the guide from documenting a
# config key operators must use to retain an egress correctly -- the identical
# failure recorded for `removed {}` (O-03), `approve.sh` (O-04), the per-item
# prompts (O-05) and `decommission` (O-06).
#
# THE LIST IS NOW EMPTY, AND THAT IS STATED RATHER THAN HIDDEN. No probe is
# added for a config key that does not exist yet, because a probe that cannot
# fire is worse than no probe: it scores a PASS. The detector itself stays
# proven by CASE 8, which calls `_unmarked` against a fixture rather than
# against the guide.
#
# (An example stood here naming per-ITEM lifecycle as the next unbuilt key,
# "`#Subnet` and `#RoleAssignment` carry no `lifecycle` field". O-01 built it;
# they do. Deleted rather than replaced with the next candidate, which would go
# stale the same way -- this comment block's own text records that happening
# five times already.)
for probe in ; do
  # `-F`: the comment above claims "-F throughout" and this gate was the one
  # exception, so `.` in `lifecycle.deployed` matched any character and a line
  # containing `lifecycleXdeployed` would enter the branch and PASS with
  # nothing checked (round-2 F10).
  if grep -qiF "$probe" "$GUIDE"; then
    # every line naming it must also carry the not-implemented marker
    bare="$(_unmarked "$GUIDE" "$probe")"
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
_det() { _unmarked "$1" lifecycle.deployed; }
grep -ivF 'lifecycle.deployed' "$GUIDE" > "$WORK/g3_clean.md"
[ -z "$(_det "$WORK/g3_clean.md")" ] \
  && ok 'NEGATIVE CONTROL: the detector is silent with nothing to find' \
  || bad 'NEGATIVE CONTROL: the detector is silent with nothing to find' "fires on a clean copy"
cp "$WORK/g3_clean.md" "$WORK/g3.md"
printf '\nSet `lifecycle.deployed: true` to record what exists.\n' >> "$WORK/g3.md"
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
if [ "$has_en" = "1" ] && grep -qiE 'enabled: *.?false.?[^.]{0,220}(destroy|destruction)' <<<"$FLAT"; then
  ok 'the guide states that enabled:false plans destruction'
else
  bad 'the guide states that enabled:false plans destruction' 'missing -- an operator would lose a level silently'
fi
# and B must tie the replacement to the CLUSTER, not merely to the word
grep -qiE 'egress[^.]{0,220}(replace|replacement)[^.]{0,120}(cluster|AKS)|egress[^.]{0,220}(cluster|AKS)[^.]{0,120}(replace|replacement)' <<<"$FLAT" \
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
grep -B1 -A1 'INPUT=inputs/' "$GUIDE" | grep -i 'REQUIRED' >/dev/null \
  && ok 'and REQUIRED appears next to the INPUT line itself' \
  || bad 'REQUIRED appears next to the INPUT line' 'an operator will read it as optional'
# a ROOT input.yaml is NOT gitignored; inputs/input.yaml is. Steering a
# subscription id to the committable path violates "no secrets in git".
P_ROOT_INPUT='^\s*(cp|\$EDITOR|vim|nano)[^#]*[^/]input\.yaml'
if grep -qE "$P_ROOT_INPUT" "$GUIDE"; then
  bad 'the guide never steers config to a ROOT input.yaml' 'root input.yaml is not gitignored'
else
  ok 'the guide never steers config to a ROOT input.yaml (that path is not gitignored)'
fi
# PATTERN WITNESS, ONE SAMPLE PER ALTERNATIVE. A single sample would witness
# only the branch it happens to match: with `cp` alone, `vim` could be
# misspelled `vmi` and this suite would stay green while the guide steered an
# operator to an ungitignored file. The alternation has four branches, so it
# takes four samples, and each is written to exercise exactly one.
# R-69, finding (b): the loop variable is named SAMPLE_ and the two leading
# spaces moved INTO each literal, so the subject of each witness is a bare
# `$SAMPLE_*` that negative_only.py can resolve to a hand-written literal.
# These four greps are apparatus, and until this row they counted as four
# real positives -- witness-grade cover scoring as positive-grade, which is
# the uncounted-exemption shape. The `\s*` branch is still exercised: the
# spaces are now part of the sample rather than of the here-string.
for SAMPLE_ROOT_INPUT in '  cp inputs/input.example.yaml input.yaml' \
                         '  $EDITOR input.yaml' \
                         '  vim input.yaml' \
                         '  nano input.yaml'; do
  grep -qE "$P_ROOT_INPUT" <<< "$SAMPLE_ROOT_INPUT" \
    && ok "and the ROOT-input pattern still matches \`$SAMPLE_ROOT_INPUT\`" \
    || bad "and the ROOT-input pattern still matches \`$SAMPLE_ROOT_INPUT\`" 'that alternative is misspelt, so this guard is blind to it'
done

# ---------------------------------------------------------------------------
# CASE 11 — `task output` takes NO arguments (scripts/output.sh refuses them and
#           exits 1). A `$(task output -- rg_name)` substitution expands to
#           EMPTY and the surrounding az command runs with a blank --name. The
#           first version of this guide shipped exactly that.
case_ 11 "the guide never calls 'task output' with an argument"
if grep -qE 'task output +(--|[a-z_]+)' "$GUIDE"; then
  bad "the guide never passes arguments to 'task output'" "$(grep -nE 'task output +(--|[a-z_]+)' "$GUIDE" | sed -n '1,2p')"
else
  ok "no 'task output <arg>' anywhere (scripts/output.sh rejects positional args)"
fi
# ---------------------------------------------------------------------------
# R-67 PATTERN WITNESS for the `task output | jq` detector below. Nothing can
# require the guide to CONTAIN that recommendation -- the assertion exists
# because it must not -- so the pattern is bound once here, used by both the
# detector and its failure message, and proven below still to match a line that
# carries what it forbids. Misspell it and this witness goes red.
# ---------------------------------------------------------------------------
P_N09_PIPE_JQ='task output *\| *jq'
SAMPLE_N09_PIPE_JQ='then run `task output | jq .outputs` to read them'
grep -qE "$P_N09_PIPE_JQ" <<< "$SAMPLE_N09_PIPE_JQ" \
  && ok 'WITNESS: P_N09_PIPE_JQ still matches the recommendation it forbids (SAMPLE_N09_PIPE_JQ)' \
  || bad 'WITNESS: P_N09_PIPE_JQ still matches the recommendation it forbids (SAMPLE_N09_PIPE_JQ)'

# AND it must not be piped into jq. Measured: scripts/report.sh emits JSON, a
# blank line, THEN an aligned table, so `task output | jq` exits 5 with a parse
# error. A fix for the argument form introduced exactly this pipeline, which is
# why it is asserted rather than trusted.
if grep -nE "$P_N09_PIPE_JQ" "$GUIDE" | grep -v 'parse error' >/dev/null; then
  bad "the guide never pipes 'task output' into jq" "$(grep -nE "$P_N09_PIPE_JQ" "$GUIDE" | sed -n '1,2p')"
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
bb="$(printf '%s' "$qs" | grep -n 'task backend:bootstrap' | sed -n '1p' | cut -d: -f1)"
ti="$(printf '%s' "$qs" | grep -n 'task init' | sed -n '1p' | cut -d: -f1)"
if [ -n "$bb" ] && [ -n "$ti" ] && [ "$bb" -lt "$ti" ]; then
  ok "backend:bootstrap (line $bb of the quickstart) precedes init (line $ti)"
else
  bad 'backend:bootstrap precedes init in the quickstart' "bootstrap=[$bb] init=[$ti] -- a zero operator fails at init"
fi
# SCOPED TO THE ARROW LINE. A whole-file grep could not fire: `backend:bootstrap`
# also appears in the quickstart, §4 and Troubleshooting, so deleting it from the
# summary left this green. MUTANT THAT MAKES IT RED: remove `backend:bootstrap → `
# from the `preflight → ...` line -- measured BAD with this scoping, OK without.
sed -n '/^preflight →/p' "$GUIDE" | grep 'backend:bootstrap' >/dev/null \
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
  grep -qF -- "$frag" <<<"$APPROVE_SECTION" \
    && ok "§6 carries \`$frag\`" \
    || bad "§6 carries \`$frag\`" "the approve listing is undocumented without it"
done
# The rendered table must be SHOWN, not merely described -- §6 advertises the
# block as the script's ACTUAL captured output, so an empty fence is a lie.
grep -qE '^ +(create|update|replace) +[a-z_]+\.' <<<"$APPROVE_SECTION" \
  && ok '§6 shows at least one real rendered row' \
  || bad '§6 shows at least one real rendered row' 'the captured table is missing or empty'
# THE SHIPPED WALK MUST BE DOCUMENTED. All four answers, because an operator
# who does not know `q` exists will reach for ctrl-C.
for ans in 'y' 'n' 'a' 'q'; do
  grep -qE "\`$ans\`" <<<"$APPROVE_SECTION" \
    && ok "§6 documents the '$ans' answer" \
    || bad "§6 documents the '$ans' answer" 'an undocumented answer is an unusable one'
done
# --partial AND THE REASON IT RE-PLANS. The hazard is the whole point: a
# targeted apply handed the saved plan silently ignores -target and applies the
# SKIPPED items, measured on both binaries. A guide that offers --partial
# without that warning is worse than one that omits the feature.
grep -qF -- '--partial' <<<"$APPROVE_SECTION" \
  && ok '§6 documents --partial' \
  || bad '§6 documents --partial' 'the only way to apply part of a plan is undocumented'
grep -qiE 'silently ignores .*-target|ignores `-target`' <<<"$APPROVE_SECTION" \
  && ok '§6 warns that a saved plan SILENTLY IGNORES -target' \
  || bad '§6 warns that a saved plan SILENTLY IGNORES -target' 'the measured hazard behind --partial is undocumented'

# ---------------------------------------------------------------------------
# CASE 14 — THE OTHER DIRECTION: A SHIPPED TASK DESCRIBED AS UNBUILT.
# CASE 7 catches "unbuilt described as working". Nothing caught the REVERSE,
# and the reverse is what has actually bitten, four items running: `removed {}`
# at O-03, `approve.sh` at O-04, the `y/n/a/q` prompts at O-05 (that row sat
# false in the guide for a whole item), and at O-06 a paragraph still telling
# the operator a dedicated approve target "does not exist yet, so do not look
# for it" while the table above documented `task approve`.
#
# THE ORACLE IS WORD ORDER, NOT PROXIMITY, and that is the round-2 fix.
# Earlier versions asked "does this line/sentence contain BOTH a disclaimer
# and a task name?", which conflates two opposite shapes:
#     REMEDY  — "<thing> is not available, so run `task x`."   task AFTER
#     DEFECT  — "`task x` is not implemented."                 task BEFORE
# Review measured the proximity version at FIVE false positives (every one a
# remedy with a comma or `so`/`until`/`because` instead of a full stop, which
# the sentence-splitting "fix" did not reach) and SEVEN false negatives (drop
# "yet" from O-06's own sentence and it went blind). Testing only the text
# BEFORE the disclaimer kills all five FPs and six of the seven FNs.
#
# RESIDUALS, ENUMERATED RATHER THAN COUNTED. This said "AND ONLY ONE REMAINS"
# and that was FALSE when written (round-4 F1) -- the same diff had just
# blinded the detector to four phrasings. A count is the wrong shape for a
# limit you have not measured exhaustively; a list you can check is better.
# Known to be MISSED today:
#   1. Prose that disclaims a capability WITHOUT naming its command. No oracle
#      keyed on the task name can see it -- which is exactly how O-06's own
#      wording ("a dedicated Taskfile target for approval") escaped.
#   2. Vocabulary outside DISCLAIM_RE: "is a stub", "is TODO", "does not work
#      yet", "We have not built `task x`". Measured SILENT.
#   3. Anything the subordinator cut still swallows beyond a two-comma or
#      two-em-dash aside.
#   4. A real defect phrased with a CAPABILITY verb after a leading
#      subordinator (round-6 F1's deliberate trade) -- pinned by CASE 14e.
#   5a. FIXED at round 9, kept as the record of a WRONG CONCLUSION. This
#      said a two-word appositive was unreachable because "no word COUNT can
#      separate" it from a verb+object. The premise is true and was measured;
#      the conclusion was false. A DETERMINER ANCHOR separates them, catches
#      the appositive, and leaves 0 of 21 CASE 14c controls firing.
#   5b. FIXED at round 9 by the same change: with the determiner rule
#      carrying the appositives, the bare rule was restricted to ZERO
#      intervening words, which silences "Run `task output` afterwards,
#      which ..." -- previously defended here as "ambiguous, errs loud".
#   5c. A GENUINELY MID-SENTENCE WHOLLY-BOLD LINE splits the sentence and
#      the defect is lost: "`task decommission` is / **not implemented** /
#      in this release." -> silent. That is the COST of the bold-heading
#      rule round 7 had to add, undocumented until round 8 (F5). NOW GATED
#      BY CASE 14k: no wholly-bold line in the guide is preceded by a
#      non-blank line, checked on every run with a planted counter-example
#      beside it. THE COUNT THAT USED TO STAND HERE IS DELETED, and why
#      matters more than the figure: it read "0 of the guide's 13
#      wholly-bold lines", and when R-48 re-derived it the guide had 18.
#      The 0 was the claim; the 13 was decoration that went stale and could
#      never have been noticed, which is the whole argument for gating a
#      number or dropping it.
#   5d. FIXED at round 10, and the record of a TRADE THAT WAS NEVER REAL.
#      Round 9's determiner rule allowed any two words before the comma, so
#      a clause-referring `which` fired; that was recorded here as an
#      accepted price with "FP count unchanged". Round 10 measured the claim
#      FALSE: the same looseness re-admitted the verb+object shape round-7
#      F2 exists to reject, and ONE leading determiner defeated the CASE 14c
#      control it was validated against ("The `task up` applies tfplan,
#      which ..." -> fires). Five more natural remedies fired, and 5b came
#      back. Requiring a noun head FROM A CLOSED 20-WORD LIST closes the
#      measured FP shapes; the cost of the list being closed is residual 5f
#      on the recall side and 5g on the precision side. The validation was
#      worthless because
#      NOT ONE of the 21 controls then carried a determiner -- the per-axis
#      fixture-distinctness rule, violated in the very change that cited
#      "0 of 21 controls firing" as its evidence. Six determiner-prefixed
#      controls now exist so the axis is covered.
#   5e. LAZY CONTINUATION: an unquoted line continuing a quoted paragraph is
#      NOT joined to it, because a quote boundary flushes. CommonMark says
#      it continues the paragraph; the detector treats it as a new one. The
#      opposite choice would re-create the adjacent-bullet merge in another
#      costume, so this is a deliberate trade. No live instance, and that is
#      now GATED BY CASE 14k rather than derived once by hand.
#   5f. THE RECALL COST OF 5d's FIX, measured rather than implied
#      (round-11 F3). The noun head must come from a CLOSED 20-word list, so
#      a legitimate appositive with any other head is a SILENT MISS.
#      The split over 19 plausible heads -- which are caught and which are
#      MISSED -- is PINNED BY CASE 14l, as a ratchet: all 13 WERE caught by
#      round 9's looser rule, so this is a real trade, and widening the
#      twenty (the stated fix if a legitimate appositive with another head
#      appears) turns that case RED so the change is deliberate. It is cheap
#      only because the guide contains no live instance of the shape, which
#      CASE 14j now derives on every run by comparing the shipped detector
#      against a deliberately WIDENED copy of itself. Widening the MODIFIER
#      slot is not the fix -- that re-opens the false positive, and CASE 14c
#      pins it.
#   5g. THE PRECISION COST OF 5d's FIX, the mirror of 5f (round-12 F1). A
#      verb phrase whose OBJECT is one of the twenty allowlisted nouns is
#      exempted exactly like an appositive, so the disclaimer survives the
#      clause cut and the sentence FIRES. MEASURED, all six:
#        The `task up` spawns scripts, which is not implemented.
#        The `task up` runs commands, which does not exist.
#        The `task plan` writes targets, which does not exist.
#        The `task up` invokes script, which does not exist.
#        The `task policy` evaluates rule, which does not exist.
#        A `task up` emits steps, which are not implemented.
#      No live instance in the guide, derived on every run by CASE 14j.
#      Closing this needs a real
#      verb/noun distinction, which no form-based oracle in this file has;
#      the honest position is that the list buys precision on the shapes it
#      was measured against and nothing beyond them. Pinned in CASE 14i so a
#      future narrowing turns RED rather than passing unnoticed.
#   5h. A CHARACTER-CLASS WIDENING OF THE MODIFIER SLOT WAS UNPINNED
#      (round-12 F5) AND IS NOW PINNED BY CASE 14l: replacing
#      `([[:space:]]+[A-Za-z]+)?` with `([[:space:]]+[^[:space:]]+)?`
#      changes behaviour on three shapes (`post-apply step`, a backticked
#      `delete` step, a backticked `tfplan` target all go SILENT -> FIRES),
#      and both directions are asserted, since "silent today" alone would
#      also pass against a detector that is silent on everything. The
#      round-12 note that this "leaves the suite at 151/151" is left as the
#      dated measurement it was; the suite is much larger now, which is
#      exactly why a pass COUNT is not the evidence -- the behaviour is.
#      Mostly a RECALL gain, which is why it is parked rather than fixed --
#      but the round-11 claim that "no other widening slips through
#      unpinned" was about the WORD-COUNT axis only, and is false as a
#      general statement. Narrowing IS pinned: `{0,0}` kills the two-word
#      appositive assertion.
#   6. A multi-task list: "`task retain`, `task approve` and `task
#      decommission` are not implemented" reports the last two and drops the
#      first, because the final comma cut keeps only the tail. MEASURED at
#      round 6, left open deliberately rather than claimed as fixed.
# (This list said "AND ONLY ONE REMAINS" at round 5 and was false when
# written; it is kept as an ENUMERATION precisely so each entry can be
# checked, and it has now grown twice as new mechanisms were added.)
# The attack lists in CASE 14b/14c are 49 hand-written sentences (21 defect
# phrasings, 28 remedy controls -- DERIVED from the run, not counted by eye;
# the figures have gone stale in FIVE separate rounds, most recently when
# round-10 F3 added six determiner-prefixed controls), not a
# corpus: they establish that the detector works on the shapes seen so far,
# and bound nothing beyond them. This narrows the class; it does not close it.
case_ 14 "no shipped task is described as unbuilt"
# `is ([a-z]+ )?missing` and `will (be )?add` close two one-adverb gaps
# measured at round 5: "is STILL missing" and "we WILL ADD ... in a later
# epic" both slipped through the earlier literals.
# >>> DETECTOR BEGIN -- everything between these markers is extracted verbatim
# by CASE 14j, which builds a deliberately WIDENED copy of it. Keep the
# markers around the globals AND the function: the function reads them.
DISCLAIM_RE='does not exist|do(es)? not yet exist|there is no|not yet implemented|not implemented|not ((been|yet) )?built|will (be )?add|coming in a later|still owes|is unavailable|not (yet )?available|not (yet )?supported|is ([a-z]+ )?missing'
# A SECOND, TIGHT RULE for existential negations where the task is the OBJECT
# rather than the subject: "There is no `task x` yet." Word order cannot see
# these, and loosening the main rule to "task anywhere after a disclaimer"
# would re-admit every remedy. The tightness IS the safety: the task must
# follow within 20 characters with NO clause break, which
# "...is not available in CI, so the pipeline runs `task plan`" fails twice.
# `will (be )?add` belongs HERE, not in DISCLAIM_RE: in "We will add `task x`
# in a later epic" the disclaimer PRECEDES the task, so the subject-side cut
# can never see it. Same trailing-object shape as "we do not ship `task x`".
OBJECT_RE='(there is no|there.s no|we do not ship|we don.t ship|will (be )?add(ed)?)[^,.;]{0,20}task '
# The ABSENCE half of DISCLAIM_RE. A sentence-initial subordinator cannot
# make an absence claim conditional, so these are never skipped (round-6 F1).
EXISTENCE_RE='not (yet )?implemented|does not exist|do(es)? not yet exist|not (been )?built|is ([a-z]+ )?missing|there is no|will (be )?add'
_disclaimed_tasks() {  # <file> -> SHIPPED task names that are the SUBJECT of a disclaimer
  local f="$1"
  # DOUBLE-QUOTED SPANS ARE STRIPPED FIRST. A troubleshooting heading quotes
  # the error it is about -- **`task policy` fails with "the saved plan tfplan
  # does not exist"** -- and that quoted ERROR MESSAGE is not a claim about the
  # task. Word order alone cannot tell them apart: the task genuinely precedes
  # the phrase. Backticked code is KEPT, because that is where task names live.
  # SPLIT ON COORDINATING CLAUSES TOO (`, so` / `;`). `sed` cuts at the FIRST
  # disclaimer in a sentence, so "Tearing down is not yet implemented, so
  # `task decommission` is missing." was consumed by its first clause and the
  # real defect in the second was never examined. Two independent clauses are
  # two claims.
  # PARENTHESISED SPANS ARE STRIPPED LIKE QUOTED ONES (round-5 F2). A
  # disclaimer inside parentheses is an aside about something else:
  # "Remedy: run `task plan` (the saved plan does not exist yet)." Removing
  # the span leaves no disclaimer, so the sentence is never examined.
  # A PARENTHETICAL OPENING WITH `which`/`that` IS A RELATIVE CLAUSE ON THE
  # SUBJECT, not an aside about something else (round-6 F2). In
  # "`task decommission` (which does not exist yet) is planned for later"
  # the disclaimer IS the task's predicate, and stripping the span removed
  # the only disclaimer in the sentence. Protected exactly as `, which` is.
  # (BRE, not ERE: `sed -e` without -E treats `(` as LITERAL and `\(` as a
  # GROUP -- the first attempt wrote `\([^)]*\)` and matched nothing, so the
  # rule was inert and its own self-proof caught it. The SECOND attempt then
  # REPLACED the span with ' which ' -- stripping the parentheses AND the
  # disclaimer inside them, which is the very thing the rule exists to keep.
  # It must drop the brackets and PRESERVE the text.)
  # JOIN HARD-WRAPPED PROSE FIRST (round-7 F1, HIGH). This split sentences but
  # never JOINED the guide's line wrapping, and the guide is hard-wrapped --
  # 287 of its lines are 60-85 columns INCLUSIVE (re-derived at round-9 F5;
  # it read 285 in both copies, which matches neither the inclusive 287 nor
  # the exclusive 284 -- the same diff that edited the guide moved it, and
  # nobody re-derived it). MEASURED: the item's own
  # canonical defect sentence plants GREEN when wrapped across two lines and
  # RED when flat, one newline apart. So the checker built to REPLACE looking
  # was blind to the shape the document actually uses, and round 6's one-line
  # fixtures made every self-proof blind to it too -- a residual far larger
  # than the capability-verb one that got three pinned assertions and a
  # twenty-line comment, and it went unnamed for seven rounds.
  # Fenced code, table rows and headings pass through untouched; only prose
  # paragraphs are joined, and a blank line still ends one.
  awk '
    BEGIN { inq = 0 }
    {
      # STRIP QUOTE MARKERS IN A LOOP, BEFORE ANYTHING ELSE (round-9 F4).
      # Round 8 fixed the one-level case with a single sub(), which left a
      # NESTED quote ("> > - item") still carrying a marker -- so the list
      # rule below could not see it and F2s bullet merge came straight back.
      # The fence test also ran on $0, so a fence INSIDE a quote never
      # toggled and quoted CODE was joined as prose. Both are fixed by
      # deriving `line` first and testing `line` everywhere after.
      line = $0; isq = 0
      while (sub(/^[[:space:]]*>[[:space:]]?/, "", line)) { isq = 1 }
      if (fence) { if (line ~ /^```/) fence = 0; print $0; next }
      if (isq != inq) { if (buf != "") { print buf; buf = "" } inq = isq }
      if (line ~ /^```/) { fence = 1; if (buf != "") { print buf; buf = "" } print $0; next }
      if (line ~ /^[[:space:]]*$/) { if (buf != "") { print buf; buf = "" } print; next }
      if (line ~ /^[|#]/) { if (buf != "") { print buf; buf = "" } print; next }
      # A LIST ITEM STARTS A NEW CLAIM (round-8 F2). Round 7 added the join
      # with no list rule, so two ADJACENT BULLETS merged into one
      # "sentence" and a task in the first fired against a disclaimer in
      # the second. Flush, then KEEP the line in `buf` so a WRAPPED bullet
      # still joins its own continuation.
      if (line ~ /^[[:space:]]*([-*+]|[0-9]+\.)[[:space:]]/) { if (buf != "") { print buf; buf = "" } buf = line; next }
      # A WHOLLY-BOLD LINE IS A HEADING IN THIS DOCUMENT S STYLE, not prose
      # to join. Without this the joiner merges a bold heading with the
      # sentence under it and re-creates the round-5 heading-merge false
      # positive -- the joiner found it on its first run.
      if (line ~ /^\*\*.*\*\*[[:space:]]*$/) { if (buf != "") { print buf; buf = "" } print; next }
      buf = (buf == "" ? line : buf " " line)
    }
    END               { if (buf != "") print buf }
  ' "$f" |
  # THE SAME PROXIMITY CONSTRAINT AS THE COMMA FORM (round-7 F2): only
  # preserve a `(which ...)` that still attaches to the task. "`task approve`
  # reads the plan file (which does not exist ...)" has 21 characters between,
  # so that parenthetical is about the FILE and the span is stripped as an
  # ordinary aside. (The first attempt put these comment lines INSIDE the
  # backslash-continued sed chain below, which breaks the continuation --
  # 21 assertions went red immediately.)
  sed -e 's/"[^"]*"//g' \
      -e 's/`task \([a-z][a-z0-9:_-]*\)`\([^(`]\{0,12\}\)(\([[:space:]]*which[^)]*\))/`task \1`\2 \3 /g' \
      -e 's/`task \([a-z][a-z0-9:_-]*\)`\([^(`]\{0,12\}\)(\([[:space:]]*that[^)]*\))/`task \1`\2@@RELT@@\3/g' \
      -e 's/([^)]*)//g' -e 's/\. /.\n/g' -e 's/, so /\n/g' -e 's/; /\n/g' | while IFS= read -r _sent; do
    # EITHER rule may admit the sentence. The guard tested DISCLAIM_RE only,
    # so "We do not ship `task plan` yet." was skipped before OBJECT_RE could
    # ever see it -- the object rule was dead code the moment it was added,
    # and only its own self-proof revealed that.
    # CHEAPEST TEST FIRST, AND IT IS A BUILTIN (round-6, performance).
    # The guide splits into ~800 sentences and each one below costs ~8 forks
    # (sed/grep), so a single scan spawned roughly 6400 processes and one suite
    # run exceeded 115 SECONDS -- which is why the stability check for the
    # SIGPIPE fix could not finish inside the harness cap. The vast majority of
    # sentences never mention a task at all, and `case` is a shell builtin that
    # forks NOTHING, so this discards them before any subprocess runs.
    case "$_sent" in *"task "*) ;; *) continue ;; esac

    # A SENTENCE-INITIAL SUBORDINATOR MAKES THE WHOLE STATEMENT CONDITIONAL
    # (round-5 F2). "Since the state is empty, `task output` is not available."
    # is grammatically identical to a defect claim -- the task IS the subject
    # and the disclaimer IS its predicate -- but it asserts unavailability
    # UNDER A CONDITION, not absence. The round-4 cut could never see this:
    # its pattern required a LEADING SPACE, so a subordinator at position 0
    # never matched at all, and four such remedies fired.
    # EXISTENCE CLAIMS ARE NEVER CONDITIONAL; CAPABILITY CLAIMS CAN BE
    # (round-6 F1). Round 5 skipped EVERY sentence opening with a
    # subordinator, blinding the detector to seven real defects -- "Since
    # `task decommission` is not implemented, ..." -- while CASE 14c's
    # controls are GRAMMATICALLY IDENTICAL to them, so the controls were
    # locking the blindness IN. No form-only rule can separate those two.
    # The separation that works is semantic and cheap: "is not available" /
    # "is not supported" assert a capability under a condition and are
    # legitimately conditional; "is not implemented" / "does not exist" /
    # "has not been built" / "is missing" assert ABSENCE, and absence is not
    # conditional on the state of your backend. The skip now applies only to
    # CAPABILITY disclaimers.
    # RESIDUAL, DOCUMENTED NOT HIDDEN: a real defect phrased with a
    # capability verb after a leading subordinator ("After the merge, `task
    # approve` is still not available.") is still missed -- a deliberate
    # trade of three such phrasings against four live false positives on
    # ordinary guide prose. CASE 14e pins it so it cannot be forgotten.
    if grep -qiE '^[[:space:]]*(since|if|until|because|when|while|after|before|unless)[[:space:]]' <<<"$_sent"; then
      grep -qiE "$EXISTENCE_RE" <<<"$_sent" || continue
    fi
    grep -qiE "$DISCLAIM_RE" <<<"$_sent" \
      || grep -qiE "$OBJECT_RE" <<<"$_sent" \
      || continue
    # everything BEFORE the disclaimer; a task named there is its subject
    _before="$(printf '%s' "$_sent" | sed -E "s/($DISCLAIM_RE).*//I")"
    # A SUBORDINATOR BETWEEN THE TASK AND THE DISCLAIMER MEANS THE DISCLAIMER
    # IS ABOUT SOMETHING ELSE (round-3 F6). Word order alone is not a sound
    # oracle -- review measured five more false positives, every one of this
    # shape:
    #     "`task policy` fails BECAUSE the saved plan does not exist."
    #     "`task up` stops WHEN the resource group does not exist."
    #     "Run `task plan` IF the saved plan is not yet available."
    #     "`task init` warns THAT the backend container does not exist."
    #     "After `task plan`, note that remote state is not available."
    # In each the task is the subject of a DIFFERENT verb and the disclaimer
    # belongs to a subordinate clause. A real defect has the disclaimer as the
    # task's own predicate -- "`task plan` is not implemented" -- with nothing
    # but a copula or a noun between. Cutting at the subordinator restores
    # that distinction; a comma counts, since it opens an aside the same way.
    # STRIP COMMA-BOUNDED ASIDES FIRST (round-4 F1). The cut below is GREEDY
    # and TOTAL: `.*(,|...).*` blanks the whole string, discarding the task
    # name that PRECEDES the separator. So the round-3 fix for false positives
    # over-corrected into a RECALL REGRESSION -- four realistic defect
    # phrasings the round-2 detector caught went silent, including
    # "Note that `task X` is not implemented.", which is the most natural
    # English phrasing of exactly the defect this exists to catch.
    # An aside is bounded by TWO commas; removing it leaves the subject
    # attached to its own predicate, which is what the cut is meant to test.
    _before="$(printf '%s' "$_before" | sed -E 's/,[^,]*,/ /g')"
    # EM-DASH ASIDES TOO (round-6 F3). Adding `—` to the separator list at
    # round 5 re-created round-4 F1's greedy-cut defect for a new character:
    # "Note that `task approve` — the CI gate — is not implemented." took the
    # LAST dash and discarded the task before it. A two-dash aside is the
    # same shape as a two-comma aside; remove it BEFORE the cut.
    _before="$(printf '%s' "$_before" | sed -E 's/—[^—]*—/ /g')"
    # KEEP WHAT FOLLOWS THE LAST SUBORDINATOR; DO NOT BLANK THE LINE.
    # Round 3 blanked `_before` whenever it contained a separator, which threw
    # away the task name even when the task was the SUBJECT OF THE SUBORDINATE
    # CLAUSE -- "Note that `task X` is not implemented." The distinction is
    # position: a task BEFORE the separator belongs to a different verb (the
    # remedy shape), a task AFTER it is the subject of the clause the
    # disclaimer predicates. Greedy `.*` takes the LAST separator.
    # `, which` and `, that` are EXEMPT: a relative pronoun attaches the clause
    # back to the subject, so "`task plan`, which is not implemented" is the
    # task's own predicate, not a different one. They are protected here and
    # restored after the comma cut.
    # `which` ATTACHES TO THE NEAREST NOUN, NOT THE SUBJECT (round-7 F2).
    # Round 6 exempted every `, which` from the clause cut, which made four
    # natural remedies fire: "`task policy` evaluates the saved plan, which
    # does not exist until you run `task plan`." -- there `which` refers to
    # THE PLAN, not to the task. The exemption is sound only when the
    # relative pronoun is still attached to the task: at most ONE word may
    # intervene, which admits the appositive ("the `task plan` TARGET, which
    # does not exist") and rejects a verb phrase with its own object
    # ("evaluates the saved plan, which ..." = four words).
    _before="$(printf '%s' "$_before" | sed -E 's/((^|[[:space:]])(the|a|an|this|that|its|our|your)[[:space:]]+`task [a-z][a-z0-9:_-]*`([[:space:]]+[A-Za-z]+)?[[:space:]]+(target|task|step|command|wrapper|script|gate|section|subcommand|alias|helper|recipe|rule|job|stage|targets|tasks|steps|commands|scripts))[[:space:]]*,[[:space:]]*(which|that)\b/\1@@REL@@\6/Ig')"
    _before="$(printf '%s' "$_before" | sed -E 's/(`task [a-z][a-z0-9:_-]*`([[:space:]]+[A-Za-z]+){0,0})[[:space:]]*,[[:space:]]*(which|that)\b/\1@@REL@@\3/Ig')"
    # EM-DASH AND ` -- ` ARE SEPARATORS (round-5 F2). "Run `task plan` first
    # — the saved plan does not exist until you do." puts the explanation
    # after a dash; this repo uses em-dashes pervasively, so it is a live
    # shape, not a contrived one.
    _before="$(printf '%s' "$_before" | sed -E 's/.*( because | when | if | that | unless | while | since | after | before | until |—| -- )//I')"
    _before="$(printf '%s' "$_before" | sed -E 's/.*,//')"
    _before="$(printf '%s' "$_before" | sed -E 's/@@RELT@@/ (that /g; s/@@REL@@/, /g')"
    # when only OBJECT_RE matched, there is no disclaimer to cut at, so
    # `_before` is the WHOLE sentence -- blank it, or the subject rule would
    # flag the very task the object rule is about and double-count it.
    grep -qiE "$DISCLAIM_RE" <<<"$_sent" || _before=""
    for _t in $(printf '%s' "$_before" | grep -oE 'task [a-z][a-z0-9:_-]*' | awk '{print $2}'); do
      grep -qE "^  ${_t}:" "$TASKFILE" && printf '%s ' "$_t"
    done
    for _t in $(printf '%s' "$_sent" | grep -oiE "$OBJECT_RE"'[a-z][a-z0-9:_-]*' | grep -oE 'task [a-z][a-z0-9:_-]*$' | awk '{print $2}'); do
      grep -qE "^  ${_t}:" "$TASKFILE" && printf '%s ' "$_t"
    done
  done
}
# <<< DETECTOR END
_bad_disclaim="$(_disclaimed_tasks "$GUIDE")"
[ -z "$_bad_disclaim" ] \
  && ok 'no sentence disclaims a task the Taskfile defines' \
  || bad 'no sentence disclaims a task the Taskfile defines' "disclaimed but SHIPPED: $_bad_disclaim"

# CASE 14b — SELF-PROOF, over the 21 defect phrasings six rounds of review
# found missed.
# A detector that fires on one wording and not its synonyms is a check for
# that wording, not for the class.
_plant="$WORK/g14.md"
for _p in 'The `task plan` target does not exist, so do not look for it.' \
          'There is no `task plan` target yet.' \
          '`task plan` is not implemented.' \
          '`task plan` has not been built yet.' \
          '`task plan` will be added in a later epic.' \
          '`task plan` is unavailable.' \
          'Tearing down is not yet implemented, so `task decommission` is missing.' \
          '`task plan`, which is not implemented, will ship later.' \
          'The `task plan` target, which does not exist, is planned for Epic Z.' \
          '`task approve` is, as of today, not implemented.' \
          'Note that `task decommission` is not implemented.' \
          'As of Epic O, `task decommission` is still missing.' \
          'We will add `task decommission` in a later epic.' \
          'Since `task decommission` is not implemented, use terraform destroy.' \
          'Until Epic P ships, `task approve` is not implemented.' \
          'Because it is new, `task approve` has not been built.' \
          'While we finish Epic O, `task decommission` is missing.' \
          '`task decommission` (which does not exist yet) is planned for later.' \
          'Note that `task approve` — the CI gate — is not implemented.' \
          '`task decommission` (that does not exist yet) is planned for later.' \
          '`task approve` is not yet built.'; do
  # ONE-LINE FIXTURE, NOT A COPY OF THE GUIDE (round-6, performance + rigour).
  # Planting into a 652-line copy made the detector rescan the whole document
  # 27 times, taking a single suite run past 115 SECONDS -- so the stability
  # check that was supposed to prove the SIGPIPE fix could not even complete
  # inside the harness cap. It also muddied attribution: a hit had to be
  # diffed against the guide's own baseline. A fixture containing only the
  # planted sentence has an EMPTY baseline, so any hit is unambiguously the
  # sentence's.
  printf '%s\n' "$_p" > "$_plant"
  [ -n "$(_disclaimed_tasks "$_plant")" ] \
    && ok "SELF-PROOF: caught — $_p" \
    || bad "SELF-PROOF: caught — $_p" 'detector stayed silent'
done

# CASE 14c — NEGATIVE CONTROLS, over the 28 remedy phrasings review found
# false-positiving. These are the shape the guide legitimately uses most.
_plant2="$WORK/g14b.md"
_clean=""   # a one-line fixture has an empty baseline by construction
for _n in 'If the saved plan does not exist yet, run `task plan` first.' \
          'When the resource group is not available, `task up` creates it.' \
          'Because the backend does not exist yet you must run `task backend:bootstrap` first.' \
          'The report is not available until `task output` has been run.' \
          'A saved plan is not available in CI, so the pipeline runs `task plan` itself.' \
          '**`task plan` fails with "the saved plan does not exist"**' \
          'Since the state is empty, `task output` is not available.' \
          'If the backend is local, `task init` is not supported.' \
          'Until you bootstrap the backend, `task plan` is not available.' \
          'Because the plan is stale, `task up` is not supported.' \
          'Run `task plan` first — the saved plan does not exist until you do.' \
          'Remedy: run `task plan` (the saved plan does not exist yet).' \
          '`task policy` fails because the saved plan does not exist.' \
          '`task policy` evaluates the saved plan, which does not exist until you run `task plan`.' \
          '`task up` applies tfplan, which is not available in a fresh checkout.' \
          'The `task up` applies tfplan, which is not available in a fresh checkout.' \
          'The `task plan` writes tfplan, which does not exist.' \
          'This `task approve` reads tfplan, which does not exist yet.' \
          'A `task plan` produces tfplan, which does not exist in a fresh checkout.' \
          'Your `task up` consumes tfplan, which is not available until you plan.' \
          'Run the `task output` step afterwards, which is not available.' \
          'The `task up` applies tfplan target, which is not available in a fresh checkout.' \
          'Run `task output` to read the report, which is not yet implemented for CSV.' \
          '`task approve` reads the plan file (which does not exist before `task plan`).' \
          '`task up` stops when the resource group does not exist.' \
          'Run `task plan` if the saved plan is not yet available.' \
          '`task init` warns that the backend container does not exist.' \
          'After `task plan`, note that remote state is not available offline.'; do
  printf '%s\n' "$_n" > "$_plant2"
  check "NEGATIVE CONTROL: does not fire — $_n" "$(_disclaimed_tasks "$_plant2")" "$_clean"
done

# CASE 14d — THE TRAILING-OBJECT SHAPE, which the first word-order version
# MISSED and OBJECT_RE now catches. It was briefly recorded here as a "known
# miss"; writing that limit down is what made it obvious it was fixable in one
# tight pattern rather than something to live with.
cp "$GUIDE" "$_plant2"; printf '\nWe do not ship `task plan` yet.\n' >> "$_plant2"
[ -n "$(_disclaimed_tasks "$_plant2")" ] \
  && ok 'SELF-PROOF: a trailing-object disclaimer IS caught' \
  || bad 'SELF-PROOF: a trailing-object disclaimer IS caught' 'detector stayed silent'

# ---------------------------------------------------------------------------
# CASE 14e — THE DOCUMENTED RESIDUAL OF THE ROUND-6 F1 TRADE.
# A genuine defect phrased with a CAPABILITY verb after a leading
# subordinator is still missed, because it is grammatically identical to the
# four remedy controls in CASE 14c and no form-based oracle can split them.
# These assert the CURRENT (missing) behaviour on purpose: the day someone
# finds a way to catch them, this case turns RED and that is the prompt to
# update the trade recorded above -- rather than leaving a stale "honest
# limit" that nobody rechecks. The comment near the skip says CASE 14e pins
# this; without these lines that sentence would itself be a false claim.
case_ 14e "the capability-verb residual is MISSED, and that is recorded"
for _r in 'If you are on OpenTofu, `task retain` is not supported.' \
          'When you are in CI, `task approve` is unavailable.' \
          'After the merge, `task approve` is still not available.'; do
  printf '%s\n' "$_r" > "$_plant2"
  check "KNOWN RESIDUAL (capability verb, leading subordinator): $_r" \
    "$(_disclaimed_tasks "$_plant2")" ""
done

# CASE 14f — HARD-WRAPPED PLANTS (round-7 F1, HIGH).
# Every other plant in this file is ONE LINE, which round 6 made structural
# for performance -- and that is exactly what hid the biggest residual in
# the detector for seven rounds. The guide is hard-wrapped (287 of its lines
# sit between 60 and 85 columns), and MEASURED, the item's own canonical
# defect sentence planted GREEN when wrapped and RED when flat, one newline
# apart. A checker built to REPLACE looking could not see the shape the
# document actually uses.
# These plants are deliberately MULTI-LINE so the paragraph-joiner is
# exercised in both directions: a wrapped defect must fire, a wrapped remedy
# must not.
case_ 14f "hard-wrapped sentences are seen, in both directions"
printf 'As of Epic P, the `task decommission` target\nis not implemented and will ship later.\n' > "$_plant"
[ -n "$(_disclaimed_tasks "$_plant")" ] \
  && ok 'WRAPPED defect across two lines IS caught' \
  || bad 'WRAPPED defect across two lines IS caught' 'the joiner is not joining'
printf 'If the saved plan does not exist yet,\nrun `task plan` first.\n' > "$_plant2"
check 'WRAPPED remedy across two lines stays silent' "$(_disclaimed_tasks "$_plant2")" ""
printf '**`task init` fails on the backend**\nThe storage account does not exist yet. Run `task backend:bootstrap`.\n' > "$_plant2"
check 'a BOLD heading is not joined to the sentence under it' "$(_disclaimed_tasks "$_plant2")" ""

# CASE 14g — THE THREE STRUCTURAL JOINERS ROUND 8 MEASURED (round-8 F1/F2/F3).
# All three were REGRESSIONS INTRODUCED BY ROUND 7's own fix, which is the
# sixth time a rebuild of this detector fixed one direction and broke
# another. They are pinned here rather than described, so the seventh time
# turns a case RED instead of needing another reviewer to find it.
#   F1 the joiner passed `>` lines through UNJOINED, so the round-7 defect
#      survived inside every blockquote -- including the 23-line KNOWN
#      LIMITATION block in §9, which is hard-wrapped prose and already
#      carries exactly the kind of deferral claim this case polices.
#   F2 no list rule existed, so two ADJACENT BULLETS were joined into one
#      "sentence" and a task in the first fired against a disclaimer in the
#      second. A NEW false-positive class, created by the catch-all join.
#   F3 the `, which` proximity bound counted WORDS and a backticked noun
#      contributes none, so "`task policy` evaluates `tfplan`, which does
#      not exist" re-admitted the exemption round 7 had just removed -- on
#      this guide's dominant style, where objects are backticked.
# EVERY TOKEN OF THE TWO WORD LISTS IS PINNED (round-11 F1). The round-10
# fix introduced 28 literal tokens -- 8 determiners and 20 noun heads -- and
# 26 of them had NO assertion: shrinking the allowlist to `(target|task)` or
# the determiners to `(the)` left the suite at 122/122. Both mutants are
# NON-equivalent (`Your `task up` target, ...` fires shipped, silent under
# the determiner mutant), so this was new surface from the diff with zero
# coverage -- R-30's "derive the mutation list from the DIFF", and the THIRD
# consecutive round to catch a fixture-distinctness hole on an axis the
# previous round's fix created. Looping is cheaper than 28 hand-written
# plants and leaves nothing to go stale: delete any one token and AT LEAST
# its own assertion turns RED. Not exactly one, and the exception is
# worth naming (round-12 F4): the two loops share a fixture value on the
# axis they are not testing -- the determiner loop hardcodes the head
# `target`, the head loop hardcodes the determiner `the` -- so removing
# `the` reds 24 and removing `target` reds 12. Coverage is unaffected
# (all 28 proven live by a 28-run sweep); only the granularity differs.
case_ 14h "every determiner and every noun head in the relative-clause allowlist is exercised"
for _d in the a an this that its our your; do
  printf '%s\n' "$_d \`task decommission\` target, which is not implemented, ships later." > "$_plant"
  [ -n "$(_disclaimed_tasks "$_plant")" ] \
    && ok "determiner '$_d' exempts an appositive" \
    || bad "determiner '$_d' exempts an appositive" 'this token of the determiner list is dead'
done
for _h in target task step command wrapper script gate section subcommand alias \
          helper recipe rule job stage targets tasks steps commands scripts; do
  printf '%s\n' "The \`task decommission\` $_h, which is not implemented, ships later." > "$_plant"
  [ -n "$(_disclaimed_tasks "$_plant")" ] \
    && ok "noun head '$_h' exempts an appositive" \
    || bad "noun head '$_h' exempts an appositive" 'this token of the noun allowlist is dead'
done

# CASE 14i — THE PRECISION RESIDUAL OF THE NOUN ALLOWLIST (round-12 F1).
# These assert the CURRENT (firing) behaviour on purpose, exactly as CASE
# 14e pins its own trade: a verb phrase whose object is an allowlisted noun
# is indistinguishable in form from an appositive, so the exemption applies
# and the sentence is reported. Recording them as assertions rather than as
# prose means the day someone finds a real verb/noun discriminator, this
# case turns RED and prompts an update to residual 5g -- instead of leaving
# a stale "honest limit" nobody rechecks, which is the failure mode this
# file has hit three times on this one rule.
case_ 14i "the verb-phrase-with-allowlisted-object residual is MEASURED, and that is recorded"
for _v in 'The `task up` spawns scripts, which is not implemented.' \
          'The `task up` runs commands, which does not exist.' \
          'The `task plan` writes targets, which does not exist.' \
          'The `task up` invokes script, which does not exist.' \
          'The `task policy` evaluates rule, which does not exist.' \
          'A `task up` emits steps, which are not implemented.'; do
  printf '%s\n' "$_v" > "$_plant2"
  [ -n "$(_disclaimed_tasks "$_plant2")" ] \
    && ok "KNOWN RESIDUAL (verb + allowlisted object FIRES): $_v" \
    || bad "KNOWN RESIDUAL (verb + allowlisted object FIRES): $_v" 'it no longer fires -- update residual 5g'
done


# FALSIFIABILITY, DERIVED NOT ASSERTED (round-10 F2): this case runs 17
# assertions, of which 15 are killed by at least one of 13 structural
# mutants. The 2 that are not, named rather than counted:
#   - "WRAPPED remedy inside a blockquote stays silent" is a NEGATIVE
#     control; no structural mutant of the JOINER can make it fire, so it
#     guards the over-firing direction and is not evidence for the joiner.
#   - the numbered-list assertion is an EQUIVALENT MUTANT, labelled at its
#     own call site.
# A METHOD NOTE WORTH MORE THAN THE FIGURE: the first attempt to revert the
# noun-head rule produced an INVALID mutant, not a passing one. Dropping the
# group renumbered the captures, `\6` became an invalid backreference, sed
# ERRORED, and the whole rule went inert -- which SILENCES rather than
# over-fires, so it read as "assertion not falsifiable". A mutant that
# crashes proves nothing; it has to be legal enough to reach the assertion.
# The valid revert (round 9's rule with `\5`) kills exactly 7: the six
# determiner-prefixed 14c controls (there are SEVEN; the round-9 revert
# kills six, the seventh having three intervening words, which exceeds
# that rule's `{0,2}`) plus the clause-referring 14g assertion.
case_ 14g "blockquotes join, list items do not, and the relative-clause bound counts backtick spans"
# --- F1: a quote run is prose; the marker must not stop the joiner ---
printf '> The `task decommission` target\n> is not implemented yet.\n' > "$_plant"
[ -n "$(_disclaimed_tasks "$_plant")" ] \
  && ok 'WRAPPED defect inside a blockquote IS caught' \
  || bad 'WRAPPED defect inside a blockquote IS caught' 'the joiner stops at the > marker'
printf '> If the saved plan does not exist yet,\n> run `task plan` first.\n' > "$_plant2"
check 'WRAPPED remedy inside a blockquote stays silent' "$(_disclaimed_tasks "$_plant2")" ""
printf 'Run `task plan` first.\n>\n> The `task approve` target is not implemented.\n' > "$_plant"
[ -n "$(_disclaimed_tasks "$_plant")" ] \
  && ok 'a blockquote STARTING a run is still examined' \
  || bad 'a blockquote STARTING a run is still examined' 'detector stayed silent'
# A quote boundary ENDS a paragraph: prose must not be joined ACROSS it, or
# the fix re-creates F2's merge in a different costume.
printf 'Run `task plan` first\n> and `task decommission` is not implemented.\n' > "$_plant2"
check 'prose is not joined ACROSS a quote boundary' "$(_disclaimed_tasks "$_plant2")" "decommission "
# --- F2: adjacent list items are separate claims ---
printf -- '- `task decommission` names the set\n- the firewall path is not yet implemented\n' > "$_plant2"
check 'two ADJACENT BULLETS are not merged into one sentence' "$(_disclaimed_tasks "$_plant2")" ""
# AN EQUIVALENT MUTANT, LABELLED AS ONE (round-9 F3, which confirmed by
# execution a suspicion I had raised about my own test): this passes even
# with the ENTIRE list rule deleted, because the `s/\. /.\n/g` sentence
# splitter already cuts at "1. " and "2. ". It is NOT evidence for the list
# rule -- only the DASH form above pins that -- and R-30 requires an
# equivalent mutant be recorded as such rather than counted as coverage.
# It is kept because the BEHAVIOUR is still worth pinning; it is simply not
# attributable to the rule it sits beside.
printf -- '1. `task approve` renders the rows\n2. the egress path is not yet implemented\n' > "$_plant2"
check 'two ADJACENT NUMBERED items are not merged (EQUIVALENT MUTANT: the `. ` splitter carries this, not the list rule)' "$(_disclaimed_tasks "$_plant2")" ""
# --- F4 (round 9): the joiner must survive NESTED quotes and QUOTED fences ---
# Round 8's fix stripped ONE level with a single sub() and tested the fence
# on $0, so a quoted fence never toggled (quoted CODE joined as prose) and a
# nested-quote bullet kept a marker, putting F2's merge straight back.
printf '%s\n' '> Run this:' '> ```' '> task decommission' '> ```' '> The egress path is not yet implemented.' > "$_plant2"
check 'a fence INSIDE a blockquote is still code, not prose' "$(_disclaimed_tasks "$_plant2")" ""
printf '%s\n' '> > - `task decommission` names the set' '> > - the firewall path is not yet implemented' > "$_plant2"
check 'bullets in a NESTED quote are still two claims' "$(_disclaimed_tasks "$_plant2")" ""
# ...but a bullet that WRAPS is still one sentence, or the flush trades F2
# for a fresh copy of F1.
printf -- '- The `task decommission` target\n  is not implemented yet.\n' > "$_plant"
[ -n "$(_disclaimed_tasks "$_plant")" ] \
  && ok 'a WRAPPED bullet is still joined to its continuation' \
  || bad 'a WRAPPED bullet is still joined to its continuation' 'the list flush went too far'
# --- F3: the relative-clause bound must count backtick spans, not words ---
for _n in '`task policy` evaluates `tfplan`, which does not exist until you run `task plan`.' \
          '`task lint` reads `input.yaml`, which does not exist in a fresh checkout.' \
          '`task policy` evaluates `tfplan` (which does not exist until you plan).'; do
  printf '%s\n' "$_n" > "$_plant2"
  check "NEGATIVE CONTROL: a BACKTICKED object does not re-admit the exemption — $_n" \
    "$(_disclaimed_tasks "$_plant2")" ""
done
# The exemption itself must SURVIVE for a real appositive, at zero, one and
# two intervening words -- round 7 admitted only one, so a two-word
# appositive was a silent miss in the opposite direction.
for _p in '`task decommission`, which is not implemented, ships later.' \
          'The `task decommission` target, which is not implemented, ships later.'; do
  printf '%s\n' "$_p" > "$_plant"
  [ -n "$(_disclaimed_tasks "$_plant")" ] \
    && ok "SELF-PROOF: appositive exemption survives — $_p" \
    || bad "SELF-PROOF: appositive exemption survives — $_p" 'the proximity bound is too tight'
done
# THE TWO-WORD APPOSITIVE, WHICH ROUND 8 ASKED FOR AND I WRONGLY CALLED
# IRREDUCIBLE (round-9 F2). My premise was right -- widening the gap to two
# words DOES break CASE 14c's "`task up` applies tfplan, which is not
# available ..." -- but the conclusion did not follow: no word COUNT
# separates them, and a DETERMINER ANCHOR does. "The|a|this|its ... `task x`
# <up to two words>, which" is a noun phrase; "applies tfplan" is a verb with
# its object and has no determiner. Adopting it CAUGHT the appositive with
# 0 CASE 14c controls firing, and restricting the bare (no-determiner)
# rule to ZERO intervening words then silenced the adverb case too.
printf '%s\n' 'The `task decommission` Taskfile target, which is not implemented, ships later.' > "$_plant"
[ -n "$(_disclaimed_tasks "$_plant")" ] \
  && ok 'a TWO-WORD appositive after a determiner IS caught' \
  || bad 'a TWO-WORD appositive after a determiner IS caught' 'the determiner rule is not firing'
printf '%s\n' 'Run `task output` afterwards, which is not yet implemented for CSV.' > "$_plant2"
check 'a one-word ADVERB with NO determiner no longer exempts' \
  "$(_disclaimed_tasks "$_plant2")" ""
# ROUND 9's DISCLOSED PRICE, WHICH ROUND 10 THEN ELIMINATED. Round 9's
# determiner rule allowed ANY two words between the task and the comma, so a
# clause-referring `which` fired -- recorded here as residual 5d and accepted.
# Round 10 found the SAME looseness re-admitted the verb+object shape
# round-7 F2 exists to reject ("The `task up` applies tfplan, which ..." --
# one determiner defeats the control), which made "FP count unchanged" FALSE.
# Requiring a noun head FROM A CLOSED 20-WORD LIST closes both at once for
# the shapes measured so far: the appositives this guide uses end in one
# ("Taskfile target"), and a verb phrase whose object is OUTSIDE the list
# does not ("applies tfplan", "task hangs"). 5d is FIXED, not traded.
# THE QUALIFIER "OUTSIDE THE LIST" IS LOAD-BEARING (round-12 F1): a verb
# phrase whose object happens to BE one of the twenty is exempted exactly
# like an appositive -- "The `task up` runs commands, which does not exist"
# FIRES. Six measured phrasings are pinned below and recorded as 5g. The
# unqualified wording was the THIRD overclaim about this one rule, after
# "FP count unchanged" (retracted at round 10) and "an appositive ends in a
# noun" (corrected at round 11); each was true of the examples in front of
# me and false on the axis I had not probed.
# STATED THAT WAY ON PURPOSE (round-11 F3): this read "requiring a NOUN HEAD
# (an appositive ends in a noun)", which is FALSE -- the rule cannot
# recognise a noun, only the twenty it was given, and the difference is a
# MEASURED recall cost now recorded as residual 5f. The stronger wording
# would repeat the "FP count unchanged" sentence round 10 had to retract.
printf '%s\n' 'The `task up` task hangs, which is not supported.' > "$_plant2"
check 'a clause-referring `which` after a VERB phrase does not exempt' \
  "$(_disclaimed_tasks "$_plant2")" ""

# =============================================================================
# CASE 14j — THE RESIDUALS ARE HARMLESS ONLY WHILE THE GUIDE CONTAINS NONE OF
# THEM, AND THAT IS NOW DERIVED RATHER THAN ASSERTED (R-48).
# =============================================================================
# Residuals 5c, 5e, 5f, 5g and 5h are all shapes this detector CANNOT SEE, each
# parked on the same sentence: "0 live instances in the guide (derived)". A
# derivation that happened once, by hand, in a terminal nobody kept is exactly
# the evidence this repo keeps finding stale -- and it cannot be checked by the
# detector itself, because the whole point is that these shapes slip past it.
#
# THE MECHANISM: build a deliberately WIDENED copy of the detector -- any word
# as the appositive head instead of the closed twenty, any non-space token in
# the modifier slot instead of `[A-Za-z]+` -- and run both over the guide. The
# widened one catches a superset by construction. If it finds nothing the
# shipped one does not, the parked residuals have no live instance, today, by
# measurement. The day someone writes one, this goes RED and the residual stops
# being free.
case_ 14j "the parked residuals have no live instance in the guide"
_DET="$WORK/det.sh"; _DET_WIDE="$WORK/det_wide.sh"
awk '/^# >>> DETECTOR BEGIN/{f=1;next} /^# <<< DETECTOR END/{f=0} f' "$0" > "$_DET"
[ -s "$_DET" ] \
  && ok 'the detector can be extracted between its markers' \
  || bad 'the detector can be extracted between its markers' 'the markers are gone or renamed'
# 5f widened: the CLOSED 20-word head list becomes any word.
# 5h widened: the modifier slot takes any non-space token.
sed -E -e 's/\(target\|task\|step\|command\|wrapper\|script\|gate\|section\|subcommand\|alias\|helper\|recipe\|rule\|job\|stage\|targets\|tasks\|steps\|commands\|scripts\)/([A-Za-z]+)/g' \
       -e 's/\(\[\[:space:\]\]\+\[A-Za-z\]\+\)\?/([[:space:]]+[^[:space:]]+)?/g' \
       "$_DET" > "$_DET_WIDE"
cmp -s "$_DET" "$_DET_WIDE" \
  && bad 'the widening actually changes the detector' 'the sed matched nothing -- the regexes were respelled' \
  || ok 'the widening actually changes the detector'

_run_det() {  # _run_det <detector-file> <target-file>
  ( set +u; . "$1" >/dev/null 2>&1; _disclaimed_tasks "$2" )
}
_SHIPPED_FINDS="$(_run_det "$_DET" "$GUIDE" | sort -u)"
_WIDE_FINDS="$(_run_det "$_DET_WIDE" "$GUIDE" | sort -u)"
_EXTRA="$(comm -13 <(printf '%s\n' "$_SHIPPED_FINDS") <(printf '%s\n' "$_WIDE_FINDS") | tr -d ' ')"
[ -z "$_EXTRA" ] \
  && ok 'a WIDENED detector finds nothing in the guide that the shipped one misses' \
  || bad 'a WIDENED detector finds nothing in the guide that the shipped one misses' \
        "live residual instance(s): $_EXTRA"

# AND THE COMPARISON CAN GO RED, which is the half that makes it evidence. A
# 5f-shaped sentence -- a legitimate appositive whose head is OUTSIDE the
# twenty -- is planted in a COPY of the guide. The widened detector must see
# it and the shipped one must not; if BOTH see it the plant is not testing 5f,
# and if NEITHER does the comparison is vacuous.
_PLANTED="$WORK/guide_planted.md"
cp "$GUIDE" "$_PLANTED"
printf '\nThe `task decommission` Taskfile workflow, which is not implemented, ships later.\n' >> "$_PLANTED"
_P_SHIPPED="$(_run_det "$_DET" "$_PLANTED" | sort -u)"
_P_WIDE="$(_run_det "$_DET_WIDE" "$_PLANTED" | sort -u)"
case "$_P_SHIPPED" in
  *decommission*) bad 'the planted 5f shape is INVISIBLE to the shipped detector' 'it was caught, so this plant does not test 5f' ;;
  *) ok 'the planted 5f shape is INVISIBLE to the shipped detector' ;;
esac
case "$_P_WIDE" in
  *decommission*) ok 'and the WIDENED detector sees it -- so the comparison can go red' ;;
  *) bad 'and the WIDENED detector sees it -- so the comparison can go red' 'the widening does not reach this shape' ;;
esac

# =============================================================================
# CASE 14l — THE RECALL AND PRECISION LEDGER, GATED INSTEAD OF WRITTEN DOWN.
# =============================================================================
# Residual 5f carried "19 heads probed, 6 caught, 13 MISSED" and 5h carried
# "three shapes go SILENT -> FIRES", both as prose. R-48 re-derived them and
# both held -- but a figure nothing asserts goes stale the moment someone
# widens the list, and the row beside them had ALREADY drifted (5c's count of
# the guide's wholly-bold lines). So they are pinned here and deleted there.
#
# THIS IS A RATCHET, NOT A FREEZE. Widening the twenty is the stated fix if a
# legitimate appositive with another head ever appears; doing so turns this
# RED, which is the point -- the change becomes deliberate and the ledger gets
# updated with it, instead of a comment quietly ceasing to be true.
case_ 14l "the closed head list's measured recall and precision costs"
_HEADS_IN='target task command subcommand step stage'
_HEADS_OUT='entrypoint pipeline workflow routine procedure phase hook action shortcut report verb invocation flow'
_caught=''; _missed=''
for _h in $_HEADS_IN $_HEADS_OUT; do
  printf '%s\n' "The \`task decommission\` Taskfile $_h, which is not implemented, ships later." > "$WORK/head_probe.md"
  if [ -n "$(_run_det "$_DET" "$WORK/head_probe.md")" ]; then _caught="$_caught $_h"; else _missed="$_missed $_h"; fi
done
check '5f: exactly the allowlisted heads are CAUGHT' "$(echo $_caught)" "$(echo $_HEADS_IN)"
check '5f: and exactly the probed others are MISSED' "$(echo $_missed)" "$(echo $_HEADS_OUT)"

# 5h: the three shapes the character-class widening flips. Pinned in BOTH
# directions, because "silent today" alone would also pass against a detector
# that is silent on everything.
_5h_silent=0; _5h_fires=0
while IFS= read -r _s; do
  [ -n "$_s" ] || continue
  printf '%s\n' "$_s" > "$WORK/mod_probe.md"
  [ -z "$(_run_det "$_DET" "$WORK/mod_probe.md")" ] && _5h_silent=$((_5h_silent + 1))
  [ -n "$(_run_det "$_DET_WIDE" "$WORK/mod_probe.md")" ] && _5h_fires=$((_5h_fires + 1))
done <<'MODSHAPES'
The `task decommission` post-apply step, which is not implemented, ships later.
The `task decommission` `delete` step, which is not implemented, ships later.
The `task plan` `tfplan` target, which is not implemented, ships later.
MODSHAPES
check '5h: all three modifier shapes are SILENT as shipped' "$_5h_silent" "3"
check '5h: and all three FIRE once the modifier slot is widened' "$_5h_fires" "3"


# =============================================================================
# CASE 14k — THE TWO STRUCTURAL RESIDUALS, 5c AND 5e, GATED THE SAME WAY.
# =============================================================================
# Neither is visible to the detector at all: 5c is a sentence SPLIT by a
# wholly-bold line, 5e an unquoted line continuing a quoted paragraph. Both
# were parked on a hand-derived "0 live instances", and 5c carried a count of
# the guide's wholly-bold lines that HAD ALREADY DRIFTED when R-48 re-derived
# it. The count is gone -- it was never the claim -- and the claim is gated.
case_ 14k "the structural residuals 5c and 5e have no live instance either"
_mid_sentence_bold() {  # <file> -> wholly-bold lines preceded by a NON-BLANK line
  awk 'prev != "" && /^\*\*.*\*\*$/ { print NR": "$0 } { prev = $0 }' "$1"
}
_lazy_continuation() {  # <file> -> unquoted lines continuing a quoted paragraph
  awk '/^>/ { q = 1; next } /^[[:space:]]*$/ { q = 0; next } q == 1 { print NR": "$0 } { q = 0 }' "$1"
}
_MIDB="$(_mid_sentence_bold "$GUIDE")"
[ -z "$_MIDB" ] \
  && ok '5c: no wholly-bold line in the guide splits a sentence' \
  || bad '5c: no wholly-bold line in the guide splits a sentence' "$_MIDB"
_LAZY="$(_lazy_continuation "$GUIDE")"
[ -z "$_LAZY" ] \
  && ok '5e: no unquoted line continues a quoted paragraph' \
  || bad '5e: no unquoted line continues a quoted paragraph' "$_LAZY"
# NON-VACUITY, for both. A scan that cannot find what it is looking for passes
# on every input, which is the shape of a guard that guards nothing.
_PL="$WORK/struct_plant.md"
printf 'A sentence that runs\n**wholly bold**\nacross three lines.\n' > "$_PL"
[ -n "$(_mid_sentence_bold "$_PL")" ] \
  && ok 'and the 5c scan finds a planted mid-sentence bold line' \
  || bad 'and the 5c scan finds a planted mid-sentence bold line' 'the scan is vacuous'
printf '> a quoted paragraph\nan unquoted continuation\n' > "$_PL"
[ -n "$(_lazy_continuation "$_PL")" ] \
  && ok 'and the 5e scan finds a planted lazy continuation' \
  || bad 'and the 5e scan finds a planted lazy continuation' 'the scan is vacuous'


# CASE 15 — THE DECOMMISSION PROCEDURE (round-2 F4). CLAUDE.md requires the
# guide to cover "lifecycle (create / decommission / retain) AND the
# `decommission` task" (AC-10). It had two table cells and no procedure, while
# `retain` had a four-step block and five paragraphs of caveats -- and the two
# operator-critical facts the SCRIPT prints at runtime had reached no document
# at all. An operator planning a CI teardown reads the guide, not the script,
# and would have met the whole-plan semantics mid-run.
case_ 15 "the guide documents the decommission PROCEDURE, not just the task name"
DECOM_SECTION="$(awk '/^### 9a\./{f=1} f&&/^### /&&!/^### 9a\./{exit} f' "$GUIDE")"
[ -n "$DECOM_SECTION" ] \
  && ok 'the guide has a decommission subsection (### 9a)' \
  || bad 'the guide has a decommission subsection (### 9a)' 'AC-10 requires the decommission task to be covered'
for frag in 'task decommission' '--dry-run' 'lifecycle' 'delete: true'; do
  grep -qF -- "$frag" <<<"$DECOM_SECTION" \
    && ok "§9a carries \`$frag\`" \
    || bad "§9a carries \`$frag\`" 'the procedure is incomplete without it'
done
# THE TWO CAVEATS THE SCRIPT PRINTS MUST ALSO BE IN THE DOCUMENT. These are the
# ones that change what an operator does: the run is a full converge, and an
# unattended teardown is refused without confirmDestroy.
grep -qiE 'WHOLE plan' <<<"$DECOM_SECTION" \
  && ok '§9a warns that the WHOLE plan is applied, not only the deletions' \
  || bad '§9a warns that the WHOLE plan is applied, not only the deletions' 'operator meets this mid-run otherwise'
grep -qF 'confirmDestroy' <<<"$DECOM_SECTION" \
  && ok '§9a says an unattended teardown needs confirmDestroy' \
  || bad '§9a says an unattended teardown needs confirmDestroy' 'a CI teardown would fail unexplained'

# ---------------------------------------------------------------------------
# CASE 16 — O-07 (PRD R-8): the guide documents the RETAINED RESOURCES report
# section, and ORACLES ITS QUOTED STRINGS AGAINST THE REAL scripts/report.sh.
#
# WHY ORACLE RATHER THAN GREP FOR PROSE. A guide that merely *mentions* retain
# passes any keyword test while describing output the script does not produce.
# §8 already drifted once this way: it said the report "prints the JSON first,
# then a blank line, then a human-readable table" -- complete when written, and
# silently wrong the moment O-07 added a third section. The fix is to derive
# the expected strings from report.sh itself, so the next format change breaks
# this test instead of quietly falsifying the document.
# ---------------------------------------------------------------------------
case_ 16 "§8a documents the RETAINED RESOURCES section, oracled against report.sh"

RETAIN_SECTION="$(awk '/^### 8a\./{f=1} f&&/^## /{exit} f' "$GUIDE")"
[ -n "$RETAIN_SECTION" ] \
  && ok 'the guide has a retained-resources subsection (### 8a)' \
  || bad 'the guide has a retained-resources subsection (### 8a)' 'R-8 requires the report surface to be documented'

# THE ORACLE: the section header the guide quotes must be the one report.sh
# actually emits. Extracted from the script, not retyped here.
# ANCHORED ON THE `echo` THAT EMITS IT, NOT ON THE FIRST OCCURRENCE OF THE
# WORDS. The old form, `grep -oE 'RETAINED RESOURCES[^"]*'`, matched the
# FIRST line in scripts/report.sh containing that phrase -- which, the moment
# round 20 added a COMMENT mentioning "the entire `RETAINED RESOURCES`
# section", became the comment rather than the header. Measured: n09 went
# 197/1 with the diagnostic "expected [RETAINED RESOURCES` section missing
# -- clause 2 and clause 3 together, and]". An oracle that reads prose it was
# never meant to read is one comment away from failing on correct bytes, and
# this one failed on a correct guide. The emitted line is what matters, so
# the extraction keys on `echo "` and strips it.
# LINE-ANCHORED, AND SELF-PROVEN NON-TRIVIAL. ROUND-21 FINDING 3.
# Round 20 re-anchored this on `echo "` after a comment shadowed the header
# and a CORRECT guide scored 197/1. That fix made the failure direction
# WORSE, not better: `grep -oE 'echo "RETAINED RESOURCES[^"]*'` still has no
# LINE anchor, so a comment merely CONTAINING `echo "RETAINED RESOURCES"`
# matches, wins on `head -1`, and the oracle collapses to the bare phrase
# `RETAINED RESOURCES` -- which matches almost any header. MEASURED: with
# such a comment present, rewording the real header to "levels still running
# in Azure" left the round-13 F1 pin in
# CASE 22 in tests/test_o07_retained.sh fully defeated.
# "One comment away from failing on correct bytes" became "one comment away
# from PASSING on wrong bytes". A vacuous oracle is worse than a brittle one,
# because the brittle one tells you.
# Two changes, because the anchor alone would not have caught this class:
# the match must start the line, AND the extracted header must be LONGER
# than the bare phrase, which is what makes a collapsed extraction loud.
REPORT_HEADER="$(grep -oE '^[[:space:]]*echo "RETAINED RESOURCES[^"]*' scripts/report.sh | sed -n '1p' | sed 's/^[[:space:]]*echo "//')"
[ -n "$REPORT_HEADER" ] \
  && ok 'SELF-PROOF: a RETAINED header was extracted from scripts/report.sh' \
  || bad 'SELF-PROOF: a RETAINED header was extracted from scripts/report.sh' 'the oracle is empty, so the next assertion would be vacuous'
# ...AND IS NOT THE BARE PHRASE (ROUND-21 F3).
[ "$REPORT_HEADER" != "RETAINED RESOURCES" ] && [ "${#REPORT_HEADER}" -gt 25 ] \
  && ok "SELF-PROOF: the extracted header is the FULL line, not the bare phrase (${#REPORT_HEADER} chars)" \
  || bad 'SELF-PROOF: the extracted header is the FULL line, not the bare phrase' "a comment shadowed it; got [$REPORT_HEADER]"
grep -qF -- "$REPORT_HEADER" <<<"$RETAIN_SECTION" \
  && ok '§8a quotes report.sh'"'"'s ACTUAL section header verbatim' \
  || bad '§8a quotes report.sh'"'"'s ACTUAL section header verbatim' "guide drifted from the script: expected [$REPORT_HEADER]"

# The RETAIN WAS values are the whole point of the column: they tell the
# operator which retains the plan-time advisory will and will not mention.
# `STATED DEPLOYED` joined them at E-2 and is pinned here for the reason
# round-2 F3 found: the guide shipped a sentence narrowing the advisory to the
# stated retains, which AC-8 explicitly rejects, and nothing in this suite
# could tell. Pinning the LABEL does not pin that sentence -- what it does is
# make the third row kind undeletable, so the next rewrite cannot quietly go
# back to a two-label world.
# BOUND ONCE, READ TWICE (R-63's idiom, applied here by R-65). These two
# strings are asserted PRESENT on a well-formed §8a below and ABSENT from the
# malformed render further down. Spelling them separately in the two places is
# what made the absence assertion vacuous: a typo in the negative copy left it
# passing forever, and nothing compared the two spellings. `RETAIN WAS` is
# pulled OUT of the loop below for this reason -- inside it the subject is
# `$frag`, which no reader of this file, human or otherwise, can resolve.
P_RETAIN_WAS='RETAIN WAS'
P_LAST_APPLY='last apply'

for frag in 'deliberate' 'implied' 'STATED DEPLOYED'; do
  grep -qF -- "$frag" <<<"$RETAIN_SECTION" \
    && ok "§8a carries \`$frag\`" \
    || bad "§8a carries \`$frag\`" 'without it the two row kinds are indistinguishable to a reader'
done
grep -qF -- "$P_RETAIN_WAS" <<<"$RETAIN_SECTION" \
  && ok '§8a carries the RETAIN WAS label' \
  || bad '§8a carries the RETAIN WAS label' 'without it the two row kinds are indistinguishable to a reader'

# R-8'"'"'s actual harm, not merely the fact of retention.
grep -qiE 'billing|costing money|cost' <<<"$RETAIN_SECTION" \
  && ok '§8a says retained resources keep costing money' \
  || bad '§8a says retained resources keep costing money' 'R-8 names cost as the harm'

# THE CAVEAT THAT CHANGES WHAT AN OPERATOR DOES. `terraform output` reads
# STATE, so an unapplied edit does not appear. retain.sh had to switch to
# `terraform console` for exactly this reason (O-03).
grep -qiE "$P_LAST_APPLY" <<<"$RETAIN_SECTION" \
  && ok '§8a warns the section reflects the LAST APPLY, not unapplied edits' \
  || bad '§8a warns the section reflects the LAST APPLY, not unapplied edits' 'operator would read a stale section as current'

# ---------------------------------------------------------------------------
# ROUND-13 FINDING 1 -- §8a TOLD THE OPERATOR THEY WOULD NEVER SEE THIS
# SECTION, AND BOTH SHIPPED INPUTS RENDER IT.
# The sentence read "So on an ordinary run you will never see it". A bare
# `enabled: false` resolves to create:false/delete:false, which lifecycle.tf
# names intent "retain", so inputs/input.example.yaml (egress, dnsResolver)
# and inputs/input.minimal.yaml (egress, bastion, access, dnsResolver) all
# land in `retained_resources`. The guide was also contradicted by its own
# later paragraph ("`enabled: false` is how most levels are switched off, so
# an advisory that fired on it would fire on nearly every ordinary config")
# and by the "IT DOES NOT RETAIN" note in inputs/input.example.yaml.
#
# DERIVED, NOT RETYPED: the level names below come from the shipped YAML, so
# editing inputs/input.example.yaml without touching §8a fails here.
# ROUND-14 FINDING 3 -- THE FIRST VERSION OF THIS ORACLE ASSERTED THE WRONG
# PROPERTY, AND THE REVIEWER MEASURED IT.
# It checked that each DERIVED level name appears SOMEWHERE in §8a. Measured:
# flipping `bastion` to `enabled: false` in inputs/input.example.yaml makes
# §8a's "retains `egress` and `dnsResolver`" FALSE, and n09 still scored
# 193/0 -- because `bastion` already appears in §8a's fenced sample block.
# Only a name absent from the whole subsection (`network`) failed it. That is
# round-9 F5's shape ("appears SOMEWHERE in the guide") reintroduced in the
# test written to close a documentation-drift finding. The `input.minimal.yaml`
# list was retyped with no derivation at all.
# NOW: the SET the guide attributes to each file must EQUAL the SET derived
# from that file. Set equality is the property the sentence actually claims.
# ROUND-15 FINDING 2 -- THE DERIVATION WAS A PROXY FOR THE RESOLVER, NOT THE
# RESOLVER, SO THE SET-EQUALITY FIX WAS FALSIFIABLE IN ITS OWN TERMS.
# It was one awk line matching `^  enabled: false`. Measured by the reviewer:
# adding `lifecycle: {create: false, delete: false}` under `bastion` in
# inputs/input.example.yaml makes that level retain -- DELIBERATELY, so it
# also fires the plan-time advisory -- §8a's claim goes false, and this suite
# scored 193/0. The converse escapes too: `enabled: false` with
# `lifecycle: {delete: true}` is DECOMMISSION and the proxy counted it.
# That is round-14 F3's shape one layer down: the instance was fixed (SETS
# instead of "appears somewhere") and the class -- a derivation that is not
# the thing it derives -- was left open.
# tests/derive_retained.py implements `local._lifecycle_pairs`'s precedence
# and carries a --selftest pinned against committed fixtures; it is run as the
# first assertion here so a drifted resolver fails LOUDLY rather than
# silently weakening every comparison below it.
python3 tests/derive_retained.py --selftest >/dev/null 2>&1 \
  && ok 'SELF-PROOF: tests/derive_retained.py passes its own selftest, so the derivation below is trustworthy' \
  || bad 'SELF-PROOF: tests/derive_retained.py passes its own selftest' 'the resolver copy has drifted from lifecycle.tf -- every set comparison below is unsafe'
derive_retained() {   # $1 = a shipped input file -> sorted, space-separated names
  python3 tests/derive_retained.py --names "$1"
}
EX_DERIVED="$(derive_retained inputs/input.example.yaml)"
MIN_DERIVED="$(derive_retained inputs/input.minimal.yaml)"
# ROUND-16 FINDING 4 -- THE ORACLE WAS ENFORCING THE WRONG VOCABULARY.
# `local.retained_levels` is keyed by MODULE name, so the report's LEVEL
# column, the advisory, the `retained_resources` output and
# `scripts/retain.sh`'s `module.<name>` all say `remote_dns`, while the config
# the operator edits says `dnsResolver`. The word `remote_dns` appeared
# NOWHERE in the guide, and §8a contradicted itself: its own `terraform
# console` recipe two screens later prints `remote_dns`. Because the
# derivation emitted YAML keys, this oracle REQUIRED the wrong spelling.
# §8a must now carry BOTH, so these assert both.
EX_MODULES="$(python3 tests/derive_retained.py --modules inputs/input.example.yaml)"
MIN_MODULES="$(python3 tests/derive_retained.py --modules inputs/input.minimal.yaml)"
[ -n "$EX_MODULES" ] && [ "$EX_MODULES" != "$EX_DERIVED" ] \
  && ok 'SELF-PROOF: the module spelling really differs from the config spelling (else this asserts nothing)' \
  || bad 'SELF-PROOF: the module spelling really differs from the config spelling' "modules=[$EX_MODULES] yaml=[$EX_DERIVED]"
# ROUND-17 FINDING 2 -- THIS ASSERTED "APPEARS SOMEWHERE IN §8a", WHICH IS
# EXACTLY THE PROPERTY ROUND-14 F3 RULED INSUFFICIENT AND REPLACED WITH SET
# EQUALITY FIFTEEN LINES BELOW, FOR THE OTHER SPELLING.
# Measured: deleting `bastion` from §8a's module enumeration leaves the
# sentence FALSE -- input.minimal.yaml does retain bastion and the report does
# print it -- and both suites stayed GREEN, because `bastion` still occurs in
# §8a's fenced sample. The fix for one spelling was not carried to the other
# in the same commit that introduced it: this item's signature defect, now in
# its seventh round. SET EQUALITY, the same shape `claimed_for` already uses.
# The guide hard-wraps, so flatten once, HERE, before any helper reads it.
# (It used to be defined between the two helpers, so `claimed_modules_for`
# ran against an UNSET variable and returned empty -- and the SELF-PROOF
# added in the same breath is what caught it, which is the argument for
# putting a self-proof on every extraction.)
SEC_FLAT="$(printf '%s' "$RETAIN_SECTION" | tr '\n' ' ' | tr -s ' ')"
claimed_modules_for() {   # $1 = the yaml basename as §8a spells it
  sed "s/.*report spelling for \`inputs\/$1\`: //; s/\..*//" <<<"$SEC_FLAT" \
    | grep -o '`[a-z_][a-z0-9_]*`' | tr -d '`' | sort -u | tr '\n' ' ' | sed 's/ $//'
}
EX_MOD_CLAIMED="$(claimed_modules_for 'input\.example\.yaml')"
MIN_MOD_CLAIMED="$(claimed_modules_for 'input\.minimal\.yaml')"
[ -n "$EX_MOD_CLAIMED" ] && [ -n "$MIN_MOD_CLAIMED" ] \
  && ok 'SELF-PROOF: §8a names a REPORT-spelling level set for each shipped input' \
  || bad 'SELF-PROOF: §8a names a REPORT-spelling level set for each shipped input' "extraction empty -- example=[$EX_MOD_CLAIMED] minimal=[$MIN_MOD_CLAIMED]"
[ "$EX_MOD_CLAIMED" = "$EX_MODULES" ] \
  && ok '§8a'"'"'s REPORT-spelling set for input.example.yaml EQUALS the derived set' \
  || bad '§8a'"'"'s REPORT-spelling set for input.example.yaml EQUALS the derived set' "guide says [$EX_MOD_CLAIMED], derived [$EX_MODULES]"
[ "$MIN_MOD_CLAIMED" = "$MIN_MODULES" ] \
  && ok '§8a'"'"'s REPORT-spelling set for input.minimal.yaml EQUALS the derived set' \
  || bad '§8a'"'"'s REPORT-spelling set for input.minimal.yaml EQUALS the derived set' "guide says [$MIN_MOD_CLAIMED], derived [$MIN_MODULES]"
# The guide hard-wraps, so flatten before extracting either claim.
claimed_for() {       # $1 = the yaml basename as §8a spells it, $2 = terminator
  sed "s/.*$1\` retains //; s/$2.*//" <<<"$SEC_FLAT" \
    | grep -o '`[a-zA-Z_][a-zA-Z0-9_]*`' | tr -d '`' | sort -u | tr '\n' ' ' | sed 's/ $//'
}
EX_CLAIMED="$(claimed_for 'input\.example\.yaml' ', and `inputs\/input\.minimal\.yaml`')"
MIN_CLAIMED="$(claimed_for 'input\.minimal\.yaml' ', so ')"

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
P_R67_JOIN="\${join"
SAMPLE_R67_JOIN="<\${join>"
case "$SAMPLE_R67_JOIN" in *"$P_R67_JOIN"*) ok "WITNESS: P_R67_JOIN still matches the string it forbids (SAMPLE_R67_JOIN)";; *) bad "WITNESS: P_R67_JOIN still matches the string it forbids (SAMPLE_R67_JOIN)";; esac


[ -n "$EX_DERIVED" ] && [ -n "$MIN_DERIVED" ] \
  && ok 'SELF-PROOF: both shipped inputs do reach retain (derived from the files)' \
  || bad 'SELF-PROOF: both shipped inputs do reach retain (derived from the files)' 'the comparisons below would be vacuous'
[ -n "$EX_CLAIMED" ] && [ -n "$MIN_CLAIMED" ] \
  && ok 'SELF-PROOF: §8a names a level set for EACH shipped input' \
  || bad 'SELF-PROOF: §8a names a level set for EACH shipped input' "extraction empty -- example=[$EX_CLAIMED] minimal=[$MIN_CLAIMED]"

[ "$EX_CLAIMED" = "$EX_DERIVED" ] \
  && ok '§8a'"'"'s level set for input.example.yaml EQUALS the set derived from it' \
  || bad '§8a'"'"'s level set for input.example.yaml EQUALS the set derived from it' "guide says [$EX_CLAIMED], file gives [$EX_DERIVED]"
[ "$MIN_CLAIMED" = "$MIN_DERIVED" ] \
  && ok '§8a'"'"'s level set for input.minimal.yaml EQUALS the set derived from it' \
  || bad '§8a'"'"'s level set for input.minimal.yaml EQUALS the set derived from it' "guide says [$MIN_CLAIMED], file gives [$MIN_DERIVED]"

# THE DISJUNCTION WAS REDUNDANT, NOT MERELY UNWITNESSED. `never see it` is a
# SUBSTRING of `you will never see it`, so the first alternative could never
# match anything the second did not: no sample can exercise it alone, and a
# per-alternative witness is therefore impossible to write for it. Deleting
# the subsumed half is the honest fix -- one alternative, one witness, and the
# assertion means exactly what it says.
P_NEVER_SEE='never see it'
grep -qiE "$P_NEVER_SEE" <<<"$RETAIN_SECTION" \
  && bad '§8a does NOT claim the operator will never see this section' 'both shipped inputs render it; that sentence was false' \
  || ok '§8a does NOT claim the operator will never see this section'
# PATTERN WITNESS. Nothing can make the shipped guide emit this sentence --
# that is the whole point of the assertion above -- so the only failure left to
# close is a typo in the pattern itself, which would leave the check passing
# against every input forever. This proves the SAME bound pattern still matches
# the text it forbids. It is WEAKER than a positive and is labelled so.
SAMPLE_NEVER_SEE='in practice you will never see it rendered'
grep -qiE "$P_NEVER_SEE" <<<"$SAMPLE_NEVER_SEE" \
  && ok 'and that pattern still matches the sentence it forbids' \
  || bad 'and that pattern still matches the sentence it forbids' 'the assertion above is vacuous: mistype it and it passes forever'

grep -qiE 'not the state of Azure|not Azure|intent' <<<"$RETAIN_SECTION" \
  && ok '§8a says the section reports CONFIG INTENT rather than the state of Azure' \
  || bad '§8a says the section reports CONFIG INTENT rather than the state of Azure' 'without it the list reads as an assertion that the resources are alive'

grep -qF 'inputs/input.example.yaml' <<<"$RETAIN_SECTION" \
  && ok '§8a names the shipped input that triggers the section' \
  || bad '§8a names the shipped input that triggers the section' 'the reader cannot check the claim against anything'

# §8'"'"'s own summary of what the report prints must now mention the third
# section -- that sentence is the one that went stale.
grep -qF 'RETAINED' <<<"$(awk '/^## 8\./{f=1} f&&/^### 8a\./{exit} f' "$GUIDE")" \
  && ok '§8 intro names the third section, not just JSON and table' \
  || bad '§8 intro names the third section, not just JSON and table' 'the intro enumerates the output and would be incomplete'

# ---------------------------------------------------------------------------
# THE WHOLE SAMPLE BLOCK, NOT ONE DERIVED STRING. ROUND-3 REVIEW, FINDING 6.
# The comment above promises to "derive the expected strings from report.sh
# itself, so the next format change breaks this test instead of quietly
# falsifying the document". Only ONE string was actually derived
# (REPORT_HEADER); `RETAIN WAS`, `deliberate`, `implied` and the LAST-APPLY
# caveat were RETYPED LITERALS, and the fenced sample block was not checked at
# all. MEASURED by the reviewer: deleting the `Reflects the LAST APPLY...`
# line, or the `...collide with what is already there` line, from
# scripts/report.sh left o07 31/31, report 2/2 and n09 166/166 -- so the block
# could drift from the script silently, which is the exact drift this case
# claims to close. A promise in a comment is a CLAIM (R-30).
#
# Now the ENTIRE fenced block is rendered from report.sh against a committed
# fixture and compared line-for-line with what the guide prints.
RENDERED_SECTION="$(bash scripts/report.sh tests/data/retained_terraform_output.json 2>/dev/null \
                    | awk '/^RETAINED RESOURCES/{f=1} f')"
[ -n "$RENDERED_SECTION" ] \
  && ok 'SELF-PROOF: report.sh rendered a RETAINED section to oracle against' \
  || bad 'SELF-PROOF: report.sh rendered a RETAINED section to oracle against' 'the oracle is empty, so the comparison below would be vacuous'

# The guide's fenced block: the one that OPENS with the section header.
# A PROPER FENCE TOGGLE. The first version keyed on /^```$/ alone, which
# mistakes the CLOSING fence of a ```bash block for an opening one and then
# reads prose as block content -- it returned EMPTY, so the comparison below
# would have passed vacuously on a drifted guide. The SELF-PROOF assertion is
# what caught that, which is the whole reason it is there.
GUIDE_BLOCK="$(awk '
  /^```/ {
    if (inblk) { if (buf ~ /^RETAINED RESOURCES/ && !done) { printf "%s", buf; done=1 } ; inblk=0 }
    else { inblk=1; buf="" }
    next
  }
  inblk { buf = buf $0 "\n" }
' "$GUIDE")"
[ -n "$GUIDE_BLOCK" ] \
  && ok 'SELF-PROOF: §8a has a fenced block starting with the RETAINED header' \
  || bad 'SELF-PROOF: §8a has a fenced block starting with the RETAINED header' 'nothing to compare, so the diff below would pass vacuously'

if [ "$(printf '%s' "$GUIDE_BLOCK")" = "$(printf '%s' "$RENDERED_SECTION")" ]; then
  ok '§8a'"'"'s sample block is BYTE-IDENTICAL to what report.sh renders'
else
  bad '§8a'"'"'s sample block is BYTE-IDENTICAL to what report.sh renders' \
      "guide drifted from the script; diff: $(diff <(printf '%s\n' "$RENDERED_SECTION") <(printf '%s\n' "$GUIDE_BLOCK") | sed -n '1,6p' | tr '\n' '|')"
fi

# THE ADVISORY TEXT THE GUIDE QUOTES MUST BE THE REAL error_message, not a
# truncation of it presented as verbatim. Round-3 finding 9: the guide showed
# a single sentence inside a fenced block, while the real message continues
# "`task retain` removes these from state...". Derived from validation.tf.
# ROUND-5 FINDING 2: this oracle USED TO extract from "Confirm in the portal"
# onwards and then compare only `cut -c1-60` of it -- about sixty characters of
# the message TAIL. Everything before that, including the "RETAINED (left
# running in Azure...)" opening the guide shows as verbatim Terraform output,
# was unoracled: renaming it in validation.tf left this suite at 176/0. That is
# round-3 finding 9's own defect (a truncation presented as verbatim) with the
# oracle pointed at the wrong half. Compare the WHOLE message now.
ADVISORY_FULL="$(sed -n 's/^ *error_message *= *"\(.*\)"$/\1/p' validation.tf \
                 | grep -F 'advisory (PRD R-8)' | sed -n '1p')"
# The message interpolates the level list. The guide necessarily renders a
# CONCRETE example, so substitute the interpolation with the level the fenced
# block uses; everything else must match literally.
ADVISORY_EXPECT="$(printf '%s' "$ADVISORY_FULL" | sed 's/\${join([^}]*)}/bastion/')"
[ -n "$ADVISORY_FULL" ] \
  && ok 'SELF-PROOF: the advisory was extracted from validation.tf' \
  || bad 'SELF-PROOF: the advisory was extracted from validation.tf' 'oracle empty'
# SELF-PROOF: the extraction is the WHOLE message, not a truncation. A short
# string here would make the comparison below weak in exactly the way this
# finding is about, and would do it silently.
[ "${#ADVISORY_EXPECT}" -ge 200 ] \
  && ok "SELF-PROOF: the extracted advisory is the whole message (${#ADVISORY_EXPECT} chars)" \
  || bad 'SELF-PROOF: the extracted advisory is the whole message' "only ${#ADVISORY_EXPECT} chars extracted"
# SELF-PROOF: the interpolation really was substituted, so the comparison is
# against renderable text rather than against literal Terraform source.
case "$ADVISORY_EXPECT" in
  *"$P_R67_JOIN"*) bad 'SELF-PROOF: the ${join(...)} interpolation was substituted' 'interpolation still present' ;;
  *)          ok  'SELF-PROOF: the ${join(...)} interpolation was substituted' ;;
esac
# WHITESPACE-INSENSITIVE ON PURPOSE. Terraform emits the message as ONE long
# line; the guide hard-wraps it to stay readable. A literal substring match
# therefore FAILS ON A CORRECT DOCUMENT -- the match-the-text-not-the-structure
# mistake this repo keeps logging. Collapse whitespace on both sides first.
collapse_ws() { tr '\n' ' ' | tr -s ' '; }
grep -qF -- "$(printf '%s' "$ADVISORY_EXPECT" | collapse_ws)" <<<"$(printf '%s' "$RETAIN_SECTION" | collapse_ws)" \
  && ok '§8a quotes the advisory in FULL, not a truncation shown as verbatim' \
  || bad '§8a quotes the advisory in FULL, not a truncation shown as verbatim' 'the fenced warning does not match validation.tf word for word'

# THE CONSOLE RECIPE MUST NAME A LOCAL THAT EXISTS. Round-3 finding 9: the
# recipe was unoracled, so renaming the local would leave the guide telling
# operators to evaluate an expression that errors.
# UNCONDITIONAL. ROUND-4 REVIEW, FINDING 6: this loop was wrapped in
# `if grep -qF "local.$lcl" ...; then`, so deleting the recipe from the guide
# satisfied it vacuously -- the suite went 172/0 rc=0 with BOTH references
# removed, and there is no total-count gate to notice the two missing
# assertions. A conditional assertion tests the condition, not the claim. The
# row's "the recipe is oracled against lifecycle.tf" was true only while the
# recipe happened to be present.
# R-52: the second local is `retained_levels_surfaced`, not
# `retained_levels_explicit`. The recipe promises "the subset the advisory
# warns about", and that has been the UNION since E-2 re-pointed
# `retained_resources_unmanaged`; R-52 re-pointed the egress advisory too, so
# the explicit list is now the scope of NO check and the recipe was handing
# operators a strict subset of the rows they were promised.
for lcl in retained_levels retained_levels_surfaced; do
  grep -qF "local.$lcl" <<<"$RETAIN_SECTION" \
    && ok "§8a's console recipe mentions local.$lcl" \
    || bad "§8a's console recipe mentions local.$lcl" "the config-truthful recipe is the only surface for implied retains between an edit and the next apply"
  grep -qE "^[[:space:]]*${lcl} +=" lifecycle.tf \
    && ok "...and lifecycle.tf actually defines local.$lcl" \
    || bad "...and lifecycle.tf actually defines local.$lcl" "the guide tells the operator to evaluate a local that does not exist"
done

# ...and it must say the tree has to be initialised, because an uninitialised
# one fails with "Backend initialization required" and the operator reads that
# as the recipe being wrong.
grep -qiE 'task init|initiali[sz]ed tree|Backend initialization' <<<"$RETAIN_SECTION" \
  && ok '§8a warns the console recipe needs an initialised tree' \
  || bad '§8a warns the console recipe needs an initialised tree' 'the recipe fails outright in a fresh clone'

# ---------------------------------------------------------------------------
# CASE 17 — O-07 (PRD R-8): the MALFORMED-SHAPE banner is a DIFFERENT surface
# with DIFFERENT text, and the guide must carry its ACTUAL first line.
#
# ROUND-8 FINDING 8. §8a used to say the malformed case "prints an
# unexpected-shape banner instead of a level list", which is true of the level
# list and false of everything else: measured on
# tests/data/retained_scalar_terraform_output.json, the malformed path prints
# NO part of §8a's section -- no header, no prose, no table, no LAST-APPLY
# footer -- and emits a differently titled block whose text appeared NOWHERE in
# the guide. An operator who saw that banner could not find it by searching.
# Oracled from report.sh's real rendering, exactly as CASE 16 oracles the
# happy-path block, so the next wording change breaks this instead of the doc.
# ---------------------------------------------------------------------------
case_ 17 "§8a carries the MALFORMED-shape banner's actual first line, oracled against report.sh"

SCALAR_FIXTURE=tests/data/retained_scalar_terraform_output.json
[ -r "$SCALAR_FIXTURE" ] \
  && ok 'SELF-PROOF: the malformed-shape fixture exists and is readable' \
  || bad 'SELF-PROOF: the malformed-shape fixture exists and is readable' "missing $SCALAR_FIXTURE"

SHAPE_RENDER="$(bash scripts/report.sh "$SCALAR_FIXTURE" 2>/dev/null || true)"
SHAPE_LINE="$(printf '%s\n' "$SHAPE_RENDER" | grep -F 'RETAINED (unexpected shape)' | sed -n '1p')"
[ -n "$SHAPE_LINE" ] \
  && ok 'SELF-PROOF: a shape banner was RENDERED by report.sh (the oracle is not empty)' \
  || bad 'SELF-PROOF: a shape banner was RENDERED by report.sh (the oracle is not empty)' 'the next assertion would be vacuous'

# SCOPED TO §8a, NOT THE WHOLE FILE. ROUND-9 FINDING 5: this case is NAMED
# "§8a carries ..." while asserting only that the string appears SOMEWHERE in
# the guide -- and the paragraph had in fact landed under `## 9.`, so the test
# was green and its own name was false. CASE 16 above already scopes correctly;
# this reuses that extractor.
SHAPE_SECTION="$(awk '/^### 8a\./{f=1} f&&/^## /{exit} f' "$GUIDE")"
grep -qF -- "$SHAPE_LINE" <<<"$SHAPE_SECTION" \
  && ok '§8a (not merely the guide) quotes the shape banner VERBATIM' \
  || bad '§8a (not merely the guide) quotes the shape banner VERBATIM' "§8a lacks [$SHAPE_LINE]"

# THE SIBLING KEY IS A DIFFERENT OUTCOME AND §8a MUST SAY SO. ROUND-9 FINDING 3:
# when only `retained_resources_explicit` is malformed the section renders in
# FULL beneath the banner, so "in place of the whole section" is true of the
# primary key only.
SIB_RENDER="$(bash scripts/report.sh tests/data/retained_scalar_explicit_terraform_output.json 2>/dev/null || true)"
SIB_LINE="$(printf '%s\n' "$SIB_RENDER" | grep -F 'RETAINED (unexpected shape)' | sed -n '1p')"
[ -n "$SIB_LINE" ] && [ "$SIB_LINE" != "$SHAPE_LINE" ] \
  && ok 'SELF-PROOF: the sibling-key banner is a DISTINCT line from the primary one' \
  || bad 'SELF-PROOF: the sibling-key banner is a DISTINCT line from the primary one' 'the two fixtures are not distinct on the axis under test'
grep -qF -- "$SIB_LINE" <<<"$SHAPE_SECTION" \
  && ok '§8a documents the SIBLING-key banner too' \
  || bad '§8a documents the SIBLING-key banner too' "§8a lacks [$SIB_LINE]"
grep -qF 'RETAINED RESOURCES' <<< "$SIB_RENDER" \
  && ok 'SELF-PROOF: the sibling-malformed render DOES keep the full section' \
  || bad 'SELF-PROOF: the sibling-malformed render DOES keep the full section' 'then the guide section distinction would be wrong'

# AND THE CLAIM THAT IT REPLACES THE SECTION. The old wording implied the
# banner appears INSIDE §8a's block; measure that it does not.
grep -qF 'RETAINED RESOURCES' <<< "$SHAPE_RENDER" \
  && bad 'the malformed render does NOT emit §8a'"'"'s own header' 'then the guide may describe it as part of that section' \
  || ok 'the malformed render does NOT emit §8a'"'"'s own header'
# SPLIT, and reading the SAME bindings the positives above read. As one
# disjunction this asserted nothing: neither spelling was required anywhere,
# so a typo in either half passed against any output at all. Split, each half
# names a string this suite has already proven a well-formed §8a emits.
grep -qiE "$P_RETAIN_WAS" <<< "$SHAPE_RENDER" \
  && bad 'the malformed render does NOT emit §8a'"'"'s RETAIN WAS label' 'the guide would be describing a block that is absent' \
  || ok 'the malformed render does NOT emit §8a'"'"'s RETAIN WAS label'
grep -qiE "$P_LAST_APPLY" <<< "$SHAPE_RENDER" \
  && bad 'the malformed render does NOT emit §8a'"'"'s last-apply footer' 'the guide would be describing a block that is absent' \
  || ok 'the malformed render does NOT emit §8a'"'"'s last-apply footer'

# CASE 18 — R-51 round-2 F5: THE TROUBLESHOOTING HEADING QUOTES A MESSAGE
# scripts/up.sh ACTUALLY PRINTS. An operator finds that entry by pasting the
# error, so the heading is a COPY of a string that lives in another file, with
# nothing tying the two together -- new ungated coupling, introduced by the
# same change that added the entry. Round 2 found it by noticing that the
# surviving-equivalent message mutant would silently falsify the heading while
# every suite stayed green. Gated here rather than left as a known risk.
#
# THE SUBSTITUTION IS THE POINT: the script writes `${PLAN_OUT}.targets` and
# the operator sees `tfplan.targets`, because PLAN_OUT defaults to tfplan. The
# heading must match what they SEE; this asserts it against what the script
# SAYS, which is the only way the two can drift apart unnoticed.
case_ 18 'the troubleshooting heading quotes a string scripts/up.sh really prints'
UP_SH="${SELF_DIR}/scripts/up.sh"
HEAD_LINE="$(grep -n '^\*\*`up: FAILED' "$GUIDE" | sed -n '1p' | cut -d: -f2-)"
HEAD_TXT="${HEAD_LINE#\*\*\`}"; HEAD_TXT="${HEAD_TXT%\`\*\*}"
# NON-VACUITY FIRST: an empty extraction would make every `has` below trivially
# true, which is how an assertion scores while testing nothing (R-50's lesson).
[ -n "$HEAD_TXT" ] && [ "${#HEAD_TXT}" -gt 20 ] \
  && ok 'SELF-PROOF: a troubleshooting heading quoting an up: FAILED message was found' \
  || bad 'SELF-PROOF: a troubleshooting heading quoting an up: FAILED message was found' "extracted [$HEAD_TXT]"
HEAD_AS_SCRIPT="${HEAD_TXT/tfplan./\$\{PLAN_OUT\}.}"
[ "$HEAD_AS_SCRIPT" != "$HEAD_TXT" ] \
  && ok 'SELF-PROOF: the heading names the DEFAULT plan file, so the substitution fired' \
  || bad 'SELF-PROOF: the heading names the DEFAULT plan file, so the substitution fired' "no tfplan. in [$HEAD_TXT]"
grep -qF -- "$HEAD_AS_SCRIPT" "$UP_SH" \
  && ok 'the quoted heading matches a message scripts/up.sh prints' \
  || bad 'the quoted heading matches a message scripts/up.sh prints' "scripts/up.sh has no [$HEAD_AS_SCRIPT]"
# AND THE DEFAULT IT RELIES ON. Without this the substitution above could be
# silently wrong -- the heading would name a file the script never produces.
grep -qF 'PLAN_OUT="${PLAN_OUT:-tfplan}"' "$UP_SH" \
  && ok 'and PLAN_OUT still defaults to tfplan, which the heading assumes' \
  || bad 'and PLAN_OUT still defaults to tfplan, which the heading assumes' 'the default moved; the guide heading is now wrong'

# ---------------------------------------------------------------------------
# CASE 19 — R-54: THE ACCEPTED NO-OP IS DOCUMENTED, AND THE DOCUMENT AND THE
# TEST CANNOT DRIFT APART.
#
# An item-scope `delete` under a level that is NOT being built is accepted and
# does nothing. That is an OPERATOR DECISION (R-54, leaning recorded
# 2026-11-11, confirmed 2026-11-16) rather than an oversight, and the decision
# lives in two places that have to agree: a sentence in the guide, and a
# `terraform test` run whose assertion is the OMISSION of
# `terraform_data.validation` from its `expect_failures`.
#
# WHY NOT JUST GREP THE PROSE. A guide that merely mentions the shape passes
# any keyword test while the pin behind it has been deleted -- the STOPPING
# RULE's "a number in a comment must be GATED or GONE", applied to a claim
# instead of a number. So the guide's own promise ("there is a test pinning
# it") is ORACLED against the test file: the named run must exist, and it must
# still be the kind of run that asserts acceptance.
# ---------------------------------------------------------------------------
case_ 19 "the guide documents the item-scope delete no-op as a DECISION, and the pin exists"
ITEM_SECTION="$(awk '/^### 9c\./{f=1} f&&/^## /&&!/^### 9c\./{exit} f' "$GUIDE")"
[ -n "$ITEM_SECTION" ] && [ "${#ITEM_SECTION}" -gt 200 ]   && ok 'the guide has an item-scope subsection (### 9c)'   || bad 'the guide has an item-scope subsection (### 9c)' 'R-54 documents the no-op there'
# THE CLAIM ITSELF, in as many words as the row's Acceptance requires.
grep -qiE 'no-op by design|no-op \*\*by design\*\*|\*\*no-op by design\*\*' <<<"$ITEM_SECTION"   && ok '§9c calls the item-scope delete under an unbuilt level a no-op BY DESIGN'   || bad '§9c calls the item-scope delete under an unbuilt level a no-op BY DESIGN' 'R-54 requires the words, not an implication'
grep -qiE 'no error is raised|accepted' <<<"$ITEM_SECTION"   && ok '§9c says it is accepted rather than rejected'   || bad '§9c says it is accepted rather than rejected' 'an operator must know no error is coming'
# AND THE REASON, which is the half that stops someone "fixing" it later. The
# rm -f argument is the load-bearing one: rejecting this breaks every run after
# the first successful decommission.
grep -qF 'rm -f' <<<"$ITEM_SECTION"   && ok '§9c gives the rm -f reason for keeping a spent delete in the config'   || bad '§9c gives the rm -f reason for keeping a spent delete in the config' 'without the WHY this reads as a bug someone should close'
grep -qiE 'dangerous|harmless' <<<"$ITEM_SECTION"   && ok '§9c contrasts an ignored create with an ignored delete'   || bad '§9c contrasts an ignored create with an ignored delete' 'the asymmetry is the whole reason the two answers differ'
# THE ORACLE: the guide promises a test, so the test must be there.
PIN_FILE="$SELF_DIR/tests/item_lifecycle.tftest.hcl"
grep -qF 'tests/item_lifecycle.tftest.hcl' <<<"$ITEM_SECTION"   && ok '§9c names the file that pins the decision'   || bad '§9c names the file that pins the decision' 'an unnamed pin cannot be checked by anyone'
[ -r "$PIN_FILE" ]   && ok 'and that file is readable, so this check is not passing on a missing path'   || bad 'and that file is readable, so this check is not passing on a missing path' "cannot read $PIN_FILE"
PIN_RUN='run "an_item_scope_DELETE_inside_a_level_that_is_OFF_is_ACCEPTED_and_inert"'
grep -qF -- "$PIN_RUN" "$PIN_FILE"   && ok 'and the run the guide is describing actually exists'   || bad 'and the run the guide is describing actually exists' 'the guide claims a pin that is gone'
# ...AND IT IS STILL AN ACCEPTANCE PIN. If someone adds
# `terraform_data.validation` to that run's expect_failures, the run now
# asserts the OPPOSITE of what the guide says while still being green.
PIN_BODY="$(awk -v r="$PIN_RUN" 'index($0,r){f=1} f{print} f&&/^}/{exit}' "$PIN_FILE")"
[ -n "$PIN_BODY" ]   && ok 'SELF-PROOF: the run body was extracted, so the next check is not vacuous'   || bad 'SELF-PROOF: the run body was extracted, so the next check is not vacuous' 'empty extraction'
grep -q 'expect_failures' <<<"$PIN_BODY"   && ok 'the run still declares expect_failures at all'   || bad 'the run still declares expect_failures at all' 'without it the run asserts nothing about rejection'
EXPECT_LINE="$(grep 'expect_failures' <<<"$PIN_BODY")"
grep -v 'terraform_data.validation' <<<"$EXPECT_LINE" >/dev/null   && ok 'and it does NOT expect terraform_data.validation -- acceptance is still the assertion'   || bad 'and it does NOT expect terraform_data.validation -- acceptance is still the assertion' 'the pin now asserts REJECTION while the guide promises acceptance'

GUIDE_SUM_AFTER="$(md5sum "$GUIDE" 2>/dev/null || echo absent)"
[ "$GUIDE_SUM_BEFORE" = "$GUIDE_SUM_AFTER" ] && ok 'the real guide was never written to' \
  || bad 'the real guide was never written to' 'checksum moved'

printf '\ntest_n09_guide: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
