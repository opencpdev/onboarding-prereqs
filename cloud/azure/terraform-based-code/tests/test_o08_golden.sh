#!/usr/bin/env bash
# =============================================================================
# tests/test_o08_golden.sh — O-08's remaining clause: a GOLDEN test for
# `scripts/approve.sh`.
#
# WHAT O-08 STILL OWED, AND WHY THE EXISTING SUITES DID NOT CLOSE IT.
# O-08's row is "conflict cases in validation.tftest.hcl + golden test for
# approve.sh". The conflict half shipped with O-02 — DERIVED, not assumed:
#   grep -cE '^run "' tests/validation.tftest.hcl
#   grep -E '^run "' tests/validation.tftest.hcl | grep -ciE 'lifecycle|conflict|decommission|retain'
# names the lifecycle/conflict runs, among them run "bad_lifecycle_conflict_is_rejected".
# THE TWO COUNTS THIS BLOCK USED TO CARRY ARE DELETED, NOT UPDATED: nothing
# asserts them, so they went stale silently when R-55 added five runs (and
# would again on the next one). Run the recipes -- STOPPING RULE 3.
# THE RECIPES ARE ANCHORED AT `^run "` AND THE FIGURES WERE 69/21 UNTIL THE
# ROUND-6 REVIEWER RAN THEM. Unanchored, `grep -c 'run "'` also counts the TWO
# COMMENT lines in that file which cite a run by name -- derive them, do not
# take them on trust, and note the citation is deliberately NOT a file:line
# (check_refs.py rejects a line-cite that lands on a comment, correctly, and
# it rejected this very sentence one edit ago):
#   grep -n 'run "' tests/validation.tftest.hcl | grep -vc ':run "'   -> 2
# so the recipe counted 69 while calling them "runs". A derivation whose label disagrees with what it counted is the
# exact defect this file spends its length policing, printed in the line that
# says the claim is DERIVED.
# The approve half did not. `tests/test_o04_approve.sh` (43 NUMBERED cases, 44
# banners -- it carries a `41d`, so the natural derivation
# `grep -oE '^# CASE [0-9]+[a-z]*' ... | sort -u | wc -l` returns 44 and the
# declared `# CASES: 1-43` returns 43; both are right about different things,
# which is why the number is written with its unit),
# `tests/test_o05_prompts.sh` and `tests/test_o06_routing.sh` all assert
# BEHAVIOUR per case — a substring is present, an exit code is this, a column
# count is that. None of them compares the WHOLE rendering against a fixed,
# separately committed expectation, which is what a golden test is and what
# D-04 did for `scripts/report.sh` in tests/test_report.sh. The gap is not
# academic: a substring oracle cannot see column alignment, cannot see a line
# that appears TWICE, cannot see a line that vanished, cannot see the order the
# sections come in, and -- FOR THE NON-TTY CASES ONLY, see the qualification
# below -- cannot see which STREAM a line went to. Every one of those is
# operator-facing, and the per-item gate is the one surface where an operator
# skimming a mis-rendered table is the whole failure mode.
#
# THE STREAM CLAIM IS NARROWER THAN THE REST AND IS STATED NARROWLY, because
# the round-2 reviewer measured it unqualified here and then falsified it.
# TWO-SIDED stream separation -- a line moving EITHER way being caught -- is
# pinned by CASES 1 and 2 as a PAIR, which capture stdout and stderr into two
# files. CASE 9 pins stdout placement ONE-SIDEDLY: it diffs stdout only, so
# moving U7's three lines to stderr loses them from its golden and fails
# (measured at round 3, when the suite ran 29 assertions: 14 passed, 15
# failed -- a reading is only meaningful with the total it came from),
# while a line moving the other way would
# not be seen. THE PTY RUNNERS THAT MERGE THE STREAMS (`run_pty` and
# `run_pty_eof`, which redirect `2>&1`, because one terminal is what the
# operator actually sees) CANNOT SEE A LINE THAT MOVES between stdout and
# stderr. THIS SENTENCE SAID "EVERY pty case" AND WAS STILL SAYING IT AFTER
# round 39 ADDED two runners that do the opposite (R40-F1): `run_pty_err` and
# `run_pty_eof_err` give fd 2 its own file, and CASES 73-77 use them.
# (NOT "73-79", and NOT "73-77 and 79" either: CASES 78 AND 79 BOTH separate
# the streams BY OTHER MEANS. CASE 78 spawns no pty at all -- its refusal
# fires before scripts/approve.sh:456's tty gate, so it uses
# `replay_stale_err` -- and CASE 79 drives `pty_drive.py --stderr-file`
# directly from `replay_ro_targets_err`, because it also needs a cwd nothing
# may write to. R42-F7: the second wrong range in two rounds, each introduced
# while fixing the previous one. R40-F8 was a wrong case-range citation and its fix
# introduced another one, R41-F4.) The
# blindness is therefore per-RUNNER, not per-file, and which runner a case
# uses is the thing to read. The count is
# deliberately NOT written here: it said "nine", was corrected to nine when
# the driver gained a case, and went stale again the very next round when
# CASE 15 was added -- three consecutive rounds of the same off-by-one in one
# sentence. NO COUNT IS WRITTEN AND NONE IS DERIVED: a line that moves between
# the two streams is invisible on every case that uses
# `run_pty` or `run_pty_eof`, and VISIBLE on the cases that keep fd 2 apart;
# nothing here measures how many of each there are, and the live answer for
# the two runners is
# `grep -cE '^run_pty_err |^run_pty_eof_err ' tests/test_o08_golden.sh`,
# which returns FIVE. THE FIRST VERSION OF THIS RECIPE WROTE THAT ALTERNATION
# AS `\|` AND SO RETURNED **0** (R44-F1): inside an ERE a backslash-pipe is a
# LITERAL pipe, which made the pattern `^run_pty_err |^run_pty_eof_err ` with a
# `^` in the middle -- unmatchable. That is markdown table pipe-escaping
# carried into a shell comment, which is the defect commit 752c076 exists to
# fix, reintroduced by the round-43 fix for the PREVIOUS wrong version of this
# same recipe. Three rounds, three broken recipes, each one introduced while
# correcting the last: the lesson is that a printed recipe must be RUN before
# the sentence quoting its output is written. -- CASES 73, 74, 75 and 76 on `run_pty_err`, CASE 77 on
# `run_pty_eof_err`. TWO CASES KEEP fd 2 APART WITHOUT EITHER RUNNER and the
# recipe cannot see them: CASE 78 (`replay_stale_err`, no pty at all) and
# CASE 79 (`replay_ro_targets_err`, which drives `pty_drive.py --stderr-file`
# itself).
# THAT CLAUSE SAID "the four" FOR ONE ROUND (R42-F1), AND ITS FIRST
# REPLACEMENT RECIPE WAS UNANCHORED AND RETURNED TWELVE (R43-F3) -- matching
# its own comment line, the `replay_*` definitions and the call sites all at
# once, which is the self-match shape CLAUDE.md warns about for `pgrep -f`. A TYPED COUNT, WRITTEN TWO LINES BELOW "NO COUNT IS
# WRITTEN AND NONE IS DERIVED", in the sentence being corrected for exactly
# that defect. It is left visible rather than silently swapped, because the
# lesson is that the rule is easiest to break while quoting it.
# THIS SENTENCE SAID "EVERY pty case" THIRTEEN LINES BELOW THE CORRECTION OF
# THAT EXACT WORDING (R41-F2) -- the copied-sentence half of R-30 failing
# inside the paragraph that documents it, which is why the rule says GREP for
# the sentence rather than fix the one you happen to be looking at. Falsified
# by measurement, not by reading: dropping ` >&2` at scripts/approve.sh:577 is
# CAUGHT by CASE 75, and CASE 75 is a pty case. THIS SENTENCE USED TO SAY "CASE 21 derives it and fails if the
# file disagrees with itself", AND CASE 21 DOES NO SUCH THING (R31-F3): its
# checks are banners-vs-`# CASES:`, EXPECT_MUTANTS vs the runtime ledger,
# PROVEN mutants vs goldens, the golden set vs the mutated set, unreferenced
# goldens, the six `$APPROVED` feeds and the four classifier alternatives --
# SEVEN, not the six this list carried for one round (R42-F6): the one it
# dropped was `PROVEN mutants ($N_MUT) are at least as many as goldens
# ($N_GOLD)`, and an enumeration that sounds exhaustive and is short by one is
# the same defect as a wrong count. None of them is about the pty:
# this recipe returns 0, AND IT CARRIES NO LINE NUMBERS AT ALL -- it finds its
# own bounds, so no edit above it can falsify it:
#   f=tests/test_o08_golden.sh
#   a=$(grep -n '^# CASE 21 —' "$f" | cut -d: -f1)
#   b=$(awk -v a="$a" 'NR>a && /^# CASE [0-9]+ —/{print NR-1; exit}' "$f")
#   awk -v a="$a" -v b="$b" 'NR>=a && NR<=b && !/^[[:space:]]*#/' "$f" | grep -c pty
# TWO HARDCODED RANGES DIED HERE IN TWO ROUNDS, WHICH IS WHY THE THIRD HAS NO
# LITERALS. `sed -n '3602,3722p'` returned THREE because it began twenty lines
# inside CASE 20 and truncated CASE 21 (R43-F4); its replacement,
# `NR>=3622 && NR<=3758`, was DERIVED CORRECTLY AND WENT STALE INSIDE THE SAME
# TURN -- the comment edits made in that very turn pushed CASE 21's banner from
# :3622 to :3662, and the range then returned THREE again. A line number in a
# comment is a claim with an expiry date measured in edits, and the only fix
# that holds is a recipe that computes its own. THE RECIPE HERE USED TO BE `grep -n pty` OVER "its body"
# AND RETURNED TWO HITS (R42-F5), both inside CASE 21's own comment block --
# true only under an unstated reading of "body" as non-comment lines, which is
# a distinction this file refuses to make everywhere else, since it holds
# comments to the code standard. The sentence also said the count was deliberately NOT written here,
# so there was nothing for the named guard to disagree WITH; it described a
# derivation that could not exist. That is the `/hooks` lesson from CLAUDE.md
# landing inside this file: a guard nobody proved is decoration, and claiming
# one is worse than claiming none because it stops the next reader looking.
# (There are now FOUR pty runners -- `run_pty`, `run_pty_eof`,
# `run_pty_err` and `run_pty_eof_err` -- which is a second reason the old
# sentence had drifted from the code. It said TWO, written when there were
# two, and round 39 added the other two without touching it: R40-F3, and the
# same decay the paragraph above is about.)
# The
# qualification first written here said "CASES 1 and 2 ALONE" and the round-3
# reviewer falsified it -- a correction of an over-claim that was itself an
# over-claim, which is worth leaving visible.
# Measured, not reasoned: moving the success line to stderr
# (`572s/atomically\."$/atomically." >\&2/`) and moving `skipped.` to stderr
# both leave CASES 1-12 at 12/12. That is a deliberate bound -- splitting the
# streams would destroy the interleaving the walk goldens exist to pin -- not
# an oversight, but an unqualified claim about it was.
#
# THE GOLDENS ARE JUSTIFIED, NOT BLESSED. A snapshot captured from the program
# it tests proves only that the program is deterministic. Each row of
# tests/data/approve_render_stdout.expected is derived below from the rule in
# scripts/approve.sh that produces it, against the committed fixture
# tests/data/approve_plan_golden.json (15 entries, 14 rendered):
#   create        <- $a == ["create"]
#   update        <- $a == ["update"]; `fqdn(unknown), node_count` because
#                    after_unknown.fqdn is true, so the key is listed from
#                    $unk with the (unknown) suffix rather than compared
#   delete        <- $a == ["delete"]
#   replace x2    <- ["delete","create"] AND the create-before-destroy
#                    ordering ["create","delete"]; DL-6 makes both common
#   import        <- ["no-op"] carrying .change.importing
#   import+replace<- importing + both delete and create in $a
#   import+create <- importing + any other action set
#   move          <- ["no-op"] carrying .previous_address
#   move+update   <- previous_address + a non-no-op action
#   read          <- $a == ["read"]
#   ?             <- $a == []
#   (no address)  <- the entry has no .address at all
#   create+update <- the `join("+")` fallback for an unrecognised set
# and module.network.azurerm_subnet.untouched — a PURE no-op — is ABSENT,
# which is the drop rule. `14 item(s)` is 15 minus that one. The CHANGED cells
# are `-` exactly where before and after agree. The OUTPUT line names the two
# output_changes whose actions are not ["no-op"], in DOCUMENT order -- a
# claim nothing supported until round 19 (R19-F8). Every fixture's selected
# keys happened to be alphabetical, so adding `| sort` to both scans left
# o04 80/0, o05 44/0, o06 58/0 and this suite green. The fixture
# tests/data/approve_plan_outputs_only.json now lists retained_resources
# before kubeconfig_command precisely so document order and sorted order
# DIFFER, and CASE 7's golden reads `retained_resources, kubeconfig_command`.
#
# WHY A PTY DRIVER AND NOT `script -qec`. approve.sh refuses when stdin is not
# a terminal (U7), so every case that answers a prompt needs one. `script`
# writes its whole stdin to the master at start-up and the line discipline
# ECHOES it, so the transcript opens with a block of bare y/n/a lines: measured
# byte-identical over 110 runs, but it is an ordering RACE between two
# processes and a golden file is the one place "it has not flaked yet" will
# not do. tests/data/pty_drive.py turns ECHO off on the slave before the fork
# and writes each answer only AFTER reading the prompt that asks for it, so the
# interleaving is causally fixed. Measured on that driver: 150 runs — 60 idle
# and 90 under 6-way parallel load — ONE hash.
#
# AN ABSENT TOOL IS A FAILURE, NEVER A SKIP. `column`'s absence changes the
# rendering, `jq`'s and `python3`'s absence changes everything; a golden suite
# that went green without them would report a guarantee nobody checked. They
# are required below and the suite refuses without them.
#
# WHAT THIS SUITE CANNOT GOLDEN, STATED RATHER THAN LEFT TO BE DISCOVERED.
# THE FIRST ENTRY HERE WAS FALSE AND IS KEPT AS A WARNING (R33-F1). It read:
# "Requiring `column` makes approve.sh's column-ABSENT fallback ... unreachable
# from here by construction ... That path keeps its substring oracle in
# tests/test_o04_approve.sh." BOTH HALVES WERE WRONG.
# NOT UNREACHABLE: `column` is required by STUB_TOOLS, a list THIS FILE
# WRITES. Dropping it from one stub directory reaches the fallback in four
# lines, which is what CASE 61 now does. "By construction" meant "by a choice
# I made and then forgot was a choice" -- the strongest possible word for the
# weakest possible reason.
# NOT COVERED ELSEWHERE: o04's CASE 41d withholds `sed` AND `column` and then
# asserts the ADDRESS `module.aks.azurerm_kubernetes_cluster.this` appears --
# but scripts/approve.sh:527, the per-item walk line, emits that address too,
# so the assertion survives the table being deleted outright. MEASURED on a
# baselined mirror: replacing the fallback's row-printing left o08 180/0,
# o04 80/0, o05 44/0 and o06 58/0 -- every suite that touches approve.sh,
# clean. A substring oracle proves a string OCCURRED; it cannot prove the
# operator was SHOWN THE PLAN, which is the round-4 F5 invariant.
# The lesson is the one this file keeps relearning: an item on a
# CANNOT-DO list is a CLAIM, and "something else covers it" is the claim
# least likely to be re-checked, because it reads as diligence.
# THE `approve: FAILED — there is nobody left to ask` VERDICT WAS THE SECOND
# ENTRY HERE AND IS NOW CLOSED (CASES 58 and 59, round 30). It is kept as a
# history rather than deleted because of HOW it was wrong. What it said was
# true: reaching that verdict needs stdin to CLOSE mid-walk, the driver merely
# stopped typing, and answering one item of the four-row walk plan really did
# end in `pty_drive: TIMEOUT` rather than the refusal -- that measurement,
# made at round 25, still reproduces against the driver as it then stood.
# WHAT IT GOT WRONG WAS THE OWNER. It closed with "a change to
# tests/data/pty_drive.py rather than to this file, so the gap is stated at
# the boundary that owns it" -- but pty_drive.py is a NEW FILE THIS SAME
# TRACKER ITEM SHIPS, so the boundary it named was its own, and the sentence
# deferred a gap to itself for eight rounds while reading as though someone
# else owed the work (R30-F7). A disclaimer is a CLAIM, held to the same
# standard as a count: "this belongs to someone else" has to be true.
# The driver gained `--eof-when-spent`, which sends VEOF once the answers run
# out, and the refusal became reachable in nine lines of Python. CASE 58
# goldens it at THREE unanswered items and CASE 59 at TWO, which together
# pin the `$((COUNT - IDX + 1))` arithmetic R22-F4 left measured by nothing:
# an off-by-one and a hardcode are each caught by the golden the other one
# satisfies. (A comma, not a full
# stop: check_refs.py's filename token is `[\w./-]+`, so a trailing `.`
# is swallowed INTO the path and the citation dangles. It caught this very
# line one edit ago, which is the fourth time this item has paid that
# toll and the reason it is written down at the scene rather than in a
# commit message nobody will re-read.)
#
# THIS LIST WAS WRITTEN AS A CLOSED ONE ("both omissions are deliberate") AND
# WAS WRONG TWICE OVER, which is why it now carries its own history. It named
# the `--partial`-over-a-destroy refusal as ungoldened; CASE 13 below now
# goldens it, so that entry is gone rather than merely amended. And it omitted
# the nobody-left-to-ask verdict entirely while calling itself complete. A
# bounded oracle is only useful if the boundary is accurate, and "both" is an
# enumerative claim held to the same standard as any other number here.
#
# AND A THIRD ENTRY, ADDED ROUND 24 BECAUSE THE LIST WAS INCOMPLETE AGAIN
# -- the third time, by a guard this file shipped one round earlier.
# `quote_balanced` (round 23, door fifteen(b)) FAILS CLOSED: a line whose
# quotes do not close cannot be reasoned about, so hunks_local refuses to
# certify any mutation of it. That refusal costs 49 lines of
# scripts/approve.sh, DERIVED by running the shipped helper over the file:
# 41 are comments, and 8 are CODE --
#   :204 :211  the plan-shape validator's jq program and its closing line
#   :260 :333  the row renderer's
#   :388 :391  the outputs-changed jq program's
#   :412 :415  the all-outputs one's
# -- every one of them a multi-line jq program's opening or closing line.
# No shipped mutant needs them, so nothing is masked; what it means is that
# those four guards cannot be falsified THROUGH mut() and must be pinned by
# goldening their OUTPUT instead. CASE 44 does exactly that for :204-:215,
# which round 24 found was the only refusal path in approve.sh with no
# golden at all. The other three are rendering paths: :260 is goldened by
# CASES 1, 32 and 33, and :388 and :412 are goldened by CASES 72 and 71 --
# added at round 39 for the SPACE axis, which is the axis the earlier
# fixtures could not distinguish (R40-F9; this paragraph still credited only
# CASES 1, 32 and 33 for all three, which was true before round 39 and had
# not been re-derived since).
# AND THE UNQUOTING OF `"$SHOW_JSON"` ON THESE FOUR LINES IS NOT ONE
# QUESTION BUT FOUR, WITH THREE DIFFERENT ANSWERS -- all measured, none
# argued, by the probes named in CASE 80's banner. Round 39 ruled the whole
# class an equivalent mutant because word splitting is rejoined by
# `printf '%s'` with nothing between the pieces, leaving valid JSON. That
# reasoned about ONE of the two mechanisms an unquoted expansion triggers and
# was wrong for it: the other is GLOBBING.
#   :260  REAL AND NOW CAUGHT -- CASE 80's fixture carries `*`, `?` and `[`,
#         and the unquoted line renders the cwd's file names into an address.
#   :204  MEASURED RESIDUE -- identical on every fixture and on an engineered
#         bare-`*` plan, because its jq tests SHAPE only; it diverges just
#         when the cwd holds a file whose name contains a `"`.
#   :388 :412  measured SAME under both probes, on top of the space-squeeze
#         evidence CASES 71-72 already carry.
# None of the four can be mutated HERE -- `quote_balanced` fails closed on all
# eight of these lines -- so the goldens and the probes carry the evidence and
# this paragraph carries the adjudication.
#
# `column` IS A VERSIONED DEPENDENCY, and the goldens carry its alignment.
# Measured here on util-linux 2.41.3, and measured INSENSITIVE to `COLUMNS`
# (40/60/80/100/200 all produce one hash). A BSD or busybox `column`, or one
# older than util-linux 2.38, is untested and could legitimately align
# differently; that would present as a CASE 1 diff, which is a loud and
# correct failure rather than a silent one. `tests/data/pty_drive.py` needs
# Python >= 3.9 for `os.waitstatus_to_exitcode`.
#
# CASES: 1-90
#
# COUNTS, DERIVED — re-derive, do not trust:
#   grep -cE '^# CASE [0-9]+ —' tests/test_o08_golden.sh   # LITERAL em-dash
# THAT RECIPE USED TO READ `\xe2\x80\x94` AND RETURNED 0 RATHER THAN THE BANNER
# COUNT. ERE has no `\x`
# escapes, so the pattern matched nothing, and `grep -P` returns 0 too -- under
# LC_ALL=C as well as a UTF-8 locale. A printed derivation that cannot reproduce
# its own figure is exactly the defect R-30 names, committed into the line that
# says "re-derive, do not trust". Found by the O-08 adversarial reviewer, who ran it.
#   bash tests/test_o08_golden.sh | grep -cE '^(PASS|FAIL)'
#
# REGENERATING A GOLDEN IS A DELIBERATE, REVIEWED ACT and there is no --regen
# flag on purpose: a one-key way to bless whatever the program now prints turns
# a golden test into a change detector that always agrees. To regenerate, run
# the case's command by hand, READ the diff line by line against the rules
# above, and only then overwrite the .expected file.
#
# Usage: bash tests/test_o08_golden.sh
# =============================================================================
set -uo pipefail

PASS=0; FAIL=0
# EVERY `diff` HUNK MUST REMOVE ONLY ANCHOR-MATCHING LINES, AND A `c` HUNK
# MUST BE THE SAME LENGTH ON BOTH SIDES. An `a` (append) hunk removes nothing
# by definition, so an insertion that stands ALONE in its hunk is refused
# outright. THAT IS NOT THE SAME AS "a pure insertion anywhere", which is what
# this sentence claimed for five rounds and what round 16 falsified: a sed can
# REPLACE the anchor line with itself plus a new statement, which `diff`
# reports as one `c` hunk whose removed side is exactly the anchor, and the
# insertion rides in on the added side that nothing was looking at. Anchor matching is delegated to grep rather than re-parsed,
# so the ERE dialect here is identical to the one the anchor was written for --
# a regex-dialect drift between the two would silently weaken this oracle,
# which is the exact failure mode this whole guard exists to prevent.
# THE SEPARATOR CLASS IS A NAMED CONSTANT so the probe and CASE 27 can cite
# it, and so widening it is one edit rather than two that can drift apart.
SEP_CLASS=";&|=<>\`'"
# HOW MANY STATEMENTS A SHELL LINE HOLDS, counted rather than proxied. Every
# budget through door thirteen counted CHARACTERS, and door fourteen (round
# 21) showed why that can never be enough: a character budget is still a
# budget, so a refund in a character buys a spend in THE SAME character on
# THE SAME line. `scripts/approve.sh:83` is the LAST arm of its `case`, so
# its `;;` is optional -- dropping it refunds a `;` that pays for
# `; echo zzz`, and the whole suite printed 106 passed, 0 failed while the
# anchored half alone printed 104 passed, 2 failed.
# SO THIS COUNTS STATEMENTS. Quoted text is removed first (a `;` inside a
# string is data, not a separator), `;;` is dropped as a CASE TERMINATOR
# rather than counted as two separators -- which is what makes dropping it
# unable to refund anything -- and what remains is split on `&&`, `||`, `;`,
# `|` and `&`. It is a tokeniser, not a parser.
# THE LIMIT ROUND 22 NAMED HERE IS NOW FIXED RATHER THAN DOCUMENTED. That
# round found the first-biting cause to be `awk -v`'s OWN escape processing,
# which rewrites the value BEFORE the tokeniser sees it -- so a line carrying
# `\"` was read as entering a string and the rest was swallowed. Round 23
# then found the same mechanism emitting `awk: warning: escape sequence
# '\(' treated as plain '('` on every suite run, from the jq interpolations
# at scripts/approve.sh:269, :271, :299, :331 and :332. Both are the one bug.
# THE LINE IS PASSED ON STDIN NOW, not through `-v`, because a record read
# from input gets NO escape processing at all. That removes the warning and
# the swallowing together. What remains genuinely unreadable is a here-doc
# body, which is why the character budget is KEPT ALONGSIDE this rather than
# replaced by it.
# THE COMMAND WORD OF EACH STATEMENT ON A LINE, with repeats, because the
# refund that door fourteen(b) exploited is visible only as a COUNT. Removed
# `[ A ] && [ B ] && echo X` and added `[ A -a B ] && echo X && echo zzz`
# hold the SAME SET of command words -- {[, echo} both sides -- and differ
# only in how many: `[` falls 2 to 1 and `echo` rises 1 to 2. A set
# difference accepts that; a per-word count refuses it. My first prototype
# used a set and did not refuse the exploit, which is worth recording because
# the distinction is the whole of the fix.
# Quoted text is blanked (as in stmt_count), prefix assignments are stripped
# so `FOO=1 cmd` counts `cmd`, `case` pattern labels ending in `)` are
# skipped, and a token with no alphanumeric (`[`, `{`) is skipped as
# punctuation rather than a command.
# A LINE WHOSE QUOTES DO NOT CLOSE IS NOT A LINE THIS ORACLE CAN READ, and
# round 23 showed that counting it as zero commands and one statement is a
# door rather than a limitation. scripts/approve.sh:211 is the CLOSING line
# of a multi-line jq program -- `end)' >/dev/null 2>&1; then` -- so it
# carries real shell while its lone quote is unbalanced in isolation. Both
# tokenisers went blind on it (measured: no command words, one statement,
# identical for original and mutant), so `& echo INJECTED` was certified
# local. Refusing outright is the fail-closed answer: the cost is that an
# honest mutation of such a line is unwritable through mut(), which is worth
# paying for a line that no counter can read.
quote_balanced () { # $1 = one shell line -> rc 0 if its quotes close
  printf '%s\n' "$1" | awk '{ L = $0;
    q="";
    for (i=1; i<=length(L); i++) {
      c = substr(L,i,1);
      # ONE BACKSLASH POLICY, SHARED WITH cmd_words (door nineteen,
      # round 27). Inside SINGLE quotes the shell escapes nothing, so a
      # backslash there is an ordinary character; inside DOUBLE quotes
      # `\"` does not close the string; unquoted, a backslash escapes the
      # next character. This used to test the backslash FIRST, which
      # applied the unquoted rule inside single quotes -- the mirror image
      # of the bug that blinded cmd_words.
      if (q == "\047") { if (c == q) q=""; continue }
      if (q == "\"") { if (c == "\\") { i++; continue } if (c == q) q=""; continue }
      if (c == "\\") { i++; continue }
      if (c == "\"" || c == "\047") q=c
    }
    exit (q == "" ? 0 : 1)
  }'
}
# DOOR TWENTY (round 28). A TRAILING BACKSLASH IS FREE ON EVERY COUNTED AXIS
# AND IT REWRITES A LINE THAT APPEARS IN NO HUNK. Appending ` \` to an
# anchored line costs 0 separators, 0 `$(`, 0 command positions, 0 effective
# words, 0 statements, and leaves the quotes balanced -- every quantity the
# budget measures is unchanged -- while splicing the NEXT, UNMUTATED,
# UN-HUNKED line into the same logical statement. Every other layer in this
# file reasons about the lines the diff shows it; this is the first shape met
# that changes the meaning of a line the diff never mentions, which is why no
# amount of widening the per-line budget could have caught it.
# MEASURED, TWICE, EACH A SINGLE-ARGUMENT RE-AIM OF A SHIPPED mut CALL:
#   A  `.../s/$/ \\/` on the no-IaC-binary refusal -> rc=0 reason=locality,
#      removed_anchors=1, suite 153 passed 0 failed. scripts/approve.sh:171's
#      own command is byte-identical afterwards; the guard dies because
#      scripts/approve.sh:172's `exit 1` is swallowed into it, and approve.sh
#      WALKS PAST the refusal it just printed.
#   B  ` \` appended to the six `${_addr}${NL}"` lines -> rc=0
#      reason=locality, removed_anchors=6 (exactly the 6 the call declares),
#      suite 153 passed 0 failed. scripts/approve.sh:522,523,543,544,547,548
#      each gain a continuation, so BOTH `APPROVED` and `APPROVED_DESTRUCTIVE`
#      become transient PREFIX ASSIGNMENTS on every arm. Measured directly:
#      original leaves `A=[A1] D=[A1]`, mutant leaves `A=[] D=[]`. That is the
#      U8 destroy-confirmation feed silently disarmed -- the one gap in this
#      item that can destroy infrastructure -- and the oracle called it local.
# SO CONTINUATION STATUS IS ITSELF A BUDGETED QUANTITY, refused in BOTH
# directions. Adding a `\` splices the following line in; REMOVING one breaks
# a logical line in half, which drops the tail of a command (its flags, its
# `&&` consequent) just as silently. Neither direction has an honest use
# inside a one-line mutation, so both are refused rather than counted.
# WHY THE TRAILING RUN IS THE WHOLE TEST: a backslash continues the line only
# when it is unescaped, i.e. when the run of backslashes ending the line is
# ODD. `foo\\` is a literal backslash and does NOT continue. The run is read
# from the END, so nothing else on the line can affect it.
# AND IT IS SOUND ONLY BECAUSE THE QUOTE CHECK RUNS FIRST -- stated because
# the order is load-bearing, not incidental. Inside single quotes a backslash
# escapes nothing, so this rule would be wrong there; but a line whose LAST
# character is a backslash cannot be inside a quote that still closes, and
# the budget refuses unbalanced quotes before it reaches here.
line_continues () { # $1 = one shell line -> rc 0 if it ends in an UNESCAPED backslash
  printf '%s\n' "$1" | awk '{
    n = 0;
    for (i = length($0); i >= 1; i--) { if (substr($0,i,1) == "\\") n++; else break }
    exit (n % 2 == 1 ? 0 : 1)
  }'
}
cmd_words () { # $1 = one shell line -> one command word per line, with repeats
  printf '%s\n' "$1" | awk '{ L = $0;
    q=""; t="";
    for (i=1; i<=length(L); i++) {
      c = substr(L,i,1);
      # SAME POLICY AS quote_balanced ABOVE. Testing `q != ""` first
      # meant a backslash inside a DOUBLE-quoted string was not an escape,
      # so `\"` closed the string and everything after it was blanked --
      # door NINETEEN. scripts/approve.sh:82 tokenised to [echo] instead
      # of [echo 2 exit], and the whole command-word layer went inert on
      # that line.
      if (q == "\047") { if (c == q) q=""; t = t " "; continue }
      if (q == "\"") { if (c == "\\") { i++; t = t "  "; continue } if (c == q) q=""; t = t " "; continue }
      if (c == "\\") { i++; t = t " "; continue }
      if (c == "\"" || c == "\047") { q=c; t = t " "; continue }
      t = t c
    }
    # A CASE ARM STARTS WITH A PATTERN LIST, NOT A COMMAND, and its `|`
    # separators are ALTERNATION. Strip the whole label before splitting:
    # without this, `delete|replace|*delete*|*replace*)` yields three
    # "command words" and reordering them reads as an injection. MEASURED --
    # that mistake made the door-EIGHT case refuse for the wrong reason and
    # took L4 off the probe, which is how it was caught.
    if (t ~ /^[[:space:]]*[^();&]+[)]/) { sub(/^[[:space:]]*[^();&]+[)]/, "", t) }
    # DOOR SIXTEEN (round 24). Taking only the FIRST word of each chunk made
    # every command position AFTER a shell keyword free of charge:
    #   if [ -e "$TARGETS_FILE" ]; then                -> cw = [if then]
    #   if [ -e "${TARGETS_FILE}" ]; then echo INJECTED -> cw = [if then]
    # Every counted quantity -- separators, `$(`, statements, command words
    # -- is identical across those two, so `hunks_local` certified an
    # injected command as LOCAL. It also re-opened door fifteen(a) by
    # POSITION rather than by token: `; then . /tmp/evil` tokenises to
    # [if then] too, so sourced code executed inside approve.sh again.
    # Walk EVERY command position: a keyword, `!`, `{` or `(` OPENS another
    # one instead of consuming it. `(` and `)` are tokenised first so that
    # `(evilcmd)` cannot hide as a single word ending in `)`.
    gsub(/[()]/, " & ", t);
    gsub(/&&|\|\||;;|;|\||&/, "\n", t);
    n = split(t, st, "\n");
    for (k = 1; k <= n; k++) {
      s = st[k];
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", s);
      if (s == "") continue;
      m = split(s, w, /[[:space:]]+/);
      expect = 1;
      for (j = 1; j <= m; j++) {
        cw = w[j];
        if (cw == "") continue;
        if (!expect) continue;
        # AN ASSIGNMENT IS CODE, but its VALUE is not a command word: emit
        # the NAME only, so editing a value stays free (the `=` is already
        # charged to the separator budget) while ADDING an assignment
        # statement costs one. Stripping it outright, as this did before,
        # made `; _destructive=1` emit nothing at all.
        if (cw ~ /^[A-Za-z_][A-Za-z_0-9]*=/) { v = cw; sub(/=.*$/, "=", v); print v; continue }
        # PUNCTUATION IS NOT NON-CODE. `.` IS `source` and `:` is a builtin,
        # so discarding every token without an alphanumeric handed door
        # FIFTEEN a free command (round 23). `[`, `{`, `(` and `!` are no
        # longer dropped either -- dropping them was door SIXTEEN shape three
        # and shape four.
        print cw;
        # A WRAPPER TAKES A COMMAND AS AN ARGUMENT, so it OPENS a position
        # just as a keyword does -- door EIGHTEEN position A (round 26).
        # `command -v jq` -> `command /tmp/evil` keeps the command word
        # `command` on both sides and substitutes the thing that RUNS.
        # approve.sh uses `command` at :151 :168 :169 :175 :431, so this was
        # not hypothetical: all five measured rc=0 reason=locality.
        if (cw == "if" || cw == "then" || cw == "else" || cw == "elif" ||
            cw == "do" || cw == "while" || cw == "until" || cw == "time" ||
            cw == "!" || cw == "{" || cw == "(" ||
            cw == "command" || cw == "eval" || cw == "exec" || cw == "env" ||
            cw == "xargs" || cw == "nohup" || cw == "sudo" ||
            cw == "timeout") continue;
        expect = 0;
      }
    }
  }'
}
# THE jq-SOURCE EXEMPTION IS DELETED (round 27, R27-F3), AND THE REASONING
# IS KEPT BECAUSE THE DELETION IS THE INTERESTING PART.
# It existed because scripts/approve.sh embeds jq programs as multi-line
# single-quoted strings whose tokens are not command words, and running the
# command-word rule over them cost exactly ONE false positive -- the
# `pure no-op rows are no longer dropped` mutant. That was true of the
# WORD-IDENTITY build of the rule. Round 24 replaced identity with counts
# and round 25 added an asymmetric set test, and NEITHER can be tripped by
# that mutant: its sed DELETES a character (`..` -> `.`), so it can only
# REDUCE command positions and can never introduce a new effective word.
# The exemption had been buying a false positive that no longer existed.
# MEASURED both ways on this build: with the exemption unreachable the
# suite prints 148 passed, 0 failed -- identical. What it COST was a blind
# region: it removed the command-word layer from 86 of approve.sh's 641
# lines (13%), and that region is exactly where door EIGHTEEN position B
# lived -- a balanced pair of single quotes closing and reopening a jq
# program. Keeping a 13% blind spot to buy nothing is not a trade.
# A GENERAL QUOTE SCANNER WAS TRIED FIRST AND ABANDONED, recorded so nobody
# rebuilds it: `"$(printf '%s' "$SHOW_JSON" | jq -r '` nests a double-quoted
# command substitution inside a double-quoted assignment, and a left-to-right
# quote scanner cannot track that without also tracking `$(` depth. Mine went
# out of phase and flagged 78 extra lines. `quote_balanced` now fails closed
# on exactly those boundary lines instead, which is the honest answer: a line
# no counter can read is refused rather than exempted.
eff_only () { # stdin: command words -> only those that DO something
  awk 'BEGIN { split("[ [[ test true false : if then else elif do done fi \
while until time ! { } ( ) case esac in", a, /[[:space:]]+/);
               for (i in a) if (a[i] != "") inert[a[i]] = 1 }
       !($0 in inert) { print }'
}

stmt_count () { # $1 = one shell line -> how many statements it holds
  printf '%s\n' "$1" | awk '{ L = $0;
    q=""; t="";
    for (i=1; i<=length(L); i++) {
      c = substr(L,i,1);
      if (q != "") { if (c == "\\" && q == "\"") { i++; continue }
                     if (c == q) q=""; continue }
      if (c == "\\") { i++; continue }
      if (c == "\"" || c == "'"'"'") { q=c; continue }
      t = t c
    }
    gsub(/;;/, " ", t);
    n  = gsub(/&&/, " ", t);
    n += gsub(/\|\|/, " ", t);
    n += gsub(/;/, " ", t);
    n += gsub(/\|/, " ", t);
    n += gsub(/&/, " ", t);
    print n + 1
  }'
}
hunks_local () { # $1 original  $2 mutant  $3 anchor ERE
  local anchored hdr op start end hit i hunks rstart rend sep_rem sep_add sep_ch k rline aline sub_rem sub_add stmt_rem stmt_add cw_rem cw_add eff_rem eff_add eff_new cont_rem cont_add
  HUNKS_REASON=locality
  HUNKS_REMOVED_ANCHORS=0
  anchored=" $(grep -nE "$3" "$1" | cut -d: -f1 | tr '\n' ' ')"
  hunks="$(diff "$1" "$2" | grep -E '^[0-9]+(,[0-9]+)?[acd][0-9]+(,[0-9]+)?$')"
  [ -n "$hunks" ] || return 1
  while IFS= read -r hdr; do
    op="${hdr//[0-9,]/}"; op="${op:0:1}"
    [ "$op" = "a" ] && return 1
    start="${hdr%%[acd]*}"; end="${start#*,}"; start="${start%%,*}"
    [ "$end" = "$start" ] || [ -n "$end" ] || end="$start"
    # AND A `c` HUNK MUST BE THE SAME LENGTH ON BOTH SIDES. Everything above
    # inspects only the REMOVED side, which round 16 turned into the NINTH
    # single-argument exploit: `s/^if \[ "$ROWS_RC" -ne 0 \]; then/ROWS_RC=0\nif
    # [ 0 -ne "$ROWS_RC" ]; then/` produces `347c347,348`, so the removed side
    # is exactly the anchor line and passes every check, while the ADDED side
    # smuggles in a whole new statement that does all the real work. It
    # printed 59 passed, 0 failed; the anchored half alone -- an equivalent
    # reword of the same test -- prints 56 passed, 3 failed, so the site the
    # label named contributed nothing. A reword is 1:1; an insertion is not.
    # EQUAL LENGTH IS NOT ENOUGH, BECAUSE ONE SHELL LINE HOLDS MANY
    # STATEMENTS. Round 17 found the TENTH single-argument exploit by taking
    # the equal-length rule at its word: `518s/.*/<the anchor line> *)
    # _destructive=0; COUNT=999 ;;/` produces `518c518`, one removed line, and
    # that line IS the anchor, so every rule above passes -- while the added
    # side appends a whole second `case` arm. It printed 63 passed, 0 failed
    # with `*replace*` at scripts/approve.sh:518 COMPLETELY INTACT (`grep -c`
    # reports 1 in the mutant), so the arm the label named contributed
    # nothing; the only transcript difference was `[n/5]` -> `[n/999]`. The
    # residue note that stood here said "a TWO-LINE anchor could still hide a
    # two-line substitution", which reads as "a one-line anchor cannot" -- it
    # can, and that false implication is what round 17 exploited.
    # SO: THE ADDED SIDE MAY NOT CARRY MORE STATEMENT SEPARATORS THAN THE
    # REMOVED SIDE, counted PER CHARACTER and PER LINE, with command
    # substitutions counted alongside them.
    # THIS PARAGRAPH SAID "an injected statement raises it" AND THAT WAS
    # FALSE AS A GENERAL CLAIM (R20-F1): `$(cmd)` and backticks inject a
    # whole command using NO character from any separator class, which is
    # door thirteen. What is true, and all that is claimed now, is that the
    # shapes MEASURED below raise one of the counted quantities. The budget
    # bounds the additive shapes that have been measured; it is not a parse,
    # and no sentence here should read as though it were one.
    # THE CLASS WAS `;&|` FOR ONE ROUND AND THAT WAS NOT ENOUGH, which was
    # DOOR ELEVEN (round 18): bash starts a new statement with none of those
    # three. All three shapes below were MEASURED as ACCEPTED by the `;&|`
    # budget before the class was widened, each a single `518c518` whose
    # removed line IS the anchor:
    #   PREFIX ASSIGNMENT    `_destructive=1 COUNT=999` -- two assignments in
    #                        one simple command, zero separators added. The
    #                        exploit reordered the alternation (an EQUIVALENT
    #                        edit) so the anchor text changed, and printed
    #                        76 passed, 0 failed with the classifier
    #                        semantically untouched.
    #   ASSIGNING EXPANSION  `_destructive=${COUNT:=999}` -- assignment inside
    #                        a parameter expansion.
    #   REDIRECTION          `_destructive=1 >/dev/null` -- a redirection is a
    #                        side effect with no separator at all.
    # $SEP_CLASS therefore counts `=`, `<` and `>` as well, which refuses all
    # three; each is pinned by its own CASE 27 assertion below rather than
    # left in this comment as a memory.
    # RESIDUE. ROUND 21 WROTE HERE THAT "NO COUNTING SCHEME CLOSES THIS
    # CLASS" AND ROUND 22 FALSIFIED IT AT ZERO MEASURED COST, which is the
    # most useful thing this paragraph has ever recorded, so the wrong claim
    # is kept beside the right one.
    # WHAT WAS WRONG WITH THE ARGUMENT, since the shape of the error is the
    # lesson: it proved too much. The same words apply verbatim to doors
    # twelve, thirteen and fourteen(a) -- every one of which had just been
    # closed by a counting scheme in the three preceding rounds. An
    # impossibility argument that forbids the fixes you have already shipped
    # is not an impossibility argument; it is an excuse with a proof shape.
    # WHAT SURVIVES, because the reviewer confirmed it by exhibiting one:
    # the CURRENCY observation is still true, and the command-word rule
    # below still accepts a same-class refund -- `echo a; echo b` becoming
    # `echo a b; echo zzz` is equal on statements, on `;`, AND on command
    # words. So the honest claim is THE CLASS IS OPEN AND EACH MEASURED
    # SHAPE IN IT MAY WELL BE CLOSABLE; what is not available is a rule that
    # closes the class, because the quantity that would do it is "statements
    # that are not equivalent rewrites of each other", and deciding that is
    # deciding program equivalence. A HUMAN READING THE `mut` DIFF REMAINS
    # THE CONTROL -- but "I cannot close the class" is never a reason to
    # leave a measured shape open, and round 21 used it as one.
    # THE DOORS SO FAR, EACH ONE FACT AT A FINER GRANULARITY:
    #   door twelve  -- a refund in one CHARACTER paying for a spend in
    #                   ANOTHER            -> closed by counting per character
    #   door thirteen -- an injection spending NO character at all
    #                                      -> closed by counting `$(` and the
    #                                         backtick, and by going per line
    #   door fourteen(a) -- a refund in the SAME character: the `;;` of a
    #                   `case`'s LAST arm is optional, so dropping it refunds
    #                   a `;` that pays for `; echo zzz`
    #                                      -> closed by counting STATEMENTS,
    #                                         which treats `;;` as a
    #                                         terminator and so cannot refund
    #   door fourteen(b) -- a refund in the STATEMENTS themselves: `[ A ] &&
    #                   [ B ] && echo X` and `[ A -a B ] && echo X && echo
    #                   zzz` are BOTH THREE STATEMENTS, so collapsing two
    #                   `test`s with `-a` refunds a statement that pays for
    #                   the injection
    #                                      -> closed by counting COMMAND
    #                                         POSITIONS per line, in TWO
    #                                         buckets. Both sides hold THREE
    #                                         positions, so the total cannot
    #                                         see it; the EFFECTIVE ones --
    #                                         those that are not a keyword,
    #                                         punctuation, or one of the
    #                                         condition/no-op primitives
    #                                         `[ [[ test true false :` --
    #                                         rise 1 to 2.
    #                                         THIS DESCRIBED A PER-WORD
    #                                         MULTISET UNTIL ROUND 24. That
    #                                         mechanism died closing door
    #                                         sixteen: once the walker had to
    #                                         emit EVERY command position,
    #                                         identity-matching started
    #                                         refusing honest same-position
    #                                         swaps (`if [ -e "$X" ]; then`
    #                                         -> `if false; then`, which two
    #                                         shipped mutants use).
    #                                         Measured cost on the shipped
    #                                         suite: ZERO, once jq source
    #                                         lines are exempted; ONE false
    #                                         positive without that exemption.
    #   door sixteen -- a command placed after a KEYWORD, which cost nothing
    #                   on any counted quantity because only the FIRST word
    #                   of each `;`-separated chunk was emitted: `...; then`
    #                   and `...; then echo INJECTED` both tokenised to
    #                   [if then]. It re-opened fifteen(a) by POSITION --
    #                   `; then . evilfile` tokenised the same way -- so
    #                   sourced code executed inside approve.sh again.
    #                                      -> closed by walking EVERY command
    #                                         position, with `(`/`)`
    #                                         tokenised so `(evilcmd)` cannot
    #                                         hide as one word, and `!` and
    #                                         `{` no longer dropped.
    # These guards exist to stop the CHEAP exploits, which is worth doing and
    # is all they do.
    # Everything above is a PROXY, not a parse, and the honest claim is that
    # it bounds the additive shapes that have been MEASURED, never "the
    # additive shape".
    # A substitution that REUSES an existing separator -- swapping the body of
    # one `case` arm for another, say -- keeps the budget and is accepted, as
    # it must be, since that is also what an honest reword looks like.
    # AND IT HAS A KNOWN FALSE POSITIVE, which is a defect of the proxy and is
    # named rather than hidden: widening a `case` pattern
    # (`...|*replace*)` -> `...|*replace*|import)`) is ONE line, anchored,
    # nothing else touched, and is REFUSED because `|` inside a shell pattern
    # is not a pipe and this counter cannot tell the two apart. That made the
    # refusal MESSAGE false for one round -- mut() said the mutation "ALSO
    # changed lines outside the site its label names", which was untrue of it
    # -- so hunks_local now reports WHICH layer refused and mut names the
    # budget. A mutant that must widen an alternation is unwritable through
    # mut() and belongs in CASE 27 instead; that is a real cost, accepted
    # deliberately, and recorded here so the next author is not puzzled by it.
    # A human reading the `mut` diff remains the control.
    # A SECOND FALSE POSITIVE EXISTED FOR ONE ROUND AND IS NOW RETIRED, which
    # is recorded because the retirement is the useful part. Round 24 found
    # that disarming a statement with the `:` builtin -- `rm -f "$X"` ->
    # `: "$X"`, the most natural one-token no-op -- was REFUSED, because the
    # command-word budget then compared word IDENTITIES and `:` is not `rm`.
    # Closing door sixteen replaced that with a count of command POSITIONS,
    # which accepts it: one position either way. CASE 27 asserts it as
    # ACCEPTED, so the retirement is measured rather than claimed here.
    # AND A THIRD, INTRODUCED BY ROUND 26 AND UNRECORDED UNTIL ROUND 27
    # (R27-F4): adding `'` to $SEP_CLASS to close door eighteen position B
    # made EVERY honest mutation that introduces an apostrophe refusable.
    # Measured: `546s/skipped./operator's skip./` and
    # `487s/...all remaining/...all that's left/` both return
    # `rc=1 reason=budget:'`. English possessives and contractions in
    # operator-facing strings are now unwritable through mut(). That is a
    # real cost of a real fix, and it is written here rather than left for
    # the next author to hit: the file documented exactly ONE live false
    # positive while shipping two.
    # AND A FOURTH, INTRODUCED BY ROUND 27 AND UNRECORDED UNTIL ROUND 28
    # (R28-F4) -- the same shape as the third, one round later, which is why
    # it is spelled out rather than appended. DELETING the jq-source
    # exemption put ~86 lines of jq PROGRAM through a SHELL tokeniser, so a
    # jq identifier at a pipe position reads as a command word. Measured:
    # `296s/| unique) as $ks/| sort) as $ks/` -- an honest substitution of
    # one jq builtin for another -- returns `rc=1 reason=budget:cmdword`,
    # because `cmd_words` on that line emits
    # `( ( ( $b keys_unsorted keys_unsorted unique` and `sort` is a word
    # none of them is. Pinned as a false positive by CASE 27 below.
    # THE ROUND-27 NOTE THAT MEASURED THE DELETION "BOTH WAYS" DOES NOT
    # COVER THIS. It re-ran the SHIPPED mutants and got an identical tally,
    # which says nothing about a mutation nobody has written yet -- and the
    # cost of deleting that exemption is paid entirely by future authors.
    if [ "$op" = "c" ]; then
      rstart="${hdr#*c}"; rend="${rstart#*,}"; rstart="${rstart%%,*}"
      [ $(( end - start )) -eq $(( rend - rstart )) ] || return 1
      # THE BUDGET IS PER CHARACTER, NOT A TOTAL, AND THAT IS DOOR TWELVE.
      # A single total is a CURRENCY: an edit that makes the anchor line
      # equivalently SIMPLER earns change, and the change buys a statement.
      # Round 19 spent it exactly that way -- `delete|replace|*delete*|
      # *replace*)` and `*delete*|*replace*)` are the same pattern (a bare
      # `delete` already matches `*delete*`), and dropping the two redundant
      # alternatives frees two `|` to pay for `; COUNT=999`. Totals: 6 and 6,
      # so the old test passed it, and the suite printed 91 passed, 0 failed
      # with the classifier semantically unchanged. PER CHARACTER it is
      # refused on `;` alone (2 removed, 3 added). Measured on the same pair:
      # the anchored half by itself leaves tests/data/approve_compound_replace.expected
      # MATCHING a mutated renderer, so the site the label named contributed
      # nothing to the CAUGHT verdict -- this file's own standard of proof.
      # PER LINE, NOT PER HUNK -- door thirteen's second half (R20-F1b).
      # Summing a hunk is the door-twelve currency argument one level up: two
      # ADJACENT anchor lines land in ONE hunk, so an equivalent rewrite of
      # the first refunds a `;` that pays for an injected statement on the
      # second. Measured on scripts/approve.sh:547-548, which the
      # `${_addr}${NL}` anchor matches as a pair: ACCEPTED with anchors=2
      # before this loop was moved inside the per-line walk.
      # AND COMMAND SUBSTITUTIONS ARE COUNTED, because that is the first
      # injection shape this oracle has met that spends NOTHING. `$(cmd)`,
      # `` `cmd` `` and `$(cmd)` inside an assignment were each MEASURED as
      # ACCEPTED: the full-suite proof re-aimed one mutant's sed at
      # `APPROVED="${APPROVED}$(cat zzz)${_addr}${NL}"` and printed 97
      # passed, 0 failed, while the anchored half ALONE printed 95 passed, 2
      # failed -- the site the label names contributing nothing, this file's
      # own standard. A backtick is a single character and lives in
      # $SEP_CLASS; `$(` is two and is counted separately.
      for ((k=0; k<=end-start; k++)); do
        rline=$(sed -n "$((start+k))p"  "$1")
        aline=$(sed -n "$((rstart+k))p" "$2")
        for sep_ch in $(printf '%s' "$SEP_CLASS" | fold -w1); do
          sep_rem=$(printf '%s' "$rline" | tr -cd "$sep_ch" | wc -c)
          sep_add=$(printf '%s' "$aline" | tr -cd "$sep_ch" | wc -c)
          if [ "$sep_add" -gt "$sep_rem" ]; then
            HUNKS_REASON="budget:$sep_ch"; return 1
          fi
        done
        sub_rem=$(printf '%s' "$rline" | grep -o '[$](' | wc -l)
        sub_add=$(printf '%s' "$aline" | grep -o '[$](' | wc -l)
        if [ "$sub_add" -gt "$sub_rem" ]; then
          HUNKS_REASON='budget:$('; return 1
        fi
        # AND THE STATEMENT COUNT, which is the quantity the character counts
        # were always standing in for (door fourteen, round 21).
        # AND THE COMMAND WORDS, which is what closes door fourteen(b).
        # THIS SAID "Skipped on lines that are jq source rather than shell"
        # until round 28. That exemption was DELETED at round 27 (door
        # eighteen-B), so the sentence described code that no longer existed
        # -- a stale claim sitting two lines above the guard it misdescribed.
        if ! quote_balanced "$rline" || ! quote_balanced "$aline"; then
          HUNKS_REASON='budget:unbalanced-quote'; return 1
        fi
        # DOOR TWENTY (round 28) -- see line_continues above for the two
        # measured exploits. MUST STAY BELOW THE QUOTE CHECK: the trailing-run
        # rule is only sound once the line's quotes are known to close.
        cont_rem=0; line_continues "$rline" && cont_rem=1
        cont_add=0; line_continues "$aline" && cont_add=1
        if [ "$cont_add" -ne "$cont_rem" ]; then
          HUNKS_REASON='budget:continuation'; return 1
        fi
          # COUNT COMMAND POSITIONS, NOT WORD IDENTITIES (round 24).
          # This compared the two multisets until door SIXTEEN forced the
          # walker to emit every command position, at which point the
          # identity test started refusing honest SAME-POSITION swaps:
          # `if [ -e "$X" ]; then` -> `if false; then` removes `[` and adds
          # `false` at the SAME position, and two shipped mutants (the
          # stale-targets and renderer-exit-status disarms) went red for it.
          # The quantity the budget was always standing in for is "did the
          # mutation add somewhere for code to RUN", which is the count.
          # It also retires the `:`-builtin false positive round 24 found:
          # `rm -f "$X"` -> `: "$X"` is one position either way.
          # THE COST, stated plainly: swapping one command for another at an
          # existing position is now free of THIS layer. It is not free of
          # the oracle -- locality, the declared anchor count, the site-
          # unchanged guard and the separator/`$(` budgets all still apply.
          # TWO COUNTS, because one of them is refundable on its own.
          # TOTAL positions alone accepts door FOURTEEN(b): collapsing
          # `[ A ] && [ B ]` into `[ A -a B ]` frees a position and pays
          # for `&& echo zzz` at 3 positions either way. EFFECTIVE
          # positions alone accepts nothing useful but says nothing about
          # structure. Both together refuse every door-sixteen shape and
          # door fourteen(b) while accepting an honest same-position swap.
          # INERT = occupies a command position without doing work:
          # the keywords, the punctuation, and the condition/no-op
          # primitives `[ [[ test true false :`. `false` is inert on
          # purpose -- `if [ -e "$X" ]; then` -> `if false; then` is the
          # shape two shipped disarm mutants use, and it is honest.
          cw_rem=$(cmd_words "$rline" | wc -l)
          cw_add=$(cmd_words "$aline" | wc -l)
          eff_rem=$(cmd_words "$rline" | eff_only | wc -l)
          eff_add=$(cmd_words "$aline" | eff_only | wc -l)
          if [ "$cw_add" -gt "$cw_rem" ] || [ "$eff_add" -gt "$eff_rem" ]; then
            HUNKS_REASON="budget:cmdword"; return 1
          fi
          # AND AN ASYMMETRIC SET TEST OVER THE EFFECTIVE WORDS, WHICH IS
          # DOOR SEVENTEEN (round 25). The two counts above are blind to a
          # command being SWAPPED OUT rather than appended: `echo "..."`
          # -> `. evilfile` and -> `eval "$EVIL"` are one position either
          # way, and both were certified rc=0 reason=locality. Round 24's
          # whole analysis was append-shaped, so the substitution
          # direction was never examined -- and the counts it introduced
          # are exactly what made substitution free.
          # EFFECTIVE-ONLY IS WHAT KEEPS ROUND 24'S TWO RETIREMENTS ALIVE.
          # A full identity test is what round 24 removed, because it
          # refused `if [ -e "$X" ]; then` -> `if false; then`. Restricted
          # to EFFECTIVE words that is no longer a problem: `false` is
          # INERT, so that swap introduces nothing, and neither does
          # `rm -f "$X"` -> `: "$X"`.
          # THE COUNTS STAY. This set test cannot see a REPEAT of a word
          # already present (`echo X` -> `echo X; echo Y`); the counts can.
          # Neither subsumes the other, which is why both are kept and
          # both are pinned (L7g, L7j, L7k, L7n).
          # LC_ALL=C ON BOTH SIDES. `sort -u` collates under the
          # ambient locale while `comm` compares bytes, so without this
          # `comm` prints `input is not in sorted order` and exits 1 --
          # 21 such lines went into the gate-26 log, inside a bracket
          # whose own block claimed a clean stderr (R26-F6). No exploit
          # was found through it, but feeding a tool input it rejects and
          # then discarding its exit status is not a contract this file
          # may rely on.
          eff_new=$(comm -13 \
            <(cmd_words "$rline" | eff_only | LC_ALL=C sort -u) \
            <(cmd_words "$aline" | eff_only | LC_ALL=C sort -u))
          if [ -n "$eff_new" ]; then
            HUNKS_REASON="budget:cmdword"; return 1
          fi
        stmt_rem=$(stmt_count "$rline")
        stmt_add=$(stmt_count "$aline")
        if [ "$stmt_add" -gt "$stmt_rem" ]; then
          HUNKS_REASON='budget:statements'; return 1
        fi
      done
    fi
    hit=0
    for ((i=start; i<=end; i++)); do
      case "$anchored" in
        *" $i "*) hit=1; HUNKS_REMOVED_ANCHORS=$((HUNKS_REMOVED_ANCHORS+1)) ;;
        # EVERY removed line must match the anchor, not merely ONE of them.
        # Round 15 paired an EQUIVALENT edit on the anchored line (reordering
        # the case alternation at scripts/approve.sh:518) with the real,
        # golden-breaking edit on the line below it (_destructive=0 -> 1), so
        # both landed in a single `518,519c518,519` hunk; "at least one
        # anchor line present" scored that local and CASE 19 printed PASS at
        # 54/0 while the site its label names contributed NOTHING -- measured,
        # by re-running the anchored half alone, which prints 51 passed, 3
        # failed. See the ROUND 15 paragraph in mut() below.
        *) return 1 ;;
      esac
    done
    # Unreachable while the arm above returns, and kept anyway: it is the
    # guard for a malformed header whose range is empty, where the loop body
    # never runs and nothing would otherwise be checked.
    [ "$hit" -eq 0 ] && return 1
  done <<< "$hunks"
  return 0
}
ok()  { PASS=$((PASS+1)); echo "PASS: $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL: $1"; }

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DATA="$ROOT/tests/data"
APPROVE="$ROOT/scripts/approve.sh"
DRIVER="$DATA/pty_drive.py"
# DEFINED HERE, NOT BESIDE THE CENSUS THAT FIRST USED IT. CASE 51 runs ~900
# lines earlier and read an EMPTY $SELF, so its derivation returned nothing
# and the case reported a missing wrapper that is in fact present -- the
# third ordering bug of this kind in this file (replay_stale_named, and
# round 27's own c51_opening). A name must exist when it is USED.
SELF="${BASH_SOURCE[0]}"

for t in jq column python3; do
  command -v "$t" >/dev/null 2>&1 || {
    echo "FAIL: $t is required — a golden suite that skips its tools reports nothing"
    exit 1
  }
done

WORK="$(mktemp -d "${TMPDIR:-/tmp}/o08golden.XXXXXX")" || { echo "cannot mktemp"; exit 1; }
# `chmod -R u+w` FIRST, because CASE 52 deliberately makes a directory
# read-only and an interrupt between the run and its `chmod 755` would
# otherwise leave $WORK undeletable -- a probe killed mid-run once already
# left tests/zzprobe25_tmp.sh behind in this repo for the mirror-image
# reason (a `finally` bypassed by SIGTERM). Cleanup must not assume the
# happy path it is there to clean up after.
trap 'chmod -R u+w "$WORK" 2>/dev/null; rm -rf "$WORK"' EXIT
mkdir -p "$WORK/bin" "$WORK/cwd"

# THE MUTANT LEDGER, WRITTEN AT RUNTIME BY `mut` AND READ BY CASE 21. A golden
# is only credited here once a mutation aimed at it has actually been RUN and
# PROVEN to make it fail, so "every golden has a mutant" stops being a claim
# about the TEXT of this file and becomes a claim about what executed.
: > "$WORK/mut_proven"

# A stub `terraform` whose `show -json` prints $PLAN_JSON, and whose every
# other subcommand is a LOUD failure — the retain.sh round-3 lesson, where a
# catch-all `exit 0` hid a live `terraform plan`.
# THE STUB CHECKS ITS ARGUMENT COUNT, AND THAT IS NOT PEDANTRY (R44-F3).
# `approve.sh:192` is the only `$IAC` call in the script and it passes exactly
# three words: `show -json "$PLAN_FILE"`. A stub that ignores extras MASKS the
# unquoting of that argument -- measured directly: with a plan file named
# `my plan.tfplan`, unquoting :192 made the permissive stub answer normally
# (the mutation looked EQUIVALENT) while a real terraform, which rejects
# `show -json my plan.tfplan` as two positional arguments, would fail. That is
# R-30's third answer, harness masking, found by changing the HARNESS rather
# than by arguing about the mutant.
cat > "$WORK/bin/terraform" <<'STUB'
#!/usr/bin/env bash
if [ "$#" -ne 3 ]; then
  echo "stub: terraform got $# argument(s), not 3: $*" >&2; exit 96
fi
# AND IT VALIDATES THE PATH IT WAS HANDED (R45-F1). Counting arguments caught
# the DROPPED-QUOTES mutation and nothing else: a stub that prints $PLAN_JSON
# whatever path it is given cannot tell "reads the plan the operator named"
# from "reads anything at all", so a VALUE-changing mutation such as
# `192s|"$PLAN_FILE"|"${PLAN_FILE%% *}"|` scored 225/3 with every failure
# coming from this file's own machinery and NOT ONE behavioural golden.
# Measured with the guard in place: the same mutant now exits 95 here and
# approve.sh reports `'terraform show -json my plan.tfplan' exited 95`.
[ -f "$3" ] || { echo "stub: no plan file at \"$3\"" >&2; exit 95; }
case "$1 ${2:-}" in
  "show -json")
    # R46-F2: READ THE FILE WE WERE HANDED. `[ -f "$3" ]` above proves
    # a path EXISTS; it cannot prove it is the plan the operator named,
    # and a mutant that points `show -json` at any existing file scored
    # 229/4 with ZERO behavioural goldens failing. Reading `$3` makes
    # the wrong path yield the wrong DOCUMENT: aimed at approve_ci.yaml
    # the shape check at scripts/approve.sh:204 refuses and the case
    # fails, measured. The fallback keeps every existing fixture working,
    # because the suite `touch`es its plan files empty and passes the
    # JSON in $PLAN_JSON.
    # READING $3 IS OPT-IN, AND THE REASON IS A MEASUREMENT (R46-F2).
    # Unconditionally reading the file broke CASES 46, 53 and 55 -- 135/100,
    # cascading because three failed goldens fail the mut CONTROL -- and the
    # cause is not a bug in those cases: `run_path` passes
    # `approve_ci.yaml tfplan` and approve.sh takes the FIRST positional, so
    # for them the "plan file" IS the YAML config, deliberately. A stub that
    # reads it hands the shape check at scripts/approve.sh:204 a YAML
    # document. So the read is enabled only by the replays that are actually
    # testing WHICH path reaches terraform, and `$(<file)` is a bash builtin
    # because those runs have a restricted PATH.
    if [ -n "${STUB_READ_PLAN:-}" ] && [ -s "$3" ]; then
      printf '%s\n' "$(<"$3")"
    else
      printf '%s\n' "$PLAN_JSON"
    fi ;;
  *) echo "stub: approve.sh invoked an unexpected subcommand: $*" >&2; exit 97 ;;
esac
STUB
chmod +x "$WORK/bin/terraform"
export PATH="$WORK/bin:$PATH"

# TWO MORE PATHS, EACH WITHHOLDING ONE THING (CASES 37-38). The technique is
# tests/test_o04_approve.sh's: symlink the tools a run needs into a directory
# and leave out the one under test, so the guard fires for the REASON the
# case names rather than because the binary happened to be missing.
mkstub () { # $1 = dir  $2.. = tools to symlink in
  local d="$1"; shift
  mkdir -p "$d"
  local t r
  for t in "$@"; do
    r="$(command -v "$t" 2>/dev/null)" || continue
    ln -sf "$r" "$d/$t"
  done
}
# `rm` IS IN THE LIST FOR A MEASURED REASON. Without it approve.sh cannot
# clear a `tfplan.targets` left behind by an earlier case, so the stale-
# targets refusal at scripts/approve.sh:116 fires FIRST and both of these
# cases silently test that guard instead of the one they name -- which is
# exactly what happened on the first red run here. A withheld PATH must
# withhold ONE thing.
STUB_TOOLS="bash env printf grep sed tail head column cat diff rm mkdir touch wc tr cut sort"
# shellcheck disable=SC2086
mkstub "$WORK/nojq" $STUB_TOOLS
ln -sf "$WORK/bin/terraform" "$WORK/nojq/terraform"
# AND A PATH WITH NO `column` AT ALL (CASE 61, round 33). scripts/approve.sh
# renders the overview table through `column -t` when it is present and falls
# back to raw tab-separated rows when it is not, and until round 33 NOTHING IN
# THIS REPO PINNED THE FALLBACK. Measured, on a complete mirror baselined
# first: deleting the fallback's row-printing entirely -- so the operator sees
# a bare `ACTION ADDRESS CHANGED` header and no plan -- left THIS SUITE AT
# 180/0, a clean sweep.
# THE RECORD SAID IT WAS COVERED, AND THAT CLAIM WAS FALSE TWICE OVER. This
# file's header called the branch "unreachable by construction, since the
# suite hard-requires `column`" -- but `column` is required by a LIST THIS
# FILE WRITES (STUB_TOOLS), not by construction, and removing it from one stub
# dir reaches the branch in four lines. And tracker-status.md said it was
# "held by a substring oracle in tests/test_o04_approve.sh": CASE 41d there
# withholds sed AND column and then asserts the address
# `module.aks.azurerm_kubernetes_cluster.this` appears -- which the PER-ITEM
# WALK LINE at scripts/approve.sh:527 emits just as much as the table row
# does, so the assertion survives the table being deleted. It proves the
# address appears SOMEWHERE, never that the operator was SHOWN THE PLAN, which
# is the round-4 F5 invariant approve.sh's own comment above that `if` cites
# by name (no line-cite here on purpose: it lands on a COMMENT, which
# check_refs.py rejects -- it caught this very sentence one edit ago).
# "Unreachable" and "covered elsewhere" are both CLAIMS, and this one was the
# worst kind: it closed an axis that was open.
STUB_NOCOL="$(printf '%s\n' $STUB_TOOLS | grep -v '^column$' | tr '\n' ' ')"
# shellcheck disable=SC2086
mkstub "$WORK/nocolumn" $STUB_NOCOL jq
ln -sf "$WORK/bin/terraform" "$WORK/nocolumn/terraform"
# shellcheck disable=SC2086
mkstub "$WORK/tofu" $STUB_TOOLS jq
# AND A THIRD WITHHOLDING PATH (CASE 45): jq present, NEITHER terraform nor
# tofu. Round 25 found scripts/approve.sh:171 -- the refusal an operator hits
# when no IaC binary is installed at all -- had no golden and no assertion
# anywhere in the repo.
# shellcheck disable=SC2086
mkstub "$WORK/noiac" $STUB_TOOLS jq
# AND A FOURTH (CASE 46): a `jq` that DELEGATES the shape validator's `-e`
# call to the real binary and exits 9 for everything else, so the renderer's
# exit status reaches scripts/approve.sh:348 with a value no other fixture
# produces. Round 25 measured that `348s/jq exited $ROWS_RC/jq exited 5/`
# survived o08, o04 and o05, because the ONLY fixture reaching that line
# (approve_badrender) carries 5 -- the per-axis rule again, on an operator-
# facing diagnostic. A stub is the honest instrument here: the exit status
# is the axis, and no real plan can be made to choose it.
# shellcheck disable=SC2086
mkstub "$WORK/jq9" $STUB_TOOLS
ln -sf "$WORK/bin/terraform" "$WORK/jq9/terraform"
JQ_REAL="$(command -v jq)"
cat > "$WORK/jq9/jq" <<JQSTUB
#!/usr/bin/env bash
for a in "\$@"; do [ "\$a" = "-e" ] && exec $JQ_REAL "\$@"; done
exit 9
JQSTUB
chmod +x "$WORK/jq9/jq"
# AND A FIFTH (CASE 53): a `jq` that likewise delegates the shape validator's
# `-e` call but renders a ROW COUNT THAT IS NOT A NUMBER, so
# scripts/approve.sh:377 -- "the row count is not a number" -- is reached.
# Round 28 found that line, and :624 below, had no golden and no assertion
# ANYWHERE in the repo: `grep -rn "is not a number" tests scripts` returned
# only approve.sh's own text, so not even a substring oracle covered it
# (R28-F3). The count is the FIRST line of the jq program's output, and no
# real plan can make it non-numeric, so a stub is again the honest
# instrument rather than a convenience.
# shellcheck disable=SC2086
mkstub "$WORK/jqnan" $STUB_TOOLS
ln -sf "$WORK/bin/terraform" "$WORK/jqnan/terraform"
cat > "$WORK/jqnan/jq" <<JQNAN
#!/usr/bin/env bash
for a in "\$@"; do [ "\$a" = "-e" ] && exec $JQ_REAL "\$@"; done
printf 'notanumber\nsome row\n'
JQNAN
chmod +x "$WORK/jqnan/jq"
# AND A SECOND ONE RENDERING A DIFFERENT NON-NUMERIC COUNT (CASE 55, R30-F2).
# jqnan alone goldens the row-count refusal's TEXT but NOT the `[$ROW_COUNT]`
# INTERPOLATION inside it: with only one fixture reaching scripts/approve.sh:377,
# hardcoding the message to the single value that fixture produces is
# undetectable. Measured before this stub existed: `s/(\[$ROW_COUNT\])/([notanumber])/`
# left this suite at 163/3 with ZERO goldens moved -- the only three failures
# were the suite's own bookkeeping noticing a shipped `mut`'s sed no longer
# matched. That is not a CAUGHT verdict by this file's own standard, and it is
# the same TEXT-versus-INTERPOLATION distinction CASE 46 draws against CASE 25.
# shellcheck disable=SC2086
mkstub "$WORK/jqnan2" $STUB_TOOLS
ln -sf "$WORK/bin/terraform" "$WORK/jqnan2/terraform"
cat > "$WORK/jqnan2/jq" <<JQNAN2
#!/usr/bin/env bash
for a in "\$@"; do [ "\$a" = "-e" ] && exec $JQ_REAL "\$@"; done
printf 'zero\nsome row\n'
JQNAN2
chmod +x "$WORK/jqnan2/jq"
# AND A READ-ONLY WORKING DIRECTORY (CASE 52), which is how
# scripts/approve.sh:631 -- "could not write $TARGETS_FILE" -- becomes
# reachable. It is the sibling of the stale-targets refusal already goldened
# at CASE 32: that one is "the OLD selection could not be cleared", this one
# is "the NEW selection could not be recorded", and both end with up.sh
# reading a target list that does not say what the operator approved.
# MODE RESTORED IMMEDIATELY AFTER THE RUN, because the EXIT trap's
# `rm -rf "$WORK"` cannot remove files from a directory it may not write.
mkdir -p "$WORK/rocwd"
printf 'execution:\n  humanInteraction: true\n' > "$WORK/rocwd/approve_ci.yaml"
touch "$WORK/rocwd/tfplan"
replay_ro_targets () { # the --partial walk, in a directory nothing may write
  chmod 555 "$WORK/rocwd"
  ( cd "$WORK/rocwd" && PLAN_JSON="$(cat "$DATA/approve_plan_partial.json")" \
      LC_ALL=C INPUT=approve_ci.yaml \
      python3 -I "$DRIVER" --answer y --answer n --answer a -- \
      bash "${MUT_APPROVE:-$APPROVE}" --partial tfplan >"$WORK/out" 2>&1 )
  local rc=$?
  chmod 755 "$WORK/rocwd"
  # NORMALISE THE SHELL'S OWN DIAGNOSTIC, WHICH IS NOT approve.sh's MESSAGE.
  # A failed `>` makes bash print `<abs path>/approve.sh: line 623: ...`, and
  # both the path and the line number would pin this machine's checkout
  # rather than the behaviour under test -- the first would break on any
  # other clone, the second on any edit above :623 to a script THIS ITEM DOES
  # NOT TOUCH. The substance (`tfplan.targets: Permission denied`) is kept,
  # because it is the evidence that the write is what failed.
  # `[^ ]*` RATHER THAN `.*`: the greedy form swallows everything before the
  # path on that line, so any real output bash happened to emit ahead of the
  # diagnostic would vanish into the normaliser (R29-F2, second half).
  sed -i 's#^[^ ]*/approve\.sh: line [0-9][0-9]*: #approve.sh: #' "$WORK/out"
  printf 'rc=%s\n' "$rc" >> "$WORK/out"
}

# THE SAME RUN WITH THE STREAMS SPLIT (CASE 79, R40-F5). replay_ro_targets
# above merges stdout and stderr, so a `>&2` dropped from scripts/approve.sh:631
# lands in the SAME file and approve_rotargets.expected still matches --
# measured, and the reason that site survived round 39's sweep. Only fd 2 is
# diverted, exactly as run_pty_err does it, so :456's tty gate still sees a
# terminal and the driver still sees its prompts.
replay_ro_targets_err () { # the --partial walk, read-only cwd, STDERR its own file
  chmod 555 "$WORK/rocwd"
  ( cd "$WORK/rocwd" && PLAN_JSON="$(cat "$DATA/approve_plan_partial.json")" \
      LC_ALL=C INPUT=approve_ci.yaml \
      python3 -I "$DRIVER" --stderr-file "$WORK/err" \
      --answer y --answer n --answer a -- \
      bash "${MUT_APPROVE:-$APPROVE}" --partial tfplan >"$WORK/out" 2>/dev/null )
  local rc=$?
  chmod 755 "$WORK/rocwd"
  # SAME NORMALISER AS replay_ro_targets, AND FOR THE SAME REASON: bash's own
  # `<abs path>/approve.sh: line NNN:` diagnostic for the failed `>` is on fd 2
  # too, so it now lands in the artefact instead of beside it.
  sed -i 's#^[^ ]*/approve\.sh: line [0-9][0-9]*: #approve.sh: #' "$WORK/err"
  printf 'rc=%s\n' "$rc" >> "$WORK/err"
  ART="$WORK/err"
}

# AND A SECOND READ-ONLY DIRECTORY WHOSE PLAN IS NOT CALLED `tfplan`
# (CASE 56, R30-F3). Same reason as jqnan2 above: rocwd alone pins the
# refusal's TEXT while leaving `$TARGETS_FILE` free to be a literal, because
# every fixture reaching scripts/approve.sh:631 names the plan `tfplan` and so
# derives the same `tfplan.targets`. Measured before this existed:
# `s/could not write $TARGETS_FILE; nothing approved\./could not write tfplan.targets; nothing approved./`
# left the suite 163/3 with approve_rotargets.expected still MATCHING. This is
# the exact sibling of scripts/approve.sh:117, which CASE 48 closed one round
# earlier with a second plan name, and it is built by copying that case.
mkdir -p "$WORK/rocwd2"
printf 'execution:\n  humanInteraction: true\n' > "$WORK/rocwd2/approve_ci.yaml"
touch "$WORK/rocwd2/other.tfplan"
replay_ro_targets2 () { # the same walk, over a plan with a DIFFERENT name
  chmod 555 "$WORK/rocwd2"
  ( cd "$WORK/rocwd2" && PLAN_JSON="$(cat "$DATA/approve_plan_partial.json")" \
      LC_ALL=C INPUT=approve_ci.yaml \
      python3 -I "$DRIVER" --answer y --answer n --answer a -- \
      bash "${MUT_APPROVE:-$APPROVE}" --partial other.tfplan >"$WORK/out" 2>&1 )
  local rc=$?
  chmod 755 "$WORK/rocwd2"
  sed -i 's#^[^ ]*/approve\.sh: line [0-9][0-9]*: #approve.sh: #' "$WORK/out"
  printf 'rc=%s\n' "$rc" >> "$WORK/out"
}
# A `tofu` THAT FAILS, because a SUCCEEDING tofu renders byte-identically to a
# succeeding terraform and so proves nothing about WHICH binary ran. The exit
# status is echoed back in the refusal, which names $IAC -- that is the only
# place the choice is observable, so that is where it is pinned.
# THE TOFU STUB CARRIES THE SAME TWO GUARDS AS THE TERRAFORM ONE (R45-F9).
# Nothing routes a mutated `show -json` down this path today, so it masks
# nothing yet -- which is exactly why it is closed now rather than after it
# does. Two stubs with different strictness is a trap with a timer on it.
cat > "$WORK/tofu/tofu" <<'TOFUSTUB'
#!/usr/bin/env bash
if [ "$#" -ne 3 ]; then
  echo "stub: tofu got $# argument(s), not 3: $*" >&2; exit 96
fi
[ -f "$3" ] || { echo "stub: no plan file at \"$3\"" >&2; exit 95; }
case "$1 ${2:-}" in
  "show -json")
    # R46-F2: READ THE FILE WE WERE HANDED. `[ -f "$3" ]` above proves
    # a path EXISTS; it cannot prove it is the plan the operator named,
    # and a mutant that points `show -json` at any existing file scored
    # 229/4 with ZERO behavioural goldens failing. Reading `$3` makes
    # the wrong path yield the wrong DOCUMENT: aimed at approve_ci.yaml
    # the shape check at scripts/approve.sh:204 refuses and the case
    # fails, measured. The fallback keeps every existing fixture working,
    # because the suite `touch`es its plan files empty and passes the
    # JSON in $PLAN_JSON.
    # READING $3 IS OPT-IN, AND THE REASON IS A MEASUREMENT (R46-F2).
    # Unconditionally reading the file broke CASES 46, 53 and 55 -- 135/100,
    # cascading because three failed goldens fail the mut CONTROL -- and the
    # cause is not a bug in those cases: `run_path` passes
    # `approve_ci.yaml tfplan` and approve.sh takes the FIRST positional, so
    # for them the "plan file" IS the YAML config, deliberately. A stub that
    # reads it hands the shape check at scripts/approve.sh:204 a YAML
    # document. So the read is enabled only by the replays that are actually
    # testing WHICH path reaches terraform, and `$(<file)` is a bash builtin
    # because those runs have a restricted PATH.
    if [ -n "${STUB_READ_PLAN:-}" ] && [ -s "$3" ]; then
      printf '%s\n' "$(<"$3")"
    else
      printf '%s\n' "$PLAN_JSON"
    fi; exit 7 ;;
  *) echo "stub: approve.sh invoked an unexpected subcommand: $*" >&2; exit 97 ;;
esac
TOFUSTUB
chmod +x "$WORK/tofu/tofu"

run_path () { # $1 = PATH to use, $2 = plan JSON, then approve.sh args
  local pathdir="$1" pj="$2"; shift 2
  ( cd "$WORK/cwd" && PATH="$pathdir" LC_ALL=C INPUT=approve_ci.yaml PLAN_JSON="$pj" \
      bash "${MUT_APPROVE:-$APPROVE}" "$@" >"$WORK/out" 2>"$WORK/err" )
  local rc=$?
  printf 'rc=%s\n' "$rc" >> "$WORK/err"
}

# `$INPUT` is RELATIVE and the run happens in $WORK/cwd, so the only place the
# path appears in a rendering — U7's no-op message — is stable across machines.
# An absolute mktemp path there would make the golden unportable.
printf 'execution:\n  humanInteraction: true\n'  > "$WORK/cwd/approve_ci.yaml"
printf 'execution:\n  humanInteraction: false\n' > "$WORK/cwd/approve_ci_false.yaml"
touch "$WORK/cwd/tfplan"
# A SECOND PLAN FILE WITH A DIFFERENT NAME, for CASE 34. Every fixture in
# this tree called the plan `tfplan`, which made the ${PLAN_FILE} in
# scripts/approve.sh:114 indistinguishable from the literal.
touch "$WORK/cwd/other.tfplan"

golden() { # $1 = description, $2 = actual file, $3 = golden basename under tests/data
  local exp="$DATA/$3" d
  printf '%s\n' "$3" >> "$WORK/golden_seen"
  if [ ! -r "$exp" ]; then bad "$1 (golden tests/data/$3 is missing or unreadable)"; return; fi
  d="$(diff -u "$exp" "$2" 2>&1)"
  if [ -z "$d" ]; then ok "$1"; else bad "$1"; printf '%s\n' "$d" | sed -n '1,60p'; fi
}

# NON-TTY RUN. Streams are captured SEPARATELY, which is itself part of what is
# pinned: approve.sh sends rows to stdout and refusals to stderr, and `up.sh`
# and a CI log treat those differently. Merging them with 2>&1 would make a
# line that moved between streams invisible.
#
# `LC_ALL=C` IS SET IN BOTH RUNNERS, and it is about the GOLDEN, not the
# script. `column -t` computes its column widths from character WIDTH, which
# is locale-dependent, so the same rows can align differently under a UTF-8
# locale than under C -- and an alignment difference is precisely what a
# byte-for-byte oracle reports as a failure. Pinning the locale makes the
# goldens portable to a machine whose LANG differs from this one. It costs
# nothing on the content: every address, action and attribute name in the
# committed fixtures is ASCII, and approve.sh's own UTF-8 em-dashes sit in
# prose lines that `column` never measures.
run_plain() { # $1 = plan file, $2 = input yaml, then approve.sh args
  local plan="$1" inp="$2"; shift 2
  ( cd "$WORK/cwd" && PLAN_JSON="$(cat "$plan")" LC_ALL=C INPUT="$inp" \
      bash "${MUT_APPROVE:-$APPROVE}" "$@" >"$WORK/out" 2>"$WORK/err" )
  local rc=$?
  printf 'rc=%s\n' "$rc" >> "$WORK/out"
}
# DEFINED HERE, NOT WITH THE OTHER replay_* HELPERS, because CASE 48 runs
# ~260 lines before those are defined and a function must exist when it is
# CALLED, not merely when the file ends.
run_defaults() { # $1 = humanInteraction value, $2 = plan JSON, $3 = "keep"|"drop" tfplan
  # NO `INPUT=` AND NO POSITIONAL PLAN, which is the whole point: every other
  # case in this file sets both, so scripts/approve.sh:137's
  # `${INPUT:-inputs/input.example.yaml}` and :101's third tier
  # `${PLAN_ARG:-${PLAN_OUT:-tfplan}}` were dead to the suite (R27-F5).
  rm -rf "$WORK/defaults"; mkdir -p "$WORK/defaults/inputs"
  printf 'execution:\n  humanInteraction: %s\n' "$1" > "$WORK/defaults/inputs/input.example.yaml"
  [ "$3" = keep ] && touch "$WORK/defaults/tfplan"
  ( cd "$WORK/defaults" && LC_ALL=C PLAN_JSON="$2" \
      bash "${MUT_APPROVE:-$APPROVE}" >"$WORK/out" 2>"$WORK/err" )
  local rc=$?
  printf 'rc=%s\n' "$rc" >> "$WORK/out"
  printf 'rc=%s\n' "$rc" >> "$WORK/err"
}
replay_stale_named() { # replay_stale with a plan whose name is NOT tfplan
  rm -rf "$WORK/stale_n"; mkdir -p "$WORK/stale_n"
  printf 'execution:\n  humanInteraction: true\n' > "$WORK/stale_n/approve_ci.yaml"
  touch "$WORK/stale_n/other.tfplan"
  printf 'module.OLD.azurerm_resource_group.stale\n' > "$WORK/stale_n/other.tfplan.targets"
  chmod 555 "$WORK/stale_n"
  ( cd "$WORK/stale_n" && PLAN_JSON="$(cat "$DATA/approve_plan_golden.json")" LC_ALL=C \
      INPUT=approve_ci.yaml bash "${MUT_APPROVE:-$APPROVE}" other.tfplan >"$WORK/out" 2>&1 </dev/null )
  printf 'rc=%s\n' "$?" >> "$WORK/out"
  chmod 755 "$WORK/stale_n"
  ART="$WORK/out"
}

# THE SAME RUNNER TAKING THE DOCUMENT DIRECTLY rather than from a file, because
# CASE 29's document is the EMPTY STRING and there is no such file to commit --
# a zero-byte fixture would be indistinguishable from one lost in a checkout.
# The rc line goes to the stream under test, and CASE 29 reads stderr.
run_plain_pj() { # $1 = plan JSON (may be empty), $2 = input yaml, then approve.sh args
  local pj="$1" inp="$2"; shift 2
  ( cd "$WORK/cwd" && PLAN_JSON="$pj" LC_ALL=C INPUT="$inp" \
      bash "${MUT_APPROVE:-$APPROVE}" "$@" >"$WORK/out" 2>"$WORK/err" )
  local rc=$?
  printf 'rc=%s\n' "$rc" >> "$WORK/err"
}

# PTY RUN. One transcript, because that is what the operator sees: stdout and
# stderr share a terminal.
run_pty() { # $1 = plan file, $2 = comma-separated answers ("" for none), then args
  local plan="$1" answers="$2"; shift 2
  local -a aflags=()
  if [ -n "$answers" ]; then
    local IFS=','
    for a in $answers; do aflags+=(--answer "$a"); done
  fi
  ( cd "$WORK/cwd" && PLAN_JSON="$(cat "$plan")" LC_ALL=C INPUT=approve_ci.yaml \
      python3 -I "$DRIVER" "${aflags[@]}" -- \
      bash "${MUT_APPROVE:-$APPROVE}" "$@" >"$WORK/out" 2>&1 )
  local rc=$?
  printf 'rc=%s\n' "$rc" >> "$WORK/out"
}

# PTY RUN THAT ENDS STDIN WHEN THE ANSWERS RUN OUT (CASE 58). Identical to
# run_pty except the driver sends EOF rather than going quiet, which is what
# makes scripts/approve.sh:537's nobody-left-to-ask refusal reachable at all.
run_pty_eof() { # $1 = plan file, $2 = answers (fewer than the plan has rows)
  local plan="$1" answers="$2"; shift 2
  local -a aflags=()
  if [ -n "$answers" ]; then
    local IFS=','
    for a in $answers; do aflags+=(--answer "$a"); done
  fi
  ( cd "$WORK/cwd" && PLAN_JSON="$(cat "$plan")" LC_ALL=C INPUT=approve_ci.yaml \
      python3 -I "$DRIVER" --eof-when-spent "${aflags[@]}" -- \
      bash "${MUT_APPROVE:-$APPROVE}" "$@" >"$WORK/out" 2>&1 )
  local rc=$?
  printf 'rc=%s\n' "$rc" >> "$WORK/out"
}

# PTY RUNS THAT KEEP THE TWO STREAMS APART (CASES 73-77 and 79, rounds
# 39-40 -- CASE 78 keeps them apart WITHOUT a pty, see `replay_stale_err`).
# WHY THESE EXIST, MEASURED RATHER THAN ARGUED: round 39 mutated each of
# approve.sh's 43 `>&2` sites one at a time and ran every suite in this tree
# against each mutant, and a large block of them was caught by NOTHING.
# THE LIVE CENSUS, AND THE ONLY FIGURE WORTH QUOTING (R41-F1, re-run with a
# logged provenance at R42-F8). `bg.sh r42_census`, script
# scratchpad/r42_census.sh, log /home/ubuntu/.claude-bg/r42_census.log,
# `=== bg.sh EXIT=0 at 2026-11-02T21:26:04Z elapsed=705s ===`: all 43 sites
# from `grep -n ' >&2' scripts/approve.sh`, mutated ONE AT A TIME with
# `s/ >&2//` in four parallel MIRRORED trees (a mirror is mandatory --
# `MUT_APPROVE=` cannot be a global, because this file unsets it after the
# first mut). RESULT: **41 of 43 CAUGHT by this suite alone**; the only 2
# uncaught are :629 and :630, which fail NOTHING at all (`allfails=[0]`), and
# those are UNREACHABLE -- scripts/approve.sh:556-565 exits when
# APPROVED_COUNT is 0, and APPROVED_COUNT counts only `[ -n "$_l" ]` lines, so
# the `printf '%s' "$APPROVED"` at :623 always writes at least one byte and the
# empty-file branch can never run. **ZERO reachable `>&2` sites are
# uncovered.**
# WHAT R42-F8 CHANGED ABOUT THIS BLOCK IS THE PROVENANCE, NOT THE RESULT.
# The round-41 run claimed "four mirrored trees whose baseline was proven
# 224/0 first" and "measured against the suite as it actually ships", and
# NEITHER WAS IN AN ARTEFACT: that script logged no baseline (one was run by
# hand, for ONE worker, outside the log) and its mirror predated that round's
# own edits. The re-run fixed the BASELINE half properly: each worker logs its
# own baseline and ABORTS unless it reads `224 passed, 0 failed` (all four
# did), and every worker's approve.sh is verified restored at the end (all
# four were).
# IT DID NOT FIX THE OTHER HALF, AND CLAIMED IT HAD (R43-F2). This block said
# the mirror base was "`cmp -s`-proven identical to the SHIPPED tree". It is
# not: `cmp -s` against the shipped file is NON-ZERO, 37 lines differ, and the
# first hunk is this very paragraph -- the mirror was taken BEFORE the round's
# own comment edits, which is VERBATIM what R42-F8 faulted round 41 for,
# reintroduced by the sentence that was fixing it. No `cmp -s` was logged
# anywhere either, so "proven" had no artefact behind it.
# THE TRUE, NARROWER CLAIM, MEASURED: `diff <(grep -vE '^[[:space:]]*#'
# <mirror>) <(grep -vE '^[[:space:]]*#' tests/test_o08_golden.sh)` is EMPTY,
# `scripts/approve.sh` is byte-identical, `diff -rq tests/data` is empty, and
# every `*.tf` is unchanged. The census therefore ran against the shipped
# EXECUTABLE content, and differs from the shipped tree in comments only.
# IT ALSO HARDENS THE ORACLE, which round 42 called weak and was right to:
# a site now counts as CAUGHT only when a NUMBERED GOLDEN case fails, with
# CASE 19, 21 and 23 excluded, and the failing case names are written into the
# log per site (:117 and :118 by CASE 78, :624 by CASE 79, :550 by 73, :563 by
# 74, :577-581 by 75, :611-618 by 76, :536-539 by 77). The earlier verdict
# credited ANY failure. THE EXCLUSION IS NOT COSMETIC: in a whole-tree mirror
# the `mut` harness's own CONTROL replay runs the MUTATED approve.sh too, so
# CASE 19 lines are expected noise and not evidence -- which is the
# explanation for the `:613` oddity round 42 flagged as possible cross-case
# coupling. It is not coupling.
# THE HISTORICAL PARTITION, NOW DERIVED FROM ROUND 39'S OWN LOG
# (/home/ubuntu/.claude-bg/o08_round39.log) INSTEAD OF ARGUED ABOUT:
#   43 STDERR sites (`:7`); 23 of them `SURVIVES EVERY SUITE`; so 20 were
#   caught by the non-tty goldens. Of the 23 survivors --
#     :117 :118 :624            -> closed by CASES 78 and 79   (3)
#     :629 :630                 -> UNREACHABLE                 (2)
#     the remaining 18          -> closed by CASES 73-77       (18)
#   and 18 + 3 + 2 = 23.
# `:612` IS NOT AMONG THE 23: round 39 scored it `CAUGHT (4 failed)` at `:65`
# of that log. That single site is the whole discrepancy.
# WHAT THIS MEANS IS WORSE FOR ME THAN THE DEFECT IT REPLACES, AND IS WRITTEN
# PLAINLY FOR THAT REASON (R43-F1). Round 39's 23 was RIGHT. Round 40's
# "closed 18 of 23" was RIGHT. "The 20 that DID score CAUGHT" was RIGHT.
# Round 41's review re-derived the partition, got 24 / 19 / 19 by counting
# `:612` as a survivor, and I WROTE ITS FIGURES INTO THIS FILE AND INTO THE
# TRACKER ROW WITHOUT DERIVING THEM MYSELF -- turning three correct numbers
# into three wrong ones, and marking a correct sentence as off by one. The
# log that settles it had been on disk since before round 40 ran.
# THE RULE THIS BREAKS IS NOT "CHECK YOUR NUMBERS" BUT ITS MIRROR IMAGE: a
# confident re-derivation from a reviewer is still a claim, and R-30's
# derive-it-yourself applies to CORRECTIONS exactly as it applies to the
# things being corrected. Nine rounds of finding stale figures made me quick
# to believe one more; that is the habit, not the arithmetic.
# The reason the block existed is
# structural, not an oversight in any one case: `run_pty` merges the streams
# (`2>&1`), so a message that MOVES from stderr to stdout is invisible to a
# golden over that transcript -- and the interactive walk's refusals (:536-539
# :550 :563 :577-581 :611-618 :624) are reachable ONLY through a pty, because
# scripts/approve.sh:456 refuses a non-terminal stdin before the walk begins.
# The 20 `>&2` sites that DID score CAUGHT at round 39 were caught by the
# non-tty goldens (`run_plain` already splits), which is why the hole was
# invisible: the axis LOOKED covered at the file level while being empty on
# the pty path. THE FIGURE IS 20, DERIVED as 43 minus the 23 survivors in
# /home/ubuntu/.claude-bg/o08_round39.log. It said 20 originally, I changed it
# to 19 on round 41's say-so, and round 43 showed 20 was right all along
# (R43-F1).
# THE DIVERSION IS NARROW ON PURPOSE: stdin and stdout stay on the terminal,
# so :456's gate still sees a tty and the driver can still see the prompts it
# answers; only fd 2 moves. tests/data/pty_drive.py --selftest pins both
# directions of that (CASE 20).
# THIS IS NOT COSMETIC. An operator running `task approve 2>/dev/null`, or
# piping stdout into anything, sees refusals vanish or error text contaminate
# a parsed stream -- so WHICH stream a refusal uses is operator-visible
# behaviour, and until these cases nothing in this repo asserted it.
run_pty_err() { # $1 = plan file, $2 = answers, then args; stderr to its own file
  local plan="$1" answers="$2"; shift 2
  local -a aflags=()
  if [ -n "$answers" ]; then
    local IFS=','
    for a in $answers; do aflags+=(--answer "$a"); done
  fi
  ( cd "$WORK/cwd" && PLAN_JSON="$(cat "$plan")" LC_ALL=C INPUT=approve_ci.yaml \
      python3 -I "$DRIVER" --stderr-file "$WORK/err" "${aflags[@]}" -- \
      bash "${MUT_APPROVE:-$APPROVE}" "$@" >"$WORK/out" 2>/dev/null )
  local rc=$?
  printf 'rc=%s\n' "$rc" >> "$WORK/err"
}

run_pty_eof_err() { # the same, for the refusal that needs stdin to END
  local plan="$1" answers="$2"; shift 2
  local -a aflags=()
  if [ -n "$answers" ]; then
    local IFS=','
    for a in $answers; do aflags+=(--answer "$a"); done
  fi
  ( cd "$WORK/cwd" && PLAN_JSON="$(cat "$plan")" LC_ALL=C INPUT=approve_ci.yaml \
      python3 -I "$DRIVER" --eof-when-spent --stderr-file "$WORK/err" \
      "${aflags[@]}" -- \
      bash "${MUT_APPROVE:-$APPROVE}" "$@" >"$WORK/out" 2>/dev/null )
  local rc=$?
  printf 'rc=%s\n' "$rc" >> "$WORK/err"
}

# ---------------------------------------------------------------------------
# CASE 1 — the whole rendered table, byte for byte, for a plan carrying every
# action label the renderer can produce. This is the case the substring suites
# cannot write: it pins COLUMN ALIGNMENT, the order of the sections, the blank
# lines between them, and the absence of the dropped no-op.
run_plain "$DATA/approve_plan_golden.json" approve_ci.yaml tfplan
golden "CASE 1: the full rendering matches tests/data/approve_render_stdout.expected" \
       "$WORK/out" approve_render_stdout.expected

# CASE 2 — and the refusal went to STDERR, byte for byte. A golden over the
# merged streams would pass even if every row had been written to stderr,
# where `up.sh` and a CI log would never show it to anyone.
cp "$WORK/err" "$WORK/err1"
golden "CASE 2: the non-tty refusal matches tests/data/approve_render_stderr.expected" \
       "$WORK/err1" approve_render_stderr.expected

# CASE 3 — the per-item walk, byte for byte, including every prompt, the
# re-stated item, the `changes:` line, `skipped.`, the `approved by 'a'`
# line, and the ABORTED verdict a single `n` produces without --partial.
run_pty "$DATA/approve_plan_walk.json" 'y,n,a' tfplan
golden "CASE 3: the y/n/a walk matches tests/data/approve_walk.expected" \
       "$WORK/out" approve_walk.expected

# CASE 4 — the same answers under --partial render the PARTIAL verdict and the
# -target list instead. The plan is deliberately free of deletes and replaces:
# approve.sh NOTICES a destroy under --partial (U8) and proceeds since R-58;
# that notice has its own case in tests/test_o05_prompts.sh.
run_pty "$DATA/approve_plan_partial.json" 'y,n,a' --partial tfplan
golden "CASE 4: --partial matches tests/data/approve_partial.expected" \
       "$WORK/out" approve_partial.expected

# CASE 5 — and the file `up.sh` actually READS is pinned too.
# ORDER-COUPLED TO CASE 4 ON PURPOSE, AND SAID SO: this reads the
# $WORK/cwd/tfplan.targets that CASE 4's run left behind, so moving CASE 4 below
# it silently changes what is being oracled. approve.sh removes that file near the
# top of EVERY run, so a stale one from an earlier case cannot survive into a
# later one -- the coupling is to CASE 4's run having happened, not to its bytes
# lingering. CASE 19's `replay_targets` re-runs the same command for the same
# reason rather than reusing this file. The transcript
# and the targets file are two different artefacts and only one of them is
# load-bearing: up.sh applies what is in the file, not what was printed.
if [ -r "$WORK/cwd/tfplan.targets" ]; then
  cp "$WORK/cwd/tfplan.targets" "$WORK/targets"
  golden "CASE 5: tfplan.targets matches tests/data/approve_partial_targets.expected" \
         "$WORK/targets" approve_partial_targets.expected
else
  bad "CASE 5: --partial wrote no tfplan.targets for up.sh to read"
fi

# CASE 6 — a plan with no resource changes at all. Driven on a pty with NO
# answers, so the transcript also proves the walk is never entered: there is
# nothing to approve and the script exits 0 having asked nobody.
run_pty "$DATA/approve_plan_empty.json" '' tfplan
golden "CASE 6: the empty plan matches tests/data/approve_empty.expected" \
       "$WORK/out" approve_empty.expected

# CASE 7 — an OUTPUT-ONLY plan is not "nothing". Terraform still applies it and
# the operator is entitled to be told which outputs move, which is a different
# message from CASE 6's and is pinned as such.
run_pty "$DATA/approve_plan_outputs_only.json" '' tfplan
golden "CASE 7: the output-only plan matches tests/data/approve_outputs.expected" \
       "$WORK/out" approve_outputs.expected

# CASE 8 — an unparseable answer is rejected WITHOUT consuming the item, and
# `q` quits with nothing applied. Both the re-prompt and the quit text are
# pinned; a substring oracle cannot see that the item was re-asked rather than
# silently skipped.
run_pty "$DATA/approve_plan_walk.json" 'x,q' tfplan
golden "CASE 8: a bad answer then q matches tests/data/approve_quit.expected" \
       "$WORK/out" approve_quit.expected

# CASE 9 — U7's no-op. humanInteraction:false must print its three lines and
# exit 0 with NO plan read, which is what lets CI run plan->approve->up
# unconditionally. Pinned byte for byte because the message names the config
# file, and an operator auditing a CI log reads exactly this.
run_plain "$DATA/approve_plan_golden.json" approve_ci_false.yaml tfplan
golden "CASE 9: the U7 no-op matches tests/data/approve_u7.expected" \
       "$WORK/out" approve_u7.expected

# ---------------------------------------------------------------------------
# CASES 10-12 — THE TERMINAL VERDICTS OF THE WALK, which the first nine
# goldens left unpinned. Found by the O-08 adversarial reviewer (round 1,
# finding 1, high) and it was a real hole, not a thoroughness note:
# `sed -i '572d' scripts/approve.sh` DELETES the success line outright and this
# suite still scored 20/0, as did tests/test_o05_prompts.sh at 44/0. Nothing
# else in the repo rendered it. THE RECIPE THIS SENTENCE ONCE CARRIED WAS
# WRONG WHEN IT WAS WRITTEN, not merely stale, and round 10 caught it:
# `grep -rn "approved all" tests/` was claimed to have "found only approve.sh
# itself", but it searches tests/ and approve.sh lives in scripts/, so that
# command could never have returned it. Re-derived, and scoped to exclude the
# goldens THIS ITEM added (which now render the line by design):
# `grep -rn "approved all" tests/ --exclude-dir=data --exclude=test_o08_golden.sh`
# returns nothing, which is the claim actually meant. Unscoped it returns a
# figure this comment no longer states -- it was 5, then 7, and was 16 when
# R44-F5 re-ran it. THE ROW CLAIMED BOTH R18 FIGURES HAD BEEN "rewritten
# WITHOUT literals rather than with fresh ones" AND THIS ONE HAD NOT BEEN:
# a half-applied correction recorded as complete, which is why the literal is
# gone now rather than refreshed. WHAT IT COUNTS WAS ALSO WRONG (R45-F6): the
# breakdown below said two goldens plus five self-references, which is 7 and
# contradicted the same paragraph's own 16. Re-derived: FOUR goldens
# (approve_a_2of2, approve_all_2of2, approve_all_by_a, approve_all) plus
# twelve hits inside this file. The old breakdown named: two goldens
# (tests/data/approve_all.expected and approve_all_by_a.expected) plus five
# self-references inside this very file, which grew as the cases citing the
# string did. That is this file printing a derivation that no longer
# reproduces its own figure, 300 lines after the paragraph warning about
# exactly that -- i.e. this item is what closed the hole, and the unscoped
# count is a moving number that should be re-run, never quoted from here. CASE 13 in tests/test_o05_prompts.sh
# oracles the exit code, and CASE 13b beside it oracles the absent targets
# file; an earlier version of this sentence said "the exit code alone", which
# round 10 measured false at tests/test_o05_prompts.sh:159-161. The suite header claims a golden "cannot see a line that
# vanished"; for the lines that announce whether an apply happens, it could
# not, which made the claim the thing being falsified.
#
# TWO VERDICTS, THREE TRANSCRIPTS -- AND THE COUNT IS SAID THAT WAY BECAUSE
# THE ROUND-2 REVIEWER CAUGHT THIS BANNER SAYING "THE THREE TERMINAL
# VERDICTS". CASES 10 and 11 reach the SAME verdict (the atomic-apply success
# line) by two different routes, and CASE 12 reaches the REFUSED verdict. A
# count of transcripts is not a count of verdicts, and writing the first while
# meaning the second is the stale-enumerative-claim defect R-30 exists to
# catch.
#
# WHAT THESE LINES ARE AND ARE NOT, CORRECTED. An earlier draft of this banner
# called the success line "the ONE transcript `scripts/up.sh` consumes as
# approval". THAT IS FALSE and the round-2 reviewer measured it:
# `scripts/up.sh` runs `if ! bash scripts/approve.sh ... "$PLAN_OUT"` and
# branches on the EXIT STATUS, then reads `${PLAN_OUT}.targets` for the
# selection. It never captures approve.sh's stdout -- there is no `$(...)`
# around that call and no pipe into it. So deleting the success line is an
# OPERATOR-FACING regression (a silent apply, with nothing on screen saying
# what was approved), not an apply-correctness one. The hole is worth closing
# on its own terms; inflating it into a correctness bug would be the same
# over-claiming this file keeps finding elsewhere.

# CASE 10 — EVERY ITEM APPROVED, the path that ends in an apply. `REJECTED` is
# 0, so the saved plan is applied ATOMICALLY rather than targeted -- the R-9
# default, taken even under --partial. Item 3 is a `delete`, which is fine
# here: U8's elevated confirm lives in up.sh over the saved plan, and only
# --partial's re-plan-from-configuration path NOTICES a destroy and proceeds
# since R-58 -- see
# CASE 19 in tests/test_o05_prompts.sh, which pins that notice for a DELETE
# while CASE 20 in tests/test_o05_prompts.sh pins the same path for a
# REPLACE. This comment cited the replace case for a delete until round 3.
# check_refs.py cannot catch a citation that RESOLVES but points at the
# SIBLING, so that class stays on the reader -- and note that every case
# number named here must be QUALIFIED with its file on ONE line, or the
# checker reads it as a reference to this file and reports it dangling,
# which is what the first draft of this very correction did.
# (A citation must sit on ONE line. That one was first written split across
# two, and check_refs.py read its orphaned number as a file-local reference and
# reported it dangling -- the grammar working exactly as intended. The lesson
# costs a reword rather than a rule: do not re-type the number when explaining
# it, or the explanation becomes a second dangling citation, which is what the
# first attempt at THIS comment did.)
run_pty "$DATA/approve_plan_walk.json" 'y,y,y,y' tfplan
golden "CASE 10: every item approved matches tests/data/approve_all.expected" \
       "$WORK/out" approve_all.expected

# CASE 11 — the SAME verdict reached by `a` at the first item, which is the
# path an operator actually takes on a plan they trust. It renders three
# "approved by 'a'" lines in place of three prompts, so the transcript differs
# from CASE 10's everywhere except the verdict -- which is precisely why both
# are pinned rather than one standing in for the other.
run_pty "$DATA/approve_plan_walk.json" 'a' tfplan
golden "CASE 11: approve-all via 'a' matches tests/data/approve_all_by_a.expected" \
       "$WORK/out" approve_all_by_a.expected

# CASE 12 — NOTHING approved. This refuses on stderr with rc 1 BEFORE the
# --partial branch can be reached, because an empty target list is not "apply
# nothing" to terraform. It is the opposite terminal verdict from CASE 10 and
# was equally unpinned. DATED, AND THE SCOPE MATTERS: at the time this case
# was written `grep -rn "no items were approved" tests/` returned nothing at
# all. It now returns a number this comment deliberately does not state --
# measured at 10 when R44-F2 caught the literal `5` here, which had been DATED
# as a past-tense observation and then contradicted by its own present-tense
# verb. Re-derive it rather than read it. The reason it is non-zero at all is
# that this item's own goldens pin the string --
# tests/data/approve_none.expected and tests/data/approve_blankrow.expected
# among them. Round 10 flagged the unlabelled present tense; the pre-item
# state is what the sentence is about.
run_pty "$DATA/approve_plan_walk.json" 'n,n,n,n' tfplan
golden "CASE 12: nothing approved matches tests/data/approve_none.expected" \
       "$WORK/out" approve_none.expected

# ---------------------------------------------------------------------------
# CASES 13-14 — THE U8 REFUSAL ON THE PATH `a` OPENS, which every suite in the
# repo left unpinned. Found by the O-08 adversarial reviewer (round 2, finding
# 1, high) and MEASURED both ways before being written down.
#
# THE GAP WAS ONE OF A FAMILY, AND THE FAMILY IS NOW RETIRED BY MEASUREMENT
# RATHER THAN BY PROSE -- because prose enumerated it twice and was wrong both
# times. Round 2 found the APPROVE_ALL continuation untested and this comment
# then said "the first two are covered; the third was not". ONLY ONE OF THE
# FIRST TWO WAS. Round 3 neutered the `a` arm's own append and every suite in
# the repo stayed green. Rather than correct the sentence a third time, every
# line that writes $APPROVED or $APPROVED_DESTRUCTIVE was mutated one at a
# time against seven suites. The verdicts, DERIVED (scores are of the suites
# that moved; the others stayed at their control).
# DATED FIGURES, KEPT AS THE HISTORY -- measured when this suite ran 29 and
# then 32 assertions, and NOT re-derived since (round-7 F6). It runs more than
# that now, so not one of the o08 totals below reproduces today; they are left
# as written because this block records a measurement that was taken, and
# editing a number inside a preserved record falsifies the record rather than
# correcting it. THE CAUGHT/SURVIVED VERDICTS ARE WHAT THIS TABLE IS FOR and
# they are unaffected -- only the magnitudes are stale. The same labelling is
# applied below for the same reason.
#
#   522  a-tail,       APPROVED              CAUGHT  o08 11/18
#   523  a-tail,       APPROVED_DESTRUCTIVE  CAUGHT  o08 13/16   <- CASE 13
#   543  y arm,        APPROVED              CAUGHT  o08 11/18, o05 29/15,
#                                                    o06 57/1, m07 184/3
#   544  y arm,        APPROVED_DESTRUCTIVE  CAUGHT  o05 40/4
#   547  a arm (own),  APPROVED              CAUGHT  o08 11/18
#   548  a arm (own),  APPROVED_DESTRUCTIVE  SURVIVED EVERYTHING <- CASE 15
#
# Six feeds, one survivor, and the survivor is the destroy-capable one. Two
# of the six could not be mutated by the sweep's first pass at all -- their
# replacement text contains a `|`, which was also the sed delimiter -- and
# the sweep PRINTED that rather than scoring them, which is the only reason
# 543 and 547 are not silently recorded as covered here. A sed that errors is
# not a verdict.
#
# RE-RUN AFTER CASES 15-16 LANDED, which is the half that makes the table a
# CLOSURE rather than a diagnosis: 548 now scores o08 15/17 where it scored
# 29/0, and the other five moved exactly as before with no suite regressing.
# All six feeds are now caught by something. The sweep script is kept in the
# scratchpad rather than committed on purpose -- it mutates line NUMBERS,
# which drift the moment approve.sh is edited, so a committed copy would rot
# into a tool that reports confidently about the wrong lines. Re-derive the
# line set with:
#   grep -nE 'APPROVED(_DESTRUCTIVE)?="\$\{APPROVED' scripts/approve.sh
#
# AND THEN THE DECISION PATH FROM THE TTY GATE ONWARD WAS SWEPT, which is the
# part that matters more than any single case above. THE HEADING SAID "THE
# WHOLE DECISION PATH" until round 7 read it against the bound stated below:
# the sweep begins at the tty gate, so roughly twenty-five earlier decisions
# -- option parsing, the TARGETS_FILE pre-existence check, the humanInteraction
# resolution, IaC selection, the jq ladder, the ROWS_AND_COUNT case and the
# `column` fallback -- are outside it. That bound was already stated two
# paragraphs down, which is exactly what made the universal in the HEADING
# worth fixing: a reader who stops at the heading gets a guarantee the file
# then quietly narrows. Four adversarial rounds produced four HIGHs
# of one shape -- a family enumerated in a comment with one member tested --
# so the round-4 reviewer's prescription was to stop fixing instances and
# retire the GENERATOR: a bounded mechanical sweep of approve.sh's decision
# path, 29 mutants against five suites (o04, o05, o06, o08, m07).
#
#   RESULT: 29 mutants, 28 CAUGHT, 1 SURVIVED, 0 non-verdicts.
#
# THE SCOPE IS AN ENUMERATED LIST, NOT A UNIVERSAL, AND THAT CORRECTION IS THE
# ROUND-5 REVIEWER'S. This paragraph said "over approve.sh's ENTIRE decision
# path ... every `case` arm and every assignment and guard", and "all EIGHT
# terminal guards". Both were false. The sweep was hand-enumerated, it missed
# three decisions, and "eight" counted neither guards nor mutants -- the `if`s
# past the walk number SEVEN, derivable rather than typed:
#   grep -nE '^if \[|^if ! ' scripts/approve.sh | awk -F: '$1>555'
# A sound measurement described with a universal it does not support is still
# a false claim, and this file has now been caught doing that twice.
#
# WHAT THE SWEEP DID COVER: all four classifier alternatives plus both its
# outcomes; all five answer arms (y/n/a/q/garbage) and a y-arm widened to
# match anything; IDX, APPROVE_ALL in both directions, the `continue`,
# APPROVED_COUNT's seed; the empty-approval refusal, the REJECTED test, the
# atomic-apply exit, the --partial guard, the ABORTED exit, the U8 destroy
# guard and its exit, and both targets-file checks.
#
# WHAT IT MISSED, named rather than quietly added -- all three found by the
# round-5 reviewer and re-measured here:
#   :528  the `[ "$_diff" != "-" ]` half of the changes guard. A REAL GAP,
#         uncovered by the whole repo, now closed by the `changes: -`
#         mutant in CASE 19 and the
#         compound fixture's fifth item. Had the sweep asked, it would have
#         reported TWO survivors.
#   :513  `[ -z "$_act$_addr" ] && continue`. SURVIVES, and IS an EQUIVALENT
#         MUTANT -- but THE REASON RECORDED HERE WAS WRONG, and the correction
#         is worth more than the original. This entry said "the renderer never
#         emits an empty action or address -- it substitutes `?` for
#         `$a == []` and the literal `(no address)` for a missing one". BOTH
#         substitutions are real and neither closes the hole: `?` covers only
#         `$a == []`, so actions `[""]` render EMPTY through `join("+")`, and
#         `//` catches a NULL address but not the empty STRING. Measured: a
#         plan carrying both makes jq emit a row of exactly "\t\t-".
#         The guard is dead for a different reason, measured rather than
#         argued: `IFS=$'\t' read` splits on TAB, and TAB is IFS WHITESPACE,
#         so a run of leading tabs COLLAPSES instead of yielding empty fields.
#         "\t\t-" reads as _act="-", and "A\t\t-" reads as _addr="-" with
#         CHANGED shifted a column left. Both leave `$_act$_addr` non-empty.
#         The only line that fires the guard is one that is entirely tabs, and
#         the renderer cannot emit one because an empty CHANGED is rendered
#         `-`. So it is dead GIVEN that placeholder -- a conditional, not a
#         universal, and CASE 22 plus the 18th mutant pin exactly that
#         condition. A zero-row plan exits before the walk.
#   :623  the `if ! printf ... > "$TARGETS_FILE"` write-failure condition.
#         CAUGHT once asked (o08 23/20, o05 37/7), so it was an omission from
#         the sweep's list, not a gap in the suite. Its `exit 1` is the same
#         unreachable category as the recorded survivor below.
#
# THE ONE SURVIVOR IS AN EQUIVALENT MUTANT AND IS RECORDED AS ONE, NOT AS
# "tested". `exit 1` -> `exit 0` inside the `[ ! -s "$TARGETS_FILE" ]` branch
# changes nothing because THE BRANCH CANNOT RUN. The guard chain proves it:
# reaching that line requires APPROVED_COUNT > 0, so $APPROVED holds at least
# one non-empty line, so `printf '%s'` writes at least one byte, so `! -s` is
# false. MEASURED as well as argued -- instrumenting both that branch and the
# write-failure branch above it and running o08 and o05 records ZERO entries
# to either. The neighbouring mutant that INVERTS the same test (`! -s` ->
# `-s`) is CAUGHT, which is the cross-check: inverting an always-false
# condition makes it always-true and the refusal fires.
#
# CLAUDE.md R-30 is explicit that a surviving mutation has three answers --
# real gap, equivalent mutant, harness masking -- and that recording the wrong
# one is itself the defect. This is answer two, and it is written down rather
# than quietly counted as coverage.
# THE REASON RECORDED HERE WAS FALSE FOR THREE ROUNDS AND ROUND 13 MEASURED
# IT. It said this was "defence in depth against a FUTURE approve.sh that
# writes blank lines" and that making it reachable "would mean surgery on
# scripts/approve.sh". Both were wrong: the SHIPPED script writes a blank line
# into tfplan.targets today, no surgery required. Reproduced against an
# unmodified scripts/approve.sh with a plan of the committed
# tests/data/approve_plan_blankrow.json shape (a blank row) plus two real
# rows, answered `y y n` under --partial: `cat -A tfplan.targets` prints an
# empty first line, then `module.real.one$`. The mechanism is the renderer's
# `-` placeholder plus `IFS=$'\t' read` collapsing consecutive tabs, which
# shifts the columns so `_addr` is empty while `_act` is `-`, and the feeds
# then append ""+NL.
# THE VERDICT IS UNCHANGED AND THE GROUND UNDER IT IS DIFFERENT, which is the
# whole point of R-30 asking WHY rather than only WHETHER: `[ ! -s ]` really
# is unreachable, but because APPROVED_COUNT (approve.sh:558) filters blanks
# and is non-zero on every path that writes the file, so at least one NON-EMPTY
# line is always present -- not because blank lines are never written. The
# practical consequence of the correction lands in the other file: up.sh's
# `[ -n "$_t" ]` filter is LOAD-BEARING TODAY, not future-proofing.
#
# AND THEN THE HAND-ENUMERATED SWEEP WAS ITSELF RETIRED, which is the round-5
# reviewer's forward prescription. Everything above is a bounded list a human
# wrote, and a human wrote it wrong twice -- three decisions missed, one of
# them a real gap. So the final pass derives its own targets mechanically and
# the generator ASSERTS ITS OWN COVERAGE, failing rather than scoring a
# silently-skipped decision. That assertion earned itself twice: the first
# version dropped three one-line `while ... done <<<` loops without a word,
# and V2's first run named ten already-covered `if` conditions as unmutated
# because the skip rule had been written in the generator and not in the
# assertion.
#
# THE FIRST VERSION OF THIS PARAGRAPH CLAIMED "every `[`, `case` and `if`
# between the tty gate and the final `exit 0`" AND IT WAS FALSE -- round-6 F2,
# and the tool was wrong in the same shape as the sentence. Its coverage
# assertion was keyed on LINE NUMBER, so a line holding two decisions scored
# covered once; its test regex was NON-GREEDY, so the SECOND `&&`-joined test
# on a line was invisible -- and approve.sh:528's second test is exactly
# R5-F1's real gap, so THE SWEEP BUILT TO RETIRE HAND-ENUMERATION WOULD NOT
# HAVE FOUND IT EITHER; the inner `[ -n "$_l" ]` of the three one-line `while`
# loops got no mutant; and its range began at the ECHO INSIDE the tty gate,
# leaving `if [ ! -t 0 ]` outside the range the sentence named. V2 is keyed on
# the CONSTRUCT, starts at the gate's own `if`, and mutates every bracket test
# on a line.
#
#   V2 RESULT: 52 mutants over 35 decisions (35/35 mutated), 49 CAUGHT,
#   3 SURVIVED, 0 NON-VERDICT. V1 was 46 over 30.
#
# ALL FIVE DECISIONS V1 MISSED ARE CAUGHT, so nothing was ever uncovered and
# the defect was the claim and the tool, not the suite: `if:456` both
# directions, `test#1:528` (by this suite), `test#0:558`, `test#0:612` and
# `test#0:637`. THE SURVIVOR SET IS UNCHANGED between V1 and V2 -- the same
# three, already adjudicated below -- which is the cross-check that widening
# the sweep found no new question rather than quietly answering an old one.
#
# ALL THREE SURVIVORS ARE EQUIVALENT MUTANTS, adjudicated in writing before
# anything was written into the record, as R-30 requires, and INDEPENDENTLY
# REPRODUCED by the round-6 reviewer:
#   :513  forced FALSE -- dead guard; see the measured reason above and
#         CASE 22. NOT recorded as tested.
#   :557  `if [ -n "$APPROVED" ]` forced TRUE -- the counting loop it guards
#         is `[ -n "$_l" ] && APPROVED_COUNT=...`, so an empty $APPROVED
#         yields a single empty line that the INNER test rejects. Measured:
#         the count is 0 with the guard forced either way. The outer `if` is
#         redundant over the inner one; no input can distinguish them.
#   :628  `[ ! -s "$TARGETS_FILE" ]` forced FALSE -- unreachable by
#         construction, as the paragraph above already argues and measures.
# The INVERSE of each of the last two is CAUGHT (:557 forced FALSE, :628
# forced TRUE), which is the cross-check that the sites are reached at all
# rather than sitting behind some earlier exit.
#
# A FOURTH SURVIVOR WAS ADDED BY ROUND 17's SWEEP, and is adjudicated here
# for the same reason the three above are: R-30 says a surviving mutation is
# a QUESTION with three answers, and leaving one unanswered is the defect,
# not the survival.
#   :382  the `|| [ -z "$ROWS" ]` half of `if [ "$ROW_COUNT" -eq 0 ] || [ -z
#         "$ROWS" ]`. Dropping it leaves this suite at 76/0,
#         tests/test_o04_approve.sh at 80/0 and tests/test_o05_prompts.sh at
#         44/0 -- MEASURED, both directions, in round 17. EQUIVALENT MUTANT,
#         and the argument is in the code directly above it: jq emits
#         `"\(length)", .[]`, so the `case` at scripts/approve.sh:371-374
#         leaves $ROWS empty on exactly one branch -- the no-newline one --
#         and the only document with no newline is the one whose length is 0.
#         A non-zero length emits that many rows, each a non-empty
#         tab-joined string, so no input can make $ROWS empty while
#         $ROW_COUNT is non-zero. The half is redundant over the first, and
#         kept as defence against a future jq filter that stops emitting the
#         count and the rows together. NOT recorded as tested.
#         The INVERSE is CAUGHT and loudly: forcing the condition TRUE takes
#         this suite to 26/50, o04 to 69/11 and o05 to 23/21, which is the
#         cross-check that the site is reached. Round 20 reached the same
#         site from the other direction (`-eq 0` -> `-lt 0`, which can never
#         be true of a non-negative count) and it survives for the identical
#         reason; the same adjudication covers it.
#
# AND THREE MORE FROM ROUND 20'S SWEEP, written down here because R-30 says a
# survivor is a QUESTION and leaving one unanswered is the defect, not the
# survival. None is a coverage gap; all three are recorded as NOT tested.
#   :625  the `rm -f "$TARGETS_FILE"` cleanup on a WRITE FAILURE, replaced by
#         `:`. ROUND 20 WROTE: "UNREACHABLE in this harness and arguably
#         anywhere: `printf >` fails only when the file cannot be written at
#         all, in which case there is nothing to clean up." **FALSIFIED AT
#         ROUND 47, AND KEPT VERBATIM BECAUSE THE ERROR IS INSTRUCTIVE** (CASE
#         89). "In this harness" was true and became an argument about the
#         world: a mode-555 SUBDIRECTORY under a writable cwd makes the write
#         fail while a bystander can still exist, and that cwd took minutes to
#         build. And "nothing to clean up" reasons about the QUOTED command
#         while the mutant is the UNQUOTED one -- which does not remove
#         nothing, it removes `plan.tfplan.targets` out of the cwd. The
#         replacement-by-`:` mutation round 20 ran is a different mutation
#         from the unquoting CASE 89 asserts; that one may well be equivalent,
#         and this entry no longer claims the SITE is untestable.
#   :631  the same cleanup on the EMPTY-FILE path. DEAD CODE, and this is the
#         one of the three that survived round 47's probe: scripts/approve.sh
#         :562 exits when APPROVED_COUNT is 0, so `[ ! -s "$TARGETS_FILE" ]`
#         at :628 is never true on any reachable input and the body below it
#         never runs. :628 ITSELF IS ASSERTED (CASE 86) because the GUARD is
#         reachable even though its body is not -- unquoting it makes bash
#         return 2 and the guard stops guarding, which stderr sees. That
#         distinction is why this entry is "dead body", not "untestable site".
#   :619  the `rm -f "$TARGETS_FILE"` on the --partial-over-a-destroy
#         refusal, deleted. ROUND 22 CALLED IT AN EQUIVALENT MUTANT --
#         "scripts/approve.sh:115 has already removed that file and nothing
#         writes it before :623, so on every reachable path it has nothing to
#         remove" -- and that argument is CORRECT for the DELETION it swept
#         and WRONG as a verdict on the site (R47-F2, CASE 88). `n,n,y,n` over
#         approve_plan_walk.json with `--partial` enters that block (a NOTICE
#         since R-58, a refusal when this was written),
#         so the line executes; and an UNQUOTED `rm` with nothing to remove
#         removes something ELSE. The deletion mutant stays adjudicated
#         equivalent. The site is now asserted by CASE 88 on the unquote axis,
#         which is a different axis and always was.
#   :628  `[ ! -s ]` -> `[ ! -e ]` on that same guard. EQUIVALENT GIVEN THE
#         SAME ARGUMENT -- the file was just written and is non-empty, so
#         `-s` and `-e` agree on every reachable input. If APPROVED_COUNT's
#         filter were ever weakened the two would diverge, which is exactly
#         why the guard is kept rather than deleted.
#
# The sweep script is in the scratchpad, NOT committed, for the reason the
# feed sweep gives above: it addresses lines by NUMBER.
# Neutering it alone (`523s/^.*$/    true/` on a copy) left this suite at
# 26/0 (A DATED FIGURE, kept as the history: measured when this suite ran 26
# assertions, and the suite has grown since -- the CAUGHT verdict is what
# this sentence is for, not the magnitude), tests/test_o04_approve.sh at 80/0 and tests/test_o05_prompts.sh at
# 44/0 -- a clean sweep of the repo -- while the mutated script answered `n,a`
# over a plan whose auto-approved tail holds a `delete` with rc 0 and a
# tfplan.targets naming that delete. up.sh applies that file with -target FROM
# CONFIGURATION, so the destroy would have run gated by nothing but
# terraform's generic "Enter a value:" -- the reflex keystroke U8's address
# re-type exists to defeat. This is the one gap found in this item that can
# destroy infrastructure.
#
# WHY O-05 DID NOT CATCH IT, since it tests this very refusal. Its CASES 19-22
# answer `y`/`n` only: `grep -n "run_walk 'a" tests/test_o05_prompts.sh`
# finds `a` at two lines, neither under --partial and neither over a plan that
# destroys. THE RECIPE WAS `run_walk '[^']*a` AND RETURNED THREE, NOT TWO
# (round-7 F5): the character class also matches the `a` inside `'maybe\ny\n'`
# at CASE 7 in tests/test_o05_prompts.sh, which is a BAD-ANSWER case, not an
# `a` answer. THAT CITATION READ `CASE 21` FOR ONE ROUND and CASE 21 in
# tests/test_o05_prompts.sh is "SKIPPING the destroy is fine", which answers
# `y\nn\ny\n` -- a citation that RESOLVES but points at a SIBLING, which is
# the one class check_refs.py cannot catch, re-committed inside round 7's own
# correction and found by round 8. The figure was right and the recipe was not -- a derivation that
# cannot reproduce its own number, printed in a file whose header says
# "re-derive, do not trust". So the GUARD was tested and one of its three FEEDS was not, which
# is the per-axis fixture-distinctness rule in CLAUDE.md R-30 restated: a
# value must be distinct on the axis under test from every fixture reaching
# the same code path, and "the refusal fires" is a different axis from "this
# branch is what makes it fire".
#
# NO NEW FIXTURE WAS NEEDED and that is deliberate: tests/data/approve_plan_walk.json
# already holds a `delete` at item 3, so answering `n,a` skips item 1 (which
# is what forces the --partial path at all -- with nothing skipped, --partial
# degrades to the atomic saved-plan apply where U8 in up.sh DOES gate the
# destroy) and auto-approves the delete through the untested branch.

# CASE 13 — the refusal transcript, byte for byte. Note what item 2 renders:
# NOTHING. The item `a` is typed at is approved by the `a` branch, which
# breaks out of the prompt loop rather than reaching the `approved by 'a'`
# annotation, so only items 3 and 4 carry it. That asymmetry is invisible to
# a substring oracle and is exactly the kind of thing a golden is for.
run_pty "$DATA/approve_plan_walk.json" 'n,a' --partial tfplan
golden "CASE 13: the U8 notice after 'a' matches tests/data/approve_partial_destroy.expected" \
       "$WORK/out" approve_partial_destroy.expected

# CASE 14 — AND THE TARGETS FILE HOLDS EXACTLY WHAT WAS APPROVED. This is the
# load-bearing half: up.sh applies what is in that file, not what was printed,
# so the file and the summary disagreeing is the worst of both.
# INVERTED AT R-58, AND AMENDED RATHER THAN DELETED. Until then --partial
# REFUSED a targeted set containing a destroy, and this case asserted that no
# targets file survived that refusal. The refusal is gone on the operator's
# ruling, so the absence it asserted would now be a BUG -- the run is supposed
# to proceed. Deleting the case would have left the far more dangerous
# direction uncovered: a notice that prints correctly while writing the wrong
# addresses, or none. So it now asserts the CONTENT, which is the thing up.sh
# acts on, and is strictly stronger than the absence ever was.
# ORDER-COUPLED TO CASE 13 ON PURPOSE, and said so for the same reason CASE 5
# says it: this reads the artefact CASE 13's run did or did not leave. Because
# approve.sh clears the file at the start of every run, this case would still
# PASS if CASE 13 were moved or deleted -- it would simply be asserting
# nothing. The coupling is to CASE 13 having run immediately above.
_t14="$(tr '\n' ' ' < "$WORK/cwd/tfplan.targets" 2>/dev/null)"
if [ "$_t14" = "module.aks.azurerm_kubernetes_cluster.this module.bastion.azurerm_bastion_host.this module.access.azurerm_role_assignment.admin " ]; then
  ok "CASE 14: and tfplan.targets holds exactly the three approved addresses"
else
  bad "CASE 14: tfplan.targets does not hold the approved set (got: $_t14)"
fi

# ---------------------------------------------------------------------------
# CASES 15-16 — THE SAME REFUSAL REACHED THROUGH THE `a` ARM'S OWN ITEM, which
# CASES 13-14 do NOT cover and which nothing in the repo did. Found by the
# O-08 adversarial reviewer (round 3, finding 1, high) and it is the SAME
# DEFECT SHAPE as round 2's, one member further along the same family: a
# family enumerated in a comment, with one member tested and the rest
# described as covered.
#
# WHY CASES 13-14 CANNOT STAND IN FOR THIS. There they answer `n,a`, so `a` is
# typed at item 2 (an `update`) and the `delete` at item 3 is swept up by the
# APPROVE_ALL CONTINUATION -- approve.sh:523. Here they answer `n,n,a`, so `a`
# is typed AT the delete itself and the append happens in the `a` ARM --
# approve.sh:548. Same fixture, same refusal, different feed. That is the
# per-axis distinctness rule in CLAUDE.md R-30: the axis under test is WHICH
# BRANCH recorded the destroy, and on that axis these two cases differ while
# every other suite's fixtures do not.
#
# THE MUTANT FOR THIS ONE CANNOT USE INDENTATION. approve.sh:544 and :548 are
# BYTE-IDENTICAL, both eleven spaces deep, so the four-space trick that
# isolates 523 is useless here. CASE 19's `the destructive append in the 'a'
# arm ITSELF is DELETED` mutant addresses it by CONTEXT instead -- the line
# FOLLOWING the `a|A)` arm -- which is the only property that distinguishes
# them. NAMED BY LABEL, NEVER BY ORDINAL (R30-F5): this sentence said
# "fourteenth" and the fourteenth `mut` is `the all-approved count is
# hardcoded`, which is addressed by TEXT -- so the sentence asserted a
# property that was false of the mutant it pointed at. An ordinal is a
# derived number in prose, and every `mut` inserted above it silently
# falsifies it; a label moves with the thing it names.

# CASE 15 — the refusal transcript when `a` is typed at the destroying item.
run_pty "$DATA/approve_plan_walk.json" 'n,n,a' --partial tfplan
golden "CASE 15: the U8 notice with 'a' typed AT the delete matches tests/data/approve_partial_destroy_by_a.expected" \
       "$WORK/out" approve_partial_destroy_by_a.expected

# CASE 16 — and this path writes its own approved set too. ORDER-COUPLED TO
# CASE 15, for the reason CASE 14 states about CASE 13: it reads the artefact
# the run above left. Inverted at R-58 with CASE 14 and for the same reason:
# the destroy is no longer refused, so what matters is that the file names
# the two items that WERE approved and not the two that were not.
_t16="$(tr '\n' ' ' < "$WORK/cwd/tfplan.targets" 2>/dev/null)"
if [ "$_t16" = "module.bastion.azurerm_bastion_host.this module.access.azurerm_role_assignment.admin " ]; then
  ok "CASE 16: and tfplan.targets holds exactly the two approved addresses"
else
  bad "CASE 16: tfplan.targets does not hold that approved set (got: $_t16)"
fi

# ---------------------------------------------------------------------------
# CASES 17-18 — THE CLASSIFIER'S COMPOUND ARMS, which decide what "destructive"
# even MEANS and which no suite in the repo had ever reached. Found by the O-08
# adversarial reviewer (round 4, finding 1, high). This is the THIRD HIGH of
# this shape in three consecutive rounds, and it is one level UP from the other
# two: rounds 2 and 3 found untested members of the family that RECORDS a
# destroy, and this is an untested member of the family that RECOGNISES one.
#
#   scripts/approve.sh:518
#     delete|replace|*delete*|*replace*) _destructive=1 ;;
#
# Four alternatives. The two bare ones are exercised by o05's fixtures; the two
# GLOB ones WERE dead to the entire test tree, because at that time every
# destroy fixture in the repo labelled its destroy `delete` or `replace` BARE.
# THE PAST TENSE IS LOAD-BEARING AND WAS WRONG HERE UNTIL ROUND 10: the
# sentence read "labels", a live claim about the repo, and it is now false OF
# THIS REPO because this item added tests/data/approve_plan_compound.json,
# whose items 2 and 3 are `delete+create` and `delete` with `importing=true`
# -- exactly the glob-only shapes. That fixture is what killed the dead arms,
# so the sentence describing them as dead must speak about the past. MEASURED
# AT THE TIME: dropping
# `*replace*` leaves o04 80/0, o05 44/0, o06 58/0 and this suite 32/0 -- a
# clean sweep -- while an `import+replace` under --partial then exits 0 and
# writes a tfplan.targets naming it. Dropping `*delete*` does the same for
# `import+delete`. Both are destroys applied with -target FROM CONFIGURATION,
# gated by nothing but terraform's generic "Enter a value:".
#
# ONE FIXTURE, TWO CASES, ONE ARM EACH -- that is the whole design. Both
# compounds sit in tests/data/approve_plan_compound.json, and each case
# APPROVES ONE and SKIPS THE OTHER, so the refusal names exactly one address
# and a mutant that kills one arm cannot be caught by the other. Putting both
# in one walk would have made either arm sufficient, which is the "half-closed
# family described as closed" defect this file keeps paying for.
#
# WHICH LABELS REACH WHICH ARM, derived by running the renderer over a probe
# plan rather than reasoned from the jq: importing + ["delete","create"] ->
# `import+replace` (reaches *replace*), importing + ["delete"] ->
# `import+delete` (reaches *delete*). A plain ["create","delete"] renders as
# bare `replace` and reaches the bare arm, which is why the fixture uses the
# importing forms.

# CASE 17 — the *replace* arm: approve the import+replace, skip the
# import+delete, so only the former can trigger the refusal.
run_pty "$DATA/approve_plan_compound.json" 'y,y,n,n,n' --partial tfplan
golden "CASE 17: the U8 notice over an import+replace matches tests/data/approve_compound_replace.expected" \
       "$WORK/out" approve_compound_replace.expected

# CASE 18 — the *delete* arm: approve the import+delete, skip the
# import+replace. Same fixture, same refusal text, the OTHER glob alternative.
run_pty "$DATA/approve_plan_compound.json" 'y,n,y,n,n' --partial tfplan
golden "CASE 18: the U8 notice over an import+delete matches tests/data/approve_compound_delete.expected" \
       "$WORK/out" approve_compound_delete.expected

# ---------------------------------------------------------------------------
# CASE 41 — THE ABORTED SKIP COUNT (and CASE 42 below, the PARTIAL ratio):
# two operator-facing counts that every fixture in this repo happened to
# hold constant. Round 23 measured both hardcodes surviving
# 298 assertions across o04 80/0, o05 44/0, o06 58/0 and o08 116/0:
# `$((COUNT - APPROVED_COUNT))` at scripts/approve.sh:577 pinned to 1, and
# `$APPROVED_COUNT of $COUNT` at scripts/approve.sh:641 pinned to a literal.
# The cause is the per-axis rule yet again -- the only fixture reaching the
# ABORTED path skipped exactly ONE item, so 1 and the expression agree, and
# the only `--partial` fixture approved a ratio the literal could match.
# The sibling `approved all $APPROVED_COUNT item(s)` hardcode was claimed
# here to be CAUGHT -- "so the harness could always see this family". ROUND
# 24 MEASURED THAT AND IT WAS FALSE: re-aiming a mutant at
# `s/approved all \$APPROVED_COUNT item/approved all 4 item/` left
# approve_all.expected MATCHING. Same per-axis cause as the two below, one
# line after they were closed -- the only two goldens reaching
# scripts/approve.sh:572 (approve_all.expected:23 and
# approve_all_by_a.expected:20) BOTH carry 4, and `grep -n 'approved all'
# tests/*.sh` finds no other suite asserting the line at all. CASE 43 below
# closes it with a second count. Both of the two below close with one extra
# answer set and no new plan.
# THIS SAID "the three of them now vary all THREE operator-facing counts"
# and that was false (R25-F3): there is a FOURTH, `$((COUNT - IDX + 1))` in
# the nobody-left-to-ask refusal at scripts/approve.sh:538, which the bounds
# note near the top of this file already records as pinned by NOTHING
# (R22-F4) and as UNREACHABLE from this suite -- re-measured round 25:
# answering one item of the four-row walk ends in `pty_drive: TIMEOUT` rc 99,
# because the driver stops WRITING when its answers run out and never closes
# the pty, so approve.sh's `read` blocks to the 60 s timeout. Round 25's
# review proposed closing it with "a pty run with fewer answers than items";
# that is the thing measured not to work, and the proposal is recorded as
# REJECTED WITH ITS MEASUREMENT rather than silently dropped. Closing it
# needs a driver mode that CLOSES stdin, i.e. a change to
# tests/data/pty_drive.py, which is a different file's gap.
# AND A FIFTH AXIS IS HALF-CLOSED, stated rather than left to read as whole
# (R25-F6): on all three goldens reaching scripts/approve.sh:572,
# APPROVED_COUNT EQUALS COUNT, so CASE 43 catches a hardcoded literal but
# cannot distinguish `$APPROVED_COUNT` from `$COUNT` there. The only input
# that separates them is a plan with a blank address, and the paragraph
# below CASE 43 records why that fixture was declined.
run_pty "$DATA/approve_plan_walk.json" 'n,n,y,y' tfplan
golden "CASE 41: the ABORTED refusal counts the items actually skipped, matching tests/data/approve_aborted2.expected" \
       "$WORK/out" approve_aborted2.expected
# CASE 42 — THE PARTIAL RATIO, which needs a DIFFERENT approved/total than
# the existing --partial fixture so a literal cannot match both.
run_pty "$DATA/approve_plan_walk.json" 'y,n,n,y' --partial tfplan
golden "CASE 42: the PARTIAL line counts approved-of-total, matching tests/data/approve_partial_2of4.expected" \
       "$WORK/out" approve_partial_2of4.expected

# CASE 43 — THE ALL-APPROVED COUNT, the third member of that family and the
# one round 24 found open. It needs a plan with a DIFFERENT row count from
# the 4-row walk, or a hardcoded 4 matches both goldens. The 2-row
# nested_unknown plan is reused rather than adding a fixture.
# WHY NOT blankrow_partial: its 3 rows produce `approved all 2 item(s)`,
# because APPROVED_COUNT counts NON-EMPTY lines (scripts/approve.sh:558) and
# that fixture's blank address contributes an empty one. Correct, but a
# golden pinning 2-for-3 would read as a defect; a clean plan pins the axis
# without arguing about the blank row.
run_pty "$DATA/approve_plan_nested_unknown.json" 'y,y' tfplan
golden "CASE 43: the all-approved line counts the items approved, matching tests/data/approve_all_2of2.expected" \
       "$WORK/out" approve_all_2of2.expected

# CASE 44 — THE PLAN-SHAPE VALIDATOR'S REFUSAL (scripts/approve.sh:204-215).
# `grep -l "not a plan document" tests/data/*.expected` returned nothing and
# tests/test_o04_approve.sh covers it by substring only: three operator-
# facing lines telling someone what their plan is missing, pinned by nothing.
# ROUND 24 CALLED IT "THE ONLY REFUSAL PATH IN approve.sh WITH NO GOLDEN
# ANYWHERE IN THE REPO" AND THAT WAS FALSE (R25-F3). Applying the same
# two-part test -- no golden names it, and no suite asserts more than a
# substring -- finds FIVE: :204 (this case), :171 (no IaC binary at all,
# closed by CASE 45 below), :377 (the row count is not a number), :624
# (could not write the targets file) and :629 ($TARGETS_FILE is empty after
# writing it). An enumerative claim made by running a grep for ONE message
# and finding nothing is not an enumeration; it is one data point wearing
# the word "only".
# THIS SAID *FOUR* FOR THE LENGTH OF ONE ROUND, WHICH IS R25-F3 RECURRING
# INSIDE THE SENTENCE THAT CORRECTS R25-F3 (R26-F5).
# AND THEN IT MISCOUNTED AGAIN, FOR THREE ROUNDS (R28-F3). It read "Two of
# the five are UNGOLDENABLE" and then named :537 and :629 -- but :537 IS NOT
# ONE OF THE FIVE. So the sentence accounted for :377 and :624 by arithmetic
# while naming neither, and both sat with no golden, no mutant and not even
# a substring oracle anywhere in the repo until round 28. A count that
# disposes of items it does not name is not an enumeration either; it is the
# same defect wearing a number instead of the word "only".
# THE FIVE, EACH DISPOSED OF BY NAME AND NOTHING LEFT OVER:
#   :204  goldened by CASE 44 (the plan-shape refusal).
#   :171  goldened by CASE 45 (no IaC binary at all).
#   :377  goldened by CASE 53 (round 28), via a `jq` stub that renders a
#         non-numeric row count -- no real plan can produce one. ITS
#         INTERPOLATION was a SEPARATE axis and stayed open one more round:
#         CASE 53 pins the sentence, CASE 55 (round 30) pins `[$ROW_COUNT]`.
#   :624  goldened by CASE 52 (round 28), via a READ-ONLY working directory.
#         Same split: CASE 52 pins the sentence, CASE 56 (round 30) pins
#         `$TARGETS_FILE`, via a second read-only directory whose plan is not
#         called `tfplan`.
#   :629  UNGOLDENABLE: it is inside the `[ ! -s "$TARGETS_FILE" ]` guard at
#         :628, which the mutation-adjudication block earlier in this file
#         measures as UNREACHABLE BY CONSTRUCTION -- APPROVED_COUNT == 0
#         exits before it, so a reached :623 always writes a non-empty file.
#         An unreachable branch cannot be goldened by anyone, which is a
#         different claim from "nobody has goldened it yet" and is the
#         distinction this enumeration kept losing.
# AND :537 IS A SIXTH, OUTSIDE THE FIVE, listed here because it is what the
# miscounted sentence was reaching for. It was called ungoldenable for a
# reason of its own -- it needs stdin to CLOSE mid-walk, and this suite's
# driver stopped WRITING when its answers ran out without ever closing the
# pty, so approve.sh blocked to `pty_drive: TIMEOUT` rc 99 (measured round
# 25). THAT IS NO LONGER TRUE: round 30 gave the driver `--eof-when-spent`
# and CASES 58/59 golden the refusal at two different unanswered counts. The
# entry stays, re-labelled rather than deleted, because "ungoldenable" was
# said of a limit this item could lift itself.
# It is also where `quote_balanced` now fails closed (see the bounds note
# near the top), so a mut() aimed at :204-:211 is refused by the oracle --
# which is the reason to golden the OUTPUT instead of mutating the guard.
run_plain_pj '{"a":1}' approve_ci.yaml tfplan
golden "CASE 44: the plan-shape refusal matches tests/data/approve_badshape.expected" \
       "$WORK/err" approve_badshape.expected

# CASE 45 — NO IaC BINARY AT ALL (scripts/approve.sh:171). The sibling of
# CASES 37/38: those withhold `jq` and make `tofu` fail, so the binary CHOICE
# is pinned; neither reaches the case where there is nothing to choose.
run_path "$WORK/noiac" '{}' approve_ci.yaml tfplan
golden "CASE 45: the no-IaC-binary refusal matches tests/data/approve_noiac.expected" \
       "$WORK/err" approve_noiac.expected

# CASE 46 — THE RENDERER'S EXIT STATUS, which is INTERPOLATED into the
# refusal and which exactly one fixture reached (R25-F5). CASE 25 pins the
# refusal's text with ROWS_RC=5; this pins that the number is the STATUS
# rather than the literal 5.
run_path "$WORK/jq9" "$(cat "$DATA/approve_plan_golden.json")" approve_ci.yaml tfplan
golden "CASE 46: the renderer's exit status is reported, not a literal, matching tests/data/approve_badrender9.expected" \
       "$WORK/err" approve_badrender9.expected

# CASE 47 — THE `$COUNT` IN THE approved-by-'a' ANNOTATION
# (scripts/approve.sh:524). Every golden reaching it carried `/4`
# (`grep -h "approved by 'a'" tests/data/*.expected` -- DATED to BEFORE CASE
#  47, when it returned 8 lines all ending `/4`; it now returns 11, and
#  tests/data/approve_a_2of2.expected ends `[2/2]`, which is the whole point of
#  the fixture CASE 47 added. R44-F4: this parenthesis carried no dating label
#  at all, so it read as live),
# so hardcoding the total survived o04 80/0, o05 44/0, o06 58/0 and
# m07 187/0. Its non-`a` sibling at :527 was ALREADY covered -- goldens
# show [1/1] [1/2] [1/4] [1/5] [3/5] [5/5] -- which is how the gap was
# isolated rather than guessed. R26-F3. Reuses CASE 43's 2-row plan.
run_pty "$DATA/approve_plan_nested_unknown.json" 'a' tfplan
golden "CASE 47: the approved-by-'a' annotation counts the real total, matching tests/data/approve_a_2of2.expected" \
       "$WORK/out" approve_a_2of2.expected

# CASE 48 — THE `$TARGETS_FILE` IN THE STALE-TARGETS REFUSAL
# (scripts/approve.sh:117). Both fixtures reaching it named the plan
# `tfplan`, so the message was indistinguishable from the literal
# `tfplan.targets`. Same class as R19-F2 (which closed :114) and R22-F3
# (which closed :181 and :194); :117 was never swept. R26-F4.
replay_stale_named
golden "CASE 48: the stale-targets refusal names the REAL targets file, matching tests/data/approve_stale_named.expected" \
       "$ART" approve_stale_named.expected

# CASE 49 — THE `INPUT` DEFAULT (scripts/approve.sh:137). Every other case
# sets `INPUT=` explicitly, so the default was dead to this suite: pointing
# it at a different file left the whole suite green. It is not cosmetic --
# for a direct `scripts/approve.sh` invocation it decides WHICH FILE answers
# `execution.humanInteraction`, i.e. whether the U6 gate runs at all. The U7
# message is the one rendering that names `$INPUT`, which is why this case
# drives the false branch. R27-F5.
run_defaults false "$(cat "$DATA/approve_plan_empty.json")" keep
golden "CASE 49: the INPUT default is inputs/input.example.yaml, matching tests/data/approve_default_input.expected" \
       "$WORK/out" approve_default_input.expected

# CASE 50 — THE `PLAN_FILE` THIRD TIER (scripts/approve.sh:101). Every
# replay passes the plan POSITIONALLY, so `${PLAN_ARG:-${PLAN_OUT:-tfplan}}`
# never fell through to its literal. Distinct from the PLAN_OUT tier, which
# the header already records as an equivalent mutant. The missing-plan
# refusal is the rendering that names `$PLAN_FILE`. R27-F5.
run_defaults true '{}' drop
golden "CASE 50: the PLAN_FILE default falls through to tfplan, matching tests/data/approve_default_plan.expected" \
       "$WORK/err" approve_default_plan.expected

# CASE 51 — THE WRAPPER LIST CANNOT GO STALE SILENTLY (R27-Q3).
# `cmd_words` treats eight words as POSITION-OPENING because their argument
# is itself a command (door eighteen position A). That list is hand-written,
# and the review's fair criticism was that it is structurally fragile: if
# scripts/approve.sh ever starts using a wrapper that is NOT on it, the
# command-word layer silently goes blind at that site and nothing says so.
# "Any word followed by something that parses as a command" is undecidable
# here, so this is the cheap derived alternative: intersect approve.sh's
# OWN command-word vocabulary with a superset of known wrappers and require
# the intersection to be covered. Today that intersection is exactly
# `command` (5 sites: :151 :168 :169 :175 :431), which is on the list.
# `.` and `source` are deliberately NOT in the superset: their argument is a
# FILE, not a command, and `.` is itself an effective word, so substituting
# it for anything is caught by the asymmetric set test (door fifteen(a)).
C51_WRAPPERS="command eval exec env xargs nohup sudo timeout bash sh ksh zsh builtin setsid stdbuf nice ionice doas runuser su chroot flock watch"
# BOTH HALVES OF THIS WERE WRONG ON FIRST WRITE AND THE CASE PASSED ANYWAY,
# which is the defect this file exists to catch, committed into the guard
# meant to catch it. (1) `sed -n 's/.*cw == "\(...\)".*/\1/p'` is GREEDY, so
# on a line holding several `cw == "x"` tests it extracted only the LAST --
# the derived list read `elif env sudo time timeout` and never contained
# `command` at all. (2) `C51_USED` is newline-separated, so the glob
# `*" $_w "*` (which needs SPACES) matched nothing and the body never ran.
# Net effect: the case asserted NOTHING and printed PASS. It is now proven
# to FAIL by removing `command` from cmd_words' list -- do that before
# trusting it again.
# AND THE THIRD BUG WAS STILL HERE AFTER ROUND 27 FIXED THE FIRST TWO
# (R28-F7): this grepped the WHOLE FILE, so a `cw == "x"` written in a
# COMMENT counted as code. It did -- the comment above this block contains
# `cw == "x"` as prose, and the derived list carried a spurious `x`. Harmless
# today; the day a comment says `cw == "bash"`, this case certifies a wrapper
# that cmd_words does not honour, which is the exact inversion of its job.
# SCOPED TO THE FUNCTION BODY, which is also the "locate a block by what it
# SAYS, never by where it SITS" rule applied to this file's own tests.
# AND `[a-z][a-z]*`, NOT `[a-z]*`, WHICH IS A THIRD DEFECT IN THIS ONE
# DERIVATION (round 28, found by reading gate 29's own log). `*` allows the
# EMPTY match, and cmd_words contains `if (cw == "") continue;` -- an
# empty-word skip, not a keyword -- so the derived set carried a phantom
# entry and the case PRINTED `(17 derived)` where the truth is 16. No
# wrapper was mis-certified, because the lookup is `grep -qx` on a real
# name; what was wrong is a DERIVED NUMBER printed by the very case written
# to stop derived numbers going wrong.
c51_opening () { # every word cmd_words actually honours, derived from the code
  sed -n '/^cmd_words ()/,/^}/p' "$SELF" \
    | grep -o 'cw == "[a-z][a-z]*"' | sed 's/.*"\([a-z]*\)"/\1/' | LC_ALL=C sort -u
}
C51_USED=" $(while IFS= read -r _l; do cmd_words "$_l"; done < "$APPROVE" \
             | LC_ALL=C sort -u | tr '\n' ' ') "
C51_MISSING=""
C51_SEEN=0
for _w in $C51_WRAPPERS; do
  case "$C51_USED" in
    *" $_w "*) C51_SEEN=$((C51_SEEN+1))
               c51_opening | grep -x "$_w" >/dev/null || C51_MISSING="$C51_MISSING $_w" ;;
  esac
done
C51_OPEN_N="$(c51_opening | wc -l)"
# THE VACUITY DIRECTION, WHICH IS THE ONE THIS CASE WAS WRITTEN TO CLOSE AND
# DID NOT (R28-F6). The verdict below is `[ -z "$C51_MISSING" ]`, and MISSING
# is empty both when every wrapper checks out AND when NOTHING WAS CHECKED --
# `C51_USED=" "` or a c51_opening that returns nothing both print PASS,
# indistinguishable from the real thing. Round 27 proved only the other
# direction (removing `command` from cmd_words' list makes it red), which is
# precisely the half that was never in doubt. Both derivations must be
# NON-EMPTY before their agreement means anything.
if [ "$C51_SEEN" -eq 0 ] || [ "$C51_OPEN_N" -eq 0 ]; then
  bad "CASE 51: the derivation produced nothing (wrappers approve.sh uses=$C51_SEEN, position-opening words derived=$C51_OPEN_N) — this case would otherwise print PASS while asserting about nothing at all"
elif [ -z "$C51_MISSING" ]; then
  ok "CASE 51: every wrapper approve.sh uses ($C51_SEEN) is POSITION-OPENING in cmd_words ($C51_OPEN_N derived)"
else
  bad "CASE 51: approve.sh uses wrapper(s)$C51_MISSING that cmd_words does not treat as position-opening — the command-word layer is blind at those sites; add them to the keyword list in cmd_words"
fi

# CASE 52 — "COULD NOT WRITE THE TARGETS FILE" (scripts/approve.sh:631).
# One of the FIVE refusals round 25 enumerated as having no golden anywhere
# in the repo, and the only one of them that round 26's "two of the five are
# UNGOLDENABLE" sentence silently disposed of by naming a line that was not
# in the five at all (R28-F3). It is operator-facing and it is the last word
# an operator gets before up.sh would otherwise read a target list that does
# not match what they approved.
# IT IS UID-DEPENDENT, AND THAT IS WRITTEN DOWN RATHER THAN DISCOVERED: a
# read-only directory does not stop root, so under uid 0 the write SUCCEEDS
# and this case goes RED rather than quietly skipping. Red is the right
# failure -- a golden that silently stops testing is the defect this file
# exists to catch -- but the next person to see it on a root CI runner should
# find the reason here instead of deriving it. Measured as uid 1000.
replay_ro_targets
golden "CASE 52: the unwritable-targets refusal matches tests/data/approve_rotargets.expected" \
       "$WORK/out" approve_rotargets.expected

# CASE 53 — "THE ROW COUNT IS NOT A NUMBER" (scripts/approve.sh:377). The
# other one the same sentence dropped. It is the guard that separates "the
# plan was READ but not understood" from "there are no changes" -- the
# distinction CASE 46 exists to defend, on a different axis -- and until this
# round nothing in the repo named it, not even by substring.
run_path "$WORK/jqnan" "$(cat "$DATA/approve_plan_golden.json")" approve_ci.yaml tfplan
golden "CASE 53: the non-numeric row-count refusal matches tests/data/approve_nanrows.expected" \
       "$WORK/err" approve_nanrows.expected

# ---------------------------------------------------------------------------
# CASES 54-57 — FOUR INTERPOLATIONS THE PER-AXIS SWEEP MISSED (round 30),
# AND CASE 60 — A FIFTH, FOUND BY ROUND 31 ONE ROUND AFTER THIS BANNER SAID
# THE CLASS WAS CLOSED. THE ENUMERATION HAS NOW BEEN WRONG FIVE TIMES, so it
# is replaced here by the DERIVATION that finds the class, which is the only
# form of this claim worth writing down (R-30: derive, never estimate):
#
#   (a) SELECT the population -- every line that WRITES text and interpolates.
#       NOTE THE BARE `|`: in GNU ERE a BACKSLASHED pipe is a LITERAL pipe, so
#       the escaped form matches the characters `cho|pri` and this recipe
#       RETURNED 0 INSTEAD OF 31 for one round (R34-F4). The backslashes came
#       from MARKDOWN: check_refs.py requires a literal pipe in a tracked .md
#       table cell to be escaped, this recipe was carried into
#       tracker-status.md and escaped correctly THERE, and the escaped form
#       was copied BACK into this shell comment, where it is simply wrong.
#       A derivation that cannot reproduce its own figure is the defect R-30
#       names -- and this file already says exactly that about a different
#       broken recipe a few hundred lines up, so it has now happened TWICE in
#       one file with the lesson already written down. NOTHING CHECKS SHELL
#       RECIPES IN COMMENTS: check_refs.py reads citations and table arity,
#       not runnable text, so the only defence is to RUN what you print.
#         grep -nE '(echo|printf)' scripts/approve.sh \
#           | grep -vE '^[0-9]+:[[:space:]]*#' | grep '[$]'
#       then subtract the NINE THAT CARRY NO FIXED TEXT THIS RECIPE CAN SCORE
#       BY -- NOT, as this line used to say, "the nine that are not
#       operator-facing prose" (R33-F2). :72 (the `indent` helper), :432 and
#       :434 (the table header and rows) ALL render operator-facing output;
#       what they lack is a literal to grep a golden for, their format strings
#       being `%s\n` and a tab-separated header. The other six genuinely are
#       not output at all: :155 (a value renderer), :204 :260 :388 :412
#       (`printf ... | jq`, feeding a program) and :623 (which writes the
#       targets FILE). That leaves TWENTY-TWO.
#       WHY THE MISLABEL MATTERED: it is what let :434 sit in the excluded
#       nine without the explicit adjudication :629 gets. :629 scores 0 and is
#       UNREACHABLE; :434 scores 0 and is perfectly REACHABLE, and it was
#       covered by nothing at all until CASE 61. Calling an output line
#       "plumbing" is how a live gap gets filed as a non-question.
#   (b) SCORE each one:
#         grep -hF -- '<its fixed text>' tests/data/*.expected | sort -u | wc -l
#
# A score of 1 means every fixture reaching the line renders the SAME value, so
# the interpolation is indistinguishable from a literal and a hardcode survives.
# A score of >=2 means some fixture renders a DIFFERENT WHOLE LINE.
# THAT IS WEAKER THAN "the hardcode is caught", WHICH IS WHAT THIS SAID
# (R33-F4). For a line carrying MORE THAN ONE interpolation the whole line can
# differ on a DIFFERENT token while the one under test is identical
# everywhere, so a score of 2 is necessary evidence and not sufficient. Five
# of the twenty-two are multi-interpolation: :194 (three), :420 (two), :524
# (four), :527 (four), :634 (two). Round 33 mutated each of those tokens
# INDIVIDUALLY and every one was caught, so the coverage is real -- it is the
# SENTENCE that overreached, not the suite. Where a line has several tokens,
# the score selects it for per-token mutation; it does not excuse it.
# AND TWO SCORES ARE INFLATED BY A WHITESPACE-ONLY LITERAL: :527 and :612 have
# no fixed text beyond indentation, so grepping it counts lines those sites
# never emit. Their published scores are not per-site figures and must not be
# read as such.
# Measured across all TWENTY-TWO: every one scores >=2 except :629, which
# scores 0 and is separately adjudicated UNREACHABLE BY CONSTRUCTION in the
# enumeration further down.
#
# STEP (a) IS HERE BECAUSE ROUND 32 FOUND IT MISSING (R32-F1). This paragraph
# previously replaced the enumeration with a method for the SCORE but kept an
# un-derivable count -- "the 19 such lines" -- of the POPULATION, and 19 was
# wrong: the population is 22. A derivation whose label disagrees with what it
# counted is the defect this file spends its length policing, committed in the
# very sentence written to close this class.
# AND THE FIRST RE-DERIVATION OF IT RETURNED 20, NOT 22, which is the lesson
# worth more than the number: that attempt anchored the grep at the start of
# the line (after an optional `case` label) and so missed :528, :612 and :637,
# every one of them an `echo` GUARDED BY A TEST on the same line
# (`[ -n "$_diff" ] && ... && echo ...`). The anchor is where this class hides
# -- it hid :82 and :551 behind `^[[:space:]]*(echo|printf)` for four rounds,
# and it hid three more behind the recipe meant to find them. Step (a) above
# therefore carries NO position anchor at all.
# `grep -hF`, NOT `grep -h`: the fixed text of :527 is `  [`, which is an
# unterminated bracket expression as a regex and makes the recipe ERROR rather
# than score. Measured -- that is how this line was found too.
# Each is the same defect in a different place: a refusal or report line whose
# TEXT is goldened while the VALUE it interpolates is pinned by nothing,
# because every fixture reaching that line carries the SAME value. R-30's
# per-axis rule says a fixture must be distinct on the axis under test from
# every other fixture reaching the same path; these four had a population of
# one. All four were MEASURED to survive before these cases were written, and
# the measurement is recorded beside each so a later reader can re-run it.
# THE SWEEP THAT MISSED THEM WAS DECLARED COMPLETE, which is the part worth
# writing down: rounds 19, 22, 25, 26 and 27 closed this class at :114, :181,
# :194, :348, :524, :117, :137 and :101, and the record then read as though
# the class were closed. An enumeration is a claim; "and nothing left over"
# is the strongest claim in this file and it was wrong four times.

# CASE 54 — `$ANS` IN THE BAD-ANSWER MESSAGE (scripts/approve.sh:551).
# CASES 8 and 35b are the only fixtures reaching it and BOTH answer the
# literal `x`, so `"$ANS"` and `"x"` are indistinguishable from here.
# MEASURED: `s/\"$ANS\" is not an answer/\"x\" is not an answer/` left this
# suite at 166/0 -- a CLEAN SWEEP, not even a bookkeeping failure -- and o04
# 80/0, o05 44/0, o06 58/0, m07 187/0 with it. An operator who types `yes`
# would be told `"x" is not an answer`.
# A NEW CASE RATHER THAN A CHANGE TO 35b, deliberately: 35b's assertion is
# that an uppercase `Q` produces a transcript BYTE-IDENTICAL to CASE 8's, and
# that byte-identity is what proves `Q` and `q` take the same arm. Re-pointing
# 35b at a different answer would have closed this axis by destroying that
# one. tests/test_o05_prompts.sh:125 does type `maybe`, but asserts only the
# rc and the prompt count, so it never sees the message text.
run_pty "$DATA/approve_plan_walk.json" 'maybe,q' tfplan
golden "CASE 54: the bad answer is ECHOED BACK VERBATIM, matching tests/data/approve_quit_maybe.expected" \
       "$WORK/out" approve_quit_maybe.expected

# CASE 55 — `$ROW_COUNT` IN THE NOT-A-NUMBER REFUSAL (scripts/approve.sh:377).
# CASE 53 goldens the sentence; `jqnan` is the only fixture that reaches it
# and it always renders `notanumber`. MEASURED: `s/(\[$ROW_COUNT\])/([notanumber])/`
# left the suite 163/3 with approve_nanrows.expected STILL MATCHING -- the
# three failures were CASE 19 reporting a shipped mut's sed no longer matched
# and CASE 21's two census assertions reacting to that, i.e. the suite
# noticing its own bookkeeping had moved, not a golden catching anything.
run_path "$WORK/jqnan2" "$(cat "$DATA/approve_plan_golden.json")" approve_ci.yaml tfplan
golden "CASE 55: the refusal carries the ACTUAL non-numeric count, matching tests/data/approve_nanrows2.expected" \
       "$WORK/err" approve_nanrows2.expected

# CASE 56 — `$TARGETS_FILE` IN THE UNWRITABLE-TARGETS REFUSAL
# (scripts/approve.sh:631). CASE 52 is the only fixture and its plan is always
# `tfplan`, so the derived `tfplan.targets` is indistinguishable from a
# literal. MEASURED: rewording the interpolation to the literal left the suite
# 163/3 with approve_rotargets.expected STILL MATCHING. Closed the way CASE 48
# closed the identical gap at :117 one round earlier -- a second plan name.
# UID-DEPENDENT for the same reason CASE 52 is, and red rather than skipped.
replay_ro_targets2
golden "CASE 56: the unwritable-targets refusal names the ACTUAL targets file, matching tests/data/approve_rotargets2.expected" \
       "$WORK/out" approve_rotargets2.expected

# CASE 57 — `$COUNT` IN THE PARTIAL SUMMARY (scripts/approve.sh:641).
# Both --partial transcripts in this tree say `of 4`: CASE 12 is `2 of 4` and
# CASE 41 is `3 of 4`, so the NUMERATOR varies and the DENOMINATOR never does.
# CASE 42's banner claims it "needs a DIFFERENT approved/total than the
# existing --partial fixture so a literal cannot match both" -- it varies the
# numerator only, which is why the claim read as covering an axis it did not.
# MEASURED: `s/of $COUNT item(s) approved/of 4 item(s) approved/` left the
# suite 163/3 with no golden moved, and o05 44/0 beside it.
# approve_plan_nested_unknown.json carries TWO rows, so `y,n` gives `1 of 2`
# -- distinct from both shipped fixtures on BOTH halves of the ratio.
run_pty "$DATA/approve_plan_nested_unknown.json" 'y,n' --partial tfplan
golden "CASE 57: the PARTIAL summary carries the ACTUAL total, matching tests/data/approve_partial_1of2.expected" \
       "$WORK/out" approve_partial_1of2.expected

# CASE 58 — "THERE IS NOBODY LEFT TO ASK" AND THE ARITHMETIC INSIDE IT
# (scripts/approve.sh:537-538). Open since R22-F4, eight rounds, and named in
# this file's own CANNOT-GOLDEN list the whole time -- correctly as to the
# fact, wrongly as to the reason. The list said closing it "needs a driver
# mode that CLOSES stdin, i.e. a change to tests/data/pty_drive.py, which is a
# different file's gap". pty_drive.py is a NEW FILE THIS ITEM SHIPS, so there
# was no other file and no other owner; the sentence deferred a gap to itself
# (R30-F7). The driver gained --eof-when-spent and the gap closed in nine
# lines of Python.
# ROUND 25's REJECTED PROPOSAL IS VINDICATED IN SUBSTANCE AND ITS
# MEASUREMENT STANDS: "a pty run with fewer answers than items" really did
# produce `pty_drive: TIMEOUT` rc 99 against the driver as it then stood. The
# proposal was right about WHAT to test and wrong only about whether the
# instrument existed; recording the measurement rather than the verdict is
# what let a later round tell those two apart.
# THE ARITHMETIC IS THE POINT, not the sentence. `$((COUNT - IDX + 1))` is an
# operator-facing count and nothing in this repo measured it: changing it to
# `$((COUNT - IDX))` left o08, o04, o05 and o06 all green. The walk plan has
# FOUR rows and one answer, so the refusal must say 3 -- a value the off-by-one
# renders as 2 and a hardcode cannot borrow from any other fixture here.
run_pty_eof "$DATA/approve_plan_walk.json" 'y' tfplan
golden "CASE 58: stdin ending mid-walk is REFUSED with the right unanswered count, matching tests/data/approve_nobody.expected" \
       "$WORK/out" approve_nobody.expected

# CASE 59 — THE SAME REFUSAL AT A DIFFERENT COUNT, and it exists because the
# first attempt at CASE 58's pair of mutants produced a VACUOUS one. The
# "hardcoded" mutant replaced `$((COUNT - IDX + 1))` with the literal `3`,
# and 3 is exactly what CASE 58's fixture renders -- so it was an EQUIVALENT
# MUTANT against the only golden that could have caught it, and the suite
# reported `approve_nobody.expected still MATCHED a mutated renderer`. That
# is R-30's three-answer rule arriving on this file's own work: a surviving
# mutant is a QUESTION, and the answer here was neither a coverage gap nor
# harness masking but a mutant that changed nothing observable. A HARDCODE IS
# ONLY FALSIFIABLE AGAINST A FIXTURE THAT DISAGREES WITH THE HARDCODED VALUE,
# which is the per-axis distinctness rule stated for a literal instead of for
# a fixture. Two answers leave TWO items unanswered, so this golden says 2
# where CASE 58's says 3, and the literal cannot satisfy both.
run_pty_eof "$DATA/approve_plan_walk.json" 'y,y' tfplan
golden "CASE 59: the unanswered count TRACKS how far the walk got, matching tests/data/approve_nobody2.expected" \
       "$WORK/out" approve_nobody2.expected

# ---------------------------------------------------------------------------
# CASE 39 — THE PLAN'S NAME IN THE MISSING-PLAN REFUSAL (and CASE 40 below,
# in the failed-show one), which CASE 34 did NOT close.
# CASE 34 proved the TARGETS FILE follows `${PLAN_FILE}`; round 22 measured
# that two REFUSAL MESSAGES still had no fixture reaching them with a
# non-default name, so hardcoding either to `tfplan` left o08 112/0, o04
# 80/0, o05 44/0 and o06 58/0. Operator-facing and quiet: the message sends
# them to a file they did not name. The header site at scripts/approve.sh:420
# is NOT in this gap -- o06 CASE 15 catches it -- which is how the two below
# were isolated rather than guessed.
run_plain_pj "{}" approve_ci.yaml absent.tfplan
golden "CASE 39: the missing-plan refusal names the plan the operator asked for, matching tests/data/approve_absent_named.expected" \
       "$WORK/err" approve_absent_named.expected
# CASE 40 — THE SAME AXIS ON THE FAILED-SHOW REFUSAL, which needs the tofu
# stub because that stub is the only `show` in this suite that FAILS.
run_path "$WORK/tofu" x other.tfplan
golden "CASE 40: the failed-show refusal names the plan the operator asked for, matching tests/data/approve_show_named.expected" \
       "$WORK/err" approve_show_named.expected

# ---------------------------------------------------------------------------
# CASE 37 — THE `tofu` FALLBACK, which no suite in this repo exercised for
# approve.sh. `tests/test_m07_up.sh` covers up.sh's copy of the same two-tier
# `command -v` and nothing covered this one, so the whole OpenTofu half of
# this script's hard rule rested on a sibling's test.
run_path "$WORK/tofu" "$(cat "$DATA/approve_plan_golden.json")" tfplan
golden "CASE 37: with only tofu on PATH the refusal names tofu, matching tests/data/approve_tofu.expected" \
       "$WORK/err" approve_tofu.expected

# ---------------------------------------------------------------------------
# CASE 38 — THE jq GUARD'S WORDING. CASE 35 in tests/test_o04_approve.sh
# already proves this fails CLOSED -- it asserts `rc != 0` and nothing more --
# so the BEHAVIOUR was covered and the MESSAGE was not: `grep -rn 'jq is
# required' tests/` found nothing before this case. That distinction is worth
# stating rather than claiming the guard was untested, which it was not.
run_path "$WORK/nojq" x tfplan
golden "CASE 38: the jq guard says what is missing, matching tests/data/approve_nojq.expected" \
       "$WORK/err" approve_nojq.expected

# ---------------------------------------------------------------------------
# CASE 34 — THE TARGETS FILE IS NAMED AFTER THE PLAN, and nothing proved it.
# `TARGETS_FILE="${PLAN_FILE}.targets"` (scripts/approve.sh:114) survives
# being hardcoded to `tfplan.targets` across o04 80/0, o05 44/0, o06 58/0 and
# this suite, because EVERY fixture anywhere names the plan `tfplan` -- the
# per-axis rule again, on the axis "does the name follow the plan".
# NOT A COSMETIC DEFECT. Two things break together: scripts/up.sh reads
# `${PLAN_OUT}.targets`, so a hardcoded writer and a parameterised reader
# disagree and up.sh applies the PREVIOUS run's selection with -target; and
# approve.sh's own stale-targets refusal at scripts/approve.sh:116 stops
# guarding the file it will actually write.
# THE GOLDEN IS REUSED ON PURPOSE: the targets CONTENT does not depend on the
# plan's name, so asserting the same bytes at a DIFFERENT path is exactly the
# axis under test and needs no new fixture.
run_pty "$DATA/approve_plan_partial.json" 'y,n,a' --partial other.tfplan
golden "CASE 34: the targets file follows the plan's name, matching tests/data/approve_partial_targets.expected" \
       "$WORK/cwd/other.tfplan.targets" approve_partial_targets.expected

# ---------------------------------------------------------------------------
# CASE 35 — UPPERCASE ANSWERS. All four prompt arms accept `y|Y`, `n|N`,
# `a|A`, `q|Q`, and round 19 measured that no suite in this repo had ever
# typed a capital: dropping every uppercase half leaves o04 80/0, o05 44/0,
# o06 58/0 and this suite green except for its own harness TEXT greps. An
# operator who answers `Y` would be told `"Y" is not an answer`.
# NO NEW GOLDEN, and that is the assertion: the pty driver turns echo off, so
# a run answered Y,N,A must be byte-identical to CASE 3's y,n,a transcript
# (R30-F6: this said CASE 11, whose golden is approve_all_by_a.expected --
# answered `a` ALONE. The y,n,a transcript is CASE 3's approve_walk.expected,
# which is what the golden below actually diffs).
# `Q` NEEDS ITS OWN RUN, because `q` EXITS -- it can never appear in the same
# answer list as the three that continue the walk. Round 19 closed three arms,
# wrote "all four" and left `q|Q` uncovered (R20-F2): dropping its uppercase
# half left o08 97/0, o04 80/0, o05 44/0 and o06 58/0. The second run below
# borrows CASE 8's golden on the same principle (R30-F6: this said CASE 10,
# whose golden is approve_all.expected; approve_quit.expected is CASE 8's).
# BOTH MISCITATIONS RESOLVED TO A REAL CASE, which is exactly why
# check_refs.py could not see them: it proves a citation EXISTS, never that
# it points at what the sentence claims. That residue is stated near the top
# of this file and these two were sitting underneath it.
run_pty "$DATA/approve_plan_walk.json" 'Y,N,A' tfplan
golden "CASE 35: uppercase answers drive the same walk, matching tests/data/approve_walk.expected" \
       "$WORK/out" approve_walk.expected
run_pty "$DATA/approve_plan_walk.json" 'x,Q' tfplan
golden "CASE 35b: an uppercase Q quits exactly as q does, matching tests/data/approve_quit.expected" \
       "$WORK/out" approve_quit.expected

# ---------------------------------------------------------------------------
# CASE 32 — THE jq FILTER'S TYPE GUARDS, and (in CASE 33 below) its no-op
# DEFAULT. Both of
# which round 18 found survive every approve suite, and both for the same
# per-axis reason R17-F3 gave: no fixture was on the far side of the axis the
# guard decides. DERIVED, not asserted --
# `jq -c '[.resource_changes[]? | select((.change.before|type)!="object" and
#  (.change.before|type)!="null")] | length' tests/data/approve_plan_*.json`
# printed 0 for every fixture, and the matching derivation for an
# output_changes entry carrying no `actions` key printed 0 as well.
# THOSE TWO ZEROES ARE DATED (pre-fixture, round 18) AND WILL NEVER
# REPRODUCE AGAIN, because the fixtures added four lines below are precisely
# what takes them off zero -- re-run today the first prints 1 for
# tests/data/approve_plan_oddtypes.json. They are kept as the measurement
# that justified adding the fixtures, labelled rather than silently stale,
# which is the treatment the CASES 13-14 banner gives its own dated figures.
# Round 19 caught this one unlabelled (R19-F7) with its falsifier four lines
# below it.
# WHY THE GUARDS EXIST: the shape validator deliberately does not type
# `.change.before`/`.change.after`/`.change.after_unknown`, so a scalar there
# reaches `keys_unsorted`. MEASURED without the guard: `jq: error ... string
# ("a-string-n...) has no keys` and the whole plan becomes
# `approve: FAILED — could not render the plan rows (jq exited 5)` -- a hard
# refusal where the guard renders the rows. Fails closed, so this is a
# DIAGNOSTIC and availability defect rather than a safety one, and it is a
# defect either way: one odd attribute in one resource would stop the
# operator approving the whole plan.
# AND THE no-op DEFAULT: `(.value.actions // ["no-op"])` treats an output
# entry with no `actions` key as unchanged. Without it, `null != ["no-op"]`
# is TRUE and the entry is reported as changing. MEASURED: the mutant lists
# `no_actions_key, really_changes` where the pristine script lists only
# `really_changes`.
# TWO FIXTURES, because the oddtypes plan HAS resource rows and so can never
# reach scripts/approve.sh:390, which renders only when there are none.
# THIS PARAGRAPH SAID THE TWO COPIES "cannot both be reached by one plan",
# AND THIS ITEM'S OWN GOLDEN FALSIFIES IT (R19-F4): line 4 of
# tests/data/approve_outputs_noactions.expected, `approve: OUTPUT values also
# change: really_changes`, is produced by the :412-422 block on a plan with
# ZERO resource changes -- so the zero-row fixture reaches BOTH copies and one
# fixture would have covered them. The asymmetry is real but runs one way
# only, which is a weaker claim than the one that stood here, and the weaker
# true claim is the one worth keeping. The two mutants remain RANGE-ADDRESSED
# on their own variables, so neither can score for the other's line -- that
# part was always independent of the rationale.
run_plain "$DATA/approve_plan_oddtypes.json" approve_ci.yaml tfplan
golden "CASE 32: scalar before/after/after_unknown render rather than crashing the filter, matching tests/data/approve_oddtypes.expected" \
       "$WORK/out" approve_oddtypes.expected
# CASE 33 — THE no-op DEFAULT on the ZERO-RESOURCE-ROW path, which is the
# copy of that filter CASE 32's plan cannot reach.
run_plain "$DATA/approve_plan_outputs_noactions.json" approve_ci.yaml tfplan
golden "CASE 33: an output entry with no actions key is treated as unchanged, matching tests/data/approve_outputs_noactions.expected" \
       "$WORK/out" approve_outputs_noactions.expected

# ---------------------------------------------------------------------------
# CASE 31 — THE BLANK TARGETS LINE, WHICH NOTHING ORACLED UNTIL NOW. Two
# load-bearing decisions rest on approve.sh writing a blank line into
# tfplan.targets: the `[ -n "$_t" ]` filter in scripts/up.sh (without it the
# apply argv gains a bare `-target=`) and the "unreachable by construction"
# adjudication of scripts/approve.sh:635. Both were measured ONCE, by hand,
# and nothing re-ran that measurement -- round 18 found the up.sh comment
# describing a shape that does not reproduce at all. A hand measurement
# nothing re-runs is exactly what this file calls a dead guard everywhere
# else, so here is the oracle.
# THE SHAPE IS NARROWER THAN IT LOOKS, which is why the prose got it wrong:
# the blank row ALONE is refused (`no items were approved`) and writes no
# file, and a blank row plus ONE real row answered `y y` approves everything,
# which takes the ATOMIC saved-plan path and again writes no file. It takes a
# blank row plus TWO real ones with at least one REJECTED, because only a
# rejection forces the --partial path that writes targets at all.
run_pty "$DATA/approve_plan_blankrow_partial.json" 'y,y,n' --partial tfplan
golden "CASE 31: a blank approved row reaches tfplan.targets as a blank line, matching tests/data/approve_blankrow_targets.expected" \
       "$WORK/cwd/tfplan.targets" approve_blankrow_targets.expected

# ---------------------------------------------------------------------------
# CASE 29 — `show -json` EXITING 0 WITH NOTHING ON STDOUT. The `|| [ -z
# "$SHOW_JSON" ]` half of scripts/approve.sh:193 survived all four approve
# suites in round 17's sweep. It fails CLOSED either way -- rc 1, nothing
# approved -- so this is a DIAGNOSTIC defect, not a safety one, and that is
# exactly the kind a golden suite exists to pin: without the half, the empty
# document falls through to the format_version check and the operator is told
# "that is not a plan document I can read" about a document terraform never
# produced, instead of being told the command exited 0 and printed nothing.
# Pinned on STDERR, byte for byte, because the wording IS the deliverable.
run_plain_pj "" approve_ci.yaml tfplan
golden "CASE 29: an empty 'show -json' is named in its own terms, matching tests/data/approve_emptyshow.expected" \
       "$WORK/err" approve_emptyshow.expected

# ---------------------------------------------------------------------------
# CASE 30 — THE FIRST POSITIONAL WINS, and until round 17 nothing anywhere
# proved it. Dropping the `[ -z "$PLAN_ARG" ]` test at scripts/approve.sh:83
# makes the LAST positional win, and all four approve suites stayed green
# because every one of them passes exactly one. The failure is quiet and
# operator-facing: `approve.sh tfplan other.tfplan` would review a plan the
# operator did not name first. The code that decides it is
# scripts/approve.sh:83, and the PLAN_OUT paragraph just beneath it states the
# contract this pins in words ("A positional argument still wins"). Deliberately NO new
# golden: the run is byte-identical to CASE 1's, which is the assertion --
# the second positional must change nothing at all.
run_plain "$DATA/approve_plan_golden.json" approve_ci.yaml tfplan nosuch.tfplan
golden "CASE 30: a second positional is ignored, so the run still matches tests/data/approve_render_stdout.expected" \
       "$WORK/out" approve_render_stdout.expected

# ---------------------------------------------------------------------------
# CASE 28 — A NESTED `after_unknown`, WHICH NOTHING IN THIS REPO HAD. Round 17
# swept scripts/approve.sh and found `select(any(.value | ..; . == true))` at
# scripts/approve.sh:295 survived every approve suite when its RECURSIVE `..`
# was weakened to `.`: o08 63/0, o04 80/0, o05 44/0, o06 delta 0. Not an
# equivalent mutant -- a real gap, and the fixtures explain it exactly. Every
# `after_unknown` in the tree was FLAT or empty (approve_plan_golden.json
# carries `{"fqdn": true}`; tests/test_o04_approve.sh's inline plan carries
# `{"tags": {}, "fqdn": true}`), and on a flat object `.` and `..` agree. The
# axis under test is NESTING, so per R-30's per-axis rule a fixture that is
# flat is not distinct from one that is flat, however many of them there are.
# Terraform nests `after_unknown` whenever the attribute is a block list --
# `network_profile`, `kube_config` -- which is the ordinary shape for exactly
# the AKS resource the `after_unknown IS CONSULTED` paragraph in
# scripts/approve.sh's header names when it explains why this guard exists --
# cited by its heading rather than by line, because a line-cite onto a comment
# is what check_refs.py refuses, and it refused this very sentence one edit
# ago. MEASURED on the fixture below: pristine renders
# `kube_config(unknown), network_profile(unknown)`, the weakened mutant
# renders a bare `-` -- verbatim the operator-facing failure that comment says
# the guard prevents. The flat row beside it still renders `id(unknown)` under
# BOTH, which is why no existing golden could see this.
run_plain "$DATA/approve_plan_nested_unknown.json" approve_ci.yaml tfplan
golden "CASE 28: a nested after_unknown renders its keys, matching tests/data/approve_nested_unknown.expected" \
       "$WORK/out" approve_nested_unknown.expected

# ---------------------------------------------------------------------------
# CASE 19 — EVERY GOLDEN BITES. A golden file proves nothing unless a wrong
# rendering fails it, and "it passes today" is exactly the evidence a blessed
# snapshot also produces. ONE mutant per golden, each a single edit to a COPY
# of scripts/approve.sh, each required to make THAT golden's diff non-empty.
# One mutant per golden — the counts are NOT written here, because this file
# has had five of its typed counts go stale; CASE 21 derives them — proving
# one of them falsifiable and calling the
# set proven is the "half-closed family described as closed" defect this repo
# keeps catching, and scripts/approve.sh's own header records it happening
# three times in the sanitising family.
# A COPY is mutated rather than the real file: an earlier round of this work
# lost three real fixes to a `git checkout --` whose index predated them.
#
# THE CONTROL IS CASES 1-18 THEMSELVES. `diff` against a MISSING golden also
# reports a difference, so on a tree with no goldens at all every mutant below
# would score CAUGHT — which is literally what this suite printed on its first
# red run, three vacuous passes among nine honest failures -- nine goldens at
# that point, twelve after round 1 of review and thirteen after round 2 --
# DATED FIGURES, kept as the history of how the control grew and deliberately
# not maintained; CASE 21 derives the current ones.
# CASES 14 AND 16 are not golden diffs and join the control as ordinary
# assertions: $MUT_CONTROL is `[ "$FAIL" -eq 0 ]` over EVERY case above, so if
# either refusal left a targets file, nothing below scores. This sentence
# named only CASE 14 for one round, which made it the third instance in this
# file of an enumeration that stopped matching the code beneath it. If anything above
# failed, nothing below is evidence and it says so rather than scoring.
# THE MUTANT KEEPS THE REAL BASENAME, IN A SUBDIRECTORY (door twenty-one's
# sibling, R29-F2). It was `$WORK/approve_mut.sh`, and that name is VISIBLE
# IN OUTPUT: when a run makes bash print a diagnostic naming the script --
# CASE 52's unwritable-targets path does exactly that -- the mutant's line
# reads `.../approve_mut.sh: line 623: ...` where the golden was captured
# from `approve.sh`. Every mutant replayed through that case then differs
# from its golden BY ITS OWN FILENAME and is scored CAUGHT without the
# mutation contributing anything. MEASURED: an EQUIVALENT mutant at that
# site (`$TARGETS_FILE` -> `${TARGETS_FILE}`, byte-identical output) scored
# CAUGHT, so one of the 50 proven mutants THEN SHIPPED was credit for
# nothing. (50 is the round-29 census, left as the measurement's own figure;
# the live one is EXPECT_MUTANTS.)
# Keeping the basename and changing the DIRECTORY fixes it for this case and
# for any future golden that prints the script's path.
mkdir -p "$WORK/mut"
MUT_SRC="$WORK/mut/approve.sh"
MUT_CONTROL=$([ "$FAIL" -eq 0 ] && echo 1 || echo 0)
# COUNT WHAT THE PREDICATE ACTUALLY COVERS, NOT WHAT IS ON DISK (R32-F3).
# This said `all $(ls "$DATA"/approve_*.expected | wc -l) goldens matched` --
# 48 -- while `$FAIL -eq 0` only covers the cases ABOVE this line, which is
# 43 of them: CASES 22, 24b, 25, 26 and 60 all run further down. A count
# derived by `ls` was attached to a predicate that does not reach it, and
# round 31 widened the gap by adding CASE 60 without noticing.
# THE FIGURE IS 43 AND IT IS MEASURED, NOT SUBTRACTED. R32-F3 reported 44,
# naming CASES 24b, 25, 26 and 60 -- it enumerated the stragglers by eye and
# missed CASE 22, whose approve_blankrow.expected is likewise diffed ONLY
# below this line. Deriving `48 - (the ones I can see)` is the same move that
# produced every wrong count this file has had to correct; the assertion now
# counts what golden() actually recorded, so it cannot be off by a straggler
# nobody spotted. NOT EXPLOITABLE -- mut()'s own unmutated-replay precheck proves
# each golden matches the real script before any mutant is scored, and CASE 21
# proves every golden is named by a mutant -- but it is a false enumerative
# claim inside an assertion MESSAGE, which is the class this file exists to
# retire. GOLDEN_SEEN is appended by golden() itself, so the figure now moves
# with the cases rather than with the directory.
[ "$MUT_CONTROL" -eq 1 ] \
  && ok "CASE 19 (control): all $(sort -u "$WORK/golden_seen" 2>/dev/null | wc -l | tr -d ' ') goldens DIFFED ABOVE matched, so a mutant that fails one is evidence" \
  || bad "CASE 19 (control): a golden above did not match, so no mutant below proves anything"

ART=""
replay_render()  { run_plain "$DATA/approve_plan_golden.json"       approve_ci.yaml       tfplan; ART="$WORK/out"; }
replay_stderr()  { run_plain "$DATA/approve_plan_golden.json"       approve_ci.yaml       tfplan; ART="$WORK/err"; }
replay_u7()      { run_plain "$DATA/approve_plan_golden.json"       approve_ci_false.yaml tfplan; ART="$WORK/out"; }
replay_walk()    { run_pty   "$DATA/approve_plan_walk.json"         'y,n,a'     tfplan;           ART="$WORK/out"; }
replay_quit()    { run_pty   "$DATA/approve_plan_walk.json"         'x,q'       tfplan;           ART="$WORK/out"; }
replay_partial() { run_pty   "$DATA/approve_plan_partial.json"      'y,n,a'     --partial tfplan; ART="$WORK/out"; }
replay_targets() { run_pty   "$DATA/approve_plan_partial.json"      'y,n,a'     --partial tfplan; ART="$WORK/cwd/tfplan.targets"; }
replay_empty()   { run_pty   "$DATA/approve_plan_empty.json"        ''          tfplan;           ART="$WORK/out"; }
replay_nested()  { run_plain "$DATA/approve_plan_nested_unknown.json" approve_ci.yaml  tfplan; ART="$WORK/out"; }
replay_all2()    { run_pty   "$DATA/approve_plan_nested_unknown.json" 'y,y'      tfplan;           ART="$WORK/out"; }
replay_badshape(){ run_plain_pj '{"a":1}' approve_ci.yaml tfplan;                                 ART="$WORK/err"; }
replay_noiac()   { run_path "$WORK/noiac" '{}' approve_ci.yaml tfplan;                            ART="$WORK/err"; }
replay_jq9()     { run_path "$WORK/jq9" "$(cat "$DATA/approve_plan_golden.json")" approve_ci.yaml tfplan; ART="$WORK/err"; }
replay_a2()      { run_pty   "$DATA/approve_plan_nested_unknown.json" 'a'        tfplan;           ART="$WORK/out"; }
replay_definput(){ run_defaults false "$(cat "$DATA/approve_plan_empty.json")" keep;              ART="$WORK/out"; }
replay_defplan() { run_defaults true '{}' drop;                                                   ART="$WORK/err"; }
replay_nanrows() { run_path "$WORK/jqnan" "$(cat "$DATA/approve_plan_golden.json")" approve_ci.yaml tfplan; ART="$WORK/err"; }
replay_rotgts()  { replay_ro_targets;                                                             ART="$WORK/out"; }
# THE FOUR ROUND-30 INTERPOLATION REPLAYS (CASES 54-57). Each exists so a
# mut() aimed at the interpolation has a golden that DIFFERS from the one its
# sibling case produces; that difference is the whole mechanism.
replay_quitmaybe(){ run_pty   "$DATA/approve_plan_walk.json" 'maybe,q' tfplan;                     ART="$WORK/out"; }
replay_nanrows2() { run_path "$WORK/jqnan2" "$(cat "$DATA/approve_plan_golden.json")" approve_ci.yaml tfplan; ART="$WORK/err"; }
replay_rotgts2()  { replay_ro_targets2;                                                            ART="$WORK/out"; }
replay_p1of2()    { run_pty   "$DATA/approve_plan_nested_unknown.json" 'y,n' --partial tfplan;     ART="$WORK/out"; }
replay_nobody()   { run_pty_eof "$DATA/approve_plan_walk.json" 'y' tfplan;                       ART="$WORK/out"; }
replay_nobody2()  { run_pty_eof "$DATA/approve_plan_walk.json" 'y,y' tfplan;                     ART="$WORK/out"; }
replay_nocol()    { run_path "$WORK/nocolumn" "$(cat "$DATA/approve_plan_golden.json")" tfplan
                    cp "$WORK/out" "$WORK/out.nocol"
                    printf 'rc=%s\n' "$(sed -n 's/^rc=//p' "$WORK/err")" >> "$WORK/out.nocol"
                    ART="$WORK/out.nocol"; }
replay_bslash()   { run_pty "$DATA/approve_plan_backslash.json" 'y,n' --partial tfplan;         ART="$WORK/out"; }
replay_bstgt()    { run_pty "$DATA/approve_plan_backslash.json" 'y,n' --partial tfplan;         ART="$WORK/cwd/tfplan.targets"; }
replay_bsdest()   { run_pty "$DATA/approve_plan_backslash_destroy.json" 'n,y' --partial tfplan;  ART="$WORK/out"; }
replay_spacey()   { run_pty "$DATA/approve_plan_backslash.json" ' y,q' tfplan;                   ART="$WORK/out"; }
replay_ctrl()     { run_pty "$DATA/approve_plan_ctrl.json" 'y,y,n' --partial tfplan;             ART="$WORK/out"; }
replay_ctrltgt()  { run_pty "$DATA/approve_plan_ctrl.json" 'y,y,n' --partial tfplan;             ART="$WORK/cwd/tfplan.targets"; }
replay_ctrldest() { run_pty "$DATA/approve_plan_ctrl_destroy.json" 'n,y' --partial tfplan;        ART="$WORK/out"; }
replay_bsanswer() { run_pty "$DATA/approve_plan_backslash.json" '\y,q' tfplan;                   ART="$WORK/out"; }
replay_allctrl()  { run_pty "$DATA/approve_plan_allctrl.json" 'y,n' --partial tfplan;            ART="$WORK/out"; }
replay_emptyshow() { run_plain_pj "" approve_ci.yaml tfplan; ART="$WORK/err"; }
replay_blanktgt() { run_pty "$DATA/approve_plan_blankrow_partial.json" 'y,y,n' --partial tfplan; ART="$WORK/cwd/tfplan.targets"; }
replay_odd()     { run_plain "$DATA/approve_plan_oddtypes.json" approve_ci.yaml tfplan; ART="$WORK/out"; }
replay_outnoact(){ run_plain "$DATA/approve_plan_outputs_noactions.json" approve_ci.yaml tfplan; ART="$WORK/out"; }
# THE STALE FILE MUST GO FIRST, and finding that out cost a red run: the
# UNMUTATED replay writes other.tfplan.targets, and the hardcoding mutant
# writes tfplan.targets INSTEAD, leaving the unmutated file sitting on disk
# for the comparison to match. A mutant that writes somewhere else looks
# identical to a mutant that writes nothing unless the target is cleared.
replay_othertgt(){ rm -f "$WORK/cwd/other.tfplan.targets"; run_pty "$DATA/approve_plan_partial.json" 'y,n,a' --partial other.tfplan; ART="$WORK/cwd/other.tfplan.targets"; }
replay_upper()   { run_pty "$DATA/approve_plan_walk.json" 'Y,N,A' tfplan; ART="$WORK/out"; }
replay_upperq()  { run_pty "$DATA/approve_plan_walk.json" 'x,Q' tfplan; ART="$WORK/out"; }
replay_tofu()    { run_path "$WORK/tofu" "$(cat "$DATA/approve_plan_golden.json")" tfplan; ART="$WORK/err"; }
replay_nojq()    { run_path "$WORK/nojq" x tfplan; ART="$WORK/err"; }
replay_absent()  { run_plain_pj "{}" approve_ci.yaml absent.tfplan; ART="$WORK/err"; }
replay_shownam() { run_path "$WORK/tofu" x other.tfplan; ART="$WORK/err"; }
replay_abort2()  { run_pty "$DATA/approve_plan_walk.json" 'n,n,y,y' tfplan; ART="$WORK/out"; }
replay_p2of4()   { rm -f "$WORK/cwd/tfplan.targets"; run_pty "$DATA/approve_plan_walk.json" 'y,n,n,y' --partial tfplan; ART="$WORK/out"; }
replay_second()  { run_plain "$DATA/approve_plan_golden.json" approve_ci.yaml tfplan nosuch.tfplan; ART="$WORK/out"; }
replay_outputs() { run_pty   "$DATA/approve_plan_outputs_only.json" ''          tfplan;           ART="$WORK/out"; }
replay_all()     { run_pty   "$DATA/approve_plan_walk.json"         'y,y,y,y'   tfplan;           ART="$WORK/out"; }
replay_all_by_a(){ run_pty   "$DATA/approve_plan_walk.json"         'a'         tfplan;           ART="$WORK/out"; }
replay_none()    { run_pty   "$DATA/approve_plan_walk.json"         'n,n,n,n'   tfplan;           ART="$WORK/out"; }
replay_pdestroy(){ run_pty   "$DATA/approve_plan_walk.json"         'n,a'       --partial tfplan; ART="$WORK/out"; }
# THE THREE PRE-TTY-GATE REPLAYS (CASES 24-26). Each rebuilds its own
# scenario, because none of them can be driven from $WORK/cwd: the stale
# refusal needs a directory `rm -f` cannot write to, and the other two need a
# non-tty run whose STDERR is the artefact.
replay_stale() {
  rm -rf "$WORK/stale_r"; mkdir -p "$WORK/stale_r"
  printf 'execution:\n  humanInteraction: true\n' > "$WORK/stale_r/approve_ci.yaml"
  touch "$WORK/stale_r/tfplan"
  printf 'module.OLD.azurerm_resource_group.stale\n' > "$WORK/stale_r/tfplan.targets"
  chmod 555 "$WORK/stale_r"
  ( cd "$WORK/stale_r" && PLAN_JSON="$(cat "$DATA/approve_plan_golden.json")" LC_ALL=C \
      INPUT=approve_ci.yaml bash "${MUT_APPROVE:-$APPROVE}" tfplan >"$WORK/out" 2>&1 </dev/null )
  printf 'rc=%s\n' "$?" >> "$WORK/out"
  chmod 755 "$WORK/stale_r"
  ART="$WORK/out"
}
# AND THE SAME SCENARIO WITH THE STREAMS SPLIT (CASE 78, R40-F5). Both
# refusal lines at scripts/approve.sh:117-118 are `>&2`, and every existing
# capture of this path (CASE 24b and replay_stale above) merges the streams
# with `2>&1`, so dropping either `>&2` moved the line from one end of the
# same file to the other and approve_stale_targets.expected still matched.
# This is NOT a pty case -- the refusal fires before :456's tty gate -- so it
# needs no driver, only its own fd 2.
replay_stale_err() {
  rm -rf "$WORK/stale_e"; mkdir -p "$WORK/stale_e"
  printf 'execution:\n  humanInteraction: true\n' > "$WORK/stale_e/approve_ci.yaml"
  touch "$WORK/stale_e/tfplan"
  printf 'module.OLD.azurerm_resource_group.stale\n' > "$WORK/stale_e/tfplan.targets"
  chmod 555 "$WORK/stale_e"
  ( cd "$WORK/stale_e" && PLAN_JSON="$(cat "$DATA/approve_plan_golden.json")" LC_ALL=C \
      INPUT=approve_ci.yaml bash "${MUT_APPROVE:-$APPROVE}" tfplan \
      >"$WORK/out" 2>"$WORK/err" </dev/null )
  local rc=$?
  chmod 755 "$WORK/stale_e"
  printf 'rc=%s\n' "$rc" >> "$WORK/err"
  ART="$WORK/err"
}
replay_badrender() {
  run_plain "$DATA/approve_plan_badaddr.json" approve_ci.yaml tfplan
  grep -v '^jq: ' "$WORK/err" > "$WORK/err.nojq"
  printf 'rc=%s\n' "$(sed -n 's/^rc=//p' "$WORK/out")" >> "$WORK/err.nojq"
  ART="$WORK/err.nojq"
}
replay_badopt() {
  run_plain "$DATA/approve_plan_golden.json" approve_ci.yaml tfplan --partail
  cp "$WORK/err" "$WORK/err.opt"
  printf 'rc=%s\n' "$(sed -n 's/^rc=//p' "$WORK/out")" >> "$WORK/err.opt"
  ART="$WORK/err.opt"
}
replay_badopt2() { # the SAME arm, a DIFFERENT option -- see CASE 60
  run_plain "$DATA/approve_plan_golden.json" approve_ci.yaml tfplan --bogus
  cp "$WORK/err" "$WORK/err.opt2"
  printf 'rc=%s\n' "$(sed -n 's/^rc=//p' "$WORK/out")" >> "$WORK/err.opt2"
  ART="$WORK/err.opt2"
}
replay_pdest_a() { run_pty   "$DATA/approve_plan_walk.json"         'n,n,a'     --partial tfplan; ART="$WORK/out"; }
replay_cmp_repl(){ run_pty   "$DATA/approve_plan_compound.json"     'y,y,n,n,n' --partial tfplan; ART="$WORK/out"; }
replay_cmp_del() { run_pty   "$DATA/approve_plan_compound.json"     'y,n,y,n,n' --partial tfplan; ART="$WORK/out"; }
replay_blank()   { run_pty   "$DATA/approve_plan_blankrow.json"    'y'         tfplan;           ART="$WORK/out"; }
# ROUND 39's REPLAYS. The first two drive the space-bearing fixtures; the rest
# drive the interactive refusals with the streams kept APART (see run_pty_err).
replay_space()    { run_plain "$DATA/approve_plan_space.json"         approve_ci.yaml tfplan; ART="$WORK/out"; }
replay_spaceout() { run_plain "$DATA/approve_plan_space_outputs.json" approve_ci.yaml tfplan; ART="$WORK/out"; }
replay_glob()     { run_plain "$DATA/approve_plan_glob.json"          approve_ci.yaml tfplan; ART="$WORK/out"; }
# A PLAN FILE WHOSE NAME CARRIES A SPACE (CASE 82, R44-F3). Its own cwd,
# because every other fixture in this file names the plan `tfplan`,
# `other.tfplan`, `absent.tfplan` or `nosuch.tfplan` -- not one has a space,
# which is the SIXTH zero-population axis this item has found.
mkdir -p "$WORK/spcwd"
printf 'execution:\n  humanInteraction: true\n' > "$WORK/spcwd/approve_ci.yaml"
touch "$WORK/spcwd/my plan.tfplan"
replay_spacedplan() {
  printf '%s' "$(cat "$DATA/approve_plan_golden.json")" > "$WORK/spcwd/my plan.tfplan"
  ( cd "$WORK/spcwd" && PLAN_JSON="$(cat "$DATA/approve_plan_golden.json")" \
      LC_ALL=C INPUT=approve_ci.yaml STUB_READ_PLAN=1 \
      bash "${MUT_APPROVE:-$APPROVE}" "my plan.tfplan" \
      >"$WORK/out" 2>"$WORK/err" </dev/null )
  printf 'rc=%s\n' "$?" >> "$WORK/out"
  ART="$WORK/out"
}
# AND THE STDERR SIDE OF THE SAME RUN (CASE 83). IT IS NOT DECORATION: the
# first version of this pair pointed BOTH plan-name mutants at the stdout
# golden, and the `:180` one SURVIVED -- measured, `approve_spaced_plan.expected
# still MATCHED a mutated renderer`. Unquoting the existence guard leaves the
# table byte-identical and puts `[: my: binary operator expected` on fd 2, so
# an artefact that is stdout alone cannot see it. `:192` differs on stdout
# (the stub refuses and the refusal path runs), which is exactly why one
# mutant passing is not evidence for its neighbour.
replay_spacedplan_err() { replay_spacedplan; ART="$WORK/err"; }
# AND THE SAME NAME DRIVEN THROUGH THE --partial WALK (CASE 84, R45-F2/F1).
# Its own cwd so CASE 82's plain run cannot leave a targets file behind it.
# THIS IS THE CASE THAT MAKES THE $TARGETS_FILE PARAGRAPH TRUE: that paragraph
# argued the axis was "closed by construction" because every operational
# expansion is quoted, and round 45 falsified the ARGUMENT by measurement --
# unquoting :619, :625, :628 and :631 each scored 228/0, a clean sweep, which
# is what "no fixture reaches it" looks like. Quoted-today is not the same
# claim as covered, and this file has recorded that mistake once already at
# scripts/approve.sh:204.
mkdir -p "$WORK/sppcwd"
printf 'execution:\n  humanInteraction: true\n' > "$WORK/sppcwd/approve_ci.yaml"
touch "$WORK/sppcwd/my plan.tfplan"
replay_spacedpartial() {
  ( cd "$WORK/sppcwd" && rm -f "my plan.tfplan.targets"
    PLAN_JSON="$(cat "$DATA/approve_plan_partial.json")" LC_ALL=C INPUT=approve_ci.yaml \
      python3 -I "$DRIVER" --answer y --answer n --answer a -- \
      bash "${MUT_APPROVE:-$APPROVE}" --partial "my plan.tfplan" >"$WORK/out" 2>&1 )
  printf 'rc=%s\n' "$?" >> "$WORK/out"
  ART="$WORK/sppcwd/my plan.tfplan.targets"
}
# AND THE STDERR OF THAT SAME RUN (CASE 86, R46-F1). CASE 84's artefact is the
# targets FILE, which is why it could not see :628: unquoting
# `[ ! -s "$TARGETS_FILE" ]` with a spaced plan name makes bash print
# `[: my: binary operator expected` on fd 2 and return 2, so the empty-targets
# guard is SILENTLY DISARMED while the file it guards is unchanged. Measured
# directly, outside the suite:
#   $ f="my plan.tfplan.targets"; : > "$f"
#   $ if [ ! -s $f ]; then echo FIRED; else echo "SILENT rc=$?"; fi
#   bash: [: my: binary operator expected
#   SILENT rc=2
# The harm that guard exists to prevent is approve.sh announcing PARTIAL over
# an EMPTY -target list, which scripts/up.sh would then apply.
replay_spacedpartial_err() {
  ( cd "$WORK/sppcwd" && rm -f "my plan.tfplan.targets"
    PLAN_JSON="$(cat "$DATA/approve_plan_partial.json")" LC_ALL=C INPUT=approve_ci.yaml \
      python3 -I "$DRIVER" --stderr-file "$WORK/err" --answer y --answer n --answer a -- \
      bash "${MUT_APPROVE:-$APPROVE}" --partial "my plan.tfplan" >"$WORK/out" 2>/dev/null )
  printf 'rc=%s\n' "$?" >> "$WORK/err"
  ART="$WORK/err"
}
# AND THE SAME AXIS ON $INPUT (CASE 85, R45-F3). Round 45 measured TWO of the
# twenty-five unadjudicated UNQUOTE survivors as REAL, and these are the pair:
# scripts/approve.sh:151 `[ -r "$INPUT" ]` and :152 `yq ... "$INPUT"`. The harm
# is not cosmetic -- with INPUT set to a path containing a space, unquoting
# :151 emits `[: my: binary operator expected`, the yq read never happens,
# `v` stays empty, and the U7 CI-mode guarantee INVERTS: a run that must step
# aside silently instead renders the whole table and refuses for want of a
# terminal. The same zero-population shape as PLAN_FILE, one variable over,
# and nothing had ever asked for it.
mkdir -p "$WORK/spicwd"
printf 'execution:\n  humanInteraction: false\n' > "$WORK/spicwd/my input.yaml"
touch "$WORK/spicwd/tfplan"
replay_spacedinput() {
  ( cd "$WORK/spicwd" && PLAN_JSON="$(cat "$DATA/approve_plan_golden.json")" \
      LC_ALL=C INPUT="my input.yaml" \
      bash "${MUT_APPROVE:-$APPROVE}" tfplan >"$WORK/out" 2>"$WORK/err" </dev/null )
  printf 'rc=%s\n' "$?" >> "$WORK/out"
  ART="$WORK/out"
}
# ---- THE DIRECTORY AS THE ARTEFACT (CASES 87-89, R47-F1/F2) ----------------
# EVERY OTHER CASE IN THIS FILE GOLDENS A STREAM OR A FILE approve.sh WRITES,
# AND THAT IS WHY THE `rm -f "$TARGETS_FILE"` SITES SAT UNCOVERED FOR EIGHT
# ROUNDS. (There were FOUR when this was written; R-58 removed the refusal's,
# leaving three -- derive with `grep -n 'rm -f "$TARGETS_FILE"' scripts/approve.sh`
# rather than trusting either number.) The harm an unquoted `rm` does is a file that is no longer THERE:
# with a plan named `my plan.tfplan`, `rm -f $TARGETS_FILE` expands to
# `rm -f my plan.tfplan.targets` and deletes a bystander called `my` while
# leaving the file it meant to delete alone. Neither stdout, stderr nor the
# targets file can see that. The directory listing can, and it sees the exit
# status too, so one artefact carries both halves of the harm.
# THE LISTING IS SORTED UNDER LC_ALL=C so the golden does not depend on the
# machine's collation, and `ls -A` rather than `ls` so a dotfile a mutant
# created would show up instead of being skipped.
dirlist() { # $1 = directory to list, $2 = rc -> $WORK/dirlist, the artefact
  ( cd "$1" && LC_ALL=C ls -A | LC_ALL=C sort ) > "$WORK/dirlist"
  printf 'rc=%s\n' "$2" >> "$WORK/dirlist"
  ART="$WORK/dirlist"
}
# CASE 87's cwd: a STALE targets file for a SPACED plan name, plus a bystander
# named `my` -- the first word of that name, which is what an unquoted
# expansion would hand to `rm`. scripts/approve.sh:115 is the only `rm -f
# "$TARGETS_FILE"` that runs on the SUCCESS path, so its damage is visible in
# a run that otherwise ends rc=0.
replay_stale_spaced() {
  rm -rf "$WORK/stalesp"; mkdir -p "$WORK/stalesp"
  printf 'execution:\n  humanInteraction: true\n' > "$WORK/stalesp/approve_ci.yaml"
  : > "$WORK/stalesp/my plan.tfplan"
  printf 'module.OLD.azurerm_resource_group.stale\n' > "$WORK/stalesp/my plan.tfplan.targets"
  printf 'bystander\n' > "$WORK/stalesp/my"
  ( cd "$WORK/stalesp" && PLAN_JSON="$(cat "$DATA/approve_plan_partial.json")" \
      LC_ALL=C INPUT=approve_ci.yaml \
      python3 -I "$DRIVER" --answer y --answer n --answer a -- \
      bash "${MUT_APPROVE:-$APPROVE}" --partial "my plan.tfplan" >"$WORK/out" 2>&1 )
  dirlist "$WORK/stalesp" "$?"
}
# CASE 88's cwd: the U8 destroy/replace NOTICE (scripts/approve.sh:617-628)
# reached with a SPACED plan name. `n,n,y,n` over approve_plan_walk.json
# approves exactly the `delete` row and skips the rest, which enters the
# notice block and then goes on to write the targets file.
# IT IS NOT "THE ONLY COMBINATION THAT ENTERS THAT BRANCH", WHICH IS WHAT THIS
# COMMENT SAID FOR ONE ROUND (R48-F1). THE CORRECTION THAT REPLACED IT NAMED
# EXACTLY TWO CASES AND WAS ITSELF INCOMPLETE (R49-F3) -- the same defect one
# level down, spelled out rather than quietly widened, because a correction
# that is wrong the same way as what it corrects is the pattern to break.
# SEVEN existing cases GOLDEN the refusal -- "golden", not "enter": entering
# is a larger set, counted further down. Derived with the SAME glob the gate
# uses, on ONE line so it pastes:
#   grep -l 'the approved set includes a destroy or a replace' tests/data/approve_*.expected
# -> 7 goldens, consumed by CASES 13, 15, 17, 18, 64, 68 and 76; every one of
# those replays passes `--partial tfplan`; six golden $WORK/out and CASE 76
# goldens $WORK/err. GATED by EXPECT_610_GOLDENS in CASE 21, which counts
# those GOLDENS -- not cases, and the distinction is not pedantry: a sentence
# here once said "the CASE count is 8 AND gated by EXPECT_610_GOLDENS" when
# the gate held 7 goldens (R55-F1).
# CASE 88 IS NOT AN EIGHTH SUCH CASE. Its golden,
# tests/data/approve_spaced_u8_dir.expected, is a DIRLIST of FIVE lines
# (approve_ci.yaml, my, my plan.tfplan, my plan.tfplan.targets, rc=0) carrying
# ZERO occurrences of the notice text, which is exactly why the grep above
# does not find it. R-58 INVERTED what it contributes: it used to be the only
# artefact that could see the refusal's CLEANUP, and now it is the only one
# that can see the WRITE -- a file's existence leaves no trace in a stream
# either way, which is why a dirlist and not a transcript.
# THE DIRLIST IS SUFFICIENT HERE, NOT UNIQUELY CAPABLE (R56-F2) -- `golden()`
# diffs whatever path $ART names, and this suite already points $ART at plain
# files (replay_targets, replay_bstgt), so $ART="$WORK/u8sp/my" would observe
# the same deletion. The claim "the only thing that can observe it" was an
# over-claim of the exact class this file retracted at R48-F1 and again in the
# `dirlist is sufficient here, not uniquely capable` note further down -- cited
# by ANCHOR, because the line number first written here (`:3665`) had already
# gone stale by the 31 lines this very round cut, landing on an unrelated
# `mut` call (R57-F2), THIRTEEN lines above the sentence in this same block
# that bans line numbers for exactly that reason.
# A LARGER SET HAS RUNS *ENTERING* THE BRANCH: the seven above, plus CASE 19
# (whose mutation harness drives these same replays) and CASE 88. The COUNT is
# deliberately not stated (R57-F6): it was the one figure here with neither a
# gate nor a recipe, and an ungated number in this paragraph has a five-round
# record. The membership is the useful part and is listed, so a reader can
# count it if they need to -- which is a derivation, not a claim.
#   (1) CALL SITES naming a :610-entering replay = 17, split 10 `mut` +
#       7 `o27_mut`. ALL THREE FIGURES ARE GATED AND EACH IS DERIVED
#       INDEPENDENTLY -- EXPECT_610_SITES, EXPECT_610_PLAIN, EXPECT_610_O27 --
#       because "one constant is enough, 17 minus this one gives the other"
#       was derivation BY SUBTRACTION (R56-F5), the practice this paragraph
#       deletes other figures for. The eight replays are replay_pdestroy
#       pdest_a cmp_repl cmp_del bsdest ctrldest erru8 u8_spaced.
#       CONTINUATION LINES MUST BE JOINED FIRST: a LINE-ANCHORED grep gets 16,
#       dropping the `mut` nested inside the command substitution
#       `O27_MUT="$( mut ... )"` -- cited by ANCHOR TEXT, because every line
#       number ever printed for that site went stale inside a SINGLE round.
#       THE GATE ALSO STRIPS COMMENTS FIRST and this recipe does not, so they
#       are the same pipeline only up to that step (R56-F3: "runs this exact
#       pipeline" stopped being true the round comment-stripping was added).
#       They agree today because the one comment line matching the first grep
#       does not name a replay. Pastes as-is, returns 17:
#         sed -e :a -e '/\\$/N;s/\\\n//;ta' tests/test_o08_golden.sh | grep -E '(^|[^A-Za-z0-9_])(o27_)?mut +"' | grep -cE 'replay_(pdestroy|pdest_a|cmp_repl|cmp_del|bsdest|ctrldest|erru8|u8_spaced)([^A-Za-z0-9_]|$)'
#       Swap the first grep for '^[[:space:]]*(o27_)?mut +"' to reproduce 16.
#       (Labelled (1) and (2). They were (a) and (d), with (b) and (c) deleted
#       two rounds ago and never renumbered, so the block read as though two
#       items were missing -- R57-F6.)
#   (2) WHOLE-SUITE RUNS THAT ENTER :610 = 23. MEASURED, NOT ADDED, and that
#       distinction IS the finding (R53-F1): 20 + 7 = 27 assumed every replay
#       execution enters the branch, and FOUR cannot -- the two mutants that
#       DELETE the destructive append and the two that stop the classifier
#       recognising *replace* and *delete* compounds leave
#       $APPROVED_DESTRUCTIVE empty on their MUTATED run, so each contributes
#       its precheck and nothing more.
#       UNGATED BY CHOICE: measuring it needs a modified copy of approve.sh
#       and a second whole-suite run, which would gate the HARNESS, not the
#       code. THE INSTRUMENT, which is the only reason to believe 23 -- copy
#       the tree, then APPEND to scripts/approve.sh line 610, keeping it ONE
#       line so every line-numbered sed in this file still lands:
#         { [ -n "${C610:-}" ] && printf '%s\t%s\n' "$0" "$PWD" >> "$C610"; } 2>/dev/null || true;
#       then, PER RUN -- the truncation is NOT optional, because the probe
#       APPENDS and three runs into one file read 23, 46, 69:
#         rm -f /tmp/c610; C610=/tmp/c610 bash <mirror>/tests/test_o08_golden.sh; wc -l < /tmp/c610
#       Three runs: 23 each, byte-identical once $WORK is normalised, splitting
#       18 pristine (7 case-level + 10 prechecks + 1 bare) and 5 mutated. The
#       suite still reports CASE 23's full gated tally under the probe, which
#       is what makes this a measurement OF THIS SUITE rather than of a
#       modified one.
# THE HISTORY IS NOT KEPT HERE (R56-F8). Figures in this paragraph were wrong
# in five consecutive rounds, and the blow-by-blow -- which figure, which
# round, which correction was itself wrong -- is recorded in tracker-status.md,
# which is the committed record. This comment had grown to carry both, while
# itself arguing that A COMMENT IS NOT AN ARCHIVE; keeping the archive after
# writing that sentence was the monument the rule was aimed at. What survives
# here is what a maintainer needs: which figures are gated, which are not, and
# how to reproduce each.
# THE SUFFICIENT CONDITION THIS COMMENT ALSO STATED IS FALSE (R49-F2). It read
# "any answer set approving the delete while rejecting at least one row under
# --partial enters it". Measured with this suite's own tests/data/pty_drive.py
# over approve_plan_walk.json, whose rows are create/update/DELETE/create:
#   n,n,y + EOF -> `approve: FAILED -- there is nobody left to ask`  (:537)
#   n,n,y,q     -> `approve: QUIT -- nothing will be applied.`       (:550)
# Both approve the delete, both reject a row, and NEITHER reaches :610 -- the
# q transcript carries zero U8 refusals. The walk must COMPLETE.
# THE ADJACENT CLAIM -- that CASE 84's `y,n,a` never does -- IS TRUE FOR A
# REASON THIS COMMENT HAD WRONG. It is not the answers: approve_plan_partial
# .json HAS NO DESTRUCTIVE ROW AT ALL, so no answer string over that fixture
# could reach :610. Derived from the fixture, not from the walk:
#   python3 -c "import json;d=json.load(open('tests/data/approve_plan_partial.json'));print(sorted({tuple(r['change']['actions']) for r in d['resource_changes']}))"
#   -> [('create',), ('update',)]
# AND THE REAL REASON :619 WAS RESIDUE IS THE ONE THE dirlist PARAGRAPH GIVES,
# not reachability: all SEVEN cases above reach that line on every run and not
# one can SEE the unquoting, because every one of them names its plan `tfplan`
# -- no space, so the unquoted expansion stays a single word -- and every one
# goldens a transcript. A site can be executed by SEVEN existing cases and
# still be untested. Reachability is not coverage; the ARTEFACT decides what a
# case is able to observe.
replay_u8_spaced() {
  rm -rf "$WORK/u8sp"; mkdir -p "$WORK/u8sp"
  printf 'execution:\n  humanInteraction: true\n' > "$WORK/u8sp/approve_ci.yaml"
  : > "$WORK/u8sp/my plan.tfplan"
  printf 'bystander\n' > "$WORK/u8sp/my"
  ( cd "$WORK/u8sp" && PLAN_JSON="$(cat "$DATA/approve_plan_walk.json")" \
      LC_ALL=C INPUT=approve_ci.yaml \
      python3 -I "$DRIVER" --answer n --answer n --answer y --answer n -- \
      bash "${MUT_APPROVE:-$APPROVE}" --partial "my plan.tfplan" >"$WORK/out" 2>&1 )
  dirlist "$WORK/u8sp" "$?"
}
# CASE 89's cwd: the WRITE-FAILURE cleanup (scripts/approve.sh:630-633). The
# plan sits in a mode-555 SUBDIRECTORY while the cwd stays writable, so the
# `printf > "$TARGETS_FILE"` at :623 fails while the bystander is creatable --
# a shape no read-only-cwd fixture can produce, because in those the bystander
# could not be planted either. The bystander is named `plan.tfplan.targets`:
# with the plan at `sub/my plan.tfplan`, an unquoted expansion is
# `rm -f sub/my plan.tfplan.targets` and the second word names it exactly.
# ROUND 20 ADJUDICATED THIS SITE "UNREACHABLE in this harness and arguably
# anywhere ... there is nothing to clean up", and round 47 falsified the
# argument by building the cwd: the unquoted command does not clean up
# nothing, it cleans up the WRONG THING.
replay_wrfail_spaced() {
  rm -rf "$WORK/wrsp"; mkdir -p "$WORK/wrsp/sub"
  printf 'execution:\n  humanInteraction: true\n' > "$WORK/wrsp/approve_ci.yaml"
  : > "$WORK/wrsp/sub/my plan.tfplan"
  printf 'bystander\n' > "$WORK/wrsp/plan.tfplan.targets"
  chmod 555 "$WORK/wrsp/sub"
  ( cd "$WORK/wrsp" && PLAN_JSON="$(cat "$DATA/approve_plan_partial.json")" \
      LC_ALL=C INPUT=approve_ci.yaml \
      python3 -I "$DRIVER" --answer y --answer n --answer a -- \
      bash "${MUT_APPROVE:-$APPROVE}" --partial "sub/my plan.tfplan" >"$WORK/out" 2>&1 )
  local rc=$?
  chmod 755 "$WORK/wrsp/sub"
  dirlist "$WORK/wrsp" "$rc"
}
replay_spacetgt() { run_pty   "$DATA/approve_plan_space.json" 'y,n' --partial tfplan;  ART="$WORK/cwd/tfplan.targets"; }
replay_errquit()  { run_pty_err     "$DATA/approve_plan_walk.json" 'x,q'      tfplan;           ART="$WORK/err"; }
replay_errnone()  { run_pty_err     "$DATA/approve_plan_walk.json" 'n,n,n,n'  tfplan;           ART="$WORK/err"; }
replay_errabort() { run_pty_err     "$DATA/approve_plan_walk.json" 'y,n,n,n'  tfplan;           ART="$WORK/err"; }
replay_erru8()    { run_pty_err     "$DATA/approve_plan_walk.json" 'n,a'      --partial tfplan; ART="$WORK/err"; }
replay_errnobody(){ run_pty_eof_err "$DATA/approve_plan_walk.json" 'y'        tfplan;           ART="$WORK/err"; }

# $5 is OPTIONAL and exists for ONE reason, named by the round-4 reviewer: a
# POSITIONAL sed anchor can start deleting the WRONG line and still score
# CAUGHT. `cmp -s` below detects "changed nothing"; it cannot detect "changed
# something else". Where a mutant is addressed by context rather than by its
# own text, $5 names a predicate that must hold of the MUTATED COPY, so the
# mutant has to prove it landed where its label says before its verdict counts.
mut() { # $1 = label, $2 = sed program, $3 = replay function, $4 = golden basename, $5 = site anchor ERE, $6 = optional postcondition fn, $7 = expected removed anchor lines (default 1)
  if [ "$MUT_CONTROL" -ne 1 ]; then bad "CASE 19 ($1): skipped — the control failed"; return; fi
  cp "$APPROVE" "$MUT_SRC"
  if ! sed -i "$2" "$MUT_SRC"; then bad "CASE 19 ($1): sed refused the mutation"; return; fi
  # A MUTATION THAT CHANGED NOTHING IS A DEAD TEST, not a passing one: the
  # anchors below are literal text in scripts/approve.sh and drift when it is
  # edited, so a silent no-match would quietly retire this whole sweep.
  if cmp -s "$APPROVE" "$MUT_SRC"; then bad "CASE 19 ($1): the mutation matched nothing in approve.sh"; return; fi
  # DOOR TWENTY-ONE (round 29): A MUTANT THAT DOES NOT PARSE EARNS A FREE
  # CAUGHT FROM EVERY GOLDEN. If the mutated script is not valid bash, the
  # replay produces a syntax error instead of a rendering, so the output
  # differs from the golden and the mutant scores CAUGHT -- while the site
  # the label names contributed NOTHING beyond being somewhere to drop an
  # unbalanced construct. That is this file's own definition of a worthless
  # verdict, and it applies to EVERY golden at once rather than to one.
  # MEASURED, and the measurement corrected the report that prompted it.
  # The shape round 29 cited (` (` appended after a command word) is in fact
  # REFUSED -- `budget:unbalanced-quote`, because that edit also strands a
  # quote -- so the first probe reproduced nothing. Walking the family found
  # two shapes that DO get through, both budget-neutral SAME-POSITION swaps
  # that delete a structural keyword:
  #     `s/^  esac$/  true/`  -> parses=NO, hunks_rc=0 reason=locality
  #     `120s/^fi$/true/`     -> parses=NO, hunks_rc=0 reason=locality
  # End-to-end with the second one re-aimed into a shipped mut call, the
  # suite printed **165 passed, 0 failed** and `CASE 19 (...): approve_walk
  # .expected rejects it` -- a golden certifying a script that never executed
  # a single line. `esac`/`fi`/`done` -> `true` is one command position
  # either way, introduces no effective word, no separator, no `$(`, no
  # statement and no continuation, so NOTHING in the budget can see it: the
  # budget reasons about TOKENS, and this is a change of GRAMMAR.
  # THE CHEAP, TOTAL ANSWER IS TO ASK BASH. `bash -n` is the only thing here
  # that parses rather than counts, and it closes the whole family at once --
  # including the shapes neither this round nor its reviewer thought of.
  # IT DOES NOT SUBSUME DOOR TWENTY, and that is why both exist: a spliced
  # line continuation parses perfectly and is still an injection.
  if ! bash -n "$MUT_SRC" 2>/dev/null; then
    bad "CASE 19 ($1): the mutant does not PARSE — every golden would 'catch' it for free, so this proves nothing about the site the label names"
    return
  fi
  # THE MUTANT MUST DECLARE ITS SITE, AND THE DECLARATION IS CHECKED. Site
  # declaration was the FOURTH way found through this one oracle in four
  # rounds; round 10 then found a FIFTH, inside this very guard, and the fix
  # for it is the missing -n documented further down. The first three fixes
  # could not see any of this: R5-F3 re-pointed a mutant at another golden
  # (closed by the unmutated-replay precheck), R6-F1 deleted the only mutant
  # on a golden (closed by the runtime ledger), R7-F1 deleted a mutant whose
  # golden carried a second one (closed by EXPECT_MUTANTS). Round 8 then left
  # the label, the replay, the golden AND the count all intact and simply
  # RE-AIMED THE SED at a trivial cosmetic change the same golden also
  # catches: replacing the `:523` destructive-append deletion -- the sole
  # falsifiability evidence for round 2's HIGH -- with a `skipped.` -> 
  # `SKIPPED.` reword printed 46 passed, 0 failed with every CASE 21 check
  # green. The census counts mutants and the ledger names goldens; NEITHER
  # NAMED A MUTATION SITE. So each `mut` now declares one, and the mutation
  # must demonstrably change it.
  if [ -z "${5:-}" ]; then
    bad "CASE 19 ($1): no site anchor declared — a mutant must say where it lands"
    return
  fi
  if ! grep -qE "$5" "$APPROVE"; then
    bad "CASE 19 ($1): the site anchor matches nothing in approve.sh"
    return
  fi
  if diff <(grep -E "$5" "$APPROVE") <(grep -E "$5" "$MUT_SRC") >/dev/null 2>&1; then
    bad "CASE 19 ($1): the mutation left the site its label names UNCHANGED"
    return
  fi
  # AND THE MUTATION MUST BE *LOCAL* TO THE SITE: EVERY DIFF HUNK HAS TO
  # REMOVE AT LEAST ONE ANCHOR-MATCHING LINE. The text check above only asks
  # whether the anchored site changed; it says nothing about what ELSE the sed
  # touched, and round 11 turned that gap into the SIXTH single-argument
  # exploit of this oracle: append ` #` to the anchored line (a shell comment
  # -- behaviour identical, but the matched TEXT changes, so the check above
  # is satisfied) and do the real golden-breaking edit somewhere else
  # entirely. That printed 47 passed, 0 failed with `:523` untested.
  #
  # ONE SIMPLER RULE REMAINS REJECTED, recorded so nobody re-tries it:
  # requiring every CHANGED line on BOTH sides to match refuses 11 of the
  # legitimate mutants -- measured in round 11, when there were 18 of them,
  # and deliberately not restated in the present tense at 21 -- because a
  # reword's NEW line no longer matches its own anchor. A reword and a
  # deletion both REMOVE an anchor line, while an edit elsewhere and a pure
  # insertion do not, which is what makes the removed side the testable one.
  #
  # THE OTHER REJECTED RULE IS NOW THE SHIPPED RULE, and the reversal is
  # recorded rather than quietly swapped. This paragraph used to reject
  # "every REMOVED line must match the anchor" as "defeated by an
  # insertion-only sed (`2i ...` removes nothing)". That defeat CANNOT HAPPEN
  # HERE: hunks_local refuses an `a` hunk outright, on its first test, so a
  # lone insertion never reaches the per-line check at all. The rejection was
  # sound for the rule in isolation and false for the rule as this function
  # composes it -- a justification sentence that was never re-measured against
  # the code beside it. Round 15 measured it: adopting it costs nothing (all
  # 21 mutants still pass, 54/0) and closes the EIGHTH way through.
  if ! hunks_local "$APPROVE" "$MUT_SRC" "$5"; then
    if [ "${HUNKS_REASON%%:*}" = budget ]; then
      # NAME THE CHARACTER. For one round this said only "MORE statement
      # separators", which is FALSE of a per-character refusal where the
      # TOTAL fell: scripts/approve.sh:523's `] && X=` -> `]; X=` drops the
      # total from 3 to 2 while `;` rises 0 -> 1 (R20-F5).
      bad "CASE 19 ($1): the added side carries more '${HUNKS_REASON#budget:}' than the removed side on one line — the statement-separator budget refused it"
    else
      bad "CASE 19 ($1): the mutation ALSO changed lines outside the site its label names"
    fi
    return
  fi
  # AND IT MUST REMOVE THE NUMBER OF ANCHOR LINES ITS LABEL CLAIMS ($7,
  # default 1). Round 12 found the SEVENTH single-argument way through this
  # oracle, in the residual the paragraph below already named as open: for an
  # anchor matching more than one line, hunk locality accepts a sed that lands
  # on ANY of them. Measured: narrowing #5's global sed to `522s/.../.../`
  # left the suite at 47 passed, 0 failed while its label "each approved
  # address" became false and :547 lost its only in-suite mutant. Counting
  # the anchor lines actually removed closes that for the multi-match anchors
  # without constraining the single-match ones, which all declare 1.
  if [ "$HUNKS_REMOVED_ANCHORS" -ne "${7:-1}" ]; then
    bad "CASE 19 ($1): the mutation removed $HUNKS_REMOVED_ANCHORS anchor line(s), not the ${7:-1} its label claims"
    return
  fi
  # THE GREPS ABOVE DELIBERATELY OMIT -n, AND THAT ONE CHARACTER IS THE WHOLE
  # GUARD. This check spent one round comparing `grep -nE` output, which
  # prints LINE NUMBERS: any mutation that inserts or deletes a line ANYWHERE
  # above the anchor shifted every later number and made this diff non-empty
  # WITHOUT TOUCHING THE ANCHORED SITE. Round 10 measured a one-line insert at
  # line 1 defeating 18 of 18 anchors, and turned it into a green exploit by
  # editing ONE argument: `$2` became `5i :` followed by round 8's cosmetic
  # `skipped.` -> `SKIPPED.` reword, while the label, the replay, the golden,
  # the anchor and EXPECT_MUTANTS all stayed as written. That printed 46
  # passed, 0 failed with the `:523` destructive-append deletion -- the sole
  # falsifiability evidence for round 2's HIGH, the one gap here that can
  # destroy infrastructure -- no longer tested at all. Comparing matched TEXT
  # instead of numbered lines refuses the insert on all 18 (measured) while
  # all 18 real mutants still pass.
  #
  # HONEST LIMIT. THIS PARAGRAPH HAS NOW BEEN FALSE TWICE, AND THAT HISTORY IS
  # THE POINT OF KEEPING IT. Round 8 wrote that the residual class needed "a
  # coordinated pair of edits rather than one"; round 10 falsified it with a
  # single-argument exploit. Round 10's replacement said an editor must
  # "re-aim the sed AND rewrite the anchor to match"; round 11 falsified THAT
  # with a single-argument exploit that never touched the anchor. Each time
  # the sentence was corrected it was ALSO corrected in the O-08 row, per
  # R-30, because each time it had been copy-pasted there.
  #
  # So this version states only what is MEASURED, and names what is not:
  #   PROVEN REFUSED (each re-measured against EVERY real mutant, which
  #   still pass): re-pointing a mutant at another golden; deleting a mutant;
  #   deleting a mutant whose golden carries a second one; an undeclared site;
  #   a sed that leaves the declared site unchanged; a line-shifting insert
  #   anywhere above the anchor; a cosmetic edit at the anchored line paired
  #   with the real edit elsewhere; an insertion ALONE in its own hunk, which
  #   removes no line and so can never be local to any anchor -- NOT an
  #   insertion "anywhere", which this list claimed until round 16 walked
  #   through the gap by bundling one into a `c` hunk (door nine, closed by
  #   the added-side length rule above); and -- closed by round 12 --
  #   a sed that lands on a DIFFERENT anchor-matching line than the one its
  #   label means, which the removed-anchor-line count above now refuses;
  #   and -- closed by round 15 -- a PAIR of edits inside ONE hunk, an
  #   equivalent one ON the anchor and the real one on a NON-anchor line
  #   beside it, which "at least one anchor line per hunk" scored as local.
  #   THAT LAST ONE WAS NOT LISTED HERE AT ALL, which is the point: the
  #   round-12 count was described as closing the multi-match residue and it
  #   did, but nothing here had ever asked what the OTHER lines in a hunk
  #   were. Measured both ways -- the pair printed 54 passed, 0 failed, and
  #   the anchored half ALONE prints 51 passed, 3 failed, so the site the
  #   label named contributed nothing to the verdict it earned.
  #   THE ROUND-12 ENTRY WAS LISTED HERE AS STILL OPEN AND WAS THEN EXPLOITED, in
  #   the one round that went looking: narrowing #5's global sed to `522s/`
  #   printed 47 passed, 0 failed. It is recorded as closed only because the
  #   exploit was re-run against the fix and now prints 44 passed, 3 failed.
  #   STILL OPEN, and deliberately not described as small: a COORDINATED edit
  #   of the sed and the anchor together -- the anchor is a declarative
  #   argument, not a derivation, so nothing here can tell a re-aimed pair
  #   from an honest one. The count added in round 12 does not touch this:
  #   an editor who rewrites the anchor can rewrite the count beside it.
  # A human reading the `mut` diff is the accepted control. TEN rounds have
  # now each closed one door into this oracle while the declarative class
  # stayed open, and round 12 -- the first aimed AWAY from this oracle, at the
  # 26 decisions before the tty gate -- found three untested guards there and
  # zero defects here. THAT WAS READ HERE AS EVIDENCE FOR SPENDING THE NEXT
  # ROUND'S BUDGET ELSEWHERE, and this comment said so in as many words, and
  # round 15 then spent part of its budget here anyway and found the eighth
  # door. A round that finds nothing is evidence about THAT round, never a
  # licence to stop looking -- the inference, not the measurement, was the
  # mistake. No version of this comment should ever read as though the
  # declarative class were closed, or as though the enumeration above were
  # complete: it lists what has been MEASURED, and door eight was absent from
  # it until the round that walked through it.
  if [ -n "${6:-}" ] && ! "$6" "$MUT_SRC"; then
    bad "CASE 19 ($1): the mutation landed somewhere other than where this case claims"
    return
  fi
  # THE MUTANT MUST BE POINTED AT THE GOLDEN ITS REPLAY ACTUALLY PRODUCES,
  # and that is checked here rather than assumed. The round-5 reviewer
  # re-pointed one `mut` call at a DIFFERENT golden -- a one-word edit -- and
  # the suite stayed at full marks: the re-pointed mutant "caught" a golden it
  # was never meant to test (two unrelated transcripts differ for free), while
  # the golden it abandoned silently lost its only falsifiability evidence.
  # That is the vacuous-pass defect the CASE 19 control was built for, coming
  # back in through a door the control does not watch: the control proves the
  # goldens match the REAL script, not that each mutant is aimed at the right
  # one. So before a mutation is scored, the UNMUTATED replay must reproduce
  # this golden exactly. A mis-pointed mutant now fails loudly here instead of
  # passing for the wrong reason.
  "$3"
  if ! diff -q "$DATA/$4" "$ART" >/dev/null 2>&1; then
    bad "CASE 19 ($1): the UNMUTATED replay does not produce tests/data/$4 — this mutant is aimed at the wrong golden"
    return
  fi
  MUT_APPROVE="$MUT_SRC" "$3"
  if diff -q "$DATA/$4" "$ART" >/dev/null 2>&1; then
    bad "CASE 19 ($1): tests/data/$4 still MATCHED a mutated renderer"
  else
    ok "CASE 19 ($1): tests/data/$4 rejects it"
    printf '%s\n' "$4" >> "$WORK/mut_proven"
  fi
  unset MUT_APPROVE
}

mut "pure no-op rows are no longer dropped" \
    's/select($a != \["no-op"\]/select(($a != ["no-op"] or true)/' \
    replay_render approve_render_stdout.expected \
    'select\(\$a != \["no-op"\]'
mut "the non-tty refusal goes to STDOUT instead of stderr" \
    '/stdin is not a terminal, so there is nobody to ask/s/ >&2$//' \
    replay_stderr approve_render_stderr.expected \
    'nobody to ask'
mut "a skipped item is announced differently" \
    's/echo "        skipped\."/echo "        SKIPPED."/' \
    replay_walk approve_walk.expected \
    'skipped\.'
mut "the -target lines gain a second hyphen" \
    's/echo "    -target=\$_l"/echo "    --target=$_l"/' \
    replay_partial approve_partial.expected \
    '\-target=\$_l'
mut "each approved address gains a trailing space" \
    's/\${_addr}\${NL}"/${_addr} ${NL}"/g' \
    replay_targets approve_partial_targets.expected \
    '\$\{_addr\}\$\{NL\}' '' 6
mut "the stale-targets refusal is disarmed" \
    's/^if \[ -e "\$TARGETS_FILE" \]; then/if false; then/' \
    replay_stale approve_stale_targets.expected \
    '^if \[ -e "\$TARGETS_FILE" \]; then'
# THE THREE `>&2` SITES CASES 73-77 DID NOT REACH (R40-F5, figures corrected
# at R41-F1). CASES 73-77 did not reach every site round 39 found, and my own
# comment then read as though they had; the two counts that sentence used were
# BOTH off by one, because round 40 corrected the wording without re-deriving
# the base. The live, derived census lives beside `run_pty_err` and says 41 of
# 43 caught, 2 unreachable. These are the remaining three. :629 and :630
# are NOT here and are NOT closed: they are the empty-targets-file refusal,
# which `printf '%s' "$APPROVED" > "$TARGETS_FILE"` cannot reach -- a
# successful write of a non-empty string cannot leave the file empty -- so
# they are UNREACHABLE from this suite, not merely untested.
mut "the stale-targets refusal headline goes to STDOUT instead of stderr" \
    '117s/ >&2$//' \
    replay_stale_err approve_err_stale.expected \
    'a stale \$TARGETS_FILE could not be removed'
mut "the stale-targets refusal's second line goes to STDOUT instead of stderr" \
    '118s/ >&2$//' \
    replay_stale_err approve_err_stale.expected \
    'up\.sh would read it and apply the PREVIOUS run'
mut "the unwritable-targets refusal goes to STDOUT instead of stderr" \
    '631s/ >&2$//' \
    replay_ro_targets_err approve_err_rotargets.expected \
    'could not write \$TARGETS_FILE; nothing approved'
# AND THE GLOB-METACHARACTER AXIS AT THE ROW RENDERER (CASE 80, R40-F6).
# The mutant removes `*` from the rendered rows, which is the OBSERVABLE half
# of what unquoting scripts/approve.sh:260 does for real -- that line itself
# is one of the eight `quote_balanced` fails closed on, so it cannot be
# mutated here, and the golden carries the evidence instead.
mut "a glob metacharacter is dropped from the rendered rows" \
    '432s|"\$ROWS"|"${ROWS//\*/}"|' \
    replay_glob approve_glob_render.expected \
    "printf '%s..n' \"\\\$ROWS\"; } | column"
# AND THE SPACE AXIS ON THE FILE up.sh ACTUALLY APPLIES (CASE 81, R40-F7).
# The mutant squeezes the spaces out of $APPROVED on the way to the targets
# file, which is the write CASE 81's golden reads back.
mut "the approved addresses lose their spaces on the way to tfplan.targets" \
    '630s|"\$APPROVED"|"${APPROVED// /}"|' \
    replay_spacetgt approve_space_targets.expected \
    "printf '%s' \"\\\$APPROVED\" > \"\\\$TARGETS_FILE\""
# THE PLAN-FILE-NAME SPACE AXIS AT ITS TWO SITES (CASE 82, R44-F3). Both are
# `"$PLAN_FILE"` expansions and both are REAL, measured one at a time against
# a plan named `my plan.tfplan`:
#   :180  the existence guard -- unquoted it emits
#         `[: my: binary operator expected` and stops guarding.
#   :192  the `show -json` call -- unquoted it hands terraform TWO positional
#         arguments instead of one. This one was invisible until the stub
#         above learned to count its arguments, and that is the finding worth
#         keeping: the first probe scored it EQUIVALENT, and it was the
#         HARNESS lying, not the mutant being harmless.
mut "the saved-plan existence guard loses its quotes, so a plan name with a space breaks it" \
    '180s|"\$PLAN_FILE"|$PLAN_FILE|' \
    replay_spacedplan_err approve_spaced_plan_err.expected \
    'if \[ ! -f "\$PLAN_FILE" \]; then'
mut "the show -json call loses its quotes, so a plan name with a space becomes two arguments" \
    '192s|"\$PLAN_FILE"|$PLAN_FILE|' \
    replay_spacedplan approve_spaced_plan.expected \
    'show -json "\$PLAN_FILE"'
# AND THE VALUE AXIS AT THE SAME TWO SITES (R45-F1). Dropping the quotes is
# only ONE way to get the wrong path to terraform; truncating the value is
# another, and until the stub validated what it was handed, the second was
# invisible -- 225/3 with every failure from this file's own machinery.
mut "the show -json call is handed a TRUNCATED plan path" \
    '192s|"\$PLAN_FILE"|"${PLAN_FILE%% *}"|' \
    replay_spacedplan approve_spaced_plan.expected \
    'show -json "\$PLAN_FILE"'
# AND THE TARGETS FILE DERIVED FROM THAT NAME (R45-F2). The mutant writes
# `my.targets` where up.sh reads `my plan.tfplan.targets` -- measured -- so the
# approved list silently goes to a file nothing applies.
mut "the targets file is derived from a TRUNCATED plan name" \
    '114s|"\${PLAN_FILE}\.targets"|"${PLAN_FILE%% *}.targets"|' \
    replay_spacedpartial approve_spaced_targets.expected \
    'TARGETS_FILE="\$\{PLAN_FILE\}\.targets"'
# AND THE EXISTENCE TEST ON THE SAME DERIVED NAME (R50-F2). THIS AXIS WAS
# MEASURED ONCE BY AN EXTERNAL SWEEP AND SHIPPED NOWHERE, which is the defect
# round 50 named: a coverage fact resting on a one-off log that nothing
# re-runs decays silently under the next refactor, and EXPECT_MUTANTS exists
# precisely because "a number nobody chose cannot notice a subtraction".
# Unquoted, `[ -e $TARGETS_FILE ]` word-splits a spaced name and bash reports
# `[: my: binary operator expected` on fd 2 -- so the catch is on STDERR,
# and CASE 83's golden is what sees it. NOT a "clean-stderr" golden
# (R52-F5): tests/data/approve_spaced_plan_err.expected holds FOUR lines
# of approve.sh's own U7 refusal. CASE 83's own label is the precise one
# -- stderr clean OF SHELL DIAGNOSTICS -- and the mutant is caught by
# ADDING a diagnostic to that expected text, not by dirtying a blank file.
mut "the stale-targets existence test loses its quotes, so a spaced plan name makes it a shell error" \
    '116s|\[ -e "\$TARGETS_FILE" \]|[ -e $TARGETS_FILE ]|' \
    replay_spacedplan_err approve_spaced_plan_err.expected \
    'if \[ -e "\$TARGETS_FILE" \]; then'
# AND THE $INPUT PATH (R45-F3), where the harm is the U7 inversion.
mut "the config-readable test loses its quotes, so an INPUT path with a space breaks U7" \
    '151s|\[ -r "\$INPUT" \]|[ -r $INPUT ]|' \
    replay_spacedinput approve_spaced_input.expected \
    'command -v yq >/dev/null 2>&1 && \[ -r "\$INPUT" \]'
# AND THE EMPTY-TARGETS GUARD (R46-F1). Caught on STDERR, not on the targets
# file -- which is exactly why CASE 84 alone could not close it.
mut "the empty-targets guard loses its quotes and is silently disarmed" \
    '635s|\[ ! -s "\$TARGETS_FILE" \]|[ ! -s $TARGETS_FILE ]|' \
    replay_spacedpartial_err approve_spaced_partial_err.expected \
    'if \[ ! -s "\$TARGETS_FILE" \]; then'
# THE `rm -f "$TARGETS_FILE"` SITES (four when written, three since R-58 took
# the refusal's away), MOST OF WHICH WERE CARRIED AS
# RESIDUE OR AS EQUIVALENT MUTANTS UNTIL ROUND 47 BUILT A cwd THAT REACHES
# THEM (R47-F1, R47-F2). Each is goldened by a DIRECTORY LISTING, because what
# an unquoted `rm` destroys is a file's EXISTENCE and no stream can see that.
# :115 WAS WORSE THAN RESIDUE -- IT WAS SCORED CAUGHT BY A HARNESS ARTEFACT.
# /home/ubuntu/.claude-bg/o08_round39.log:81 records `[71/116] UNQUOTE :115
# CAUGHT (1 failed)`, and round 47 measured what that one failure was: CASE 27,
# a mut-harness self-test whose door fixtures cite approve.sh LINE NUMBERS, so
# any mutation landing on line 115 fails it. NO BEHAVIOURAL GOLDEN FAILED. That
# is R-30's third answer -- harness masking -- wearing a CAUGHT verdict, and it
# is the reason a line-oriented sweep's verdicts are evidence about the sweep
# until a named case backs them.
mut "the stale-targets removal loses its quotes, so a spaced plan name makes it delete a bystander" \
    '115s|rm -f "\$TARGETS_FILE"|rm -f $TARGETS_FILE|' \
    replay_stale_spaced approve_spaced_stale_dir.expected \
    '^rm -f "\$TARGETS_FILE" 2>/dev/null$'
# RE-AIMED AT R-58. This mutant used to unquote the U8 refusal's own
# `rm -f "$TARGETS_FILE"`, and that line went with the refusal. The golden it
# guards did not become meaningless, it INVERTED: after a destructive approval
# with a spaced plan name the directory now contains the targets file instead
# of not containing it, so the mutation that golden detects is the one that
# stops it being written correctly. SAME SED AS THE MUTANT BELOW, character
# for character -- a different REPLAY and a different golden are the whole
# difference, since this is the only mutant that reaches the DESTRUCTIVE path
# with a spaced name. So the census headline counts this one MUTATION twice,
# as two mutants; it buys a second golden's sensitivity proof, not a second
# site, and saying so here is cheaper than a reader deriving it in surprise.
mut "the targets-file redirect loses its quotes on the U8 path, so nothing is written" \
    '630s|> "\$TARGETS_FILE"|> $TARGETS_FILE|' \
    replay_u8_spaced approve_spaced_u8_dir.expected \
    '> "\$TARGETS_FILE"; then$'
mut "the write-failure cleanup loses its quotes and removes a bystander instead" \
    '632s|rm -f "\$TARGETS_FILE"|rm -f $TARGETS_FILE|' \
    replay_wrfail_spaced approve_spaced_wrfail_dir.expected \
    '^  rm -f "\$TARGETS_FILE" 2>/dev/null$' '' 1
# AND THE REDIRECT TARGET THAT WRITE SITS ON (R50-F2), the second axis that
# was swept once and shipped nowhere.
# THE FIRST VERSION OF THIS COMMENT AND ITS LABEL BOTH STATED A HARM THAT
# MEASURABLY DOES NOT OCCUR (R51-F1), which is a claim defect in the only
# shipped code of the round convened to stop claim defects. They said the
# unquoted redirect "sends the approved list to `my`" and "writes the wrong
# file". IT DOES NEITHER. Measured under bash (NOT the interactive zsh, which
# does not word-split an unquoted expansion and so cannot reproduce this at
# all -- the first probe of it was run in the wrong shell and proved nothing):
#   TARGETS_FILE="my plan.tfplan.targets"; printf x > $TARGETS_FILE
#   -> bash: $TARGETS_FILE: ambiguous redirect   rc=1
# bash REFUSES a multi-word redirect target outright, so NOTHING is written
# anywhere: the bystander `my` keeps its original contents and the targets
# file is simply absent. The real harm is therefore a LOUD one -- `printf`
# fails, approve.sh takes its own :623 false branch, prints
# `approve: FAILED -- could not write ...` and exits 1 -- and the golden diff
# is the rc=0 -> rc=1 flip PLUS the missing targets file.
# SO THE "a DIRECTORY artefact AGAIN" PARALLEL WITH :115 IS ALSO WRONG and is
# gone: unlike the `rm` sites, this harm is plainly visible on the transcript,
# and any stdout/stderr golden on replay_stale_spaced would catch it too. The
# dirlist is sufficient here, not uniquely capable. The mutant is still sound
# and the site still load-bearing; only the claim was false.
mut "the targets-file redirect loses its quotes, so a spaced plan name makes it ambiguous and nothing is written" \
    '630s|> "\$TARGETS_FILE"|> $TARGETS_FILE|' \
    replay_stale_spaced approve_spaced_stale_dir.expected \
    '> "\$TARGETS_FILE"; then$'
# AND THE GUARD THAT MAKES THE STUB'S PLAN-FILE IDENTITY CHECK FALSIFIABLE
# (R47-F3). `STUB_READ_PLAN=1` was added in round 46 to stop the stub answering
# for terraform, and NOTHING NEEDED IT: deleting the flag left the suite at
# full marks, because the two `:192` mutants already in this census are refused
# by the stub's argc and `[ -f "$3" ]` guards before the read matters. This
# mutant is the one that needs it -- a wrong but EXISTING path, which both
# earlier guards accept. Remove the flag and this mutant SURVIVES, which is
# what makes the flag a guard rather than decoration (line 127 of this file).
mut "the show -json call is aimed at a DIFFERENT file that happens to exist" \
    '192s|"\$PLAN_FILE"|"approve_ci.yaml"|' \
    replay_spacedplan approve_spaced_plan.expected \
    'show -json "\$PLAN_FILE"'
mut "the renderer exit-status guard is disarmed" \
    's/^if \[ "\$ROWS_RC" -ne 0 \]; then/if false; then/' \
    replay_badrender approve_badrender.expected \
    '^if \[ "\$ROWS_RC" -ne 0 \]; then'
# THE `IFS=` AXIS AT ITS THREE UNCOVERED SITES -- **OF WHICH THIS BLOCK
# CLOSED ONLY TWO** (R37-F2; :558's `IFS=` is closed by CASE 70, not here)
# -- AND THE `:558` `-r` THE
# ROUND-35 ADJUDICATION WROTE OFF (R36-F1, R36-F3). All four swept every
# approve suite clean before CASES 66-68.
# THE SIXTH `read -r` SITE AND THE THIRD `IFS=` SITE (R37-F1, R37-F2). Both
# swept this repo clean; :531's is the only one that fails OPEN.
mut "the answer read loses its -r, so a backslash-escaped keystroke is taken as consent" \
    '531s/IFS= read -r ANS/IFS= read ANS/' \
    replay_bsanswer approve_bsanswer.expected \
    'IFS= read -r ANS'
mut "the approved-count read loses its IFS=, so an all-whitespace address stops counting" \
    '558s/while IFS= read -r _l/while read -r _l/' \
    replay_allctrl approve_allctrl.expected \
    'APPROVED_COUNT=\$\(\(APPROVED_COUNT \+ 1\)\)'
mut "the approved-count read loses its -r, so an odd trailing backslash joins two lines" \
    '558s/read -r _l/read _l/' \
    replay_ctrl approve_ctrl.expected \
    'APPROVED_COUNT=\$\(\(APPROVED_COUNT \+ 1\)\)'
# AND THE SAME ROW READ AIMED AT THE FILE, because CASE 21 is right that a
# golden nobody mutates is not proven: CASE 67's artefact needs its own
# mutant, and `:512`'s `-r` is what carries the odd trailing backslash into
# `$APPROVED` and so into tfplan.targets.
mut "the row read loses its -r, so the targets file loses an odd trailing backslash" \
    '512s/read -r _act _addr _diff/read _act _addr _diff/' \
    replay_ctrltgt approve_ctrl_targets.expected \
    'read -r _act _addr _diff'
mut "the -target list loses its IFS=, so a trailing space is stripped from what the operator is shown" \
    '644s/while IFS= read -r _l/while read -r _l/' \
    replay_ctrl approve_ctrl.expected \
    'echo "    -target=\$_l"'
mut "the U8 destroy list loses its IFS=, so it names a different string from the one approved" \
    '619s/while IFS= read -r _l/while read -r _l/' \
    replay_ctrldest approve_ctrldestroy.expected \
    'echo "    \$_l" >&2'
# THE `-r` ON THE DESTROY-REFUSAL LIST (R35-F1) AND THE `IFS=` ON THE ANSWER
# READ (R35-F3). Both swept all four approve suites clean before their cases.
mut "the destroy-refusal list loses its -r, so backslashes are eaten" \
    '619s/read -r _l/read _l/' \
    replay_bsdest approve_bsdestroy.expected \
    'echo "    \$_l" >&2'
mut "the answer read loses its IFS=, so a stray space is taken as the answer" \
    '531s/if ! IFS= read -r ANS/if ! read -r ANS/' \
    replay_spacey approve_spacey.expected \
    'IFS= read -r ANS'
# THE `-r` ON THE ROW READ (R34-F1). Dropping it is invisible to all four
# approve suites; only a fixture carrying a backslash can see it.
mut "the row read loses its -r, so backslashes are eaten" \
    '512s/read -r _act _addr _diff/read _act _addr _diff/' \
    replay_bslash approve_backslash.expected \
    'read -r _act _addr _diff'
mut "the row read loses its -r, corrupting the targets file up.sh reads" \
    '512s/read -r _act _addr _diff/read _act _addr _diff/' \
    replay_bstgt approve_backslash_targets.expected \
    'read -r _act _addr _diff'
# THE `column`-ABSENT RENDER (R33-F1). Deleting its rows is invisible to every
# other suite in this repo; only CASE 61's byte-for-byte transcript sees it.
# THE ANCHOR IS `\} [|] indent`, NOT `; } | indent` (R34-F3). mut() matches
# anchors with `grep -qE`, so a BARE pipe is ALTERNATION: the anchor as first
# written matched THREE lines -- a comment and the column-PRESENT render at
# :432 -- where the label names only :434.
# THE FIRST CORRECTION WAS ALSO WRONG, which is why the bracket sits on the
# BRACE: `[|] indent` still matches TWO lines, because :432 ends
# `| column -t -s $'\t' | indent` and so carries `| indent` too. Only the `}`
# ADJACENCY separates them -- :432 has `} | column`, :434 has `} | indent`.
# Measured both forms rather than reasoned about: 2 matches, then 1.
# The exploit did NOT reproduce (re-aiming the sed at :432 satisfies the
# widened anchor, but replay_nocol never executes :432, so mut() refuses it
# as "still MATCHED a mutated renderer"), so this was a LATENT weakening and
# not a live door -- recorded as such rather than dressed up as a near miss.
mut "the column-absent render prints no rows at all" \
    's/"\$ROWS"; } | indent/""; } | indent/' \
    replay_nocol approve_nocolumn.expected \
    '\} [|] indent'
mut "the unknown-option refusal hardcodes the option it echoes back" \
    's/unknown option \\"[$]__a\\"/unknown option \\"--partail\\"/' \
    replay_badopt2 approve_badopt2.expected \
    'unknown option'
mut "the unknown-option arm stops matching unknown options" \
    's/^    -\*)/    --neverthisoption)/' \
    replay_badopt approve_badopt.expected \
    '^    -\*\)'
mut "the no-changes message is reworded" \
    's/approve: the plan changes nothing — nothing to approve\./approve: this plan changes nothing./' \
    replay_empty approve_empty.expected \
    'echo "approve: the plan changes nothing'
mut "the output-only message is reworded" \
    's/no resource changes; OUTPUT values change:/no resource changes; outputs change:/' \
    replay_outputs approve_outputs.expected \
    'OUTPUT values change'
mut "the QUIT message is reworded" \
    's/QUIT — nothing will be applied/QUIT: nothing will be applied/' \
    replay_quit approve_quit.expected \
    'QUIT'
mut "the U7 no-op message is reworded" \
    's/nothing to approve here (U7)/nothing to approve (U7)/' \
    replay_u7 approve_u7.expected \
    'nothing to approve here \(U7\)'
mut "the all-approved success line is DELETED" \
    '/approve: approved all \$APPROVED_COUNT item(s)/d' \
    replay_all approve_all.expected \
    'approved all'
# AND THE COUNT INSIDE IT, hardcoded to the value every pre-round-24 fixture
# carried. Aimed at CASE 43's 2-item golden on purpose: against the 4-item
# approve_all.expected this exact sed is an EQUIVALENT MUTANT and survives,
# which is precisely how round 24 found the gap.
mut "the all-approved count is hardcoded" \
    's/approved all \$APPROVED_COUNT item/approved all 4 item/' \
    replay_all2 approve_all_2of2.expected \
    'approved all \$APPROVED_COUNT item'
# AND THE PLAN-SHAPE REFUSAL (CASE 44). Aimed at the `echo` at
# scripts/approve.sh:212 rather than the jq program above it: :204-:211 is
# one of the eight code lines `quote_balanced` now fails closed on, so a
# mutation there is refused by the oracle, not survived by the golden.
mut "the plan-shape refusal is reworded" \
    's/that is not a plan document I can read\./that is not a plan document./' \
    replay_badshape approve_badshape.expected \
    'not a plan document I can read'
# THE TWO REFUSALS ROUND 28 FOUND UNCOVERED (R28-F3). Each is a plain
# rewording of the operator-facing line, which is the mutation a golden is
# supposed to catch and the one a substring oracle would not have.
mut "the non-numeric row-count refusal is reworded" \
    's/the row count is not a number (\[\$ROW_COUNT\])\./the row count is bad./' \
    replay_nanrows approve_nanrows.expected \
    'the row count is not a number'
mut "the unwritable-targets refusal is reworded" \
    's/could not write \$TARGETS_FILE; nothing approved\./the targets file could not be written./' \
    replay_rotgts approve_rotargets.expected \
    'could not write \$TARGETS_FILE'
# THE FOUR ROUND-30 INTERPOLATION MUTANTS (R30-F1..F4). Each hardcodes an
# interpolation to the value its ORIGINAL fixture produces, so it is an
# EQUIVALENT MUTANT against that fixture and is caught only by the new one.
# That is the point: before CASES 54-57 existed, every one of these four
# survived the whole suite.
# AND THE OFF-BY-ONE ITSELF (R22-F4, closed at round 30). Both directions:
# the arithmetic must not drift, and it must not become a literal.
mut "the unanswered-item count is off by one" \
    's/\$((COUNT - IDX + 1))/$((COUNT - IDX))/' \
    replay_nobody approve_nobody.expected \
    'unanswered'
mut "the unanswered-item count is hardcoded" \
    's/\$((COUNT - IDX + 1))/3/' \
    replay_nobody2 approve_nobody2.expected \
    'unanswered'
mut "the bad-answer message hardcodes the answer it echoes back" \
    's/\\"\$ANS\\" is not an answer/\\"x\\" is not an answer/' \
    replay_quitmaybe approve_quit_maybe.expected \
    'is not an answer'
mut "the not-a-number refusal hardcodes the row count it reports" \
    's/(\[\$ROW_COUNT\])/([notanumber])/' \
    replay_nanrows2 approve_nanrows2.expected \
    'the row count is not a number'
mut "the unwritable-targets refusal hardcodes the targets filename" \
    's/could not write \$TARGETS_FILE; nothing approved\./could not write tfplan.targets; nothing approved./' \
    replay_rotgts2 approve_rotargets2.expected \
    'could not write \$TARGETS_FILE'
mut "the PARTIAL summary hardcodes the TOTAL item count" \
    's/of \$COUNT item(s) approved/of 4 item(s) approved/' \
    replay_p1of2 approve_partial_1of2.expected \
    'approve: PARTIAL'
mut "the no-IaC-binary refusal is reworded" \
    's/neither terraform nor tofu is on PATH\./no terraform and no tofu on PATH./' \
    replay_noiac approve_noiac.expected \
    'neither terraform nor tofu is on PATH'
# HARDCODED TO 5, the value every pre-round-25 fixture carried. Aimed at
# CASE 46's golden: against approve_badrender.expected this same sed is an
# EQUIVALENT MUTANT and survives, which is how the gap hid.
mut "the renderer exit status is hardcoded" \
    's/jq exited \$ROWS_RC/jq exited 5/' \
    replay_jq9 approve_badrender9.expected \
    'jq exited \$ROWS_RC'
mut "the approved-by-'a' total is hardcoded" \
    's|\[\$IDX/\$COUNT\] \$_act \$_addr — approved|[$IDX/4] $_act $_addr — approved|' \
    replay_a2 approve_a_2of2.expected \
    'approved by'
mut "the stale-targets refusal names a hardcoded file" \
    's/a stale \$TARGETS_FILE could not be removed/a stale tfplan.targets could not be removed/' \
    replay_stale_named approve_stale_named.expected \
    'a stale \$TARGETS_FILE could not be removed'
mut "the INPUT default points at a different file" \
    's|INPUT="\${INPUT:-inputs/input.example.yaml}"|INPUT="${INPUT:-inputs/input.minimal.yaml}"|' \
    replay_definput approve_default_input.expected \
    'INPUT:-inputs/input.example.yaml'
# ANCHORED ON THE CODE LINE, NOT THE TEXT: `${PLAN_OUT:-tfplan}` also
# appears in a COMMENT a few lines above it that explains the tiers (no
# `file:line` cite here on purpose -- check_refs.py refuses a cite that
# lands on a comment, and it refused this one, correctly),
# so an unanchored sed mutates two lines and mut()'s declared-anchor-count
# guard refuses it -- which is that guard working, caught on first run.
mut "the PLAN_FILE default falls through to a different name" \
    's|^PLAN_FILE="\${PLAN_ARG:-\${PLAN_OUT:-tfplan}}"|PLAN_FILE="${PLAN_ARG:-${PLAN_OUT:-ZZplan}}"|' \
    replay_defplan approve_default_plan.expected \
    '^PLAN_FILE="\$\{PLAN_ARG:-\$\{PLAN_OUT:-tfplan\}\}"'
mut "the approve-all-by-a annotation is reworded" \
    's/— approved by/— auto-approved by/' \
    replay_all_by_a approve_all_by_a.expected \
    'approved by'
mut "the nothing-approved refusal is reworded" \
    's/REFUSED — no items were approved; nothing will be applied\./REFUSED./' \
    replay_none approve_none.expected \
    'no items were approved'
# THE MUTANT BELOW IS THE ROUND-2 FINDING ITSELF, and it is anchored on
# FOUR LEADING SPACES on purpose. The identical statement appears three times
# in scripts/approve.sh -- once in the APPROVE_ALL continuation at four spaces
# of indent, twice inside the `case` arms at eleven. Deleting all three would
# prove far less than it appears to: the `y` and `a` arms are already covered
# by tests/test_o05_prompts.sh, so a sweep that removed every append would be
# caught by a suite that never exercised the branch this case exists for.
# Matching the indent is what makes this mutant name exactly one feed.
mut "the destructive append on the path 'a' opens is DELETED" \
    '/^    \[ "$_destructive" -eq 1 \] && APPROVED_DESTRUCTIVE/d' \
    replay_pdestroy approve_partial_destroy.expected \
    '^    \[ "\$_destructive" -eq 1 \] && APPROVED_DESTRUCTIVE'
# THE MUTANT BELOW ADDRESSES ITS LINE BY CONTEXT, NOT BY INDENT, because
# the `y` arm's append and the `a` arm's are BYTE-IDENTICAL. `{n;d}` deletes
# the line AFTER the `a|A)` arm opens, which is the only one of the two that
# this case's answers reach. Proven to name exactly that one: the sweep
# recorded in CASES 15-16's banner neutered 544 and 548 separately, and only
# 548 moves this golden.
# THE POSTCONDITION IS THE POINT HERE, not belt-and-braces. This anchor says
# "the line after the `a|A)` arm", which is true today and would silently
# become "some other line" the moment anything is inserted between them -- and
# the mutant would still score CAUGHT, because deleting the `y` arm's append
# also breaks a golden. post_m14 refuses that: it requires exactly one feed to
# have gone AND the `y` arm's own append to still be standing.
post_m14() { # $1 = the mutated copy
  [ "$(grep -cE 'APPROVED_DESTRUCTIVE="\$\{APPROVED_DESTRUCTIVE\}' "$1")" -eq 2 ] || return 1
  grep -A1 'y|Y) APPROVED=' "$1" | grep 'APPROVED_DESTRUCTIVE' >/dev/null || return 1
  return 0
}
mut "the destructive append in the 'a' arm ITSELF is DELETED" \
    '/a|A) APPROVE_ALL=1/{n;d}' \
    replay_pdest_a approve_partial_destroy_by_a.expected 'APPROVED_DESTRUCTIVE="\$\{APPROVED_DESTRUCTIVE\}' post_m14
# ---------------------------------------------------------------------------
# CASE 36 — DOCUMENT ORDER, PROVEN OUTSIDE mut() AND SAYING SO. The order
# claim in this file's header had no falsifier until round 19: `| sort` added
# to both output scans left every approve suite green, because every fixture's
# selected keys were already alphabetical.
# IT CANNOT GO THROUGH mut(), AND THAT IS THE BUDGET'S DOCUMENTED COST BITING
# ITS OWN AUTHOR for the second time in two rounds. The mutation ADDS a `|`
# to a jq filter, the statement-separator budget counts `|` without knowing
# jq from bash, and mut() refuses it -- measured: `the added side carries MORE
# statement separators than the removed side`. Rather than weaken the oracle
# for one case, this case does what mut() does MINUS the part that needs
# hunks_local.
# THE RESIDUE STATEMENT HERE NAMED THE WRONG RESIDUE FOR ONE ROUND (R20-F3).
# It said the mutant is outside the ledger and outside EXPECT_MUTANTS, and
# called that "the honest price of the budget". Both halves were wrong.
# WRONG ABOUT THE PRICE: the ledger and the census cost two lines -- the `ok`
# branch now appends to $WORK/mut_proven and EXPECT_MUTANTS counts it, and
# CASE 21's set check is unaffected because it compares SETS. Only mut()'s
# LOCALITY oracle is genuinely unavailable here (R20-F6).
# WRONG ABOUT WHICH CLASS WAS OPEN: with no site-unchanged check and no
# unmutated-replay precheck, round 5's HIGH and round 8's cosmetic re-aim
# were open for this one case -- MEASURED: re-aiming the sed at a cosmetic
# reword of the `no resource changes` message kept the suite at 97 passed, 0
# failed while document order lost its only falsifier. Both guards are now
# here, written out rather than borrowed, and what remains unavailable is
# said plainly: nothing checks that this sed is LOCAL to the site it names,
# because that is hunks_local's job and hunks_local would refuse it.
C36_ANCH='\| \.key \] \| join\(", "\)'
# THE BODY IS A FUNCTION so the two guards above can be PROVEN rather than
# merely present. Round 20's probe measured both of them failing NOTHING when
# removed -- guards added in the same round that criticised mut() for having
# six of exactly that kind, which is why they are pinned here instead of
# being described as covered. It prints its verdict rather than scoring, so a
# self-proof can read the verdict without touching the tallies.
c36_run () { # $1 = sed program  $2 = golden basename
  cp "$APPROVE" "$WORK/c36.sh"
  sed -i "$1" "$WORK/c36.sh"
  if cmp -s "$APPROVE" "$WORK/c36.sh"; then echo "NOOP"; return; fi
  # THE SAME PARSE GATE AS mut()'s (door twenty-one, round 29). CASE 36 runs
  # its own mutations outside mut(), which is exactly why it needs this
  # separately: a guard that lives in one of two parallel paths is absent
  # from the other, and this file has already shipped that mistake once.
  if ! bash -n "$WORK/c36.sh" 2>/dev/null; then echo "NOPARSE"; return; fi
  if diff <(grep -E "$C36_ANCH" "$APPROVE") <(grep -E "$C36_ANCH" "$WORK/c36.sh") >/dev/null 2>&1; then
    echo "SITE-UNCHANGED"; return
  fi
  replay_outputs
  if ! diff -q "$DATA/$2" "$ART" >/dev/null 2>&1; then echo "WRONG-GOLDEN"; return; fi
  MUT_APPROVE="$WORK/c36.sh" replay_outputs
  if diff -q "$DATA/$2" "$ART" >/dev/null 2>&1; then echo "SURVIVED"; else echo "CAUGHT"; fi
}
C36_V="$(c36_run 's/| .key ] | join(", ")/| .key ] | sort | join(", ")/g' approve_outputs.expected)"
case "$C36_V" in
  CAUGHT) ok "CASE 36: sorting the output keys is caught, so document order is pinned"
          printf '%s\n' approve_outputs.expected >> "$WORK/mut_proven" ;;
  *)      bad "CASE 36: document order is not pinned — c36_run said $C36_V" ;;
esac
# AND THE TWO GUARDS, EACH PROVEN BY A MUTATION THAT SHOULD TRIP IT. The
# first is round 8's cosmetic re-aim and the second is round 5's HIGH, which
# is precisely the pair that was open here for one round.
C36_A="$(c36_run 's/approve: no resource changes; OUTPUT values change:/approve: no resource changes; OUTPUTS change:/' approve_outputs.expected)"
[ "$C36_A" = "SITE-UNCHANGED" ] \
  && ok "CASE 36: a sed RE-AIMED away from the jq filter is refused, not scored (round 8's class)" \
  || bad "CASE 36: a re-aimed sed was not refused — c36_run said $C36_A"
C36_B="$(c36_run 's/| .key ] | join(", ")/| .key ] | sort | join(", ")/g' approve_walk.expected)"
[ "$C36_B" = "WRONG-GOLDEN" ] \
  && ok "CASE 36: a case aimed at a golden its replay does not produce is refused (round 5's HIGH)" \
  || bad "CASE 36: a wrong-golden aim was not refused — c36_run said $C36_B"

mut "the targets file stops following the plan's name" \
    's/TARGETS_FILE="${PLAN_FILE}.targets"/TARGETS_FILE="tfplan.targets"/' \
    replay_othertgt approve_partial_targets.expected \
    'TARGETS_FILE="\$\{PLAN_FILE\}\.targets"'
mut "the ABORTED refusal hardcodes the skipped count" \
    's/$((COUNT - APPROVED_COUNT)) item(s) were skipped/1 item(s) were skipped/' \
    replay_abort2 approve_aborted2.expected \
    'item\(s\) were skipped'
mut "the PARTIAL line hardcodes the approved-of-total ratio" \
    's/PARTIAL — $APPROVED_COUNT of $COUNT item/PARTIAL — 3 of 4 item/' \
    replay_p2of4 approve_partial_2of4.expected \
    'PARTIAL — .APPROVED_COUNT of .COUNT'
mut "the missing-plan refusal hardcodes the plan name" \
    's/no saved plan at \\"$PLAN_FILE\\"/no saved plan at \\"tfplan\\"/' \
    replay_absent approve_absent_named.expected \
    'no saved plan at'
mut "the failed-show refusal hardcodes the plan name" \
    "s|'\$IAC show -json \$PLAN_FILE' exited|'\$IAC show -json tfplan' exited|" \
    replay_shownam approve_show_named.expected \
    "show -json \\\$PLAN_FILE' exited"
mut "the tofu fallback is dropped, so an OpenTofu-only host is refused" \
    's/elif command -v tofu >\/dev\/null 2>&1; then IAC="tofu"/elif command -v __no_such_iac__ >\/dev\/null 2>\&1; then IAC="tofu"/' \
    replay_tofu approve_tofu.expected \
    'elif command -v tofu'
# THE MUTATION INVERTS THE TEST RATHER THAN RENAMING THE TOOL. Renaming `jq`
# to a tool that is ALSO absent leaves the guard firing with the same message
# -- an EQUIVALENT MUTANT on this PATH, measured as `still MATCHED` on the
# first attempt. Dropping the `!` makes the guard never fire, which is the
# behaviour the case is about.
mut "the jq guard stops firing, so a jq-less host walks past it" \
    's/if ! command -v jq >\/dev\/null 2>&1; then/if command -v jq >\/dev\/null 2>\&1; then/' \
    replay_nojq approve_nojq.expected \
    'command -v jq'
mut "the QUIT arm stops accepting an uppercase Q" \
    's/      q|Q) echo "approve: QUIT/      q) echo "approve: QUIT/' \
    replay_upperq approve_quit.expected \
    '^      q\|Q\) echo "approve: QUIT'
mut "the APPROVE arm stops accepting an uppercase Y" \
    's/      y|Y) APPROVED=/      y) APPROVED=/' \
    replay_upper approve_walk.expected \
    '^      y\|Y\) APPROVED='
mut "the filter stops typing .change.before, so a scalar crashes it" \
    's/| ((.change.before \/\/ {}) | if type == "object" then . else {} end) as $b/| ((.change.before \/\/ {})) as $b/' \
    replay_odd approve_oddtypes.expected \
    '\.change\.before .. \{\}\) \| if type == "object"'
mut "the filter stops typing .change.after, so a scalar crashes it" \
    's/| ((.change.after  \/\/ {}) | if type == "object" then . else {} end) as $af/| ((.change.after  \/\/ {})) as $af/' \
    replay_odd approve_oddtypes.expected \
    '\.change\.after  .. \{\}\) \| if type == "object"'
mut "the filter stops typing .change.after_unknown, so a scalar crashes it" \
    's/| ((.change.after_unknown \/\/ {}) | if type == "object" then . else {} end) as $au/| ((.change.after_unknown \/\/ {})) as $au/' \
    replay_odd approve_oddtypes.expected \
    '\.change\.after_unknown .. \{\}\) \| if type == "object"'
mut "the WHOLE-PLAN output scan stops defaulting a missing actions key to no-op" \
    '/^OUT_CHANGED_ALL=/,/2>\/dev\/null/ s/select((.value.actions \/\/ \["no-op"\]) != \["no-op"\])/select((.value.actions) != ["no-op"])/' \
    replay_odd approve_oddtypes.expected \
    'select\(\(\.value\.actions .. \["no-op"\]\) != \["no-op"\]\)'
mut "the ZERO-ROW output scan stops defaulting a missing actions key to no-op" \
    '/^  OUT_CHANGED=/,/2>\/dev\/null/ s/select((.value.actions \/\/ \["no-op"\]) != \["no-op"\])/select((.value.actions) != ["no-op"])/' \
    replay_outnoact approve_outputs_noactions.expected \
    'select\(\(\.value\.actions .. \["no-op"\]\) != \["no-op"\]\)'
# THE MUTANT DROPS THE BLANK, which is the direction that matters: if
# approve.sh ever starts filtering blanks itself, up.sh's filter becomes the
# future-proofing this repo twice mistook it for, and the adjudication at
# scripts/approve.sh:635 changes with it. Either way the suite must notice.
# WRITTEN AS AN EQUAL-SEPARATOR EDIT ON PURPOSE. The obvious version of this
# mutant pipes $APPROVED through `grep -v "^$"`, and the statement-separator
# budget REFUSES it -- correctly by its own rule and uselessly in fact, which
# is the budget's known false positive doing real work against its author.
# `${APPROVED#?}` drops the leading newline, which IS the blank row, and adds
# no separator at all.
mut "approve.sh stops writing the leading blank row into the targets file" \
    's/printf .%s. "$APPROVED" > "$TARGETS_FILE"/printf "%s" "${APPROVED#?}" > "$TARGETS_FILE"/' \
    replay_blanktgt approve_blankrow_targets.expected \
    'printf .%s. "\$APPROVED" > "\$TARGETS_FILE"'
mut "an empty 'show -json' stops being named in its own terms" \
    's/if \[ "$SHOW_RC" -ne 0 \] || \[ -z "$SHOW_JSON" \]; then/if [ "$SHOW_RC" -ne 0 ]; then/' \
    replay_emptyshow approve_emptyshow.expected \
    '\[ -z "\$SHOW_JSON" \]'
mut "the LAST positional wins instead of the first" \
    's/\[ -z "$PLAN_ARG" \] && PLAN_ARG="$__a"/PLAN_ARG="$__a"/' \
    replay_second approve_render_stdout.expected \
    '\[ -z "\$PLAN_ARG" \] && PLAN_ARG='
# THE RECURSIVE DESCENT IS THE WHOLE POINT OF THIS ONE: `.` instead of `..`
# reads only the TOP level of each after_unknown value, so a block-list
# attribute whose unknown sits one level down stops being listed. The site
# anchor is the jq filter itself.
mut "the after_unknown scan stops descending into nested values" \
    's/select(any(.value | ..; . == true))/select(any(.value | .; . == true))/' \
    replay_nested approve_nested_unknown.expected \
    'select\(any\(\.value \| \.\.; \. == true\)\)'
# THE TWO MUTANTS BELOW TAKE ONE GLOB ALTERNATIVE EACH, never both, because the
# whole point of CASES 17-18 is that either arm alone was enough to make the
# other look covered.
mut "the classifier stops recognising *replace* compounds" \
    's/delete|replace|\*delete\*|\*replace\*)/delete|replace|*delete*)/' \
    replay_cmp_repl approve_compound_replace.expected \
    'delete\|replace\|\*delete\*\|\*replace\*'
mut "the classifier stops recognising *delete* compounds" \
    's/delete|replace|\*delete\*|\*replace\*)/delete|replace|*replace*)/' \
    replay_cmp_del approve_compound_delete.expected \
    'delete\|replace\|\*delete\*\|\*replace\*'
# THE MUTANT BELOW takes the `-` half of the `changes:` guard, which no fixture in the
# REPO reached until the round-5 reviewer measured it. Every walk fixture gave
# every item an attribute change, so `[ "$_diff" != "-" ]` could be deleted
# and o08/o05/o04/o06/m07 all stayed green. It is a rendering defect, not a
# destroy one -- an item with nothing to show would gain a bare `changes: -`
# line -- but it was on the path this file calls swept, which is why it is
# closed rather than noted. The compound fixture's fifth item is an `import`
# no-op whose before and after are identical, so its CHANGED cell is `-`.
mut "an item with no attribute changes gains a bare 'changes: -' line" \
    's/\[ -n "\$_diff" \] && \[ "\$_diff" != "-" \] && echo/[ -n "$_diff" ] \&\& echo/' \
    replay_cmp_repl approve_compound_replace.expected \
    '\[ "\$_diff" != "-" \]'

# THE `-` PLACEHOLDER IN THE CHANGED COLUMN IS LOAD-BEARING, NOT COSMETIC, and
# this mutant is the only thing in the repo that says so. It exists because of
# a SURVIVOR, not a hunch: the exhaustive decision sweep forced the `:513`
# blank-row guard FALSE and nothing anywhere failed. That guard looks like it
# defends the walk against a row with no action and no address, so a survivor
# reads at first like a coverage gap. It is not one, and the reason is worth a
# test rather than a paragraph: `IFS=$'\t' read` splits on TAB, and TAB is
# IFS *whitespace*, so a run of leading tabs collapses instead of yielding
# empty fields. Measured: "A\t\t-" reads as act="A" addr="-" diff="", and
# "\t\t-" reads as act="-". Both leave `$_act$_addr` NON-EMPTY, so the guard
# cannot fire. The only line that fires it is one that is entirely tabs -- and
# the renderer cannot emit one, because an empty CHANGED is rendered as "-".
# So the guard is dead code GIVEN the placeholder, and that conditional is the
# whole point: delete the placeholder and the guard comes alive, the row
# collapses to tabs, the item vanishes from the walk and the table body goes
# blank. That is what this mutation does and what the golden below rejects.
# Without it, "equivalent mutant" would rest on an argument instead of an
# oracle, which is the exact move R-30 forbids.
mut "the empty-CHANGED placeholder is dropped, collapsing the row to tabs" \
    's/\\(if $diff == "" then "-" else $diff end)/\\($diff)/' \
    replay_blank approve_blankrow.expected \
    'if \$diff == "" then "-"'

# ROUND 39's MUTANTS. FIVE OF THEM MOVE A REFUSAL FROM STDERR TO STDOUT, which
# every suite in this tree failed to notice until now: the merged pty
# transcript cannot see the move, and these refusals are pty-only. TWO unquote
# a `$SHOW_JSON` expansion, which word-splits the plan document and silently
# rewrites any string value containing a space.
mut "the QUIT refusal goes to STDOUT instead of stderr" \
    '/approve: QUIT/s/ >&2;/;/' \
    replay_errquit approve_err_quit.expected \
    'approve: QUIT'
mut "the no-items REFUSED goes to STDOUT instead of stderr" \
    '/no items were approved/s/ >&2$//' \
    replay_errnone approve_err_none.expected \
    'no items were approved'
mut "the ABORTED refusal goes to STDOUT instead of stderr" \
    '/were skipped and/s/ >&2$//' \
    replay_errabort approve_err_aborted.expected \
    'were skipped and'
mut "the U8 --partial NOTICE goes to STDOUT instead of stderr" \
    '/the approved set includes a destroy/s/ >&2$//' \
    replay_erru8 approve_err_u8.expected \
    'the approved set includes a destroy'
mut "the nobody-left-to-ask refusal goes to STDOUT instead of stderr" \
    '/nobody left to ask/s/ >&2$//' \
    replay_errnobody approve_err_nobody.expected \
    'nobody left to ask'
mut "the whole-plan output summary squeezes spaces out of its value" \
    '/OUTPUT values also change/s|\$OUT_CHANGED_ALL|${OUT_CHANGED_ALL// /}|' \
    replay_space approve_space_render.expected \
    'OUTPUT values also change'
mut "the no-resource-rows output summary squeezes spaces out of its value" \
    '/no resource changes; OUTPUT values change/s|\$OUT_CHANGED|${OUT_CHANGED// /}|' \
    replay_spaceout approve_space_outputs.expected \
    'no resource changes; OUTPUT values change'

# ---------------------------------------------------------------------------
# CASE 20 — THE DRIVER ITSELF IS PROVEN, not assumed. EVERY PTY CASE reads
# transcripts through tests/data/pty_drive.py, and a driver that silently
# produced an EMPTY transcript would have been blessed into the goldens and
# then matched forever. Its --selftest pins the properties those goldens rest
# on -- the child sees a tty, nothing is echoed, no CR reaches the transcript,
# the child's own exit status is returned, ANSWERS ARE FED ONE PROMPT AT A
# TIME (the one that makes the interleaving causal rather than lucky, and the
# one this sentence omitted while calling itself a list of four), and a
# timeout is distinguishable from a child that genuinely exits 99 -- against
# known /bin/sh commands rather than against approve.sh, so it cannot be
# satisfied by the same bug on both sides. The number of checks is asserted
# below rather than named here.
# THE COUNT IS ASSERTED, NOT PRINTED. It used to be interpolated into the PASS
# text and checked by nobody, so DELETING checks from the driver's selftest
# left this case green while announcing a smaller number -- the round-2
# reviewer removed three, including the two the walk goldens most depend on,
# and this suite still scored full marks and printed "(5 checks)". A number
# that appears in output but gates nothing is decoration; EXPECT_CHECKS makes
# it an oracle, and a driver that grows a check fails here until the figure is
# re-derived deliberately.
EXPECT_CHECKS=15
if SELFTEST_OUT="$(python3 -I "$DRIVER" --selftest 2>&1)"; then
  GOT_CHECKS="$(printf '%s' "$SELFTEST_OUT" | grep -cE '^PASS')"
  if [ "$GOT_CHECKS" -eq "$EXPECT_CHECKS" ]; then
    ok "CASE 20: pty_drive.py --selftest passes, all $EXPECT_CHECKS checks"
  else
    bad "CASE 20: pty_drive.py --selftest passed but ran $GOT_CHECKS checks, not $EXPECT_CHECKS"
    printf '%s\n' "$SELFTEST_OUT"
  fi
else
  bad "CASE 20: pty_drive.py --selftest FAILED"
  printf '%s\n' "$SELFTEST_OUT"
fi

# ---------------------------------------------------------------------------
# CASE 21 — THE SUITE'S OWN ENUMERATIVE CLAIMS ARE DERIVED, NOT TYPED.
# This case exists because of a MEASURED pattern, not a worry. Over four
# adversarial rounds, the single most repeated defect in this file was not a
# missing assertion: it was a sentence that counted something and stopped
# being true when the thing it counted changed. "nine pty cases" (stale three
# rounds running), "CASES 3-8 and 10-12" (corrected, then re-staled by the
# next fix in the same commit), "the four properties" (six), "CASE 14 joins
# the control" (14 and 16), "0, NOT 14" (16), "43 cases" (44 banners). Every
# one was caught by a human reading carefully, which is exactly the resource
# this repo keeps proving does not scale.
#
# So the enumerations that remain are CHECKED AGAINST THE CODE THAT PRODUCES
# THEM, on the same principle as EXPECT_CHECKS in CASE 20 -- a number that
# appears in output but gates nothing is decoration. What cannot be derived
# was DELETED rather than left to rot: several sentences above now say "every
# pty case" instead of a figure, because the honest options are a derived
# number or no number, never a typed one.
#
# THIS CASE CANNOT CATCH EVERYTHING AND SAYS SO: it pins the counts that have
# actually gone stale here. A prose claim about BEHAVIOUR -- "this golden
# cannot see X" -- is still only as good as the mutant that tries X, which is
# what CASE 19 is for.
c21_eq() { # $1 = description, $2 = derived, $3 = found-in-file
  if [ "$2" = "$3" ]; then ok "CASE 21: $1 ($2)"; else bad "CASE 21: $1 — code says $2, the file says $3"; fi
}

# (a) the declared case set must equal the banners. check_refs.py enforces this
# too, at commit time; here it also fails the suite, because a contract worth
# having is worth failing on both paths.
N_BANNERS="$(grep -cE '^# CASE [0-9]+ —' "$SELF")"
N_DECL="$(sed -n 's/^# CASES: 1-\([0-9]*\)$/\1/p' "$SELF")"
c21_eq "the declared case set matches the banners" "$N_BANNERS" "$N_DECL"

# (b) one mutant per golden -- AS A SET, not as a count. Counting was the
# round-5 reviewer's way in: re-pointing one `mut` at another golden leaves
# BOTH counts unchanged, so a golden can lose its only mutant while this stays
# green. Comparing the set of goldens on disk against the set of basenames the
# `mut` calls name catches that, and names the offender.
# THE INVARIANT IS "AT LEAST ONE", NOT "EXACTLY ONE", AND THIS CHECK IS WHY
# THAT IS WRITTEN DOWN. The strict 1:1 count was asserted here first and FAILED
# the moment mutant 17 landed -- it targets approve_compound_replace.expected,
# which mutant 15 already targets, because one golden can falsify two different
# code paths. The check was right and the SENTENCE was wrong, so the sentence
# changed rather than the check. What must hold is that no golden is left
# without evidence; a golden carrying two mutants is richer, not broken.
N_GOLD="$(ls "$DATA"/approve_*.expected | wc -l | tr -d ' ')"
# DERIVED FROM WHAT RAN, NOT FROM WHAT IS WRITTEN. This counted `^mut "` call
# sites and compared NAMES greped out of the whole file, and the round-6
# reviewer walked straight through the gap next to the one round 5 closed:
# every golden is named BOTH by a `mut` call and by its own `golden` line, so
# DELETING AN ENTIRE `mut` CALL left both sets identical and degraded the
# count test to `17 >= 17`. Measured: deleting the `*delete*` classifier
# mutant -- the falsifiability evidence for round 4's HIGH -- printed
# "44 passed, 0 failed" AND "every one of the 17 goldens is named by a
# mutant", a FALSE enumerative claim emitted by the oracle built to retire
# false enumerative claims. The ledger closes it at the only place that cannot
# be faked by editing text: `mut` appends a golden's name only after the
# mutated replay has actually been run and the golden has actually rejected
# it. Delete a `mut` call now and its golden is simply absent.
N_MUT="$(wc -l < "$WORK/mut_proven" | tr -d ' ')"
# THE CENSUS IS A DELIBERATE FIGURE, ON THE SAME MODEL AS EXPECT_CHECKS IN
# CASE 20, AND IT IS HERE BECAUSE THE LEDGER ALONE WAS NOT ENOUGH. The
# runtime ledger added last round is keyed on the GOLDEN, so it catches
# deleting the ONLY mutant aimed at a golden -- and silently permits deleting
# any mutant whose golden carries a second one. Round 7 measured it: deleting
# the `changes: -` mutant, which is the falsifiability evidence for round 5's
# REAL GAP at scripts/approve.sh:528, printed "44 passed, 0 failed" with
# "every one of the 17 goldens was PROVEN to reject a mutant" still PASSING,
# because approve_compound_replace.expected still had the other one. Three
# rounds have now found three different ways through this same oracle
# (R5-F3 re-pointed a mutant, R6-F1 deleted a singleton, R7-F1 deleted a
# duplicate), and the lesson is that a purely DERIVED check cannot tell "17 is
# correct" from "someone removed one": both sides move together. A number
# nobody chose cannot notice a subtraction, so the choice is written down.
# Raising this figure must be a deliberate act with a mutant to show for it.
EXPECT_MUTANTS=92
c21_eq "the mutant census is the one this suite was built with" "$N_MUT" "$EXPECT_MUTANTS"
[ "$N_MUT" -ge "$N_GOLD" ] \
  && ok "CASE 21: PROVEN mutants ($N_MUT) are at least as many as goldens ($N_GOLD)" \
  || bad "CASE 21: $N_MUT PROVEN mutant(s) cannot cover $N_GOLD golden(s)"
GOLD_SET="$(ls "$DATA"/approve_*.expected | xargs -n1 basename | sort | tr '\n' ' ')"
MUT_SET="$(sort -u "$WORK/mut_proven" | tr '\n' ' ')"
if [ "$GOLD_SET" = "$MUT_SET" ]; then
  ok "CASE 21: every one of the $N_GOLD goldens was PROVEN to reject a mutant, as a SET not a count"
else
  bad "CASE 21: the golden set and the mutated set differ"
  printf '    on disk : %s\n    mutated : %s\n' "$GOLD_SET" "$MUT_SET"
fi

# (c) every committed golden is actually REFERENCED by a case. A golden no
# case names is dead weight that still passes pre-commit and still looks like
# coverage in a file listing.
UNREF=""
# NAMED BY A CASE MEANS USED BY ONE, NOT MENTIONED BY ONE. A bare grep over
# the whole file counts a golden cited in PROSE as covered, which is exactly
# the gap the rest of CASE 21 exists to close (R21-F6). The scan is therefore
# restricted to the three constructs that actually CONSUME a golden: a
# `golden` assertion, a `mut` call's 4th argument, and CASE 36's c36_run --
# which in practice means: every line of this file that is not a COMMENT.
# A first attempt matched only the lines that OPEN those calls and reported
# all 25 goldens unreferenced, because every one of them is named on a
# CONTINUATION line; stripping comments is both simpler and exactly the
# distinction the finding was about.
# AND THE COMMENTS ARE STRIPPED ONCE, INTO A FILE, rather than per golden in
# a PIPELINE. Doing it as a pipeline cost a red run: this suite sets
# `pipefail`, and `grep -q` exits the moment it matches, which SIGPIPEs the
# upstream `grep -v` to 141 and makes the pipeline report FAILURE on exactly
# the goldens that WERE found. It reported all 25 missing.
grep -v '^[[:space:]]*#' "$SELF" > "$WORK/self_nocomments"
for g in "$DATA"/approve_*.expected; do
  b="$(basename "$g")"
  grep -q "$b" "$WORK/self_nocomments" || UNREF="$UNREF $b"
done
[ -z "$UNREF" ] && ok "CASE 21: every committed golden is named by a case" \
                || bad "CASE 21: golden(s) committed but never diffed:$UNREF"

# (d) the six destructive-recording feeds named in the CASES 13-14 banner are
# still six. If approve.sh grows a seventh, that table is a stale enumeration
# of exactly the kind this case exists to stop, and the mutation sweep behind
# it silently stops covering the family.
N_FEEDS="$(grep -cE 'APPROVED(_DESTRUCTIVE)?="\$\{APPROVED' "$APPROVE")"
c21_eq "approve.sh still has the six \$APPROVED feeds the table measures" "$N_FEEDS" "6"

# (e) the classifier still has the four alternatives CASES 17-18 split between
# the bare arms and the two glob arms.
# COUNTED, NOT MATCHED. This read
#   sed -n 's/.*delete|replace|\*delete\*|\*replace\*).*/4/p'
# which substitutes a HARDCODED 4 on a literal match and then compares it to
# "4" -- a presence grep whose PASS text announced a number nothing derived,
# inside the case that exists to stop typed numbers (round-6 F5). The arm is
# now located by its STRUCTURE (`) _destructive=1 ;;`) and its alternatives
# are counted by splitting on `|`, so dropping one reads as 3.
ARMS_RAW="$(sed -n 's/^[[:space:]]*\(.*\)) _destructive=1 ;;.*/\1/p' "$APPROVE" | sed -n '1p')"
N_ARMS="$(printf '%s' "$ARMS_RAW" | awk -F'|' '{print NF}')"
c21_eq "the destructive classifier still has its four alternatives" "${N_ARMS:-0}" "4"

# THE :610 FIGURES ARE GATED HERE, AND THE REASON IS FIVE ROUNDS OLD (R54-F5).
# The paragraph at the CASE 88 site carried a wrong run-count in FOUR
# consecutive rounds, each correction landing inside the last one's error,
# while NOTHING in this suite could notice: a comment-stripped grep for 610
# over this file returned ZERO, so every one of those figures was prose with
# an author and no oracle. The EXPECT_MUTANTS paragraph just above already
# says why that fails -- a purely DERIVED check cannot tell "17 is correct"
# from "someone removed one", because both sides move together, so the CHOICE
# is written down. The same treatment, applied to the figures that earned it.
# CITED BY ANCHOR, NOT BY DISTANCE (R55-F2). This read "EXPECT_MUTANTS forty
# lines above", which was 66, and the twin of the sentence at the CASE 88 site
# was wrong in the other direction. A DISTANCE IS A LINE CITATION WITH THE
# SUBTRACTION ALREADY DONE: it goes stale on every edit between the two points,
# which is precisely why this file banned line numbers for the O27_MUT site.
# ONLY WHAT THE TREE CAN ANSWER IS GATED. The run-count (d) needs a modified
# approve.sh and a second whole-suite run to measure, so it stays prose at its
# own site and says so there; gating it would test the harness, not the code.
# THE STREAM IS COMMENT-STRIPPED FIRST, for the reason CASE 21(c) builds
# $WORK/self_nocomments a little above: named by a case means USED by one, not
# MENTIONED by one. The hazard is already live rather than theoretical -- ONE
# comment line in this file matches the first grep today, and this file quotes
# its own `mut` calls constantly, so a comment that also named a replay would
# inflate the count and invite a bogus bump of the constant below (R55-F5).
EXPECT_610_SITES=17
C610_SITES="$(grep -vE '^[[:space:]]*#' "$SELF" \
  | sed -e :a -e '/\\$/N;s/\\\n//;ta' \
  | grep -E '(^|[^A-Za-z0-9_])(o27_)?mut +"' \
  | grep -E 'replay_(pdestroy|pdest_a|cmp_repl|cmp_del|bsdest|ctrldest|erru8|u8_spaced)([^A-Za-z0-9_]|$)')"
# OCCURRENCES, NOT LINES (R56-F5). This counted matching LINES while the label
# says CALL SITES: a second `mut` appended to an already-matching logical line
# would have left every gate green while the printed split went to 11 + 7.
# THE PRECEDENT THIS CHANGE CITED WAS FALSE (R57-F4). It claimed the file
# "already carries two `mut` tokens on one LOGICAL line", naming the
# `O27_MUT="$( mut ... )"` substitution. Measured over the comment-stripped,
# continuation-joined stream, NO logical line carries more than one match --
# `O27_MUT` is upper-case and the regex never sees it, and the line-anchored
# 16 is explained by the token not starting the line, not by a second token.
# The fix is still right and is kept: it corrects the INSTRUMENT before the
# shape occurs. But a correction resting on a fabricated precedent is the
# defect this file exists to catch, so the precedent is withdrawn rather than
# quietly dropped.
N_610_SITES="$(printf '%s\n' "$C610_SITES" | grep -oE '(^|[^A-Za-z0-9_])(o27_)?mut +"' | wc -l | tr -d ' ')"
c21_eq "the call sites naming a :610-entering replay are the ones this suite was built with" \
       "$N_610_SITES" "$EXPECT_610_SITES"
# BOTH HALVES OF THE 10/7 SPLIT, EACH DERIVED INDEPENDENTLY. One constant plus
# subtraction was the first design, and subtraction is the practice the CASE 88
# paragraph deletes figures for -- so the halves are MEASURED, not inferred.
# WHAT IS *NOT* TRUE, AND WAS CLAIMED (R57-F7): that the total above is then a
# THIRD INDEPENDENT READING. It is not. All three greps run over the same
# pre-filtered $C610_SITES, and the SITES regex `(o27_)?mut` is the literal
# UNION of these two, so the total can never disagree with their sum -- it is
# TWO independent readings and one dependent total. Measured on the base tree
# and three mutants: 17=10+7, 18=10+8, 19=12+7, 17=9+8, equal every time.
# The split gates still earn their place, because a `mut` -> `o27_mut`
# conversion moves ONLY the halves (17 holds while 10->9 and 7->8); what they
# do not do is give the total a second witness.
EXPECT_610_PLAIN=10
N_610_PLAIN="$(printf '%s\n' "$C610_SITES" | grep -oE '(^|[^A-Za-z0-9_])mut +"' | wc -l | tr -d ' ')"
c21_eq "the plain-mut share of the :610-entering call sites is the one this suite was built with" \
       "$N_610_PLAIN" "$EXPECT_610_PLAIN"
EXPECT_610_O27=7
N_610_O27="$(printf '%s\n' "$C610_SITES" | grep -oE '(^|[^A-Za-z0-9_])o27_mut +"' | wc -l | tr -d ' ')"
c21_eq "the o27_mut share of the :610-entering call sites is the one this suite was built with" \
       "$N_610_O27" "$EXPECT_610_O27"
# WHAT THESE GATES ACTUALLY BUY, STATED HONESTLY (R56-F4). The first version of
# this comment said converting a `mut` site to `o27_mut` would leave the total
# at 17 and the suite green "while the parenthetical SILENTLY goes wrong", and
# cited r56_fals as proof -- but that log reports 243 passed, 4 FAILED: the
# census fires (`code says 91, the file says 92`), the golden/mutant SET check
# fires, and this gate fires. Nothing about it was silent, and EVERY o27_mut
# site in this file is also a :610 site, so no single edit moves this count
# alone. THE EVIDENCE CITED CONTRADICTED THE SENTENCE CITING IT, which is the
# defect this whole item keeps re-learning. What the split gates are really
# for is the SECOND step: a maintainer who reads "code says 91, the file says
# 92" and obligingly bumps EXPECT_MUTANTS to 91 silences the census, and these
# are then the last thing standing between that edit and a wrong printed split.
# A backstop is worth having; it is not the same claim as a sole detector.
# AND WHAT THEY CANNOT SEE: the replay alternation is a CLOSED WORLD. It
# catches a deleted or renamed call site -- both proven -- but an ADDED replay
# entering :610 is not in the alternation, so the count holds at 17 and (a)
# goes wrong with the suite green. That hole was recorded as "not cheap to
# close", which was convenient rather than true (R56-F7): a TRIPWIRE is three
# lines, and makes an added replay LOUD instead of silent. It does not decide
# whether the new replay enters :610 -- it forces a human to.
# THE REGEX MUST TOLERATE A SPACE BEFORE `()`, AND THE FIRST VERSION DID NOT
# (R57-F1, HIGH -- a hole of exactly the shape this tripwire exists to catch,
# in the tripwire added the round before). THREE replay functions in this file
# are declared `replay_ro_targets ()` with a space, so `^replay_X\(\)` counted
# 80 where the population is 83. Appending `replay_newly_added () { :; }` left
# the gate GREEN and the suite at full marks -- PROVEN in a mirror, not argued.
# WORSE THAN AN OVERSIGHT: both numbers, 80 and 83, were MEASURED side by side
# before the constant was chosen, and 80 was taken because it matched a figure
# quoted elsewhere rather than because it was right. A measurement deferred to
# a citation is the same defect as a citation deferred to memory.
EXPECT_REPLAYS=83
N_REPLAYS="$(grep -cE '^replay_[A-Za-z0-9_]+[[:space:]]*\(\)' "$SELF")"
c21_eq "the replay-function population is the one this suite was built with" \
       "$N_REPLAYS" "$EXPECT_REPLAYS"
EXPECT_610_GOLDENS=7
# The SENTENCE changed at R-58 (refusal -> notice) and the COUNT did not, which
# is worth stating: the same seven goldens reach this path, they just record
# that it proceeds. A count that happened to stay put is still a derived count.
N_610_GOLD="$(grep -lE 'the approved set includes a destroy or a replace' "$DATA"/approve_*.expected | wc -l | tr -d ' ')"
c21_eq "the goldens asserting the U8 --partial notice are the ones this suite was built with" \
       "$N_610_GOLD" "$EXPECT_610_GOLDENS"

# ---------------------------------------------------------------------------
# CASE 22 — THE DEAD GUARD, PINNED AS DEAD. A golden case, numbered last
# because it arrived last: it closes the final survivor of the exhaustive
# decision sweep, which is adjudicated an EQUIVALENT MUTANT and so fixes
# nothing. What it pins is the PREMISE of that adjudication, for the reason
# the mutant above states -- a ruling that a mutant is unkillable is a claim,
# and this repo holds claims to the code standard.
#
# The fixture is the only input that can even reach the question: an item
# whose action renders empty (actions [""]) AND whose address is the EMPTY
# STRING. `.address // "(no address)"` catches a NULL address but not an empty
# one, and terraform emits neither, so this is provider-unreachable in the
# same sense as the control-character family the renderer already sanitises.
#
# WHAT THE TRANSCRIPT SHOWS, and it is not what the guard's author expected:
# the phantom item is NOT skipped. It is walked as "[1/1] - " -- the CHANGED
# column's "-" having been read as the ACTION -- it is offered to the
# operator, and answering `y` approves it. The run still ends REFUSED with rc
# 1, because the address is empty, so the approved list is a bare newline and
# the non-empty-line count is 0. FAIL-CLOSED BY ARITHMETIC RATHER THAN BY THE
# GUARD THAT LOOKS RESPONSIBLE: worth a golden precisely because the next
# reader will assume the guard did it.
replay_blank
golden "CASE 22: a row with no action and no address is walked, not skipped, and still refuses" \
       "$WORK/out" approve_blankrow.expected

# CASE 27 — THE ORACLE ITSELF, UNIT-TESTED. Every one of the FOURTEEN doors
# closed in `hunks_local`/`mut` above was measured by hand-building an
# exploit, reading the suite's output, and writing the result into a comment.
# That is evidence about the moment it was taken and NOTHING AT ALL about
# tomorrow: delete the `*) return 1 ;;` arm this round added and every one of
# the 21 real mutants still passes, because none of them exercises it -- the
# fix is invisible to the suite that depends on it, which is precisely the
# shape this file calls a dead guard everywhere else. Round 15 found door
# eight exactly because the round-11 and round-12 layers had no test either.
# So the oracle gets the treatment the oracle demands of approve.sh: the four
# properties below are asserted directly against hunks_local, with the real
# scripts/approve.sh and the real anchor from mutant 16, so reverting a layer
# fails HERE rather than in a future reviewer's scratch directory.
# THIS BANNER SAID "ANY LAYER" FOR ONE ROUND AND WAS FALSE WHEN IT SAID IT.
# Round 16 measured two layers that nothing pinned: deleting the `a`-hunk
# guard left the suite at 59/0, because the insertion fixture here used `1i`,
# whose `0a1` hunk the round-15 arm refuses on its own; and replacing mut()'s
# comparison against the DECLARED count with `if false` also left it at 59/0.
# Both are pinned below now. The claim is no longer prose either: the layers
# were removed in turn and the suite re-run. That measurement is the only
# reason this comment is trustworthy, and it is also what caught two of its
# own earlier drafts -- the door-nine case was VACUOUS until the probe showed
# removing the length rule left it green, and the L1 line below said "pinned"
# until the probe said otherwise.
# AND THE SENTENCE ABOVE SAID "EVERY LAYER" FOR ONE ROUND, WHICH WAS FALSE
# WHEN IT SAID IT. It was true of hunks_local's six and false of mut()'s own
# guards, which the probe had never touched: round 17 removed each of them in
# turn and measured that SIX left the suite at a clean 75 passed, 0 failed --
# among them the UNMUTATED-REPLAY PRECHECK, which is the fix for round 5's
# HIGH, so this oracle's oldest repair was also its least defended. The same
# false sentence had been copy-pasted into the O-08 row and is corrected
# there too, per R-30's grep-for-it rule.
# THERE IS NO HEADLINE COUNT HERE ANY MORE, AND THAT IS THE FIX RATHER THAN
# A DODGE (R23-F6). Every version of it has been wrong or underivable:
# "all thirteen" contradicted its own table (R18-F3), 17/19 and 19/22 went
# stale within a round, and 18/23 had no recipe at all -- the only mechanical
# reading of the label set gives 19/24, because L7 is both a layer and the
# aggregate of L7a..L7i. A number that needs a convention explained before it
# can be checked is not a derived number.
# WHAT IS WRITTEN INSTEAD: each property, its MEASURED failure count, and the
# ROUND it was measured in. Any reader wanting a total can count the lines;
# anyone wanting current figures must re-run the probe, which is the only
# honest instruction this table has ever been able to give.
# THE PROBE IS NOT COMMITTED, and that is a real limitation stated rather
# than hidden: it lives in the session scratchpad, so these figures cannot be
# reproduced from the repo alone. What CAN be reproduced from the repo is
# every assertion they describe -- the probe only removes a layer and counts
# which of those assertions go red.
# MEASURED AT ROUND 23 (the suite at 122/0):
# THE COUNT FELL FROM 19/22, AND THAT IS NOT LOST COVERAGE: round 22's
# command-word rule SUBSUMES the backtick (L7b) and the statement count
# (L7f), because a backtick substitution and an injected statement each
# introduce a command word and are refused one layer earlier. Subsumption
# is reported as subsumption.
# AND IT MASKED A THIRD, WHICH IS A DIFFERENT THING AND WAS A DEFECT.
# `cmd_words` split a `case` arm's PATTERN LIST on `|` and counted
# `delete`, `replace`, `*delete*` as commands, so REORDERING the
# alternation -- the equivalent half of the door-EIGHT exploit -- read as
# introducing a command word. Door eight began failing with
# `reason=budget:cmdword` instead of `locality`, and L4 dropped to zero.
# The suite stayed at 116/0 throughout; ONLY THE PROBE SAW IT. Fixed by
# stripping the case label, after which door eight is refused by L4 again
# (measured: `reason=locality`) and L4 is back to failing exactly one.
# EVERY FIGURE BELOW WAS RE-MEASURED AT ROUND 21 AND THREE OF THEM WERE
# WRONG (R21-F2) -- "removing the whole budget fails SEVEN" measured 13,
# "reverting per-character fails exactly one" measured 3, and "per LINE
# rather than per hunk fails THREE" measured 4 and had never been right.
# They went stale the ordinary way: rounds 19, 20 and 21 each added
# budget-dependent cases, and every one of those raises the count that a
# budget revert fails, so a figure correct when written decays on the next
# round that touches the budget. That is the argument for re-running the
# probe every round rather than quoting this table.
# AND THE PROBE ITSELF WAS WRONG TWICE WHILE MEASURING THEM. Its slice of
# the per-line walk cut at the FIRST `done` after the loop opened -- the
# INNER `for sep_ch` loop's -- so the two budget reverts produced a SYNTAX
# ERROR rather than a measurement. They printed `?` instead of a tally,
# which is the only reason it was caught: a probe that crashes and reports
# `fails=0` reads exactly like a layer nothing pins. A probe is a claim too.
# WHAT CAME BACK AT ROUND 27. Every figure below is from FOUR probe runs made
# this round against the FINISHED file (CONTROL 153/0). The table is replaced
# wholesale, not patched: the oracle gained a layer, LOST one, and had its
# tokeniser rewritten this round, so a figure measured against the previous
# build describes code that no longer exists.
# AND AT ROUND 29 THE PROBE WAS VOID ON ITS OWN CONTROL, which is a NEW
# failure mode for it and the sixth time a probe here has been wrong. The
# control edit appended a TRAILING SPACE to `# CASES: 1-53` -- the banner
# census's own input -- so the control mutated the one thing it existed to
# hold still, printed `165 passed, 1 failed`, and left every figure beside it
# uninterpretable. Worse, its ORDER variant printed the SAME count as that
# broken control, which against a clean one would have read as "this layer is
# pinned by nothing". Re-run with the control as a `#` line appended at EOF
# (no census reads it): the control went 166/0, and ORDER then failed EXACTLY
# ONE -- the round-29 ordering assertion itself, naming
# `reason=budget:continuation, expected budget:unbalanced-quote`. The pin is
# real; the first measurement of it was noise. A CONTROL MUST BE INERT WITH
# RESPECT TO EVERY CENSUS THE SUITE RUNS, and `# CASES:` is parsed.
# THE PROBE'S ANCHOR ASSERTION EARNED ITS KEEP SIX TIMES IN ONE ROUND.
# Six reverts returned ANCHOR-MISS rather than a tally, every one because it
# targeted text this round rewrote: `$SEP_CLASS` gained `'`, the keyword list
# gained eight wrapper words, and the command-word rule moved when the jq
# `case` wrapper was deleted. **Before that assertion existed each of these
# would have printed a comfortable `fails=0`, which reads as "nothing pins
# this layer" -- and at rounds 24 and 25 I believed exactly that twice.**
# TWO OF THE SIX WERE MY OWN SLICING, NOT THE CODE'S DRIFT: I derived two
# blocks by LINE INDEX and was off by one line. Re-derived by REGEX
# (`cw_rem=\$\(cmd_words ... fi` and `eff_new=\$\(comm ... fi`), which cannot
# drift when a comment is edited beside them. The rule: locate a block by
# what it SAYS, never by where it SITS.
# AND ONE FIGURE WAS A MISLABEL, WHICH IS WORSE THAN A STALE ONE. What this
# table called "L7g drop cmd-word rule -> 10" at round 26 was measured by a
# revert that matched only the two COUNTS and not the set test. It was never
# the whole rule. The counts and the set test are SEPARATE layers and are now
# measured separately (L7q and L7n) as well as together (L7g).
#   L2 a-hunk guard        -> 1. CASE 27 "an insertion DIRECTLY AFTER the anchor"
#   L3 c-length rule       -> 1. CASE 27 "a c hunk longer on the added side but
#                             carrying FEWER separators". IT USED TO BE PINNED
#                             BY THE DOOR-NINE CASE, and round 18's wider
#                             $SEP_CLASS took that over, leaving L3 pinned by
#                             nothing for the length of one edit. A layer can
#                             lose its pin to a layer added later -- which has
#                             now happened three times (L3 at round 18, L7l at
#                             round 25, L7b at round 27).
#   L4 every-removed-line  -> 1. CASE 27 "an equivalent edit ON the anchor ..."
#   L6 mut's declared-count comparison -> 1. CASE 27's mut() self-proof.
#   L7  the budget as a whole -> removing the per-line walk fails 32.
#                             (13 at round 22, 16 at 23, 20 at 24, 24 at 26,
#                             28 at 27.) RE-MEASURED at round 29 against a
#                             CLEAN control; the 28 was carried.
#   L7g THE COMMAND-WORD RULE AS A WHOLE -> fails 14 (13 at round 27,
#                             RE-MEASURED at 29), and it is the
#                             load-bearing core of the budget: door
#                             fourteen(b), door fifteen(a), all FOUR
#                             door-sixteen shapes, all THREE door-seventeen
#                             shapes, BOTH door-eighteen position-A sites,
#                             the `!` case, and door NINETEEN.
#   L7m COMMAND POSITIONS vs only the FIRST word of each chunk -> 8,
#                             **CARRIED FROM ROUND 27, NOT RE-MEASURED AT
#                             29** and so to be treated as unverified: the
#                             round-29 probe measured L7, L7g, L7n, L7q and
#                             L7a and did NOT revert this one. Three of the
#                             five it did measure had drifted, so the prior
#                             on this one is that it has too.
#                             (6 at round 25): the four door-sixteen shapes,
#                             the door-seventeen subshell substitution, the
#                             `!` case, and both door-eighteen position-A
#                             sites. Round 24's fix.
#   L7n THE ASYMMETRIC EFFECTIVE-SET TEST -> fails 6 (2 at round 25, 5 at
#                             27; RE-MEASURED at 29): both door-seventeen
#                             SUBSTITUTIONS, both door-eighteen position-A
#                             sites, door NINETEEN, and the round-28
#                             jq-builtin false positive, which is what took
#                             it from 5 to 6 -- a layer's cost rising
#                             because an assertion was added BESIDE it,
#                             which is this table's own recurring lesson.
#                             Round 25's fix. It exists because
#                             the two COUNTS cannot see a command being
#                             swapped out rather than appended.
#   L7q THE TWO POSITION COUNTS ALONE -> fails 2: door fourteen(b)'s
#                             statement refund and the `!` prefix. Measured
#                             separately from L7n at round 27, because
#                             conflating them is what made round 26's figure
#                             a mislabel; RE-MEASURED at 29 and UNCHANGED --
#                             reported as re-measured rather than carried,
#                             which is the distinction that matters here.
#   L7j the EFFECTIVE half of the count -> 1, door fourteen(b).
#   L7k the TOTAL half of the count -> 1, the `!` case. Round 24 shipped
#                             this unpinned and called it UNPINNABLE; that
#                             was false and R25-F2 said so.
#   L7o THE `\"` ESCAPE RULE -> fails 1, door NINETEEN. NEW this round.
#                             `cmd_words` tested the quote state BEFORE the
#                             backslash, so inside a double-quoted string
#                             `\"` closed the string and everything after it
#                             was blanked. On scripts/approve.sh:82 that
#                             made the ENTIRE command-word layer inert.
#   L7p THE APOSTROPHE IN $SEP_CLASS -> fails 1, door eighteen position B,
#                             AND IT IS THE ONLY LAYER REFUSING IT. NEW this
#                             round. Worth stating plainly: round 26's `'`
#                             addition is what cost the undocumented
#                             apostrophe false-positive class (R27-F4) and
#                             is also the single thing holding that door
#                             shut. Both halves of that trade are real.
#   L7l TOKENISING `(` AND `)` -> SEE THE "PINNED BY NOTHING" LIST BELOW.
#                             This entry read "fails 5" for one round and
#                             that was a MISLABEL, not a stale figure
#                             (R28-F5) -- the same error this table records
#                             two paragraphs above for round 26's L7g, made
#                             again in the round that recorded it. The 5 is
#                             reproducible (deleting the `gsub` gives
#                             160/5), but a count only means "this layer is
#                             pinned" if the failures are mutants the layer
#                             lets THROUGH. These are the opposite: three
#                             are HONEST mutants newly REFUSED (`pure no-op
#                             rows ...` and both output-scan mutants, all
#                             reporting `budget:cmdword`) and two are CASE
#                             21 census cascades. Removing L7l makes the
#                             oracle STRICTER. A layer whose removal costs
#                             coverage and a layer whose removal costs
#                             false positives are opposite things, and a
#                             bare tally cannot tell them apart -- which is
#                             the lesson, and the reason the probe's output
#                             must be READ and not just counted.
#   L7a the budget's CLASS  -> narrowing $SEP_CLASS back to `;&|` fails 2
#                             (1 at round 25): door eleven's
#                             parameter-expansion assignment, and door
#                             eighteen position B.
#   L7d PER CHARACTER rather than a per-line total -> fails 1 (the :523
#                             false-positive pin).
#   L7i a line whose QUOTES DO NOT CLOSE is refused -> fails 1 (door
#                             fifteen(b), round 23).
#   C36a CASE 36's site-unchanged guard, C36b its wrong-golden precheck
#                          -> 1 each, one CASE 36 self-proof apiece.
#   G1 site-anchor declared, G2 anchor-matches-nothing, G3 site-unchanged,
#   G4 cmp -s no-op, G5 postcondition, G6 unmutated-replay -> 1 each, one
#      CASE 27 o27_mut self-proof apiece. RE-MEASURED this round rather than
#      carried, although mut()'s guard bodies were not touched: "unchanged
#      since last round" is the shape of carried figure that has produced
#      eight stale-number findings in this row, and fifteen minutes is
#      cheaper than a ninth.
# LAYERS THAT ARE PRESENT AND PINNED BY NOTHING. Listed as such rather than
# counted as coverage, because a layer nothing can falsify is a claim, not a
# guarantee:
#   L7b THE BACKTICK ALONE -> fails NOTHING, and this is NEW: it failed 1
#                             when added at round 20 and again as recently
#                             as round 25's measurement of the same revert.
#                             The command-word rule now refuses the shapes
#                             it used to catch first. Kept because a
#                             backtick substitution is still real injection
#                             and the character costs nothing to count.
#   L7c PER LINE rather than per hunk -> fails NOTHING. Wrong FOUR times
#                             (3, 4, 1, 2) before round 24 measured 0 with
#                             three independent faithful reverts; round 25's
#                             reviewer reproduced that 0 and round 27's
#                             measured it again.
#   L7l TOKENISING `(` AND `)` -> pins NOTHING, measured again at round 28.
#                             The `(evilcmd)` shape its own note says it
#                             exists to close is refused `budget:cmdword`
#                             WITH AND WITHOUT it -- CASE 27's subshell
#                             assertion passes in both builds -- so the set
#                             test gets there first. Kept because the
#                             tokenisation is correct and costs nothing,
#                             not because anything would catch its loss.
#   L7e `$(` counted at all -> fails NOTHING. 2 at round 22, 1 at 23, 0
#                             since: a substitution opens a command
#                             position, so the command-word rule gets there
#                             first.
#   L7f STATEMENTS counted at all -> fails NOTHING, and did fail 1 at round
#                             21. SUBSUMED: an injected statement also
#                             introduces a command position.
#   C21c stripping comments before deciding a golden is "named by a case"
#                          -> fails NOTHING, and cannot: the census forces
#                             every golden to carry at least TWO non-comment
#                             references, so no single-point revert exposes
#                             it. Unpinnable by construction, which is a
#                             different thing from unguarded.
# AND ONE LAYER IS GONE. L7h, the jq-source exemption, was DELETED this
# round (R27-F3). It cost 2 while the budget compared word identities, then
# 0 once round 24 replaced that with counts, then appeared to come back at 3
# -- a figure that was itself measured against the retired identity build.
# What it actually bought was a false positive that no longer existed; what
# it cost was removing the command-word layer from 86 of approve.sh's 641
# lines (13%), which is exactly where door EIGHTEEN position B lived.
#   L1 no-hunks guard      -> NOTHING, and L5 hunk locality (`hit`) likewise.
#      BOTH ARE SUBSUMED BY L4, which is why no test can pin them and why
#      neither is a gap. `<<< "$hunks"` feeds ONE EMPTY LINE when $hunks is
#      empty, so a no-diff mutation reaches the loop anyway with an empty
#      range, bash reads that as i=0, and L4 refuses it because line 0 is not
#      anchored. `hit` can likewise only be 0 when the loop body never ran,
#      which needs a header `diff` cannot emit. Both are kept as defence
#      against a malformed header; an unreachable branch cannot be pinned by
#      any test, and saying so is the honest alternative to deleting them or
#      claiming coverage they do not have.
# Two cases below therefore pin a PROPERTY rather than a LAYER, and their
# labels say so: "a sed that changes NOTHING" and "an insertion at the top of
# the file" are each refused by two layers, so removing either one alone
# leaves them green. The declarative class remains outside all of this: no
# test can reach a coordinated edit of a sed and its own anchor.
ORACLE_ANCH='delete\|replace\|\*delete\*\|\*replace\*'
o27() { # $1 description  $2 sed program  $3 expected rc  $4 expected anchor count ('' = don't care)  $5 anchor ERE (default $ORACLE_ANCH)
  local rc
  sed "$2" "$APPROVE" > "$WORK/o27.sh"
  hunks_local "$APPROVE" "$WORK/o27.sh" "${5:-$ORACLE_ANCH}"; rc=$?
  if [ "$rc" -ne "$3" ]; then
    bad "CASE 27: $1 — hunks_local returned $rc, expected $3"
  elif [ -n "$4" ] && [ "$HUNKS_REMOVED_ANCHORS" -ne "$4" ]; then
    bad "CASE 27: $1 — removed-anchor count $HUNKS_REMOVED_ANCHORS, expected $4"
  else
    ok "CASE 27: $1"
  fi
}
# The anchor matches EXACTLY ONE line of scripts/approve.sh (:518), derived
# rather than asserted, because three of the four properties below are
# meaningless if it ever matches two.
O27_N="$(grep -cE "$ORACLE_ANCH" "$APPROVE")"
if [ "$O27_N" -eq 1 ]; then
  ok "CASE 27: the oracle's own anchor still matches exactly one line (1)"
else
  bad "CASE 27: the oracle's own anchor matches $O27_N lines, not 1 — the cases below no longer mean what they say"
fi
o27 "an honest single-line reword AT the anchor is local" \
    '518s/_destructive=1/_destructive=9/' 0 1
o27 "an equivalent edit ON the anchor paired with the real edit on the NON-anchor line beside it is REFUSED (door eight, round 15)" \
    '518s/delete|replace|\*delete\*|\*replace\*)/replace|delete|*replace*|*delete*)/; 519s/_destructive=0/_destructive=1/' 1 ''
o27 "an insertion DIRECTLY AFTER the anchor line is REFUSED (round 11's a-hunk guard)" \
    '518a\  # x' 1 ''
o27 "an insertion at the top of the file is REFUSED (two layers catch it, so removing either alone leaves this green)" \
    '1i\# x' 1 ''
o27 "a sed that changes NOTHING is REFUSED (a property, not a layer: two layers catch it)" \
    's/__no_line_in_approve_sh_matches_this__/x/' 1 ''
# THIS ONE CARRIES ITS OWN ANCHOR, AND THE FIRST VERSION OF IT DID NOT, WHICH
# MADE IT VACUOUS. The mutation lands at scripts/approve.sh:347; $ORACLE_ANCH
# matches :518, so the hunk held no anchor line at all and was refused by the
# round-15 arm rather than by the length rule it claims to test. Caught by
# running the falsifiability probe the fix demands -- removing the length
# check left this assertion PASSING -- which is exactly the hole CASE 27
# exists to find, produced by CASE 27 on its first day.
o27 "a c hunk LONGER on the added side than the removed side is REFUSED (door nine, round 16)" \
    's/^if \[ "\$ROWS_RC" -ne 0 \]; then/ROWS_RC=0\nif [ 0 -ne "$ROWS_RC" ]; then/' 1 '' \
    '^if \[ "\$ROWS_RC" -ne 0 \]; then'
# AND A SECOND LENGTH CASE, BECAUSE ROUND 18's BUDGET SUBSUMED THE FIRST.
# The door-nine mutation above adds separators as well as a line, so once
# $SEP_CLASS widened, removing the equal-length rule left it still refused --
# by the budget -- and L3 stopped being pinned by anything. MEASURED, not
# reasoned: the probe reported 81/0 with the length rule deleted. This one
# splits the anchor line into TWO lines carrying FEWER separators than the
# one it replaces (one `=` against five), so the budget has nothing to say
# and only the length rule can refuse it.
o27 "a c hunk longer on the added side but carrying FEWER separators is REFUSED (the length rule alone, round 18)" \
    '518s/.*/    delete)\n    _destructive=1/' 1 ''
o27 "an anchored edit paired with a DISTANT one in a second hunk is REFUSED (round 11)" \
    '518s/_destructive=1/_destructive=9/; 100s/^/#/' 1 ''
# DOOR TEN (round 17). An EQUAL-LENGTH `c` whose added side appends a second
# `case` arm to the anchor line: one removed line, and it IS the anchor, so
# every rule before the separator budget passes it. Measured as an exploit
# first -- it printed 63 passed, 0 failed with `*replace*` intact -- and only
# then closed. The reword above is its control: both are `518c518`, and the
# ONLY thing telling them apart is the separator count, so removing the budget
# leaves this assertion failing and the reword passing.
o27 "a c hunk that is equal-length but appends a second statement to the line is REFUSED (door ten, round 17)" \
    '518s/.*/    delete|replace|*delete*|*replace*) _destructive=1 ;; *) _destructive=0; COUNT=999 ;;/' 1 ''
# DOOR ELEVEN (round 18): THREE WAYS BASH STARTS A STATEMENT WITH NO `;`,
# `&` OR `|` AT ALL. Each was MEASURED as accepted by the narrower budget
# before $SEP_CLASS was widened to include `=`, `<` and `>`; each is `518c518`
# whose removed line IS the anchor, so nothing else in the oracle sees them.
# The first is the exploit as the round-18 reviewer built it: the alternation
# is merely REORDERED -- semantically identical -- so the anchor TEXT changes
# while the classifier does not, and `COUNT=999` rides in doing all the work.
# It printed 76 passed, 0 failed.
o27 "a second ASSIGNMENT in the same simple command is REFUSED (door eleven, round 18)" \
    's/delete|replace|\*delete\*|\*replace\*) _destructive=1 ;;/*replace*|*delete*|replace|delete) _destructive=1 COUNT=999 ;;/' 1 ''
o27 "an assignment smuggled inside a parameter expansion is REFUSED (door eleven, round 18)" \
    '518s/_destructive=1/_destructive=${COUNT:=999}/' 1 ''
o27 "a REDIRECTION added to the anchor line is REFUSED (door eleven, round 18)" \
    '518s|_destructive=1 ;;|_destructive=1 >/dev/null ;;|' 1 ''
# DOOR TWELVE (round 19): THE BUDGET WAS A TOTAL, AND A TOTAL IS A CURRENCY.
# `delete|replace|*delete*|*replace*)` and `*delete*|*replace*)` are the same
# pattern -- a bare `delete` already matches `*delete*` -- so dropping the two
# redundant alternatives is an EQUIVALENT simplification that refunds two `|`,
# and two `|` buy `; COUNT=999`. Totals 6 and 6, so the old test passed it and
# the suite printed 91 passed, 0 failed with the classifier semantically
# untouched. Per CHARACTER it is refused on `;` alone, 2 against 3. The
# anchored half by itself leaves approve_compound_replace.expected MATCHING a
# mutated renderer, which is this file's own standard of proof that the named
# site contributed nothing.
o27 "an EQUIVALENT simplification that refunds budget for an injected statement is REFUSED (door twelve, round 19)" \
    '518s/.*/    *delete*|*replace*) _destructive=1; COUNT=999 ;;/' 1 ''
# DOOR THIRTEEN (round 20): THE FIRST INJECTION SHAPE THAT SPENDS NOTHING.
# A command substitution runs a whole command using no character from any
# separator class at all, so every budget before this one was blind to it by
# construction. All three were MEASURED as ACCEPTED first; the full-suite
# proof re-aimed one shipped mutant's sed at `$(cat zzz)` inside the APPROVE
# arm and printed 97 passed, 0 failed, while the anchored half alone printed
# 95 passed, 2 failed.
o27 "a command substitution added to the anchor line is REFUSED (door thirteen, round 20)" \
    '518s|.*|    *replace*\|*delete*) _destructive=1 $(echo hi) ;;|' 1 ''
o27 "a BACKTICK substitution added to the anchor line is REFUSED (door thirteen, round 20)" \
    '518s|.*|    *replace*\|*delete*) _destructive=1 `echo hi` ;;|' 1 ''
o27 "a command substitution smuggled inside an assignment is REFUSED (door thirteen, round 20)" \
    '518s|.*|    *replace*\|*delete*) _destructive=$(echo 1) ;;|' 1 ''
# AND DOOR THIRTEEN'S SECOND HALF: the budget was per CHARACTER but per HUNK,
# which is the door-twelve currency argument one level up. Two ADJACENT
# anchor lines land in ONE hunk, so an equivalent rewrite of the first
# refunds a `;` that pays for an injected statement on the second. This case
# carries its OWN anchor, `${_addr}${NL}`, which matches scripts/approve.sh
# at 522 523 543 544 547 548 -- 547 and 548 being the adjacent pair. Without
# the per-line walk it is ACCEPTED with anchors=2.
o27 "a refund taken on one anchor line to pay for an injection on the NEXT is REFUSED (door thirteen, round 20)" \
    '547s/APPROVE_ALL=1; APPROVED=/APPROVE_ALL=1 APPROVED=/; 548s|$|; echo zzz|' 1 '' \
    '\$\{_addr\}\$\{NL\}'
# AND THE SECOND KNOWN FALSE POSITIVE, pinned AS a false positive exactly as
# the case-pattern one above is. Making the destructive append unconditional
# at scripts/approve.sh:523 is an honest single-line anchored edit of the
# family CASES 13-16 exist for, and the per-character budget refuses it
# because `;` rises 0 -> 1 even though the TOTAL falls 3 -> 2. That fall is
# why the refusal message had to start naming the character: it said "MORE
# statement separators" about an edit carrying fewer (R20-F5).
o27 "making the destructive append unconditional is refused too — the per-character budget's own false positive (round 20)" \
    '523s/\] && APPROVED_DESTRUCTIVE=/]; APPROVED_DESTRUCTIVE=/' 1 '' \
    '\$\{_addr\}\$\{NL\}'
# DOOR FOURTEEN (round 21). (a) is CLOSED by the statement count, and the
# `case`-terminator rule is what closes it: `scripts/approve.sh:83` is the
# LAST arm of its `case`, so `;;` is optional and dropping it refunds a `;`.
# It printed 106 passed, 0 failed before stmt_count existed, with the
# anchored half alone printing 104 passed, 2 failed.
o27 "a refund taken on an optional case TERMINATOR to pay for an injection is REFUSED (door fourteen, round 21)" \
    '83s/.*/    *)         test -z "$PLAN_ARG" \&\& PLAN_ARG="$__a" ; echo zzz/' 1 '' \
    '\[ -z "\$PLAN_ARG" \] && PLAN_ARG='
# (b) IS NOW REFUSED, AND THIS ASSERTION FLIPPED FROM 0 TO 1 EXACTLY AS ITS
# OWN PREVIOUS WORDING PROMISED IT WOULD. For one round it asserted that
# collapsing `[ A ] && [ B ]` into `[ A -a B ]` -- an equivalent rewrite
# refunding a STATEMENT to pay for `&& echo zzz` -- was ACCEPTED, and said
# that "the day someone finds a rule that refuses it, this assertion FAILS
# and makes them update the paragraph". Round 22 found the rule, the
# assertion failed, and the paragraph is updated. That is the contract
# working, and it is the reason the residue was pinned as an assertion
# rather than left as prose.
o27 "a refund taken in the STATEMENTS themselves is REFUSED by the command-word budget (door fourteen(b), closed in round 22)" \
    '528s/.*/  [ -n "$_diff" -a "$_diff" != "-" ] \&\& echo "        changes: $_diff" \&\& echo zzz/' 1 '' \
    '\[ -n "\$_diff" \] && \[ "\$_diff" != "-" \]'
# DOOR FIFTEEN (round 23), IN TWO PLACES, AND THE FIRST ONE SOURCED A FILE.
# (a) `cmd_words` discarded any token with no alphanumeric as punctuation --
# but `.` IS `source`. `. /path/to/e || _destructive=1` emitted NO command
# words at all, the statement count FELL (the equivalent `*delete*|*replace*`
# simplification refunds two), and the oracle certified it local. Driven
# through the real pty walk the sourced file's code EXECUTED INSIDE
# approve.sh. Closed by emitting punctuation command words and dropping only
# the shapes that genuinely are not commands.
o27 "sourcing a file with . at the anchor is REFUSED (door fifteen(a), round 23)" \
    '518s|.*|    *delete*\|*replace*) . /tmp/e \|\| _destructive=1 ;;|' 1 ''
# (b) the CLOSING line of a multi-line jq program carries real shell while
# its lone quote is unbalanced in isolation -- `end)' >/dev/null 2>&1; then`
# at scripts/approve.sh:211. Both tokenisers went blind on it (no command
# words, one statement, identical either side), so `& echo INJECTED` was
# certified local and printed as line 1 of the run. A line whose quotes do
# not close is now REFUSED outright, which is the fail-closed answer.
o27 "a mutation of a line whose quotes do not close is REFUSED (door fifteen(b), round 23)" \
    "211s|.*|            end)' >/dev/null \& echo INJECTED; then|" 1 '' \
    "end\)' >/dev/null"
# DOOR SIXTEEN (round 24), FOUR SHAPES AT ONE SITE, AND THE FIRST TWO WERE
# FREE ON EVERY COUNTED QUANTITY. `cmd_words` emitted only the first word of
# each `;`-separated chunk, so `if [ -e "$X" ]; then` and
# `if [ -e "$X" ]; then echo INJECTED` BOTH tokenised to [if then] --
# identical separators, identical `$(`, identical statements, identical
# command words -- and hunks_local returned rc=0 reason=locality. Measured
# end-to-end before the fix: re-aiming the shipped "stale-targets refusal is
# disarmed" mutant at the second line printed 122 passed, 0 failed with
# CASE 19 reporting the golden REJECTED a mutant that had in fact been
# certified local. 32 lines of approve.sh end in a keyword.
# SHAPE TWO IS THE SERIOUS ONE: `; then . evilfile` tokenised to [if then]
# too, so round 23's door-fifteen(a) fix closed one POSITION, not the class,
# and sourced code still executed inside approve.sh during a replay.
O27_T16='^if \[ -e "\$TARGETS_FILE" \]; then'
o27 "a command appended after a KEYWORD is REFUSED (door sixteen shape one, round 24)" \
    '116s@.*@if [ -e "${TARGETS_FILE}" ]; then echo INJECTED@' 1 '' "$O27_T16"
o27 "a SOURCED FILE appended after a keyword is REFUSED (door sixteen shape two -- door fifteen(a) by position)" \
    '116s@.*@if [ -e "${TARGETS_FILE}" ]; then . evilfile@' 1 '' "$O27_T16"
o27 "a SUBSHELL appended after a keyword is REFUSED (door sixteen shape three)" \
    '116s@.*@if [ -e "${TARGETS_FILE}" ]; then (evilcmd)@' 1 '' "$O27_T16"
o27 "a NEGATED command appended after a keyword is REFUSED (door sixteen shape four)" \
    '116s@.*@if [ -e "${TARGETS_FILE}" ]; then ! evilcmd@' 1 '' "$O27_T16"
# AND THE BOUNDARY THE FIX HAD TO RESPECT, pinned as a POSITIVE so that
# tightening the rule again cannot silently break two shipped mutants.
# Closing door sixteen first made the budget compare word IDENTITIES, which
# refused `if [ -e "$X" ]; then` -> `if false; then` -- an honest
# same-position swap that the stale-targets and renderer-exit-status disarm
# mutants both use. Counting POSITIONS instead accepts it; `false` is in the
# INERT set for exactly this reason.
o27 "an honest SAME-POSITION command swap is still ACCEPTED (the boundary the door-sixteen fix had to respect)" \
    '116s@.*@if false; then@' 0 1 "$O27_T16"
# AND THE `:`-BUILTIN DISARM, which round 24 found REFUSED by the identity
# rule and which position-counting retires. It is asserted as ACCEPTED so
# the retirement is pinned rather than claimed in prose.
o27 "disarming a statement with the : builtin is ACCEPTED (round 24 retired this false positive)" \
    '115s@.*@: "$TARGETS_FILE" 2>/dev/null@' 0 1 '^rm -f "\$TARGETS_FILE" 2>/dev/null'
# DOOR SEVENTEEN (round 25), AND IT IS ROUND 24'S OWN FIX THAT OPENED IT.
# Replacing the command-word MULTISET with a COUNT closed door sixteen and
# retired two false positives -- and a count cannot see a command being
# SWAPPED OUT. Every door-24 shape was an APPEND, so the substitution
# direction was never examined:
#   546  echo "        skipped."   ->  . evilfile      1 position either way
#   546  echo "        skipped."   ->  eval "$EVIL"    1 position either way
#   115  rm -f "$TARGETS_FILE"     ->  (evilcmd)       (see the note below:
#                                                        "only by L7l" was
#                                                        true of the round-24
#                                                        oracle and is false
#                                                        of this one)
# The first two were certified rc=0 reason=locality. Proven end-to-end at
# round 25 by re-aiming ONE shipped mutant's sed at a sourced file that
# REPRODUCES the skipped message and then injects: the suite printed
# 132 passed, 0 failed with CASE 19 reporting the golden "rejects it",
# while attacker-chosen code ran inside approve.sh during the pty walk.
# Control: with the injection removed from the sourced file the suite
# printed 130 passed, 2 failed, so the site the label names contributed
# nothing to its CAUGHT verdict -- this file's own standard of proof.
# THE RULE THAT CLOSES IT is asymmetric and EFFECTIVE-ONLY: an effective
# command word present on the ADDED side and absent from the REMOVED side
# is an injection, whichever direction it arrived from. Effective-only is
# what keeps round 24's two retirements alive -- `if [ -e "$X" ]; then` ->
# `if false; then` introduces no effective word (`false` is INERT), and
# `rm -f "$X"` -> `: "$X"` introduces none either. The COUNTS stay: they
# catch the shapes this set test cannot, such as a REPEAT of a word already
# present (`echo X` -> `echo X; echo Y`).
O27_SKIP='echo "        skipped\."'
o27 "a SOURCED FILE substituted for a command is REFUSED (door seventeen, round 25)" \
    '546s@echo "        skipped\."@. evilfile@' 1 '' "$O27_SKIP"
o27 "an EVAL substituted for a command is REFUSED (door seventeen, round 25)" \
    '546s@echo "        skipped\."@eval "$EVIL"@' 1 '' "$O27_SKIP"
o27 "a SUBSHELL substituted for a command is REFUSED (door seventeen, round 25)" \
    '115s@rm -f "\$TARGETS_FILE"@(evilcmd)@' 1 '' '^rm -f "\$TARGETS_FILE" 2>/dev/null'
# THAT LABEL SAID "and it is what pins the paren tokenising" FOR THE LENGTH
# OF ONE EDIT, AND THE PROBE FALSIFIED IT IN THE SAME TURN. Round 25's
# review measured this shape reaching `rc=0` with L7l reverted, which was
# true OF THE ORACLE IT MEASURED; adding the effective-set test in the same
# round made the set test refuse it first. RE-MEASURED AT ROUND 28, because
# "140/0" was a figure from a build three rounds old: reverting L7l alone now
# leaves the suite at 160 passed, 5 failed, and NONE of those five is this
# shape -- three are honest mutants newly refused and two are census
# cascades. This assertion passes in BOTH builds, so L7l is STILL unpinned,
# which is the claim the stale figure was carrying. A pin proposed against
# one build of a guard does not survive another guard being added beside it.
# AND THE TOTAL-POSITION COUNT, WHICH ROUND 24 SHIPPED UNPINNED AND CALLED
# UNPINNABLE ("the total only refuses INERT injections, which do nothing by
# definition"). That was false: `!` is INERT by this file's own list and
# still changes the statement's exit status, so prefixing it is a real
# semantic change that ONLY the total sees -- the effective set is
# unchanged. R25-F2. The claim is deleted and this assertion replaces it.
o27 "prefixing ! to a command is REFUSED by the TOTAL position count alone (round 25 pins what round 24 called unpinnable)" \
    '115s@^rm -f@! rm -f@' 1 '' '^rm -f "\$TARGETS_FILE" 2>/dev/null'
# DOOR EIGHTEEN (round 26), IN TWO POSITIONS WITH ONE ROOT CAUSE:
# `cmd_words` is a command-POSITION counter, and the effective-set test
# inherits its blind spots wholesale.
# (A) AN ARGUMENT IS NOT A POSITION. `command`, `eval`, `exec`, `env`,
# `xargs`, `nohup`, `sudo` and `timeout` all take a COMMAND as an argument,
# and approve.sh already uses `command` at :151 :168 :169 :175 :431. So
# `command -v jq` -> `command /tmp/evil` substitutes the thing that gets
# RUN while the command word stays `command` on both sides: no new
# effective word, no extra position, nothing to refund. Measured rc=0
# reason=locality on all five sites. Proven end-to-end by re-aiming ONE
# shipped mutant's sed: the suite printed 140 passed, 0 failed with CASE 19
# reporting the golden "rejects it", while the sourced file EXECUTED inside
# approve.sh, evidenced by a side-effect written from approve.sh's own cwd.
# Closed by treating those eight words as POSITION-OPENING, exactly like a
# keyword: the next word is then a command word and is counted.
# (B) A BALANCED PAIR OF QUOTES CLOSES AND REOPENS A jq PROGRAM. The
# jq-source exemption removes the command-word layer from 86 of
# approve.sh's lines (:205-211, :261-333, :389-391, :413-415 -- 13% of the
# file), and `'` was not in $SEP_CLASS, so ending the program, running a
# command and reopening it cost NOTHING. Measured rc=0 reason=locality at
# :291 and :295, and proven executing. Closed by putting `'` in $SEP_CLASS,
# which is the cheapest possible fix and needs no change to the exemption.
o27 "a COMMAND passed as an ARGUMENT to command is REFUSED (door eighteen position A, round 26)" \
    '175s@.*@if ! command /tmp/evil >/dev/null 2>\&1; then@' 1 '' \
    '^if ! command -v jq >/dev/null 2>&1; then'
o27 "the same at the IAC-selection site is REFUSED (door eighteen position A)" \
    '168s@.*@if command /tmp/evil >/dev/null 2>\&1; then IAC="terraform"@' 1 '' \
    '^if command -v terraform >/dev/null 2>&1; then IAC="terraform"'
o27 "closing and REOPENING a jq program to run a command is REFUSED (door eighteen position B, round 26)" \
    "291s@.*@    | (\$act_raw) as \$act' ;/tmp/evil '@" 1 '' \
    'gsub\("\[\[:cntrl:\]\]"'

# DOOR NINETEEN (round 27), AND IT IS A PHASE BUG, NOT A MISSING RULE.
# This file carries THREE tokenisers -- `quote_balanced`, `cmd_words` and
# `stmt_count`, in that order of definition -- and they had THREE different
# backslash policies. THE LINE NUMBERS THIS SENTENCE CARRIED (:258, :264,
# :275) WERE ALL THREE WRONG, AND SO WAS THE ORDER (R41-F7): the definitions
# are far apart and move with every edit above them, and `tests/check_refs.py`
# cannot see a bare `:NNN` cite with no filename in front of it. They are
# named rather than cited for exactly that reason -- `grep -n '^quote_balanced\|^cmd_words\|^stmt_count'`
# returns the live answer and no comment can go stale against it. `cmd_words`' blanker did not honour `\"` INSIDE a
# double-quoted string, so on scripts/approve.sh:82
#     -*)  echo "approve: FAILED — unknown option \"$__a\"." >&2; exit 1 ;;
# the two escaped quotes desynced it: everything after them read as quoted
# and was blanked. MEASURED: cmd_words returns [echo], and with the two
# `\"` deleted it returns [echo 2 exit]. `exit` is INVISIBLE, which makes
# the ENTIRE command-word layer -- L7g, L7j, L7k, L7m, L7n, the layer that
# closed doors fourteen(b), fifteen(a), sixteen, seventeen and eighteen(A)
# -- INERT on that line.
# Proven end-to-end with ONE argument changed: the suite printed 147 passed,
# 0 failed with CASE 19 reporting the golden "rejects it", while an
# arbitrary executable RAN inside approve.sh. The anchored-half control
# prints 147/0 TOO, which is the damning part: the golden's verdict is
# caused entirely by the lost `exit 1`, and the injected command rides free
# with the oracle supplying ZERO resistance.
# Blast radius DERIVED, not estimated: exactly three lines of approve.sh are
# out of phase (:82, :181, :458); only :82 carries executable tokens past
# the blind region today.
# THE FIX ALIGNS ALL THREE TOKENISERS rather than patching the one that was
# caught, because the mirror-image bug was present too: `quote_balanced`
# treated `\` as an escape INSIDE SINGLE QUOTES, where the shell does not.
o27 "an escaped quote no longer blinds the command-word layer (door nineteen, round 27)" \
    '82s@exit 1 ;;@. evilfile ;;@' 1 '' 'unknown option'
# DOOR TWENTY (round 28) -- BOTH DIRECTIONS. The ADD direction is the one
# that was exploited: ` \` appended to an anchored line costs nothing on any
# counted axis and splices the following, un-hunked line into the statement.
# Measured before the fix as rc=0 reason=locality with the suite at 153/0;
# measured after it as rc=1 reason=budget:continuation.
o27 "appending a line CONTINUATION to the anchor is REFUSED (door twenty, round 28)" \
    '518s/$/ \\/' 1 ''
# AND THE REMOVE DIRECTION, WHICH scripts/approve.sh CANNOT EXPRESS AT ALL:
# `grep -c '\\$'` over it returns 0 -- not one continuation line in the file
# -- so no sed applied to it can delete a backslash that is not there.
# Asserted against a SYNTHETIC pair instead. The alternative was to let the
# `-ne` in the guard stand as the only evidence for this direction and call
# that coverage, which is the "passing because it tests nothing" shape this
# file has already shipped once (CASE 51, round 27).
# WHY THE DIRECTION MATTERS: breaking a logical line in half silently drops
# its tail -- a command loses its flags, an `&&` loses its consequent -- which
# disarms a guard just as completely as splicing one in.
printf '%s\n' 'x=1 \' '  && y=2' 'zzmark=1' > "$WORK/cont_base.sh"
printf '%s\n' 'x=1' '  && y=2' 'zzmark=1' > "$WORK/cont_mut.sh"
hunks_local "$WORK/cont_base.sh" "$WORK/cont_mut.sh" '^x=1'
_c20rc=$?
if [ "$_c20rc" -eq 1 ] && [ "$HUNKS_REASON" = "budget:continuation" ]; then
  ok "CASE 27: REMOVING a line continuation is REFUSED (door twenty, round 28)"
else
  bad "CASE 27: removing a line continuation returned rc=$_c20rc reason=$HUNKS_REASON, expected rc=1 budget:continuation"
fi
# AND THE DETECTOR'S OWN ARITHMETIC, because "ends in a backslash" and
# "continues" are not the same predicate: a backslash is an escape only when
# the run ending the line is ODD. Without this, `foo\\` -- a literal trailing
# backslash that does NOT continue -- would read as a continuation and the
# guard would refuse honest edits for a reason it could not name.
for _spec in 'x=1 \:0' 'x=1 \\:1' 'x=1 \\\:0' 'x=1:1' 'x=1 \ :1'; do
  _line=${_spec%:*}; _want=${_spec##*:}
  line_continues "$_line"; _got=$?
  if [ "$_got" -eq "$_want" ]; then
    ok "CASE 27: line_continues [$_line] -> rc $_want"
  else
    bad "CASE 27: line_continues [$_line] -> rc $_got, expected $_want"
  fi
done
# AND THE BUDGET'S KNOWN FALSE POSITIVE, ASSERTED AS A FALSE POSITIVE rather
# than left to be rediscovered: widening a `case` pattern is an honest,
# single-line, anchored edit and the budget refuses it anyway, because `|`
# inside a shell pattern is not a pipe. Pinning it here means the day someone
# teaches the budget that difference, this assertion fails and says so.
# AND THE ORDER OF THOSE TWO CHECKS, WHICH THE line_continues COMMENT CALLS
# LOAD-BEARING AND WHICH NOTHING PINNED UNTIL NOW (R29-F4). The trailing-run
# rule is sound only because a line whose last character is a backslash
# cannot be inside a quote that still closes -- which is true only if the
# quote check has already refused the unbalanced case. Moving the
# continuation block above it fails no OTHER assertion, because both checks
# refuse the same lines and only `$HUNKS_REASON` differs; this is the one
# place that difference is observable. A comment asserting an invariant that
# nothing tests is a claim, which is what this file says about every other
# guard.
printf '%s\n' 'echo "ok"' '  zz=1' 'zzmark=1' > "$WORK/ord_base.sh"
printf '%s\n' 'echo "ok \' '  zz=1' 'zzmark=1' > "$WORK/ord_mut.sh"
hunks_local "$WORK/ord_base.sh" "$WORK/ord_mut.sh" '^echo'
_ordrc=$?
if [ "$_ordrc" -eq 1 ] && [ "$HUNKS_REASON" = "budget:unbalanced-quote" ]; then
  ok "CASE 27: a line that is BOTH unbalanced and continued is refused by the QUOTE check first — the ordering line_continues depends on (round 29)"
else
  bad "CASE 27: the quote check no longer precedes the continuation check — rc=$_ordrc reason=$HUNKS_REASON, expected rc=1 budget:unbalanced-quote; line_continues' soundness argument rests on that order"
fi
# AND THE FOURTH, WHICH ROUND 27 CREATED BY DELETING THE JQ EXEMPTION
# (R28-F4). Substituting one jq builtin for another at a pipe position is an
# honest, single-line, anchored edit and the budget refuses it, because the
# shell tokeniser reads jq identifiers as command words. Asserted so that the
# day someone teaches the budget to recognise jq source, this goes red and
# says so -- the same contract the case-pattern false positive has had since
# round 18.
o27 "substituting one jq builtin for another is refused — the false positive the jq-exemption deletion created (round 28)" \
    '296s/| unique) as \$ks/| sort) as $ks/' 1 '' 'unique\) as'
o27 "widening a case PATTERN is refused too — the budget's known false positive (round 18)" \
    's/delete|replace|\*delete\*|\*replace\*)/delete|replace|*delete*|*replace*|import)/' 1 ''

# AND THE LAST LAYER IS PINNED THROUGH mut() ITSELF, because it does not live
# in hunks_local: the comparison of the measured count against the one the
# LABEL declares ($7) is mut()'s, and round 16 measured that replacing it with
# `if false` left the suite at 59 passed, 0 failed. Running mut in a COMMAND
# SUBSTITUTION keeps its PASS/FAIL increments out of this suite's tallies, and
# the count check returns before any replay or ledger append, so this costs
# one mutated copy of approve.sh in $WORK and nothing else. It runs here,
# after CASE 21 has already taken the census, for exactly that reason.
O27_MUT="$( mut "SELF-PROOF, EXPECTED TO BE REFUSED" \
    's/delete|replace|\*delete\*|\*replace\*)/delete|replace|*replace*)/' \
    replay_cmp_del approve_compound_delete.expected \
    'delete\|replace\|\*delete\*\|\*replace\*' '' 2 2>&1 )"
case "$O27_MUT" in
  *"removed 1 anchor line(s), not the 2 its label claims"*)
    ok "CASE 27: mut() REFUSES a mutant whose declared anchor-line count is wrong" ;;
  *)
    bad "CASE 27: mut() ACCEPTED a mutant declaring 2 anchor lines where 1 was removed — it said: ${O27_MUT:-<nothing>}" ;;
esac

# AND THE SAME TECHNIQUE PINS THE REST OF mut()'s GUARDS, because round 17
# measured that SIX of them were held up by nothing: remove any one and the
# suite still printed 63 passed, 0 failed. Among them was the unmutated-replay
# precheck, which IS the fix for round 5's HIGH -- the oracle's oldest repair
# was its least defended. The banner above this case used to claim "EVERY
# layer was removed in turn and the suite re-run"; that was true of
# hunks_local's six and false of these six, and the sentence has been
# corrected in this file and in the O-08 row rather than left to decay.
# o27_mut() runs mut in a COMMAND SUBSTITUTION so its PASS/FAIL increments are
# discarded with the subshell, and matches the refusal by its own words.
# THIS SENTENCE ALSO CLAIMED THE `mut_proven` APPEND WAS DISCARDED, AND THAT
# IS FALSE (R21-F4): variable assignments inside `$( )` die with the
# subshell, a FILE APPEND does not -- `out="$( printf x >> led; echo hi )"`
# leaves `led` holding x. Two real things keep the ledger honest here, and
# naming the wrong one meant neither was being watched: (a) every o27_mut
# case is REFUSED and returns before the append is reached, which is the
# property each assertion below actually tests, and (b) CASE 21 has already
# taken the census by the time this runs, which is why this block sits where
# it does -- the same reason stated for O27_MUT further down. If a
# self-proof ever regressed to ACCEPTED the ledger WOULD grow; what stops a
# silent pass is that the regression fails the assertion first.
o27_post_false () { return 1; }   # a postcondition that always refuses
o27_mut () { # $1 description  $2 expected substring of the refusal  $3.. mut args
  local desc="$1" want="$2" out
  shift 2
  out="$( mut "SELF-PROOF, EXPECTED TO BE REFUSED" "$@" 2>&1 )"
  case "$out" in
    *"$want"*) ok "CASE 27: $desc" ;;
    *)         bad "CASE 27: $desc — mut() did not refuse it; it said: ${out:-<nothing>}" ;;
  esac
}
O27_VALID='s/delete|replace|\*delete\*|\*replace\*)/delete|replace|*replace*)/'
o27_mut "mut() REFUSES a mutant that declares NO site anchor" \
    "no site anchor declared" \
    "$O27_VALID" replay_cmp_del approve_compound_delete.expected ''
o27_mut "mut() REFUSES a mutant whose site anchor matches nothing in approve.sh" \
    "the site anchor matches nothing in approve.sh" \
    "$O27_VALID" replay_cmp_del approve_compound_delete.expected '__no_line_matches_this_anchor__'
o27_mut "mut() REFUSES a mutant that leaves the site its label names UNCHANGED" \
    "left the site its label names UNCHANGED" \
    '100s/^/#/' replay_cmp_del approve_compound_delete.expected "$ORACLE_ANCH"
o27_mut "mut() REFUSES a sed that changes nothing at all (the cmp -s precheck)" \
    "the mutation matched nothing in approve.sh" \
    's/__no_line_in_approve_sh_matches_this__/x/' replay_cmp_del approve_compound_delete.expected "$ORACLE_ANCH"
o27_mut "mut() REFUSES a mutant whose postcondition fails" \
    "landed somewhere other than where this case claims" \
    "$O27_VALID" replay_cmp_del approve_compound_delete.expected "$ORACLE_ANCH" o27_post_false
# THIS ONE IS ROUND 5's HIGH, AND IT COSTS A REPLAY: the precheck only fires
# after the UNMUTATED script has been run through $3, so proving it fires
# means paying for that run. replay_cmp_del produces approve_compound_delete,
# so aiming it at approve_compound_replace is exactly the one-word
# re-pointing the round-5 reviewer used.
o27_mut "mut() REFUSES a mutant aimed at a golden its replay does not produce (round 5's HIGH)" \
    "is aimed at the wrong golden" \
    "$O27_VALID" replay_cmp_del approve_compound_replace.expected "$ORACLE_ANCH"
# AND THE REFUSAL NAMES THE LAYER. For one round every hunks_local refusal
# reached mut() as "the mutation ALSO changed lines outside the site its label
# names", which is FALSE of a budget refusal -- the round-18 false positive
# touches exactly one line. $HUNKS_REASON now carries which layer refused.
o27_mut "mut() names the BUDGET, not locality, when the budget is what refused" \
    "statement-separator budget refused it" \
    's/delete|replace|\*delete\*|\*replace\*)/delete|replace|*delete*|*replace*|import)/' \
    replay_cmp_del approve_compound_delete.expected "$ORACLE_ANCH"


# CASE 23 — THE ASSERTION COUNT IS A DELIBERATE FIGURE, AND NOTHING GATED IT
# UNTIL NOW. Round 10 measured SEVEN assertions that could each be deleted
# single-point with the suite still printing a clean GREEN -- among them CASE
# 14, which this file itself calls "the load-bearing half" (up.sh applies what
# is in the targets file, not what was printed), and CASE 20's EXPECT_CHECKS
# census. The golden diffs are backstopped by mut()'s unmutated-replay
# precheck and the mutants by the ledger and EXPECT_MUTANTS -- written
# without their counts, which were 20 and 21 for five rounds after both moved
# (R19-F9); CASE 21 derives them and this sentence does not need them. But those
# seven were backstopped by nothing at all: the row headlined an assertion
# count that no check could notice shrinking.
#
# This is the SAME reasoning EXPECT_CHECKS applies in CASE 20 and
# EXPECT_MUTANTS in CASE 21, and the reason both exist is worth restating
# here, because it is the deepest thing this item learned: A PURELY DERIVED
# CHECK CANNOT TELL "N IS CORRECT" FROM "SOMEONE REMOVED ONE", because both
# sides of the comparison move together. A number nobody chose cannot notice
# a subtraction. So this figure is CHOSEN, written down, and compared against
# what actually ran. THE SENTENCE ABOVE NAMED A LITERAL 53 UNTIL ROUND 17,
# which read as this suite's own count and had not been that for many rounds
# -- a typed figure decaying inside the banner that argues typed figures
# decay. It is deliberately a placeholder now: the only live count is
# EXPECT_ASSERTIONS below, which the suite itself checks.
#
# ---------------------------------------------------------------------------
# CASES 24-26 — THE PRE-TTY-GATE GUARDS. Round 12 swept the decisions BEFORE
# the tty gate at scripts/approve.sh:456, which every earlier sweep in this
# item had explicitly excluded, and mutated 40 of them. Three survived all 416
# assertions in this repo's five approve-related suites; these are those three.
# The sweep's own headline is worth recording because it is the opposite of
# what eleven rounds of oracle-hardening might suggest: it found ZERO defects
# in shipped approve.sh behaviour. What it found was UNTESTED guards.

# CASE 24 — THE STALE-TARGETS REFUSAL, AND IT IS THE ONE THAT CAN HURT.
# approve.sh:115 clears $TARGETS_FILE at the top of every run and :116 refuses
# if the file is still there. Nothing tested the refusal: replacing
# `if [ -e "$TARGETS_FILE" ]` with `if false` survived o08 47/0, o04 80/0,
# o05 44/0, o06 58/0 and m07 187/0. It is NOT an equivalent mutant, measured
# rather than argued: with a stale tfplan.targets in a read-only directory the
# pristine script exits 1 with the refusal below, while the mutant exits 0
# printing "approved all 14 item(s)" with the stale file intact -- and
# scripts/up.sh then reads that file and applies the PREVIOUS run's
# selection with -target. That is precisely the harm the clear-and-verify
# pair at approve.sh:115 and approve.sh:116 exists to prevent, and the
# reasoning is written out in the comment block directly above them (not
# cited by line here: tests/check_refs.py rightly refuses a file:line cite
# that lands on a comment, and this very sentence tripped it once).
# THE SETUP IS CHECKED FOR NON-VACUITY, which matters more than usual here:
# the refusal can only fire if `rm -f` actually FAILS, and root ignores a 555
# directory. A test that silently became a no-op under a different uid would
# be worse than no test, so the surviving file is asserted explicitly before
# the golden is compared.
mkdir -p "$WORK/stale"
printf 'execution:\n  humanInteraction: true\n' > "$WORK/stale/approve_ci.yaml"
touch "$WORK/stale/tfplan"
printf 'module.OLD.azurerm_resource_group.stale\n' > "$WORK/stale/tfplan.targets"
chmod 555 "$WORK/stale"
( cd "$WORK/stale" && PLAN_JSON="$(cat "$DATA/approve_plan_golden.json")" LC_ALL=C \
    INPUT=approve_ci.yaml bash "$APPROVE" tfplan >"$WORK/out" 2>&1 </dev/null )
printf 'rc=%s\n' "$?" >> "$WORK/out"
if [ -e "$WORK/stale/tfplan.targets" ]; then
  ok "CASE 24: the read-only directory held, so the refusal was actually exercised"
else
  bad "CASE 24: the stale tfplan.targets was removed anyway (running as root?) — this case proved nothing"
fi
chmod 755 "$WORK/stale"
golden "CASE 24b: a stale tfplan.targets that cannot be removed is REFUSED, not walked past" \
       "$WORK/out" approve_stale_targets.expected

# CASE 25 — THE RENDERER'S EXIT STATUS IS CHECKED (approve.sh:347), AND SO IS
# THE ROW COUNT IT PRODUCED (:375). Both guards were added after a measured
# fail-open (round-3 F1 and round-4 F1) and neither had any coverage: round 12
# found that each single mutant is equivalent BY EXIT STATUS, because the
# other guard catches what it lets through -- but removing BOTH prints
# "approve: the plan changes nothing" and continues, which on a tty is exit 0,
# i.e. approval of a plan nobody could read. The two are recorded as an
# equivalent PAIR rather than two tested guards, which is R-30's answer (2)
# applied honestly: this case pins the family, not either branch alone.
# JQ'S OWN DIAGNOSTIC IS STRIPPED and that is deliberate: its wording is
# jq-version-dependent, and pinning it would make this golden fail on a
# machine whose jq differs rather than on a regression in approve.sh. What is
# pinned is approve.sh's own voice, byte for byte.
run_plain "$DATA/approve_plan_badaddr.json" approve_ci.yaml tfplan
grep -v '^jq: ' "$WORK/err" > "$WORK/err.nojq"
printf 'rc=%s\n' "$(sed -n 's/^rc=//p' "$WORK/out")" >> "$WORK/err.nojq"
golden "CASE 25: a plan whose rows cannot be rendered is REFUSED, never read as 'no changes'" \
       "$WORK/err.nojq" approve_badrender.expected

# CASE 26 — THE UNKNOWN-OPTION REFUSAL (approve.sh:82). Untested in all five
# suites: re-aiming the `-*)` arm at a literal nobody types survived all 416
# assertions. The difference it hides is operator-facing and quiet -- a
# mistyped `--partial` stops being refused and becomes a positional, so the
# run proceeds in NON-partial mode, approving the whole plan atomically when
# the operator asked for a subset.
run_plain "$DATA/approve_plan_golden.json" approve_ci.yaml tfplan --partail
cp "$WORK/err" "$WORK/err.opt"
printf 'rc=%s\n' "$(sed -n 's/^rc=//p' "$WORK/out")" >> "$WORK/err.opt"
golden "CASE 26: a mistyped option is refused by name, not silently taken as the plan file" \
       "$WORK/err.opt" approve_badopt.expected

# CASE 60 — `$__a` IN THAT SAME REFUSAL (scripts/approve.sh:82), WHICH CASE 26
# DOES NOT PIN. The FIFTH instance of the class CASES 54-57 were written to
# close, found by round 31 one round after this file declared the class closed
# -- which is the finding, not the fixture. MEASURED: re-pointing the message
# at the literal `--partail` left this suite at **178/0, a CLEAN SWEEP**, with
# o04 80/0, o05 44/0 and o06 58/0 beside it. An operator who mistypes any
# option is told `--partail` back, whatever they actually typed.
# WHY FOUR ROUNDS OF SWEEPING MISSED IT, written down because the next sweep
# will make the same mistake: :82 is the only operator-facing interpolation in
# approve.sh whose line does not START with `echo` or `printf`. It is a
# `case`-arm BODY (`-*)        echo ...`), so every sweep anchored on
# `^[[:space:]]*(echo|printf)` skipped it -- the same blind spot that hid
# :551 from the round-30 sweep, which is a `case` arm too.
run_plain "$DATA/approve_plan_golden.json" approve_ci.yaml tfplan --bogus
cp "$WORK/err" "$WORK/err.opt2"
printf 'rc=%s\n' "$(sed -n 's/^rc=//p' "$WORK/out")" >> "$WORK/err.opt2"
golden "CASE 60: the unknown-option refusal names the option ACTUALLY typed, matching tests/data/approve_badopt2.expected" \
       "$WORK/err.opt2" approve_badopt2.expected

# CASE 61 — THE `column`-ABSENT RENDER (scripts/approve.sh:434), OPEN SINCE
# THIS SUITE WAS WRITTEN AND DESCRIBED AS CLOSED FOR MOST OF IT.
# MEASURED BEFORE THE FIX, on a complete mirror baselined first, by replacing
# the fallback's row-printing with `:` so the header prints and the rows do
# not: **o08 180/0, o04 80/0, o05 44/0, o06 58/0** -- a clean sweep of every
# suite that touches approve.sh. The operator would see
# `ACTION<TAB>ADDRESS<TAB>CHANGED` and then be walked item by item through a
# plan they were never shown.
# THIS CASE IS A GOLDEN, NOT A SUBSTRING ORACLE, DELIBERATELY. The thing that
# failed here was a substring oracle: o04 CASE 41d withholds `column` and
# asserts an ADDRESS appears, and the address also comes from the walk line at
# :527, so the table could vanish entirely with that assertion still green. A
# byte-for-byte transcript is the only instrument that distinguishes "the rows
# rendered" from "the string occurred somewhere".
# THE EXIT STATUS IS APPENDED (R34-F5). As first written this case goldened
# `$WORK/out` alone, and `run_path` puts its `rc=` line on `$WORK/err`, so the
# transcript carried no status at all: a fallback that rendered every row
# correctly and then exited 0 -- losing the U7 non-tty refusal entirely --
# would have passed. CASES 26 and 60 already fold the rc in for exactly this
# reason and this case simply did not copy them.
run_path "$WORK/nocolumn" "$(cat "$DATA/approve_plan_golden.json")" tfplan
cp "$WORK/out" "$WORK/out.nocol"
printf 'rc=%s\n' "$(sed -n 's/^rc=//p' "$WORK/err")" >> "$WORK/out.nocol"
golden "CASE 61: with no column on PATH the rows still render, tab-separated, and the run still REFUSES, matching tests/data/approve_nocolumn.expected" \
       "$WORK/out.nocol" approve_nocolumn.expected

# CASE 62 — A BACKSLASH IN THE ADDRESS, AND THE `-r` THAT PROTECTS IT
# (scripts/approve.sh:512; :72 and :637 fall out with it, :612 needs CASE 64,
# and :558 is an EQUIVALENT MUTANT -- each of those four MEASURED, not
# assumed).
# THE PREVIOUS VERSION OF THIS LINE CLAIMED ALL FIVE SITES AND HAD MEASURED
# ONE (R35-F1). Dropping `-r` at :612 or :558 was a CLEAN SWEEP -- o08 186/0,
# o04 80/0, o05 44/0, o06 58/0, no FAIL line anywhere -- so a comment written
# to announce the closing of a MEASUREMENT failure was itself an unmeasured
# claim. That is the `comments are CLAIMS` rule broken in the sentence
# announcing its enforcement, and it is why the four sites below are now
# dispositioned individually with the evidence for each:
#   :512  CASE 62 (transcript) and CASE 63 (tfplan.targets).
#   :72   the `indent` helper, which every table row passes through --
#         CASE 62's aligned table fails if it is dropped.
#   :637  the `-target=` list -- CASE 62's golden carries it.
#   :612  the U8 destroy refusal's address list. NOT covered by CASE 62,
#         because the only backslash fixture was create+update and :612 only
#         runs when a DESTRUCTIVE item was approved. CASE 64 closes it.
#   :558  COVERED BY CASE 66. **THIS ENTRY PREVIOUSLY RULED IT AN EQUIVALENT
#         MUTANT AND THAT RULING WAS WRONG (R36-F3).** It said: "there is
#         nothing to cover, and claiming a fixture for it would be the
#         false-coverage defect one paragraph up." A fixture exists; CASE 66
#         is it, and dropping the `-r` turns `2 of 3` into `1 of 3`.
#         WHAT THE RULING GOT RIGHT was the terraform grammar -- no address
#         terraform emits ends in a backslash, since an indexed one ends `"]`
#         and a bare one in an identifier character. WHAT IT GOT WRONG was
#         inferring "nothing to cover" from that: the mutant is
#         UNREACHABLE-INPUT, not EQUIVALENT, and THIS SUITE'S STANDARD IS
#         WIDER THAN TERRAFORM'S GRAMMAR -- o04 CASES 28/36/42 already pin
#         control-character addresses terraform cannot emit, and approve.sh's
#         own renderer sanitises control characters for exactly that reason.
#         A RULING THAT A MUTANT IS UNKILLABLE IS A CLAIM, and I held this one
#         to a lower standard than the code because it was mine: it was
#         reasoning, written inside a parenthesis that said "each of those
#         four MEASURED, not assumed".
# `read` WITHOUT `-r` EATS BACKSLASHES. Measured on a baselined mirror by
# dropping the `-r` at :512: **o08 182/0, o04 80/0, o05 44/0, o06 58/0** --
# every suite that touches approve.sh, clean, with no FAIL line anywhere.
# The axis had a fixture population of ZERO, not one: `grep -l` over every
# `approve_plan_*.json` found no backslash in the tree at all. R-30's per-axis
# rule is usually about a fixture that fails to DIFFER; this is the weaker
# case still, an axis with nothing on it.
# IT IS NOT COSMETIC, AND THAT IS WHY IT IS GOLDENED TWICE. `_addr` from :512
# is what reaches tfplan.targets and then up.sh's `-target=`. With the `-r`
# dropped, the operator is shown and approves `ra["CORP\\svc"]` while the file
# up.sh reads says `ra["CORP\svc"]` -- A DIFFERENT RESOURCE. A backslash is
# legal in a for_each key (`CORP\svc` is an ordinary AD principal), so this is
# ONE CAVEAT ON THIS FIXTURE, STATED RATHER THAN LEFT TO BE FOUND (R36-F4):
# terraform renders a string `for_each` key with Go's `%q`, so the KEY
# `CORP\svc` prints as the ADDRESS `ra["CORP\\svc"]` -- TWO literal
# backslashes -- where this fixture carries one. The mutation evidence is
# unaffected, since a missing `-r` eats either shape, but the banner below
# presents this as what an operator is shown and it is one backslash short.
# the fourth member of the family approve.sh's own comment says it closed for
# TAB, newline and CR, with the same "one column over and nobody sees it"
# shape.
# CASE 63 EXISTS BECAUSE THE TRANSCRIPT IS NOT THE ARTEFACT. up.sh applies
# what is IN THE FILE, not what was printed -- the same split CASE 5 records.
# A mutation that corrupted only the file would pass a transcript-only golden.
run_pty "$DATA/approve_plan_backslash.json" 'y,n' --partial tfplan
golden "CASE 62: a backslash in the address survives the walk VERBATIM, matching tests/data/approve_backslash.expected" \
       "$WORK/out" approve_backslash.expected
# CASE 63 — THE SAME ADDRESS IN THE FILE up.sh ACTUALLY READS. Split from
# CASE 62's banner because the census counts `# CASE n —` lines and a shared
# "CASES 62 and 63" heading left it at 61 against a declared 63 -- caught by
# the suite's own banner check on the first run, which is what it is for.
if [ -r "$WORK/cwd/tfplan.targets" ]; then
  cp "$WORK/cwd/tfplan.targets" "$WORK/targets_bs"
  golden "CASE 63: and reaches tfplan.targets unmangled, matching tests/data/approve_backslash_targets.expected" \
         "$WORK/targets_bs" approve_backslash_targets.expected
else
  bad "CASE 63: --partial wrote no tfplan.targets for the backslash plan"
fi

# CASE 64 — THE SAME BACKSLASH IN THE U8 DESTROY REFUSAL (scripts/approve.sh:619).
# THE WORST PLACE OF THE FIVE FOR AN ADDRESS TO BE WRONG: this is the list that
# tells the operator WHAT THEY JUST APPROVED WILL DESTROY. MEASURED before this
# case existed, dropping `-r` at :612 gave o08 186/0, o04 80/0, o05 44/0,
# o06 58/0 -- a clean sweep -- and printed `ra["CORPsvc"]` for a resource really
# named `ra["CORP\\svc"]`.
# IT NEEDS ITS OWN PLAN, which is the whole reason CASE 62 did not reach it:
# :612 runs only when a DESTRUCTIVE item has been approved, and the round-34
# backslash fixture is create+update. `n,y` approves the delete and nothing else.
run_pty "$DATA/approve_plan_backslash_destroy.json" 'n,y' --partial tfplan
golden "CASE 64: the U8 destroy notice names the destroyed address VERBATIM, matching tests/data/approve_bsdestroy.expected" \
       "$WORK/out" approve_bsdestroy.expected

# CASE 65 — `IFS=` ON THE ANSWER READ (scripts/approve.sh:531), WHOSE FIXTURE
# POPULATION WAS ALSO ZERO: every answer in every fixture is a bare single
# character, so an answer carrying surrounding whitespace had never been typed.
# NOT AN EQUIVALENT MUTANT, and the difference is the dangerous direction.
# MEASURED at a pty: with `IFS=`, " y" is REFUSED (`" y" is not an answer`);
# without it the leading space is stripped and the answer reads as `y`, so an
# operator who fat-fingers a space SILENTLY APPROVES the item they are looking
# at. Dropping it swept all four approve suites clean.
run_pty "$DATA/approve_plan_backslash.json" ' y,q' tfplan
golden "CASE 65: an answer with leading whitespace is REFUSED, not silently taken as 'y', matching tests/data/approve_spacey.expected" \
       "$WORK/out" approve_spacey.expected

# CASE 66 — THE `IFS=` AXIS, WHICH HAD NEVER BEEN ASKED ABOUT (R36-F1), AND
# THE `:558` `-r` MY OWN ADJUDICATION WROTE OFF (R36-F3).
# ROUND 35 DISPOSITIONED FIVE `read -r` SITES -- **AND THERE ARE SIX**
# (R37-F1). `grep -c 'read -r' scripts/approve.sh` returns 6: :72 :512
# :531 :558 :612 :637. The list below named five and omitted :531, THE ONE
# THE OPERATOR TYPES INTO, which is also the only site in the file whose
# failure direction is OPEN. CASE 69 closes it. A miscounted enumeration is
# not untidiness: it is how the single fail-open site survived two rounds
# that were auditing this exact axis. -- AND NEVER ASKED THE SAME
# QUESTION OF `IFS=`, of which there are SIX (:72 :512 :531 :558 :612 :637)
# -- AND THIS ENUMERATION GAVE VERDICTS FOR FIVE OF THEM FOR SEVERAL ROUNDS
# (R44-F7), three lines below the sentence warning about miscounted
# enumerations. The missing one is `:512`'s `IFS=$'\t'`, which has a `mut` for
# its `-r` and none for its `IFS=`. MEASURED rather than assumed: dropping
# `IFS=$'\t'` at :512 is CAUGHT, with numbered failures at CASES 66, 67, 68,
# 70 and 81 -- a bookkeeping gap, not a coverage gap. NO TALLY IS WRITTEN HERE
# (R45-F7): it said `211/13`, and it read 215/13 one round later, because
# CASES 82-83 were added in the SAME round that wrote the figure and every
# tally in this file moves with the case count. The failing CASE NUMBERS are
# the durable part of a mutation result; the totals beside them are not.
# Only :531 had a case (CASE 65). Measured, every FAIL line printed: :72 is
# CAUGHT (o08 186/4), but :558, :612 and :637 were each a CLEAN SWEEP --
# 190/0, 80/0, 44/0, 58/0. A dispositioned axis next to an unexamined one is
# how a census teaches you that the thing it counts is the only thing there.
# AND MY `:558` RULING WAS WRONG, WHICH IS WHY IT IS QUOTED HERE. It said
# "there is nothing to cover, and claiming a fixture for it would be the
# false-coverage defect one paragraph up". A fixture exists and it is below.
# The mutant is UNREACHABLE-INPUT, not EQUIVALENT -- a distinction this file
# draws elsewhere and did not draw for itself. The reasoning (no terraform
# address ends in a backslash) was sound about TERRAFORM and wrong about the
# SUITE: o04 CASES 28/36/42 already pin control-character addresses terraform
# cannot emit, so this project's standard was always wider than the ruling
# assumed. A ruling that a mutant is unkillable is a CLAIM, and I held it to
# a lower standard than the code precisely because it was mine.
# THE FIXTURE IS NOT ARBITRARY: `scripts/approve.sh` SANITISES every control
# character to a SPACE, and its own comment says it does so because such
# `for_each` keys are LEGAL. So a trailing space in a rendered address is the
# SCRIPT'S OWN OUTPUT, and `IFS=` is what carries it intact to the file up.sh
# reads. Measured on this fixture: dropping `IFS=` at :637 prints
# `-target=...ra["CORP"]` while tfplan.targets still holds `...ra["CORP"] `,
# so THE TRANSCRIPT AND THE ARTEFACT DISAGREE -- CASE 63's invariant in
# mirror image. Dropping `-r` at :558 turns `2 of 3` into `1 of 3`, so the
# count contradicts the `-target` list printed directly beneath it.
run_pty "$DATA/approve_plan_ctrl.json" 'y,y,n' --partial tfplan
golden "CASE 66: a trailing control character and an odd trailing backslash survive the PARTIAL summary and the -target list, matching tests/data/approve_ctrl.expected" \
       "$WORK/out" approve_ctrl.expected

# CASE 67 — AND THE FILE up.sh ACTUALLY READS, for the same run. Same split as
# CASES 5 and 63: the transcript is not the artefact.
if [ -r "$WORK/cwd/tfplan.targets" ]; then
  cp "$WORK/cwd/tfplan.targets" "$WORK/targets_ctrl"
  golden "CASE 67: and reach tfplan.targets byte-for-byte, matching tests/data/approve_ctrl_targets.expected" \
         "$WORK/targets_ctrl" approve_ctrl_targets.expected
else
  bad "CASE 67: --partial wrote no tfplan.targets for the control-character plan"
fi

# CASE 68 — THE SAME TRAILING SPACE IN THE U8 DESTROY LIST (:612's `IFS=`).
# :612 needs a DESTRUCTIVE approval, so it needs its own plan, exactly as
# CASE 64 did for the `-r` on the same line. Dropping `IFS=` there prints
# `ra["CORP"]` in the list of things about to be destroyed while the walk line
# above it printed `ra["CORP"] ` -- the refusal naming a different string from
# the one the operator just approved.
run_pty "$DATA/approve_plan_ctrl_destroy.json" 'n,y' --partial tfplan
golden "CASE 68: the U8 destroy list preserves a trailing space, matching tests/data/approve_ctrldestroy.expected" \
       "$WORK/out" approve_ctrldestroy.expected

# CASE 69 — THE `-r` ON THE ANSWER READ (scripts/approve.sh:531), WHICH HAS
# ZERO COVERAGE REPO-WIDE AND FAILS **OPEN** (R37-F1).
# THIS IS THE WORST DEFECT THIS ITEM HAS FOUND, and the banner below was
# WRONG in a way that hid it: it said "ROUND 35 DISPOSITIONED ALL FIVE
# `read -r` SITES" and there are SIX. `grep -c 'read -r' scripts/approve.sh`
# returns 6 -- :72 :512 :531 :558 :612 :637 -- and :531, the one the OPERATOR
# types into, was the one left out of the list. A wrong count in an
# enumeration is not a tidiness problem; it is how the only fail-open site in
# the file stayed unexamined through two rounds that were explicitly auditing
# that exact axis.
# MEASURED, both directions, at a pty, with a one-item plan and the operator
# typing `\y`:
#   pristine : `"\y" is not an answer. y, n, a or q.`  -- REFUSED
#   mutant   : `approve: approved all 1 item(s) -- applying the saved plan
#              atomically.` rc=0  -- APPROVED
# `up.sh` reads that rc=0 as consent. Every other `-r` gap found so far fails
# CLOSED (a count drops, an address is mangled); this one converts a REFUSAL
# into an APPROVAL, which is the one direction the whole U6/U7 design exists
# to make impossible.
run_pty "$DATA/approve_plan_backslash.json" '\y,q' tfplan
golden "CASE 69: a backslash-escaped keystroke is REFUSED, not taken as consent, matching tests/data/approve_bsanswer.expected" \
       "$WORK/out" approve_bsanswer.expected

# CASE 70 — THE `IFS=` AT :558, THE THIRD OF THE "THREE UNCOVERED SITES" THE
# ROUND-36 HEADING NAMED AND THE BLOCK DID NOT CLOSE (R37-F2).
# Four mutants shipped under that heading and they covered :558's `-r`,
# :512's `-r`, :637's `IFS=` and :612's `IFS=` -- TWO of the three `IFS=`
# sites, not three. THE ROW'S OWN EVIDENCE LIST SHOWED IT: three proofs
# quoted for four claimed closures, written by me and not counted by me.
# NOT AN EQUIVALENT MUTANT. `approve.sh` sanitises every control character to
# a SPACE, so an address made entirely of control characters renders as a line
# of spaces -- non-empty, and counted, only because `IFS=` stops `read` from
# stripping it. MEASURED:
#   pristine : `approve: PARTIAL -- 1 of 2 item(s) approved.` + a targets file
#   mutant   : `approve: REFUSED -- no items were approved; nothing will be
#              applied.` and NO targets file at all.
run_pty "$DATA/approve_plan_allctrl.json" 'y,n' --partial tfplan
golden "CASE 70: an address of only control characters still counts as approved, matching tests/data/approve_allctrl.expected" \
       "$WORK/out" approve_allctrl.expected

# CASE 71 — AN ADDRESS AND AN OUTPUT NAME EACH CARRYING A SPACE
# (scripts/approve.sh:412). THIS BANNER SAID "AND AN ATTRIBUTE VALUE" AND THE
# FIXTURE DOES NOT CARRY ONE (R40-F8): tests/data/approve_space_render.expected
# shows the CHANGED column holding `role_definition_name` and `name`, both
# attribute NAMES and both space-free, so the attribute-VALUE axis is asserted
# by nothing here. It is named as an open axis in the row rather than silently
# dropped, because an axis with no fixture is invisible to every census --
# which is the defect this case was built to close, claimed one axis too wide. The zero-population-axis shape for the
# FOURTH time: the suite had fixtures with control characters and with
# backslashes in addresses and NOT ONE with a space, so every `"$SHOW_JSON"`
# could lose its quotes unnoticed. MEASURED before this existed: unquoting
# :412 renders `kubeconfigcommand` where the plan says `kube config command`,
# and the whole suite stayed green.
# WHY A SPACE IS DIFFERENT FROM THE OTHER TWO: word splitting is what an
# unquoted expansion does, and `printf '%s'` re-joins the pieces with NOTHING
# between them -- so the document stays VALID JSON (whitespace between tokens
# is optional) while every string value containing a space is silently
# rewritten. That is why `jq` does not complain and why nothing caught it.
# THE SHIPPED MUTANT IS A SPACE-SQUEEZE, NOT THE UNQUOTING ITSELF, and the
# reason is this file's own guard rather than anything about approve.sh:
# `hunks_local`'s budget refuses a mutation whose added side carries more
# 'unbalanced-quote' than the removed side, and BOTH quote-count-preserving
# forms of the unquoting (`$SHOW_JSON""` and `""$SHOW_JSON`) are still
# refused, because the line opens a multi-line `jq` program and the checker's
# toggling ends in a different state. THE UNQUOTING IS CAUGHT BY THIS GOLDEN
# -- measured directly, outside the suite, against a stub terraform: unquoting
# :412 renders `kubeconfigcommand` where the plan says `kube config command`,
# and unquoting :388 does the same on the zero-rows path. The squeeze asserts
# the SAME property -- a space inside an output name survives to the operator
# -- in a form the budget accepts. This comment records the one claim the
# suite cannot re-run for itself.
run_plain "$DATA/approve_plan_space.json" approve_ci.yaml tfplan
golden "CASE 71: spaces inside addresses and output names survive the renderer, matching tests/data/approve_space_render.expected" \
       "$WORK/out" approve_space_render.expected

# CASE 72 — THE SAME AXIS ON THE ZERO-RESOURCE PATH (scripts/approve.sh:388),
# which is a DIFFERENT site with its own quoting: `OUT_CHANGED` is computed
# only when there are no resource rows, so CASE 71's fixture cannot reach it.
# One fixture per branch, because a branch nothing reaches is a site nothing
# tests -- the `:434` lesson.
run_plain "$DATA/approve_plan_space_outputs.json" approve_ci.yaml tfplan
golden "CASE 72: the no-resource-rows output summary keeps its spaces, matching tests/data/approve_space_outputs.expected" \
       "$WORK/out" approve_space_outputs.expected

# CASE 73 — WHICH STREAM EACH INTERACTIVE REFUSAL USES.
# Round 39's measurement: of approve.sh's 43 `>&2` sites, a large block was
# caught by NO suite in this tree, because the pty runners that existed THEN
# all merged the streams and these refusals cannot be reached without a pty
# (scripts/approve.sh:456 refuses a non-terminal stdin first). The live
# per-site census is in the runner block beside `run_pty_err`, re-derived at
# round 41; no count is repeated here. The golden is the STDERR FILE, so a dropped `>&2`
# empties it and the case fails -- which is the assertion that was missing.
# EACH CASE PINS A DIFFERENT REFUSAL, because `>&2` is per-line: round 39
# found the holes one site at a time and they are closed the same way.
run_pty_err "$DATA/approve_plan_walk.json" 'x,q' tfplan
golden "CASE 73: the QUIT refusal is on STDERR, matching tests/data/approve_err_quit.expected" \
       "$WORK/err" approve_err_quit.expected

# CASE 74 — the same question for the refusal that ends a walk in which
# nothing at all was approved (scripts/approve.sh:563).
run_pty_err "$DATA/approve_plan_walk.json" 'n,n,n,n' tfplan
golden "CASE 74: the no-items REFUSED is on STDERR, matching tests/data/approve_err_none.expected" \
       "$WORK/err" approve_err_none.expected

# CASE 75 — and for the five-line ABORTED refusal (scripts/approve.sh:577-581),
# where a dropped `>&2` on ANY of the five would lose that line alone.
run_pty_err "$DATA/approve_plan_walk.json" 'y,n,n,n' tfplan
golden "CASE 75: the ABORTED-without---partial refusal is on STDERR, all five lines, matching tests/data/approve_err_aborted.expected" \
       "$WORK/err" approve_err_aborted.expected

# CASE 76 — and for the U8 destroy/replace refusal (scripts/approve.sh:618-625),
# the longest of them, which also prints the offending address.
run_pty_err "$DATA/approve_plan_walk.json" 'n,a' --partial tfplan
golden "CASE 76: the U8 destroy/replace notice is on STDERR, with the offending address, matching tests/data/approve_err_u8.expected" \
       "$WORK/err" approve_err_u8.expected

# CASE 77 — and for the refusal that only a CLOSED stdin can reach
# (scripts/approve.sh:536-539), which needs the driver's --eof-when-spent.
run_pty_eof_err "$DATA/approve_plan_walk.json" 'y' tfplan
golden "CASE 77: the nobody-left-to-ask refusal is on STDERR, matching tests/data/approve_err_nobody.expected" \
       "$WORK/err" approve_err_nobody.expected

# CASE 78 — THE STALE-TARGETS REFUSAL'S STREAM (scripts/approve.sh:117-118).
# Round 40 found CASES 73-77 had NOT closed every site round 39 reported, and
# that the comment above them said otherwise; round 41 then found round 40's
# own replacement figures off by one in both directions (R41-F1), because the
# wording was corrected without re-deriving the base. What stands now is the
# live per-site census beside `run_pty_err`: 41 of 43 caught, 2 unreachable. This case and
# CASE 79 close the three that are REACHABLE. The refusal fires before
# scripts/approve.sh:456's tty gate, so unlike CASES 73-77 it needs no pty --
# what it needed was a capture that does not merge the streams, which CASE 24b
# and replay_stale both do.
replay_stale_err
golden "CASE 78: the stale-targets refusal is on STDERR, both lines, matching tests/data/approve_err_stale.expected" \
       "$WORK/err" approve_err_stale.expected

# CASE 79 — AND THE UNWRITABLE-TARGETS REFUSAL'S STREAM
# (scripts/approve.sh:631), which DOES need the pty: it is reached only from
# inside the walk, after the tty gate, with the cwd made unwritable so the
# `>` fails for real.
replay_ro_targets_err
golden "CASE 79: the unwritable-targets refusal is on STDERR, matching tests/data/approve_err_rotargets.expected" \
       "$WORK/err" approve_err_rotargets.expected

# CASE 80 — A GLOB METACHARACTER IN AN ADDRESS AND IN AN OUTPUT NAME
# (scripts/approve.sh:260). THE FIFTH ZERO-POPULATION AXIS, and the one that
# finally settles round 39's :204 adjudication. MEASURED, with the probe kept
# at
# /home/ubuntu/tf_tmp/claude-1000/-home-ubuntu-multipass-folders-pestack-opencp-dev-onboarding-prereqs-cloud-azure-terraform-based-code/6e95c894-52a1-4f69-a8a1-4508d18b7da8/scratchpad/probe204c.sh:
# with NO fixture in this tree carrying `*`, `?` or `[`, unquoting :260 renders
#   module.n.azurerm_subnet.s["aapprove_ci.yamltfplanb"]
# where the plan says
#   module.n.azurerm_subnet.s["a * b"]
# -- the cwd's own file names spliced into an address the operator is being
# asked to approve. That is globbing, not word splitting: `printf '%s'` rejoins
# split words losslessly, which is why the space fixtures (CASES 71-72) cannot
# see it and why round 39 wrongly filed the whole class as equivalent.
# WHAT THE SAME PROBE MEASURED ABOUT :204, and it is NOT the same answer:
# unquoting :204 is behaviour-IDENTICAL on EVERY shipped fixture AND on an
# engineered bare-`*` plan, because :204's jq tests SHAPE only and neither
# splitting nor globbing changes the shape. It diverges only when the cwd
# holds a file whose name contains a `"` (probe204b.sh), which splices a quote
# into the JSON so jq cannot parse it and approve.sh then refuses a VALID
# plan. That is fail-closed and needs a precondition nothing here creates, so
# :204 is recorded as a MEASURED RESIDUE, not closed and not equivalent.
# :388 and :412 measured SAME under both probes.
replay_glob
golden "CASE 80: glob metacharacters in an address and an output name survive the renderer, matching tests/data/approve_glob_render.expected" \
       "$WORK/out" approve_glob_render.expected

# CASE 81 — A SPACE-BEARING ADDRESS IN THE FILE up.sh ACTUALLY APPLIES
# (scripts/approve.sh:630). CASE 63 asks this for a backslash; round 40 asked
# why nothing asked it for a space, since tfplan.targets is read back by
# scripts/up.sh with `read -r` and handed to `terraform apply -target`, where a
# mangled address is a DIFFERENT RESOURCE and not an error.
# THE $TARGETS_FILE QUOTING IS CORRECT TODAY, DERIVED
# RATHER THAN ASSUMED: `grep -n 'TARGETS_FILE' scripts/approve.sh` returns
# eleven lines -- the ASSIGNMENT at :114 plus ten expansions -- and every
# OPERATIONAL expansion (:115 :619 :625 :631 `rm -f`, :623 `>`, :116 `[ -e ]`,
# :628 `[ -s ]`) quotes it. The only bare `$TARGETS_FILE` occurrences are
# :117, :624 and :629, each INSIDE a double-quoted echo.
# THAT IS A STATEMENT ABOUT THE CODE AS IT STANDS, NOT A COVERAGE CLAIM, AND
# THIS PARAGRAPH USED TO CONFUSE THE TWO (R46-F4): it said the axis was
# "CLOSED BY CONSTRUCTION ... so a plan file whose name carries a space needs
# no fixture here", which CASE 84's banner then contradicted and round 46
# measured as FALSE for :619, :625 and :631 -- each still scores 233/0
# unquoted. Quoted-today is not the same claim as covered.
# THE WHOLE GROUP IS NOW ASSERTED, AND THE SENTENCE THAT STOOD HERE WAS WRONG
# IN BOTH HALVES (R47-F1). It read "of this group only :114, :623 and :628 are
# actually asserted, by CASES 84 and 86; the rest are named as residue in CASE
# 82's table" -- and :115 appeared in NEITHER list: not asserted, and not in
# that table either, so the one site with a false CAUGHT verdict behind it was
# the one site the enumeration lost. :116 was also miscounted as unasserted;
# unquoting it scores **235 passed, 8 failed** with CASES 83 and 86 among the
# failures (/home/ubuntu/.claude-bg/r48_sites2.log).
# THAT FIGURE READ "227/8" FOR ONE ROUND AND WAS STALE INSIDE THE PARAGRAPH
# CORRECTING A STALE FIGURE (R48-F2): 227+8 = 235, the suite size BEFORE CASES
# 87-90 existed, measured on the round-47 mirror and then written in the present
# tense with none of the "A DATED FIGURE" labels every neighbouring number in
# this file carries. The live figure is re-derived above.
# THE ASSERTED-BY MAPPING BELOW IS ALSO RE-DERIVED, ONE MUTATION AT A TIME,
# because the version it replaces (":114 :116 :623 :628 asserted by CASES 82-84
# and 86") was wrong at both ends (R48-F3): CASE 82 asserts NONE of them -- its
# goldens are the :180/:192 plan-name pair -- and :623 carries two axes whose
# cases do not overlap at all.
# PROVENANCE IS PER ROW (R49-F5). The version of this table that stood for one
# round introduced all eight rows with "Measured in r48_sites2.log", which was
# true of five of them; the other three are a declaration and two arguments.
# ROWS 1-5 ARE MEASURED, in r49_sites.log (`bg.sh EXIT=0 ... elapsed=388s`,
# `### RESTORED OK`), one mutation at a time against a pristine mirror.
# THE FULL FAILURE SET IS PRINTED, NOT A FILTERED ONE (R49-F1). The
# r48_sites2.log run this table used to cite was reduced by a grep for
# `^FAIL: CASE [0-9]+:` -- with a COLON -- while CASE 19 emits
# `FAIL: CASE 19 (<label>): ...` with a PAREN, so THE LARGEST FAILURE CATEGORY
# WAS INVISIBLE TO THE INSTRUMENT, in a table whose own sentence called itself
# "re-derived, one mutation at a time". The tell was arithmetic that did not
# close: the `:628` row named CASE 86 and accounted for 1 failure out of 4,
# and no one asked where the other 3 went. WHEN A DERIVED TABLE DOES NOT ADD
# UP, THE INSTRUMENT IS THE SUSPECT.
# THREE ARTEFACT CLASSES ARE EXCLUDED FROM THE "asserted by" ARROWS, AND ALL
# THREE ARE NAMED HERE because the earlier text named only the second:
#   CASE 19 -- the `mut` precheck, firing because these seds run OUTSIDE the
#              mut harness on an already-mutated file. Count varies per site.
#   CASE 21 -- the mutant census; exactly 2 failures in every run, same cause.
#   CASE 27 -- the door fixtures address scripts/approve.sh BY LINE NUMBER,
#              which this file documents at the `hunks_local` paragraph for
#              the :115 case. Fires only in the :116 run.
# All three are R-30 answer (2)/(3) -- harness artefacts, NOT coverage gaps --
# and every row's total now closes against its decomposition:
#   :114  truncate           -> CASES 84, 87      233/10 = 19x6 +21x2 +84 +87
#   :116  unquote            -> CASES 83, 86      235/8  = 19x3 +21x2 +27 +83 +86
#   :623  squeeze the VALUE  -> CASES 67, 81      235/8  = 19x4 +21x2 +67 +81
#   :623  unquote the TARGET -> CASES 84, 86, 87  233/10 = 19x5 +21x2 +84 +86 +87
#   :628  unquote            -> CASE 86           239/4  = 19x1 +21x2 +86
# ROWS 1-5 ARE NOW ALSO DECLARED, NOT ONLY SWEPT (R50-F2). When this table was
# first written, three of the five sites shipped a `mut` and TWO DID NOT --
# `:116 unquote` and `:623 unquote the TARGET` rested solely on the external
# sweep log above, which nothing re-runs. That is a coverage fact with no
# owner: it decays silently under the next refactor, and `EXPECT_MUTANTS`
# exists because "a number nobody chose cannot notice a subtraction". Both are
# now SHIPPED mutants (CASE 83's stderr golden catches the :116 unquote;
# CASE 87's dirlist catches the :623 redirect), raising EXPECT_MUTANTS to 92
# DELIBERATELY. The precedent is R46-F1 and R47: promote a swept-once site to
# a guarded one rather than record it as documented residue.
# ROW 6 IS DECLARED, NOT SWEPT: it is backed by this file's own `mut` entries,
# which the suite runs and scores on every single invocation.
#   :115 :619 :625           -> CASES 87, 88, 89 respectively
# ROWS 7-8 ARE ARGUMENTS, neither measured nor declared, and labelled so that
# no later reader mistakes them for either:
#   :631                     provably dead code, adjudicated above, NOT residue
#   :117 :624 :629           bare inside a double-quoted echo; no axis to test
# THE FIRST VERSION OF THIS
# PARAGRAPH SAID "eleven uses" AND THEN LISTED TEN (R41-F6): the assignment
# was counted in the total and named in neither category, which is how an
# enumeration can be internally wrong while its conclusion is right.
# WHAT IS STILL OPEN AND IS NAMED RATHER THAN QUIETLY DROPPED: the U8
# destroy/replace refusal (scripts/approve.sh:618-625) prints addresses too,
# and its only space-free evidence is CASE 76's. CASE 64 pins the BACKSLASH
# there; the space axis at that one site is untested, and the reason it is
# left open rather than closed is that it shares the `$_addr` expansion this
# case now pins -- an argument, not a measurement, and recorded as such.
replay_spacetgt
golden "CASE 81: a space inside an approved address reaches tfplan.targets verbatim, matching tests/data/approve_space_targets.expected" \
       "$WORK/cwd/tfplan.targets" approve_space_targets.expected

# CASE 82 — A PLAN FILE WHOSE NAME CONTAINS A SPACE (scripts/approve.sh:180
# and :192). THE SIXTH ZERO-POPULATION AXIS, and it came from round 44 asking
# what the round-39 sweep's THIRTY surviving UNQUOTE sites were ever
# adjudicated as. THREE had been -- :204, :388 and :412 (R45-F4: this said
# FOUR and counted :260, which is NOT in the set at all;
# /home/ubuntu/.claude-bg/o08_round39.log:163 records it
# `caught elsewhere by test_o05_prompts.sh`, while all thirty read
# `SURVIVES EVERY SUITE`). These two had not, and both are real.
# THE RESIDUE IS THEREFORE 25, AND IS WRITTEN DOWN HERE RATHER THAN LEFT TO
# SILENCE, which is what round 44 asked for and round 45 found still missing:
#   REAL, now closed  :151 :152 (CASE 85, the U7 inversion)
#                     :628 (CASE 86, on the STDERR of the spaced --partial run)
#   REAL, NOW CLOSED :619 (CASE 88, the U8 refusal) and :625 (CASE 89, the
#                     write-failure cleanup). THIS ROW HAS NOW BEEN WRONG TWICE
#                     IN OPPOSITE DIRECTIONS, and both corrections are kept
#                     because the pair is the lesson. Round 46 corrected a
#                     false "closed" to RESIDUE; round 47 then measured that
#                     the residue was reachable in minutes, by building a cwd
#                     instead of arguing about one. What both errors share is
#                     that nothing was RUN: the first asserted coverage, the
#                     second asserted unreachability, and a replay settled each.
#                     :631 is NOT in this group and must not be filed with it:
#                     scripts/approve.sh:562 exits when APPROVED_COUNT is 0, so
#                     `[ ! -s "$TARGETS_FILE" ]` at :628 is never true and the
#                     :631 body is dead code -- which the adjudication earlier
#                     in this file already said, while this table contradicted
#                     it one screen later.
#   SUPERSEDED, KEPT AS THE RECORD OF HOW IT READ:
#                     :619 :625 :631. One round ago this file said all four of
#                     :619 :625 :628 :631 were "now closed (CASE 84, via the
#                     targets path)". MEASURED, in a mirror whose baseline is
#                     233/0: each of the four still scores 233/0 -- a clean
#                     sweep. CASE 84's `y,n,a` replay never ENTERS the U8,
#                     write-failure and empty-file error paths those three sit
#                     on, so adding the case could not have closed them, and I
#                     wrote that it had without re-running the sweep. :628 was
#                     reachable all along and invisible only because CASE 84's
#                     artefact is the targets FILE; CASE 86 gives that run a
#                     stderr artefact and closes it. The other three need a
#                     replay that reaches their error paths with a spaced plan
#                     name, and until one exists they are RESIDUE, named here.
#                     THAT LAST SENTENCE WAS THE FINDING: a replay DID NOT
#                     EXIST, and the step from "does not exist" to "cannot be
#                     written" is the one this file keeps taking. CASES 88 and
#                     89 are that replay. The artefact had to be the DIRECTORY,
#                     which is why no amount of stdout, stderr or targets-file
#                     goldening was ever going to reach them.
#   MEASURED RESIDUE  :204 -- diverges only when the cwd holds a file whose
#                     name contains a double quote; see CASE 80's banner
#   CAUGHT            :388 :412 (CASES 71-72)
#   ARGUED EQUIVALENT by language rule, and the argument is the REVIEWER'S
#                     measurement at round 45, not mine -- recorded as its
#                     claim rather than promoted to mine:
#                     :80 :154 :371 :375 :517 :542 (a `case` word splits and
#                     globs nothing) and :554 (`<<<$x` does not word-split).
#   EQUIVALENT, MEASURED AT ROUND 46 AND NO LONGER A GUESS:
#                     :155 :372 :373 :382 :402 :488 :521 :544 :548 :562 :567
#                     :576. All twelve SURVIVE at 233/0 (round 46's sweep,
#                     /home/ubuntu/.claude-bg/r46_sweep.log), and each is
#                     equivalent by a language rule that can be stated:
#                     - :373 `ROW_COUNT=$ROWS_AND_COUNT` and :402
#                       `COUNT=$ROW_COUNT` -- an ASSIGNMENT word is expanded
#                       but never field-split or pathname-expanded.
#                     - :382 :488 :521 :544 :548 :562 :567 :576 -- each is
#                       `[ $INT -eq N ]` over a value provably a bare decimal
#                       (literal 0/1 flags, `_destructive` set at
#                       scripts/approve.sh:517-520, the arithmetic
#                       APPROVED_COUNT, and ROW_COUNT which the
#                       `case ''|*[!0-9]*)` guard at :375-380 forces to be all
#                       digits). approve.sh never assigns IFS globally.
#                     - :155 `printf '%s' $v` -- reached only from the
#                       `true|false)` arm at :154, so one field, no
#                       metacharacter.
#                     - :372 `*$NL*)` -- a `case` PATTERN is not field-split,
#                       and a newline is not a pattern metacharacter.
#                     THE PREVIOUS VERSION OF THIS BLOCK CALLED THEM "plausibly
#                     equivalent ... AND THAT IS A GUESS" and named only two of
#                     the four rules above. The sweep and the rules are round
#                     46's measurement, recorded as ITS work rather than
#                     promoted to mine -- the round-43 lesson. The same round
#                     then measured the seven ARGUED-EQUIVALENT sites too
#                     (/home/ubuntu/.claude-bg/r46_c.log): :80 :154 :371 :375
#                     :517 :542 and :554 each score 233/0, and the rule holds
#                     under direct probe -- a `case` WORD is expanded but
#                     never field-split or pathname-expanded (`w="a b"` matches
#                     `"a b")`, `w="*"` matches `"*")`), and a here-string word
#                     is not word-split. EVERY ROW OF THIS TABLE IS MEASURED.
#                     THE PREVIOUS SENTENCE SAID "every row ... is now MEASURED
#                     except the three named REAL-and-not-closed" (R47-F5),
#                     which contradicted the row six lines above it recording
#                     all four at 233/0 in /home/ubuntu/.claude-bg/r46_b.log:
#                     NOT CLOSED is not NOT MEASURED, and conflating them is
#                     how a measured survivor can read as an unexplored one.
#                     Two of those three are now closed by CASES 88-89 and the
#                     third is dead code.
# WHY IT WAS INVISIBLE: every plan name this suite has ever used is
# `tfplan`, `other.tfplan`, `absent.tfplan` or `nosuch.tfplan`. A fixture set
# with no space in it cannot tell a quoted expansion from an unquoted one, the
# same shape as CASES 71-72 (spaces in addresses), CASE 80 (glob characters)
# and CASE 81 (spaces reaching tfplan.targets).
# AND ONE OF THE TWO WAS MASKED BY THIS FILE'S OWN STUB, which is the part
# worth remembering: unquoting :192 looked EQUIVALENT until the stub started
# checking its argument count, because the old stub matched on `$1 $2` and
# silently ignored the extra word. The mutant was never harmless; the harness
# was answering for terraform. R-30's third answer, found by changing the
# harness rather than by reasoning about the mutant.
replay_spacedplan
golden "CASE 82: a plan file whose name contains a space is read and rendered, matching tests/data/approve_spaced_plan.expected" \
       "$WORK/out" approve_spaced_plan.expected

# CASE 83 — THE STDERR SIDE OF CASE 82, AND THE REASON IT EXISTS IS A
# MEASUREMENT, NOT SYMMETRY. With both plan-name mutants aimed at the stdout
# golden, the `:180` one survived: unquoting the existence guard leaves the
# rendered table byte-identical and writes `[: my: binary operator expected`
# to fd 2. The suite said so in its own words -- `tests/data/
# approve_spaced_plan.expected still MATCHED a mutated renderer` -- which is
# the mut oracle doing its job on the case that was meant to prove the
# oracle.
replay_spacedplan_err
golden "CASE 83: the spaced plan name leaves STDERR clean of shell diagnostics, matching tests/data/approve_spaced_plan_err.expected" \
       "$WORK/err" approve_spaced_plan_err.expected

# CASE 84 — THE SPACED PLAN NAME THROUGH THE --partial WALK, GOLDENING THE
# FILE up.sh ACTUALLY APPLIES (scripts/approve.sh:114 and the $TARGETS_FILE
# group :619 :623 :625 :628 :631). This is the case that replaces an ARGUMENT
# with a MEASUREMENT: the paragraph beside CASE 81 said that axis was "closed
# by construction" because every operational expansion is quoted, and round 45
# falsified the reasoning by unquoting four of them and scoring 228/0 each --
# a clean sweep, which is what "no fixture reaches it" looks like rather than
# what "covered" looks like.
replay_spacedpartial
golden "CASE 84: a plan name with a space reaches its own tfplan.targets through --partial, matching tests/data/approve_spaced_targets.expected" \
       "$WORK/sppcwd/my plan.tfplan.targets" approve_spaced_targets.expected

# CASE 85 — THE SAME AXIS ON $INPUT (scripts/approve.sh:151-152), AND IT IS
# THE ONE WITH OPERATOR-FACING HARM. Unquoting :151 with a spaced INPUT path
# does not merely garble a line: the yq read never runs, so
# `execution.humanInteraction: false` is never seen and a CI run that must
# step aside silently instead renders the whole plan and refuses. U7 inverted
# by a space in a file name.
replay_spacedinput
golden "CASE 85: an INPUT path with a space still routes U7 to its silent no-op, matching tests/data/approve_spaced_input.expected" \
       "$WORK/out" approve_spaced_input.expected

# CASE 86 — THE STDERR OF THE SPACED --partial RUN (scripts/approve.sh:635).
# Added because round 46 falsified a sentence I had written one round earlier:
# that CASE 84 closed :619 :625 :628 and :631. It closed NONE of them. Three
# sat on error paths the `y,n,a` replay never enters and were RESIDUE AS OF
# ROUND 46 -- A DATED FIGURE, NOW SUPERSEDED (R49-F4), because this sentence
# stood in the present tense while the per-mutation table further down this
# file already said otherwise: round 47 closed :619 and :625 with CASES 88 and
# 89, and :631 is adjudicated provably dead code above. That table is the live
# mapping; this sentence dates the claim, it does not state it. :628 was
# reachable all along and invisible only because CASE 84's artefact is the
# targets file. A stderr artefact over the same run closes it.
replay_spacedpartial_err
golden "CASE 86: the spaced --partial run leaves STDERR clean, so the empty-targets guard is intact, matching tests/data/approve_spaced_partial_err.expected" \
       "$WORK/err" approve_spaced_partial_err.expected

# CASE 87 — THE STALE-TARGETS REMOVAL WITH A SPACED PLAN NAME
# (scripts/approve.sh:115), GOLDENED AS A DIRECTORY LISTING. This is the site
# round 39's sweep scored CAUGHT and round 47 proved was never caught by
# anything that tests approve.sh: the single failing assertion behind that
# verdict was CASE 27, a self-test of this file's own mut oracle whose door
# fixtures happen to cite line 115. Every behavioural golden passed.
# WHAT THE OPERATOR LOSES IF THIS REGRESSES: :115 is the removal that makes
# the :116 guard meaningful, and with the quotes gone it deletes the first
# word of the plan name instead -- here a file called `my` -- while the stale
# targets file survives and the run exits 1 refusing to proceed. A correct
# run exits 0 with the bystander intact, and those two facts are the golden.
replay_stale_spaced
golden "CASE 87: a spaced plan name's stale targets file is removed without touching a bystander, matching tests/data/approve_spaced_stale_dir.expected" \
       "$WORK/dirlist" approve_spaced_stale_dir.expected

# CASE 88 — THE U8 DESTROY/REPLACE REFUSAL'S CLEANUP (scripts/approve.sh:626),
# REACHED AT LAST. Round 20 filed this as an EQUIVALENT MUTANT -- ":115 has
# already removed that file and nothing writes it before :623, so on every
# reachable path it has nothing to remove" -- and round 46 filed it as RESIDUE
# on a path no replay enters. Both sentences were reasoning, and both are
# false: `n,n,y,n` over approve_plan_walk.json approves the `delete` row alone
# and walks straight into the refusal at :610. The equivalence argument misses
# the same thing round 20's :625 argument missed -- an unquoted `rm` with
# nothing to remove does not do nothing, it removes a DIFFERENT file.
replay_u8_spaced
golden "CASE 88: the U8 --partial notice writes its targets without clobbering a bystander, matching tests/data/approve_spaced_u8_dir.expected" \
       "$WORK/dirlist" approve_spaced_u8_dir.expected

# CASE 89 — THE WRITE-FAILURE CLEANUP (scripts/approve.sh:632). Round 20 wrote
# that this was "UNREACHABLE in this harness and arguably anywhere: `printf >`
# fails only when the file cannot be written at all, in which case there is
# nothing to clean up". The first clause was true of the harness AS IT STOOD
# and false of the harness that could be built: a mode-555 SUBDIRECTORY makes
# the write fail while the cwd stays writable, which is what lets a bystander
# exist at all. The second clause is the error worth keeping -- "nothing to
# clean up" is a statement about the QUOTED command, and the mutant is the
# unquoted one.
replay_wrfail_spaced
golden "CASE 89: a failed targets write cleans up without deleting a bystander, matching tests/data/approve_spaced_wrfail_dir.expected" \
       "$WORK/dirlist" approve_spaced_wrfail_dir.expected

# CASE 90 — tests/gate_tally.py'S SELFTEST IS GATED, on exactly the model CASE
# 20 applies to pty_drive.py (R47-F6). That tool classifies this item's own
# gate logs into GREEN/RED/STOPPED/RUNNING, and seven of its selftest cases
# exist because the O-07 version silently discarded its argv -- yet nothing in
# the Taskfile, in any suite or in pre-commit ran `--selftest`, so every one of
# them was decoration until a human typed the flag. The count is asserted
# rather than printed, for the reason EXPECT_CHECKS states above: a number that
# appears in output and gates nothing cannot notice a subtraction.
EXPECT_TALLY_CHECKS=14
GATE_TALLY="$ROOT/tests/gate_tally.py"
if TALLY_OUT="$(python3 -I "$GATE_TALLY" --selftest 2>&1)"; then
  GOT_TALLY="$(printf '%s' "$TALLY_OUT" | grep -cE '^  ok ')"
  if [ "$GOT_TALLY" -eq "$EXPECT_TALLY_CHECKS" ]; then
    ok "CASE 90: gate_tally.py --selftest passes, all $EXPECT_TALLY_CHECKS checks"
  else
    bad "CASE 90: gate_tally.py --selftest passed but ran $GOT_TALLY checks, not $EXPECT_TALLY_CHECKS"
    printf '%s\n' "$TALLY_OUT"
  fi
else
  bad "CASE 90: gate_tally.py --selftest FAILED"
  printf '%s\n' "$TALLY_OUT"
fi

# EXPECT_ASSERTIONS counts the assertions BEFORE this one, because a check
# cannot count itself before it has emitted its own result. The suite's final
# line therefore prints one MORE than this figure, and that is not a
# discrepancy: EXPECT_ASSERTIONS assertions prove things about approve.sh and
# about this file's own mutation oracle, and the one after them proves that
# all of those ran. THIS SENTENCE CARRIED THE LITERALS 62 AND 63 FOR THREE
# ROUNDS AFTER THE CONSTANT BELOW MOVED (R18-F4), which is the stale-figure
# defect this very paragraph is about, sitting in the paragraph. The live
# figure is the constant itself and nowhere else.
# HONEST LIMIT OF THIS CHECK, AND IT IS A REAL ONE: CASE 23 GATES THE
# ASSERTION COUNT, NOT THE ASSERTION CONTENT. Round 11 measured the gap --
# changing `-e` to `-d` at CASE 14's test hollows out the assertion this file
# calls "the load-bearing half" while the count stays put and the suite prints
# a clean green. Proven hollow against a real regression: when the U8 path
# still REFUSED, making it write $TARGETS_FILE instead of removing it failed
# CASE 14 on the pristine suite and passed with the one-character edit. (R-58
# made writing the file the correct behaviour, so CASE 14 now asserts its
# CONTENTS; the measurement stands as the record of what was shown then.) So CASE 23 closes the
# DELETION class that round 10 found; it does not close the HOLLOWING class.
# CASE 23 IS ALSO ITSELF THE ONE ASSERTION NOTHING GATES: deleting these seven
# lines while leaving the banner above leaves the suite GREEN at
# EXPECT_ASSERTIONS/0, rc 0, with check_refs and CASE 21's banner count both
# satisfied -- re-measured at round 18 (81/0 with lines deleted), and written
# without a literal for the same reason the paragraph above now is. That is one ungated
# top instead of round 10's seven ungated leaves, which is an improvement and
# not a closure -- and the row must not be read as claiming otherwise.
EXPECT_ASSERTIONS=249
TOTAL_RAN=$((PASS+FAIL))
if [ "$TOTAL_RAN" -eq "$EXPECT_ASSERTIONS" ]; then
  ok "CASE 23: all $EXPECT_ASSERTIONS assertions this suite was built with actually ran"
else
  bad "CASE 23: $TOTAL_RAN assertions ran, not the $EXPECT_ASSERTIONS this suite was built with"
fi

echo
echo "---------------------------------------------"
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
