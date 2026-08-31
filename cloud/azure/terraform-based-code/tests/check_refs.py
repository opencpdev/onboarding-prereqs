#!/usr/bin/env python3
"""check_refs.py — fail on comments that cite something which does not exist.

R-30. Comments in this repo are not commentary, they are CLAIMS: several of them
are the stated justification for a design decision. In K-03 a comment asserted
that validation.tf carried an advisory `check` warning on any departure from
report-only Conditional Access. No such check existed — and that fiction was the
entire justification for treating `state` as an unconstrained passthrough, while
an enforcing value passed every gate silently. Nothing in the toolchain could
have caught it, because no gate reads comments.

This does. It parses every comment in the track's .tf / .tftest.hcl files and
verifies that each reference to a `check "..."`, a `run "..."`, or a
`tests/data/*.yaml` fixture points at something that actually exists.

Deliberately NARROW, so it can run on every commit without crying wolf:
  - `check` refs must be snake_case with 2+ underscores (real check names look
    like `aks_apiserver_subnet_size`); this rejects prose such as "no such check
    existed" or "advisory-check helpers", which an earlier, looser version of
    this script flagged 14 times.
  - fixture refs must be hyphenated (`bad-ca-state.yaml`), so generic mentions
    of "input.yaml" as a concept are not treated as file references.
  - `run` refs are validated quoted, and ALSO unquoted when the name ends in a
    run-naming-convention suffix (`_fails`, `_passes`, ...). An earlier version
    of this file claimed "run refs must already be quoted, which prose never
    is" — that was an unverified claim, and false: two unquoted references are
    in active use (main.tf and tests/access.tftest.hcl), and both went
    unvalidated. The form ALSO requires a `run ` or backtick context token
    immediately before the name, without which prose like "the run_fails path"
    fails the commit (a false positive introduced and caught during R-30's own
    review). Re-measured after adding that requirement: **1** real hit, not the
    2 an earlier version of this sentence claimed — the context token excluded
    `main.tf`'s own reference, the very one cited here as motivation. See
    KNOWN GAPS.

KNOWN GAPS — stated precisely, because an earlier version of this block
understated two of them (R-30 review findings 7 and 5):
  - Bare (unquoted) run names are validated only when BOTH hold: the name ends
    in `_fails`/`_passes`/`_clean_for_now`, AND a `run ` or backtick token
    immediately precedes it. Measured on the current tree: 38 of 114 run names
    carry those suffixes, so a bare reference to any of the other 76 is NOT
    validated — e.g. the seven runs whose names END in `_hardcoded` (derived;
    an eighth, `..._read_not_hardcoded_on`, contains the word but ends
    differently, which is why this says END rather than `*hardcoded*`) — and the context requirement
    means a suffixed name with no preceding token is missed too — main.tf's
    reference to `bad_access_null_rbac_fails` is exactly that case and remains
    uncovered. Net: 1 bare ref validated. (Every number above is printed by this
    script's own `--verbose` universe line — re-derive from there, never by hand.
    That line was EXTENDED to emit the suffixed count precisely because this
    parenthetical once claimed the numbers came from it while the 38 did not
    appear there at all. Earlier versions also cited a LINE NUMBER here, which
    this item's own edits then moved, and quoted 113 runs after adding one of
    the two runs it added.)
  - Fixture refs must contain a HYPHEN. The two non-hyphenated fixtures
    (`valid.yaml`, `minimal.yaml`) are therefore unvalidated: a typo such as
    `valod.yaml` is missed.
  - A reference split across two comment lines.
  - A fixture cited without its `.yaml` suffix.
  - A `check.x_y` with only one underscore.
  - References living in `.rego`, `.cue`, `.md` or the tracker files, which this
    script does not read at all.

Exit 0 = clean, 1 = at least one dangling reference.
Usage: python3 tests/check_refs.py [--verbose | --selftest]
"""

import glob
import os
import re
import subprocess
import sys

# Comment forms that carry claims. HCL uses `#`; `//` appears in .cue but this
# script only walks .tf/.tftest.hcl, where `#` is the convention.
COMMENT = re.compile(r"#(.*)$")

CHECK_REF = re.compile(r'check[."\s]+([a-z]+(?:_[a-z0-9]+){2,})')
RUN_REF = re.compile(r'run "([^"]+)"')
# Unquoted run names are in active use in comments; validate the ones that
# follow the suite's naming convention.
# Requires a `run`/backtick context token immediately before the name — without
# it, prose like "the run_fails path is untested" would fail the commit (a false
# positive introduced and caught in R-30's own review).
RUN_REF_BARE = re.compile(
    r"(?:\brun\s+|`)([a-z][a-z0-9_]*_(?:fails|passes|clean_for_now))\b"
)
FIXTURE_REF = re.compile(r"\b([a-z][a-z0-9]*(?:-[a-z0-9]+)+\.yaml)\b")


def tracked_markdown():
    """Markdown files git actually tracks, so gitignored notes cannot block a commit."""
    try:
        out = subprocess.run(["git", "ls-files", "*.md", "**/*.md"],
                             capture_output=True, text=True, check=True).stdout
    except (OSError, subprocess.CalledProcessError):
        # Outside a work tree (or no git) there is no way to ask what is
        # tracked, so fall back to a recursive glob rather than silently
        # checking nothing — but keep `claude-chat-memory.md` excluded by NAME.
        # A root-only glob was degraded on both axes: it missed nested files AND
        # re-admitted the one file this function exists to keep out.
        return sorted(f for f in glob.glob("**/*.md", recursive=True)
                      if os.path.basename(f) != "claude-chat-memory.md")
    return sorted({p for p in out.split("\n") if p.endswith(".md")})


def _cells(line):
    """Split a markdown table row into cells, honouring backslash-escaped pipes.

    GFM removes exactly ONE leading and ONE trailing pipe. An unbounded
    `.strip("|")` collapsed a RUN of edge pipes, so legal rows with an unpadded
    empty first or last cell were undercounted and flagged: `| 1 | 2 ||` is three
    cells, not two. That was a commit-blocking false positive on legal markdown,
    and its advice ("write it as `\\|`") was nonsense for a row containing no
    unescaped pipe. This file's own `empty trailing cell` case (`| 1 | 2 | |` ->
    3) already fixed the intended semantics; the stripping did not match it.
    """
    s = line.strip()
    if s.startswith("|"):
        s = s[1:]
    if s.endswith("|"):
        # PARITY, not `endswith("\\|")`: a cell ending in an ESCAPED BACKSLASH
        # followed by a real delimiter (`| 1 | c:\\\\|`) looks escaped but is not.
        # An even-length backslash run before the final pipe means the pipe is a
        # delimiter; odd means the pipe itself is escaped.
        run = len(s) - 1 - len(s[:-1].rstrip("\\"))
        if run % 2 == 0:
            s = s[:-1]
    out, buf, esc = [], "", False
    for ch in s:
        if esc:
            buf += ch if ch == "|" else "\\" + ch
            esc = False
        elif ch == "\\":
            esc = True
        elif ch == "|":
            out.append(buf)
            buf = ""
        else:
            buf += ch
    out.append(buf)
    return out


def _delimiter_shaped(s):
    """True when every cell is `-`/`--`/`---` with optional alignment colons.

    GFM admits ONE or more hyphens per cell (the spec's own example uses `:-:`),
    so an earlier `-{3,}` requirement here REJECTED legal separators — `|-|-|`,
    `|--|--|`, `|:--|:-:|--:|` — and in a `pass_filenames: false` hook that is a
    commit blocked with no legal fix except rewriting valid markdown. Shape
    alone does not decide anything: `| - | - |` is also a common "n/a" data row.
    In GFM the delimiter row is POSITIONAL — it is only the line immediately
    after a header — so `table_arity` decides by position and uses this only to
    ask "could this be a delimiter row?".
    """
    cells = _cells(s)
    return bool(cells) and all(
        re.fullmatch(r":?-+:?", c.strip()) for c in cells
    )


def table_arity(paths):
    """Rows whose cell count disagrees with their table's header row.

    R-31. An unescaped `|` inside a table cell silently splits the row. For a DATA
    row the table still renders — GFM pads short rows and drops excess cells —
    so the failure is silent cell loss or shift rather than a visibly broken
    table, which is exactly why such a defect survives review. This item did it to its own record cell (a
    shell pipe inside a quoted grep command produced 7 fields in a 6-column
    table) and the defect went unnoticed through repeated review, because
    nothing else reads markdown. An ad-hoc assertion in a throwaway script does
    not prevent the next occurrence; `ARITY_CASES` below does.
    `tracker-status.md`'s J-03 row carried the same defect independently, which
    is how a second instance was found.

    A false positive here is worse than a false negative: the hook runs with
    `pass_filenames: false`, so one blocks EVERY commit, and if the markdown it
    rejects is legal there is no fix but to rewrite valid documents. Several
    such classes were found by seeding, each AFTER the guard had shipped
    "verified" — reading gitignored files, two adjacent tables, fenced examples,
    and legal short or alignment-marked separators. That list is illustrative,
    not a count: every attempt to number it went stale within a round. The
    history is why the recognition below is POSITIONAL rather than
    shape-guessing, and why every case lives in `ARITY_CASES`.

    KNOWN GAPS, stated because the dangling-reference check documents its own
    and silence would read as "none":
      - Tables written WITHOUT a leading pipe (`A | B` over `--|--`) are not
        seen at all; the row scan requires a leading `|`.
      - Blockquoted tables (`> | A | B |`) are likewise not seen.
      - A table indented 4+ spaces INSIDE a list item renders as a real table in
        GFM but is skipped here, because the same indentation is also how an
        indented code block is written and a false positive is the worse error.
      - An UNTERMINATED fence disables checking for the rest of the file. This
        is a deliberate false NEGATIVE: fence matching is length-aware
        (CommonMark's rule), so a ``` line inside a ````-fenced block no longer
        closes it — an earlier length-normalising version both flagged a row
        inside a legal example and missed a real break after it.
      - A GFM-legal SHORT data row (fewer cells than the header) is FLAGGED.
        That is intended — a short row silently shifts its values left of the
        columns they belong to — but it is a style the spec permits, and the fix
        is to pad the row rather than to escape anything.
      - Two tables with NO blank line between them: in GFM the second table's
        header is a DATA row of the first (a table ends only at a blank line or
        another block element), so a cell silently lost there is missed. The
        positional design treats it as a new table instead.
      - A literal pipe inside an inline code span is NOT exempt — markdown does
        not exempt it either, so flagging it is correct and `\\|` is the fix.
    """
    bad = []
    for path in paths:
        try:
            lines = open(path, encoding="utf-8").read().split("\n")
        except OSError:
            continue
        header_n, lineno_of_header = None, None
        fence = None
        i = 0
        while i < len(lines):
            raw = lines[i]
            lineno = i + 1
            s = raw.strip()

            # Fenced blocks: a table shown as an EXAMPLE is not a table. This is
            # how one documents the broken form the check exists to reject, so
            # not excluding it made the check reject its own documentation.
            m = re.match(r"(`{3,}|~{3,})", s)
            if m:
                run = m.group(1)
                if fence is None:
                    fence = run
                elif run[0] == fence[0] and len(run) >= len(fence):
                    # CommonMark: a closing fence must use the same character and
                    # be at least as long as the opener. Normalising every fence
                    # to three characters made a ``` line INSIDE a ````-fenced
                    # block close the outer block — which both flagged a row
                    # inside a legal example (a commit-blocking false positive)
                    # and then missed a real break after it. Length-aware
                    # matching fixes both; the residual is a pure false negative
                    # when a fence is never closed, which this file's stated
                    # priority prefers to a false positive.
                    fence = None
                header_n = None
                i += 1
                continue
            if fence is not None:
                i += 1
                continue

            # Indented code block (see KNOWN GAPS for the list-item trade-off).
            if raw.startswith("    ") or raw.startswith("\t"):
                if not s.startswith("|"):
                    header_n = None
                i += 1
                continue

            if not s:
                # A BLANK line does not reset the column count: this repo's
                # trackers put blank lines between long table rows, and
                # resetting on any non-table line made every row after a blank
                # its own "header", never compared. That hid the very row this
                # check was written for.
                i += 1
                continue
            if not s.startswith("|"):
                header_n = None
                i += 1
                continue

            n = len(_cells(s))
            nxt = lines[i + 1].strip() if i + 1 < len(lines) else ""

            # POSITIONAL: a header is a table line whose SUCCESSOR could be a
            # delimiter row. Deciding this by position rather than by dash count
            # is what makes `| - | - |` mid-body a DATA row, two adjacent tables
            # independent, and legal 1-dash/aligned separators acceptable.
            if nxt.startswith("|") and _delimiter_shaped(nxt):
                sep_n = len(_cells(nxt))
                if n != sep_n:
                    # The header's own arity is checked BEFORE it becomes the
                    # reference; assigning straight from the separator made a
                    # broken header silently become the thing rows were
                    # compared against.
                    bad.append((path, lineno, n, sep_n, lineno + 1, "separator"))
                header_n = sep_n
                lineno_of_header = lineno
                i += 2          # consume the delimiter row with the header
                continue

            if header_n is None:
                header_n = n
                lineno_of_header = lineno
                i += 1
                continue
            if n != header_n:
                bad.append((path, lineno, n, header_n, lineno_of_header, "header"))
            i += 1
    return bad


# The arity guard's regression suite, COMMITTED rather than run ad-hoc.
#
# MOST cases are ones that got a WRONG answer at some point, several of them
# commit-blocking false positives found only after the guard had shipped
# "verified". Deliberately not counted: an earlier version of this note said
# "four of them", and measurement showed the five cases named
# below are zero-kill CONTROLS that never got a wrong answer — `legal 1-dash separator`,
# `legal 2-dash separator`, `empty trailing cell`, `header straight after a
# paragraph` and `dash-only n/a row, correct arity`. Those are KEPT on purpose:
# a control that pins intended behaviour is worth having even though no mutant
# distinguishes it, and labelling them here is what stops the next author
# mistaking them for coverage. The lesson this item earned is that an assertion
# living in a throwaway script prevents nothing.
#
# Expectations are the FULL reported tuples `(lineno, got, want, ref, kind)`,
# not a boolean. A boolean could not distinguish "flagged the right line" from
# "flagged a line" — measured: reverting the header off-by-one, stubbing the
# distinct-message branch, and restoring the loose separator test each left a
# boolean suite at 17/17 while all three were regressions.
_S = "| A | B | C |\n|---|---|---|\n"
ARITY_CASES = [
    ("broken header", "| A | B a | b | C |\n|---|---|---|\n| 1 | 2 | 3 |\n",
     [(1, 4, 3, 2, "separator")]),
    ("too many cells", _S + "| 1 | 2 | 3 | 4 |\n", [(3, 4, 3, 1, "header")]),
    ("too few cells", _S + "| 1 | 2 |\n", [(3, 2, 3, 1, "header")]),
    ("escaped pipe is one cell", _S + "| 1 | a \\| b | 3 |\n", []),
    ("break after a blank line", _S + "| 1 | 2 | 3 |\n\n| 1 | 2 | 3 | 4 |\n",
     [(5, 4, 3, 1, "header")]),
    ("two adjacent tables", "| A | B |\n|---|---|\n| 1 | 2 |\n\n"
     "| X | Y | Z |\n|---|---|---|\n| 3 | 4 | 5 |\n", []),
    ("adjacent tables, real break in the 2nd", "| A | B |\n|---|---|\n| 1 | 2 |\n\n"
     "| X | Y | Z |\n|---|---|---|\n| 3 | 4 |\n", [(7, 2, 3, 5, "header")]),
    ("three adjacent tables", "| A |\n|---|\n| 1 |\n\n| A | B |\n|---|---|\n"
     "| 1 | 2 |\n\n| A | B | C |\n|---|---|---|\n| 1 | 2 | 3 |\n", []),
    ("backtick-fenced example", "text\n\n```markdown\n| A | B |\n|---|---|\n"
     "| 1 | 2 | 3 |\n```\n", []),
    ("tilde-fenced example", "text\n\n~~~\n| A | B |\n|---|---|\n| 1 | 2 | 3 |\n~~~\n", []),
    ("indented code block", "text:\n\n    | A | B |\n    |---|---|\n    | 1 | 2 | 3 |\n", []),
    # The expectation here was written as (8,...,6) by hand and the tuple
    # comparison rejected it: the fence occupies lines 1-5, so the real table's
    # header is line 7 and its broken row is line 9. A boolean expectation would
    # have passed the wrong answer silently — this case is the demonstration.
    # Pins LENGTH-AWARE fence matching, which no other case kills. A ``` line
    # inside a ````-fenced block must NOT close it: normalising fence length
    # made line 5 (inside a legal example) flag AND hid the real break on line
    # 11 — a false positive and a false negative from one bug.
    ("3-backtick line inside a 4-backtick fence",
     "````markdown\n```\n| A | B |\n|---|---|\n| 1 | 2 | 3 |\n```\n````\n\n"
     + _S + "| 1 | 2 |\n", [(11, 2, 3, 9, "header")]),
    ("real break after a fenced example", "```\n| A | B |\n|---|---|\n| 1 | 2 | 3 |\n```\n\n"
     + _S + "| 1 | 2 |\n", [(9, 2, 3, 7, "header")]),
    # The discriminating case for POSITIONAL separator recognition. A shape-based
    # test treats `| - | - |` as a separator and flags line 4 (the GOOD row);
    # positional recognition flags line 3, the actually-wrong row. A boolean
    # expectation cannot tell those two apart — which is why this file asserts
    # tuples.
    ("dash-only n/a row is a DATA row",
     _S + "| - | - |\n| 1 | 2 | 3 |\n", [(3, 2, 3, 1, "header")]),
    ("dash-only n/a row, correct arity", _S + "| 1 | 2 | 3 |\n| - | - | - |\n"
     "| 4 | 5 | 6 |\n", []),
    # GFM admits ONE or more dashes; `-{3,}` rejected these and blocked commits
    # on legal markdown. Adjacent tables make the rejection visible, because the
    # unrecognised separator left the previous table's column count in force.
    ("legal 1-dash separator", "| A | B |\n|-|-|\n| 1 | 2 |\n", []),
    ("legal 2-dash separator", "| A | B |\n|--|--|\n| 1 | 2 |\n", []),
    ("adjacent tables, short separators", "| A | B |\n|-|-|\n| 1 | 2 |\n\n"
     "| X | Y | Z |\n|-|-|-|\n| 3 | 4 | 5 |\n", []),
    ("adjacent tables, alignment separators", "| A | B |\n|:--|--:|\n| 1 | 2 |\n\n"
     "| X | Y | Z |\n|:--|:-:|--:|\n| 3 | 4 | 5 |\n", []),
    ("alignment separator, real break", "| A | B | C |\n|:--|:-:|--:|\n| 1 | 2 |\n",
     [(3, 2, 3, 1, "header")]),
    # Discriminates STRICT `_delimiter_shaped` from the loose
    # `set(s) <= set("|-: \t")` test it replaced. A colon-only row contains no
    # dash, so strict correctly treats it as a DATA row (flagging line 2, the
    # actually-wrong row) while loose mistakes it for a delimiter and reports two
    # findings, neither at line 2. Without this case, restoring the loose test
    # left the suite fully green — checked, so the strict test is load-bearing
    # rather than decorative.
    ("colon-only row is a DATA row", "| A | B | C |\n| : | : |\n| 1 | 2 | 3 |\n",
     [(2, 2, 3, 1, "header")]),
    ("table at EOF, no trailing newline", _S + "| 1 | 2 | 3 |", []),
    ("header straight after a paragraph", "prose here\n" + _S + "| 1 | 2 | 3 |\n", []),
    # These two pin the `header_n = None` resets, which NO earlier case killed:
    # both survived every planted defect with the suite fully green. A stray
    # pipe line with no delimiter successor is not a table in GFM, so it must
    # not be measured against the table above it. The stray row's arity is
    # deliberately DIFFERENT from that table's, or the case proves nothing.
    ("stray pipe line after prose does not join the table above",
     "| A | B |\n|---|---|\n| 1 | 2 |\n\nprose\n\n| x | y | z |\n", []),
    ("stray pipe line after a fenced block does not join the table above",
     "| A | B |\n|---|---|\n| 1 | 2 |\n\n```\ncode\n```\n\n| x | y | z |\n", []),
    # F1: GFM removes ONE edge pipe, so these are 3-cell rows, not 2.
    ("unpadded empty trailing cell", _S + "| 1 | 2 ||\n", []),
    ("unpadded empty leading cell", _S + "|| 1 | 2 |\n", []),
    ("header with an unpadded empty cell", "| A | B ||\n|---|---|---|\n| 1 | 2 | 3 |\n", []),
    # Backslash-run PARITY. `| 1 | c:\\\\|` ends in an ESCAPED BACKSLASH followed by
    # a real delimiter, so it is a 2-cell row. Testing `endswith("\\\\|")` instead of
    # counting the run treated the delimiter as escaped and over-counted to 3.
    ("escaped backslash before the trailing pipe",
     "| A | B |\n|---|---|\n| 1 | c:\\\\|\n", []),
    # ...and the odd-run case must still be treated as an escaped PIPE: here the
    # final cell legitimately ends in a literal pipe, so the row is 2 cells with
    # no trailing delimiter at all.
    ("escaped pipe as the final character",
     "| A | B |\n|---|---|\n| 1 | a \\|\n", []),
    ("empty trailing cell", _S + "| 1 | 2 | |\n", []),
]


def arity_message(got, want, ref, kind):
    """The operator-facing half of an arity finding.

    Extracted so `selftest` can assert it. THREE distinct shapes (separator /
    too many / too few), and conflating the first two produced a self-contradictory pointer: the broken-HEADER case flagged
    the header's own line while simultaneously calling the separator "the
    header". Stubbing that distinction left a suite that only checked
    `table_arity`'s return value fully green.

    The CONSEQUENCE also differs, and stating it wrongly was worse than saying
    nothing. Only a header/delimiter mismatch stops GFM recognising the table at
    all. A data row with the wrong count still RENDERS — GFM pads a short row and
    drops the excess from a long one — so the failure is silent cell loss or
    shift, not a visibly broken table. That is why this repo's own 7-in-6 defect
    went unnoticed through repeated review: had rendering broken, someone would
    have seen it. And the pipe-escaping advice only applies when there are too
    MANY cells; telling an operator with a too-SHORT row to escape a pipe that
    does not exist is nonsense.
    """
    if kind == "separator":
        where = (f"the separator on line {ref} declares {want} columns, so GFM "
                 f"will not recognise this as a table at all")
    elif got > want:
        where = (f"this table's header (line {ref}) has {want}, so the extra "
                 f"cells are silently dropped when rendered")
    else:
        where = (f"this table's header (line {ref}) has {want}, so the row is "
                 f"silently padded on the right, and any cell omitted mid-row "
                 f"shifts the rest of its values left of their columns")
    advice = ("An unescaped pipe inside a cell splits the row; write it as `\\|`."
              if got > want else
              "Add the missing cell — or, if this table's HEADER carries an "
              "unescaped pipe, escape it THERE: escaping one in this row would "
              "lower the count further.")
    return f"{got} cells, but {where}. {advice}"


# The three message shapes, asserted so the branch that chooses between them
# cannot be stubbed without a failure. Known gap, recorded rather than implied:
# the separator case's advice TAIL is unasserted, and stubbing it alone leaves
# this suite green.
MESSAGE_CASES = [
    ((4, 3, 2, "separator"),
     "4 cells, but the separator on line 2 declares 3 columns, so GFM will not "
     "recognise this as a table at all. An unescaped pipe inside a cell splits "
     "the row; write it as `\\|`."),
    # Too MANY vs too FEW must differ: the consequence differs (dropped vs
    # shifted) and so does the advice. Telling an operator with a short row to
    # escape a pipe that does not exist is nonsense, and an unconditional
    # advice string did exactly that.
    ((4, 3, 1, "header"),
     "4 cells, but this table's header (line 1) has 3, so the extra cells are "
     "silently dropped when rendered. An unescaped pipe inside a cell splits "
     "the row; write it as `\\|`."),
    ((2, 3, 1, "header"),
     "2 cells, but this table's header (line 1) has 3, so the row is silently "
     "padded on the right, and any cell omitted mid-row shifts the rest of its "
     "values left of their columns. Add the missing cell — or, if this table's "
     "HEADER carries an unescaped pipe, escape it THERE: escaping one in this "
     "row would lower the count further."),
]


def selftest():
    """Run ARITY_CASES against table_arity, comparing full reported tuples."""
    import tempfile

    failures = []
    with tempfile.TemporaryDirectory() as d:
        path = os.path.join(d, "case.md")
        for name, body, expect in ARITY_CASES:
            with open(path, "w", encoding="utf-8") as fh:
                fh.write(body)
            got = [tuple(r[1:]) for r in table_arity([path])]
            want = [tuple(e) for e in expect]
            ok = got == want
            if not ok:
                failures.append(name)
            print(f"  {'ok  ' if ok else 'FAIL'} {name:44s} {got}")
            if not ok:
                print(f"       expected {want}")
    for args, expect in MESSAGE_CASES:
        got_msg = arity_message(*args)
        ok = got_msg == expect  # exact, not startswith: a prefix comparison
        # left the separator case's advice tail unasserted, and stubbing that
        # tail alone kept the suite green.
        if not ok:
            failures.append(f"message{args}")
        print(f"  {'ok  ' if ok else 'FAIL'} message {args[3]:<10} {got_msg[:58]}")
        if not ok:
            print(f"       expected to start with {expect!r}")

    total = len(ARITY_CASES) + len(MESSAGE_CASES)
    print(f"\ncheck_refs selftest: {total - len(failures)}"
          f"/{total} cases as expected "
          f"(full tuples and rendered messages, not booleans — see ARITY_CASES).")
    if failures:
        print("FAILED: " + ", ".join(failures))
        return 1
    return 0


def sources():
    return sorted(
        glob.glob("*.tf") + glob.glob("modules/*/*.tf") + glob.glob("tests/*.tftest.hcl")
    )


def main():
    if "--selftest" in sys.argv:
        return selftest()
    verbose = "--verbose" in sys.argv
    files = sources()
    if not files:
        print("check_refs: no .tf/.tftest.hcl files found — wrong working directory?")
        return 1

    blob = {f: open(f, encoding="utf-8").read() for f in files}
    joined = "\n".join(blob.values())

    # The universe of things a comment is allowed to point at.
    checks = set(re.findall(r'^check "([^"]+)"', joined, re.M))
    runs = set(re.findall(r'^run "([^"]+)"', joined, re.M))
    fixtures = {os.path.basename(p) for p in glob.glob("tests/data/*.yaml")}

    dangling = []
    for path, text in blob.items():
        for lineno, line in enumerate(text.split("\n"), 1):
            m = COMMENT.search(line)
            if not m:
                continue
            comment = m.group(1)
            for name in sorted(set(CHECK_REF.findall(comment))):
                if name not in checks:
                    dangling.append((path, lineno, "check", name))
            for name in sorted(set(RUN_REF.findall(comment))):
                if name not in runs:
                    dangling.append((path, lineno, "run", name))
            for name in sorted(set(RUN_REF_BARE.findall(comment))):
                if name not in runs:
                    dangling.append((path, lineno, "run(bare)", name))
            for name in sorted(set(FIXTURE_REF.findall(comment))):
                if name not in fixtures:
                    dangling.append((path, lineno, "fixture", name))

    # R-31: markdown table arity. Separate from the dangling-reference scan
    # because it reads .md, not .tf — but reported through the same gate, since
    # a silently-destroyed table is the same failure as a dangling citation:
    # a record that no longer says what it appears to say.
    # TRACKED markdown only. `glob("*.md")` also read `claude-chat-memory.md`,
    # which is repo-wide gitignored ON PURPOSE and must never be committed — so a
    # stray table row there would have blocked EVERY commit with no legal fix
    # (`pass_filenames: false`, so the hook fires on any touched file). That is a
    # gate the operator cannot satisfy, introduced by the very check meant to
    # protect the records. `git ls-files` also fixes the reverse gap: the hook's
    # `files:` regex matches `.md` at any depth while the glob read only the root.
    md = tracked_markdown()
    arity = table_arity(md)

    # A VACUOUS arity scan must not pass quietly. `git ls-files` can succeed with
    # EMPTY output (a fresh index), and the count printed below appears only under
    # --verbose, which the pre-commit hook does not pass — so without this the
    # real gate would report success having read nothing at all.
    if not md:
        print("check_refs: FAIL — no tracked markdown found, so the table-arity "
              "check\nscanned NOTHING and its success would be vacuous. If this is "
              "a fresh\nindex, `git add` the markdown first.")
        return 1

    if verbose or dangling or arity:
        # The suffixed count is printed because the docstring's KNOWN GAPS cite it.
        # It used to be a hand count, went stale twice inside a single item, and the
        # note claiming it came from this line was itself false until the line
        # actually emitted it. (No review-round number is cited: R-31 accumulated
        # three incompatible round/batch numbering frames, so a round number is
        # not a stable identifier. Round references that merely DATE a change
        # remain fine and are still used elsewhere; what is avoided here is using
        # one as the sole POINTER to a specific finding.)
        suffixed = {r for r in runs
                    if r.endswith(("_fails", "_passes", "_clean_for_now"))}
        print(
            f"check_refs: {len(files)} files | universe: "
            f"{len(checks)} checks, {len(runs)} runs, {len(fixtures)} fixtures "
            f"({len(suffixed)} runs suffix-validatable, "
            f"{len(runs) - len(suffixed)} not); "
            # Printed so a VACUOUS arity scan is visible: `git ls-files` can
            # succeed with empty output (a fresh index), and the check would
            # then pass having read nothing at all.
            f"{len(md)} tracked markdown file(s) scanned for table arity"
        )

    for path, lineno, kind, name in dangling:
        print(f"  DANGLING {kind:8s} {path}:{lineno} -> {name}")

    for path, lineno, got, want, ref, kind in arity:
        print(f"  TABLE ARITY {path}:{lineno} -> {arity_message(got, want, ref, kind)}")

    # Both summaries print when both fire. `if arity and not dangling` hid the
    # arity summary in exactly the noisiest case; the exit code
    # was right, but the operator lost the count.
    if arity:
        print(
            f"\ncheck_refs: FAIL — {len(arity)} markdown table row(s) have the "
            f"wrong cell count.\nA data row with the wrong count still RENDERS, with cells "
            f"dropped or shifted,\nso the record silently stops saying what it "
            f"appears to say."
        )

    if dangling:
        print(
            f"\ncheck_refs: FAIL — {len(dangling)} comment(s) cite something that "
            f"does not exist.\nEither create it, or fix the comment. A comment that "
            f"describes a guard which\nisn't there is worse than no comment: it is "
            f"load-bearing documentation that lies."
        )

    if dangling or arity:
        return 1

    if verbose:
        print("check_refs: OK — every cited check/run/fixture exists, "
              "every markdown table row has its header's cell count.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
