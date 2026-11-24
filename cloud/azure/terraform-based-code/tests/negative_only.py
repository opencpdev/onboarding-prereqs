#!/usr/bin/env python3
"""Find assertions that NOTHING requires the tool under test to satisfy.

THE FAMILY THIS CLOSES, which has now been closed one instance at a time four
times (R-57, R-59, R-60, R-63) and refiled every time:

    grep -q 'SOME STRING' "$MUTANT_OUTPUT" \\
      && check "and the item DISAPPEARS" 1 \\
      || check "and the item DISAPPEARS" 0

That assertion passes against ANY output that fails to contain the string: a
traceback, a `sys.exit("msg")`, an empty file, a run that read nothing, or a
run whose message was reworded last week. It is a real check only if something
ELSE in the same suite requires the tool to EMIT that string -- a positive
assertion over a real run, or a control mutant built to print it. Where no such
positive exists, the string is NEGATIVE-ONLY and the assertion is decoration.

Every instance was found by a reviewer looking at the item in front of it,
never by anyone looking for the SHAPE. The shape is mechanical, so this derives
it instead: for every grep in a tracked suite, resolve the pattern (through the
file-scope bindings R-63 introduced) and record whether its found-branch PASSES
or FAILS. A pattern whose every occurrence fails on found is negative-only.

SCOPE IS DELIBERATELY SPLIT. `ENFORCED` is the set of suites this gate FAILS
on; everything else is REPORTED and nothing more. The report is the honest
part: the two enforced files are where R-64 closed the family, and a tree-wide
enforcement would have meant either a silent allowlist of everything else or an
item that never ends.

Usage:
  python3 tests/negative_only.py [--verbose]   # gate: rc 1 if an enforced file
                                               # has an unallowlisted instance
  python3 tests/negative_only.py --selftest    # prove THIS tool reacts
"""
import re
import subprocess
import sys
from pathlib import Path

# The suites whose negative-only patterns FAIL this gate. R-64 closed the
# family in these two; the rest of the tree is reported, not enforced.
ENFORCED = (
    "tests/test_r45_shell_surface.sh",
    "tests/test_r57_python_surface.sh",
)

# (file, resolved pattern) -> why it is allowed to have no positive.
# An entry here is a CLAIM, held to the same standard as code (R-30): it must
# say what makes a positive impossible or meaningless, not merely that writing
# one is inconvenient.
ALLOWLIST = {
    ("tests/test_r45_shell_surface.sh", "Traceback"):
        "A crash marker. Requiring the tool to EMIT a traceback would mean "
        "shipping a mutant whose only purpose is to crash, which proves nothing "
        "about the tool: the string is python's, not this repo's, and its "
        "spelling is fixed by the interpreter rather than by anything here.",
    ("tests/test_r57_python_surface.sh", "Traceback"):
        "Same reason as the shell copy's: python owns this spelling.",
}

_GREP = re.compile(r"\bgrep\b([^|;&]*)")
# -q -qE -c -E -m1 -A2 -- and so on; the pattern is the first non-option word.
_OPT = re.compile(r"^-")
_CHECK = re.compile(r'\bcheck\s+(?:"[^"]*"|\'[^\']*\')\s+([01])\b')
_BIND = re.compile(r"""^([A-Z_][A-Z0-9_]*)=(['"])(.*)\2\s*$""")

POSITIVE, NEGATIVE, UNCLASSIFIED = "POSITIVE", "NEGATIVE", "UNCLASSIFIED"


def bindings(text):
    """File-scope `NAME='value'` assignments, so a bound subject resolves to
    the string the tool must actually emit. Without this the sweep would see
    `$P_SHOW_RC` and `$P_UNDERIVABLE` as two opaque names and learn nothing --
    which is the very indirection R-63 added."""
    out = {}
    for line in text.split("\n"):
        m = _BIND.match(line.strip())
        if m and "$" not in m.group(3):
            out[m.group(1)] = m.group(3)
    return out


def _tokens(argstr):
    """Split a grep argument string into words, keeping quoted runs whole."""
    return re.findall(r"""'[^']*'|"[^"]*"|\S+""", argstr)


def pattern_of(argstr, binds):
    """The grep PATTERN, resolved through the bindings, or None."""
    for tok in _tokens(argstr):
        if tok == "--":
            continue
        if _OPT.match(tok):
            continue
        raw = tok
        if raw[:1] in "'\"" and raw[-1:] == raw[:1]:
            raw = raw[1:-1]
        m = re.fullmatch(r"\$\{?([A-Z_][A-Z0-9_]*)\}?", raw)
        if m:
            return binds.get(m.group(1), raw)
        return raw
    return None


# An absence can also be written as a COUNT: `_n=$(grep -c X f)` and then a
# test for zero. The `check` in that branch is a 0 -- it PASSES on absence --
# so reading the check alone calls it a positive and, worse, masks a genuine
# negative for the same string. Review measured exactly that. The condition is
# what says which it is.
_ABSENCE_TEST = re.compile(r"-eq\s+0\b|-lt\s+1\b|^\s*!\s*grep\b|\|\|\s*return\b")


def polarity(lines, i):
    """-> (class, last line of the construct).

    Does the found-branch of the grep on line i PASS or FAIL? The construct is
    read to its closing `||`, and the `check` inside the `&&` branch decides.

    THE END IS RETURNED so the caller can skip greps INSIDE the construct: the
    braced form prints its failure by grepping for the same string again, and
    that copy has no `&&` of its own, so it read as unreadable -- which counted
    as cover and kept the whole construct off the report. The tool's own
    selftest caught it, which is the only reason that is not a further instance
    of the family this tool exists to find.

    STATED LIMIT, measured rather than supposed: `case "$OUT" in *"X"*)` is
    invisible here, because it is not a grep at all. The idioms read are the
    `&&`/`||` chain (one line or several), the `if grep ...; then` form, and a
    counted grep whose count is tested. A suite written in another idiom gets
    no gate from this tool, and saying so is the point -- an enumerator trusted
    beyond what it reads is the same defect one level up.
    """
    blob = []
    end = i
    for n, line in enumerate(lines[i:i + 14]):
        blob.append(line)
        end = i + n
        if "||" in line:
            break
    text = "\n".join(blob)

    m_and = re.search(r"&&", text)
    if m_and:
        after = text[m_and.end():]
        m_or = re.search(r"\|\|", after)
        branch = after[:m_or.start()] if m_or else after
        m = _CHECK.search(branch)
        if m:
            verdict = NEGATIVE if m.group(1) == "1" else POSITIVE
            # ...unless the CONDITION is itself an absence test, in which case a
            # passing check means the string was NOT there.
            if _ABSENCE_TEST.search(text[:m_and.start()]):
                verdict = POSITIVE if verdict == NEGATIVE else NEGATIVE
            return verdict, end
        return UNCLASSIFIED, end

    # `if grep -q X f; then check "..." N`
    if re.search(r"\bif\b", lines[i]):
        for n, line in enumerate(lines[i:i + 14]):
            m = _CHECK.search(line)
            if m:
                return (NEGATIVE if m.group(1) == "1" else POSITIVE), i + n
            if re.match(r"\s*(fi|else)\b", line):
                break
    return UNCLASSIFIED, end


def _braces(line):
    """Brace balance of one line, ignoring `${VAR}` expansions, which are not
    blocks and would otherwise leave the count permanently open."""
    bare = re.sub(r"\$\{[^}]*\}", "", line)
    return bare.count("{") - bare.count("}")


def scan(text):
    """-> {pattern: {polarity: [line numbers]}}. Pure, so --selftest needs no
    real files."""
    binds = bindings(text)
    lines = text.split("\n")
    found = {}
    # A grep inside a `&& { ... }` block is the construct's FAILURE DIAGNOSTIC,
    # not an assertion of its own: the braced form prints the offending lines by
    # grepping for the same string again. Counting those as occurrences made
    # every braced negative look covered.
    #
    # Brace DEPTH, not a line span. A span skipped too much: CASE 3 of the shell
    # suite runs two `_x=$(grep -c ...)` assignments feeding ONE combined test,
    # and the second sat inside the first's span, so a real negative-only
    # fragment was hidden -- by this tool, in the file it had just swept. Depth
    # answers the question actually being asked, which is whether this grep is
    # inside a diagnostic block.
    depth = 0
    for i, line in enumerate(lines):
        stripped = line.strip()
        if stripped.startswith("#"):
            continue
        for m in _GREP.finditer(line):
            pat = pattern_of(m.group(1), binds)
            if not pat:
                continue
            if depth > 0:
                continue      # inside a `&& { ... }` diagnostic, not an assertion
            verdict, _end = polarity(lines, i)
            found.setdefault(pat, {}).setdefault(verdict, []).append(i + 1)
        depth += _braces(line)
        if depth < 0:
            depth = 0
    return found


def negative_only(found):
    """Patterns asserted ONLY by a failing found-branch. An UNCLASSIFIED
    occurrence COUNTS AS COVER and keeps a pattern off this list: the tool
    refuses to call something a defect on the strength of a line it could not
    read. That is the conservative direction -- it under-reports rather than
    producing a list the reader learns to dismiss."""
    return sorted(p for p, pol in found.items() if set(pol) == {NEGATIVE})


def verdict(enforced_hits, reported_hits, unreadable):
    """-> exit status. Pure, so --selftest can drive it.

    Factored out because `main()` had NO standing coverage: `--selftest` drove
    the scanner and nothing else, so review flipped this `1` to a `0` and the
    tool printed its whole failure report and exited CLEAN, through the suite
    and the pre-commit hook alike, both of which read only the status.
    """
    return 1 if (enforced_hits or unreadable) else 0


def tracked_suites():
    out = subprocess.run(["git", "ls-files", "tests/*.sh"],
                         capture_output=True, text=True, check=True).stdout
    return sorted(p for p in out.split("\n") if p.strip())


def main():
    verbose = "--verbose" in sys.argv
    enforced_hits, reported_hits, unreadable = [], [], []
    scanned = tracked_suites()
    for path in scanned:
        try:
            text = Path(path).read_text()
        except (OSError, UnicodeDecodeError) as exc:
            print(f"negative_only: COULD NOT READ {path} ({exc})")
            unreadable.append(path)
            continue
        found = scan(text)
        for pat in negative_only(found):
            if (path, pat) in ALLOWLIST:
                if verbose:
                    print(f"  allowed  {path}: {pat!r}\n           {ALLOWLIST[(path, pat)]}")
                continue
            where = ", ".join(str(n) for n in found[pat][NEGATIVE])
            (enforced_hits if path in ENFORCED else reported_hits).append(
                f"{path}:{where}: {pat!r}")

    # THE INVENTORY, PRINTED EVERY RUN. A pathspec typo -- `tests/*.sh` ->
    # `tests/*.bash` -- made this tool scan NOTHING and report "every asserted
    # string is required by something. OK", which is the exact failure its own
    # docstring claims to guard against. A count of files it did not read is
    # not a clean tree. The ENFORCED names are printed from the VALUE, so a
    # suite can assert on them instead of grepping this file's source text,
    # where they also appear in the allowlist and the prose.
    print(f"negative_only: scanned {len(scanned)} tracked suite(s); "
          f"enforcing: {', '.join(ENFORCED) if ENFORCED else '(NOTHING)'}")
    if not scanned:
        print("negative_only: NO SUITE WAS READ AT ALL, which is not a clean tree.")
        unreadable.append("<the tracked-suite pathspec matched nothing>")

    if reported_hits:
        print("negative_only: REPORTED (not enforced -- outside R-64's scope):")
        for h in reported_hits:
            print(f"  {h}")
        print()

    if enforced_hits:
        print("negative_only: NOTHING REQUIRES THE TOOL UNDER TEST TO EMIT THESE,")
        print("so each assertion below passes against any output that lacks the string:")
        for h in enforced_hits:
            print(f"  {h}")
        print("\nGive each a POSITIVE that requires the string to be emitted -- a real")
        print("run, or a control mutant built to print it -- or add it to ALLOWLIST")
        print("with a reason that says why no positive is possible.")
    elif not reported_hits:
        print("negative_only: every asserted string is required by something. OK")
    else:
        print("negative_only: enforced suites OK")
    return verdict(enforced_hits, reported_hits, unreadable)


# -----------------------------------------------------------------------------
# THE TOOL'S OWN WITNESS. A sweep for vacuous assertions that is itself vacuous
# would be this family's funniest instance, so these cases are not optional:
# each one is a shape the scanner must get RIGHT, and the pair at the end are
# the two directions a wrong answer can take.
# -----------------------------------------------------------------------------
CASES = [
    ("a ONE-LINE assertion is read, not skipped", """
grep -q 'ONELINE' "$OUT" && check "it disappears" 1 || check "it disappears" 0
""", {"ONELINE": NEGATIVE}, ["ONELINE"]),

    ("the `if grep ...; then` form is read too", """
if grep -q 'IFFORM' "$OUT"; then
  check "it disappears" 1
else
  check "it disappears" 0
fi
""", {"IFFORM": NEGATIVE}, ["IFFORM"]),

    ("an absence written as a COUNT OF ZERO is a negative, not a positive", """
_n=$(grep -c 'COUNTZERO' "$OUT")
[ "$_n" -eq 0 ] \\
  && check "it is absent" 0 \\
  || check "it is absent" 1
""", {"COUNTZERO": NEGATIVE}, ["COUNTZERO"]),

    ("...and that shape no longer MASKS a real negative for the same string", """
grep -q 'MASKED' "$MUT" \\
  && check "it disappears" 1 \\
  || check "it disappears" 0
_n=$(grep -c 'MASKED' "$OUT")
[ "$_n" -eq 0 ] \\
  && check "and it is absent here too" 0 \\
  || check "and it is absent here too" 1
""", {"MASKED": NEGATIVE}, ["MASKED"]),

    ("a bare positive", """
grep -q 'EMITTED' "$OUT" \\
  && check "it is emitted" 0 \\
  || check "it is emitted" 1
""", {"EMITTED": POSITIVE}, []),

    ("a bare negative", """
grep -q 'GONE' "$OUT" \\
  && check "it disappears" 1 \\
  || check "it disappears" 0
""", {"GONE": NEGATIVE}, ["GONE"]),

    ("a negative in the braced form, with a diagnostic grep inside it", """
grep -q 'CRASHED' "$A" "$B" \\
  && { echo "   it crashed:"
       grep -m1 -A2 'CRASHED' "$A" "$B" | sed 's/^/     /'
       check "it did not crash" 1; } \\
  || check "it did not crash" 0
""", {"CRASHED": NEGATIVE}, ["CRASHED"]),

    ("a pattern asserted in BOTH directions is covered, not reported", """
grep -q 'BOTH' "$MUT" \\
  && check "it disappears" 1 \\
  || check "it disappears" 0
grep -q 'BOTH' "$CTL" \\
  && check "the control emits it" 0 \\
  || check "the control emits it" 1
""", {"BOTH": None}, []),

    ("a bound subject resolves to the string the tool must emit", """
P_THING='REAL STRING'
grep -q "$P_THING" "$MUT" \\
  && check "it disappears" 1 \\
  || check "it disappears" 0
""", {"REAL STRING": NEGATIVE}, ["REAL STRING"]),

    ("a counted grep whose count is REQUIRED is a positive", """
_n=$(grep -c 'COUNTED' "$OUT")
[ "$_n" -ge 1 ] && check "there is at least one" 0
""", {"COUNTED": POSITIVE}, []),

    ("a grep with no check anywhere near it is UNCLASSIFIED, and counts as cover", """
grep 'PIPED' "$OUT" | sed 's/^/     /'
echo done
""", {"PIPED": UNCLASSIFIED}, []),

    ("two counted greps feeding ONE test are both assertions, not diagnostics", """
_a=$(grep -c 'FIRST' "$OUT")
_b=$(grep -c -- 'SECOND' "$OUT")
[ "$_a" -ge 1 ] && [ "$_b" -ge 1 ] \\
  && check "both arrived" 0 \\
  || { echo "   a=$_a b=$_b"
       check "both arrived" 1; }
""", {"FIRST": POSITIVE, "SECOND": POSITIVE}, []),

    ("a second pattern PIPED on the same line is part of the assertion, not a diagnostic", """
grep -E 'OUTER' "$OUT" | grep -- 'FRAGMENT' >/dev/null \\
  && { echo "   bad:"
       grep -E 'OUTER' "$OUT" | sed 's/^/     /'
       check "the fragment is absent" 1; } \\
  || check "the fragment is absent" 0
""", {"OUTER": NEGATIVE, "FRAGMENT": NEGATIVE}, ["FRAGMENT", "OUTER"]),

    ("a commented-out assertion is not an assertion", """
# grep -q 'COMMENTED' "$OUT" \\
#   && check "x" 1 \\
#   || check "x" 0
grep -q 'LIVE' "$OUT" \\
  && check "x" 0 \\
  || check "x" 1
""", {"LIVE": POSITIVE}, []),
]


def selftest():
    failures = []

    # main()'s DECISION, which `--selftest` did not reach until review flipped
    # its `1` to a `0` and watched the tool print a full failure report and
    # exit clean, through both the suite and the pre-commit hook.
    for name, args, want in (
        ("an enforced hit fails", (["a hit"], [], []), 1),
        ("a reported-only hit does not", ([], ["a hit"], []), 0),
        ("nothing at all passes", ([], [], []), 0),
        ("an unreadable suite fails", ([], [], ["tests/x.sh"]), 1),
        ("a pathspec that matched nothing fails", ([], [], ["<nothing>"]), 1),
    ):
        got = verdict(*args)
        if got != want:
            failures.append(f"verdict: {name}: got {got}, expected {want}")

    for name, text, expect, want_flagged in CASES:
        found = scan(text)
        for pat, pol in expect.items():
            got = set(found.get(pat, {}))
            if pol is None:
                if got != {POSITIVE, NEGATIVE}:
                    failures.append(f"{name}: {pat!r} classified {got or 'NOT FOUND'}, "
                                    f"expected both directions")
            elif got != {pol}:
                failures.append(f"{name}: {pat!r} classified {got or 'NOT FOUND'}, expected {pol}")
        got_flagged = negative_only(found)
        if got_flagged != want_flagged:
            failures.append(f"{name}: flagged {got_flagged}, expected {want_flagged}")

    # THE TWO DIRECTIONS. Neither case above can tell a scanner that flags
    # everything from one that flags the right thing, so these do.
    everything = [name for name, text, _, _ in CASES
                  if negative_only(scan(text)) and "BOTH" in text]
    if everything:
        failures.append(f"a covered pattern was flagged in: {everything}")
    blind = scan(CASES[1][1])
    if not negative_only(blind):
        failures.append("the plainest negative-only case was not flagged at all")

    for f in failures:
        print(f"  FAIL: {f}")
    print(f"negative_only selftest: {len(CASES)} case(s), {len(failures)} failure(s)")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(selftest() if "--selftest" in sys.argv else main())
