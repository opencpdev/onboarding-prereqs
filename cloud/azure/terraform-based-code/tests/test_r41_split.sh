#!/usr/bin/env bash
# =============================================================================
# tests/test_r41_split.sh — every precondition is its own CHECKABLE OBJECT, and
# the ordering contract survives the split (R-41).
#
# THE DEFECT THIS PINS. `expect_failures` names a checkable OBJECT, never a
# condition. While all of validation.tf's preconditions hung off one
# `terraform_data.validation`, every negative run in the suite asserted only
# "something in that resource rejected this input" — so a run could pass on a
# rule it was not written for. O-02 hit that for real twice: five edge-isolating
# runs passed on an unrelated over-strict precondition no matter which edge was
# deleted, and a measurably non-equivalent mutant was unobservable because the
# run outcome never changed.
#
# WHAT THE SPLIT HAS TO PRESERVE, and why each invariant below exists:
#   * `terraform_data.validation` stays, with NO preconditions of its own, so
#     every module block in main.tf, and the depends_on ordering contract
#     main.tf's own header block documents, do not change. That contract is what
#     makes a friendly precondition message beat a provider's raw "Missing
#     required argument", and it is load-bearing for G-03.
#   * the aggregator depends_on EVERY per-rule object, or a rule is simply
#     never evaluated and the gate it provides is gone — silently.
#   * no run may name the aggregator in `expect_failures` any more. The
#     aggregator carries no condition, so naming it would assert nothing and
#     Terraform would report `Missing expected failure`.
#
# WHY THERE IS A MUTANT PER INVARIANT. Five assertions that all pass against a
# correct tree prove nothing about what they would do against a broken one —
# the fail-open this repo keeps closing. CASES 2-6 each break ONE thing in a
# COPY and require that invariant, and only that invariant, to go red.
#
# SCOPE: `validation.tf`. `terraform_data.naming` carries two DL-1
# preconditions on one object and `tests/naming.tftest.hcl` still names it --
# the same defect, in an object this item did not split. It is R-62, not an
# oversight, and invariant 2 below deliberately does not reach it.
#
# CASES: 1-7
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

command -v python3 >/dev/null 2>&1 || die "python3 is not on PATH"
[ -r "$SELF_DIR/validation.tf" ] || die "validation.tf is missing"
[ -r "$SELF_DIR/main.tf" ]       || die "main.tf is missing"

# -----------------------------------------------------------------------------
# The checker. It takes a DIRECTORY so the same code judges the real tree and
# each mutated copy -- a checker that can only be pointed at the repo cannot be
# shown to fail, and an unfalsifiable checker is what CASES 2-6 exist to rule
# out. One line per invariant, `OK <code>` or `FAIL <code>: <detail>`.
# -----------------------------------------------------------------------------
CHECKER="$WORK/split_check.py"
cat > "$CHECKER" <<'CHECK_EOF'
import glob, os, re, sys

root = sys.argv[1]
codes = []


def report(code, detail=None):
    codes.append(code)
    if detail is None:
        print("OK %s" % code)
    else:
        print("FAIL %s: %s" % (code, detail))
        report.bad = True


report.bad = False


def resources(text):
    """Every top-level `resource "terraform_data" "<name>"` block, by brace depth."""
    out, lines = [], text.split("\n")
    for i, l in enumerate(lines):
        m = re.match(r'^resource "terraform_data" "([^"]+)" \{', l)
        if not m:
            continue
        depth, j = 0, i
        while j < len(lines):
            depth += lines[j].count("{") - lines[j].count("}")
            if depth == 0 and j > i:
                break
            j += 1
        out.append((m.group(1), "\n".join(lines[i:j + 1])))
    return out


val = open(os.path.join(root, "validation.tf"), encoding="utf-8").read()
blocks = dict(resources(val))
# Objects a test may legally name live anywhere in the root module -- e.g.
# `terraform_data.naming`, which naming.tf declares -- so existence is checked
# against every .tf here, while the per-rule invariants below stay scoped to
# validation.tf.
declared = set(blocks)
for p in sorted(glob.glob(os.path.join(root, "*.tf"))):
    declared |= {n for n, _ in resources(open(p, encoding="utf-8").read())}
rule_names = sorted(n for n in blocks if n != "validation")
total_pre = len(re.findall(r"^ *precondition \{", val, re.M))

# 1. the aggregator asserts nothing of its own.
if "validation" not in blocks:
    report("aggregator-present", "validation.tf declares no terraform_data.validation")
else:
    n = len(re.findall(r"^ *precondition \{", blocks["validation"], re.M))
    report("aggregator-present") if n == 0 else report(
        "aggregator-present", "terraform_data.validation still carries %d precondition(s)" % n)

# 2. one rule per object, and no rule left behind.
owned = {n: len(re.findall(r"^ *precondition \{", b, re.M)) for n, b in blocks.items()
         if n != "validation"}
many = sorted(n for n, c in owned.items() if c != 1)
if many:
    report("one-rule-per-object",
           "these objects do not hold exactly one precondition: %s" % ", ".join(many))
elif sum(owned.values()) != total_pre:
    report("one-rule-per-object",
           "validation.tf holds %d preconditions but %d sit in per-rule objects"
           % (total_pre, sum(owned.values())))
else:
    report("one-rule-per-object")

# 3. the aggregator waits for every rule -- a rule it does not name is never
#    evaluated before the modules, which is the whole point of the aggregator.
dep = re.search(r"depends_on\s*=\s*\[(.*?)\]", blocks.get("validation", ""), re.S)
named = set(re.findall(r"terraform_data\.([A-Za-z0-9_]+)", dep.group(1))) if dep else set()
missing = sorted(set(rule_names) - named)
extra = sorted(named - set(rule_names))
if missing or extra:
    report("aggregator-waits-for-every-rule",
           "not named: %s; named but absent: %s" % (missing or "-", extra or "-"))
else:
    report("aggregator-waits-for-every-rule")

# 4. every test names a rule object, never the aggregator (which cannot fail).
offenders, unknown = [], []
for p in sorted(glob.glob(os.path.join(root, "tests", "*.tftest.hcl"))):
    # Full-line comments are dropped FIRST. Several runs quote an
    # `expect_failures = [...]` list in their own prose to record what an
    # earlier item did, and a scanner that reads those reports a violation in
    # a file that has none -- measured here: the first pass of this very
    # split flagged two runs that were already correct.
    txt = "\n".join(l for l in open(p, encoding="utf-8").read().split("\n")
                    if not re.match(r"^\s*#", l))
    for m in re.finditer(r"expect_failures\s*=\s*\[(.*?)\]", txt, re.S):
        for obj in re.findall(r"terraform_data\.([A-Za-z0-9_]+)", m.group(1)):
            if obj == "validation":
                offenders.append(os.path.basename(p))
            elif obj not in declared:
                unknown.append("%s -> terraform_data.%s" % (os.path.basename(p), obj))
if offenders:
    report("tests-name-a-rule-not-the-aggregator",
           "expect_failures still names terraform_data.validation in %s"
           % ", ".join(sorted(set(offenders))))
elif unknown:
    report("tests-name-a-rule-not-the-aggregator",
           "expect_failures names objects validation.tf does not declare: %s"
           % ", ".join(sorted(set(unknown))))
else:
    report("tests-name-a-rule-not-the-aggregator")

# 5. the G-03 ordering contract: every module still waits for the aggregator.
main = open(os.path.join(root, "main.tf"), encoding="utf-8").read()
lines = main.split("\n")
lost = []
for i, l in enumerate(lines):
    m = re.match(r'^module "([^"]+)" \{', l)
    if not m:
        continue
    depth, j = 0, i
    while j < len(lines):
        depth += lines[j].count("{") - lines[j].count("}")
        if depth == 0 and j > i:
            break
        j += 1
    # NOT a substring test over the block. A `depends_on` edited down to
    # `[terraform_data.naming]` under a comment that still mentions
    # terraform_data.validation is the realistic G-03 regression, and a
    # substring test calls it compliant -- measured: the first version of this
    # invariant passed against exactly that module (CASE 7 plants it).
    block = [l for l in lines[i:j + 1] if not re.match(r"^\s*#", l)]
    dep = re.search(r"depends_on\s*=\s*\[(.*?)\]", "\n".join(block), re.S)
    edges = [e.strip() for e in dep.group(1).split(",") if e.strip()] if dep else []
    if "terraform_data.validation" not in edges:
        lost.append(m.group(1))
if lost:
    report("modules-still-wait-for-validation",
           "these module blocks no longer depend on terraform_data.validation: %s"
           % ", ".join(lost))
else:
    report("modules-still-wait-for-validation")

print("CODES %d" % len(codes))
sys.exit(1 if report.bad else 0)
CHECK_EOF

run_check() { python3 "$CHECKER" "$1" 2>&1; }

# -----------------------------------------------------------------------------
# CASE 1 — the real tree satisfies every invariant.
# -----------------------------------------------------------------------------
echo "# CASE 1 — the split tree: one object per rule, aggregator empty, tests re-pointed"
REAL="$WORK/real.out"
run_check "$SELF_DIR" > "$REAL"
cat "$REAL"
INVARIANTS=(aggregator-present one-rule-per-object aggregator-waits-for-every-rule
            tests-name-a-rule-not-the-aggregator modules-still-wait-for-validation)
for code in "${INVARIANTS[@]}"; do
  grep -q "^OK $code\$" "$REAL" \
    && check "$code holds in the real tree" 0 \
    || check "$code holds in the real tree" 1
done

# A checker that silently stopped reporting an invariant would pass every
# assertion above by ABSENCE -- `grep -q OK` cannot tell "green" from "never
# ran". Both sides are derived: the checker counts what it emitted, this suite
# counts what it asserts, and the two must agree.
REPORTED=$(sed -n 's/^CODES \([0-9]*\)$/\1/p' "$REAL")
if [ -n "$REPORTED" ] && [ "$REPORTED" = "${#INVARIANTS[@]}" ]; then
  check "the checker emitted one line per invariant this suite asserts" 0
else
  check "the checker emitted one line per invariant this suite asserts" 1
fi

# -----------------------------------------------------------------------------
# The mutants. Each copies the tree's three subjects and breaks exactly one.
# -----------------------------------------------------------------------------
mutant_dir() {
  local d="$WORK/$1"
  mkdir -p "$d/tests"
  # EVERY root .tf, not just the two a mutant edits: the checker resolves an
  # object a test names against the whole root module, so a partial copy would
  # redden an unrelated invariant and the "and nothing else" assertions below
  # would pass for the wrong reason.
  cp "$SELF_DIR"/*.tf "$d/"
  cp "$SELF_DIR"/tests/*.tftest.hcl "$d/tests/"
  echo "$d"
}

# Assert the EXACT SET of invariants a mutation reddens. Not "at least this
# one": a mutation that reddens everything proves no assertion in particular,
# and a mutation that reddens a second invariant tells you the two overlap --
# which is a fact worth stating rather than hiding behind a loose match.
#   fails_exactly <checker-output> <description> <code>...
fails_exactly() {
  local out="$1" desc="$2"; shift 2
  local want="$(printf '%s\n' "$@" | sort | tr '\n' ' ')"
  local got="$(sed -n 's/^FAIL \([a-z-]*\):.*/\1/p' "$out" | sort | tr '\n' ' ')"
  if [ "$want" = "$got" ]; then
    check "$desc" 0
  else
    echo "    wanted: $want"
    echo "    got:    $got"
    check "$desc" 1
  fi
}

# -----------------------------------------------------------------------------
# CASE 2 — a precondition put back on the aggregator is caught.
# -----------------------------------------------------------------------------
echo "# CASE 2 — a rule smuggled back onto the aggregator goes red"
M2="$(mutant_dir m2)"
python3 - "$M2/validation.tf" <<'M2_EOF'
import io, re, sys
p = sys.argv[1]
s = io.open(p, encoding="utf-8").read()
anchor = 'resource "terraform_data" "validation" {\n'
if s.count(anchor) != 1:
    sys.stderr.write("MUTANT: cannot locate the aggregator\n"); sys.exit(3)
smuggled = (anchor + "\n  lifecycle {\n    precondition {\n"
            "      condition     = var.input_file == var.input_file\n"
            '      error_message = "smuggled"\n'
            "    }\n  }\n")
io.open(p, "w", encoding="utf-8").write(s.replace(anchor, smuggled))
M2_EOF
run_check "$M2" > "$WORK/m2.out"
# Two invariants, deliberately: the aggregator now carries a rule AND that
# rule sits in no per-rule object, which is what one-rule-per-object counts.
# The overlap is real, so the assertion names both rather than pretending to
# isolate one.
fails_exactly "$WORK/m2.out" \
  "a precondition smuggled onto the aggregator reddens exactly aggregator-present and one-rule-per-object" \
  aggregator-present one-rule-per-object

# -----------------------------------------------------------------------------
# CASE 3 — two rules sharing one object is caught.
# -----------------------------------------------------------------------------
echo "# CASE 3 — two rules merged back into one object go red"
M3="$(mutant_dir m3)"
python3 - "$M3/validation.tf" <<'M3_EOF'
import io, re, sys
p = sys.argv[1]
lines = io.open(p, encoding="utf-8").read().split("\n")
# Move the LAST per-rule object's precondition into the FIRST one, so the tree
# keeps every rule but one object now holds two.
starts = [i for i, l in enumerate(lines) if re.match(r'^ *precondition \{', l)]
if len(starts) < 2:
    sys.stderr.write("MUTANT: fewer than two preconditions to merge\n"); sys.exit(3)
def block(i):
    d, j = 0, i
    while j < len(lines):
        d += lines[j].count("{") - lines[j].count("}")
        if d == 0 and j > i:
            return j
        j += 1
    raise SystemExit("MUTANT: unbalanced block")
last_s, last_e = starts[-1], block(starts[-1])
moved = lines[last_s:last_e + 1]
del lines[last_s:last_e + 1]
first_s = [i for i, l in enumerate(lines) if re.match(r'^ *precondition \{', l)][0]
lines[first_s:first_s] = moved
io.open(p, "w", encoding="utf-8").write("\n".join(lines))
M3_EOF
run_check "$M3" > "$WORK/m3.out"
fails_exactly "$WORK/m3.out" \
  "two rules in one object redden one-rule-per-object and nothing else" \
  one-rule-per-object

# -----------------------------------------------------------------------------
# CASE 4 — a rule the aggregator forgets to wait for is caught.
# -----------------------------------------------------------------------------
echo "# CASE 4 — dropping one depends_on entry goes red"
M4="$(mutant_dir m4)"
python3 - "$M4/validation.tf" <<'M4_EOF'
import io, re, sys
p = sys.argv[1]
s = io.open(p, encoding="utf-8").read()
m = re.search(r"depends_on\s*=\s*\[(.*?)\]", s, re.S)
if not m:
    sys.stderr.write("MUTANT: the aggregator has no depends_on\n"); sys.exit(3)
entries = [e for e in m.group(1).split("\n") if "terraform_data." in e]
if not entries:
    sys.stderr.write("MUTANT: depends_on names no object\n"); sys.exit(3)
io.open(p, "w", encoding="utf-8").write(s.replace(entries[0] + "\n", "", 1))
M4_EOF
run_check "$M4" > "$WORK/m4.out"
fails_exactly "$WORK/m4.out" \
  "a rule missing from depends_on reddens aggregator-waits-for-every-rule and nothing else" \
  aggregator-waits-for-every-rule

# -----------------------------------------------------------------------------
# CASE 5 — a run re-pointed back at the aggregator is caught.
# -----------------------------------------------------------------------------
echo "# CASE 5 — expect_failures naming the aggregator again goes red"
M5="$(mutant_dir m5)"
python3 - "$M5" <<'M5_EOF'
import glob, io, os, re, sys
root = sys.argv[1]
for p in sorted(glob.glob(os.path.join(root, "tests", "*.tftest.hcl"))):
    s = io.open(p, encoding="utf-8").read()
    m = re.search(r"(expect_failures\s*=\s*\[)(\s*terraform_data\.[A-Za-z0-9_]+)", s)
    if not m:
        continue
    io.open(p, "w", encoding="utf-8").write(
        s[:m.start(2)] + "\n    terraform_data.validation," + s[m.start(2):])
    sys.exit(0)
sys.stderr.write("MUTANT: no expect_failures names a rule object\n")
sys.exit(3)
M5_EOF
run_check "$M5" > "$WORK/m5.out"
fails_exactly "$WORK/m5.out" \
  "a run naming the aggregator reddens tests-name-a-rule-not-the-aggregator and nothing else" \
  tests-name-a-rule-not-the-aggregator

# -----------------------------------------------------------------------------
# CASE 6 — losing the ordering contract in main.tf is caught.
# -----------------------------------------------------------------------------
echo "# CASE 6 — a module that stops waiting for validation goes red"
M6="$(mutant_dir m6)"
python3 - "$M6/main.tf" <<'M6_EOF'
import io, sys
p = sys.argv[1]
s = io.open(p, encoding="utf-8").read()
old = "  depends_on = [terraform_data.validation, terraform_data.naming]\n"
if old not in s:
    sys.stderr.write("MUTANT: main.tf does not carry the expected depends_on line\n")
    sys.exit(3)
io.open(p, "w", encoding="utf-8").write(
    s.replace(old, "  depends_on = [terraform_data.naming]\n", 1))
M6_EOF
run_check "$M6" > "$WORK/m6.out"
fails_exactly "$WORK/m6.out" \
  "a module dropping the aggregator reddens modules-still-wait-for-validation and nothing else" \
  modules-still-wait-for-validation

# -----------------------------------------------------------------------------
# CASE 7 — a module whose only mention of the aggregator is a COMMENT.
#
# The G-03 regression does not announce itself by deleting the string: a
# `depends_on` edited down to `[terraform_data.naming]` under a comment that
# still says "ordering: see terraform_data.validation" is the realistic shape,
# and a substring test over the block reads it as compliant. This case exists
# because the first version of invariant 5 did exactly that and was shown to
# pass against a module that no longer waited for anything.
# -----------------------------------------------------------------------------
echo "# CASE 7 — a module that keeps the NAME in a comment but drops the edge goes red"
M7="$(mutant_dir m7)"
python3 - "$M7/main.tf" <<'M7_EOF'
import io, sys
p = sys.argv[1]
s = io.open(p, encoding="utf-8").read()
old = "  depends_on = [terraform_data.validation, terraform_data.naming]\n"
if old not in s:
    sys.stderr.write("MUTANT: main.tf does not carry the expected depends_on line\n")
    sys.exit(3)
io.open(p, "w", encoding="utf-8").write(s.replace(
    old,
    "  # ordering: see terraform_data.validation\n"
    "  depends_on = [terraform_data.naming]\n", 1))
M7_EOF
run_check "$M7" > "$WORK/m7.out"
fails_exactly "$WORK/m7.out" \
  "a module naming the aggregator only in a comment reddens modules-still-wait-for-validation and nothing else" \
  modules-still-wait-for-validation

echo
echo "test_r41_split: $pass passed, $fail failed"
[ "$fail" -eq 0 ] || exit 1
