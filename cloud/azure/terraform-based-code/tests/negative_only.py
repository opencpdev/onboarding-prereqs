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

SCOPE IS THE WHOLE TREE (R-65). Every tracked suite fails this gate. R-64
shipped a two-tier scope and its own round 1 found what that shape costs -- a
list of enforced filenames is a thing that can be quietly shortened, and
shortening it turned the gate green with a planted instance still in the tree.

THERE ARE EXACTLY FOUR WAYS OUT, AND EVERY ONE IS COUNTED IN THE BANNER.
An earlier version of this docstring said the ALLOWLIST was the only one. It
was not: the PATTERN WITNESS was already in use and nothing recorded it, which
R-65's round 1 raised as a finding (F4) -- an exemption route nobody counts is
indistinguishable from a fail-open, and the sentence claiming there was only
one made the second harder to notice, not easier. They are, from strongest
cover to weakest:

  1. ALLOWLIST -- a (file, pattern) pair with a reason saying why no positive
     is POSSIBLE. The reason is a claim, held to the standard of code (R-30).
  2. The INTERPRETER/OS DIAGNOSTIC rule -- one reason, written once, applied by
     rule. A pattern qualifies only if EVERY alternative is a diagnostic this
     repo does not own; mixing one with a repo-owned string does not qualify.
  3. The PATTERN WITNESS -- deliberately the weakest, and named so it cannot be
     mistaken for a positive. Where nothing can make the tool emit a forbidden
     string, the pattern is bound once and the SAME bound pattern is asserted
     to still match a hand-written SAMPLE_ literal. It closes the typo route
     and NOTHING ELSE. For an ALTERNATION it takes ONE SAMPLE PER BRANCH: a
     single sample witnesses the branch it happens to match and leaves every
     other free to rot, which is the F3 finding of the same review.
     Per-branch only MEANS something if each sample exercises one branch. The
     suite proves that with an ABLATION CONTROL -- the same sample against the
     pattern with that branch removed, DERIVED from the bound pattern at run
     time rather than copied, so it cannot drift from its parent. A derived
     pattern does not resolve here and this tool neither sees nor counts it;
     what makes a SAMPLE_ subject a WITNESS is that the name resolves through
     `bindings()` to a hand-written literal, never the name itself.
  4. DEFERRED -- not an exemption at all but an admission: the instances are
     real and a named backlog row owns them. Bounded and self-liquidating by
     assertion; see the table.

Usage:
  python3 tests/negative_only.py [--verbose]   # gate: rc 1 on any unallowlisted
                                               # instance in any tracked suite
  python3 tests/negative_only.py --list-scanned  # the suites in scope, one per line
  python3 tests/negative_only.py --selftest    # prove THIS tool reacts
"""
import re
import subprocess
import sys
from pathlib import Path

# THERE IS NO `ENFORCED` LIST ANY MORE (R-65, operator decision 2026-11-24).
# EVERY tracked suite fails this gate; the ALLOWLIST below is the only way out.
#
# R-64 shipped a two-tier scope -- two enforced suites, the rest reported --
# and its OWN round 1 found the fail-open that shape creates: emptying the list
# turned the gate green while a planted instance was demoted to a REPORTED
# line, with the gate still exiting 0. A list of filenames is a thing that can
# be quietly shortened. This has none, so there is nothing left to shorten, and
# a suite added tomorrow is in scope the day it is written rather than silently
# exempt until somebody remembers to add it.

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

# file -> the backlog row that OWNS its instances. NOT AN ALLOWLIST ENTRY, and
# the difference is the whole reason this is a separate table with a separate
# counter and a separate line in the banner. An ALLOWLIST entry claims no
# positive is POSSIBLE. A DEFERRED entry claims nothing of the kind -- it says
# the instances are real, unclosed, and owned by a named row.
#
# THIS IS A SECOND TIER, AND A SECOND TIER IS WHAT R-64 SHIPPED AND R-65 EXISTS
# TO DELETE. It is tolerable here only because it is BOUNDED AND
# SELF-LIQUIDATING, which R-64's was not: `tests/test_r64_negative_only.sh`
# asserts this table's membership is EXACTLY these keys and that each names a
# live row, so adding a second file reddens the gate immediately, and closing
# R-66 without deleting the entry reddens it too. An unbounded version of this
# dict would be R-64's fail-open with a new name, and no comment would make
# that false.
#
# EMPTY, AND THAT IS THE POINT. R-65 parked its measured residual here -- the
# 25 instances in tests/test_o07_retained.sh -- behind an entry naming R-66.
# R-66 closed all 25 and DELETED the entry rather than re-pointing it at
# another row, because a parking space that is never vacated is an amnesty.
#
# THE RULES BELOW STILL APPLY TO ANYTHING ADDED HERE, and they are not
# decoration now that the table is empty: `--selftest` rejects an entry with
# no owning row, no instance ceiling or a reason too short to be one, and
# tests/test_r64_negative_only.sh plants exactly such an entry in a COPY and
# requires that rejection. That is what keeps the bound alive across the gap
# between one deferral and the next.
#
# PINNED ON BOTH AXES, which is the shape any future entry inherits. The first
# version pinned only MEMBERSHIP, and round 2 showed that was half a guard:
# appending a brand-new negative-only assertion to the deferred suite left the
# sweep at rc 0 and the gate at 16 passed, 0 failed. A file that can absorb
# unlimited new instances is R-64's two-tier fail-open narrowed to one file
# rather than abolished. So an entry carries a CEILING: growth reddens,
# shrinkage is free, and the ceiling is the count measured when the deferral
# was agreed.
DEFERRED = {}

# Diagnostics whose SPELLING IS OWNED BY THE INTERPRETER OR THE OS, not by this
# repo. R-64 allowlisted `Traceback` with exactly this reason -- requiring the
# tool to EMIT one would mean shipping a mutant whose only purpose is to crash,
# which proves nothing about the tool and whose wording this repo cannot change
# anyway. R-65 found twenty-odd more of the same shape once the scanner could
# read `tests/test_o07_retained.sh`, so the reason is written ONCE here and
# applied by rule, with every exemption counted and printed.
#
# A pattern is exempt only if EVERY alternative is one of these: a pattern that
# mixes a crash marker with a repo-owned string still needs cover for the
# repo-owned half.
CRASH_MARKERS = (
    r"Traceback",
    r"command not found",
    r"unbound variable",
    r"line \[0-9\]\+:",
    r"No such file( or directory)?",
    r"No such device",
    r"Permission denied",
    r"jq: error",
    r"is a directory",
    r"warning: command substitution",
    r"ignored null byte",
    r"stdin is closed",
)
_CRASH_RE = re.compile(r"^(?:%s)$" % "|".join(f"(?:{c})" for c in CRASH_MARKERS),
                       re.IGNORECASE)


def is_crash_marker(pat):
    """True when every alternative of `pat` is an interpreter/OS diagnostic."""
    parts = [a.strip() for a in re.split(r"(?<!\\)\|", pat) if a.strip()]
    return bool(parts) and all(_CRASH_RE.match(a) for a in parts)


# Suites whose ASSERTION IDIOM this scanner cannot classify at all. Listing one
# here is a claim held to the same standard as code: it must say what the idiom
# is, because the alternative -- silence -- is a suite that reads "enforced"
# while nothing in it can ever be read.
#
# THIS TABLE WAS EMPTY AND THE GATE COULD NOT FILL IT (round-2 review, finding
# 1). The blind test was `if found and classified == 0`, and the `found and`
# conjunct meant a suite with NO VISIBLE GREPS never reached it at all. Round
# 2's own SKIP rules -- the capture rule, the diagnostic-argument rule, the
# command-position rule -- are what emptied these suites of visible greps, so
# three of the four suites this item set out to un-blind left the BLIND list by
# becoming INVISIBLE rather than by becoming readable. The claim that all four
# were "taught, not exempted" was false for three of them.
#
# PROVEN, not argued. Planting `has "$OUT" "NEVER_EMITTED" && check "..." 1 ||
# check "..." 0` in `tests/test_m12_lint_policy.sh`, and the `case ... in
# *PAT*)` equivalent in `tests/test_o03_retain.sh`, left the sweep at rc 0 and
# `tests/test_r64_negative_only.sh` at 16 passed, 0 failed. Two vacuous
# assertions, both invisible, in suites the banner called enforced.
#
# So the conjunct is gone and every suite below is NAMED. The entries are an
# admission of a LIMIT, not an exemption earned: this tool reads grep-shaped
# assertions, and these suites asserted another way.
UNREADABLE_IDIOM = {
    "tests/test_m05_tasks.sh":
        "Asserts with `[[ $x == *\"PAT\"* ]]` and `case ... in *PAT*)`, not with "
        "grep. A substring match in a bracket test is the same vacuity family "
        "-- an absence branch nothing requires the tool to satisfy -- but it is "
        "a different LANGUAGE, and reading it is a scanner, not a patch.",
    "tests/test_m06_plan.sh":
        "Same idiom as tests/test_m05_tasks.sh: bracket substring tests.",
    "tests/test_m08_output.sh":
        "Same idiom as tests/test_m05_tasks.sh: bracket substring tests.",
    "tests/test_m09_tasks.sh":
        "Contains NO grep assertion at all. Its only occurrence of the word was "
        "a binary name in a `for b in ... grep ...` shim list, which this tool "
        "read as a call until the command-position rule was added.",
    "tests/test_m10_up_level.sh":
        "EVERY grep in it feeds a VARIABLE rather than an assertion: some "
        "accumulate into `_unjustified`/`_not_absent` inside a `while` loop "
        "whose verdict is a later `check` on that variable, and some are "
        "`$(grep -c ...)` counts compared by `case`. Several of the patterns "
        "carry an unexpanded loop variable (`$_res`, `$_key`), so they name no "
        "fixed string either, and its assertions are `check` calls driven by "
        "`case` statements and bracket tests. ADDED AT R-68: the suite was "
        "counted as enforced on the strength of ONE of those greps, which the "
        "chain reader scored POSITIVE from a `check` belonging to the "
        "construct after it. Reading it correctly leaves nothing readable "
        "here, which is a truer answer than the one it replaced. THE COUNTS "
        "THIS REASON USED TO CARRY ARE GONE, not corrected: round 1 of R-68's "
        "review measured one of them (`177 assertions`) as underivable by any "
        "method and the suite reporting a different figure at every gate log, "
        "and a second (`eleven lines away`) as simply false here -- it had "
        "been copied from the tests/test_n02_secrets.sh case, where it is "
        "true. An ungated number in a comment is to be deleted, not retyped "
        "(STOPPING RULE 3), and this entry is the one place whose only "
        "machine check is that the reason is long enough to be one.",
    "tests/test_m12_lint_policy.sh":
        "Routes every assertion through `has()`/`file_has()`, both of which are "
        "`[[ $1 == *\"$2\"* ]]`. Its three real greps build FIXTURES (`grep -v "
        "PAT file > tmp`) and assert nothing. Measured: 173 has/file_has "
        "assertions this tool cannot see.",
    "tests/test_o03_retain.sh":
        "Asserts with `case \"$(...)\" in *PAT*) bad ...;; *) ok ...;; esac`. Its "
        "only greps sit inside failure MESSAGES. Measured: 19 case-idiom "
        "assertions this tool cannot see.",
    "tests/test_report.sh":
        "Carries no grep assertion the scanner can resolve.",
}

_GREP_WORD = re.compile(r"\bgrep\b")

# The words that may legally precede a COMMAND. Anything else means the `grep`
# is a bare word, not a call.
_CMD_KEYWORDS = {"if", "then", "else", "elif", "while", "until", "do", "!",
                 "time", "xargs", "exec", "command", "sudo", "-exec", "eval"}


def _is_command_position(line, start):
    """Is the `grep` at column `start` actually being INVOKED?

    MEASURED DEFECT (R-65 round 2): `\bgrep\b` matched the WORD, so

        for b in rm jq yq cat bash head sed grep sleep; do

    -- a list of binaries a suite shims out -- read as a grep call with the
    arguments ` sleep`. That single phantom was the ONLY `grep` in
    `tests/test_m09_tasks.sh` and one of four in
    `tests/test_m12_lint_policy.sh`, so both suites were reported as READ BUT
    NOT UNDERSTOOD on the strength of a word in a `for` list. A scanner that
    invents a call is worse than one that misses a real one: the first teaches
    the reader to dismiss the report, which is the one failure an enumerator
    cannot survive.

    A command may open the line, or follow a separator (`|` `;` `&` `(` `{`
    backtick), or follow one of the keywords above. A preceding bare WORD means
    this is a list element, an argument, or prose.
    """
    before = line[:start].rstrip()
    if not before:
        return True
    if before[-1] in "|;&({`":
        return True
    # Walk the preceding words RIGHT TO LEFT, stepping over options. Measured:
    # `| xargs -0 grep -inH '...'` in tests/test_o07_retained.sh:1764 is a real
    # call, and taking only the LAST word found `-0` and rejected it. `-exec`
    # is itself a keyword, so it matches before the option skip can swallow it.
    for word in reversed(before.split()):
        if word in _CMD_KEYWORDS:
            return True
        if word.startswith("-"):
            continue
        return False
    return False


def _grep_calls(line):
    """-> [(column, argument-string)] for each `grep` on the line.

    THE ARGUMENTS END AT AN UNQUOTED `|`, `;` OR `&`, NOT AT THE FIRST ONE.
    This was `re.compile(r"\\bgrep\\b([^|;&]*)")`, which truncates at any pipe
    -- including one INSIDE the pattern. MEASURED at R-65:
    `grep -qE 'Not a directory\u007ccannot resolve the project directory'` resolved to
    the pattern `'Not`, an unterminated fragment that matches nothing anybody
    wrote, and two suites were reported for it. A sweep that reports a string
    its subject never contained teaches the reader to dismiss the report, which
    is the one failure an enumerator cannot survive.
    """
    out = []
    for m in _GREP_WORD.finditer(line):
        if not _is_command_position(line, m.start()):
            continue
        i = m.end()
        start = i
        quote = None
        esc = False
        depth = 0            # `$( ... )` nesting, so its `)` does not read as text
        while i < len(line):
            ch = line[i]
            if esc:
                esc = False
            elif quote == '"' and ch == "\\":
                esc = True          # `\"` inside a double-quoted pattern
            elif quote:
                if ch == quote:
                    quote = None
            elif ch in "'\"":
                quote = ch
            elif ch == "(" and i and line[i - 1] == "$":
                depth += 1
            elif ch == ")":
                if depth:
                    depth -= 1
                else:
                    break           # this `)` closes an enclosing `$( grep ... )`
            elif ch in "|;&":
                break
            i += 1
        out.append((m.start(), line[start:i]))
    return out
# -q -qE -c -E -m1 -A2 -- and so on; the pattern is the first non-option word.
_OPT = re.compile(r"^-")
_DESC = r'(?:"[^"]*"|\'[^\']*\')'
# `check "desc" 0|1` is ONE idiom of several, and reading only that one made the
# tool blind to twelve suites (R-65 round 1). MEASURED over the tracked tree
# BEFORE this was widened: 479 of 725 grep occurrences classified UNCLASSIFIED,
# and 12 suites with greps had ZERO classified -- `tests/test_o07_retained.sh`
# (201 occurrences) and `tests/test_n09_guide.sh` (88) among them. Those suites
# were nominally "enforced" while nothing in them could ever be read, which is
# worse than R-64's visible unenforced tier.
_CHECK = re.compile(r'\bcheck\s+' + _DESC + r'\s+([01])\b')
# `grep ...; check "desc" $?` -- the rc is the grep's, so the check PASSES on
# found unless an absence test intervenes.
_CHECK_RC = re.compile(r'\bcheck\s+' + _DESC + r'\s+"?\$\?"?')
# `&& ok "desc"` / `|| bad "desc"` -- tests/test_n09_guide.sh's whole idiom.
_OK = re.compile(r'\bok\s+' + _DESC)
_BAD = re.compile(r'\bbad\s+' + _DESC)
# `NAME=` and everything after it. The RHS is handed to `_resolve_rhs`, which
# reads it as the shell does rather than as one greedy quoted run. The regex it
# replaced was `^([A-Z_][A-Z0-9_]*)=(['"])(.*)\2\s*$` -- opening quote, greedy
# body, same quote at end of line -- and R-68 measured three things that shape
# gets wrong, each in a way that is SILENT:
#   * it drops a binding with a TRAILING COMMENT (`P_X='lit'   # why`), because
#     the comment sits after the closing quote;
#   * it SPANS a quote switch, so `"a""b"` resolved to `a""b` and the
#     `'"'"'` idiom resolved to a value holding four stray quote characters;
#   * it SPANS a second assignment, so `V=""; W="/dev/null"` bound V to
#     `"; W="/dev/null`, a string no suite ever greps for.
# The first makes a real pattern invisible; the other two invent a subject,
# which is the same defect pointing the other way.
_ASSIGN = re.compile(r"^([A-Z_][A-Z0-9_]*)=(.*)$")
# ANY shell assignment, not just a SCREAMING_CASE one: `_scan_hits=` is the
# measured case and it is lowercase.
_ASSIGN_ANY = re.compile(r"[A-Za-z_][A-Za-z0-9_]*=")
_ECHO_PASS = re.compile(r'\becho\s+"PASS\b')
_ECHO_FAIL = re.compile(r'\becho\s+"FAIL\b')
# `grep ... > file` / `>> file`: the stdout is being CAPTURED, so this builds a
# fixture and asserts nothing. Measured at R-65 round 2: all three greps in
# `tests/test_m12_lint_policy.sh` are `grep -v PATTERN file > tmp && mv tmp
# file`, stripping a declaration so a later run can prove lint catches its
# absence. Calling those unreadable assertions reported that suite as READ BUT
# NOT UNDERSTOOD on the strength of three lines that assert nothing at all.
_REDIRECT = re.compile(r"""(?<![0-9<>])>>?\s*("[^"]*"|'[^']*'|\S+)""")


def _is_capture(argstr):
    """Does THIS grep's own argument list redirect stdout into a file?

    Searching the rest of the LINE instead was wrong in both directions and the
    selftest caught it: in `grep -E 'OUTER' f | grep 'FRAG' >/dev/null` the
    redirect belongs to the second grep, and suppressing the first one lost a
    real assertion. The argument string already ends at the unquoted separator,
    so a redirect inside it is this grep's own.

    Discarding output is NOT capturing it -- `>/dev/null` throws the text away
    and leaves the exit status, which is exactly what an assertion reads."""
    m = _REDIRECT.search(argstr)
    if not m:
        return False
    return m.group(1).strip("\"'") not in ("/dev/null", "/dev/stderr", "/dev/stdout", "&2", "&1")
# A failure MESSAGE that re-greps the subject to show the offending line. Same
# family as the `&& { ... }` diagnostic block: it is printed BECAUSE the
# assertion already failed, so it asserts nothing of its own.
_DIAG_ARG = re.compile(r'\b(?:bad|die|fail|warn)\s+"')

POSITIVE, NEGATIVE, UNCLASSIFIED = "POSITIVE", "NEGATIVE", "UNCLASSIFIED"
# A POSITIVE whose subject is a hand-written `SAMPLE_*` literal rather than a
# real artefact. It is COVER, but it is WEAKER cover and it is counted
# separately, because an exemption nobody counts is an exemption nobody
# reviews -- which is how R-64's enforced list came to be two files.
WITNESS = "WITNESS"
# A SELFTEST EXPECTATION, not a polarity: "this pattern must not be seen at
# all". Three of the rules R-65 round 2 added -- the capture, the diagnostic
# message and the unresolved wrapper variable -- are rules about what is NOT an
# assertion, and until this existed the only expressible expectations were
# about patterns the scanner DID find. A rule that removes something needs a
# case that fails when the removal stops happening, or it is the tool's own
# vacuity family: an assertion nothing can redden.
ABSENT = "ABSENT"


def _resolve_rhs(rhs):
    r"""Read a shell assignment's right-hand side -> (value, None) | (None, why).

    THE TWO DIRECTIONS ARE A RULE, NOT A HEURISTIC (R-68 Acceptance (i)):
    a segment is resolved when the shell would resolve it to a fixed string,
    and refused when it would not, with the refusal NAMED so the residue can
    be counted instead of described.

      * single quotes     -- verbatim. The shell expands nothing inside them,
                             so `\$\{` is a determined value: a literal
                             backslash-dollar, which is exactly what an ERE
                             wants. Refusing it was the measured defect: four
                             bindings tree-wide, and `pattern_of` returns None
                             for an unresolved name, so the pattern, its
                             assertion and its witness were not reported as
                             uncovered -- they were not there at all.
      * double quotes     -- `\\`, `\"`, `\$` and `` \` `` are escapes and
                             resolve to the character; a BARE `$` or backtick
                             is an expansion and refuses the whole value.
      * anything UNQUOTED -- refused. A bare run was accepted in the first
                             version of this and the round-1 review measured
                             what that bought: about 35 of the 41 newly
                             resolving bindings, contributing ZERO patterns
                             the sweep can see, with no case able to redden
                             its removal. New surface with no evidence is the
                             thing this tool exists to object to, so the
                             branch is gone rather than tested.
      * adjacent segments -- CONCATENATE, as the shell does. `"a""b"` is `ab`
                             and `'a'"'"'b'` is `a'b`.

    A BARE `$` INSIDE SINGLE QUOTES IS REFUSED ON PURPOSE, under its own
    reason. It is determined -- the shell expands nothing there -- but in a
    grep pattern it is almost always an ERE ANCHOR (`'^foo$'`), and resolving
    those would surface a large set of patterns this row did not triage. The
    rule the operator agreed for R-68 is "strip `\$` and ask whether a `$`
    remains"; that is the rule, and the residue it leaves is COUNTED in the
    banner rather than left to be discovered.
    """
    out, i, n = [], 0, len(rhs)
    while i < n:
        ch = rhs[i]
        if ch == "'":
            j = rhs.find("'", i + 1)
            if j < 0:
                return None, "an unterminated quote"
            seg = rhs[i + 1:j]
            if "$" in seg.replace(r"\$", ""):
                return None, "a bare $ in a single-quoted value"
            out.append(seg)
            i = j + 1
        elif ch == '"':
            buf, j = [], i + 1
            while j < n and rhs[j] != '"':
                if rhs[j] == "\\" and j + 1 < n and rhs[j + 1] in '\\"$`':
                    buf.append(rhs[j + 1])
                    j += 2
                    continue
                if rhs[j] in "$`":
                    return None, "a live expansion"
                buf.append(rhs[j])
                j += 1
            if j >= n:
                return None, "an unterminated quote"
            out.append("".join(buf))
            i = j + 1
        elif ch in " \t":
            break
        elif ch in "$`":
            return None, "a live expansion"
        else:
            return None, "unquoted shell syntax"
    rest = rhs[i:].strip()
    # A TRAILING COMMENT IS NOT PART OF THE VALUE, and a `#` INSIDE the quotes
    # is not a comment. Both halves are rules: the second is what makes the
    # first safe to apply, and stripping on the first `#` seen -- the naive
    # implementation -- breaks `P='issue #42 is not fixed'` while looking
    # identical from the outside.
    if rest and not rest.startswith("#"):
        return None, "trailing shell syntax"
    if not out:
        return None, "no value at all"
    return "".join(out), None


def bindings(text, drops=None):
    """File-scope `NAME=value` assignments, so a bound subject resolves to the
    string the tool must actually emit. Without this the sweep would see
    `$P_SHOW_RC` and `$P_UNDERIVABLE` as two opaque names and learn nothing --
    which is the very indirection R-63 added.

    `drops` collects `(name, why)` for every assignment that did NOT resolve.
    It exists because the alternative is a number in prose: R-68's own row
    cell said 677 bindings were dropped for a `$`, and the figure was 709 by
    the time the row was worked. A count that is printed by the run cannot go
    stale inside its own commit; one that is retyped always does (STOPPING
    RULE 3)."""
    out = {}
    for line in text.split("\n"):
        s = line.strip()
        if s.startswith("#"):
            continue
        m = _ASSIGN.match(s)
        if not m:
            continue
        val, why = _resolve_rhs(m.group(2))
        if why is None:
            out[m.group(1)] = val
        elif drops is not None:
            drops.append((m.group(1), why))
    return out


def _tokens(argstr):
    """Split a grep argument string into words, keeping quoted runs whole."""
    return re.findall(r"""'[^']*'|"(?:\\.|[^"\\])*"|\S+""", argstr)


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
        m = re.fullmatch(r"\$\{?([A-Za-z_][A-Za-z0-9_]*|[0-9]+)\}?", raw)
        if m:
            # An unresolved WHOLE-variable pattern names no string, so it is
            # not a subject. `"$pattern"` inside an assertion wrapper is the
            # measured case: reading it as the literal pattern `$pattern`
            # invented a subject no suite ever greps for. The wrapper's real
            # subjects come from its CALL SITES -- see wrappers().
            #
            # POSITIONALS TOO (`"$5"`). `tests/test_o08_golden.sh`'s CASE 19
            # helper takes a mutation-site anchor as its fifth argument, and
            # this sweep reported the literal string `$5` as a negative-only
            # assertion in three places -- a pattern no suite ever greps for,
            # which is the report-you-learn-to-dismiss failure. Its real
            # anchors need no cover from here: line 3326 of that suite already
            # refuses any anchor that `matches nothing in approve.sh`, which is
            # a stronger positive than anything this tool could ask for.
            return binds.get(m.group(1))
        return raw
    return None


def subject_of(argstr):
    """The SECOND non-option token: what the grep reads. `$SAMPLE_X` there
    means the assertion is a pattern witness, not a reading of a real run.

    A REDIRECTION OPERATOR IS NOT THE SUBJECT, and skipping it is not cosmetic.
    `grep -qE "$P" <<< "$SAMPLE_X"` resolved to the literal `<<<`, which does
    not match the SAMPLE_ prefix test, so a HERE-STRING witness was scored a full
    POSITIVE and escaped the WITNESS tier entirely. Measured at round 2: four
    patterns, THREE OF THEM CLOSED BY THIS VERY ITEM -- the banner said 17
    witnesses where the derived figure was 21. That is F4's defect, an
    exemption route nobody counts, recurring inside the fix for F3.
    """
    seen = 0
    for tok in _tokens(argstr):
        if tok == "--" or _OPT.match(tok):
            continue
        # ...and STRIP a leading redirection operator rather than matching the
        # whole token. `<<<"$SAMPLE_X"` carries no space, so `_tokens` returns
        # it as ONE word and an operator-equality test misses it -- which left
        # the fourth of the four measured here-string witnesses still scored a
        # full POSITIVE after the first attempt at this fix. Measured, not
        # assumed: the witness count went 17 -> 20 -> 21.
        for _op in ("<<<", "<<", "<"):
            if tok.startswith(_op):
                tok = tok[len(_op):]
                break
        if not tok:
            continue
        seen += 1
        if seen == 2:
            raw = tok
            if raw[:1] in "'\"" and raw[-1:] == raw[:1]:
                raw = raw[1:-1]
            return raw
    return None


# An absence can also be written as a COUNT: `_n=$(grep -c X f)` and then a
# test for zero. The `check` in that branch is a 0 -- it PASSES on absence --
# so reading the check alone calls it a positive and, worse, masks a genuine
# negative for the same string. Review measured exactly that. The condition is
# what says which it is.
_ABSENCE_TEST = re.compile(r"-eq\s+0\b|-lt\s+1\b|^\s*!\s*grep\b"
                           r"|\$\?\s+-ne\s+0\b")
# THE PREDICATE-HELPER IDIOM: `grep PATTERN "$1" || return 1`. The string must
# be PRESENT or the helper fails its caller, so this is a positive -- and a
# strong one, since the caller treats a 1 as "this mutant was not built".
#
# `|| return` used to sit in _ABSENCE_TEST above, which read it as the exact
# OPPOSITE. It was never reached there, because the construct carries no
# `check`/`ok`/`bad` token for _branch_verdict to find, so the whole
# construct classified UNCLASSIFIED and the misreading stayed invisible.
# MEASURED at R-65 round 2: that left all 20 grep patterns in
# `tests/test_o08_golden.sh` unclassified, a blindness that was itself hidden
# because the one pattern the tool DID classify there was `$5` -- a positional
# parameter it had mistaken for a string. Two defects, each concealing the
# other, in the suite with the second-most greps in the tree.
#
# WHAT THIS RULE DID NOT DO, since the paragraph above reads as if it did: it
# did not make that suite READABLE. Re-measured after the fix, 20 of its 23
# grep occurrences are still UNCLASSIFIED; the suite clears the blind gate on
# the strength of 3 classified greps. Clearing a gate is not the same as being
# understood, and the difference is exactly what round 2 was convened to find.
_PRED_REQUIRE = re.compile(r"\|\|\s*return\b")
_PRED_REFUSE = re.compile(r"&&\s*return\b")


def _branch_verdict(text):
    """-> POSITIVE / NEGATIVE / None, from whichever pass-or-fail token the
    branch carries. One place, so a new idiom is taught once."""
    m = _CHECK.search(text)
    if m:
        return NEGATIVE if m.group(1) == "1" else POSITIVE
    if _OK.search(text):
        return POSITIVE
    if _BAD.search(text):
        return NEGATIVE
    # `echo "PASS: $desc"` / `echo "FAIL: ..."` -- the idiom INSIDE an
    # assertion wrapper, where the pass/fail token is printed rather than
    # delegated to `check`. tests/test_backend.sh's `grep_check` is written
    # this way, and reading it is what makes that suite classifiable at all.
    if _ECHO_PASS.search(text):
        return POSITIVE
    if _ECHO_FAIL.search(text):
        return NEGATIVE
    return None


def _predicate(lines, i):
    """`grep PATTERN "$1" || return 1` -> (POSITIVE, last line), or None.

    READ ON THE GREP'S OWN LOGICAL LINE ONLY. A `return` three lines down
    belongs to a later test, and crediting it would be cover invented out of
    proximity -- which is the same mistake as reading a `check`'s description
    as its expected value.

    THE ASSUMPTION, STATED BECAUSE IT IS NOT CHECKED (round-2 review, finding
    5): crediting this as a POSITIVE assumes the CALLER requires the helper to
    succeed. Nothing here verifies that. If a helper's non-zero return were
    ignored, the string would not actually be required and this would be cover
    that is not there. Measured at round 2: the rule fires 3 times, all in
    tests/test_o08_golden.sh, all sound on inspection, and it is the sole
    positive cover for NO pattern that also carries a NEGATIVE -- so nothing
    is currently hidden by it. That is a measurement, not a guarantee, and it
    is written down rather than assumed because the next helper may differ."""
    own = lines[i]
    j = i
    while j + 1 < len(lines) and lines[j].rstrip().endswith("\\"):
        j += 1
        own += " " + lines[j].strip()
    if _PRED_REQUIRE.search(own):
        return (NEGATIVE if _ABSENCE_TEST.search(own.split("||")[0]) else POSITIVE), j
    if _PRED_REFUSE.search(own):
        return (POSITIVE if _ABSENCE_TEST.search(own.split("&&")[0]) else NEGATIVE), j
    return None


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
    # AN ASSIGNMENT BRANCH IS NOT A VERDICT (R-68). The reader below walks
    # forward to the first `||` within fourteen lines. A grep whose `&&`
    # branch is an ASSIGNMENT carries no verdict token of its own, so that
    # walk ran on until it met some LATER construct's `||` and took that
    # construct's `check` as this grep's verdict. Measured in
    # tests/test_n02_secrets.sh once R-68 made `_CS_RE` resolvable: the
    # implementation grep on line 289 was scored POSITIVE by the `check` on
    # line 300, eleven lines away and past the end of the enclosing function.
    # A spurious POSITIVE is the dangerous direction -- it is COVER, so it
    # would keep a real negative-only pattern off the report.
    #
    # The grep's OWN logical command is delimited first: backslash
    # continuations, plus brace depth for the `&& { ... }` diagnostic form,
    # which spans plain unbackslashed lines. The opposite direction -- a
    # branch that DOES carry a verdict is still read as one -- is what every
    # other case in CASES exercises.
    #
    # DELIBERATELY NARROWER THAN THE DEFECT, and this is a scope decision, not
    # an oversight. Delimiting EVERY chain to its own command is the general
    # fix; measured over the tracked tree it reclassifies 20 sites, turns
    # tests/test_m10_up_level.sh blind and surfaces SIX negative-only
    # instances in five suites that the old reader had been crediting with a
    # `check` belonging to something else. Those are real and R-69 owns them
    # -- the same reason R-68 was split out of R-66 rather than folded in.
    own_end, depth = i, 0
    for n, line in enumerate(lines[i:i + 14]):
        own_end = i + n
        for _col, _ch in _brace_events(line):
            depth += 1 if _ch == "{" else -1
        depth = max(depth, 0)
        if depth == 0 and not line.rstrip().endswith("\\"):
            break
    own = "\n".join(lines[i:own_end + 1])
    m_own = re.search(r"&&", own)
    if m_own:
        branch = own[m_own.end():]
        if _ASSIGN_ANY.match(branch.strip()) and not _branch_verdict(branch):
            return UNCLASSIFIED, own_end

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
        verdict = _branch_verdict(branch)
        if not verdict:
            # `grep X f && return 1` has no check/ok/bad token, so the chain
            # reader finds nothing and used to give up here -- which is how the
            # `&&` half of the predicate idiom stayed invisible while the `||`
            # half worked.
            pred = _predicate(lines, i)
            if pred:
                return pred
        if verdict:
            # ...unless the CONDITION is itself an absence test, in which case a
            # passing check means the string was NOT there.
            if _ABSENCE_TEST.search(text[:m_and.start()]):
                verdict = POSITIVE if verdict == NEGATIVE else NEGATIVE
            return verdict, end
        return UNCLASSIFIED, end

    # `if grep -q X f; then check "..." N`
    if re.search(r"\bif\b", lines[i]):
        for n, line in enumerate(lines[i:i + 14]):
            v = _branch_verdict(line)
            if v:
                return v, i + n
            if re.match(r"\s*(fi|else)\b", line):
                break

    # `grep ...; [ $? -ne 0 ]; check "..." $?` -- a SEQUENCE, not a chain. The
    # rc flows from the grep, so the check passes on FOUND unless an absence
    # test sits between them.
    for n, line in enumerate(lines[i:i + 3]):
        if _CHECK_RC.search(line):
            head = "\n".join(lines[i:i + n + 1])
            head = head[:_CHECK_RC.search(head).start()] if _CHECK_RC.search(head) else head
            return (NEGATIVE if _ABSENCE_TEST.search(head) else POSITIVE), i + n
        if n and re.search(r"\bgrep\b", line):
            break        # the next assertion has started

    return _predicate(lines, i) or (UNCLASSIFIED, end)


def _mask_expansions(line):
    """`${VAR}` with its braces blanked, POSITIONS PRESERVED. A `${...}` is an
    expansion, not a block, and counting it would leave the brace stack
    permanently open; the blanking keeps every other offset where it was so a
    grep's position can still be compared against a brace's."""
    return re.sub(r"\$\{[^}]*\}", lambda m: " " * len(m.group(0)), line)


_DIAG_OPEN = re.compile(r"(?:&&|\|\|)\s*$")


def _brace_events(line):
    """-> [(column, '{' or '}')] over the expansion-masked line, SKIPPING
    braces inside quotes.

    An awk or jq program is a quoted argument full of `{`. Counting those left
    the stack globally unbalanced -- MEASURED at R-65 round 1: residual depth 17
    in `tests/test_r41_split.sh`, 4 in `tests/test_o07_retained.sh`, underflows
    in eight more. Harmless while every residual entry was a non-diagnostic
    brace, but one in-string `{` after a `&& {` would have suppressed every
    grep to the end of that file, silently."""
    bare = _mask_expansions(line)
    out = []
    quote = None
    esc = False
    for i, ch in enumerate(bare):
        if esc:
            esc = False
            continue
        if quote == '"' and ch == "\\":
            esc = True
            continue
        if quote:
            if ch == quote:
                quote = None
        elif ch in "'\"":
            quote = ch
        elif ch in "{}":
            out.append((i, ch))
    return out


_FUNC_OPEN = re.compile(r"^\s*([A-Za-z_][A-Za-z0-9_]*)\s*\(\)\s*\{")
_LOCAL_POS = re.compile(r"\b([A-Za-z_][A-Za-z0-9_]*)=\"\$([0-9]+)\"")


def wrappers(text):
    """-> {function name: (argument index, polarity)} for ASSERTION WRAPPERS.

    THE IDIOM, and why reading it is worth the machinery. A suite may route
    every one of its assertions through one helper:

        grep_check() {
          local desc="$1" pattern="$2" file="$3"
          if grep -qi "$pattern" "$file"; then echo "PASS: $desc"; ...
          else echo "FAIL: $desc ..."; ...
        }
        grep_check "init(local) rewrites the backend" 'backend "local" {}' backend.tf

    Line-locally there is exactly ONE grep in the file and its pattern is
    `$pattern`, which resolves to nothing. That is how `tests/test_backend.sh`
    came to be reported as READ BUT NOT UNDERSTOOD while carrying eight real
    assertions whose patterns nothing checked. Reporting it as unreadable is
    honest; reading it is better.

    THE RULE IS DELIBERATELY NARROW -- exactly one grep in the body, its
    pattern a local bound straight from a positional, and a branch verdict the
    ordinary rules can already read. Anything looser would mean guessing which
    argument of an arbitrary helper is a pattern, and a scanner that invents a
    subject is worse than one that admits it cannot see.
    """
    out = {}
    lines = text.split("\n")
    i = 0
    while i < len(lines):
        m = _FUNC_OPEN.match(lines[i])
        if not m:
            i += 1
            continue
        depth, body, j = 0, [], i
        while j < len(lines):
            for _col, ch in _brace_events(lines[j]):
                depth += 1 if ch == "{" else -1
            body.append(lines[j])
            if depth <= 0 and j > i:
                break
            j += 1
        pos = {}
        for line in body:
            for name, idx in _LOCAL_POS.findall(line):
                pos[name] = int(idx)
        calls = [(n, args) for n, line in enumerate(body)
                 for _c, args in _grep_calls(line)]
        if len(calls) == 1:
            n, args = calls[0]
            toks = [t for t in _tokens(args) if not _OPT.match(t)]
            if toks:
                raw = toks[0].strip("\"'")
                var = raw[1:].strip("{}") if raw.startswith("$") else None
                if var in pos:
                    verdict, _end = polarity(body, n)
                    if verdict in (POSITIVE, NEGATIVE):
                        out[m.group(1)] = (pos[var], verdict)
        i = j + 1
    return out


def wrapper_calls(line, wraps):
    """-> [(pattern, polarity)] for each call to a known assertion wrapper."""
    out = []
    for name, (idx, verdict) in wraps.items():
        for m in re.finditer(r"(?<![A-Za-z0-9_])" + re.escape(name) + r"\s", line):
            if not _is_command_position(line, m.start()):
                continue
            toks = _tokens(line[m.end():])
            if len(toks) >= idx:
                tok = toks[idx - 1]
                if tok[:1] in "'\"" and tok[-1:] == tok[:1]:
                    tok = tok[1:-1]
                if tok and "$" not in tok:
                    out.append((tok, verdict))
    return out


_CHECK_EQ = re.compile(
    r"\bcheck\s+(?:\"[^\"]*\"|'[^']*')\s+(.+?)\s+(\"[^\"]*\"|'[^']*')\s*$")


def _compared_to_literal(lines, i, pat):
    """Is this grep's output COMPARED AGAINST A LITERAL that contains `pat`?

        check "CASE 12c: in that order -- plan BEFORE up" \
          "$(grep -n 'DELEGATED' "$CALL_LOG" | sed -n '1p' | cut -d: -f2-)" \
          "DELEGATED plan.sh"

    That is a POSITIVE and a strong one: if `DELEGATED` is never emitted the
    substitution is empty, the comparison fails, and the case reddens. Nothing
    here is optional, which is the whole definition of cover.

    THE THIRD ARGUMENT IS THE ONLY ONE READ, and that restriction is the point.
    A `check`'s FIRST argument is its description, and descriptions routinely
    quote the very string under test -- treating one as the expected value
    would manufacture cover out of prose, which is the family this tool exists
    to find, committed by the tool itself.
    """
    # THE LOGICAL LINE ONLY. Joining a fixed window instead ran past the
    # construct's end and anchored `$` on the NEXT assertion's description --
    # cover manufactured from an unrelated line, three lines away.
    start = i
    while start > 0 and lines[start - 1].rstrip().endswith("\\"):
        start -= 1
    end = i
    while end + 1 < len(lines) and lines[end].rstrip().endswith("\\"):
        end += 1
    blob = " ".join(l.rstrip().rstrip("\\").strip() for l in lines[start:end + 1])
    m = _CHECK_EQ.search(blob)
    if not m or "grep" not in m.group(1):
        return False
    return pat in m.group(2).strip("\"'")


def scan(text):
    """-> {pattern: {polarity: [line numbers]}}. Pure, so --selftest needs no
    real files.

    A grep inside a `&& { ... }` block is the construct's FAILURE DIAGNOSTIC,
    not an assertion of its own: the braced form prints the offending lines by
    grepping for the same string again. Counting those as occurrences made
    every braced negative look covered.

    **ONLY THAT BLOCK IS SKIPPED, and the distinction cost this tool a third of
    the tree.** The first version skipped every grep at brace depth greater
    than zero, which also hid every grep inside a shell FUNCTION BODY --
    MEASURED 2026-11-24 over the tracked suites: 230 of 699 non-comment grep
    lines were invisible, `tests/test_n04_ordering.sh` contributing all 16 of
    its own. That is worse than a miss in both directions at once: a suite can
    read CLEAN because nothing in it was ever read, and a pattern can be
    REPORTED as negative-only while the occurrence that covers it sits in a
    helper. MEASURED, because the first version of this sentence asserted the
    cover was a POSITIVE and it is not: `'^-target='` in
    `tests/test_m07_up.sh` resolves to {UNCLASSIFIED: [1561], NEGATIVE: [1654,
    1698]} -- line 1561 is a grep in a pipeline feeding a variable that an
    `if` later compares, which this scanner cannot read either way, so the
    pattern is covered by the UNCLASSIFIED rule rather than by anything that
    requires the string to be emitted. Both halves of that distinction matter:
    the brace fix is what makes 1561 VISIBLE, and visibility alone is not
    cover. So the stack records WHY each brace opened, and only a diagnostic
    one suppresses.
    """
    binds = bindings(text)
    wraps = wrappers(text)
    lines = text.split("\n")
    found = {}
    stack = []          # one bool per open brace: True if it opened a diagnostic
    for i, line in enumerate(lines):
        if line.strip().startswith("#"):
            continue
        for pat, verdict in wrapper_calls(line, wraps):
            found.setdefault(pat, {}).setdefault(verdict, []).append(i + 1)
        bare = _mask_expansions(line)
        events = [(col, ch, None) for col, ch in _brace_events(line)]
        events += [(col, "grep", args) for col, args in _grep_calls(line)]
        events.sort(key=lambda e: e[0])
        for col, kind, payload in events:
            if kind == "{":
                stack.append(bool(_DIAG_OPEN.search(bare[:col].rstrip() + "")))
            elif kind == "}":
                if stack:
                    stack.pop()
            else:
                if any(stack):
                    continue    # inside a `&& { ... }` diagnostic, not an assertion
                if _DIAG_ARG.search(bare[:col]):
                    continue    # inside a failure MESSAGE, printed after the fact
                if _is_capture(payload):
                    continue    # output captured to a file: a fixture, not an assertion
                pat = pattern_of(payload, binds)
                if not pat:
                    continue
                verdict, _end = polarity(lines, i)
                if verdict == UNCLASSIFIED and _compared_to_literal(lines, i, pat):
                    verdict = POSITIVE
                subj = subject_of(payload) or ""
                # A SAMPLE_ SUBJECT IS ONLY A WITNESS IF IT RESOLVES TO A
                # HAND-WRITTEN LITERAL. Round-1 review of R-66, finding 3: this
                # was keyed on the variable NAME alone, so any subject spelt
                # SAMPLE_* was treated as apparatus. Measured: the ONE entry
                # the tier held tree-wide was tests/test_r45_shell_surface.sh's
                # `$SAMPLE_OUT`, a FILE that `ns_run ... > "$SAMPLE_OUT"` fills
                # with real tool output -- a real assertion, relabelled as
                # apparatus by its name. `bindings()` admits a value only
                # when the SHELL would resolve it to a fixed string with no
                # expansion -- single-quoted, double-quoted or concatenated --
                # so requiring the name to resolve there is exactly the
                # "hand-written literal" test the comment always claimed to
                # make. THIS SENTENCE USED TO SAY "only a single-quoted value",
                # which R-68 made false by teaching the parser the other two
                # forms; round 1 of its review caught the staleness. The
                # guarantee itself is intact and was re-measured then: no
                # SAMPLE_ binding changed, and `SAMPLE_OUT` -- the file that
                # real tool output is written to -- still does not resolve.
                m_sample = re.fullmatch(r"\$\{?(SAMPLE_[A-Za-z0-9_]*)\}?", subj)
                if verdict == POSITIVE and m_sample and m_sample.group(1) in binds:
                    verdict = WITNESS
                found.setdefault(pat, {}).setdefault(verdict, []).append(i + 1)
    return found


def uncovered_by_unclassified(found):
    """Patterns kept off the hit list ONLY by a line the tool could not read.

    THE FIFTH EXEMPTION ROUTE, and it was uncounted until round 2 found it.
    `negative_only()` treats an UNCLASSIFIED occurrence as cover, deliberately
    and conservatively -- it refuses to call something a defect on the strength
    of a line it could not read. But that is still an exemption, and the
    Acceptance says every exemption is counted and printed. A route nobody
    counts is indistinguishable from a fail-open: that is exactly finding F4,
    and this is the same defect one table further down.

    Measured at round 2: 2 patterns. Among them `'^-target='` in
    tests/test_m07_up.sh, whose "positive at line 1561" this item had already
    had to correct once (F5) -- 1561 is UNCLASSIFIED, so the pattern sits here
    and not under any positive.
    """
    return sorted(p for p, pol in found.items()
                  if set(pol) == {NEGATIVE, UNCLASSIFIED})


def negative_only(found):
    """Patterns asserted ONLY by a failing found-branch. An UNCLASSIFIED
    occurrence COUNTS AS COVER and keeps a pattern off this list: the tool
    refuses to call something a defect on the strength of a line it could not
    read. That is the conservative direction -- it under-reports rather than
    producing a list the reader learns to dismiss."""
    return sorted(p for p, pol in found.items() if set(pol) == {NEGATIVE})


def witnessed(found):
    """Patterns whose ONLY cover is a pattern witness -- real, but weaker, and
    therefore counted and printed rather than left to be discovered."""
    return sorted(p for p, pol in found.items()
                  if WITNESS in pol and POSITIVE not in pol)


def verdict(hits, unreadable, blind=(), over=()):
    """-> exit status. Pure, so --selftest can drive it.

    Factored out because `main()` had NO standing coverage: `--selftest` drove
    the scanner and nothing else, so review flipped this `1` to a `0` and the
    tool printed its whole failure report and exited CLEAN, through the suite
    and the pre-commit hook alike, both of which read only the status.

    `blind` is round 1's finding: a suite the scanner READ but could not
    CLASSIFY is not a clean suite, it is an unanswered question, and
    CLAUDE.md's rule for a log with no success marker applies -- "I cannot
    tell", never "it succeeded". Twelve suites were in that state while the
    banner said every suite was enforced.

    It took TWO arguments as of R-65, not three. The dropped one was
    `reported_hits`, the tier that did not count -- and dropping it from the
    signature is deliberate: a tier that cannot fail cannot be passed by
    accident either.
    """
    return 1 if (hits or unreadable or blind or over) else 0


def _runner_suites():
    """What `scripts/test.sh` actually runs: `tests/test_*.sh`, tracked or not.
    Scope is `git ls-files tests/*.sh`, so an UNTRACKED suite would be run by
    the pipeline and never read by this gate while the banner claimed
    otherwise. Measured at R-65: the two sets are equal today, 34 and 34 --
    which is exactly why the difference has to be checked rather than assumed."""
    return sorted(str(q) for q in Path("tests").glob("test_*.sh"))


def tracked_suites():
    out = subprocess.run(["git", "ls-files", "tests/*.sh"],
                         capture_output=True, text=True, check=True).stdout
    return sorted(p for p in out.split("\n") if p.strip())


def main():
    verbose = "--verbose" in sys.argv
    hits, unreadable, allowed, crashes, weak = [], [], [], [], []
    deferred, unread, uncover = [], [], []
    enforced = []
    blind = []
    # (name, why) for every assignment that did NOT resolve to a fixed string.
    # R-68 Acceptance (iii): the residue is DERIVED BY THE RUN, never retyped.
    # The row's own cell said 677 and the tree held 709 two days later.
    bind_drops = []
    scanned = tracked_suites()

    if "--list-scanned" in sys.argv:
        for path in scanned:
            print(path)
        return 0

    for path in scanned:
        try:
            text = Path(path).read_text()
        except (OSError, UnicodeDecodeError) as exc:
            print(f"negative_only: COULD NOT READ {path} ({exc})")
            unreadable.append(path)
            continue
        found = scan(text)
        bindings(text, drops=bind_drops)        # accounting only

        classified = sum(len(v) for pol in found.values()
                         for k, v in pol.items() if k != UNCLASSIFIED)
        # NO `found and` CONJUNCT. A suite with zero VISIBLE greps is the
        # worst case of this defect, not the exempt one: it is a file whose
        # every assertion is written in an idiom this tool cannot read, and
        # the old condition let exactly those through silently.
        if classified == 0:
            if path in UNREADABLE_IDIOM:
                unread.append(path)
            else:
                blind.append(path)
        else:
            # ENFORCED MEANS READ. A suite whose every assertion is invisible
            # to this tool is not enforced by it, and counting it as enforced
            # is the precise overstatement round 2 found: the banner said
            # "34 of 34" while two planted vacuous assertions sat in suites it
            # had never been able to read.
            enforced.append(path)

        for pat in witnessed(found):
            weak.append(f"{path}: {pat!r}")
        for pat in uncovered_by_unclassified(found):
            uncover.append(f"{path}: {pat!r}")
        for pat in negative_only(found):
            if (path, pat) in ALLOWLIST:
                allowed.append((path, pat))
                if verbose:
                    print(f"  allowed  {path}: {pat!r}\n           {ALLOWLIST[(path, pat)]}")
                continue
            if is_crash_marker(pat):
                crashes.append(f"{path}: {pat!r}")
                continue
            where = ", ".join(str(n) for n in found[pat][NEGATIVE])
            if path in DEFERRED:
                deferred.append(f"{path}:{where}: {pat!r}")
                continue
            hits.append(f"{path}:{where}: {pat!r}")

    # THE INVENTORY, PRINTED EVERY RUN, AND EVERY FIGURE IN IT DERIVED.
    #
    # It used to print the literal `ALL OF THEM`. Round 1 of R-65's review broke
    # that in one token: narrowing the pathspec to exclude a suite left the
    # banner, the gate AND the suite that checks the banner all green with a
    # planted instance in the tree. A sentence that stays true after the thing
    # it describes shrinks is not a check. `enforcing N of M` is counted inside
    # the loop, so N moves when the loop stops visiting a file.
    print(f"negative_only: scanned {len(scanned)} tracked tests/*.sh; "
          f"enforcing {len(enforced)} of {len(scanned)}; "
          f"{len(unread)} assert in an idiom this tool cannot read; "
          f"{len(allowed)} allowlisted, {len(crashes)} interpreter diagnostic(s), "
          f"{len(weak)} covered by a pattern witness only, "
          f"{len(uncover)} covered only by a line that could not be classified, "
          f"{len(deferred)} deferred to another row")
    # THE REFUSED BINDINGS, BY REASON. A pattern this tool cannot resolve is
    # not reported as uncovered -- it is not reported at all -- so the size of
    # that blind spot belongs in the banner beside the counts that are.
    if bind_drops:
        by_reason = {}
        for _name, why in bind_drops:
            by_reason[why] = by_reason.get(why, 0) + 1
        print(f"negative_only: {len(bind_drops)} assignment(s) name no fixed "
              f"string, so no pattern of theirs is read: "
              + ", ".join(f"{n} {w}" for w, n in
                          sorted(by_reason.items(), key=lambda kv: (-kv[1], kv[0]))))
    if unread:
        print("negative_only: NOT ENFORCED -- these suites assert in an idiom "
              "this tool does not read, so it can prove NOTHING about them and "
              "says so rather than counting them as clean:")
        for u in unread:
            print(f"  {u}  ->  {UNREADABLE_IDIOM[u]}")
    if not scanned:
        print("negative_only: NO SUITE WAS READ AT ALL, which is not a clean tree.")
        unreadable.append("<the tracked-suite pathspec matched nothing>")

    stray = sorted(set(_runner_suites()) - set(scanned))
    if stray:
        print("negative_only: these suites the runner RUNS are not tracked, so "
              "this gate never read them:")
        for t in stray:
            print(f"  {t}")
        unreadable.extend(stray)

    if verbose:
        for c in crashes:
            print(f"  interpreter diagnostic (exempt by rule): {c}")
        for w in weak:
            print(f"  pattern witness only: {w}")
        for u in uncover:
            print(f"  covered only by an UNCLASSIFIED line: {u}")

    # THE CEILING IS A GATE, NOT A NOTE. Over it, the run FAILS.
    over = []
    for f in sorted(DEFERRED):
        n_here = len([d for d in deferred if d.startswith(f + ":")])
        if n_here > DEFERRED[f]["max"]:
            over.append(f"{f}: {n_here} deferred instances, ceiling is "
                        f"{DEFERRED[f]['max']} -- a deferral is a parking space, "
                        f"not an amnesty: close them under {DEFERRED[f]['row']} "
                        f"or raise the ceiling deliberately and say why")
    if over:
        print("negative_only: A DEFERRAL HAS GROWN PAST ITS CEILING:")
        for o in over:
            print(f"  {o}")

    if deferred:
        print("negative_only: DEFERRED -- these are REAL, UNCLOSED instances "
              "that a named backlog row owns. This is a second tier and it is "
              "printed every run so nobody has to go looking for it:")
        for f in sorted(DEFERRED):
            d = DEFERRED[f]
            print(f"  {f}  ->  {d['row']} (ceiling {d['max']}) -- {d['why']}")
        for d in deferred:
            print(f"    {d}")

    if blind:
        print("negative_only: READ BUT NOT UNDERSTOOD -- every grep in these "
              "suites classified UNCLASSIFIED, so 'enforced' means nothing for "
              "them and this gate must not pretend otherwise:")
        for b in blind:
            print(f"  {b}")
        print("Teach polarity() the idiom, or record the suite in "
              "UNREADABLE_IDIOM with a reason.")

    if hits:
        print("negative_only: NOTHING REQUIRES THE TOOL UNDER TEST TO EMIT THESE,")
        print("so each assertion below passes against any output that lacks the string:")
        for h in hits:
            print(f"  {h}")
        print("\nGive each a POSITIVE that requires the string to be emitted -- a real")
        print("run, or a control mutant built to print it -- or add it to ALLOWLIST")
        print("with a reason that says why no positive is possible.")
    elif not blind and not unreadable:
        print("negative_only: every asserted string is required by something. OK")
    return verdict(hits, unreadable, blind, over)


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

    # THE THREE BELOW ARE R-65's, and they are the reason this tool can be
    # trusted tree-wide. Until the brace rule learned WHY a brace opened, every
    # grep in a helper was invisible: the first of these failed, the second
    # falsely flagged, and the third is the one that must keep working.
    ("a grep inside a FUNCTION BODY is read, not skipped", """
_helper() {
  grep -q 'INFUNC' "$1" \\
    && check "it disappears" 1 \\
    || check "it disappears" 0
}
""", {"INFUNC": NEGATIVE}, ["INFUNC"]),

    ("...and a POSITIVE inside a function body COVERS a negative outside it", """
_covers() {
  grep -q 'HELPED' "$2" \\
    && check "the control emits it" 0 \\
    || check "the control emits it" 1
}
grep -q 'HELPED' "$MUT" \\
  && check "it disappears" 1 \\
  || check "it disappears" 0
""", {"HELPED": None}, []),

    ("a diagnostic nested INSIDE a function body still suppresses, and only itself", """
_fn() {
  grep -q 'NESTED' "$A" \\
    && { echo "   bad:"
         grep -m1 'NESTED' "$A" | sed 's/^/     /'
         check "it is absent" 1; } \\
    || check "it is absent" 0
}
""", {"NESTED": NEGATIVE}, ["NESTED"]),

    ("an ALTERNATION in the pattern is not two commands", """
grep -qE 'ALPHA|BETA' "$OUT" \\
  && check "neither appears" 1 \\
  || check "neither appears" 0
""", {"ALPHA|BETA": NEGATIVE}, ["ALPHA|BETA"]),

    # R-65 ROUND 2. Each of these is a shape the round-1 review proved the
    # scanner got wrong, or a category it accepted without saying so.
    ("the `grep ...; [ $? -ne 0 ]; check \"...\" $?` SEQUENCE is read", """
grep -q 'SEQNEG' <<< "$OUT"; [ $? -ne 0 ]; check "the planted string is absent" $?
""", {"SEQNEG": NEGATIVE}, ["SEQNEG"]),

    ("...and the same sequence WITHOUT the absence test is a positive", """
grep -q 'SEQPOS' <<< "$OUT"; check "it is emitted" $?
""", {"SEQPOS": POSITIVE}, []),

    ("the `&& ok` / `|| bad` idiom is read", """
grep -qF 'OKBAD' <<< "$OUT" \\
  && bad "it must not appear" \\
  || ok "it must not appear"
""", {"OKBAD": NEGATIVE}, ["OKBAD"]),

    ("a SAMPLE_ subject is a WITNESS, not a positive -- weaker cover, counted", """
P_FORBIDDEN='MUST NOT APPEAR'
SAMPLE_FORBIDDEN='a line that MUST NOT APPEAR anywhere'
grep -q "$P_FORBIDDEN" <<< "$OUT" \\
  && check "it is absent" 1 \\
  || check "it is absent" 0
grep -q "$P_FORBIDDEN" <<< "$SAMPLE_FORBIDDEN" \\
  && check "and the pattern still matches what it forbids" 0 \\
  || check "and the pattern still matches what it forbids" 1
""", {"MUST NOT APPEAR": None}, []),

    # BOTH DIRECTIONS of the literal-binding requirement. The name alone is
    # not enough, and a case for only the accepting direction would be passed
    # by a rule that accepts everything -- which is what it replaced.
    ("a SAMPLE_ subject that is NOT a bound literal stays a full positive", """
SAMPLE_REAL_OUT="$(mktemp)"
run_the_tool > "$SAMPLE_REAL_OUT"
grep -q 'DERIVED' <<< "$OUT" \\
  && check "it is absent" 1 \\
  || check "it is absent" 0
grep -q 'DERIVED' < "$SAMPLE_REAL_OUT" \\
  && check "and the real run emits it" 0 \\
  || check "and the real run emits it" 1
""", {"DERIVED": {POSITIVE, NEGATIVE}}, []),

    ("...while one that IS a bound literal is only a WITNESS", """
P_LIT='DERIVED2'
SAMPLE_LIT='a line carrying DERIVED2 in it'
grep -q "$P_LIT" <<< "$OUT" \\
  && check "it is absent" 1 \\
  || check "it is absent" 0
grep -q "$P_LIT" <<< "$SAMPLE_LIT" \\
  && check "and the pattern still matches what it forbids" 0 \\
  || check "and the pattern still matches what it forbids" 1
""", {"DERIVED2": {WITNESS, NEGATIVE}}, []),

    ("a brace inside a QUOTED awk program does not open a block", """
_x="$(awk '/^A/ {print} END {print "z"}' "$F")"
grep -q 'AFTERAWK' "$OUT" \\
  && check "it disappears" 1 \\
  || check "it disappears" 0
""", {"AFTERAWK": NEGATIVE}, ["AFTERAWK"]),

    ("an escaped quote inside a double-quoted pattern does not truncate it", """
grep -qE "say \\"HELLO\\" now" "$OUT" \\
  && check "it disappears" 1 \\
  || check "it disappears" 0
""", {'say \\"HELLO\\" now': NEGATIVE}, ['say \\"HELLO\\" now']),

    # BOTH DIRECTIONS of the command-position rule. One alone would let the
    # other regress: accepting everything passes the first, rejecting
    # everything passes the second.
    ("the WORD grep in a `for ... in` list is not a call", """
for b in rm jq yq cat bash head sed grep sleep; do
  printf '#!/bin/sh\\n' > "$BIN/$b"
done
grep -q 'REALONE' "$OUT" \\
  && check "x" 0 \\
  || check "x" 1
""", {"REALONE": POSITIVE, "sleep": ABSENT}, []),

    # ...and the converse. This case carries NO other occurrence of the
    # pattern on purpose: if the option-skipping walk rejected `xargs -0 grep`
    # the way it first rejected it (taking only the last word, `-0`), there
    # would be no occurrence at all and nothing would be flagged. Being
    # flagged IS the proof the call was seen.
    ("...but `xargs -0 grep` IS a call, options and all", """
printf '%s\\0' "$F" | xargs -0 grep -q 'VIAXARGS' \\
  && check "it disappears" 1 \\
  || check "it disappears" 0
""", {"VIAXARGS": NEGATIVE}, ["VIAXARGS"]),

    # ---- the four idioms R-65 round 2 taught, each with its converse -------
    ("an assertion WRAPPER's call sites carry the real subjects", """
grep_check() {
  local desc="$1" pattern="$2" file="$3"
  if grep -qi "$pattern" "$file" 2>/dev/null; then
    echo "PASS: $desc"
  else
    echo "FAIL: $desc"
  fi
}
grep_check "the backend is rewritten" 'VIAWRAPPER' backend.tf
""", {"VIAWRAPPER": POSITIVE, "$pattern": ABSENT}, []),

    ("a grep that REDIRECTS its output to a file builds a fixture, not an assertion", """
grep -v "^REMOVED$" "$F" > "$F.tmp" \\
  && mv "$F.tmp" "$F"
""", {"^REMOVED$": ABSENT}, []),

    ("...but `>/dev/null` discards output and still asserts", """
grep -q 'TODEVNULL' "$OUT" >/dev/null \\
  && check "it disappears" 1 \\
  || check "it disappears" 0
""", {"TODEVNULL": NEGATIVE}, ["TODEVNULL"]),

    ("a grep inside a failure MESSAGE is a diagnostic, not an assertion", """
case "$(cat "$LOG")" in
  *UNEXPECTED*) bad "CASE 12: it did something odd: $(grep INMESSAGE "$LOG")";;
  *) ok "CASE 12: nothing odd";;
esac
""", {"INMESSAGE": ABSENT}, []),

    ("a grep COMPARED against a literal containing the pattern is a positive", """
check "CASE 12c: in that order" \\
  "$(grep -n 'COMPARED' "$LOG" | sed -n '1p' | cut -d: -f2-)" "COMPARED plan.sh"
""", {"COMPARED": POSITIVE}, []),

    ("...but a pattern quoted only in the DESCRIPTION manufactures no cover", """
grep -q 'INDESCONLY' "$OUT" \\
  && check "the string INDESCONLY is absent" 1 \\
  || check "the string INDESCONLY is absent" 0
""", {"INDESCONLY": NEGATIVE}, ["INDESCONLY"]),

    ("`grep ... || return 1` REQUIRES the string -- a predicate helper", """
post_m14() {
  grep -A1 'MUSTEXIST' "$1" >/dev/null || return 1
  return 0
}
""", {"MUSTEXIST": POSITIVE}, []),

    ("...and `grep ... && return 1` REFUSES it", """
post_m15() {
  grep -q 'MUSTNOTEXIST' "$1" && return 1
  return 0
}
""", {"MUSTNOTEXIST": NEGATIVE}, ["MUSTNOTEXIST"]),

    ("...but a `return` on a LATER line is not this grep's", """
grep -q 'FARAWAY' "$OUT"
printf 'something else\\n'
[ -n "$x" ] || return 1
""", {"FARAWAY": UNCLASSIFIED}, []),

    ("a POSITIONAL parameter is not a pattern either", """
site_check() {
  grep -qE "$5" "$APPROVE" && return 1
  grep -q 'REALANCHOR' "$APPROVE" && return 1
  return 0
}
""", {"$5": ABSENT, "REALANCHOR": NEGATIVE}, ["REALANCHOR"]),

    # A HERE-STRING WITNESS IS STILL A WITNESS, in both spacings. The existing
    # witness case above passes even with this broken, because its pattern also
    # carries a NEGATIVE and the `None` expectation accepts {POSITIVE,
    # NEGATIVE}. These two pin the WITNESS class itself.
    ("a here-string witness is a WITNESS, spaced", """
P_HS='MUST NOT APPEAR'
SAMPLE_HS='a line that MUST NOT APPEAR anywhere'
grep -q "$P_HS" <<< "$SAMPLE_HS" \\
  && check "and the pattern still matches what it forbids" 0 \\
  || check "and the pattern still matches what it forbids" 1
""", {"MUST NOT APPEAR": WITNESS}, []),

    ("...and UNSPACED, which is how `_tokens` hands it back as one word", """
P_HS2='MUST NOT APPEAR'
SAMPLE_HS2='a line that MUST NOT APPEAR anywhere'
grep -q "$P_HS2" <<<"$SAMPLE_HS2" \\
  && check "and the pattern still matches what it forbids" 0 \\
  || check "and the pattern still matches what it forbids" 1
""", {"MUST NOT APPEAR": WITNESS}, []),

    ("a commented-out assertion is not an assertion", """
# grep -q 'COMMENTED' "$OUT" \\
#   && check "x" 1 \\
#   || check "x" 0
grep -q 'LIVE' "$OUT" \\
  && check "x" 0 \\
  || check "x" 1
""", {"LIVE": POSITIVE}, []),
    # ---- R-68: what `bindings()` may READ, and what it must still REFUSE ----
    # Each pair is one rule in both directions. A rule with only the accepting
    # half is the shape R-65 round 2 measured three times: a case that has
    # never been seen to fail is not evidence that the rule is load-bearing.

    ("an ESCAPED dollar is a literal, so the binding RESOLVES", r"""
P_ESCDOL='an error naming \$TARGETS_FILE'
grep -q "$P_ESCDOL" "$OUT" \
  && check "it disappears" 1 \
  || check "it disappears" 0
""", {r"an error naming \$TARGETS_FILE": NEGATIVE}, [r"an error naming \$TARGETS_FILE"]),

    ("...and a LIVE expansion is still refused, so no subject is invented", r"""
P_LIVE="$SOME_DIR/report.json"
grep -q "$P_LIVE" "$OUT" \
  && check "it disappears" 1 \
  || check "it disappears" 0
""", {"$SOME_DIR/report.json": ABSENT}, []),

    ("a TRAILING COMMENT does not hide the binding", r"""
P_TCOM='a line the tool must not print'   # why this pattern exists
grep -q "$P_TCOM" "$OUT" \
  && check "it disappears" 1 \
  || check "it disappears" 0
""", {"a line the tool must not print": NEGATIVE},
     ["a line the tool must not print"]),

    ("...and a `#` INSIDE the value is part of the pattern, not a comment", r"""
P_HASHIN='issue #42 is not fixed'
grep -q "$P_HASHIN" "$OUT" \
  && check "it disappears" 1 \
  || check "it disappears" 0
""", {"issue #42 is not fixed": NEGATIVE}, ["issue #42 is not fixed"]),

    ("adjacent quoted segments CONCATENATE, as the shell does", r"""
P_CAT="azurerm_key_vault""_secret"
grep -q "$P_CAT" "$OUT" \
  && check "it disappears" 1 \
  || check "it disappears" 0
""", {"azurerm_key_vault_secret": NEGATIVE,
      'azurerm_key_vault""_secret': ABSENT}, ["azurerm_key_vault_secret"]),

    ("...including the '\"'\"' idiom, which is how a quote reaches a single-quoted value", r"""
P_SQIN='a value with a '"'"' quote in it'
grep -q "$P_SQIN" "$OUT" \
  && check "it disappears" 1 \
  || check "it disappears" 0
""", {"a value with a ' quote in it": NEGATIVE},
     ["a value with a ' quote in it"]),

    ("a BACKSLASH-ESCAPED dollar inside DOUBLE quotes resolves to the character",
     """
P_DQESC="a message naming \\$TARGETS_FILE"
grep -q "$P_DQESC" "$OUT" \\
  && check "it disappears" 1 \\
  || check "it disappears" 0
""", {"a message naming $TARGETS_FILE": NEGATIVE},
     ["a message naming $TARGETS_FILE"]),

    ("...and an UNESCAPED one inside double quotes still refuses the value",
     """
P_DQLIVE="$HOME/report.json"
grep -q "$P_DQLIVE" "$OUT" \\
  && check "it disappears" 1 \\
  || check "it disappears" 0
""", {"$HOME/report.json": ABSENT}, []),

    ("an assignment branch that DOES reach a verdict is still read as one", """
grep -q 'ASSIGNTHENCHECK' "$OUT" \\
  && _seen=1 \\
  && check "it is emitted" 0
""", {"ASSIGNTHENCHECK": POSITIVE}, []),

    # WHAT THIS CASE IS EVIDENCE FOR, measured rather than assumed
    # (/home/ubuntu/.claude-bg/r68_ablate2.log, and r68_ablate1.log
    # before the round-1 review): ablating the trailing-syntax
    # refusal ALONE leaves it GREEN, because the value then collapses to the
    # empty string and `scan` skips an empty pattern anyway. It reddens against
    # the WHOLE pre-R-68 parser, whose greedy quote run bound V_SEMI to
    # `"; V_OTHER="/dev/null` -- a string no suite ever greps for. So it is
    # evidence for the parser, not for that one rule; the rule's own evidence
    # is the drop-reason count the banner prints, which tests/test_r64 asserts.
    ("a SECOND assignment on the line is not part of the value", r"""
V_SEMI=""; V_OTHER="/dev/null"
grep -q "$V_SEMI" "$OUT" \
  && check "it disappears" 1 \
  || check "it disappears" 0
""", {'"; V_OTHER="/dev/null': ABSENT}, []),
    # ---- R-68: a chain ENDS, and a later `check` is not its verdict ----
    # Surfaced by the two bindings above becoming visible: a grep whose `&&`
    # branch is an ASSIGNMENT has no verdict token of its own, and the reader
    # kept going for up to fourteen lines until it met a `||` belonging to
    # something else entirely. Measured in tests/test_n02_secrets.sh: the
    # implementation grep on line 289 was credited POSITIVE by the `check` on
    # line 300, eleven lines and one function-end away. Cover invented out of
    # proximity is the mistake `_predicate`'s own docstring warns about.
    ("an ASSIGNMENT branch is not a verdict, and a later `check` is not its", """
grep -qE 'IMPLGREP' "$f" \\
  | grep -v 'X' >/dev/null \\
  && _hits="$_hits
found: $f"
      done
    done
  fi
}
_helper
[ -z "$_hits" ] \\
  && check "an unrelated assertion entirely" 0 \\
  || check "an unrelated assertion entirely" 1
""", {"IMPLGREP": UNCLASSIFIED}, []),


]


def selftest():
    failures = []

    # main()'s DECISION, which `--selftest` did not reach until review flipped
    # its `1` to a `0` and watched the tool print a full failure report and
    # exit clean, through both the suite and the pre-commit hook.
    for name, args, want in (
        ("a hit fails, wherever it is", (["a hit"], []), 1),
        ("nothing at all passes", ([], []), 0),
        ("an unreadable suite fails", ([], ["tests/x.sh"]), 1),
        ("a pathspec that matched nothing fails", ([], ["<nothing>"]), 1),
        ("a suite read but not understood fails too", ([], [], ["tests/y.sh"]), 1),
        ("...and an empty blind list does not", ([], [], []), 0),
        ("a deferral over its ceiling fails", ([], [], [], ["tests/x.sh: 26 > 25"]), 1),
        ("...and one within it does not", ([], [], [], []), 0),
    ):
        got = verdict(*args)
        if got != want:
            failures.append(f"verdict: {name}: got {got}, expected {want}")

    for name, text, expect, want_flagged in CASES:
        found = scan(text)
        for pat, pol in expect.items():
            got = set(found.get(pat, {}))
            if pol == ABSENT:
                if got:
                    failures.append(f"{name}: {pat!r} classified {got}, "
                                    f"expected to be seen as no assertion at all")
            elif pol is None:
                if got not in ({POSITIVE, NEGATIVE}, {WITNESS, NEGATIVE}):
                    failures.append(f"{name}: {pat!r} classified {got or 'NOT FOUND'}, "
                                    f"expected both directions")
            elif isinstance(pol, (set, frozenset)):
                # A pattern can legitimately carry TWO verdicts -- a real
                # NEGATIVE and the CONTROL beside it -- and the fail-open
                # guard below is only expressible if a case can say so.
                if got != set(pol):
                    failures.append(f"{name}: {pat!r} classified {got or 'NOT FOUND'}, "
                                    f"expected {sorted(pol)}")
            elif got != {pol}:
                failures.append(f"{name}: {pat!r} classified {got or 'NOT FOUND'}, expected {pol}")
        got_flagged = negative_only(found)
        if got_flagged != want_flagged:
            failures.append(f"{name}: flagged {got_flagged}, expected {want_flagged}")

    # EVERY EXEMPTION CARRIES A REASON, so an entry with no reason is a
    # two-tier scope smuggled back in one line at a time. R-30
    # holds a comment to the same standard as code; this holds the exemption's
    # reason to it too, and fails rather than trusting the next author.
    # A DEFERRED entry that names no row is the fail-open this table was
    # bounded to prevent: "owned by a backlog row" is the entire claim, so an
    # entry that cannot name one is an unexplained exemption wearing the word
    # DEFERRED. Checked here rather than in prose for the reason R-30 gives.
    # UNREADABLE_IDIOM exempts a whole SUITE from the blind gate. Until round
    # 2 it had no counter, no banner line and no reason check, so an entry of
    # `{"tests/x.sh": ""}` would have silenced a suite in total silence --
    # a weaker standard than the one ALLOWLIST and DEFERRED are already held to.
    for path, why in UNREADABLE_IDIOM.items():
        if len(why) < 40:
            failures.append(f"UNREADABLE_IDIOM[{path!r}]: the exemption has no "
                            f"reason worth the name")

    for path, d in DEFERRED.items():
        if not re.match(r"^R-\d+$", d.get("row", "")):
            failures.append(f"DEFERRED[{path!r}]: names no owning row")
        if not isinstance(d.get("max"), int) or d["max"] < 0:
            failures.append(f"DEFERRED[{path!r}]: carries no instance ceiling")
        if len(d.get("why", "")) < 40:
            failures.append(f"DEFERRED[{path!r}]: the deferral has no reason "
                            f"worth the name")
        if path in {k[0] for k in ALLOWLIST}:
            failures.append(f"DEFERRED[{path!r}]: also allowlisted -- the two "
                            f"tables make opposite claims about the same file")

    for key, why in ALLOWLIST.items():
        if not isinstance(why, str) or len(why.strip()) < 40:
            failures.append(f"ALLOWLIST{key}: the exemption has no reason worth the name")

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
