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
    immediately precedes it. Measured on the current tree: 38 of 112 run names
    carry those suffixes, so a bare reference to any of the other 74 (e.g. the
    seven `*_hardcoded` runs) is NOT validated; and the context requirement
    means a suffixed name with no preceding token is missed too — `main.tf:181`
    is exactly that case and remains uncovered. Net: 1 bare ref validated.
  - Fixture refs must contain a HYPHEN. The two non-hyphenated fixtures
    (`valid.yaml`, `minimal.yaml`) are therefore unvalidated: a typo such as
    `valod.yaml` is missed.
  - A reference split across two comment lines.
  - A fixture cited without its `.yaml` suffix.
  - A `check.x_y` with only one underscore.
  - References living in `.rego`, `.cue`, `.md` or the tracker files, which this
    script does not read at all.

Exit 0 = clean, 1 = at least one dangling reference.
Usage: python3 tests/check_refs.py [--verbose]
"""

import glob
import os
import re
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


def sources():
    return sorted(
        glob.glob("*.tf") + glob.glob("modules/*/*.tf") + glob.glob("tests/*.tftest.hcl")
    )


def main():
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

    if verbose or dangling:
        print(
            f"check_refs: {len(files)} files | universe: "
            f"{len(checks)} checks, {len(runs)} runs, {len(fixtures)} fixtures"
        )

    for path, lineno, kind, name in dangling:
        print(f"  DANGLING {kind:8s} {path}:{lineno} -> {name}")

    if dangling:
        print(
            f"\ncheck_refs: FAIL — {len(dangling)} comment(s) cite something that "
            f"does not exist.\nEither create it, or fix the comment. A comment that "
            f"describes a guard which\nisn't there is worse than no comment: it is "
            f"load-bearing documentation that lies."
        )
        return 1

    if verbose:
        print("check_refs: OK — every cited check/run/fixture exists.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
