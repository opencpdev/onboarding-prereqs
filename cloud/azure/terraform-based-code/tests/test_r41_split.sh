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
# WHY THERE IS A MUTANT PER INVARIANT. Assertions that all pass against a
# correct tree prove nothing about what they would do against a broken one —
# the fail-open this repo keeps closing. CASES 2-14 each break ONE thing in a
# COPY and require the named invariants, and only those, to go red. (This read
# "CASES 2-6" until R-62; the suite had grown to 7 cases under R-41 round 1 and
# the range was never re-derived. `check_refs.py` validates that a cited CASE
# EXISTS, never that a range is complete, so nothing was going to catch it.)
#
# CASES 11-13 EXIST BECAUSE ROUND 1 OF R-62's REVIEW BROKE THIS SUITE. Every
# invariant here reads the tree and asks whether it is SELF-CONSISTENT, so a
# mutation that edits the tree consistently passes them all: the reviewer folded
# both DL-1 conditions into one `&&`, deleted the second object, dropped its
# depends_on entry and re-pointed its run, and the checker reported all five OK
# — the R-62 defect restored, in silence. The answer is the CENSUS, an oracle
# that lives in this suite rather than in the tree.
#
# SCOPE: THE WHOLE ROOT MODULE (R-62 widened it). R-41 scoped every invariant
# to `validation.tf`, and the cost of that was measured immediately: a checker
# that only opens one file cannot see the same defect in another, and
# `terraform_data.naming` carried two DL-1 preconditions on one object -- with
# `tests/naming.tftest.hcl` naming the aggregator -- for the whole of R-41.
# Widening the scope reddened three of the five invariants against the shipped
# tree before a line of naming.tf was touched; that measurement is the red half
# of this item's TDD. CASES 8-10 break the widened half in `naming.tf` and
# `main.tf` so the new reach is falsifiable and not merely asserted.
#
# CASES: 1-14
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

RESOURCE = r'^resource "([^"]+)" "([^"]+)" \{'
# TABS, not just spaces: `^ *` made a tab-indented second precondition invisible
# to BOTH the per-object count and the file total, so the reconciliation stayed
# consistent and every invariant read OK. `terraform fmt -check` catches that
# downstream (measured rc=3), but a checker that fails open is still a checker
# that fails open. CASE 12 plants it.
PRE = r"^[ \t]*precondition \{"
POST = r"^[ \t]*postcondition \{"


def uncommented(text):
    """Full-line comments dropped. Several runs and module blocks QUOTE an
    address in their own prose, and a scanner that reads those reports a
    violation in a file that has none -- measured twice on this very gate,
    once per direction (R-41 CASE 7)."""
    return "\n".join(l for l in text.split("\n") if not re.match(r"^\s*#", l))


def blocks_of(text, pattern):
    """Every top-level block whose header matches `pattern`, cut by brace depth."""
    out, lines = [], text.split("\n")
    for i, l in enumerate(lines):
        m = re.match(pattern, l)
        if not m:
            continue
        depth, j = 0, i
        while j < len(lines):
            depth += lines[j].count("{") - lines[j].count("}")
            if depth == 0 and j > i:
                break
            j += 1
        out.append((m.groups(), "\n".join(lines[i:j + 1])))
    return out


# THE RULE CENSUS -- an EXTERNAL oracle, and that is the point. Every invariant
# above reads the tree and asks whether it is self-consistent; a mutation that
# edits the tree consistently therefore passes them all. Round 1 of this item's
# review measured exactly that: folding both DL-1 conditions into one `&&`,
# deleting the second object and re-pointing its run left ALL FIVE reading OK --
# the R-62 defect restored, with the gate that exists to catch it silent. The
# census lives in the SUITE, which the mutant copies cannot edit, so a rule that
# disappears into another object has nowhere to hide. Each value is the leading
# literal of that object's error_message, which is the rule's identity.
#
# DERIVED, NOT TYPED: generated from the tree by the same parse the checker
# uses, which refuses if any object carries more than one error_message or if
# two anchors collide. Adding or removing a checkable object is meant to be a
# deliberate, reviewed act -- editing this table IS that act.
CENSUS = {
    "n_resource_names":                        'The following resource name(s) must carry the',
    "n_subnet_names":                          'The following network.subnets[] name(s) must c',
    "v_config_required":                       'config.{prefix,location,subscriptionId,resourc',
    "v_network_shape":                         'creating network requires network.vnet.name, a',
    "v_identity_shape":                        'creating identity requires controlPlaneUami, k',
    "v_identity_network_contributor_grant":    'identity.roleAssignments must include an entry',
    "v_egress_shape":                          'creating egress requires firewallName, firewal',
    "v_aks_shape":                             'creating aks requires name, dnsPrefix, kuberne',
    "v_bastion_shape":                         'creating bastion requires name, publicIp, and',
    "v_bastion_sku":                           'bastion.sku must be \\"Standard\\" or \\"Premium\\',
    "v_conditional_access_state":              'access.conditionalAccess.state must be \\"enabl',
    "v_conditional_access_fields":             'access.conditionalAccess.enabled requires poli',
    "v_items_unique":                          'two or more items in the same list are identic',
    "v_item_lifecycle_keys":                   'item-scope `lifecycle` admits `create: true` (',
    "v_item_lifecycle_deployed":               '`lifecycle.deployed` is a LEVEL-scope fact and',
    "v_item_identity_fields":                  'every item in a lifecycle-aware list is identi',
    "v_item_create_within_level":              "an item's `lifecycle.create: true` cannot buil",
    "v_access_shape":                          'creating access requires a non-empty aksRbacRo',
    "v_dns_resolver_shape":                    'creating dnsResolver requires name, inboundEnd',
    "v_cidr_parse":                            'One or more CIDRs failed to parse as valid IPv',
    "v_subnets_within_vnet":                   'Every network.subnets[].addressPrefix must fit',
    "v_subnets_no_overlap":                    'network.subnets[] must not overlap each other.',
    "v_podcidr_servicecidr_no_overlap":        'aks.podCidr and aks.serviceCidr must not overl',
    "v_podcidr_vnet_no_overlap":               'aks.podCidr must not overlap any network.vnet.',
    "v_servicecidr_vnet_no_overlap":           'aks.serviceCidr must not overlap any network.v',
    "v_dns_service_ip_in_servicecidr":         'aks.dnsServiceIp must lie inside aks.serviceCi',
    "v_egress_firewall_subnet":                'creating egress requires a subnet named exactl',
    "v_bastion_subnet":                        'creating bastion requires a subnet named exact',
    "v_aks_node_subnet_exists":                'aks.nodeSubnet must reference an existing entr',
    "v_aks_apiserver_subnet_exists":           'aks.apiServerSubnet, when not \\"\\", must refer',
    "v_aks_uami_requires_identity":            'aks.useUserAssignedIdentity requires identity',
    "v_dns_resolver_requires_network":         'creating dnsResolver requires network to be cr',
    "v_dns_inbound_subnet_delegated":          'dnsResolver.inboundSubnet must name a subnet d',
    "v_dns_inbound_subnet_not_reserved":       'dnsResolver.inboundSubnet must not name the re',
    "v_outbound_udr_requires_firewall":        'aks.outboundType: userDefinedRouting requires',
    "v_outbound_lb_contradicts_firewall":      'aks.outboundType: loadBalancer contradicts an',
    "v_outbound_type_value":                   'aks.outboundType must be \\"loadBalancer\\" or \\',
    "v_ssh_public_key_path":                   'config.sshPublicKeyPath (\\"',
    "v_backend_type":                          'backend.type must be \\"azurerm\\" or \\"local\\"',
    "v_lifecycle_conflict":                    'lifecycle conflict (DL-16):',
    "v_lifecycle_absent_requirement":          'lifecycle: a level being created depends on on',
    "v_lifecycle_unknown_levels":              'internal: _lifecycle_requires names level(s) t',
    "v_lifecycle_orphaned_dependent":          'lifecycle decommission would orphan a dependen',
}


def npre(body):
    return len(re.findall(PRE, body, re.M))


def deps(body):
    m = re.search(r"depends_on\s*=\s*\[(.*?)\]", uncommented(body), re.S)
    return set(re.findall(r"terraform_data\.[A-Za-z0-9_]+", m.group(1))) if m else set()


# ---- the ROOT MODULE, every file of it (R-62 widened this from validation.tf)
# Scoping these invariants to one file is exactly what let terraform_data.naming
# carry two DL-1 rules on one object through the whole of R-41: the same defect,
# one file away, invisible to a checker that only opened validation.tf.
objects, declared_pre = {}, 0
for p in sorted(glob.glob(os.path.join(root, "*.tf"))):
    txt = open(p, encoding="utf-8").read()
    declared_pre += len(re.findall(PRE, txt, re.M))
    for (typ, name), body in blocks_of(txt, RESOURCE):
        objects["%s.%s" % (typ, name)] = dict(file=os.path.basename(p), body=body)

rules = {a for a, o in objects.items() if npre(o["body"])}
# An AGGREGATOR is DERIVED -- an object that WAITS ON rule objects -- never a
# name typed into this file. Defining it as "carries no precondition" would let
# CASE 2's mutant escape by demotion: smuggle a rule onto the aggregator and it
# stops being one, so the invariant that guards it would pass vacuously.
aggs = {a for a, o in objects.items() if deps(o["body"]) & rules}

main = open(os.path.join(root, "main.tf"), encoding="utf-8").read()
mod_edges = {g[0]: deps(body) for g, body in blocks_of(main, r'^module "([^"]+)" \{')}
main_aggs = set().union(*mod_edges.values()) if mod_edges else set()

# 1. every address main.tf's modules wait on asserts NOTHING of its own. That
#    is the contract: a test may never name one, because it cannot fail.
bad = []
for a in sorted(main_aggs):
    if a not in objects:
        bad.append("%s: main.tf depends on it, no root .tf declares it" % a)
    elif npre(objects[a]["body"]):
        bad.append("%s carries %d precondition(s)" % (a, npre(objects[a]["body"])))
if not main_aggs:
    report("aggregators-assert-nothing", "no module block depends on any terraform_data object")
elif bad:
    report("aggregators-assert-nothing", "; ".join(bad))
else:
    report("aggregators-assert-nothing")

# 2. one rule per object, ACROSS THE ROOT MODULE, and no rule unaccounted for.
many = sorted("%s holds %d" % (a, npre(o["body"])) for a, o in objects.items()
              if npre(o["body"]) > 1)
attributed = sum(npre(o["body"]) for o in objects.values())
# A `precondition` demoted to a `postcondition` stops being a rule, orphans
# nothing and balances the reconciliation -- so every invariant read OK while
# the PLAN-time gate was silently gone. The root module carries none today, so
# the ban costs nothing and CASE 13 shows it bites.
posts = sorted("%s carries %d" % (a, len(re.findall(POST, o["body"], re.M)))
               for a, o in objects.items() if re.findall(POST, o["body"], re.M))
if posts:
    report("one-rule-per-object",
           "a precondition belongs at PLAN time; these objects carry postconditions: %s"
           % ", ".join(posts))
elif many:
    report("one-rule-per-object", "these objects hold more than one precondition: %s"
           % ", ".join(many))
elif attributed != declared_pre:
    report("one-rule-per-object",
           "root .tf files hold %d preconditions but %d sit inside a scanned resource block"
           % (declared_pre, attributed))
else:
    report("one-rule-per-object")

# 3. each aggregator waits for every sibling object in its OWN file, and no
#    rule anywhere is left unreachable -- a rule nobody waits on is never
#    evaluated, and the gate it provides is gone silently.
problems = []
for a in sorted(aggs):
    f = objects[a]["file"]
    want = {x for x, o in objects.items() if o["file"] == f and x not in aggs}
    got = deps(objects[a]["body"])
    if want - got or got - want:
        problems.append("%s: not named %s; named but not declared beside it: %s"
                        % (a, sorted(want - got) or "-", sorted(got - want) or "-"))
reachable = set(main_aggs)
for a in aggs:
    reachable |= deps(objects[a]["body"])
orphans = sorted(r for r in rules if r not in reachable)
if problems or orphans:
    report("aggregator-waits-for-every-rule",
           "; ".join(problems) + ("; unreachable rules: %s" % ", ".join(orphans) if orphans else ""))
else:
    report("aggregator-waits-for-every-rule")

# 4. every test names a rule object, never an aggregator (which cannot fail).
offenders, unknown = [], []
never_fails = aggs | main_aggs
for p in sorted(glob.glob(os.path.join(root, "tests", "*.tftest.hcl"))):
    txt = uncommented(open(p, encoding="utf-8").read())
    for m in re.finditer(r"expect_failures\s*=\s*\[(.*?)\]", txt, re.S):
        for obj in re.findall(r"terraform_data\.[A-Za-z0-9_]+", m.group(1)):
            if obj in never_fails:
                offenders.append("%s -> %s" % (os.path.basename(p), obj))
            elif obj not in objects:
                unknown.append("%s -> %s" % (os.path.basename(p), obj))
if offenders:
    report("tests-name-a-rule-not-the-aggregator",
           "expect_failures names an aggregator address, which must carry no condition of its own: %s"
           % ", ".join(sorted(set(offenders))))
elif unknown:
    report("tests-name-a-rule-not-the-aggregator",
           "expect_failures names objects the root module does not declare: %s"
           % ", ".join(sorted(set(unknown))))
else:
    report("tests-name-a-rule-not-the-aggregator")

# 5. the G-03 ordering contract: every module waits for every aggregator.
lost = []
for name in sorted(mod_edges):
    short = sorted(a for a in aggs if a not in mod_edges[name])
    if short:
        lost.append("%s (missing %s)" % (name, ", ".join(short)))
if not aggs:
    report("modules-still-wait-for-aggregators", "the root module declares no aggregator")
elif lost:
    report("modules-still-wait-for-aggregators",
           "these module blocks no longer wait for every aggregator: %s" % "; ".join(lost))
else:
    report("modules-still-wait-for-aggregators")

# 6. the census: the root module declares EXACTLY the rule objects this suite
#    knows about, each still carrying the message that identifies it.
short = {a.split(".")[-1]: a for a in rules}
gone = sorted(n for n in CENSUS if n not in short)
new = sorted(n for n in short if n not in CENSUS)
# COMMENTS STRIPPED, AND THE ANCHOR MUST PREFIX THE MESSAGE -- not merely
# appear somewhere in the block. Round 2 measured the difference: gutting a
# rule's condition to a tautology and replacing its error_message, while
# leaving the old wording behind as a `#` comment, satisfied a substring test
# over the raw block and all six invariants read OK. That is the same
# comment-read-as-code class R-41 round 1 already paid for in invariant 5,
# reintroduced by me in the very oracle built to close a fail-open. CASE 14
# plants it.
drift = []
for n, a in sorted(CENSUS.items()):
    if n not in short:
        continue
    msgs = re.findall(r'error_message\s*=\s*"((?:[^"\\]|\\.)*)"',
                      uncommented(objects[short[n]]["body"]), re.S)
    if len(msgs) != 1:
        drift.append("%s (carries %d error_message literals, expected 1)" % (n, len(msgs)))
    elif not msgs[0].startswith(a):
        drift.append(n)
if gone or new or drift:
    report("rule-census-matches-the-tree",
           "declared in the census but not a rule object in the tree: %s; "
           "a rule object the census does not name: %s; "
           "no longer carries its own error_message: %s"
           % (gone or "-", new or "-", drift or "-"))
else:
    report("rule-census-matches-the-tree")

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
INVARIANTS=(aggregators-assert-nothing one-rule-per-object aggregator-waits-for-every-rule
            tests-name-a-rule-not-the-aggregator modules-still-wait-for-aggregators
            rule-census-matches-the-tree)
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
# ONE invariant now, where R-41's version named two. That was never a real
# overlap: R-41's invariant 2 reconciled a per-FILE precondition total against
# the per-rule objects, so a rule on the aggregator showed up twice. The
# widened invariant 2 counts preconditions PER OBJECT across the whole root
# module, and one rule on the aggregator is not two rules on an object -- so
# the double report is gone and the isolation is honest. The demotion escape
# is closed separately: `aggs` is "waits on rules", not "carries none", so a
# smuggled rule cannot stop the aggregator being judged as one.
# The census adds a SECOND code here, and it is a real consequence rather than
# noise: the aggregator now carries a rule, so it IS a rule object, and the
# census does not name it. Both are asserted so the overlap stays on the record.
fails_exactly "$WORK/m2.out" \
  "a precondition smuggled onto the aggregator reddens aggregators-assert-nothing and rule-census-matches-the-tree" \
  aggregators-assert-nothing rule-census-matches-the-tree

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
# Two codes since the census exists: moving a precondition OUT of its object
# leaves an object the census still names as a rule. Same shape as CASE 8.
fails_exactly "$WORK/m3.out" \
  "two rules in one object redden one-rule-per-object and rule-census-matches-the-tree" \
  one-rule-per-object rule-census-matches-the-tree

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
  "a module dropping the aggregator reddens modules-still-wait-for-aggregators and nothing else" \
  modules-still-wait-for-aggregators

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
  "a module naming the aggregator only in a comment reddens modules-still-wait-for-aggregators and nothing else" \
  modules-still-wait-for-aggregators

# -----------------------------------------------------------------------------
# CASE 8 — the widened reach, part 1: two rules merged in naming.tf.
#
# R-41's invariant 2 opened validation.tf and nothing else, so this exact tree
# -- two DL-1 rules on one `terraform_data.naming` -- passed it. The mutation
# recreates that state in the file R-41 could not see, and the invariant must
# now reach it. Without this case the widening is an assertion about a file,
# not a measured property.
# -----------------------------------------------------------------------------
echo "# CASE 8 — two rules merged back onto one object in naming.tf go red"
M8="$(mutant_dir m8)"
python3 - "$M8/naming.tf" <<'M8_EOF'
import io, re, sys
p = sys.argv[1]
lines = io.open(p, encoding="utf-8").read().split("\n")
starts = [i for i, l in enumerate(lines) if re.match(r'^ *precondition \{', l)]
if len(starts) < 2:
    sys.stderr.write("MUTANT: naming.tf holds fewer than two preconditions to merge\n")
    sys.exit(3)
def end_of(i):
    d, j = 0, i
    while j < len(lines):
        d += lines[j].count("{") - lines[j].count("}")
        if d == 0 and j > i:
            return j
        j += 1
    raise SystemExit("MUTANT: unbalanced block")
last_s, last_e = starts[-1], end_of(starts[-1])
moved = lines[last_s:last_e + 1]
del lines[last_s:last_e + 1]
first_s = [i for i, l in enumerate(lines) if re.match(r'^ *precondition \{', l)][0]
lines[first_s:first_s] = moved
io.open(p, "w", encoding="utf-8").write("\n".join(lines))
M8_EOF
run_check "$M8" > "$WORK/m8.out"
# TWO codes since R-62 round 1, and the second is not noise: moving the only
# precondition out of `n_subnet_names` leaves an object the census still names
# as a rule. Asserting both is what keeps the overlap visible instead of
# loosening the match until it disappears.
fails_exactly "$WORK/m8.out" \
  "two naming.tf rules in one object redden one-rule-per-object and rule-census-matches-the-tree" \
  one-rule-per-object rule-census-matches-the-tree

# -----------------------------------------------------------------------------
# CASE 9 — the widened reach, part 2: a run naming the naming aggregator.
#
# This is the state the suite SHIPPED in until this item:
# `tests/naming.tftest.hcl`'s unprefixed_aks_name_fails named
# `terraform_data.naming`, and R-41's invariant 4 only ever looked for
# `terraform_data.validation`.
# -----------------------------------------------------------------------------
echo "# CASE 9 — a run naming the naming aggregator goes red"
M9="$(mutant_dir m9)"
python3 - "$M9" <<'M9_EOF'
import glob, io, os, re, sys
root = sys.argv[1]
for p in sorted(glob.glob(os.path.join(root, "tests", "*.tftest.hcl"))):
    s = io.open(p, encoding="utf-8").read()
    m = re.search(r"(expect_failures\s*=\s*\[)(\s*terraform_data\.[A-Za-z0-9_]+)", s)
    if not m:
        continue
    io.open(p, "w", encoding="utf-8").write(
        s[:m.start(2)] + "\n    terraform_data.naming," + s[m.start(2):])
    sys.exit(0)
sys.stderr.write("MUTANT: no expect_failures names a rule object\n")
sys.exit(3)
M9_EOF
run_check "$M9" > "$WORK/m9.out"
fails_exactly "$WORK/m9.out" \
  "a run naming terraform_data.naming reddens tests-name-a-rule-not-the-aggregator and nothing else" \
  tests-name-a-rule-not-the-aggregator

# -----------------------------------------------------------------------------
# CASE 10 — the widened reach, part 3: a module that stops waiting for naming.
#
# Invariant 5 used to name ONE address. A module that still waits for
# terraform_data.validation but no longer for terraform_data.naming satisfied
# it, and DL-1 would then be evaluated in no fixed order relative to the
# resources whose names it governs.
# -----------------------------------------------------------------------------
echo "# CASE 10 — a module that stops waiting for the naming aggregator goes red"
M10="$(mutant_dir m10)"
python3 - "$M10/main.tf" <<'M10_EOF'
import io, sys
p = sys.argv[1]
s = io.open(p, encoding="utf-8").read()
old = "  depends_on = [terraform_data.validation, terraform_data.naming]\n"
if old not in s:
    sys.stderr.write("MUTANT: main.tf does not carry the expected depends_on line\n")
    sys.exit(3)
io.open(p, "w", encoding="utf-8").write(
    s.replace(old, "  depends_on = [terraform_data.validation]\n", 1))
M10_EOF
run_check "$M10" > "$WORK/m10.out"
fails_exactly "$WORK/m10.out" \
  "a module dropping the naming aggregator reddens modules-still-wait-for-aggregators and nothing else" \
  modules-still-wait-for-aggregators


# -----------------------------------------------------------------------------
# CASE 11 — THE FAIL-OPEN ROUND 1 FOUND. Two rules folded into one condition.
#
# `condition = length(A) == 0 && length(B) == 0`, the second object deleted, its
# depends_on entry dropped, its run re-pointed at the survivor. That is the R-62
# defect exactly: one object answering for two independently-reachable causes,
# and a run that can no longer say which rejected the fixture. The five
# tree-reading invariants ALL reported OK against it — measured, not supposed.
# Only the census notices, because the census is not in the tree.
#
# NOT a `&&` ban: a large minority of the preconditions legitimately conjoin
# clauses that are ONE rule (config.* are all required, and so on), so flagging
# `&&` would redden a sizeable share of the tree and teach everyone to ignore
# it. NO FIGURE IS GIVEN, deliberately: the first draft of this comment said
# "15 of the 43", round 2 could not reproduce it (it measured 17 by one parse
# and 1 by a stricter one), and an unreproducible number is worth less than
# none at all. STOPPING RULE 3: a figure that is not asserted by a live check
# must not be written down. The census below gates the 43.
# -----------------------------------------------------------------------------
echo "# CASE 11 — two rules folded into one condition, the second object deleted"
M11="$(mutant_dir m11)"
python3 - "$M11" <<'M11_EOF'
import io, os, re, sys
root = sys.argv[1]
p = os.path.join(root, "naming.tf")
s = io.open(p, encoding="utf-8").read()
old = "      condition     = length(local.naming_unprefixed_names) == 0\n"
if old not in s:
    sys.stderr.write("MUTANT: naming.tf's first DL-1 condition is not where this expects it\n")
    sys.exit(3)
s = s.replace(old, "      condition     = length(local.naming_unprefixed_names) == 0 && "
                   "length(local.naming_unprefixed_subnets) == 0\n", 1)
s2 = re.sub(r'# ---- subnet names -+\nresource "terraform_data" "n_subnet_names" \{.*?\n\}\n\n',
            "", s, count=1, flags=re.S)
if s2 == s:
    sys.stderr.write("MUTANT: could not remove the n_subnet_names object\n")
    sys.exit(3)
s2 = s2.replace("    terraform_data.n_subnet_names,\n", "", 1)
if "n_subnet_names" in s2:
    sys.stderr.write("MUTANT: n_subnet_names survives in naming.tf\n")
    sys.exit(3)
io.open(p, "w", encoding="utf-8").write(s2)
t = os.path.join(root, "tests", "naming.tftest.hcl")
ts = io.open(t, encoding="utf-8").read()
io.open(t, "w", encoding="utf-8").write(
    ts.replace("terraform_data.n_subnet_names", "terraform_data.n_resource_names"))
M11_EOF
run_check "$M11" > "$WORK/m11.out"
fails_exactly "$WORK/m11.out" \
  "a rule folded into a sibling's condition reddens rule-census-matches-the-tree and nothing else" \
  rule-census-matches-the-tree

# -----------------------------------------------------------------------------
# CASE 12 — a TAB-indented second precondition.
#
# The scanner's regex was `^ *precondition \{`. A tab-indented block was
# invisible to the per-object count AND to the file total, so the reconciliation
# stayed consistent and every invariant read OK. `terraform fmt -check` catches
# it downstream, which is why this is defence-in-depth — but a checker that
# fails open on whitespace is one a future refactor will trust wrongly.
# -----------------------------------------------------------------------------
echo "# CASE 12 — a tab-indented second precondition on a rule object goes red"
M12="$(mutant_dir m12)"
python3 - "$M12/naming.tf" <<'M12_EOF'
import io, sys
p = sys.argv[1]
s = io.open(p, encoding="utf-8").read()
anchor = "  lifecycle {\n    precondition {\n"
if anchor not in s:
    sys.stderr.write("MUTANT: no lifecycle/precondition pair to extend\n"); sys.exit(3)
smuggled = ("  lifecycle {\n\tprecondition {\n"
            "\t  condition     = var.input_file == var.input_file\n"
            '\t  error_message = "tab-indented"\n'
            "\t}\n    precondition {\n")
io.open(p, "w", encoding="utf-8").write(s.replace(anchor, smuggled, 1))
M12_EOF
run_check "$M12" > "$WORK/m12.out"
# Two codes once the census reads the error_message rather than the raw block:
# a second precondition brings a second `error_message`, and "exactly one
# message per rule object" is the property the census rests on. The old
# substring test could not see that; this is the overlap becoming visible, not
# a new defect.
fails_exactly "$WORK/m12.out" \
  "a tab-indented second precondition reddens one-rule-per-object and rule-census-matches-the-tree" \
  one-rule-per-object rule-census-matches-the-tree

# -----------------------------------------------------------------------------
# CASE 13 — a precondition demoted to a postcondition.
#
# It stops being a rule, orphans nothing, and the reconciliation still balances,
# so the plan-time gate vanished in silence. TWO invariants fire and the overlap
# is real rather than hidden: the object carries a postcondition, AND the census
# still names a rule the tree no longer declares.
# -----------------------------------------------------------------------------
echo "# CASE 13 — a precondition demoted to a postcondition goes red"
M13="$(mutant_dir m13)"
python3 - "$M13/naming.tf" <<'M13_EOF'
import io, re, sys
p = sys.argv[1]
s = io.open(p, encoding="utf-8").read()
m = re.search(r'resource "terraform_data" "n_subnet_names" \{.*?\n\}\n', s, re.S)
if not m:
    sys.stderr.write("MUTANT: n_subnet_names is not where this expects it\n"); sys.exit(3)
block = m.group(0)
if "precondition {" not in block:
    sys.stderr.write("MUTANT: n_subnet_names carries no precondition\n"); sys.exit(3)
io.open(p, "w", encoding="utf-8").write(
    s[:m.start()] + block.replace("precondition {", "postcondition {", 1) + s[m.end():])
M13_EOF
run_check "$M13" > "$WORK/m13.out"
fails_exactly "$WORK/m13.out" \
  "a precondition demoted to a postcondition reddens one-rule-per-object and rule-census-matches-the-tree" \
  one-rule-per-object rule-census-matches-the-tree


# -----------------------------------------------------------------------------
# CASE 14 — a rule gutted in place, its old wording left behind as a comment.
#
# Round 2 of this item's review planted it and the census said OK. The census
# compared its anchor against the RAW block, so the `#` line still carrying the
# original sentence satisfied a substring test while the rule itself had become
# `var.input_file == var.input_file` under a different error_message. R-41 round
# 1 paid for this exact class in invariant 5; I reintroduced it in the oracle
# built to close F3. The anchor is now required to PREFIX the object's single
# error_message literal, read with comments stripped.
# -----------------------------------------------------------------------------
echo "# CASE 14 — a rule gutted in place with its old wording left in a comment goes red"
M14="$(mutant_dir m14)"
python3 - "$M14/naming.tf" <<'M14_EOF'
import io, sys
p = sys.argv[1]
s = io.open(p, encoding="utf-8").read()
cond = "      condition     = length(local.naming_unprefixed_subnets) == 0\n"
head = '      error_message = "The following network.subnets[] name(s)'
if cond not in s or head not in s:
    sys.stderr.write("MUTANT: n_subnet_names is not shaped as this expects\n"); sys.exit(3)
i = s.index(head)
msg = s[i:s.index("\n", i) + 1]
io.open(p, "w", encoding="utf-8").write(s.replace(
    cond + msg,
    "      # was: The following network.subnets[] name(s) must carry the prefix\n"
    "      condition     = var.input_file == var.input_file\n"
    '      error_message = "totally different rule"\n', 1))
M14_EOF
run_check "$M14" > "$WORK/m14.out"
fails_exactly "$WORK/m14.out" \
  "a rule gutted behind its own comment reddens rule-census-matches-the-tree and nothing else" \
  rule-census-matches-the-tree

echo
echo "test_r41_split: $pass passed, $fail failed"
[ "$fail" -eq 0 ] || exit 1
