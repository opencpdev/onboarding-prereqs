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
    ("tests/test_n09_guide.sh", "parse error"):
        "An EXCLUSION, not an assertion: it is the pattern of a `grep -v` that "
        "removes the guide's own warning ABOUT the forbidden recommendation "
        "from the detector's input. A typo in it therefore fails LOUD rather "
        "than silent -- the excluded line survives, the surrounding pipeline "
        "exits 0 and the `bad` branch fires -- which is the opposite of the "
        "family this gate exists to find, where a typo makes an assertion pass "
        "forever. DERIVED, not argued: end-user-guide.md carries exactly one "
        "line matching the detector's own pattern, this exclusion is what "
        "removes it, and typo-ing it makes that line survive, the pipeline "
        "exit 0 and the assertion fail -- all three checked against the guide. "
        "THE EXCLUSION USED TO CARRY A SECOND ALTERNATIVE, `not.*pipeable`, "
        "and round 2 of this row's review measured it DEAD: the word sits on "
        "the line ABOVE the one the detector matches, so no input ever reached "
        "it and a typo in that half WOULD have been silent -- this family, "
        "inside the reason that exempts it. It is deleted rather than "
        "explained. Requiring a POSITIVE here would mean requiring the guide "
        "to contain the very recommendation the case forbids.",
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
# EMPTY AS OF R-67, AND EMPTIED BY TEACHING, NOT BY RELABELLING -- which is the
# distinction R-65's round 2 drew and then failed: three of the four suites it
# claimed to have un-blinded had left the list by becoming INVISIBLE rather
# than readable. Seven of the eight entries held suites that assert with
# `[[ $x == *"PAT"* ]]`, with `case "$x" in *PAT*)`, or through a helper that
# is one of those; all seven are now read through the DEFINITIONS of what they
# call, and the assertions that reading surfaced are closed rather than
# listed. The eighth, tests/test_report.sh, asserts by GOLDEN-FILE DIFF and
# has no pattern in it at all -- it is accounted for by `match_sites()`, which
# derives that from the scan every run instead of taking a sentence for it.
#
# THE RULES BELOW STILL APPLY TO ANYTHING ADDED HERE. `--selftest` rejects an
# entry whose reason is too short to be one, and tests/test_r64_negative_only.sh
# requires the banner count and this table to agree in BOTH directions, so a
# suite cannot be silently unread and an empty table cannot print a heading
# claiming suites are.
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
UNREADABLE_IDIOM = {}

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
    return [(m.start(), line[m.end():_arg_span(line, m.end())])
            for m in _GREP_WORD.finditer(line)
            if _is_command_position(line, m.start())]


def _arg_span(line, start):
    """-> the index where the argument list beginning at `start` ENDS.

    Factored out of `_grep_calls` at R-67 so a call to a bare-predicate helper
    (`has "$OUT" 'PAT' && check ... 1`) is cut at the same place a grep's
    arguments are, by the same code. Two scanners would be two chances to
    disagree about where a command stops, and the whole R-67 widening rests on
    reading an assertion's arguments correctly."""
    i = start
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
    return i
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

# What a test of a CAPTURED grep's variable says about the match (R-69).
DIRECT = "DIRECT"
INVERT = "INVERT"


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

    A `$` INSIDE SINGLE QUOTES IS NO LONGER REFUSED AT ALL (R-69, closing
    finding (a) of R-68's triage). R-68 refused the class on a scope
    argument -- in a grep pattern a bare `$` is usually an ERE anchor
    (`'^foo$'`), and resolving every one would surface patterns that row had
    not triaged. MEASURED when this row went to triage them: the refusal's
    ENTIRE population tree-wide was three values, and not one of them is an
    anchor -- `'[ "$SHOW_RC" -ne 0 ]'` and `'-z "$OUT"'` in
    tests/test_r45_shell_surface.sh, bound precisely so this sweep could read
    them and still invisible to it, and `'budget:$('` in
    tests/test_o08_golden.sh, whose name is refused for other reasons anyway.
    A narrowed-to-the-anchor version of this rule was written first and
    deleted: it refused nothing in the tree except a binding this row had
    just added, which is new surface with no evidence, the thing this tool
    exists to object to. The shell expands nothing inside single quotes, so
    the value is determined whatever it holds; a `$` in the PATTERN is the
    pattern's business, not the binder's.
    """
    out, i, n = [], 0, len(rhs)
    while i < n:
        ch = rhs[i]
        if ch == "'":
            j = rhs.find("'", i + 1)
            if j < 0:
                return None, "an unterminated quote"
            seg = rhs[i + 1:j]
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


_FOR_OPEN = re.compile(r"^\s*for\s+([A-Za-z_][A-Za-z0-9_]*)\s+in\s+(.*)$")
_WORD = re.compile(r"""(?:'[^']*'|"[^"]*"|[^\s;])+""")


def _literal_loop_vars(text):
    """-> {name: [values]} for each `for VAR in <literals>` loop.

    THE WITNESS DEMOTION ASKS WHETHER A `SAMPLE_` SUBJECT RESOLVES TO A
    HAND-WRITTEN LITERAL, and until R-69 it could only ask that of an
    ASSIGNMENT. MEASURED at R-68 and carried into this row as finding (b):
    the per-branch witness loop in tests/test_n09_guide.sh binds its sample
    through a `for`, so each branch scored a full POSITIVE -- apparatus
    counted as real cover, which is the uncounted-exemption shape F4 raised
    twice, one binder further out.

    A loop whose word list carries ANY live expansion binds nothing here, so
    `for x in $(cat "$F")` keeps a real subject and cannot be relabelled as
    apparatus by naming the variable SAMPLE_something.
    """
    lines = text.split("\n")
    out, i = {}, 0
    while i < len(lines):
        m = _FOR_OPEN.match(lines[i])
        if not m:
            i += 1
            continue
        rest, j = m.group(2), i
        # THE CONTINUATION CHARACTER IS NOT PART OF THE WORD LIST. The first
        # version joined the lines and left the `\` in, so the next "word" was
        # a bare backslash, `_resolve_rhs` refused it as unquoted syntax, and
        # EVERY multi-line `for` in the tree bound nothing. It passed its own
        # selftest because that fixture spelled the loop on ONE line -- a
        # spelling no tracked suite uses, which is R-30's per-axis
        # fixture-distinctness rule broken inside the surface added to honour
        # it. The case below now carries the tree's spelling.
        while rest.rstrip().endswith("\\") and j + 1 < len(lines):
            rest = rest.rstrip()[:-1]
            j += 1
            rest += " " + lines[j].strip()
        rest = re.split(r";\s*do\b", rest)[0].strip()
        values, k, ok = [], 0, True
        while k < len(rest):
            if rest[k] in " \t":
                k += 1
                continue
            w = _WORD.match(rest, k)
            if not w:
                ok = False
                break
            value, why = _resolve_rhs(rest[k:w.end()])
            if why:
                ok = False
                break
            values.append(value)
            k = w.end()
        if ok and values:
            out[m.group(1)] = values
        i = j + 1
    return out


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
# `_n=$(grep -c X f)` -- the only assignment whose value is a MATCH COUNT, and
# therefore the only one whose `-eq 0` means "the string was absent".
# THE QUOTE IS NOT OPTIONAL DECORATION. This read `=\$\(` and the tree's
# dominant spelling is `VAR="$(grep -c ... )"`, so round 2 measured the
# narrowing of `_is_absence` re-introducing round 1's own fail-open in the
# surface that fixed it: with no count variable recognised, an absence branch
# records POSITIVE, which is COVER. The selftest fixture used the unquoted
# spelling, which occurs in NO tracked suite -- R-30's per-axis distinctness
# rule exactly: a fixture whose spelling no reached path uses cannot detect
# hardcoding to it.
_COUNT_ASSIGN = re.compile(r"\b([A-Za-z_][A-Za-z0-9_]*)=[\"\']?\$\(([^)]*)\)")
_ZERO_CMP = re.compile(r"(?:\"?\$\{?([A-Za-z_][A-Za-z0-9_]*)\}?\"?|\$\((?P<sub>[^)]*)\))"
                       r"\s*-(?:eq\s+0|lt\s+1)\b")
_RC_NONZERO = re.compile(r"\$\?\s+-ne\s+0\b")


def _count_vars(text):
    """Variables bound to a `grep -c` COUNT, so `-eq 0` on one means ABSENT."""
    return {m.group(1) for m in _COUNT_ASSIGN.finditer(text)
            if _counts_matches(m.group(2))}


def _counts_matches(body):
    """Does this command substitution produce a MATCH COUNT?

    `grep -c` and `grep ... | wc -l` are the two spellings in this tree. The
    `c` must follow the grep on its own pipeline segment, so a `-exec grep`
    elsewhere in the line cannot be mistaken for a count flag."""
    if not re.search(r"\bgrep\b", body):
        return False
    return bool(re.search(r"\bgrep\b[^|]*?\s-[A-Za-z]*c", body)
                or re.search(r"\bgrep\b.*\|\s*wc\s+-l", body))


def _is_absence(head, counts):
    """Does the text BEFORE the match turn a found-branch into an absence one?

    NARROWED AT R-67 ROUND 1. This was a bare `-eq 0\b` over the head text, so
    ANY zero comparison counted -- and `if [ "$RC" -eq 0 ] && has "$OUT" "$S"`,
    a plain PRESENCE assertion keyed on the tool's exit status, was recorded
    NEGATIVE. That misreading had been CANCELLING the ignored `!` one line
    below it, so the two defects together produced the right answer for two
    wrong reasons; fixing either alone would have broken that site, which is
    why both moved in one change. A count comparison is an absence test only
    when what is compared IS a match count.
    """
    if _RC_NONZERO.search(head):
        return True
    for m in _ZERO_CMP.finditer(head):
        name, sub = m.group(1), m.group("sub")
        if name and name in counts:
            return True
        if sub and re.search(r"\bgrep\b", sub) and re.search(r"(?<![a-z])-\w*c", sub):
            return True
    return False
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


def _predicate(lines, i, counts=()):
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
        return (NEGATIVE if _is_absence(own.split("||")[0], counts) else POSITIVE), j
    if _PRED_REFUSE.search(own):
        return (POSITIVE if _is_absence(own.split("&&")[0], counts) else NEGATIVE), j
    return None


def _operators(text):
    r"""-> [(index, '&&' or '||')] for each UNQUOTED shell list operator.

    QUOTE-AWARE, for the reason `_brace_events` and `_negated_at` each had to
    learn separately: an awk or jq program is a QUOTED argument and routinely
    contains `&&`. The same line that taught `_negated_at` teaches this --
    `STEPS="$(... | awk '/^### 9b\./{f=1} f&&/^### /&&!/^### 9b\./{exit} f'
    | grep -E ...)"` in tests/test_n09_guide.sh -- where a naive scan takes
    the awk program's `&&` for the chain's and then reads "the branch after
    it", which is the rest of the awk program.
    """
    out, quote, esc, k = [], None, False, 0
    while k < len(text):
        ch = text[k]
        if esc:
            esc = False
        elif quote == '"' and ch == "\\":
            esc = True
        elif quote:
            if ch == quote:
                quote = None
        elif ch in "'\"":
            quote = ch
        elif text.startswith("&&", k) or text.startswith("||", k):
            out.append((k, text[k:k + 2]))
            k += 2
            continue
        k += 1
    return out


_THEN = re.compile(r";\s*then\b")


def _disjunction(text):
    r"""Does a `||` stand BEFORE the first `&&`, so the `&&` branch is
    reachable without the match ever being attempted?

    THE SHELL PARSES `A || B && C` AS `(A || B) && C`. When A succeeds, B
    never runs and C runs anyway -- so a verdict on C does NOT require B's
    string, and recording it as a POSITIVE is COVER. MEASURED (round-1
    review of R-69, finding 1), and the error was mine twice over: I traced
    the branches of `tests/test_m10_up_level.sh:1058` correctly and still
    called it a positive, because I asked "does the found branch reach a
    pass" instead of "does the pass REQUIRE the find". Those differ exactly
    on a disjunction. Three sites carried it, all NEW -- the fourteen-line
    walk had left them UNCLASSIFIED, so this row would have replaced a
    counted exemption route with silent cover.
    """
    ops = _operators(text)
    first_and = next((k for k, op in ops if op == "&&"), None)
    first_or = next((k for k, op in ops if op == "||"), None)
    return first_and is not None and first_or is not None and first_or < first_and


def _cond_disjunction(line):
    """...and the same question for an `if`/`elif` CONDITION: `if A || B;
    then ok` passes on A alone, so B's string is not required either."""
    m = _THEN.search(line)
    cond = line[:m.start()] if m else line
    return any(op == "||" for _k, op in _operators(cond))


def _own_command(lines, i):
    """-> (text, last line) of the ONE logical command starting at line i.

    Backslash continuations, plus brace depth so the `&& { ... }` diagnostic
    form -- which spans plain unbackslashed lines -- stays inside the command
    that opened it."""
    own_end, depth = i, 0
    for n, line in enumerate(lines[i:i + 14]):
        own_end = i + n
        for _col, _ch in _brace_events(line):
            depth += 1 if _ch == "{" else -1
        depth = max(depth, 0)
        if depth == 0 and not line.rstrip().endswith("\\"):
            break
    return "\n".join(lines[i:own_end + 1]), own_end


_CAPTURE_ASSIGN = re.compile(r"\b([A-Za-z_][A-Za-z0-9_]*)=[\"\']?\$\((.*)\)")
_TEST_CMD = re.compile(r"(?:^|\s)\[\[?(?:\s|$)")


def _captured_grep(line):
    """VAR, when `VAR=$( ... grep ... )` puts a grep's OUTPUT in a variable."""
    m = _CAPTURE_ASSIGN.search(line)
    if m and re.search(r"\bgrep\b", m.group(2)):
        return m.group(1)
    return None


def _capture_sense(line, var, counts=()):
    """-> DIRECT / INVERT / None: what a test of `$var` on this line says
    about the MATCH, given that an absent string leaves the capture EMPTY and
    its count ZERO.

    DERIVED FROM THE TREE rather than from the shapes a fixture happens to
    use: these are the operators a sweep of every `VAR=$(... grep ...)` in
    the tracked suites found testing such a variable. Everything else --
    above all a comparison against ANOTHER variable, where nothing here knows
    what the other side holds -- returns None, and the site stays
    UNCLASSIFIED, which counts as cover and is printed as its own route.

    `-n` and `-z` win over any numeric comparison on the same line, because a
    chain like `[ -n "$A" ] && [ "$A" -lt "$B" ]` cannot reach its `&&`
    branch at all unless the capture is non-empty; the ordering assertions in
    this tree are written exactly that way.
    """
    v = re.escape(var)
    # A COUNT IS NEVER EMPTY. `grep -c` prints `0` on no match, so
    # `[ -n "$(grep -c X f)" ]` is true whatever the file holds and `-z` is
    # false whatever it holds -- neither says anything about the match.
    # Round-1 review of R-69, finding 5: the emptiness mapping was applied
    # without asking which kind of capture it was, and the docstring's own
    # justification ("an absent string leaves the capture EMPTY and its count
    # ZERO") licenses the two forms separately, not interchangeably. Not
    # instantiated in the tree today, so nothing was masked; it is surface
    # this row added, and a latent fail-open is still a fail-open.
    emptiness = (re.search(r"-n\s+\"?\$\{?%s\}?" % v, line)
                 or re.search(r"-z\s+\"?\$\{?%s\}?" % v, line))
    if emptiness and var in counts:
        return None
    if re.search(r"-n\s+\"?\$\{?%s\}?" % v, line):
        return DIRECT
    if re.search(r"-z\s+\"?\$\{?%s\}?" % v, line):
        return INVERT
    m = re.search(r"\"?\$\{?%s\}?\"?\s*-(eq|ge|gt)\s+([0-9]+)\b" % v, line)
    if not m:
        # `[ "$n" = "3" ]` carries exactly what `-eq 3` carries. The tree
        # writes a count comparison BOTH ways -- tests/test_n06_opentofu.sh
        # uses `=` on the same kind of `grep -c` capture that
        # tests/test_validate.sh tests with `-eq` -- so reading only the
        # arithmetic spelling would be R-30's per-axis fixture mistake, one
        # spelling short of the paths it reaches.
        m = re.search(r"\"?\$\{?%s\}?\"?\s*(==?|!=)\s*\"?([0-9]+)\"?" % v, line)
        if not m:
            return None
        eq, n = m.group(1) in ("=", "=="), int(m.group(2))
        if n == 0:
            return INVERT if eq else DIRECT
        return DIRECT if eq else None
    op, n = m.group(1), int(m.group(2))
    if op == "eq":
        return INVERT if n == 0 else DIRECT
    if op == "ge":
        return DIRECT if n >= 1 else None
    if op == "gt":
        return DIRECT if n >= 0 else None
    return None


def _chain_verdict(lines, j):
    """-> (class, end) for the logical command at line j, read as a chain or,
    when it opens with `if`/`elif`, from its then-branch. NO absence handling:
    the caller owns the direction, which is why this is not polarity()."""
    own, end = _own_command(lines, j)
    if re.match(r"\s*(?:if|elif)\b", lines[j]):
        if _cond_disjunction(lines[j]):
            return UNCLASSIFIED, end
        for n, line in enumerate(lines[j:j + 14]):
            v = _branch_verdict(line)
            if v:
                return v, j + n
            if n and re.match(r"\s*(?:fi|else|elif)\b", line):
                break
        return UNCLASSIFIED, end
    ops = _operators(own)
    first_and = next((k for k, op in ops if op == "&&"), None)
    if first_and is not None and not _disjunction(own):
        stop = next((k for k, op in ops if op == "||" and k > first_and), None)
        branch = own[first_and + 2:stop] if stop is not None else own[first_and + 2:]
        v = _branch_verdict(branch)
        if v:
            return v, end
    return UNCLASSIFIED, end


def _capture_verdict(lines, i, binds=None, helps=None, counts=()):
    """A grep whose output is CAPTURED is judged by the command that tests the
    variable -- linked BY NAME, not by proximity.

    THIS IS THE HALF OF R-69 THAT IS EASY TO MISS. Delimiting each chain to
    its own logical command is correct, and on its own it loses every
    assertion of the form `N=$(grep -c X f)` ... `[ "$N" -ge 1 ] && check
    "..." 0`, because the verdict genuinely is NOT in the grep's command. The
    old fourteen-line walk reached those verdicts BY ACCIDENT -- the same
    accident that read a later construct's `check` as this grep's -- so
    replacing proximity with the variable name is what lets the delimiting be
    right in both directions at once instead of trading a misreading for a
    blind spot. MEASURED: without this, five of the tool's own selftest cases
    go from classified to UNCLASSIFIED.
    """
    var = _captured_grep(lines[i])
    if not var:
        return None
    ref = re.compile(r"\$\{?%s\}?\b" % re.escape(var))
    rebind = re.compile(r"^\s*%s=" % re.escape(var))
    for n in range(1, 15):
        j = i + n
        if j >= len(lines):
            break
        line = lines[j]
        if line.strip().startswith("#"):
            continue
        if rebind.match(line):
            break           # a new value: a later test is not about this grep
        if not ref.search(line):
            continue
        if _TEST_CMD.search(line):
            sense = _capture_sense(line, var, counts)
            if not sense:
                return None
            v, end = _chain_verdict(lines, j)
            if v not in (POSITIVE, NEGATIVE):
                return None
            if sense == INVERT:
                v = POSITIVE if v == NEGATIVE else NEGATIVE
            return v, end
        # THE SAME LINK WORN THE OTHER WAY ROUND: the capture is the HAYSTACK
        # of a substring test rather than an operand of `[ ]`. An absent
        # string leaves the capture EMPTY, and no substring test succeeds
        # against an empty haystack -- so a verdict on the test's success
        # branch REQUIRES the grep to have matched, and a verdict on its
        # failure branch is reached WITHOUT it. DIRECT and INVERT again, read
        # off the inner test instead of off an operator.
        if var in counts:
            # ...EXCEPT FOR A COUNT, which is `0` and not empty on no match,
            # so a substring test against it succeeds whether or not the
            # string was there. Round-2 review, finding 4: the guard added
            # for round-1's finding 5 reached only the `[ ]` path, while this
            # branch's own justification -- "an absent string leaves the
            # capture EMPTY" -- is false for exactly this case. Latent today
            # (every haystack-linked capture in the tree is a plain grep),
            # which is the standing finding 5 was given, one branch over.
            return None
        for _col, (_pat, subj, mode, value) in _other_matches(line, binds or {},
                                                              helps or {}):
            if not re.fullmatch(r"\$\{?%s\}?" % re.escape(var),
                                (subj or "").strip()):
                continue
            if mode == VERDICT:
                return value, j
            v, end = _chain_verdict(lines, j)
            if v not in (POSITIVE, NEGATIVE):
                return None
            if value:                       # `! has "$VAR" ...`
                v = POSITIVE if v == NEGATIVE else NEGATIVE
            return v, end
        return None
    return None


def polarity(lines, i, counts=(), binds=None, helps=None):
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
    own, own_end = _own_command(lines, i)
    m_own = next((k for k, op in _operators(own) if op == "&&"), None)
    if m_own is not None:
        branch = own[m_own + 2:]
        if _ASSIGN_ANY.match(branch.strip()) and not _branch_verdict(branch):
            return UNCLASSIFIED, own_end

    # AN `if <cmd>; then` HEADER IS AN `if`, NOT A CHAIN (R-67 round 1). The
    # blob walk below runs forward to the first `||` within fourteen lines, and
    # for an `if` header carrying no operator of its own it would sail past
    # `then` into a LATER `elif`'s `&&` and take that construct's verdict for
    # this one. MEASURED at tests/test_n05_idempotency.sh:282: `if ! grep -q X
    # f; then bad ...` -- a PRESENCE assertion -- was scored from the `elif` on
    # the line after its `then` block.
    #
    # Delimiting EVERY chain to its own logical command is R-69's, measured and
    # declined at R-68 for the same reason. This rule is what made R-67's own
    # negation rule correct -- without it, reading a `!` correctly turns a
    # wrongly-POSITIVE record into a wrongly-NEGATIVE one -- but it is NOT
    # confined to negated constructs, and an earlier version of this comment
    # called it the narrowest slice needed for that. Round 2 ablated it over
    # the tree and found it reclassifying sites that carry no negation at all;
    # every reclassification was correct, but the characterisation was not, so
    # it is deleted rather than re-argued (STOPPING RULE 3).
    if re.match(r"\s*(?:if|elif)\b", lines[i]) and not _cond_disjunction(lines[i]):
        for n, line in enumerate(lines[i:i + 14]):
            v = _branch_verdict(line)
            if v:
                return v, i + n
            if n and re.match(r"\s*(?:fi|else|elif)\b", line):
                break

    text = own
    end = own_end

    ops = _operators(text)
    m_and = next((k for k, op in ops if op == "&&"), None)
    if m_and is not None and not _disjunction(text):
        stop = next((k for k, op in ops if op == "||" and k > m_and), None)
        branch = text[m_and + 2:stop] if stop is not None else text[m_and + 2:]
        verdict = _branch_verdict(branch)
        if not verdict:
            # `grep X f && return 1` has no check/ok/bad token, so the chain
            # reader finds nothing and used to give up here -- which is how the
            # `&&` half of the predicate idiom stayed invisible while the `||`
            # half worked.
            pred = _predicate(lines, i, counts)
            if pred:
                return pred
        if verdict:
            # ...unless the CONDITION is itself an absence test, in which case a
            # passing check means the string was NOT there.
            if _is_absence(text[:m_and], counts):
                verdict = POSITIVE if verdict == NEGATIVE else NEGATIVE
            return verdict, end
        return UNCLASSIFIED, end

    # `if grep -q X f; then check "..." N`
    if re.search(r"\bif\b", lines[i]) and not _cond_disjunction(lines[i]):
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
            return (NEGATIVE if _is_absence(head, counts) else POSITIVE), i + n
        if n and re.search(r"\bgrep\b", line):
            break        # the next assertion has started

    cap = _capture_verdict(lines, i, binds, helps, counts)
    if cap:
        return cap

    # `_n="$(grep -c X f)"` then `if [ "$_n" -eq 0 ]; then check "..." 0`.
    # The count form written as an `if` rather than as a chain: the grep sits
    # on the ASSIGNMENT line, so neither the chain reader nor the `if` header
    # rule above -- which keys on the match's own line -- reaches it. It fires
    # ONLY when a genuine count comparison stands between the two, so a
    # construct without one is left exactly as it was.
    for n, line in enumerate(lines[i:i + 14]):
        v = _branch_verdict(line)
        if v:
            if _is_absence("\n".join(lines[i:i + n + 1]), counts):
                return (POSITIVE if v == NEGATIVE else NEGATIVE), i + n
            break
        if n and re.search(r"\bgrep\b", line):
            break

    return _predicate(lines, i, counts) or (UNCLASSIFIED, end)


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


def _function_bodies(text):
    """-> [(name, body lines)] for every shell function definition.

    ONE WALKER FOR BOTH WRAPPER READERS. It had been written out twice, and
    the copy carried a defect that only a ONE-LINE function could expose: the
    loop stopped at `depth <= 0 and j > i`, so a function whose `{` and `}`
    sit on the SAME line never satisfied `j > i` at depth 0 and swallowed
    every following line into its body. MEASURED at R-67: `has() { [[ $1 ==
    *"$2"* ]]; }` -- the one-line spelling this tree uses for its most common
    assertion helper -- produced a body running to the end of the file and was
    read as no helper at all. Tracking whether a brace has OPENED is what the
    `j > i` guard was reaching for.
    """
    lines = text.split("\n")
    out, i = [], 0
    while i < len(lines):
        m = _FUNC_OPEN.match(lines[i])
        if not m:
            i += 1
            continue
        depth, body, j, opened = 0, [], i, False
        while j < len(lines):
            for _col, ch in _brace_events(lines[j]):
                if ch == "{":
                    opened = True
                depth += 1 if ch == "{" else -1
            body.append(lines[j])
            if opened and depth <= 0:
                break
            j += 1
        out.append((m.group(1), body))
        i = j + 1
    return out
# `local desc="$1"`, and -- added at R-67 -- `local n=${2,,}` and `local n=$2`.
# The case-folding form is not an exotic spelling: `has_i() { local h=${1,,}
# n=${2,,}; [[ $h == *"$n"* ]]; }` is how every suite in this tree writes a
# case-insensitive substring assertion, and the quoted-only regex this
# replaced could not see the positional it binds.
_LOCAL_POS = re.compile(
    r"\b([A-Za-z_][A-Za-z0-9_]*)="
    r"(?:\"\$\{?([0-9]+)\}?\"|\$\{([0-9]+)(?:,,|\^\^|,|\^)?\}|\$([0-9]+)\b)")


def _local_positionals(line):
    """-> [(local name, positional index)] for every binding on `line`."""
    out = []
    for m in _LOCAL_POS.finditer(line):
        idx = m.group(2) or m.group(3) or m.group(4)
        out.append((m.group(1), int(idx)))
    return out


# -----------------------------------------------------------------------------
# R-67: THE ASSERTION IDIOMS THAT ARE NOT GREPS.
#
# Seven of this tree's suites were in UNREADABLE_IDIOM, not because their
# assertions were safe but because they are written in another language. The
# vacuity family applies to them word for word: an absence branch that nothing
# requires the tool under test to satisfy passes against a traceback, an empty
# file or a typo in its own pattern, and the idiom it is written in changes
# none of that. PROVEN before this was written, by planting one vacuous
# assertion in each idiom and watching the whole gate stay at rc 0.
#
# Three shapes are read here, and the list is deliberately closed:
#   * `[[ $hay == *"NEEDLE"* ]]`   -- and `!=`, which inverts the branch
#   * `[[ $hay =~ ERE ]]`          -- the `grep -qE` twin
#   * `case "$hay" in *"NEEDLE"*)` -- the arm's own body carries the verdict
# plus CALLS to a helper whose body is one of those three and nothing else.
#
# THE HELPER IS READ THROUGH ITS DEFINITION, NEVER BY NAME (Acceptance iv).
# `has` and `file_has` are what this tree happens to call them; a suite that
# spells its helper `peculiarly_named` must not fall silently back into the
# unread set, which is exactly the defect R-65 round 2 found in the `found and`
# conjunct one table up. Nothing below mentions a helper name.
# -----------------------------------------------------------------------------
_VARREF = re.compile(r"\$\{?([A-Za-z_][A-Za-z0-9_]*|[0-9]+)\}?")
_BRACKET_OPEN = re.compile(r"\[\[")
# `==` `!=` `=` take a GLOB on the right; `=~` takes an ERE. `<` and `>` are
# string ordering and assert nothing about a substring, so they are not here.
_BR_OPS = ("==", "!=", "=~", "=")


def _glob_parts(glob):
    r"""Split a shell GLOB into literal text, wildcards and variable references.

    -> [("lit", s) | ("star",) | ("var", name)] or None when the glob contains
    something this reader will not pretend to understand -- a bracket
    expression (`[A-Z]` is a character CLASS, not a fixed string), an
    unterminated quote, or ANSI-C quoting (`$'\n'`).

    Returning None is the conservative direction and it is the common one:
    a glob nobody can resolve names no fixed string, so no pattern is recorded
    and no cover is invented. A scanner that invents a subject is worse than
    one that admits it cannot see -- the first teaches the reader to dismiss
    the report.
    """
    parts, buf, i, n = [], [], 0, len(glob)

    def flush():
        if buf:
            parts.append(("lit", "".join(buf)))
            del buf[:]

    while i < n:
        ch = glob[i]
        if ch == "'":
            j = glob.find("'", i + 1)
            if j < 0:
                return None
            buf.append(glob[i + 1:j])
            i = j + 1
        elif ch == '"':
            j = i + 1
            while j < n and glob[j] != '"':
                if glob[j] == "\\" and j + 1 < n:
                    buf.append(glob[j + 1])
                    j += 2
                    continue
                if glob[j] == "$":
                    m = _VARREF.match(glob, j)
                    if not m:
                        return None
                    flush()
                    parts.append(("var", m.group(1)))
                    j = m.end()
                    continue
                if glob[j] == "`":
                    return None
                buf.append(glob[j])
                j += 1
            if j >= n:
                return None
            i = j + 1
        elif ch == "$":
            m = _VARREF.match(glob, i)
            if not m:
                return None          # `$'\n'`, `$(...)`, a bare `$`
            flush()
            parts.append(("var", m.group(1)))
            i = m.end()
        elif ch in "*?":
            flush()
            parts.append(("star",))
            i += 1
        elif ch == "[":
            return None              # a character class, not a fixed string
        elif ch == "\\" and i + 1 < n:
            buf.append(glob[i + 1])
            i += 2
        elif ch == "`":
            return None
        else:
            buf.append(ch)
            i += 1
    flush()
    return parts


def _glob_literals(glob, binds):
    """-> the fixed substrings a `== *...*` test REQUIRES, or [].

    A glob with no wildcard at all is an EQUALITY test -- `[[ $RC == "0" ]]` --
    and asserts that the whole string IS the value, not that it CONTAINS it.
    That is a different shape with a different vacuity argument, so it is not
    read here and saying so is the point.
    """
    parts = _glob_parts(glob)
    if not parts or not any(k == "star" for k, *_ in parts):
        return []
    lits, cur = [], []
    for part in parts:
        if part[0] == "star":
            if cur:
                lits.append("".join(cur))
                cur = []
        elif part[0] == "lit":
            cur.append(part[1])
        else:
            val = binds.get(part[1])
            if val is None:
                return []            # a hole: this glob names no fixed string
            cur.append(val)
    if cur:
        lits.append("".join(cur))
    return [l for l in lits if l]


def _ere_literal(rhs, binds):
    """-> the ERE of a `[[ x =~ ... ]]` test, or None.

    The same rule R-68 agreed for a single-quoted binding applies: strip `\\$`
    and refuse what still carries a `$`, because an unstripped dollar in an ERE
    is almost always an anchor and resolving those would surface a set this row
    did not triage. The residue is not silent -- an unresolved ERE records no
    pattern, exactly as an unresolved grep pattern does.
    """
    raw = rhs.strip()
    if raw[:1] in "'\"" and raw[-1:] == raw[:1] and len(raw) >= 2:
        raw = raw[1:-1]
    m = re.fullmatch(r"\$\{?([A-Za-z_][A-Za-z0-9_]*|[0-9]+)\}?", raw)
    if m:
        return binds.get(m.group(1))
    if not raw or "$" in raw.replace(r"\$", "") or "`" in raw:
        return None
    return raw


def _bracket_tests(line):
    """-> [(column, left side, operator, right side)] for each `[[ ... ]]`."""
    out = []
    for m in _BRACKET_OPEN.finditer(line):
        if not _is_command_position(line, m.start()):
            continue
        i, n, quote, esc, close = m.end(), len(line), None, False, -1
        while i < n - 1:
            ch = line[i]
            if esc:
                esc = False
            elif quote == '"' and ch == "\\":
                esc = True
            elif quote:
                if ch == quote:
                    quote = None
            elif ch in "'\"":
                quote = ch
            elif ch == "]" and line[i + 1] == "]":
                close = i
                break
            i += 1
        if close < 0:
            continue
        inner = line[m.end():close]
        op_at, op = -1, None
        i, quote, esc = 0, None, False
        while i < len(inner):
            ch = inner[i]
            if esc:
                esc = False
            elif quote == '"' and ch == "\\":
                esc = True
            elif quote:
                if ch == quote:
                    quote = None
            elif ch in "'\"":
                quote = ch
            else:
                for cand in _BR_OPS:
                    if inner.startswith(cand, i) and (i == 0 or inner[i - 1] in " \t"):
                        op_at, op = i, cand
                        break
                if op:
                    break
            i += 1
        if not op:
            continue
        out.append((m.start(), inner[:op_at].strip(), op,
                    inner[op_at + len(op):].strip()))
    return out


def _negated_at(line, col):
    r"""Is the command at column `col` preceded by a `!` that negates it?

    MEASURED DEFECT (R-67 round-1 review): `! has "$OUT" "X" && check "gone" 0`
    and `if ! has "$OUT" "X"; then check "gone" 0` were both recorded POSITIVE
    when the truth is NEGATIVE. A spurious positive is COVER, so it keeps a
    real negative-only instance off the report -- the precise fail-open this
    tool exists to close, in surface this row added.

    READ AT THE MATCH, NOT IN THE HEAD TEXT. `_ABSENCE_TEST` carried a
    `^\s*!\s*grep` alternative, but `^` without re.M anchors to the start of
    the whole blob, so it fired only when the construct began with `! grep` --
    never for `if ! grep`, which is the spelling the tree actually uses.
    """
    before = line[:col]
    # A `!` negates the whole COMMAND LIST ELEMENT -- a pipeline or a brace
    # group -- not just the word after it, so the question is whether the
    # element CONTAINING this match begins with one. Round 2 measured three
    # shapes the simpler "does the text just before me end in `!`" test read
    # in the cover direction: `! cmd | grep ...`, `! { grep ...; }`, and a
    # `!` inside the brackets (handled in `_bracket_matches`, since there it
    # lands in the left-hand side).
    # QUOTE-AWARE, for the reason `_brace_events` already had to learn: an awk
    # or jq program is a QUOTED argument and routinely contains `&&` and `!`.
    # MEASURED while fixing round 2's count defect -- `RETAIN_STEPS="$(... |
    # awk '/^### 9b\./{f=1} f&&/^### /&&!/^### 9b\./{exit} f' | grep -E
    # '^INPUT=')"` in tests/test_n09_guide.sh put the last `&&` INSIDE the awk
    # program, so a naive scan started the segment at `!/^### 9b\./` and read
    # a POSITIVE assertion as a negated one. The tool reported it, which is
    # how this was found.
    cut, quote, esc = 0, None, False
    k = 0
    while k < len(before):
        ch = before[k]
        if esc:
            esc = False
        elif quote == '"' and ch == "\\":
            esc = True
        elif quote:
            if ch == quote:
                quote = None
        elif ch in "'\"":
            quote = ch
        elif before.startswith("&&", k) or before.startswith("||", k):
            k += 2
            cut = k
            continue
        elif ch in ";(`":
            cut = k + 1
        k += 1
    seg = before[cut:].strip()
    while True:
        m = re.match(r"(?:if|elif|while|until|then|do|else|time)\b\s*", seg)
        if not m:
            break
        seg = seg[m.end():]
    seg = seg.lstrip("{ \t")
    return seg.startswith("!") and not seg.startswith("!=")


def _bracket_matches(line, binds):
    """-> [(column, pattern, subject, inverted)] for each readable `[[ ]]`."""
    out = []
    for col, lhs, op, rhs in _bracket_tests(line):
        # `[[ ! "$OUT" == *"X"* ]]` -- the bang is INSIDE the brackets, so it
        # arrives here on the left-hand side rather than before the `[[`.
        inner_bang = lhs.lstrip().startswith("!")
        pats = ([_ere_literal(rhs, binds)] if op == "=~"
                else _glob_literals(rhs, binds))
        for pat in pats:
            if pat:
                # `!=` and a leading `!` each invert; both together cancel,
                # exactly as the shell reads them.
                neg = (op == "!=") != _negated_at(line, col)
                out.append((col, pat, lhs.strip().lstrip("! ").strip(),
                            neg != inner_bang))
    return out


def _needle_positional(rhs, op, pos):
    """-> the positional index a bracket test's NEEDLE comes from, or None.

    `[[ $1 == *"$2"* ]]` -> 2, and `[[ $h == *"$n"* ]]` with `local n=${2,,}`
    -> 2 as well. The needle must be the ONLY non-wildcard part: a glob mixing
    a positional with literal text is a shape no helper in this tree uses and
    guessing which half is the pattern is how a scanner invents a subject.
    """
    if op == "=~":
        m = re.fullmatch(r"\"?\$\{?([A-Za-z_][A-Za-z0-9_]*|[0-9]+)\}?\"?", rhs.strip())
        names = [m.group(1)] if m else []
    else:
        parts = _glob_parts(rhs)
        if not parts:
            return None
        if any(k == "lit" for k, *_ in parts):
            return None
        names = [part[1] for part in parts if part[0] == "var"]
    if len(names) != 1:
        return None
    name = names[0]
    if name.isdigit():
        return int(name)
    return pos.get(name)


def _body_commands(body):
    """-> the function body's top-level commands, in order, as (text, index).

    The body arrives as the raw lines of `name() { ... }`, so the opening brace
    and the closing one are stripped before splitting on `;` and newline at
    quote depth zero. The LAST command is what a bare predicate returns, and
    that is the whole reason this exists.
    """
    text = "\n".join(body)
    k = text.find("{")
    if k < 0:
        return []
    text = text[k + 1:]
    k = text.rfind("}")
    if k >= 0:
        text = text[:k]
    cmds, cur, quote, esc = [], [], None, False
    for ch in text:
        if esc:
            esc = False
            cur.append(ch)
            continue
        if quote == '"' and ch == "\\":
            esc = True
            cur.append(ch)
            continue
        if quote:
            if ch == quote:
                quote = None
            cur.append(ch)
            continue
        if ch in "'\"":
            quote = ch
            cur.append(ch)
            continue
        if ch in ";\n":
            cmds.append("".join(cur))
            cur = []
            continue
        cur.append(ch)
    cmds.append("".join(cur))
    return [c for c in cmds if c.strip()]


_RET_TRACKS = (re.compile(r"&&\s*return\s+0\b"), re.compile(r"\|\|\s*return\s+1\b"))
_RET_INVERTS = (re.compile(r"&&\s*return\s+1\b"), re.compile(r"\|\|\s*return\s+0\b"))


VERDICT, PREDICATE = "verdict", "predicate"


def helpers(text, known=None):
    """-> {helper name: (needle index, subject index or None, mode, value)}

    AN ASSERTION HELPER is a function that stands where a grep would. A suite
    may route every one of its assertions through one, and then line-locally
    there is no assertion in the file at all -- which is how seven suites came
    to be listed in UNREADABLE_IDIOM while carrying hundreds of real ones.

    Two contracts, and the difference is where the verdict lives:

      VERDICT   -- the body reports PASS or FAIL itself, so the body's own
                   polarity is the call site's.
                       has() { case "$2" in *"$1"*) ok "$3";; *) bad "$3";; esac; }
      PREDICATE -- the body's exit status IS the match, so the CALL SITE
                   carries the verdict and the ordinary chain reader reads it.
                       has() { [[ $1 == *"$2"* ]]; }

    THE ARGUMENT ORDER COMES FROM THE BODY, NEVER FROM THE NAME, and in this
    tree that is not a fastidious point: `has` means (haystack, needle) in
    some suites and (needle, haystack, description) in others. A reader keyed
    on the name would have reported every haystack VARIABLE as a string the
    tool must emit and missed every real pattern -- inventing subjects and
    losing assertions at the same time. Nothing in this reader mentions a
    helper name, which is Acceptance (iv) of R-67 and the reason a suite that
    spells its helper differently cannot fall silently back into the unread
    set.

    THE RULE IS NARROW, and every clause is a way a helper's truth could fail
    to be the match's truth: exactly ONE match in the body whose needle is a
    positional (directly, or through a `local` bound from one), and either a
    verdict the body already carries or a status the body actually returns.
    """
    known = dict(known or {})
    bodies = _function_bodies(text)
    # FIXPOINT, because a helper may delegate to another helper -- the
    # file-reading half of this tree's pair does exactly that. Bounded so a
    # mutually recursive pair cannot spin.
    for _round in range(len(bodies) + 1):
        grew = False
        for name, body in bodies:
            if name in known:
                continue
            got = _helper_contract(body, known)
            if got:
                known[name] = got
                grew = True
        if not grew:
            break
    return known


def _helper_contract(body, known):
    pos = {}
    for line in body:
        for local, idx in _local_positionals(line):
            pos[local] = idx

    # ---- a body written as `case "$2" in *"$1"*) ... ;; *) ... ;; esac` ----
    arms = [(glob, arm, word) for _ln, glob, arm, word in _case_arms_of(body)]
    keyed = [(glob, arm, word) for glob, arm, word in arms
             if _needle_positional(glob, "==", pos)]
    if len(keyed) == 1:
        glob, arm, word = keyed[0]
        needle = _needle_positional(glob, "==", pos)
        subject = _positional_of(word, pos)
        v = _branch_verdict(arm)
        if v:
            return (needle, subject, VERDICT, v)
        # ...or no verdict at all, and the arm RETURNS the match instead
        if re.search(r"\breturn\s+0\b", arm):
            return (needle, subject, PREDICATE, False)
        if re.search(r"\breturn\s+1\b", arm):
            return (needle, subject, PREDICATE, True)
        return None
    if keyed:
        return None

    # ---- a body written around a single grep, the shape R-65 taught -------
    calls = [(n, args) for n, line in enumerate(body)
             for _c, args in _grep_calls(line)]
    if len(calls) == 1:
        n, args = calls[0]
        toks = [t for t in _tokens(args) if not _OPT.match(t)]
        if toks:
            needle = _positional_of(toks[0], pos)
            if needle:
                v, _end = polarity(body, n, _count_vars("\n".join(body)))
                if v in (POSITIVE, NEGATIVE):
                    return (needle, _positional_of(subject_of(args) or "", pos),
                            VERDICT, v)
    return _bare_predicate(body, known, pos)


def _positional_of(token, pos):
    """`"$2"` -> 2, and `"$file"` -> the positional `file` was bound from."""
    m = re.fullmatch(r"\"?\$\{?([A-Za-z_][A-Za-z0-9_]*|[0-9]+)\}?\"?",
                     (token or "").strip())
    if not m:
        return None
    return int(m.group(1)) if m.group(1).isdigit() else pos.get(m.group(1))


def _bare_predicate(body, known, pos):
    """A body with no verdict of its own, whose exit status IS the match.

    THE BODY IS READ AS COMMANDS, NOT AS LINES, because "is this match the
    thing the function returns" is a question about commands: `local h=${1,,}
    n=${2,,}; [[ $h == *"$n"* ]]` is two of them on one line, and only the
    second is the body's answer. The match must be the LAST command -- so its
    status falls through -- or its own command must return on it.

    The measured shape that falls outside this saves `$?` into a local and
    returns the local at the end. It is not taught: a third route for it would
    be new surface with no case able to redden its removal, which is what
    R-68's round 1 deleted rather than tested.
    """
    if any(_branch_verdict(line) for line in body):
        return None             # it reports a verdict: a VERDICT helper
    cmds = _body_commands(body)
    hits = []
    for k, cmd in enumerate(cmds):
        for _col, lhs, op, rhs in _bracket_tests(cmd):
            idx = _needle_positional(rhs, op, pos)
            if idx:
                hits.append((k, cmd, idx, _positional_of(lhs, pos), op == "!="))
        for _col, name, args in _helper_calls(cmd, known):
            n_idx, _s_idx, mode, value = known[name]
            if mode != PREDICATE:
                continue
            toks = _tokens(args)
            if len(toks) < n_idx:
                continue
            idx = _positional_of(toks[n_idx - 1], pos)
            if idx:
                hits.append((k, cmd, idx, None, value))
    if len(hits) != 1:
        return None
    k, cmd, idx, sidx, neg = hits[0]
    if k == len(cmds) - 1:
        return (idx, sidx, PREDICATE, neg)      # its status falls through
    if any(r.search(cmd) for r in _RET_TRACKS):
        return (idx, sidx, PREDICATE, neg)
    if any(r.search(cmd) for r in _RET_INVERTS):
        return (idx, sidx, PREDICATE, not neg)
    return None


def _helper_calls(line, helps):
    """-> [(column, helper name, argument string)] for each call to a known
    assertion helper. Command position is required, for the reason the
    `for b in ... grep ...` shim list gave the grep reader: a scanner that
    reads a word in a list as a call invents assertions out of prose."""
    out = []
    for name in helps:
        for m in re.finditer(r"(?<![A-Za-z0-9_.-])" + re.escape(name) + r"(?=[ \t])",
                             line):
            if not _is_command_position(line, m.start()):
                continue
            out.append((m.start(), name, line[m.end():_arg_span(line, m.end())]))
    return out


def _resolve_arg(tok, binds):
    """A call-site argument -> the fixed string it names, or None."""
    raw = tok
    if raw[:1] in "'\"" and raw[-1:] == raw[:1] and len(raw) >= 2:
        raw = raw[1:-1]
    m = re.fullmatch(r"\$\{?([A-Za-z_][A-Za-z0-9_]*|[0-9]+)\}?", raw)
    if m:
        return binds.get(m.group(1))
    if not raw or "$" in raw.replace(r"\$", "") or "`" in raw:
        return None
    return raw


def _helper_matches(line, helps, binds):
    """-> [(column, pattern, subject, mode, value)] for each helper call."""
    out = []
    for col, name, args in _helper_calls(line, helps):
        n_idx, s_idx, mode, value = helps[name]
        toks = _tokens(args)
        if len(toks) < n_idx:
            continue
        pat = _resolve_arg(toks[n_idx - 1], binds)
        if not pat:
            continue
        subj = ""
        if s_idx and len(toks) >= s_idx:
            subj = toks[s_idx - 1].strip("\"'")
        if _negated_at(line, col):
            if mode == VERDICT:
                value = NEGATIVE if value == POSITIVE else POSITIVE
            else:
                value = not value
        out.append((col, pat, subj, mode, value))
    return out


def _other_matches(line, binds, helps):
    """Every MATCH on the line that is not a grep, as (column, payload).

    The payload says how the verdict is to be reached: PREDICATE means the
    chain around it decides -- exactly as for a grep, which is the whole
    argument for routing these through `polarity()` rather than giving each
    idiom a reader of its own -- and VERDICT means the helper body already
    answered."""
    out = [(col, (pat, subj, PREDICATE, neg))
           for col, pat, subj, neg in _bracket_matches(line, binds)]
    out += [(col, (pat, subj, mode, value))
            for col, pat, subj, mode, value in _helper_matches(line, helps, binds)]
    return out


_CASE_OPEN = re.compile(r"\bcase\b\s+(.+?)\s+\bin\b")
_ESAC = re.compile(r"(?<![A-Za-z0-9_])esac(?![A-Za-z0-9_])")


def _case_assertions(lines, binds):
    """-> {0-based line: [(pattern, verdict, subject)]} for `case` arms.

    THE ARM CARRIES ITS OWN VERDICT, which is what makes this idiom readable
    without the chain reader: `case "$OUT" in *"X"*) bad "...";; *) ok "...";;
    esac` fails when X is PRESENT, so X is asserted NEGATIVE -- precisely the
    `grep -q X && bad || ok` it replaced.

    A DISPATCH ARM IS NOT AN ASSERTION. `console)` in a stub's argument
    dispatcher names a subcommand, not a string the tool must emit, so only an
    arm with a wildcard is read -- the same line `_glob_literals` draws.
    """
    out = {}
    for line_no, glob, body, word in _case_arms_of(lines):
        if lines[line_no].strip().startswith("#"):
            continue
        verdict = _branch_verdict(body) or UNCLASSIFIED
        for alt in _glob_alternatives(glob):
            for pat in _glob_literals(alt, binds):
                out.setdefault(line_no, []).append(
                    (pat, verdict, word.strip("\"'")))
    return out


def _glob_alternatives(glob):
    """A case arm may list SEVERAL globs: `*apply*|*" plan"*)`.

    MEASURED DEFECT, caught by this row's own first tree run: read as one
    glob, that arm resolved to the literals `apply`, `|` and ` plan` -- and a
    sweep that reports a bare pipe as a string the tool must not emit is the
    report-you-learn-to-dismiss failure the grep reader already had to be
    cured of once. The `|` separates alternatives, so each is its own glob and
    the arm fires when ANY of them matches."""
    out, cur, quote, esc = [], [], None, False
    for ch in glob:
        if esc:
            esc = False
        elif quote == '"' and ch == "\\":
            esc = True
        elif quote:
            if ch == quote:
                quote = None
        elif ch in "'\"":
            quote = ch
        elif ch == "|":
            out.append("".join(cur))
            cur = []
            continue
        cur.append(ch)
    out.append("".join(cur))
    return [a.strip() for a in out if a.strip()]


def _case_arms_of(lines):
    """-> [(0-based line, arm glob, arm body, the case WORD)] over `lines`."""
    out = []
    i = 0
    while i < len(lines):
        if lines[i].strip().startswith("#"):
            i += 1
            continue
        m = _CASE_OPEN.search(lines[i])
        if not m or not _is_command_position(lines[i], m.start()):
            i += 1
            continue
        word = m.group(1).strip()
        # the region from the `in` to the matching `esac`, with its line numbers
        region, depth, j = [], 0, i
        text_from = lines[i][m.end():]
        while j < len(lines):
            piece = text_from if j == i else lines[j]
            depth += len(_CASE_OPEN.findall(piece)) if j > i else 0
            region.append((j, piece))
            if _ESAC.search(piece):
                if depth <= 0:
                    break
                depth -= 1
            j += 1
        for line_no, glob, body in _split_arms(region):
            out.append((line_no, glob, body, word))
        i = j + 1
    return out


def _split_arms(region):
    """-> [(line, arm glob, arm body)] over a `case` region.

    The region is walked as ONE string with its offsets mapped back to lines,
    so a one-line `case ... in *X*) ok "a";; *) bad "b";; esac` and the
    multi-line spelling of the same thing are read by the same code.
    """
    flat, offsets = [], []
    for line_no, piece in region:
        offsets.append((len("".join(flat)), line_no))
        flat.append(piece + "\n")
    text = "".join(flat)

    def line_at(pos):
        got = offsets[0][1]
        for off, line_no in offsets:
            if off <= pos:
                got = line_no
            else:
                break
        return got

    arms, i, n, quote, esc, start = [], 0, len(text), None, False, 0
    while i < n:
        ch = text[i]
        if esc:
            esc = False
        elif quote == '"' and ch == "\\":
            esc = True
        elif quote:
            if ch == quote:
                quote = None
        elif ch in "'\"":
            quote = ch
        elif ch == ";" and text[i:i + 2] == ";;":
            arms.append((start, text[start:i]))
            i += 2
            while i < n and text[i] in " \t\n":
                i += 1
            start = i
            continue
        i += 1
    arms.append((start, text[start:]))
    out = []
    for pos, chunk in arms:
        k, quote, esc, depth = 0, None, False, 0
        close = -1
        while k < len(chunk):
            ch = chunk[k]
            if esc:
                esc = False
            elif quote == '"' and ch == "\\":
                esc = True
            elif quote:
                if ch == quote:
                    quote = None
            elif ch in "'\"":
                quote = ch
            elif ch == "(":
                depth += 1
            elif ch == ")":
                if depth:
                    depth -= 1
                else:
                    close = k
                    break
            k += 1
        if close < 0:
            continue
        glob = chunk[:close].strip()
        if glob.startswith("("):
            glob = glob[1:].strip()
        if _ESAC.search(glob) or "\n" in glob.strip():
            continue
        out.append((line_at(pos + close), glob, chunk[close + 1:]))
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


def match_sites(text):
    """How many syntactic MATCH SITES a suite contains, resolved or not.

    THE DIFFERENCE BETWEEN "NOTHING TO READ" AND "COULD NOT READ IT", and the
    whole reason UNREADABLE_IDIOM can now be empty. `tests/test_report.sh`
    asserts by diffing its output against a committed golden file byte for
    byte, and that assertion cannot pass against a traceback, an empty file or
    a typo -- there is no pattern in it for this family to apply to.

    ZERO SITES MEANS ZERO SITES **IN THE IDIOMS THIS TOOL READS**, which is a
    narrower claim than "this suite asserts no pattern" and the round-1 review
    was right to make it say so. These spellings are NOT counted and a suite
    built on one would report zero sites: `awk '/PAT/'`, `expr "$x" : '.*PAT.*'`,
    a pattern inside `python3 -c`, `[ "${OUT#*PAT}" != "$OUT" ]`, and a grep
    invoked by an absolute path, which `_is_command_position` rejects because
    the word before it is a path element. The guard against that is not this
    function: it is that `tests/test_r64_negative_only.sh` PINS the silent list
    to exactly the suites a human has looked at, so a second suite arriving
    here reddens the gate rather than being waved through.

    COUNTED BEFORE RESOLUTION, WHICH IS THE POINT. If this counted patterns
    instead of sites, a suite whose every pattern names an unresolved variable
    would report zero and be waved through as "asserts nothing" -- a blind
    spot wearing the one label that exempts it from the blind gate, which is
    the F4 shape (an exemption route nobody counts) a third time. A site is a
    grep call, a `[[ ]]` comparison, a call to an assertion helper or a
    wildcard `case` arm, whether or not its pattern resolves.
    """
    helps = helpers(text)
    lines = text.split("\n")
    n = 0
    for line in lines:
        if line.strip().startswith("#"):
            continue
        n += len(_grep_calls(line))
        n += len(_bracket_tests(line))
        n += len(_helper_calls(line, helps))
    for _ln, glob, _body, _word in _case_arms_of(lines):
        parts = _glob_parts(glob)
        if parts and any(k == "star" for k, *_ in parts):
            n += 1
    return n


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
    helps = helpers(text)
    counts = _count_vars(text)
    # A name is APPARATUS when it resolves to a hand-written literal, by
    # EITHER binder: an assignment or a `for` over literals (R-69, finding
    # (b)). `binds` stays untouched so `pattern_of` cannot resolve a loop
    # variable, which takes several values, to one of them.
    samples = set(binds) | set(_literal_loop_vars(text))
    lines = text.split("\n")
    arms = _case_assertions(lines, binds)
    found = {}
    stack = []          # one bool per open brace: True if it opened a diagnostic
    for i, line in enumerate(lines):
        if line.strip().startswith("#"):
            continue
        for pat, verdict, subj in arms.get(i, ()):
            _record(found, pat, subj, verdict, samples, i)
        bare = _mask_expansions(line)
        events = [(col, ch, None) for col, ch in _brace_events(line)]
        events += [(col, "grep", args) for col, args in _grep_calls(line)]
        events += [(col, "match", m) for col, m in _other_matches(line, binds, helps)]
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
                if kind == "match":
                    # R-67: a bracket test, a `=~` match or a call to a
                    # bare-predicate helper. The chain around it is the SAME
                    # chain a grep carries, so `polarity()` reads it unchanged
                    # -- which is the whole argument for routing these through
                    # here rather than giving the idiom a reader of its own.
                    pat, subj, mode, value = payload
                    if mode == VERDICT:
                        _record(found, pat, subj, value, samples, i)
                        continue
                    verdict, _end = polarity(lines, i, counts, binds, helps)
                    if value and verdict in (POSITIVE, NEGATIVE):
                        verdict = POSITIVE if verdict == NEGATIVE else NEGATIVE
                    if verdict == UNCLASSIFIED and _compared_to_literal(lines, i, pat):
                        verdict = POSITIVE
                    _record(found, pat, subj, verdict, samples, i)
                    continue
                if _is_capture(payload):
                    continue    # output captured to a file: a fixture, not an assertion
                pat = pattern_of(payload, binds)
                if not pat:
                    continue
                verdict, _end = polarity(lines, i, counts, binds, helps)
                if _negated_at(line, col) and verdict in (POSITIVE, NEGATIVE):
                    verdict = POSITIVE if verdict == NEGATIVE else NEGATIVE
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
                _record(found, pat, subj, verdict, samples, i)
    return found


def _record(found, pat, subj, verdict, samples, i):
    """Add one classified occurrence, applying the WITNESS demotion.

    ONE PLACE, so the rule cannot hold for greps and quietly not for the
    idioms R-67 taught. The demotion itself is unchanged: a `SAMPLE_` subject
    is apparatus only when the NAME RESOLVES through `bindings()` to a
    hand-written literal, because keying it on the name alone relabelled a
    real assertion as apparatus once already."""
    m_sample = re.fullmatch(r"\$\{?(SAMPLE_[A-Za-z0-9_]*)\}?", subj or "")
    if verdict == POSITIVE and m_sample and m_sample.group(1) in samples:
        verdict = WITNESS
    found.setdefault(pat, {}).setdefault(verdict, []).append(i + 1)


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
    # Suites with NO MATCH SITE AT ALL -- derived, never listed. See match_sites.
    silent = []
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
            if match_sites(text) == 0:
                # NOTHING TO READ, which is not the same as COULD NOT READ IT.
                # The suite carries no grep, bracket test, helper call or
                # wildcard case arm. It stays ENFORCED -- the gate still
                # applies, and the first pattern assertion added to it is read
                # the day it is written -- and it is NAMED below, because this
                # is an exemption from the blind gate and an exemption nobody
                # counts is indistinguishable from a fail-open. What stops the
                # list growing silently is tests/test_r64_negative_only.sh,
                # which pins its membership exactly.
                silent.append(path)
                enforced.append(path)
            elif path in UNREADABLE_IDIOM:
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
          f"{len(silent)} assert no pattern at all; "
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
    if silent:
        print("negative_only: NO PATTERN ASSERTION AT ALL -- these suites carry "
              "no grep, bracket test, helper call or wildcard case arm, so this "
              "gate read them and found nothing of its kind. That is an answer, "
              "not a blind spot: a golden-file diff cannot pass against a "
              "traceback or a typo the way an absence branch can. DERIVED from "
              "the scan every run, so the first pattern assertion added to one "
              "of these moves it out of this list:")
        for s in silent:
            print(f"  {s}")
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

    # ...and since R-67 the ARM ITSELF is an assertion: `*UNEXPECTED*) bad`
    # fails when the string is present, which is the grep negative it replaced.
    # The grep inside the arm's message stays a diagnostic, which is what this
    # case was written to pin and still pins.
    ("a grep inside a failure MESSAGE is a diagnostic, not an assertion", """
case "$(cat "$LOG")" in
  *UNEXPECTED*) bad "CASE 12: it did something odd: $(grep INMESSAGE "$LOG")";;
  *) ok "CASE 12: nothing odd";;
esac
""", {"INMESSAGE": ABSENT, "UNEXPECTED": NEGATIVE}, ["UNEXPECTED"]),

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

    # ---- R-67: the assertion idioms that are NOT greps ----------------------
    # MEASURED, not supposed: 7 of 34 tracked suites were in UNREADABLE_IDIOM
    # because every assertion in them is written in one of the three shapes
    # below. The vacuity family applies to them word for word -- an absence
    # branch nothing requires the tool to satisfy passes against a traceback,
    # an empty file or a typo in its own pattern, and the LANGUAGE the branch
    # is written in changes none of that. Each rule below carries BOTH
    # directions, because R-65 round 2 measured three rules passing a green
    # selftest when ablated, and a case that has never been seen to fail is
    # not evidence.

    ("a BRACKET-SUBSTRING absence branch is a NEGATIVE, as its grep twin is", """
[[ $OUT == *"BRACKETNEG"* ]] \\
  && check "it disappears" 1 \\
  || check "it disappears" 0
""", {"BRACKETNEG": NEGATIVE}, ["BRACKETNEG"]),

    ("...and the same shape asserting PRESENCE is a positive", """
[[ $OUT == *"BRACKETPOS"* ]] \\
  && check "it is emitted" 0 \\
  || check "it is emitted" 1
""", {"BRACKETPOS": POSITIVE}, []),

    ("`!=` INVERTS the branch, so a passing && branch means the string is gone", """
[[ $OUT != *"BRACKETNE"* ]] \\
  && check "it is absent" 0 \\
  || check "it is absent" 1
""", {"BRACKETNE": NEGATIVE}, ["BRACKETNE"]),

    ("a bracket test whose needle does not resolve invents no subject", """
[[ $OUT == *"$_derived"* ]] \\
  && check "x" 1 \\
  || check "x" 0
""", {"$_derived": ABSENT}, []),

    ("a bracket test with no `*` is an EQUALITY, not a substring assertion", """
[[ $RC == "BRACKETEQ" ]] \\
  && check "x" 1 \\
  || check "x" 0
""", {"BRACKETEQ": ABSENT}, []),

    ("the `=~` form is a match too, and its ERE is the pattern", """
[[ $OUT =~ REGEXNEG ]] \\
  && check "it disappears" 1 \\
  || check "it disappears" 0
""", {"REGEXNEG": NEGATIVE}, ["REGEXNEG"]),

    # THE HELPER IS READ THROUGH ITS DEFINITION, NEVER BY NAME (Acceptance iv).
    # A suite that spells its helper differently must not silently fall back
    # into the unread set -- which is the exact defect R-65 round 2 found in
    # the `found and` conjunct, one table further up.
    ("a bare-predicate helper is read through its DEFINITION, not its name", """
peculiarly_named() { [[ $1 == *"$2"* ]]; }
peculiarly_named "$OUT" 'VIAHELPER' \\
  && check "it disappears" 1 \\
  || check "it disappears" 0
""", {"VIAHELPER": NEGATIVE, "$2": ABSENT}, ["VIAHELPER"]),

    ("...and the same helper asserting presence is a positive", """
peculiarly_named() { [[ $1 == *"$2"* ]]; }
peculiarly_named "$OUT" 'VIAHELPERPOS' \\
  && check "it is emitted" 0 \\
  || check "it is emitted" 1
""", {"VIAHELPERPOS": POSITIVE}, []),

    ("a helper whose RETURN does not track the match is NOT a predicate", """
maybe() { [[ $1 == *"$2"* ]] && echo yes; echo "$3"; }
maybe "$OUT" 'NOTAPREDICATE' extra \\
  && check "x" 1 \\
  || check "x" 0
""", {"NOTAPREDICATE": ABSENT}, []),

    ("a helper that DELEGATES to a known predicate is read too", """
inner() { [[ $1 == *"$2"* ]]; }
outer() {
  local c=''
  IFS= read -r -d '' c < "$1"
  inner "$c" "$2"
}
outer "$LOG" 'VIADELEGATE' \\
  && check "it disappears" 1 \\
  || check "it disappears" 0
""", {"VIADELEGATE": NEGATIVE}, ["VIADELEGATE"]),

    ("a positional needle reached through a LOCAL is still the call's second arg", """
lowered() { local h=${1,,} n=${2,,}; [[ $h == *"$n"* ]]; }
lowered "$OUT" 'VIALOCAL' \\
  && check "it disappears" 1 \\
  || check "it disappears" 0
""", {"VIALOCAL": NEGATIVE}, ["VIALOCAL"]),

    ("the `case ... in *PAT*)` idiom is read: `bad` on match is a NEGATIVE", """
case "$OUT" in
  *"CASENEG"*) bad "it must not appear" ;;
  *) ok "it must not appear" ;;
esac
""", {"CASENEG": NEGATIVE}, ["CASENEG"]),

    ("...and `ok` on match is a positive", """
case "$OUT" in *"CASEPOS"*) ok "it is announced";; *) bad "it is not announced";; esac
""", {"CASEPOS": POSITIVE}, []),

    ("a case arm needs BOTH its literals to match, so both are read", """
case "$OUT" in *"CASEA"*"CASEB"*) ok "both";; *) bad "not both";; esac
""", {"CASEA": POSITIVE, "CASEB": POSITIVE}, []),

    ("a DISPATCH arm names a subcommand, not a string the tool must emit", """
case "$1" in
  console) printf '%s\\n' "$RESOLVED" ;;
  *) echo "UNEXPECTED: $*" ;;
esac
""", {"console": ABSENT}, []),

    ("a case arm with no verdict token is UNCLASSIFIED, and counts as cover", """
case "$OUT" in
  *"CASEQUIET"*) _seen=1 ;;
esac
""", {"CASEQUIET": UNCLASSIFIED}, []),

    # THE ARGUMENT ORDER IS THE HELPER'S OWN, AND READING IT BY NAME WOULD BE
    # WRONG IN THIS TREE, not merely fragile. Two suites spell the same helper
    # name with the needle FIRST and the haystack second; two others spell it
    # the other way round. A by-name reader would have reported every haystack
    # variable as a string the tool must emit, and missed every real pattern.
    ("a VERDICT helper in the case idiom, needle FIRST, is read from its body", """
has() { case "$2" in *"$1"*) ok "$3";; *) bad "$3 (missing)";; esac; }
has 'NEEDLEFIRST' "$OUT" "CASE 4: the attribute is named"
""", {"NEEDLEFIRST": POSITIVE}, []),

    ("...and its inverse, whose matching arm is the FAILING one", """
hasnt() { case "$2" in *"$1"*) bad "$3 (found)";; *) ok "$3";; esac; }
hasnt 'NEEDLENOT' "$OUT" "CASE 4b: the attribute is omitted"
""", {"NEEDLENOT": NEGATIVE}, ["NEEDLENOT"]),

    ("a case-bodied BARE predicate returns the match, so its CALL SITE decides", """
held() { case "$2" in *"$1"*) return 0 ;; *) return 1 ;; esac; }
held 'CASEPRED' "$OUT" \\
  && check "it disappears" 1 \\
  || check "it disappears" 0
""", {"CASEPRED": NEGATIVE}, ["CASEPRED"]),

    ("...and the same body returning 1 on the match INVERTS its call sites", """
lacks() { case "$2" in *"$1"*) return 1 ;; *) return 0 ;; esac; }
lacks 'CASEPREDINV' "$OUT" \\
  && check "it is absent" 0 \\
  || check "it is absent" 1
""", {"CASEPREDINV": NEGATIVE}, ["CASEPREDINV"]),

    ("a grep-bodied verdict wrapper may take its pattern DIRECTLY from $1", """
hasre() { if printf '%s' "$2" | grep -E "$1" >/dev/null; then ok "$3"; else bad "$3"; fi; }
hasre 'DIRECTPOS' "$OUT" "CASE 19: the token is rendered"
""", {"DIRECTPOS": POSITIVE, "$1": ABSENT}, []),

    # MEASURED DEFECT, found by this row's own first run over the tree and
    # fixed before anything was written down: read as ONE glob, an arm listing
    # two alternatives resolved to the literals `apply`, `|` and ` plan`, and a
    # sweep that reports a bare pipe as a string the tool must not emit is the
    # report-you-learn-to-dismiss failure the grep reader was cured of at R-65.
    ("a case arm may list SEVERAL globs, and `|` separates them", """
case "$OUT" in
  *"CASEALTA"*|*"CASEALTB"*) bad "neither may appear" ;;
  *) ok "neither appears" ;;
esac
""", {"CASEALTA": NEGATIVE, "CASEALTB": NEGATIVE, "|": ABSENT},
     ["CASEALTA", "CASEALTB"]),

    ("a helper glob that MIXES a positional with literal text is not read", """
prefixed() { [[ $1 == *"pre$2"* ]]; }
prefixed "$OUT" 'MIXEDNEEDLE' \\
  && check "it disappears" 1 \\
  || check "it disappears" 0
""", {"MIXEDNEEDLE": ABSENT, "pre": ABSENT}, []),

    ("an ERE carrying a bare `$` is refused, as R-68 agreed for a binding", """
[[ $OUT =~ ^ANCHORED$ ]] \\
  && check "it disappears" 1 \\
  || check "it disappears" 0
""", {"^ANCHORED$": ABSENT}, []),

    ("...and the same ERE with the dollar ESCAPED resolves", r"""
[[ $OUT =~ ^ESCAPED\$ ]] \
  && check "it disappears" 1 \
  || check "it disappears" 0
""", {r"^ESCAPED\$": NEGATIVE}, [r"^ESCAPED\$"]),

    # ---- R-67 ROUND 1: a leading `!`, and what an `-eq 0` actually means ----
    # Both were found by the round-1 review and they had to move TOGETHER. The
    # ignored `!` recorded an absence branch as POSITIVE -- cover, which keeps
    # a real instance off the report -- while the over-broad `-eq 0` recorded a
    # plain presence assertion as NEGATIVE. In tests/test_n02_secrets.sh, at the
    # output-masking branch spelt `[ "$N02_RC" -eq 0 ] && ! has ...`, the two
    # cancelled and produced the right answer for two wrong reasons, so fixing
    # either alone would have BROKEN that site. That is R-30's "decide which of
    # the three causes before writing anything into the record", arriving as
    # two defects at once.
    #
    # THE LINE NUMBER IS GONE, NOT UPDATED (R-71). This cited that suite by
    # line, and the citation was ALREADY WRONG before it was touched -- the
    # line it named held an unrelated `bash scripts/output.sh`. What exposed it
    # was an unrelated two-line deletion elsewhere in that file shifting the
    # number onto a BLANK line, which is the only thing check_refs can see: it
    # verifies a cited line is not blank, never that it is the right line. A
    # citation that drifts silently until it happens to land on whitespace is
    # worth less than naming the construct, which is what this now does -- the
    # same reason R-67 deleted the line numbers from its own tracker cell.

    ("a leading `!` inverts the branch: `! has ... && check 0` is an ABSENCE", """
has() { [[ $1 == *"$2"* ]]; }
! has "$OUT" 'NEGHELPER' \\
  && check "it is gone" 0 \\
  || check "it is gone" 1
""", {"NEGHELPER": NEGATIVE}, ["NEGHELPER"]),

    ("...and without the `!` the very same line is a positive", """
has() { [[ $1 == *"$2"* ]]; }
has "$OUT" 'POSHELPER' \\
  && check "it is emitted" 0 \\
  || check "it is emitted" 1
""", {"POSHELPER": POSITIVE}, []),

    ("a `!` on a bracket test inverts it too", """
! [[ $OUT == *"NEGBRACKET"* ]] \\
  && check "it is gone" 0 \\
  || check "it is gone" 1
""", {"NEGBRACKET": NEGATIVE}, ["NEGBRACKET"]),

    ("`!` and `!=` CANCEL, as the shell reads them", """
! [[ $OUT != *"CANCELLED"* ]] \\
  && check "it is emitted" 0 \\
  || check "it is emitted" 1
""", {"CANCELLED": POSITIVE}, []),

    # THE MEASURED SHAPE, from tests/test_n05_idempotency.sh:282. The `elif`
    # one line past the `then` block carries an `&&`, and the chain reader took
    # THAT construct's verdict for this grep -- so a PRESENCE assertion read as
    # an absence one the moment its `!` was honoured.
    ("`if ! grep -q X; then bad` REQUIRES X, and a later `elif` is not its verdict", """
if ! grep -q 'MUSTBETHERE' "$COPY"; then
  bad "the plant did not apply"
elif [ "$(native)" = "fail" ] && grep -qF 'OTHERSTRING' "$LOG"; then
  ok "it is reached and its equality can fail"
else
  bad "it is reached and its equality can fail"
fi
""", {"MUSTBETHERE": POSITIVE, "OTHERSTRING": POSITIVE}, []),

    # ...and the converse of the `-eq 0` narrowing. The ACCEPTING direction is
    # the COUNTZERO case far above: `_n=$(grep -c X f)` then `[ "$_n" -eq 0 ]`
    # IS an absence test, and still reads as one.
    ("an `-eq 0` on a plain exit status is NOT an absence test", """
has() { [[ $1 == *"$2"* ]]; }
if [ "$RC" -eq 0 ] && has "$OUT" 'STILLPRESENT'; then
  check "the value still passes through" 0
else
  check "the value still passes through" 1
fi
""", {"STILLPRESENT": POSITIVE}, []),

    # ---- R-67 ROUND 2: the spellings the TREE uses -------------------------
    # The round-1 fixtures for the count rule used `_n=$(grep -c ...)`, which
    # occurs in NO tracked suite. R-30's per-axis distinctness rule names that
    # exactly: a fixture whose spelling no reached path uses cannot detect
    # hardcoding to it, and round 2 measured the consequence -- the dominant
    # quoted spelling went unrecognised, so an absence branch recorded
    # POSITIVE, which is COVER. These cases are written in the tree's spelling.

    ("a QUOTED command substitution is still a count", """
_m="$(grep -ac 'QCOUNT' <<<"$OUT")"
[ "$_m" -eq 0 ] \\
  && check "it is absent" 0 \\
  || check "it is absent" 1
""", {"QCOUNT": NEGATIVE}, ["QCOUNT"]),

    ("...and `| wc -l` counts as well as `grep -c`", """
_k="$(grep 'WCCOUNT' "$OUT" | wc -l)"
[ "$_k" -eq 0 ] \\
  && check "it is absent" 0 \\
  || check "it is absent" 1
""", {"WCCOUNT": NEGATIVE}, ["WCCOUNT"]),

    ("...and the count form written as an `if` rather than as a chain", """
_n="$(grep -c 'IFCOUNT' "$OUT")"
if [ "$_n" -eq 0 ]; then
  check "it is absent" 0
else
  check "it is absent" 1
fi
""", {"IFCOUNT": NEGATIVE}, ["IFCOUNT"]),

    ("...while a count REQUIRED to be non-zero stays a positive", """
_p="$(grep -ac 'GECOUNT' "$OUT")"
[ "$_p" -ge 1 ] \\
  && check "it is emitted" 0 \\
  || check "it is emitted" 1
""", {"GECOUNT": POSITIVE}, []),

    ("a `!` INSIDE the brackets inverts, exactly as one before them does", """
[[ ! "$OUT" == *"BANGINSIDE"* ]] \\
  && check "it is gone" 0 \\
  || check "it is gone" 1
""", {"BANGINSIDE": NEGATIVE}, ["BANGINSIDE"]),

    ("a `!` negates a whole PIPELINE, not just the word after it", """
if ! printf '%s' "$OUT" | grep -q 'BANGPIPE'; then
  check "it is gone" 0
fi
""", {"BANGPIPE": NEGATIVE}, ["BANGPIPE"]),

    ("...and a whole BRACE GROUP", """
if ! { grep -q 'BANGGROUP' "$F"; }; then
  check "it is gone" 0
fi
""", {"BANGGROUP": NEGATIVE}, ["BANGGROUP"]),

    # THE CONVERSE, and it is the one the tool found for itself: the sweep
    # reported tests/test_n09_guide.sh:246 the moment the count rule was
    # widened, because the last `&&` on that line sits INSIDE a quoted awk
    # program and a naive scan started the command segment at the `!` that
    # follows it. A POSITIVE assertion read as a negated one.
    ("a `!` inside a QUOTED awk program is not a shell negation", """
STEPS="$(printf '%s' "$SECTION" | awk '/^### 9b\\./{f=1} f&&/^### /&&!/^### 9b\\./{exit} f' | grep -E 'INAWK')"
[ -n "$STEPS" ] \\
  && ok "the section has runnable steps" \\
  || bad "the section has runnable steps"
""", {"INAWK": POSITIVE}, []),

    # ========================================================================
    # R-69. A CHAIN'S VERDICT BELONGS TO THE GREP'S OWN LOGICAL COMMAND, and
    # a grep whose output is CAPTURED is judged through the VARIABLE NAME.
    # Both halves are needed at once: delimiting alone would lose every
    # `N=$(grep -c ...)` assertion, and the name link alone would leave the
    # fourteen-line walk reading a later construct's verdict as this one's.
    # EVERY CASE HERE IS WRITTEN IN BOTH DIRECTIONS, because a one-direction
    # rule is how a classifier acquires a fail-open it cannot see.
    # ========================================================================
    ("a verdict in a LATER construct is not this grep's", """
grep -q 'OWNCMD' "$F"
echo "   an unrelated line"
grep -q 'OTHER' "$F" \\
  && check "the other construct" 0 \\
  || check "the other construct" 1
""", {"OWNCMD": UNCLASSIFIED, "OTHER": POSITIVE}, []),

    ("...while a verdict in the grep's OWN command still decides", """
grep -q 'SAMECMD' "$F" \\
  && check "its own" 0 \\
  || check "its own" 1
""", {"SAMECMD": POSITIVE}, []),

    ("an `if` CONDITION's `&&` belongs to the condition, not to a chain", """
if [ -f "$F" ] && grep -q 'IFCHAIN' "$F"; then
  printf 'found\\n'
fi
check "a later assertion entirely" 1
""", {"IFCHAIN": UNCLASSIFIED}, []),

    ("...and the then-branch decides when the condition carries the grep", """
if [ -f "$F" ] && grep -q 'IFCOND' "$F"; then
  ok "it is there"
else
  bad "it is there"
fi
""", {"IFCOND": POSITIVE}, []),

    ("...and its inverse, where the then-branch is the FAILING one", """
if [ -f "$F" ] && grep -q 'IFCONDNEG' "$F"; then
  bad "it is gone"
else
  ok "it is gone"
fi
""", {"IFCONDNEG": NEGATIVE}, ["IFCONDNEG"]),

    ("a `||` inside a COMMAND SUBSTITUTION does not end the chain", """
grep -q 'SUBSHELLOR' <<< "$(cat "$F" || true)" \\
  && check "the substitution's || is not the chain's" 0 \\
  || check "the substitution's || is not the chain's" 1
""", {"SUBSHELLOR": POSITIVE}, []),

    ("a captured count REQUIRED to be zero is an absence assertion", """
_c="$(grep -c 'CAPEQZERO' "$F")"
[ "$_c" -eq 0 ] \\
  && check "it is gone" 0 \\
  || check "it is gone" 1
""", {"CAPEQZERO": NEGATIVE}, ["CAPEQZERO"]),

    ("a captured match REQUIRED to be non-empty is a positive", """
_v="$(grep 'CAPNONEMPTY' "$F")"
[ -n "$_v" ] \\
  && ok "it is there" \\
  || bad "it is there"
""", {"CAPNONEMPTY": POSITIVE}, []),

    ("...and one required to be EMPTY is an absence assertion", """
_w="$(grep 'CAPEMPTY' "$F")"
[ -z "$_w" ] \\
  && ok "it is gone" \\
  || bad "it is gone"
""", {"CAPEMPTY": NEGATIVE}, ["CAPEMPTY"]),

    ("a captured count compared to a LITERAL by `=` reads like `-eq`", """
_n="$(grep -c 'CAPLITERAL' "$F")"
[ "$_n" = "3" ] \\
  && ok "all three arrived" \\
  || bad "all three arrived"
""", {"CAPLITERAL": POSITIVE}, []),

    ("...and a literal zero by `=` inverts it exactly as `-eq 0` does", """
_z="$(grep -c 'CAPLITZERO' "$F")"
[ "$_z" = "0" ] \\
  && ok "none arrived" \\
  || bad "none arrived"
""", {"CAPLITZERO": NEGATIVE}, ["CAPLITZERO"]),

    ("a capture compared to ANOTHER VARIABLE says nothing either way", """
_s="$(grep -c 'CAPOTHERVAR' "$F")"
[ "$_s" = "$WANT" ] \\
  && ok "they agree" \\
  || bad "they agree"
""", {"CAPOTHERVAR": UNCLASSIFIED}, []),

    ("a capture used as a HAYSTACK is linked by name too", """
has() { [[ $1 == *"$2"* ]]; }
_line="$(grep -a 'CAPHAY' "$CALLS" | tail -1)"
has "$_line" "CAPNEEDLE" \\
  && check "the captured line carries it" 0 \\
  || check "the captured line carries it" 1
""", {"CAPHAY": POSITIVE, "CAPNEEDLE": POSITIVE}, []),

    ("...and its inverse, where the FAILING substring test is the pass", """
has() { [[ $1 == *"$2"* ]]; }
_line2="$(grep -a 'CAPHAYNOT' "$CALLS" | tail -1)"
has "$_line2" "CAPNEEDLENOT" \\
  && check "it must NOT carry it" 1 \\
  || check "it must NOT carry it" 0
""", {"CAPHAYNOT": NEGATIVE, "CAPNEEDLENOT": NEGATIVE},
     ["CAPHAYNOT", "CAPNEEDLENOT"]),

    ("a REBOUND variable breaks the link, because the value is not the match", """
_r="$(grep -c 'CAPREBOUND' "$F")"
_r="$(printf '%s' 7)"
[ "$_r" -ge 1 ] \\
  && ok "seven" \\
  || bad "seven"
""", {"CAPREBOUND": UNCLASSIFIED}, []),

    # R-69, closing finding (a) of R-68's triage. A single-quoted value is
    # verbatim, so a `$` in it is a determined character whatever it means to
    # the regex engine downstream. BOTH DIRECTIONS, because the rule that was
    # written first resolved only the literal-dollar case and refused the
    # anchor -- and then refused nothing in the tree but a binding this row
    # had itself just added.
    ("a `$` INSIDE a single-quoted value is a literal dollar, not an anchor", """
P_LIT='-z "$OUT"'
grep -qF "$P_LIT" "$SRC" \\
  && check "the clause is in the source" 0 \\
  || check "the clause is in the source" 1
""", {'-z "$OUT"': POSITIVE}, []),

    ("...and a TRAILING `$` resolves too -- single quotes expand nothing", """
P_ANCHOR='^foo$'
grep -qE "$P_ANCHOR" "$SRC" \\
  && check "anchored" 0 \\
  || check "anchored" 1
""", {"^foo$": POSITIVE}, []),

    # R-69, finding (b). A `for` over hand-written literals binds its variable
    # to apparatus exactly as an assignment does, so a witness loop must
    # demote to WITNESS rather than count as a positive -- the uncounted
    # exemption shape, one binder further out.
    ("a witness loop over hand-written literals is apparatus, not a positive", """
P_ALT='aaa|bbb'
for SAMPLE_ALT in '  aaa here' '  bbb here'; do
  grep -qE "$P_ALT" <<< "$SAMPLE_ALT" \\
    && ok "the pattern still matches it" \\
    || bad "the pattern still matches it"
done
if grep -qE "$P_ALT" "$F"; then
  bad "it is gone"
else
  ok "it is gone"
fi
""", {"aaa|bbb": {WITNESS, NEGATIVE}}, []),

    ("...and the TREE'S spelling of it, broken over continuation lines", """
P_ALT3='eee|fff'
for SAMPLE_CONT in '  eee here' \\
                   '  fff here'; do
  grep -qE "$P_ALT3" <<< "$SAMPLE_CONT" \\
    && ok "the pattern still matches it" \\
    || bad "the pattern still matches it"
done
if grep -qE "$P_ALT3" "$F"; then
  bad "it is gone"
else
  ok "it is gone"
fi
""", {"eee|fff": {WITNESS, NEGATIVE}}, []),

    # ROUND-1 REVIEW, FINDING 1. `A || B && C` parses as `(A || B) && C`, so C
    # runs with B never attempted. The question a polarity asks is not "does
    # the found branch reach a pass" but "does the pass REQUIRE the find", and
    # those differ exactly here.
    ("a `||` BEFORE the first `&&` means the verdict does not require the match", """
[ -f "$F" ] || grep -q 'DISJUNCT' "$F" \\
  && check "either way will do" 0 \\
  || check "either way will do" 1
""", {"DISJUNCT": UNCLASSIFIED}, []),

    ("...while the same chain with no leading `||` still requires it", """
grep -q 'CONJUNCT' "$F" \\
  && check "only this way" 0 \\
  || check "only this way" 1
""", {"CONJUNCT": POSITIVE}, []),

    # ...and the same question asked of a CAPTURE's test line, which is read
    # by _chain_verdict rather than by polarity's own chain reader. Round-2
    # ablation caught that guard with no case behind it -- the shape the
    # round-1 review had just raised twice, in surface added to answer it.
    ("a `||` in a CAPTURE's test line means the verdict does not require it", """
_d="$(grep -c 'CAPDISJUNCT' "$F")"
[ -f "$F" ] || [ "$_d" -ge 1 ] \\
  && ok "either way will do" \\
  || bad "either way will do"
""", {"CAPDISJUNCT": UNCLASSIFIED}, []),

    # ROUND-2 REVIEW, FINDING 2: _chain_verdict's own `if`-condition guard had
    # no case -- it could be ablated with the suite green. Written in the
    # tree's spelling, a capture tested through an `if` header.
    ("a `||` in a CAPTURE's `if` header means the verdict does not require it", """
_ih="$(grep -c 'CAPIFDISJ' "$F")"
if [ "$_ih" -ge 1 ] || [ -f other ]; then
  ok "either way will do"
fi
""", {"CAPIFDISJ": UNCLASSIFIED}, []),

    ("...while the same header joined by `&&` does require it", """
_ic="$(grep -c 'CAPIFCONJ' "$F")"
if [ "$_ic" -ge 1 ] && [ -f other ]; then
  ok "both are needed"
fi
""", {"CAPIFCONJ": POSITIVE}, []),

    # ROUND-2 REVIEW, FINDING 4. `grep -c` prints `0`, so a count capture is
    # never empty and a substring test against it says nothing either.
    ("a COUNT capture used as a HAYSTACK says nothing: it is `0`, not empty", """
has() { [[ $1 == *"$2"* ]]; }
_cnt="$(grep -c 'CAPCOUNTHAY' "$F")"
has "$_cnt" "0" \\
  && check "the count is zero" 0 \\
  || check "the count is zero" 1
""", {"CAPCOUNTHAY": UNCLASSIFIED}, []),

    ("...while a captured MATCH as a haystack still is", """
has() { [[ $1 == *"$2"* ]]; }
_mh="$(grep 'CAPMATCHHAY' "$F")"
has "$_mh" "NEEDLEHAY" \\
  && check "the captured line carries it" 0 \\
  || check "the captured line carries it" 1
""", {"CAPMATCHHAY": POSITIVE, "NEEDLEHAY": POSITIVE}, []),

    ("...and an `if` CONDITION's `||` says the same thing", """
if [ -f "$F" ] || grep -q 'IFDISJUNCT' "$F"; then
  ok "either way will do"
fi
""", {"IFDISJUNCT": UNCLASSIFIED}, []),

    ("...while an `if` condition joined by `&&` does require it", """
if [ -f "$F" ] && grep -q 'IFCONJUNCT' "$F"; then
  ok "both are needed"
fi
""", {"IFCONJUNCT": POSITIVE}, []),

    # ROUND-1 REVIEW, FINDING 3: a capture tested through an `if` HEADER, which
    # is how tests/test_o08_golden.sh writes it, had no case at all -- the
    # branch could be ablated to `if False:` with the suite still green.
    ("a captured count tested through an `if` HEADER is read", """
_h="$(grep -c 'CAPIFHDR' "$F")"
if [ "$_h" -ge 1 ]; then
  ok "it is there"
else
  bad "it is there"
fi
""", {"CAPIFHDR": POSITIVE}, []),

    ("...and its inverse, where the then-branch is the absence", """
_h2="$(grep -c 'CAPIFHDRNEG' "$F")"
if [ "$_h2" -eq 0 ]; then
  ok "it is gone"
else
  bad "it is gone"
fi
""", {"CAPIFHDRNEG": NEGATIVE}, ["CAPIFHDRNEG"]),

    ("a captured count required to be `-gt 0` is a positive", """
_g="$(grep -c 'CAPGT' "$F")"
[ "$_g" -gt 0 ] \\
  && ok "at least one arrived" \\
  || bad "at least one arrived"
""", {"CAPGT": POSITIVE}, []),

    # ROUND-1 REVIEW, FINDING 5. `grep -c` prints `0` on no match, so a COUNT
    # capture is never empty and the emptiness mapping says nothing at all.
    ("`-n` on a COUNT capture says nothing: a count is never empty", """
_cn="$(grep -c 'CAPCOUNTN' "$F")"
[ -n "$_cn" ] \\
  && ok "non-empty" \\
  || bad "non-empty"
""", {"CAPCOUNTN": UNCLASSIFIED}, []),

    ("...while `-n` on a captured MATCH still is a positive", """
_mn="$(grep 'CAPMATCHN' "$F")"
[ -n "$_mn" ] \\
  && ok "non-empty" \\
  || bad "non-empty"
""", {"CAPMATCHN": POSITIVE}, []),

    ("...but a loop over a LIVE expansion is not apparatus", """
P_ALT2='ccc|ddd'
for SAMPLE_LIVE in $(cat "$F"); do
  grep -qE "$P_ALT2" <<< "$SAMPLE_LIVE" \\
    && ok "it matches" \\
    || bad "it matches"
done
""", {"ccc|ddd": POSITIVE}, []),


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

    # MATCH SITES, BOTH DIRECTIONS. `match_sites() == 0` is what lets a suite
    # out of the blind gate without an UNREADABLE_IDIOM entry, so it is an
    # exemption route and the fail-open it could become is the converse: a
    # suite whose patterns all fail to resolve must still COUNT as having
    # assertions, or it would be waved through as "asserts nothing".
    for name, text, want in (
        ("a golden-file diff suite has no match site at all", """
ACTUAL="$(bash "$REPORT" "$FIXTURE")"
DIFF_OUTPUT="$(diff <(printf '%s\\n' "$ACTUAL") "$EXPECTED" 2>&1)"
if [ -z "$DIFF_OUTPUT" ]; then
  check "it matches the golden file byte for byte" 0
else
  check "it matches the golden file byte for byte" 1
fi
""", 0),
        ("...but an UNRESOLVED grep pattern is still a site", """
grep -q "$_derived" "$OUT" \\
  && check "x" 1 \\
  || check "x" 0
""", 1),
        ("...and so is a bracket test whose needle does not resolve", """
[[ $OUT == *"$_derived"* ]] && check "x" 0
""", 1),
        ("a DISPATCH arm is not a site", """
case "$1" in
  console) run_it ;;
esac
""", 0),
        ("...but a wildcard arm is", """
case "$OUT" in
  *"X"*) ok "a" ;;
esac
""", 1),
    ):
        got = match_sites(text)
        if got != want:
            failures.append(f"match_sites: {name}: got {got}, expected {want}")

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
