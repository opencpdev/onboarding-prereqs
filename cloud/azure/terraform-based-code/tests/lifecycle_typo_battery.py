#!/usr/bin/env python3
"""Does `terraform_data.v_lifecycle_unknown_levels` actually fire? (R-61)

THE PROBLEM THIS ANSWERS. `validation.tf` guards its own dependency map: every
level named in `_lifecycle_requires`, on either side of an edge, must be one
`lifecycle.tf` actually resolves. Without it a misspelled name does not error --
it silently DELETES that edge.

R-41's rebuilt fixture map measured this rule as the one precondition tripped
by NO probed run, before and after the split, and its battery measured the dead
direction: neutralising it left the suite green. That is not a gap in the
fixtures. Both of its inputs are SOURCE -- the hand-written map, and the keys
the resolver returns, which `lifecycle.tf` hardcodes -- so no `input.yaml` can
make them disagree and no fixture can ever reach it. A guard nothing can trip
is a guard nobody has seen work.

So it is proven from the only direction that exists: mutate the SOURCE and
require Terraform to fail with THIS rule's message rather than merely to fail.
The rule is NOT to be deleted -- operator ruling, 2026-11-21.

TWO THINGS THIS FILE LEARNED THE HARD WAY, both from review:

  * IT MUTATES A COPY, never the tracked tree. The first version wrote
    `validation.tf` in place and restored it, which the Acceptance did not ask
    for and which makes any concurrent run in this tree read a mutated file --
    exactly how `test_n05_idempotency.sh` CASE 11 was reddened on the previous
    item. A copy makes the restore unnecessary rather than careful.

  * IT RUNS THE WHOLE SUITE. The first version ran one filtered file and its
    author generalised that to "the suite". The result was a FALSE measurement,
    written into `validation.tf` as a correction of a note that had been RIGHT:
    filtered, a misspelled key looks uncaught; over the whole suite it reddens
    `bad_identity_without_network_fails`. One file is not the suite, and the
    full run costs seconds.

Usage:
  python3 tests/lifecycle_typo_battery.py
  python3 tests/lifecycle_typo_battery.py --check-anchors   # fast, no terraform
"""
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

RULE = "v_lifecycle_unknown_levels"
MESSAGE = "_lifecycle_requires names level(s) that lifecycle.tf does not resolve"
CONDITION = "condition     = length(local._lifecycle_unknown_levels) == 0"
# Neutering it as `true` is REFUSED by Terraform -- "The condition expression
# must refer to at least one object from elsewhere in the configuration" -- so
# every control run died on that error before reaching the typo, and its
# silence meant nothing. `>= 0` is always true and still refers to the local.
NEUTERED = "condition     = length(local._lifecycle_unknown_levels) >= 0"
INVALID = "Invalid precondition expression"

MUTATIONS = [
    ("a misspelled KEY -- the dependent side of an edge",
     '    identity = ["network"]\n',
     '    identityy = ["network"]\n',
     ["identityy"]),

    ("a misspelled VALUE -- the requirement side of an edge",
     '    bastion    = ["network"]\n',
     '    bastion    = ["netwrok"]\n',
     ["netwrok"]),

    ("a FUTURE edge, named on both sides and resolved on neither",
     '    access     = ["aks"]\n',
     '    access     = ["aks"]\n    newlevel   = ["alsonew"]\n',
     ["alsonew", "newlevel"]),
]


def plain(text):
    """Terraform wraps its message across lines, colours it, AND draws a `|`
    gutter down the left of the error box -- so a literal match fails against
    output that plainly CONTAINS the message. Measured: an earlier version
    reported `its message: False` on three runs carrying it in full."""
    text = re.sub(r"\x1b\[[0-9;]*m", "", text)
    text = re.sub(r"[│╷╵├─]", " ", text)
    return re.sub(r"\s+", " ", text)


def failing_runs(out):
    """The runs Terraform reported as failing, so a control can say WHAT caught
    the typo instead of leaving the reader to assume nothing did."""
    return sorted(set(re.findall(r'run "([^"]+)"\.\.\. fail', out)))


def run_terraform(tree):
    """The WHOLE suite. Filtering to one file produced this item's false
    measurement, so the filter is gone rather than parameterised."""
    p = subprocess.run(["terraform", "test"], capture_output=True, text=True,
                       cwd=str(tree), timeout=3600)
    return p.returncode, plain(p.stdout + p.stderr)


def check_anchors():
    src = (ROOT / "validation.tf").read_text()
    bad = []
    for label, anchor, _, _ in MUTATIONS:
        if src.count(anchor) != 1:
            bad.append(f"{label}: its anchor occurs {src.count(anchor)} times, not once")
    for what, text in (("the guard's resource", RULE),
                       ("the guard's message", MESSAGE),
                       ("the guard's condition", CONDITION)):
        if src.count(text) < 1:
            bad.append(f"{what} is not in validation.tf any more: {text!r}")
    for b in bad:
        print(f"  MISSING: {b}")
    print(f"lifecycle_typo_battery --check-anchors: {len(bad)} missing")
    return 1 if bad else 0


def main():
    failures = []
    src0 = (ROOT / "validation.tf").read_text()
    work = Path(tempfile.mkdtemp(prefix="r61_"))
    tree = work / "tree"
    print(f"copying the tree to {tree} -- the tracked tree is never written")
    shutil.copytree(ROOT, tree, symlinks=True)
    target = tree / "validation.tf"

    try:
        rc, out = run_terraform(tree)
        print(f"BASELINE, unmutated: rc={rc}  guard message present: {MESSAGE in out}")
        if rc != 0:
            failures.append("the baseline is not green, so a later red proves nothing")
        if MESSAGE in out:
            failures.append("the guard already fires before any mutation")

        for label, anchor, replacement, expected in MUTATIONS:
            print(f"\n--- {label}")
            if src0.count(anchor) != 1:
                failures.append(f"{label}: anchor occurs {src0.count(anchor)} times, not once")
                print("    ANCHOR MISSING -- skipped")
                continue
            mutated = src0.replace(anchor, replacement)

            target.write_text(mutated)
            rc, out = run_terraform(tree)
            listed = [n for n in expected if n in out]
            print(f"    guard LIVE:     rc={rc}  names the rule: {RULE in out}  "
                  f"its message: {MESSAGE in out}  lists {listed}")
            if rc == 0:
                failures.append(f"{label}: the suite stayed GREEN with the guard live")
            if RULE not in out or MESSAGE not in out:
                failures.append(f"{label}: it failed, but not with THIS rule's message")
            if sorted(listed) != sorted(expected):
                failures.append(f"{label}: the message listed {listed}, expected {expected}")

            if mutated.count(CONDITION) != 1:
                failures.append(f"{label}: cannot neutralise the guard -- condition not unique")
                continue
            target.write_text(mutated.replace(CONDITION, NEUTERED))
            rc_c, out_c = run_terraform(tree)
            if INVALID in out_c:
                failures.append(f"{label}: the CONTROL never ran -- Terraform rejected the "
                                f"neutered condition, so its silence means nothing")
            if MESSAGE in out_c:
                failures.append(f"{label}: the message survived neutralising the guard, "
                                f"so it does not come from this rule")
            # GATED ON rc_c. Printed unconditionally, this sentence once claimed
            # "NOTHING else catches it" directly beneath `rc=1` -- the same
            # vacuity as a control that never ran, and the source of a false
            # comment in validation.tf.
            if rc_c == 0:
                verdict = "NOTHING else catches it -- this guard is load-bearing here"
            else:
                verdict = f"caught anyway by: {', '.join(failing_runs(out_c)) or '(unnamed failure)'}"
            print(f"    guard NEUTERED: rc={rc_c}  its message: {MESSAGE in out_c}")
            print(f"      and without this guard: {verdict}")

            target.write_text(src0)
    finally:
        shutil.rmtree(work, ignore_errors=True)

    untouched = (ROOT / "validation.tf").read_text() == src0
    print(f"\nthe tracked validation.tf was never written: {untouched}")
    if not untouched:
        failures.append("the tracked validation.tf CHANGED -- it must never be written")

    print()
    for f in failures:
        print(f"  FAIL: {f}")
    print(f"lifecycle_typo_battery: {len(MUTATIONS)} mutation(s), {len(failures)} failure(s)")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(check_anchors() if "--check-anchors" in sys.argv else main())
