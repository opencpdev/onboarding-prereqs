#!/usr/bin/env python3
"""R-3 schema-verification sweep (N-03): every PRD §8 attribute vs the PINNED providers.

WHY THIS EXISTS. PRD §5 says "Every §8 resource mapping is **intended**, not
verbatim — pin the provider versions and verify each against them (§17, R-3)",
and R-3 names the failure mode: "exact `azurerm`/`azuread`/`azapi` resource +
attribute names shift across versions (e.g. `network_data_plane`,
`api_server_access_profile` VNet-integration shape, AAD RBAC block)". N-03 was
`Partial` because that verification had only ever been done ad-hoc, per item,
as each level was built — never as a repeatable sweep, and so unable to notice
drift on the next provider bump.

WHAT THIS ADDS OVER `terraform validate`, which the gate already runs.
`validate` resolves the config against the provider schemas, so an attribute
the CODE uses that does not exist already fails `task validate`. Two things it
does not answer, and they are this file's whole purpose:
  * DEPRECATED usage — `validate` accepts a deprecated attribute (at most a
    warning). A deprecation is R-3's drift arriving one version early, and it
    is machine-readable in the schema.
  * PRD §8's OWN NAMES. Nothing in the gate reads the PRD, so the spec and the
    pinned provider can disagree in silence. Where §8 names an attribute the
    pinned provider does not have, that discrepancy must be RECORDED together
    with the successor the code actually uses — which is exactly what "verify
    each against them" asks for.

HOW THE SCHEMA IS OBTAINED, and why not from the project directory.
`terraform providers schema -json` refuses to run without an initialised
BACKEND, and this repo's backend is credential-bound (measured: "Backend
initialization required"). So the schema is built in a TEMPORARY directory
holding `versions.tf`, the committed lock (so `init` honours the pin rather
than versions.tf's ranges) and a generated `cli.hcl` whose
`filesystem_mirror` points at the project's already-downloaded
`.terraform/providers`. That is fully offline, it
resolves the versions the committed lock pins, and it never writes to the
project's own `.terraform` — which a symlink or an in-place `init` would.

This follows `mutation_sweep.py`'s precedent: a sweep plus a HAND-MAINTAINED
residue table (`S8_DEVIATIONS`) whose every entry has to stay justified by the
schema, so a stale entry fails as loudly as an unrecorded discrepancy.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import glob
import collections

HERE = os.path.dirname(os.path.abspath(__file__))
PROJ = os.path.dirname(HERE)
PRD = os.path.join(PROJ, "..", "prd-and-tracker-files", "terraform", "PRD.md")

# ---------------------------------------------------------------------------
# THE §8 DEVIATION RECORD — R-3's actual deliverable.
#
# Each entry says: PRD §8 names <key>, the pinned provider does NOT have it,
# and the code uses <successor> instead. EVERY entry is re-validated on every
# run, in all three directions:
#   1. <key> must be ABSENT from the pinned schemas (a fixed provider, or a
#      corrected PRD, must not leave a phantom entry here);
#   2. <successor> must be PRESENT in them;
#   3. <successor> must actually appear in this repo's `.tf` files — an entry
#      claiming a successor nobody uses is a story, not a record.
# So this table cannot rot quietly in either direction. It is hand-maintained
# for the same reason `mutation_sweep.py`'s `DONOR_OVERRIDES` is: the mapping
# from a stale spec name to its replacement is a human judgement, not
# something the schema can tell you.
#
# MAINTENANCE RULE: add an entry only after the sweep reports the §8 name as an
# unrecorded discrepancy, and only with a successor the code already uses.
# ---------------------------------------------------------------------------
S8_DEVIATIONS = {
    "automatic_channel_upgrade": (
        "automatic_upgrade_channel",
        "Renamed in azurerm 4.x. PRD 8.4 still carries the 3.x spelling; "
        "modules/aks/main.tf uses the 4.x name and its own comment records the "
        "empirical check.",
    ),
    "enable_auto_scaling": (
        "auto_scaling_enabled",
        "Renamed AND relocated in azurerm 4.x: it is a field of the "
        "default_node_pool block, not a top-level cluster attribute. "
        "modules/aks/main.tf sets default_node_pool.auto_scaling_enabled.",
    ),
    "vnet_integration_enabled": (
        "virtual_network_integration_enabled",
        "PRD 8.4 names `api_server_access_profile { vnet_integration_enabled "
        "= true }`; azurerm 4.81.0 calls it "
        "`virtual_network_integration_enabled`. This is the entry the first "
        "version of this sweep MISSED, because it only read lone-backtick "
        "tokens and §8 writes this one inside a compound block expression — "
        "so the sweep claimed every §8 attribute was verified while skipping "
        "the very attribute R-3 cites first. §8 also says \"fall back to "
        "`azapi` if unsupported\": NOT needed, and that is the point of "
        "recording it — azurerm genuinely supports the feature, only under a "
        "different name, as modules/aks/main.tf's own note records.",
    ),
    "node_os_channel_upgrade": (
        "node_os_upgrade_channel",
        "Renamed in azurerm 4.x (the words are transposed). "
        "modules/aks/main.tf uses the 4.x name.",
    ),
}

# Terraform META-ARGUMENTS and built-ins are not provider schema members, so a
# schema lookup for them is meaningless rather than failing. Named explicitly
# rather than pattern-matched, so adding one is a deliberate act.
META_ARGS = {"count", "for_each", "provider", "depends_on", "lifecycle",
             "provisioner", "connection", "content", "dynamic"}
BUILTIN_TYPES = {"terraform_data", "null_resource", "random_id"}


def fail(msg):
    print("schema_verify: FAILED — " + msg, file=sys.stderr)
    sys.exit(1)


def iac_binary():
    for b in ("terraform", "tofu"):
        if shutil.which(b):
            return b
    fail("neither terraform nor tofu is on PATH, so no schema can be read.")


def locked_providers():
    """{short name: version} from the COMMITTED lock — the pin of record."""
    lock = os.path.join(PROJ, ".terraform.lock.hcl")
    if not os.path.exists(lock):
        fail(".terraform.lock.hcl is missing; there is no pin to verify against.")
    text = open(lock, encoding="utf-8").read()
    out = {}
    for m in re.finditer(r'provider\s+"registry\.terraform\.io/([^"]+)"\s*\{(.*?)\n\}',
                         text, re.S):
        source, body = m.group(1), m.group(2)
        v = re.search(r'version\s*=\s*"([^"]+)"', body)
        if v:
            out[source.split("/")[-1]] = v.group(1)
    if not out:
        fail("parsed no providers from .terraform.lock.hcl — the parser is wrong.")
    return out


def load_schema(iac):
    """Full provider schemas, built offline from the local provider mirror.

    OPTIONALLY CACHED, via `SCHEMA_VERIFY_CACHE=<path>`. Building the document
    costs ~15 seconds (a `terraform init` plus a 3.6MB `providers schema
    -json`), and the mutation battery runs the sweep dozens of times, which
    turned a minute of verification into twenty. The cache is keyed on the
    RESOLVED VERSIONS and revalidated against the committed lock on every
    load, so it cannot weaken the pin tie it exists alongside: a cache whose
    versions disagree with the lock is discarded and rebuilt. Unset by
    default, so an ordinary `task test` run always builds fresh.
    """
    cache = os.environ.get("SCHEMA_VERIFY_CACHE")
    if cache and os.path.exists(cache):
        try:
            blob = json.load(open(cache, encoding="utf-8"))
            # KEYED ON THE LOCK ALONE, because that is what the schema
            # actually depends on. Keying it on this file's hash as well was
            # self-defeating: the mutation battery edits THIS script for most
            # of its axes, and the suite's five plants each edit it too, so
            # every single run missed the cache and rebuilt the schema — the
            # battery still hit a 20-minute timeout. The one axis that must
            # not see a warm cache is the one mutating version resolution in
            # this very function, and the battery handles that by running it
            # with the cache DISABLED, which is the caller's business rather
            # than a key this file can compute.
            if blob.get("resolved") == locked_providers():
                return blob["schema"], blob["resolved"]
        except (ValueError, KeyError, OSError):
            pass      # unreadable or stale: fall through and rebuild
    mirror = os.path.join(PROJ, ".terraform", "providers")
    if not os.path.isdir(mirror):
        fail("%s does not exist; run `task install` so the pinned providers are "
             "on disk, then re-run." % mirror)
    tmp = tempfile.mkdtemp(prefix="schema_verify.")
    try:
        shutil.copy(os.path.join(PROJ, "versions.tf"), tmp)
        # THE LOCK GOES TOO, so `init` resolves the PINNED versions rather
        # than whatever the range `~> 4.0` admits. Without it this function
        # honoured only versions.tf's ranges while the docstring claimed "it
        # resolves the versions the committed lock pins" and the caller
        # claimed the versions "must MATCH the lock" — a claim with no
        # implementation, which review proved by making the sweep print
        # 9.9.9 and watching the suite stay green.
        shutil.copy(os.path.join(PROJ, ".terraform.lock.hcl"), tmp)
        with open(os.path.join(tmp, "cli.hcl"), "w") as fh:
            fh.write('provider_installation {\n'
                     '  filesystem_mirror {\n'
                     '    path    = "%s"\n'
                     '    include = ["registry.terraform.io/*/*"]\n'
                     '  }\n'
                     '  direct { exclude = ["registry.terraform.io/*/*"] }\n'
                     '}\n' % mirror)
        env = dict(os.environ,
                   TF_CLI_CONFIG_FILE=os.path.join(tmp, "cli.hcl"),
                   TF_IN_AUTOMATION="1")
        r = subprocess.run([iac, "init", "-backend=false", "-input=false"],
                           cwd=tmp, env=env, capture_output=True, text=True)
        if r.returncode != 0:
            fail("`%s init -backend=false` failed in the scratch dir:\n%s"
                 % (iac, (r.stdout + r.stderr)[-1500:]))
        r = subprocess.run([iac, "providers", "schema", "-json"],
                           cwd=tmp, env=env, capture_output=True, text=True)
        if r.returncode != 0:
            fail("`%s providers schema -json` failed:\n%s"
                 % (iac, (r.stdout + r.stderr)[-1500:]))
        # AND THE RESOLVED VERSIONS ARE READ BACK OUT OF THE TEMP DIR'S OWN
        # LOCK, not out of the project's. Reporting the project's lock would
        # describe the pin rather than what was actually loaded, which is the
        # difference between a verified claim and a restated one.
        resolved = {}
        tmp_lock = os.path.join(tmp, ".terraform.lock.hcl")
        if os.path.exists(tmp_lock):
            text = open(tmp_lock, encoding="utf-8").read()
            for m in re.finditer(r'provider\s+"registry\.terraform\.io/([^"]+)"\s*\{(.*?)\n\}',
                                 text, re.S):
                v = re.search(r'version\s*=\s*"([^"]+)"', m.group(2))
                if v:
                    resolved[m.group(1).split("/")[-1]] = v.group(1)
        try:
            doc = json.loads(r.stdout)
        except ValueError as exc:
            fail("provider schema output was not JSON (%s)." % exc)
        if cache:
            try:
                with open(cache, "w", encoding="utf-8") as fh:
                    json.dump({"resolved": resolved, "schema": doc}, fh)
            except OSError:
                pass  # a cache we cannot write is not a failure
        return doc, resolved
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def flatten(block, prefix=""):
    """{dotted name: {'kind':..., 'deprecated':bool}} for one resource schema."""
    out = {}
    b = block.get("block", {}) or {}
    for name, a in (b.get("attributes") or {}).items():
        out[prefix + name] = {"kind": "attribute",
                              "deprecated": bool(a.get("deprecated"))}
    for name, sb in (b.get("block_types") or {}).items():
        out[prefix + name] = {"kind": "block",
                              "deprecated": bool(sb.get("deprecated")
                                                 or (sb.get("block") or {}).get("deprecated"))}
        out.update(flatten(sb, prefix + name + "."))
    return out


ASSIGN = re.compile(r'^\s*([a-z][a-z0-9_]*)\s*=(?!=)')
BLOCKLN = re.compile(r'^\s*([a-z][a-z0-9_]*)\s*\{')
# `dynamic "X" {` DECLARES BLOCK X. Without this the body landed under a
# `content` key at the resource ROOT, `content` is a meta-argument, and
# `resolve` skipped it — so every attribute inside a dynamic block was
# UNVERIFIED. Measured: a bogus attribute at cluster top level is reported,
# the identical line inside a dynamic `content` was not. Four dynamic blocks
# in this tree were affected, including the one carrying
# `api_server_access_profile.virtual_network_integration_enabled` — which is
# exactly where R-3's drift was found, so the sweep was blind in the one place
# it most needed to see. Multiple dynamics in one resource also collapsed into
# a single `content` key.
DYNAMIC = re.compile(r'^\s*dynamic\s+"([a-z][a-z0-9_]*)"\s*\{')
# The wrapper names inside a dynamic block are Terraform's own, not the
# provider's, so they are elided rather than looked up.
DYN_WRAPPERS = {"content", "for_each", "iterator", "labels"}
HEAD = re.compile(r'^(resource|data)\s+"([a-z0-9_]+)"\s+"([A-Za-z0-9_-]+)"\s*\{')


def consume_value(lines, i, code):
    """Skip an assignment's whole VALUE, however it is written.

    Returns (next_index, net_brace_delta_to_ignore).

    THE ROOT CAUSE OF A WHOLE FALSE-POSITIVE CLASS. Braces were counted per
    line without knowing whether they belonged to a VALUE EXPRESSION or to a
    nested BLOCK, so legal, fmt-clean HCL broke the gate in three ways review
    measured:
      * `tags = { owner = ... }` over several lines promoted `owner` to an
        attribute of the resource;
      * `tags = merge(local.base, { owner = ... })` did the same;
      * worst, `tags = merge(var.tags, { k = "v" })` INLINE inside a nested
        block popped the enclosing frame on its balanced braces and
        re-attributed the block's remaining attributes — `max_pods`, `type` —
        to the resource root, with no multi-line formatting needed at all.
    A `merge()` of tags is more common in real Terraform than a bare map
    literal, so this would have reddened `task test` for whoever added one.

    So a value is consumed as a unit: balance `{}`, `[]` and `()`, ignore
    braces inside strings, and skip heredocs entirely. Nothing inside a value
    reaches the frame stack or the coverage set.
    """
    def strip_strings(t):
        out, q = [], None
        k = 0
        while k < len(t):
            ch = t[k]
            if q:
                if ch == "\\":
                    k += 2
                    continue
                if ch == q:
                    q = None
            elif ch in "\"'":
                q = ch
            else:
                out.append(ch)
            k += 1
        return "".join(out)

    # a heredoc value runs to its terminator, whatever it contains
    h = re.search(r'<<-?([A-Za-z_][A-Za-z0-9_]*)', code)
    if h:
        term = h.group(1)
        i += 1
        while i < len(lines) and lines[i].strip() != term:
            i += 1
        return i + 1
    body = strip_strings(re.sub(r'#.*$|//.*$', '', code))
    depth = (body.count("{") - body.count("}")
             + body.count("[") - body.count("]")
             + body.count("(") - body.count(")"))
    i += 1
    while i < len(lines) and depth > 0:
        body = strip_strings(re.sub(r'#.*$|//.*$', '', lines[i]))
        depth += (body.count("{") - body.count("}")
                  + body.count("[") - body.count("]")
                  + body.count("(") - body.count(")"))
        i += 1
    return i


def parse_blocks(path):
    """Yield (kind, type, name, nested {attr: {...}}) for each block in a file.

    A deliberately small reader: it tracks brace depth and records which names
    are ASSIGNED and which open a nested BLOCK. It does not evaluate
    expressions and does not need to — the question is only which schema names
    the configuration references.

    BRACE ACCOUNTING IS PER LINE, and that is not incidental. Earlier versions
    keyed on the line's *shape* instead, and each mis-nested real HCL:
      * `content {}` — a single-line empty block — pushed a frame that was
        never popped, so every following top-level attribute was attributed to
        the enclosing block. It reported `monitor_metrics.automatic_upgrade_channel`,
        which does not exist, while the real top-level attribute went
        unchecked. Measured on this repo's own `modules/aks/main.tf`.
      * `linux_os_config { x = y }` on one line mis-parsed the same way.
      * a trailing comment after `{`, and a multi-line `tags = {`, promoted
        children to the resource root.
    So a block is pushed only when the line leaves it OPEN (opens > closes),
    and frames are popped by counting unmatched closes.
    """
    lines = open(path, encoding="utf-8").read().split("\n")
    i, n = 0, len(lines)
    while i < n:
        m = HEAD.match(lines[i])
        if not m:
            i += 1
            continue
        kind, rtype, rname = m.groups()
        root = collections.OrderedDict()
        stack = [root]
        depth = 1
        i += 1
        while i < n and depth > 0:
            line = lines[i]
            code = re.sub(r'#.*$|//.*$', '', line)   # strip trailing comments
            stripped = code.strip()
            if not stripped:
                i += 1
                continue
            opens = code.count("{")
            closes = code.count("}")
            mdyn = DYNAMIC.match(code)
            mb = BLOCKLN.match(code)
            ma = ASSIGN.match(code)
            pushed = False
            if mdyn:
                name = mdyn.group(1)
                child = stack[-1].setdefault(name, collections.OrderedDict())
                if opens > closes:
                    stack.append(child)
                    pushed = True
            elif mb and mb.group(1) in DYN_WRAPPERS:
                # Transparent wrapper: children belong to the enclosing
                # dynamic block, so the SAME frame is pushed.
                if opens > closes:
                    stack.append(stack[-1])
                    pushed = True
            elif mb:
                child = stack[-1].setdefault(mb.group(1), collections.OrderedDict())
                if opens > closes:
                    stack.append(child)
                    pushed = True
            elif ma:
                stack[-1].setdefault(ma.group(1), collections.OrderedDict())
                # THE VALUE IS CONSUMED AS A UNIT — see consume_value(). The
                # earlier form pushed an opaque frame only when the line
                # itself left a brace open, which missed `merge(..., { ... })`
                # entirely and mis-popped on `} : {`.
                # AN ASSIGNMENT'S VALUE CONTRIBUTES NO STRUCTURE AT ALL.
                # Skipping only MULTI-LINE values left the inline case broken:
                # `tags = merge(var.tags, { k = "v" })` balances on its own
                # line, so the `}` was still counted and POPPED the enclosing
                # frame, re-attributing the rest of that block's attributes
                # (`max_pods`, `type`) to the resource root. Whether the value
                # spans lines or not, none of its braces are block structure —
                # so the line is consumed and contributes zero depth.
                i = consume_value(lines, i, code)
                continue
                if False:
                    # A MULTI-LINE VALUE, NOT A NESTED SCHEMA BLOCK. `tags = {`
                    # opens a map literal, and its keys are data — but the
                    # frame handling treated them as attributes of the
                    # enclosing resource, so a perfectly legal, fmt-clean
                    # `tags = { owner = "opencp" }` made the gate report
                    # `azurerm_virtual_network.this / owner` as an attribute no
                    # provider has. The tree has no `tags` today, which is why
                    # it was latent — and tags are the most ordinary thing
                    # anyone adds next. An OPAQUE frame is pushed: it is not
                    # linked to the parent, so everything inside is discarded.
                    stack.append(collections.OrderedDict())
                    pushed = True
            depth += opens - closes
            # Pop one frame per close that did not belong to this line's own
            # opening brace.
            unmatched = closes - (1 if pushed else 0) if (mdyn or mb or ma) else closes
            for _ in range(max(0, unmatched)):
                if len(stack) > 1:
                    stack.pop()
            i += 1
        yield kind, rtype, rname, root


def resolve(used, flat, path, unknown, deprecated, visited=None):
    for name, kids in used.items():
        if name in META_ARGS:
            continue
        if visited is not None:
            visited.append(".".join(path[1:] + [name]))
        full = (path + [name])
        dotted = ".".join(full[1:])
        if dotted in flat:
            if flat[dotted]["deprecated"]:
                deprecated.append("%s / %s" % (full[0], dotted))
            if kids:
                resolve(kids, flat, full, unknown, deprecated, visited)
        else:
            unknown.append("%s / %s" % (full[0], dotted))


def yaml_keys():
    """Keys of the INPUT contract, so a §8 token that is a config key is not
    mistaken for a provider attribute. Derived from the committed schema and
    examples rather than listed here."""
    keys = set()
    for p in glob.glob(os.path.join(PROJ, "inputs", "*.cue")) + \
             glob.glob(os.path.join(PROJ, "inputs", "*.yaml")):
        for m in re.finditer(r'^\s*([A-Za-z][A-Za-z0-9_]*)\s*[:?]', 
                             open(p, encoding="utf-8").read(), re.M):
            keys.add(m.group(1))
    return keys


def main():
    iac = iac_binary()
    locked = locked_providers()
    schema, resolved = load_schema(iac)
    # The versions actually loaded must EQUAL the pin of record, per provider.
    drift = sorted("%s: lock pins %s, schema came from %s"
                   % (k, locked[k], resolved.get(k, "<unknown>"))
                   for k in locked if resolved.get(k) != locked[k])
    if drift:
        fail("the schema was not read from the pinned versions:\n    "
             + "\n    ".join(drift))
    provs = schema.get("provider_schemas") or {}
    if not provs:
        fail("the provider schema document has no provider_schemas — nothing to verify.")

    # Every pinned provider must be PRESENT in what we actually read. The
    # version EQUALITY is enforced above, against the temp dir's own generated
    # lock; this block only checks names, and said "the versions must MATCH"
    # while doing no such thing — a claim review falsified by making the sweep
    # print 9.9.9 and watching it pass.
    seen_short = {k.split("/")[-1] for k in provs}
    missing = sorted(set(locked) - seen_short)
    if missing:
        fail("the lock pins %s but the schema document does not contain them."
             % ", ".join(missing))
    print("verified against the pinned providers:")
    for short in sorted(locked):
        # printed from what was LOADED, having just proven it equals the lock
        print("  provider %s %s" % (short, resolved[short]))

    # KEYED BY (KIND, TYPE), NOT BY TYPE. Many names exist as BOTH a resource
    # and a data source — `azurerm_subnet`, `azurerm_kubernetes_cluster` and
    # ~350 others — and a data source's schema is much smaller. Keying by name
    # alone let the data source (iterated second) OVERWRITE the resource, so
    # `azurerm_kubernetes_cluster` resolved against a 45-name data source
    # instead of its 320-name resource schema and the sweep reported 31
    # perfectly ordinary attributes as "no pinned provider has" — while
    # `terraform validate` passed, which is what exposed it. Measured: 1623
    # schema entries collapse to 1275 distinct names, so ~350 collisions.
    flat_by_kind, all_names = {"resource": {}, "data": {}}, set()
    for body in provs.values():
        for kind, key in (("resource", "resource_schemas"),
                          ("data", "data_source_schemas")):
            for t, s in (body.get(key) or {}).items():
                flat_by_kind[kind][t] = flatten(s)
                all_names |= {n.split(".")[-1] for n in flat_by_kind[kind][t]}

    # ---- direction 1: what the CODE uses ---------------------------------
    unknown, deprecated, blocks, attr_paths = [], [], 0, 0
    all_seen = {}
    tf_files = sorted(glob.glob(os.path.join(PROJ, "*.tf")) +
                      glob.glob(os.path.join(PROJ, "modules", "*", "*.tf")))
    if not tf_files:
        fail("found no .tf files to inspect — the glob is wrong.")
    declared = 0
    for f in tf_files:
        rel = os.path.relpath(f, PROJ)
        for kind, rtype, rname, used in parse_blocks(f):
            declared += 1
            if rtype in BUILTIN_TYPES:
                continue
            flat = flat_by_kind[kind].get(rtype)
            if flat is None:
                unknown.append("%s / %s (UNKNOWN RESOURCE TYPE)" % (rel, rtype))
                continue
            blocks += 1
            # EVERY name the resolver visits, nested included. Counting only
            # `len(used)` counted a block's TOP-LEVEL keys and called them
            # "attribute paths resolved" — a figure that was neither, and it
            # made the coverage comparison below meaningless (100 vs 207).
            _visited = []
            resolve(used, flat, ["%s:%s.%s" % (rel, rtype, rname)], unknown,
                    deprecated, _visited)
            attr_paths += len(_visited)
            # every name the resolver visited, at any depth, by last segment
            all_seen[rel + ":" + rtype + "." + rname] = {
                v.split(".")[-1] for v in _visited}

    # COVERAGE, derived: every resource/data block in the tree must have been
    # reached. A parser that silently skipped blocks would report a clean sweep
    # over a fraction of the code.
    true_total = 0
    for f in tf_files:
        true_total += len(re.findall(r'^(?:resource|data)\s+"',
                                     open(f, encoding="utf-8").read(), re.M))
    if declared != true_total:
        fail("parsed %d resource/data blocks but the files contain %d — the "
             "parser is skipping blocks, so any clean result is meaningless."
             % (declared, true_total))

    # ATTRIBUTE-LEVEL COVERAGE, PER BLOCK AND AT EVERY DEPTH. Counting block
    # HEADERS cannot see dropped ATTRIBUTES, and that is not theoretical: the
    # dynamic-block defect and the compound-backtick defect both slipped past
    # a header-only count while it reported full coverage.
    #
    # The comparison is per BLOCK and by NAME SET, not a whole-file count: a
    # naive whole-file assignment count gave 100 vs 207 and said nothing,
    # because map literals contribute assignment lines that are not schema
    # names and meta-arguments are assignments the resolver skips by design.
    # Both sides therefore apply the same exclusions — META_ARGS subtrees are
    # skipped, `dynamic` is unwrapped, map-literal bodies are opaque — and a
    # parser that drops an attribute at ANY depth fails it.
    #
    # An earlier version of this header said "AT ONE DEPTH" and "deliberately
    # narrow — the names assigned at the block's OWN depth" while the code 40
    # lines below already read "EVERY DEPTH". R-30: the comment is the claim.
    missing_cov = []
    for f in tf_files:
        rel = os.path.relpath(f, PROJ)
        lines = open(f, encoding="utf-8").read().split("\n")
        i = 0
        while i < len(lines):
            m = HEAD.match(lines[i])
            if not m:
                i += 1
                continue
            _kind, rtype, rname = m.groups()
            key = "%s:%s.%s" % (rel, rtype, rname)
            depth = lines[i].count("{") - lines[i].count("}")
            i += 1
            want = set()
            meta_until = None      # depth at which the current meta subtree ends
            while i < len(lines) and depth > 0:
                code = re.sub(r'#.*$|//.*$', '', lines[i])
                ma = re.match(r'^\s*([a-z][a-z0-9_]*)\s*=(?!=)', code)
                mblk = re.match(r'^\s*([a-z][a-z0-9_]*)\s*\{', code)
                mdy = DYNAMIC.match(code)
                if mdy:
                    # `dynamic "X" {` declares X here too. Without this the
                    # walk hit `content {`, found `content` in META_ARGS, and
                    # skipped the ENTIRE dynamic body as a meta subtree — so
                    # "every assignment at every depth was recorded" was false
                    # exactly where R-3's drift lives. Proven: dropping
                    # `log_analytics_workspace_id`, inside
                    # `dynamic "oms_agent"`, survived at rc=0.
                    want.add(mdy.group(1))
                    depth += code.count("{") - code.count("}")
                    i += 1
                    continue
                if mblk and mblk.group(1) in DYN_WRAPPERS:
                    # transparent, like the parser treats it
                    depth += code.count("{") - code.count("}")
                    i += 1
                    continue
                # META SUBTREES ARE SKIPPED HERE TOO, because the resolver
                # skips them and the two sides must be comparable. Going
                # depth-agnostic without this reported `condition` and
                # `error_message` as dropped — they live inside
                # `lifecycle { precondition { ... } }`, which is Terraform's,
                # not the provider's. Measured on this repo's own
                # azuread_conditional_access_policy.
                if meta_until is None and mblk and mblk.group(1) in META_ARGS:
                    meta_until = depth
                if meta_until is not None:
                    depth += code.count("{") - code.count("}")
                    if depth <= meta_until:
                        meta_until = None
                    i += 1
                    continue
                # EVERY DEPTH, not just the block's own. The depth-1 form
                # could not see a dropped NESTED assignment, and nesting is
                # where most of R-3's risk lives —
                # `api_server_access_profile.*`, `default_node_pool.*`,
                # `identity.*`, `conditions.*`. Review proved it: dropping
                # `admin_username` (depth 2) or `ip_configurations` (depth 2)
                # survived, while `sku_tier` (depth 1) was caught. The stated
                # reason for the narrowness — map literals and meta-arguments
                # not being comparable — applies at every depth and is already
                # handled by the META_ARGS filter and by comparing NAME SETS
                # rather than counts.
                # BLOCK NAMES COUNT TOO. `want` collected only assignments,
                # so a parser that dropped a nested BLOCK — `ip_configurations
                # { ... }`, `identity { ... }` — was not covered. Review's
                # `ip_configurations` probe appeared to survive; measured, its
                # mutation was a no-op because that name is a block and the
                # mutation targeted the assignment branch. The gap was real
                # even though that particular probe did not demonstrate it.
                if ma and ma.group(1) not in META_ARGS:
                    want.add(ma.group(1))
                    # Same rule as the parser: the value is consumed and
                    # contributes no depth, inline or multi-line.
                    i = consume_value(lines, i, code)
                    continue
                    if False:
                        # A MULTI-LINE VALUE: its keys are data, not schema
                        # names, so the walk must skip the body exactly as the
                        # parser now discards it. Without this the two sides
                        # disagreed about `tags = { owner = ... }` — the
                        # parser (correctly) dropped `owner` and the walk
                        # (incorrectly) demanded it, so the fix for one half
                        # of F3 broke the other half.
                        vdepth = code.count("{") - code.count("}")
                        i += 1
                        while i < len(lines) and vdepth > 0:
                            vcode = re.sub(r'#.*$|//.*$', '', lines[i])
                            vdepth += vcode.count("{") - vcode.count("}")
                            depth += vcode.count("{") - vcode.count("}")
                            i += 1
                        continue
                elif mblk and mblk.group(1) not in META_ARGS \
                        and mblk.group(1) not in DYN_WRAPPERS:
                    want.add(mblk.group(1))
                depth += code.count("{") - code.count("}")
                i += 1
            if key in all_seen:
                gap = sorted(want - all_seen[key])
                if gap:
                    missing_cov.append("%s: %s" % (key, ", ".join(gap)))
    if missing_cov:
        fail("the parser did not record attributes the files assign, so a "
             "clean result says nothing about them:\n    "
             + "\n    ".join(missing_cov))
    print("attribute coverage: %d names resolved; every assignment at every "
          "depth was recorded" % attr_paths)

    # ---- direction 2: what PRD §8 NAMES ----------------------------------
    if not os.path.exists(PRD):
        fail("cannot read %s, so §8 cannot be verified." % PRD)
    prd = open(PRD, encoding="utf-8").read()
    m = re.search(r'^## 8\..*?(?=^## 9\.)', prd, re.S | re.M)
    if not m:
        fail("could not slice PRD §8 (its heading shape changed).")
    s8 = m.group(0)
    tokens = sorted({t for t in re.findall(r'`([^`]+)`', s8)})
    if not tokens:
        fail("extracted no backticked tokens from §8 — the extraction is wrong.")

    cfg_keys = yaml_keys()

    # ---- §8 EXTRACTION, per subsection -------------------------------------
    # TWO DEFECTS THIS REPLACES, both found by review:
    #
    # 1. ONLY LONE BACKTICKS WERE READ. §8 writes most attributes inside
    #    COMPOUND backticks — `network_data_plane = "cilium"`,
    #    `api_server_access_profile { vnet_integration_enabled = true,
    #    subnet_id = ... }`, `azure_active_directory_role_based_access_control
    #    { azure_rbac_enabled = true }` — so 33 further names were never looked
    #    up, including all three R-3 itself cites as the drift risk. One of
    #    them was a REAL unrecorded deviation: §8.4 says
    #    `vnet_integration_enabled`, which no pinned provider has (4.81.0 calls
    #    it `virtual_network_integration_enabled`, and the code already uses
    #    that). The sweep printed "every §8 attribute is present or recorded"
    #    while its central claim was false. Every snake_case identifier inside
    #    every backticked token is now extracted.
    #
    # 2. THE PRESENCE ORACLE WAS TYPE-BLIND. It tested candidates against the
    #    union of last path segments over ALL 1623 schemas, so §8's
    #    `depends_on` "verified" against an unrelated resource's nested field,
    #    and an attribute could be declared present because some other Azure
    #    resource happens to have one by that name. Lookups are now scoped to
    #    the resource types named in the SAME §8 subsection.
    excluded_path, excluded_single, excluded_single_cfg = set(), set(), set()
    subsections = re.split(r'^### (?=8\.)', s8, flags=re.M)
    s8_types_by_sub, candidates_by_sub = [], []
    for sub in subsections:
        toks = re.findall(r'`([^`]+)`', sub)
        types_here = [t for t in toks
                      if re.fullmatch(r'(azurerm|azuread|azapi)_[a-z0-9_]+', t)]
        idents = set()
        for tok in toks:
            if re.fullmatch(r'(azurerm|azuread|azapi)_[a-z0-9_]+', tok):
                continue
            # FILESYSTEM PATHS ARE NOT ATTRIBUTES. §8 backticks module
            # directories (`modules/remote_dns`) and file paths, and the
            # identifier extractor read `remote_dns` out of one and reported
            # it as an unrecorded §8 attribute — a false positive that would
            # have been "fixed" by inventing a deviation entry for a module
            # name. Any token containing a slash is a path.
            if "/" in tok:
                excluded_path.add(tok)
                continue
            # every snake_case identifier anywhere in the token, including
            # dotted paths and assignment/block forms
            for ident in re.findall(r'[a-z][a-z0-9]*(?:_[a-z0-9]+)+', tok):
                idents.add(ident)
            # SINGLE-WORD NAMES ARE NOT LOOKED UP, and that exclusion is now
            # REPORTED rather than silent. The extractor requires at least one
            # underscore, so §8's single-word attribute names (`sku`, `zones`,
            # `type`, `identity`, `scope`, `state`, `conditions`, ...) never
            # reach the oracle. Each was verified present in its own
            # subsection's pinned schema, so nothing is wrong today — but
            # `sku` -> `sku_name` and `availability_zones` -> `zones` are real
            # azurerm 3->4 renames, so this is a bound worth seeing rather
            # than a safe silence. Widening the pattern to bare words would
            # pull in English prose from §8's notes, which is why the bound
            # stands and is printed instead.
            # COLLECTED BEFORE ANY FILTER, so the printed set IS the bound.
            # The first version applied `not in cfg_keys` and a `{2,}` length
            # floor first, which dropped 23 more single words with no report —
            # including `sku`, `zones`, `type`, `identity`, `delegation`,
            # `name`, `scope`, `state`, `subnets` and `id`, i.e. six of the
            # seven examples the comment above cites AS the bound. A bound
            # that omits its own examples is not a bound.
            for word in re.findall(r'\b[a-z][a-z0-9]*\b', tok):
                if "_" not in word:
                    excluded_single.add(word)
                    if word in cfg_keys:
                        excluded_single_cfg.add(word)
        s8_types_by_sub.append(types_here)
        candidates_by_sub.append(sorted(idents))

    # Names belonging to the types §8 names, per subsection. A subsection that
    # names no type falls back to the types named anywhere in §8 — reported,
    # not silent, because a fallback is a weaker check.
    def names_of(types):
        acc = set()
        for t in types:
            for kind in ("resource", "data"):
                for n in flat_by_kind[kind].get(t, {}):
                    acc.add(n.split(".")[-1])
                    acc.add(n)
        return acc

    all_s8_types = sorted({t for lst in s8_types_by_sub for t in lst})
    types_named = all_s8_types          # every resource type §8 names
    global_names = names_of(all_s8_types)
    attr_candidates, fallback_used = [], []
    occurrences = {}
    excluded_cfg, excluded_meta = [], []
    scoped_present = {}
    for types_here, idents in zip(s8_types_by_sub, candidates_by_sub):
        scope = names_of(types_here) if types_here else None
        for ident in idents:
            if ident in META_ARGS:
                excluded_meta.append(ident)
                continue
            if ident in cfg_keys:
                # Reported rather than applied silently: this exclusion exists
                # because §8 backticks input keys too, and an input key that
                # shadowed a provider attribute would otherwise vanish from
                # the candidate set with no trace. (Derived: no input key is
                # snake_case today, so the branch is currently inert — which
                # is precisely why it has to announce itself.)
                excluded_cfg.append(ident)
                continue
            if ident not in attr_candidates:
                attr_candidates.append(ident)
            if scope is None:
                fallback_used.append(ident)
                scoped_present[ident] = ident in global_names
            else:
                here = ident in scope
                # OCCURRENCES ARE RECORDED, and the rescue is decided in a
                # SECOND PASS below. Deciding it inline made the report
                # order-dependent: it fired only when a LATER subsection found
                # a name absent after an earlier one found it present, so
                # `outbound_type` — absent in §8.3, present in §8.4 — produced
                # no line at all, and the only instance in the tree was
                # invisible to the very report written for it.
                occurrences.setdefault(ident, []).append(here)
                scoped_present[ident] = here or scoped_present.get(ident, False)
    attr_candidates.sort()
    # present overall, yet absent from at least one subsection that names it
    rescued = sorted(i for i, seen in occurrences.items()
                     if any(seen) and not all(seen))

    bad_types = [t for t in types_named
                 if t not in flat_by_kind["resource"] and t not in flat_by_kind["data"]]
    unrecorded, stale = [], []
    for t in attr_candidates:
        present = scoped_present.get(t, False)
        if present:
            if t in S8_DEVIATIONS:
                stale.append("%s is RECORDED as a deviation but IS present in the "
                             "pinned providers" % t)
            continue
        if t not in S8_DEVIATIONS:
            unrecorded.append(t)

    code_text = "\n".join(open(f, encoding="utf-8").read() for f in tf_files)
    for key, (successor, _why) in sorted(S8_DEVIATIONS.items()):
        # A KEY THAT IS PRESENT IS A PHANTOM ENTRY, checked here and not only
        # in the §8 loop above. That loop iterates §8's candidates, so it can
        # only catch a phantom whose key §8 happens to name — an entry for a
        # present attribute that §8 never mentions escaped BOTH loops, which a
        # mutation adding `"sku_tier"` proved by surviving. Checked from the
        # record's own side now, which is the side that can go stale.
        if scoped_present.get(key, False):
            stale.append("%s is RECORDED as a deviation but IS present in the "
                         "pinned providers for the types §8 names alongside it"
                         % key)
            continue
        # ... and an entry for something §8 does not name is not a §8
        # deviation at all, whatever else it may be.
        if key not in attr_candidates:
            stale.append("%s is RECORDED as an §8 deviation but §8 does not name it"
                         % key)
        if successor not in all_names:
            stale.append("%s -> %s: the successor is NOT in the pinned providers"
                         % (key, successor))
        elif not re.search(r'\b%s\b' % re.escape(successor), code_text):
            stale.append("%s -> %s: the successor is not used anywhere in the code"
                         % (key, successor))

    # ---- is the PARSER's dynamic-block handling alive? ---------------------
    # `dynamic` support was the subject of a blocking finding, and on a clean
    # tree it is STILL true-by-absence: removing just `"content"` from
    # `DYN_WRAPPERS` restores the exact old defect (the resolver skips
    # `content` as a meta-argument) and the sweep stays green. Only a code
    # mutation in the battery proved it. So it gets the same treatment as the
    # deprecation detector: a positive control the sweep carries itself.
    _fixture = (
        'resource "azurerm_kubernetes_cluster" "selftest" {\n'
        '  sku_tier = "Standard"\n'
        '  dynamic "api_server_access_profile" {\n'
        '    for_each = [1]\n'
        '    content {\n'
        '      virtual_network_integration_enabled = true\n'
        '    }\n'
        '  }\n'
        '  dynamic "monitor_metrics" {\n'
        '    for_each = []\n'
        '    content {}\n'
        '  }\n'
        '  local_account_disabled = true\n'
        '}\n')
    _fx = tempfile.NamedTemporaryFile("w", suffix=".tf", delete=False)
    try:
        _fx.write(_fixture)
        _fx.close()
        parsed = list(parse_blocks(_fx.name))
        if len(parsed) != 1:
            fail("the parser self-test read %d blocks from a one-block fixture."
                 % len(parsed))
        used = parsed[0][3]
        want_nested = ("api_server_access_profile",
                       "virtual_network_integration_enabled")
        if want_nested[0] not in used or want_nested[1] not in used[want_nested[0]]:
            fail("the parser did not resolve %s.%s from a `dynamic` block, so "
                 "attributes inside dynamic blocks are unverified — the exact "
                 "defect this control exists for." % want_nested)
        # ... and the single-line `content {}` must not swallow what follows it
        if "local_account_disabled" not in used:
            fail("the parser lost a top-level attribute that follows a "
                 "single-line `content {}` block — frames are not being "
                 "popped correctly.")
        print("parser self-test: resolved %s.%s through a dynamic block, and "
              "kept the attribute after a single-line block" % want_nested)
    finally:
        os.unlink(_fx.name)

    # ---- is the DEPRECATION DETECTOR alive? --------------------------------
    # "deprecated attributes in use: 0" is true-by-absence: the code uses none
    # today, so DISABLING the detector entirely changes nothing observable and
    # a mutation doing exactly that survived. The claim is only worth printing
    # if the detector is known to work, so it is exercised against a positive
    # the live schema supplies: one attribute the pinned providers really do
    # mark deprecated. If the providers ever carry none, the self-test says so
    # rather than passing silently — a detector with nothing to detect cannot
    # be called verified.
    # BOTH KINDS, because the detector has two halves. `flatten` computes
    # `deprecated` separately for attributes and for nested blocks, so a
    # mutation that disabled it for ATTRIBUTES alone survived: the self-test
    # happened to pick a deprecated BLOCK and passed on the half that still
    # worked. One probe per kind, and a missing kind is itself reported.
    known = {"attribute": None, "block": None}
    for kind in ("resource", "data"):
        for t, flat in sorted(flat_by_kind[kind].items()):
            for name, meta in sorted(flat.items()):
                if meta["deprecated"] and "." not in name and known[meta["kind"]] is None:
                    known[meta["kind"]] = (kind, t, name)
            if all(known.values()):
                break
        if all(known.values()):
            break
    for what, hit in sorted(known.items()):
        if hit is None:
            fail("the pinned providers mark no %s deprecated, so that half of "
                 "the deprecation detector cannot be shown to work. Treat "
                 "'deprecated attributes in use: 0' as unverified until this "
                 "is understood." % what)
        dkind, dtype, dname = hit
        probe_unknown, probe_dep = [], []
        resolve({dname: {}}, flat_by_kind[dkind][dtype],
                ["selftest:%s" % dtype], probe_unknown, probe_dep)
        if not probe_dep:
            fail("the deprecation detector did not flag the %s %s / %s, which "
                 "the pinned schema marks deprecated — so a deprecated %s in "
                 "the code would not be reported either."
                 % (what, dtype, dname, what))
        print("deprecation detector self-test (%s): flagged %s / %s"
              % (what, dtype, dname))

    # ---- report -----------------------------------------------------------
    print("blocks inspected: %d" % blocks)
    print("code attribute paths resolved: %d" % attr_paths)
    print("s8 tokens classified: %d" % len(tokens))
    print("  s8 resource types named: %d" % len(types_named))
    print("  s8 provider-attribute candidates: %d" % len(attr_candidates))
    print("recorded s8 deviations: %d" % len(S8_DEVIATIONS))
    # EXCLUSIONS ARE REPORTED, NOT SILENT. `cfg_keys` subtraction is inert
    # today (no input key is snake_case — derived), and an inert filter that
    # says nothing is how a future input key would quietly erase a same-named
    # §8 attribute from the candidate set.
    # BOTH input-contract exclusions are reported. The run used to print
    # "input-contract keys: 0" while 21 single words had in fact been dropped
    # by that very filter, so a reader was told no such exclusion happened.
    print("  candidates excluded as input-contract keys: %d%s"
          % (len(set(excluded_cfg)),
             (" (" + ", ".join(sorted(set(excluded_cfg))) + ")") if excluded_cfg else ""))
    print("  single-word tokens that are ALSO input-contract keys: %d%s"
          % (len(excluded_single_cfg),
             (" (" + ", ".join(sorted(excluded_single_cfg)) + ")")
             if excluded_single_cfg else ""))
    print("  candidates excluded as terraform meta-arguments: %d%s"
          % (len(set(excluded_meta)),
             (" (" + ", ".join(sorted(set(excluded_meta))) + ")") if excluded_meta else ""))
    print("  candidates excluded as filesystem paths: %d%s"
          % (len(excluded_path),
             (" (" + ", ".join(sorted(excluded_path)) + ")") if excluded_path else ""))
    # Labelled "tokens", not "names": the set is a SUPERSET of §8's
    # single-word attribute names, because it also catches prose and literal
    # values (`true`, `cilium`, `overlay`). Reporting the superset is the
    # honest choice — it names the bound without claiming every member is an
    # attribute.
    print("  §8 single-word tokens NOT looked up (bound, see the comment): %d%s"
          % (len(excluded_single),
             (" (" + ", ".join(sorted(excluded_single)) + ")") if excluded_single else ""))
    if rescued:
        # F6: presence is OR'd across subsections, so a name absent from its
        # own subsection's types passes if another subsection's types have it.
        # That is a legitimate cross-reference (§8.3's egress notes name the
        # cluster's `outbound_type`), but it makes the scoping weaker than it
        # reads, so it is printed like the no-types fallback.
        print("  present only via ANOTHER §8 subsection's types: %s"
              % ", ".join(sorted(set(rescued))))
    if fallback_used:
        print("  looked up against ALL §8 types (their subsection names none): %s"
              % ", ".join(sorted(set(fallback_used))))
    print("deprecated attributes in use: %d" % len(deprecated))
    for key, (successor, why) in sorted(S8_DEVIATIONS.items()):
        print("  §8 `%s` is absent from the pinned providers; code uses `%s`"
              % (key, successor))
        print("      %s" % why)

    problems = []
    if bad_types:
        problems.append("§8 names resource types absent from the pinned providers: "
                        + ", ".join(bad_types))
    if unknown:
        problems.append("config references names no pinned provider has:\n    "
                        + "\n    ".join(unknown))
    if deprecated:
        problems.append("config uses attributes the pinned providers mark DEPRECATED:\n    "
                        + "\n    ".join(deprecated))
    if unrecorded:
        problems.append("§8 names attributes absent from the pinned providers and NOT "
                        "recorded in S8_DEVIATIONS: " + ", ".join(sorted(unrecorded))
                        + "\n    Add each to S8_DEVIATIONS with the successor the code "
                          "uses, or correct §8.")
    if stale:
        problems.append("the §8 deviation record is stale:\n    " + "\n    ".join(stale))
    if problems:
        for p in problems:
            print("schema_verify: FAILED — " + p, file=sys.stderr)
        sys.exit(1)
    print("schema_verify: OK — every §8 attribute is present in the pinned "
          "providers or recorded as a deviation.")


if __name__ == "__main__":
    main()
