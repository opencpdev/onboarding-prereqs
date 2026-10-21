#!/usr/bin/env python3
"""Derive the RETAINED level set from an input.yaml, the way lifecycle.tf does.

ROUND-15 FINDING 2. tests/test_n09_guide.sh and tests/test_o07_retained.sh
used to derive "which levels does this shipped input retain" with one awk
line matching `^  enabled: false`. That is a PROXY for the resolver, not the
resolver, and the reviewer measured both directions in which it is wrong:

  * adding `lifecycle: {create: false, delete: false}` under `bastion` makes
    that level retain -- DELIBERATELY, so it also fires the plan-time
    advisory -- and the awk proxy never sees it, so §8a's claim went false
    while the suite scored a full green;
  * `enabled: false` plus `lifecycle: {delete: true}` is intent DECOMMISSION,
    not retain, and the proxy counts it anyway.

That is round-14 F3's own shape one layer down: the instance was fixed (the
oracle compares SETS now instead of "appears somewhere") and the class -- the
derivation is not the thing it claims to derive -- was left open.

THE PRECEDENCE IMPLEMENTED HERE IS COPIED FROM `local._lifecycle_pairs`
(lifecycle.tf) AND MUST BE KEPT IN STEP WITH IT:

    create = coalesce(lvl.lifecycle.create, lvl.enabled, defaults.lifecycle.create, true)
    delete = coalesce(lvl.lifecycle.delete,               defaults.lifecycle.delete, false)
    intent == "retain"  iff  create == false and delete == false
    EXPLICIT            iff  the level authors a `lifecycle` key at all

WHY NOT `terraform console`: it needs an initialised working directory and a
provider download, which would make two fast shell suites depend on network
and on `.terraform/`. This file is the trade -- a second implementation of
the precedence, which is a real cost, so `--selftest` pins it against the
committed fixtures whose intents the native suite already asserts.

WHY NOT PyYAML: it is not installed on this machine (measured:
`ModuleNotFoundError: No module named 'yaml'`). An earlier version of this
paragraph went on to say the repo's inputs are "a flat two-level mapping,
which the scanner below handles exactly". Both halves were false, and
round-16 F1 measured it: `inputs/input.example.yaml` nests three deep at
`aks.autoscaler.enabled` and `access.conditionalAccess.enabled`, and the
scanner silently returned the WRONG SET for three spellings `cue vet`
ACCEPTS. What the scanner reads is the LEVEL-SCOPE subset it needs --
`enabled` and `lifecycle` directly under a top-level key -- and everything
deeper is ignored on purpose, which is correct precisely because nothing
deeper feeds the retain decision. Where it cannot read a shape it now RAISES
rather than guessing; see `Unmodelled`.

Usage:
    python3 tests/derive_retained.py inputs/input.example.yaml   # one line per retained level: "<yaml-key>\t<explicit|implied>"
    python3 tests/derive_retained.py --names inputs/input.minimal.yaml   # names only, space-separated, sorted
    python3 tests/derive_retained.py --selftest
"""
import sys

# THE YAML KEY AND THE NAME THE REPORT PRINTS ARE NOT THE SAME WORD FOR ONE
# LEVEL, AND ROUND-16 FINDING 4 IS WHAT THAT COSTS. `local._lifecycle_levels`
# (lifecycle.tf) is keyed by MODULE name, so `retained_resources` -- and
# therefore the report's LEVEL column, the advisory's level list and
# `scripts/retain.sh`'s `module.<name>` -- say `remote_dns`, while the config
# the operator edits says `dnsResolver`. Guide §8a said `dnsResolver` and the
# word `remote_dns` appeared nowhere in the guide at all, so an operator
# reading `remote_dns` in the report had nothing to match it against.
# This map is the one place that mapping is written down for the tests; it
# mirrors `locals.tf:34` (`dns_resolver = local.cfg.dnsResolver`) and
# `lifecycle.tf:111` (`remote_dns = local.dns_resolver`).
YAML_TO_MODULE = {
    "network": "network",
    "identity": "identity",
    "egress": "egress",
    "aks": "aks",
    "bastion": "bastion",
    "access": "access",
    "dnsResolver": "remote_dns",
}
LEVEL_KEYS = tuple(YAML_TO_MODULE)


BOOLISH = {"true", "false", "True", "False", "TRUE", "FALSE",
           "yes", "no", "on", "off", "Yes", "No", "On", "Off",
           '"true"', '"false"', "'true'", "'false'"}


def _strip_comment(tok):
    """Drop a trailing ` # ...` comment.

    Needed in TWO places, and the second one was missed twice. `_scalar` has
    stripped comments since round-15 (a trailing comment after
    `enabled: false` had made the value parse as a string); round-17's
    whitelist rewrite then checked `v.endswith("}")` on the RAW value and
    refused `inputs/input.minimal.yaml:29`, whose flow mapping carries a
    trailing comment. Same defect, same file, one function along -- so the
    strip is a named helper now instead of a line copied into whichever
    function noticed it needed one.
    """
    return tok.split(" #", 1)[0].split("\t#", 1)[0].strip()


def _scalar(tok):
    # TRAILING COMMENTS MUST GO FIRST. Without this, `enabled: false   # sugar
    # for lifecycle.create:false ...` in tests/data/bad-lifecycle-null-create.yaml
    # parsed as the string "false # sugar..." -> None -> the level fell through
    # to the defaults tier and vanished from the retained set. Caught by this
    # file's own --selftest against that committed fixture, which is the
    # reason the selftest pins a fixture with an awkward line rather than only
    # the two tidy shipped inputs.
    tok = _strip_comment(tok)
    if tok in ("true", "True"):
        return True
    if tok in ("false", "False"):
        return False
    # ROUND-18 FINDING 1 -- THE BLACKLIST WAS STILL A BLACKLIST, AND THE
    # DOCSTRINGS CLAIMED OTHERWISE.
    # Round-16 F1 refused a hand-written set of boolean spellings (`BOOLISH`)
    # and returned None for everything else, so an unmodelled value read as
    # "absent" instead of raising. `parse()`'s docstring nonetheless asserted
    # that every line "must match a shape it MODELS, and anything else raises
    # `Unmodelled`" -- a FALSE CLAIM under R-30, in the file written to stop
    # false claims. Round 18 proved the hole end to end with a value the whole
    # lint gate accepts: `enabled: !!bool false` passes `yamllint` and
    # `cue vet`, Terraform reads it as the boolean `false`, and this scanner
    # silently dropped the level -- both suites a full green, byte-for-byte
    # the escape round-17 F1 was written to close.
    # NOW IT IS ACTUALLY A WHITELIST: the NULL spellings are enumerated, and
    # anything else in a position where a boolean is expected RAISES. A tag,
    # a quoted string, an alias, a number -- all of them stop the run instead
    # of answering wrongly.
    if tok in ("", "~", "null", "Null", "NULL"):
        return None
    raise Unmodelled(
        f"the value {tok!r} is not `true`, `false` or a null spelling; "
        "this scanner models only those")


def _parse_flow(body):
    """`{ create: false, delete: true }` -> {'create': False, 'delete': True}."""
    out = {}
    for part in body.strip().strip("{}").split(","):
        if ":" not in part:
            continue
        k, _, v = part.partition(":")
        out[k.strip()] = _scalar(v)
    return out


class Unmodelled(Exception):
    """A spelling this scanner does not model. ROUND-16 FINDING 1.

    The first version silently returned the WRONG SET for several spellings
    `cue vet` accepts -- `enabled: FALSE`, a level whose children are indented
    four spaces, a level written as a flow mapping -- and in every one the
    real resolver retained a level this scanner dropped. Because
    tests/test_n09_guide.sh compares §8a against this derivation, an author
    using any of those spellings would have made §8a false with the suite at
    a full green: round-15 F2's own defect, one layer down, in the fix for it.

    A second implementation of someone else's precedence cannot be made
    complete by adding cases -- there is always another spelling. It CAN be
    made to fail loudly instead of quietly, which is the difference between a
    tool that is sometimes wrong and a tool that is sometimes unavailable.
    """


def parse(path):
    """-> {top_key: {'enabled': bool|None, 'lifecycle': dict|None}}

    WHITELIST, NOT BLACKLIST. ROUND-17 FINDING 1 is why, and it is the sixth
    consecutive round in which this item's signature defect -- a correction
    that fixes its INSTANCE and leaves its CLASS -- was found inside the
    artefact written to close that class.

    Round-16 F1 made this scanner "fail closed" by naming THREE shapes to
    refuse. Round 17 measured FIVE MORE that `cue vet` accepts and that still
    answered wrongly in silence: a multi-line flow mapping (`lifecycle: {`
    with the body on following lines), a quoted level key (`"bastion":`), a
    quoted child key (`"enabled": false`), a newline scalar (`enabled:` with
    `false` on the next line), and an anchor/alias (`lifecycle: *retainlc`).
    It proved it end to end, not just at this function's boundary: planting
    the multi-line flow form under `aks:` in inputs/input.minimal.yaml makes
    the real resolver retain `aks` while §8a does not name it -- and BOTH
    suites stayed at a full green.

    Naming shapes to refuse can never terminate; there is always another
    spelling. So the policy is inverted here: every line this scanner reads
    must match a shape it MODELS, and anything else raises `Unmodelled`. The
    cost is that an unusual-but-valid file makes the tests fail loudly
    instead of running; that is the right direction for a tool whose only job
    is to tell another test what is true.
    """
    doc, cur, in_lifecycle = {}, None, False
    child_indent = {}           # top-level key -> the indent its children use

    def bad(lineno, why):
        raise Unmodelled(f"{path}:{lineno}: {why}")

    _lines = open(path, encoding="utf-8").read().split("\n")

    def _next_content(after):
        """The next line that is neither blank nor a comment, or None.

        ROUND-19 FINDING 5 needs this. `enabled:` with nothing after it is a
        legitimate YAML NULL -- `tests/data/bad-lifecycle-null-enabled.yaml`
        and its egress twin are committed fixtures that use it on purpose,
        and `lifecycle.tf` handles it deliberately ("YAML `create:` with
        nothing after it yields a null ... `coalesce` skips nulls"). The
        round-18 whitelist refused both with a diagnosis that was FALSE as
        well as fatal: "has its value on a LATER line". The value was not on
        a later line; there was no value. Round-18 F1's own claim that "the
        null spellings are enumerated" therefore did not hold in the
        `enabled` position, which is the shape of defect this file exists to
        prevent -- and it was latent only because the oracles feed just the
        two shipped inputs, neither of which uses it.
        A NEWLINE SCALAR still has to raise, so the two are told apart by
        looking at what follows: a DEEPER line with no `:` is a scalar
        continuation; anything else means the key's value is null.
        """
        for j in range(after, len(_lines)):
            t = _lines[j]
            if not t.strip() or t.lstrip().startswith("#"):
                continue
            return t
        return None

    for lineno, raw in enumerate(_lines, 1):
        line = raw.rstrip("\n")
        if "\t" in line:
            bad(lineno, "a TAB in the indentation; this scanner models spaces")
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        indent = len(line) - len(line.lstrip(" "))
        body = line.strip()

        # ---- a top-level key -------------------------------------------
        if indent == 0:
            if ":" not in body:
                bad(lineno, f"a top-level line with no `:` ({body[:40]!r})")
            key, rest = body.split(":", 1)
            key, rest = key.strip(), _strip_comment(rest)
            if key.startswith(('"', "'")):
                bad(lineno, f"a QUOTED top-level key ({key}); this scanner models bare keys")
            if rest.startswith("{"):
                bad(lineno, f"level `{key}` is a flow mapping; this scanner models block style")
            if rest.startswith(("&", "*")):
                bad(lineno, f"level `{key}` uses a YAML anchor/alias; this scanner models neither")
            cur, in_lifecycle = key, False
            doc.setdefault(key, {"enabled": None, "lifecycle": None})
            continue
        if cur is None:
            continue

        # The child indent is LEARNED from each key's first child rather than
        # hardcoded, so a four-space file is READ rather than refused
        # (round-16 F1 measured the hardcoded 2 answering wrongly).
        if cur not in child_indent:
            child_indent[cur] = indent
        lvl_indent = child_indent[cur]

        # ---- a direct child of the level -------------------------------
        if indent == lvl_indent:
            in_lifecycle = False
            if ":" not in body:
                bad(lineno, f"a child line with no `:` under `{cur}` ({body[:40]!r}); "
                            "a bare scalar here is a newline-scalar value, which this scanner does not model")
            k, _, v = body.partition(":")
            k, v = k.strip(), _strip_comment(v)
            if k.startswith(('"', "'")):
                bad(lineno, f"a QUOTED child key ({k}) under `{cur}`; this scanner models bare keys")
            if v.startswith(("&", "*")):
                bad(lineno, f"`{cur}.{k}` uses a YAML anchor/alias; this scanner models neither")
            if k == "enabled":
                if v == "":
                    _nxt = _next_content(lineno)
                    if _nxt is not None:
                        _ni = len(_nxt) - len(_nxt.lstrip(" "))
                        # ROUND-20 FINDING 1: this tested the RAW line for
                        # a colon, so a newline scalar whose line carries a
                        # colon-BEARING COMMENT ("false  # off for: a cost
                        # experiment") was read as a YAML null and the level
                        # silently dropped -- measured end to end at a FULL
                        # GREEN while §8a's enumeration was false, with the
                        # verdict flipping on the presence of a comment.
                        # `_strip_comment`'s own docstring already names this
                        # class: it exists because round 17 checked a RAW
                        # value one function along. Round 19 wrote a THIRD
                        # raw check and did not use the helper.
                        if _ni > indent and ":" not in _strip_comment(_nxt):
                            bad(lineno, f"`{cur}.enabled` has its value on a LATER line; "
                                        "this scanner models `enabled: <bool>` on one line")
                    # Otherwise it is a bare `enabled:` -- a YAML null, which
                    # `_scalar("")` models and `lifecycle.tf` resolves through
                    # the `coalesce` chain. Fall through.
                doc[cur]["enabled"] = _scalar(v)
            elif k == "lifecycle":
                if v.startswith("{"):
                    if not v.endswith("}"):
                        bad(lineno, f"`{cur}.lifecycle` is a MULTI-LINE flow mapping; "
                                    "this scanner models a flow mapping closed on one line")
                    doc[cur]["lifecycle"] = _parse_flow(v)
                elif v == "":
                    doc[cur]["lifecycle"] = {}
                    in_lifecycle = True
                else:
                    bad(lineno, f"`{cur}.lifecycle` is the scalar {v!r}; "
                                "this scanner models a block or a one-line flow mapping")
            # Every other child key is ignored on purpose: nothing but
            # `enabled` and `lifecycle` feeds the retain decision.
            continue

        # ---- deeper than a direct child --------------------------------
        if indent > lvl_indent:
            if not in_lifecycle:
                # A nested block under some other key (`aks.autoscaler`,
                # `access.conditionalAccess`). Irrelevant to retain, skipped.
                continue
            if ":" not in body:
                bad(lineno, f"a bare scalar inside `{cur}.lifecycle` ({body[:40]!r})")
            k, _, v = body.partition(":")
            k, v = k.strip(), _strip_comment(v)
            if k.startswith(('"', "'")):
                bad(lineno, f"a QUOTED key ({k}) inside `{cur}.lifecycle`")
            if v.startswith(("&", "*")):
                bad(lineno, f"`{cur}.lifecycle.{k}` uses a YAML anchor/alias")
            doc[cur]["lifecycle"][k] = _scalar(v)
            continue

        # indent < lvl_indent and > 0: a dedent to a level this scanner
        # never established. Refuse rather than guess which key owns it.
        bad(lineno, f"an indent of {indent} under `{cur}`, whose children are at {lvl_indent}")
    return doc


def retained(path):
    doc = parse(path)
    defaults = doc.get("defaults", {}).get("lifecycle") or {}
    d_create = defaults.get("create")
    d_delete = defaults.get("delete")
    out = []
    for key in LEVEL_KEYS:
        lvl = doc.get(key)
        if lvl is None:
            continue
        lc = lvl.get("lifecycle")
        create = next((v for v in (
            (lc or {}).get("create"), lvl.get("enabled"), d_create, True) if v is not None), True)
        delete = next((v for v in (
            (lc or {}).get("delete"), d_delete, False) if v is not None), False)
        if create is False and delete is False:
            out.append((key, "explicit" if lc is not None else "implied"))
    return sorted(out)


def selftest():
    """Pinned against committed fixtures whose intents the native suite asserts.

    Each case names WHY it is here, so a failure says which precedence rule
    broke rather than only that a number moved.
    """
    # THE SHIPPED INPUTS ARE DELIBERATELY NOT PINNED HERE. An earlier version
    # asserted their exact retained sets, which made this selftest a SECOND
    # copy of the oracle in tests/test_n09_guide.sh -- so editing a shipped
    # input failed the selftest with "the resolver copy has drifted from
    # lifecycle.tf" when the resolver was fine and the GUIDE was stale. A
    # wrong diagnostic on a real failure is its own defect. This selftest pins
    # the PRECEDENCE against fixtures; the guide oracle compares the shipped
    # inputs against §8a. They answer different questions.
    cases = [
        # `enabled: false` AND a lifecycle block -> retain, EXPLICIT. This is
        # the discriminator round-3 F8 corrected: block PRESENCE, not tier.
        # egress authors `lifecycle: {delete: <null>}` and `enabled: false`;
        # dnsResolver authors no block at all. Both retain, differently
        # labelled -- which is precisely what the report's RETAIN WAS column
        # prints, so this case pins the explicit/implied split and not just
        # membership.
        ("tests/data/bad-lifecycle-null-create.yaml",
         [("dnsResolver", "implied"), ("egress", "explicit")]),
    ]
    rc = 0
    for path, want in cases:
        got = retained(path)
        if got == want:
            print(f"  ok       {path}: {got}")
        else:
            print(f"  MISMATCH {path}: got {got}, want {want}")
            rc = 1
    # The two directions the awk proxy got wrong, built in memory so no
    # fixture has to be committed for them.
    import tempfile, os
    probes = [
        # ROUND-16 FINDING 1 measured this one WRONG rather than merely
        # unreadable: the child indent was hardcoded to 2, so a file indented
        # four spaces -- which `cue vet` accepts -- had every `enabled:`
        # ignored and every level fell through to the defaults tier. The
        # indent is now LEARNED from each key's first child, so this answers
        # correctly rather than failing closed; only the shapes that cannot be
        # read at all raise.
        # ROUND-19 FINDING 5: a BARE `enabled:` is a YAML null, not a
        # newline scalar, and two COMMITTED fixtures use it deliberately.
        # The round-18 whitelist refused both with a false diagnosis.
        ("a bare `enabled:` is a NULL and is READ", "bastion:\n  enabled:\n",
         []),
        ("a bare `enabled:` followed by a sibling key is still a NULL",
         "bastion:\n  enabled:\n  name: x\n", []),
        # ROUND-20 FINDING 7: this was labelled "whose value really is on the
        # next line RAISES" over a payload with the value on the SAME line
        # and an assertion that it RETURNS. The selftest printed `ok` for a
        # case that neither raised nor had a next-line value -- a label false
        # about its own assertion, which is round-9 F5's class. Reworded to
        # what it actually pins; the raising form lives in must_raise.
        ("`enabled: false` on ONE line is READ, which is the pair to the "
         "newline-scalar probe in must_raise",
         "bastion:\n  enabled: false\n", [("bastion", "implied")]),
        ("four-space indentation is READ, not guessed at",
         "bastion:\n    enabled: false\n", [("bastion", "implied")]),
        ("a lifecycle block alone retains (the proxy missed this)",
         "bastion:\n  enabled: true\n  lifecycle: { create: false, delete: false }\n",
         [("bastion", "explicit")]),
        ("enabled:false + delete:true is DECOMMISSION, not retain (the proxy counted it)",
         "egress:\n  enabled: false\n  lifecycle: { delete: true }\n",
         []),
        ("defaults.lifecycle.create:false retains every level that says nothing",
         "defaults:\n  lifecycle:\n    create: false\naks:\n  name: x\n",
         [("aks", "implied")]),
    ]
    # ROUND-16 FINDING 1: the three spellings `cue vet` ACCEPTS and this
    # scanner used to answer WRONGLY for. Each must now RAISE, not guess.
    # ROUND-17 FINDING 1 measured FIVE more spellings `cue vet` ACCEPTS that
    # the three-shape blacklist answered WRONGLY in silence. They are pinned
    # here alongside the original three, and the parser is a whitelist now, so
    # the next spelling nobody thought of raises instead of lying.
    must_raise = [
        ("a boolean spelled FALSE", "bastion:\n  enabled: FALSE\n"),
        ("a level written as a flow mapping", "bastion: { enabled: false }\n"),
        ("a tab in the indentation", "bastion:\n\tenabled: false\n"),
        ("a MULTI-LINE flow mapping",
         "bastion:\n  lifecycle: {\n    create: false,\n    delete: false }\n"),
        ("a QUOTED level key", '"bastion":\n  enabled: false\n'),
        ("a QUOTED child key", 'bastion:\n  "enabled": false\n'),
        ("a NEWLINE scalar value", "bastion:\n  enabled:\n    false\n"),
        ("a YAML anchor/alias", "bastion:\n  lifecycle: *retainlc\n"),
        # ROUND-18 FINDING 1: the value the whole lint gate accepts and the
        # real resolver reads as `false`, which this scanner silently dropped.
        ("a !!bool TAG", "bastion:\n  enabled: !!bool false\n"),
        ("a QUOTED boolean", 'bastion:\n  enabled: "false"\n'),
        ("a number where a boolean belongs", "bastion:\n  enabled: 0\n"),
        ("an unmodelled value inside a lifecycle BLOCK",
         "bastion:\n  lifecycle:\n    create: !!bool false\n"),
        ("an unmodelled value inside a lifecycle FLOW mapping",
         "bastion:\n  lifecycle: { create: !!bool false }\n"),
        # ROUND-20 FINDINGS 6 AND 1. What stood here was BYTE-IDENTICAL to
        # the "a NEWLINE scalar value" probe above it, so round-19 F5's claim
        # that "both halves pinned in --selftest" was satisfied by a probe
        # round 17 had already written, and the new one contributed ZERO
        # coverage while inflating the case count. Replaced with the shape
        # round-20 F1 measured, which the earlier probe does NOT cover: the
        # same newline scalar carrying a colon-bearing COMMENT, which used to
        # flip the verdict from raise to silent-null.
        ("a NEWLINE scalar whose line carries a colon-bearing COMMENT",
         "bastion:\n  enabled:\n    false  # off for: a cost experiment\n"),
    ]
    # ROUND-17 FINDING 5: both selftest scratch dirs were LEAKED. One run of
    # tests/test_o07_retained.sh invokes this selftest, and
    # tests/mutate_o07.py runs that suite fifteen times, so a sweep left
    # thirty orphaned directories behind. `TemporaryDirectory` removes them
    # however this function ends, including on a raised Unmodelled -- which,
    # since round-17 F1 made raising the NORMAL outcome for half these
    # probes, is the path that matters.
    import os as _os
    import tempfile as _tf
    _scratch = _tf.TemporaryDirectory()
    d0 = _scratch.name
    for label, text in must_raise:
        q = _os.path.join(d0, "probe.yaml")
        open(q, "w", encoding="utf-8").write(text)
        try:
            got = retained(q)
            print(f"  MISMATCH {label}: returned {got} instead of failing closed")
            rc = 1
        except Unmodelled:
            print(f"  ok       {label} FAILS CLOSED")
    _scratch2 = _tf.TemporaryDirectory()
    d = _scratch2.name
    for label, text, want in probes:
        p = os.path.join(d, "probe.yaml")
        open(p, "w", encoding="utf-8").write(text)
        got = retained(p)
        if got == want:
            print(f"  ok       {label}")
        else:
            print(f"  MISMATCH {label}: got {got}, want {want}")
            rc = 1
    print("derive_retained selftest:", "PASS" if rc == 0 else "FAIL")
    return rc


if __name__ == "__main__":
    args = sys.argv[1:]
    if not args or args[0] == "--selftest":
        sys.exit(selftest())
    mode = "rows"
    if args[0] in ("--names", "--modules"):
        mode, args = args[0], args[1:]
    rows = retained(args[0])
    if mode == "--names":            # the CONFIG's spelling
        print(" ".join(n for n, _ in rows))
    elif mode == "--modules":        # the spelling the REPORT prints
        print(" ".join(sorted(YAML_TO_MODULE[n] for n, _ in rows)))
    else:
        for n, kind in rows:
            print(f"{n}\t{kind}")
