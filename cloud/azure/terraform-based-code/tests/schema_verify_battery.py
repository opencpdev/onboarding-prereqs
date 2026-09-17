#!/usr/bin/env python3
"""Mutation battery for the R-3 schema sweep (N-03) — RUN ON DEMAND.

COMMITTED, on the `tests/mutation_sweep.py` precedent, because review made the
point that mattered: the falsification evidence for `tests/schema_verify.py`
lived only in a session-scoped scratchpad file, which is not evidence anyone
else can re-run. `tests/test_n03_schema.sh` CASE 4 carries the subset that can
run inside `task test` (plants confined to the sweep itself); this file carries
the wider set, including mutations of `.pre-commit`-adjacent inputs, the PRD
and the config, which need a throwaway copy of the tree.

Not wired into `task test`: each axis re-runs the whole sweep, which builds a
provider schema, so the full set takes minutes. Run it whenever
`schema_verify.py`, `versions.tf`, the lock or PRD §8 changes:

    SCRATCH=<a scratch dir> python3 tests/schema_verify_battery.py

The fixture mirrors the repo layout, is a git repo, carries the PRD at the
relative path the sweep expects, and SYMLINKS `.terraform` — the sweep only
ever reads the providers through a filesystem_mirror and never writes there.

EVERY MUTATION ASSERTS IT APPLIED. That is not ceremony: an ad-hoc bypass check
run during this item silently failed to apply and reported a survivor that did
not exist.
"""
import io, os, shutil, subprocess

SRC = os.path.abspath(".")
assert os.path.basename(SRC) == "terraform-based-code", SRC
WORK = os.path.join(os.environ["SCRATCH"], "n03_mut")
shutil.rmtree(WORK, ignore_errors=True)
PROJ = os.path.join(WORK, "cloud", "azure", "terraform-based-code")
os.makedirs(os.path.dirname(PROJ))

def _skip(d, names):
    return [n for n in names
            if n in (".terraform", ".git") or (n.startswith("sed") and len(n) == 9)]
shutil.copytree(SRC, PROJ, ignore=_skip, symlinks=True)
os.symlink(os.path.join(SRC, ".terraform"), os.path.join(PROJ, ".terraform"))
_spec = os.path.join(WORK, "cloud", "azure", "prd-and-tracker-files", "terraform")
os.makedirs(_spec)
shutil.copy(os.path.join(SRC, "..", "prd-and-tracker-files", "terraform", "PRD.md"),
            os.path.join(_spec, "PRD.md"))
subprocess.run(["git", "init", "-q"], cwd=WORK, check=True)
for k, v in (("user.email", "t@example.invalid"), ("user.name", "t")):
    subprocess.run(["git", "-C", WORK, "config", k, v], check=True)
subprocess.run(["git", "-C", WORK, "add", "-A"], capture_output=True)
subprocess.run(["git", "-C", WORK, "commit", "-qm", "fixture"], capture_output=True)

V = "tests/schema_verify.py"; A = "modules/aks/main.tf"
PRDF = os.path.join("..", "prd-and-tracker-files", "terraform", "PRD.md")

def run(expect=None, no_cache=False):
    """Run the suite; optionally require the SWEEP to say something specific.

    F10: every axis reported the same generic `FAIL: and it passes against the
    pinned providers`, so an axis that began failing for an unrelated reason —
    a rotted anchor, a syntax error in the mutated file — read identically to
    one that fired its intended detector. When `expect` is given, the sweep is
    run directly and its message must contain that fragment. Not decoration:
    the equivalent check in the suite caught a plant of mine whose
    replacement contained a literal `\n` and so produced a SyntaxError,
    passing on rc alone for entirely the wrong reason.
    """
    # THE VERSION-TIE AXIS RUNS WITHOUT THE CACHE. It mutates the very code
    # that resolves and compares versions, so a warm cache would return before
    # the mutation ran and the axis would survive. Every other axis gets the
    # cache, which is what takes this battery from a 20-minute timeout to a
    # couple of minutes.
    env = dict(os.environ)
    if no_cache:
        env.pop("SCHEMA_VERIFY_CACHE", None)
    else:
        env["SCHEMA_VERIFY_CACHE"] = os.path.join(WORK, "schema_cache.json")
    r = subprocess.run(["bash", "tests/test_n03_schema.sh"], cwd=PROJ,
                       capture_output=True, text=True, timeout=1800, env=env)
    tot = [l for l in r.stdout.splitlines() if "passed," in l]
    verdict = (tot[-1].strip() if tot
               else "HARNESS ERROR rc=%d %s" % (r.returncode,
                                                (r.stdout + r.stderr)[-250:]))
    fails = [l for l in r.stdout.splitlines() if l.startswith("FAIL:")]
    if expect:
        d = subprocess.run(["python3", "tests/schema_verify.py"], cwd=PROJ,
                           capture_output=True, text=True, timeout=1800, env=env)
        blob = d.stdout + d.stderr
        if expect not in blob:
            got = [l for l in blob.splitlines() if "FAILED" in l][:1]
            verdict += "  [WRONG REASON: expected %r; got %s]" % (
                expect, got[0] if got else "no FAILED line")
    return verdict, fails

t, _ = run()
assert " 0 failed" in t, "BASELINE NOT GREEN IN THE COPY: " + t
print("baseline green (in the copy):", t)
bak = {f: io.open(os.path.join(PROJ, f), encoding="utf-8").read() for f in (V, A)}
bak[PRDF] = io.open(os.path.join(PROJ, PRDF), encoding="utf-8").read()

# ---- the deviation record must stay honest in every direction -------------
def drop_a_deviation(s):
    a = s.index('    "node_os_channel_upgrade": (')
    b = s.index("}\n\n# Terraform META-ARGUMENTS", a)
    return s[:a] + s[b:]
def deviation_for_a_present_attr(s):
    # A phantom entry: the key IS in the pinned providers, so the record is
    # claiming a deviation that does not exist.
    return s.replace('    "node_os_channel_upgrade": (',
                     '    "sku_tier": ("sku_tier", "phantom"),\n    "node_os_channel_upgrade": (', 1)
def successor_absent(s):
    return s.replace('"automatic_upgrade_channel",\n        "Renamed in azurerm 4.x',
                     '"automatic_upgrade_channel_NOPE",\n        "Renamed in azurerm 4.x', 1)
def successor_unused(s):
    # Present in the schema, but nothing in the code uses it — a record that
    # tells a story instead of describing the tree.
    return s.replace('"automatic_upgrade_channel",\n        "Renamed in azurerm 4.x',
                     '"aci_connector_linux",\n        "Renamed in azurerm 4.x', 1)

# ---- the code side --------------------------------------------------------
def code_uses_absent_attr(s):
    return s.replace("  automatic_upgrade_channel = var.upgrade_channel",
                     "  automatic_channel_upgrade = var.upgrade_channel", 1)

# ---- the PRD side ---------------------------------------------------------
def prd_names_a_new_absent_attr(s):
    # §8 grows a name the pinned provider does not have and that nothing
    # records: the sweep must refuse it rather than pass.
    #
    # RETARGETED: the first version used `enable_rbac_authorization`, which
    # this measurement showed IS present in the pinned providers (on
    # azurerm_key_vault) — so the sweep was RIGHT to pass and the mutation
    # proved nothing. A weak mutation, not a weak guard.
    return s.replace("### 8.2 identity (`modules/identity`)",
                     "### 8.2 identity (`modules/identity`)\n"
                     "- Note: sets `enable_pod_security_policy_v1` on the identity.", 1)
def prd_names_absent_resource_type(s):
    return s.replace("### 8.2 identity (`modules/identity`)",
                     "### 8.2 identity (`modules/identity`)\n"
                     "- Also uses `azurerm_user_assigned_identity_v2`.", 1)

# ---- the sweep's own soundness -------------------------------------------
def break_coverage(s):
    # Make the parser skip a block. The derived coverage assert must catch it,
    # because a sweep over a fraction of the code is worse than none.
    return s.replace('HEAD = re.compile(r\'^(resource|data)\\s+"([a-z0-9_]+)"\\s+"([A-Za-z0-9_-]+)"\\s*\\{\')',
                     'HEAD = re.compile(r\'^(resource)\\s+"(azurerm_subnet)"\\s+"([A-Za-z0-9_-]+)"\\s*\\{\')', 1)
def reintroduce_kind_collision(s):
    # The defect the sweep itself shipped with: keying schemas by type name
    # alone lets a data source overwrite the resource.
    return s.replace('flat = flat_by_kind[kind].get(rtype)',
                     'flat = (flat_by_kind["resource"].get(rtype)\n'
                     '                    or flat_by_kind["data"].get(rtype))', 1)
def ignore_deprecation(s):
    # Now falsifiable: the sweep self-tests its detector against a known
    # deprecated attribute from the live schema, so disabling detection fails
    # the self-test rather than being unobservable (the code uses no
    # deprecated attribute, which is why this survived before).
    return s.replace('"deprecated": bool(a.get("deprecated"))',
                     '"deprecated": False', 1)
def skip_version_match(s):
    # A sweep that does not tie the schema to the LOCK could verify against
    # the wrong provider entirely and still print a clean result.
    return s.replace('    missing = sorted(set(locked) - seen_short)',
                     '    missing = []', 1)

# ---- ROUND 2 axes: the forms the first classifier could not see -----------
# Review's central finding was that only LONE-backtick tokens were read, so
# §8's assignment, block and dotted forms were invisible — and a real
# deviation (`vnet_integration_enabled`) was hiding in a block form. One axis
# per form, each planting a name no pinned provider has.
def _s8_add(line):
    def fn(s):
        return s.replace("### 8.2 identity (`modules/identity`)",
                         "### 8.2 identity (`modules/identity`)\n" + line, 1)
    return fn

s8_assignment_form = _s8_add("- Note: sets `bogus_attr_zzz = true` on the identity.")
s8_block_form = _s8_add("- Note: sets `some_profile { bogus_attr_zzz = true }`.")
s8_dotted_form = _s8_add("- Note: reads `conditions.bogus_attr_zzz` from the policy.")

def code_bogus_in_dynamic(s):
    # Review's own proof for the dynamic-block blindness: the identical line
    # was caught at the resource root and MISSED inside `dynamic`/`content`.
    i = s.index("      virtual_network_integration_enabled")
    return s[:i] + "      bogus_attr_zzz = true\n" + s[i:]

def break_lock_tie(s):
    # The lock<->schema tie had no implementation at all; this makes the
    # version actually loaded disagree with the pin, which the drift check
    # must refuse.
    return s.replace('resolved[m.group(1).split("/")[-1]] = v.group(1)',
                     'resolved[m.group(1).split("/")[-1]] = "9.9.9"', 1)

def s8_name_present_elsewhere(s):
    # F5: proves the TYPE-SCOPED oracle is load-bearing. This name IS present
    # in the pinned providers — on `azurerm_key_vault` — but NOT on any type
    # §8.2 names, so only a scoped lookup refuses it. Reverting the oracle to
    # the global name set makes this survive, which is how review demonstrated
    # that the scoping fix had no axis of its own.
    return s.replace("### 8.2 identity (`modules/identity`)",
                     "### 8.2 identity (`modules/identity`)\n"
                     "- Note: sets `enable_rbac_authorization = true` on the identity.", 1)

MUTS = [
    ("a deviation entry deleted",            V, drop_a_deviation),
    ("a phantom deviation (key present)",    V, deviation_for_a_present_attr),
    ("a deviation's successor absent",       V, successor_absent),
    ("a deviation's successor unused",       V, successor_unused),
    ("code uses the stale §8 spelling",      A, code_uses_absent_attr),
    ("§8 names a new absent attribute",      PRDF, prd_names_a_new_absent_attr),
    ("§8 names an absent resource type",     PRDF, prd_names_absent_resource_type),
    ("the parser skips blocks",              V, break_coverage),
    ("deprecation detection disabled",       V, ignore_deprecation),
    ("§8 absent attr in ASSIGNMENT form",    PRDF, s8_assignment_form),
    ("§8 absent attr in BLOCK form",         PRDF, s8_block_form),
    ("§8 absent attr in DOTTED form",        PRDF, s8_dotted_form),
    ("a bogus attr inside a dynamic block",  A, code_bogus_in_dynamic),
    ("the lock/schema version tie broken",   V, break_lock_tie),
    ("§8 names an attr present ELSEWHERE",   PRDF, s8_name_present_elsewhere),
]
# `skip_version_match` is a NEGATIVE-SPACE axis: with the lock matching, it
# changes nothing observable, so it is recorded as an equivalent mutant rather
# than counted — R-30's second answer.
EQUIV = [
    ("the name-set subtraction removed", V, skip_version_match,
     "this WAS recorded as an equivalent mutant, and review corrected that: it "
     "was unobservable because the version tie did not EXIST, not because it "
     "could not matter. The tie is now implemented and has its own must-fail "
     "axis above; what remains equivalent is only the old name-set check, "
     "which the version comparison subsumes"),
    ("the kind collision reintroduced", V, reintroduce_kind_collision,
     "this tree declares ZERO `data` blocks (measured), so resolving "
     "resource-first is observationally identical; the guard still matters "
     "for the first data block that lands, and the original defect was the "
     "other order, where a data source OVERWROTE a resource"),
]

out = []
EXPECT = {
    "a deviation entry deleted": "NOT recorded in S8_DEVIATIONS",
    "a phantom deviation (key present)": "deviation record is stale",
    "a deviation's successor absent": "deviation record is stale",
    "a deviation's successor unused": "deviation record is stale",
    "code uses the stale §8 spelling": "no pinned provider has",
    "§8 names a new absent attribute": "NOT recorded in S8_DEVIATIONS",
    "§8 names an absent resource type": "resource types absent from the pinned",
    "the parser skips blocks": "parser is skipping blocks",
    # NOT just "deprecation": a GREEN baseline prints
    # "deprecation detector self-test (attribute): ...", so that fragment was
    # satisfied by success and this axis's wrong-reason guard was inert.
    # EITHER ARM OF THE SAME CONTROL. Setting `"deprecated": False` erases the
    # flag from every schema, so the self-test's SEARCH arm ("the pinned
    # providers mark no attribute deprecated") trips before its FLAGGING arm
    # ("the deprecation detector did not flag"). The mutation is genuinely
    # caught either way; expecting only the second message made the axis
    # report CAUGHT BUT FOR THE WRONG REASON — and that is why the count I
    # quoted as "15 of 15" did not re-derive. It was 14 of 15 on the shipped
    # bytes, and the number I reported was from the pre-fix run.
    "deprecation detection disabled": "cannot be shown to work",
    "§8 absent attr in ASSIGNMENT form": "NOT recorded in S8_DEVIATIONS",
    "§8 absent attr in BLOCK form": "NOT recorded in S8_DEVIATIONS",
    "§8 absent attr in DOTTED form": "NOT recorded in S8_DEVIATIONS",
    "a bogus attr inside a dynamic block": "no pinned provider has",
    "the lock/schema version tie broken": "not read from the pinned versions",
    "§8 names an attr present ELSEWHERE": "NOT recorded in S8_DEVIATIONS",
}

for name, f, fn in MUTS:
    for g, c in bak.items():
        io.open(os.path.join(PROJ, g), "w", encoding="utf-8").write(c)
    s2 = fn(bak[f])
    assert s2 != bak[f], "no-op mutation (proves nothing): " + name
    io.open(os.path.join(PROJ, f), "w", encoding="utf-8").write(s2)
    t, fl = run(EXPECT.get(name), no_cache=("version tie" in name))
    out.append((name, t, fl[:1]))
for g, c in bak.items():
    io.open(os.path.join(PROJ, g), "w", encoding="utf-8").write(c)
t, _ = run()
assert " 0 failed" in t, "restore failed: " + t

c = 0
for n, t, fl in out:
    green = " 0 failed" in t
    if not green: c += 1
    tag = "CAUGHT" if not green else "*** SURVIVED ***   <-- WRONG"
    if "WRONG REASON" in t:
        tag = "CAUGHT BUT FOR THE WRONG REASON   <-- WRONG"
        c -= 1
    print("%-40s %s" % (n[:40], tag))
    if "WRONG REASON" in t:
        print("      " + t[t.index("[WRONG REASON"):])
    for l in fl: print("      " + l)
print("\nDERIVED: %d of %d caught" % (c, len(out)))
print("\nRECORDED EQUIVALENT MUTANTS (not counted, not 'tested'):")
for n, _f, _fn, why in EQUIV:
    print("   %s\n      %s" % (n, why))
