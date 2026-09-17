#!/usr/bin/env bash
# =============================================================================
# tests/test_n03_schema.sh — the R-3 schema-verification pass (N-03).
#
# N-03's Acceptance is "every §8 attribute verified vs pinned providers", and
# the PRD is explicit about why it is a row at all: "Every §8 resource mapping
# is **intended**, not verbatim — pin the provider versions and verify each
# against them (§17, R-3)." R-3 names the failure: "exact azurerm/azuread/azapi
# resource + attribute names shift across versions".
#
# THE ROW WAS `Partial` BECAUSE THE PASS HAD ONLY EVER BEEN AD-HOC. Pinning was
# done long ago (`versions.tf` + the committed lock); the verification was done
# per item, by hand, as each level was built — never as the sweep this row
# asks for, and therefore never repeatable and never able to notice drift on
# the next provider bump.
#
# WHAT THIS SUITE DOES vs WHAT `terraform validate` ALREADY DOES. `validate`
# resolves the config against the provider schemas, so an attribute the CODE
# uses that does not exist already fails `task validate`. This suite exists for
# the two things validate does not answer:
#   * does the code use anything the pinned provider marks DEPRECATED — which
#     validate accepts (at most a warning) and which is precisely R-3's drift
#     risk one version early;
#   * is every attribute **PRD §8 names** actually present in the pinned
#     provider — and where it is not, is that discrepancy RECORDED with the
#     successor the code uses instead. Nothing in the gate reads the PRD, so
#     without this the spec and the pinned provider can disagree silently.
#
# The heavy lifting is in `tests/schema_verify.py`, which follows the
# `mutation_sweep.py` precedent: a sweep with a hand-maintained residue table
# whose entries must each still be justified by the schema.
#
# CASES: 1-4 — see the banners below.
# =============================================================================
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$SELF_DIR" || exit 2

pass=0
fail=0
check() {
  local desc="$1" result="$2"
  if [ "$result" -eq 0 ]; then echo "PASS: $desc"; pass=$((pass + 1))
  else echo "FAIL: $desc"; fail=$((fail + 1)); fi
}
die() { echo "FATAL: $*" >&2; exit 99; }
has() { [[ $1 == *"$2"* ]]; }

SWEEP="tests/schema_verify.py"

# =============================================================================
# CASE 1 — the sweep exists and is not vacuous.
# =============================================================================
[ -r "$SWEEP" ] \
  && check "the schema-verification sweep exists" 0 \
  || check "the schema-verification sweep exists" 1

# =============================================================================
# CASE 2 — it runs, and it verifies a NON-ZERO amount.
# =============================================================================
# A sweep that inspected nothing would pass loudest while checking nothing —
# this repo's signature defect. Every count it prints is derived, and this
# case refuses a run whose counts are zero.
if ! command -v terraform >/dev/null 2>&1 && ! command -v tofu >/dev/null 2>&1; then
  # REPORTED AS A SKIP, and the count says how much was skipped. The first
  # version exited 0 here having made a single assertion, which reads
  # identically to a full pass in `scripts/test.sh`'s summary — the "a skip is
  # not a pass" problem this repo's other suites already refuse.
  echo "SKIP: no terraform/tofu on PATH, so the schema pass cannot run;" \
       "$((pass + fail)) of this suite's assertions were evaluated, the rest skipped."
  echo
  echo "test_n03_schema: $pass passed, $fail failed, schema pass SKIPPED"
  [ "$fail" -eq 0 ] || exit 1
  exit 0
fi
# STDOUT AND STDERR ARE KEPT APART. Folding them let `_num` scrape digits out
# of FAILURE text, so a broken run could still yield plausible counts — the
# counts are a claim about a successful sweep, not about whatever it printed
# while failing. stderr is captured separately and shown on failure.
_sweep_err="$(mktemp)" || die "mktemp failed"
SWEEP_OUT="$(python3 "$SWEEP" 2>"$_sweep_err")"
SWEEP_RC=$?
SWEEP_ERR="$(cat "$_sweep_err")"; rm -f "$_sweep_err"
[ "$SWEEP_RC" -eq 0 ] \
  && check "and it passes against the pinned providers" 0 \
  || { printf '%s\n' "$SWEEP_ERR" | tail -20 | sed 's/^/   /'; \
       check "and it passes against the pinned providers" 1; }

_num() { printf '%s\n' "$SWEEP_OUT" | grep -oE "$1: [0-9]+" | grep -oE '[0-9]+' | head -1; }
_blocks="$(_num 'blocks inspected')"
_s8="$(_num 's8 tokens classified')"
_attrs="$(_num 'code attribute paths resolved')"
for _pair in "blocks:$_blocks" "s8-tokens:$_s8" "attribute-paths:$_attrs"; do
  _n="${_pair#*:}"
  { [ -n "$_n" ] && [ "$_n" -gt 0 ]; } \
    || { echo "   ${_pair%%:*} count is '${_n:-<absent>}' — a vacuous sweep"; \
         check "and reports a non-zero ${_pair%%:*} count" 1; continue; }
  check "and reports a non-zero ${_pair%%:*} count" 0
done

# NAME **AND VERSION**, read out of the lock. This banner used to claim "the
# provider versions it verified against MUST BE the pinned ones" while the
# assertion below compared provider NAMES only — the version equality is
# enforced inside the sweep, against the temp dir's own generated lock, and
# review falsified the banner by making the sweep print 9.9.9 and watching
# this suite stay green. Now the suite checks the printed pair too, so the
# claim and the assertion say the same thing.
while IFS= read -r _pair; do
  [ -n "$_pair" ] || continue
  has "$SWEEP_OUT" "provider $_pair" || _badver="${_badver:-} $_pair"
done <<< "$(python3 - <<'PYLOCK'
import re, io
text = io.open(".terraform.lock.hcl", encoding="utf-8").read()
for m in re.finditer(r'provider\s+"registry\.terraform\.io/([^"]+)"\s*\{(.*?)\n\}', text, re.S):
    v = re.search(r'version\s*=\s*"([^"]+)"', m.group(2))
    if v:
        print("%s %s" % (m.group(1).split("/")[-1], v.group(1)))
PYLOCK
)"
[ -z "${_badver:-}" ] \
  && check "and reports every provider at the version the lock pins" 0 \
  || { echo "   name/version pairs the sweep never prints:${_badver}"; \
       check "and reports every provider at the version the lock pins" 1; }

# =============================================================================
# CASE 3 — the DEVIATION RECORD is real, and stays honest.
# =============================================================================
# R-3's whole point: where §8's name is not in the pinned provider, the sweep
# must not simply pass — the discrepancy has to be recorded with the successor
# the code actually uses. The sweep fails on an UNRECORDED discrepancy and on
# a STALE record (an entry whose §8 name is in fact present, or whose successor
# is absent or unused), so this case asserts the record is non-empty and that
# the sweep says it reconciled it.
_dev="$(_num 'recorded s8 deviations')"
{ [ -n "$_dev" ] && [ "$_dev" -gt 0 ]; } \
  && check "the sweep carries a non-empty §8 deviation record" 0 \
  || { echo "   deviation count is '${_dev:-<absent>}'"; \
       check "the sweep carries a non-empty §8 deviation record" 1; }
has "$SWEEP_OUT" "deprecated attributes in use: 0" \
  && check "and no code attribute is deprecated in the pinned providers" 0 \
  || check "and no code attribute is deprecated in the pinned providers" 1

# THE PRECEDING CLAIM IS TRUE-BY-ABSENCE, so the detector that produced it has
# to be shown alive. The sweep probes BOTH halves — attributes and nested
# blocks — against attributes the live schema really marks deprecated; a
# mutation disabling detection for attributes alone survived until the block
# half was probed too. Asserted here so the self-test cannot be quietly
# dropped, which would return the claim to being unfalsifiable.
_st="$(printf '%s
' "$SWEEP_OUT" | grep -c 'deprecation detector self-test (')"
[ "${_st:-0}" -ge 2 ] \
  && check "and its deprecation detector self-tests both halves" 0 \
  || { echo "   self-test lines found: ${_st:-0} (want >= 2: attribute and block)"; \
       check "and its deprecation detector self-tests both halves" 1; }

# =============================================================================
# CASE 4 — THE SWEEP'S DETECTORS ARE LOAD-BEARING.
# =============================================================================
# Every assertion above is of the form "the sweep passed" or "a count is
# non-zero", so review disabled each of the sweep's detectors in turn and this
# suite still reported 9 passed, 0 failed. A gate whose detectors can be
# deleted without a committed test noticing is the shape this repo keeps
# finding — and the falsification evidence lived only in a session-scoped
# scratchpad file, which is not evidence anyone else can re-run.
#
# EACH AXIS PLANTS THE CONDITION, rather than deleting the detector. My first
# version deleted detectors and asserted the sweep then failed, which is
# backwards: with nothing to detect, removing a detector changes nothing and
# the axis fails for its own reason (measured — two of five did exactly that).
# What proves a detector alive is a planted positive it must catch.
#
# The plants are confined to `tests/schema_verify.py` — the deviation record
# and the parser — so this case never edits `.tf` files, which other suites
# read concurrently. `tests/schema_verify_battery.py` carries the wider axis
# set (PRD and config mutations) on the `mutation_sweep.py` precedent.
# THE REAL SWEEP IS NEVER MUTATED. The first version patched
# `tests/schema_verify.py` IN THE WORKING TREE and restored it after each
# plant, with the backup in a temp dir removed by an EXIT trap that did not
# restore first. An interrupt anywhere in that ~2-minute window left the
# working-tree sweep corrupted AND the backup gone — and the file is untracked,
# so git held no copy either. Not theoretical twice over: this session was
# interrupted mid-run by a network outage, and the residue silently
# contaminated one of the reviewer's own measurements, which read the corrupted
# file as its baseline and reported "parsed 0 resource/data blocks".
#
# Plants now go to a COPY inside `tests/`. The sweep resolves its project as
# `dirname(dirname(abspath(__file__)))`, so a copy in `tests/` sees exactly the
# same tree, the same PRD and the same lock — and the real file is untouched
# whatever happens.
_n03_work="$(mktemp -d)" || die "mktemp -d failed"
_n03_plant="tests/.n03_plant.py"
trap 'rm -rf "$_n03_work"; rm -f "$_n03_plant"' EXIT INT TERM HUP

_plant() {   # _plant <label> <anchor> <replacement>
  local label="$1" old="$2" new="$3"
  cp "$SWEEP" "$_n03_plant"
  if ! python3 "$_n03_work/patch.py" "$_n03_plant" "$old" "$new"; then
    rm -f "$_n03_plant"
    echo "   could not apply the '$label' plant — its anchor moved"
    check "the sweep catches $label" 1
    return
  fi
  local out rc
  out="$(python3 "$_n03_plant" 2>&1)"
  rc=$?
  rm -f "$_n03_plant"
  # THE MESSAGE, NOT JUST THE STATUS. `rc != 0` alone cannot tell a plant that
  # fired its intended detector from one that failed for an unrelated reason —
  # and a plant whose anchor rots would look identical. Each axis names the
  # detector it expects to hear from.
  if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -qF -- "$4"; then
    check "the sweep catches $label" 0
  else
    echo "   rc=$rc; expected message fragment: $4"
    printf '%s\n' "$out" | grep -E "FAILED" | head -2 | sed 's/^/     got: /'
    check "the sweep catches $label" 1
  fi
}

cat > "$_n03_work/patch.py" <<'PATCH'
import io, sys
p, old, new = sys.argv[1], sys.argv[2], sys.argv[3]
s = io.open(p, encoding="utf-8").read()
if s.count(old) != 1:
    sys.exit(3)
io.open(p, "w", encoding="utf-8").write(s.replace(old, new))
PATCH

# 1. A DEVIATION DELETED: §8 still names the attribute, the pinned provider
#    still lacks it, and nothing records it — the sweep must refuse.
_plant "a §8 attribute whose deviation was deleted" \
  '    "vnet_integration_enabled": (' \
  '    "_deleted_vnet_integration_enabled": (' \
  'NOT recorded in S8_DEVIATIONS'

# 2. A PHANTOM ENTRY: a deviation for an attribute that IS present.
_plant "a deviation recorded for a present attribute" \
  '    "node_os_channel_upgrade": (' \
  '    "sku_tier": ("sku_tier", "phantom"), "node_os_channel_upgrade": (' \
  'is RECORDED as a deviation but IS present'
# SINGLE-LINE REPLACEMENT, because a `\n` in an argv string is two literal
# characters: inserted into the sweep's source it produced a SyntaxError, so
# python exited 1 and the rc-only version of this axis passed for entirely the
# wrong reason. The message assertion is what exposed it — which is the whole
# argument for asserting the message rather than the status.

# 3. A SUCCESSOR THAT NOBODY USES: the record must describe the tree.
_plant "a deviation whose successor the code never uses" \
  "\"virtual_network_integration_enabled\"," \
  "\"aci_connector_linux\"," \
  'the successor is not used anywhere in the code'

# 4. A PARSER THAT SKIPS BLOCKS: the block-coverage assert must fire.
#    NOT by dropping `data` from the pattern — this tree declares zero data
#    blocks (measured), so that is an equivalent mutant and the axis would
#    fail for its own reason. Narrowing the TYPE pattern skips every block.
_plant "a parser that skips resource blocks" \
  '"([a-z0-9_]+)"' \
  '"(zzz[a-z0-9_]*)"' \
  'parser is skipping blocks'

# 5. A PARSER THAT DROPS A BLOCK-LEVEL ATTRIBUTE: the attribute-coverage
#    assert must fire, which a header-only count could never do. Anchored on
#    ONE line, because an anchor written with a `\n` escape is passed to
#    python as two literal characters by argv and never matches — measured.
_plant "a parser that drops block-level assignments" \
  "stack[-1].setdefault(ma.group(1), collections.OrderedDict())" \
  "stack[-1].setdefault(ma.group(1), collections.OrderedDict()) if ma.group(1) != 'sku_tier' else None" \
  'did not record attributes the files assign'

echo
echo "test_n03_schema: $pass passed, $fail failed"
[ "$fail" -eq 0 ] || exit 1
