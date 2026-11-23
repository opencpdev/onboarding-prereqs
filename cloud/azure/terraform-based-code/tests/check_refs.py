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
  - RUN references living in `.rego`, `.cue`, `.md` or the tracker files.
    This was worded "which this script does not read at all", which became
    OVER-BROAD once markdown table-arity checking landed: tracked `.md` IS
    read, for table arity. It is only RUN/fixture references in those files
    that go unread.

ENFORCEMENT MECHANICS — which citation forms this gate actually matches.
Relocated here from modules/remote_dns/outputs.tf (M-12, parked at L-04):
the mechanics belong where the pattern lives, and that file was 89%
comment for three outputs and one map (176 comment / 197 total = 89.34%;
this said 88%, which no denominator produces — comment+blank is 90.9%.
DERIVE it: `git show HEAD:./modules/remote_dns/outputs.tf | wc -l`).
A bare pipe is correct HERE: the table-arity check reads tracked markdown,
not .py, and a backslash-pipe in a Python string is an invalid escape
sequence. Both the escape AND the first attempt to EXPLAIN the escape
raised SyntaxWarning from this file on import, which is why the sequence is
named in words rather than written out.

It is only GATE-ENFORCED in one exact form, and that distinction is not
cosmetic: a round-5 version of this comment claimed check_refs.py "fails
the commit if a named run stops existing", and review DISPROVED it by
renaming both runs while the citations stood — the scan exited 0. Only the
form `run` + the name in DOUBLE QUOTES, on ONE comment line, matches its
RUN_REF pattern in this file. The same-line part is load-bearing:
RUN_REF matches per line, so a citation wrapped across two lines is
invisible (check_refs.py's own KNOWN GAPS) — which is what happened to
the citation in tests/remote_dns_root.tftest.hcl on the first attempt.
Spelling the pattern out literally here would itself register as a citation
of a run called "name", which also happened on the first attempt; a bare
name is
validated only when it ends `_fails`/`_passes`/`_clean_for_now`
(RUN_REF_BARE), which neither of these does, and `.md` is not scanned
for run references AT ALL (see the KNOWN GAPS list above). Hence the quoted
form used AT THE ENFORCED SITES — verified there to make the gate actually
fire: renaming both runs turns a clean scan into DANGLING errors naming the
citation sites. DERIVE the sites; do not trust a tally.

"BELOW" is what this sentence said before the block was relocated into this
docstring, and it was then pointing at citations in a .tf file that ARE
scanned. Here it pointed at the copies in this very docstring, which the NOTE
immediately following says are NOT scanned — the sentence and its own
correction contradicted each other two paragraphs apart. Raised by review;
a referent that survives a move has to name what it refers to, not where it
used to sit.
WHAT CAME ALONG WITH THE PARAGRAPH, recorded because it exceeded the parked
instruction. M-12's row parked "relocate the comment-policy commentary ...
the paragraph explaining check_refs.py's ENFORCEMENT MECHANICS ... and leave a
one-line pointer behind". What moved also includes the `wiring.resolver_arm_id`
six-mutation COVERAGE LEDGER, with its sole-detector and DO-NOT-DELETE warnings
about specific asserts in tests/remote_dns.tftest.hcl and
tests/remote_dns_root.tftest.hcl. Review flagged that those warnings now sit
away from both the output they describe and the tests they warn against
deleting. They stay here rather than being moved a second time — the ledger and
the enforcement-mechanics paragraph are one argument, and splitting them is how
the antecedent broke the first time — but the warnings' real protection is the
citations IN those .tftest.hcl files, which this checker does scan and which
are what fails if a run is renamed. The pointer left behind in modules/remote_dns/outputs.tf names this
docstring. It is EIGHT comment lines, not the "one-line pointer" the
park asked for and an earlier version of this sentence claimed — the
relocation needs to say what moved and where, and that does not fit in
one line. DERIVED with `git diff --numstat modules/remote_dns/outputs.tf` = 8 added, all comment lines. An earlier version said SEVEN and claimed to be derived, which is the defect this sentence is about.

NOTE, true since this block was relocated: THESE COPIES are not the
enforced ones. sources() globs *.tf, modules/*/*.tf and
tests/*.tftest.hcl — not *.py — so run references inside this
docstring are never scanned. The two run names remain enforced
where they are cited in tests/remote_dns.tftest.hcl and
tests/remote_dns_root.tftest.hcl, so nothing is lost
operationally — but the sentence above describes their ORIGINAL
site, not this one.
Three successive tallies here were wrong, each invalidated by the same
round's own fix, so the recipe replaces the number permanently. It globs
`*.tf` (not just main.tf) because check_refs.py scans every root `.tf`,
every `modules/*/*.tf` and every `tests/*.tftest.hcl` — a citation added to
validation.tf or locals.tf would be enforced, and a main.tf-only recipe
would not see it. One line it returns is this recipe echoing itself:
  grep -n '#.*run "' *.tf modules/*/*.tf tests/*.tftest.hcl

ENFORCEMENT SCOPE of this checker's own run-reference matching — which is what
the next paragraph is about. The heading here used to read "COVERAGE LEDGER for
modules/remote_dns/outputs.tf's `wiring.resolver_arm_id`", captioning the wrong
text: that ledger is the bullet list below, which opens "re-point at a sibling
(`virtual_network_id`)" and is now labelled where it actually begins. The first
correction of this said the ledger "begins further down, at SOLE DETECTOR" —
also wrong, since SOLE DETECTOR sits inside the LAST of its bullets, so the
fix for a mislabelled heading mislabelled it again. Cited by anchor rather
than line number, per this docstring's own warning two paragraphs up.

Scope, stated because BOTH obvious summaries are false — a universal
negative ("citations elsewhere are not enforced") and an enumeration ("and
the one at :207") each failed review in the same wrong-action direction, by
implying a site is unenforced and thereby inviting the re-wrap that would
actually un-enforce it. ENFORCED, stated as a RULE because every attempt to
state it as a file list has been invalidated by its own round's fix — three
rounds running, most recently when finding 1's mirror added two more quoted
citations to tests/remote_dns.tftest.hcl and the list said that file had
none: **any citation using the quoted form (the `run` keyword plus a
double-quoted name) on a single comment line, in any root
`*.tf`, any `modules/*/*.tf`, or any `tests/*.tftest.hcl`, is enforced.**
That is check_refs.py's scan set; derive the current sites with the grep
above rather than trusting any list, including this one. NOT enforced for
RUN REFERENCES: `.md` (the tracker rows) and `.py` (tests/mutation_sweep.py).
Note the qualifier — tracked `.md` IS scanned, for markdown table arity;
it is only run references it never reads, and a shortened version of this
sentence lost that distinction and implied the tracker rows are ungated
entirely; and the BARE, backticked citation of
`inbound_endpoint_sits_in_the_reserved_inbound_subnet` in the
`inbound_endpoint_location` note in modules/remote_dns/outputs.tf, which has neither the quotes nor a
RUN_REF_BARE suffix. (Cited by anchor, not by line number: an earlier
version said ":127", which was prose — check_refs.py's own docstring warns
about exactly this, having had its line cites moved by later edits.)
COVERAGE LEDGER for modules/remote_dns/outputs.tf's `wiring.resolver_arm_id`
— six mutations, and "this key" in the bullets below means that key. (Named
here because the ledger MOVED: in its original home the antecedent was the
block it sat in.)
  - re-point at a sibling (`virtual_network_id`)            -> CAUGHT, in
    BOTH run "exports_are_real_resource_attributes_not_placeholders" and
    run "dnsresolver_root_resolves_the_inbound_subnet_name"
  - hardcode to ".../mock-rg/.../dnsResolvers/mock-resolver" (the literal
    the deleted `mock_resource` default used to supply — quoted, not named,
    because that block no longer exists) -> CAUGHT, in those same two runs
    (GREEN until tests/remote_dns_root.tftest.hcl gained an
    `override_resource` on the resolver — historically how it was closed,
    though round 5's module-run pin now catches it too, so closure no
    longer rests on that override alone. That was a real gap, NOT an
    equivalent mutant: under a real provider the id is not the mock
    literal, so the exported value does change — both sides of the
    comparison merely collapsed to the same default.)
  - PAIRED re-point of this key AND `resolver_id` together  -> CAUGHT,
    by tests/remote_dns.tftest.hcl's exact pin, which PREDATES L-04's
    round 3. An earlier version of this note claimed the mutation was
    "structurally invisible" until the root exact pin was added; review
    measured that false (delete the root pin and it is still caught; the
    module file run in isolation fails on its own). The root pin is
    defence in depth FOR THIS MUTATION — accurate here, and do NOT
    generalise the phrase: for `inbound_private_ip` the same wording was
    measured FALSE (neither of its two pins is redundant; each catches the
    other's literal and nothing else does). What the equality clause ALONE
    cannot see is any change applied to BOTH of its sides — that much is
    true.
  - hardcode to the ROOT run's own override literal         -> CAUGHT, in
    run "exports_are_real_resource_attributes_not_placeholders"
  - hardcode to the MODULE run's own override literal       -> CAUGHT, in
    run "dnsresolver_root_resolves_the_inbound_subnet_name"
  - PAIRED HARDCODE of this key AND `resolver_id` to the MODULE run's own
    literal -> CAUGHT only in
    run "dnsresolver_root_resolves_the_inbound_subnet_name", whose exact
    pin is its SOLE DETECTOR: delete that pin and the suite goes fully
    green. See the DO-NOT-DELETE note at that pin.

THREE of these six have a single detecting assert, not one — measured, and
an earlier version of this note claimed the sixth was "the only one with a
single point of failure", which is false and self-contradicted by bullets 4
and 5 two lines above, each of which names one run:
  mutation 4 -> only tests/remote_dns.tftest.hcl's exact
                `wiring.resolver_arm_id` pin. NOT its `resolver_id` pin —
                measured both ways: delete the `resolver_id` pin and
                mutation 4 is STILL caught; delete the
                `wiring.resolver_arm_id` pin and the suite goes fully
                green. An earlier version of this very line named the
                `resolver_id` pin, crediting an assert that is the sole
                detector of NOTHING in this set while leaving the real
                sole detector off a list whose entire purpose is to stop
                someone deleting one. The identical phrase IS correct on
                the next line, for the root file — which is why this read
                as shorthand rather than as the misattribution it was.
  mutation 5 -> only tests/remote_dns_root.tftest.hcl's equality clause
  mutation 6 -> only tests/remote_dns_root.tftest.hcl's exact `resolver_id` pin
Do NOT read "the sixth is the load-bearing one" out of this ledger: delete
any ONE of those three asserts and a whole mutation class stops being
detected. What is distinctive about the sixth is not uniqueness — it is
that its sole detector is the pin an earlier comment explicitly authorised
deleting.
    These last two were the disclosed residue, and the disclosure was
    WRONG: I recorded them as a forced equivalent mutant needing "a second
    positive root fixture". Review measured that one extra assert clause in
    the EXISTING module run closes it, because that run already overrides
    the resolver with a different id. Two oracles pinned to different
    values leave no literal that satisfies both. NO residue remains on this
    key — do not re-add the deferral.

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

# R-37: resolving a cited `*.yaml`. The regex above matches a NAME; this decides
# whether that name points at anything. Kept separate from the scan so the
# selftest can drive it with a synthetic filesystem.
PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def _root_exists(relname):
    """Does `relname` exist at the PROJECT ROOT (not the caller's cwd)?

    Anchored on this file's own location rather than `os.getcwd()`, so a
    citation resolves the same way whatever directory the hook runs from.
    """
    return os.path.exists(os.path.join(PROJECT_ROOT, relname))


def _cited_yaml(comment):
    """(name, dotted) for every *.yaml a comment cites.

    `\b` matches between `.` and a letter, so FIXTURE_REF stops at the dot of a
    dotfile: `.pre-commit-config.yaml` comes back as `pre-commit-config.yaml`.
    That dot is part of the FILENAME, not punctuation, so whether one was
    written is captured here and carried into resolution.
    """
    out = []
    for m in FIXTURE_REF.finditer(comment):
        out.append((m.group(1), m.start(1) > 0 and comment[m.start(1) - 1] == "."))
    return out


def unresolved_fixtures(comment, fixtures, exists=_root_exists):
    """Names this comment cites that point at no file, as written.

    A citation resolves if it is a fixture under `tests/data/` -- the original
    case and still the common one -- or a file at the PROJECT ROOT, with the
    leading dot restored when the comment wrote one.

    R-37: resolving against `tests/data/` alone meant any comment naming
    `.pre-commit-config.yaml` -- a real, tracked file at this root, and one the
    records have genuine reason to cite -- was reported as a dangling fixture.
    The workaround was to describe the file instead of naming it, which makes
    the checker shape the prose instead of checking it.

    The dot is carried rather than stripped, so this stays STRICTER than
    skipping dotfile-adjacent names: `.foo.yaml` resolves only against a real
    `.foo.yaml`, never against a fixture named `foo.yaml`, and a dotfile that
    does not exist is still reported -- with its dot, so the report names the
    file the comment actually claimed.
    """
    bad = []
    for name, dotted in _cited_yaml(comment):
        if dotted:
            if exists("." + name):
                continue
            bad.append("." + name)
            continue
        if name in fixtures or exists(name):
            continue
        bad.append(name)
    return sorted(set(bad))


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
    "tests/test_m11_ci.sh",
    "tests/test_m12_lint_policy.sh",
    "tests/test_m13_precommit.sh",
    "tests/test_n01_readme.sh",
    "tests/test_n02_secrets.sh",
    "tests/test_n03_schema.sh",
    "tests/test_n04_ordering.sh",
    "tests/test_n05_idempotency.sh",
    "tests/test_n06_opentofu.sh",
    "tests/test_n09_guide.sh",
    "tests/test_o03_retain.sh",
    "tests/test_o04_approve.sh",
    "tests/test_o05_prompts.sh",
    "tests/test_o06_routing.sh",
    "tests/test_o07_retained.sh",
    "tests/test_o08_golden.sh",
    "tests/test_preflight.sh",
    "tests/test_r41_split.sh",
    "tests/test_r44_enumerator.sh",
    "tests/test_r45_shell_surface.sh",
    "tests/test_r57_python_surface.sh",
    "tests/test_r49_line_drift.sh",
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


# ---- R-49: `file:line` citations that have DRIFTED ---------------------------
# ROUND-30 FINDING 2 IS WHY THIS EXISTS. A line number is a citation whose
# target moves every time anyone edits above it, and this repo has now watched
# that happen twice in two rounds: round 29 found FOUR citations in one
# paragraph of `scripts/report.sh` pointing at the wrong lines -- one of them at
# a DIFFERENT REAL GUARD, which is the worst case because it still reads
# coherently -- fixed them by naming the guards' predicates instead, and did not
# GREP, so the same four numbers stood on in `tests/test_o07_retained.sh` and
# round 30 found them there, all four by then resolving to comment lines.
#
# THE NAME CHECKER ABOVE CANNOT SEE THIS, AND THAT IS THE POINT: `CASE 12`
# resolves whenever a CASE 12 exists, so a citation naming the WRONG case is
# invisible to it (round-29 F5 was exactly that). A citation checker proves a
# target EXISTS; only resolution proves it is the RIGHT target.
#
# A BACKTICK RULE WAS CONSIDERED AND REJECTED ON A MEASUREMENT, because two
# sites legitimately QUOTE a stale coordinate in order to say it was stale --
# "the citation into `scripts/output.sh` had become a masking comment" is a
# record of drift, not a pointer. `check-claims.sh` has a precedent for treating code spans as
# quotation, so skipping backticked citations looked principled. Measured over
# the tree before adopting it: backticked citations resolve to CODE 5 times and
# to a COMMENT 7 times; plain ones, 29 and 14. Backticks therefore do NOT
# discriminate quotation from live claim -- the rule would have silenced 7 real
# drifts to spare 2 quotations. Rejected, and the two quoting sites were
# reworded to name their target instead, which is better record-keeping anyway:
# the historical point is THAT a citation drifted, never which number it held.
#
# THE RULE: a `file:line` in a comment must resolve to a line of CODE. Pointing
# at a comment or a blank line is the signature of drift -- the cited construct
# moved and the surrounding prose did not. Bare basenames resolve through the
# tracked-file map (`up.sh:N` -> `scripts/up.sh:N`) because that is how this
# repo writes them; an ambiguous basename is reported rather than guessed. The
# example is spelled with an `N` on purpose: written with a real number it is
# itself a citation, and this file carried two such examples pointing at lines
# that had long since moved -- unseen for an entire epic because the scan read
# a hand-written glob list that `tests/*.py` was never in. `CITE_EXTS` is the
# one place the governed extensions are written; `cite_sources()` derives the
# scanned set from it and from git, so the two cannot drift apart.
#
# ONE TUPLE SERVES BOTH AXES -- which files are SCANNED for citations and which
# files a citation may point AT -- because the first version of this fix
# widened only the source axis and left the target axis a separate hand-written
# list. Round-1 review found the hole immediately: thirteen citations into
# `Taskfile.yml`, `inputs/*.yaml` and `inputs/schema.cue` were resolved by
# nothing, one of them landing on a blank line. Two lists is the shape of the
# defect; one tuple cannot half-close.
#
# `.md` IS DELIBERATELY ABSENT, with a reason. The markdown citations in this
# tree point overwhelmingly at `PRD.md` and `Tracker.md`, which live OUTSIDE
# this folder, are READ-ONLY by this track's rules, and are not tracked by this
# repo at all -- so every such citation would be reported as unresolvable and
# could not legally be repaired here. Drift inside TRACKED markdown is real and
# is R-50's row, not this one.
CITE_EXTS = ("sh", "py", "tf", "hcl", "rego", "yml", "yaml", "cue")
LINE_CITE = re.compile(r"\b([\w./-]+\.(?:%s)):(\d+)\b" % "|".join(CITE_EXTS))
# THE RATCHET, NOW CLOSED (R-49). O-07 round 30 shipped this resolver with
# thirteen pre-existing citations suppressed here, so that NEW drift was
# blocked from that day while six other items' records were left to their own
# rows rather than rewritten from inside O-07. R-49 is the row that was
# promised, and all thirteen are repaired: each one now names the construct its
# sentence is about instead of a line number, because a line number moves
# whenever anyone edits above it and three of these had already moved twice.
# Five of the thirteen resolved to CODE by then and were WRONG anyway -- one
# quoted a figure the target had retired -- which is the class this checker
# says in as many words that it cannot see, and the reason the repair was
# "name the construct" rather than "re-number".
#
# IT STAYS EMPTY. An entry is keyed by (citing file, target file, target line)
# -- never by the citing line number, which is itself a drifting coordinate --
# and `tests/test_r49_line_drift.sh` asserts both that this set is empty and
# that the branch reading it still suppresses what it is given, so emptying it
# cannot be mistaken for a branch that never worked.
PREEXISTING_LINE_DRIFT = set()


# ---------------------------------------------------------------------------
# R-35: A PIPELINE WHOSE CONSUMER CAN EXIT BEFORE DRAINING STDIN.
#
# Every suite and every scripts/*.sh runs `set -uo pipefail`. Under it,
# `printf ... | grep -q PAT` returns **141 WITH THE PATTERN PRESENT**: grep -q
# exits on the first match, the producer is killed by SIGPIPE, and pipefail
# reports the signal. The assertion goes RED for a string that is there, which
# is indistinguishable from a real regression at the moment it happens. R-34
# measured the rate at 0/250 idle, 2.7% ordinary and 19.0% under load.
#
# THIS GATE EXISTS BECAUSE FIXING IT ONCE DID NOT HOLD. R-34 rewrote one suite;
# R-35's row then recorded 82 survivors in three others. By the time R-35 ran,
# tests/test_preflight.sh -- the suite whose 41 instances that row names, and
# the only pipeline ever caught flaking by name -- was already at zero, while
# suites written afterwards had accumulated fresh ones nothing noticed. A
# count in a row cannot police a shape; a check can.
#
# THE ROW'S OWN DERIVATION COMMAND IS NOT THIS CHECK, AND THE DIFFERENCE IS THE
# POINT. It reads `[|][[:space:]]*(grep -q|grep -m|head )`, which
#   (a) matches the SECOND BAR OF `||`, so `|| grep -qiE ... <<<"$x"` -- a
#       herestring with no pipeline at all -- counts as a hazard, and
#   (b) anchors `q` as the FIRST flag letter, so `grep -Eq` and `grep -i -q`
#       do not count at all.
# Both were measured against this tree, not reasoned about: one false positive
# and one missed real hazard. So the flags are parsed rather than pattern-
# matched, and a bar preceded by a bar is not a pipe.
#
# `grep` with no early-exit flag, `grep -c`, `sed -n`, `tail` and `cat` all
# read to EOF and are deliberately NOT matched -- draining is the whole fix.
#
# VACUITY: a clean tree legitimately reports zero, so unlike the CASE scan
# there is no positive count to assert. What proves this check still works is
# `--selftest`, which plants each shape and each near-miss and requires the
# exact set back.
PIPE_CONSUMER = re.compile(r"(?<!\|)\|[ \t]*(grep|head)(?=[ \t]|$)")
_FLAG_WORD = re.compile(r"[ \t]+(--[A-Za-z][A-Za-z-]*|-[A-Za-z]+[0-9]*)(?=[ \t]|$|=)")


def _grep_exits_early(rest):
    """True if this grep invocation can stop reading before EOF.

    Walks the leading flag words rather than matching a fixed spelling, so
    `-q`, `-Eq`, `-i -q`, `--quiet`, `-m1` and `-m 1` are all seen. Stops at
    the first non-flag word (the pattern), and at `--`, after which nothing is
    a flag any more.
    """
    i = 0
    while True:
        m = _FLAG_WORD.match(rest, i)
        if not m:
            return False
        flag = m.group(1)
        if flag.startswith("--"):
            if flag in ("--quiet", "--silent") or flag.startswith("--max-count"):
                return True
        elif "q" in flag[1:] or "m" in flag[1:]:
            return True
        i = m.end()


def sigpipe_pipelines(paths):
    """Every pipeline whose consumer can exit before draining stdin."""
    out = []
    for path in paths:
        text = open(path, encoding="utf-8").read()
        for lineno, line in enumerate(text.split("\n"), 1):
            if line.lstrip().startswith("#"):
                continue
            for m in PIPE_CONSUMER.finditer(line):
                if m.group(1) == "head" or _grep_exits_early(line[m.end():]):
                    out.append((path, lineno, m.group(0).strip(), line.strip()))
    return out


def _tracked_by_basename():
    out = {}
    for f in subprocess.run(["git", "ls-files"], capture_output=True,
                            text=True).stdout.split():
        out.setdefault(os.path.basename(f), []).append(f)
    return out


def resolve_line_cite(target, lineno, by_basename, read):
    """-> (ok, reason). Pure given `read`, so --selftest needs no real files."""
    if os.path.exists(target):
        cands = [target]
    else:
        cands = by_basename.get(os.path.basename(target), [])
    if len(cands) != 1:
        return False, ("names no tracked file" if not cands
                       else "is ambiguous across %d tracked files" % len(cands))
    lines = read(cands[0])
    if lineno < 1 or lineno > len(lines):
        return False, "is past the end of %s (%d lines)" % (cands[0], len(lines))
    body = lines[lineno - 1].strip()
    if body == "":
        return False, "lands on a BLANK line in %s" % cands[0]
    if body.startswith("#") or body.startswith("//"):
        return False, "lands on a COMMENT in %s, not the code it names" % cands[0]
    return True, ""


def line_cites(paths):
    """Dangling `file:line` citations, as (path, lineno, kind, detail)."""
    by_basename = _tracked_by_basename()
    cache = {}

    def read(p):
        if p not in cache:
            with open(p, encoding="utf-8", errors="replace") as fh:
                cache[p] = fh.read().split("\n")
        return cache[p]

    out = []
    for path in paths:
        try:
            text = open(path, encoding="utf-8").read()
        except OSError:
            continue
        for lineno, line in enumerate(text.split("\n"), 1):
            stripped = line.strip()
            if not (stripped.startswith("#") or stripped.startswith("//")):
                continue
            for m in LINE_CITE.finditer(line):
                target, n = m.group(1), int(m.group(2))
                ok, why = resolve_line_cite(target, n, by_basename, read)
                if ok:
                    continue
                resolved = by_basename.get(os.path.basename(target), [target])
                key = (path, resolved[0] if len(resolved) == 1 else target, n)
                if key in PREEXISTING_LINE_DRIFT:
                    continue
                out.append((path, lineno, "line-cite", "%s:%d %s" % (target, n, why)))
    return out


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
# R-35: the planted shapes this gate must catch, AND the near-misses it must
# NOT fire on. The near-misses are the half that matters: every one of them is
# a rewrite this item actually shipped, so a regex that flagged them would have
# made the fix unrepresentable. `grep -c`, plain `grep`, `sed -n` and `tail`
# all read to EOF; `--` ends the flags, so what follows is a pattern and not a
# `-q`; and a full-line comment is not code.
SIGPIPE_CASES = [
    ("printf into grep -q",            'printf \'%s\\n\' "$X" | grep -q foo',       1),
    ("q not first in the cluster",     'printf \'%s\' "$X" | grep -Eq foo',           1),
    ("q as a separate flag word",      'cmd | grep -i -q foo',                        1),
    ("--quiet",                        'cmd | grep --quiet foo',                      1),
    ("--silent",                       'cmd | grep --silent foo',                     1),
    ("-m with a spaced count",         'cmd | grep -m 1 foo',                         1),
    ("-m with a joined count",         'cmd | grep -m1 foo',                          1),
    ("--max-count=1",                  'cmd | grep --max-count=1 foo',                1),
    ("head with a count",              'cmd | head -1',                               1),
    ("head with no count",             'cmd | head',                                  1),
    ("second bar of || is not a pipe", 'grep -q a <<< "$x" || grep -q b <<< "$x"',    0),
    ("plain grep drains",              'cmd | grep foo >/dev/null',                   0),
    ("grep -c drains",                 'cmd | grep -c foo >/dev/null',                0),
    ("grep -v drains",                 'cmd | grep -vE "$RE" >/dev/null',             0),
    ("grep -oE drains",                'cmd | grep -oE "pat"',                        0),
    ("grep -A1 drains",                'cmd | grep -A1 foo',                          0),
    ("sed -n drains",                  "cmd | sed -n '1,3p'",                         0),
    ("tail drains",                    'cmd | tail -1',                               0),
    ("flags end at --",                'cmd | grep -- -q',                            0),
    ("a full-line comment is not code", '   # cmd | head -1',                         0),
]


FIXTURE_CASES = [
    # (name, comment, fixture set, synthetic root files, expected unresolved)
    ("a cited fixture that exists resolves",
     "# uses bad-lifecycle-conflict.yaml", {"bad-lifecycle-conflict.yaml"}, set(), []),
    ("a typo'd fixture is still reported",
     "# uses bad-lifecycle-conflikt.yaml", {"bad-lifecycle-conflict.yaml"}, set(),
     ["bad-lifecycle-conflikt.yaml"]),
    ("R-37: a dotfile at the project root resolves",
     "# bad-* is excluded from cue vet in .pre-commit-config.yaml", set(),
     {".pre-commit-config.yaml"}, []),
    ("R-37: a dotfile that does NOT exist is reported WITH its dot",
     "# see .pre-commit-config.yaml", set(), set(), [".pre-commit-config.yaml"]),
    ("R-37: a hyphenated non-dot file at the root resolves",
     "# see docker-compose.yaml", set(), {"docker-compose.yaml"}, []),
    ("a dotted citation does NOT resolve via the fixture set",
     "# see .bad-lifecycle-conflict.yaml", {"bad-lifecycle-conflict.yaml"}, set(),
     [".bad-lifecycle-conflict.yaml"]),
    ("an un-hyphenated name is not a candidate at all",
     "# the file input.example.yaml", set(), set(), []),
    ("two citations on one line are resolved independently",
     "# .pre-commit-config.yaml and bad-no-such-fixture.yaml", set(),
     {".pre-commit-config.yaml"}, ["bad-no-such-fixture.yaml"]),
]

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

    # R-35: the SIGPIPE-consumer gate. A clean tree reports zero, so nothing
    # about running it on this repo proves it still works — only a planted
    # instance does. Each case is a ONE-LINE file, so a hit is unambiguous.
    with tempfile.TemporaryDirectory() as d:
        path = os.path.join(d, "case.sh")
        for name, body, want in SIGPIPE_CASES:
            with open(path, "w", encoding="utf-8") as fh:
                fh.write(body + "\n")
            got = len(sigpipe_pipelines([path]))
            ok = got == want
            if not ok:
                failures.append(name)
            print(f"  {'ok  ' if ok else 'FAIL'} sigpipe {name:48s} "
                  f"hits={got} want={want}")

    # R-37: fixture-citation resolution. Driven with a SYNTHETIC root so the
    # cases cannot be satisfied by whatever happens to sit in this repo -- with
    # one deliberate exception below, which is the opposite test.
    for name, comment, fixtures, root, want in FIXTURE_CASES:
        got = unresolved_fixtures(comment, fixtures, exists=lambda n, r=root: n in r)
        ok = got == want
        if not ok:
            failures.append(name)
        print(f"  {'ok  ' if ok else 'FAIL'} fixture {name:52s} {got}")
        if not ok:
            print(f"       expected {want}")

    # THE LIVE ONE. The cases above prove the LOGIC; this proves the logic is
    # pointed at the real tree -- it fails if `.pre-commit-config.yaml` is
    # renamed or moved out of the project root, which is exactly the regression
    # a synthetic root cannot see.
    live = unresolved_fixtures("# bad-* is excluded in .pre-commit-config.yaml", set())
    live_ok = live == []
    if not live_ok:
        failures.append("live .pre-commit-config.yaml resolves")
    print(f"  {'ok  ' if live_ok else 'FAIL'} fixture "
          f"{'LIVE: .pre-commit-config.yaml resolves at the project root':52s} {live}")

    total = (len(ARITY_CASES) + len(MESSAGE_CASES) + len(CASE_CASES)
             + len(DECLARING_CASES) + len(WIRING_CASES)
             + len(SIGPIPE_CASES) + len(FIXTURE_CASES) + 1)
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


def cite_sources():
    """Every file in the work tree whose comments the `file:line` rule governs.

    DERIVED, not globbed. The line-cite scan used to read `sources()` plus the
    shell suites -- five hand-written globs that between them omitted
    `tests/*.py` and `policy/*.rego`, so the checker did not read its own
    language and three drifted citations sat inside THIS FILE, through an
    entire epic of commits it was gating. Asking git which files exist and
    `CITE_EXTS` which ones the rule covers removes the place where a new
    directory can be silently out of scope.

    Outside a work tree there is nothing to ask, so it falls back to a
    recursive glob rather than silently scanning nothing.
    """
    exts = tuple("." + e for e in CITE_EXTS)
    try:
        tracked = subprocess.run(["git", "ls-files"], capture_output=True,
                                 text=True, check=True).stdout
        # UNTRACKED-BUT-NOT-IGNORED IS IN SCOPE, and leaving it out was a
        # measured defect rather than a theoretical one. `git ls-files` alone
        # reads only what is already committed, so the file an item ADDS is
        # invisible to this scan until the commit that lands it -- the checker
        # is blind to precisely the file under review. R-49 shipped its own new
        # suite through TWO green gates carrying a dangling citation in its own
        # comments, and the checker reported it on the first run AFTER the
        # commit. That is the same vacuity `main()` already refuses when the
        # path set comes back empty: a scan that cannot reach the current
        # change is not a pass. `--exclude-standard` keeps `.gitignore`d paths
        # out, so `claude-chat-memory.md` stays unreadable to the gate as the
        # hard rule requires.
        others = subprocess.run(
            ["git", "ls-files", "--others", "--exclude-standard"],
            capture_output=True, text=True, check=True).stdout
        return sorted({p for p in (tracked + "\n" + others).split("\n")
                       if p.endswith(exts)})
    except (OSError, subprocess.CalledProcessError):
        return sorted(p for p in glob.glob("**/*", recursive=True)
                      if p.endswith(exts) and os.path.isfile(p))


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
            for name in unresolved_fixtures(comment, fixtures):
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
    # pass over the DECLARING_SUITES set, whose size is NOT written here — the
    # sentence that used to be here named a size, went stale as the set grew,
    # and then its own correction named the new size and the size before it,
    # which is the same rot one edit later. `len(DECLARING_SUITES)` if you need
    # it. The audit is what makes adding a name to that set a loud act rather
    # than a silent grant of permission.
    dangling.extend(declaring_hygiene(shell))
    # R-49: `file:line` citations resolved against the tree. The path set is
    # `cite_sources()` -- every tracked file with a governed extension -- and
    # NOT the name checker's sources plus the shell suites, which is what it
    # was until the omission of `tests/*.py` was measured. See the LINE_CITE
    # block for why a name checker cannot see this class.
    cite_paths = cite_sources()
    if not cite_paths:
        print("check_refs: FAIL — no file:line-citable sources found, so the "
              "drift check\nscanned NOTHING and its success would be vacuous.")
        return 1
    dangling.extend(line_cites(cite_paths))
    # R-35: pipelines whose consumer can exit before draining stdin. Kept in
    # its OWN list rather than folded into `dangling`, because the dangling
    # summary says a reference "cites something that does not exist" -- true of
    # every other entry there and false of this one. A finding reported under
    # the wrong sentence sends the reader looking for the wrong defect.
    sigpipe = sigpipe_pipelines(shell)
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
    # reachable — SIX qualified citations live across THREE files (DERIVED:
    # scripts/plan.sh 1, scripts/test.sh 4, scripts/up.sh 1). This said "all
    # four qualified citations live in scripts/test.sh", which was false at
    # HEAD as well as here: the docstring above was rewritten without grepping
    # the claim below it, which is R-30's own rule. So
    # rewriting those comment lines, a legitimate edit, drives qual_n to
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

    for path, lineno, consumer, line in sigpipe:
        print(f"  SIGPIPE  {path}:{lineno} -> `{consumer}`  {line[:90]}")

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

    if sigpipe:
        print(
            f"\ncheck_refs: FAIL — {len(sigpipe)} pipeline(s) feed a consumer "
            f"that can exit before\ndraining stdin. Under `set -o pipefail` the "
            f"producer is then killed by SIGPIPE and\nthe pipeline returns 141 "
            f"WITH THE PATTERN PRESENT — a RED assertion for a string\nthat is "
            f"there. Rewrite it: `printf '%s\\n' \"$X\" | grep -q P` becomes\n"
            f"`grep -q P <<< \"$X\"`, `| grep -q P` becomes `| grep P >/dev/null`, "
            f"and `| head -N`\nbecomes `| sed -n '1,Np'`. See R-35."
        )

    if dangling or arity or sigpipe:
        return 1

    if verbose:
        print("check_refs: OK — every cited check/run/fixture exists, "
              "every markdown table row has its header's cell count, "
              "and no pipeline feeds a consumer that can exit before draining "
              "stdin.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
