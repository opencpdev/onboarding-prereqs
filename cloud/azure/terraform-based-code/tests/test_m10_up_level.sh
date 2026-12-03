#!/usr/bin/env bash
# =============================================================================
# tests/test_m10_up_level.sh — the `up:<level>` targeted tasks (M-10, PRD §10 U5).
#
# WHAT M-10 ADDS, and why it is the smallest surface with the largest blast
# radius so far: `terraform apply -target=...` applies PART of the graph. Every
# other apply route in this repo applies the whole thing, so the safety story
# has been "the plan you reviewed is what runs". Targeting keeps that, but adds
# a way to converge only some of it — which is why this suite spends most of its
# assertions on (a) the level actually reaching `-target`, (b) the task never
# applying by itself, and (c) the caveat being visible.
#
# WHAT THIS SUITE ANCHORS, AND WHAT IT CANNOT. Two things are derived from
# main.tf rather than typed: the level SET (its `module "<name>"` blocks, which
# must equal the script's LEVEL_ORDER) and the ORDER's graph constraints (every
# inter-module reference must run forwards in that list). Before the first,
# renaming `module "bastion"` to `module "jumpbox"` left the suite green while
# `task up:bastion` reported a never-built level as "already converged"; before
# the second, reordering all three texts to put aks ahead of identity passed
# everything, against main.tf's own `depends_on`.
#
# THE "Creates:" ENUMERATIONS ARE MACHINE-CHECKED, after an argument I lost.
# Each `up:<level>` description opens with an enumeration of its module's
# resources, and review found FOUR of them wrong across three rounds: network
# named non-existent NSGs and routes and omitted the resource group; egress
# named a NAT gateway that does not exist; bastion named a jump host PRD NG5
# rules out, then overstated an API-server tunnel PRD R-1 says is not
# provisioned here; remote_dns omitted the inbound endpoint.
#
# I first left them to review, arguing that pinning prose either over-fits the
# wording or degenerates into a count nobody reads. Review rejected that
# dichotomy and offered a third shape, which was right: the defects were all
# claims about WHICH RESOURCES A LEVEL CREATES, so three derived rules cover
# them without ever dictating wording — every level must name each resource it
# creates, must not name one another level creates (bar a short list of
# justified REFERENCES, e.g. identity's role assignment is scoped to the VNet),
# and must not name one nothing in the tree creates. Measured: all four
# historical resource-NAMING defects are now caught, and both tables are
# rot-proofed by
# asserting each entry against the module's real `resource` blocks.
#
# SCOPED TO THE Creates: PARAGRAPH, and that scoping had to be earned. The
# first version read only the paragraph's FIRST PHYSICAL LINE, which review
# defeated by putting `a NAT gateway` on a continuation line — the historical
# defect moved down one line, suite still green. It now reads the whole
# paragraph up to the blank line and collapses the fold, and the seven
# descriptions were restructured so that paragraph is a PURE enumeration: the
# ordering rationale, the "explicitly not a jumpbox", the R-1 note and the
# historical asides all moved into paragraphs of their own. A level may still
# say what it is not; it just says it somewhere the enumeration check does not
# read.
#
# WHAT THESE RULES ACTUALLY PROVE, stated narrowly because every broader
# version of this sentence has been falsified by review. Inside the `Creates:`
# paragraph, and there only: every noun the level's own module justifies is
# present; no noun another module's resources justify is present; and none of
# the five curated ABSENT_NOUNS is offered. That is all. FOUR bounds apply. Three are
# measured live escapes and are listed here; the FOURTH narrows what the
# absent-noun rule proves and is stated where that rule is implemented,
# because it is a property of that grep rather than of the rule set:
#
# It was FIVE for one round and SIX for part of another: two suffix-based
# attempts to strip the module-path citation each left a different level
# blind. Removing the path STRING instead closed both, which is why the count
# went DOWN — worth recording, because a bound list that only ever grows is
# a list nobody is closing.
#
#   * NEGATION. The matching is substring-based, not semantic, so
#     `Creates: the RESOURCE GROUP and the VNet, but NOT its subnets` is green
#     while being false — it names no foreign noun, omits no owned noun
#     textually, and offers nothing absent. Closing it means parsing English.
#   * UNLISTED NON-EXISTENT RESOURCES. "must not name one nothing in the tree
#     creates" is implemented as a five-entry blocklist of mistakes already
#     made, not as a general rule: `an Application Gateway, a private endpoint`
#     in egress's enumeration passes, because no module creates either and
#     neither is listed. The blocklist catches repeats, not novelties.
#   * OTHER PARAGRAPHS. Only the enumeration is read, which is what lets a
#     level legitimately say what it is NOT — and equally lets a positive
#     creation claim outside that paragraph through: adding "It also provisions
#     a NAT gateway and an NSG" to a later paragraph of up:egress is green.
#
# So this machinery narrows a recurring class; it does not police the prose.
# The four historical defects it does catch were all resource-NAMING errors
# inside the enumeration — including the jump-host half of the bastion defect
# but NOT its second half, the overstated API-server tunnel, which is prose
# these rules cannot reach.
#
# WHAT IS STILL UNFALSIFIABLE HERE is one Azure-semantics constraint:
# egress-before-aks, because under userDefinedRouting the route table must be
# associated with the node subnet before cluster creation, and nothing in the
# module graph expresses that. No stub can test it. An earlier version of this
# header listed a second such constraint (the resource group) — that was wrong;
# the graph does reach the RG transitively through module.network.
#
# `deps:` IS DELIBERATELY NOT USED FOR ORDERING, and the Tracker row's wording
# ("with `deps:` order") cannot be taken literally. MEASURED on go-task 3.52.0:
# `deps: [a, b]` runs a and b in PARALLEL — in a fixture where the first dep
# sleeps and the second does not, the second completes FIRST, so listing order
# is not execution order. (No exact string is quoted: with several parallel deps
# the finishing order among the fast ones is nondeterministic, and an earlier
# version of this comment quoted one observed run as if it were the result.) Two
# consequences, either of which is disqualifying: the levels have hard ordering
# requirements (Network Contributor on the VNet BEFORE the cluster is a
# CLAUDE.md hard rule with an explicit depends_on), and PRD B5 is a
# single-writer model where two concurrent applies would contend for the same
# blob lease. Sequential `cmds: - task:` is measured to preserve order ("A B C")
# and is what `up:incremental` uses.
#
# CASES: 1-14 — see the banners below; check_refs.py asserts the banners equal
# this declared set.
# =============================================================================
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

pass=0
fail=0
skipped=0
check() {
  local desc="$1" result="$2"
  if [ "$result" -eq 0 ]; then echo "PASS: $desc"; pass=$((pass + 1))
  else echo "FAIL: $desc"; fail=$((fail + 1)); fi
}
skip_check() { skipped=$((skipped + 1)); echo "SKIP: $1"; }
die() { echo "FATAL: $*" >&2; exit 99; }

has() { [[ $1 == *"$2"* ]]; }
file_has() {
  local c=''
  [ -r "$1" ] || die "file_has: cannot read '$1'"
  IFS= read -r -d '' 2>/dev/null c < "$1"
  [[ $c == *"$2"* ]]
}

# ---- a minimal scratch project ----------------------------------------------
# scratch_project <dir> <init: yes|providers|no> <confirmDestroy: true|false>
scratch_project() {
  local d="$1" init="$2" cd_="$3"
  rm -rf "$d"; mkdir -p "$d/scripts" "$d/inputs"
  for s in refresh.sh destroy.sh up.sh up_level.sh; do
    [ -f "$SELF_DIR/scripts/$s" ] && cp "$SELF_DIR/scripts/$s" "$d/scripts/$s"
  done
  printf 'terraform {\n  required_version = ">= 1.7.0"\n}\n' > "$d/versions.tf"
  printf 'execution:\n  humanInteraction: false\n  confirmDestroy: %s\n' "$cd_" \
    > "$d/inputs/input.example.yaml"
  case "$init" in
    yes)       mkdir -p "$d/.terraform"; : > "$d/.terraform/terraform.tfstate" ;;
    providers) mkdir -p "$d/.terraform" ;;
    no)        : ;;
  esac
  return 0
}

# ---- stubs -------------------------------------------------------------------
# make_stubs <dir> <iac: terraform|tofu|none> <planrc: 2|0|1|1w|130|slow>
#
#   2  — the default: something to do (drift found / resources to destroy).
#   0  — NOTHING to do. Both scripts have an rc-0 arm ("no drift", "nothing to
#        destroy") and no test executed it: the stub exited 2 unconditionally,
#        so replacing both `0)` arms with `exit 77` left the suite fully green.
#
#   130  — exits 130 directly, as a plan killed by a signal does. This is the
#          ONLY falsifier of the `PLAN_RC >= 128` arm, and for a reason worth
#          stating precisely: under a real Ctrl-C that arm is NOT the code
#          under test — the shell's INT trap fires first and exits 130 before
#          the arm is reached (measured). The arm covers the residual case
#          where the CHILD is signalled but the shell is not, e.g. terraform
#          being OOM-killed. Do not "upgrade" this into a signal test and
#          delete the arm's coverage; they guard different things.
#   slow — WRITES the -out file and then lingers, so a signal can be delivered
#          while the plan exists on disk. The only way to exercise the INT/TERM
#          trap: an interrupted run is otherwise unreachable from a test, and
#          the trap was carried as "reasoned, not measured" until this existed.
#   1w — WRITES the -out file and THEN fails. terraform can leave a partial
#        artifact behind, and it is the only shape under which the failure
#        arm's `rm -f` is reachable at all: with `1` the stub never writes, so
#        removing the cleanup changed nothing and read as an equivalent mutant.
#
# THIS HARNESS IS INHERITED FROM tests/test_m09_tasks.sh, and the inheritance
# leaves dead weight that is honest to name rather than to describe as if it
# were used here. `up_level.sh` passes neither `-refresh-only` nor `-destroy`
# (grep: zero hits), so the stub's MODE recording and its `show -json`
# destroy-JSON arm are exercised by the M-09 suite, not this one; the mode the
# stub records here is always "apply". `scratch_project` likewise copies
# `refresh.sh` and `destroy.sh` because the shared helper does, and this suite
# runs neither. Kept rather than forked so the two suites' stubs cannot drift
# apart, which is worth more than the few unused branches cost.
make_stubs() {
  # DEFAULT 2 — "there is something to do" — which is what every call site
  # without an explicit mode has always meant. It read `${3:-0}` while no `0`
  # branch existed, so the default fell through to the `exit 2` else-arm; the
  # moment a `0` branch was added it captured every one of those call sites and
  # silently flipped them to "nothing to do". The literal was harmless until it
  # wasn't, which is the argument for naming the default you actually intend.
  local d="$1" iac="$2" planrc="${3:-2}"
  rm -rf "$d"; mkdir -p "$d"
  CALLS="$d/../calls.log"; : > "$CALLS"
  ALL_CALLS="$d/../all_calls.log"; : >> "$ALL_CALLS"

  local real
  # `sleep` is here for the `slow` mode, which is what makes the INT/TERM trap
  # testable at all. Without it the stub could not linger, the run completed
  # before a signal could be delivered, and the interrupt case failed for a
  # reason that had nothing to do with the trap — the withheld-binary false
  # negative this suite's header warns about, produced by my own fixture.
  for b in rm jq yq cat bash head sed grep sleep; do
    real="$(command -v "$b")" || die "make_stubs: no $b on PATH to link"
    ln -sf "$real" "$d/$b"
  done

  if [ "$iac" != "none" ]; then
    {
      printf '#!/bin/bash\n'
      # SIGNAL-REALISTIC. Real terraform catches SIGINT/SIGTERM, reports the
      # interrupt and exits NON-ZERO. The stub previously ignored signals: on
      # SIGINT its `sleep` died, it carried on to `exit 2`, and the script saw
      # a SUCCESSFUL plan and applied — which read as "Ctrl-C does not cancel a
      # destroy". That was the stub, not the script, and believing it would
      # have sent me chasing a defect that does not exist.
      printf 'trap %s INT\n' "'echo \"Interrupt received.\" >&2; exit 130'"
      printf 'trap %s TERM\n' "'echo \"Terminated.\" >&2; exit 143'"
      printf 'printf "%%s | %%s | %%s\\n" "$PWD" "${0##*/}" "$*" >> %s\n' "$CALLS"
      printf 'printf "%%s | %%s | %%s\\n" "$PWD" "${0##*/}" "$*" >> %s\n' "$ALL_CALLS"
      printf 'case "$1" in\n'
      printf '  plan)\n'
      printf '    OUT=""; MODE="apply"; DETAILED=0\n'
      printf '    for a in "$@"; do\n'
      printf '      case "$a" in\n'
      printf '        -out=*) OUT="${a#-out=}" ;;\n'
      printf '        -destroy) MODE="destroy" ;;\n'
      printf '        -refresh-only) MODE="refresh" ;;\n'
      printf '        -detailed-exitcode) DETAILED=1 ;;\n'
      printf '      esac\n'
      printf '    done\n'
      if [ "$planrc" = "slow" ]; then
        printf '    [ -n "$OUT" ] && echo "$MODE" > "$OUT"\n'
        printf '    sleep 20; exit 2 ;;\n'
      elif [ "$planrc" = "130" ]; then
        printf '    echo "Interrupt received." >&2; exit 130 ;;\n'
      elif [ "$planrc" = "0" ]; then
        printf '    echo "Plan mode: $MODE"\n'
        printf '    [ -n "$OUT" ] && echo "$MODE" > "$OUT"\n'
        printf '    exit 0 ;;\n'
      elif [ "$planrc" = "1" ]; then
        printf '    echo "Error: planning failed" >&2; exit 1 ;;\n'
      elif [ "$planrc" = "1w" ]; then
        printf '    [ -n "$OUT" ] && echo "$MODE" > "$OUT"\n'
        printf '    echo "Error: planning failed after writing" >&2; exit 1 ;;\n'
      else
        printf '    echo "Plan mode: $MODE"\n'
        printf '    [ -n "$OUT" ] && echo "$MODE" > "$OUT"\n'
        # WITHOUT `-detailed-exitcode` a successful plan exits 0 whatever it
        # found — that is the whole reason the flag exists. The stub exited 2
          # unconditionally, so removing the flag changed nothing and survived.
          # Here that would make every targeted plan report "nothing to do —
          # module.<level> is already converged" while changes were waiting.
        printf '    [ "$DETAILED" = "1" ] && exit 2\n'
        printf '    exit 0 ;;\n'
      fi
      printf '  show)\n'
      printf '    M="apply"; [ -f "$3" ] && M="$(cat "$3")"\n'
      printf '    if [ "$M" = "destroy" ]; then\n'
      printf '      echo %s\n' "'{\"format_version\":\"1.2\",\"resource_changes\":[{\"address\":\"module.aks.azurerm_kubernetes_cluster.this\",\"change\":{\"actions\":[\"delete\"]}}]}'"
      printf '    else\n'
      # DERIVED, not assumed: a refresh-only plan OMITS `resource_changes`
      # entirely — with no drift AND with drift, where the changes appear under
      # `resource_drift` instead. Measured with real terraform 1.15.8. The
      # ABSENCE is the load-bearing fact; an earlier version of this comment
      # also listed the document's keys and got the list wrong, which added a
      # false claim without adding anything the code relies on. The stub
      # previously emitted `"resource_changes":[]`, a shape terraform does not
      # produce; up.sh handles the absent key (M-07's round-4 fix), but the
      # suite was testing a fiction.
      printf '      echo %s\n' "'{\"format_version\":\"1.2\",\"applyable\":true,\"complete\":true}'"
      printf '    fi ;;\n'
      printf '  apply) echo "Apply complete!" ; exit 0 ;;\n'
      printf '  *) exit 0 ;;\n'
      printf 'esac\n'
    } > "$d/$iac"
    chmod +x "$d/$iac"
  fi
}

run_task() {  # run_task <script> <projdir> <stubdir> [args...] -> OUT, RC
  local script="$1" proj="$2" stub="$3"; shift 3
  OUT="$(cd "$proj" && env -i PATH="$stub" HOME="$WORK" \
        /bin/bash "scripts/$script" "$@" </dev/null 2>&1)"
  RC=$?
}

# ---- the levels, and the order --------------------------------------------
# DERIVED from main.tf (see the header). `remote_dns` is the MODULE name; the
# task is `up:remote-dns` because CLAUDE.md names the level with a hyphen, and
# the script accepts either spelling so the obvious operator typo is not a
# failure.
LEVELS="network identity egress aks bastion access remote_dns"
ORDER="network identity egress aks bastion access remote_dns"

plan_file_for() { echo "up_$1.tfplan"; }

# ---------------------------------------------------------------------------
# R-67 PATTERN WITNESSES. Each string below is asserted ABSENT somewhere in
# this suite and NOTHING here requires the tool under test to emit it, so the
# absence branch would pass just as happily against a traceback, an empty
# file, or a typo in its own pattern. The witness closes the typo route and
# NOTHING ELSE, which is why it is named rather than counted as a positive:
# the pattern is bound ONCE, the absence assertion uses that binding, and the
# SAME binding is proven here still to match a hand-written sample. Misspell
# the pattern and this witness goes red; repoint it and tests/negative_only.py
# reports the orphaned spelling as uncovered.
# ---------------------------------------------------------------------------
P_R67_OUT_TFPLAN='-out=tfplan '
SAMPLE_R67_OUT_TFPLAN='<-out=tfplan >'
P_R67_FAILED='FAILED'
SAMPLE_R67_FAILED='<FAILED>'
P_R67_APPLY_AUTO_APPROVE='apply -auto-approve'
SAMPLE_R67_APPLY_AUTO_APPROVE='<apply -auto-approve>'
P_R67_DEPENDS_ON_ARE_NOT_CREATED='depends on are NOT created'
SAMPLE_R67_DEPENDS_ON_ARE_NOT_CREATED='<depends on are NOT created>'
P_R67_PLAN='plan'
SAMPLE_R67_PLAN='<plan>'
P_R67_APPLY='| apply'
SAMPLE_R67_APPLY='<| apply>'
case "$SAMPLE_R67_OUT_TFPLAN" in *"$P_R67_OUT_TFPLAN"*) check "WITNESS: P_R67_OUT_TFPLAN still matches the string it forbids (SAMPLE_R67_OUT_TFPLAN)" 0;; *) check "WITNESS: P_R67_OUT_TFPLAN still matches the string it forbids (SAMPLE_R67_OUT_TFPLAN)" 1;; esac
case "$SAMPLE_R67_FAILED" in *"$P_R67_FAILED"*) check "WITNESS: P_R67_FAILED still matches the string it forbids (SAMPLE_R67_FAILED)" 0;; *) check "WITNESS: P_R67_FAILED still matches the string it forbids (SAMPLE_R67_FAILED)" 1;; esac
case "$SAMPLE_R67_APPLY_AUTO_APPROVE" in *"$P_R67_APPLY_AUTO_APPROVE"*) check "WITNESS: P_R67_APPLY_AUTO_APPROVE still matches the string it forbids (SAMPLE_R67_APPLY_AUTO_APPROVE)" 0;; *) check "WITNESS: P_R67_APPLY_AUTO_APPROVE still matches the string it forbids (SAMPLE_R67_APPLY_AUTO_APPROVE)" 1;; esac
case "$SAMPLE_R67_DEPENDS_ON_ARE_NOT_CREATED" in *"$P_R67_DEPENDS_ON_ARE_NOT_CREATED"*) check "WITNESS: P_R67_DEPENDS_ON_ARE_NOT_CREATED still matches the string it forbids (SAMPLE_R67_DEPENDS_ON_ARE_NOT_CREATED)" 0;; *) check "WITNESS: P_R67_DEPENDS_ON_ARE_NOT_CREATED still matches the string it forbids (SAMPLE_R67_DEPENDS_ON_ARE_NOT_CREATED)" 1;; esac
case "$SAMPLE_R67_PLAN" in *"$P_R67_PLAN"*) check "WITNESS: P_R67_PLAN still matches the string it forbids (SAMPLE_R67_PLAN)" 0;; *) check "WITNESS: P_R67_PLAN still matches the string it forbids (SAMPLE_R67_PLAN)" 1;; esac
case "$SAMPLE_R67_APPLY" in *"$P_R67_APPLY"*) check "WITNESS: P_R67_APPLY still matches the string it forbids (SAMPLE_R67_APPLY)" 0;; *) check "WITNESS: P_R67_APPLY still matches the string it forbids (SAMPLE_R67_APPLY)" 1;; esac


# CASE 1 — the level reaches -target, as a module address, on EVERY level.
# =============================================================================
for lvl in $LEVELS; do
  P="$WORK/c1_$lvl"; scratch_project "$P" yes false
  make_stubs "$WORK/bin1_$lvl" terraform
  run_task up_level.sh "$P" "$WORK/bin1_$lvl" "$lvl"
  check "[$lvl] up:<level> succeeds" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
  file_has "$WORK/calls.log" "-target=module.$lvl " \
    && check "[$lvl] it plans with -target=module.$lvl" 0 \
    || check "[$lvl] it plans with -target=module.$lvl" 1
  # AND SAYS NOTHING ABOUT FAILURE. Deleting the `if [ "$UP_RC" -ne 0 ]` test
  # gives a run that applies successfully, prints "FAILED — scripts/up.sh
  # exited 0", exits 0 — and survived the battery until this line existed.
  has "$OUT" "$P_R67_FAILED" \
    && check "[$lvl] a SUCCESSFUL run does not announce a failure" 1 \
    || check "[$lvl] a SUCCESSFUL run does not announce a failure" 0
done

# CASE 2 — and it DELEGATES: up.sh decides whether to apply, on BOTH rc paths.
# The item's central invariant, and the one M-09 learned to assert on both the
# rc-2 and rc-0 arms rather than one.
# =============================================================================
for rc in 2 0; do
  P="$WORK/c2_$rc"; scratch_project "$P" yes false
  printf '#!/bin/bash\necho "stub up.sh refusing"\nexit 42\n' > "$P/scripts/up.sh"
  chmod +x "$P/scripts/up.sh"
  make_stubs "$WORK/bin2_$rc" terraform "$rc"
  run_task up_level.sh "$P" "$WORK/bin2_$rc" network
  [ "$RC" -eq 42 ] \
    && check "[rc-$rc] up.sh's exit code is propagated, so it DID delegate" 0 \
    || check "[rc-$rc] up.sh's exit code is propagated, so it DID delegate" 1
  # THE SCOPE WARNING THE OPERATOR SEES JUST BEFORE THE PROMPT. up.sh's own
  # wording is generic ("apply the saved plan"), so without this line the one
  # thing distinguishing a targeted apply from a whole-graph one is absent at
  # the moment of approval. It was unasserted: CASE 5's `has "$OUT" "TARGETED"`
  # is already satisfied by the earlier caveat block, so deleting THIS line
  # left the suite green — the "satisfied by another line" vacuity class.
  # Anchored to its own string, and to its position: after the plan, before
  # up.sh speaks.
  has "$OUT" "the approval below is for a TARGETED plan" \
    && check "[rc-$rc] the operator is told the approval is TARGETED" 0 \
    || check "[rc-$rc] the operator is told the approval is TARGETED" 1
  _seen_plan=0; _order_ok=0
  while IFS= read -r _l; do
    case "$_l" in
      *"plan -target="*) _seen_plan=1 ;;
      *"the approval below is for a TARGETED plan"*)
        [ "$_seen_plan" = "1" ] && _order_ok=1 ;;
      *"stub up.sh refusing"*) [ "$_order_ok" = "1" ] || _order_ok=2 ;;
    esac
  done <<<"$OUT"
  [ "$_order_ok" = "1" ] \
    && check "[rc-$rc] and told AFTER the plan and BEFORE up.sh speaks" 0 \
    || check "[rc-$rc] and told AFTER the plan and BEFORE up.sh speaks" 1
  file_has "$WORK/calls.log" "$P_R67_APPLY" \
    && check "[rc-$rc] the task NEVER applies by itself" 1 \
    || check "[rc-$rc] the task NEVER applies by itself" 0
  [ -f "$P/$(plan_file_for network)" ] \
    && check "[rc-$rc] a refused run leaves no plan file behind" 1 \
    || check "[rc-$rc] a refused run leaves no plan file behind" 0
done

# CASE 3 — an UNKNOWN level is refused, before planning, listing the real ones.
# A typo'd level must not become a no-op apply that reports success: with a
# bogus -target terraform plans NOTHING and exits 0, which would read as "that
# level is already converged".
# =============================================================================
P="$WORK/c3"; scratch_project "$P" yes false
make_stubs "$WORK/bin3" terraform
run_task up_level.sh "$P" "$WORK/bin3" netwrok
check "an unknown level FAILS" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "netwrok" && check "the error quotes what was actually passed" 0 \
                     || check "the error quotes what was actually passed" 1
has "$OUT" "network" && check "and lists the valid levels" 0 \
                     || check "and lists the valid levels" 1
file_has "$WORK/calls.log" "$P_R67_PLAN" \
  && check "an unknown level does NOT even plan" 1 \
  || check "an unknown level does NOT even plan" 0

# CASE 4 — the ARITY is exactly one level. Zero is refused (it would otherwise
# target nothing and apply the whole graph through the delegation); two is
# refused rather than silently honouring the first.
# =============================================================================
P="$WORK/c4"; scratch_project "$P" yes false
make_stubs "$WORK/bin4" terraform
run_task up_level.sh "$P" "$WORK/bin4"
check "no level at all FAILS" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "$P_R67_PLAN" \
  && check "and it does NOT plan without a level" 1 \
  || check "and it does NOT plan without a level" 0
make_stubs "$WORK/bin4b" terraform
run_task up_level.sh "$P" "$WORK/bin4b" network identity
check "two levels at once FAILS" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "$P_R67_PLAN" \
  && check "and two levels does NOT plan either" 1 \
  || check "and two levels does NOT plan either" 0

# CASE 5 — THE U5 CAVEAT, printed BEFORE the plan runs. U5 requires targeting to
# be "documented with the caveat that steady-state applies the full graph". A
# caveat printed after the apply has happened is not a caveat.
# =============================================================================
P="$WORK/c5"; scratch_project "$P" yes false
make_stubs "$WORK/bin5" terraform
run_task up_level.sh "$P" "$WORK/bin5" aks
has "$OUT" "TARGETED" && check "the run announces that it is targeted" 0 \
                      || check "the run announces that it is targeted" 1
has "$OUT" "full graph" \
  && check "and names the steady-state caveat (U5)" 0 \
  || check "and names the steady-state caveat (U5)" 1
# AND IT STATES TARGETING'S REAL DIRECTION, which is the half that was wrong.
# The caveat said "resources this level depends on are NOT created" — exactly
# backwards, and MEASURED so: `-target=module.b` on a three-module chain plans
# module.a AND module.b, omitting only the dependent module.c. Nothing asserted
# the sentence, so the error sat in eight places (this caveat plus all seven
# task descriptions) telling the operator the blast radius was SMALLER than it
# is. Both directions are pinned now.
has "$OUT" "also plans everything" \
  && check "the caveat says DEPENDENCIES are planned too" 0 \
  || check "the caveat says DEPENDENCIES are planned too" 1
has "$OUT" "depend on this one" \
  && check "and that DEPENDENTS are not updated" 0 \
  || check "and that DEPENDENTS are not updated" 1
has "$OUT" "$P_R67_DEPENDS_ON_ARE_NOT_CREATED" \
  && check "and does NOT repeat the backwards claim" 1 \
  || check "and does NOT repeat the backwards claim" 0

# THE OTHER SEVEN SITES. The three assertions above read `$OUT` — the runtime
# print from scripts/up_level.sh — which is ONE of the eight places this caveat
# lives. Review round 3 reverted `up:network`'s description in Taskfile.yml to
# the backwards wording and the suite stayed at 123/0, so the claim "reverting
# is now caught" held for one site in eight while 7/8 of the operator-facing
# text sat unguarded. The paragraph is byte-identical in all seven
# descriptions, which is what makes this checkable at all.
TASKFILE_TXT=''
[ -r "$SELF_DIR/Taskfile.yml" ] && IFS= read -r -d '' 2>/dev/null TASKFILE_TXT < "$SELF_DIR/Taskfile.yml"
[ -n "$TASKFILE_TXT" ] \
  && check "Taskfile.yml is readable, so its caveat sites can be checked" 0 \
  || check "Taskfile.yml is readable, so its caveat sites can be checked" 1
# WHICH BLOCKS CARRY IT, not how many lines mention it. Counting occurrences
# is positional-blind, and review measured the hole: deleting the caveat from
# `up:aks` and duplicating it under `up:network` kept the count at 7 and the
# suite at 127/0, while `task up:aks`'s description carried no caveat at all.
# The carrying task headers are derived and compared to the task set.
_want_blocks=''
for lvl in $LEVELS; do _want_blocks="$_want_blocks up:$(echo "$lvl" | tr '_' '-'):"; done
for _clause in "everything this level DEPENDS ON" "depend on this one are NOT"; do
  _got_blocks="$(awk -v pat="$_clause" '
    /^  up:[a-z-]+:/ { blk = $1 }
    index($0, pat) > 0 && blk != "" { print blk; blk = "" }
  ' "$SELF_DIR/Taskfile.yml" | tr '\n' ' ' | sed 's/ *$//')"
  # COMPARED AS SETS. The first version compared the two as strings built in
  # $LEVELS order, which silently pinned the Taskfile's DEFINITION order to this
  # suite's level order — a requirement nowhere in the spec. Review measured the
  # consequence: swapping the up:network and up:identity blocks (cosmetic, cmds
  # untouched) failed two assertions whose messages then claimed the caveat was
  # ABSENT from blocks that carried it.
  _missing_blk=''
  for _w in $_want_blocks; do
    case " $_got_blocks " in *" $_w "*) ;; *) _missing_blk="$_missing_blk $_w" ;; esac
  done
  _extra_blk=''
  for _g in $_got_blocks; do
    case " $_want_blocks " in *" $_g "*) ;; *) _extra_blk="$_extra_blk $_g" ;; esac
  done
  { [ -z "$_missing_blk" ] && [ -z "$_extra_blk" ]; } \
    && check "every up:<level> block itself carries \"$_clause\"" 0 \
    || check "every up:<level> block itself carries \"$_clause\" (missing:$_missing_blk extra:$_extra_blk)" 1
done

NOUN_TABLE="
resource group|network|azurerm_resource_group
VNet|network|azurerm_virtual_network
subnet|network|azurerm_subnet
UAMI|identity|azurerm_user_assigned_identity
firewall|egress|azurerm_firewall
route table|egress|azurerm_route_table
cluster|aks|azurerm_kubernetes_cluster
Azure Bastion|bastion|azurerm_bastion_host
Conditional Access|access|azuread_conditional_access_policy
resolver|remote_dns|azurerm_private_dns_resolver
inbound endpoint|remote_dns|azurerm_private_dns_resolver_inbound_endpoint
Network Contributor|identity|azurerm_role_assignment
role assignment|access|azurerm_role_assignment
public IP|egress|azurerm_public_ip
public IP|bastion|azurerm_public_ip
default route|egress|azurerm_route
subnet association|egress|azurerm_subnet_route_table_association
"
_unjustified=''
while IFS='|' read -r _noun _mod _res; do
  [ -n "$_noun" ] || continue
  grep -q "^resource \"$_res\"" "$SELF_DIR/modules/$_mod/main.tf" 2>/dev/null \
    || _unjustified="$_unjustified $_noun($_mod:$_res)"
done <<<"$NOUN_TABLE"
[ -z "$_unjustified" ] \
  && check "every noun in the table is justified by a real resource block" 0 \
  || check "every noun in the table is justified by a real resource block ($_unjustified)" 1

# AND NO NOUN MAY COLLIDE WITH ITS OWN MODULE PATH. This is the rot-proofing
# for the defect that took three rounds to actually close. The noun was
# `Bastion`, which IS the level name, so any mention of the module satisfied
# bastion's own positive test — as a path, or as prose ("the bastion module"),
# or anything else containing the word. Two fixes narrowed the vector without
# closing it (cutting the citation as a suffix, then removing the path as a
# string) and both were reported as closures; the bound was only closed by
# making the NOUN distinctive. Asserted rather than remembered, because the
# next person to add a table row will reach for the obvious word too.
_collide=''
while IFS='|' read -r _noun _mod _res; do
  [ -n "$_noun" ] || continue
  _nl="$(printf '%s' "$_noun" | tr '[:upper:]' '[:lower:]')"
  # EVERY SPELLING OF THE LEVEL, not just the path. The path is how the
  # collision was first exploited, but it is not the property that matters:
  # what makes a noun unsafe is matching ANY way the level gets written, so a
  # future noun like "remote dns" would slip a path-only check. Raised as a
  # prospective blind spot with no live instance — closed now rather than
  # written down, since this class has already cost three rounds.
  _hyph="$(printf '%s' "$_mod" | tr '_' '-')"
  for _spelling in "modules/$_mod/main.tf" "module.$_mod" "up:$_hyph" "$_mod" "$_hyph"; do
    case "$_spelling" in
      *"$_nl"*) _collide="$_collide $_noun(in-$_spelling)" ;;
    esac
  done
done <<<"$NOUN_TABLE"
[ -z "$_collide" ] \
  && check "no table noun matches any spelling of its own level" 0 \
  || check "no table noun matches any spelling of its own level ($_collide)" 1

# AND THE OTHER DIRECTION, which is what makes the coverage claim durable
# rather than true-today. The loop above proves each ROW maps to a real
# resource; nothing proved every (module, resource type) PAIR has a row, so
# the "17 of 17" figure could rot silently — review measured it by appending an
# `azurerm_private_endpoint` to modules/egress/main.tf, which stayed green. The
# pairs are derived here, so a new resource type in any module fails until
# someone adds its noun.
_untabled=''
for lvl in $LEVELS; do
  while IFS= read -r _rt; do
    [ -n "$_rt" ] || continue
    _hit=0
    while IFS='|' read -r _n2 _m2 _r2; do
      [ "$_m2" = "$lvl" ] && [ "$_r2" = "$_rt" ] && _hit=1
    done <<<"$NOUN_TABLE"
    [ "$_hit" = "1" ] || _untabled="$_untabled $lvl:$_rt"
  done <<<"$(sed -n 's/^resource "\([a-z_]*\)".*/\1/p' "$SELF_DIR/modules/$lvl/main.tf" | awk '!seen[$0]++')"
done
[ -z "$_untabled" ] \
  && check "every (module, resource type) pair in the tree has a table noun" 0 \
  || check "every (module, resource type) pair in the tree has a table noun ($_untabled)" 1
# and no Creates: line names a noun its own level does not create
_wrong_noun=''
for lvl in $LEVELS; do
  _t="up:$(echo "$lvl" | tr '_' '-')"
  _creates="$(awk -v t="  $_t:" '
    $0 == t { inblk = 1; next }
    inblk && /^  [a-z][a-z:-]*:$/ { inblk = 0 }
    inblk && index($0, "Creates:") > 0 { grab = 1 }
    inblk && grab && $0 ~ /^[[:space:]]*$/ { exit }
    inblk && grab { print }
  ' "$SELF_DIR/Taskfile.yml" | tr '\n' ' ' | tr -s ' ')"
  # THE MODULE-PATH CITATION IS REMOVED BEFORE MATCHING, for all seven levels
  # alike. Every enumeration cites its module file, in four shapes, derived from
  # Taskfile.yml rather than remembered: FOUR end "— the N resources in
  # modules/<lvl>/main.tf" (egress, bastion, access, remote-dns); aks says "the
  # single resource"; identity says "resource types"; network says "exactly the
  # three resource types". Two earlier versions of this sentence miscounted it
  # (as six, then five), which is the same class as the defect below. The path
  # contains the
  # level's own name, which satisfied the positive noun test on its own:
  # rewriting up:bastion to "Creates: the managed access host and its public IP
  # — the two resources in modules/bastion/main.tf." scored 133/0 while the
  # enumeration no longer named Bastion at all. Worse, bastion is one of the
  # four levels that HAD a defect, so the omission shape was unproven for
  # exactly the case that motivated the rule.
  # THE MODULE PATH IS REMOVED, and this is DEFENCE IN DEPTH ONLY — it closes
  # nothing on its own, which took three rounds and three wrong claims to
  # establish. Two suffix cuts each traded one escape for another (`%%` hid
  # everything after a mid-sentence dash; `%` let a trailing "— the pair
  # described above" push the citation back into scope), and removing the path
  # STRING was then also reported as the closure — also false, because the
  # escape never depended on the citation's SHAPE. `Bastion` was the level's own
  # name, so ANY mention of the module satisfied its positive test, prose
  # included. The bound was closed by making the noun distinctive
  # ("Azure Bastion") and is kept closed by the collision guard above. Removing
  # this line (one per matching loop, three in this file) leaves the suite
  # green; it stays because a narrower attack surface is still worth having.
  _creates="${_creates//modules\/$lvl\/main.tf/}"
  [ -n "$_creates" ] || { _wrong_noun="$_wrong_noun $_t(no-Creates-line)"; continue; }
  while IFS='|' read -r _noun _mod _res; do
    [ -n "$_noun" ] || continue
    # OWNERSHIP IS A SET, not a row. `public IP` is created by BOTH egress and
    # bastion, so checking row-by-row would flag each of them for naming the
    # other's resource. A noun is foreign to this level only if NO row pairs it
    # with this level.
    _owned=0
    while IFS='|' read -r _n2 _m2 _r2; do
      [ "$_n2" = "$_noun" ] && [ "$_m2" = "$lvl" ] && _owned=1
    done <<<"$NOUN_TABLE"
    [ "$_owned" = "1" ] && continue
    # TWO EXCEPTIONS, and they are different animals — an earlier version of
    # this list had six entries, called them all "references", and review
    # measured that four matched nothing at all while one licensed exactly the
    # claim the rule exists to stop (`identity:cluster` was broad enough to let
    # "and the AKS cluster" through). Both survivors are justified here:
    #   * identity names the VNet because its role assignment is SCOPED to the
    #     VNet — a reference, not a creation claim.
    #   * egress's "subnet association" CONTAINS the substring "subnet", which
    #     network owns. That is a matcher artifact, not a reference; it is
    #     listed so the artifact is visible rather than silently tolerated.
    # CASE-INSENSITIVE, like its positive twin below. It was not, and review
    # measured two escapes straight through the machinery: `up:bastion` naming
    # "the conditional access policy" (access's) and `up:network` naming "the
    # two uamis" (identity's) both passed at 132/0. The defect was introduced by
    # the ownership-as-SET rewrite in the round before — a fix creating the next
    # finding, for the fourth time in this item.
    _nl="$(printf '%s' "$_noun" | tr '[:upper:]' '[:lower:]')"
    _cl="$(printf '%s' "$_creates" | tr '[:upper:]' '[:lower:]')"
    case "$lvl:$_nl" in
      identity:vnet)  continue ;;
      egress:subnet)  continue ;;
    esac
    case "$_cl" in
      *"$_nl"*) _wrong_noun="$_wrong_noun $_t-names-$_noun" ;;
    esac
  done <<<"$NOUN_TABLE"
done
[ -z "$_wrong_noun" ] \
  && check "no Creates: line names a resource its level does not create" 0 \
  || check "no Creates: line names a resource its level does not create ($_wrong_noun)" 1

# THE POSITIVE HALF. The negative rule above only catches a level claiming
# ANOTHER level's resource, which is one of the three shapes the real defects
# took: measured, `Creates: the NAT gateway and its public IP` on egress and
# `Creates: the jump host and its public IP` on bastion both survived it, and so
# did dropping remote_dns's inbound endpoint — a claim about a resource NO
# module creates, and an omission, neither of which names a foreign noun. So
# each level must also NAME every table noun it owns. Case-insensitive, because
# the prose legitimately shouts "RESOURCE GROUP".
_missing_noun=''
for lvl in $LEVELS; do
  _t="up:$(echo "$lvl" | tr '_' '-')"
  _creates="$(awk -v t="  $_t:" '
    $0 == t { inblk = 1; next }
    inblk && /^  [a-z][a-z:-]*:$/ { inblk = 0 }
    inblk && index($0, "Creates:") > 0 { grab = 1 }
    inblk && grab && $0 ~ /^[[:space:]]*$/ { exit }
    inblk && grab { print }
  ' "$SELF_DIR/Taskfile.yml" | tr '\n' ' ' | tr -s ' ')"
  # THE MODULE-PATH CITATION IS REMOVED BEFORE MATCHING, for all seven levels
  # alike. Every enumeration cites its module file, in four shapes, derived from
  # Taskfile.yml rather than remembered: FOUR end "— the N resources in
  # modules/<lvl>/main.tf" (egress, bastion, access, remote-dns); aks says "the
  # single resource"; identity says "resource types"; network says "exactly the
  # three resource types". Two earlier versions of this sentence miscounted it
  # (as six, then five), which is the same class as the defect below. The path
  # contains the
  # level's own name, which satisfied the positive noun test on its own:
  # rewriting up:bastion to "Creates: the managed access host and its public IP
  # — the two resources in modules/bastion/main.tf." scored 133/0 while the
  # enumeration no longer named Bastion at all. Worse, bastion is one of the
  # four levels that HAD a defect, so the omission shape was unproven for
  # exactly the case that motivated the rule.
  # THE MODULE PATH IS REMOVED, and this is DEFENCE IN DEPTH ONLY — it closes
  # nothing on its own, which took three rounds and three wrong claims to
  # establish. Two suffix cuts each traded one escape for another (`%%` hid
  # everything after a mid-sentence dash; `%` let a trailing "— the pair
  # described above" push the citation back into scope), and removing the path
  # STRING was then also reported as the closure — also false, because the
  # escape never depended on the citation's SHAPE. `Bastion` was the level's own
  # name, so ANY mention of the module satisfied its positive test, prose
  # included. The bound was closed by making the noun distinctive
  # ("Azure Bastion") and is kept closed by the collision guard above. Removing
  # this line (one per matching loop, three in this file) leaves the suite
  # green; it stays because a narrower attack surface is still worth having.
  _creates="${_creates//modules\/$lvl\/main.tf/}"
  _cl="$(printf '%s' "$_creates" | tr '[:upper:]' '[:lower:]')"
  while IFS='|' read -r _noun _mod _res; do
    [ -n "$_noun" ] || continue
    [ "$_mod" = "$lvl" ] || continue
    _nl="$(printf '%s' "$_noun" | tr '[:upper:]' '[:lower:]')"
    case "$_cl" in
      *"$_nl"*) ;;
      *) _missing_noun="$_missing_noun $_t-omits-$_noun" ;;
    esac
  done <<<"$NOUN_TABLE"
done
[ -z "$_missing_noun" ] \
  && check "every Creates: line names all the resources its level creates" 0 \
  || check "every Creates: line names all the resources its level creates ($_missing_noun)" 1

# AND THE NUMBER IT CLAIMS IS THE NUMBER THERE IS. Each enumeration ends with a
# count — "the five resources in modules/egress/main.tf", "exactly the three
# resource types" — and nothing checked it: review rewrote egress's "five" to
# "nine" and scored 133/0. CLAUDE.md's rule is that any numeric claim must be
# derived, and these are seven operator-facing numbers one `grep -c` away from
# derivable.
#
# THE UNIT MATTERS, which is why this is not one comparison. "resource TYPES"
# counts distinct `resource "<type>"` names; "resources" counts BLOCKS. They
# differ today only for identity (3 blocks, 2 types — two UAMIs), and that is
# exactly the level whose description says "resource types", so a single
# comparison would have to be wrong for one of them.
_bad_count=''
for lvl in $LEVELS; do
  _t="up:$(echo "$lvl" | tr '_' '-')"
  _enum="$(awk -v t="  $_t:" '
    $0 == t { inblk = 1; next }
    inblk && /^  [a-z][a-z:-]*:$/ { inblk = 0 }
    inblk && index($0, "Creates:") > 0 { grab = 1 }
    inblk && grab && $0 ~ /^[[:space:]]*$/ { exit }
    inblk && grab { print }
  ' "$SELF_DIR/Taskfile.yml" | tr '\n' ' ' | tr -s ' ')"
  _blocks="$(grep -c '^resource "' "$SELF_DIR/modules/$lvl/main.tf")"
  _types="$(sed -n 's/^resource "\([a-z_]*\)".*/\1/p' "$SELF_DIR/modules/$lvl/main.tf" \
            | awk '!seen[$0]++' | grep -c .)"
  case "$_enum" in
    *"resource types"*) _want="$_types"; _unit="types" ;;
    *resource*)         _want="$_blocks"; _unit="blocks" ;;
    *)                  continue ;;
  esac
  _word=''
  # `single` counts as one. It was not in this list, so up:aks — whose
  # enumeration says "the single resource" — silently skipped the check
  # entirely: adding a second cluster block scored 134/0 while the description
  # still said "single".
  for _w in single one two three four five six seven eight nine; do
    case "$_enum" in *" $_w resource"*) _word="$_w" ;; esac
  done
  case "$_word" in
    single|one) _n=1 ;; two) _n=2 ;; three) _n=3 ;; four) _n=4 ;; five) _n=5 ;;
    six) _n=6 ;; seven) _n=7 ;; eight) _n=8 ;; nine) _n=9 ;;
    *) _n='' ;;
  esac
  [ -n "$_n" ] || continue   # no recognised count word — today that is nobody
  [ "$_n" = "$_want" ] || _bad_count="$_bad_count $_t(says-$_n-$_unit-has-$_want)"
done
[ -z "$_bad_count" ] \
  && check "every stated resource COUNT matches the module (derived)" 0 \
  || check "every stated resource COUNT matches the module ($_bad_count)" 1

# AND THE NOUNS NO MODULE CREATES AT ALL.
# THREE of the four historical defects named one of these: an NSG (nothing in
# the tree creates one), a NAT gateway (PRD §8.3 lists none) and a jump host
# (PRD NG5 rules a jumpbox VM out). An earlier version of this comment said
# "two" — derived from the list, which carries all three.
# The first loop proves no resource TYPE NAME in any module contains the
# noun's snake_case token — narrower than "absent from every module": a jump
# host built as `azurerm_linux_virtual_machine` would leave "jump host"
# listed as proven-absent. Mitigated rather than closed, and counted as a
# FOURTH bound on this machinery: any NEW resource type trips the
# both-directions pair check above, so the escape needs an existing type
# whose name happens not to contain the token. The second loop proves no
# Creates: line offers one. Scoped to Creates: lines, so bastion's later
# "explicitly NOT a jumpbox" sentence stays legal — a level may say what it is
# not, it may not claim to build it.
ABSENT_NOUNS="security group
NSG
NAT gateway
jump host
jumpbox"
_not_absent=''
while IFS= read -r _an; do
  [ -n "$_an" ] || continue
  _key="$(printf '%s' "$_an" | tr '[:upper:] ' '[:lower:]_')"
  grep -rqi "^resource \".*$_key" "$SELF_DIR"/modules/*/main.tf 2>/dev/null \
    && _not_absent="$_not_absent $_an"
done <<<"$ABSENT_NOUNS"
[ -z "$_not_absent" ] \
  && check "the absent-noun list really names nothing any module creates" 0 \
  || check "the absent-noun list really names nothing any module creates ($_not_absent)" 1
_offered=''
for lvl in $LEVELS; do
  _t="up:$(echo "$lvl" | tr '_' '-')"
  _creates="$(awk -v t="  $_t:" '
    $0 == t { inblk = 1; next }
    inblk && /^  [a-z][a-z:-]*:$/ { inblk = 0 }
    inblk && index($0, "Creates:") > 0 { grab = 1 }
    inblk && grab && $0 ~ /^[[:space:]]*$/ { exit }
    inblk && grab { print }
  ' "$SELF_DIR/Taskfile.yml" | tr '\n' ' ' | tr -s ' ')"
  # THE MODULE-PATH CITATION IS REMOVED BEFORE MATCHING, for all seven levels
  # alike. Every enumeration cites its module file, in four shapes, derived from
  # Taskfile.yml rather than remembered: FOUR end "— the N resources in
  # modules/<lvl>/main.tf" (egress, bastion, access, remote-dns); aks says "the
  # single resource"; identity says "resource types"; network says "exactly the
  # three resource types". Two earlier versions of this sentence miscounted it
  # (as six, then five), which is the same class as the defect below. The path
  # contains the
  # level's own name, which satisfied the positive noun test on its own:
  # rewriting up:bastion to "Creates: the managed access host and its public IP
  # — the two resources in modules/bastion/main.tf." scored 133/0 while the
  # enumeration no longer named Bastion at all. Worse, bastion is one of the
  # four levels that HAD a defect, so the omission shape was unproven for
  # exactly the case that motivated the rule.
  # THE MODULE PATH IS REMOVED, and this is DEFENCE IN DEPTH ONLY — it closes
  # nothing on its own, which took three rounds and three wrong claims to
  # establish. Two suffix cuts each traded one escape for another (`%%` hid
  # everything after a mid-sentence dash; `%` let a trailing "— the pair
  # described above" push the citation back into scope), and removing the path
  # STRING was then also reported as the closure — also false, because the
  # escape never depended on the citation's SHAPE. `Bastion` was the level's own
  # name, so ANY mention of the module satisfied its positive test, prose
  # included. The bound was closed by making the noun distinctive
  # ("Azure Bastion") and is kept closed by the collision guard above. Removing
  # this line (one per matching loop, three in this file) leaves the suite
  # green; it stays because a narrower attack surface is still worth having.
  _creates="${_creates//modules\/$lvl\/main.tf/}"
  _cl="$(printf '%s' "$_creates" | tr '[:upper:]' '[:lower:]')"
  while IFS= read -r _an; do
    [ -n "$_an" ] || continue
    _anl="$(printf '%s' "$_an" | tr '[:upper:]' '[:lower:]')"
    case "$_cl" in *"$_anl"*) _offered="$_offered $_t-offers-$_an" ;; esac
  done <<<"$ABSENT_NOUNS"
done
[ -z "$_offered" ] \
  && check "no Creates: line offers a resource nothing in the tree creates" 0 \
  || check "no Creates: line offers a resource nothing in the tree creates ($_offered)" 1
has "$TASKFILE_TXT" "$P_R67_DEPENDS_ON_ARE_NOT_CREATED" \
  && check "and none of them repeats the backwards claim" 1 \
  || check "and none of them repeats the backwards claim" 0
CAVEAT_BEFORE=1
while IFS= read -r _l; do
  case "$_l" in
    *"TARGETED"*) [ "$CAVEAT_BEFORE" = "1" ] && CAVEAT_BEFORE=caveat ;;
    *"plan -target"*) [ "$CAVEAT_BEFORE" = "1" ] && CAVEAT_BEFORE=plan ;;
  esac
done <<<"$OUT"
[ "$CAVEAT_BEFORE" = "caveat" ] \
  && check "the caveat is printed BEFORE the plan command" 0 \
  || check "the caveat is printed BEFORE the plan command" 1

# CASE 6 — ITS OWN PLAN FILE, per level, and a pending `tfplan` is untouched.
# The M-09 hazard exactly: up.sh applies whatever PLAN_OUT names, so a targeted
# plan left at the default path would be applied by the next `task up` — and
# here it would apply a PARTIAL graph under the name of a full one.
# =============================================================================
P="$WORK/c6"; scratch_project "$P" yes false
printf 'PENDING-APPLY-PLAN\n' > "$P/tfplan"
make_stubs "$WORK/bin6" terraform
OUT="$(cd "$P" && env -i PATH="$WORK/bin6" HOME="$WORK" PLAN_OUT=tfplan \
      /bin/bash scripts/up_level.sh bastion </dev/null 2>&1)"; RC=$?
file_has "$WORK/calls.log" "-out=up_bastion.tfplan" \
  && check "a hostile PLAN_OUT does not move the plan file" 0 \
  || check "a hostile PLAN_OUT does not move the plan file" 1
[ "$(cat "$P/tfplan" 2>/dev/null)" = "PENDING-APPLY-PLAN" ] \
  && check "a pending tfplan is left untouched" 0 \
  || check "a pending tfplan is left untouched" 1

# CASE 7 — the preconditions, each refusing BEFORE the plan and naming this
# repo's own task rather than relaying terraform's advice.
# =============================================================================
P="$WORK/c7a"; scratch_project "$P" no false
make_stubs "$WORK/bin7a" terraform
run_task up_level.sh "$P" "$WORK/bin7a" network
check "no .terraform => fails" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "task install" && check "it names 'task install'" 0 \
                          || check "it names 'task install'" 1
has "$OUT" "task init" \
  && check "the providers failure does NOT also name 'task init'" 1 \
  || check "the providers failure does NOT also name 'task init'" 0
file_has "$WORK/calls.log" "$P_R67_PLAN" \
  && check "and it does NOT plan" 1 || check "and it does NOT plan" 0

P="$WORK/c7b"; scratch_project "$P" providers false
make_stubs "$WORK/bin7b" terraform
run_task up_level.sh "$P" "$WORK/bin7b" network
check "no backend => fails" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "task init" && check "it names 'task init'" 0 \
                       || check "it names 'task init'" 1
file_has "$WORK/calls.log" "$P_R67_PLAN" \
  && check "a backend-less run does NOT plan" 1 \
  || check "a backend-less run does NOT plan" 0

P="$WORK/c7c"; scratch_project "$P" yes false
rm -f "$P/inputs/input.example.yaml"
make_stubs "$WORK/bin7c" terraform
run_task up_level.sh "$P" "$WORK/bin7c" network
check "a missing input file FAILS" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "up:network: FAILED — the input file \"inputs/input.example.yaml\" does not exist" \
  && check "the missing-input failure NAMES the file, and owns it" 0 \
  || check "the missing-input failure NAMES the file, and owns it" 1
file_has "$WORK/calls.log" "$P_R67_PLAN" \
  && check "a missing input file means it does NOT plan" 1 \
  || check "a missing input file means it does NOT plan" 0

P="$WORK/c7d"; scratch_project "$P" yes false
rm -f "$P/scripts/up.sh"
make_stubs "$WORK/bin7d" terraform
run_task up_level.sh "$P" "$WORK/bin7d" network
check "a missing up.sh FAILS" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "M-07" && check "it names the row that owns up.sh" 0 \
                  || check "it names the row that owns up.sh" 1
file_has "$WORK/calls.log" "$P_R67_PLAN" \
  && check "a missing up.sh means it does NOT even plan" 1 \
  || check "a missing up.sh means it does NOT even plan" 0

# INVOKED FROM INSIDE scripts/, a real operator path. `${BASH_SOURCE[0]%/*}`
# returns the string UNCHANGED when it holds no slash, so `cd scripts && bash
# up_level.sh network` needs the `_src_dir="."` fallback; deleting that fallback
# left the whole suite green, because every other fixture invokes the script as
# `scripts/up_level.sh`. The mutant runs `cd up_level.sh/..` and exits 2.
P="$WORK/c7e"; scratch_project "$P" yes false
make_stubs "$WORK/bin7e" terraform
OUT="$(cd "$P/scripts" && env -i PATH="$WORK/bin7e" HOME="$WORK" \
      /bin/bash up_level.sh network </dev/null 2>&1)"; RC=$?
[ "$RC" -eq 0 ] \
  && check "it runs when invoked from inside scripts/ (no slash in \$0)" 0 \
  || check "it runs when invoked from inside scripts/ (no slash in \$0)" 1
file_has "$WORK/calls.log" "$P | " \
  && check "and plans with the PROJECT root as its cwd" 0 \
  || check "and plans with the PROJECT root as its cwd" 1

# CASE 8 — the three plan-rc arms. rc 2 proceeds; rc 0 is a SUCCESS that says
# why there was nothing to do (a level whose lifecycle.create is false targets a
# module with count 0, so terraform plans nothing and exits 0 — indistinguishable
# from "already converged" unless the message says so); anything else fails,
# removes the plan, and propagates a signal code.
# =============================================================================
P="$WORK/c8a"; scratch_project "$P" yes false
make_stubs "$WORK/bin8a" terraform 0
run_task up_level.sh "$P" "$WORK/bin8a" egress
check "an rc-0 targeted plan SUCCEEDS" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
has "$OUT" "nothing to do" && check "it says there was nothing to do" 0 \
                           || check "it says there was nothing to do" 1
has "$OUT" "lifecycle" \
  && check "and names the likely cause (the level is not enabled)" 0 \
  || check "and names the likely cause (the level is not enabled)" 1

P="$WORK/c8b"; scratch_project "$P" yes false
make_stubs "$WORK/bin8b" terraform 1
# A MARKER-WRITING up.sh, because `RC -ne 0` cannot tell the two failure paths
# apart. Deleting the plan-failure arm's `exit 1` left the suite at 134/0: the
# run fell through to the delegation, printed the TARGETED-approval notice, and
# EXECUTED up.sh after a failed plan — the task still exited non-zero, but for
# a different reason (up.sh failing on the absent plan file). What has to be
# asserted is that the gate is never reached at all.
# `: >` RATHER THAN touch, because the stub PATH carries no touch (see
# make_stubs) — and tests/test_m09_tasks.sh, the suite this harness is
# inherited from, already carries that exact note. With `touch` the stub died
# on "command not found", the marker was never written, and the assertion
# passed while up.sh HAD run: inert for three consecutive rounds, each time
# reported closed. No suite-total figure is quoted for that mutation, because
# two rounds quoted two different ones (134/0 and 135/0) and neither is
# reproducible now — the suite has grown since. What is reproducible is the
# PROPERTY: with the marker live, deleting the plan-failure arm's `exit 1`
# fails this assertion, and inserting a `bash scripts/up.sh` call before that
# exit fails THIS assertion and nothing else, so the marker is the sole
# detector rather than the exit code. An earlier version of this comment blamed `env -i` leaving
# $PWD unset; that is false — bash always initialises PWD (measured).
printf '%s\n' '#!/bin/bash' ': > up_reached' 'exit 0' > "$P/scripts/up.sh"
run_task up_level.sh "$P" "$WORK/bin8b" network
check "a failing plan FAILS the task" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
[ -f "$P/up_reached" ] \
  && check "a failed plan is NOT handed to up.sh at all" 1 \
  || check "a failed plan is NOT handed to up.sh at all" 0
has "$OUT" "planning failed" \
  && check "the plan's own error reaches the operator" 0 \
  || check "the plan's own error reaches the operator" 1

P="$WORK/c8c"; scratch_project "$P" yes false
make_stubs "$WORK/bin8c" terraform 1w
run_task up_level.sh "$P" "$WORK/bin8c" network
[ -f "$P/$(plan_file_for network)" ] \
  && check "a partially-written plan is removed" 1 \
  || check "a partially-written plan is removed" 0

P="$WORK/c8d"; scratch_project "$P" yes false
make_stubs "$WORK/bin8d" terraform 130
run_task up_level.sh "$P" "$WORK/bin8d" network
[ "$RC" -eq 130 ] && check "a signal-killed plan propagates 130, not 1" 0 \
                  || check "a signal-killed plan propagates 130, not 1" 1

# CASE 9 — the plan invocation pinned as ONE string, and the announced command
# matching the real one. M-09's lesson: a bare file_has on a flag is satisfied
# by up.sh's own `apply -input=false`, so the flags are asserted together
# against the plan line.
# =============================================================================
P="$WORK/c9"; scratch_project "$P" yes false
make_stubs "$WORK/bin9" terraform
run_task up_level.sh "$P" "$WORK/bin9" identity
file_has "$WORK/calls.log" "| terraform | plan -target=module.identity -input=false -detailed-exitcode" \
  && check "the plan is invoked with its target and both flags, in order" 0 \
  || check "the plan is invoked with its target and both flags, in order" 1
file_has "$WORK/calls.log" "-var input_file=inputs/input.example.yaml" \
  && check "the plan is told which input file to read" 0 \
  || check "the plan is told which input file to read" 1
REAL_ARGV=''
while IFS= read -r _l; do
  case "$_l" in *"| terraform | plan "*) REAL_ARGV="${_l#*| terraform | }" ;; esac
done < "$WORK/calls.log"
[ -n "$REAL_ARGV" ] && check "the call log holds a plan invocation to compare against" 0 \
                    || check "the call log holds a plan invocation to compare against" 1
has "$OUT" "$REAL_ARGV" \
  && check "the announced command matches the one run, in full" 0 \
  || check "the announced command matches the one run, in full" 1

# CASE 10 — OpenTofu compatibility (hard rule), and no binary at all fails.
# =============================================================================
P="$WORK/c10a"; scratch_project "$P" yes false
make_stubs "$WORK/bin10a" tofu
run_task up_level.sh "$P" "$WORK/bin10a" network
check "it works with tofu and no terraform" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "| tofu | plan -target=module.network" \
  && check "and it is TOFU that plans" 0 \
  || check "and it is TOFU that plans" 1
P="$WORK/c10b"; scratch_project "$P" yes false
make_stubs "$WORK/bin10b" none
run_task up_level.sh "$P" "$WORK/bin10b" network
check "no terraform and no tofu => fails" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "tofu" && check "and the guidance mentions tofu" 0 \
                  || check "and the guidance mentions tofu" 1

# CASE 11 — the hyphen spelling. CLAUDE.md calls the level `remote-dns`; the
# module is `remote_dns`. Both spellings resolve to the same module address, so
# the obvious operator typo is not a failure — and the ADDRESS is what is
# asserted, not the spelling that produced it.
# =============================================================================
P="$WORK/c11"; scratch_project "$P" yes false
make_stubs "$WORK/bin11" terraform
run_task up_level.sh "$P" "$WORK/bin11" remote-dns
check "the hyphen spelling 'remote-dns' is accepted" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "-target=module.remote_dns " \
  && check "and it targets module.remote_dns (underscored address)" 0 \
  || check "and it targets module.remote_dns (underscored address)" 1
# THE `[ -f ... ] ||` OPERAND IS GONE (R-70). It read
# `[ -f "$P/up_remote_dns.tfplan" ] || file_has ... && check 0 || check 1`, and
# a leading disjunction makes the verdict unattributable to either operand, so
# negative_only.py classified the `-out=` string not at all and no gate watched
# whether the plan file is named with the underscore. The operand that was
# deleted never decides: `consume_plan` in scripts/up.sh removes PLAN_OUT on
# success AND on failure, so no plan file survives to be tested by the time
# this line runs, and the `[ -f ]` before the `||` is therefore always FALSE.
#
# AN EARLIER VERSION OF THIS COMMENT CITED A BASH -x TRACE for that, and the
# round-1 review of R-70 was right to reject it: the trace's own grep looked
# for `[ -f`, while xtrace renders the word as `'['`, so its "0 occurrences"
# could not tell ABSENT from PRESENT-AND-FALSE. The conclusion survives on the
# evidence above; the citation did not, and is replaced rather than repeated.
# Dropping the operand cannot weaken the case either way: the call log is
# written whether or not a plan file is left behind.
file_has "$WORK/calls.log" "-out=up_remote_dns.tfplan" \
  && check "and its plan file is normalised too" 0 \
  || check "and its plan file is normalised too" 1

# CASE 12 — the INTERRUPT traps, armed BEFORE the plan and covering a signal
# that arrives OUTSIDE the plan window (during up.sh's prompt — the likeliest
# Ctrl-C in practice, and the case M-09 proved the plan-window fixtures cannot
# reach). A targeted plan left on disk is the M-09 hazard with a partial graph.
# =============================================================================
set -m
for sig in TERM INT; do
  case "$sig" in TERM) want_rc=143 ;; *) want_rc=130 ;; esac
  P="$WORK/c12_$sig"; scratch_project "$P" yes false
  make_stubs "$WORK/bin12_$sig" terraform slow
  ( cd "$P" && exec env -i PATH="$WORK/bin12_$sig" HOME="$WORK" \
    /bin/bash scripts/up_level.sh network </dev/null >/dev/null 2>&1 ) &
  SW_PID=$!
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    [ -f "$P/up_network.tfplan" ] && break
    sleep 0.25
  done
  [ -f "$P/up_network.tfplan" ] \
    && check "[$sig] the plan exists before the interrupt" 0 \
    || check "[$sig] the plan exists before the interrupt" 1
  SW_PGID="$(ps -o pgid= -p "$SW_PID" 2>/dev/null | tr -d ' ')"
  [ -n "$SW_PGID" ] && kill -"$sig" -"$SW_PGID" 2>/dev/null
  wait "$SW_PID" 2>/dev/null
  SW_RC=$?
  for _ in 1 2 3 4 5 6 7 8; do
    [ -f "$P/up_network.tfplan" ] || break
    sleep 0.25
  done
  [ -f "$P/up_network.tfplan" ] \
    && check "[$sig] an INTERRUPTED run leaves no plan file behind" 1 \
    || check "[$sig] an INTERRUPTED run leaves no plan file behind" 0
  [ "$SW_RC" -eq "$want_rc" ] \
    && check "[$sig] an INTERRUPTED run exits $want_rc (128+signo)" 0 \
    || check "[$sig] an INTERRUPTED run exits $want_rc (128+signo)" 1

  # OUTSIDE THE PLAN WINDOW: the plan stub completes, up.sh lingers, and the
  # signal can only land while up.sh holds the foreground.
  P="$WORK/c12u_$sig"; scratch_project "$P" yes false
  make_stubs "$WORK/bin12u_$sig" terraform
  printf '%s\n' '#!/bin/bash' ': > "$PWD/up_started"' 'sleep 20' \
    > "$P/scripts/up.sh"
  ( cd "$P" && exec env -i PATH="$WORK/bin12u_$sig" HOME="$WORK" \
    /bin/bash scripts/up_level.sh network </dev/null >/dev/null 2>&1 ) &
  SW_PID=$!
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    [ -f "$P/up_started" ] && break
    sleep 0.25
  done
  { [ -f "$P/up_started" ] && [ -f "$P/up_network.tfplan" ]; } \
    && check "[$sig] up.sh is running, and the plan exists, before the signal" 0 \
    || check "[$sig] up.sh is running, and the plan exists, before the signal" 1
  SW_PGID="$(ps -o pgid= -p "$SW_PID" 2>/dev/null | tr -d ' ')"
  [ -n "$SW_PGID" ] && kill -"$sig" -"$SW_PGID" 2>/dev/null
  wait "$SW_PID" 2>/dev/null
  SW_RC=$?
  for _ in 1 2 3 4 5 6 7 8; do
    [ -f "$P/up_network.tfplan" ] || break
    sleep 0.25
  done
  [ -f "$P/up_network.tfplan" ] \
    && check "[$sig] interrupted DURING up.sh: no plan file is left behind" 1 \
    || check "[$sig] interrupted DURING up.sh: no plan file is left behind" 0
done
set +m

# CASE 13 — THE TASK LAYER. go-task sets template VARIABLES, not environment
# variables, so `task up:network INPUT=x` silently ignored the input until an
# `env:` block was added — the defect review found in M-06's and M-09's
# Taskfiles both. And `up:incremental` must run the levels SEQUENTIALLY, in the
# derived order: `deps:` would run them in parallel (measured — see the header),
# which the dependency graph and PRD B5's single-writer model both forbid.
# =============================================================================
# ONE ORDER, TWO FILES — asserted so they cannot drift. `up_level.sh` defines
# LEVEL_ORDER; `Taskfile.yml`'s up:incremental lists its own `- task: up:<level>`
# sequence. They are separate texts, so nothing but this assertion stops them
# disagreeing — and a Taskfile description claimed LEVEL_ORDER was "the single
# definition both read from", which was simply false. Reordering LEVEL_ORDER
# survived the whole battery before this existed, because the script uses it
# only for membership and messages. Derived from both files, not typed.
SCRIPT_ORDER="$(sed -n 's/^LEVEL_ORDER="\(.*\)"$/\1/p' "$SELF_DIR/scripts/up_level.sh")"
# Extracted from the up:incremental BLOCK, not the whole file: the pattern
# `^      - task: up:` is unique today, but M-11's CI wiring could plausibly add
# such a line elsewhere and turn this into a spurious failure.
TASKFILE_ORDER="$(sed -n '/^  up:incremental:/,/^  [a-z][a-z:-]*:$/p' \
                    "$SELF_DIR/Taskfile.yml" \
                  | sed -n 's/^      - task: up:\(.*\)$/\1/p' \
                  | tr '\n' ' ' | tr '-' '_' | sed 's/ *$//')"
[ -n "$SCRIPT_ORDER" ] && check "up_level.sh declares a LEVEL_ORDER to compare" 0 \
                       || check "up_level.sh declares a LEVEL_ORDER to compare" 1
[ -n "$TASKFILE_ORDER" ] && check "up:incremental lists levels to compare" 0 \
                         || check "up:incremental lists levels to compare" 1
[ "$SCRIPT_ORDER" = "$TASKFILE_ORDER" ] \
  && check "the script's LEVEL_ORDER and up:incremental's order AGREE" 0 \
  || check "the script's LEVEL_ORDER and up:incremental's order AGREE" 1
[ "$SCRIPT_ORDER" = "$ORDER" ] \
  && check "and both match the order this suite asserts" 0 \
  || check "and both match the order this suite asserts" 1

# THE ORDER ITSELF, ANCHORED TO main.tf's EDGES — not just to the hand-typed
# $ORDER above. Until this existed the order was pinned only for CONSISTENCY
# across the three texts that carry it, and review measured the cost: reordering
# all three to put aks BEFORE identity passed the entire suite, even though
# main.tf gives module "aks" an explicit `depends_on = [..., module.identity]`.
# So the edges are derived here and each one is required to run forwards in
# LEVEL_ORDER.
#
# COMMENTS ARE STRIPPED FIRST, and that is not incidental: the identity block
# contains the words `module.access` inside a comment, and reading it as an edge
# invents an identity->access->aks->identity CYCLE that main.tf does not have.
# A first hand-derivation of this graph fell for exactly that.
#
# THREE LIMITS OF THIS DERIVATION, stated rather than left to be discovered:
#   * `#` and `//` are stripped; HCL's `/* */` is NOT, so a block comment
#     mentioning a module would invent a phantom edge. That direction fails
#     LOUDLY (a spurious failure, not a false green), which is the safe way round.
#   * only main.tf's module blocks are read, so an edge routed through a root
#     local would be invisible. Verified zero today: `grep 'module\.' locals.tf`
#     finds nothing.
#   * a reference on the SAME line as `module "x" {` is never scanned — that
#     line is consumed by the block-header rule. Unreachable rather than
#     merely unlikely: HCL rejects an argument on a block's opening line
#     ("Invalid single-argument block definition" unless the block also closes
#     on that line), so `terraform validate` fails before this suite runs.
# Both strips are proven load-bearing: with a `#` or `//` comment naming a
# module inside a block body, removing the corresponding `sub()` makes the
# phantom edge appear and fails the order check.
EDGES="$(awk '
  /^module "/ { m = $2; gsub(/"/, "", m); next }
  /^}/        { m = ""; next }
  m != "" {
    line = $0
    sub(/#.*/, "", line); sub(/\/\/.*/, "", line)
    while (match(line, /module\.[a-z_]+/)) {
      d = substr(line, RSTART + 7, RLENGTH - 7)
      if (d != m) print m " " d
      line = substr(line, RSTART + RLENGTH)
    }
  }
' "$SELF_DIR/main.tf")"
[ -n "$EDGES" ] \
  && check "main.tf declares inter-module edges to check the order against" 0 \
  || check "main.tf declares inter-module edges to check the order against" 1
# index of a level within LEVEL_ORDER, 1-based; 0 when absent
_idx() {
  local want="$1" i=0 l
  for l in $SCRIPT_ORDER; do i=$((i + 1)); [ "$l" = "$want" ] && { echo "$i"; return; }; done
  echo 0
}
_bad_edges=''
while IFS=' ' read -r _consumer _dep; do
  [ -n "$_consumer" ] || continue
  _ci="$(_idx "$_consumer")"; _di="$(_idx "$_dep")"
  { [ "$_ci" -eq 0 ] || [ "$_di" -eq 0 ]; } && continue
  if [ "$_di" -ge "$_ci" ]; then
    case " $_bad_edges " in
      *" $_dep->$_consumer "*) ;;                      # already reported
      *) _bad_edges="$_bad_edges $_dep->$_consumer" ;;
    esac
  fi
done <<<"$EDGES"
[ -z "$_bad_edges" ] \
  && check "every main.tf edge runs FORWARDS in LEVEL_ORDER" 0 \
  || check "every main.tf edge runs FORWARDS in LEVEL_ORDER ($_bad_edges)" 1

# ANCHORED TO main.tf, which is what makes the word "derived" true. Until this
# existed, three files carried the level list and NOTHING read the modules they
# name: renaming `module "bastion"` to `module "jumpbox"` in main.tf alone left
# the suite at 99/0, and the behavioural consequence is the exact failure the
# script's own `_known` guard exists to prevent — `task up:bastion` passes the
# guard, targets a module that does not exist, and terraform exits 0 having
# planned nothing, so the run prints "nothing to do — already converged" about
# a bastion that was never built. Compared as SETS, because main.tf's block
# order is not a dependency order and must not be mistaken for one.
# Compared WITHOUT `sort`, deliberately: the first version piped through it and
# failed on a restricted PATH that had no sort — loudly, which was the right
# direction, but a set comparison needs no external tool at all.
MAINTF_MODULES="$(sed -n 's/^module "\([a-z_]*\)".*/\1/p' "$SELF_DIR/main.tf")"
[ -n "$MAINTF_MODULES" ] \
  && check "main.tf declares modules to compare against" 0 \
  || check "main.tf declares modules to compare against" 1
_missing_lvl=''   # in main.tf, absent from LEVEL_ORDER
while IFS= read -r _m; do
  [ -n "$_m" ] || continue
  _hit=0; for _l in $SCRIPT_ORDER; do [ "$_l" = "$_m" ] && _hit=1; done
  [ "$_hit" = "1" ] || _missing_lvl="$_missing_lvl $_m"
done <<<"$MAINTF_MODULES"
_extra_lvl=''     # in LEVEL_ORDER, absent from main.tf
for _l in $SCRIPT_ORDER; do
  _hit=0
  while IFS= read -r _m; do [ "$_l" = "$_m" ] && _hit=1; done <<<"$MAINTF_MODULES"
  [ "$_hit" = "1" ] || _extra_lvl="$_extra_lvl $_l"
done
{ [ -z "$_missing_lvl" ] && [ -z "$_extra_lvl" ]; } \
  && check "LEVEL_ORDER is EXACTLY main.tf's set of modules" 0 \
  || check "LEVEL_ORDER is EXACTLY main.tf's set of modules" 1

TASK_BIN="$(command -v task 2>/dev/null)"
if [ -z "$TASK_BIN" ]; then
  skip_check "every up:<level> task exists (go-task not on PATH)"
  skip_check "up:<level> targets that level (go-task not on PATH)"
  skip_check "[up:network] INPUT=<path> reads THAT file (go-task not on PATH)"
  skip_check "[up:network] the named input reaches the PLANNER (go-task not on PATH)"
  skip_check "[up:identity] INPUT=<path> reads THAT file (go-task not on PATH)"
  skip_check "[up:identity] the named input reaches the PLANNER (go-task not on PATH)"
  skip_check "[up:egress] INPUT=<path> reads THAT file (go-task not on PATH)"
  skip_check "[up:egress] the named input reaches the PLANNER (go-task not on PATH)"
  skip_check "[up:aks] INPUT=<path> reads THAT file (go-task not on PATH)"
  skip_check "[up:aks] the named input reaches the PLANNER (go-task not on PATH)"
  skip_check "[up:bastion] INPUT=<path> reads THAT file (go-task not on PATH)"
  skip_check "[up:bastion] the named input reaches the PLANNER (go-task not on PATH)"
  skip_check "[up:access] INPUT=<path> reads THAT file (go-task not on PATH)"
  skip_check "[up:access] the named input reaches the PLANNER (go-task not on PATH)"
  skip_check "[up:remote-dns] INPUT=<path> reads THAT file (go-task not on PATH)"
  skip_check "[up:remote-dns] the named input reaches the PLANNER (go-task not on PATH)"
  skip_check "up:incremental INPUT=<path> reaches EVERY level (go-task not on PATH)"
  skip_check "up:incremental exists (go-task not on PATH)"
  skip_check "up:incremental runs every level (go-task not on PATH)"
  skip_check "up:incremental runs them in dependency order (go-task not on PATH)"
  skip_check "up:incremental is SEQUENTIAL — each level applies before the next plans (go-task not on PATH)"
  skip_check "up:incremental STOPS at the first failing level (go-task not on PATH)"
else
  P="$WORK/c13"; scratch_project "$P" yes false
  cp "$SELF_DIR/Taskfile.yml" "$P/Taskfile.yml"
  make_stubs "$WORK/bin13" terraform
  ln -sf "$TASK_BIN" "$WORK/bin13/task"
  TL="$(cd "$P" && env -i PATH="$WORK/bin13" HOME="$WORK" task --list 2>&1)"
  _missing=''
  for lvl in $LEVELS; do
    _t="up:$(echo "$lvl" | tr '_' '-')"
    has "$TL" "$_t" || _missing="$_missing $_t"
  done
  [ -z "$_missing" ] && check "every up:<level> task exists" 0 \
                     || check "every up:<level> task exists" 1
  make_stubs "$WORK/bin13" terraform
  ln -sf "$TASK_BIN" "$WORK/bin13/task"
  (cd "$P" && env -i PATH="$WORK/bin13" HOME="$WORK" task up:aks >/dev/null 2>&1)
  file_has "$WORK/calls.log" "-target=module.aks " \
    && check "up:<level> targets that level" 0 \
    || check "up:<level> targets that level" 1

  # EVERY LEVEL, not one. go-task sets template VARIABLES, not environment
  # variables, so each task needs its own `env: INPUT: '{{.INPUT}}'` block —
  # and the first version of this fixture drove only `up:network`, leaving the
  # defect unfalsifiable on the other six. Removing the env block from
  # `up:aks` alone kept the suite green while `task up:aks INPUT=x` silently
  # planned against the DEFAULT input. That is the same defect review found in
  # M-06's and M-09's Taskfiles, left open on 6 of 7 new tasks.
  printf 'execution:\n  humanInteraction: false\n  confirmDestroy: false\n' \
    > "$P/inputs/named.yaml"
  for lvl in $LEVELS; do
    _t="up:$(echo "$lvl" | tr '_' '-')"
    make_stubs "$WORK/bin13" terraform
    ln -sf "$TASK_BIN" "$WORK/bin13/task"
    T_OUT="$(cd "$P" && env -i PATH="$WORK/bin13" HOME="$WORK" \
            task "$_t" INPUT=inputs/named.yaml 2>&1)"
    has "$T_OUT" "inputs/named.yaml" \
      && check "[$_t] INPUT=<path> reads THAT file" 0 \
      || check "[$_t] INPUT=<path> reads THAT file" 1
    file_has "$WORK/calls.log" "-var input_file=inputs/named.yaml" \
      && check "[$_t] the named input reaches the PLANNER" 0 \
      || check "[$_t] the named input reaches the PLANNER" 1
  done
  # AND THROUGH up:incremental, the one entry point that carries the input
  # through seven gated applies in a row.
  make_stubs "$WORK/bin13" terraform
  ln -sf "$TASK_BIN" "$WORK/bin13/task"
  (cd "$P" && env -i PATH="$WORK/bin13" HOME="$WORK" \
    task up:incremental INPUT=inputs/named.yaml >/dev/null 2>&1)
  _wrong=0
  while IFS= read -r _l; do
    case "$_l" in
      *"| plan -target="*) case "$_l" in *"input_file=inputs/named.yaml"*) ;; *) _wrong=1 ;; esac ;;
    esac
  done < "$WORK/calls.log"
  [ "$_wrong" -eq 0 ] \
    && check "up:incremental INPUT=<path> reaches EVERY level's planner" 0 \
    || check "up:incremental INPUT=<path> reaches EVERY level's planner" 1

  has "$TL" "up:incremental" && check "up:incremental exists" 0 \
                             || check "up:incremental exists" 1
  make_stubs "$WORK/bin13" terraform
  ln -sf "$TASK_BIN" "$WORK/bin13/task"
  (cd "$P" && env -i PATH="$WORK/bin13" HOME="$WORK" task up:incremental >/dev/null 2>&1)
  # WHAT ORDER DID THE TARGETS ACTUALLY ARRIVE IN? Read back from the call log,
  # not from the Taskfile's text: the Taskfile listing something in order proves
  # nothing about execution order, which is the entire `deps:` trap.
  SEEN=''
  while IFS= read -r _l; do
    case "$_l" in
      *"| plan -target=module."*)
        _m="${_l#*-target=module.}"; _m="${_m%% *}"
        SEEN="$SEEN $_m" ;;
    esac
  done < "$WORK/calls.log"
  _want=''; for lvl in $ORDER; do _want="$_want $lvl"; done
  [ "$SEEN" = "$_want" ] \
    && check "up:incremental runs them in dependency order" 0 \
    || check "up:incremental runs them in dependency order" 1
  _n=0; for _x in $SEEN; do _n=$((_n + 1)); done
  [ "$_n" -eq 7 ] && check "up:incremental runs every level" 0 \
                  || check "up:incremental runs every level" 1
  # SEQUENTIAL, proven by the INTERLEAVING in the call log rather than by the
  # absence of leftovers. The first version of this assertion checked that no
  # `up_<level>.tfplan` files remained, and it PASSED while nothing had run at
  # all — vacuous in exactly the way this repo has caught four times now. What
  # is asserted instead is the full verb sequence: each level's plan must be
  # FOLLOWED BY ITS OWN apply before the next level's plan appears. Under
  # `deps:` the plans would cluster at the front, which this shape rejects.
  SEQ=''
  while IFS= read -r _l; do
    case "$_l" in
      *"| plan -target=module."*)
        _m="${_l#*-target=module.}"; _m="${_m%% *}"; SEQ="$SEQ plan:$_m" ;;
      *"| apply "*"up_"*)
        _m="${_l##*up_}"; _m="${_m%.tfplan*}"; SEQ="$SEQ apply:$_m" ;;
    esac
  done < "$WORK/calls.log"
  _wantseq=''
  for lvl in $ORDER; do _wantseq="$_wantseq plan:$lvl apply:$lvl"; done
  [ "$SEQ" = "$_wantseq" ] \
    && check "up:incremental is SEQUENTIAL — each level applies before the next plans" 0 \
    || check "up:incremental is SEQUENTIAL — each level applies before the next plans" 1
  # AND IT STOPS AT THE FIRST FAILURE, rather than carrying on to apply later
  # levels against a half-built earlier one.
  make_stubs "$WORK/bin13" terraform 1
  ln -sf "$TASK_BIN" "$WORK/bin13/task"
  (cd "$P" && env -i PATH="$WORK/bin13" HOME="$WORK" task up:incremental >/dev/null 2>&1)
  SEEN2=''
  while IFS= read -r _l; do
    case "$_l" in
      *"| plan -target=module."*)
        _m="${_l#*-target=module.}"; _m="${_m%% *}"
        SEEN2="$SEEN2 $_m" ;;
    esac
  done < "$WORK/calls.log"
  [ "$SEEN2" = " network" ] \
    && check "up:incremental STOPS at the first failing level" 0 \
    || check "up:incremental STOPS at the first failing level" 1
fi

# CASE 14 — AN INVARIANT OVER EVERY RUN IN THIS FILE, read from the
# never-truncated log and PLACED LAST so it actually covers every run. M-09
# learned this the hard way twice: once by putting the equivalent mid-file, and
# once by appending a whole sweep after it.
# =============================================================================
EVERY_CALL=''
[ -r "$WORK/all_calls.log" ] && IFS= read -r -d '' 2>/dev/null EVERY_CALL < "$WORK/all_calls.log"
[ -n "$EVERY_CALL" ] || die "the accumulated call log is empty — nothing was verified"
has "$EVERY_CALL" "$P_R67_APPLY_AUTO_APPROVE" \
  && check "no run in this file ever applied with -auto-approve" 1 \
  || check "no run in this file ever applied with -auto-approve" 0
has "$EVERY_CALL" "$P_R67_OUT_TFPLAN" \
  && check "no run ever wrote the default tfplan" 1 \
  || check "no run ever wrote the default tfplan" 0
has "$EVERY_CALL" "plan -target=module." \
  && check "the accumulated log really holds targeted plans" 0 \
  || check "the accumulated log really holds targeted plans" 1

# =============================================================================
echo
echo "test_m10_up_level: $pass passed, $fail failed, $skipped skipped"
[ "$skipped" -eq 0 ] || echo "  NOTE: skipped assertions are NOT evidence — see the SKIP lines above."
[ "$fail" -eq 0 ] || exit 1
