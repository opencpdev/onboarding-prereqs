#!/usr/bin/env python3
"""
tests/mutation_battery.py — mutation battery for the M-05 test runner.

COMMITTED, and mirror-based, for a reason recorded in R-34: this tool lived
only in a session scratchpad on /tmp and was DESTROYED by a reboot. Recovering
it cost a 17-mutation reconstruction from a copy that happened to survive
inside a reviewer's mirror, and produced three duplicate ids along the way
(a single-vs-double-quote grep missed the entries it was checking for). It now
lives in tests/ beside check_refs.py, new_surface.py and msg_sweep.py, for the
same reason those do, and its tuple openers are uniformly double-quoted so a
naive grep over them cannot miss one.

Usage:  python3 tests/mutation_battery.py            # all mutations
        python3 tests/mutation_battery.py M01 R28    # selected ids

BLAST-RADIUS RULE (earned the hard way, see tests/test_m05_tasks.sh's header):
classify every mutation BEFORE running it, and never disable a guard against
unbounded growth while a test exercises that growth.

Classification of the two growth guards in scripts/test.sh:

  * THE RECURSION GUARD (M01 removes the refusal, M02 removes the export).
    Classified INERT here, and the reason is structural, not a hope: this
    battery drives `bash tests/test_m05_tasks.sh` DIRECTLY, never `task test`,
    so the runner is at depth 1; and no scratch suite in that file invokes the
    runner at all (CASE 8 in tests/test_m05_tasks.sh proves the export
    by PRINTING the inherited variable).
    With nothing re-entering the runner, deleting the guard cannot recurse.
    The earlier attempt at M-05 violated exactly this: its scratch suite
    re-invoked the runner, so removing the guard produced a fork bomb that OOM
    killed the session and the sshfs mount three times.

  * THE `timeout` WRAPPER (M09 removes it for shell suites) while
    CASE 9 in tests/test_m05_tasks.sh runs a `sleep 300` suite. Growth here
    is BOUNDED BY CONSTRUCTION at 300 seconds
    and one process — `sleep` does not fork. Cost: one slow run. Permitted.

Every other mutation touches reporting, exit codes, or scope selection: no
process creation, no recursion, no retry, no disk growth.
"""
import atexit
import hashlib
import io
import os
import shutil
import subprocess
import sys
import tempfile

T = "scripts/test.sh"
I = "scripts/test_integration.sh"
# Y (the Taskfile) exists so the `test:` / `test:integration` TASK WIRING is
# falsifiable rather than merely "proven by construction" (R27).
Y = "Taskfile.yml"
MIRRORED = [T, I, Y, "tests/test_m05_tasks.sh"]

PROJECT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# THE MIRROR IS BUILT HERE, and the project tree is never written to. An
# in-place ancestor of this script was interrupted mid-mutation and left a LIVE
# MUTANT in scripts/test.sh in the working tree (`echo "test: summary"` reduced
# to `:`); a reviewer caught it before it could be committed. Restoring
# correctly is not the fix — being unable to damage the tree is. The root is
# derived, never a hardcoded session path.
ROOT = tempfile.mkdtemp(prefix="mutation_battery.")
SP = ROOT
# "never writes to the project tree" is TMPDIR-dependent, so it is ASSERTED
# rather than assumed: `mkdtemp` honours TMPDIR, and a TMPDIR pointing inside
# the project would put the mutating mirror inside the tree this guard exists
# to protect.
assert not os.path.abspath(ROOT).startswith(os.path.abspath(PROJECT) + os.sep), (
    "refusing to mirror INSIDE the project tree (TMPDIR=%s)" % os.environ.get("TMPDIR"))
for _rel in MIRRORED:
    _dst = os.path.join(ROOT, _rel)
    os.makedirs(os.path.dirname(_dst), exist_ok=True)
    shutil.copy2(os.path.join(PROJECT, _rel), _dst)
for _rel in (T, I, Y):
    shutil.copy2(os.path.join(PROJECT, _rel),
                 os.path.join(ROOT, os.path.basename(_rel) + ".pristine"))

PRISTINE = {T: os.path.join(SP, "test.sh.pristine"),
            I: os.path.join(SP, "test_integration.sh.pristine"),
            Y: os.path.join(SP, "Taskfile.yml.pristine")}

_GUARD = {r: hashlib.sha256(io.open(os.path.join(PROJECT, r), "rb").read()).hexdigest()
          for r in MIRRORED}


def _verify_project_untouched():
    shutil.rmtree(ROOT, ignore_errors=True)
    bad = [r for r in MIRRORED
           if hashlib.sha256(io.open(os.path.join(PROJECT, r), "rb").read()).hexdigest()
           != _GUARD[r]]
    if bad:
        print("PROJECT TREE MODIFIED: %s" % ", ".join(bad), file=sys.stderr)
    else:
        print("\nproject tree verified unchanged: %s"
              % ", ".join(sorted(os.path.basename(r) for r in MIRRORED)))


# Registered LAST in source order but the guard is defensive about it: an
# exception during the mirror build above would leave the mirror behind, and
# SIGTERM/SIGHUP bypass `atexit` entirely — the session-exit class that
# destroyed this tool's ancestor. Nothing in the project is ever written, so
# the worst case is a leaked temp dir under TMPDIR, not damage.
atexit.register(_verify_project_untouched)
for _sig in ("SIGTERM", "SIGHUP", "SIGINT"):
    try:
        import signal as _signal
        _signal.signal(getattr(_signal, _sig),
                       lambda _s, _f: sys.exit(128 + _s))
    except Exception:
        pass

# (id, file, blast, old, new, expected-detector substring)
M = [
 ("M01", T, "inert (nothing re-enters the runner)",
  'if [ -n "${OPENCP_TEST_RUNNING:-}" ]; then', 'if false; then',
  "re-entry with the guard already set refuses"),
 ("M02", T, "inert (nothing re-enters the runner)",
  'export OPENCP_TEST_RUNNING=1', 'OPENCP_TEST_RUNNING=1',
  "EXPORTS the guard"),
 ("M03", T, "reporting only",
  'if [ "$NATIVE_COUNT" -eq 0 ]; then', 'if false; then',
  "ZERO native test files FAILS"),
 ("M04", T, "reporting only",
  '  elif [ "$NATIVE_PASSED" -eq 0 ]; then', '  elif false; then',
  "no passing runs"),
 ("M05", T, "reporting only",
  '  NATIVE_PASSED=0\n  while IFS= read -r _line; do', '  NATIVE_PASSED=1\n  while IFS= read -r _line; do',
  "no passing runs"),
 ("M06", T, "reporting only",
  '  elif [ "$NATIVE_RC" -ne 0 ]; then', '  elif false; then',
  "failing native suite fails the aggregate"),
 ("M07", T, "reporting only (adds an exit, removes none)",
  '    echo "test: [shell] $suite FAILED (exit $rc)." >&2\n    row "$suite" "FAIL"',
  '    echo "test: [shell] $suite FAILED (exit $rc)." >&2\n    exit 1\n    row "$suite" "FAIL"',
  "still ran (no early exit)"),
 ("M08", T, "reporting only",
  '  elif [ "$rc" -ne 0 ]; then', '  elif false; then',
  "failing shell suite fails the aggregate"),
 ("M09", T, "BOUNDED 300s, 1 process (sleep does not fork)",
  'if command -v timeout >/dev/null 2>&1; then TIMEOUT_BIN="timeout"',
  'if false; then TIMEOUT_BIN="timeout"',
  "BOUNDED"),
 ("M10", T, "reporting only",
  '  if [ "$rc" -eq 124 ] && [ -n "$TIMEOUT_BIN" ]; then', '  if false; then',
  "TIMED OUT"),
 ("M11", T, "reporting only",
  'echo "test: summary"', 'echo "test: nothing to see here"',
  "summary header"),
 ("M12", T, "scope selection",
  'SCOPE="${TEST_SCOPE:-full}"', 'SCOPE="${TEST_SCOPE:-hermetic}"',
  "DEFAULT scope runs the network-dependent"),
 ("M13", T, "reporting only",
  '    row "$suite" "EXCLUDED"\n    excluded=$((excluded + 1))', '    excluded=$((excluded + 1))',
  "EXCLUDED, not omitted"),
 ("M14", T, "runs MORE suites in the scratch tree (all fakes)",
  '  if [ "$SCOPE" = "hermetic" ] && is_network_suite "$base"; then', '  if false; then',
  "EXCLUDES the network-dependent"),
 ("M15", T, "reporting only",
  '  echo "test: TEST_SCOPE=hermetic — this is NOT the full gate; network-dependent"',
  '  echo "test: TEST_SCOPE=hermetic — a reduced run"',
  "NOT the full gate"),
 ("M16", T, "reporting only",
  'if [ "$SCOPE" = "hermetic" ]; then\n  echo "test: TEST_SCOPE=hermetic — this is NOT the full gate; network-dependent"',
  'if true; then\n  echo "test: TEST_SCOPE=hermetic — this is NOT the full gate; network-dependent"',
  "does NOT claim to be partial"),
 ("M17", T, "dependency selection",
  'elif command -v tofu >/dev/null 2>&1; then IAC="tofu"', 'elif false; then IAC="tofu"',
  "tofu alone satisfies"),
 ("M18", T, "dependency selection",
  '  echo "test: FAILED — neither terraform nor tofu is on PATH." >&2',
  '  IAC="terraform"\n  echo "test: proceeding without a verified IaC binary" >&2',
  "neither terraform nor tofu"),
 ("M19", T, "path resolution",
  '[ "$_src_dir" = "${BASH_SOURCE[0]}" ] && _src_dir="."', ':',
  "separator-less"),
 ("M20", T, "path resolution",
  'cd "$PROJECT_DIR" || exit 2', ':',
  "invoked from an unrelated cwd"),
 ("M21", T, "reporting only",
  'if [ "$failed" -ne 0 ]; then\n  echo "test: FAILED', 'if false; then\n  echo "test: FAILED',
  "fails the aggregate"),
 ("M22", I, "gate removal (no apply: go is a stub)",
  'if [ "${RUN_INTEGRATION:-}" != "1" ]; then', 'if false; then',
  "without opt-in REFUSES"),
 ("M23", I, "gate weakening (no apply: go is a stub)",
  'if [ "${RUN_INTEGRATION:-}" != "1" ]; then', 'if [ -z "${RUN_INTEGRATION:-}" ]; then',
  "explicit opt-OUT is not an opt-in"),
 ("M26", I, "reporting only",
  'echo "test:integration: SKIPPED — no Go tests found under $TERRATEST_DIR/."',
  'echo "test:integration: nothing found under $TERRATEST_DIR/."',
  "reported as skipped"),
 ("M27", I, "dependency selection",
  'if ! command -v go >/dev/null 2>&1; then', 'if false; then',
  "no toolchain => fails"),
 ("M28", I, "reporting only",
  '  echo "  install the Go toolchain (https://go.dev/dl/) and re-run." >&2',
  '  echo "  install the Go toolchain and re-run." >&2',
  "install URL"),
 ("M29", I, "reporting only",
  'if [ "$rc" -ne 0 ]; then\n  echo "test:integration: FAILED', 'if false; then\n  echo "test:integration: FAILED',
  "fails test:integration"),
 ("M30", I, "reporting only",
  '(cd "$TERRATEST_DIR" && go test ./... -v -timeout "$GO_TIMEOUT")',
  'GO_OUT="$( (cd "$TERRATEST_DIR" && go test ./... -v -timeout "$GO_TIMEOUT") 2>&1 )"',
  "surfaced, not swallowed"),
 ("M31", I, "cwd of the stub",
  '(cd "$TERRATEST_DIR" && go test ./... -v -timeout "$GO_TIMEOUT")',
  '(go test ./... -v -timeout "$GO_TIMEOUT")',
  "working directory"),
 ("M32", I, "stub arg change",
  '&& go test ./... -v -timeout "$GO_TIMEOUT")', '&& go vet ./... -v -timeout "$GO_TIMEOUT")',
  "'go test' was actually invoked"),
]

# ---- round 2: the battery's own findings, re-run after the test fixes ------
# NOTE, corrected: M03/M10/M27 KEEP their wrong `expect` strings and still
# report CAUGHT-BY-OTHER. An earlier version of this comment said this block
# "fixes" them; it does not. It ADDS corrected duplicates (M03b/M10b/M27b) and
# leaves the originals in place as the standing evidence of the
# mis-attribution, which is more useful than erasing it.
M += [
 ("M03b", T, "reporting only -- COMPOSITE with M04, the rc's last line of defence",
  'if [ "$NATIVE_COUNT" -eq 0 ]; then', 'if false; then',
  "no native test files"),
 ("M05b", T, "reporting only",
  '  NATIVE_PASSED=0\n  while IFS= read -r _line; do', '  NATIVE_PASSED=1\n  while IFS= read -r _line; do',
  "NO parsable summary FAILS"),
 ("M10b", T, "reporting only",
  '  if [ "$rc" -eq 124 ] && [ -n "$TIMEOUT_BIN" ]; then', '  if false; then',
  "the timeout is reported"),
 ("M15b", T, "reporting only",
  '  echo "test: TEST_SCOPE=hermetic — this is NOT the full gate; network-dependent"',
  '  echo "test: TEST_SCOPE=hermetic — a reduced run"',
  "warns UP FRONT"),
 ("M15c", T, "reporting only -- the OTHER announcement site",
  '  echo "  TEST_SCOPE=hermetic: this is NOT the full gate (see EXCLUDED rows)."',
  '  echo "  TEST_SCOPE=hermetic: a reduced run."',
  "SUMMARY footer repeats"),
 ("M27b", I, "dependency selection",
  'if ! command -v go >/dev/null 2>&1; then', 'if false; then',
  "install URL"),
]

# ---- round 3: the review's EIGHT surviving mutations (R01-R08), plus eight
# ---- more (R09-R16) aimed at the fixes those findings forced. Blast radius:
# ---- all reporting/selection; none creates processes or recursion. R04 sets a
# ---- 1s go timeout against a STUB, so nothing real is cut short.
M += [
 ("R01", T, "reporting only", "    printf '%s\\n' \"$1\"\n    NATIVE_OUT+=", "    NATIVE_OUT+=",
  "native suite's OWN output is surfaced"),
 ("R02", I, "path resolution", 'cd "$PROJECT_DIR" || exit 2', ':',
  "invoked from an unrelated cwd"),
 ("R03", I, "argv", '&& go test ./... -v -timeout "$GO_TIMEOUT")', '&& go test ./... -v)',
  "-timeout 90m"),
 ("R04", I, "argv (stub: nothing real is cut short)", 'GO_TIMEOUT="${INTEGRATION_TIMEOUT:-90m}"', 'GO_TIMEOUT="1s"',
  "-timeout 90m"),
 ("R05", T, "scope selection", '  full | hermetic) : ;;', '  full | hermetic | *) : ;;',
  "unrecognised TEST_SCOPE REFUSES"),
 ("R06", T, "scope selection", 'NETWORK_SUITES="test_backend.sh test_install.sh"', 'NETWORK_SUITES="test_backend.sh"',
  "EXCLUDES test_install too"),
 ("R07", T, "reporting only", '  elif [ "$NATIVE_RC" -eq 124 ] && [ -n "$TIMEOUT_BIN" ]; then', '  elif false; then',
  "native row reports TIMED OUT"),
 ("R08", T, "reporting only", '    excluded=$((excluded + 1))', '    counted=$((counted - 1))',
  "hermetic totals account for the excluded"),
 # --- the fixes themselves ---
 ("R09", T, "reporting only -- reintroduces the measured FALSE GREEN",
  'NATIVE_RC="__undetermined__"', 'NATIVE_RC=0',
  "no trailing newline FAILS the gate"),
 ("R10", T, "reporting only", 'while IFS= read -r _line || [ -n "$_line" ]; do', 'while IFS= read -r _line; do',
  "no trailing newline FAILS the gate"),
 ("R11", T, "reporting only -- the ORIGINAL prefix-only match",
  '      *__OPENCP_RC__*)\n        _pre="${_line%%__OPENCP_RC__*}"',
  '      __OPENCP_RC__*)\n        _pre="${_line%%__OPENCP_RC__*}"',
  "no trailing newline FAILS the gate"),
 ("R12", T, "reporting only", "    '' | *[!0-9]*)", "    '__never__')",
  "no trailing newline FAILS the gate"),
 ("R13", T, "dependency guard", 'if [ ! -d ".terraform" ]; then', 'if false; then',
  "uninitialised tree FAILS early"),
 ("R14", T, "reporting only", '  echo "  $counted suite(s), $passed passed, $failed failed, $excluded excluded"',
  '  echo "  $counted suite(s), $passed passed, $failed failed"',
  "hermetic totals account for the excluded"),
 ("R15", I, "reporting only -- reintroduces the doubled glob",
  'GO_TESTS=("$TERRATEST_DIR"/**/*_test.go)', 'GO_TESTS=("$TERRATEST_DIR"/**/*_test.go "$TERRATEST_DIR"/*_test.go)',
  "count is derived correctly"),
 ("R16", I, "reporting only -- top-level only, misses nested",
  'GO_TESTS=("$TERRATEST_DIR"/**/*_test.go)', 'GO_TESTS=("$TERRATEST_DIR"/*_test.go)',
  "count is derived correctly"),
]

# R17 removes the sentinel emission itself, which is what makes R09/R10/R12
# reachable: with the sentinel always emitted AND always newline-terminated,
# those three branches cannot fire, so alone they read as survivors. Composed
# with R17 they are exactly the difference between a hard failure and a false
# green. Blast radius: reporting only.
M += [
 ("R17", T, "reporting only", "    printf '__OPENCP_RC__%s\\n' \"$?\"\n  )", "  )",
  "could not determine"),
]

# ---- round 4 -------------------------------------------------------------
# R18-R20: the review's own mutants of the UNKNOWN branch, which it measured
# SURVIVING (proving no case entered the branch). R21-R23: the `timeout`-less
# fallback, dead in tests because every other stub dir gets `timeout` from
# link_utils. Blast radius: reporting only, except R22/R23 which SKIP work
# rather than create any.
M += [
 ("R18", T, "reporting only", '      failed=$((failed + 1))\n      NATIVE_RC=""', '      failed=$((failed + 1))',
  "UNRECOVERABLE fails the gate"),
 ("R19", T, "reporting only", '      row "$NATIVE_LABEL" "UNKNOWN"', '      row "$NATIVE_LABEL" "PASS"',
  "reports UNKNOWN, not PASS"),
 ("R20", T, "reporting only -- itself a false green",
  '      row "$NATIVE_LABEL" "UNKNOWN"\n      failed=$((failed + 1))', '      row "$NATIVE_LABEL" "UNKNOWN"',
  "UNRECOVERABLE fails the gate"),
 ("R21", T, "reporting only",
  '  echo "test: WARNING — \'timeout\' is not on PATH, so suites run UNBOUNDED." >&2',
  '  : # no warning',
  "missing 'timeout' is WARNED about"),
 ("R22", T, "skips work, creates none", '      "$IAC" test 2>&1\n    fi', '      false\n    fi',
  "unterminated final line is surfaced even with no status line"),
 ("R23", T, "skips work, creates none", '    bash "$suite"\n  fi', '    false\n  fi',
  "shell suites still run via the no-timeout branch"),
]

# The COMPOSITE that round 1 showed was necessary: M03 alone stays rc-nonzero
# because the passing-count check catches it, so the pair must be run together
# to prove the rc assertion in CASE 4 in tests/test_m05_tasks.sh is not vacuous.
COMPOSITE = [
  # C2/C3/C4 REMOVED. They composed R09/R10/R12 with R17 (delete the sentinel
  # emission) and I read the resulting failures as evidence for the second
  # mutation. That is unsound: R17 is CAUGHT on its own, so a composite
  # containing it fails regardless of what the other mutation does and credits
  # neither — the same defect CLAUDE.md records against the old swap-based
  # sweep. CASE 30 in tests/test_m05_tasks.sh now reaches the sentinel-absent
  # path directly (the stub kills
  # the process-substitution subshell before it can print), so R09/R10/R12 are
  # tested INDIVIDUALLY and no composite is needed.
  ("C1", T, "reporting only",
   [('if [ "$NATIVE_COUNT" -eq 0 ]; then', 'if false; then'),
    ('  elif [ "$NATIVE_PASSED" -eq 0 ]; then', '  elif false; then')],
   "ZERO native test files FAILS")]


# ---- RECONSTRUCTED after the reboot wiped /tmp (see R-34) -------------
M += [
 ("M24", I, 'reporting only',
  '  echo "  actual *_test.go files and so has no owner."\n  exit 0',
  '  echo "  actual *_test.go files and so has no owner."\n  exit 1',
  'no Go tests yet does not fail'),
 ("M25", I, 'reporting only -- ONE of the T3 mentions',
  '  echo "  The suite this task runs is PRD §14 T3 (PRD.md:331), the Terratest"',
  '  echo "  The suite this task runs is the Terratest layer (PRD.md:331),"',
  'cites the layer as PRD §14 T3'),
 ("M25b", I, 'reporting only -- ALL the T3 mentions, adjudicating M25',
  '  echo "  The suite this task runs is PRD §14 T3 (PRD.md:331), the Terratest"\n  echo "  layer. NOTE: \'T3\' is a PRD LAYER LABEL, not a Tracker item — the"',
  '  echo "  The suite this task runs is the Terratest layer (PRD.md:331)."\n  echo "  NOTE: that label is a PRD one, not a Tracker item — the"',
  'cites the layer as PRD §14 T3'),
 ("R24", T, 'reporting only -- the shipped default bound',
  'SUITE_TIMEOUT="${TEST_SUITE_TIMEOUT:-900}"',
  'SUITE_TIMEOUT="${TEST_SUITE_TIMEOUT:-100000}"',
  'default 900s bound'),
 ("R25", T, 'reporting only -- column alignment',
  "printf -v _r '  %-42s %s'",
  "printf -v _r '  %s %s'",
  'COLUMN-ALIGNED'),
 ("R26", I, 'reporting only -- the citation round 3 corrected',
  '  echo "  The suite this task runs is PRD §14 T3 (PRD.md:331), the Terratest"',
  '  echo "  The suite this task runs is the Terratest integration layer,"',
  'cites the layer as PRD §14 T3'),
 ("R27", Y, 'task wiring -- a path typo nothing had falsified',
  '      - bash scripts/test_integration.sh',
  '      - bash scripts/test_integrationn.sh',
  'task test:integration REFUSES without the opt-in'),
 ("R28", T, 'reporting only -- made two NEGATIVE asserts vacuous',
  '    row "$NATIVE_LABEL" "PASS"',
  '    row "$NATIVE_LABEL" "OK"',
  'success label is PASS'),
 ("R29", T, 'reporting only',
  '  echo "test: FAILED — $failed suite(s) did not pass." >&2',
  '  :',
  'states HOW MANY suites failed'),
 ("R30", T, 'reporting only',
  '    echo "test: [native] OK — $NATIVE_PASSED passing run(s)"',
  '    :',
  'reports HOW MANY runs passed'),
 ("R31", T, 'reporting only -- the count alone',
  'echo "test: [native] OK — $NATIVE_PASSED passing run(s)"',
  'echo "test: [native] OK"',
  'reports HOW MANY runs passed'),
 ("R32", T, 'reporting only',
  '    echo "test: [shell] $suite FAILED (exit $rc)." >&2',
  '    :',
  'own exit code is reported'),
 ("R33", T, 'reporting only',
  '    echo "test: [native] FAILED — see the run output above." >&2',
  '    :',
  'points the operator at the run output'),
 ("R34", T, 'reporting only -- the recursion remedy',
  '  echo "  with the variable cleared (env -u OPENCP_TEST_RUNNING)." >&2',
  '  :',
  'legitimate-testing remedy'),
 ("R35", I, 'reporting only -- the opt-in how-to',
  '  echo "    RUN_INTEGRATION=1 task test:integration" >&2',
  '  :',
  'how to opt in deliberately'),
 ("R36", I, 'reporting only -- the orphaned-resources warning',
  '  echo "  Real resources may still exist if a test aborted before its deferred" >&2',
  '  :',
  'resources may be orphaned'),
 ("R37", T, 'reporting only -- hermetic warning line 2',
  '  echo "      suites are excluded and reported as EXCLUDED below."',
  '  echo "      ok."',
  'exclusions are LISTED below'),
]

def sha(p):
    return hashlib.sha256(io.open(p, "rb").read()).hexdigest()

def restore():
    for f, src in PRISTINE.items():
        data = io.open(src, "rb").read()
        io.open(os.path.join(ROOT, f), "wb").write(data)
        assert sha(os.path.join(ROOT, f)) == sha(src), "restore mismatch for " + f

def run_suite():
    r = subprocess.run(["bash", "tests/test_m05_tasks.sh"], cwd=ROOT,
                       capture_output=True, text=True, timeout=2400)
    fails = [l[6:] for l in r.stdout.splitlines() if l.startswith("FAIL: ")]
    return r.returncode, fails

restore()
rc0, f0 = run_suite()
if rc0 != 0:
    print("ABORT: baseline is not green:", f0); sys.exit(1)
print("baseline GREEN (rc=0, 0 failures)\n")

rows = []
only = sys.argv[1:] if len(sys.argv) > 1 else None
for mid, f, blast, old, new, expect in M:
    if only and mid not in only:
        continue
    path = os.path.join(ROOT, f)
    s = io.open(path, encoding="utf-8").read()
    n = s.count(old)
    if n != 1:
        rows.append((mid, f, "ANCHOR-BAD(%d)" % n, blast, ""))
        print("%s  ANCHOR NOT UNIQUE (%d) -- %s" % (mid, n, old[:60])); restore(); continue
    io.open(path, "w", encoding="utf-8").write(s.replace(old, new))
    # prove the mutation actually landed on disk (a `sed -i` on this mount has
    # silently no-op'd before, and an unchanged file scores as a false CAUGHT)
    landed = new in io.open(path, encoding="utf-8").read()
    rc, fails = run_suite()
    restore()
    if not landed:
        verdict = "NOT-APPLIED"
    elif rc != 0:
        hit = any(expect in x for x in fails)
        verdict = "CAUGHT" if hit else "CAUGHT-BY-OTHER"
    else:
        verdict = "SURVIVED"
    rows.append((mid, f, verdict, blast, "; ".join(fails)[:150]))
    print("%s  %-16s %-30s %s" % (mid, verdict, blast[:30], ("; ".join(fails)[:110] or "-")))

# ---- composites ------------------------------------------------------------
for cid, f, blast, pairs, expect in COMPOSITE:
    if only and cid not in only:
        continue
    path = os.path.join(ROOT, f)
    s2 = io.open(path, encoding="utf-8").read()
    ok = True
    for o, n in pairs:
        if s2.count(o) != 1:
            ok = False; break
        s2 = s2.replace(o, n)
    if not ok:
        rows.append((cid, f, "ANCHOR-BAD", blast, "")); restore(); continue
    io.open(path, "w", encoding="utf-8").write(s2)
    landed = all(n in io.open(path, encoding="utf-8").read() for _, n in pairs)
    rc, fails = run_suite()
    restore()
    verdict = ("NOT-APPLIED" if not landed else
               ("SURVIVED" if rc == 0 else
                ("CAUGHT" if any(expect in x for x in fails) else "CAUGHT-BY-OTHER")))
    rows.append((cid, f, verdict, blast, "; ".join(fails)[:150]))
    print("%s  %-16s %-30s %s" % (cid, verdict, blast[:30], ("; ".join(fails)[:110] or "-")))

print("\n================ M-05 MUTATION BATTERY ================")
for mid, f, v, blast, fl in rows:
    print("%-5s %-28s %-16s %s" % (mid, f.replace("scripts/", ""), v, blast))
bad = [r for r in rows if r[2] not in ("CAUGHT",)]
print("\n%d mutations, %d CAUGHT by the expected assertion, %d otherwise" %
      (len(rows), len(rows) - len(bad), len(bad)))
for r in bad:
    print("  !! %s -> %s : %s" % (r[0], r[2], r[4]))
