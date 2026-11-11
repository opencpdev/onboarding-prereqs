#!/usr/bin/env python3
"""mutation_sweep.py — MEASURE which root->module passthroughs are falsifiable.

R-30, promoting the R-29 machinery out of a session scratchpad, where it had to
be re-derived from scratch three times.

IT DOES NOT PROVE ALL OF THEM. Some args have no same-typed donor value, and
some mutations abort the plan instead of failing an assertion. **Read the
post-run COVERAGE line for the current number — never a figure quoted in
prose.** Two hard-coded counts have already gone stale within their own commit;
the dated measurement belongs in R-31, tagged with the tool version.

WHY THIS EXISTS
A `terraform test` assert can only read a module's DECLARED outputs, never its
internal resource attributes, when the module is exercised through root main.tf
(the R-10 finding). Each module's own tests hand-supply their inputs, so they
prove the RESOURCE and can never prove the WIRING. R-29's first sweep found 30
of 57 root passthroughs silently accepting a wrong value — including a
control-plane/kubelet UAMI swap that left the whole suite green while handing
the cluster the wrong identity.

THE EXPERIMENT: ONE-SIDED, PER ARG
For each arg, replace ITS value with a donor borrowed from a same-typed sibling
in the same module block, leave everything else alone, and run the suite. If the
suite fails on an assertion, that ONE arg is proven falsifiable.

An earlier version swapped two args at once. That was UNSOUND, and the R-30
reviewer measured the damage: a failing swap proves only that AT LEAST ONE of
the two is wired — a disjunction — yet the tool credited BOTH. Sampling ten args
from CAUGHT swap pairs, two (`aks.monitoring_enabled`, `aks.autoscaling_enabled`)
were GREEN when mutated one-sidedly while the swap had recorded them PROVEN.
One-sided mutation credits exactly the arg under test and no other.

THE TRAPS
  Trap 1 — the invalid-value trap. R-29's first attempt substituted values like
  "ZZ-MUTATED-ZZ". Those are type-shaped but semantically invalid, so the plan
  CRASHED and the sweep scored the crash as "caught" when no assertion had
  fired. Borrowing a real sibling value mitigates this but does NOT eliminate
  it: type-equality is not value-legality — a `validation {}` block, a provider
  format check or a cross-field precondition can still reject it. Hence
  `classify()` reports INVALID separately and further donors are tried.

  Trap 2 — the no-op trap. A donor whose value equals the target's proves
  nothing. Donors are filtered on RHS text, which does not catch two different
  expressions resolving to the same value in every fixture, so a GREEN result
  may be an equivalent mutant rather than a gap.

READING THE RESULT — a surviving mutation has THREE possible causes:
  1. a real coverage gap                  -> write the assertion
  2. an equivalent mutant                 -> nothing to fix; do NOT record it
                                             as "tested"
  3. harness state masking it             -> `terraform test` shares one state
                                             per file, so an earlier apply run
                                             can hide a later one's breakage;
                                             re-run the run in isolation
GREEN is reported as "cause undetermined" and counted as UNPROVEN. Deciding
which cause applies is a human step; the tool must not pre-classify it.

Usage:
    python3 tests/mutation_sweep.py                 # sweep everything
    python3 tests/mutation_sweep.py --module aks    # one module
    python3 tests/mutation_sweep.py --list          # no mutation, just report

`--no-retry` existed in the swap-based build and is GONE: there is no retry
phase any more. Each arg simply tries ranked donors until one is legal.
Runtime: bounded by (testable args x MAX_DONORS) `terraform test` runs. A single
run has been observed between ~5s and ~27s depending on machine load, so no
wall-clock total is quoted — two previous attempts to state one were stale
within a round. Far too slow for a pre-commit hook.
"""

import argparse
import os
import re
import subprocess
import sys
from collections import defaultdict

ROOT_MAIN = "main.tf"
BACKUP = ROOT_MAIN + ".mutation_sweep.bak"
SKIP_ARGS = {"source", "count", "depends_on", "providers"}
# Donors ATTEMPTED per arg before giving up. Ranking puts plausible donors
# first, but a cap on a ranked list still lost coverage when the ranking was
# wrong (round-6 finding 1), so this is a generous ceiling on ATTEMPTS, not a
# per-bucket limit: the loop keeps spilling into later buckets until it finds a
# legal donor or exhausts this budget.
MAX_DONORS = 12


def passthroughs():
    """Every `arg = value` inside a root `module "x" { ... }` block."""
    lines = open(ROOT_MAIN, encoding="utf-8").read().split("\n")
    mod, out = None, []
    for i, line in enumerate(lines):
        m = re.match(r'^module "(\w+)"', line)
        if m:
            mod = m.group(1)
            continue
        if line == "}":
            mod = None
            continue
        if not mod:
            continue
        a = re.match(r"^  ([a-z_]+)\s*=\s*(.+?)\s*$", line)
        if a and a.group(1) not in SKIP_ARGS:
            out.append({"mod": mod, "arg": a.group(1), "line": i + 1, "rhs": a.group(2)})
    return out, lines


def declared_types(mods):
    types = {}
    for mod in mods:
        try:
            text = open(f"modules/{mod}/variables.tf", encoding="utf-8").read()
        except FileNotFoundError:
            continue
        for m in re.finditer(r'variable "(\w+)"\s*\{(.*?)\n\}', text, re.S):
            t = re.search(r"type\s*=\s*(.+)", m.group(2))
            types[(mod, m.group(1))] = t.group(1).strip() if t else "?"
    return types


def _balanced(rhs):
    """True when an RHS terminates on its own line (all brackets closed)."""
    depth, in_str = 0, False
    for ch in rhs:
        if ch == '"':
            in_str = not in_str
        elif not in_str:
            if ch in "([{":
                depth += 1
            elif ch in ")]}":
                depth -= 1
    return depth == 0 and not in_str


def _shape(rhs):
    """Coarse expression family, used only to ORDER donors — never to exclude.

    Deliberately crude, and measured to be anti-correlated with value-legality
    for the format-constrained args (round-6 finding 1), which is why the caller
    spills past the same-shape bucket rather than treating this as a filter.
    """
    # Look INSIDE conditionals and try() guards for the dominant cross-module
    # reference. Matching only the PREFIX put `node_subnet_id`
    # (`try(module.network…`) and `apiserver_subnet_id`
    # (`try(local.aks.apiServerSubnet, "") != "" ? try(module.network…`) into
    # different buckets, although they are each other's ONLY legal donor — they
    # ranked 14th and 16th and were never reached. A `module.<name>` reference
    # anywhere dominates, because that is what determines the value's shape.
    # Index is optional: `module.network[0].x` and a future un-indexed or
    # for_each-keyed `module.network.x` must bucket together. With `\[`
    # required, the latter fell through to "literal" and would have ranked
    # alongside plain strings (round-7 finding 2 — my own F8 note had claimed a
    # `module-ref` fallback branch that did not exist).
    m = re.search(r"module\.(\w+)\b", rhs)
    if m:
        return f"module-{m.group(1)}"
    m = re.match(r"try\(\s*local\.(\w+)", rhs)
    if m:
        return f"try-local-{m.group(1)}"
    if rhs.startswith("local."):
        return "local"
    return "literal"


# R-31. Hand-curated donors, tried BEFORE the discovered pool.
#
# The discovered-donor search can only reuse values that already appear in some
# other passthrough. For a format- or enum-constrained arg there frequently IS
# no such value, and the sweep then reports INVALID — which means "no legal
# donor was found", NOT "this arg is untested". Conflating those two overstates
# a gap exactly as badly as Trap 1 overstates coverage.
#
# Each value below must satisfy BOTH properties, or it proves nothing:
#   legal     — passes every validation{} and precondition on the path, so the
#               plan runs and an assertion can actually fire;
#   different — differs from the arg's resolved value on AT LEAST ONE fixture the
#               suite reaches, so a passing suite is evidence and not an
#               equivalent mutant. Not "differs everywhere": the sweep runs the
#               WHOLE suite, so one reached path suffices, and a boolean override
#               necessarily equals the value on some other path, as do several
#               non-boolean entries. Deliberately not counted here: the last
#               attempt to count them said four and the true figure was five.
# Multiple candidates per arg: the loop keeps the best verdict and stops at the
# first CAUGHT, so a candidate that turns out to be illegal costs one run.
DONOR_OVERRIDES = {
    ("access", "cluster_id"): [
        '"/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.ContainerService/managedClusters/opencp-dev-aks-r31"'],
    ("access", "conditional_access_state"): ['"disabled"'],
    ("access", "conditional_access_enabled"): ["false", "true"],
    ("aks", "log_analytics_workspace_id"): [
        '"/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.OperationalInsights/workspaces/opencp-dev-law-r31"'],
    ("aks", "network_plugin"): ['"kubenet"', '"none"'],
    # `null` — flat Azure CNI instead of Overlay — is the donor MEASURED to be
    # both legal and CAUGHT here. An earlier version of this comment also
    # asserted "azurerm 4.81.0 accepts exactly one non-null value"; that is an
    # unverified provider-schema claim (the R-3 probe could not run offline, and
    # the JSON schema does not expose enum constraints anyway — they live in
    # provider code), so it is not stated as fact. The donor stands on its
    # measurement, not on that claim.
    # The FIRST version of this entry was '"overlay"', the arg's own value: a
    # no-op that scored GREEN and, taken at face value, would have been filed as
    # a coverage gap. `"overlay"` is the arg's value on EVERY fixture, which is
    # what made it an equivalent mutant; mere equality on SOME path is fine, and
    # several entries below have it — both booleans, `conditional_access_state`,
    # `outbound_type` (the egress-enabled path forces UDR) and `bastion.sku`
    # (`"Premium"` on dnsresolver-enabled.yaml). Deliberately not counted: the
    # previous version of this sentence said four and the true figure was five.
    ("aks", "network_plugin_mode"): ["null"],
    ("aks", "node_os_upgrade_channel"): ['"SecurityPatch"', '"None"', '"Unmanaged"'],
    ("aks", "upgrade_channel"): ['"patch"', '"rapid"', '"none"'],
    ("aks", "outbound_type"): ['"userDefinedRouting"', '"managedNATGateway"'],
    ("aks", "dns_service_ip"): ['"172.24.0.11"'],
    ("aks", "admin_group_object_ids"): ['["11111111-1111-1111-1111-111111111111"]'],
    ("bastion", "sku"): ['"Premium"', '"Basic"'],
    ("bastion", "tunneling_enabled"): ["false"],
    # `AzureBastionSubnet` and `AzureFirewallSubnet` are Azure-MANDATED leaf
    # names; azurerm rejects an id whose leaf is anything else, so the first
    # version of these two (leaf renamed to `...-r31`) aborted the plan and
    # scored INVALID. The id must differ in the VNET segment and keep the leaf.
    ("bastion", "bastion_subnet_id"): [
        '"/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet-r31/subnets/AzureBastionSubnet"'],
    ("egress", "firewall_subnet_id"): [
        '"/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet-r31/subnets/AzureFirewallSubnet"'],
    ("identity", "vnet_id"): [
        '"/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-control-plane-opencp/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet-r31"'],
    ("network", "vnet_address_prefixes"): ['["10.68.18.0/24", "10.68.19.0/24", "10.68.20.0/24"]'],
    # L-02: `vnet_id` reaches `azurerm_private_dns_resolver.virtual_network_id`,
    # which azurerm parses as an ARM id, so none of its same-typed siblings
    # (rg / location / resolver_name — all plain strings) is value-legal and the
    # sweep reported INVALID. A legal id differing only in the VNet segment is
    # CAUGHT by an assertion; verified by hand before adding this entry, since an
    # override that is merely type-legal reproduces Trap 1 rather than fixing it.
    ("remote_dns", "vnet_id"): [
        '"/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-dnsres-rg/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet-l02"'],
    # L-03. `inbound_subnet_id` reaches the inbound endpoint's
    # `ip_configurations.subnet_id`, which azurerm ARM-id-parses, so none of its
    # same-typed siblings is value-legal and the sweep reports INVALID without a
    # curated donor. The donor is the reserved OUTBOUND subnet id — legal, and
    # semantically the exact wrong answer PRD §8.7 warns about. CAUGHT by
    # tests/remote_dns_root.tftest.hcl's
    # `dnsresolver_root_resolves_the_inbound_subnet_name`.
    ("remote_dns", "inbound_subnet_id"): [
        '"/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/opencp-dev-dnsres-rg/providers/Microsoft.Network/virtualNetworks/opencp-dev-vnet/subnets/opencp-dev-snet-dns-private-resolver-outbound"'],
}

# R-31. Args this tool structurally CANNOT mutate — their RHS is a multi-line
# list(object)/map literal, and replacing it in place writes broken HCL. They
# are NOT uncounted: each is asserted by a named root run, recorded here so the
# report states where the coverage lives instead of leaving a silent hole.
# Verify a claim here by deleting the cited assert and watching the run fail —
# the citation is only as good as that check.
COVERED_ELSEWHERE = {
    ("network", "subnets"):
        "root_dispatch.all_levels_enabled_produces_real_outputs "
        "(wiring.subnet_prefixes/subnet_delegations + the subnet SET check)",
    ("identity", "role_assignments"):
        "root_dispatch.all_levels_enabled_produces_real_outputs "
        "(wiring.role_assignment_roles / role_assignment_scopes / "
        "role_assignment_principal_ids, each keyed "
        "\"Network Contributor|controlPlaneUami|vnet\" — CONTENT-keyed since O-01 "
        "re-keyed modules/identity off the list index; spelled out in full because "
        "the shorthand scopes/principal_ids names different, real outputs on "
        "module.access)",
    ("egress", "associate_subnet_ids"):
        "root_egress_dispatch.egress_enabled_wiring_resolves_to_real_network_subnet_ids "
        "(associated_subnet_ids[nodepool1] and [nodepool2] each == their OWN "
        "module.network subnet id, which is what proves the for-map unswapped)",
    ("access", "aks_rbac_role_assignments"):
        "root_egress_dispatch.egress_enabled_wiring_resolves_to_real_network_subnet_ids "
        "— its wiring.roles[...] / wiring.principal_ids[...] asserts, which are the "
        "direct evidence for THIS arg. The neighbouring wiring.scopes[...] == "
        "cluster_id assert is evidence for the separate cluster_id passthrough.",
}


def _donors(target, candidates):
    """Curated overrides first, then the discovered pool."""
    over = [{"arg": "<curated>", "rhs": v}
            for v in DONOR_OVERRIDES.get((target["mod"], target["arg"]), [])]
    return over + _rank_donors(target, candidates)


def _rank_donors(target, candidates):
    """Same-shape donors first, then the rest — WITHOUT truncating.

    Declaration order put plain `local.config.*` strings first: the values LEAST
    likely to satisfy a format-constrained arg. Ranking fixes the order, but a
    cap applied to the ranked list was ALSO measured wrong (round-6 finding 1):
    `_shape` buckets by syntactic prefix, which is anti-correlated with value
    legality for exactly the args that need help. `node_subnet_id`
    (`try-local-module`) and `apiserver_subnet_id` (`try-local-aks`, because its
    RHS opens with a conditional) are each other's ONLY known legal donor, so
    same-shape-first plus a hard cap guaranteed they were never paired: four
    same-shape donors, all INVALID, working donor beyond the cap.

    So this returns the FULL ranked list and the caller spills over into later
    shape buckets when the same-shape ones all abort. Ordering is a heuristic;
    the cap must not turn it into a wall.
    """
    cands = [r for r in candidates
             if r["arg"] != target["arg"] and r["rhs"] != target["rhs"]]
    same = [r for r in cands if _shape(r["rhs"]) == _shape(target["rhs"])]
    other = [r for r in cands if _shape(r["rhs"]) != _shape(target["rhs"])]
    return same + other


def classify():
    """CAUGHT / INVALID / GREEN — never a bare boolean.

    A mutation that makes the plan ERROR proves nothing about wiring coverage:
    no assertion fired, the run simply could not proceed. Scoring that as
    "caught" is Trap 1, and it is how R-29's first sweep overstated coverage by
    19 args. It also poisons everything after it in the same file, because
    `terraform test` marks subsequent runs `skip` (the R-26 artifact).
    """
    p = subprocess.run(["terraform", "test"], capture_output=True, text=True)
    out = p.stdout + p.stderr
    failed = " failed" in out and "0 failed" not in out
    if not failed:
        return "GREEN"
    if "Test assertion failed" in out:
        return "CAUGHT"
    return "INVALID"


def reconcile(verdicts, all_args, expected):
    """Check the verdict log against independently derived sets.

    `verdicts` is the single source of truth produced by the loop; the sets are
    recomputed from it here, and `expected` is derived independently before the
    loop, so a loop that records wrongly makes these disagree. The previous
    version compared a set against an inline re-implementation of its own length
    and could not fire on any input.

    KNOWN LIMIT, stated rather than implied (round-6 finding 3): these checks
    validate the log's WELL-FORMEDNESS and COMPLETENESS, never its
    CORRESPONDENCE to what the suite actually did. Two crafted-wrong logs still
    pass — one where every verdict is CAUGHT (prints 100% proven) and one where
    correct verdicts are attached to the wrong args. Catching those needs
    per-arg classifier evidence (a digest of the failing run) carried alongside
    each verdict and re-derived here. Not implemented; the reachable failure
    modes (early exit, skipped arg, duplicate, foreign arg) ARE caught.
    """
    proven = {(m, a) for m, a, v in verdicts if v == "CAUGHT"}
    green = [(m, a) for m, a, v in verdicts if v == "GREEN"]
    invalid = [(m, a) for m, a, v in verdicts if v == "INVALID"]
    tested = {(m, a) for m, a, _ in verdicts}

    if len(verdicts) != len(proven) + len(green) + len(invalid):
        raise AssertionError(
            f"RECONCILIATION FAILED: {len(verdicts)} verdicts but "
            f"{len(proven)}+{len(green)}+{len(invalid)} classified — an "
            f"unrecognised verdict value was recorded.")
    if len(tested) != len(verdicts):
        raise AssertionError(
            f"RECONCILIATION FAILED: {len(verdicts)} verdicts over only "
            f"{len(tested)} distinct args — an arg was tested twice.")
    if not tested <= all_args:
        raise AssertionError(
            f"RECONCILIATION FAILED: {len(tested - all_args)} tested arg(s) "
            f"are not in the passthrough set.")
    # The check that closes the EMPTY and SUBSET defeats (round-6 finding 3):
    # `expected` is computed BEFORE the loop, from the donor pool, so a loop
    # that exits early or skips an arg makes these disagree. Without it, dropped
    # args migrate silently into "not testable" and the COVERAGE line looks
    # merely smaller rather than wrong.
    if tested != expected:
        missing = sorted(expected - tested)
        extra = sorted(tested - expected)
        raise AssertionError(
            f"RECONCILIATION FAILED: tested set does not match the "
            f"{len(expected)} args that had a donor — "
            f"{len(missing)} never ran ({missing[:3]}), "
            f"{len(extra)} unexpected ({extra[:3]}).")
    return proven, green, invalid, tested


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--module", help="restrict to one module block")
    ap.add_argument("--list", action="store_true", help="report only, no mutation")
    args = ap.parse_args()

    rows, lines = passthroughs()
    if args.module:
        rows = [r for r in rows if r["mod"] == args.module]
    if not rows:
        print("mutation_sweep: no passthroughs found — wrong working directory?")
        return 1

    types = declared_types({r["mod"] for r in rows})
    for r in rows:
        r["type"] = types.get((r["mod"], r["arg"]), "?")

    # Derived, not enumerated: an RHS that does not close on its own line
    # cannot be mutated in place without writing broken HCL.
    multiline = [r for r in rows if not _balanced(r["rhs"])]
    ml_keys = {(r["mod"], r["arg"]) for r in multiline}
    usable = [r for r in rows if (r["mod"], r["arg"]) not in ml_keys]

    pool = defaultdict(list)
    for r in usable:
        pool[(r["mod"], r["type"])].append(r)

    testable = [r for r in usable if _donors(r, pool[(r["mod"], r["type"])])]
    no_donor = [r for r in usable if not _donors(r, pool[(r["mod"], r["type"])])]

    counts = defaultdict(int)
    for r in rows:
        counts[r["mod"]] += 1
    print(f"mutation_sweep: {len(rows)} passthroughs across {len(counts)} modules")
    print("  " + ", ".join(f"{m}={n}" for m, n in sorted(counts.items())))
    print(f"  {len(testable)} arg(s) have a donor; bounded by "
          f"{len(testable) * MAX_DONORS} `terraform test` runs")
    if no_donor or multiline:
        print("  NOT TESTABLE (each is untested by this run):")
        for r in no_donor:
            print(f"    no same-typed donor  {r['mod']}.{r['arg']}  ({r['type']})")
        for r in multiline:
            where = COVERED_ELSEWHERE.get((r["mod"], r["arg"]))
            note = f"  -> asserted by {where}" if where else \
                   "  -> NO recorded coverage; add a run or a COVERED_ELSEWHERE entry"
            print(f"    multi-line RHS       {r['mod']}.{r['arg']}  ({r['type']})")
            print(f"                         {note}")
    print()

    if args.list:
        for r in rows:
            print(f"  {r['mod']}.{r['arg']:<32} {r['type']}")
        return 0

    src = "\n".join(lines)
    # `finally` does not survive SIGKILL/OOM/a CI timeout — a killed run once
    # left main.tf holding a silently wrong UAMI wiring. An on-disk backup does.
    if os.path.exists(BACKUP):
        print(f"  !! {BACKUP} exists — a previous run did not finish.")
        print(f"  !! Inspect `git diff {ROOT_MAIN}`, then restore {ROOT_MAIN}")
        print(f"  !! (`git checkout -- {ROOT_MAIN}`, or copy the backup over it)")
        print(f"  !! and only then remove the backup. Do NOT just delete it:")
        print(f"  !! {ROOT_MAIN} may still be mutated, and the next run would")
        print(f"  !! treat the corrupted content as pristine.")
        return 1
    open(BACKUP, "w", encoding="utf-8").write(src)

    verdicts = []
    try:
        for r in testable:
            # Keep the BEST verdict seen, and break only on CAUGHT. An earlier
            # version broke on the first non-INVALID, so a no-op donor scoring
            # GREEN masked a later donor that would have been CAUGHT — which
            # contradicted this file's own Trap 2 (see R-31's row for the
            # measurement; a review-round number is not a stable pointer).
            verdict = "INVALID"
            ranked = _donors(r, pool[(r["mod"], r["type"])])
            budget = ranked[:MAX_DONORS]
            exhausted = len(budget) == len(ranked)
            for d in budget:
                new = lines[:]
                # `re.sub` treats the replacement as a TEMPLATE, so a backslash
                # or \1 in a donor RHS would raise. A lambda is literal.
                new[r["line"] - 1] = re.sub(
                    r"=\s*.*$", lambda _m, v=d["rhs"]: "= " + v,
                    lines[r["line"] - 1])
                open(ROOT_MAIN, "w", encoding="utf-8").write("\n".join(new))
                got = classify()
                if got == "CAUGHT":
                    verdict = "CAUGHT"
                    break
                if got == "GREEN":
                    verdict = "GREEN"
            verdicts.append((r["mod"], r["arg"], verdict))
            if verdict == "INVALID":
                # Say which it is. "No legal donor" is only true when every
                # candidate was tried; otherwise the honest statement is that
                # none was found within budget (round-7 finding 1).
                inv = (f"INVALID (all {len(ranked)} candidates illegal)"
                       if exhausted else
                       f"INVALID (none legal in {len(budget)} of {len(ranked)} "
                       f"candidates — budget, not proof)")
            else:
                inv = ""
            label = {"CAUGHT": "CAUGHT",
                     "GREEN": "*** GREEN (cause undetermined) ***",
                     "INVALID": inv}[verdict]
            print(f"  {r['mod']}.{r['arg']:<34} {label}", flush=True)
    finally:
        open(ROOT_MAIN, "w", encoding="utf-8").write(src)
        restored = open(ROOT_MAIN, encoding="utf-8").read() == src
        print(f"\n  {ROOT_MAIN} restored byte-identical: {restored}")
        if not restored:
            print(f"  !! RESTORE FAILED — recover from {BACKUP}, "
                  f"or `git checkout -- {ROOT_MAIN}`")
        else:
            os.remove(BACKUP)

    all_args = {(r["mod"], r["arg"]) for r in rows}
    expected = {(r["mod"], r["arg"]) for r in testable}
    proven, green, invalid, tested = reconcile(verdicts, all_args, expected)
    untested = all_args - tested

    print(f"\n=== COVERAGE: {len(proven)}/{len(all_args)} args PROVEN CAUGHT ===")
    print(f"    {len(green)} GREEN (cause undetermined — classify before recording)"
          f" | {len(invalid)} INVALID (no legal donor found) | {len(untested)} not testable")
    print("    Only PROVEN CAUGHT is evidence. Each arg was mutated ONE-SIDEDLY,")
    print("    so a CAUGHT verdict credits exactly that arg and no other.")

    for m, a in green:
        print(f"  GREEN: {m}.{a}")
    if green:
        print("\nA GREEN result is a QUESTION, not a verdict: real gap /"
              " equivalent mutant /\n  harness masking. Decide which before recording it.")
    unproven = sorted(set(green) | set(invalid) | untested)
    if unproven:
        print(f"\n  UNPROVEN args ({len(unproven)}):")
        for m, a in unproven:
            print(f"    {m}.{a}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
