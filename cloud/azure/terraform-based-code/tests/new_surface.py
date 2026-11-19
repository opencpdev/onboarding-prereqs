#!/usr/bin/env python3
"""new_surface.py — list the falsifiable surface ADDED by a diff.

R-30. Across I-13, J-02, J-03, K-02 and K-04 the same defect shipped every time:
a newly-added root passthrough, module output, or guard had no test that could
falsify it, and the adversarial review found it rather than the author. The
cause was mechanical, not careless — the mutation battery was assembled from
MEMORY of what had been added. Memory omits things; a diff does not.

This prints the checklist instead of remembering it. Every line it emits is
something that must be mutated and proven caught before the item is called done.

It reads `.tf`; since R-45, production `.sh`; and since R-57, `.py` -- a shell
or python item's decision points are listed the same way a `.tf` item's
declarations are, one line per independently mutable CLAUSE. See SHELL_SURFACE
for why the clause, rather than the condition, is the unit, and PYTHON_SURFACE
for why python is walked as an AST rather than swept with a regex.

It reports, it does not judge: it cannot know whether you mutated each item, so
it deliberately makes no pass/fail claim about coverage. Exit code is 0 unless
something could not be READ -- the diff itself, or a python file on the new
side. A file whose surface could not be derived is NAMED and the exit status
goes non-zero, because "nothing to mutate" and "I could not look" reading the
same is the entire defect R-57 was filed for.

Usage:
    python3 tests/new_surface.py                    # working tree vs HEAD
    python3 tests/new_surface.py HEAD~1             # working tree vs HEAD~1
    python3 tests/new_surface.py 38cc746~1 38cc746  # one commit's OWN diff

Note the first two forms compare the WORKING TREE against a base, so they can
never express "commit X's own diff" — a distinction that produced a wrong count
in R-30's own record. Pass two revisions for that.
"""

import ast
import os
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


# -----------------------------------------------------------------------------
# PYTHON (R-57). R-45 taught this tool to read shell, and the commit that did so
# was ~180 added lines of branch logic IN THIS FILE -- on which the tool
# reported "no new falsifiable surface". The item whose whole purpose is to stop
# a mutation list being assembled from memory had its own list assembled from
# memory. The python under `tests/` is not scaffolding: `check_refs.py` gates
# every commit, this file produces the R-30 list itself, and `mutation_sweep.py`,
# `msg_sweep.py` and `enumerate_egress_spellings.py` each decide what counts as
# covered.
#
# WHY AN AST WALK AND NOT A REGEX SWEEP, which is what the shell table had to
# settle for. Python's noise is not shell's. A `#` comment is easy to skip, but
# a DOCSTRING is executable-looking prose, and the docstrings in this repo
# routinely spell out `if`, `except` and `return 1` while explaining the very
# guards being listed -- this paragraph is itself an instance. A regex cannot
# tell a string constant from a statement; a parser cannot confuse them. So
# noise discipline here is structural rather than a list of exclusions that
# someone must keep widening. The cost is that an unparseable file yields
# nothing, which is why that case is reported rather than skipped.
#
# `tests/*.py` IS IN SCOPE and `tests/data/*.py` IS NOT, which is the shell
# table's own exclusion applied rather than waived. `_is_shell` drops
# `tests/*.sh` because the suites are branch-dense and would bury a production
# script's list. The python directly under `tests/` is the opposite case -- it
# IS the tooling that decides what counts as covered -- but `tests/data/` holds
# fixture drivers that are harness scaffolding in exactly the way the suites
# are, and their branches are proven by the suite failing.
#
# An earlier version of this paragraph justified scanning everything with
# "there is no other python in the tree", which review measured as simply
# false: `tests/data/` carries hundreds of lines of it. The exclusion below is
# pinned by a fixture, because an exclusion nothing exercises is a decision
# nobody can see.
PYTHON_SURFACE = [
    (
        "branch clause",
        "neuter this CLAUSE alone -- force it true, then false. A compound "
        "condition needs a fixture per clause, which is the granularity the "
        "shell table had to learn from the half-unexercised SHOW_RC guard",
    ),
    (
        "except handler",
        "make the guarded call RAISE this exception and assert what the handler "
        "does; a handler no fixture reaches is a fail-open with a comment on it, "
        "and it is invisible to every other check in this repo",
    ),
    (
        "non-zero exit",
        "prove a fixture reaches it AND asserts the status -- a gate whose "
        "failure path nothing exercises cannot fail, which is what R-56 "
        "measured one layer up",
    ),
]
_PY_HOW = dict(PYTHON_SURFACE)


def _py_clauses(node):
    """`a and b or c` -> its three leaves, one per independently mutable guard.

    `not a` is deliberately a leaf: negation does not create two halves that a
    fixture can move separately, so splitting it would pad the list without
    adding anything to mutate.
    """
    if isinstance(node, ast.BoolOp):
        out = []
        for value in node.values:
            out.extend(_py_clauses(value))
        return out
    return [node]


def _py_nonzero(node):
    """True for a LITERAL non-zero integer status.

    `return rc` and `sys.exit(main())` FORWARD a status rather than stating one,
    and listing them would make the category meaningless -- `sys.exit(main())`
    is the standard tail of every module here. `True`/`False` are ints to
    Python and statuses to nobody, so they are excluded explicitly.
    """
    return (
        isinstance(node, ast.Constant)
        and isinstance(node.value, int)
        and not isinstance(node.value, bool)
        and node.value != 0
    )


def _py_exit_arg(node):
    """The status argument of `sys.exit(N)`, `exit(N)`, `os._exit(N)` or
    `SystemExit(N)`, or None if this call is not one of those.

    The spellings are listed rather than matched on `sys.exit` alone because
    they are the same act, and a category that catches one spelling teaches the
    reader that the other is covered."""
    if not node.args:
        return None
    # No `isinstance(node, ast.Call)` here: the caller's dispatch already made
    # that decision, and re-making it meant NEITHER copy could be falsified --
    # breaking one left the other guarding. One decision, one place.
    func = node.func
    if isinstance(func, ast.Attribute):
        name = func.attr
    elif isinstance(func, ast.Name):
        name = func.id
    else:
        return None
    if name not in ("exit", "_exit", "SystemExit"):
        return None
    return node.args[0]


def _py_touches(node, added):
    """Whether any line this node OCCUPIES was added by the diff.

    The range matters: a condition split across lines is reached through its
    second line as readily as its first. It is taken from the smallest node
    that carries the decision -- a clause, a handler's header line -- and never
    from a statement whose `end_lineno` spans its whole body, which would claim
    every guard in a function whose last line changed.
    """
    end = getattr(node, "end_lineno", None) or node.lineno
    return any(n in added for n in range(node.lineno, end + 1))


def _python_items(src, added):
    """Decision points on the ADDED lines of one python file -> [(label, line, name)].

    A `SyntaxError` is allowed to propagate: the caller names the file and
    fails closed.

    STATED LIMIT, measured rather than supposed. A boolean clause is emitted
    only from an `if`/`elif` TEST. The same operators in a `return`, an
    assignment, a `while`, a ternary or a comprehension are decision points
    too, and this walk emits none of them -- review counted them in this tree
    and the figure was not small. That is the R-57 finding one construct over,
    and it is recorded here rather than quietly widened, because R-45's
    Acceptance named `scripts/*.sh` and this row's names `if`/`elif`,
    `return`/`sys.exit` and `except`: widening a row's scope without the
    operator asking is how an item stops meaning anything. Two consequences
    follow and both are real: a guard spelled `ok = a and b` reaches no list,
    and an `except` whose HEADER spans two lines is emitted only if its first
    line changed.
    """
    tree = ast.parse(src)
    items = []
    for node in ast.walk(tree):
        if isinstance(node, ast.If):
            # `elif` is a nested If in `orelse`, so walking every If covers the
            # whole chain without a special case.
            for clause in _py_clauses(node.test):
                if _py_touches(clause, added):
                    items.append(("branch clause", clause.lineno, ast.unparse(clause)))
        elif isinstance(node, ast.ExceptHandler):
            # The HEADER line only. A handler's `end_lineno` covers its body,
            # which would make any edit inside it look like a new handler.
            if node.lineno in added:
                what = ast.unparse(node.type) if node.type else "BaseException (bare)"
                items.append(("except handler", node.lineno, "except " + what))
        elif isinstance(node, ast.Return):
            # `_py_nonzero` already answers False for a bare `return`.
            if _py_nonzero(node.value) and _py_touches(node, added):
                items.append(("non-zero exit", node.lineno, ast.unparse(node)))
        elif isinstance(node, ast.Call):
            arg = _py_exit_arg(node)
            # `_py_nonzero` answers False for None, so testing it here guarded
            # nothing -- the battery scored it an equivalent mutant.
            if _py_nonzero(arg) and _py_touches(node, added):
                items.append(("non-zero exit", node.lineno, ast.unparse(node)))
    items.sort(key=lambda t: (t[1], t[0], t[2]))
    return items


def _is_python(path):
    """Which files the python table reads. See PYTHON_SURFACE for the scope."""
    return path.endswith(".py") and "tests/data/" not in path


def _new_source(path, revs):
    """The file's content on the NEW side of the diff, or None if unreadable.

    ONE handler, deliberately. The first draft had one per branch plus a third
    around the repo-root lookup, and deriving this item's own R-30 list showed
    that no fixture could reach two of the three: a path with `+` lines in a
    diff always exists on the new side, so `git show` does not fail there. A
    handler nothing can reach is this tool's own `how` text describing a
    fail-open, written into the tool that prints it. Merged into one, which a
    file of undecodable bytes DOES reach.
    """
    try:
        if len(revs) > 1:
            return subprocess.run(
                ["git", "show", f"{revs[1]}:{path}"],
                capture_output=True, text=True, check=True).stdout
        root = subprocess.run(
            ["git", "rev-parse", "--show-toplevel"],
            capture_output=True, text=True, check=True).stdout.strip()
        with open(os.path.join(root, path), encoding="utf-8") as handle:
            return handle.read()
    except (OSError, UnicodeDecodeError, subprocess.CalledProcessError):
        return None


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
    # `A..B` IS NOT A SINGLE REVISION, and taking it for one was silent and
    # wrong: `git diff` accepted the range, so the line numbers came from
    # A..B while the python source was read from the WORKING TREE, and review
    # measured items whose text came from today's file at another commit's
    # line numbers. No warning, a shorter list, and nothing to tell them
    # apart. Refused rather than split, because the `...` form means something
    # else again and guessing between them is how this started. Written first
    # as `len(revs) == 1 and ".." in revs[0]`, where the length test could not
    # be falsified by any input worth writing a fixture for; refusing a range
    # in EITHER position is both simpler and strictly safer, since `A..B C` is
    # malformed however it is read.
    if any(".." in rev for rev in revs[:2]):
        print(f"new_surface: {revs[0]} is a RANGE, not a revision -- pass the "
              f"two revisions separately, as `new_surface.py A B`.")
        return 1
    cmd = ["git", "diff"] + revs[:2] + ["--", "."]
    base_label = " ".join(revs[:2]) if len(revs) > 1 else f"working tree vs {revs[0]}"
    try:
        # `errors="replace"` on the DIFF only. A single undecodable byte in any
        # changed file otherwise aborts the whole run with a traceback, naming
        # nothing -- measured while building R-57's fixture for the read
        # handler. The per-file read below stays STRICT on purpose: a byte
        # replaced there would be silently fed to the parser, where the one
        # thing worse than refusing a file is deriving the wrong surface from
        # it. So the diff degrades and the source does not.
        diff = subprocess.run(cmd, capture_output=True, text=True,
                              errors="replace", check=True).stdout
    except subprocess.CalledProcessError as exc:
        print(f"new_surface: could not read diff ({' '.join(cmd)}): {exc}")
        return 1
    base = base_label

    current = None
    lineno = 0
    in_case = False
    found = []
    # Python is collected as LINE NUMBERS and resolved after the walk: the AST
    # needs the whole file, which a diff does not carry.
    py_added = {}
    mis_headers = []
    for line in diff.split("\n"):
        m = re.match(r"^\+\+\+ b/(.+)$", line)
        if m:
            current = m.group(1)
            lineno = 0
            in_case = False
            continue
        if line.startswith("+++ ") and line != "+++ /dev/null":
            # `core.quotepath` writes `+++ "b/tests/caf\303\251.py"`, which the
            # pattern above does not match -- so `current` stayed on the
            # PREVIOUS file and review measured an item attributed to a line
            # that file never changed. A header this cannot read is now named
            # and fails closed; attributing one file's guard to another is
            # worse than listing nothing.
            mis_headers.append(line)
            current = None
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
        if _is_python(current):
            py_added.setdefault(current, set()).add(here)
            continue
        for label, pat, hint, how in SURFACE:
            m2 = pat.match(line)
            if not m2:
                continue
            if not _matches(hint, current):
                continue
            name = " ".join(g for g in m2.groups() if g) or line.strip()[1:].strip()
            found.append((label, f"{current}:{here}", name.strip(), how))

    unreadable = [f"{h} -- a file header this tool cannot parse" for h in mis_headers]
    for path in sorted(py_added):
        src = _new_source(path, revs)
        if src is None:
            unreadable.append(f"{path} -- its new side could not be read")
            continue
        try:
            items = _python_items(src, py_added[path])
        except SyntaxError as exc:
            unreadable.append(f"{path} -- it does not parse ({exc})")
            continue
        for label, line_no, name in items:
            found.append((label, f"{path}:{line_no}", name, _PY_HOW[label]))

    # FAIL CLOSED, and say which file. A tool that skips what it cannot read
    # and then prints "no new falsifiable surface" is the exact failure this
    # one exists to prevent, so the two must never produce the same output.
    rc = 0
    if unreadable:
        rc = 1
        print("new_surface: COULD NOT DERIVE the surface of:")
        for item in unreadable:
            print(f"  {item}")
        print("Their decision points are NOT listed below.\n")

    if not found:
        print(f"new_surface: no new falsifiable surface vs {base}.")
        return rc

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
    return rc


if __name__ == "__main__":
    sys.exit(main())
