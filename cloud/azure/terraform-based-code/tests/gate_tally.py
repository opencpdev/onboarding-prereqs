#!/usr/bin/env python3
"""Classify this item's gate logs by EXIT CODE, not by a grep for `^FAIL`.

ROUND-30 FINDING 1 IS WHY THIS EXISTS, AND THE HISTORY IS THE ARGUMENT.
`tracker-status.md`'s gate tally went stale four rounds running (round-27 F1,
round-28 F4, round-29 F1, round-30 F1). Round 29 tried to fix it by SCOPING the
number ("as of the gate this cell names") -- but the number was produced by
`grep -c '^FAIL' ~/.claude-bg/o07_gates*.log`, and that derivation is unsound
in BOTH directions:

  * BLIND to a red gate that emits no marker. `o07_gates4` failed
    `tests/test_install.sh`, recorded `RC_test=201` and `test: FAILED - 1
    suite(s) did not pass`, and printed no `^FAIL` line at all. It was counted
    GREEN for four rounds, through four reviews that each re-derived the tally
    with the prescribed command and got the same wrong answer.
  * OVER-counts a STOPPED run. `o07_gates7` was killed; its partial log holds 6
    `^FAIL` lines. A killed gate is not a red gate -- it is CANNOT-TELL, the
    third state `bg.sh` exists to keep distinct.

So the scope clause relocated the staleness rather than closing it: a correct
rule applied to a broken instrument. The lesson this repo keeps re-learning is
that a derivation is only as good as its PREDICATE, and prose cannot hold one.
Hence a script, whose answer can be re-run.

CLASSIFICATION, in order -- the order matters and encodes `bg.sh`'s three-state
contract:
  1. no `=== bg.sh EXIT=` sentinel        -> RUNNING (or CANNOT-TELL; a missing
                                             sentinel never means success)
  2. sentinel EXIT != 0                   -> STOPPED
  3. any RC_lint/RC_validate/RC_test != 0 -> RED
  4. otherwise                            -> GREEN
`RC_policy` is deliberately NOT a red criterion: 201 there is the pre-existing
MV-4 residue (no saved `tfplan` in this environment), documented in every gate
block this item has written, and treating it as red would mark every gate red.

Usage:
    python3 tests/gate_tally.py '~/.claude-bg/o08_gates*.log'
    python3 tests/gate_tally.py '<glob>' --verbose    # one line per log
    python3 tests/gate_tally.py --selftest            # synthetic, no real logs
THE GLOB IS REQUIRED. It used to default to this item's logs while main()
accepted and then IGNORED a positional one -- see O07_GLOB below.
Exit status is 0 whenever the scan itself succeeded; this REPORTS, it does not
judge. A tally is evidence, and a tool that refused to print an inconvenient
one would be the same defect in a new place.
"""
import glob
import os
import re
import sys
import tempfile

# THE GLOB IS AN ARGUMENT, NOT A CONSTANT -- and this line used to be the
# constant `~/.claude-bg/o07_gates*.log` while `main()` ACCEPTED a positional
# glob and SILENTLY DISCARDED IT. Measured at O-08, the first time anyone
# passed one: `gate_tally.py '~/.claude-bg/*gates*.log'` matched 84 files on
# disk and reported `SUM=36`, confidently answering a question about O-07 to a
# caller asking about every item. A tool whose entire purpose is to retire a
# derivation that was "a correct rule applied to a broken instrument" had
# become one. The default is now REFUSED rather than guessed, so every tally
# written into a record cites the predicate that produced it; the value below
# survives only as the documented recipe for re-deriving O-07's recorded
# `GREEN=31 RED=3 STOPPED=2 SUM=36`, which was taken from a no-argument run.
O07_GLOB = "~/.claude-bg/o07_gates*.log"
SENTINEL = re.compile(r"=== bg\.sh EXIT=(\d+)")
# `RC_policy` is excluded ON PURPOSE -- see the module docstring.
RC = re.compile(r"^RC_(lint|validate|test)=(\d+)\s*$", re.M)

RUNNING, STOPPED, RED, GREEN = "RUNNING", "STOPPED", "RED", "GREEN"


def classify(text):
    """-> (state, reason). Pure, so --selftest needs no files on disk."""
    hits = SENTINEL.findall(text)
    if not hits:
        return RUNNING, "no bg.sh sentinel: still running, or CANNOT-TELL"
    rc = int(hits[-1])
    if rc != 0:
        return STOPPED, "sentinel EXIT=%d" % rc
    bad = ["RC_%s=%s" % (k, v) for k, v in RC.findall(text) if v != "0"]
    if bad:
        return RED, "sentinel EXIT=0 but " + ", ".join(bad)
    return GREEN, "sentinel EXIT=0, every RC_* zero"


def scan(paths):
    out = []
    for p in sorted(paths):
        try:
            with open(p, encoding="utf-8", errors="replace") as fh:
                state, why = classify(fh.read())
        except OSError as exc:
            state, why = RUNNING, "unreadable: %s" % exc
        out.append((os.path.basename(p), state, why))
    return out


def selftest():
    """Synthetic logs only. The two real-world shapes that broke the old grep
    are the first two cases, written from the bytes those logs actually hold."""
    cases = [
        # gates4's shape: green sentinel, failing suite, NO `^FAIL` marker.
        ("RC_lint=0\nRC_validate=0\nRC_test=201\nRC_policy=201\n"
         "test: FAILED - 1 suite(s) did not pass.\n"
         "=== bg.sh EXIT=0 at X elapsed=1s ===\n", RED),
        # gates7's shape: killed, partial output carrying `^FAIL` lines.
        ("FAIL: a\nFAIL: b\nFAIL: c\n=== bg.sh EXIT=143 at X elapsed=1s ===\n", STOPPED),
        # An ordinary green gate: RC_policy=201 must NOT make it red.
        ("RC_lint=0\nRC_validate=0\nRC_test=0\nRC_policy=201\n"
         "=== bg.sh EXIT=0 at X elapsed=1s ===\n", GREEN),
        # A gate still running: no sentinel is never success.
        ("RC_lint=0\n  PASS some assertion\n", RUNNING),
        # A red gate that DOES emit the marker (gates2/gates19's shape).
        ("FAIL: something\nRC_lint=0\nRC_validate=0\nRC_test=201\n"
         "=== bg.sh EXIT=0 at X elapsed=1s ===\n", RED),
        # Truncated mid-sentinel: unparsable is RUNNING/CANNOT-TELL, not green.
        ("RC_lint=0\nRC_test=0\n=== bg.sh EXI", RUNNING),
    ]
    bad = 0
    for i, (text, want) in enumerate(cases, 1):
        got, why = classify(text)
        ok = got == want
        bad += not ok
        print("  %s case %d: want %-7s got %-7s (%s)"
              % ("ok  " if ok else "FAIL", i, want, got, why))
    # The scan path itself, over a real directory, so a refactor that breaks
    # file handling cannot pass on `classify` alone.
    with tempfile.TemporaryDirectory() as d:
        open(os.path.join(d, "o07_gatesX.log"), "w").write(
            "RC_test=0\n=== bg.sh EXIT=0 at X elapsed=1s ===\n")
        rows = scan(glob.glob(os.path.join(d, "*.log")))
        ok = rows == [("o07_gatesX.log", GREEN, "sentinel EXIT=0, every RC_* zero")]
        bad += not ok
        print("  %s scan() reads a directory and classifies it" % ("ok  " if ok else "FAIL"))

    # ---- main()'s ARGUMENT HANDLING, which nothing above reaches -------------
    # The O-08 reviewer proved this gap by mutating it: put the hardcoded glob
    # back into main() -- re-introducing the very "argv silently ignored" bug
    # this file was just fixed for -- and `--selftest` still printed PASS while
    # a caller asking about O-08 was handed O-07's SUM=36. A selftest that
    # exercises only the pure functions certifies the half that was never
    # broken. These cases drive main() itself, with argv patched and stdout
    # swallowed, so the CONTRACT is pinned: no glob and two globs both refuse,
    # an unknown flag refuses, and a glob that IS given is the one that gets
    # globbed.
    import contextlib
    import io as _io

    def run_main(argv):
        saved = sys.argv
        sys.argv = ["gate_tally.py"] + argv
        buf = _io.StringIO()
        try:
            with contextlib.redirect_stdout(buf):
                rc = main()
        finally:
            sys.argv = saved
        return rc, buf.getvalue()

    with tempfile.TemporaryDirectory() as d:
        green = os.path.join(d, "aa_gates1.log")
        open(green, "w").write("RC_test=0\n=== bg.sh EXIT=0 at X elapsed=1s ===\n")
        other = os.path.join(d, "bb_gates1.log")
        open(other, "w").write("RC_test=201\n=== bg.sh EXIT=0 at X elapsed=1s ===\n")
        argv_cases = [
            ("no glob is refused, never defaulted",
             [], lambda rc, out: rc == 2 and "exactly one glob" in out),
            ("two globs are refused",
             [green, other], lambda rc, out: rc == 2),
            ("an unknown flag is refused, not ignored",
             [green, "--bogus"], lambda rc, out: rc == 2 and "--bogus" in out),
            ("--verbose is still accepted",
             [os.path.join(d, "aa_*.log"), "--verbose"],
             lambda rc, out: rc == 0 and "aa_gates1.log" in out),
            # THE REGRESSION CASE. The glob that was PASSED must be the glob
            # that was USED: a run naming only aa_* must not classify bb_*.
            ("the glob given is the glob used",
             [os.path.join(d, "aa_*.log")],
             lambda rc, out: rc == 0 and "SUM=1" in out and "GREEN=1" in out
                             and "bb_gates1.log" not in out),
            ("and the predicate is printed back",
             [os.path.join(d, "aa_*.log")],
             lambda rc, out: "GLOB=" in out and "aa_" in out.split("GLOB=")[1]),
            ("an empty glob fails loudly rather than printing zeros",
             [os.path.join(d, "no_such_*.log")],
             lambda rc, out: rc == 1 and "nothing was classified" in out),
        ]
        for desc, argv, want in argv_cases:
            rc, out = run_main(argv)
            ok = bool(want(rc, out))
            bad += not ok
            print("  %s main(): %s (rc=%s)" % ("ok  " if ok else "FAIL", desc, rc))

    print("gate_tally --selftest: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
    return 1 if bad else 0


FLAGS = ("--selftest", "--verbose")


def main():
    if "--selftest" in sys.argv:
        return selftest()
    # AN UNRECOGNISED FLAG IS REFUSED, not ignored. Ignoring argv is the exact
    # defect this function carried: a caller got an answer to a question they
    # had not asked, with no sign anything had been dropped.
    unknown = [a for a in sys.argv[1:] if a.startswith("--") and a not in FLAGS]
    if unknown:
        print("gate_tally: unknown option(s) %s" % ", ".join(unknown))
        return 2
    positional = [a for a in sys.argv[1:] if not a.startswith("--")]
    if len(positional) != 1:
        print("gate_tally: exactly one glob is required, and there is no "
              "default -- a tally that does not name its own predicate is how "
              "this tool's figures went stale four rounds running.")
        print("  e.g. python3 tests/gate_tally.py '~/.claude-bg/o08_gates*.log'")
        print("  O-07's recorded figures came from: %s" % O07_GLOB)
        return 2
    pattern = os.path.expanduser(positional[0])
    paths = glob.glob(pattern)
    if not paths:
        # Fail LOUDLY rather than printing a confident set of zeros: an empty
        # glob and "no gate has ever failed" look identical in a count.
        print("gate_tally: no logs matched %s -- nothing was classified, so "
              "any count printed here would be vacuous." % pattern)
        return 1
    rows = scan(paths)
    counts = {GREEN: 0, RED: 0, STOPPED: 0, RUNNING: 0}
    for _, state, _why in rows:
        counts[state] += 1
    verbose = "--verbose" in sys.argv
    for name, state, why in rows:
        if verbose or state != GREEN:
            print("  %-20s %-8s %s" % (name, state, why))
    print("GREEN=%d RED=%d STOPPED=%d RUNNING=%d SUM=%d"
          % (counts[GREEN], counts[RED], counts[STOPPED], counts[RUNNING], len(rows)))
    print("GLOB=%s" % pattern)
    return 0


if __name__ == "__main__":
    sys.exit(main())
