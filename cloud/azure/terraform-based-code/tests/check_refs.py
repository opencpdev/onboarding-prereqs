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

R-33 widened it to the SHELL suites' `CASE n` citations (tests/*.sh,
scripts/*.sh). Before that, **37** citations across 13 shell files were verified
by nobody. (NOT 117, which an earlier version of this sentence and of R-33's row
both claimed: 117 is every `CASE n` OCCURRENCE, and 80 of those are the banner
DEFINITIONS themselves — which this scan explicitly treats as definitions, not
citations. That is precisely the defect R-33's own row mocks two sentences into
its Task cell, where an earlier figure of "42" turned out to be a count of LINES
containing "CASE". Derived: 117 occurrences = 80 definitions + 37 citations, of
which 6 share a banner line.)
— the same class this script exists to catch, in the files that had just
become a real gate (`task test` runs them as of M-05). The widening is
RETROACTIVE: the script re-reads every file on every run, so it catches bad
citations in suites written long before it, which is why deferring it cost
nothing and why it was safe to schedule late.

`CASE n` is a DIFFERENT KIND from the three above, and the difference is the
whole design: `check`/`run`/fixture names are GLOBAL, so a citation anywhere may
point at a definition anywhere. `CASE 12` is FILE-LOCAL — it means different
things in tests/test_install.sh and tests/test_m05_tasks.sh — so resolving it
globally would accept a citation aimed at an unrelated suite. See `case_refs`
for the three-way rule (local / qualified / refused-as-ambiguous) and for why a
file that defines no cases must name the file it cites.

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


# ---- R-33: `CASE n` citations in shell suites --------------------------------
# A DEFINITION is a banner at COLUMN ZERO: `# CASE 12 — ...`. The column matters
# and is not pedantry — prose inside a case's own comment block routinely says
# "CASE 7 only pre-sets the variable", and an earlier hand-count of cases was
# wrong by one for exactly that reason. Indented, it is a citation; at column
# zero, a definition.
# The separator is REQUIRED, and it is derived rather than chosen: all 80 case
# banners in the four suites are `# CASE N — ...`. Matching on column zero alone
# was not enough, and I proved it by breaking it — rewrapping a comment in
# scripts/test.sh put `# CASE 24 in tests/...` at column zero, and the checker
# read that citation as a DEFINITION, so the file silently "defined" a case it
# merely mentions. Requiring the em-dash also excludes the one column-zero prose
# line in the suites (`# CASE 30's ...`), which is why a naive banner grep
# returns 32 where there are 31 cases.
CASE_DEF = re.compile("^# CASE (\\d+) \u2014")
CASE_CITE = re.compile(r"\bCASE (\d+)\b")
# A citation may name its file: `CASE 9 in tests/test_m05_tasks.sh`.
#
# SAME LINE, and that constraint is load-bearing in the SAFE direction. Like
# RUN_REF above, this matches per line, so a qualified citation wrapped across
# two comment lines reads as a BARE one. In a file that defines no cases that
# produces a FALSE FAILURE — loud, and fixed by unwrapping — never a silent
# pass. (I tripped exactly this while qualifying scripts/test.sh: the wrap made
# `CASE 22 in` and its filename land on different lines and the scan flagged it.
# Good. The alternative, joining continuation lines, would buy tidier comments
# at the cost of a rule nobody can eyeball.)
CASE_QUALIFIED = re.compile(r"\bCASE (\d+) in ([\w./-]+\.sh)\b")
# ANY `CASE n in <token>`, so a filename that lost its `.sh` is REPORTED rather
# than falling through to the bare branch — where it silently resolved against
# the CITING file's own cases, inverting the file-locality the design rests on.
# That was a silent mis-resolution, the one direction this checker must not have.
CASE_QUAL_ANY = re.compile(r"\bCASE (\d+) in ([\w./-]+)")
# Heredoc openers, so generated content is not mistaken for source. A
# `# CASE n —` at column zero inside a heredoc registered as a phantom
# DEFINITION of the enclosing script — silent, and reachable, since
# tests/test_m05_tasks.sh writes its fake suites with heredocs.
#
# THIS REGEX IS THE SECOND ATTEMPT. The first was `<<-?\s*['\"]?(\w+)...`
# with a comment claiming `<<<` "cannot match". Review disproved that in one
# line: the pattern was UNANCHORED, so on `grep -q foo <<< "some text"` it
# retried at the second `<` and opened a heredoc named `some` — swallowing the
# rest of the file, definitions and citations alike, with no report. Four more
# shapes did the same: `<<EOF` inside a comment, inside a string, a
# backslash-quoted delimiter, and a second opener on the same line.
#   (?<!<) and the finditer below reject `<<<` properly;
#   (\\?)  accepts `cat <<\\EOF`;
#   (-?)   records whether a tab-stripped terminator is legal.
# The delimiter class is `[A-Za-z0-9_]+`, DIGIT-INITIAL INCLUDED: `cat <<9EOF`
# is legal bash (verified by running it), and rejecting it meant the body was
# scanned as source — a phantom definition, silent. `<<<` is still excluded:
# `<` is not in the class and the lookbehind blocks the retry at the second `<`.
HEREDOC_OPEN = re.compile(r"(?<!<)<<(-?)\s*(\\?)(['\"]?)([A-Za-z0-9_]+)\3")


def _quoted_spans(line):
    """(start, end) of each quoted run, so an opener inside a string is ignored."""
    spans, i = [], 0
    while i < len(line):
        if line[i] in "'\"":
            j = line.find(line[i], i + 1)
            if j == -1:
                break
            spans.append((i, j))
            i = j + 1
        else:
            i += 1
    return spans


def _heredoc_openers(line):
    """Heredocs opened on this line as (delimiter, tab_stripped).

    Openers inside quotes or after an unquoted `#` are not openers. Note a
    quoted DELIMITER (`<<'EOF'`) is still found: the match begins at `<<`,
    before the quote, so it is not inside the span.
    """
    spans = _quoted_spans(line)
    cut = len(line)
    for i, ch in enumerate(line):
        # Bash starts a comment at `#` only when it BEGINS A WORD. An earlier
        # version of this loop cut at any unquoted `#`, which silently killed a
        # real opener on lines like `x=${f#pre}; cat <<EOF` — the body was then
        # scanned as source and its fake banner became a phantom DEFINITION.
        # `${v#...}` occurs three times in the scanned files, one of them in the
        # file that writes fake suites via heredocs, so this was reachable.
        if (ch == "#"
                and (i == 0 or line[i - 1] in " \t;&|(")
                and not any(a < i < b for a, b in spans)):
            cut = i
            break
    out = []
    for m in HEREDOC_OPEN.finditer(line[:cut]):
        if any(a < m.start() < b for a, b in spans):
            continue
        out.append((m.group(4), bool(m.group(1))))
    return out


def shell_sources():
    return sorted(glob.glob("tests/*.sh") + glob.glob("scripts/*.sh"))


def case_refs(paths, count=False):
    """Dangling `CASE n` citations, as (path, lineno, kind, name).

    FILE-LOCAL resolution, which is what makes this kind different from
    `check`/`run`/fixture names: `CASE 12` in tests/test_install.sh and `CASE
    12` in tests/test_m05_tasks.sh are different cases, so a global universe
    would happily accept a citation pointing at an unrelated suite.

    Three outcomes:
      * the file DEFINES cases -> a bare `CASE n` must be one of ITS OWN;
      * the file defines NONE   -> a bare `CASE n` is refused as ambiguous,
        because a reader cannot tell which suite is meant. It must be written
        `CASE n in <file>.sh`;
      * a QUALIFIED citation resolves against the named file, wherever it is.

    KNOWN GAPS. Scoped deliberately: this enumerates the gaps BELOW, and every
    one of THOSE fails in the safe direction (a missed check or a loud false
    failure). It is not a claim that no other gap exists — an earlier version
    said "every one … never a silent pass" while two silent-pass paths sat
    unlisted (a `#` expansion killing a heredoc opener, and a digit-initial
    delimiter). Both are now FIXED rather than listed, which is the right
    disposition for a silent pass; a gap belongs here only if it is safe:
      * `CASES 9 and 24` (plural) matches nothing — the regex needs `CASE `
        followed by digits. Unchecked, not mis-checked.
      * `CASE 9-12` (a range) matches only 9; 12 is unchecked.
      * lowercase `case 5` matches nothing.
      * `CASE 30's` (possessive) IS matched — the word boundary sits before the
        apostrophe — so possessive prose is checked, which is what caught the
        one column-zero prose line in the suites.
      * a banner written with a hyphen or colon instead of the em-dash stops
        being a DEFINITION. That is LOUD only for a case that is actually
        CITED — its citations then dangle. Measured: **55** of the 80 banners
        are cited by nothing, so degrading one of those is SILENT. An earlier
        version claimed the loud outcome unconditionally (over-broad), and the
        version after it said 56 — which was the figure under the OLD
        banner-lines-skipped-whole rule, stale inside the very commit whose fix
        changed it. Re-derive with the checker's own resolution, counting
        qualified cross-file citations, or the number comes out 56 again.
      * a citation naming a file that does not exist is reported as a dangling
        qualified reference rather than being skipped.
      * prose of the shape `CASE 1 in the same file` is reported as
        `case(malformed) '1 in the'` — a LOUD false positive, since `in` is
        followed by a word that is not a `.sh` path. Write such prose as
        "CASE 1 of this file" to avoid it.
    """
    def source_lines(body, path=None, problems=None):
        """(lineno, line) for SOURCE lines, skipping heredoc bodies.

        Used for BOTH definition collection and citation scanning — the shared
        view is the point, since an earlier version skipped heredocs only when
        scanning citations, leaving the phantom DEFINITION intact.

        An UNTERMINATED heredoc is REPORTED rather than silently swallowing the
        rest of the file. That guard also covers the shape nothing else can
        distinguish: `x=$(( 1 << n ))` looks exactly like an opener named `n`,
        whose terminator never arrives — so instead of guessing, the file fails
        loudly and a human decides.
        """
        stack = []
        raw = body.split("\n")
        # A trailing `\` is a LINE CONTINUATION, so `cat <<\` + `EOF` is a
        # heredoc with delimiter EOF. Scanned separately, the opener line ends
        # before its delimiter and no opener was found — body read as source,
        # phantom definition, silent. Joined here for OPENER DETECTION only;
        # the yielded line numbers and text stay per physical line, since every
        # citation report cites one.
        joined = []
        acc = ""
        for l in raw:
            if l.endswith("\\"):
                acc += l[:-1]
                joined.append(None)
            else:
                joined.append(acc + l)
                acc = ""
        for lineno, line in enumerate(raw, 1):
            if stack:
                delim, dash, _ = stack[0]
                probe = line.lstrip("\t") if dash else line
                if probe == delim:
                    stack.pop(0)
                continue
            probe = joined[lineno - 1]
            if probe is not None:
                for delim, dash in _heredoc_openers(probe):
                    stack.append((delim, dash, lineno))
            yield lineno, line
        if stack and problems is not None:
            delim, _, ln = stack[0]
            problems.append((path, ln, "heredoc(unterminated)", delim))

    text = {p: open(p, encoding="utf-8").read() for p in paths}
    problems = []
    lines = {p: list(source_lines(b, p, problems)) for p, b in text.items()}
    defs = {}
    for p in text:
        defs[p] = {m.group(1) for m in
                   (CASE_DEF.match(l) for _, l in lines[p]) if m}
    def _target(fname):
        """Cases defined by the file a qualified citation NAMES.

        Matched as a PATH SUFFIX, not a basename: keying on basename made the
        directory decorative, so `CASE 3 in bogus/dir/a.sh` resolved against
        the real `a.sh`. An ambiguous suffix (two scanned files ending the same
        way) resolves to nothing and is reported, which is the safe direction.
        """
        hits = [d for q, d in defs.items()
                if q == fname or q.endswith(os.sep + fname)]
        return hits[0] if len(hits) == 1 else None

    dangling = list(problems)
    scanned = 0
    for p in text:
        local = defs[p]
        for lineno, line in lines[p]:
            # The banner DEFINES its own number, but the REST of the line is
            # ordinary prose and may cite other cases. Skipping the whole line
            # hid 6 such citations in the real suites — including the only
            # citation of tests/test_preflight.sh's CASE 5, which sits on
            # CASE 8's banner, so renaming CASE 5 passed silently against an
            # Acceptance clause requiring it to fail.
            line = CASE_DEF.sub("", line, count=1)
            # EVERY line, not just comments — unlike the three kinds above,
            # which are comment-only because their whole point is that COMMENTS
            # are claims. `CASE n` also appears in CODE as an operator-visible
            # label (tests/test_install.sh: `have_space 900 "CASE 5 (real
            # provider install)"`, and two `check "CASE 7 fixture applied ..."`
            # strings). Those are citations too: rename CASE 7 and they silently
            # become wrong. Measured before widening — scanning every line adds
            # ZERO dangling reports on the current tree, so the extra coverage
            # is free. The residual risk is NOT the loud one an earlier version
            # of this comment claimed: generated content containing a banner
            # would have registered as a phantom DEFINITION — silent — which is
            # why heredoc bodies are skipped above. What remains is a fixture
            # emitting a `# CASE n` CITATION for a case absent from its own
            # file, outside a heredoc; that fails loudly, and no file does it.
            comment = line
            for num, fname in CASE_QUAL_ANY.findall(comment):
                scanned += 1   # qualified citations count too, or the printed
                               # total silently excludes a whole branch
                if not fname.endswith(".sh"):
                    dangling.append((p, lineno, "case(malformed)",
                                     "%s in %s" % (num, fname)))
                    continue
                target = _target(fname)
                if target is None or num not in target:
                    dangling.append((p, lineno, "case(qualified)",
                                     "%s in %s" % (num, fname)))
            # Qualified hits are stripped so the bare scan cannot re-report them.
            rest = CASE_QUAL_ANY.sub("", comment)
            for num in sorted(set(CASE_CITE.findall(rest))):
                scanned += 1
                if local:
                    if num not in local:
                        dangling.append((p, lineno, "case", num))
                else:
                    dangling.append((p, lineno, "case(unqualified)", num))
    return (dangling, scanned) if count else dangling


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



# =============================================================================
# R-33: `CASE n` citations in the shell suites.
#
# WHY THIS KIND IS DIFFERENT FROM EVERY OTHER ONE HERE: `check`, `run` and
# fixture names are GLOBAL — a citation anywhere may point at a definition
# anywhere. `CASE n` is FILE-LOCAL: `CASE 12` means something different in
# tests/test_install.sh than in tests/test_m05_tasks.sh, so resolving it
# against a global universe would accept a citation that points at a case in
# a completely unrelated suite. Every case below exists to pin that.
#
# AND A RULE THE ROW DID NOT ANTICIPATE, forced by measuring the real tree:
# `scripts/test.sh` carries 4 `CASE n` citations and defines NO cases — they
# refer to cases in tests/test_m05_tasks.sh. A purely file-local rule would
# call all four dangling, which is wrong; but leaving them unqualified is also
# wrong, because a reader of scripts/test.sh cannot tell WHICH file's CASE 9 is
# meant. So a citation in a file that defines no cases must NAME the file, and
# the checker resolves it there.
#
# Each case is (name, {filename: content}, expected dangling tuples).
# =============================================================================
_DEF = '# CASE %d — a case banner\n'
CASE_CASES = [
    ("local citation resolves",
     {"a.sh": _DEF % 1 + "# see CASE 1 for why\n"},
     []),
    ("citation of a case that does not exist in this file is DANGLING",
     {"a.sh": _DEF % 2 + "# see CASE 1 for why\n"},
     [("a.sh", 2, "case", "1")]),
    # REWRITTEN: this case used to be {"a.sh": "# nothing defined here"} with an
    # expectation of []. That fixture contained NO CITATION, so it asserted
    # nothing about deletion or dangling and would pass for any scanner that
    # never invents a report. Its NAME was a false claim, which is the standard
    # CLAUDE.md holds names and comments to. Now it deletes a case that IS cited.
    ("a case deleted from the file makes its citation dangle",
     {"a.sh": _DEF % 1 + "# superseded by CASE 3, which was deleted\n"},
     [("a.sh", 2, "case", "3")]),
    # finding 1 [high]: a banner line was skipped WHOLE, so a citation sharing
    # it was invisible. Six such citations exist in the real suites, and
    # tests/test_preflight.sh's CASE 5 is cited ONLY on CASE 8's banner — so
    # renaming CASE 5 gave rc 0, silently, against an Acceptance clause that
    # says a renamed case must fail the scan.
    ("a citation sharing a banner line is still scanned",
     {"a.sh": "# CASE 8 — az absent. Distinct from CASE 5 (present but idle):\n"},
     [("a.sh", 1, "case", "5")]),
    ("...and resolves when that co-located case exists",
     {"a.sh": _DEF % 5 + "# CASE 8 — distinct from CASE 5 (present but idle):\n"},
     []),
    # finding 3 [med]: a qualified citation whose filename lost its `.sh`
    # fell through to the BARE branch and resolved against the citing file's
    # own cases — a SILENT mis-resolution that inverts the file-locality the
    # whole design rests on.
    ("a qualified citation missing its .sh suffix is refused, not mis-resolved",
     {"a.sh": _DEF % 9, "b.sh": _DEF % 9 + "# see CASE 9 in a for the probe\n"},
     [("b.sh", 2, "case(malformed)", "9 in a")]),
    # finding 5 [med-low]: the directory in a qualified citation was decorative,
    # because resolution keyed on basename alone.
    ("a qualified citation's DIRECTORY must match, not just the basename",
     {"a.sh": _DEF % 3, "b.sh": "# see CASE 3 in bogus/dir/a.sh\n"},
     [("b.sh", 1, "case(qualified)", "3 in bogus/dir/a.sh")]),
    # finding 4 [med]: a `# CASE n —` at column zero INSIDE A HEREDOC registered
    # as a phantom DEFINITION of the enclosing script — silent, and reachable,
    # since tests/test_m05_tasks.sh writes fake suites via heredocs.
    # ---- heredoc shapes, every one of which was a SILENT pass ------------
    # Review broke my first heredoc fix seven ways. Each case below is one of
    # them; all shared the same failure direction — generated content read as
    # source, or real source silently skipped — which is the only direction
    # that matters here.
    ("a HERESTRING does not open a heredoc",
     {"a.sh": _DEF % 1 + 'grep -q foo <<< "some text"\n# see CASE 4\n'},
     [("a.sh", 3, "case", "4")]),
    ("`<<EOF` inside a COMMENT does not open a heredoc",
     {"a.sh": _DEF % 1 + "# we used cat <<EOF here once\n# see CASE 4\n"},
     [("a.sh", 3, "case", "4")]),
    ("`<<EOF` inside a STRING does not open a heredoc",
     {"a.sh": _DEF % 1 + 'echo "run cat <<EOF now"\n# see CASE 4\n'},
     [("a.sh", 3, "case", "4")]),
    ("a backslash-quoted delimiter still opens one",
     {"a.sh": _DEF % 1 + "cat <<\\EOF\n# CASE 7 — fake\nEOF\n# see CASE 7\n"},
     [("a.sh", 5, "case", "7")]),
    ("TWO heredocs opened on one line: both bodies are skipped",
     {"a.sh": _DEF % 1 + "cmd <<A <<B\n# CASE 7 — fake\nA\n"
              "# CASE 8 — fake\nB\n# see CASE 8\n"},
     [("a.sh", 7, "case", "8")]),
    ("a terminator must be at column 0 unless the opener used `<<-`",
     {"a.sh": _DEF % 1 + "cat <<EOF\n# CASE 7 — fake\n  EOF\nEOF\n# see CASE 7\n"},
     [("a.sh", 6, "case", "7")]),
    # A REGRESSION I introduced while fixing the previous round: the `#` cut
    # treated ANY unquoted `#` as a comment. Bash starts a comment only at the
    # start of a WORD, so `${f#tests/}` on an opener line killed the opener and
    # the heredoc body was scanned as source — a phantom DEFINITION, silent.
    # `${v#...}` occurs 3x in the scanned files, one of them in the very file
    # that writes fake suites via heredocs.
    ("a `#` inside ${...} does not kill a real heredoc opener",
     {"a.sh": _DEF % 1 + "x=${f#pre}; cat <<EOF\n# CASE 7 — fake\nEOF\n# see CASE 7\n"},
     [("a.sh", 5, "case", "7")]),
    # Bash accepts a digit-initial delimiter (`cat <<9EOF` runs); the regex did
    # not, so its body was scanned as source. Silent, same class.
    ("a digit-initial delimiter still opens a heredoc",
     {"a.sh": _DEF % 1 + "cat <<9EOF\n# CASE 7 — fake\n9EOF\n# see CASE 7\n"},
     [("a.sh", 5, "case", "7")]),
    # Found by my own probe, same silent class: `\<newline>` is a line
    # continuation, so `cat <<\` + `EOF` IS a heredoc — but the opener regex
    # needs the delimiter on the same physical line and found end-of-line.
    ("an opener split by a line continuation is still an opener",
     {"a.sh": _DEF % 1 + "cat <<\\\nEOF\n# CASE 7 — fake\nEOF\n# see CASE 7\n"},
     [("a.sh", 6, "case", "7")]),
    # The arithmetic-shift shape is cited in this file as the motivation for the
    # unterminated guard, but nothing asserted it — a true claim with no test,
    # which is the distinction R-30 asks to keep.
    ("`$(( 1 << n ))` is reported as an unterminated heredoc, not silently skipped",
     {"a.sh": _DEF % 1 + "x=$(( 1 << n ))\n# see CASE 4\n"},
     [("a.sh", 2, "heredoc(unterminated)", "n")]),
    ("an UNTERMINATED heredoc is reported, not silently swallowed",
     {"a.sh": _DEF % 1 + "cat <<EOF\n# see CASE 4\n"},
     [("a.sh", 2, "heredoc(unterminated)", "EOF")]),
    ("a banner inside a heredoc does not define a case",
     {"a.sh": "cat > f <<'EOF'\n# CASE 7 — a fake banner in generated content\nEOF\n"
              "# see CASE 7 for why\n"},
     [("a.sh", 4, "case(unqualified)", "7")]),
    ("FILE-LOCAL: a citation may NOT resolve against another file's case",
     {"a.sh": _DEF % 1 + "# see CASE 7 for why\n", "b.sh": _DEF % 7},
     [("a.sh", 2, "case", "7")]),
    ("the banner line itself is not a dangling self-citation",
     {"a.sh": _DEF % 9},
     []),
    ("an INDENTED `#   CASE n` is prose, not a definition",
     {"a.sh": _DEF % 1 + "#   CASE 4 only pre-sets the variable\n"},
     [("a.sh", 2, "case", "4")]),
    ("a qualified cross-file citation RESOLVES",
     {"a.sh": _DEF % 5, "b.sh": "# see CASE 5 in a.sh for the probe\n"},
     []),
    ("a qualified cross-file citation that does not exist is DANGLING",
     {"a.sh": _DEF % 5, "b.sh": "# see CASE 9 in a.sh for the probe\n"},
     [("b.sh", 1, "case(qualified)", "9 in a.sh")]),
    ("an UNQUALIFIED citation in a file that defines no cases is refused",
     {"a.sh": _DEF % 5, "b.sh": "# see CASE 5 for the probe\n"},
     [("b.sh", 1, "case(unqualified)", "5")]),
    # REVERSED DELIBERATELY, on measurement. This case used to assert that a
    # `CASE n` outside a comment is NOT a citation. Then I grepped the tree:
    # tests/test_install.sh carries FOUR citations in CODE, not comments —
    # `have_space 900 "CASE 5 (real provider install)"` and two
    # `check "CASE 7 fixture applied ..."` labels. Those are real references by
    # any reading of R-33's Acceptance ("shell suites' CASE n citations are
    # gate-verified"), and a comments-only scan left them unverified: rename
    # CASE 7 and those operator-visible labels silently become wrong. Scanning
    # every line covers them and reports ZERO new dangling on the current tree,
    # so the coverage is free. The cost is a narrow false-positive risk — a
    # fixture that WRITES a `# CASE n` string for a case that does not exist
    # locally — which fails LOUDLY and which no file does today.
    ("a citation in CODE, not a comment, is verified too",
     {"a.sh": _DEF % 1 + 'check "CASE 3 fixture applied" 0\n'},
     [("a.sh", 2, "case", "3")]),
    ("...and resolves when the cited case does exist",
     {"a.sh": _DEF % 3 + 'check "CASE 3 fixture applied" 0\n'},
     []),
    # I hit this one myself while qualifying the citations in scripts/test.sh:
    # rewrapping a comment put `# CASE 24 in tests/...` at column zero, and a
    # column-only rule read it as a DEFINITION — so the file suddenly "defined"
    # case 24 and its other citations changed kind. The banner marker has to be
    # the banner's actual shape, not merely its indentation.
    ("a wrapped qualified citation at column 0 is NOT a definition",
     {"a.sh": _DEF % 5,
      "b.sh": "# CASE 5 in a.sh is where the probe lives\n"},
     []),
    ("...and it still dangles when the named case does not exist",
     {"a.sh": _DEF % 5,
      "b.sh": "# CASE 8 in a.sh is where the probe lives\n"},
     [("b.sh", 1, "case(qualified)", "8 in a.sh")]),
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

    # R-33: the new file-local reference kind.
    with tempfile.TemporaryDirectory() as d:
        for name, files, expect in CASE_CASES:
            paths = []
            for fn, body in files.items():
                fp = os.path.join(d, fn)
                with open(fp, "w", encoding="utf-8") as fh:
                    fh.write(body)
                paths.append(fp)
            got = [(os.path.basename(r[0]), r[1], r[2], r[3])
                   for r in case_refs(sorted(paths))]
            want = [tuple(e) for e in expect]
            ok = sorted(got) == sorted(want)
            if not ok:
                failures.append(name)
            print(f"  {'ok  ' if ok else 'FAIL'} {name:58s} {got}")
            if not ok:
                print(f"       expected {want}")
            for fn in files:
                os.remove(os.path.join(d, fn))

    total = len(ARITY_CASES) + len(MESSAGE_CASES) + len(CASE_CASES)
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
    # R-33: the shell suites' `CASE n` citations. Read here rather than folded
    # into `sources()` because the resolution rule is FILE-LOCAL and the file
    # set is different — `sources()` feeds a global universe.
    shell = shell_sources()
    # A VACUOUS shell scan must not pass quietly, for the same reason the
    # markdown one below must not: move the suites to `tests/shell/` and the
    # globs match nothing, `case_refs([])` returns no dangling, and the gate
    # goes green having verified NOTHING. Printing the count is not enough —
    # the pre-commit hook runs without `--verbose`, so nobody sees it.
    if not shell:
        print("check_refs: FAIL — no shell files found, so the CASE citation "
              "check\nscanned NOTHING and its success would be vacuous. If the "
              "suites moved,\nupdate shell_sources().")
        return 1
    shell_dangling, case_count = case_refs(shell, count=True)
    dangling.extend(shell_dangling)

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
            f"{len(md)} tracked markdown file(s) scanned for table arity; "
            # The CITATION COUNT, not just the file count: a regex that silently
            # stopped matching would scan 13 files, resolve nothing, and exit 0.
            # That is the same vacuity the `len(md)` print above exists to expose.
            f"{len(shell)} shell file(s), {case_count} CASE citation(s) scanned"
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
            # "reference(s)", not "comment(s)": R-33's CASE scan reads every line
            # of the shell suites, so a hit can be a code label rather than a
            # comment (tests/test_install.sh names cases inside `check "..."`
            # strings). Calling those comments would send the reader hunting for
            # a `#` that isn't there.
            f"\ncheck_refs: FAIL — {len(dangling)} reference(s) cite something that "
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
