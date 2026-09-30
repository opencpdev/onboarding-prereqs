#!/usr/bin/env python3
"""Enumerate every egress lifecycle spelling and report what the code derives.

ROUND-8 F4. The figure "22 of 240 configurations derive the wrong
`outbound_type`" is the SOLE evidence for deferring the predicate defect to
E-1/E-2, and it is quoted in ~100 committed files (99 fixtures, the operator
guide, the O-03 row, the E-1 backlog row). It was produced once, in a terminal,
by a reviewer, and nothing in the repo could reproduce it -- which is verbatim
the defect R-30 exists to prevent, at a much larger blast radius than the
instance R-30 was written for.

This script IS that artefact. It is NOT wired into `task test` on purpose: it
needs an initialised workspace (`terraform console`), so it would fail closed in
CI and in a bare clone. Run it by hand when the predicate changes:

    python3 tests/enumerate_egress_spellings.py            # summary
    python3 tests/enumerate_egress_spellings.py --rows     # every row

WHAT "WRONG" MEANS HERE, stated so the number cannot drift into meaning
something else: a row is WRONG when egress resolves to `retain` -- which
`PRD.md:382` (AC-3) defines as the RETAIN intent, i.e. the resources stay in
Azure -- while `outbound_type` derives `loadBalancer`, i.e. the code has decided
no firewall exists. `outbound_type` is CREATE-TIME, so under a live cluster that
proposes a REPLACEMENT. It is the severe direction; the opposite error (UDR with
no firewall) fails loudly at apply instead.
"""
import itertools, json, os, subprocess, sys, tempfile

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

def build(base_lines, e_key, l_key, d_key):
    lines = list(base_lines)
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
    blk += body
    lines = lines[:s] + blk + lines[e:]
    s, e = section_bounds(lines, "defaults")
    dblk = ["defaults:"] + (DEFAULTS[d_key] or [])
    return "\n".join(lines[:s] + dblk + lines[e:])

EXPR = ('jsonencode({i = local.lifecycle_resolved["egress"].intent, '
        's = local.lifecycle_resolved["egress"].source, '
        'p = local.egress_present, o = local.outbound_type})')

def evaluate(path):
    r = subprocess.run(["terraform", "console", "-var", "input_file=" + path],
                       input=EXPR + "\n", capture_output=True, text=True, cwd=ROOT)
    out = r.stdout.strip()
    if not out.startswith('"'):
        return None
    return json.loads(json.loads(out))

def main():
    base_lines = open(BASE).read().split("\n")
    rows, wrong = [], []
    combos = list(itertools.product(ENABLED, LIFECYCLE, DEFAULTS))
    with tempfile.TemporaryDirectory(dir=os.path.join(HERE, "data")) as td:
        for e_key, l_key, d_key in combos:
            f = os.path.join(td, "e%s_l%s_d%s.yaml" % (e_key, l_key, d_key))
            open(f, "w").write(build(base_lines, e_key, l_key, d_key))
            got = evaluate(os.path.relpath(f, ROOT))
            if got is None:
                rows.append((e_key, l_key, d_key, "ABORT", "", "", ""))
                continue
            bad = got["i"] == "retain" and got["o"] == "loadBalancer"
            rows.append((e_key, l_key, d_key, got["i"], got["s"], got["p"], got["o"]))
            if bad:
                wrong.append((e_key, l_key, d_key))
    if "--rows" in sys.argv:
        for r in rows:
            print("  E=%-1s L=%-2s D=%-2s  intent=%-12s source=%-8s present=%-5s out=%s" % r)
    print("\nenumerated %d configurations" % len(rows))
    print("WRONG (retain resolved, yet outbound_type=loadBalancer): %d" % len(wrong))
    for w in wrong:
        print("    E=%s;L=%s;D=%s" % w)
    print("\nRe-derive the figure quoted in tracker-status.md, end-user-guide.md,")
    print("the E-1 backlog row and ~99 fixtures from THIS output, not from prose.")

if __name__ == "__main__":
    main()
