#!/usr/bin/env python3
"""O-07's mutation sweep: apply each mutant, run the suite, revert, print the sum.

ROUND-15 FINDING 4. The round-14 record claimed these figures were produced
by "a committed script (`scratchpad/remeasure_r14.py`)" and called that "the
only reason to believe this block". No such path existed in the repo: the file
lived in a session-local harness scratchpad outside the working tree, which
will vanish. The NUMBERS reproduced exactly when the reviewer re-ran them --
the defect was the PROVENANCE claim, which is the one thing a reader cannot
check for themselves. A guarantee that rests on an unreachable file is not a
guarantee. This is that script, committed, and extended to the two HCL
mutants round 14 measured by hand and then counted in the same sentence.

WHY THIS EXISTS AT ALL, rather than being re-typed each round: three
consecutive rounds (12, 13, 14) wrote mutation scores whose pass+fail did not
equal the suite total, every time because the suite grew between the
measurement and the write-up. Printing `sum` next to each result makes that
visible in the output instead of inferable from it, and running the whole set
from one command makes "re-measure after the last edit" a single action.

USAGE
    python3 tests/mutate_o07.py            # every mutant
    python3 tests/mutate_o07.py --list     # names only, no runs

EVERY MUTANT IS REVERTED AND THE FILE'S sha256 RE-CHECKED. A mutation that
cannot be applied is a hard error, not a skip: a silently-inapplicable mutant
reports a green suite and reads as proof.
"""
import hashlib
import re
import subprocess
import sys

O7 = "tests/test_o07_retained.sh"
N9 = "tests/test_n09_guide.sh"
M8 = "tests/test_m08_output.sh"   # owns scripts/output.sh, which round 18 brought into this item

_WHITELIST_RAISE = '    raise Unmodelled(\n        f"the value {tok!r} is not `true`, `false` or a null spelling; "\n        "this scanner models only those")'

# ROUND-26 FINDING 2: the "narrowed back to DEPTH 1" mutant rewrote only
# `_ev_raw` and left `_ev_norm` as the full re-serialised count, so the
# predicate could never fire -- it was a DUPLICATE of the deletion mutant,
# scoring the same 307/9, and the comment that removed the round-24 mutant
# because "this one subsumes it" was FALSE EVIDENCE: two scores credited to
# one property. Both lines are rewritten now, which reproduces the REAL
# round-24 guard (occurrences at depth 1 vs parsed keys).
_DUP_NOW = (
    '_ev_raw="$(echo "$INPUT" | jq -n --stream \'[inputs] | length\' 2>/dev/null || true)"\n'
    '_ev_norm="$(echo "$INPUT" | jq -c . 2>/dev/null | jq -n --stream \'[inputs] | length\' 2>/dev/null || true)"'
)
_DUP_R24 = (
    '_ev_raw="$(echo "$INPUT" | jq -n --stream \'[inputs | select((length == 2 and (.[0] | length) == 1) or (length == 1 and (.[0] | length) == 2))] | length\' 2>/dev/null || true)"\n'
    '_ev_norm="$(echo "$INPUT" | jq \'[keys[]] | length\' 2>/dev/null || true)"'
)

EMPTY_BLK = '''  if [ -z "$1" ]; then
    echo "report: FAILED — the file argument is empty." >&2
    echo "  An empty path names no file. Pass a \\`terraform output -json\\` document," >&2
    echo "  or pipe one on stdin with no argument at all." >&2
    exit 1
  fi
'''


def _drop_extra(s):
    i = s.index('  if [ $# -gt 1 ]; then')
    j = s.index('  fi\n', i) + len('  fi\n')
    return s[:i] + s[j:]


def _move_dir_guard(s):
    line = '  reject_directory "stdin" /dev/stdin\n'
    s = s.replace(line, '', 1)
    anchor = '    exit 1\n  fi\n  slurp_stdin\nfi\n'
    return s.replace(anchor, '    exit 1\n  fi\n' + line + '  slurp_stdin\nfi\n', 1)


# (label, file, suite, mutate)
MUTANTS = [
    ("post-slurp probe disabled (`if false`)", "scripts/report.sh", O7,
     lambda s: s.replace('  if [ -z "$INPUT" ]; then\n    _tail_err=',
                         '  if false; then\n    _tail_err=', 1)),
    ("stdin directory guard MOVED to after the probe", "scripts/report.sh", O7, _move_dir_guard),
    ("stdin directory guard replaced with `:`", "scripts/report.sh", O7,
     lambda s: s.replace('  reject_directory "stdin" /dev/stdin\n', '  :\n', 1)),
    ("loop stderr unsuppressed (`done 2>/dev/null` -> `done`)", "scripts/report.sh", O7,
     lambda s: s.replace('  done 2>/dev/null\n', '  done\n', 1)),
    # REPOINTED AT ROUND 24: round-24 F3 replaced the line loop with the
    # NUL-chunk read, so `_line` became vestigial and this mutant SURVIVED
    # at a full green -- dead code, not an equivalent mutant. The round-8
    # F3 property (a read that fails without assigning must not trip
    # `set -u`) now lives on `_nulchunk`, so the mutant follows it.
    ('`_nulchunk=""` deleted from slurp_stdin (was `_line`, round-8 F3)',
     "scripts/report.sh", O7,
     lambda s: s.replace('  _nulchunk=""\n', '', 1)),
    ("empty-argument MESSAGE block deleted (dispatch kept)", "scripts/report.sh", O7,
     lambda s: s.replace(EMPTY_BLK, '', 1)),
    ('dispatch reverted to `[ "${1:-}" != "" ]`', "scripts/report.sh", O7,
     lambda s: _drop_extra(s).replace('if [ $# -ge 1 ]; then\n' + EMPTY_BLK,
                                      'if [ "${1:-}" != "" ]; then\n', 1)),
    ("extra-argument guard deleted (round-14 F6)", "scripts/report.sh", O7, _drop_extra),
    ("empty-DOCUMENT guard deleted (round-15 F5)", "scripts/report.sh", O7,
     lambda s: s.replace('if [ -z "$INPUT" ]; then\n  echo "report: FAILED — the document is empty." >&2\n', 'if false; then\n', 1)),
    ('report header reverted to "still running in Azure"', "scripts/report.sh", O7,
     lambda s: s.replace('  echo "RETAINED RESOURCES — levels this config does not manage"',
                         '  echo "RETAINED RESOURCES — still running in Azure, no longer managed by Terraform"', 1)),
    ("non-object-document guard deleted (round-16 F5)", "scripts/report.sh", O7,
     lambda s: s.replace('if ! echo "$INPUT" | jq -e \'type == "object"\' >/dev/null 2>&1; then',
                         'if false; then', 1)),
    # ROUND-23 FINDING 4 -- BOTH REMOVED-MUTANT NOTES CARRIED STALE
    # DENOMINATORS (194/0 and 235/0); the suite scores 276/0 today, and the
    # figures were right only on the day they were written. The CONCLUSIONS
    # held -- both are genuinely equivalent mutants -- but the arithmetic was
    # unverifiable, which is the defect rounds 13, 14, 17 and 22 each
    # recorded. Round 22 corrected the sibling figure INSIDE THE SECOND OF
    # THESE TWO COMMENTS and left the first: instance fixed, class left, one
    # file apart.
    # THE FIX IS NOT A FRESH NUMBER. A "full green" is the whole claim here --
    # the mutant changes NOTHING, so the baseline is the baseline, whatever
    # it happens to be this round. Recording a denominator for an equivalent
    # mutant invites exactly this staleness while adding no information. The
    # per-mutant table above carries live figures; these two notes do not.
    # DELIBERATELY ABSENT: "tree sweep loses its `-i`" (round-16 F2).
    # MEASURED as an EQUIVALENT MUTANT -- a FULL GREEN -- because no
    # file in the tree currently contains a case variant, so dropping `-i`
    # changes no outcome. R-30 answer (2): it must NOT be recorded as tested.
    # The `-i` IS proven, by a measurement this single-file harness cannot
    # express: planting `Left running in Azure, no longer managed by
    # Terraform.` and `they are left running in azure after a retain.` in
    # end-user-guide.md each score 346 passed / 1 failed OF 347, and both
    # scored a full green before the `-i` was added. (RE-MEASURED AT ROUND 27,
    # when CASE 33 and CASE 30's three new paths took the suite 323 -> 347:
    # a figure quoted against a suite total is stale the moment the suite
    # grows, and this one is quoted WITH its denominator precisely so the
    # staleness is visible rather than silent. 346 + 1 = 347 checks.)
    # (ROUND-17 FINDING 3
    # caught the figure first written here, "192/1 of 194": 192+1 = 193, not
    # 194. The REASONING was reproduced and holds; only the arithmetic was
    # wrong -- the denominator property rounds 13 and 14 established, broken
    # inside the sentence written to replace a mutant. Re-measured at round
    # 17 against the shipped suite, and the sum is printed beside it for the
    # same reason the sweep prints one.) That is a TWO-file mutation (the guard and a
    # planted positive), which is the shape this script does not do -- stated
    # here rather than quietly approximated with a mutant that proves nothing.
    # ROUND-28 FINDING 1 -- THE TWO GUARDS CASE 30 DID NOT REACH. Both of
    # these scored a FULL GREEN (347/0) before the case was extended: the
    # suite could not tell a guard that PRINTS ITS MESSAGE from one that
    # dies at rc 127 reaching for an unpreflighted `sed`. They are mutated
    # by making the message depend on an external rather than by deleting
    # the guard, because deletion was already caught and reaching-for-an-
    # external was not -- the defect class is rounds 5, 6 and 20.
    ("failing-stream guard's message reaches for an unpreflighted `sed` (round-28 F1)",
     "scripts/report.sh", O7,
     lambda s: s.replace(
         'echo "report: FAILED \u2014 the input stream could not be read." >&2',
         'echo "report: FAILED \u2014 the input stream could not be read." | sed s/XX/YY/ >&2', 1)),
    ("external preflight's message reaches for an unpreflighted `sed` (round-28 F1)",
     "scripts/report.sh", O7,
     lambda s: s.replace(
         'echo "report: FAILED \u2014 \\`$_bin\\` is not on PATH, and this script needs it." >&2',
         'echo "report: FAILED \u2014 \\`$_bin\\` is not on PATH, and this script needs it." | sed s/XX/YY/ >&2', 1)),
    ("document-COUNT guard deleted (round-18 F2, the fabricated report)", "scripts/report.sh", O7,
     lambda s: s.replace('if [ "$_doc_count" -ne 1 ]; then', 'if false; then', 1)),
    # RE-ANCHORED AT ROUND 20: the single `jq` check became a loop over
    # both externals, so this mutant's anchor drifted and the sweep HARD
    # ERRORED rather than skipping -- which is the behaviour that makes
    # a drifted anchor visible instead of silently reducing coverage.
    # It now deletes the preflight ENTIRELY (both externals), where the
    # round-20 mutant below narrows it back to `jq` alone.
    ("external preflight deleted entirely (round-19 F3)", "scripts/report.sh", O7,
     lambda s: s.replace('  if ! command -v "$_bin" >/dev/null 2>&1; then', '  if false; then', 1)),
    ("zero-document branch deleted (round-19 F6: blank input told it was concatenated)",
     "scripts/report.sh", O7,
     lambda s: s.replace('  if [ "$_doc_count" -eq 0 ]; then', '  if false; then', 1)),
    # RE-ANCHORED AT ROUND 20 for the same reason: round-20 F1 wrapped the
    # lookahead's colon test in `_strip_comment`.
    ("derive_retained refuses a bare `enabled:` again (round-19 F5)",
     "tests/derive_retained.py", O7,
     lambda s: s.replace('if _ni > indent and ":" not in _strip_comment(_nxt):',
                         'if True:', 1)),
    ("external preflight narrowed back to jq only (round-20 F2: `column` unguarded)",
     "scripts/report.sh", O7,
     lambda s: s.replace('for _bin in jq column; do', 'for _bin in jq; do', 1)),
    ("null-vs-newline lookahead tests the RAW line again (round-20 F1)",
     "tests/derive_retained.py", O7,
     lambda s: s.replace('if _ni > indent and ":" not in _strip_comment(_nxt):',
                         'if _ni > indent and ":" not in _nxt:', 1)),
    ("entry-shape guard deleted (round-21 F5: a malformed entry silences R-8)",
     "scripts/report.sh", O7,
     lambda s: s.replace('if ! echo "$INPUT" | jq -e \'all(.[]; type == "object" and has("value"))\' >/dev/null 2>&1; then',
                         'if false; then', 1)),
    # DELIBERATELY ABSENT: "header oracle loses its LINE anchor" (round-21 F3).
    # MEASURED as an EQUIVALENT MUTANT -- a FULL GREEN -- because
    # dropping the anchor changes nothing unless a SHADOWING COMMENT exists,
    # and none does today. R-30 answer (2): it must NOT be recorded as
    # tested. This is the SECOND such mutant in this sweep (the first is the
    # `-i` above), and both share a shape worth naming: a guard against
    # something ENTERING the tree cannot be mutation-proven while that thing
    # is absent. The anchor IS proven, by a TWO-file measurement this
    # single-file harness cannot express: insert a comment containing
    # `echo "RETAINED RESOURCES"` into scripts/report.sh and reword the real
    # header to "levels still running in Azure". ROUND-22 FINDING 2 CAUGHT
    # THE FIGURE FIRST WRITTEN HERE -- "with the anchor, 224/2" -- AS BOTH
    # UNREPRODUCIBLE AND ARITHMETICALLY IMPOSSIBLE: this suite has no
    # `set -e` and always prints a summary summing to its total, so 224+2
    # cannot occur. Round-17 F3's defect, one mutant later, inside the note
    # written to REPLACE a mutant.
    # RE-MEASURED, AND THE SCORE IS NOT THE EVIDENCE -- WHICH ASSERTIONS FAIL
    # IS. RE-MEASURED AT ROUND 28, AND THE OLD FIGURE WAS WRONG IN A WAY A
    # RE-BASE WOULD NOT HAVE FIXED: "Both forms score 233/2 of 235" quoted
    # ONE total for a mutation whose effects land in TWO suites, and 235 was
    # a `test_o07_retained` total from round 22. Round 27 re-based the `-i`
    # note below and left this one untouched -- the half-applied correction
    # that round-27 F3 filed against the CASE list, repeated in the file
    # that records it (ROUND-28 FINDING 7). Measured on the shipped bytes,
    # BOTH suites, BOTH forms:
    #   WITH the anchor    -> test_n09_guide 197/2 of 199; the failures are
    #                         "§8a quotes report.sh's ACTUAL section header
    #                         verbatim" and the byte-identical sample block.
    #                         test_o07_retained 352/2 of 354, where TWO
    #                         assertions fire, not one (ROUND-29 FINDING 7 --
    #                         this named only the first): the round-13 F1 pin
    #                         "the header does NOT assert the levels are
    #                         still running in Azure" DETECTS the reworded
    #                         header, which is correct, AND the tree sweep
    #                         "NO tracked file emits the retired 'running in
    #                         Azure' sentence" fires on the planted text. A
    #                         2-failure score attributed to ONE assertion is
    #                         a half-read measurement, and this note's whole
    #                         point is that WHICH assertion fires is the
    #                         evidence.
    #   WITHOUT it         -> the same totals, and that is the point: a score
    #                         cannot tell the forms apart. WHICH assertion
    #                         fires does. The verbatim-header check passes
    #                         VACUOUSLY (the extraction has collapsed to the
    #                         bare phrase) and "SELF-PROOF: the extracted
    #                         header is the FULL line" fires in its place.
    # So the SELF-PROOF, not the anchor, is what makes a collapse loud -- and
    # a bare pass/fail count could never have shown that.
    # RE-ANCHORED AT ROUND 25: the guard this deleted was replaced by the
    # raw-vs-reserialised comparison, so the old anchor drifted and the
    # sweep HARD ERRORED rather than skipping -- the behaviour that makes
    # a drifted anchor visible instead of silently reducing coverage.
    ("duplicate guard deleted entirely (round-23 F1, round-25 form)",
     "scripts/report.sh", O7,
     lambda s: s.replace('if [ -n "$_ev_raw" ] && [ -n "$_ev_norm" ] && [ "$_ev_raw" -gt "$_ev_norm" ]; then',
                         'if false; then', 1)),
    ("NUL guard deleted (round-24 F3: the twenty-first shape, now guarded)",
     "scripts/report.sh", O7,
     lambda s: s.replace('if [ "${HAD_NUL:-0}" -ne 0 ]; then', 'if false; then', 1)),
    # REMOVED AT ROUND 25, SUPERSEDED RATHER THAN DROPPED: the round-24
    # mutant narrowed the counter from occurrences to CLOSE events at
    # depth 1. Round-25 F1 replaced the whole depth-1 approach, and the
    # mutant below ("narrowed back to DEPTH 1") subsumes it -- it reverts
    # to the round-24 form, which is strictly wider than the round-23 one
    # the old mutant tested. Keeping both would credit two scores to one
    # property.
    # ROUND-26 FINDING 2: this mutant rewrote only `_ev_raw` and left
    # `_ev_norm` as the full re-serialised count, so the predicate could
    # never fire -- it was a DUPLICATE of the deletion mutant above,
    # scoring the same 307/9, and the comment that removed the round-24
    # mutant on the grounds that this one subsumed it was therefore
    # FALSE EVIDENCE. Two of the sweep's scores were credited to one
    # property. Both lines are rewritten now, which reproduces the real
    # round-24 guard (occurrences at depth 1 vs parsed keys).
    ("duplicate guard narrowed back to DEPTH 1 (round-25 F1: nested duplicates)",
     "scripts/report.sh", O7,
     lambda s: s.replace(_DUP_NOW, _DUP_R24, 1)),
    # RE-ANCHORED AT ROUND 26: round-26 F1 replaced the serialised-escape
    # test with a codepoint test, so the old anchor drifted and the sweep
    # HARD ERRORED rather than skipping.
    ("escaped-NUL guard deleted (round-25 F2, round-26 form)",
     "scripts/report.sh", O7,
     lambda s: s.replace(
         'if echo "$INPUT" | jq -e \'[(.. | select(type == "string")), (paths | .[] | select(type == "string"))] | any(explode | any(. == 0))\' >/dev/null 2>&1; then',
         'if false; then', 1)),
    # ROUND-19 FINDING 1: scripts/output.sh's document-count guard shipped
    # with ZERO coverage -- disabling it left every suite green. It is
    # covered by test_m08_output CASE 19 now, and mutated here so the
    # sweep can say so rather than the row asserting it.
    ("output.sh document-COUNT guard deleted (round-19 F1)", "scripts/output.sh", M8,
     lambda s: s.replace('if [ -n "$_n" ] && [ "$_n" -ne 1 ]; then', 'if false; then', 1)),
    # REPOINTED AT ROUND 18. This mutant used to flip the copy of the
    # not-valid-JSON sentence inside the TYPE guard; round-18's
    # document-count guard made that copy unreachable, the mutant SURVIVED
    # at a full green, and the dead branch was deleted. It now flips the
    # LIVE copy, in the count guard that actually answers for a truncated
    # document.
    ("not-valid-JSON message degraded (round-17 F6, live copy)", "scripts/report.sh", O7,
     lambda s: s.replace('  echo "report: FAILED — the document is not valid JSON." >&2',
                         '  echo "report: FAILED — the document is a not JSON, not a JSON object." >&2', 1)),
    # ROUND-18 FINDING 5: the mutant here used to flip only the hand-written
    # boolean blacklist, so a CAUGHT verdict read as proof of the whitelist
    # property that round-18 F1 falsified. The blacklist is gone; what is
    # mutated now is the FALL-THROUGH -- the line that makes this a whitelist
    # at all. Restoring the old `return None` IS the defect F1 measured.
    ("derive_retained stops failing closed: unmodelled values return None (round-18 F1)",
     "tests/derive_retained.py", O7,
     lambda s: s.replace(_WHITELIST_RAISE, '    return None', 1)),
    # THE TWO HCL MUTANTS round 14 measured by hand and then counted as if the
    # script had produced them. They are the other half of F1's class fix.
    ("advisory reverted to the retired sentence", "validation.tf", O7,
     lambda s: s.replace('RETAIN intent (create:false, delete:false), so Terraform will stop managing',
                         'RETAINED (left running in Azure, no longer managed by Terraform)', 1)),
    ("retired sentence restored in an emitted `description`", "outputs.tf", O7,
     lambda s: s.replace('Terraform does not manage them (PRD R-8)',
                         'left running in Azure (PRD R-8)', 1)),
    # The guide oracle, which lives in the other suite.
    ('§8a claims "you will never see it" again', "end-user-guide.md", N9,
     lambda s: s.replace('That is **not rare**: both shipped inputs trigger it.',
                         'So on an ordinary run you will never see it.', 1)),
]


def _run(suite):
    out = subprocess.run(["bash", suite], capture_output=True, text=True).stdout
    m = re.search(r"(\d+) passed, (\d+) failed", out)
    if not m:
        raise SystemExit(f"could not parse a summary from {suite}")
    return int(m.group(1)), int(m.group(2))


def main():
    if "--list" in sys.argv:
        for label, path, suite, _ in MUTANTS:
            print(f"{path:22} {suite:28} {label}")
        return 0
    rc = 0
    for suite in (O7, N9, M8):
        p, f = _run(suite)
        print(f"{p:>4} passed / {f} failed  (sum {p + f})   BASELINE {suite}")
    print()
    for label, path, suite, fn in MUTANTS:
        orig = open(path, encoding="utf-8").read()
        sha = hashlib.sha256(orig.encode()).hexdigest()
        mutated = fn(orig)
        if mutated == orig:
            print(f"   !! NOT APPLIED -- {label} ({path}); the anchor has drifted")
            rc = 1
            continue
        open(path, "w", encoding="utf-8").write(mutated)
        try:
            p, f = _run(suite)
        finally:
            open(path, "w", encoding="utf-8").write(orig)
            back = hashlib.sha256(open(path, encoding="utf-8").read().encode()).hexdigest()
            if back != sha:
                raise SystemExit(f"REVERT FAILED for {path} after: {label}")
        flag = "" if f else "   <-- SURVIVED"
        if not f:
            rc = 1
        print(f"{p:>4} passed / {f} failed  (sum {p + f})   {label}{flag}")
    return rc


if __name__ == "__main__":
    sys.exit(main())
