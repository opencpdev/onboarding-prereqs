#!/usr/bin/env python3
"""new_surface.py — list the falsifiable surface ADDED by a diff.

R-30. Across I-13, J-02, J-03, K-02 and K-04 the same defect shipped every time:
a newly-added root passthrough, module output, or guard had no test that could
falsify it, and the adversarial review found it rather than the author. The
cause was mechanical, not careless — the mutation battery was assembled from
MEMORY of what had been added. Memory omits things; a diff does not.

This prints the checklist instead of remembering it. Every line it emits is
something that must be mutated and proven caught before the item is called done.

It reads `.tf` and, since R-45, production `.sh` as well -- a shell item's
decision points are listed the same way a `.tf` item's declarations are, one
line per independently mutable CLAUSE. See SHELL_SURFACE for why the clause,
rather than the condition, is the unit.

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


# =============================================================================
# SHELL SURFACE (R-45). A SEPARATE TABLE, AND THE SEPARATION IS THE POINT.
# =============================================================================
# The table above reads HCL, where a falsifiable thing is a named declaration
# and the name is the item. Shell has no such shape: its decision points are
# CONDITIONS, they nest, and in this repo a large share of them are not shell at
# all but jq embedded in a quoted string. Running the HCL patterns over a `.sh`
# would match assignments and report them as passthroughs, which is the
# imprecision `_matches` exists to prevent -- so shell gets its own table and
# its own splitter.
#
# WHY THIS EXISTS AT ALL, measured rather than supposed: O-04 added
# `scripts/approve.sh`, several hundred lines of decision logic, and this tool
# printed "no new falsifiable surface". The mutation list was then hand-written
# from memory -- the one thing CLAUDE.md's hard rule forbids -- and it missed
# the `SHOW_RC` guard and the create-before-destroy `["create","delete"]`
# branch. Both reachable, both left the suite green, both found later by the
# reviewer's own sweep.
#
# THE UNIT IS THE CLAUSE, NOT THE CONDITION. `[ "$SHOW_RC" -ne 0 ] || [ -z
# "$SHOW_JSON" ]` is ONE `if` and TWO guards, and only one of them was ever
# exercised. Emitting it as a single item would have put it "on the list" while
# leaving the missed half exactly as invisible as it was, so compound
# conditions are split on `&&`, `||` and jq's `and`/`or`, and each clause is
# listed on its own. That is the granularity at which the original miss
# happened, so it is the granularity this emits.
SHELL_SURFACE = [
    (
        "branch clause",
        "neuter this CLAUSE alone -- force it true, then false. A compound "
        "condition needs a fixture per clause: the SHOW_RC guard was half "
        "unexercised while reading as covered",
    ),
    (
        "case arm",
        "feed input that selects this arm, then DELETE the arm and prove a "
        "fixture turns red; an arm no fixture selects is dead or untested",
    ),
    (
        "non-zero exit",
        "prove a fixture reaches it AND asserts the status -- an exit nothing "
        "asserts is a fail-open, which R-35 measured across this tree",
    ),
    (
        "default fallback",
        "mutate the default, and ask which way it fails: O-04 shipped "
        "`${ROW_COUNT:-0}`, defaulting an UNREADABLE count to the APPROVING "
        "value",
    ),
]
_SHELL_HOW = dict(SHELL_SURFACE)

# `if`/`elif`, in shell (`if cmd; then`) and in embedded jq (`if x then y`)
# alike. The condition is whatever precedes `then`.
_BRANCH = re.compile(r"^\|?\s*(?:el)?if\s+(?P<cond>.+)$")
_THEN = re.compile(r";\s*then\b|\bthen\b")
# `&&`, `||`, and jq's word-operators. Splitting on these is what turns one
# condition into one item per independently mutable guard.
_CLAUSE = re.compile(r"\s*(?:\|\||&&|\band\b|\bor\b)\s*")
# A `case` arm: a glob, then `)`. The lookahead rejects `name() {`, a function
# definition, which is not a decision point.
#
# MEASURED FALSE POSITIVES, and why the arm is state-gated below. Run over
# O-04's diff, this pattern alone claimed FOUR arms that are nothing of the
# kind: `end)` closing an embedded jq `if`, a lone `'` closing a quoted
# program, `' 2>/dev/null)` and a fragment of an `echo`. Half the category was
# junk, and a category that is half junk teaches the reader to skim the list --
# the failure `scripts/approve.sh` itself exists to prevent. So an arm counts
# only INSIDE an open `case ... in`, and only when it looks like a glob.
_CASE_ARM = re.compile(r"^(?P<pat>[^\s()][^()]*?)\)(?!\s*\{)")
_CASE_OPEN = re.compile(r"\bcase\b.*\bin\s*$")
_CASE_CLOSE = re.compile(r"^\s*esac\b")
# Keywords that END a block and are followed by `)` in embedded jq or a
# subshell. None of them is a pattern.
_NOT_A_PATTERN = {"end", "fi", "done", "esac", "then", "else", "elif", "do"}
_EXIT = re.compile(r"\b(?:exit|return)\s+(?P<rc>[1-9][0-9]*)\b")
_DEFAULT = re.compile(r"(?P<whole>\$\{[A-Za-z_][A-Za-z0-9_]*(?::?[-=])[^{}]*\})")


def _shell_items(text, in_case=False):
    """Decision points on one ADDED shell line -> [(label, name)].

    `text` is the line with its leading `+` already removed. `in_case` says
    whether an open `case ... in` is in effect, which is what separates a real
    arm from a `)` that merely ends something.

    STATED LIMIT: that state is tracked across the diff's own lines, so a hunk
    that begins INSIDE a `case` block -- its opening line unchanged and
    therefore out of the hunk -- contributes no arms. The missed arms are still
    branch-adjacent lines a reader walking the file will meet; the alternative,
    emitting on a bare `)`, was measured and produced a category that was half
    noise.
    """
    stripped = text.strip()
    # A comment is prose. This is not fastidiousness: the comments in this repo
    # routinely contain `)` , `${VAR:-x}` and the word `elif` while discussing
    # the very guards below, and a list padded with them is a list nobody works
    # through.
    if not stripped or stripped.startswith("#"):
        return []

    items = []

    m = _BRANCH.match(stripped)
    if m:
        cond = _THEN.split(m.group("cond"))[0].strip().rstrip(";").strip()
        for clause in _CLAUSE.split(cond):
            clause = clause.strip().rstrip(";").strip()
            if clause and clause not in ("!", "[", "]"):
                items.append(("branch clause", clause))

    if in_case:
        m = _CASE_ARM.match(stripped)
        if m:
            pat = m.group("pat").strip()
            if (
                not re.search(r"\s", pat)
                and pat not in _NOT_A_PATTERN
                and re.search(r"[A-Za-z0-9_*?]", pat)
            ):
                items.append(("case arm", pat))

    m = _EXIT.search(stripped)
    if m:
        items.append(("non-zero exit", stripped))

    for m in _DEFAULT.finditer(stripped):
        items.append(("default fallback", m.group("whole")))

    return items


def _is_shell(path):
    """Which files the shell table reads.

    `tests/*.sh` is EXCLUDED BY DECISION, not by accident. The suites are
    themselves branch-dense, and scanning them would bury a production script's
    list under the conditions of the tests that check it -- the list has to be
    short enough to work through or it is decoration. Production shell is what
    ships; a suite's own branches are proven by the suite failing.
    """
    return path.endswith(".sh") and "tests/" not in path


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
    lineno = 0
    in_case = False
    found = []
    for line in diff.split("\n"):
        m = re.match(r"^\+\+\+ b/(.+)$", line)
        if m:
            current = m.group(1)
            lineno = 0
            in_case = False
            continue
        # The hunk header carries the NEW file's starting line. Without it every
        # item is "somewhere in this file", which is no locator at all once a
        # script contributes ten `exit 1` sites that read identically (R-45).
        m = re.match(r"^@@ -\d+(?:,\d+)? \+(\d+)(?:,\d+)? @@", line)
        if m:
            lineno = int(m.group(1))
            continue
        if line and line[0] in " +" and not line.startswith("+++"):
            _body = line[1:]
            if _CASE_OPEN.search(_body):
                in_case = True
            elif _CASE_CLOSE.match(_body):
                in_case = False
        if line.startswith("-"):
            continue
        if not line.startswith("+"):
            lineno += 1          # context line: advances the new file too
            continue
        if line.startswith("+++"):
            continue
        here = lineno
        lineno += 1
        if current is None:
            continue
        if _is_shell(current):
            for label, name in _shell_items(line[1:], in_case):
                found.append((label, f"{current}:{here}", name, _SHELL_HOW[label]))
            continue
        for label, pat, hint, how in SURFACE:
            m2 = pat.match(line)
            if not m2:
                continue
            if not _matches(hint, current):
                continue
            name = " ".join(g for g in m2.groups() if g) or line.strip()[1:].strip()
            found.append((label, f"{current}:{here}", name.strip(), how))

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
