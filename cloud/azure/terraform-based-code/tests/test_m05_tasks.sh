#!/usr/bin/env bash
# =============================================================================
# tests/test_m05_tasks.sh — shell test for M-05's `test` and `test:integration`
# tasks (scripts/test.sh, scripts/test_integration.sh).
#
# SPEC. PRD §14: T1/T2 are the native `terraform test` suites, T3 the Terratest
# layer, T9 the CI gate ("`task lint policy test` (native) must pass before
# `plan`/`up`; `test:integration` gated separately"), and PRD.md:339 adds that
# Terratest needs real credentials and a scratch subscription and must stay out
# of the fast PR path. The row's Acceptance is "run respective suites".
#
# ============================ READ THIS FIRST ================================
# THERE IS DELIBERATELY NO RE-ENTRANT TEST IN THIS FILE, and that is the single
# most important thing about it.
#
# This file is named `tests/test_*.sh` so that `task test` picks it up and it is
# genuinely gated — which means `task test` RUNS it. A previous attempt at M-05
# proved the runner's recursion guard by having a scratch suite RE-INVOKE the
# runner. That works while the guard works — but the mutation battery then
# deletes the guard to prove it is load-bearing, and at that moment the test
# becomes an unbounded fork bomb. On 2026-09-09 it reached 1519 `bash` + 760
# `timeout` processes, exhausted a 3.8GiB VM with no swap, and the kernel OOM
# killer took out `claude`, the ssh session scope, and — because the multipass
# sshfs client runs inside that same scope — the project mount itself, leaving
# "transport endpoint is not connected" and forcing a VM restart. Three times,
# costing hours.
#
# The guard's PRODUCER half (that the variable is exported to children) is
# proven here by having a scratch suite simply PRINT its inherited environment.
# That is exactly as strong as re-invoking the runner, and it cannot recurse
# under ANY mutation. See CASE 8.
#
# Rule earned from that incident, and applied to every mutation of these
# scripts: classify a mutation's BLAST RADIUS before running it. A mutation that
# disables a guard against unbounded growth (recursion, retry, fork, disk) must
# never be run against a test that exercises that growth.
# =============================================================================
#
# HARNESS RULES, each learned from a failure that looked like a script bug:
#   - stub PATHs are stub-ONLY, so IaC selection is fully controlled (adding
#     /usr/bin would let the real terraform win `command -v terraform` and make
#     the tofu-only case untestable);
#   - which means the real utilities the runner legitimately shells out to
#     (`bash`, `basename`, `timeout`, `sleep`) must be SYMLINKED in — otherwise
#     suites fail with "bash: command not found", a symptom invisible to
#     `command -v` that reads like a bug in the script;
#   - `env -i` invocations name `/bin/bash` absolutely, since `env` resolves the
#     command against the PATH it is setting;
#   - stub shebangs are `#!/bin/bash`, absolute, for the same reason;
#   - recording stubs log the command NAME as well as its args, or an assertion
#     grepping for "go test" cannot match its own recording.
#
# WHAT THIS SUITE DELIBERATELY DOES NOT ASSERT — **DERIVED, NOT ASSERTED.**
#
# An earlier version of this register was written from judgement and was FALSE.
# It claimed that every line carrying a reason, count, citation or remedy was
# pinned and that only progress banners were not. A review pointed out that the
# register is itself a claim under CLAUDE.md's comments-are-claims rule, and is
# exactly the shape of claim that had already gone stale three times in this
# item's tracker row. Measuring it proved the reviewer right: 55 of 86 output
# lines were unpinned, including the terraform/tofu install URLs, the
# `install coreutils` advice, the native timeout's remedy, and — worst — the
# "applies real Azure resources" pre-apply warning.
#
# DERIVATION — re-run it; do not trust these numbers, which are stale the moment
# any assertion changes:
#
#     python3 tests/msg_sweep.py
#
# It replaces each `echo` line in both shipped scripts with a no-op `:`, one at
# a time, and runs this whole suite; a line whose deletion the suite catches is
# pinned. It builds an isolated MIRROR and checksums the project's files before
# and after, so it cannot touch the working tree — an in-place ancestor of it
# was killed by a session exit and left a live mutant on disk in
# `scripts/test.sh`. It lives in tests/ beside check_refs.py and new_surface.py
# rather than in a session scratchpad, so that these figures stay reproducible;
# an earlier version of this register cited a scratchpad path that both was
# ephemeral AND mutated the tree in place, so following the instruction
# recreated the accident.
#
#   86 output lines swept: 38 CAUGHT, 48 SURVIVED
#   32 message blocks: 23 have at least one pinned line, 9 have none
#
# THOSE FIGURES ARE THE POST-FIX ONES, and the change is itself evidence. The
# same sweep run BEFORE the fork-free conversion reported 40 CAUGHT / 46
# SURVIVED. Two lines therefore scored CAUGHT under the flaky suite that are
# NOT actually pinned: a spurious assertion failure made the sweep believe the
# deletion had been detected. That is exactly the verdict corruption the
# re-derivation existed to find, and it is why no figure measured before the
# fix should be trusted. WHICH two lines is UNRECOVERABLE — the pre-fix
# per-line log lived in the session scratchpad on /tmp and was lost to a
# reboot, which is the second time that cost something and the reason
# tests/msg_sweep.py is committed rather than kept there. The BLOCK count is
# 9 in both runs, so no block changed status: both affected lines sit inside
# blocks that another of their lines still pins.
#
# HISTORY OF THE PER-LINE FIGURE — this is a RESOLVED caveat, kept because it
# is the one place the flake demonstrably corrupted a recorded verdict. While
# this suite was flaky, a spurious red scored a swept line as CAUGHT for a
# reason unrelated to the deletion. The pre-fix sweep reported 40 CAUGHT; the
# post-fix sweep reports 38. So TWO lines had been credited as pinned that are
# not. An earlier version of this note called their identity "unrecoverable"
# because the pre-fix per-line log was lost with /tmp; review pointed out the
# inference is available anyway, and it is: the two lines that flipped
# SURVIVED->CAUGHT with nothing between the runs that could pin them BOTH read
# SURVIVED in the post-fix sweep — consistent with them being the pair. They
# are the `empty suite, so this is checked here rather than trusted to it` and
# `the runner recovers it from a sentinel line appended to the run's` lines of
# scripts/test.sh. R-49 first replaced the two line numbers that named them
# with a GUESS at one message and a declaration that the other was lost; round
# 1 of its review recovered both with two `git show`s and rejected the guess.
# Which is the lesson twice over: a coordinate stops naming its line, and the
# repair is to go and read what the line said, not to reconstruct it from
# memory. Re-derive with `python3 tests/msg_sweep.py`. The BLOCK figure was unaffected either way: both sweeps
# yield the IDENTICAL 9-block list, and both lines sit inside blocks that
# another of their lines still pins.
#
# The PROPERTY this suite actually guarantees is per-BLOCK, not per-line: no
# message block that carries a DIAGNOSIS, a REASON, a REMEDY, a CITATION or a
# WARNING can disappear silently, because at least one of its lines is pinned.
# Individual explanatory lines WITHIN such a block are mostly not pinned, and
# that is the deliberate part: pinning all 86 would add ~50 assertions that fail
# whenever anyone rewords a status line, which trains people to loosen
# assertions — the opposite of what this suite is for.
#
# THE 9 WHOLLY-UNPINNED BLOCKS, enumerated from the sweep output so a future
# round re-deriving the list (R-30 requires that) knows which survivors are
# known and accepted:
# Cited by MESSAGE TEXT ALONE. These once carried a line number each as well,
# and the numbers went stale twice inside their own commits — the second time
# when a 15-line comment correction in scripts/test.sh shifted every one of
# them at once, after which three of them pointed at comments and the rest at
# whatever had slid into place. R-49 deleted them: the message text IS the
# citation, it survives any edit above it, and `python3 tests/msg_sweep.py`
# re-derives the coordinates on demand.
#   - `cannot resolve the project directory` in BOTH scripts — the `exit 2`
#     paths. Near-unreachable (they need `cd ..` to fail from an existing
#     script directory) and explicitly NOT CLAIMED as covered, following the
#     precedent scripts/validate.sh sets for its own exit 2.
#   - progress banners and the two final success lines, in scripts/test.sh:
#       `[native] <iac> test (N test file(s))`
#       `[shell] EXCLUDED <suite>`
#       `[shell] <suite>`
#       `all suites passed.`
#     and in scripts/test_integration.sh:
#       `using go (<path>)`
#       `cd <dir> && go test ...`
#       `PASSED — the Terratest layer is green.`
#     None changes a verdict, carries a diagnostic, or can make a failure look
#     like a pass. The EXCLUDED banner duplicates information the summary row
#     DOES pin, and the `go test` argv is pinned via the recording stub.
#
# ================== THE FLAKE THAT WAS HERE: FIXED (R-34) ====================
# This suite used to report ONE failure on a clean tree, intermittently. It is
# fixed, and the history is kept because the diagnosis is the useful part.
#
# CAUSE: every assertion was a `printf`-into-`grep -q` pipeline. `grep -q`
# exits on its FIRST match and closes the pipe; `printf` then takes SIGPIPE,
# and under this suite's `set -o pipefail` that becomes the PIPELINE's status —
# 141, non-zero, with the pattern PRESENT. Measured directly: 79 of 60000
# trials with an early-matching needle, 0 of 60000 with a late-matching one.
# The thing being tested was fine every time: instrumenting `check()` to dump
# the captured output produced 41 captured failures, of which 36 are provably
# spurious, 5 unevaluable, and ZERO real detections. See the matcher header
# below for the full derivation and for the wrong explanation I gave first.
#
# WHY IT TOOK DAYS: the rate is load-dependent. 0 failures in 250 runs on an
# idle box; ~2.7% under ordinary concurrent work; 19.0% (38/200) under
# deliberate fork+CPU load. Everyone who tried to reproduce it — me, and two
# review passes at ~95 runs each — tested idle and saw nothing.
#
# FIX: the 88 grep sites below (78 output pipelines + 10 file-greps) use the
# pipeline-free helpers. VALIDATED by re-running the identical 200-run load
# hunt against the fixed suite: 0 hits, against a 38/200 baseline. NOT
# "fork-free": 32 of the 122 assertion sites still fork a `$( )` rc test, and
# those are left deliberately because they can only false-RED, never pass
# silently.
#
# THE PART TO REMEMBER IF YOU EVER ADD A PIPED ASSERTION HERE: a non-zero
# pipeline makes a POSITIVE assertion fail LOUDLY but makes a NEGATIVE
# assertion pass SILENTLY. All 41 captured victims were positive, because the
# silent half is invisible by construction — and the negative assertions in
# this file include the ones guarding the round-2 [high] native false green.
# That is why the helpers exist and why new assertions must use them rather
# than a pipeline. (This sentence previously said "a failed fork" and "17
# victims"; both were stale — the mechanism is SIGPIPE, and 41 is the
# derivable count.)
#
# FIVE HYPOTHESES WERE REFUTED BY MEASUREMENT FIRST. They are recorded so they
# are not re-adopted by DEFAULT, not to forbid re-examination — the identical
# ban was removed from R-34's row on review's objection and then survived here,
# which is the copy-paste half of the very rule CLAUDE.md states: when you
# correct a false claim, GREP FOR IT. The five: memory pressure (~2.9GB free at every failure), the
# TasksMax/pids.max 1024 ceiling (peak 54-81), CASE 30's `kill -9`, `row()`'s
# per-row fork in scripts/test.sh (removed for free; did NOT close this), and
# process leakage (zero leaked sleeps).
#
# Usage: bash tests/test_m05_tasks.sh
# =============================================================================
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT


# ---------------------------------------------------------------------------
# PIPELINE-FREE ASSERTION MATCHERS — a CORRECTNESS fix, not a tidy-up.
#
# THE MECHANISM, CONFIRMED BY MEASUREMENT (an earlier version of this comment
# asserted a different one and was WRONG — see below):
#
#   Every assertion here used to be `printf '%s\n' "$OUT" | grep -q PATTERN`.
#   `grep -q` exits on its FIRST match, closing the pipe. If `printf` still has
#   bytes to write it takes SIGPIPE, and because this suite runs under
#   `set -o pipefail` that becomes the PIPELINE's status: **141 — non-zero —
#   with the pattern PRESENT.** The `&&`/`||` idiom then scores a satisfied
#   assertion as a failure.
#
#   Measured directly, 60000 trials per arm on a ~950-byte haystack, under
#   load:
#       needle matching on the FIRST line -> rc=141 in    79 / 60000  (0.13%)
#       needle matching on the LAST line  -> rc=141 in     0 / 60000
#   Needle POSITION is the hidden variable: a pattern that matches late forces
#   `grep` to consume the whole input, so `printf` never sees SIGPIPE. 0.13%
#   per assertion matches the ~0.17% implied by the hunts (41 failures across
#   200 runs x 122 assertions).
#
# WHAT THE EVIDENCE SHOWS, stated as the dumps support it and no further: the
# instrumented `check()` captured **41 failures across 38 run-files**; 36 are
# provably spurious (the searched-for text is present in the captured output),
# 5 are unevaluable (4 searched `$TOUT`/`$TOUT2`, which the instrumentation
# never captured, and 1 description could not be parsed), and **0 were real
# detections**. An earlier version of this comment said "17 of 17" — that was a
# partial read of the dump directory, not the derivable figure.
#
# WHY THE OBVIOUS EXPLANATION WAS WRONG, recorded so it is not re-adopted: I
# first wrote that the pipeline "fails to start" under contention, i.e. a fork
# failure. Review refuted it from this item's own data — all 41 victims sit at
# `printf|grep` sites and NONE at the other 44 assertion sites, 32 of which
# also fork a subshell per assertion. Forking per se was never the problem;
# the PIPELINE was. (Memory was ~2.9GB free and `pids` 45-56 of 1024 at every
# failure, so resource exhaustion was never plausible either.)
#
# THE DIRECTION THAT MADE THIS URGENT: a non-zero pipeline makes a POSITIVE
# assertion fail LOUDLY but makes a NEGATIVE assertion (`check ... 1` on match)
# pass SILENTLY. The silent half is invisible by construction, and the negative
# assertions here include those guarding the round-2 [high] native false green.
# EVERY captured victim was positive (41 of 41) — which is what you would
# expect if the silent half leaves no trace, not evidence that it never fired.
#
# SCOPE OF THE FIX, counted rather than rounded: **88** grep sites were
# converted — **78** output pipelines plus **10** file-greps. That closes the
# SIGPIPE class completely, since no assertion pipes any more. It does NOT make
# the suite fork-free: **32 of the 122 assertion sites still fork**, via
# `check "..." "$([ ... ] && echo 0 || echo 1)"`. Those are deliberately left,
# because they can only ever produce a LOUD FALSE RED — an empty rc makes `[`
# print "integer expected" and return 2, so the site reports FAIL and the run
# continues — never a silent pass. An earlier version of this comment claimed
# "89 assertion sites" and "~240 forks per run"; the derived figures are 88
# sites and ~198 forks at the assertion layer.
#
# These helpers use only `[[ ]]` and parameter expansion: no pipelines, no
# forks, and no herestrings either (`<<<` materialises a temp file, which is
# less likely to fail than a pipeline but is still avoidable I/O).
#
# WHICH HELPER REPLACES WHICH grep:
#   grep -q   -> has        (substring)
#   grep -qi  -> has_i      (substring, case-insensitive)
#   grep -qE  -> has_line   (ERE, anchored PER LINE, as grep is — `[[ =~ ]]`
#                            anchors to the whole STRING, so `^`/`$` patterns
#                            MUST be matched line by line or they silently
#                            stop matching. That difference is the one real
#                            trap in this conversion.)
#   grep -qiE -> has_line_i
# The regex is passed UNQUOTED into `[[ =~ ]]` on purpose: quoting it there
# makes bash treat it as a literal string, which would turn every anchored
# assertion into an unconditional failure.
# ---------------------------------------------------------------------------
has() { [[ $1 == *"$2"* ]]; }
has_i() { local h=${1,,} n=${2,,}; [[ $h == *"$n"* ]]; }
has_line() {
  local rest="$1" re="$2" line
  # NO empty-haystack guard, deliberately — and an earlier version of this
  # function HAD one, justified by a claim that was simply wrong. I wrote that
  # `grep -qE '^$'` returns 1 on empty input. It does, on TRULY empty input —
  # but the idiom being replaced was `printf '%s\n' "$OUT" | grep -qE`, and
  # `printf '%s\n' ""` emits ONE EMPTY LINE, which `^$` MATCHES (verified both
  # ways). So the guard diverged from the behaviour it was meant to preserve,
  # and it diverged in the DANGEROUS direction: with an empty `$OUT` and an
  # empty-matching pattern, a NEGATIVE assertion (`check ... 1` on match) would
  # pass SILENTLY under the guard, where the old pipeline failed LOUDLY.
  # Iterating an empty haystack tests the empty string once and matches, which
  # is exactly what the pipeline did. Nothing depends on this today — all 26
  # has_line-family patterns contain literal text — but parity with the
  # replaced idiom is the property worth keeping.
  while :; do
    line=${rest%%$'\n'*}
    [[ $line =~ $re ]] && return 0
    [[ $rest == *$'\n'* ]] || return 1
    rest=${rest#*$'\n'}
  done
}
# `nocasematch` rather than lowercasing both sides: `${2,,}` also lowercased
# the REGEX, which is harmless for a literal like `credential|subscription` but
# silently wrong for any future `[A-Z]`, `\S` or `\W`. Saved and restored so
# the setting cannot leak into later assertions.
has_line_i() {
  local was=0; shopt -q nocasematch && was=1
  shopt -s nocasematch
  has_line "$1" "$2"; local rc=$?
  [ "$was" -eq 1 ] || shopt -u nocasematch
  return "$rc"
}
# `local c=''` and an explicit readability check, because `local c` alone left
# `c` UNSET when the redirect failed, and under `set -u` the following `[[ $c
# ... ]]` is a FATAL expansion: the shell exits and every later assertion is
# silently skipped. The old `grep -q pat missing-file` returned 2 — one FAIL,
# run continues. That is the harness-masking class R-30 names, and it was
# latent only because every log here is pre-created with `: >`. Note the
# `2>/dev/null` now precedes the input redirect: ordered after it, it did not
# suppress the very error it was added for.
file_has() {
  local c=''
  [ -r "$1" ] || die "file_has: cannot read '$1'"
  IFS= read -r -d '' 2>/dev/null c < "$1"
  [[ $c == *"$2"* ]]
}
file_has_line() {
  local c=''
  [ -r "$1" ] || die "file_has_line: cannot read '$1'"
  IFS= read -r -d '' 2>/dev/null c < "$1"
  has_line "$c" "$2"
}

pass=0
fail=0
skipped=0
check() {
  local desc="$1" result="$2"
  if [ "$result" -eq 0 ]; then echo "PASS: $desc"; pass=$((pass + 1))
  else echo "FAIL: $desc"; fail=$((fail + 1)); fi
}

# `timeout` is installed as a RECORDING WRAPPER, not a symlink, because the
# SHIPPED DEFAULT bound (`TEST_SUITE_TIMEOUT:-900`) was otherwise unfalsifiable:
# every timeout case overrides it with 3 to stay fast, so raising the default to
# 100000 left the whole suite green. A variable default is explicitly on R-30's
# surface list, and this was the THIRD time the miss was in my mutation LIST
# rather than my arithmetic. The wrapper logs its argv and then execs the real
# binary, so behaviour is unchanged and the bound becomes assertable.
TIMEOUT_LOG="$WORK/timeout.log"
link_utils() {
  local d="$1"; mkdir -p "$d"
  # A stubbed `opa` is here for the Rego unit-test layer M-12 added to this
  # runner (PRD §14 T8): without `opa` on PATH the layer FAILS rather than
  # skipping — which is deliberate there and would otherwise redden every
  # fixture in this file.
  #
  # `sed` IS GONE, and its removal is the third correction of the same claim.
  # It was linked because the T8 layer read opa's PASS count with `sed -n`;
  # that became a builtin `[[ =~ ]]`, and the justification survived in four
  # places. Round 11 corrected the wording here to "the link stays because
  # other fixtures invoke it directly" — which review then DERIVED to be false
  # too: at that point `sed` appeared exactly ONCE outside comments in this
  # file, in the link list itself, and removing it left the suite at 124/0. So
  # it was dead weight defended by a second wrong reason, and it was deleted
  # rather than re-justified. DERIVED NOW, past tense on purpose: `sed` appears
  # ZERO times outside comments here and is no longer in the link list — the
  # present-tense version of this sentence described the pre-removal state in
  # the same breath as saying it had been removed.
  # EVERY fixture: link_utils_no_timeout now derives from this function rather
  # than keeping its own list, because for one round it did not and CASE 30 ran
  # with the T8 layer permanently red.
  for u in bash basename sleep; do
    [ -e "$d/$u" ] || ln -s "$(command -v "$u")" "$d/$u" 2>/dev/null || true
  done
  if [ ! -e "$d/opa" ]; then
    # Answers only `opa test <dir>`, which is all this runner asks of it, and
    # honours the directory the way real opa does so the argument stays
    # falsifiable. The PASS line is what the runner parses; `opa test` exiting
    # 0 while printing nothing is a FAILURE there (it means zero cases ran),
    # so the summary line is not optional decoration.
    { printf '#!/bin/bash\n'
      printf 'if [ "$1" = "test" ]; then\n'
      printf '  [ -d "$2" ] || { echo "error: $2: no such file or directory" >&2; exit 1; }\n'
      printf '  echo "PASS: 4/4"; exit 0\n'
      printf 'fi\n'
      printf 'exit 0\n'; } > "$d/opa"
    chmod +x "$d/opa" || die "cannot chmod $d/opa"
  fi
  if [ ! -e "$d/timeout" ]; then
    { printf '#!/bin/bash\n'
      printf 'printf "timeout %%s\\n" "$*" >> %s\n' "$TIMEOUT_LOG"
      printf 'exec %s "$@"\n' "$(command -v timeout)"; } > "$d/timeout"
    chmod +x "$d/timeout" || die "cannot chmod $d/timeout"
  fi
}
# Same, but WITHOUT `timeout`, so the runner's no-timeout fallback executes.
# Every other case gets `timeout` from link_utils, which left that whole
# fallback — the WARNING and both unbounded branches — dead in tests.
# DERIVED FROM link_utils, not a parallel copy of its list. Review found the
# copy had drifted: `link_utils` gained an `opa` stub (and, then unnecessarily,
# `sed`) when M-12 added the Rego unit-test layer to this runner, and this one
# did not — so CASE 30
# drove the new test.sh with a permanently-red T8 layer ("opa is not on PATH"),
# and its `rc -ne 0` assertion became OVER-DETERMINED: non-zero whatever the
# UNKNOWN-status handling it exists to test did. Two lists that must agree are
# one list; the only difference this function wants is the missing `timeout`,
# so it takes it away rather than rebuilding everything else.
link_utils_no_timeout() {
  local d="$1"
  link_utils "$d"
  rm -f "$d/timeout" || die "cannot remove $d/timeout"
}

# ---------------------------------------------------------------------------
# FIXTURE SETUP MUST NEVER SWALLOW ITS OWN FAILURES.
#
# The first version of these helpers used `cp … 2>/dev/null || true` and
# unchecked redirects. That is the same false-green mechanism M-02's review
# found (a copy that failed on a full disk left the mechanism unexercised while
# both assertions still passed), and here it is worse: a silently-missing
# fixture is INDISTINGUISHABLE FROM A PASS on every NEGATIVE assertion. If
# `test_backend.sh` were never created, CASE 12's "hermetic EXCLUDES the
# network-dependent suites" would pass for the wrong reason and prove nothing.
#
# So every fixture write is checked and any failure aborts the suite loudly
# rather than being reported as a test result — a broken harness is not a test
# outcome. `die` exits 2 to distinguish it from an assertion failure (1).
# ---------------------------------------------------------------------------
die() { echo "HARNESS ERROR: $*" >&2; exit 2; }

# scratch <dir> [native-file-count]
scratch() {
  local d="$1" n="${2:-1}"
  rm -rf "$d" || die "cannot clear $d"
  mkdir -p "$d/scripts" "$d/tests" || die "cannot create $d"
  # `.terraform/` because the runner requires providers to be initialised
  # before `terraform test` can run — see the init-guard case.
  mkdir -p "$d/.terraform" || die "cannot create $d/.terraform"
  cp "$SELF_DIR/scripts/test.sh" "$d/scripts/" || die "cannot copy test.sh into $d"
  cp "$SELF_DIR/scripts/test_integration.sh" "$d/scripts/" || die "cannot copy test_integration.sh into $d"
  cp "$SELF_DIR/Taskfile.yml" "$d/" || die "cannot copy Taskfile.yml into $d"
  # !! DO NOT COPY tests/test_*.sh INTO A SCRATCH TREE. !!
  # CASE 14 deliberately clears the recursion guard and re-enters the runner via
  # a nested `task test`. That is bounded ONLY because a scratch tree contains
  # no real suite — its `tests/` holds the fakes created below and nothing else.
  # Copying this file (or any tests/test_*.sh) in here would make that nested
  # run re-enter THIS file with the guard cleared, which is the fork bomb
  # described at the top. If you need a suite in a scratch tree, WRITE a fake
  # one with add_suite.
  # A POLICY PACK, because M-12 made the Rego unit-test layer (PRD §14 T8) part
  # of this runner and a MISSING policy/ is a failed layer there, not an absent
  # one — policy/ is Tracker D-05's committed deliverable, so a tree without it
  # has a T8 layer that checked nothing. Before this, every fixture in this file
  # was such a tree and seven assertions went red the moment the gate was
  # closed. The fixture models the repo; the gate does not bend to the fixture.
  mkdir -p "$d/policy" || die "cannot create $d/policy"
  printf 'package opencp.policy\n\ndeny contains msg if { false; msg := "x" }\n' \
    > "$d/policy/stub.rego" || die "cannot write $d/policy/stub.rego"
  printf 'package opencp.policy\n\ntest_stub if { true }\n' \
    > "$d/policy/stub_test.rego" || die "cannot write $d/policy/stub_test.rego"
  [ -s "$d/policy/stub_test.rego" ] || die "$d/policy/stub_test.rego is empty"
  [ -s "$d/scripts/test.sh" ] || die "$d/scripts/test.sh is empty or missing"
  [ -s "$d/scripts/test_integration.sh" ] || die "$d/scripts/test_integration.sh is empty or missing"
  local i=1
  while [ "$i" -le "$n" ]; do
    printf 'run "stub%s" {\n  command = plan\n}\n' "$i" > "$d/tests/stub$i.tftest.hcl" \
      || die "cannot write $d/tests/stub$i.tftest.hcl"
    [ -s "$d/tests/stub$i.tftest.hcl" ] || die "$d/tests/stub$i.tftest.hcl is empty"
    i=$((i + 1))
  done
}
add_suite() {   # <projdir> <name> <exitcode>
  local f="$1/tests/test_$2.sh"
  printf '#!/bin/bash\necho "%s ran"\nexit %s\n' "$2" "$3" > "$f" || die "cannot write $f"
  chmod +x "$f" || die "cannot chmod $f"
  [ -s "$f" ] || die "$f is empty after writing"
}
stub_iac() {    # <dir> <terraform|tofu> <test-exit> [passed-count]
  local d="$1" name="$2" rc="$3" passed="${4:-1}"
  mkdir -p "$d"; link_utils "$d"
  CALLS="$WORK/calls.log"; : > "$CALLS"
  : > "$TIMEOUT_LOG"
  # The `test` branch emits a DISTINCTIVE marker line as well as the summary.
  # The runner streams the native output as it arrives (the whole reason it uses
  # a read loop rather than `$(...)`), and review measured that deleting the
  # `printf` which does the streaming SURVIVED the entire suite: the operator
  # would see no `terraform test` output at all during a multi-minute run. A
  # marker no other stub prints makes that streaming falsifiable.
  { printf '#!/bin/bash\n'
    printf 'printf "%%s | %%s\\n" "$(basename "$0")" "$*" >> %s\n' "$CALLS"
    printf 'case "$1" in\n'
    printf '  test) echo "NATIVE-STUB-DETAIL-LINE"; echo "Success! %s passed, 0 failed."; exit %s ;;\n' "$passed" "$rc"
    printf '  *) exit 0 ;;\n'
    printf 'esac\n'; } > "$d/$name"
  chmod +x "$d/$name" || die "cannot chmod $d/$name"
  [ -s "$d/$name" ] || die "$d/$name is empty after writing"
}
run_test_sh() { # <projdir> <stubdir>
  OUT="$(cd "$1" && env -i PATH="$2" HOME="$WORK" /bin/bash scripts/test.sh 2>&1)"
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
P_R67_OPENCP_RC='__OPENCP_RC__'
SAMPLE_R67_OPENCP_RC='<__OPENCP_RC__>'
P_R67_GUARD_UNSET='guard=unset'
SAMPLE_R67_GUARD_UNSET='<guard=unset>'
P_R67_INSTALL_RAN='install ran'
SAMPLE_R67_INSTALL_RAN='<install ran>'
P_R67_NOT_THE_FULL_GATE='not the full gate'
SAMPLE_R67_NOT_THE_FULL_GATE='<not the full gate>'
case "$SAMPLE_R67_OPENCP_RC" in *"$P_R67_OPENCP_RC"*) check "WITNESS: P_R67_OPENCP_RC still matches the string it forbids (SAMPLE_R67_OPENCP_RC)" 0;; *) check "WITNESS: P_R67_OPENCP_RC still matches the string it forbids (SAMPLE_R67_OPENCP_RC)" 1;; esac
case "$SAMPLE_R67_GUARD_UNSET" in *"$P_R67_GUARD_UNSET"*) check "WITNESS: P_R67_GUARD_UNSET still matches the string it forbids (SAMPLE_R67_GUARD_UNSET)" 0;; *) check "WITNESS: P_R67_GUARD_UNSET still matches the string it forbids (SAMPLE_R67_GUARD_UNSET)" 1;; esac
case "$SAMPLE_R67_INSTALL_RAN" in *"$P_R67_INSTALL_RAN"*) check "WITNESS: P_R67_INSTALL_RAN still matches the string it forbids (SAMPLE_R67_INSTALL_RAN)" 0;; *) check "WITNESS: P_R67_INSTALL_RAN still matches the string it forbids (SAMPLE_R67_INSTALL_RAN)" 1;; esac
case "$SAMPLE_R67_NOT_THE_FULL_GATE" in *"$P_R67_NOT_THE_FULL_GATE"*) check "WITNESS: P_R67_NOT_THE_FULL_GATE still matches the string it forbids (SAMPLE_R67_NOT_THE_FULL_GATE)" 0;; *) check "WITNESS: P_R67_NOT_THE_FULL_GATE still matches the string it forbids (SAMPLE_R67_NOT_THE_FULL_GATE)" 1;; esac


# =============================================================================
# CASES: 1-31 — the case set this file declares. check_refs.py asserts that the
# banners it finds EQUAL this set, so a `# CASE n —` the author did not intend —
# inside a heredoc, a jq or awk program, any generated content — is a LOUD
# mismatch rather than a silently-minted extra definition. Scoped honestly:
# that holds for files the checker SCANS (tests/*.sh, scripts/*.sh) and for
# declarations, which are honoured only for files on its DECLARING_SUITES
# allowlist. A suite moved outside those globs is simply unscanned.
# Update it when you add or remove a case; that is the point of declaring it.

# CASE 1 — everything green. The summary is asserted by SPECIFIC LITERALS and a
# per-suite row, never a whole-output grep: a loose pattern like
# `summary|[0-9]+ passed` is satisfied by the terraform STUB's own
# "Success! 1 passed, 0 failed." line, which once let the entire summary block
# be deleted with the suite still green.
# =============================================================================
P1="$WORK/p1"; scratch "$P1"; add_suite "$P1" alpha 0; add_suite "$P1" beta 0
# `7`, NOT stub_iac's default of 1. The passing-run-count assertion below pins a
# literal, and CLAUDE.md's fixture-distinctness rule is per-AXIS: the value must
# differ from every fixture reaching the same code path. CASES 4, 5 and 22 all
# reach this same summary parse with 0, so 1 was distinguishing today — but it
# is the DEFAULT, so the moment any other case relies on the default, hardcoding
# the parse to it becomes undetectable. A value no fixture defaults to closes
# that permanently.
stub_iac "$WORK/bin1" terraform 0 7
run_test_sh "$P1" "$WORK/bin1"
check "all suites pass => exit 0" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" '| test' && check "the native suite was invoked (recorded)" 0 || check "the native suite was invoked (recorded)" 1
has "$OUT" 'alpha ran' && check "shell suite alpha executed" 0 || check "shell suite alpha executed" 1
has "$OUT" 'beta ran' && check "shell suite beta executed" 0 || check "shell suite beta executed" 1
has "$OUT" 'test: summary' && check "the summary header is printed" 0 || check "the summary header is printed" 1
has_line "$OUT" '^  tests/test_alpha\.sh +PASS$' \
  && check "the summary has a per-suite row for alpha marked PASS" 0 \
  || check "the summary has a per-suite row for alpha marked PASS" 1
# EXACT numbers, not a shape. `[0-9]+ suite\(s\), [0-9]+ passed` is satisfied by
# any arithmetic at all — review measured a mutation that decremented the suite
# counter surviving it. Three suites here: the native one, alpha, beta.
has_line "$OUT" '^  4 suite\(s\), 4 passed, 0 failed$' \
  && check "the summary totals are arithmetically right (4/4/0)" 0 \
  || check "the summary totals are arithmetically right (4/4/0)" 1
# AND THE ROW ITSELF, PINNED THE WAY EVERY OTHER ROW IS. Review found the T8
# row — the entire deliverable of round-7 finding 9 — asserted by NOTHING:
# deleting both `row "$OPA_LABEL" …` calls while keeping the counting left both
# suites fully green, and so did renaming the label to "zzz". The counting was
# covered and the reporting was not, which reproduces the defect the row was
# added to fix: a table reading "4 suite(s)" over three rows, with a layer that
# can independently fail the run absent from it.
has_line "$OUT" '^  policy/\*_test\.rego \(opa test\) +PASS$' \
  && check "the Rego unit-test layer gets its own summary ROW" 0 \
  || check "the Rego unit-test layer gets its own summary ROW" 1
# The SHIPPED DEFAULT bound, asserted here because this case sets no override.
# Both layers must be bounded: `Taskfile.yml` and the script header both justify
# themselves with "one hang cannot hang CI", and that claim rests entirely on
# this default.
file_has_line "$TIMEOUT_LOG" '^timeout 900 terraform test$' \
  && check "the NATIVE layer runs under the default 900s bound" 0 \
  || check "the NATIVE layer runs under the default 900s bound" 1
file_has_line "$TIMEOUT_LOG" '^timeout 900 bash tests/test_alpha\.sh$' \
  && check "each SHELL suite runs under the default 900s bound" 0 \
  || check "each SHELL suite runs under the default 900s bound" 1
# EXACT column alignment, pinned once. Every other row assertion uses ` +`, so
# the `%-42s` padding that produces NFR-7's aligned table was unasserted and a
# mutation to bare `%s` stayed green. 19-char name -> 23 pad + 1 separator = 24.
has_line "$OUT" '^  tests/test_alpha\.sh {24}PASS$' \
  && check "summary rows are COLUMN-ALIGNED, not just space-separated" 0 \
  || check "summary rows are COLUMN-ALIGNED, not just space-separated" 1
# THE NATIVE ROW'S SUCCESS LABEL, pinned POSITIVELY — and this one is
# load-bearing in a way that is easy to miss. Before this assertion the string
# `PASS` on the native row appeared in the suite ONLY inside two NEGATIVE
# checks: CASE 25's "the unterminated failing run is NOT reported PASS" and
# CASE 30's "the native row reports UNKNOWN, not PASS". Relabelling success from
# `PASS` to anything else therefore satisfied both for free — including the case
# that guards the round-2 [high] FALSE GREEN. A negative assertion on a string
# is only as good as a positive assertion that the string is what success
# actually prints. Alignment pinned here too, on the LONGEST row: the label is
# 27 chars, so `%-42s` gives 15 pad + 1 separator = 16 (derived and measured;
# do not eyeball it).
has_line "$OUT" '^  tests/\*\.tftest\.hcl \(native\) {16}PASS$' \
  && check "the NATIVE row's success label is PASS, and aligned" 0 \
  || check "the NATIVE row's success label is PASS, and aligned" 1
# finding 2 (X21/P10): the passing-RUN COUNT, the only operator-visible
# confirmation of how much the native layer actually verified.
has_line "$OUT" '^test: \[native\] OK — 7 passing run\(s\)$' \
  && check "the native layer reports HOW MANY runs passed (7, not a default)" 0 \
  || check "the native layer reports HOW MANY runs passed (7, not a default)" 1

# =============================================================================
# CASE 2 — a failing shell suite, asserted via its SUMMARY ROW. A bare
# `grep -q 'broken'` matches the runner's own pre-run echo and the fake suite's
# output, so it cannot distinguish "the report names the failure" from
# "something echoed the path".
# =============================================================================
P2="$WORK/p2"; scratch "$P2"; add_suite "$P2" alpha 0; add_suite "$P2" broken 1; add_suite "$P2" gamma 0
stub_iac "$WORK/bin2" terraform 0
run_test_sh "$P2" "$WORK/bin2"
check "a failing shell suite fails the aggregate" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has_line "$OUT" '^  tests/test_broken\.sh +FAIL$' \
  && check "the summary marks the failing suite FAIL by name" 0 \
  || check "the summary marks the failing suite FAIL by name" 1
has "$OUT" 'gamma ran' \
  && check "suites AFTER the failing one still ran (no early exit)" 0 \
  || check "suites AFTER the failing one still ran (no early exit)" 1
# finding 2 (X10): a non-zero exit with no REASON printed is a bad gate. The
# aggregate failure line survived deletion because only the rc was asserted.
has_line "$OUT" '^test: FAILED — 1 suite\(s\) did not pass\.$' \
  && check "the aggregate failure states HOW MANY suites failed" 0 \
  || check "the aggregate failure states HOW MANY suites failed" 1
# finding 2 (X22): the per-suite failure line carries the exit code, which is
# the operator's first diagnostic.
has_line "$OUT" 'tests/test_broken\.sh FAILED \(exit 1\)' \
  && check "the failing suite's own exit code is reported" 0 \
  || check "the failing suite's own exit code is reported" 1

# =============================================================================
# CASE 3 — the native suite fails; shell suites must still run so one report
# covers everything.
# =============================================================================
P3="$WORK/p3"; scratch "$P3"; add_suite "$P3" alpha 0
stub_iac "$WORK/bin3" terraform 1
run_test_sh "$P3" "$WORK/bin3"
check "a failing native suite fails the aggregate" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" 'alpha ran' \
  && check "shell suites still run after a native failure" 0 \
  || check "shell suites still run after a native failure" 1
# The runner reads the native output line by line specifically so it appears AS
# IT HAPPENS (a multi-minute run behind `$(...)` would show nothing until the
# end). Review measured that deleting the one `printf` doing that streaming
# SURVIVED the whole suite: the operator would see no terraform output at all,
# on the layer whose failure detail matters most. This is the assertion CASE 18
# already had for the go layer and this file lacked for the native one.
has "$OUT" 'NATIVE-STUB-DETAIL-LINE' \
  && check "the native suite's OWN output is surfaced, not swallowed" 0 \
  || check "the native suite's OWN output is surfaced, not swallowed" 1
# finding 2 (X23): the native failure must SAY it failed and where to look.
has "$OUT" 'see the run output above' \
  && check "the native failure points the operator at the run output" 0 \
  || check "the native failure points the operator at the run output" 1

# =============================================================================
# CASE 4 — ZERO native test files. `terraform test` prints
# "Success! 0 passed, 0 failed." and exits **0** on an empty suite (verified
# directly), so an exit-code-only check reports PASS for a tree whose tests have
# all been deleted. A gate that goes green when its tests vanish is worse than
# no gate.
# =============================================================================
P4="$WORK/p4"; scratch "$P4" 0
stub_iac "$WORK/bin4" terraform 0 0
run_test_sh "$P4" "$WORK/bin4"
check "ZERO native test files FAILS the run" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has_i "$OUT" 'no native test files' \
  && check "the refusal says there are no native test files" 0 \
  || check "the refusal says there are no native test files" 1

# =============================================================================
# CASE 5 — native exits 0 but reports ZERO passing runs. Distinct from CASE 4:
# the files exist, yet nothing ran.
# =============================================================================
P5="$WORK/p5"; scratch "$P5"
stub_iac "$WORK/bin5" terraform 0 0
run_test_sh "$P5" "$WORK/bin5"
check "native exiting 0 with ZERO passing runs FAILS" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has_i "$OUT" 'no passing runs' \
  && check "the failure says the native suite reported no passing runs" 0 \
  || check "the failure says the native suite reported no passing runs" 1

# =============================================================================
# CASE 6 — no IaC binary
# =============================================================================
P6="$WORK/p6"; scratch "$P6"
mkdir -p "$WORK/bin6"; link_utils "$WORK/bin6"; : > "$WORK/calls.log"
run_test_sh "$P6" "$WORK/bin6"
check "no terraform/tofu => fails" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" 'neither terraform nor tofu' \
  && check "the failure states neither terraform nor tofu was found" 0 \
  || check "the failure states neither terraform nor tofu was found" 1

# =============================================================================
# CASE 7 — recursion guard, CONSUMER half: the variable already set must refuse.
# =============================================================================
P7="$WORK/p7"; scratch "$P7"; add_suite "$P7" alpha 0
stub_iac "$WORK/bin7" terraform 0
OUT="$(cd "$P7" && env -i PATH="$WORK/bin7" HOME="$WORK" OPENCP_TEST_RUNNING=1 /bin/bash scripts/test.sh 2>&1)"; RC=$?
check "re-entry with the guard already set refuses" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" 'REFUSING to run recursively' \
  && check "the refusal explains itself" 0 || check "the refusal explains itself" 1
# finding 2 (X24): the refusal's four explanatory lines survived deletion,
# including the REMEDY. Given this guard's history — the fork bomb that OOM
# killed the session three times — someone who hits it needs to be told both
# why it exists and how to test the runner legitimately, not just "refusing".
has "$OUT" 'env -u OPENCP_TEST_RUNNING' \
  && check "the recursion refusal carries the legitimate-testing remedy" 0 \
  || check "the recursion refusal carries the legitimate-testing remedy" 1
has_i "$OUT" 'forks without' \
  && check "the recursion refusal says WHY nesting is refused" 0 \
  || check "the recursion refusal says WHY nesting is refused" 1

# =============================================================================
# CASE 8 — recursion guard, PRODUCER half, PROVEN WITHOUT RECURSING.
#
#   CASE 7 only PRE-SETS the variable, so it proves the refusal and nothing about
# the variable being EXPORTED to a child. The obvious way to prove the export is
# to have a suite re-invoke the runner — and that is precisely the fork bomb
# described at the top of this file, because the mutation battery deletes the
# guard.
#
# Instead the scratch suite PRINTS its inherited environment. If the runner
# exports the guard, the child sees `guard=1`; if the `export` is removed, the
# child sees `guard=unset` and this case fails — the same detection, with no
# child ever re-entering the runner. Safe under every mutation.
# =============================================================================
P8="$WORK/p8"; scratch "$P8"
cat > "$P8/tests/test_guardprobe.sh" <<'INNER'
#!/bin/bash
# Prints what the runner exported to it. NOTHING here invokes the runner.
echo "guard=${OPENCP_TEST_RUNNING:-unset}"
exit 0
INNER
chmod +x "$P8/tests/test_guardprobe.sh"
stub_iac "$WORK/bin8" terraform 0
run_test_sh "$P8" "$WORK/bin8"
check "the guard-probe run succeeds" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
has "$OUT" 'guard=1' \
  && check "the runner EXPORTS the guard to its child suites (producer half)" 0 \
  || check "the runner EXPORTS the guard to its child suites (producer half)" 1
has "$OUT" "$P_R67_GUARD_UNSET" \
  && check "the child did NOT see an unset guard" 1 \
  || check "the child did NOT see an unset guard" 0

# =============================================================================
# CASE 9 — a HANGING suite must be bounded, or one hang hangs the T9 CI gate
# forever with no diagnostic. TEST_SUITE_TIMEOUT keeps this case fast.
# =============================================================================
P9="$WORK/p9"; scratch "$P9"
printf '#!/bin/bash\nsleep 300\n' > "$P9/tests/test_hang.sh"; chmod +x "$P9/tests/test_hang.sh"
stub_iac "$WORK/bin9" terraform 0
S=$SECONDS
OUT="$(cd "$P9" && env -i PATH="$WORK/bin9" HOME="$WORK" TEST_SUITE_TIMEOUT=3 /bin/bash scripts/test.sh 2>&1)"; RC=$?
ELAPSED=$((SECONDS - S))
check "a hanging suite FAILS the run rather than hanging it" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
[ "$ELAPSED" -lt 60 ] && check "the hang was BOUNDED (returned in <60s)" 0 || check "the hang was BOUNDED (returned in <60s)" 1
has "$OUT" 'TIMED OUT' \
  && check "the timeout is reported so the operator knows why" 0 \
  || check "the timeout is reported so the operator knows why" 1
# NAMED and ANCHORED, because the loose grep above is satisfied by the summary
# ROW: the sweep measured this stderr line surviving deletion. With many suites
# the operator needs to know WHICH one hung.
has_line "$OUT" '^test: \[shell\] tests/test_hang\.sh TIMED OUT after 3s\.$' \
  && check "the hanging suite is named, with its bound, on stderr" 0 \
  || check "the hanging suite is named, with its bound, on stderr" 1

# =============================================================================
# CASE 10 — tofu alone (OpenTofu compatibility is a hard rule)
# =============================================================================
P10="$WORK/p10"; scratch "$P10"
stub_iac "$WORK/bin10" tofu 0
run_test_sh "$P10" "$WORK/bin10"
check "tofu alone satisfies the IaC dependency" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
file_has_line "$WORK/calls.log" '^tofu' && check "tofu was the binary invoked (recorded)" 0 || check "tofu was the binary invoked (recorded)" 1

# =============================================================================
# CASE 11 — invoked from an UNRELATED cwd, exercising PROJECT_DIR resolution and
# its `$0`-without-separator fallback. Every other case cd's in first, which
# would leave that whole block dead.
# =============================================================================
P11="$WORK/p11"; scratch "$P11"; add_suite "$P11" alpha 0
stub_iac "$WORK/bin11" terraform 0
OUT="$(cd "$WORK" && env -i PATH="$WORK/bin11" HOME="$WORK" /bin/bash "$P11/scripts/test.sh" 2>&1)"; RC=$?
check "invoked from an unrelated cwd it still succeeds" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
has "$OUT" 'alpha ran' \
  && check "invoked from elsewhere it still finds the project's suites" 0 \
  || check "invoked from elsewhere it still finds the project's suites" 1

# =============================================================================
# CASE 12 — TEST_SCOPE=hermetic. Two real suites make live registry calls
# (test_backend, test_install), so the full gate is only as reliable as the
# registry; a review of the previous attempt MEASURED the gate flipping between
# rc 201 with 2 of 7 red and rc 0 with 7/7 on an unmodified tree. A hermetic
# subset is therefore selectable — but only on explicit request, and the run
# must say loudly that it is NOT the full gate and list what it skipped.
# =============================================================================
P12="$WORK/p12"; scratch "$P12"
add_suite "$P12" backend 0; add_suite "$P12" install 0; add_suite "$P12" report 0
stub_iac "$WORK/bin12" terraform 0
OUT="$(cd "$P12" && env -i PATH="$WORK/bin12" HOME="$WORK" TEST_SCOPE=hermetic /bin/bash scripts/test.sh 2>&1)"; RC=$?
check "TEST_SCOPE=hermetic still succeeds" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
has "$OUT" 'report ran' \
  && check "hermetic scope still runs the hermetic suites" 0 \
  || check "hermetic scope still runs the hermetic suites" 1
has "$OUT" 'backend ran' \
  && check "hermetic scope EXCLUDES the network-dependent suites" 1 \
  || check "hermetic scope EXCLUDES the network-dependent suites" 0
# TWO sites, asserted SEPARATELY. Both exist on purpose — the warning has to be
# visible BEFORE a long run starts, and again in the summary an operator scrolls
# back to — and a single `grep -qi 'not the full gate'` cannot tell them apart:
# the battery measured M15 (gutting the up-front warning) SURVIVING because the
# summary footer satisfied that one grep. One assert per site, or one site can
# be deleted silently.
has_line "$OUT" '^test: TEST_SCOPE=hermetic .*NOT the full gate' \
  && check "hermetic warns UP FRONT that it is NOT the full gate" 0 \
  || check "hermetic warns UP FRONT that it is NOT the full gate" 1
# The warning is TWO lines and the second was the residue of the M15/M15c fix:
# replacing it with "ok." survived. It is the half that tells the operator the
# excluded suites are listed rather than dropped.
has_line "$OUT" '^ +suites are excluded and reported as EXCLUDED below\.$' \
  && check "the up-front warning says the exclusions are LISTED below" 0 \
  || check "the up-front warning says the exclusions are LISTED below" 1
has_line "$OUT" '^  TEST_SCOPE=hermetic: this is NOT the full gate' \
  && check "the SUMMARY footer repeats that it is NOT the full gate" 0 \
  || check "the SUMMARY footer repeats that it is NOT the full gate" 1
has_line "$OUT" '^  tests/test_backend\.sh +EXCLUDED$' \
  && check "test_backend appears in the summary as EXCLUDED, not omitted" 0 \
  || check "test_backend appears in the summary as EXCLUDED, not omitted" 1
# BOTH named suites, asserted separately. The row and the Taskfile both claim
# hermetic drops TWO suites, and review measured that dropping test_install
# from the exclusion list SURVIVED — only test_backend's exclusion was pinned,
# so half the documented behaviour was unverified.
has "$OUT" "$P_R67_INSTALL_RAN" \
  && check "hermetic scope EXCLUDES test_install too" 1 \
  || check "hermetic scope EXCLUDES test_install too" 0
has_line "$OUT" '^  tests/test_install\.sh +EXCLUDED$' \
  && check "test_install appears in the summary as EXCLUDED, not omitted" 0 \
  || check "test_install appears in the summary as EXCLUDED, not omitted" 1
# Honest arithmetic: 5 considered (native + the Rego unit-test layer + 3
# shell), 3 ran and passed, 2 excluded. The Rego layer is COUNTED and never
# excluded — it is credential-free, which is the whole reason PRD §14 T8 puts
# it here rather than only in `task policy`. It joined the table when review
# found it could fail the run while being absent from the summary. `passed + failed` must not silently disagree with the suite count —
# review measured "4 suite(s), 2 passed, 0 failed", which reads as two suites
# having vanished.
has_line "$OUT" '^  5 suite\(s\), 3 passed, 0 failed, 2 excluded$' \
  && check "the hermetic totals account for the excluded suites explicitly" 0 \
  || check "the hermetic totals account for the excluded suites explicitly" 1

# =============================================================================
# CASE 13 — the DEFAULT scope runs everything, so hermetic cannot become the
# accidental default.
# =============================================================================
P13="$WORK/p13"; scratch "$P13"; add_suite "$P13" backend 0; add_suite "$P13" report 0
stub_iac "$WORK/bin13" terraform 0
run_test_sh "$P13" "$WORK/bin13"
has "$OUT" 'backend ran' \
  && check "the DEFAULT scope runs the network-dependent suites too" 0 \
  || check "the DEFAULT scope runs the network-dependent suites too" 1
has_i "$OUT" "$P_R67_NOT_THE_FULL_GATE" \
  && check "a default run does NOT claim to be partial (neither site)" 1 \
  || check "a default run does NOT claim to be partial (neither site)" 0

# =============================================================================
# CASE 14 — `task test` wiring, in a SCRATCH project. `-u OPENCP_TEST_RUNNING`
# is REQUIRED: when the real `task test` runs this file it exports the guard, and
# a nested `task test` would inherit it and be refused — failing this case for a
# reason unrelated to the task. (This is a nested TASK invocation on a scratch
# tree with a stub terraform; it is bounded and does not re-enter this file,
# because the scratch tree contains only the fake suites created above.)
# =============================================================================
if command -v task >/dev/null 2>&1; then
  P14="$WORK/p14"; scratch "$P14"; add_suite "$P14" alpha 0
  stub_iac "$WORK/bin14" terraform 0
  TOUT="$(cd "$P14" && env -u OPENCP_TEST_RUNNING -u TEST_SCOPE -u TEST_SUITE_TIMEOUT PATH="$WORK/bin14:$PATH" task test 2>&1)"; TRC=$?
  check "task test runs and succeeds in a scratch project" "$([ "$TRC" -eq 0 ] && echo 0 || echo 1)"
  has "$TOUT" 'alpha ran' \
    && check "task test reaches the shell suites" 0 || check "task test reaches the shell suites" 1
  add_suite "$P14" broken 1
  TOUT2="$(cd "$P14" && env -u OPENCP_TEST_RUNNING -u TEST_SCOPE -u TEST_SUITE_TIMEOUT PATH="$WORK/bin14:$PATH" task test 2>&1)"; TRC2=$?
  check "task test PROPAGATES a suite failure (T9's gate depends on it)" "$([ "$TRC2" -ne 0 ] && echo 0 || echo 1)"
else
  echo "SKIP: task not on PATH"; skipped=$((skipped + 1))
fi

# =============================================================================
# CASE 15 — `test:integration` WITHOUT the opt-in must REFUSE. A silent pass
# would look like integration coverage ran when nothing did.
# =============================================================================
P15="$WORK/p15"; scratch "$P15"
mkdir -p "$WORK/bin15"; link_utils "$WORK/bin15"
OUT="$(cd "$P15" && env -i PATH="$WORK/bin15" HOME="$WORK" /bin/bash scripts/test_integration.sh 2>&1)"; RC=$?
check "test:integration without opt-in REFUSES (non-zero)" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" 'RUN_INTEGRATION' \
  && check "the refusal names the opt-in variable" 0 || check "the refusal names the opt-in variable" 1
has_line_i "$OUT" 'credential|subscription' \
  && check "the refusal explains WHY it is gated" 0 || check "the refusal explains WHY it is gated" 1
# finding 2 (X25): the REMEDY. A gate that refuses without saying how to
# proceed deliberately is a gate people work around.
has "$OUT" 'RUN_INTEGRATION=1 task test:integration' \
  && check "the refusal shows how to opt in deliberately" 0 \
  || check "the refusal shows how to opt in deliberately" 1
# ANCHORED to the pointer line itself. The unanchored `grep -q 'task test'`
# here was VACUOUS: it was satisfied by the refusal's REASON line ("It is gated
# separately from 'task test' so the fast gate never depends on Azure"), so
# deleting the actual pointer left this suite green AND this assertion passing.
# Review measured it. That mattered more than one assertion: it falsified the
# register's stated guarantee, since a REMEDY line could vanish silently while
# an assertion named for it stayed green.
has_line "$OUT" '^ +For the credential-free gate instead:  task test$' \
  && check "the refusal points at the credential-free gate instead" 0 \
  || check "the refusal points at the credential-free gate instead" 1

# =============================================================================
# CASE 16 — opted in, Terratest layer not built yet: skip LOUDLY, exit 0.
# =============================================================================
P16="$WORK/p16"; scratch "$P16"; mkdir -p "$P16/tests/terratest"
mkdir -p "$WORK/bin16"; link_utils "$WORK/bin16"
printf '#!/bin/bash\nexit 0\n' > "$WORK/bin16/go"; chmod +x "$WORK/bin16/go"
OUT="$(cd "$P16" && env -i PATH="$WORK/bin16" HOME="$WORK" RUN_INTEGRATION=1 /bin/bash scripts/test_integration.sh 2>&1)"; RC=$?
check "opted in with no Go tests yet does not fail" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
has_i "$OUT" 'skip' && check "the absent layer is reported as skipped" 0 || check "the absent layer is reported as skipped" 1
# The CITATION, on its own anchored line, and the ownership statement
# separately. A bare `grep -q 'T3'` was satisfied by the neighbouring
# layer-label sentence, so the line round-3 finding 3 actually corrected — which
# spec the script points the operator at — could be rewritten with the suite
# green. Same two-sites-two-asserts precedent as M15/M15c. The old assertion's
# description ("names T3 as what adds the layer") also contradicted the message
# it checked, which says nothing currently adds it.
# ANCHORED, because the row describes these as asserted "on their own anchored
# line" and an unanchored `grep -q` does not make that true. Each string does
# occur exactly once today, so the substance held — but a wording claim about
# coverage has to match the coverage.
has_line "$OUT" '^ +The suite this task runs is PRD §14 T3 \(PRD\.md:331\), the Terratest$' \
  && check "the skip cites the layer as PRD §14 T3, on its own line" 0 \
  || check "the skip cites the layer as PRD §14 T3, on its own line" 1
has_i "$OUT" 'not a Tracker item' \
  && check "the skip says T3 is not a Tracker item" 0 \
  || check "the skip says T3 is not a Tracker item" 1
has_i "$OUT" 'no owner' \
  && check "the skip says the layer is currently unowned" 0 \
  || check "the skip says the layer is currently unowned" 1

# =============================================================================
# CASE 17 — opted in with Go tests: `go test` must actually run, in
# tests/terratest. The stub logs its command NAME as well as its args.
# =============================================================================
# TWO test files, one of them NESTED in a subpackage. One top-level file cannot
# distinguish a correct glob from a doubled one: review measured the shipped
# pair of globs counting a single top-level file TWICE and reporting 3 files for
# 2, because `**` already matches zero path components. A derived number printed
# wrongly is the same defect class R-30 polices in comments and tracker rows.
P17="$WORK/p17"; scratch "$P17"; mkdir -p "$P17/tests/terratest/aks"
printf 'module example.test\n\ngo 1.21\n' > "$P17/tests/terratest/go.mod"
printf 'package main\n' > "$P17/tests/terratest/main_test.go"
printf 'package aks\n' > "$P17/tests/terratest/aks/aks_test.go"
GOD="$WORK/bin17"; mkdir -p "$GOD"; link_utils "$GOD"
GO_CALLS="$WORK/go.calls"; : > "$GO_CALLS"
{ printf '#!/bin/bash\n'; printf 'printf "%%s | go %%s\\n" "$PWD" "$*" >> %s\n' "$GO_CALLS"; printf 'exit 0\n'; } > "$GOD/go"
chmod +x "$GOD/go"
OUT="$(cd "$P17" && env -i PATH="$GOD" HOME="$WORK" RUN_INTEGRATION=1 /bin/bash scripts/test_integration.sh 2>&1)"; RC=$?
check "opted in with Go tests => succeeds" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
# THE PRE-APPLY WARNING, which the sweep found WHOLLY UNPINNED — and of every
# line in this item it is the one with real-world consequences. Once opted in,
# this is the last thing printed before a real `terraform apply` runs against
# whatever subscription happens to be active. Deleting it left the suite green.
has "$OUT" 'the Terratest layer is ENABLED' \
  && check "the opted-in run announces that the layer is ENABLED" 0 \
  || check "the opted-in run announces that the layer is ENABLED" 1
has "$OUT" 'applies real Azure resources' \
  && check "the opted-in run warns it applies REAL resources" 0 \
  || check "the opted-in run warns it applies REAL resources" 1
has "$OUT" 'az account show' \
  && check "that warning tells the operator how to check the subscription" 0 \
  || check "that warning tells the operator how to check the subscription" 1
file_has "$GO_CALLS" 'go test' && check "'go test' was actually invoked (recorded)" 0 || check "'go test' was actually invoked (recorded)" 1
file_has "$GO_CALLS" "tests/terratest | go test" \
  && check "'go test' ran with tests/terratest as its working directory" 0 \
  || check "'go test' ran with tests/terratest as its working directory" 1
has "$OUT" 'found 2 Go test file(s)' \
  && check "the Go test file count is derived correctly (2, one nested)" 0 \
  || check "the Go test file count is derived correctly (2, one nested)" 1
# The FULL argv, because -timeout is load-bearing and was unasserted: go's
# DEFAULT is 10m, which would kill a real 90m apply mid-flight and orphan
# billable resources — the exact hazard this script's own failure message warns
# about. Review measured both dropping the flag and hardcoding the value
# SURVIVING.
file_has_line "$GO_CALLS" 'go test \./\.\.\. -v -timeout 90m$' \
  && check "'go test' carries -v and the default -timeout 90m" 0 \
  || check "'go test' carries -v and the default -timeout 90m" 1

# =============================================================================
# CASE 18 — `go test` FAILING: the one branch the integration layer exists for.
# A stub that only ever exits 0 proves nothing about it.
# =============================================================================
P18="$WORK/p18"; scratch "$P18"; mkdir -p "$P18/tests/terratest"
printf 'module example.test\n\ngo 1.21\n' > "$P18/tests/terratest/go.mod"
printf 'package main\n' > "$P18/tests/terratest/main_test.go"
FAILGO="$WORK/bin18"; mkdir -p "$FAILGO"; link_utils "$FAILGO"
printf '#!/bin/bash\necho "--- FAIL: TestSomething (0.01s)" >&2\nexit 1\n' > "$FAILGO/go"; chmod +x "$FAILGO/go"
OUT="$(cd "$P18" && env -i PATH="$FAILGO" HOME="$WORK" RUN_INTEGRATION=1 /bin/bash scripts/test_integration.sh 2>&1)"; RC=$?
check "a FAILING 'go test' fails test:integration" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" 'go test reported failures' \
  && check "the go-test failure is reported as such" 0 || check "the go-test failure is reported as such" 1
has "$OUT" 'FAIL: TestSomething' \
  && check "go's own failure output is surfaced, not swallowed" 0 \
  || check "go's own failure output is surfaced, not swallowed" 1
# finding 2 (X17): the orphaned-billable-resources warning. This layer's whole
# justification for existing behind an opt-in is that it creates real Azure
# resources; a test that aborts before its deferred destroy leaves them
# running, and the failure path is the only place that can say so.
has_i "$OUT" 'real resources may still exist' \
  && check "the go-test failure warns that resources may be orphaned" 0 \
  || check "the go-test failure warns that resources may be orphaned" 1
has_i "$OUT" 'scratch subscription' \
  && check "that warning names the scratch subscription to check" 0 \
  || check "that warning names the scratch subscription to check" 1

# =============================================================================
# CASE 19 — opted in, Go tests present, toolchain absent
# =============================================================================
P19="$WORK/p19"; scratch "$P19"; mkdir -p "$P19/tests/terratest"
printf 'module example.test\n\ngo 1.21\n' > "$P19/tests/terratest/go.mod"
printf 'package main\n' > "$P19/tests/terratest/main_test.go"
mkdir -p "$WORK/bin19"; link_utils "$WORK/bin19"
OUT="$(cd "$P19" && env -i PATH="$WORK/bin19" HOME="$WORK" RUN_INTEGRATION=1 /bin/bash scripts/test_integration.sh 2>&1)"; RC=$?
check "opted in with Go tests but no toolchain => fails" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" 'go.dev/dl' \
  && check "the missing-Go failure carries the install URL" 0 \
  || check "the missing-Go failure carries the install URL" 1

# =============================================================================
# CASE 20 — invoked as `bash test.sh` from INSIDE scripts/, i.e. with a $0 that
# has NO directory separator. CASE 11 passes an absolute path, so it exercises
# the normal branch; this is the only case that reaches the `_src_dir="."`
# fallback, which would otherwise be dead code that a mutation could delete
# with the whole suite still green.
# =============================================================================
P20="$WORK/p20"; scratch "$P20"; add_suite "$P20" alpha 0
stub_iac "$WORK/bin20" terraform 0
OUT="$(cd "$P20/scripts" && env -i PATH="$WORK/bin20" HOME="$WORK" /bin/bash test.sh 2>&1)"; RC=$?
check "invoked as 'bash test.sh' from inside scripts/ it still succeeds" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
has "$OUT" 'alpha ran' \
  && check "the separator-less \$0 fallback resolves the project dir" 0 \
  || check "the separator-less \$0 fallback resolves the project dir" 1

# =============================================================================
# CASE 21 — RUN_INTEGRATION=0 must REFUSE. CASE 15 leaves it unset, so a gate
# written as `[ -n "$RUN_INTEGRATION" ]` passes CASE 15 while treating an
# explicit opt-OUT as an opt-in — the worst direction for a task that applies
# billable Azure resources.
# =============================================================================
P21="$WORK/p21"; scratch "$P21"
mkdir -p "$WORK/bin21"; link_utils "$WORK/bin21"
OUT="$(cd "$P21" && env -i PATH="$WORK/bin21" HOME="$WORK" RUN_INTEGRATION=0 /bin/bash scripts/test_integration.sh 2>&1)"; RC=$?
check "RUN_INTEGRATION=0 REFUSES (an explicit opt-OUT is not an opt-in)" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
# The rc alone is satisfied by ANY non-zero exit — including rc 127 from a
# scratch tree where the script failed to copy. The message is what proves the
# refusal was reached, as CASE 15 already asserts for the unset case.
has "$OUT" 'RUN_INTEGRATION is not set to 1' \
  && check "the opt-OUT refusal is the gate's own message, not an exec failure" 0 \
  || check "the opt-OUT refusal is the gate's own message, not an exec failure" 1

# =============================================================================
# CASE 22 — the native command exits 0 and prints NOTHING the summary parser can
# read. Distinct from CASE 4 (no files) and CASE 5 ("0 passed"): here the runner
# has no evidence either way, and "no evidence" must be a FAILURE, because this
# gate stands in front of `plan`/`up`.
#
# This case exists because the mutation battery found the parser's initializer
# (`NATIVE_PASSED=0`) was NOT falsifiable: flipping it to 1 survived the whole
# suite, since every other case's stub prints a summary line the parse loop then
# overwrites it from. The initializer IS the handling for this path, so nothing
# covered the one situation it governs.
# =============================================================================
P22="$WORK/p22"; scratch "$P22"
D22="$WORK/bin22"; mkdir -p "$D22"; link_utils "$D22"
printf '#!/bin/bash\ncase "$1" in\n  test) echo "some unparsable chatter"; exit 0 ;;\n  *) exit 0 ;;\nesac\n' > "$D22/terraform"
chmod +x "$D22/terraform"
OUT="$(cd "$P22" && env -i PATH="$D22" HOME="$WORK" /bin/bash scripts/test.sh 2>&1)"; RC=$?
check "native exiting 0 with NO parsable summary FAILS" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has_i "$OUT" 'no passing runs' \
  && check "the unparsable-summary failure says no passing runs were reported" 0 \
  || check "the unparsable-summary failure says no passing runs were reported" 1

# =============================================================================
# CASE 23 — an unrecognised TEST_SCOPE must REFUSE, not fall through. Review
# measured the whole validator (`case "$SCOPE" in full|hermetic) ... *) exit`)
# being replaced by an accept-anything version and SURVIVING: it had no test at
# all. Falling through would run the FULL gate under a scope the operator
# believed was reduced, or vice versa, with no signal either way.
# =============================================================================
P23="$WORK/p23"; scratch "$P23"; add_suite "$P23" alpha 0
stub_iac "$WORK/bin23" terraform 0
OUT="$(cd "$P23" && env -i PATH="$WORK/bin23" HOME="$WORK" TEST_SCOPE=quick /bin/bash scripts/test.sh 2>&1)"; RC=$?
check "an unrecognised TEST_SCOPE REFUSES rather than falling through" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" 'TEST_SCOPE' \
  && check "the scope refusal names the variable" 0 || check "the scope refusal names the variable" 1
has "$OUT" 'hermetic' \
  && check "the scope refusal lists the legal values" 0 || check "the scope refusal lists the legal values" 1
has "$OUT" 'alpha ran' \
  && check "the scope refusal happens BEFORE any suite runs" 1 \
  || check "the scope refusal happens BEFORE any suite runs" 0

# =============================================================================
# CASE 24 — the NATIVE layer hanging. CASE 9 covers a hanging SHELL suite; the
# native branch has its own timeout handling and its own summary row, and
# review measured that branch being disabled while the suite stayed green. The
# native suite is the long one, so it is the likelier thing to hang.
# =============================================================================
P24="$WORK/p24"; scratch "$P24"
D24="$WORK/bin24"; mkdir -p "$D24"; link_utils "$D24"
printf '#!/bin/bash\ncase "$1" in\n  test) sleep 300 ;;\n  *) exit 0 ;;\nesac\n' > "$D24/terraform"
chmod +x "$D24/terraform"
S=$SECONDS
OUT="$(cd "$P24" && env -i PATH="$D24" HOME="$WORK" TEST_SUITE_TIMEOUT=3 /bin/bash scripts/test.sh 2>&1)"; RC=$?
ELAPSED=$((SECONDS - S))
check "a hanging NATIVE suite FAILS the run rather than hanging it" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
[ "$ELAPSED" -lt 60 ] && check "the native hang was BOUNDED (returned in <60s)" 0 || check "the native hang was BOUNDED (returned in <60s)" 1
has_line "$OUT" '^  tests/\*\.tftest\.hcl \(native\) +TIMED OUT$' \
  && check "the native row reports TIMED OUT in the summary" 0 \
  || check "the native row reports TIMED OUT in the summary" 1
# The stderr MESSAGE and its REMEDY, distinct from the summary row above. The
# derived message sweep found this whole block WHOLLY UNPINNED: the row
# assertion matches the summary line, so deleting the diagnostic and the
# "raise the bound" advice left the suite green. An operator whose CI job just
# died at 900s needs the number and the knob, not a table cell.
has_line "$OUT" '^test: \[native\] TIMED OUT after 3s\.$' \
  && check "the native timeout is diagnosed with its actual bound" 0 \
  || check "the native timeout is diagnosed with its actual bound" 1
has "$OUT" 'raise the bound with TEST_SUITE_TIMEOUT' \
  && check "the native timeout names the knob that raises it" 0 \
  || check "the native timeout names the knob that raises it" 1

# =============================================================================
# CASE 25 — THE FALSE GREEN. A native run that FAILS but whose final output line
# carries NO TRAILING NEWLINE.
#
# The runner recovers the native exit status by having the process substitution
# print it on a sentinel line, because a process substitution discards the
# status. If terraform's last line is unterminated, the sentinel is CONCATENATED
# onto it, the prefix match never fires, and the status defaults to 0 — so a
# failing native suite is reported PASS and the whole gate exits 0. Review
# reproduced exactly that against the shipped script:
#
#     test: [native] OK — 100 passing run(s)
#       1 suite(s), 1 passed, 0 failed
#     test: all suites passed.        RC=0
#
# This is the precise class this script's header says it exists to prevent, in
# the worst direction: T9 puts `task test` in front of `plan`/`up`, so a
# vacuous green authorises an apply. It is also an R-30 miss of mine — I
# mutated the sibling initializer `NATIVE_PASSED=0` and built CASE 22 on the
# reasoning that "no evidence must be a FAILURE", then never mutated
# `NATIVE_RC=0` two lines away.
# =============================================================================
P25="$WORK/p25"; scratch "$P25"
D25="$WORK/bin25"; mkdir -p "$D25"; link_utils "$D25"
{ printf '#!/bin/bash\n'
  printf 'case "$1" in\n'
  printf '  test) printf "Failure! 100 passed, 24 failed."; exit 1 ;;\n'
  printf '  *) exit 0 ;;\n'
  printf 'esac\n'; } > "$D25/terraform"
chmod +x "$D25/terraform"
OUT="$(cd "$P25" && env -i PATH="$D25" HOME="$WORK" /bin/bash scripts/test.sh 2>&1)"; RC=$?
check "a FAILING native run with no trailing newline FAILS the gate" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has_line "$OUT" '^  tests/\*\.tftest\.hcl \(native\) +PASS$' \
  && check "the unterminated failing run is NOT reported PASS" 1 \
  || check "the unterminated failing run is NOT reported PASS" 0
has "$OUT" 'Failure! 100 passed, 24 failed' \
  && check "the unterminated final line is still surfaced to the operator" 0 \
  || check "the unterminated final line is still surfaced to the operator" 1
has "$OUT" "$P_R67_OPENCP_RC" \
  && check "the status sentinel never leaks into the operator's output" 1 \
  || check "the status sentinel never leaks into the operator's output" 0

# =============================================================================
# CASE 26 — test_integration.sh invoked from an UNRELATED cwd. scripts/test.sh
# has CASES 11 and 20 for this; this script had neither, so its whole
# project-dir resolution block was dead in tests and review measured deleting
# the `cd` SURVIVING. The consequence is a false green on the integration
# layer: from a subdirectory it globs nothing and exits 0 reporting "SKIPPED —
# no Go tests found" on a tree that has them.
# =============================================================================
P26="$WORK/p26"; scratch "$P26"; mkdir -p "$P26/tests/terratest"
printf 'module example.test\n\ngo 1.21\n' > "$P26/tests/terratest/go.mod"
printf 'package main\n' > "$P26/tests/terratest/main_test.go"
GOD26="$WORK/bin26"; mkdir -p "$GOD26"; link_utils "$GOD26"
GO_CALLS26="$WORK/go.calls26"; : > "$GO_CALLS26"
{ printf '#!/bin/bash\n'; printf 'printf "%%s | go %%s\\n" "$PWD" "$*" >> %s\n' "$GO_CALLS26"; printf 'exit 0\n'; } > "$GOD26/go"
chmod +x "$GOD26/go"
OUT="$(cd "$WORK" && env -i PATH="$GOD26" HOME="$WORK" RUN_INTEGRATION=1 /bin/bash "$P26/scripts/test_integration.sh" 2>&1)"; RC=$?
check "test:integration invoked from an unrelated cwd succeeds" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
has_i "$OUT" 'skip' \
  && check "invoked from elsewhere it does NOT falsely report a skip" 1 \
  || check "invoked from elsewhere it does NOT falsely report a skip" 0
file_has "$GO_CALLS26" 'tests/terratest | go test' \
  && check "invoked from elsewhere it still finds and runs the Go tests" 0 \
  || check "invoked from elsewhere it still finds and runs the Go tests" 1

# =============================================================================
# CASE 27 — test_integration.sh invoked as `bash test_integration.sh` from
# inside scripts/, the only path that reaches its separator-less `$0` fallback
# (CASE 26 passes an absolute path). Mirrors CASE 20 for the other script.
# =============================================================================
P27="$WORK/p27"; scratch "$P27"; mkdir -p "$P27/tests/terratest"
printf 'module example.test\n\ngo 1.21\n' > "$P27/tests/terratest/go.mod"
printf 'package main\n' > "$P27/tests/terratest/main_test.go"
GOD27="$WORK/bin27"; mkdir -p "$GOD27"; link_utils "$GOD27"
GO_CALLS27="$WORK/go.calls27"; : > "$GO_CALLS27"
{ printf '#!/bin/bash\n'; printf 'printf "%%s | go %%s\\n" "$PWD" "$*" >> %s\n' "$GO_CALLS27"; printf 'exit 0\n'; } > "$GOD27/go"
chmod +x "$GOD27/go"
OUT="$(cd "$P27/scripts" && env -i PATH="$GOD27" HOME="$WORK" RUN_INTEGRATION=1 /bin/bash test_integration.sh 2>&1)"; RC=$?
check "test:integration as 'bash test_integration.sh' from scripts/ succeeds" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
file_has "$GO_CALLS27" 'tests/terratest | go test' \
  && check "its separator-less \$0 fallback resolves the project dir" 0 \
  || check "its separator-less \$0 fallback resolves the project dir" 1

# =============================================================================
# CASE 28 — INTEGRATION_TIMEOUT actually overrides go's -timeout. Taskfile.yml
# documents this knob; review measured the claim untested, and an untested
# claim in a task description is held to the same standard as one in a comment.
# =============================================================================
P28="$WORK/p28"; scratch "$P28"; mkdir -p "$P28/tests/terratest"
printf 'module example.test\n\ngo 1.21\n' > "$P28/tests/terratest/go.mod"
printf 'package main\n' > "$P28/tests/terratest/main_test.go"
GOD28="$WORK/bin28"; mkdir -p "$GOD28"; link_utils "$GOD28"
GO_CALLS28="$WORK/go.calls28"; : > "$GO_CALLS28"
{ printf '#!/bin/bash\n'; printf 'printf "%%s | go %%s\\n" "$PWD" "$*" >> %s\n' "$GO_CALLS28"; printf 'exit 0\n'; } > "$GOD28/go"
chmod +x "$GOD28/go"
OUT="$(cd "$P28" && env -i PATH="$GOD28" HOME="$WORK" RUN_INTEGRATION=1 INTEGRATION_TIMEOUT=7m /bin/bash scripts/test_integration.sh 2>&1)"; RC=$?
check "INTEGRATION_TIMEOUT run succeeds" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
file_has "$GO_CALLS28" '-timeout 7m' \
  && check "INTEGRATION_TIMEOUT overrides go test's -timeout" 0 \
  || check "INTEGRATION_TIMEOUT overrides go test's -timeout" 1

# =============================================================================
# CASE 29 — an UNINITIALISED tree. `terraform test` needs providers: with no
# .terraform/ it fails with its own "Module not installed … Run terraform init"
# (verified). scripts/validate.sh fails EARLY on this and points at
# `task install`/`task init` rather than relaying that; this runner did not, so
# the same operator-facing gap existed one gate over — which is exactly what
# M-04's row makes a point of avoiding.
# =============================================================================
P29="$WORK/p29"; scratch "$P29"; add_suite "$P29" alpha 0
rm -rf "$P29/.terraform"
stub_iac "$WORK/bin29" terraform 0
OUT="$(cd "$P29" && env -i PATH="$WORK/bin29" HOME="$WORK" /bin/bash scripts/test.sh 2>&1)"; RC=$?
check "an uninitialised tree FAILS early rather than relaying terraform's error" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" 'task install' \
  && check "the uninitialised failure points at task install" 0 \
  || check "the uninitialised failure points at task install" 1
has "$OUT" 'alpha ran' \
  && check "the uninitialised refusal happens BEFORE any suite runs" 1 \
  || check "the uninitialised refusal happens BEFORE any suite runs" 0

# =============================================================================
# CASE 30 — THE SENTINEL IS ABSENT: the native command's subshell dies before
# the status line is emitted.
#
# This is the case that was missing, and its absence invalidated my own
# adjudication of the round-1 [high] fix. I had argued that three of that fix's
# four parts (the `__undetermined__` initializer, the unterminated-final-line
# guard, and the non-numeric status branch) were covered "in composition" with a
# mutation that deletes the sentinel emission. That reasoning is UNSOUND, for
# exactly the reason CLAUDE.md records against the old swap-based mutation sweep:
# the sentinel-deleting mutation is ALREADY caught on its own, so a composite
# containing it is expected to fail whatever the second mutation does, and can
# credit neither. Review said so and was right.
#
# My premise was also simply false. I claimed the sentinel is ALWAYS emitted.
# It is not: it is printed by the process-substitution subshell AFTER the
# command returns, so if that subshell dies, it never runs — and on this VM,
# whose OOM killer has already killed a session three times, that is a scenario
# with history, not a thought experiment. The stub below reproduces it by
# killing its own parent, which IS that subshell (no `timeout` in this stub
# dir, so the stub is the subshell's direct child).
#
# So the correct R-30 verdict on those three parts was answer (1), a real
# coverage gap. This case closes it, and each part now fails INDIVIDUALLY.
#
# It doubles as the only case exercising the no-`timeout` fallback: every other
# stub dir gets `timeout` from link_utils, which left the WARNING and both
# unbounded branches dead in tests.
#
# WHY `kill -9 "$PPID"` IS SAFE HERE, stated as an INVARIANT because it is a
# property of bash rather than of this file: the process-substitution body is a
# COMPOUND command (an `if`, then a `printf`), so bash forks a subshell to run
# it and the stub is that subshell's child — `$PPID` is the subshell, and `kill`
# without a leading `-` signals ONE pid, never a process group. Blast radius is
# that one subshell; the suite and the session cannot be reached. Verified by
# review, which also measured the edge: if the body were ever reduced to a
# SINGLE SIMPLE command, bash would exec the child in the subshell instead and
# `$PPID` would become scripts/test.sh itself. Still one process and a loud
# failure, never the session — but if you collapse the `TIMEOUT_BIN`
# conditional AND drop the sentinel `printf`, revisit this case first.
#
# AND WHY A KILL-FREE VERSION IS NOT POSSIBLE, measured rather than assumed
# (review proposed one; I tried it and it does not reach the branch): no stub
# OUTPUT can make the status non-numeric, because the real sentinel is always
# printed LAST and the parse takes the text after the LAST occurrence. Probed
# all three shapes — a terminated `__OPENCP_RC__notanumber` line ends numeric
# and reports PASS; the unterminated forms report FAIL via the passing-count
# guard, not UNKNOWN. Killing the subshell is the only route, so it stays.
#
# That probe also established a real property of the sentinel worth knowing:
# a native output line CONTAINING the token has everything after the token
# consumed as the status, so that text never reaches the operator. It fails
# SAFE (the summary line is lost with it, so the passing-count guard fails the
# run) and the token is one terraform will never emit, so it is documented
# rather than engineered around.
# =============================================================================
P30="$WORK/p30"; scratch "$P30"; add_suite "$P30" alpha 0
D30="$WORK/bin30"; link_utils_no_timeout "$D30"
{ printf '#!/bin/bash\n'
  printf 'case "$1" in\n'
  # Unterminated on purpose: it must still reach the operator, and it is what
  # makes the `|| [ -n "$_line" ]` guard falsifiable.
  printf '  test) printf "Failure! 100 passed, 24 failed."; kill -9 "$PPID" ;;\n'
  printf '  *) exit 0 ;;\n'
  printf 'esac\n'; } > "$D30/terraform"
chmod +x "$D30/terraform"
OUT="$(cd "$P30" && env -i PATH="$D30" HOME="$WORK" /bin/bash scripts/test.sh 2>&1)"; RC=$?
check "a native run whose status is UNRECOVERABLE fails the gate" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
# AND THAT rc IS ATTRIBUTABLE TO THE UNKNOWN STATUS. The assertion above is
# `rc -ne 0`, which any OTHER red layer satisfies just as well. For one round
# it was satisfied by the wrong one: link_utils_no_timeout had drifted from
# link_utils and this fixture ran with no `opa`, so the T8 layer was
# permanently red and the UNKNOWN handling could have been deleted outright
# without the assertion noticing. Pinning the other layer GREEN is what makes
# the rc mean what this case says it means — and it is what fails if the two
# stub-PATH builders ever diverge again.
has "$OUT" 'opa test OK' \
  && check "and the Rego layer is GREEN, so that rc is attributable" 0 \
  || check "and the Rego layer is GREEN, so that rc is attributable" 1
has_line "$OUT" '^  tests/\*\.tftest\.hcl \(native\) +UNKNOWN$' \
  && check "the native row reports UNKNOWN, not PASS" 0 \
  || check "the native row reports UNKNOWN, not PASS" 1
has_i "$OUT" 'could not determine' \
  && check "the failure says the exit status could not be determined" 0 \
  || check "the failure says the exit status could not be determined" 1
has "$OUT" 'Failure! 100 passed, 24 failed' \
  && check "the unterminated final line is surfaced even with no status line" 0 \
  || check "the unterminated final line is surfaced even with no status line" 1
has_line "$OUT" '^  3 suite\(s\), 2 passed, 1 failed$' \
  && check "an UNKNOWN native run counts as FAILED in the totals" 0 \
  || check "an UNKNOWN native run counts as FAILED in the totals" 1
# The no-timeout fallback, reachable only here.
has "$OUT" 'suites run UNBOUNDED' \
  && check "a missing 'timeout' is WARNED about rather than silently unbounded" 0 \
  || check "a missing 'timeout' is WARNED about rather than silently unbounded" 1
has "$OUT" 'alpha ran' \
  && check "shell suites still run via the no-timeout branch" 0 \
  || check "shell suites still run via the no-timeout branch" 1

# =============================================================================
# CASE 31 — the `test:integration` TASK. CASE 14 covers the `test` task, but
# every integration case so far invoked scripts/test_integration.sh DIRECTLY, so
# a path typo in Taskfile.yml's cmds would have passed all of them. That is
# verbatim the gap review raised against M-01 and M-02 — fixed there for one
# task and reintroduced here for the second task this item adds.
#
# Safe by construction: the first invocation has no opt-in, so the script
# refuses before touching anything; the second runs in a scratch tree with no
# Go tests, so it takes the skip path. Neither reaches `go`, let alone Azure.
# =============================================================================
if command -v task >/dev/null 2>&1; then
  P31="$WORK/p31"; scratch "$P31"
  # CASE 31 and CASE 14 are the ONLY cases that inherit the operator's
  # environment — they need the real PATH to find `task`, so `env -i` is not
  # available. Every variable either script reads is therefore unset by name.
  # Both directions fail SAFE (an ambient RUN_INTEGRATION=1 would send the first
  # invocation down the skip path, i.e. a false FAILURE, never a false pass) —
  # but a suite whose result depends on the invoking shell is a suite that will
  # eventually confuse someone.
  TOUT="$(cd "$P31" && env -u OPENCP_TEST_RUNNING -u RUN_INTEGRATION -u INTEGRATION_TIMEOUT task test:integration 2>&1)"; TRC=$?
  check "task test:integration REFUSES without the opt-in" "$([ "$TRC" -ne 0 ] && echo 0 || echo 1)"
  has "$TOUT" 'RUN_INTEGRATION is not set to 1' \
    && check "the task reaches the gate's own refusal (not a task-wiring error)" 0 \
    || check "the task reaches the gate's own refusal (not a task-wiring error)" 1
  TOUT2="$(cd "$P31" && env -u OPENCP_TEST_RUNNING -u INTEGRATION_TIMEOUT RUN_INTEGRATION=1 task test:integration 2>&1)"; TRC2=$?
  check "task test:integration with the opt-in and no Go tests exits 0" "$([ "$TRC2" -eq 0 ] && echo 0 || echo 1)"
  has_i "$TOUT2" 'SKIPPED' \
    && check "the task surfaces the loud skip" 0 || check "the task surfaces the loud skip" 1
else
  echo "SKIP: task not on PATH"; skipped=$((skipped + 1))
fi

echo
echo "---------------------------------------------"
echo "$pass passed, $fail failed, $skipped skipped"
if [ "$skipped" -ne 0 ]; then
  echo "SUITE FAILS: $skipped case(s) skipped — a skip is not a pass."
fi
[ "$fail" -eq 0 ] && [ "$skipped" -eq 0 ]
