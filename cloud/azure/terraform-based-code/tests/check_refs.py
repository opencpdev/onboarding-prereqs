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
    immediately precedes it. Measured on the current tree: 40 of 124 run names
    carry those suffixes, so a bare reference to any of the other 84 is NOT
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
# The DECLARED case set: `# CASES: 1-31` or `# CASES: 1,3-4`.
CASE_DECL = re.compile(r"^# CASES: ([0-9][0-9,\- ]*)")


# A declared range wider than this is a typo, not an intent. Unbounded ranges
# would build a set of that size — `# CASES: 1-99999999` is an OOM on this VM.
MAX_DECLARED_CASES = 500


def _parse_case_set(spec):
    """The declared set, or None when the spec is malformed.

    Returns None rather than raising: an uncaught ValueError here aborted the
    WHOLE run, so the HCL dangling scan and the markdown-arity scan never
    executed — a typo in one header silently disabling two unrelated gates.
    """
    out = set()
    for part in spec.replace(" ", "").split(","):
        # EQUIVALENT MUTANT, labelled so it is not mistaken for a coverage gap:
        # deleting these two lines changes nothing, because an empty part falls
        # through to `int("")`, raises ValueError and returns None below. Kept
        # as the explicit statement of intent. Per R-30 it must NOT be counted
        # in any "N of N mutations caught" figure.
        if not part:
            return None
        try:
            if "-" in part:
                a, b = part.split("-", 1)
                lo, hi = int(a), int(b)
                if lo > hi or hi - lo + 1 > MAX_DECLARED_CASES or lo < 1:
                    return None
                out.update(str(n) for n in range(lo, hi + 1))
            else:
                n = int(part)
                if n < 1:
                    return None
                out.add(str(n))
        except ValueError:
            return None
    # `return out`, not `out or None`: the latter was DEAD. Every non-empty
    # part either adds an element or returns None, and an empty part returns
    # None above, so `out` cannot be empty here. It also MASKED the `lo > hi`
    # guard — a bare `3-1` was reported by the emptiness, not by the guard,
    # which is why the inverted-range case now uses `1,3-1`.
    return out
CASE_CITE = re.compile(r"\bCASE (\d+)\b")
# A citation may name its file: `CASE 9 in tests/test_m05_tasks.sh`.
#
# ONE regex, not two. A `CASE_QUALIFIED` requiring a `.sh` suffix sat here
# until R-33 round 12 and was DEAD — nothing referenced it — while carrying
# the paragraph below, which reads as though it governs the live code. That is
# the same defect the round-6 record claims it closed for `_continues`: a
# deletion that removed the last caller and left the callee. The suffix
# requirement now lives in the BODY of `case_refs` (a non-`.sh` target reports
# `case(malformed)`) rather than in the pattern, so the pattern must match ANY
# `CASE n in <token>`: a filename that lost its `.sh` is then REPORTED instead
# of falling through to the bare branch, where it silently resolved against the
# CITING file's own cases and inverted the file-locality the design rests on.
# That was a silent mis-resolution, the one direction this checker must not have.
#
# SAME LINE, and that constraint is load-bearing in the SAFE direction. Like
# RUN_REF above, this matches per line, so a qualified citation wrapped across
# two comment lines reads as a BARE one. In a file that defines no cases that
# produces a FALSE FAILURE — loud, and fixed by unwrapping — never a silent
# pass. (I tripped exactly this while qualifying scripts/test.sh: the wrap made
# `CASE 22 in` and its filename land on different lines and the scan flagged it.
# Good. The alternative, joining continuation lines, would buy tidier comments
# at the cost of a rule nobody can eyeball.)
CASE_QUAL_ANY = re.compile(r"\bCASE (\d+) in ([\w./-]+)")
# WHICH FILES MAY DECLARE A CASE SET — a committed constant, not a property of
# the path. Three rules preceded it and each was defeated by generated content:
# "any file" (a heredoc could supply its own declaration), then "a file under
# tests/" — which failed twice over. Once because `tests/test_backend.sh` and
# `tests/test_report.sh` declare nothing, so a phantom declaration written into
# either was accepted as the only one; and once because the test keyed on ANY
# path component named `tests`, making the gate's verdict depend on where the
# repo was checked out — measured: `TMPDIR=<dir>/tests` turned `--selftest`
# from 70/70 into 69/70. A gate whose answer depends on $TMPDIR is not a gate.
#
# An allowlist is the only rule generated content cannot satisfy, because it
# lives here rather than in the scanned text. THREE directions are policed, and
# the third was missing until round 12 — the record claimed "self-policing in
# both directions" while the list itself was unpoliced:
#   * an unlisted file that declares  -> `case(unexpected-declaration)`, and the
#     declaration is NOT honoured, so adding a suite without updating this set
#     fails loudly rather than silently;
#   * a listed file that LOSES its declaration -> `case(undeclared-file)` plus a
#     report per banner;
#   * a listed file that never justified its entry -> `case(...-declares-
#     nothing)` / `case(...-names-nothing)`, via `declaring_hygiene` below.
# The third matters because a wrong entry here is NOT inert: it is standing
# permission for a future phantom declaration in that file to be honoured as
# the real one. Measured before the fix — with `tests/test_backend.sh` added to
# this set, a heredoc supplying `# CASES: 1-2`, two banners and a citation
# reported NOTHING, where the same content under the real set reports three. So
# ONE author error, adding a name here, re-opened the hole this list closed,
# and that error was itself silent. Adding a name is now the loud act it should
# always have been.
DECLARING_SUITES = frozenset({
    "tests/test_install.sh",
    "tests/test_m05_tasks.sh",
    "tests/test_m06_plan.sh",
    "tests/test_m07_up.sh",
    "tests/test_m08_output.sh",
    "tests/test_m09_tasks.sh",
    "tests/test_m10_up_level.sh",
    "tests/test_preflight.sh",
    "tests/test_validate.sh",
})


def shell_sources():
    return sorted(glob.glob("tests/*.sh") + glob.glob("scripts/*.sh"))


def declaring_hygiene(paths, declaring=None):
    """Reports for ALLOWLIST entries the scanned tree does not justify.

    An invariant of the CONSTANT against the tree, not of a path set, which is
    why it is not part of `case_refs`: most of that function's fixtures pass a
    generic allowlist naming files they never create, and folding this in would
    have made 74 unrelated fixtures assert something they are not about.

    Two shapes, both a single author error:
      * the entry matches no scanned file at all — the suite was renamed,
        deleted, or moved out of `shell_sources()`' globs, and the entry is now
        a dormant permission attached to a path anyone may later create;
      * the entry matches a file that declares nothing.

    The second fires ONLY when that file also has no banners. A listed file
    with banners and no declaration is already loud (`case(undeclared-file)`
    plus a report per banner), and a second report there would send the reader
    after a second problem that does not exist — the same reason a malformed
    declaration suppresses `undeclared-file`.
    """
    # LATE-BOUND on purpose. `declaring=DECLARING_SUITES` in the signature
    # captures the frozenset at def time, so swapping the module global could
    # not reach this function — and that is precisely why the WIRING of this
    # audit into main() went untested for a round while the audit itself had
    # six fixtures. A default that cannot be overridden cannot be exercised.
    declaring = DECLARING_SUITES if declaring is None else declaring
    out = []
    for e in sorted(declaring):
        matches = [q for q in paths if q == e or q.endswith(os.sep + e)]
        if not matches:
            out.append((e, 0, "case(allowlist-names-nothing)", e))
            continue
        for q in sorted(matches):
            try:
                lines = open(q, encoding="utf-8").read().split("\n")
            except OSError:
                continue
            if any(CASE_DECL.match(l) for l in lines):
                continue
            if any(CASE_DEF.match(l) for l in lines):
                continue  # already loud as case(undeclared-file)
            out.append((q, 1, "case(allowlist-entry-declares-nothing)", e))
    return out


def case_refs(paths, count=False, declaring=None):
    """Dangling `CASE n` references, as (path, lineno, kind, name).

    THE CONTRACT: a shell file that defines cases DECLARES its case set in a
    `# CASES: 1-31` header, and the banners found in the file must EQUAL that
    set. Anything else — an extra banner, a declared case with no banner, a
    file with banners and no declaration — is reported.

    WHY THIS REPLACED A PARSER. The previous implementation tried to keep
    generated content out of the definition set by lexing bash line by line:
    heredoc bodies, quoting, comments, line continuations. Seven review rounds
    each found a SILENT-PASS path in it, and five of those were introduced by
    the previous round's fix. The reason is structural, not carelessness: bash's
    lexer is stateful across at least five independent axes (heredoc bodies,
    single-quoted runs, double-quoted runs, `$( )`/backtick nesting, `case`
    patterns) and a per-line scanner with two ad-hoc carry-overs models about
    one and a half of them. The axis that settled it was multiline quoted
    strings, ALREADY present in scripts/report.sh's jq program and
    tests/test_install.sh's awk program, and unreachable by any amount of
    narrowing the quote or comment rules.

    Under the declared-set contract none of that matters. A `# CASE n —` the
    author did not intend — inside a heredoc, a jq or awk program, any
    generated content — makes the found set differ from the declared set and
    is reported LOUDLY. SCOPE, stated because three earlier versions of this
    sentence said "anywhere" and were each falsified: it holds for files this
    checker SCANS, and declarations are honoured only for files on
    DECLARING_SUITES. A suite moved outside `tests/*.sh` / `scripts/*.sh` is
    unscanned — safe-direction, but not covered by the word "anywhere". Where the old
    design's failure mode was a silent
    extra definition, this one's is a visible mismatch, and the check needs no
    bash semantics at all. NO LINE COUNT IS QUOTED HERE, deliberately: FOUR
    successive attempts to state one were wrong — "206 lines of parser" matched
    no measurement, "1139 -> 964" was taken before later rounds grew the file,
    "1055" was stale within its own commit, and "1127" was stale again by the
    next round. Each was a figure whose only purpose was rhetorical. (This
    sentence said "three" here and "four" in the tracker row for one round,
    because it is copy-pasted across both and was corrected in one place only
    — precisely the failure CLAUDE.md R-30 says to grep for.)
    Derive it if you want it: `wc -l tests/check_refs.py`
    and `git diff --numstat <base> -- tests/check_refs.py`.

    CITATION RESOLUTION is unchanged and still FILE-LOCAL, since `CASE 12`
    means different things in different suites:
      * a file WITH a case set -> a bare `CASE n` must be one of ITS OWN;
      * a file with NONE       -> a bare `CASE n` is ambiguous and refused; it
                                  must be written `CASE n in <file>.sh`;
      * a QUALIFIED citation resolves against the named file, matched as a path
        SUFFIX so the directory is not decorative.
    The declared set is the authority, so a citation cannot resolve to a
    phantom banner even before the mismatch is fixed.

    KNOWN GAPS, probed rather than reasoned about, all safe-direction:
      * plural `CASES 9 and 24` and ranges `CASE 9-12` match only the first
        number or nothing; lowercase `case 5` matches nothing. Unchecked, not
        mis-checked.
      * prose `CASE 1 in the same file` reports `case(malformed)` — a loud
        false positive. Write "CASE 1 of this file".
      * a citation inside generated content is still CHECKED, so a fake suite
        written by a heredoc that cites a case would report. No file does this
        today (measured: zero `CASE n` references inside generated content).
      * IN-FILE RENUMBERING is silent, and it is ONE author error of the most
        ordinary kind: insert a case and renumber the rest. Swapping the
        numbers of two real banners leaves both the declared set and the found
        set unchanged, so set equality cannot see it, while every bare citation
        of either number silently retargets. Measured on tests/test_preflight.sh:
        swapping `# CASE 5 —` and `# CASE 6 —` reports NOTHING, and 1 of that
        file's 6 citations changes meaning — the one in CASE 8's own prose tail
        at :234, "Distinct from CASE 5". An earlier version of this sentence
        said "6 citations change meaning", which was the file's TOTAL citation
        count answering a different question: this item's signature error.
        This is the file-local twin of the qualified-
        retarget gap named below; the contract is over the SET, and a
        permutation is invisible to a set. Nothing here catches it — read the
        diff.
      * residual SILENT shapes needing TWO simultaneous author errors, named
        rather than left implicit:
          - an allowlisted suite whose real `# CASES:` is degraded WHILE
            generated content in the same file happens to supply an identical
            one. The allowlist grants the FILE the right to declare; provenance
            within it is not checked.
          - a real banner deleted WHILE a phantom of the SAME number sits in
            generated content in that file: set equality still holds, so the
            deletion is not reported.
        Neither is reachable in the tree as it stands, but GREEN IS NOT THE
        PROOF OF THAT and an earlier version of this paragraph said it was.
        Green is exactly what both shapes produce, so it cannot tell them from
        absence — I constructed both on the real tree and each reported zero.
        What green actually proves is narrower: no phantom banner exists UNLESS
        a real banner or a real declaration is simultaneously missing. The
        honest reason to believe they are absent is that every banner and
        declaration in the four suites was read.
      * a QUALIFIED citation retargeted to a different file that also happens to
        define that number resolves. The contract is EXISTENCE, not intent.
      * real `CASE n` citations OUTSIDE the scanned set are unverified: 4 in
        tests/mutation_battery.py and 38 in tracker-status.md (both derived,
        not estimated — an earlier draft said "~20" for the markdown). They are
        outside R-33's Acceptance, which says "shell suites", but they are the
        very defect class this checker exists for, so they are named here
        rather than left to be discovered. The battery's four were BARE, and a
        bare citation in a file defining no cases is refused as
        `case(unqualified)` — so widening the scan would have FAILED on them,
        the opposite of what an earlier version of this note promised. They are
        now written QUALIFIED and resolve against the declared set of
        tests/test_m05_tasks.sh. The 38 in markdown are still bare; widening
        the scan there is the obvious next step if anyone wants them gated, and
        it would require qualifying those first.
    """
    declaring = DECLARING_SUITES if declaring is None else declaring
    text = {p: open(p, encoding="utf-8").read() for p in paths}
    declared, banners, dangling = {}, {}, []
    for p, body in text.items():
        lines = body.split("\n")
        decls = [(i, m.group(1)) for i, m in
                 enumerate((CASE_DECL.match(l) for l in lines), 1) if m]
        # Honoured only for a file on the ALLOWLIST above. Matched on a path
        # BOUNDARY so `xtests/test_install.sh` cannot pass as the real one.
        may_declare = any(p == e or p.endswith(os.sep + e) for e in declaring)
        if decls and not may_declare:
            for i, spec in decls:
                dangling.append((p, i, "case(unexpected-declaration)", spec))
            decls = []
        # A SECOND declaration was silently ignored (first-match wins), so a
        # stray `# CASES:` — including one written into generated content —
        # could shadow or contradict the real one unnoticed.
        for i, spec in decls[1:]:
            dangling.append((p, i, "case(duplicate-declaration)", spec))
        spec = decls[0][1] if decls else None
        parsed = _parse_case_set(spec) if spec is not None else None
        malformed = spec is not None and parsed is None
        if malformed:
            dangling.append((p, decls[0][0], "case(malformed-declaration)", spec))
        declared[p] = parsed
        # A LIST, not a set: multiplicity is the whole point. As a set, a
        # DUPLICATE banner — or a phantom whose number is already declared —
        # vanished, and that is the everyday defect (copy a case, forget to
        # renumber). My own proofs used out-of-range numbers and so missed it.
        # (lineno, number) so a report can cite WHERE, not just what: a
        # duplicate 900 lines down was reported as `:1`, which is the one place
        # the operator is certain not to look.
        found = [(i, m.group(1)) for i, m in
                 enumerate((CASE_DEF.match(l) for l in lines), 1) if m]
        nums = [n for _, n in found]
        banners[p] = set(nums)
        seen = set()
        for i, n in found:
            # EQUIVALENT MUTANT in the `nums.count(n) > 1` half: `n in seen`
            # already implies a second occurrence, so dropping the count test
            # changes no verdict. Kept because it states the rule the reader
            # needs; not counted as tested (R-30).
            if nums.count(n) > 1 and n in seen:
                dangling.append((p, i, "case(duplicate-banner)", n))
            seen.add(n)
        if declared[p] is None:
            # Not also `undeclared-file`: a malformed declaration has already
            # been reported, and two reports for one typo sends the reader
            # looking for a second problem.
            if banners[p] and not malformed:
                dangling.append((p, 1, "case(undeclared-file)",
                                 os.path.basename(p)))
        else:
            at = {n: i for i, n in reversed(found)}
            for n in sorted(banners[p] - declared[p], key=int):
                dangling.append((p, at[n], "case(undeclared-banner)", n))
            for n in sorted(declared[p] - banners[p], key=int):
                # No banner to point at, so cite the declaration.
                dangling.append((p, decls[0][0], "case(declared-but-absent)", n))

    # The DECLARED set is the authority for resolution; a phantom banner can
    # never satisfy a citation, only add a mismatch report.
    # A file with no VALID declaration gets an EMPTY universe rather than
    # falling back to its scanned banners. The fallback was the second half of
    # the mis-resolution above: phantom banners became a resolvable set.
    universe = {p: (declared[p] if declared[p] is not None else set())
                for p in text}

    def _target(fname):
        hits = [u for q, u in universe.items()
                if q == fname or q.endswith(os.sep + fname)]
        return hits[0] if len(hits) == 1 else None

    scanned_bare = scanned_qual = 0
    for p, body in text.items():
        local = universe[p]
        for lineno, line in enumerate(body.split("\n"), 1):
            # The banner DEFINES its own number; the rest of the line is prose
            # and may cite other cases.
            line = CASE_DEF.sub("", line, count=1)
            for num, fname in CASE_QUAL_ANY.findall(line):
                scanned_qual += 1
                if not fname.endswith(".sh"):
                    dangling.append((p, lineno, "case(malformed)",
                                     "%s in %s" % (num, fname)))
                    continue
                target = _target(fname)
                if target is None or num not in target:
                    dangling.append((p, lineno, "case(qualified)",
                                     "%s in %s" % (num, fname)))
            rest = CASE_QUAL_ANY.sub("", line)
            for num in sorted(set(CASE_CITE.findall(rest))):
                scanned_bare += 1
                if local:
                    if num not in local:
                        dangling.append((p, lineno, "case", num))
                else:
                    dangling.append((p, lineno, "case(unqualified)", num))
    return (dangling, (scanned_bare, scanned_qual)) if count else dangling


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
# The two arms that assert `declaring_hygiene` is WIRED INTO main(). A named
# list, not an inline tuple, because the selftest total is derived from
# `len()` of each suite: the wiring arms were briefly a hand-maintained `+ 2`,
# and a hand-maintained count is exactly the enumerative claim R-30 forbids —
# add a third arm and the printed `N/total` silently goes wrong. Arm 2 is not
# decoration: without it, arm 1 would also pass if main() returned 1 for an
# unrelated reason (the "wrong working directory" branch, a vacuity gate),
# which is this item's signature failure mode.
WIRING_CASES = [
    ("main() FAILS on an allowlist entry naming no scanned file",
     {"tests/a.sh", "tests/gone.sh"}, 1),
    ("main() passes when every allowlist entry is justified",
     {"tests/a.sh"}, 0),
]

# The ALLOWLIST audited against the tree (round 12). Each tuple is
# (name, files, allowlist, expected reports). The measured hole these close:
# adding a name to DECLARING_SUITES that the tree does not justify produced
# ZERO reports, so one author error — and a silent one — restored the
# phantom-declaration hole the allowlist was built to close.
DECLARING_CASES = [
    ("an allowlist entry the tree justifies is silent",
     {"tests/a.sh": "# CASES: 1-2\n# CASE 1 — x\n# CASE 2 — y\n"},
     {"tests/a.sh"},
     []),
    # The reviewer's exact scenario, reduced: tests/test_backend.sh declares
    # nothing and defines nothing, so listing it is a pure grant of permission
    # to whatever appears in that file later.
    ("an entry naming a file that declares nothing is reported",
     {"tests/a.sh": "# CASES: 1\n# CASE 1 — x\n", "tests/b.sh": "# plain\n"},
     {"tests/a.sh", "tests/b.sh"},
     [("b.sh", 1, "case(allowlist-entry-declares-nothing)", "tests/b.sh")]),
    # A citing-but-not-declaring file is STILL unjustified as a declarer. The
    # fixture exists because this is the shape that would have made folding the
    # check into `case_refs` break unrelated fixtures.
    ("an entry naming a file that only CITES is still reported",
     {"tests/a.sh": "# CASES: 1\n# CASE 1 — x\n",
      "tests/b.sh": "# see CASE 1 in tests/a.sh\n"},
     {"tests/a.sh", "tests/b.sh"},
     [("b.sh", 1, "case(allowlist-entry-declares-nothing)", "tests/b.sh")]),
    # Suppressed: the file has banners, so `case(undeclared-file)` has already
    # fired in case_refs and a second report would invent a second problem.
    ("a listed file with banners and no declaration is NOT double-reported",
     {"tests/a.sh": "# CASE 1 — x\n"},
     {"tests/a.sh"},
     []),
    # DISCRIMINATES the declaration guard from the banner guard below it.
    # Every other fixture is decided by the banner guard, so deleting the
    # declaration check left 81/81 green — a survivor that is NOT equivalent:
    # under the mutant this file reports `allowlist-entry-declares-nothing`
    # while declaring perfectly well. A declaration and zero banners is a real
    # state (`case_refs` reports it as `declared-but-absent`), which is what
    # makes this input legal rather than contrived.
    ("an entry naming a file that declares but has no banners is silent here",
     {"tests/a.sh": "# CASES: 1-2\n"},
     {"tests/a.sh"},
     []),
    ("an entry matching no scanned file at all is reported",
     {"tests/a.sh": "# CASES: 1\n# CASE 1 — x\n"},
     {"tests/a.sh", "tests/gone.sh"},
     [("gone.sh", 0, "case(allowlist-names-nothing)", "tests/gone.sh")]),
    # The same path BOUNDARY the declaration test uses. Without it,
    # `xtests/a.sh` would satisfy the entry `tests/a.sh` and a genuinely stale
    # entry would read as justified.
    ("a path that merely ENDS with an entry does not justify it",
     {"xtests/a.sh": "# CASES: 1\n# CASE 1 — x\n"},
     {"tests/a.sh"},
     [("a.sh", 0, "case(allowlist-names-nothing)", "tests/a.sh")]),
]

_DEF = "# CASE %d — a case banner\n"
_DECL = "# CASES: %s\n"
CASE_CASES = [
    # ---- the DECLARED-SET contract (R-33, approach A) --------------------
    # The banners a file contains must EQUAL the set it declares. This is what
    # replaced a hand-rolled bash lexer: seven review rounds each
    # found a silent-pass path in that parser, five of them introduced by the
    # previous round's fix, because a per-line scanner cannot model a lexer
    # that is stateful across heredocs, single- and double-quoted runs,
    # `$( )` nesting and `case` patterns. The unmodeled class that settled it
    # was multiline quoted strings — already present in scripts/report.sh's jq
    # program and tests/test_install.sh's awk program, and unreachable by any
    # amount of narrowing the quote or comment rules.
    # Under this contract a phantom banner in any file this checker SCANS is a
    # loud set mismatch, and no bash semantics are needed at all.
    ("declared set matches the banners found",
     {"tests/a.sh": _DECL % "1-2" + _DEF % 1 + _DEF % 2},
     []),
    ("a banner NOT in the declared set is reported",
     {"tests/a.sh": _DECL % "1" + _DEF % 1 + _DEF % 2},
     [("a.sh", 3, "case(undeclared-banner)", "2")]),
    ("a declared case with NO banner is reported",
     {"tests/a.sh": _DECL % "1-3" + _DEF % 1 + _DEF % 2},
     [("a.sh", 1, "case(declared-but-absent)", "3")]),
    # The whole point: generated content can no longer mint a definition.
    ("a phantom banner inside a heredoc is a LOUD set mismatch",
     {"tests/a.sh": _DECL % "1" + _DEF % 1 + "cat <<EOF\n# CASE 7 — fake\nEOF\n"},
     [("a.sh", 4, "case(undeclared-banner)", "7")]),
    ("a phantom banner inside a multiline quoted string is caught too",
     {"tests/a.sh": _DECL % "1" + _DEF % 1 + "awk '\n# CASE 7 — fake\n' f\n"},
     [("a.sh", 4, "case(undeclared-banner)", "7")]),
    # THE ALLOWLIST, which replaced a path predicate. Three shapes follow: a
    # path that merely ENDS with a listed name, a tests/ file that is not
    # listed, and a declaration outside tests/ entirely. Each must be REFUSED
    # and NOT honoured, so generated content cannot mint a resolvable set.
    #
    # The BOUNDARY half of the allowlist match. My own probe confirmed
    # `xtests/…` is refused, but nothing ASSERTED it: mutating
    # `p.endswith(os.sep + e)` to `p.endswith(e)` left 73/73 green and the real
    # gate rc 0. Same shape as the `_target` boundary gap closed last round —
    # I fixed one of the two call sites and recorded both as done.
    ("a path that merely ENDS with an allowlisted name may not declare",
     {"xtests/a.sh": _DECL % "1-2" + _DEF % 1 + _DEF % 2},
     [("a.sh", 1, "case(unexpected-declaration)", "1-2"),
      ("a.sh", 1, "case(undeclared-file)", "a.sh")]),
    ("a tests/ file NOT on the allowlist may not declare",
     {"tests/unlisted.sh": _DECL % "1-2" + _DEF % 1 + _DEF % 2 + "# see CASE 2\n"},
     [("unlisted.sh", 1, "case(unexpected-declaration)", "1-2"),
      ("unlisted.sh", 1, "case(undeclared-file)", "unlisted.sh"),
      ("unlisted.sh", 4, "case(unqualified)", "2")]),
    # finding 4a: the path SEPARATOR in qualified resolution. The old fixture
    # used `bogus/dir/a.sh`, which cannot discriminate `endswith(sep + fname)`
    # from `endswith(fname)`; a bare suffix would resolve `t_a.sh` against
    # `tests/test_a.sh` — a silent mis-resolution to a file that does not exist.
    ("a qualified citation must match on a path BOUNDARY, not a bare suffix",
     {"tests/a.sh": _DECL % "3" + _DEF % 3, "tests/b.sh": "# see CASE 3 in s/a.sh\n"},
     [("b.sh", 1, "case(qualified)", "3 in s/a.sh")]),
    # finding 4b: `declared-but-absent` cites the DECLARATION's line. Every
    # other fixture puts it on line 1, so the lineno was asserted by nothing.
    ("declared-but-absent cites the declaration's own line",
     {"tests/a.sh": "# filler\n" + _DECL % "1-2" + _DEF % 1},
     [("a.sh", 2, "case(declared-but-absent)", "2")]),
    # Three reports here, and the third is the point — the citation no longer
    # resolves, because a refused declaration mints no resolvable set.
    ("a declaration outside tests/ is refused and not honoured",
     {"scripts/b.sh": _DECL % "1-2" + _DEF % 1 + _DEF % 2 + "# see CASE 2\n"},
     [("b.sh", 1, "case(unexpected-declaration)", "1-2"),
      ("b.sh", 1, "case(undeclared-file)", "b.sh"),
      ("b.sh", 4, "case(unqualified)", "2")]),
    ("a file with banners but NO declaration is refused",
     {"tests/a.sh": _DEF % 1},
     [("a.sh", 1, "case(undeclared-file)", "a.sh")]),
    # The `reversed()` in `at = {n: i for i, n in reversed(found)}`, which is
    # new this round and was asserted by nothing — mutating it away left 74/74
    # green. It decides WHICH banner an `undeclared-banner` report cites when a
    # number appears twice, and the answer must be the FIRST, because that is
    # the one the author wrote and the duplicate below it is the accident. Same
    # class as the `declared-but-absent` lineno gap closed the round before,
    # and R-30 is explicit that a newly-added thing must be mutated and proven
    # caught. Line 3 is the first `CASE 9`; line 4 is the duplicate.
    ("an undeclared banner appearing twice is cited at its FIRST line",
     {"tests/a.sh": _DECL % "1" + _DEF % 1 + _DEF % 9 + _DEF % 9},
     [("a.sh", 4, "case(duplicate-banner)", "9"),
      ("a.sh", 3, "case(undeclared-banner)", "9")]),
    ("a comma/range declaration is honoured",
     {"tests/a.sh": _DECL % "1,3-4" + _DEF % 1 + _DEF % 3 + _DEF % 4},
     []),
    # ---- citations, unchanged in behaviour -------------------------------
    ("local citation resolves",
     {"tests/a.sh": _DECL % "1" + _DEF % 1 + "# see CASE 1 for why\n"},
     []),
    ("citation of a case not in this file is DANGLING",
     {"tests/a.sh": _DECL % "2" + _DEF % 2 + "# see CASE 1 for why\n"},
     [("a.sh", 3, "case", "1")]),
    # DISCRIMINATING fixture: declared != banners. The previous one had
    # declared == banners == {1,2}, so it could not tell the two apart and a
    # mutation resolving against the SCANNED banners left the suite green —
    # leaving the docstring's "a citation cannot resolve to a phantom banner"
    # asserted by nothing.
    ("a citation resolves against the DECLARED set, not the scanned banners",
     {"tests/a.sh": _DECL % "1" + _DEF % 1 + _DEF % 7 + "# see CASE 7\n"},
     [("a.sh", 3, "case(undeclared-banner)", "7"), ("a.sh", 4, "case", "7")]),
    # finding 1: multiplicity. `banners` was a SET, so a duplicate or a phantom
    # whose number is ALREADY declared vanished — and that is the everyday
    # defect (copy a case, forget to renumber). My own proofs used out-of-range
    # numbers, which is exactly why I missed it.
    ("a DUPLICATE banner for a declared number is reported",
     {"tests/a.sh": _DECL % "1-2" + _DEF % 1 + _DEF % 2 + _DEF % 2},
     [("a.sh", 4, "case(duplicate-banner)", "2")]),
    ("a phantom banner whose number IS declared is still reported",
     {"tests/a.sh": _DECL % "1-7" + "".join(_DEF % n for n in range(1, 8))
              + "cat <<EOF\n# CASE 7 — fake\nEOF\n"},
     [("a.sh", 10, "case(duplicate-banner)", "7")]),
    # finding 4: branches that survived mutation
    ("an INDENTED `#   CASE n — ...` is a citation, not a banner",
     {"tests/a.sh": _DECL % "1" + _DEF % 1 + "#   CASE 4 — indented, so prose\n"},
     [("a.sh", 3, "case", "4")]),
    # NAMED for what actually rejects it: `CASE_DECL.match()` anchors at the
    # start of the string, so the leading spaces defeat it whether or not the
    # pattern carries `^`. The `^` in CASE_DECL is therefore INERT under
    # `match()` and mutating it away survives — an equivalent mutant, not a
    # coverage gap, and it must not be recorded as "tested".
    ("an indented `  # CASES:` is refused by match()'s start anchor",
     {"tests/a.sh": "  # CASES: 1-9\n" + _DEF % 1},
     [("a.sh", 1, "case(undeclared-file)", "a.sh")]),
    ("a SECOND declaration in one file is reported",
     {"tests/a.sh": _DECL % "1" + _DECL % "1-9" + _DEF % 1},
     [("a.sh", 2, "case(duplicate-declaration)", "1-9")]),
    ("an AMBIGUOUS qualified citation resolves to nothing and is reported",
     {"tests/x/a.sh": _DECL % "3" + _DEF % 3, "tests/y/a.sh": _DECL % "3" + _DEF % 3,
      "tests/b.sh": "# see CASE 3 in a.sh\n"},
     [("b.sh", 1, "case(qualified)", "3 in a.sh")]),
    # finding 5: a malformed spec must be REPORTED, not raise and abort the run
    ("a malformed declaration is reported, not a traceback",
     {"tests/a.sh": _DECL % "1-" + _DEF % 1},
     [("a.sh", 1, "case(malformed-declaration)", "1-")]),
    # `1,3-1`, not `3-1`: with a bare inverted range `out` ends up EMPTY and
    # `return out or None` reports it, so the `lo > hi` guard the name claims
    # was never the detector. The two masked each other.
    ("an inverted range is reported",
     {"tests/a.sh": _DECL % "1,3-1" + _DEF % 1},
     [("a.sh", 1, "case(malformed-declaration)", "1,3-1")]),
    ("a range wider than the sanity bound is reported",
     {"tests/a.sh": _DECL % "1-600" + _DEF % 1},
     [("a.sh", 1, "case(malformed-declaration)", "1-600")]),
    ("a range starting below 1 is reported",
     {"tests/a.sh": _DECL % "0-3" + _DEF % 1},
     [("a.sh", 1, "case(malformed-declaration)", "0-3")]),
    ("a bare 0 is reported",
     {"tests/a.sh": _DECL % "1,0" + _DEF % 1},
     [("a.sh", 1, "case(malformed-declaration)", "1,0")]),
    ("a trailing comma is reported",
     {"tests/a.sh": _DECL % "1," + _DEF % 1},
     [("a.sh", 1, "case(malformed-declaration)", "1,")]),
    ("an empty element is reported",
     {"tests/a.sh": _DECL % "1,,2" + _DEF % 1},
     [("a.sh", 1, "case(malformed-declaration)", "1,,2")]),
    # finding 5: the previous fixture used `#   CASE 4 — ...`, which the anchor
    # cannot match with OR without `^`, so it pinned nothing about the column
    # rule. Leading WHITESPACE is the shape that does.
    ("a banner with LEADING WHITESPACE is prose, not a definition",
     {"tests/a.sh": _DECL % "1" + _DEF % 1 + "    # CASE 4 — indented\n"},
     [("a.sh", 3, "case", "4")]),
    # finding 6: the em-dash marker, called load-bearing and covered by nothing.
    ("a column-zero line without the em-dash is not a banner",
     {"tests/a.sh": _DECL % "1" + _DEF % 1 + "# CASE 4 in tests/b.sh is elsewhere\n",
      "tests/b.sh": _DECL % "4" + _DEF % 4},
     []),
    ("FILE-LOCAL: a citation may NOT resolve against another file's case",
     {"tests/a.sh": _DECL % "1" + _DEF % 1 + "# see CASE 7 for why\n",
      "tests/b.sh": _DECL % "7" + _DEF % 7},
     [("a.sh", 3, "case", "7")]),
    ("a citation sharing a banner line is still scanned",
     {"tests/a.sh": _DECL % "8" + "# CASE 8 — az absent. Distinct from CASE 5 (idle):\n"},
     [("a.sh", 2, "case", "5")]),
    ("an INDENTED `#   CASE n` is prose, not a definition",
     {"tests/a.sh": _DECL % "1" + _DEF % 1 + "#   CASE 4 only pre-sets the variable\n"},
     [("a.sh", 3, "case", "4")]),
    ("a citation in CODE, not a comment, is verified too",
     {"tests/a.sh": _DECL % "1" + _DEF % 1 + 'check "CASE 3 fixture applied" 0\n'},
     [("a.sh", 3, "case", "3")]),
    ("a qualified cross-file citation RESOLVES",
     {"tests/a.sh": _DECL % "5" + _DEF % 5,
      "tests/b.sh": "# see CASE 5 in a.sh for the probe\n"},
     []),
    ("a qualified cross-file citation that does not exist is DANGLING",
     {"tests/a.sh": _DECL % "5" + _DEF % 5,
      "tests/b.sh": "# see CASE 9 in a.sh for the probe\n"},
     [("b.sh", 1, "case(qualified)", "9 in a.sh")]),
    ("an UNQUALIFIED citation in a file that defines no cases is refused",
     {"tests/a.sh": _DECL % "5" + _DEF % 5, "tests/b.sh": "# see CASE 5 for the probe\n"},
     [("b.sh", 1, "case(unqualified)", "5")]),
    ("a qualified citation missing its .sh suffix is refused, not mis-resolved",
     {"tests/a.sh": _DECL % "9" + _DEF % 9,
      "tests/b.sh": _DECL % "9" + _DEF % 9 + "# see CASE 9 in a for the probe\n"},
     [("b.sh", 3, "case(malformed)", "9 in a")]),
    ("a qualified citation's DIRECTORY must match, not just the basename",
     {"tests/a.sh": _DECL % "3" + _DEF % 3,
      "tests/b.sh": "# see CASE 3 in bogus/dir/a.sh\n"},
     [("b.sh", 1, "case(qualified)", "3 in bogus/dir/a.sh")]),
    # Was a duplicate of "a banner NOT in the declared set is reported" with a
    # different number, and its "not twice" clause could never fire. Now it
    # exercises the suppression it names: a MALFORMED declaration must not also
    # emit `undeclared-file`.
    ("a malformed declaration is reported ONCE, not also as undeclared-file",
     {"tests/a.sh": _DECL % "1-" + _DEF % 1 + _DEF % 9},
     [("a.sh", 1, "case(malformed-declaration)", "1-")]),
]


def selftest():
    """Run ARITY_CASES against table_arity, comparing full reported tuples."""
    import contextlib
    import io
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
                # Subdirectories, so a fixture can place two files with the SAME
                # basename in different directories — the shape that exercises
                # _target()'s ambiguity branch.
                os.makedirs(os.path.dirname(fp), exist_ok=True)
                with open(fp, "w", encoding="utf-8") as fh:
                    fh.write(body)
                paths.append(fp)
            # An explicit allowlist, so a fixture can be a file that is NOT
            # permitted to declare — the shape the production constant exists
            # to refuse.
            got = [(os.path.basename(r[0]), r[1], r[2], r[3])
                   for r in case_refs(sorted(paths),
                                      declaring={"tests/a.sh", "tests/b.sh",
                                                 "tests/x/a.sh", "tests/y/a.sh"})]
            want = [tuple(e) for e in expect]
            ok = sorted(got) == sorted(want)
            if not ok:
                failures.append(name)
            print(f"  {'ok  ' if ok else 'FAIL'} {name:58s} {got}")
            if not ok:
                print(f"       expected {want}")
            for fn in files:
                os.remove(os.path.join(d, fn))
            for fn in files:
                sub = os.path.dirname(os.path.join(d, fn))
                if sub != d and os.path.isdir(sub):
                    os.rmdir(sub)

    # R-33 round 12: the allowlist's own hygiene. Separate from CASE_CASES
    # because it asserts a property of the CONSTANT against a tree, not of a
    # path set — see `declaring_hygiene`.
    with tempfile.TemporaryDirectory() as d:
        for name, files, listed, expect in DECLARING_CASES:
            paths = []
            for fn, body in files.items():
                fp = os.path.join(d, fn)
                os.makedirs(os.path.dirname(fp), exist_ok=True)
                with open(fp, "w", encoding="utf-8") as fh:
                    fh.write(body)
                paths.append(fp)
            got = [(os.path.basename(r[0]), r[1], r[2], r[3])
                   for r in declaring_hygiene(sorted(paths), declaring=listed)]
            want = [tuple(e) for e in expect]
            ok = sorted(got) == sorted(want)
            if not ok:
                failures.append(name)
            print(f"  {'ok  ' if ok else 'FAIL'} {name:58s} {got}")
            if not ok:
                print(f"       expected {want}")
            for fn in files:
                os.remove(os.path.join(d, fn))
            for fn in files:
                sub_d = os.path.dirname(os.path.join(d, fn))
                if sub_d != d and os.path.isdir(sub_d):
                    os.rmdir(sub_d)

    # THE WIRING of `declaring_hygiene` into the real gate. The audit itself
    # had six fixtures and five caught mutations, and not one of them asserted
    # that main() CALLS it: deleting `dangling.extend(declaring_hygiene(shell))`
    # left --selftest green and the gate rc 0, silently disabling the whole
    # allowlist audit — the exact hole the audit was added to close. The
    # before/after I had offered as proof was a throwaway script, which this
    # file's own note elsewhere says prevents nothing. So main() is DRIVEN here
    # against a minimal tree, with the module's allowlist swapped (possible
    # only because both functions late-bind it).
    #
    # `tracked_markdown` is stubbed, not faked on disk: it shells out to git,
    # and inside a temp dir git may resolve to an unrelated enclosing repo and
    # return paths that do not exist here. That is an unrelated dependency, and
    # letting it decide this test's verdict is how a check comes to pass for
    # the wrong reason.
    saved_declaring, saved_md, saved_argv = DECLARING_SUITES, tracked_markdown, sys.argv
    cwd = os.getcwd()
    try:
        with tempfile.TemporaryDirectory() as d:
            for sub_d in ("tests", "scripts"):
                os.makedirs(os.path.join(d, sub_d))
            for rel, body in (
                ("main.tf", 'check "c" {\n}\n'),
                # A bare citation AND a qualified one, so the per-pattern
                # vacuity gate is satisfied and cannot be what fails the run.
                ("tests/a.sh", "# CASES: 1\n# CASE 1 — x\n# see CASE 1\n"),
                ("scripts/b.sh", "# see CASE 1 in tests/a.sh\n"),
                ("README.md", "# notes\n"),
            ):
                with open(os.path.join(d, rel), "w", encoding="utf-8") as fh:
                    fh.write(body)
            os.chdir(d)
            sys.argv = ["check_refs.py"]
            globals()["tracked_markdown"] = lambda: ["README.md"]
            for name, listed, want_rc in WIRING_CASES:
                globals()["DECLARING_SUITES"] = frozenset(listed)
                buf = io.StringIO()
                with contextlib.redirect_stdout(buf):
                    got_rc = main()
                ok = got_rc == want_rc
                if not ok:
                    failures.append(name)
                print(f"  {'ok  ' if ok else 'FAIL'} {name:58s} rc={got_rc}")
                if not ok:
                    print(f"       expected rc={want_rc}; output: {buf.getvalue()!r}")
    finally:
        os.chdir(cwd)
        globals()["DECLARING_SUITES"] = saved_declaring
        globals()["tracked_markdown"] = saved_md
        sys.argv = saved_argv

    total = (len(ARITY_CASES) + len(MESSAGE_CASES) + len(CASE_CASES)
             + len(DECLARING_CASES) + len(WIRING_CASES))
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
    # The allowlist audited against the tree it governs (round 12). Cheap — one
    # pass over 4 named files — and it is what makes adding a name to
    # DECLARING_SUITES a loud act rather than a silent grant of permission.
    dangling.extend(declaring_hygiene(shell))
    # Files present but ZERO citations resolved means the reference regexes
    # stopped matching — a vacuous scan. An earlier version only PRINTED the
    # count and the record claimed that made vacuity visible; it does not, because
    # the pre-commit hook runs without `--verbose` and the print is behind it.
    # Demonstrated by stubbing the regexes dead: rc 0 and no output at all.
    # EACH pattern separately. Counting only the total meant ONE dead regex was
    # invisible: with `CASE_CITE` stubbed dead the count fell 37 -> 4 and the
    # run still exited 0 — 33 of 37 citations unverified, silently. The comment
    # and the row both claimed a dead regex could not pass; that held only for
    # the conjunction.
    bare_n, qual_n = case_count
    # The MESSAGE hedges on purpose. A zero here has two causes and this gate
    # cannot tell them apart: the pattern stopped matching, or the tree
    # genuinely stopped containing that shape of citation. The second is
    # reachable — all four qualified citations live in scripts/test.sh, so
    # rewriting those four comment lines, a legitimate edit, drives qual_n to
    # zero honestly. Failing in that case is the SAFE direction and is kept;
    # asserting a cause the gate has not established is not, and the earlier
    # wording did exactly that.
    if bare_n == 0 or qual_n == 0:
        print("check_refs: FAIL — %d shell file(s) scanned but %d bare and %d "
              "qualified\nCASE citations resolved. Either that reference "
              "pattern stopped matching, or\nthe last citation of that shape "
              "left the tree; the check now verifies little\nor nothing "
              "either way. Restore a citation of the missing shape, or retire "
              "the\ncounter here deliberately." % (len(shell), bare_n, qual_n))
        return 1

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
            f"{len(shell)} shell file(s), {sum(case_count)} CASE citation(s) scanned"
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
