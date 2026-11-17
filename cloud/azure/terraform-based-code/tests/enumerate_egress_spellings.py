#!/usr/bin/env python3
"""Enumerate every egress lifecycle spelling and report what the code derives.

ROUND-8 F4, THEN E-2. The figure this script was built to make reproducible --
"22 of 240 configurations derive the wrong `outbound_type`" -- was the sole
evidence for deferring the predicate defect to E-1/E-2, was quoted in ~100
committed files, and had been produced once in a terminal by a reviewer with
nothing in the repo able to reproduce it. That is verbatim the defect R-30
exists to prevent, at a much larger blast radius than the instance R-30 was
written for. This script IS that artefact.

E-2 LANDED AND BOTH THE AXES AND THE VERDICT CHANGED, so the old figure is not
merely stale -- it answers a question that no longer exists:
  * a fourth axis, DEPLOYED, was added (and E-1 added a fifth, AUTHORED);
  * "WRONG" was REDEFINED. It used to mean `intent == "retain" and
    outbound_type == "loadBalancer"`, which over-counted: plain `enabled: false`
    resolves to retain and means "I never wanted egress", for which loadBalancer
    is CORRECT. The old test could not say otherwise because config carried no
    fact to compare against. It now means the DERIVED existence disagrees with
    the STATED `lifecycle.deployed` fact.
  * the clean run reports 0 wrong, and a run under one of the ENUM_MUTATE
    hooks below reports non-zero, which is what makes the 0 falsifiable rather
    than merely green. BOTH NUMBERS COME FROM THE RUN, NOT FROM HERE: the pair
    that used to be printed in this paragraph went stale at E-1, in a docstring
    whose next line already said not to quote it (round-1 finding 7).
Re-run it when the predicate changes; quote its output, never this docstring.

E-1 ADDED A FIFTH AXIS AND A SECOND PROPERTY. `aks.outboundType` became a
cross-check instead of a decorative key, so each egress spelling is now
enumerated against absent / loadBalancer / userDefinedRouting, and each row is
scored on TWO things: the derived `outbound_type`, and whether the code calls
the authored value a CONFLICT. Quote the row and WRONG counts from the output.

WHAT THE ROW COUNT IS AND IS NOT, stated because it reads like coverage and is
not (round-1 finding 11). It is a ROW count: ENABLED x LIFECYCLE x DEFAULTS x
DEPLOYED x AUTHORED, printed by the run itself. `deployed` can only be spelled inside a level's
`lifecycle` block, so the 24 `L=A` (no-block) combos are written identically for
all three DEPLOYED keys, so a block of rows are exact DUPLICATES of each other.
And the DEFAULTS axis carries no `deployed` variants at all, so **the
defaults-tier inheritance path is not enumerated here** even though it is what
Acceptance CASE 3 and the `check "egress_retained_without_prior_deployment"`
hatch both turn on. (Two counts stood here. Both were 720-era and went stale
inside the commit that added the fifth axis -- in the very paragraph warning
that the row count reads like coverage and is not. Round-1 finding 7.)
Those two paths are covered by `tests/deployed.tftest.hcl` (CASE 3 and the
precedence case), not here. Widening the DEFAULTS axis would be a real
improvement and is deliberately NOT claimed to have been done.

It is NOT wired into `task test` on purpose: it needs an initialised workspace
(`terraform console`), so it would fail closed in CI and in a bare clone.

    python3 tests/enumerate_egress_spellings.py            # summary
    python3 tests/enumerate_egress_spellings.py --rows     # every row
"""
import atexit, itertools, json, os, shutil, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
BASE = os.path.join(HERE, "data", "valid.yaml")

ENABLED = {"T": "  enabled: true", "F": "  enabled: false",
           "N": "  enabled:", "A": None}
LIFECYCLE = {
    "A":  None,
    "TF": ["  lifecycle:", "    create: true", "    delete: false"],
    "TT": ["  lifecycle:", "    create: true", "    delete: true"],
    "FT": ["  lifecycle:", "    create: false", "    delete: true"],
    "FF": ["  lifecycle:", "    create: false", "    delete: false"],
    "cT": ["  lifecycle:", "    create: true"],
    "cF": ["  lifecycle:", "    create: false"],
    "dT": ["  lifecycle:", "    delete: true"],
    "dF": ["  lifecycle:", "    delete: false"],
    "NN": ["  lifecycle:", "    create:", "    delete:"],
}
# E-2. The FACT axis. `A` = the key is absent entirely, which is what every
# pre-E-2 config looks like and must keep meaning "not deployed".
DEPLOYED = {
    "A": None,
    "T": "    deployed: true",
    "F": "    deployed: false",
}

# E-1. THE AUTHORED AXIS. `aks.outboundType` stopped being decorative: it is
# now cross-checked against the derivation, so every egress spelling has to be
# enumerated against all three ways of writing (or not writing) it.
AUTHORED = {
    "A": None,                  # key absent -- every pre-E-1 config
    "L": "loadBalancer",
    "U": "userDefinedRouting",
}

DEFAULTS = {
    "TF": ["  lifecycle:", "    create: true", "    delete: false"],
    "FT": ["  lifecycle:", "    create: false", "    delete: true"],
    "TT": ["  lifecycle:", "    create: true", "    delete: true"],
    "FF": ["  lifecycle:", "    create: false", "    delete: false"],
    "NN": ["  lifecycle:", "    create:", "    delete:"],
    "A":  None,
}

def section_bounds(lines, name):
    s = next(i for i, l in enumerate(lines) if l.startswith(name + ":"))
    e = s + 1
    while e < len(lines) and (lines[e].startswith((" ", "\t", "#")) or not lines[e].strip()):
        e += 1
    return s, e

def build(base_lines, e_key, l_key, d_key, p_key="A", a_key="A"):
    lines = list(base_lines)
    # E-1: rewrite the AUTHORED key first, in the aks section. valid.yaml ships
    # `outboundType: loadBalancer`, so "absent" means DELETING a line rather
    # than declining to add one -- get that backwards and the A arm silently
    # measures the L arm.
    s, e = section_bounds(lines, "aks")
    body = [l for l in lines[s + 1:e] if not l.startswith("  outboundType")]
    if AUTHORED[a_key] is not None:
        body.append("  outboundType: " + AUTHORED[a_key])
    lines = lines[:s] + [lines[s]] + body + lines[e:]
    s, e = section_bounds(lines, "egress")
    body = [l for l in lines[s + 1:e]
            if not l.strip().startswith("#") and l.strip()
            and not l.startswith("  enabled") and not l.startswith("  lifecycle")
            and not l.startswith("    create") and not l.startswith("    delete")]
    blk = ["egress:"]
    if ENABLED[e_key] is not None:
        blk.append(ENABLED[e_key])
    if LIFECYCLE[l_key] is not None:
        blk += LIFECYCLE[l_key]
    # `deployed` lives inside the level's `lifecycle` block, so it can only be
    # spelled where that block exists. A row with no block carries the default.
    if DEPLOYED[p_key] is not None and LIFECYCLE[l_key] is not None:
        blk.append(DEPLOYED[p_key])
    blk += body
    lines = lines[:s] + blk + lines[e:]
    s, e = section_bounds(lines, "defaults")
    dblk = ["defaults:"] + (DEFAULTS[d_key] or [])
    return "\n".join(lines[:s] + dblk + lines[e:])

def stated_deployed(l_key, p_key):
    """What THIS ROW AUTHORED, derived from the spelling tables alone.

    ROUND-2 FINDING 4 -- THE ORACLE WAS AN ALGEBRAIC RESTATEMENT OF THE CODE.
    `expected` used to read `d` out of `local.lifecycle_resolved["egress"]
    .deployed` -- the SAME local `locals.tf::egress_present` reads. Since
    `create <=> intent == "present"` for every non-conflict row, that made
    `expected` a rearrangement of `egress_present` itself, and the `0` was
    falsifiable ONLY against mutations of `egress_present`. MEASURED by the
    reviewer: deleting the LEVEL tier of the resolution in `lifecycle.tf`
    (so `egress.lifecycle.deployed: true` is ignored outright) still scored
    a CLEAN sweep -- every row evaluated, none aborted, none wrong -- while
    `tests/deployed.tftest.hcl` went 6/3 on the same mutant. The CODE was
    fine; the published claim was not, and the Acceptance clause says STATED.

    So the expectation now comes from the TABLES THIS SCRIPT WROTE THE FIXTURE
    FROM, never from Terraform's answer. `deployed` can only be spelled inside
    a level's `lifecycle` block, so a no-block row states nothing; and the
    DEFAULTS axis carries no `deployed` variants (said in the module docstring
    above), so there is no second tier to model here. Unstated is NOT false --
    it is unstated, and `None` is kept distinct so the caller says which it
    wants rather than having the distinction silently collapse.

    `intent` is deliberately still read from the resolution: it is O-02-era
    behaviour that predates E-2 and is pinned by its own suites. What this
    clause is about, and all this function models, is the STATED FACT.
    """
    if LIFECYCLE[l_key] is None:
        return None
    if DEPLOYED[p_key] is None:
        return None
    return p_key == "T"


EXPR = ('jsonencode({i = local.lifecycle_resolved["egress"].intent, '
        's = local.lifecycle_resolved["egress"].source, '
        'p = local.egress_present, o = local.outbound_type, '
        'd = local.lifecycle_resolved["egress"].deployed, '
        'oa = local.outbound_type_authored, oc = local.outbound_type_conflict, '
        'ds = local.lifecycle_resolved["egress"].deployed_source})')

# THE SCRIPT BUILDS ITS OWN WORKSPACE, because relying on the caller's was the
# bug. `terraform console` REFUSES TO RUN in this repo's root -- `backend.tf`
# declares the `azurerm` backend and console answers "Backend initialization
# required, please run terraform init" for every single invocation. `evaluate()`
# then returned None for every row and the script printed a WRONG count of
# zero.
# `terraform init -backend=false` does NOT fix it (measured: console still
# refuses). What works is a copy of the tree whose backend block is `local`.
def build_workspace(dst):
    """git-tracked tree + tests/data, with a LOCAL backend, initialised."""
    files = subprocess.run(["git", "ls-files", "-z"], cwd=ROOT,
                           capture_output=True, text=True).stdout.split("\0")
    for rel in filter(None, files):
        s, d = os.path.join(ROOT, rel), os.path.join(dst, rel)
        if not os.path.exists(s):
            continue
        os.makedirs(os.path.dirname(d), exist_ok=True)
        shutil.copy2(s, d)
    with open(os.path.join(dst, "backend.tf"), "w") as f:
        f.write('terraform {\n  backend "local" {}\n}\n')
    # FALSIFICATION HOOK. "0 wrong" is worth nothing if the oracle CANNOT report
    # non-zero -- that is the unfalsifiable-green trap this repo keeps logging.
    # `ENUM_MUTATE=egress_present` reverts `local.egress_present` to the pre-E-2
    # rule (block presence instead of the stated fact) IN THE SCRATCH COPY ONLY,
    # so a clean run and a mutated run can be compared without touching the tree.
    #   ENUM_MUTATE=egress_present python3 tests/enumerate_egress_spellings.py
    # must print a NON-ZERO WRONG count. If it prints 0, the oracle is vacuous
    # and no figure from this script means anything.
    if os.environ.get("ENUM_MUTATE") == "egress_present":
        lp = os.path.join(dst, "locals.tf")
        src = open(lp).read()
        mutated = src.replace(
            'local.lifecycle_resolved["egress"].deployed)',
            'local.lifecycle_resolved["egress"].source == "level")')
        if mutated == src:
            sys.stderr.write("ENUM_MUTATE=egress_present: anchor not found in locals.tf; "
                             "the mutation did NOT apply, so any result is meaningless\n")
            sys.exit(2)
        open(lp, "w").write(mutated)
        print("MUTATED (ENUM_MUTATE=egress_present): egress_present reverted to block presence")

    # SECOND HOOK, ADDED AT ROUND-2 FINDING 4, because the first one could not
    # reach this. `ENUM_MUTATE=deployed_tier` deletes the LEVEL tier of the
    # resolution in lifecycle.tf, so a level's own `deployed:` is ignored and
    # only the defaults tier survives. Against the OLD oracle this scored 0
    # wrong -- that is the finding. Against the stated_deployed() oracle it
    # must score NON-ZERO, and that is what makes the new property gated
    # rather than merely asserted.
    if os.environ.get("ENUM_MUTATE") == "deployed_tier":
        lp = os.path.join(dst, "lifecycle.tf")
        src = open(lp).read()
        anchor = ("      deployed = coalesce(\n"
                  "        try(lvl.lifecycle.deployed, null),\n"
                  "        local._lifecycle_default_deployed,\n"
                  "      )")
        if anchor not in src:
            sys.stderr.write("ENUM_MUTATE=deployed_tier: anchor not found in lifecycle.tf; "
                             "the mutation did NOT apply, so any result is meaningless\n")
            sys.exit(2)
        open(lp, "w").write(src.replace(
            anchor, "      deployed = local._lifecycle_default_deployed"))
        print("MUTATED (ENUM_MUTATE=deployed_tier): the LEVEL tier of `deployed` is ignored")

    # THIRD HOOK, ADDED AT E-1. `ENUM_MUTATE=authored_ignored` reverts E-1 by
    # pinning `local.outbound_type_conflict` to false, which is precisely the
    # pre-E-1 world: the authored key is parsed and then ignored. The clean run
    # must report 0 and this one must report NON-ZERO, or the conflict half of
    # the oracle is measuring nothing. Note it cannot be falsified by mutating
    # `outbound_type` instead -- E-1 never changed the wired value, so the two
    # properties need two hooks.
    if os.environ.get("ENUM_MUTATE") == "authored_ignored":
        lp = os.path.join(dst, "locals.tf")
        src = open(lp).read()
        anchor = ("  outbound_type_conflict = (local.outbound_type_authored != null\n"
                  "  && local.outbound_type_authored != local.outbound_type_derived)")
        if anchor not in src:
            sys.stderr.write("ENUM_MUTATE=authored_ignored: anchor not found in locals.tf; "
                             "the mutation did NOT apply, so any result is meaningless\n")
            sys.exit(2)
        open(lp, "w").write(src.replace(anchor, "  outbound_type_conflict = false"))
        print("MUTATED (ENUM_MUTATE=authored_ignored): the authored value is ignored again")

    r = subprocess.run(["terraform", "init", "-input=false"], cwd=dst,
                       capture_output=True, text=True)
    if r.returncode != 0:
        sys.stderr.write("terraform init failed in the scratch workspace:\n"
                         + r.stdout[-2000:] + r.stderr[-2000:] + "\n")
        sys.exit(2)
    return dst


def evaluate(path, root):
    r = subprocess.run(["terraform", "console", "-var", "input_file=" + path],
                       input=EXPR + "\n", capture_output=True, text=True, cwd=root)
    out = r.stdout.strip()
    if not out.startswith('"'):
        return None
    return json.loads(json.loads(out))

# ---------------------------------------------------------------------------
# OFFLINE SELFTEST (R-44) -- `python3 tests/enumerate_egress_spellings.py --selftest`
#
# THE ENUMERATION IS NOT GATED AND THAT IS A RECORDED DECISION, not an
# omission: it needs a provider download and a `terraform console` per row, and
# it is measured in HOURS on this machine. `task enum:egress` runs it; the
# Taskfile target carries the reason it is not in `task test`.
#
# WHAT IS GATED IS THE ORACLE -- the two functions that decide what a row SAYS,
# independently of what Terraform answers. Both have already been wrong in a
# way no gate could see. `stated_deployed()` was an algebraic restatement of
# the code it was scoring (round-2 finding 4), and the AUTHORED-absent arm has
# to DELETE a line `valid.yaml` ships rather than decline to add one -- get
# that backwards and the `A` arm silently measures the `L` arm. Neither
# failure surfaces as an error. Both surface as a confident zero, which is the
# one result this script exists to make trustworthy.
#
# These cases run offline in well under a second, which is why they can be a
# gate at all. They do NOT enumerate anything and must never be quoted as
# evidence about `outbound_type`.
def selftest():
    base = open(BASE).read().split("\n")
    fails = []

    def ck(name, cond):
        if not cond:
            fails.append(name)

    def egress_of(doc):
        lines = doc.split("\n")
        s, e = section_bounds(lines, "egress")
        return lines[s:e]

    def aks_of(doc):
        lines = doc.split("\n")
        s, e = section_bounds(lines, "aks")
        return lines[s:e]

    def defaults_of(doc):
        lines = doc.split("\n")
        s, e = section_bounds(lines, "defaults")
        return lines[s:e]

    B = lambda e, l, d, p, a: build(base, e, l, d, p, a)

    # -- the AUTHORED axis. Case 1 is the PRECONDITION of the other three: if
    #    the base fixture ever stops shipping the key, "absent" stops being a
    #    deletion and this axis quietly collapses onto two arms.
    ck("valid.yaml ships an aks.outboundType the A arm has to DELETE",
       any(x.startswith("  outboundType") for x in aks_of("\n".join(base))))
    ck("AUTHORED=A removes outboundType from aks",
       not any(x.startswith("  outboundType") for x in aks_of(B("T", "TF", "TF", "A", "A"))))
    ck("AUTHORED=L writes exactly one loadBalancer",
       [x.strip() for x in aks_of(B("T", "TF", "TF", "A", "L"))].count(
           "outboundType: loadBalancer") == 1)
    ck("AUTHORED=U writes exactly one userDefinedRouting",
       [x.strip() for x in aks_of(B("T", "TF", "TF", "A", "U"))].count(
           "outboundType: userDefinedRouting") == 1)

    # -- the ENABLED axis. `N` (present but null-valued) and `A` (absent) are
    #    different configs and resolve differently; a writer that collapsed
    #    them would halve the axis without changing any count.
    ck("ENABLED=T writes enabled: true",
       "  enabled: true" in egress_of(B("T", "A", "TF", "A", "A")))
    ck("ENABLED=F writes enabled: false",
       "  enabled: false" in egress_of(B("F", "A", "TF", "A", "A")))
    ck("ENABLED=N writes a null-valued enabled key",
       "  enabled:" in egress_of(B("N", "A", "TF", "A", "A")))
    ck("ENABLED=A omits the key entirely",
       not any(x.startswith("  enabled") for x in egress_of(B("A", "A", "TF", "A", "A"))))

    # -- the LIFECYCLE axis.
    ck("LIFECYCLE=A writes no lifecycle block",
       not any(x.strip() == "lifecycle:" for x in egress_of(B("T", "A", "TF", "A", "A"))))
    ck("LIFECYCLE=TF writes create: true and delete: false",
       all(x in egress_of(B("T", "TF", "TF", "A", "A"))
           for x in ("  lifecycle:", "    create: true", "    delete: false")))
    ck("LIFECYCLE=cT writes create and no delete",
       "    create: true" in egress_of(B("T", "cT", "TF", "A", "A"))
       and not any(x.startswith("    delete") for x in egress_of(B("T", "cT", "TF", "A", "A"))))
    ck("LIFECYCLE=NN writes both keys null-valued",
       all(x in egress_of(B("T", "NN", "TF", "A", "A"))
           for x in ("    create:", "    delete:")))

    # -- the DEPLOYED axis. It can only be spelled INSIDE a lifecycle block,
    #    so the no-block rows state nothing -- which is the distinction
    #    stated_deployed() exists to carry, and the reason a block of rows are
    #    exact duplicates of each other.
    ck("DEPLOYED=T lands inside the lifecycle block",
       "    deployed: true" in egress_of(B("T", "TF", "TF", "T", "A")))
    ck("DEPLOYED=F lands inside the lifecycle block",
       "    deployed: false" in egress_of(B("T", "TF", "TF", "F", "A")))
    ck("DEPLOYED=A writes nothing",
       not any("deployed" in x for x in egress_of(B("T", "TF", "TF", "A", "A"))))
    ck("DEPLOYED cannot be written without a lifecycle block",
       not any("deployed" in x for x in egress_of(B("T", "A", "TF", "T", "A"))))

    # -- the DEFAULTS axis, which carries no `deployed` variants at all; the
    #    defaults-tier inheritance path is covered by tests/deployed.tftest.hcl.
    ck("DEFAULTS=A leaves the defaults section with no lifecycle",
       not any("lifecycle" in x for x in defaults_of(B("T", "TF", "A", "A", "A"))))
    ck("DEFAULTS=TT writes create: true and delete: true at the defaults tier",
       all(x in defaults_of(B("T", "TF", "TT", "A", "A"))
           for x in ("    create: true", "    delete: true")))

    # -- the rest of the level must SURVIVE the rebuild. The writer rebuilds
    #    the egress block from scratch; dropping the body would leave a config
    #    that still parses and no longer describes a firewall.
    ck("the egress body survives the rebuild",
       all(any(x.strip() == k for x in egress_of(B("T", "TF", "TF", "A", "A")))
           for k in ("firewallName: opencp-dev-fw",
                     "routeTable: opencp-dev-rt-egress",
                     "- opencp-dev-aks-nodepool1")))

    # -- stated_deployed(): the full table, written out rather than computed,
    #    because computing it from the same rule it is checking is exactly the
    #    round-2 finding-4 mistake in miniature. UNSTATED IS NOT FALSE.
    for l_key in LIFECYCLE:
        for p_key in DEPLOYED:
            want = None if (LIFECYCLE[l_key] is None or DEPLOYED[p_key] is None) \
                else (p_key == "T")
            ck("stated_deployed(L=%s,P=%s) is %r" % (l_key, p_key, want),
               stated_deployed(l_key, p_key) is want)

    total = 18 + len(LIFECYCLE) * len(DEPLOYED)
    for f in fails:
        print("FAIL: " + f)
    print("enumerate_egress_spellings --selftest: %d/%d cases passed"
          % (total - len(fails), total))
    return 1 if fails else 0


def main():
    base_lines = open(BASE).read().split("\n")
    rows, wrong = [], []
    combos = list(itertools.product(ENABLED, LIFECYCLE, DEFAULTS, DEPLOYED, AUTHORED))
    ws = tempfile.mkdtemp(prefix="enumws.", dir="/home/ubuntu/tf_tmp")
    # THE WORKSPACE WAS LEAKED, AND IT IS NOT A TIDINESS POINT (R-44).
    # Each one is a copy of the tree plus a provider download -- measured at
    # about 630 MB -- and nothing ever removed them: fifteen abandoned
    # workspaces from the E-1 and E-2 runs were holding 9.4 GB of a disk with
    # 11 GB free when R-44 came to re-run this. A tool that cannot be run
    # twenty times without filling the disk cannot be the artefact a figure is
    # re-derived from, which is what this script exists to be. The cleanup is
    # an atexit handler rather than a `finally`, so it also fires on the
    # fail-closed `sys.exit(2)` below -- the exit an ABORTED row takes, and
    # therefore the one that used to leak most reliably.
    if os.environ.get("KEEP_WS") == "1":
        print("KEEP_WS=1 -- the scratch workspace will be LEFT BEHIND; "
              "remove it yourself when you are done with it")
    else:
        atexit.register(shutil.rmtree, ws, True)
    print("building a scratch workspace with a LOCAL backend in %s ..." % ws)
    build_workspace(ws)
    with tempfile.TemporaryDirectory(dir=os.path.join(ws, "tests", "data")) as td:
        for e_key, l_key, d_key, p_key, a_key in combos:
            f = os.path.join(td, "e%s_l%s_d%s_p%s_a%s.yaml"
                             % (e_key, l_key, d_key, p_key, a_key))
            open(f, "w").write(build(base_lines, e_key, l_key, d_key, p_key, a_key))
            got = evaluate(os.path.relpath(f, ws), ws)
            if got is None:
                rows.append((e_key, l_key, d_key, p_key, a_key, "ABORT", "", "", "", "", "", ""))
                continue
            # E-2 REDEFINED "WRONG", and the redefinition is the point.
            #
            # BEFORE: `intent == "retain" and outbound_type == "loadBalancer"`.
            # That treated EVERY retain as needing a firewall, which over-counted:
            # plain `enabled: false` resolves to retain and means "I never wanted
            # egress", for which loadBalancer is CORRECT. The old test could not
            # say otherwise because config carried no fact to compare against.
            #
            # AFTER: a row is WRONG when the DERIVED existence disagrees with the
            # STATED fact. `deployed: true` must yield userDefinedRouting (a
            # standing firewall the cluster routes through) and `deployed: false`
            # or absent must yield loadBalancer (nothing to route through).
            # `outbound_type` is CREATE-TIME either way, so both directions
            # propose a cluster replacement when wrong.
            # CONFLICT IS EXCLUDED, NOT SCORED. `create:true,delete:true` is
            # rejected by O-02's precondition before any plan runs, so what
            # `outbound_type` would have derived for it is not a property of
            # anything. Scoring it marked 78 rows WRONG against an expectation
            # no code is obliged to meet -- an oracle defect, not a code defect.
            if got["i"] == "conflict":
                rows.append((e_key, l_key, d_key, p_key, a_key, got["i"], got["s"],
                             got["d"], got["ds"], got["p"], got["o"], "n/a-rejected"))
                continue
            # `stated` is this ROW's own authoring, not Terraform's answer --
            # see stated_deployed() for why that distinction is the finding.
            stated = stated_deployed(l_key, p_key)
            expected = "userDefinedRouting" if (
                got["i"] == "retain" and stated is True) or got["i"] == "present" \
                else "loadBalancer"
            # E-1 ADDS A SECOND PROPERTY, SCORED FROM THE TABLES, NOT THE CODE.
            # `terraform console` evaluates locals; it never runs a precondition,
            # so "would this plan be REJECTED" is unobservable here -- which is
            # why `local.outbound_type_conflict` exists as a local at all. The
            # expectation still comes from this script's own axis keys: a row is
            # in conflict exactly when it AUTHORED something and that something
            # differs from what the row's egress spelling implies. Scoring the
            # code's answer against the code's own predicate would be the
            # round-2 finding-4 mistake a second time.
            want_conflict = (AUTHORED[a_key] is not None
                             and AUTHORED[a_key] != expected)
            bad = got["o"] != expected or got["oc"] != want_conflict
            rows.append((e_key, l_key, d_key, p_key, a_key, got["i"], got["s"],
                         got["d"], got["ds"], got["p"], got["o"], expected))
            if bad:
                wrong.append((e_key, l_key, d_key, p_key, a_key,
                              got["o"], expected, got["oc"], want_conflict))
    if "--rows" in sys.argv:
        for r in rows:
            print("  E=%-1s L=%-2s D=%-2s P=%-1s A=%-1s  intent=%-12s source=%-8s "
                  "deployed=%-5s dsrc=%-8s present=%-5s out=%-20s want=%s" % r)
    # ---------------------------------------------------------------------
    # FAIL CLOSED. THIS SCRIPT PRINTED A WRONG COUNT OF ZERO WHILE MEASURING
    # NOTHING.
    # `evaluate()` returns None for ANY unusable `terraform console` output,
    # the loop recorded an ABORT row and moved on, and ABORT rows are not
    # counted as wrong -- so a TOTAL failure was byte-identical to a perfect
    # score. Measured on 2026-11-08: EVERY row ABORTed because the root
    # backend is `azurerm` and uninitialised ("Backend initialization
    # required"), and the script still reported zero wrong, which was then
    # quoted as an E-2 acceptance figure. CLAUDE.md's rule is explicit and was
    # violated by this file: a result that cannot be read means "I cannot
    # tell", never "it succeeded".
    aborted = [r for r in rows if r[5] == "ABORT"]
    excluded = [r for r in rows if r[11] == "n/a-rejected"]
    print("\nenumerated %d configurations (%d evaluated, %d ABORTED)"
          % (len(rows), len(rows) - len(aborted), len(aborted)))
    # ROUND-2 FINDING 9. Excluding conflict rows is CORRECT -- O-02 rejects them
    # before any plan, so `outbound_type` there is not a property of anything --
    # but an unscored category that only `--rows` could reveal has the same
    # shape as the fail-open ABORT bug above: a summary implying it measured
    # more than it did. Printed, so the denominator of the WRONG count is
    # visible without passing a flag.
    print("of those, %d CONFLICT rows are EXCLUDED (rejected pre-plan, never scored);"
          " %d rows carry a scored expectation"
          % (len(excluded), len(rows) - len(aborted) - len(excluded)))
    if aborted:
        print("\nENUMERATOR FAILED -- %d of %d rows could not be evaluated, so the"
              % (len(aborted), len(rows)))
        print("WRONG count below is MEANINGLESS. Do not quote it. Most likely cause:")
        print("`terraform console` cannot run here. Reproduce it directly with")
        print("  printf '1\\n' | terraform console -var input_file=tests/data/valid.yaml")
        print("and fix what it reports (an uninitialised backend needs")
        print("`terraform init -backend=false` in a scratch copy of the tree).")
        sys.exit(2)
    print("WRONG (E-2: derived existence disagrees with the STATED fact; or"
          " E-1: the authored/derived conflict verdict is wrong): %d" % len(wrong))
    for w in wrong:
        print("    E=%s;L=%s;D=%s;P=%s;A=%s  out=%s want=%s  conflict=%s want=%s" % w)
    print("\nTHIS LOG IS THE RECORD OF THIS MEASUREMENT. Do not copy the counts")
    print("above into a comment, a fixture or a tracker row -- that is how they")
    print("went stale in every tracked file carrying them at once, twice, once")
    print("per added axis, inside the very commit that added it (R-44).")
    print("Cite the log path instead, and re-run this to get a current figure.")

if __name__ == "__main__":
    sys.exit(selftest()) if "--selftest" in sys.argv else main()
