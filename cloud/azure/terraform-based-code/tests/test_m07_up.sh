#!/usr/bin/env bash
# =============================================================================
# tests/test_m07_up.sh — shell test for M-07's `up` task (scripts/up.sh).
# Tracker M-07: "`up` task (interactive apply; `-auto-approve` in CI) (U1)",
# dep M-06, Acceptance **"gated apply"**.
#
# THIS IS THE ONLY TASK IN EPIC M THAT CHANGES INFRASTRUCTURE, so the suite is
# weighted towards what must NOT happen. Four properties carry the safety:
#
#   U1  (PRD.md:248) apply requires interactive approval by default.
#   U7  (PRD.md:250) humanInteraction:false applies the SAVED plan
#                    non-interactively. Local default true, CI default false.
#   U8  (PRD.md:251) any delete/replace needs confirmDestroy:true OR an
#                    interactive elevated confirmation (re-type the address).
#                    With humanInteraction:false AND confirmDestroy:false a
#                    plan containing destroys must FAIL FAST "instead of nuking
#                    silently".
#   +   `up` applies the SAVED PLAN and never re-plans. `terraform apply
#       <planfile>` is already non-interactive, so terraform itself provides NO
#       approval step here — every gate in this task is one this script
#       implements. Re-planning would apply something the operator never saw.
#
# THE PTY MATTERS. "Interactive approval" cannot be tested by piping stdin: the
# script must refuse to prompt when stdin is not a terminal (otherwise CI hangs
# until it times out), so a piped-stdin test would only ever exercise the
# refusal. `script -qec` allocates a real pty, which is how CASES 10-13 drive
# the approval and the elevated destroy confirmation for real.
#
# DISK-CHEAP (M-02's lesson): no case copies the project. Stub PATHs hold the
# stubs plus symlinked real `rm`/`jq`/`yq` — those are not under test, and
# withholding a binary the case is not about produces a FALSE NEGATIVE, which
# is exactly what happened in M-06 when `rm` was missing.
#
# NO ASSERTION USES A PIPELINE (R-34): `printf | grep -q` under `pipefail`
# returns 141 when grep exits first and printf takes SIGPIPE, so the assertion
# fails while the string is present. The helpers below are fork-free.
#
# Usage: bash tests/test_m07_up.sh
# =============================================================================
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UP="${SELF_DIR}/scripts/up.sh"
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
# One call per assertion that did not run, so the skipped total is DERIVED from
# the calls rather than typed — M-06 typed it and was wrong by two.
skip_check() { skipped=$((skipped + 1)); echo "SKIP: $1"; }
die() { echo "FATAL: $*" >&2; exit 99; }

has() { [[ $1 == *"$2"* ]]; }
has_i() { local h=${1,,} n=${2,,}; [[ $h == *"$n"* ]]; }
file_has() {
  local c=''
  [ -r "$1" ] || die "file_has: cannot read '$1'"
  IFS= read -r -d '' 2>/dev/null c < "$1"
  [[ $c == *"$2"* ]]
}

# ---- a minimal scratch project ----------------------------------------------
# scratch_project <dir> <init: yes|providers|no> <human: true|false>
#                 <confirmDestroy: true|false> [plan: yes|no]
scratch_project() {
  local d="$1" init="$2" human="$3" cd_="$4" plan="${5:-yes}"
  rm -rf "$d"; mkdir -p "$d/scripts" "$d/inputs"
  cp "$UP" "$d/scripts/up.sh"
  printf 'terraform {\n  required_version = ">= 1.7.0"\n}\n' > "$d/versions.tf"
  # "omit" writes the key out entirely, which is how the DEFAULTS get tested.
  # Every fixture used to write both keys, so flipping either default in the
  # script changed nothing the suite could see — and the defaults are the
  # safety-critical part: a missing key must never be the one that lets a
  # destroy through.
  { echo "execution:"
    [ "$human" != "omit" ] && echo "  humanInteraction: $human"
    [ "$cd_" != "omit" ] && echo "  confirmDestroy: $cd_"
    echo "config:"
    echo "  location: westeurope"
  } > "$d/inputs/input.example.yaml"
  case "$init" in
    yes)       mkdir -p "$d/.terraform"; : > "$d/.terraform/terraform.tfstate" ;;
    providers) mkdir -p "$d/.terraform" ;;
    no)        : ;;
  esac
  [ "$plan" = "yes" ] && echo "SAVED PLAN BODY" > "$d/tfplan"
  return 0
}

# ---- stubs -------------------------------------------------------------------
# make_stubs <dir> <iac> <actions> [applyrc: 0|1] [showmode: clean|noise|junk|nokeys]
#                                  [withhold: ""|jq]
#
# `showmode` and `withhold` exist for the FAIL-CLOSED cases. The destroy gate
# reads `show -json`, and every way that read can go wrong used to produce an
# EMPTY destroy list — indistinguishable from "destroys nothing" — so the whole
# U8 block was skipped and a cluster replacement applied unguarded. Reproducing
# that needs a stub that can emit stderr noise, junk, or a JSON document with no
# resource_changes, and a PATH that can withhold jq.
#
# `show -json <plan>` emits a real plan-JSON shape so the script's destroy
# detection walks resource_changes[] exactly as it will in production, with the
# REAL jq. Faking the detection would leave the one thing U8 depends on untested.
make_stubs() {
  local d="$1" iac="$2" actions="$3" applyrc="${4:-0}"
  local showmode="${5:-clean}" withhold="${6:-}" planmode="${7:-ok}"
  # `planmode` exists only because of R-46. Until then `up` never ran `plan`,
  # so the stub needed no `plan` arm at all and every `plan` fell through to
  # `*) exit 0` -- which writes no file. R-46's `--partial` plans TO A FILE and
  # then reads it back, so a stub that silently writes nothing would make the
  # fail-closed path fire on every case and prove nothing about any of them.
  #   ok      plan writes the -out file and succeeds
  #   rc1     plan FAILS (exit 1)
  #   nofile  plan "succeeds" and writes NOTHING -- the shape a full disk, a
  #           read-only directory or a killed process leaves behind
  rm -rf "$d"; mkdir -p "$d"
  CALLS="$d/../calls.log"; : > "$CALLS"
  ALL_CALLS="$d/../all_calls.log"; : >> "$ALL_CALLS"
  # R-50: ARGV ONE PER LINE, AND WHY `$CALLS` CANNOT SERVE.
  # The two logs above record `"$*"`, which JOINS argv with spaces -- so an
  # address containing a space is indistinguishable from two separate
  # arguments, which is exactly the difference between `"${TARGET_ARGS[@]}"`
  # and `${TARGET_ARGS[*]}`. O-08 round 13 mutated that and the mutant SURVIVED
  # at 187/187 for this reason. A one-arg-per-line log can tell them apart.
  ARGV_LOG="$d/../argv.log"; : > "$ARGV_LOG"

  # `bash` and `head` are here for the reason M-06 learned the hard way: a
  # stub PATH that withholds a binary the case is NOT about produces a FALSE
  # NEGATIVE. Without `bash`, up.sh's `bash scripts/approve.sh` failed with
  # "command not found", which the script correctly read as a refusal — so
  # CASE 14's "approve.sh ran" assertion failed while two of its three
  # assertions PASSED for entirely the wrong reason (the abort was real, the
  # cause was not). Withhold only what the case is testing.
  local real
  for b in rm jq yq cat bash head; do
    [ "$b" = "$withhold" ] && continue
    real="$(command -v "$b")" || die "make_stubs: no $b on PATH to link"
    ln -sf "$real" "$d/$b"
  done

  # EVERY plan fixture carries `format_version`, because every document real
  # terraform emits does. The fixtures were bare `{"resource_changes":[...]}`
  # until the shape guard landed and refused all of them at once — they had
  # never been documents terraform could produce, which made them weaker
  # evidence than they looked.
  local json
  case "$actions" in
    create)  json='{"format_version":"1.2","resource_changes":[{"address":"module.network.azurerm_virtual_network.vnet","change":{"actions":["create"]}}]}' ;;
    update)  json='{"format_version":"1.2","resource_changes":[{"address":"module.aks.azurerm_kubernetes_cluster.this","change":{"actions":["update"]}}]}' ;;
    delete)  json='{"format_version":"1.2","resource_changes":[{"address":"module.bastion.azurerm_bastion_host.this","change":{"actions":["delete"]}}]}' ;;
    replace) json='{"format_version":"1.2","resource_changes":[{"address":"module.aks.azurerm_kubernetes_cluster.this","change":{"actions":["delete","create"]}}]}' ;;
    none)    json='{"format_version":"1.2","resource_changes":[]}' ;;
    # `forget` is the RETAIN path. (This cited
    # `removed { lifecycle { destroy = false } }` until the O-04 round-2 review
    # found it: O-03 measured `removed {}` unusable here and retain ships as
    # `task retain` / `terraform state rm`. The FIXTURE is unaffected — what
    # matters is the `forget` ACTION in the plan JSON, whatever produces it.)
    # drops a resource from state without touching infrastructure (Tracker
    # O-03), so U8 must NOT gate it. up.sh says so in a comment ending "Do not
    # 'fix' that by adding it" — and nothing asserted it: adding `forget` to
    # the selector left the suite fully green. Once O-03 lands, that mutation
    # would make `task up` fail-fast on every retain in CI.
    forget)  json='{"format_version":"1.2","resource_changes":[{"address":"module.bastion.azurerm_bastion_host.this","change":{"actions":["forget"]}}]}' ;;
    # A LEGAL address containing a SPACE. `for_each` keys are arbitrary
    # strings, so this is ordinary in this repo (access role assignments are
    # keyed by name). With the listing unquoted it split across two lines, so
    # the operator was shown a mangled address and asked to re-type it.
    # DELETES WITH EMPTY ADDRESSES. The U8 gate used to ask whether the joined
    # address TEXT was non-empty, which is a different question from whether
    # there are destroys: empty addresses collapse to nothing and the whole
    # block was skipped. Measured applying ungated. Real terraform always
    # populates `address`, so this fixture is about the SHAPE OF THE QUESTION
    # the gate asks, not about a document terraform emits.
    # THE ADDRESS SHAPES, as a family rather than one at a time. Rounds 4-9
    # each closed a single shape whose fixture existed; the rule now enforced
    # in up.sh is that every counted destroy has a string, non-empty address
    # free of CONTROL CHARACTERS — "an address the operator can SEE and
    # RE-TYPE". These are one rule, not seven patches. The widening from "no
    # newline" to "no control character" was itself forced by an eighth shape
    # (a NUL byte), which is why the scope decision is written once in up.sh
    # rather than re-argued per shape.
    # `nladdr` is the round-8 bypass: a leading newline split into lines the
    # old counter re-balanced, so the count/name agreement passed, the listing
    # looked normal, and FIRST_DESTROY was empty — a bare ENTER confirmed it.
    nladdr)  json='{"format_version":"1.2","resource_changes":[{"address":"\nmodule.aks.azurerm_kubernetes_cluster.this","change":{"actions":["delete","create"]}}]}' ;;
    # CONTROL CHARACTERS, written as \uXXXX escapes — which is also the real
    # mechanism: the escape survives bash command substitution as plain ASCII
    # and jq decodes it into an actual control character afterwards. A NUL
    # passed the earlier "no newline" rule (string, length 1, no newline) and
    # then VANISHED at the jq->bash boundary, because command substitution
    # drops NUL bytes: the name arrived empty, the counting loop dropped the
    # line, and the destroy count under-read by one. A carriage return did not
    # bypass the gate but overprinted the address on the terminal, showing the
    # operator a resource that was not the one in the plan.
    nuladdr)  json='{"format_version":"1.2","resource_changes":[{"address":"\u0000","change":{"actions":["delete","create"]}}]}' ;;
    nuladdr2) json='{"format_version":"1.2","resource_changes":[{"address":"\u0000","change":{"actions":["delete"]}},{"address":"module.aks.real","change":{"actions":["delete"]}}]}' ;;
    # A LEGITIMATE address containing NON-ASCII text. `for_each` keys are free
    # text from input.yaml (modules/access/main.tf keys on `ra.role`), so this
    # is an ordinary address, not a curiosity. It exists to catch OVER-
    # refusal: the control arm below uses a pure-ASCII address and therefore
    # only catches a rule that refuses EVERYTHING, while the realistic slip is
    # one character — `. == 127` becoming `. >= 127` — which refuses every
    # non-ASCII address and left the suite fully green.
    utf8addr) json='{"format_version":"1.2","resource_changes":[{"address":"module.access.azurerm_role_assignment.this[\"caf\u00e9\"]","change":{"actions":["delete"]}}]}' ;;
    tabaddr)  json='{"format_version":"1.2","resource_changes":[{"address":"module.aks\u0009cluster","change":{"actions":["delete"]}}]}' ;;
    deladdr)  json='{"format_version":"1.2","resource_changes":[{"address":"module.aks\u007fcluster","change":{"actions":["delete"]}}]}' ;;
    craddr)   json='{"format_version":"1.2","resource_changes":[{"address":"harmless\u000dmodule.aks.cluster","change":{"actions":["delete"]}}]}' ;;
    noaddr)  json='{"format_version":"1.2","resource_changes":[{"change":{"actions":["delete"]}}]}' ;;
    numaddr) json='{"format_version":"1.2","resource_changes":[{"address":42,"change":{"actions":["delete"]}}]}' ;;
    emptyaddr) json='{"format_version":"1.2","resource_changes":[{"address":"","change":{"actions":["delete"]}},{"address":"","change":{"actions":["delete","create"]}}]}' ;;
    spaced)  json='{"format_version":"1.2","resource_changes":[{"address":"module.access.azurerm_role_assignment.this[\"my key\"]","change":{"actions":["delete"]}}]}' ;;
    # A REALISTIC plan: several changes with the destroy NOT first. Every other
    # fixture has exactly one entry, so `.resource_changes[]?` could be
    # narrowed to `.resource_changes[0]?` with the whole suite still green —
    # the one line U8 rests on, unproven for any real plan.
    mixed)   json='{"format_version":"1.2","resource_changes":[{"address":"module.network.azurerm_virtual_network.vnet","change":{"actions":["create"]}},{"address":"module.identity.azurerm_user_assigned_identity.cp","change":{"actions":["update"]}},{"address":"module.bastion.azurerm_bastion_host.this","change":{"actions":["delete"]}},{"address":"module.aks.azurerm_kubernetes_cluster.this","change":{"actions":["delete","create"]}},{"address":"module.egress.azurerm_firewall.this","change":{"actions":["create","delete"]}},{"address":"module.identity.azurerm_user_assigned_identity.kubelet","change":{"actions":["delete"],"deposed":"abc12345"}}]}' ;;
    # TWO rows, NEITHER destructive (R-46). Every other multi-row fixture
    # here destroys something, and `create`/`update` hold a single row -- so
    # there was no way to drive approve.sh's walk (which needs one row
    # APPROVED and one REJECTED to write a targets file) from a plan that U8
    # does not already gate. CASE 38 needs exactly that: the operator reviews
    # a plan with no destroy in it, and the destroy appears only in the
    # RE-PLAN. Without this fixture the saved plan's own gate fires first and
    # the case proves nothing about the re-plan -- which is what the first
    # draft of CASE 38 did.
    twobenign) json='{"format_version":"1.2","resource_changes":[{"address":"module.network.azurerm_virtual_network.vnet","change":{"actions":["create"]}},{"address":"module.identity.azurerm_user_assigned_identity.cp","change":{"actions":["update"]}}]}' ;;
    # TWO rows, the DESTROY FIRST, so approve.sh's walk can APPROVE the
    # destroy and SKIP the benign row -- which is the only way to build a
    # targeted set that contains a destroy. Until R-58 approve.sh REFUSED
    # that set, so no fixture could reach the path and none existed. The
    # destroy is first because the walk follows plan order and the keystrokes
    # have to be readable.
    destroyfirst) json='{"format_version":"1.2","resource_changes":[{"address":"module.bastion.azurerm_bastion_host.this","change":{"actions":["delete"]}},{"address":"module.network.azurerm_virtual_network.vnet","change":{"actions":["create"]}}]}' ;;
  esac
  case "$showmode" in
    junk)   json='not json at all' ;;
    # A REAL zero-resource plan, captured from terraform against a
    # resource-free config: `resource_changes` is marshalled with `omitempty`,
    # so it is ABSENT, not empty. This fixture asserted REFUSE for a round and
    # locked in a defect — the guard rejected a legitimate plan and told the
    # operator to re-run `task plan`, which reproduces the same document.
    nokeys) json='{"format_version":"1.2","terraform_version":"1.15.8","applyable":false,"complete":true,"errored":false,"planned_values":{"root_module":{}}}' ;;
    # PRESENT but null — the counterpart that must still REFUSE, so the
    # absent-vs-null distinction is itself mutation-proven rather than assumed.
    nullchanges) json='{"format_version":"1.2","resource_changes":null}' ;;
    # A TOP-LEVEL NON-OBJECT. `null | has("x")` is FALSE rather than an error,
    # so this took the ABSENT branch and applied ungated — a hole opened by the
    # fix for the previous one. Re-pointing `nokeys` to APPLY removed the only
    # assertion that had been covering it, so both directions now have their
    # own fixture.
    nulldoc)  json='null' ;;
    # An object that is not a plan at all: no format_version. Same branch,
    # same outcome before the shape check.
    wrongdoc) json='{"hello":"world"}' ;;
    # resource_changes present but an OBJECT. This used to reach the
    # extraction jq (rc 5); since the container type-check it is refused
    # earlier, so it is now a guard-level case, not an extraction-level one.
    # The comment said otherwise for a round — a stale claim about which line
    # was doing the work, which is the same defect class as a stale count.
    badshape) json='{"format_version":"1.2","resource_changes":{"a":1}}' ;;
    # resource_changes present but a SCALAR. This is the one that slipped
    # through the first fail-closed pass: `has()` is true for any value and
    # `.resource_changes[]?` swallows the error for null/string/number/bool,
    # so ONLY the object case errored — the wrong-shape case was caught
    # downstream by accident, not by the guard. Measured applying unguarded.
    scalarshape) json='{"format_version":"1.2","resource_changes":"oops-this-should-be-an-array"}' ;;
    # ELEMENT-level malformations. The container check passes and each of these
    # made `(.change.actions // [])` read as "no actions" — an element the
    # script could not read, counted as harmless. Measured on the real script:
    # `nullactions` APPLIED with confirmDestroy:false, printing the destroy
    # nowhere. The destroy is the SECOND element in each, so a guard that only
    # inspected the first would still pass them.
    # EVERY OTHER ELEMENT IS A READABLE CREATE, so the unreadable one is the
    # only thing that could be a destroy. A first draft put a readable destroy
    # alongside, and those fixtures refused for the WRONG REASON — the gate
    # fired on the element it COULD read, proving nothing about the one it
    # could not. The hazard is precisely "the element I cannot parse might be
    # the destroy", so the fixture has to make that the only possibility.
    nullactions) json='{"format_version":"1.2","resource_changes":[{"address":"module.network.vnet","change":{"actions":["create"]}},{"address":"module.aks.azurerm_kubernetes_cluster.this","change":{"actions":null}}]}' ;;
    noactions)   json='{"format_version":"1.2","resource_changes":[{"address":"module.network.vnet","change":{"actions":["create"]}},{"address":"module.aks.azurerm_kubernetes_cluster.this","change":{}}]}' ;;
    numactions)  json='{"format_version":"1.2","resource_changes":[{"address":"module.network.vnet","change":{"actions":["create"]}},{"address":"module.aks.azurerm_kubernetes_cluster.this","change":{"actions":99}}]}' ;;
    nonobject)   json='{"format_version":"1.2","resource_changes":[{"address":"module.network.vnet","change":{"actions":["create"]}},42]}' ;;
    # ELEMENT-level malformations ONE LAYER FURTHER IN. The container IS an
    # array and every element HAS an array `actions`, so the guard above
    # passes; what is wrong is a MEMBER of that array. `["delete"] |
    # index("delete")` finds the string, but `[["delete"]] | index("delete")`
    # searches for it AMONG the members and every member is an array, so it
    # returns null and the destroy became INVISIBLE. Measured on the shipped
    # script during M-07's re-validation (2026-09-17): each of these applied
    # at rc 0 with confirmDestroy:false, printing the destroy nowhere — the
    # same fail-open the clause above was written to close, one layer in.
    # Same fixture doctrine as the block above: the OTHER element is a
    # readable CREATE, so the member the script cannot read is the only thing
    # that could be a destroy, and a gate firing on the readable element
    # would prove nothing about the unreadable one.
    nestedactions) json='{"format_version":"1.2","resource_changes":[{"address":"module.network.vnet","change":{"actions":["create"]}},{"address":"module.aks.azurerm_kubernetes_cluster.this","change":{"actions":[["delete"]]}}]}' ;;
    objactions)    json='{"format_version":"1.2","resource_changes":[{"address":"module.network.vnet","change":{"actions":["create"]}},{"address":"module.aks.azurerm_kubernetes_cluster.this","change":{"actions":[{"delete":true}]}}]}' ;;
    nulmember)     json='{"format_version":"1.2","resource_changes":[{"address":"module.network.vnet","change":{"actions":["create"]}},{"address":"module.aks.azurerm_kubernetes_cluster.this","change":{"actions":[null]}}]}' ;;
    # A member that IS a string but names no action this script knows. This is
    # not a shape error at all, which is why a members-are-strings check alone
    # would still let it through: `index("delete")` is spelling- and
    # case-exact, so "Delete" reads as "destroys nothing". It is here for the
    # case that is actually plausible rather than merely constructible — a
    # future terraform RENAMING or adding a destroying action — where the only
    # safe answer is "I do not understand this plan", not "it destroys
    # nothing". That is the same rule up.sh states about itself.
    caseactions)   json='{"format_version":"1.2","resource_changes":[{"address":"module.network.vnet","change":{"actions":["create"]}},{"address":"module.aks.azurerm_kubernetes_cluster.this","change":{"actions":["Delete"]}}]}' ;;
    # THE OVER-REFUSAL CONTROL for that enum, and the reason it is safe to
    # fail closed on an unknown action: every benign action real terraform
    # emits must still APPLY. Without this fixture a too-narrow enum would
    # refuse ordinary plans while all four axes above stayed green — refusing
    # everything passes every fail-closed test there is.
    benignactions) json='{"format_version":"1.2","resource_changes":[{"address":"module.network.azurerm_virtual_network.vnet","change":{"actions":["no-op"]}},{"address":"module.aks.azurerm_kubernetes_cluster.this","change":{"actions":["read"]}},{"address":"module.identity.azurerm_user_assigned_identity.cp","change":{"actions":["update"]}},{"address":"module.bastion.azurerm_bastion_host.this","change":{"actions":["create"]}}]}' ;;
  esac

  if [ "$iac" != "none" ]; then
    {
      printf '#!/bin/bash\n'
      printf 'printf "%%s | %%s | %%s\\n" "$PWD" "${0##*/}" "$*" >> %s\n' "$CALLS"
      printf 'printf "%%s | %%s | %%s\\n" "$PWD" "${0##*/}" "$*" >> %s\n' "$ALL_CALLS"
      # R-50: the set-equality evidence. Written only on `apply`, so no other
      # case's log grows, and the snapshot is taken while the file still exists.
      # R-46 ADDED `plan` HERE, and the reason is the whole of CASE 35.
      # R-50's set-equality evidence used to live on the APPLY argv because
      # that is where `-target` was. R-46 moves the targets onto the PLAN, so
      # the evidence has to move with them or the case silently measures an
      # argv that can no longer contain what it is checking for.
      printf 'if [ "$1" = "apply" ] || [ "$1" = "plan" ]; then\n'
      printf '  { printf "=== $1\\n"; for _a in "$@"; do printf "%%s\\n" "$_a"; done; } >> %s\n' "$ARGV_LOG"
      printf 'fi\n'
      printf 'case "$1" in\n'
      # THE `plan` ARM (R-46). It honours `-out=` because up.sh now reads the
      # file back: `show -json` on a file that was never written is the
      # fail-closed path, not the happy one.
      printf '  plan)\n'
      if [ "$planmode" = "rc1" ]; then
        printf '    echo "Error: planning failed" >&2; exit 1 ;;\n'
      else
        printf '    _o=""; for _a in "$@"; do case "$_a" in -out=*) _o="${_a#-out=}" ;; esac; done\n'
        if [ "$planmode" != "nofile" ]; then
          printf '    [ -n "$_o" ] && echo "PARTIAL PLAN BODY" > "$_o"\n'
        fi
        printf '    echo "Plan: 1 to add, 0 to change, 0 to destroy."; exit 0 ;;\n'
      fi
      if [ "$showmode" = "partialclean" ] || [ "$showmode" = "driftdestroy" ] \
         || [ "$showmode" = "approveddestroy" ]; then
        # R-46: THE RE-PLANNED FILE IS A DIFFERENT DOCUMENT FROM THE SAVED
        # PLAN, and that difference IS the hazard this row closes. `--partial`
        # discards the reviewed plan and plans afresh, so what the second plan
        # contains is not what the operator walked. The stub models it by
        # answering `show -json` differently for `*.partial`:
        #   partialclean   the re-plan holds only the approved, benign change
        #   driftdestroy   the re-plan surfaces a DESTROY nobody reviewed --
        #                  F6 itself, which before R-46 reached `apply` gated
        #                  by nothing but terraform's generic prompt
        local pjson
        if [ "$showmode" = "driftdestroy" ]; then
          pjson='{"format_version":"1.2","resource_changes":[{"address":"module.bastion.azurerm_bastion_host.drifted","change":{"actions":["delete"]}}]}'
        elif [ "$showmode" = "approveddestroy" ]; then
          # The re-plan holds THE SAME destroy the operator approved, which is
          # what R-58's lift actually produces. `driftdestroy` models a destroy
          # nobody chose; this models one they did.
          pjson='{"format_version":"1.2","resource_changes":[{"address":"module.bastion.azurerm_bastion_host.this","change":{"actions":["delete"]}}]}'
        else
          pjson='{"format_version":"1.2","resource_changes":[{"address":"module.network.azurerm_virtual_network.vnet","change":{"actions":["create"]}}]}'
        fi
        printf '  show) case "$3" in\n'
        printf '    *.partial) cat <<%s\n%s\n%s\n ;;\n' "'JSONEOF'" "$pjson" "JSONEOF"
        printf '    *) cat <<%s\n%s\n%s\n ;;\n' "'JSONEOF'" "$json" "JSONEOF"
        printf '  esac ;;\n'
      elif [ "$showmode" = "twodocsilent" ]; then
        # TWO documents where the SECOND is malformed in a way the extraction
        # silently swallows (`.resource_changes[]?` on a string emits nothing).
        # The shape guard only inspects the FIRST, so without the
        # single-document requirement this applies having inspected half its
        # input — the `twodoc` fixture could not show that, because there the
        # destroy in doc 2 was still found and gated.
        printf '  show) echo %s; echo %s ;;\n' \
          "'{\"format_version\":\"1.2\",\"resource_changes\":[]}'" \
          "'{\"format_version\":\"1.2\",\"resource_changes\":\"oops\"}'"
      elif [ "$showmode" = "twodoc" ]; then
        # TWO JSON documents on stdout. `jq -e` takes its status from the LAST,
        # so the shape guard passes — and the destroy COUNT is then computed
        # across both and comes back as "0\n1", which is not a number. Before
        # the numeric check, `[ "$x" -gt 0 ]` errored, bash read that as false,
        # and a REPLACE applied ungated with the count query having SEEN it.
        printf '  show) echo %s; echo %s ;;\n' \
          "'{\"format_version\":\"1.2\",\"resource_changes\":[]}'" \
          "'{\"format_version\":\"1.2\",\"resource_changes\":[{\"address\":\"module.aks.c\",\"change\":{\"actions\":[\"delete\",\"create\"]}}]}'"
      elif [ "$showmode" = "showrcdoc" ]; then
        # Non-zero rc WITH a valid, changes-free document on stdout. This is
        # what makes the SHOW_RC guard load-bearing: with `showrc` (which
        # prints nothing) the downstream jq guard refuses anyway, so removing
        # the rc check changed no outcome and read as an equivalent mutant.
        # Here the document parses and lists no destroys, so without the rc
        # check the run sails through to apply.
        printf '  show) echo "Error: partial read" >&2\n'
        printf '    echo %s; exit 1 ;;\n' "'{\"format_version\":\"1.2\",\"resource_changes\":[]}'"
      elif [ "$showmode" = "showrc" ]; then
        # `show` failing outright. `applyrc` only ever controlled `apply`, so
        # the SHOW_RC guard had no fixture: a show that printed a changes-free
        # document and exited non-zero would have applied.
        printf '  show) echo "Error: could not read the plan" >&2; exit 1 ;;\n'
      elif [ "$showmode" = "noise" ]; then
        # terraform writes warnings to stderr routinely; folding them into the
        # document with 2>&1 is what made the JSON unparsable.
        printf '  show) echo "Warning: provider version constraint" >&2\n'
        printf '    cat <<%s\n%s\n%s\n  ;;\n' "'JSONEOF'" "$json" "JSONEOF"
      else
        printf '  show) cat <<%s\n%s\n%s\n  ;;\n' "'JSONEOF'" "$json" "JSONEOF"
      fi
      printf '  apply)\n'
      if [ "$applyrc" = "1" ]; then
        printf '    echo "Error: apply failed partway" >&2\n'
        printf '    exit 1 ;;\n'
      else
        printf '    echo "Apply complete! Resources: 1 added, 0 changed, 0 destroyed."\n'
        printf '    exit 0 ;;\n'
      fi
      printf '  *) exit 0 ;;\n'
      printf 'esac\n'
    } > "$d/$iac"
    chmod +x "$d/$iac"
  fi
}

run_up() {  # run_up <projdir> <stubdir> [env...] -> OUT, RC   (stdin: /dev/null)
  local proj="$1" stub="$2"; shift 2
  OUT="$(cd "$proj" && env -i PATH="$stub" HOME="$WORK" "$@" \
        /bin/bash scripts/up.sh </dev/null 2>&1)"
  RC=$?
}

SCRIPT_BIN="$(command -v script 2>/dev/null)"
run_up_tty() {  # run_up_tty <projdir> <stubdir> <keystrokes> -> OUT, RC
  # `script` is SYMLINKED INTO THE STUB DIR rather than reached by putting its
  # directory on PATH. The first version did the latter, which handed these
  # cases the whole of /usr/bin — including a REAL terraform — so a pty case
  # could have passed using the real binary instead of the stub, and the two
  # failure modes are indistinguishable from the outside. The stub PATH has to
  # stay closed for the same reason it exists.
  local proj="$1" stub="$2" keys="$3"
  ln -sf "$SCRIPT_BIN" "$stub/script"
  printf '%s' "$keys" > "$WORK/tty_in.$$"
  OUT="$(cd "$proj" && env -i PATH="$stub" HOME="$WORK" \
        "$stub/script" -qec "/bin/bash scripts/up.sh" /dev/null \
        < "$WORK/tty_in.$$" 2>&1)"
  RC=$?
  rm -f "$WORK/tty_in.$$"
}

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
P_R67_REFUSED_PARTIAL_CANNOT_TAR='REFUSED — --partial cannot target'
SAMPLE_R67_REFUSED_PARTIAL_CANNOT_TAR='<REFUSED — --partial cannot target>'
P_R67_INPUT_FILE='input_file='
SAMPLE_R67_INPUT_FILE='<input_file=>'
P_R67_MODULE_NETWORK_AZURERM_VIR='module.network.azurerm_virtual_network.vnet'
SAMPLE_R67_MODULE_NETWORK_AZURERM_VIR='<module.network.azurerm_virtual_network.vnet>'
P_R67_NOT_YET_BUILT='not yet built'
SAMPLE_R67_NOT_YET_BUILT='<not yet built>'
P_R67_RE_TYPE='re-type'
SAMPLE_R67_RE_TYPE='<re-type>'
case "$SAMPLE_R67_REFUSED_PARTIAL_CANNOT_TAR" in *"$P_R67_REFUSED_PARTIAL_CANNOT_TAR"*) check "WITNESS: P_R67_REFUSED_PARTIAL_CANNOT_TAR still matches the string it forbids (SAMPLE_R67_REFUSED_PARTIAL_CANNOT_TAR)" 0;; *) check "WITNESS: P_R67_REFUSED_PARTIAL_CANNOT_TAR still matches the string it forbids (SAMPLE_R67_REFUSED_PARTIAL_CANNOT_TAR)" 1;; esac
case "$SAMPLE_R67_INPUT_FILE" in *"$P_R67_INPUT_FILE"*) check "WITNESS: P_R67_INPUT_FILE still matches the string it forbids (SAMPLE_R67_INPUT_FILE)" 0;; *) check "WITNESS: P_R67_INPUT_FILE still matches the string it forbids (SAMPLE_R67_INPUT_FILE)" 1;; esac
case "$SAMPLE_R67_MODULE_NETWORK_AZURERM_VIR" in *"$P_R67_MODULE_NETWORK_AZURERM_VIR"*) check "WITNESS: P_R67_MODULE_NETWORK_AZURERM_VIR still matches the string it forbids (SAMPLE_R67_MODULE_NETWORK_AZURERM_VIR)" 0;; *) check "WITNESS: P_R67_MODULE_NETWORK_AZURERM_VIR still matches the string it forbids (SAMPLE_R67_MODULE_NETWORK_AZURERM_VIR)" 1;; esac
case "$SAMPLE_R67_NOT_YET_BUILT" in *"$P_R67_NOT_YET_BUILT"*) check "WITNESS: P_R67_NOT_YET_BUILT still matches the string it forbids (SAMPLE_R67_NOT_YET_BUILT)" 0;; *) check "WITNESS: P_R67_NOT_YET_BUILT still matches the string it forbids (SAMPLE_R67_NOT_YET_BUILT)" 1;; esac
case "$SAMPLE_R67_RE_TYPE" in *"$P_R67_RE_TYPE"*) check "WITNESS: P_R67_RE_TYPE still matches the string it forbids (SAMPLE_R67_RE_TYPE)" 0;; *) check "WITNESS: P_R67_RE_TYPE still matches the string it forbids (SAMPLE_R67_RE_TYPE)" 1;; esac


# =============================================================================
# CASES: 1-41 — the case set this file declares. check_refs.py asserts that the
# banners it finds EQUAL this set, so a `# CASE n —` the author did not intend
# is a LOUD mismatch rather than a silently-minted extra definition. Scoped
# honestly: that holds for files the checker SCANS (tests/*.sh, scripts/*.sh)
# and for declarations, honoured only for files on its DECLARING_SUITES
# allowlist. Update it when you add or remove a case.

# CASE 1 — no saved plan => refuse. `up` applies what `plan` showed; with no
# plan file there is nothing that was ever reviewed.
# =============================================================================
P="$WORK/p1"; scratch_project "$P" yes false false no
make_stubs "$WORK/bin1" terraform create
run_up "$P" "$WORK/bin1"
check "no saved plan => the task FAILS" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "task plan" && check "it names 'task plan' as the remedy" 0 \
                       || check "it names 'task plan' as the remedy" 1
file_has "$WORK/calls.log" "apply" \
  && check "no saved plan => apply is NOT invoked" 1 \
  || check "no saved plan => apply is NOT invoked" 0

# CASE 2 — U7: humanInteraction:false applies the saved plan non-interactively.
# =============================================================================
P="$WORK/p2"; scratch_project "$P" yes false false
make_stubs "$WORK/bin2" terraform create
run_up "$P" "$WORK/bin2"
check "humanInteraction:false => the apply SUCCEEDS" \
  "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
has "$OUT" "Apply complete!" \
  && check "terraform's apply output reaches the operator" 0 \
  || check "terraform's apply output reaches the operator" 1

# CASE 3 — it applies the SAVED PLAN FILE, by name. Applying without the plan
# file would re-resolve the configuration and could apply something the
# operator never saw — the whole point of M-06 saving it.
# =============================================================================
file_has "$WORK/calls.log" "apply" \
  && check "apply is invoked" 0 || check "apply is invoked" 1
# SCOPED TO THE APPLY LINE. `file_has "tfplan"` was satisfied by the
# `show -json tfplan` call logged moments earlier, so dropping the plan file
# from the apply invocation left this green — the assertion was true of the
# log and false of the thing it names.
file_has "$WORK/calls.log" "| terraform | apply -input=false tfplan" \
  && check "apply is given the SAVED PLAN file (scoped to the apply call)" 0 \
  || check "apply is given the SAVED PLAN file (scoped to the apply call)" 1
# THE ANNOUNCED COMMAND MUST BE THE COMMAND. The script echoes what it is about
# to run, and that echo drifted from the real invocation (it omitted
# -input=false) with nothing to notice — a comment-grade claim printed to the
# operator, which CLAUDE.md holds to the same standard as code.
has "$OUT" "up: terraform apply -input=false tfplan" \
  && check "the announced command matches the one actually run" 0 \
  || check "the announced command matches the one actually run" 1

# CASE 4 — U8's headline: humanInteraction:false AND confirmDestroy:false with
# a destroy in the plan must FAIL FAST, not nuke silently.
# =============================================================================
P="$WORK/p4"; scratch_project "$P" yes false false
make_stubs "$WORK/bin4" terraform delete
run_up "$P" "$WORK/bin4"
check "CI + destroy + confirmDestroy:false => FAILS FAST (U8)" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "apply" \
  && check "U8 refusal => apply is NOT invoked" 1 \
  || check "U8 refusal => apply is NOT invoked" 0

# CASE 5 — and it names what it refused to destroy, and the setting that would
# allow it. A refusal the operator cannot act on is a dead end.
# =============================================================================
has "$OUT" "module.bastion.azurerm_bastion_host.this" \
  && check "the U8 refusal names the address it would have destroyed" 0 \
  || check "the U8 refusal names the address it would have destroyed" 1
# THE REMEDY SENTENCE, not the word. `has "$OUT" "confirmDestroy"` was
# satisfied by the routine `up: execution.humanInteraction=... confirmDestroy=...`
# echo that prints on EVERY run, so deleting both remedy lines from the
# refusals left the suite fully green.
has "$OUT" "set execution.confirmDestroy: true" \
  && check "the U8 refusal tells the operator how to permit it" 0 \
  || check "the U8 refusal tells the operator how to permit it" 1

# CASE 6 — confirmDestroy:true is the documented way through, and it works
# without a terminal (that is what makes it usable in CI).
# =============================================================================
P="$WORK/p6"; scratch_project "$P" yes false true
make_stubs "$WORK/bin6" terraform delete
run_up "$P" "$WORK/bin6"
check "CI + destroy + confirmDestroy:true => applies" \
  "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "apply" \
  && check "confirmDestroy:true reaches apply" 0 \
  || check "confirmDestroy:true reaches apply" 1

# CASE 7 — a REPLACE is a destroy. `["delete","create"]` is how terraform
# encodes it, and reading only for a lone "delete" would let a cluster be
# destroyed and rebuilt with no gate at all — DL-6 makes this the egress
# toggle's actual behaviour, so it is not hypothetical.
# =============================================================================
P="$WORK/p7"; scratch_project "$P" yes false false
make_stubs "$WORK/bin7" terraform replace
run_up "$P" "$WORK/bin7"
check "a REPLACE counts as a destroy for U8" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "apply" \
  && check "a REPLACE refusal => apply is NOT invoked" 1 \
  || check "a REPLACE refusal => apply is NOT invoked" 0

# CASE 8 — but an UPDATE is not. A guard that refused every change would pass
# CASES 4 and 7 while making the task useless, so the negative direction is
# asserted too.
# =============================================================================
P="$WORK/p8"; scratch_project "$P" yes false false
make_stubs "$WORK/bin8" terraform update
run_up "$P" "$WORK/bin8"
check "an UPDATE-only plan is NOT treated as a destroy" \
  "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"

# CASE 8 (continued) — and `forget` is not a destroy either. This is the
# NEGATIVE direction of the action classifier, one axis over from the address
# rule's over-refusal direction: a gate that refused every action would pass
# every positive case here. `update` covers it for a change that alters a
# resource; `forget` covers it for one that leaves infrastructure untouched
# while removing it from state.
P="$WORK/p8f"; scratch_project "$P" yes false false
make_stubs "$WORK/bin8f" terraform forget
run_up "$P" "$WORK/bin8f"
check "a FORGET (retain path, O-03) is NOT treated as a destroy" \
  "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "| terraform | apply -input=false" \
  && check "a forget-only plan reaches apply" 0 \
  || check "a forget-only plan reaches apply" 1

# CASE 9 — U1 without a terminal. humanInteraction:true means "ask", and with
# no tty there is nobody to ask: refuse rather than block a pipeline until it
# times out, and name the setting that makes it non-interactive.
# =============================================================================
P="$WORK/p9"; scratch_project "$P" yes true false
make_stubs "$WORK/bin9" terraform create
run_up "$P" "$WORK/bin9"
check "humanInteraction:true with no tty => FAILS (does not hang)" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
# THE REFUSAL'S OWN WORDING. `has "humanInteraction"` was satisfied by the
# routine `up: execution.humanInteraction=...` echo, so deleting the entire
# no-tty guard left this green: the run still failed, at the prompt on EOF,
# for a different reason than the one asserted.
has "$OUT" "nobody to" \
  && check "the no-tty refusal explains there is nobody to ask" 0 \
  || check "the no-tty refusal explains there is nobody to ask" 1
has "$OUT" "humanInteraction: false" \
  && check "the no-tty refusal names the CI setting to use" 0 \
  || check "the no-tty refusal names the CI setting to use" 1
file_has "$WORK/calls.log" "apply" \
  && check "the no-tty refusal => apply is NOT invoked" 1 \
  || check "the no-tty refusal => apply is NOT invoked" 0

# CASE 10 — U1's happy path, over a REAL pty: approval applies.
# =============================================================================
if [ -z "$SCRIPT_BIN" ]; then
  skip_check "interactive approval applies (no script(1) for a pty)"
  skip_check "interactive approval reaches apply (no script(1) for a pty)"
else
  P="$WORK/p10"; scratch_project "$P" yes true false
  make_stubs "$WORK/bin10" terraform create
  run_up_tty "$P" "$WORK/bin10" "yes
"
  check "interactive 'yes' => applies" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
  file_has "$WORK/calls.log" "apply" \
    && check "interactive 'yes' reaches apply" 0 \
    || check "interactive 'yes' reaches apply" 1
fi

# CASE 11 — and rejection aborts without applying. PRD §10 U6: "Default on
# rejection is abort".
# =============================================================================
if [ -z "$SCRIPT_BIN" ]; then
  skip_check "interactive rejection aborts (no script(1) for a pty)"
  skip_check "interactive rejection does not apply (no script(1) for a pty)"
else
  P="$WORK/p11"; scratch_project "$P" yes true false
  make_stubs "$WORK/bin11" terraform create
  run_up_tty "$P" "$WORK/bin11" "no
"
  check "interactive 'no' => does NOT succeed" \
    "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
  file_has "$WORK/calls.log" "apply" \
    && check "interactive 'no' => apply is NOT invoked" 1 \
    || check "interactive 'no' => apply is NOT invoked" 0
fi

# CASE 12 — U8's interactive half: a destroy with confirmDestroy:false and a
# terminal demands the ADDRESS be re-typed. Typing it correctly proceeds.
# =============================================================================
if [ -z "$SCRIPT_BIN" ]; then
  skip_check "elevated destroy confirm accepts the address (no pty)"
  skip_check "elevated destroy confirm reaches apply (no pty)"
else
  P="$WORK/p12"; scratch_project "$P" yes true false
  make_stubs "$WORK/bin12" terraform delete
  run_up_tty "$P" "$WORK/bin12" "module.bastion.azurerm_bastion_host.this
yes
"
  check "re-typing the address => the destroy proceeds" \
    "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
  file_has "$WORK/calls.log" "apply" \
    && check "the elevated confirm reaches apply" 0 \
    || check "the elevated confirm reaches apply" 1
fi

# CASE 13 — and the WRONG address aborts. This is the assertion that makes the
# elevated confirm real: a prompt that accepts anything is theatre.
# =============================================================================
if [ -z "$SCRIPT_BIN" ]; then
  skip_check "a wrong address aborts the destroy (no pty)"
  skip_check "a wrong address does not apply (no pty)"
else
  P="$WORK/p13"; scratch_project "$P" yes true false
  make_stubs "$WORK/bin13" terraform delete
  run_up_tty "$P" "$WORK/bin13" "module.network.something.else
"
  check "a WRONG re-typed address => aborts" \
    "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
  # WHICH abort. Making the comparison always-true left this case green,
  # because the run then fell through to the approval prompt and aborted there
  # on EOF — a pass for the wrong reason, and the mismatch check untested.
  has "$OUT" "does not match" \
    && check "it aborts at the ADDRESS MISMATCH, not later" 0 \
    || check "it aborts at the ADDRESS MISMATCH, not later" 1
  file_has "$WORK/calls.log" "apply" \
    && check "a WRONG re-typed address => apply is NOT invoked" 1 \
    || check "a WRONG re-typed address => apply is NOT invoked" 0
fi

# CASE 14 — U6 delegation: when scripts/approve.sh exists (O-04) it runs, and
# O-04 HAS SHIPPED; this still asserts the SEAM with a stub, not the real
# script — the sandbox omits scripts/approve.sh deliberately so the absent
# branch stays exercised.
# =============================================================================
P="$WORK/p14"; scratch_project "$P" yes true false
make_stubs "$WORK/bin14" terraform create
printf '#!/bin/bash\necho "approve.sh ran"\nexit 1\n' > "$P/scripts/approve.sh"
chmod +x "$P/scripts/approve.sh"
run_up "$P" "$WORK/bin14"
has "$OUT" "approve.sh ran" \
  && check "scripts/approve.sh is invoked when present (U6 seam)" 0 \
  || check "scripts/approve.sh is invoked when present (U6 seam)" 1
check "approve.sh refusal => the task FAILS" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "apply" \
  && check "approve.sh refusal => apply is NOT invoked" 1 \
  || check "approve.sh refusal => apply is NOT invoked" 0

# CASE 14 (continued) — the ACCEPT direction. Only refusal was asserted, so a
# mutation that aborted after delegating regardless of the answer was invisible.
P="$WORK/p14b"; scratch_project "$P" yes true false
make_stubs "$WORK/bin14b" terraform create
printf '#!/bin/bash\necho "approve.sh approved"\nexit 0\n' > "$P/scripts/approve.sh"
chmod +x "$P/scripts/approve.sh"
run_up "$P" "$WORK/bin14b"
check "approve.sh ACCEPTING => the apply proceeds" \
  "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "| terraform | apply -input=false" \
  && check "approve.sh acceptance reaches apply" 0 \
  || check "approve.sh acceptance reaches apply" 1

# CASE 15 — the plan is CONSUMED. Leaving it on disk invites a second `task up`
# applying a plan that no longer matches state.
# =============================================================================
P="$WORK/p15"; scratch_project "$P" yes false false
make_stubs "$WORK/bin15" terraform create
run_up "$P" "$WORK/bin15"
[ ! -f "$P/tfplan" ] \
  && check "a successful apply CONSUMES the plan file" 0 \
  || check "a successful apply CONSUMES the plan file" 1

# CASE 16 — and a FAILED apply consumes it too: state may have changed partway,
# so that plan is stale and must never be re-applied.
# =============================================================================
P="$WORK/p16"; scratch_project "$P" yes false false
make_stubs "$WORK/bin16" terraform create 1
run_up "$P" "$WORK/bin16"
# BOUND immediately. CASE 17 asserts against this run, and inserting any case
# between the two makes it silently assert against the WRONG run's output —
# which is exactly what happened when the read-only case below was added. The
# identical defect bit M-06's CASE 12; a case that depends on nothing being
# inserted above it is a case waiting to break.
APPLY_ERR_OUT="$OUT"
check "a failed apply => the task FAILS" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
[ ! -f "$P/tfplan" ] \
  && check "a FAILED apply also consumes the plan file" 0 \
  || check "a FAILED apply also consumes the plan file" 1

# CASE 16 (continued) — consume_plan VERIFIES. The script claims the same
# discipline M-06 arrived at after printing an unverified claim, and that claim
# was itself unasserted: mutating the check away left the suite green. Made
# unremovable by taking write permission off the directory, restored at once.
P_RO="$WORK/p16ro"; scratch_project "$P_RO" yes false false
make_stubs "$WORK/bin16ro" terraform create
chmod 555 "$P_RO"
run_up "$P_RO" "$WORK/bin16ro"
chmod 755 "$P_RO"
if [ -f "$P_RO/tfplan" ]; then
  has "$OUT" "could not remove the applied plan" \
    && check "an unremovable applied plan is REPORTED, not claimed consumed" 0 \
    || check "an unremovable applied plan is REPORTED, not claimed consumed" 1
else
  skip_check "unremovable applied plan (this user can delete it anyway)"
fi

# CASE 17 — terraform's own error is surfaced, not hidden behind a summary.
# =============================================================================
has "$APPLY_ERR_OUT" "apply failed partway" \
  && check "terraform's apply error reaches the operator" 0 \
  || check "terraform's apply error reaches the operator" 1

# CASE 18 — the same three preconditions as M-06, for the same reasons: a
# relayed terraform message names neither this repo's tasks nor the path typed.
# All THREE are asserted; the comment said "three" while covering two, and the
# missing one (the input file) is the one an operator is most likely to hit by
# typing a path that does not exist.
# =============================================================================
P="$WORK/p18a"; scratch_project "$P" no false false
make_stubs "$WORK/bin18a" terraform create
run_up "$P" "$WORK/bin18a"
check "no .terraform => fails" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "task install" && check "it names 'task install'" 0 \
                          || check "it names 'task install'" 1
P="$WORK/p18b"; scratch_project "$P" providers false false
make_stubs "$WORK/bin18b" terraform create
run_up "$P" "$WORK/bin18b"
check "no backend => fails" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "task init" && check "it names 'task init'" 0 \
                       || check "it names 'task init'" 1

P="$WORK/p18c"; scratch_project "$P" yes false false
rm -f "$P/inputs/input.example.yaml"
make_stubs "$WORK/bin18c" terraform create
run_up "$P" "$WORK/bin18c"
check "a missing input file fails" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "does not exist" \
  && check "the missing-input failure names the file" 0 \
  || check "the missing-input failure names the file" 1
file_has "$WORK/calls.log" "apply" \
  && check "a missing input file does NOT apply" 1 \
  || check "a missing input file does NOT apply" 0

# CASE 19 — positional arguments are refused rather than silently dropped, the
# same defect M-06's review found reaching all the way through the Taskfile.
# =============================================================================
P="$WORK/p19"; scratch_project "$P" yes false false
make_stubs "$WORK/bin19" terraform create
OUT="$(cd "$P" && env -i PATH="$WORK/bin19" HOME="$WORK" \
      /bin/bash scripts/up.sh -target=module.network </dev/null 2>&1)"
RC=$?
check "a positional argument is refused" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
# AND THE REFUSAL POINTS AT THE TASKS THAT NOW EXIST. Until M-10 this message
# said targeted applies were "not yet built"; M-10 built them and reworded it.
# The rewording was unfalsifiable — both versions contain "M-10" — and M-10's
# own review caught the same gap on plan.sh and destroy.sh while leaving this
# one and refresh.sh unpinned: reverting those two to the false wording left
# every suite green.
has "$OUT" "task up:" \
  && check "the refusal points at the up:<level> tasks" 0 \
  || check "the refusal points at the up:<level> tasks" 1
has "$OUT" "$P_R67_NOT_YET_BUILT" \
  && check "and does NOT still say targeting is unbuilt" 1 \
  || check "and does NOT still say targeting is unbuilt" 0
file_has "$WORK/calls.log" "apply" \
  && check "a refused invocation does NOT apply" 1 \
  || check "a refused invocation does NOT apply" 0

# CASE 20 — OpenTofu compatibility (hard rule), and no binary at all fails.
# =============================================================================
P="$WORK/p20"; scratch_project "$P" yes false false
make_stubs "$WORK/bin20" none create
run_up "$P" "$WORK/bin20"
check "no terraform and no tofu => fails" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
P="$WORK/p20b"; scratch_project "$P" yes false false
make_stubs "$WORK/bin20b" tofu create
run_up "$P" "$WORK/bin20b"
check "tofu alone is sufficient" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "| tofu | apply" \
  && check "the apply actually ran under tofu" 0 \
  || check "the apply actually ran under tofu" 1

# CASE 22 — U8 fail-fast is about humanInteraction:false, NOT about the
# absence of a terminal. With a tty attached, humanInteraction:false and
# confirmDestroy:false must STILL fail fast rather than fall through to the
# elevated prompt: PRD U8 ties the fast failure to the setting, and the CI
# machine that has a tty is exactly where a silent nuke would hurt.
# =============================================================================
if [ -z "$SCRIPT_BIN" ]; then
  skip_check "CI-mode destroy fails fast even WITH a tty (no pty available)"
  skip_check "CI-mode destroy with a tty does not prompt (no pty available)"
  skip_check "CI-mode destroy with a tty does not apply (no pty available)"
else
  P="$WORK/p22"; scratch_project "$P" yes false false
  make_stubs "$WORK/bin22" terraform delete
  run_up_tty "$P" "$WORK/bin22" "module.bastion.azurerm_bastion_host.this
yes
"
  check "humanInteraction:false + destroy + tty => STILL fails fast (U8)" \
    "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
  has "$OUT" "$P_R67_RE_TYPE" \
    && check "it does NOT offer the elevated prompt in CI mode" 1 \
    || check "it does NOT offer the elevated prompt in CI mode" 0
  file_has "$WORK/calls.log" "apply" \
    && check "CI-mode destroy with a tty does NOT apply" 1 \
    || check "CI-mode destroy with a tty does NOT apply" 0
fi

# CASE 23 — THE DEFAULTS, which every other fixture hid by writing both keys.
# A missing key must resolve to the SAFE value: humanInteraction true (ask),
# confirmDestroy false (refuse). Flipping either default in the script changed
# nothing the suite could see until this case existed.
# =============================================================================
P="$WORK/p23a"; scratch_project "$P" yes omit omit
make_stubs "$WORK/bin23a" terraform create
run_up "$P" "$WORK/bin23a"
check "humanInteraction ABSENT defaults to true (asks, so no-tty fails)" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "nobody to" \
  && check "the absent-key default really took the ASK path" 0 \
  || check "the absent-key default really took the ASK path" 1
file_has "$WORK/calls.log" "apply" \
  && check "an absent humanInteraction does NOT apply unattended" 1 \
  || check "an absent humanInteraction does NOT apply unattended" 0

P="$WORK/p23b"; scratch_project "$P" yes false omit
make_stubs "$WORK/bin23b" terraform delete
run_up "$P" "$WORK/bin23b"
check "confirmDestroy ABSENT defaults to false (destroy refused)" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "set execution.confirmDestroy: true" \
  && check "the absent-key refusal tells the operator how to permit it" 0 \
  || check "the absent-key refusal tells the operator how to permit it" 1
file_has "$WORK/calls.log" "apply" \
  && check "an absent confirmDestroy does NOT permit a destroy" 1 \
  || check "an absent confirmDestroy does NOT permit a destroy" 0

# CASE 25 — FAIL CLOSED. "I could not determine what this plan destroys" must
# not be treated as "it destroys nothing". These are the routes MEASURED to
# refuse — not a claim that they are all of them: an earlier version of this
# comment said "every way the read can go wrong", and review then found one
# that still applied unguarded (a SCALAR resource_changes, added here since).
# All run with humanInteraction:false, confirmDestroy:false and a plan
# REPLACING the AKS cluster; before the fixes each of them APPLIED.
# =============================================================================
for mode in noise junk badshape scalarshape nullchanges nulldoc wrongdoc nullactions noactions numactions nonobject nestedactions objactions nulmember caseactions showrc showrcdoc twodoc twodocsilent; do
  P="$WORK/p25$mode"; scratch_project "$P" yes false false
  make_stubs "$WORK/bin25$mode" terraform replace 0 "$mode"
  run_up "$P" "$WORK/bin25$mode"
  # NOTE on `noise`: with stderr no longer captured that fixture yields clean
  # JSON, so it refuses because the plan is a REPLACE — it duplicates CASE 7
  # rather than exercising fail-closed. It is NOT a regression guard against
  # re-adding `2>&1` either: measured, that mutation leaves both of these
  # assertions green. An earlier version of this comment claimed it was, which
  # would have let someone delete the case that actually guards it. The case
  # that separates the two is the create-only run below.
  check "show-json '$mode' => the U8 verdict is still REFUSE" \
    "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
  file_has "$WORK/calls.log" "apply" \
    && check "show-json '$mode' => does NOT apply" 1 \
    || check "show-json '$mode' => does NOT apply" 0
done
P="$WORK/p25jq"; scratch_project "$P" yes false false
make_stubs "$WORK/bin25jq" terraform replace 0 clean jq
run_up "$P" "$WORK/bin25jq"
check "jq absent => refuses (fails closed)" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "jq is not on PATH" \
  && check "the jq-absent refusal says so plainly" 0 \
  || check "the jq-absent refusal says so plainly" 1
file_has "$WORK/calls.log" "apply" \
  && check "jq absent => does NOT apply" 1 \
  || check "jq absent => does NOT apply" 0

# CASE 25 (continued) — A ZERO-RESOURCE PLAN IS LEGITIMATE AND MUST APPLY.
# terraform omits `resource_changes` entirely when there are no changes, and
# `scripts/plan.sh` tells the operator exactly that ("an empty plan; applying
# it is a no-op"). Requiring the key made `up` refuse a plan `plan` had just
# blessed, with a remedy that reproduces the same document — the over-correction
# that fixing the fail-open introduced. Reachable whenever config and state
# hold zero resources (every level `lifecycle.create:false`, or after
# `decommission`), and it would hard-fail PRD §13's `task up output` job there.
P="$WORK/p25nk"; scratch_project "$P" yes false false
make_stubs "$WORK/bin25nk" terraform create 0 nokeys
run_up "$P" "$WORK/bin25nk"
check "a zero-resource plan (resource_changes ABSENT) APPLIES" \
  "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "| terraform | apply -input=false" \
  && check "a zero-resource plan reaches apply" 0 \
  || check "a zero-resource plan reaches apply" 1

# CASE 25 (continued) — and stderr noise must NOT break a legitimate run.
# Folding stderr into the JSON also fails closed, so every refusal case above
# passes under that mutation too; what separates the two is the CREATE-only
# plan, which must still APPLY while terraform is warning on stderr. Provider
# warnings are routine, so the folded version would make `task up` unusable.
P="$WORK/p25ok"; scratch_project "$P" yes false false
make_stubs "$WORK/bin25ok" terraform create 0 noise
run_up "$P" "$WORK/bin25ok"
check "stderr noise + a CREATE-only plan still APPLIES" \
  "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "| terraform | apply -input=false" \
  && check "stderr noise does not block a legitimate apply" 0 \
  || check "stderr noise does not block a legitimate apply" 1
has "$OUT" "Warning: provider version constraint" \
  && check "the warning still reaches the operator" 0 \
  || check "the warning still reaches the operator" 1

# CASE 25 (continued) — EVERY BENIGN ACTION REAL TERRAFORM EMITS MUST APPLY.
# The pair to the four member-level refusals above: they prove the gate
# refuses an action it cannot read, and this proves it does not refuse the
# ones it can. `no-op`, `read`, `update` and `create` in one plan; `forget`
# has its own control at CASE 8. A members-must-be-known-actions check that
# omitted any of these would fail HERE and nowhere else.
P="$WORK/p25ba"; scratch_project "$P" yes false false
make_stubs "$WORK/bin25ba" terraform create 0 benignactions
run_up "$P" "$WORK/bin25ba"
check "a plan of no-op/read/update/create actions APPLIES" \
  "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "| terraform | apply -input=false" \
  && check "benign actions are not mistaken for something unreadable" 0 \
  || check "benign actions are not mistaken for something unreadable" 1

# CASE 25 (continued) — yq withheld. Without it `read_flag` silently returns
# the DEFAULTS, so a CI box whose input.yaml says humanInteraction:false would
# be told to "set execution.humanInteraction: false for CI" — advice it has
# already taken. Fail-CLOSED (the defaults are the safe values), so this is
# about the operator being able to act on the message, not about safety.
P="$WORK/p25yq"; scratch_project "$P" yes false false
make_stubs "$WORK/bin25yq" terraform create 0 clean yq
run_up "$P" "$WORK/bin25yq"
check "yq absent => refuses rather than silently using defaults" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "yq is not on PATH" \
  && check "the yq-absent refusal says so plainly" 0 \
  || check "the yq-absent refusal says so plainly" 1
file_has "$WORK/calls.log" "apply" \
  && check "yq absent => does NOT apply" 1 \
  || check "yq absent => does NOT apply" 0

# CASE 26 — a REALISTIC multi-change plan, with the destroys NOT first. Every
# other fixture holds a single change, so narrowing `.resource_changes[]?` to
# `[0]?` left the suite green while gating only the first change of a real plan.
# =============================================================================
P="$WORK/p26"; scratch_project "$P" yes false false
make_stubs "$WORK/bin26" terraform mixed
run_up "$P" "$WORK/bin26"
check "a multi-change plan with a later destroy is REFUSED" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
has "$OUT" "module.bastion.azurerm_bastion_host.this" \
  && check "the delete (3rd change) is listed" 0 \
  || check "the delete (3rd change) is listed" 1
has "$OUT" "module.aks.azurerm_kubernetes_cluster.this" \
  && check "the replace (4th change) is ALSO listed" 0 \
  || check "the replace (4th change) is ALSO listed" 1
has "$OUT" "$P_R67_MODULE_NETWORK_AZURERM_VIR" \
  && check "a pure CREATE is not listed as a destroy" 1 \
  || check "a pure CREATE is not listed as a destroy" 0
# create_before_destroy encodes the actions the OTHER way round, and a deposed
# entry is a real destroy too. The script's comment claimed both were covered;
# they were covered by jq semantics but by no fixture, so the claim was
# reasoned rather than derived. Now derived.
has "$OUT" "module.egress.azurerm_firewall.this" \
  && check "[\"create\",\"delete\"] (create_before_destroy) is caught" 0 \
  || check "[\"create\",\"delete\"] (create_before_destroy) is caught" 1
# A REGRESSION GUARD, not a discriminating fixture, and labelled as such: its
# `actions` is `["delete"]`, identical to the bastion entry, and the script
# never reads `.deposed` — so no mutation can fail this without also failing
# that one. What is derived here is that a deposed entry is PRESENT and
# handled, not that this assertion could catch something alone.
has "$OUT" "module.identity.azurerm_user_assigned_identity.kubelet" \
  && check "a DEPOSED destroy is listed (regression guard, not discriminating)" 0 \
  || check "a DEPOSED destroy is listed (regression guard, not discriminating)" 1
file_has "$WORK/calls.log" "apply" \
  && check "a multi-change destroy plan does NOT apply" 1 \
  || check "a multi-change destroy plan does NOT apply" 0

# CASE 26 (continued) — an address containing a SPACE must be listed WHOLE.
# Unquoted, the listing split it across two lines, misreporting what was about
# to be destroyed and mangling the very string the operator is asked to
# re-type in the elevated confirmation.
# CASE 26 (continued) — destroys the gate can COUNT but cannot NAME must still
# be refused. The count and the address text disagree only here, and the gate
# has to follow the count.
# confirmDestroy:TRUE, and that is the whole point of this loop. Run with
# confirmDestroy:false — as an earlier version was — the U8 fail-fast refuses
# every one of these regardless of the address, so ten of the fourteen
# assertions could not discriminate the rule they exist to prove: narrowing the
# rule back to "NUL and newline only" was INVISIBLE to the suite, because the
# shapes were still refused, just for the wrong reason. On a real deployment
# with confirmDestroy:true those CR/TAB/DEL addresses would have applied. (An
# earlier version of this comment said they "APPLIED" in the suite; they did
# not — they were refused by the fail-fast. The defect was the invisibility,
# which is sufficient on its own and did not need overstating.)
#
# With confirmDestroy:true the destroy is permitted and the address rule is the
# ONLY thing that can refuse. Seven of the nine shapes isolate a specific
# clause; `noaddr` and `numaddr` are REGRESSION GUARDS, NOT DISCRIMINATING —
# all three clauses cover them redundantly (`null|length` is 0 and
# `42|explode` raises), so they fall only when the whole rule is removed.
for shape in emptyaddr nladdr noaddr numaddr nuladdr nuladdr2 craddr tabaddr deladdr; do
  P="$WORK/p26$shape"; scratch_project "$P" yes false true
  make_stubs "$WORK/bin26$shape" terraform "$shape"
  run_up "$P" "$WORK/bin26$shape"
  check "an unusable address ($shape) is REFUSED even when destroys are permitted" \
    "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
  file_has "$WORK/calls.log" "apply" \
    && check "an unusable-address destroy ($shape) does NOT apply" 1 \
    || check "an unusable-address destroy ($shape) does NOT apply" 0
done

# TWO CONTROLS for that loop, because one was not enough. A pure-ASCII address
# catches only a rule that refuses EVERYTHING; the realistic over-correction is
# one character (`. == 127` -> `. >= 127`), which refuses every NON-ASCII
# address and passed the entire suite. The second control is what converts the
# scope paragraph's claim "the rule provably cannot reject a legitimate
# address" from asserted to derived.
for ok_shape in delete utf8addr; do
  P="$WORK/p26ok$ok_shape"; scratch_project "$P" yes false true
  make_stubs "$WORK/bin26ok$ok_shape" terraform "$ok_shape"
  run_up "$P" "$WORK/bin26ok$ok_shape"
  check "a USABLE address ($ok_shape) with confirmDestroy:true still applies" \
    "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
  file_has "$WORK/calls.log" "apply" \
    && check "the address rule does not refuse legitimate destroys ($ok_shape)" 0 \
    || check "the address rule does not refuse legitimate destroys ($ok_shape)" 1
done

P="$WORK/p26ea"; scratch_project "$P" yes false false
make_stubs "$WORK/bin26ea" terraform emptyaddr
run_up "$P" "$WORK/bin26ea"
check "deletes with EMPTY addresses are still gated (counted, not named)" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
file_has "$WORK/calls.log" "apply" \
  && check "empty-address deletes do NOT apply" 1 \
  || check "empty-address deletes do NOT apply" 0

# THE INTERACTIVE HALF. Round 6 closed the fail-open (the block being skipped)
# but left this: with the addresses empty, FIRST_DESTROY is empty too, so
# `[ "$TYPED" != "$FIRST_DESTROY" ]` is satisfied by a bare ENTER — turning the
# confirmation this script documents as impossible-to-give-by-reflex into
# exactly that. Measured before the fix: the header said "(2)", the listing
# named none, ENTER confirmed, and apply ran.
if [ -z "$SCRIPT_BIN" ]; then
  skip_check "a bare ENTER cannot satisfy the elevated confirm (no pty)"
  skip_check "an unnameable destroy does NOT apply interactively (no pty)"
else
  # BOTH interactive shapes: the empty address and the newline-prefixed one.
  # The second is the round-8 bypass and is the sharper test — its listing
  # looks entirely correct to the operator, so nothing on screen hints that
  # the confirmation has become a reflex keystroke.
  # The NUL shape interactively, with a REAL destroy alongside it. This is the
  # sharpest of the family: the listing shows "(1)" and one correct-looking
  # address while a second destroy has silently vanished from the count, and
  # the re-type prompt is blank — so ENTER confirmed a destroy the operator was
  # never shown. Measured before the control-character rule.
  # FIRST_DESTROY is the FIRST line, and that is what the elevated confirm
  # asks for. With one nameable destroy the distinction is invisible, so
  # `FIRST_DESTROY="$DESTROYS"` (the whole list) survived every assertion.
  # Two real destroys, typing the FIRST address, is the only shape that
  # separates them — the same argument that put the `mixed` fixture in CASE 26
  # for the non-interactive path.
  P="$WORK/p26two"; scratch_project "$P" yes true false
  make_stubs "$WORK/bin26two" terraform mixed
  run_up_tty "$P" "$WORK/bin26two" "module.bastion.azurerm_bastion_host.this
yes
"
  check "typing the FIRST of several destroy addresses confirms" \
    "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
  file_has "$WORK/calls.log" "apply" \
    && check "the confirmed multi-destroy plan applies" 0 \
    || check "the confirmed multi-destroy plan applies" 1

  P="$WORK/p26nult"; scratch_project "$P" yes true false
  make_stubs "$WORK/bin26nult" terraform nuladdr2
  run_up_tty "$P" "$WORK/bin26nult" "
yes
"
  check "a NUL-addressed destroy cannot be confirmed by ENTER" \
    "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
  file_has "$WORK/calls.log" "apply" \
    && check "a NUL-addressed destroy does NOT apply interactively" 1 \
    || check "a NUL-addressed destroy does NOT apply interactively" 0

  P="$WORK/p26nlt"; scratch_project "$P" yes true false
  make_stubs "$WORK/bin26nlt" terraform nladdr
  run_up_tty "$P" "$WORK/bin26nlt" "
yes
"
  check "a NEWLINE-prefixed address cannot be confirmed by ENTER" \
    "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
  file_has "$WORK/calls.log" "apply" \
    && check "a newline-address destroy does NOT apply interactively" 1 \
    || check "a newline-address destroy does NOT apply interactively" 0

  P="$WORK/p26eat"; scratch_project "$P" yes true false
  make_stubs "$WORK/bin26eat" terraform emptyaddr
  # ENTER **then** `yes`: the second keystroke is what makes this
  # discriminating. With only ENTER the run aborts at the NEXT prompt on EOF,
  # so removing the guard changed no observable outcome and the mutation
  # survived — the same masking that bit CASE 13 earlier in this item. Supply
  # everything the bypass would need, then assert it still does not happen.
  run_up_tty "$P" "$WORK/bin26eat" "
yes
"
  check "a bare ENTER cannot satisfy the elevated confirm" \
    "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
  file_has "$WORK/calls.log" "apply" \
    && check "an unnameable destroy does NOT apply interactively" 1 \
    || check "an unnameable destroy does NOT apply interactively" 0
fi

P="$WORK/p26sp"; scratch_project "$P" yes false false
make_stubs "$WORK/bin26sp" terraform spaced
run_up "$P" "$WORK/bin26sp"
has "$OUT" 'module.access.azurerm_role_assignment.this["my key"]' \
  && check "an address containing a space is listed WHOLE" 0 \
  || check "an address containing a space is listed WHOLE" 1

# CASE 27 — the destroy branch's OWN no-tty guard. An earlier version of this
# comment said the downstream U1 guard also catches it "so removing it changes
# nothing"; measurement contradicts that twice over. Removing it FAILS an
# assertion (so it is not an equivalent mutant), and what stops the apply in
# the mutant is not the U1 guard at all — this case creates scripts/approve.sh,
# so the flow takes the delegation branch and never reaches that guard. What
# stops it is `read -r TYPED` hitting EOF on /dev/null, which is an accident of
# the fixture, not a gate. The guard is load-bearing on its own terms.
# =============================================================================
P="$WORK/p27"; scratch_project "$P" yes true false
make_stubs "$WORK/bin27" terraform delete
printf '#!/bin/bash\nexit 0\n' > "$P/scripts/approve.sh"
chmod +x "$P/scripts/approve.sh"
run_up "$P" "$WORK/bin27"
check "destroy + humanInteraction:true + no tty => refuses even with approve.sh" \
  "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
# Keyed on "nobody to ask (U8)", which only the DESTROY branch's message
# carries. The earlier discriminator was the bare "nobody to ask", which
# separated this from the U1 guard only because that message happens to
# line-wrap between "nobody to" and "ask" — re-flowing an unrelated sentence
# would have silently made this case non-discriminating.
has "$OUT" "nobody to ask (U8)" \
  && check "it is the DESTROY branch's no-tty guard that refuses" 0 \
  || check "it is the DESTROY branch's no-tty guard that refuses" 1
file_has "$WORK/calls.log" "apply" \
  && check "that refusal does NOT apply" 1 \
  || check "that refusal does NOT apply" 0

# CASE 24 — THE TASK, not just the script. Every case above drives
# scripts/up.sh directly, which is exactly how M-06 shipped a Taskfile that
# silently ignored `INPUT=` and swallowed `-- -target=x`: go-task CLI arguments
# set template VARIABLES, not environment variables, and `--` args are dropped
# unless the body references {{.CLI_ARGS}}. Both halves are wiring the script
# cannot test, and a review found them in M-06 rather than its suite.
# =============================================================================
TASK_BIN="$(command -v task 2>/dev/null)"
if [ -z "$TASK_BIN" ]; then
  skip_check "task up -- -target=x is refused (go-task not on PATH)"
  skip_check "task up -- -target=x does not apply (go-task not on PATH)"
  skip_check "task up with the DEFAULT input refuses the destroy (no go-task)"
  skip_check "task up INPUT=<path> reads THAT file (no go-task)"
  skip_check "task up INPUT=<path> reaches the apply (no go-task)"
  skip_check "task up PLAN_OUT=<alt> succeeds (no go-task)"
  skip_check "task up PLAN_OUT=<alt> reaches the apply (no go-task)"
else
  P="$WORK/p24"; scratch_project "$P" yes false false
  cp "$SELF_DIR/Taskfile.yml" "$P/Taskfile.yml"
  make_stubs "$WORK/bin24" terraform create
  ln -sf "$TASK_BIN" "$WORK/bin24/task"
  OUT="$(cd "$P" && env -i PATH="$WORK/bin24" HOME="$WORK" \
        "$TASK_BIN" up -- -target=module.network </dev/null 2>&1)"
  RC=$?
  check "task up -- -target=x is REFUSED (not silently dropped)" \
    "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
  file_has "$WORK/calls.log" "apply" \
    && check "a refused task invocation does NOT apply" 1 \
    || check "a refused task invocation does NOT apply" 0

  # INPUT through the task, asserted by BEHAVIOUR rather than by inspecting
  # the argv. For `up` this is a safety property, not a convenience one: the
  # input file is where execution.confirmDestroy lives, so a task that
  # silently read the DEFAULT input could permit a destroy the operator never
  # authorised in the file they named. The two files differ only in
  # confirmDestroy, and the plan destroys — so the default input must REFUSE
  # and the named one must APPLY. Nothing weaker distinguishes them.
  P="$WORK/p24c"; scratch_project "$P" yes false false
  cp "$SELF_DIR/Taskfile.yml" "$P/Taskfile.yml"
  # NO permissive.yaml here: this arm is the control showing the DEFAULT input
  # refuses. Writing one made the pair read as though this arm chose between
  # two files, when only p24d does.
  make_stubs "$WORK/bin24c" terraform delete
  ln -sf "$TASK_BIN" "$WORK/bin24c/task"
  OUT="$(cd "$P" && env -i PATH="$WORK/bin24c" HOME="$WORK" \
        "$TASK_BIN" up </dev/null 2>&1)"
  RC=$?
  check "task up with the DEFAULT input refuses the destroy (U8)" \
    "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"

  P="$WORK/p24d"; scratch_project "$P" yes false false
  cp "$SELF_DIR/Taskfile.yml" "$P/Taskfile.yml"
  printf 'execution:\n  humanInteraction: false\n  confirmDestroy: true\n' \
    > "$P/inputs/permissive.yaml"
  make_stubs "$WORK/bin24d" terraform delete
  ln -sf "$TASK_BIN" "$WORK/bin24d/task"
  OUT="$(cd "$P" && env -i PATH="$WORK/bin24d" HOME="$WORK" \
        "$TASK_BIN" up INPUT=inputs/permissive.yaml </dev/null 2>&1)"
  RC=$?
  check "task up INPUT=<path> reads THAT file (destroy permitted)" \
    "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
  file_has "$WORK/calls.log" "| terraform | apply" \
    && check "task up INPUT=<path> reaches the apply" 0 \
    || check "task up INPUT=<path> reaches the apply" 1

  # PLAN_OUT through the task: the script honours the env var (proved by the
  # cases above), but the TASK passing it is separate wiring.
  P="$WORK/p24b"; scratch_project "$P" yes false false no
  cp "$SELF_DIR/Taskfile.yml" "$P/Taskfile.yml"
  echo "SAVED PLAN BODY" > "$P/alt.tfplan"
  make_stubs "$WORK/bin24b" terraform create
  ln -sf "$TASK_BIN" "$WORK/bin24b/task"
  OUT="$(cd "$P" && env -i PATH="$WORK/bin24b" HOME="$WORK" \
        "$TASK_BIN" up PLAN_OUT=alt.tfplan </dev/null 2>&1)"
  RC=$?
  check "task up PLAN_OUT=<alt> succeeds" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
  file_has "$WORK/calls.log" "| terraform | apply -input=false alt.tfplan" \
    && check "task up PLAN_OUT=<alt> reaches the apply" 0 \
    || check "task up PLAN_OUT=<alt> reaches the apply" 1
fi

# ---------------------------------------------------------------------------
# HELPERS FOR THE --partial CASES. DEFINED HERE, ABOVE THEIR FIRST USE: they
# started life in the CASE 28-31 block, which sits LATER in this file, so
# CASE 33 called an undefined function -- bash printed "command not found",
# left $OUT and $RC holding CASE 32's values, and the case PASSED-then-FAILED
# on stale data rather than on anything it had measured.
run_up_args() {  # <projdir> <stubdir> <args...> -> OUT, RC   (stdin: /dev/null)
  local proj="$1" stub="$2"; shift 2
  OUT="$(cd "$proj" && env -i PATH="$stub" HOME="$WORK" \
        /bin/bash scripts/up.sh "$@" </dev/null 2>&1)"
  RC=$?
}
run_up_partial_tty() {  # <projdir> <stubdir> <keystrokes> -> OUT, RC
  local proj="$1" stub="$2" keys="$3"
  ln -sf "$SCRIPT_BIN" "$stub/script"
  printf '%b' "$keys" > "$WORK/ttyp.$$"
  OUT="$(cd "$proj" && env -i PATH="$stub" HOME="$WORK" \
        "$stub/script" -qec "/bin/bash scripts/up.sh --partial" /dev/null \
        < "$WORK/ttyp.$$" 2>&1)"
  RC=$?
  OUT="$(printf '%s' "$OUT" | tr -d '\r')"
}

# ---------------------------------------------------------------------------
# CASE 32 — THE PARTIAL RE-PLAN MUST READ THE OPERATOR'S INPUT FILE (round-1
# F1, HIGH). The normal path does not need `-var input_file=` because the
# variables are baked into the saved plan; THIS path plans afresh and does.
# `variables.tf` defaults `input_file` to inputs/input.example.yaml, which
# EXISTS -- so omitting it is silent: `INPUT=inputs/prod.yaml task up --
# --partial` would review prod rows and then apply the EXAMPLE config against
# prod state. Every sibling script passes it (plan.sh, destroy.sh, refresh.sh,
# up_level.sh, retain.sh); this one did not.
# A DEFAULT-INPUT FIXTURE WOULD PASS EITHER WAY, so this uses a non-default one.
P="$WORK/p32"; scratch_project "$P" yes true true
cp "$UP" "$P/scripts/up.sh"; cp "${SELF_DIR}/scripts/approve.sh" "$P/scripts/approve.sh"
cp "$P/inputs/input.example.yaml" "$P/inputs/prod.yaml"
make_stubs "$WORK/bin32" terraform mixed 0 clean
if [ -n "$SCRIPT_BIN" ]; then
  ln -sf "$SCRIPT_BIN" "$WORK/bin32/script"
  printf 'y\ny\nn\nn\nn\nn\n' > "$WORK/tty32.in"   # see CASE 30: destroys are skipped
  OUT="$(cd "$P" && env -i PATH="$WORK/bin32" HOME="$WORK" INPUT=inputs/prod.yaml \
        "$WORK/bin32/script" -qec "/bin/bash scripts/up.sh --partial" /dev/null \
        < "$WORK/tty32.in" 2>&1)"; RC=$?
  # AMENDED AT R-46: the re-plan is what reads configuration now, so
  # `-var input_file=` rides on the PLAN. The property is unchanged and is
  # still the one that matters -- omitting it silently planned the EXAMPLE
  # config against the operator's real state.
  PLAN_LINE="$(grep -a 'plan -input' "$CALLS" | tail -1)"
  has "$PLAN_LINE" "input_file=inputs/prod.yaml" \
    && check "CASE 32: the partial RE-PLAN reads the INPUT that was set" 0 \
    || check "CASE 32: the partial RE-PLAN reads the INPUT that was set (got [$PLAN_LINE])" 1
  APPLY_LINE="$(grep -a 'apply -input' "$CALLS" | tail -1)"
  has "$APPLY_LINE" "$P_R67_INPUT_FILE" \
    && check "CASE 32a: and the APPLY needs no -var at all -- the plan file carries it (got [$APPLY_LINE])" 1 \
    || check "CASE 32a: and the APPLY needs no -var at all -- the plan file carries it" 0
else
  skip_check "CASE 32: no 'script' binary, cannot drive a pty"
fi

# CASE 33 — --partial WITH approve.sh ABSENT must not apply the WHOLE plan
# (round-1 F7). PARTIAL_TARGETS is only ever set inside the approve.sh branch,
# so the U1 fallback would apply everything on a single `type yes` -- the same
# shape already refused for humanInteraction:false ("applying the whole plan
# under a flag that says partial is the worst reading of an ambiguous
# request"). Unreachable in the shipped repo, but the fallback is a real,
# tested branch.
P="$WORK/p33"; scratch_project "$P" yes true true   # NO approve.sh copied in
make_stubs "$WORK/bin33" terraform create 0 clean
run_up_args "$P" "$WORK/bin33" --partial
[ "$RC" -ne 0 ] && check "CASE 33: --partial without approve.sh is refused" 0 \
  || check "CASE 33: --partial without approve.sh is refused" 1
has "$(cat "$CALLS")" "apply" && check "CASE 33b: and it applied nothing" 1 \
  || check "CASE 33b: and it applied nothing" 0

# CASE 34 — A PLAIN `task up` MUST NOT BE OPTED INTO --partial (round-1 F5).
# `APPROVE_ARGS=""` was unproven: mutating it to "--partial" left m07 at 180/180
# and o04 at 80/80, so a plain run where the operator skips one item would have
# become a targeted partial apply instead of the PRD R-9 abort -- the
# exceptional path, taken without anyone asking for it.
P="$WORK/p34"; scratch_project "$P" yes true true
cp "$UP" "$P/scripts/up.sh"; cp "${SELF_DIR}/scripts/approve.sh" "$P/scripts/approve.sh"
make_stubs "$WORK/bin34" terraform mixed 0 clean
if [ -n "$SCRIPT_BIN" ]; then
  ln -sf "$SCRIPT_BIN" "$WORK/bin34/script"
  printf 'y\nn\nn\nn\nn\nn\n' > "$WORK/tty34.in"   # a skip, no --partial => abort
  OUT="$(cd "$P" && env -i PATH="$WORK/bin34" HOME="$WORK" \
        "$WORK/bin34/script" -qec "/bin/bash scripts/up.sh" /dev/null \
        < "$WORK/tty34.in" 2>&1)"; RC=$?
  OUT="$(printf '%s' "$OUT" | tr -d '\r')"
  [ "$RC" -ne 0 ] && check "CASE 34: a skip WITHOUT --partial aborts" 0 \
    || check "CASE 34: a skip WITHOUT --partial aborts" 1
  has "$OUT" "ABORTED" && check "CASE 34b: and says ABORTED" 0 || check "CASE 34b: and says ABORTED" 1
  has "$(cat "$CALLS")" "apply" && check "CASE 34c: and applies NOTHING" 1 \
    || check "CASE 34c: and applies NOTHING" 0
else
  skip_check "CASE 34: no 'script' binary, cannot drive a pty"
fi

# CASE 21 — `up` NEVER re-plans, in ANY arm. Placed last and read from the
# never-truncated log, because an invariant over every run has to run after
# every run — M-06 put its equivalent mid-file and left seven cases outside it.
# =============================================================================
EVERY_CALL=''
[ -r "$WORK/all_calls.log" ] && IFS= read -r -d '' 2>/dev/null EVERY_CALL < "$WORK/all_calls.log"
[ -n "$EVERY_CALL" ] || die "the accumulated call log is empty — nothing was verified"
# AMENDED AT R-46, DELIBERATELY AND AS A DESIGN CHANGE, not worked around.
# This asserted `up` never runs `plan` in ANY arm. That invariant existed to
# guarantee you apply what you REVIEWED -- and `--partial` had already lost
# the SUBSTANCE of it, because it discarded the reviewed plan and re-planned
# from configuration INSIDE `apply`, where nothing gated what the re-plan
# contained. So the letter of the rule was protecting a path that had already
# broken its spirit. R-46's ruling: `--partial` plans to a FILE, U8's
# destroy_gate runs on THAT file, and that file is what gets applied.
#
# What replaces the old assertion is the property that still matters: up never
# runs a plan it does not WRITE DOWN and then gate. A bare `plan` -- one whose
# output exists only on the terminal -- would be the old hazard back again.
EVERY_PLAN_IS_SAVED=0
while IFS= read -r _line; do
  case "$_line" in
    *" plan -"*|*" plan"|*" plan "*)
      case "$_line" in
        *"-out="*) : ;;
        *) EVERY_PLAN_IS_SAVED=1 ;;
      esac ;;
  esac
done < "$WORK/all_calls.log"
[ "$EVERY_PLAN_IS_SAVED" -eq 0 ] \
  && check "every 'plan' up runs is written to a FILE (it applies what it gated)" 0 \
  || check "every 'plan' up runs is written to a FILE (it applies what it gated)" 1
has "$EVERY_CALL" "apply" \
  && check "the accumulated log really holds apply invocations" 0 \
  || check "the accumulated log really holds apply invocations" 1
# WHICH CASE APPLIED LAST IS NOT ASSERTED, and the reason is worth more than
# the assertion was. A literal naming that case stood here and was wrong four
# times: CASE 20 (CASE 24 applies later), then CASE 24's p24d (p24b later
# still), then the go-task-less branch's /p20b — which made this suite RED on
# any machine without go-task — and then the value measured to replace it,
# which was right only for the environment it was measured in. Measured on one
# tree, three environments:
#   full PATH with go-task         -> /p24b
#   full PATH minus go-task        -> /p26two
#   restricted PATH (no pty tools) -> /p26okutf8addr
# The value is a property of which FIXTURES the harness reached, not of
# anything up.sh does, so no literal can be right and no environment-
# independent replacement would test up.sh either. What remains below is the
# part that guards the log itself.
# FORK-FREE, like every other assertion input in this file. This was a
# `grep ... | tail -1` pipeline — harmless in fact, because `tail` drains its
# input so `grep` cannot take SIGPIPE — but the header claims NO assertion
# uses a pipeline, and a false absolute in the file whose own rule is that
# comments are claims is worth one loop to avoid.
LAST_LOGGED_APPLY=''
while IFS= read -r _line; do
  case "$_line" in *" apply"*) LAST_LOGGED_APPLY="$_line" ;; esac
done < "$WORK/all_calls.log"
[ -n "$LAST_LOGGED_APPLY" ] \
  && check "the accumulated log holds at least one apply" 0 \
  || check "the accumulated log holds at least one apply" 1
# THE "WHICH CASE APPLIED LAST" ASSERTION WAS DELETED HERE, and the reason is
# the more useful artefact. The comment above records it being wrong twice from
# naming a case by hand. M-10 found it wrong a THIRD time — the go-task-less
# branch still said `/p20b` — and the attempted fix was wrong a FOURTH time,
# because the value is not a property of up.sh at all. Measured, same tree,
# three environments:
#   full PATH with go-task        -> /p24b
#   full PATH minus go-task       -> /p26two
#   restricted PATH (no pty tools)-> /p26okutf8addr
# Whichever literal is written, two of those three fail. The assertion was
# testing which FIXTURES the harness happened to reach, not anything up.sh
# does, so no literal can be right and the "derived line makes a stale literal
# LOUD" argument above defends a claim about the suite rather than the code.
# What it protected — that the log's last apply is the case the surrounding
# comment reasons about — is a narrative property, and the assertion below
# ("at least one apply") is the part that guards the log itself.

# =============================================================================
echo
# ---------------------------------------------------------------------------
# CASE 28-31 — O-05's `--partial`. THE MEASURED FACT THAT SHAPES IT:
# `terraform apply -target=X <saved-plan>` SILENTLY IGNORES -target -- measured
# 2026-10-01 on Terraform v1.15.8 AND OpenTofu v1.12.5 with a two-resource plan
# and -target naming ONE of them: "Apply complete! Resources: 2 added", both in
# state, NO warning and NO error on either binary. So a targeted apply MUST NOT
# be handed the saved plan, or it applies the items the operator just SKIPPED
# while reporting that it did not. CASE 30b is the assertion that pins it.

# CASE 28 — an unknown argument is refused rather than ignored
P="$WORK/p28"; scratch_project "$P" yes false false
make_stubs "$WORK/bin28" terraform create 0 clean
run_up_args "$P" "$WORK/bin28" --bogus
[ "$RC" -ne 0 ] && check "an unknown up.sh argument fails" 0 || check "an unknown up.sh argument fails" 1
has "$OUT" "unknown argument" && check "and the message names it" 0 \
  || check "and the message names it" 1

# CASE 29 — --partial with humanInteraction:false is a CONTRADICTION, not a
# no-op: there is no walk, so there is no selection, and applying the WHOLE
# plan under a flag that says "partial" is the worst reading of the request.
P="$WORK/p29"; scratch_project "$P" yes false false
make_stubs "$WORK/bin29" terraform create 0 clean
run_up_args "$P" "$WORK/bin29" --partial
[ "$RC" -ne 0 ] && check "--partial with humanInteraction:false is refused" 0 \
  || check "--partial with humanInteraction:false is refused" 1
has "$OUT" "nobody to choose" && check "and says why" 0 || check "and says why" 1
has "$(cat "$CALLS")" "apply" && check "and it applied nothing" 1 \
  || check "and it applied nothing" 0

# ---------------------------------------------------------------------------
# CASE 35 — R-50: THE `-target` SET MUST EQUAL THE TARGETS FILE.
#
# CASE 30 asserts only that argv `has "-target="` -- a SUBSTRING test. O-08
# round 13 mutated the targets-consumption block and found FOUR non-equivalent
# mutants surviving at 187/187, the worst being `head -n -1`, which SILENTLY
# DROPS THE LAST approved target while up.sh prints "partial apply complete"
# and exits 0. An operator approves N items and N-1 are applied.
#
# WHY A STUB approve.sh. CASE 30 drives the REAL walk through a pty, which is
# the right subject for "does the walk choose correctly". This case is about
# CONSUMPTION: given a targets file, does argv match it. A stub hands us
# crafted contents -- blank line, space-bearing address, empty file -- which
# the real walk cannot be made to emit on demand.
#
# THE ADDRESSES ARE THE ONES THIS CODEBASE ACTUALLY PRODUCES, not invented
# space-bearing strings. `modules/access` has been CONTENT-keyed since K-02
# (`"<role>|<group_object_id>"`, and the role names contain spaces), and O-01
# re-keyed `modules/identity` the same way (`"<role>|<assignee>|<scope>"`).
# So `module.identity.azurerm_role_assignment.this["Network Contributor|...` is
# a NORMAL address here, and under `${TARGET_ARGS[*]}` it splits into two argv
# slots. R-50's row called that "an address containing spaces", which reads as
# hypothetical; it is the routine shape for two of the seven modules.
# ---------------------------------------------------------------------------
mk_stub_approve() {  # <projdir> ; reads the crafted targets from <projdir>/targets.in
  cat > "$1/scripts/approve.sh" <<'AEOF'
#!/bin/bash
# R-50 TEST STUB. Not the real walk -- it exists only to hand up.sh a CRAFTED
# tfplan.targets so the consumption block can be exercised in isolation.
# NO `dirname`, NO `basename`: this runs under `env -i PATH=<stubdir>` and the
# stub PATH links only rm/jq/yq/cat/bash/head. Calling anything else fails
# SILENTLY here -- the redirect still creates an EMPTY tfplan.targets, up.sh's
# `-s` test then says "no targets", and the whole thing falls through to a
# WHOLE-PLAN apply while the case believes it tested the targeted one. That is
# the M-06 false-negative lesson this suite already records, hit again.
_plan="${!#}"
cat "${0%/*}/../targets.in" > "${_plan}.targets"
exit 0
AEOF
  chmod +x "$1/scripts/approve.sh"
}

_target_set_matches() {  # <expected-targets-file> -> "OK" or a diagnosis
  local want_file="$1" got want
  # NON-VACUITY FIRST. Without these guards the comparison is "" = "" whenever
  # the apply never ran, which PASSES while proving nothing -- not hypothetical:
  # the first version of this helper shipped without them, went green, and THREE
  # of R-50's four mutants survived because of it. An assertion that cannot fail
  # is worse than none, because it scores.
  [ -s "$ARGV_LOG" ] || { printf 'VACUOUS: argv log empty -- the re-plan never ran or never logged'; return; }
  grep -q '^=== plan$' "$ARGV_LOG" || { printf 'VACUOUS: argv log has no plan record'; return; }
  [ -s "$want_file" ] || { printf 'VACUOUS: no expected targets to compare against'; return; }
  # COMPARED AGAINST WHAT approve.sh WROTE, not against the file at apply time.
  # MEASURED: up.sh does `rm -f "$PARTIAL_TARGETS"` (scripts/up.sh, just after
  # consume_plan) BEFORE it execs the apply, so the file is already gone when
  # the stub could copy it -- an at-apply snapshot is empty every time, which
  # is exactly how the vacuous version went green. The stub writes argv; this
  # file is the same bytes approve.sh handed up.sh.
  # SCOPED TO THE LAST APPLY, not the whole log. The stub APPENDS, so grepping
  # the file takes the union of every apply it ever saw. MEASURED by the
  # round-1 reviewer: delete `exit 0` from scripts/up.sh so a partial apply
  # falls through to a SECOND whole-plan apply, and the union still matched --
  # these cases stayed green. CASE 30/30b/32 catch that one, so this is
  # hardening rather than a hole, but a set assertion that silently unions two
  # applies is not asserting what it says.
  got="$(awk '/^=== plan$/ {buf=""; next} /^=== apply$/ {next} {buf=buf $0 "\n"} END {printf "%s", buf}' "$ARGV_LOG" \
        | grep '^-target=' | sed 's/^-target=//' | sort)"
  want="$(grep -v '^[[:space:]]*$' "$want_file" | sort)"
  if [ "$got" = "$want" ]; then printf 'OK'; else
    printf 'got[%s] want[%s]' "$(printf '%s' "$got" | tr '\n' ',')" "$(printf '%s' "$want" | tr '\n' ',')"
  fi
}

# --- 35: a BLANK LINE among real targets ----------------------------------
# Catches the read loop in `scripts/up.sh` dropping its `[ -n "$_t" ]` filter
# (argv gains a bare `-target=`) and its `done <` taking `head -n -1` (the last
# target vanishes).
P="$WORK/p35"; scratch_project "$P" yes true true
cp "$UP" "$P/scripts/up.sh"; mk_stub_approve "$P"
printf 'module.network.azurerm_virtual_network.vnet

module.aks.azurerm_kubernetes_cluster.this
' > "$P/targets.in"
make_stubs "$WORK/bin35" terraform mixed 0 clean
run_up_args "$P" "$WORK/bin35" --partial
_R="$(_target_set_matches "$P/targets.in")"
[ "$_R" = "OK" ] && check "CASE 35: the -target SET equals the targets file's non-blank lines" 0   || check "CASE 35: the -target SET equals the targets file's non-blank lines ($_R)" 1

# --- 35b: a SPACE-BEARING address, the shape O-01 and K-02 both produce ----
# Catches the apply's `"${TARGET_ARGS[@]}"` in `scripts/up.sh` -> `${TARGET_ARGS[*]}`.
P="$WORK/p35b"; scratch_project "$P" yes true true
cp "$UP" "$P/scripts/up.sh"; mk_stub_approve "$P"
printf '%s
%s
' \
  'module.identity.azurerm_role_assignment.this["Network Contributor|controlPlaneUami|vnet"]' \
  'module.network.azurerm_virtual_network.vnet' > "$P/targets.in"
make_stubs "$WORK/bin35b" terraform mixed 0 clean
run_up_args "$P" "$WORK/bin35b" --partial
_R="$(_target_set_matches "$P/targets.in")"
[ "$_R" = "OK" ] && check "CASE 35b: a space-bearing address survives as ONE argv slot" 0   || check "CASE 35b: a space-bearing address survives as ONE argv slot ($_R)" 1

# --- 35c: an EMPTY targets file means APPLY THE SAVED PLAN WHOLE ----------
# Catches the targets-file test in `scripts/up.sh` going `-s` -> `-f`: with
# `-f` an empty file sets PARTIAL_TARGETS,
# TARGET_ARGS comes out empty and up.sh REFUSES, turning a legitimate
# whole-plan apply into a failure.
P="$WORK/p35c"; scratch_project "$P" yes true true
cp "$UP" "$P/scripts/up.sh"; mk_stub_approve "$P"
: > "$P/targets.in"
make_stubs "$WORK/bin35c" terraform mixed 0 clean
run_up_args "$P" "$WORK/bin35c" --partial
APPLY_LINE="$(grep -a 'apply -input' "$CALLS" | tail -1)"
[ "$RC" -eq 0 ] && check "CASE 35c: an EMPTY targets file still applies (rc=0)" 0   || check "CASE 35c: an EMPTY targets file still applies (rc=$RC, out=[$OUT])" 1
has "$APPLY_LINE" "tfplan" && check "CASE 35d: ...and applies the SAVED PLAN, not a targeted re-plan" 0   || check "CASE 35d: ...and applies the SAVED PLAN, not a targeted re-plan (got [$APPLY_LINE])" 1
# ...and the EXCLUSION, which the positive above does not imply: carrying the
# saved plan AND a -target would be the worst of both, because terraform
# IGNORES -target when given a saved plan (CASE 30b's subject). Unreachable
# today since PARTIAL_TARGETS stays empty on this path; asserted anyway,
# because "unreachable" is a claim about today's control flow, not about the
# next edit to it.
has "$APPLY_LINE" "-target=" && check "CASE 35e: ...and carries NO -target alongside the saved plan (got [$APPLY_LINE])" 1 || check "CASE 35e: ...and carries NO -target alongside the saved plan" 0

# CASE 36 — R-51: A TARGETS FILE WITHOUT `--partial` MUST NOT DRIVE A TARGETED
# APPLY. `scripts/up.sh` took the targeted-vs-atomic decision from the
# side-channel file ALONE and never consulted its own `$PARTIAL`. O-08 round 13
# reproduced it: a stub approve.sh that exits 0 having written tfplan.targets
# makes a plain `bash scripts/up.sh` -- no `--partial` anywhere -- perform a
# targeted apply.
#
# THIS WAS NOT A LIVE BUG AND MUST NOT BE RECORDED AS ONE. With the shipped
# pair the file cannot be present here: `scripts/approve.sh:115` removes it
# before the walk and REFUSES (exit 1) if the removal fails, so up.sh aborts at
# the approval step instead of reaching this decision. What R-51 fixes is that
# the whole guarantee rested on that single cross-script invariant with no
# independent defence on the up.sh side -- one edit to approve.sh, or one
# non-shipped copy of it, and a selection nobody approved under this invocation
# drives the apply.
#
# REFUSES RATHER THAN SILENTLY APPLYING THE WHOLE PLAN. The suggested one-liner
# in the row (`[ "$PARTIAL" -eq 1 ] && [ -s ... ]`) would fall through to the
# saved-plan apply, which is defensible -- the plan was just approved item by
# item -- but reaching this line at all means the cross-script invariant is
# already broken, and this script's own idiom for "a flag and the world
# disagree" is to stop and say so (the humanInteraction/--partial refusal above
# it, and the approve.sh-absent refusal below it, are both exactly that).
# A false refusal would need a non-empty tfplan.targets to survive approve.sh's
# unconditional pre-walk removal, which is the state this is about.
P="$WORK/p36"; scratch_project "$P" yes true true
cp "$UP" "$P/scripts/up.sh"; mk_stub_approve "$P"
# The O-01 content-keyed address again: a stale selection is most likely to
# carry one, and a refusal that mishandled quoting would show up here.
printf '%s\n' 'module.identity.azurerm_role_assignment.this["Network Contributor|controlPlaneUami|vnet"]' > "$P/targets.in"
make_stubs "$WORK/bin36" terraform mixed 0 clean
run_up_args "$P" "$WORK/bin36"
[ "$RC" -ne 0 ] && check "CASE 36: a targets file with no --partial is REFUSED (rc!=0)" 0 || check "CASE 36: a targets file with no --partial is REFUSED (rc=$RC, out=[$OUT])" 1
# The three assertions below are the ones that would still have teeth if the
# refusal were ever softened to the fall-through reading: nothing targeted, and
# nothing applied at all.
grep -q -- '^-target=' "$ARGV_LOG" && check "CASE 36b: ...and no -target reached the apply" 1 || check "CASE 36b: ...and no -target reached the apply" 0
grep -q '^=== apply$' "$ARGV_LOG" && check "CASE 36c: ...and NOTHING was applied" 1 || check "CASE 36c: ...and NOTHING was applied" 0
# NOT `has "$OUT" "--partial"`: that was this assertion's first form and it
# PASSED BEFORE THE FIX EXISTED -- the delegation banner in scripts/up.sh
# already prints the word
# when it delegates to the walk, so the assertion scored without testing
# anything. Measured on the red run, not reasoned about. It now names the file
# the operator has to delete, which no other message on this path prints.
#
# ONE MUTANT SURVIVES THIS ASSERTION AND IS EQUIVALENT, NOT A GAP. Vaguing only
# the FIRST of the two sentences that name the file leaves the "Delete ... and
# re-run" line still naming it, so the property asserted here is still TRUE
# under that mutant -- there is nothing to fix and it is NOT recorded as
# coverage. Removing BOTH mentions IS caught. Cited to ~/.claude-bg/r51_mut4.log,
# which measured THIS code; r51_mut1/r51_mut3 measured the pre-review script and
# a one-sentence form of the message, so they do not support this sentence.
{ has "$OUT" "up: FAILED" && has "$OUT" "tfplan.targets"; } && check "CASE 36d: ...and the message names the stale file to delete" 0 || check "CASE 36d: ...and the message names the stale file to delete (out=[$OUT])" 1

# CASE 37 — R-51 round-1 F1: THE CI BRANCH MUST NEVER TARGET, EVEN WITH A
# TARGETS FILE SITTING THERE. CASE 36 covers the approve.sh branch, which is
# the only door that exists today; this covers the INVARIANT instead of a door.
#
# WHY IT EXISTS: the round-1 reviewer added one assignment of PARTIAL_TARGETS
# to the humanInteraction=false branch and reached the targeted re-plan with
# $PARTIAL=0 -- the exact state R-51 forbids -- with every suite in the tree
# green. CASE 36 could not see it because it asserts about the OTHER branch.
#
# THE CI BRANCH IS THE ONE NOTHING EVER CLEANS: with humanInteraction:false
# up.sh never invokes approve.sh, so approve.sh's pre-walk removal -- the whole
# basis for "the file cannot be here" -- never runs on this path. A stale
# tfplan.targets from an earlier interactive run survives into CI untouched.
# That makes the seeded file below a REACHABLE state, not a contrived one.
# MEASURED: that mutant now fails this case, with and without the consumption
# guard in scripts/up.sh -- ~/.claude-bg/r51_mut4.log, mutants B and B2.
P="$WORK/p37"; scratch_project "$P" yes false true
cp "$UP" "$P/scripts/up.sh"
printf '%s\n' 'module.identity.azurerm_role_assignment.this["Network Contributor|controlPlaneUami|vnet"]' > "$P/tfplan.targets"
make_stubs "$WORK/bin37" terraform mixed 0 clean
run_up "$P" "$WORK/bin37"
APPLY_LINE="$(grep -a 'apply -input' "$CALLS" | tail -1)"
[ "$RC" -eq 0 ] && check "CASE 37: a seeded targets file does not disturb the CI apply (rc=0)" 0 || check "CASE 37: a seeded targets file does not disturb the CI apply (rc=$RC, out=[$OUT])" 1
has "$APPLY_LINE" "tfplan" && check "CASE 37b: ...which applies the SAVED PLAN" 0 || check "CASE 37b: ...which applies the SAVED PLAN (got [$APPLY_LINE])" 1
# THE ONE THAT CATCHES THE MUTANT. Asserted on the apply's real argv rather
# than on the printed line, because `${TARGET_ARGS[@]}` reaches argv directly.
grep -q -- '^-target=' "$ARGV_LOG" && check "CASE 37c: ...and NO -target, whatever is in the file" 1 || check "CASE 37c: ...and NO -target, whatever is in the file" 0
# THE CONTROL FOR CASE 36c (R-65). CASE 36c asserts `^=== apply$` is ABSENT,
# which passes against an argv log the stub never wrote, against a run that
# died before the apply, and against a typo in that pattern. Here the CI apply
# DID run, so the same record must be PRESENT -- the pair breaks if the stub
# stops recording applies or either spelling drifts.
grep -q '^=== apply$' "$ARGV_LOG" && check "CASE 37d: ...and the apply really DID run (the control for CASE 36c)" 0 || check "CASE 37d: ...and the apply really DID run (the control for CASE 36c)" 1

# CASE 30 — THE PARTIAL APPLY ITSELF: approve.sh present, a terminal, one item
# approved and one skipped. The apply must carry -target and must NOT carry
# the saved plan.
P="$WORK/p30"; scratch_project "$P" yes true true
cp "$UP" "$P/scripts/up.sh"; cp "${SELF_DIR}/scripts/approve.sh" "$P/scripts/approve.sh"
make_stubs "$WORK/bin30" terraform mixed 0 partialclean
if [ -n "$SCRIPT_BIN" ]; then
  # `mixed` is SIX items: create, update, delete, replace, replace, delete.
  # Approve the two NON-destructive ones and skip the four destructive ones:
  # Nothing destructive is approved here ON PURPOSE: this case is about the
  # ordinary targeted path, and R-58's lift means an approved destroy would
  # pull in U8's gate on the re-plan and make the case about that instead.
  # CASE 41 is where the destructive selection is driven. So the state this
  # case needs is "something approved, something skipped, nothing destructive
  # approved".
  # AMENDED AT R-46. The trailing `y` answers the re-plan confirmation, which
  # is new: terraform used to ask this question itself, because the targeted
  # apply ran from CONFIGURATION with no -auto-approve. R-46 applies a plan
  # FILE instead, and applying a saved plan never prompts, so up.sh asks.
  run_up_partial_tty "$P" "$WORK/bin30" 'y\ny\nn\nn\nn\nn\ny\n'
  PLAN_LINE="$(grep -a 'plan -input' "$CALLS" | tail -1)"
  APPLY_LINE="$(grep -a 'apply -input' "$CALLS" | tail -1)"
  has "$PLAN_LINE" "-target=" && check "CASE 30: the TARGETS go on the re-PLAN" 0 \
    || check "CASE 30: the TARGETS go on the re-PLAN (got [$PLAN_LINE])" 1
  has "$PLAN_LINE" "-out=" && check "CASE 30a: and that plan is written to a FILE" 0 \
    || check "CASE 30a: and that plan is written to a FILE (got [$PLAN_LINE])" 1
  # R-46's headline, asserted on the ARGV log so a `-target=` cannot hide in a
  # joined string: the apply is handed the re-planned FILE and nothing else.
  python3 - "$ARGV_LOG" <<'ARGV30_EOF'
import sys
args, seen = [], False
for line in open(sys.argv[1]):
    line = line.rstrip("\n")
    if line == "=== apply":
        args, seen = [], True
        continue
    if seen:
        args.append(line)
if not seen:
    print("   no apply argv was logged at all"); sys.exit(1)
bad = [a for a in args if a.startswith("-target=")]
if bad:
    print("   the apply still carries targets: " + " ".join(bad)); sys.exit(1)
if "tfplan.partial" not in args:
    print("   the apply was not handed the re-planned file: " + " ".join(args)); sys.exit(1)
if "tfplan" in args:
    print("   the apply was handed the SAVED plan: " + " ".join(args)); sys.exit(1)
sys.exit(0)
ARGV30_EOF
  check "CASE 30b: and the APPLY carries the re-planned file, with no -target and not the saved plan" $?
  has "$OUT" "R-9" && check "CASE 30c: the exceptional path is logged (R-9)" 0 \
    || check "CASE 30c: the exceptional path is logged (R-9)" 1
  [ -e "$P/tfplan.targets" ] && check "CASE 30d: the targets file is cleaned up" 1 \
    || check "CASE 30d: the targets file is cleaned up" 0
  # CASE 30e — THE SAVED PLAN IS CONSUMED ON THE PARTIAL PATH TOO (round-1 F4).
  # `consume_plan || true` in the partial block survived mutation: deleting it
  # left m07 at 180/180. Not equivalent -- up.sh only checks that $PLAN_OUT
  # EXISTS, with no staleness test, so a surviving tfplan means the next
  # `task up` applies the whole stale plan INCLUDING the items just skipped,
  # which is precisely the hazard --partial exists to avoid.
  [ -e "$P/tfplan" ] && check "CASE 30e: the saved plan is consumed by a partial apply" 1 \
    || check "CASE 30e: the saved plan is consumed by a partial apply" 0
  # CASE 30f — and the RE-PLANNED file is consumed too (R-46). It is a plan
  # that has been applied: leaving it behind invites a second apply of a plan
  # whose state has already moved, which is the hazard `consume_plan` exists
  # for on the normal path.
  [ -e "$P/tfplan.partial" ] && check "CASE 30f: the re-planned file is consumed too" 1 \
    || check "CASE 30f: the re-planned file is consumed too" 0
else
  skip_check "CASE 30: no 'script' binary, cannot drive a pty"
fi

# CASE 31 — WITHOUT a skip, --partial still applies the saved plan ATOMICALLY.
# Targeting is a cost, not a preference (PRD R-9), so approving everything must
# take the normal path even when --partial was passed.
P="$WORK/p31"; scratch_project "$P" yes true true
cp "$UP" "$P/scripts/up.sh"; cp "${SELF_DIR}/scripts/approve.sh" "$P/scripts/approve.sh"
make_stubs "$WORK/bin31" terraform mixed 0 clean
if [ -n "$SCRIPT_BIN" ]; then
  run_up_partial_tty "$P" "$WORK/bin31" 'a\n'   # approve ALL six
  APPLY_LINE="$(grep -a 'apply -input' "$CALLS" | tail -1)"
  has "$APPLY_LINE" "-target=" && check "CASE 31: nothing skipped => NO targeting (got [$APPLY_LINE])" 1 \
    || check "CASE 31: nothing skipped => no targeting" 0
  has "$APPLY_LINE" "tfplan" && check "CASE 31b: the saved plan is applied atomically" 0 \
    || check "CASE 31b: the saved plan is applied atomically (got [$APPLY_LINE])" 1
else
  skip_check "CASE 31: no 'script' binary, cannot drive a pty"
fi

# ---------------------------------------------------------------------------
# CASE 38 — R-46: U8 GATES THE RE-PLANNED PLAN. THE ROW'S WHOLE POINT.
# ---------------------------------------------------------------------------
# F6, raised by O-05's round-1 review: `--partial` discards the reviewed plan
# and plans afresh, so a destroy introduced by DRIFT -- or by a different input
# file -- was never seen by U8. This is the half the operator cannot reach on
# purpose: nobody chose it, the re-plan surfaced it. (The half they CAN reach
# -- approving a destroy under --partial -- was refused by O-05 and is allowed
# as of R-58; CASE 41 drives it and proves U8 gates that path too.)
# The stub answers `show -json tfplan.partial` with a DESTROY that appears in
# no row the operator walked.
# THE SAVED PLAN MUST BE CLEAN, and the first draft of this case got that
# wrong in the way that matters. With the `mixed` fixture the SAVED plan holds
# four destroys, so U8's first gate fires before `--partial` is reached at all
# -- and three of this case's assertions passed against a run that never got
# near the re-plan. A case whose evidence comes from the wrong gate is worse
# than no case. So: the operator reviews a plan with NOTHING destructive in
# it, and the destroy exists only in what the re-plan returns.
P="$WORK/p38"; scratch_project "$P" yes true false
cp "$UP" "$P/scripts/up.sh"; cp "${SELF_DIR}/scripts/approve.sh" "$P/scripts/approve.sh"
make_stubs "$WORK/bin38" terraform twobenign 0 driftdestroy
if [ -n "$SCRIPT_BIN" ]; then
  # Approve one row, skip the other, so approve.sh writes a targets file.
  # Nothing
  # the operator saw or chose is destructive.
  run_up_partial_tty "$P" "$WORK/bin38" 'y\nn\n'
  has "$OUT" "azurerm_bastion_host.drifted" \
    && check "CASE 38: a destroy that only the RE-PLAN contains is SHOWN to the operator" 0 \
    || check "CASE 38: a destroy that only the RE-PLAN contains is SHOWN to the operator" 1
  # COUNTED, so this cannot be satisfied by the saved plan's gate: the saved
  # plan here destroys NOTHING, and the re-plan destroys exactly one thing.
  has "$OUT" "destroys or REPLACES (1)" \
    && check "CASE 38a: and it goes through U8's gate, not terraform's generic prompt" 0 \
    || check "CASE 38a: and it goes through U8's gate, not terraform's generic prompt" 1
  grep -a 'apply -input' "$CALLS" >/dev/null \
    && check "CASE 38b: and with the confirmation unanswered, NOTHING is applied" 1 \
    || check "CASE 38b: and with the confirmation unanswered, NOTHING is applied" 0
  [ "$RC" -ne 0 ] && check "CASE 38c: and the run fails rather than succeeding quietly" 0 \
    || check "CASE 38c: and the run fails rather than succeeding quietly (rc=$RC)" 1

  # THE CONTROL. Without it, every assertion above is satisfied by a script
  # that refuses --partial outright, and the case would prove nothing about
  # the gate. Same drift, confirmDestroy:true -> it applies.
  P="$WORK/p38b"; scratch_project "$P" yes true true
  cp "$UP" "$P/scripts/up.sh"; cp "${SELF_DIR}/scripts/approve.sh" "$P/scripts/approve.sh"
  make_stubs "$WORK/bin38b" terraform twobenign 0 driftdestroy
  run_up_partial_tty "$P" "$WORK/bin38b" 'y\nn\ny\n'
  grep -a 'apply -input' "$CALLS" >/dev/null \
    && check "CASE 38d: CONTROL -- with confirmDestroy:true the same drift APPLIES" 0 \
    || check "CASE 38d: CONTROL -- with confirmDestroy:true the same drift APPLIES" 1
else
  skip_check "CASE 38: no 'script' binary, cannot drive a pty"
fi

# ---------------------------------------------------------------------------
# CASE 39 — R-46: the re-plan FAILS CLOSED. A plan that did not run, or that
# wrote nothing, must never fall through to an apply.
# ---------------------------------------------------------------------------
# Both shapes are real: `plan` exits non-zero on a provider error or a stale
# lock, and `plan -out=` writes nothing on a full disk or a read-only
# directory. Before R-46 neither could happen on this path, because there was
# no plan file -- which is exactly why they have to be proven now.
P="$WORK/p39"; scratch_project "$P" yes true true
cp "$UP" "$P/scripts/up.sh"; cp "${SELF_DIR}/scripts/approve.sh" "$P/scripts/approve.sh"
make_stubs "$WORK/bin39" terraform mixed 0 partialclean "" rc1
if [ -n "$SCRIPT_BIN" ]; then
  run_up_partial_tty "$P" "$WORK/bin39" 'y\ny\nn\nn\nn\nn\ny\n'
  grep -a 'apply -input' "$CALLS" >/dev/null \
    && check "CASE 39: a FAILED re-plan applies nothing" 1 \
    || check "CASE 39: a FAILED re-plan applies nothing" 0
  [ "$RC" -ne 0 ] && check "CASE 39a: and the run fails" 0 \
    || check "CASE 39a: and the run fails (rc=$RC)" 1

  P="$WORK/p39b"; scratch_project "$P" yes true true
  cp "$UP" "$P/scripts/up.sh"; cp "${SELF_DIR}/scripts/approve.sh" "$P/scripts/approve.sh"
  make_stubs "$WORK/bin39b" terraform mixed 0 partialclean "" nofile
  run_up_partial_tty "$P" "$WORK/bin39b" 'y\ny\nn\nn\nn\nn\ny\n'
  grep -a 'apply -input' "$CALLS" >/dev/null \
    && check "CASE 39b: a re-plan that wrote NO FILE applies nothing" 1 \
    || check "CASE 39b: a re-plan that wrote NO FILE applies nothing" 0
  [ "$RC" -ne 0 ] && check "CASE 39c: and that run fails too" 0 \
    || check "CASE 39c: and that run fails too (rc=$RC)" 1
else
  skip_check "CASE 39: no 'script' binary, cannot drive a pty"
fi

# ---------------------------------------------------------------------------
# CASE 40 — R-46: the operator can still REFUSE what the re-plan shows.
# ---------------------------------------------------------------------------
# THIS IS NOT A NEW CHECKPOINT, IT IS THE ONE R-46 WOULD OTHERWISE HAVE
# REMOVED. The old targeted apply ran from configuration without
# -auto-approve, so terraform printed its own plan and asked; the row's own
# Acceptance lists that as a shipped mitigation. Applying a plan FILE never
# prompts, so the question has to be asked by up.sh or it is simply gone --
# and gone would mean a drift-induced UPDATE nobody reviewed applies silently,
# trading one hole for another in the row that exists to close one.
P="$WORK/p40"; scratch_project "$P" yes true true
cp "$UP" "$P/scripts/up.sh"; cp "${SELF_DIR}/scripts/approve.sh" "$P/scripts/approve.sh"
make_stubs "$WORK/bin40" terraform mixed 0 partialclean
if [ -n "$SCRIPT_BIN" ]; then
  run_up_partial_tty "$P" "$WORK/bin40" 'y\ny\nn\nn\nn\nn\nn\n'
  grep -a 'apply -input' "$CALLS" >/dev/null \
    && check "CASE 40: answering no to the re-plan applies NOTHING" 1 \
    || check "CASE 40: answering no to the re-plan applies NOTHING" 0
  [ "$RC" -ne 0 ] && check "CASE 40a: and the run reports that it stopped" 0 \
    || check "CASE 40a: and the run reports that it stopped (rc=$RC)" 1
  has "$OUT" "nothing was applied" \
    && check "CASE 40b: and says so in words, not just in a status" 0 \
    || check "CASE 40b: and says so in words, not just in a status" 1
else
  skip_check "CASE 40: no 'script' binary, cannot drive a pty"
fi

# ---------------------------------------------------------------------------
# CASE 41 — R-58: AN APPROVED DESTROY REACHES THE TARGETED RE-PLAN, AND U8'S
# RE-TYPE FIRES THERE.
# ---------------------------------------------------------------------------
# O-05 made approve.sh REFUSE a targeted set containing a destroy, so this
# path could not be driven and no case covered it. R-58 lifted that refusal on
# the operator's ruling, which makes the path reachable for the first time --
# and a newly reachable path with no case on it is how a lift becomes a hole.
#
# WHAT THIS PROVES, and why it needs confirmDestroy FALSE. With it true the
# gate only PERMITS: it prints "destroy permitted" and returns, so a case
# built that way would show the destroy passing through and prove nothing
# about the re-type. False is the setting under which U8 actually asks, so it
# is the setting that can show the asking.
#
# THE GATE FIRES TWICE, and that is the answer to "is lifting safe". The saved
# plan is gated before approve.sh runs, and the RE-PLANNED file is gated again
# before it is applied. The operator re-types the address both times. The
# second one is the one R-58 depends on and the one nothing covered.
P="$WORK/p41"; scratch_project "$P" yes true false
cp "$UP" "$P/scripts/up.sh"; cp "${SELF_DIR}/scripts/approve.sh" "$P/scripts/approve.sh"
make_stubs "$WORK/bin41" terraform destroyfirst 0 approveddestroy
if [ -n "$SCRIPT_BIN" ]; then
  _a41='module.bastion.azurerm_bastion_host.this'
  # saved-plan re-type, approve the destroy, skip the benign row, re-type
  # again for the re-plan, then confirm the targeted apply.
  run_up_partial_tty "$P" "$WORK/bin41" "$_a41\ny\nn\n$_a41\ny\n"
  has "$OUT" "approve: NOTE" \
    && check "CASE 41: approve.sh NOTICES an approved destroy instead of refusing it" 0 \
    || check "CASE 41: approve.sh NOTICES an approved destroy instead of refusing it" 1
  has "$OUT" "$P_R67_REFUSED_PARTIAL_CANNOT_TAR" \
    && check "CASE 41a: and the O-05 refusal is gone, not merely unreached" 1 \
    || check "CASE 41a: and the O-05 refusal is gone, not merely unreached" 0
  # COUNTED. The saved plan gates once and the re-plan gates again; one
  # occurrence would mean the targeted path was never gated, which is the
  # whole question R-58 turns on.
  _n41="$(grep -ac 'to confirm, re-type this address exactly' <<<"$OUT")"
  [ "$_n41" -eq 2 ] \
    && check "CASE 41b: and U8's re-type fires TWICE -- saved plan AND re-plan" 0 \
    || { echo "   re-type prompts seen: $_n41 (want 2)"
         check "CASE 41b: and U8's re-type fires TWICE -- saved plan AND re-plan" 1; }
  grep -a -- '-target=module.bastion.azurerm_bastion_host.this' "$ARGV_LOG" >/dev/null \
    && check "CASE 41c: and the destroy is actually in the targeted argv" 0 \
    || check "CASE 41c: and the destroy is actually in the targeted argv" 1
  grep -a 'apply -input' "$CALLS" >/dev/null \
    && check "CASE 41d: and the apply runs once both gates are satisfied" 0 \
    || check "CASE 41d: and the apply runs once both gates are satisfied" 1

  # THE CONTROL, and what it does NOT control, because the first draft
  # over-claimed. It is not true that "without this, every assertion above is
  # satisfied by a script that stopped gating the re-plan" -- CASE 41b already
  # fails against exactly that script, counting one re-type prompt instead of
  # two. What this adds is the OUTCOME: that a wrong answer at the second gate
  # applies nothing. Note 41e/41f alone would survive a no-gate script, since
  # the wrong address would then be eaten by the re-plan's own [y/N] prompt --
  # so 41b and this control are load-bearing together and neither alone.
  P="$WORK/p41b"; scratch_project "$P" yes true false
  cp "$UP" "$P/scripts/up.sh"; cp "${SELF_DIR}/scripts/approve.sh" "$P/scripts/approve.sh"
  make_stubs "$WORK/bin41b" terraform destroyfirst 0 approveddestroy
  run_up_partial_tty "$P" "$WORK/bin41b" "$_a41\ny\nn\nnot.the.address\ny\n"
  grep -a 'apply -input' "$CALLS" >/dev/null \
    && check "CASE 41e: a WRONG address at the re-plan's gate applies NOTHING" 1 \
    || check "CASE 41e: a WRONG address at the re-plan's gate applies NOTHING" 0
  [ "$RC" -ne 0 ] \
    && check "CASE 41f: and the run fails rather than succeeding quietly" 0 \
    || check "CASE 41f: and the run fails rather than succeeding quietly (rc=$RC)" 1

  # THE OTHER HALF OF THE AXIS, and it exists because the first draft of
  # approve.sh's own NOTICE stated it BACKWARDS: it told the operator that up
  # "refuses outright when confirmDestroy is false", when false is precisely
  # the setting under which up ASKS, and TRUE is the one that applies on
  # sight. Review measured an approved destroy applying with zero re-type
  # prompts while that sentence was on screen promising one. The wording is
  # fixed; this pins it, because a corrected sentence that nothing checks
  # goes stale exactly like the one it replaced.
  P="$WORK/p41c"; scratch_project "$P" yes true true
  cp "$UP" "$P/scripts/up.sh"; cp "${SELF_DIR}/scripts/approve.sh" "$P/scripts/approve.sh"
  make_stubs "$WORK/bin41c" terraform destroyfirst 0 approveddestroy
  run_up_partial_tty "$P" "$WORK/bin41c" 'y\nn\ny\n'
  _n41c="$(grep -ac 'to confirm, re-type this address exactly' <<<"$OUT")"
  [ "$_n41c" -eq 0 ] \
    && check "CASE 41g: with confirmDestroy TRUE the re-type is never asked" 0 \
    || { echo "   re-type prompts seen: $_n41c (want 0)"
         check "CASE 41g: with confirmDestroy TRUE the re-type is never asked" 1; }
  has "$OUT" "destroy permitted" \
    && check "CASE 41h: and U8 says it PERMITTED the destroy rather than gating it" 0 \
    || check "CASE 41h: and U8 says it PERMITTED the destroy rather than gating it" 1
  grep -a 'apply -input' "$CALLS" >/dev/null \
    && check "CASE 41i: and the destroy is applied on sight, which is the documented behaviour" 0 \
    || check "CASE 41i: and the destroy is applied on sight, which is the documented behaviour" 1
else
  skip_check "CASE 41: no 'script' binary, cannot drive a pty"
fi

echo "test_m07_up: $pass passed, $fail failed, $skipped skipped"
[ "$skipped" -eq 0 ] || echo "  NOTE: skipped assertions are NOT evidence — see the SKIP lines above."
[ "$fail" -eq 0 ] || exit 1
