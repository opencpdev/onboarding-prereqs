#!/usr/bin/env bash
# =============================================================================
# tests/test_n04_ordering.sh — kubelet identity + role-assignment ORDERING (N-04, R-5).
#
# R-5 (PRD.md:368) names the two classic Terraform-on-AKS failures: kubelet
# identity wiring, and the Network-Contributor-role-assignment-before-cluster
# ordering. N-04's Acceptance is "test + live plan confirms shape/ordering".
#
# WHAT WAS ALREADY COVERED, AND WHAT WAS NOT. I-06 put the mechanism in place
# (`depends_on = [..., module.identity]` on the aks module, main.tf) and proved
# it once, BY HAND, with `terraform graph`. Nothing committed re-proved it: a
# grep of the whole tree found no `terraform graph` in any test, script or
# task, so deleting that `depends_on` broke nothing anywhere — the ordering had
# a one-time observation, not a regression guard. That is the gap this suite
# closes. The SHAPE half is different: `tests/root_dispatch.tftest.hcl`'s run
# `all_levels_enabled_produces_real_outputs` already asserts the cp<->kubelet
# pair through the module's `wiring` outputs on every `task test`, so this
# suite proves that guard is FALSIFIABLE rather than duplicating it.
#
# WHY A GRAPH AND NOT A `terraform test`. `depends_on` has no observable effect
# on a plan's VALUES — it orders operations. `terraform test` compares values,
# so it cannot see an ordering edge at all; that is exactly why the swap-style
# wiring assertions stayed green while this edge went unguarded. The dependency
# graph is the only artefact where the edge is visible offline.
#
# WHAT THE ORACLE ACTUALLY ASSERTS — a directed PATH, not an edge. `module.aks
# (expand) -> module.identity (close)` is the edge the `depends_on` creates, but
# on its own it says nothing about the role assignment: asserting it would be
# the "a word appears" shape this repo keeps finding. The claim R-5 makes is
# that the CLUSTER cannot be created before the ROLE ASSIGNMENT is effective,
# so the oracle is reachability from `azurerm_kubernetes_cluster.this` to
# `module.identity.azurerm_role_assignment.this` over the whole graph.
#
# The oracle is proven able to answer NO, three ways, because a reachability
# check that always says YES would pass the baseline and prove nothing:
#   * REVERSED (role assignment -> cluster) must be NO — terraform's edges are
#     directed, and an oracle blind to direction would be asserting the
#     OPPOSITE ordering while looking identical;
#   * an UNRELATED node (the bastion host) must be NO;
#   * and the mutant below must be NO.
#
# REPRODUCING THE OpenTofu OBSERVATIONS TAKES ONE EXTRA STEP, recorded because
# the next reader cannot repeat them otherwise. This suite picks `terraform`
# first (see the binary selection below), so nothing here exercises tofu; the
# tofu claims in `locals.tf` and in R-36's row are one-time manual
# observations. `tofu init` cannot resolve this tree offline — its providers
# come from `registry.opentofu.org` while the on-disk mirror is
# `registry.terraform.io` — so reproducing them needs a shim mirror that
# re-publishes the same provider directories under an `registry.opentofu.org`
# path in the CLI config. `tofu init` also cannot parse this tree with
# `tests/` present, for TWO reasons: `tests/access.tftest.hcl`'s
# instance-keyed `target =` addresses ("Resource instance address with keys
# is not allowed") and an unsupported argument in
# `tests/remote_dns.tftest.hcl`. Naming only the first was incomplete.
# All of it is pre-existing and belongs to N-06, whose row now carries it.
#
# OFFLINE, AND WITH NO CREDENTIALS. `terraform graph` refuses to run against
# the real project ("Backend initialization required") because the azurerm
# backend is not initialised here, so everything runs in a throwaway copy with
# `backend.tf` removed, `init -backend=false`, and a generated CLI config whose
# `filesystem_mirror` serves the already-downloaded pinned providers — the same
# technique `tests/schema_verify.py` uses for N-03, and the reason no mutation
# here can touch the real tree.
#
# THE BOUND THAT MATTERS MOST, AND WAS MISSING FROM THIS LIST FOR A ROUND:
# every verdict below is a statement about the CONFIGURATION, not about any
# particular input. `graph -type=plan` never evaluates `count` or `for_each`,
# so the graph is identical even for an input file that does not exist —
# measured: `-var input_file=inputs/does_not_exist.yaml` produces a
# byte-identical graph at rc=0. That is mostly a strength (no fixture can
# skew it), but it is also why an input-level defect — a `roleAssignments`
# list granting the wrong role, or an empty one — is INVISIBLE here and has to
# be guarded in `validation.tf` instead.
#
# NOT COVERED, AND NOT ROUNDED UP: the "live plan" half of N-04's Acceptance.
# That needs `az login` and a real subscription, which this environment does
# not have. `terraform plan` against the real providers is the only thing that
# can confirm the role assignment is EFFECTIVE (Azure RBAC propagation delay is
# the actual failure mode R-5 describes, and no offline artefact can show it).
# The row records this as unmet rather than claiming otherwise.
#
# CASES: 1-8 — see the banners below.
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

# PREREQUISITES ARE A HARD FAILURE, NOT A SKIP. Every other gate in this repo
# (validate, test, policy) already needs the pinned providers on disk, and a
# suite that skips its way to exit 0 is the M-02 false-green class: it would
# report success with the whole Acceptance unverified.
IAC=""
for b in terraform tofu; do command -v "$b" >/dev/null 2>&1 && { IAC="$b"; break; }; done
[ -n "$IAC" ] || die "neither terraform nor tofu is on PATH; no graph can be built."
MIRROR="$SELF_DIR/.terraform/providers"
[ -d "$MIRROR" ] || die "$MIRROR does not exist — run 'task install' so the pinned providers are on disk, then re-run."

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT INT TERM HUP

# ---- the reachability oracle, extracted once ------------------------------
# `terraform graph` emits `"A" -> "B"` meaning A depends on B, so a path from
# the cluster to the role assignment is the ordering claim.
cat > "$WORK/reach.py" <<'PYEOF'
import collections, re, sys
dot, src, dst = sys.argv[1], sys.argv[2], sys.argv[3]
adj = collections.defaultdict(set)
nodes = set()
for line in open(dot):
    m = re.match(r'\s*"([^"]+)"\s*->\s*"([^"]+)"', line)
    if m:
        adj[m.group(1)].add(m.group(2))
        nodes.update(m.groups())
starts = sorted(n for n in nodes if src in n)
if not starts:
    # A source that matches NOTHING would make every "no path" answer vacuous,
    # so it is reported as its own verdict rather than folded into NO.
    print("NOSRC 0")
    sys.exit(0)
seen, q = set(starts), list(starts)
while q:
    for t in adj[q.pop(0)]:
        if t not in seen:
            seen.add(t); q.append(t)
print("%s %d" % ("YES" if any(dst in n for n in seen) else "NO", len(seen)))
PYEOF

reach() { python3 "$WORK/reach.py" "$1" "$2" "$3"; }

# ---- which resources LIVE IN the resource group (R-36) --------------------
# DERIVED FROM SOURCE, never a hand-kept list: this is every resource whose OWN
# BODY sets `resource_group_name`, which is a narrower set than "every RG-scoped
# resource" — the phrase an earlier version of this comment used, and review was
# right that they are not the same thing. Measured: 20 `resource` blocks in the
# tree, 12 in this set. The 8 outside it are
# `module.network.azurerm_resource_group.this` (the RG itself),
# `terraform_data.naming` / `.validation` (not Azure resources at all),
# `module.access.azuread_conditional_access_policy.this` (tenant-scoped), and
# four azurerm resources that are parented BY ID rather than by RG name:
# `module.access.azurerm_role_assignment.aks_rbac` (cluster id),
# `module.identity.azurerm_role_assignment.this` (VNet id),
# `module.egress.azurerm_subnet_route_table_association.this` (subnet +
# route-table ids) and
# `module.remote_dns.azurerm_private_dns_resolver_inbound_endpoint.this`
# (resolver id). That last one IS RG-scoped in ARM and reaches the RG only
# through its parent — an incidental edge of exactly the kind this suite argues
# against elsewhere — so it is named here rather than left implicit.
#
# An earlier version of this comment also said "(azuread groups, the CA
# policy)"; there is NO `azuread_group` resource in this tree (the only azuread
# resource is the CA policy), so it cited a class that does not exist.
#
# A future resource that sets `resource_group_name` is covered the day it is
# written, which a literal list in this file could not do.
#
# THE GLOB IS `modules/*/*.tf`, NOT `modules/*/main.tf`. Review pointed out the
# narrower form: a resource added in `modules/x/other.tf` would have been
# invisible, and CASE 6 would still have reported PASS on a smaller set — a
# deriver that silently shrinks is worse than a literal list, because the
# literal list at least fails loudly when it goes stale. The coverage assertion
# below closes the remaining half — by comparing grep's hits against THIS
# function's own `--files` output. It previously re-implemented the glob in a
# shell `case` and was therefore unfalsifiable; that is why it now asks rather
# than re-states, and why a plant proves it can fail.
cat > "$WORK/rgscoped.py" <<'PYEOF'
import glob, re, sys
FILES = sorted(glob.glob("*.tf") + glob.glob("modules/*/*.tf"))
if "--files" in sys.argv[1:]:
    # The file list the coverage check compares against. It exists because the
    # check used to RE-IMPLEMENT this glob in a shell `case`, where `*` spans
    # `/` — so every path grep could return matched, `missed` was provably
    # always empty, and the assertion could not fail. Asking the deriver for
    # its own list is the only version that cannot drift from it.
    print("\n".join(FILES))
    sys.exit(0)
for path in FILES:
    m = re.match(r"modules/([^/]+)/", path)
    mod = ("module.%s." % m.group(1)) if m else ""
    src = open(path, encoding="utf-8").read().split("\n")
    i = 0
    while i < len(src):
        h = re.match(r'^resource\s+"([a-z0-9_]+)"\s+"([A-Za-z0-9_]+)"\s*\{', src[i])
        if not h:
            i += 1
            continue
        depth, body, j = 1, [], i + 1
        while j < len(src) and depth > 0:
            depth += src[j].count("{") - src[j].count("}")
            if depth > 0:
                body.append(src[j])
            j += 1
        if any(re.match(r'\s*resource_group_name\s*=', b) for b in body):
            print("%s%s.%s" % (mod, h.group(1), h.group(2)))
        i = j
PYEOF

# ---- one scratch copy, reused by every case -------------------------------
mkcopy() {
  local dest="$1"
  mkdir -p "$dest"
  # THE TIMESTAMP WARNING IS AN ERROR TO tar. This machine's clock runs BEHIND
  # the working tree's mtimes (sshfs host skew, ~20 minutes when measured), so
  # every copy emits "time stamp ... is N s in the future" — and GNU tar then
  # exits NONZERO with "Exiting with failure status due to previous errors".
  # A first version of this function checked tar's status and died on it, which
  # made the whole suite FATAL on a perfectly good copy. `--warning=no-timestamp`
  # silences that class ALONE, so a genuine tar error still shows in the log —
  # but MEASURED: suppressing the warning does NOT clear tar's error flag, and
  # it still exits nonzero with "Exiting with failure status due to previous
  # errors". So tar's status is unusable here in EITHER direction, which is
  # what makes the content check below the real gate rather than a belt.
  #
  # AND THE COPY IS VERIFIED BY ITS CONTENTS, not by an exit status. Every
  # verdict in this suite is read out of this copy, so a silently partial copy
  # would produce "no path" answers that look like findings. Naming the files
  # the cases actually need is the check that cannot be fooled by a tool's
  # idea of success — the same reason the rest of this repo waits on artefacts
  # rather than on statuses.
  tar -cf - --exclude='.terraform' --exclude='.terraform.tfstate*' \
      --warning=no-timestamp ./*.tf modules inputs tests .terraform.lock.hcl \
      2>"$WORK/tar.err" \
    | tar -xf - --warning=no-timestamp -C "$dest" 2>>"$WORK/tar.err" || true
  local missing=""
  for f in main.tf modules/aks/main.tf modules/identity/main.tf \
           tests/root_dispatch.tftest.hcl .terraform.lock.hcl; do
    [ -e "$dest/$f" ] || missing="$missing $f"
  done
  [ -z "$missing" ] || die "the scratch copy is missing:$missing (tar said: $(tail -2 "$WORK/tar.err"))"
  rm -f "$dest/backend.tf"
  cat > "$dest/cli.hcl" <<EOF
provider_installation {
  filesystem_mirror {
    path    = "$MIRROR"
    include = ["registry.terraform.io/*/*"]
  }
  direct { exclude = ["registry.terraform.io/*/*"] }
}
EOF
}
COPY="$WORK/copy"
mkcopy "$COPY"
export TF_CLI_CONFIG_FILE="$COPY/cli.hcl" TF_IN_AUTOMATION=1
( cd "$COPY" && "$IAC" init -backend=false -input=false ) >"$WORK/init.log" 2>&1 \
  || die "init -backend=false failed in the scratch copy: $(tail -5 "$WORK/init.log")"

graph() { ( cd "$COPY" && "$IAC" graph -type=plan ) >"$1" 2>"$1.err"; }

# ONE COPY, ONE `init`, RESTORED BETWEEN PLANTS. The honest justification is
# simply that four `init` runs and four trees are three more than this suite
# needs; it is not a memory fix, and the first version of this comment claimed
# it was.
#
# THE CLAIM THAT WAS WRONG, AND THEN THE CORRECTION WAS WRONG TOO. This
# paragraph first said `init` "materialises the pinned providers into each
# copy: ~630 MB apiece, so a single `task test` briefly consumed ~2.5 GB", and
# that this OOM-killed a gate run. False: with the `filesystem_mirror` this
# file configures, `init` writes SYMLINKS into `.terraform/providers` rather
# than copying providers, so the cost of a copy is MEGABYTES, not gigabytes.
# The "630 MB" had been read off the size of the PROJECT's own `.terraform`
# and attributed to the copies — a number taken from the wrong object.
#
# The replacement figures were then ALSO wrong, for the same reason one layer
# in: I measured a copy that omitted `tests/`, while `mkcopy` includes it, so
# the per-copy number described something this suite never builds. **No
# per-copy or total figure is quoted here any more.** Three wrong numbers in
# one paragraph is the point at which the honest move is to state only what
# the argument needs and what does not rot: `init` symlinks, so this is a
# megabyte-scale cost, and four `init` runs are three more than the suite
# needs. Anyone who wants the current number can measure it; nobody should
# trust a figure baked into a comment.
#
# A gate run WAS killed by the host's memory watchdog, twice, and that is not
# attributed to these copies: the evidenced cause is page cache after heavy
# provider I/O on a 3.9 GB box plus, on the first occasion only, two
# concurrent `task test` runs of my own.
#
# Only `main.tf` and `locals.tf` are ever planted, so only those are snapshot.
# `init` depends on `versions.tf` and the lock, which no plant touches, so one
# init is sound for every case.
mkdir -p "$WORK/pristine"
cp "$COPY/main.tf" "$COPY/locals.tf" "$WORK/pristine/"
restore() { cp "$WORK/pristine/main.tf" "$WORK/pristine/locals.tf" "$COPY/"; }

CLUSTER='azurerm_kubernetes_cluster.this'
ROLE='identity.azurerm_role_assignment.this'

# =============================================================================
# CASE 1 — THE HARNESS ITSELF. Every verdict below is read out of a graph built
# in a throwaway copy, so if the copy is not a faithful, buildable project then
# a missing path means "the copy is broken", not "the edge is gone". The mutant
# in CASE 3 is only evidence because this passes first.
# =============================================================================
graph "$WORK/base.dot"
check "the scratch copy produces a dependency graph" "$?"
edges="$(grep -cE '^\s*"[^"]+" -> "[^"]+"' "$WORK/base.dot" || true)"
[ "${edges:-0}" -gt 100 ] \
  && check "the graph is non-trivial ($edges edges), so an empty-graph false green cannot occur" 0 \
  || check "the graph is non-trivial (got ${edges:-0} edges), so an empty-graph false green cannot occur" 1
grep -q "$CLUSTER" "$WORK/base.dot" \
  && check "the cluster resource is present in the graph" 0 \
  || check "the cluster resource is present in the graph" 1
# WORDED NARROWLY ON PURPOSE. This is a CONFIGURATION-static presence check on
# a `for_each` resource, so it is true for ANY input — including
# `roleAssignments: []`, and including a list that grants the wrong role. An
# earlier version of this line said "the Network Contributor role assignment is
# present in the graph", which claimed a guarantee about the ROLE that nothing
# here or anywhere else in the repo enforces (see the header's NOT COVERED
# block). The role itself is now guarded by a precondition in validation.tf.
grep -q "$ROLE" "$WORK/base.dot" \
  && check "the role-assignment resource is present in the configuration" 0 \
  || check "the role-assignment resource is present in the configuration" 1

# =============================================================================
# CASE 2 — THE R-5 ORDERING CLAIM. A directed path from the cluster to the role
# assignment: the cluster cannot be created until the role assignment is done.
# =============================================================================
r="$(reach "$WORK/base.dot" "$CLUSTER" "$ROLE")"
[ "${r%% *}" = "YES" ] \
  && check "the cluster depends (transitively) on the VNet role assignment — R-5 ordering holds" 0 \
  || check "the cluster depends (transitively) on the VNet role assignment — R-5 ordering holds (got $r)" 1

# and the role assignment itself must wait for the UAMIs it assigns to
r="$(reach "$WORK/base.dot" "$ROLE" 'azurerm_user_assigned_identity')"
[ "${r%% *}" = "YES" ] \
  && check "the role assignment depends on the user-assigned identities" 0 \
  || check "the role assignment depends on the user-assigned identities (got $r)" 1

# =============================================================================
# CASE 3 — THE ORACLE CAN SAY NO. Three controls, because a reachability check
# that always answered YES would pass CASE 2 while proving nothing. The first
# two run against the SAME baseline graph, so they cannot be explained away by
# a broken mutant copy.
# =============================================================================
r="$(reach "$WORK/base.dot" "$ROLE" "$CLUSTER")"
[ "${r%% *}" = "NO" ] \
  && check "REVERSED (role assignment -> cluster) is NO — the oracle respects edge direction" 0 \
  || check "REVERSED (role assignment -> cluster) is NO — the oracle respects edge direction (got $r)" 1

r="$(reach "$WORK/base.dot" "$CLUSTER" 'azurerm_bastion_host')"
[ "${r%% *}" = "NO" ] \
  && check "an unrelated node (bastion host) is NOT reachable from the cluster" 0 \
  || check "an unrelated node (bastion host) is NOT reachable from the cluster (got $r)" 1

r="$(reach "$WORK/base.dot" 'no.such.resource.anywhere' "$ROLE")"
[ "${r%% *}" = "NOSRC" ] \
  && check "a source matching nothing reports NOSRC, so no verdict is vacuously NO" 0 \
  || check "a source matching nothing reports NOSRC, so no verdict is vacuously NO (got $r)" 1

# =============================================================================
# CASE 4 — THE MUTATION. Remove `module.identity` from the aks module's
# `depends_on` and the path must VANISH. This is what makes CASE 2 evidence
# about that line rather than about some other route through the graph, and it
# independently confirms main.tf's own comment: referencing the UAMI id OUTPUTS
# does not wait for the role assignment, because the role assignment is a
# sibling resource those outputs do not depend on.
#
# The mutant graph is separately required to be VALID. Without that assertion a
# mutation that made `graph` CRASH would produce an empty file, "no path" would
# be true, and the axis would report CAUGHT for entirely the wrong reason.
# =============================================================================
python3 - "$COPY/main.tf" <<'PYEOF'
import io, sys
f = sys.argv[1]
s = io.open(f, encoding="utf-8").read()
old = "depends_on = [terraform_data.validation, terraform_data.naming, module.identity]"
if s.count(old) != 1:
    sys.exit("plant: expected exactly one aks depends_on, found %d" % s.count(old))
io.open(f, "w", encoding="utf-8").write(
    s.replace(old, "depends_on = [terraform_data.validation, terraform_data.naming]"))
PYEOF
[ $? -eq 0 ] || die "could not plant the depends_on mutation"

graph "$WORK/mut.dot"
check "the mutant copy still produces a graph (so a crash cannot be read as 'no path')" "$?"
medges="$(grep -cE '^\s*"[^"]+" -> "[^"]+"' "$WORK/mut.dot" || true)"
[ "${medges:-0}" -gt 100 ] \
  && check "the mutant graph is non-trivial ($medges edges)" 0 \
  || check "the mutant graph is non-trivial (got ${medges:-0} edges)" 1

# THE MUTANT HAS MORE EDGES THAN THE BASELINE, WHICH LOOKS BACKWARDS AND IS NOT.
# Derived from the edge-set diff, not assumed: terraform TRANSITIVELY REDUCES
# the graph, so while the whole-module edge stands it prunes the individual
# `module.aks.var.<uami> -> module.identity.output.<uami>` reference edges as
# implied. Removing the depends_on drops exactly ONE edge
# (`module.aks (expand) -> module.identity (close)`) and makes SEVERAL
# reappear: the UAMI reference edges, the `terraform_data` ones the close node
# had implied, and a provider-close edge.
#
# NO COUNT AND NO MEMBER LIST IS QUOTED HERE, and that is the third attempt at
# this comment. It first said "four reappear", which review measured as seven;
# corrected to seven, review measured ELEVEN, because the fix for R-36 added
# reference edges of its own. The number is a function of the whole of main.tf
# and moves whenever anything is rewired, so any figure written here is stale
# on arrival — a partial enumeration reads exactly like a wrong one. The ONE
# removed edge is asserted below (that part is stable and is the claim that
# matters); the additions are printed for the reader AFTER the edge sets exist.
#
# THIS IS ALSO THE PROOF OF main.tf's OWN COMMENT. The mutant still contains
# the UAMI reference edges and still has NO path to the role assignment, which
# is precisely the claim that referencing the id OUTPUTS does not order against
# a SIBLING resource of those outputs. Asserted rather than left as prose,
# because it is the reason the depends_on cannot be replaced by a reference.
grep -q 'module.aks.var.kubelet_uami_id (expand)" -> "\[root\] module.identity.output.kubelet_uami_id' "$WORK/mut.dot" \
  && check "the mutant STILL references the kubelet UAMI output (so the reference is not what was removed)" 0 \
  || check "the mutant STILL references the kubelet UAMI output (so the reference is not what was removed)" 1
grep -q 'module.aks (expand)" -> "\[root\] module.identity (close)' "$WORK/base.dot" \
  && check "the baseline carries the whole-module edge the depends_on creates" 0 \
  || check "the baseline carries the whole-module edge the depends_on creates" 1
grep -q 'module.aks (expand)" -> "\[root\] module.identity (close)' "$WORK/mut.dot" \
  && check "the mutant does NOT carry that edge" 1 \
  || check "the mutant does NOT carry that edge" 0

r="$(reach "$WORK/mut.dot" "$CLUSTER" "$ROLE")"
[ "${r%% *}" = "NO" ] \
  && check "without 'module.identity' in depends_on the ordering path is GONE — the line is the sole cause" 0 \
  || check "without 'module.identity' in depends_on the ordering path is GONE — the line is the sole cause (got $r)" 1

# THE REMOVED EDGE SET IS ASSERTED DIRECTLY, not inferred from a node count.
# This assertion's description used to say "so only the identity edge was
# removed" while the condition only checked that the cluster still reached more
# than 50 nodes. The claim was TRUE — measured — but nothing tested it, which
# is the "comments are claims held to the same standard as code" rule applied
# to an assertion's own label. Now the edge sets are differenced: exactly one
# edge may disappear, and it must be that one. `LC_ALL=C` because `comm`
# requires both inputs in the same collation and a locale-sorted pair silently
# reports garbage (it warns, but on stderr, and nothing here would read it).
# ESCAPE-AWARE, because node names contain escaped quotes:
# `provider[\"registry.terraform.io/hashicorp/azurerm\"] (close)` was mangled
# by a `"[^"]+"` pattern into `"] (close)"`, and `sort -u` then collapsed
# distinct provider edges into one — so a removed provider edge could have
# been masked in the `comm` below. Found by review; the python here parses the
# quoting properly rather than approximating it with a character class.
for pair in base mut; do
  LC_ALL=C python3 - "$WORK/$pair.dot" <<'PYEOF' | LC_ALL=C sort -u > "$WORK/$pair.edges"
import re, sys
Q = r'"((?:[^"\\]|\\.)*)"'
for line in open(sys.argv[1]):
    m = re.search(Q + r'\s*->\s*' + Q, line)
    if m:
        print('"%s" -> "%s"' % m.groups())
PYEOF
done
LC_ALL=C comm -23 "$WORK/base.edges" "$WORK/mut.edges" > "$WORK/removed.edges"
removed_n="$(wc -l < "$WORK/removed.edges" | tr -d ' ')"
# PRINTED HERE, BELOW THE DIFF, because it could not print where it used to be:
# the banner sat ABOVE the block that builds these files, so it announced a list
# and emitted nothing — and two comments plus the tracker row claimed "the suite
# prints the delta". Found by review reading the actual output. That sentence has
# now been wrong in four successive revisions, which is why the FIGURES are gone
# from it entirely and only this live listing remains.
echo "  (edges the depends_on mutation ADDS back, for the reader:)"
LC_ALL=C comm -13 "$WORK/base.edges" "$WORK/mut.edges" | sed 's/^/     /'
[ "$removed_n" -eq 1 ] \
  && check "removing the depends_on drops exactly ONE edge" 0 \
  || check "removing the depends_on drops exactly ONE edge (dropped $removed_n)" 1
grep -q 'module.aks (expand)" -> "\[root\] module.identity (close)' "$WORK/removed.edges" \
  && check "and the dropped edge is the module.aks -> module.identity one" 0 \
  || check "and the dropped edge is the module.aks -> module.identity one" 1
[ "${r##* }" -gt 50 ] \
  && check "the mutant cluster still reaches ${r##* } nodes, so the NO above is not a disconnection artefact" 0 \
  || check "the mutant cluster still reaches ${r##* } nodes, so the NO above is not a disconnection artefact" 1

# =============================================================================
# CASE 5 — THE SHAPE HALF IS FALSIFIABLE. `root_dispatch.tftest.hcl`'s run
# `all_levels_enabled_produces_real_outputs` asserts the cp<->kubelet pair via
# the aks module's `wiring` outputs. This does not duplicate it; it swaps the
# two root passthroughs in main.tf and requires that run to FAIL — and requires
# the un-swapped copy to PASS first, so a broken copy cannot be mistaken for a
# working guard. Exactly one run must fail: a swap that broke everything would
# not show that THIS assertion is the detector.
# =============================================================================
restore
( cd "$COPY" && "$IAC" test -filter=tests/root_dispatch.tftest.hcl ) >"$WORK/shape_base.log" 2>&1
sbase=$?
check "the un-swapped shape copy passes root_dispatch (the baseline this axis needs)" "$sbase"
base_pass="$(grep -oE '[0-9]+ passed' "$WORK/shape_base.log" | tail -1 | cut -d' ' -f1)"

python3 - "$COPY/main.tf" <<'PYEOF'
import io, sys
f = sys.argv[1]
s = io.open(f, encoding="utf-8").read()
a = ("  control_plane_uami_id  = try(module.identity[0].cp_uami_id, null)\n"
     "  kubelet_uami_id        = try(module.identity[0].kubelet_uami_id, null)")
b = ("  control_plane_uami_id  = try(module.identity[0].kubelet_uami_id, null)\n"
     "  kubelet_uami_id        = try(module.identity[0].cp_uami_id, null)")
if s.count(a) != 1:
    sys.exit("plant: expected exactly one cp/kubelet passthrough pair, found %d" % s.count(a))
io.open(f, "w", encoding="utf-8").write(s.replace(a, b))
PYEOF
[ $? -eq 0 ] || die "could not plant the cp<->kubelet swap"

( cd "$COPY" && "$IAC" test -filter=tests/root_dispatch.tftest.hcl ) >"$WORK/shape_swap.log" 2>&1
sswap=$?
[ "$sswap" -ne 0 ] \
  && check "a cp<->kubelet UAMI swap FAILS root_dispatch — the DL-4/R-5 shape guard is falsifiable" 0 \
  || check "a cp<->kubelet UAMI swap FAILS root_dispatch — the DL-4/R-5 shape guard is falsifiable" 1

out="$(cat "$WORK/shape_swap.log")"
has "$out" "aks module wiring" \
  && check "the failure is the aks wiring assertion, not some unrelated breakage" 0 \
  || check "the failure is the aks wiring assertion, not some unrelated breakage" 1

swap_fail="$(grep -oE '[0-9]+ failed' "$WORK/shape_swap.log" | tail -1 | cut -d' ' -f1)"
[ "${swap_fail:-0}" -eq 1 ] \
  && check "exactly one run fails under the swap, so that assertion is the sole detector" 0 \
  || check "exactly one run fails under the swap, so that assertion is the sole detector (got ${swap_fail:-0})" 1

swap_pass="$(grep -oE '[0-9]+ passed' "$WORK/shape_swap.log" | tail -1 | cut -d' ' -f1)"
[ -n "${base_pass:-}" ] && [ "${swap_pass:-0}" -eq $((base_pass - 1)) ] \
  && check "the swap moved exactly one run from passed to failed ($base_pass -> $swap_pass)" 0 \
  || check "the swap moved exactly one run from passed to failed (${base_pass:-?} -> ${swap_pass:-?})" 1

# =============================================================================
# CASE 6 — R-36: EVERY RESOURCE MUST BE ORDERED AFTER THE RESOURCE GROUP IT
# LIVES IN. This row is owned by N-04 (see
# reviewer-agent-first-synthesis-items-tracker.md), and its Acceptance asks for
# exactly this: "pass the RG NAME as a module output rather than an input
# string, which creates the edge the type system currently hides, and prove it
# with a plan-order assertion."
#
# The hazard: `azurerm_resource_group.this` is created inside modules/network,
# while the other modules receive `resource_group_name` as a plain STRING from
# `local.config.resourceGroup`. A string carries no dependency, so a resource
# using nothing but that string has no path to the RG and terraform may create
# it first — `ResourceGroupNotFound` on an ordinary apply.
#
# MEASURED BEFORE THE FIX, and wider than R-36's row recorded (it named the two
# identity UAMIs as "the clearest case"): FIVE resources had no path —
# module.identity's two UAMIs, module.bastion.azurerm_public_ip.this,
# module.egress.azurerm_public_ip.firewall and module.egress
# .azurerm_route_table.this. The rest — EXCEPT modules/network's own vnet and
# subnet, which set `resource_group_name = azurerm_resource_group.this.name`
# and so have a DIRECT edge — were ordered only INCIDENTALLY, via an
# unrelated reference (a subnet id, a route table), which is why this asserts
# every RG-scoped resource rather than only the ones known to have been broken:
# an incidental edge disappears the moment that unrelated argument changes.
#
# NOT reproduced against Azure (no credentials), so this is a graph-order
# claim, exactly as R-36's row states of itself.
# =============================================================================
# RESTORE FIRST. CASE 5's swap left `main.tf` planted, and this case DERIVES
# from the copy's source — so without this line the derivation reads mutated
# bytes. Harmless for the swap (it rewrites two module-arg lines and the deriver
# parses `resource` blocks, so the node set is identical), but review flagged it
# as precisely the silent-wrong-bytes path the one-copy refactor risks: a future
# plant touching a resource block or a `resource_group_name` line would make
# this case derive from a mutant and still report PASS.
restore
rg_total=0
for node in $( cd "$COPY" && python3 "$WORK/rgscoped.py" ); do
  # NO SKIP FOR THE RG ITSELF IS NEEDED, and the line that used to be here was
  # dead: an `azurerm_resource_group` body sets `name`, not
  # `resource_group_name`, so it is never in the derived set — which is why
  # `rg_total` prints 12 rather than 11. Removed rather than left as a
  # reassuring no-op.
  rg_total=$((rg_total + 1))
  r="$(reach "$WORK/base.dot" "$node" 'azurerm_resource_group.this')"
  [ "${r%% *}" = "YES" ] \
    && check "$node is ordered after the resource group it lives in" 0 \
    || check "$node is ordered after the resource group it lives in (got ${r%% *})" 1
done
# THE DERIVER'S REACH IS ASSERTED, not assumed. `rg_total > 8` was the only
# guard here for a round, and review was right that three resources could drop
# out of the derived set with CASE 6 still green. THREE assertions now close
# that, on three different axes, and the bound is stated rather than implied
# because two earlier versions of this paragraph overstated it:
#   * FILE axis — every file mentioning `resource_group_name` must be one the
#     deriver actually READS, compared against its own `--files` output, with a
#     planted nested file proving the comparison can fail;
#   * MEMBERSHIP — three named members (both identity UAMIs and the aks
#     cluster) must be present. An earlier version of this comment said "the
#     two identity UAMIs" while the loop asserts three, which R-36's row had
#     right and the suite did not;
#   * SIZE — an equality against an independent `grep`, which is what actually
#     catches a block-parse shrink. The previous `> 8` floor did not: review
#     measured a 3-member drop passing all three of the then-current guards.
# GROWTH is self-guarding and needs no assertion: a spurious member has no
# graph node, so `reach.py` answers `NOSRC` and the per-node verdict goes red.
#
# WHAT THE SIZE EQUALITY CANNOT SEE, measured by review and recorded here so
# nobody re-derives it as a gap: making the parser's depth counter decrement
# only on lines that are exactly `}` produces a BYTE-IDENTICAL 12-member set.
# That is a true EQUIVALENT MUTANT on this axis — the sets were diffed — not an
# untested hole, and under R-30 it must not be counted as "tested" either.
#
# AND THE MEMBERSHIP AXIS IS NEARLY SUBSUMED, stated because the list above
# reads as three co-equal guards and is not: a total collapse is caught by the
# equality (0 != 12) and any spurious member by `NOSRC`, so the must-contain
# loop's marginal contribution is small. It can still fail — a drop of exactly
# one named member alongside a compensating parser change would reach it — so
# it is not hollow, but it is the weakest of the three and should not be relied
# on as if it were the strongest.
# THE COVERAGE CHECK, REBUILT — the first version was UNFALSIFIABLE and two
# comments claimed it guarded the deriver. It re-implemented the deriver's glob
# as a shell `case` pattern `modules/*/*.tf|*.tf`, and in `case` a `*` spans
# `/`: `modules/a/b/c/d.tf`, `tests/fixture.tf` and `policy/x.tf` all matched,
# so `missed` could never be non-empty and the assertion could not fail.
# Demonstrated before the rewrite. Now the deriver is ASKED for its file list
# (`--files`) and every grep hit must be a member, so the two can never drift.
coverage_misses() {
  local list f out=""
  list="$( cd "$COPY" && python3 "$WORK/rgscoped.py" --files )"
  for f in $( cd "$COPY" && grep -rl 'resource_group_name' --include='*.tf' . 2>/dev/null | sed 's|^\./||' ); do
    printf '%s\n' "$list" | grep -qxF "$f" || out="$out $f"
  done
  printf '%s' "$out"
}
missed="$(coverage_misses)"
[ -z "$missed" ] \
  && check "every file mentioning resource_group_name is one the deriver reads" 0 \
  || check "every file mentioning resource_group_name is one the deriver reads (missed:$missed)" 1

# AND THE CHECK IS PROVEN ABLE TO FAIL, in the suite rather than by hand once:
# a nested module file is exactly what the old `case` could not see. Terraform
# does not load `modules/aks/nested/`, so this plant cannot disturb any graph;
# it is removed immediately either way.
mkdir -p "$COPY/modules/aks/nested"
printf 'resource "azurerm_x" "y" {\n  resource_group_name = "z"\n}\n' \
  > "$COPY/modules/aks/nested/deep.tf"
planted_missed="$(coverage_misses)"
rm -rf "$COPY/modules/aks/nested"
case "$planted_missed" in
  *modules/aks/nested/deep.tf*)
    check "a nested .tf setting resource_group_name IS reported as unreachable (the check can fail)" 0 ;;
  *)
    check "a nested .tf setting resource_group_name IS reported as unreachable (the check can fail)" 1 ;;
esac
[ -z "$(coverage_misses)" ] \
  && check "and the copy is clean again once the plant is removed" 0 \
  || check "and the copy is clean again once the plant is removed" 1
derived_list="$( cd "$COPY" && python3 "$WORK/rgscoped.py" )"
for must in module.identity.azurerm_user_assigned_identity.control_plane \
            module.identity.azurerm_user_assigned_identity.kubelet \
            module.aks.azurerm_kubernetes_cluster.this; do
  case "$derived_list" in
    *"$must"*) check "the derived set contains $must" 0 ;;
    *) check "the derived set contains $must" 1 ;;
  esac
done
# AN EQUALITY AGAINST AN INDEPENDENT ORACLE, not a floor. `rg_total > 8` stood
# here against a true 12, and review measured what that slack permitted: a
# deriver that silently dropped `azurerm_route_table`, `azurerm_route` and
# `azurerm_bastion_host` yields 9 — past the floor, past the must-contain loop
# (none of those three is named in it), and past the file-coverage check (a
# block-parse shrink does not change the FILE list). So the block-parse axis
# had no guard at all while the comment above claimed a shrink "fails here on
# both counts".
#
# `grep` over `modules/*/main.tf` counts ASSIGNMENT LINES and knows nothing
# about the block parser, which is what makes it independent: it is 12 today
# and the deriver is 12, so any parser regression breaks the equality. The
# scoping matters and is derived — over the deriver's full glob the same
# pattern counts 23, because the root module blocks and the modules' `wiring`
# outputs also assign the key.
#
# A MISMATCH IS NOT ALWAYS A PARSER BUG, and the message says so: moving an
# RG-scoped resource out of a module's `main.tf` would also break it. That is
# a tripwire worth having — the two oracles disagreeing is exactly when
# somebody should look — but it must not be read as "the parser is broken".
rg_independent="$( cd "$COPY" && grep -cE '^[[:space:]]+resource_group_name[[:space:]]*=' modules/*/main.tf 2>/dev/null | awk -F: '{s+=$2} END{print s+0}' )"
[ "$rg_total" -eq "${rg_independent:-0}" ] \
  && check "the derived set size ($rg_total) equals an independent grep of modules/*/main.tf" 0 \
  || check "the derived set size ($rg_total) equals an independent grep of modules/*/main.tf (grep says ${rg_independent:-0}. Three causes, in likelihood order: the block parser regressed; an RG-scoped resource was ADDED in the root or in a modules/*/other.tf, which the deriver reads and this oracle does not; or a resource_group_name assignment appeared in a non-resource block of a module main.tf. Only the first is a defect)" 1

# =============================================================================
# CASE 7 — AND THE R-36 FIX IS THE SOLE CAUSE OF CASE 6. `local.rg_name`
# (locals.tf) reads the RG name out of module.network's OUTPUT instead of the
# YAML string. Reverting that ONE line to `local.config.resourceGroup` must put
# the identity UAMIs back to having no path.
#
# The two identity UAMIs are asserted BY NAME rather than the whole five-member
# set that was measured broken, and the difference is deliberate: they are
# R-36's named case. An earlier version of this comment called them "the only
# RG-scoped resources in this tree that reference nothing but the RG name and
# the location" — measurably false, and contradicted by CASE 6's own exclusion
# list above: FIVE have that shape (both UAMIs, `module.bastion`'s public IP,
# and `module.egress`'s firewall public IP and route table), which is exactly
# the five CASE 7's own listing prints. The other three had NO path either — they are
# three of the five CASE 7 prints. The two UAMIs are asserted because they are
# R-36's NAMED case, not because they are structurally safer: review pointed
# out that all five reference nothing but `var`s (the two public IPs also
# carry literal `allocation_method`/`sku`, which create no edges), so
# `modules/identity`
# is equally exposed to gaining an incidental edge, and an earlier version of
# this sentence implied an asymmetry it never derived. What IS true is that a
# five-member assertion would fail whenever ANY of the three gains an edge for
# an unrelated reason, which is a failure that is not a regression. An
# earlier version of this sentence said they "were ordered incidentally
# before" and could be so "again"; both were false, and contradicted by CASE
# 6's exclusion list above.
#
# NO LINE DISTANCES ARE CITED HERE, and the reason is that two were and both
# were wrong: "76 lines up" measured 84, and "a few lines up" was ~78. A line
# offset cannot survive an edit anywhere above it, so it is stale the moment
# anyone touches this file — the same property that makes a self-describing
# count unreliable, applied to a pointer instead of a total. Cases have names;
# those are what to cite. Review predicted this paragraph would be where the
# next underived number landed, three rewrites running, and it was right every
# time. The full NO-path list is printed for the reader instead of asserted.
# =============================================================================
restore
python3 - "$COPY/locals.tf" <<'PYEOF'
import io, sys
f = sys.argv[1]
s = io.open(f, encoding="utf-8").read()
old = "  rg_name = length(module.network) > 0 ? module.network[0].rg_name : local.config.resourceGroup"
if s.count(old) != 1:
    sys.exit("plant: expected exactly one rg_name definition, found %d" % s.count(old))
io.open(f, "w", encoding="utf-8").write(s.replace(old, "  rg_name = local.config.resourceGroup"))
PYEOF
[ $? -eq 0 ] || die "could not plant the rg_name mutation"
( cd "$COPY" && "$IAC" graph -type=plan ) >"$WORK/rgmut.dot" 2>/dev/null
check "the rg_name mutant still produces a graph" "$?"

echo "  (rg_name mutant, resources with NO path to the RG:)"
for node in $( cd "$COPY" && python3 "$WORK/rgscoped.py" ); do
  rr="$(reach "$WORK/rgmut.dot" "$node" 'azurerm_resource_group.this')"
  [ "${rr%% *}" = "YES" ] || echo "     $node"
done
for uami in control_plane kubelet; do
  rr="$(reach "$WORK/rgmut.dot" "module.identity.azurerm_user_assigned_identity.$uami" 'azurerm_resource_group.this')"
  [ "${rr%% *}" = "NO" ] \
    && check "reverting local.rg_name to the YAML string un-orders the $uami UAMI — the local is the cause" 0 \
    || check "reverting local.rg_name to the YAML string un-orders the $uami UAMI — the local is the cause (got ${rr%% *})" 1
done

# =============================================================================
# CASE 8 — A DANGLING MODULE-OUTPUT REFERENCE MUST FAIL A GATE. This case
# exists because the first version of the R-36 fix was INERT and every gate in
# the repo said it was fine.
#
# It read `try(module.network[0].resource_group_name, local.config.resourceGroup)`
# — and `resource_group_name` is not an output of modules/network (it declares
# `rg_name`). `try()` swallowed the Unsupported-attribute error, so the
# fallback was the only branch ever taken, every module kept receiving the
# plain string, and four places claimed the fix worked.
#
# WHAT MAKES THIS WORTH A CASE RATHER THAN A COMMENT: the obvious guards do
# not work. Measured under BOTH binaries — `terraform validate` and
# `tofu validate` accept a bogus output name here and report "Success", and
# `graph -type=plan` emits a byte-identical edge for the right name and a
# wrong one (`local.rg_name (expand) -> module.network (close)` either way).
# So CASES 1-7, which read the graph, are blind to this by construction, and a
# review suggestion to assert the edge TARGET would not have discriminated
# either. Only EVALUATION sees it.
#
# The baseline half is not optional: if the copy could not pass the native
# suite for some unrelated reason, the planted failure would prove nothing.
# =============================================================================
restore
( cd "$COPY" && "$IAC" test -filter=tests/validation.tftest.hcl ) >"$WORK/dangle_base.log" 2>&1
check "the un-planted copy passes the native validation suite (CASE 8's baseline)" "$?"

python3 - "$COPY/locals.tf" <<'PYEOF'
import io, sys
f = sys.argv[1]
s = io.open(f, encoding="utf-8").read()
old = "module.network[0].rg_name"
if s.count(old) != 1:
    sys.exit("plant: expected exactly one module.network output reference, found %d" % s.count(old))
io.open(f, "w", encoding="utf-8").write(s.replace(old, "module.network[0].resource_group_name"))
PYEOF
[ $? -eq 0 ] || die "could not plant the dangling output reference"

( cd "$COPY" && "$IAC" validate ) >"$WORK/dangle_validate.log" 2>&1
vrc=$?
[ "$vrc" -eq 0 ] \
  && check "validate does NOT catch a dangling module-output reference (recorded, not desired)" 0 \
  || check "validate does NOT catch a dangling module-output reference (recorded, not desired) — it now exits $vrc, so this note is stale" 1

( cd "$COPY" && "$IAC" test -filter=tests/validation.tftest.hcl ) >"$WORK/dangle_test.log" 2>&1
[ "$?" -ne 0 ] \
  && check "a dangling module-output reference FAILS the native suite — task test is the gate that protects local.rg_name" 0 \
  || check "a dangling module-output reference FAILS the native suite — task test is the gate that protects local.rg_name" 1
out="$(cat "$WORK/dangle_test.log")"
has "$out" "Unsupported attribute" \
  && check "and it fails for the RIGHT reason (Unsupported attribute), not some unrelated breakage" 0 \
  || check "and it fails for the RIGHT reason (Unsupported attribute), not some unrelated breakage" 1

echo
echo "test_n04_ordering: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
