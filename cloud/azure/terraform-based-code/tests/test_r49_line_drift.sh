#!/usr/bin/env bash
# =============================================================================
# tests/test_r49_line_drift.sh — the `file:line` drift ratchet is CLOSED, and
# the checker holding it is FALSIFIABLE (R-49).
#
# WHAT O-07 LEFT BEHIND. Round 30 added `check_refs.py`'s line-cite resolver —
# a `file:line` written in a comment must land on CODE, because landing on a
# comment or a blank line is the signature of drift: the cited construct moved
# and the prose did not. It shipped with thirteen pre-existing citations
# suppressed by `PREEXISTING_LINE_DRIFT`, deliberately, so that NEW drift was
# blocked from that day while six other items' records were left to their own
# rows. R-49 is the row that was promised. An allowlist nobody ever empties is
# just a second copy of the defect with a reassuring name.
#
# THE FIX IS NOT RE-NUMBERING. Every entry was repaired by naming the construct
# the sentence is actually about — `read_plan_json`, the `_lifecycle_default_*`
# locals, CASE 24 in tests/test_m07_up.sh — because a coordinate is a thing that
# moves whenever anyone edits ABOVE it, and three of these had already moved
# twice. Where the citation was carrying a QUOTE that the target no longer
# contains (`up.sh` recorded a decision "after nine review rounds"; M-10
# retired that figure), the quote went too: a correct pointer to prose that has
# since changed is still a false claim.
#
# WHY THIS SUITE EXISTS RATHER THAN A GREEN RUN. With the allowlist empty, the
# ONLY thing standing between this tree and the next drifted citation is the
# resolver — and until now nothing proved the resolver still worked. A checker
# with no fixtures reports zero for a clean tree and zero for a dead regex, and
# this repo has twice shipped the second while reading it as the first. So:
# CASE 2 proves the branch that reads the allowlist still suppresses what it
# is given -- that and no more, since five of the thirteen resolved to CODE and
# were being hidden by nothing -- and CASE 3 plants every failure shape the
# resolver claims to catch, plus the control that a citation landing on CODE
# stays silent.
#
# CASE 4 IS THE BLIND SPOT THE ROW DID NOT KNOW IT HAD, AND IT HAD TWO HALVES.
# The scan read `*.tf`, `modules/*/*.tf`, `tests/*.tftest.hcl`, `tests/*.sh`
# and `scripts/*.sh` — a hand-written glob list that omitted `tests/*.py` and
# `policy/*.rego`, so the checker did not read its OWN language and three
# drifted citations were sitting inside `check_refs.py` itself, invisible.
# Widening that SOURCE axis was the first half. Round 1 of this item's review
# found the second: the TARGET axis was a separate hand-written list, so a
# citation into `Taskfile.yml`, `inputs/*.yaml` or `inputs/schema.cue` was
# resolved by nothing — thirteen more of them, one landing on a blank line.
# Both axes now read the single `CITE_EXTS` tuple, and this case asserts the
# scanned set equals git ∩ that tuple rather than trusting a glob to keep up.
# `.md` is deliberately outside it, for the reason written at `CITE_EXTS`:
# those citations point at READ-ONLY files this track may not edit, and
# markdown drift is R-50's row.
#
# HONEST LIMITS, so "the ratchet is closed" is not read wider than it is. The
# resolver only inspects a line whose STRIPPED form starts with `#` or `//`, so
# a citation in a trailing inline comment, inside a Python docstring, or inside
# a `/* */` block is never resolved; and `LINE_CITE` matches only a bare
# `path` plus colon plus digits, not `file.sh#L12` or "file.sh line 12". The
# digit form is spelled out in WORDS here on purpose: writing the literal makes
# this sentence a live citation of a file that does not exist, which is exactly
# how this comment failed the checker the moment the file became TRACKED.
# Round 1 of this item's review
# planted all of these against the shipped module to confirm they are missed,
# and then scanned the tree and found no live instance of any of them -- latent,
# not open. CASE 5's grep shares the same anchor and inherits the same hole.
# Drift inside TRACKED MARKDOWN is a different quadrant again and is R-50's.
#
# CASES: 1-6 — see the banners below; check_refs.py asserts the banners equal
# this declared set, and tests/check_refs.py's DECLARING_SUITES must name this
# file or the declaration is refused rather than honoured.
# =============================================================================
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

pass=0
fail=0
check() {
  local desc="$1" result="$2"
  if [ "$result" -eq 0 ]; then echo "PASS: $desc"; pass=$((pass + 1))
  else echo "FAIL: $desc"; fail=$((fail + 1)); fi
}
die() { echo "FATAL: $*" >&2; exit 99; }

CR="$SELF_DIR/tests/check_refs.py"
[ -r "$CR" ] || die "check_refs.py is missing: $CR"
command -v python3 >/dev/null 2>&1 || die "python3 is not on PATH"

# The probe imports the SHIPPED module and drives it directly. Everything it
# plants lives in a scratch directory it chdirs into, so no fixture here can
# resolve through the real tree by accident.
cat > "$WORK/probe.py" <<'PY'
import os, sys, tempfile
sys.path.insert(0, os.path.join(sys.argv[1], "tests"))
import check_refs as C

mode = sys.argv[2]

def plant(d, name, body):
    with open(os.path.join(d, name), "w", encoding="utf-8") as fh:
        fh.write(body)

TARGET = "x = 1\n# a comment line\n\ny = 2\n"   # code, comment, blank, code

if mode == "allowlist":
    print("ALLOWLIST_SIZE=%d" % len(C.PREEXISTING_LINE_DRIFT))

elif mode == "shapes":
    d = tempfile.mkdtemp()
    os.chdir(d)
    plant(d, "t.sh", TARGET)
    cases = [("missing", "nosuch.sh:1"), ("pasteof", "t.sh:99"),
             ("comment", "t.sh:2"), ("blank", "t.sh:3"),
             ("code", "t.sh:4")]
    for name, cite in cases:
        plant(d, "c.sh", "# see %s for the rule\n" % cite)
        hits = C.line_cites(["c.sh"])
        print("SHAPE %s %s" % (name, "REPORTED" if hits else "SILENT"))

elif mode == "suppression":
    d = tempfile.mkdtemp()
    os.chdir(d)
    plant(d, "t.sh", TARGET)
    plant(d, "c.sh", "# see t.sh:2 for the rule\n")
    keep = C.PREEXISTING_LINE_DRIFT
    try:
        C.PREEXISTING_LINE_DRIFT = set()
        print("NOKEY %s" % ("REPORTED" if C.line_cites(["c.sh"]) else "SILENT"))
        C.PREEXISTING_LINE_DRIFT = {("c.sh", "t.sh", 2)}
        print("WITHKEY %s" % ("REPORTED" if C.line_cites(["c.sh"]) else "SILENT"))
        C.PREEXISTING_LINE_DRIFT = {("c.sh", "t.sh", 3)}
        print("WRONGKEY %s" % ("REPORTED" if C.line_cites(["c.sh"]) else "SILENT"))
    finally:
        C.PREEXISTING_LINE_DRIFT = keep

elif mode == "fallback":
    # The no-git branch, which nothing else reaches: CASE 4 only ever exercises
    # the git path. Forcing the exception is the only way to find out whether
    # the fallback returns the right files or silently returns none.
    d = tempfile.mkdtemp()
    os.mkdir(os.path.join(d, "sub"))
    plant(d, "a.sh", "x=1\n")
    plant(d, os.path.join("sub", "b.py"), "y = 1\n")
    plant(d, "c.md", "# not governed\n")
    os.chdir(d)
    real = C.subprocess.run
    def boom(*a, **k):
        raise OSError("no git here")
    try:
        C.subprocess.run = boom
        got = C.cite_sources()
    finally:
        C.subprocess.run = real
    print("FALLBACK=%s" % ",".join(sorted(got)))

elif mode == "untracked":
    # THE HALF THE REAL TREE CANNOT PROVE. `coverage` compares the scan against
    # git in the project itself, where an untracked governed file usually does
    # not exist -- so widening the scan and then reverting it would BOTH read
    # green there. A scratch repo makes the distinction visible: one committed
    # file, one untracked, one ignored, and the answer must contain exactly the
    # first two.
    d = tempfile.mkdtemp()
    os.chdir(d)
    C.subprocess.run(["git", "init", "-q", "."], capture_output=True)
    C.subprocess.run(["git", "config", "user.email", "t@e"], capture_output=True)
    C.subprocess.run(["git", "config", "user.name", "t"], capture_output=True)
    plant(d, ".gitignore", "ignored.sh\n")
    plant(d, "committed.sh", "x=1\n")
    C.subprocess.run(["git", "add", "committed.sh", ".gitignore"], capture_output=True)
    C.subprocess.run(["git", "commit", "-qm", "x"], capture_output=True)
    plant(d, "brandnew.sh", "y=1\n")
    plant(d, "ignored.sh", "z=1\n")
    print("UNTRACKED_SCAN=%s" % ",".join(sorted(C.cite_sources())))

elif mode == "vacuity":
    os.chdir(sys.argv[1])
    import io, contextlib
    keep = C.cite_sources
    try:
        C.cite_sources = lambda: []
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            rc = C.main()
        print("VACUITY_RC=%d" % rc)
        print("VACUITY_SAID_SO=%d" % int("scanned NOTHING" in buf.getvalue()))
    finally:
        C.cite_sources = keep

elif mode == "coverage":
    os.chdir(sys.argv[1])
    import subprocess
    tracked = [p for p in subprocess.run(
        ["git", "ls-files"], capture_output=True, text=True).stdout.split("\n") if p]
    others = [p for p in subprocess.run(
        ["git", "ls-files", "--others", "--exclude-standard"],
        capture_output=True, text=True).stdout.split("\n") if p]
    exts = tuple("." + e for e in C.CITE_EXTS)
    want = {p for p in tracked + others if p.endswith(exts)}
    got = set(C.cite_sources())
    print("CITE_EXTS=%s" % ",".join(C.CITE_EXTS))
    print("UNSCANNED=%d" % len(want - got))
    for p in sorted(want - got)[:20]:
        print("  missing %s" % p)
    print("EXTRA=%d" % len(got - want))
    for p in sorted(got - want)[:20]:
        print("  extra %s" % p)
PY

# =============================================================================
# CASE 1 — the allowlist is EMPTY. The row's Acceptance allows "every remaining
# entry carries a written reason" as the alternative; it is not taken, and the
# reason is the STOPPING RULE's: a reason in a comment is prose, nothing checks
# it, and the thirteen entries already carried a written reason — collectively,
# in the paragraph above them — the whole time they were drifting further.
# =============================================================================
SIZE="$(python3 "$WORK/probe.py" "$SELF_DIR" allowlist)" || die "the probe failed"
[ "$SIZE" = "ALLOWLIST_SIZE=0" ] \
  && check "PREEXISTING_LINE_DRIFT is empty" 0 \
  || { echo "    $SIZE"; check "PREEXISTING_LINE_DRIFT is empty" 1; }

# ...and emptying it is only meaningful if the checker reads the real tree. The
# whole-tree run is the assertion the row names.
( cd "$SELF_DIR" && python3 tests/check_refs.py >"$WORK/refs.out" 2>&1 )
[ $? -eq 0 ] \
  && check "check_refs.py is rc 0 over the tree with nothing suppressed" 0 \
  || { sed -n '1,20p' "$WORK/refs.out" | sed 's/^/    /'
       check "check_refs.py is rc 0 over the tree with nothing suppressed" 1; }

# =============================================================================
# CASE 2 — THE SUPPRESSION BRANCH WAS LOAD-BEARING. Emptying a list that never
# suppressed anything is a no-op dressed as a fix, and nothing in the tree
# could tell the two apart: both read as "rc 0, allowlist empty". Planting a
# drifted citation and then allowlisting it proves the branch works, and the
# wrong-key plant proves the key is (citing file, RESOLVED target, line) rather
# than something looser that would silence a whole file.
# =============================================================================
python3 "$WORK/probe.py" "$SELF_DIR" suppression > "$WORK/sup.out" 2>&1 \
  || die "the suppression probe failed: $(cat "$WORK/sup.out")"
grep -x 'NOKEY REPORTED' "$WORK/sup.out" >/dev/null \
  && check "a drifted citation is REPORTED when nothing allowlists it" 0 \
  || check "a drifted citation is REPORTED when nothing allowlists it" 1
grep -x 'WITHKEY SILENT' "$WORK/sup.out" >/dev/null \
  && check "and SUPPRESSED when its exact key is allowlisted" 0 \
  || check "and SUPPRESSED when its exact key is allowlisted" 1
grep -x 'WRONGKEY REPORTED' "$WORK/sup.out" >/dev/null \
  && check "a key naming a DIFFERENT line suppresses nothing" 0 \
  || check "a key naming a DIFFERENT line suppresses nothing" 1

# =============================================================================
# CASE 3 — EVERY FAILURE SHAPE THE RESOLVER CLAIMS, PLANTED. A clean tree and a
# dead regex both report zero. These four plants are what tells them apart, and
# the fifth is the control without which "reports everything" would also pass.
# =============================================================================
python3 "$WORK/probe.py" "$SELF_DIR" shapes > "$WORK/shapes.out" 2>&1 \
  || die "the shapes probe failed: $(cat "$WORK/shapes.out")"
for shape in missing pasteof comment blank; do
  grep -x "SHAPE $shape REPORTED" "$WORK/shapes.out" >/dev/null \
    && check "a citation that $shape is reported" 0 \
    || check "a citation that $shape is reported" 1
done
grep -x 'SHAPE code SILENT' "$WORK/shapes.out" >/dev/null \
  && check "a citation landing on CODE is NOT reported" 0 \
  || check "a citation landing on CODE is NOT reported" 1

# =============================================================================
# CASE 4 — THE SCAN READS EVERY FILE THE RULE GOVERNS, derived rather than
# globbed. `tests/check_refs.py` carried three drifted citations of its own
# while this check ran on every commit, because the glob list that fed it was
# written by hand and `tests/*.py` was never in it. The set is now git ∩ the
# citation regex's own extension list, and both directions are asserted: a file
# the rule governs must be scanned, and a scanned path must be one git tracks.
# =============================================================================
python3 "$WORK/probe.py" "$SELF_DIR" coverage > "$WORK/cov.out" 2>&1 \
  || die "the coverage probe failed: $(cat "$WORK/cov.out")"
grep -x 'UNSCANNED=0' "$WORK/cov.out" >/dev/null \
  && check "every tracked file the citation rule governs is scanned" 0 \
  || { sed -n '1,12p' "$WORK/cov.out" | sed 's/^/    /'
       check "every tracked file the citation rule governs is scanned" 1; }
grep -x 'EXTRA=0' "$WORK/cov.out" >/dev/null \
  && check "and the scan reaches nothing git does not know about" 0 \
  || { sed -n '1,12p' "$WORK/cov.out" | sed 's/^/    /'
       check "and the scan reaches nothing git does not know about" 1; }
# ...and the half the project tree cannot show. An UNTRACKED governed file must
# be scanned: reading `git ls-files` alone made the checker blind to the file
# the current item ADDS, and R-49's own new suite carried a dangling citation
# through two green gates because of it, failing on the first run after the
# commit that tracked it. An IGNORED file must still be unreachable -- the hard
# rule keeps `claude-chat-memory.md` out of every gate.
python3 "$WORK/probe.py" "$SELF_DIR" untracked > "$WORK/unt.out" 2>&1 \
  || die "the untracked probe failed: $(cat "$WORK/unt.out")"
grep -x 'UNTRACKED_SCAN=brandnew.sh,committed.sh' "$WORK/unt.out" >/dev/null \
  && check "an untracked, unignored file is scanned; an ignored one is not" 0 \
  || { sed -n '1,4p' "$WORK/unt.out" | sed 's/^/    /'
       check "an untracked, unignored file is scanned; an ignored one is not" 1; }
for e in py yml yaml cue; do
  grep -E "^CITE_EXTS=.*\b$e\b" "$WORK/cov.out" >/dev/null \
    && check "and .$e is one of the governed extensions" 0 \
    || check "and .$e is one of the governed extensions" 1
done
# PATTERN WITNESS (R-65). Nothing can make the tool EMIT this string -- it is
# the text the tool must never print -- so a disappearance assertion over it
# can only rot one way: a typo in its own pattern, after which it passes
# forever. The sample below is a literal of the forbidden text, and the SAME
# bound pattern must still match it. Bind once, read twice: mistype the
# pattern and this reddens.
# The loop above asserts the PRESENT extensions through `$e`, which resolves to
# a different string on every iteration and so ties nothing to this spelling.
P_CITE_MD='^CITE_EXTS=.*\bmd\b'
SAMPLE_CITE_MD='CITE_EXTS=sh,py,yml,yaml,cue,md'
grep -E "$P_CITE_MD" <<< "$SAMPLE_CITE_MD" >/dev/null \
  && check "the md pattern still matches a CITE_EXTS line that DOES govern markdown" 0 \
  || check "the md pattern still matches a CITE_EXTS line that DOES govern markdown" 1
grep -E "$P_CITE_MD" "$WORK/cov.out" >/dev/null \
  && check "and .md is deliberately NOT (R-50 owns markdown drift)" 1 \
  || check "and .md is deliberately NOT (R-50 owns markdown drift)" 0
# ...and the branch CASE 4 never reaches: outside a work tree there is no git
# to ask, and a fallback that returned nothing would make the vacuity guard in
# CASE 6 fire on every such run rather than scanning what is there.
python3 "$WORK/probe.py" "$SELF_DIR" fallback > "$WORK/fb.out" 2>&1 \
  || die "the fallback probe failed: $(cat "$WORK/fb.out")"
grep -x 'FALLBACK=a.sh,sub/b.py' "$WORK/fb.out" >/dev/null \
  && check "outside a work tree it falls back to a recursive glob, filtered" 0 \
  || { sed -n '1,4p' "$WORK/fb.out" | sed 's/^/    /'
       check "outside a work tree it falls back to a recursive glob, filtered" 1; }

# =============================================================================
# CASE 5 — THE REPAIRED CITATIONS NAME A CONSTRUCT. Eight of the thirteen
# landed on a comment; the other five resolved to CODE and were WRONG anyway —
# `up.sh:283` pointed at a `U8` error-message line while the sentence quoted a
# scope decision, which is round-29's F5 exactly and the one class this checker
# admits it cannot see. Nothing can assert "the pointer is right", so what is
# asserted instead is that the repaired sites no longer carry a NUMBER: the
# files below cite their targets by name now, and a number reappearing in them
# is the regression.
#
# THIS IS NOT A TREE-WIDE BAN, and could not be. `tests/test_o08_golden.sh`
# addresses `scripts/approve.sh` by ABSOLUTE LINE on purpose -- its mutation
# battery has no other way to name a line -- and `scripts/report.sh` and
# `tests/test_o07_retained.sh` still cite `scripts/output.sh` by number, all
# currently resolving to code. Those are outside this row. What is inside it is
# the set of sites R-49 actually rewrote, which must not quietly re-acquire the
# habit.
# =============================================================================
cd "$SELF_DIR" || die "cannot cd to the project root"
REPAIRED="locals.tf lifecycle.tf main.tf scripts/approve.sh scripts/destroy.sh
scripts/refresh.sh tests/check_refs.py tests/lifecycle.tftest.hcl
tests/test_m05_tasks.sh tests/test_m09_tasks.sh tests/test_n09_guide.sh
tests/test_o04_approve.sh tests/test_o05_prompts.sh tests/test_o06_routing.sh
tests/data/bad-lifecycle-defaults-inverted.yaml
tests/data/bad-lifecycle-no-defaults-lifecycle.yaml"
BAD=0
for f in $REPAIRED; do
  # FAIL CLOSED on a path that is not there. `grep` on a missing file leaves
  # HITS empty, which reads exactly like a clean file -- so a repaired file
  # that was renamed would silently drop out of the only guard holding the
  # by-name discipline. Found by round 1 of this item's review, and it is
  # the same vacuity shape as the `cite_paths` guard in CASE 6.
  if [ ! -r "$f" ]; then
    echo "    $f is listed as repaired but is not readable"
    BAD=1
    continue
  fi
  HITS="$(grep -nE '^[[:space:]]*(#|//).*[A-Za-z0-9_]\.(sh|py|tf|hcl|rego|yml|yaml|cue):[0-9]+' -- "$f")"
  if [ -n "$HITS" ]; then
    echo "    $f still cites by line number:"
    printf '%s\n' "$HITS" | sed -n '1,4p' | sed 's/^/      /'
    BAD=1
  fi
done
check "the repaired sites cite their targets by NAME, not by line number" "$BAD"
# ...and the scan is not vacuous: a file that DOES cite by number must trip it.
printf '# see scripts/up.sh:283 for the rule\n' > "$WORK/planted.sh"
grep -nE '^[[:space:]]*(#|//).*[A-Za-z0-9_]\.(sh|py|tf|hcl|rego|yml|yaml|cue):[0-9]+' -- "$WORK/planted.sh" >/dev/null \
  && check "and that scan finds a planted line-number citation" 0 \
  || check "and that scan finds a planted line-number citation" 1

# =============================================================================
# CASE 6 — AN EMPTY PATH SET FAILS CLOSED. `cite_sources()` derives its list
# from git, so the day someone runs this outside a work tree, renames `tests/`,
# or changes CITE_EXTS to something that matches nothing, the scan would
# silently verify NOTHING and report rc 0 — which is the shape of every
# confident zero this repo has had to retract. The guard is asserted here
# rather than trusted, because the sibling guard it was modelled on (the shell
# scan's) had no fixture either and nobody would have known if it had rotted.
# =============================================================================
python3 "$WORK/probe.py" "$SELF_DIR" vacuity > "$WORK/vac.out" 2>&1 \
  || die "the vacuity probe failed: $(cat "$WORK/vac.out")"
grep -x 'VACUITY_RC=1' "$WORK/vac.out" >/dev/null \
  && check "an empty citable-source set makes check_refs FAIL, not pass" 0 \
  || { sed -n '1,6p' "$WORK/vac.out" | sed 's/^/    /'
       check "an empty citable-source set makes check_refs FAIL, not pass" 1; }
grep -x 'VACUITY_SAID_SO=1' "$WORK/vac.out" >/dev/null \
  && check "and says the scan was vacuous rather than naming a bad reference" 0 \
  || check "and says the scan was vacuous rather than naming a bad reference" 1

# =============================================================================
echo
echo "test_r49_line_drift: $pass passed, $fail failed"
[ "$fail" -eq 0 ] || exit 1
