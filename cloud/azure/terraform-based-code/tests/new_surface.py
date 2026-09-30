#!/usr/bin/env python3
"""new_surface.py — list the falsifiable surface ADDED by a diff.

R-30. Across I-13, J-02, J-03, K-02 and K-04 the same defect shipped every time:
a newly-added root passthrough, module output, or guard had no test that could
falsify it, and the adversarial review found it rather than the author. The
cause was mechanical, not careless — the mutation battery was assembled from
MEMORY of what had been added. Memory omits things; a diff does not.

This prints the checklist instead of remembering it. Every line it emits is
something that must be mutated and proven caught before the item is called done.

It reports, it does not judge: it cannot know whether you mutated each item, so
it deliberately makes no pass/fail claim about coverage. Exit code is 0 unless
the diff itself could not be read.

Usage:
    python3 tests/new_surface.py                    # working tree vs HEAD
    python3 tests/new_surface.py HEAD~1             # working tree vs HEAD~1
    python3 tests/new_surface.py 38cc746~1 38cc746  # one commit's OWN diff

Note the first two forms compare the WORKING TREE against a base, so they can
never express "commit X's own diff" — a distinction that produced a wrong count
in R-30's own record. Pass two revisions for that.
"""

import re
import subprocess
import sys

# Each pattern matches an ADDED line that introduces something falsifiable.
SURFACE = [
    (
        # ROUND-7b F10: a new ROOT LOCAL was not surface, so `local.egress_present`
        # -- the single expression FOUR review rounds were about -- never once
        # appeared on the R-30 mutation list this tool exists to produce. A local
        # that feeds a create-time attribute is exactly the kind of thing that
        # must be mutated and proven caught.
        "root local",
        re.compile(r"^\+\s{2}([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.+)$"),
        "ROOT_LOCALS",
        "hardcode it to each branch's value, and to a constant; a local feeding a create-time attribute must be caught in BOTH directions",
    ),
    (
        "root passthrough",
        re.compile(r"^\+\s{2}([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.+)$"),
        "ROOT_MAIN",
        "hardcode it to each reaching-fixture's value, and delete the line",
    ),
    (
        "module attribute",
        re.compile(r"^\+\s{2,}([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.+)$"),
        "MODULE_MAIN",
        "hardcode it, and swap it with a sibling attribute of the same type",
    ),
    (
        "module output",
        re.compile(r'^\+output "([^"]+)"'),
        "outputs.tf",
        "hardcode it, and re-point it at a sibling attribute",
    ),
    (
        # R-30 review finding 3: the repo's DOMINANT mechanism for making module
        # internals falsifiable is the map-valued `output "wiring" { value = {
        # ... } }` block, and keys added inside it are not new `output` blocks.
        # The first version missed all five CA keys in K-03's own diff — the very
        # diff cited as this tool's proof.
        "wiring output key",
        re.compile(r"^\+\s{4,}([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.+)$"),
        "outputs.tf",
        "hardcode it, and re-point it at a sibling resource attribute",
    ),
    (
        # The K-04 default-drift class: a new variable's default is reachable
        # config surface, and mutating it must be caught.
        "module variable",
        re.compile(r'^\+variable "([^"]+)"'),
        "variables.tf",
        "if it has a default, add a run that OMITS it and asserts the default",
    ),
    (
        "variable default",
        re.compile(r"^\+\s+default\s*=\s*(.+)$"),
        "variables.tf",
        "mutate the default; a default no fixture exercises is untested",
    ),
    (
        "precondition",
        re.compile(r"^\+\s*precondition \{"),
        ".tf",
        "stub the condition to always-true; needs a negative fixture per clause",
    ),
    (
        "variable validation",
        re.compile(r"^\+\s*validation \{"),
        "variables.tf",
        "neuter it, and widen it to admit the value it exists to reject",
    ),
    (
        "check block",
        re.compile(r'^\+check "([^"]+)"'),
        "validation.tf",
        "stub the assert; confirm the advisory fires on a real fixture",
    ),
    (
        # Latent: no `data` blocks exist today, but a data source is falsifiable
        # surface the moment one is added.
        "data source",
        re.compile(r'^\+data "([^"]+)" "([^"]+)"'),
        "modules/",
        "each configured attribute needs its own mutation",
    ),
    (
        "resource",
        re.compile(r'^\+resource "([^"]+)" "([^"]+)"'),
        "modules/",
        "each configured attribute needs its own mutation",
    ),
]


def _matches(hint, path):
    """Precise file matching. `main.tf` alone would match modules/*/main.tf too,
    mislabelling a module's own resource attributes as root passthroughs — the
    kind of imprecision this tool exists to eliminate."""
    if hint == "ROOT_LOCALS":
        # ROUND-8 F1: this matched ONLY locals.tf, which left 16 root locals
        # invisible — 5 in lifecycle.tf (including `lifecycle_resolved`), 6 in
        # validation.tf (including `_lifecycle_requires`) and 5 in naming.tf.
        # Those first two are precisely the locals O-01/O-02/O-03 spent four
        # rounds on, so the finding's own rationale ("a local feeding a
        # create-time attribute must be mutated") applied to them verbatim while
        # they never reached the list. Any root .tf now qualifies.
        return path.endswith(".tf") and "/modules/" not in path
    if hint == "ROOT_MAIN":
        return path.endswith("/main.tf") and "/modules/" not in path
    if hint == "MODULE_MAIN":
        return path.endswith("/main.tf") and "/modules/" in path
    return hint in path


def main():
    revs = [a for a in sys.argv[1:] if not a.startswith("-")] or ["HEAD"]
    cmd = ["git", "diff"] + revs[:2] + ["--", "."]
    base_label = " ".join(revs[:2]) if len(revs) > 1 else f"working tree vs {revs[0]}"
    try:
        diff = subprocess.run(cmd, capture_output=True, text=True, check=True).stdout
    except subprocess.CalledProcessError as exc:
        print(f"new_surface: could not read diff ({' '.join(cmd)}): {exc}")
        return 1
    base = base_label

    current = None
    found = []
    for line in diff.split("\n"):
        m = re.match(r"^\+\+\+ b/(.+)$", line)
        if m:
            current = m.group(1)
            continue
        if not line.startswith("+") or line.startswith("+++"):
            continue
        if current is None:
            continue
        for label, pat, hint, how in SURFACE:
            m2 = pat.match(line)
            if not m2:
                continue
            if not _matches(hint, current):
                continue
            name = " ".join(g for g in m2.groups() if g) or line.strip()[1:].strip()
            found.append((label, current, name.strip(), how))

    if not found:
        print(f"new_surface: no new falsifiable surface vs {base}.")
        return 0

    print(f"new_surface: {len(found)} item(s) added vs {base}.")
    print("Each MUST be mutated and proven caught before this item is done.\n")

    width = max(len(f[0]) for f in found)
    last_how = None
    for label, path, name, how in found:
        print(f"  [{label:<{width}}] {path}")
        print(f"  {'':<{width}}   {name[:96]}")
        if how != last_how:
            print(f"  {'':<{width}}   -> {how}")
            last_how = how
        print()

    print("Reminder (R-30): a surviving mutation has THREE possible causes —")
    print("  a real gap, an equivalent mutant, or harness state masking it.")
    print("  Determine which before recording either a gap or a pass.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
