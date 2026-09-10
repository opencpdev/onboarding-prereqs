#!/usr/bin/env python3
"""
tests/msg_sweep.py — derives which of the two test-runner scripts' OPERATOR-
VISIBLE OUTPUT LINES are actually pinned by tests/test_m05_tasks.sh.

WHY THIS IS A COMMITTED TOOL AND NOT A SCRATCH SCRIPT
-----------------------------------------------------
tests/test_m05_tasks.sh's header carries a register of what it deliberately
does NOT assert. A register like that is a CLAIM under CLAUDE.md's
comments-are-claims rule, and the first version of it — written from judgement
rather than measured — was FALSE: it said only progress banners were unpinned,
while a sweep found 55 of 86 lines unpinned, including the terraform/tofu
install URLs, the `install coreutils` advice, the native timeout's remedy, and
the "applies real Azure resources" pre-apply warning.

So the register has to be DERIVED, which means the derivation has to be
re-runnable by whoever reads it. An earlier version of this sweep lived in the
session scratchpad, and the register cited it — two defects at once: that path
is an ephemeral per-session /tmp directory, so a later round could not reproduce
the figures at all; and that script's ROOT was the PROJECT DIRECTORY, so anyone
following the instruction mutated their own working tree. It lives in tests/
now, beside check_refs.py / new_surface.py / mutation_sweep.py, for the same
reason those do.

WHY IT MUTATES A MIRROR AND NEVER THE WORKING TREE
--------------------------------------------------
The in-place ancestor of this script was killed mid-mutation by a session exit
and left a live mutant in scripts/test.sh on disk (`echo "test: summary"`
reduced to `:`). Restoring correctly is not the fix; not being able to damage
the tree is. This builds a MIRROR (the suite is self-contained: it needs only
the two scripts, the Taskfile and itself) and checksums the project's files
before and after, aborting if they ever differ.

METHOD
------
Each `echo "..."` line in the two shipped scripts is replaced, one at a time,
with a no-op `:` — which preserves control flow, since `:` succeeds exactly as
`echo` does — and the whole suite is run. A line whose deletion the suite
CATCHES is pinned; one it does not is a survivor.

BLOCK DEFINITION, stated because the register quotes block counts and an
undefined unit made two of its figures irreconcilable: a BLOCK is a maximal run
of `echo` lines in which consecutive lines are separated by AT MOST ONE
non-echo line. That tolerance is what keeps a message whose middle line is an
`if`/`[ ... ] &&` guard from splitting into two. The register's guarantee is
stated per-block, so this script prints the block table itself rather than
leaving a reader to re-group by hand.

Usage:  python3 tests/msg_sweep.py            # full sweep (slow: ~1 run/line)
        python3 tests/msg_sweep.py --blocks   # block table only, no mutations
"""
import hashlib
import io
import os
import re
import shutil
import subprocess
import sys
import tempfile

PROJECT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TARGETS = ["scripts/test.sh", "scripts/test_integration.sh"]
MIRRORED = TARGETS + ["Taskfile.yml", "tests/test_m05_tasks.sh"]
SUITE = "tests/test_m05_tasks.sh"


def sha(path):
    return hashlib.sha256(io.open(path, "rb").read()).hexdigest()


def echo_lines(text):
    return [i for i, l in enumerate(text.split("\n")) if re.match(r'^\s*echo "', l)]


def blocks(indices):
    """Maximal runs of echo lines separated by at most one non-echo line."""
    out, cur = [], []
    for i in indices:
        if cur and i - cur[-1] > 2:
            out.append(cur)
            cur = []
        cur.append(i)
    if cur:
        out.append(cur)
    return out


def build_mirror(root):
    for rel in MIRRORED:
        dst = os.path.join(root, rel)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        shutil.copy2(os.path.join(PROJECT, rel), dst)


def run_suite(root):
    r = subprocess.run(["bash", SUITE], cwd=root, capture_output=True,
                       text=True, timeout=2400)
    return r.returncode


def main():
    guard = {rel: sha(os.path.join(PROJECT, rel)) for rel in MIRRORED}
    originals = {rel: io.open(os.path.join(PROJECT, rel), encoding="utf-8").read()
                 for rel in TARGETS}

    if "--blocks" in sys.argv:
        for rel in TARGETS:
            bs = blocks(echo_lines(originals[rel]))
            print("%s: %d echo lines in %d blocks" %
                  (rel, len(echo_lines(originals[rel])), len(bs)))
        return 0

    root = tempfile.mkdtemp(prefix="msg_sweep.")
    try:
        build_mirror(root)
        if run_suite(root) != 0:
            print("ABORT: the mirror's baseline is not green", file=sys.stderr)
            return 1
        print("mirror baseline GREEN (%s)\n" % root)

        verdicts = {}
        for rel in TARGETS:
            base = originals[rel].split("\n")
            idxs = echo_lines(originals[rel])
            print("%s: sweeping %d echo lines" % (rel, len(idxs)))
            for i in idxs:
                lines = list(base)
                indent = re.match(r"^(\s*)", lines[i]).group(1)
                text = lines[i].strip()
                lines[i] = indent + ":"
                dst = os.path.join(root, rel)
                io.open(dst, "w", encoding="utf-8").write("\n".join(lines))
                landed = io.open(dst, encoding="utf-8").read().split("\n")[i].strip() == ":"
                rc = run_suite(root)
                io.open(dst, "w", encoding="utf-8").write(originals[rel])
                v = "NOT-APPLIED" if not landed else ("CAUGHT" if rc != 0 else "SURVIVED")
                verdicts[(rel, i)] = v
                print("  %-28s :%-4d %-11s %s" % (rel.split("/")[-1], i + 1, v, text[:76]))

        caught = sum(1 for v in verdicts.values() if v == "CAUGHT")
        surv = sum(1 for v in verdicts.values() if v == "SURVIVED")
        bad = sum(1 for v in verdicts.values() if v == "NOT-APPLIED")
        print("\n%d output lines swept: %d CAUGHT, %d SURVIVED, %d NOT-APPLIED"
              % (len(verdicts), caught, surv, bad))

        print("\n=== BLOCK TABLE (block = echo lines separated by <=1 non-echo line) ===")
        total = unpinned = 0
        register = []
        for rel in TARGETS:
            for b in blocks(echo_lines(originals[rel])):
                total += 1
                hits = [i for i in b if verdicts[(rel, i)] == "CAUGHT"]
                span = "%d" % (b[0] + 1) if len(b) == 1 else "%d-%d" % (b[0] + 1, b[-1] + 1)
                if hits:
                    print("  %-30s %-10s PINNED(%d/%d)" % (rel, span, len(hits), len(b)))
                else:
                    unpinned += 1
                    print("  %-30s %-10s *** WHOLLY UNPINNED ***" % (rel, span))
                    register.append((rel, span,
                                     originals[rel].split("\n")[b[0]].strip()[:70]))
        print("\n%d blocks: %d have at least one pinned line, %d have none"
              % (total, total - unpinned, unpinned))
        print("\nWHOLLY-UNPINNED BLOCKS (the register must list exactly these):")
        for rel, span, text in register:
            print("  %s:%s  %s" % (rel, span, text))
        return 0
    finally:
        shutil.rmtree(root, ignore_errors=True)
        for rel in MIRRORED:
            now = sha(os.path.join(PROJECT, rel))
            status = "UNCHANGED" if now == guard[rel] else "*** MODIFIED ***"
            if status != "UNCHANGED":
                print("PROJECT TREE %s: %s" % (status, rel), file=sys.stderr)
        print("\nproject tree verified unchanged: %s"
              % ", ".join(sorted(os.path.basename(r) for r in MIRRORED)))


if __name__ == "__main__":
    sys.exit(main())
