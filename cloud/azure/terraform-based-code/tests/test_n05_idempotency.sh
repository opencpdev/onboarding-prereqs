#!/usr/bin/env bash
# =============================================================================
# tests/test_n05_idempotency.sh — N-05 (AC-4): a second `up` must show no diff.
#
# TWO ORACLES, BECAUSE NEITHER ALONE COVERS THE CLAIM.
#
#  A. tests/idempotency.tftest.hcl applies tests/data/valid.yaml and re-plans
#     against that state, asserting the 22 root outputs are unchanged. Its
#     surface is the OUTPUTS: drift in an attribute that reaches no output --
#     a tag, a node-pool label -- is invisible to it.
#  B. This file scans EVERY .tf in the config for the constructs that make a
#     re-run differ at all -- more precisely, the ENUMERATED set below, which
#     is not the same as "anything non-deterministic": `timestamp()`,
#     `uuid()`, `bcrypt()`, and `random_*` resources with no `keepers`.
#     KNOWN GAP, latent not live: `time_rotating`/`time_static` (hashicorp/time)
#     are caught by neither scanner. No `random` or `time` provider is declared
#     in versions.tf today, so nothing in-tree can trip it -- but adding one
#     would need this list widened. That
#     catches the class A cannot see, and catches it before it needs a fixture.
#
# WHAT NEITHER CAN DO -- the honest half of AC-4. Both are MOCKED and offline.
# They prove the CONFIGURATION is deterministic. They cannot prove Azure
# returns what it accepted: server-side normalisation (a name lower-cased, a
# CIDR reformatted, an unrequested default injected) produces a real second-`up`
# diff that no offline artefact can show. Confirming that needs one real
# `task plan` against a live subscription, and is recorded as a row in
# `Manual validations` in reviewer-agent-first-synthesis-items-tracker.md.
# N-05 is therefore `Partial`, not Done, and its row says so.
#
# EVERY MUTATION RUNS IN A THROWAWAY COPY. The real tree is never written to --
# CASE 11 proves it by checksum. This matters more than tidiness here: two
# `task test` runs on this box have been killed by the host memory watchdog
# (see N-04's row), and a suite that plants into the real tree and is then
# SIGKILLed leaves a poisoned config staged for commit.
#
# CASES: 1-11 — see the banners below. Cases 3, 5, 8 and 9 are SELF-PROOFS:
# each plants a defect and requires the oracle above it to report. A scanner
# or an assertion that has never been shown to fire is not evidence.
#
# Self-proofs are CASES, not a one-off manual check: a scanner that cannot be
# shown to report is indistinguishable from one whose glob matches nothing.
# =============================================================================
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$SELF_DIR" || exit 99
pass=0; fail=0
ok()   { pass=$((pass+1)); printf '  PASS  %s\n' "$1"; }
bad()  { fail=$((fail+1)); printf '  FAIL  %s -- %s\n' "$1" "${2:-}"; }
die()  { echo "FATAL: $*" >&2; exit 99; }
case_() { printf '\nCASE %s: %s\n' "$1" "$2"; }

IAC=""
for b in terraform tofu; do command -v "$b" >/dev/null 2>&1 && { IAC="$b"; break; }; done
[ -n "$IAC" ] || die "neither terraform nor tofu is on PATH."
MIRROR="$SELF_DIR/.terraform/providers"
[ -d "$MIRROR" ] || die "$MIRROR missing — run 'task install' first."

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT INT TERM HUP

TREE_SUM_BEFORE="$(find . \( -name '*.tf' -o -name '*.tftest.hcl' -o -name '*.sh' -o -path './tests/data/*' \) -not -path './.terraform/*' -print0 2>/dev/null | sort -z | xargs -0 md5sum 2>/dev/null | md5sum)"

# --- the scanners, defined ONCE and reused by their own self-proofs ---------
# NONDET_RE lists the functions whose value changes between two evaluations of
# the same configuration. `plantimestamp()` is included even though it is
# constant WITHIN a plan: across two plans it differs, which is exactly AC-4.
NONDET_RE='\b(timestamp|plantimestamp|uuid|uuidv4|bcrypt)\('

scan_files() {   # emit the .tf files that ARE the configuration
  local base="${1:-.}"
  find "$base" -name '*.tf' \
       -not -path '*/.terraform/*' -not -path '*/tests/*' -not -path '*/terratest/*' \
       | LC_ALL=C sort
}
scan_nondet() {  # emit "file:line:text" for each non-deterministic call
  local base="${1:-.}" f
  while IFS= read -r f; do
    grep -nE "$NONDET_RE" "$f" 2>/dev/null | sed "s|^|$f:|"
  done < <(scan_files "$base")
}
scan_unkeyed_random() {  # random_* resource blocks that declare no keepers
  local base="${1:-.}" f
  while IFS= read -r f; do
    # TWO FALSE NEGATIVES, both found by adversarial review and both reproduced
    # before fixing (they are now CASE 5 assertions, so they cannot come back):
    #   * `$0 ~ /keepers/` matched a COMMENT -- "# keepers are not needed here"
    #     silenced the report for a genuinely unkeyed resource. Comments are now
    #     stripped before any matching.
    #   * `NR>ln` could never be true for a SINGLE-LINE block
    #     (`resource "random_id" "bad" { byte_length = 4 }`), so depth hit 0 on
    #     the header line, the print was skipped, and `inb` stayed 1 to EOF --
    #     suppressing every later block in the same file too.
    # This scanner is the ONLY oracle for drift that reaches no output, so a
    # false negative here is not cosmetic.
    awk -v FN="$f" '
      { line=$0; sub(/#.*/, "", line) }
      line ~ /^[[:space:]]*resource[[:space:]]+"random_/ { inb=1; kee=0; hdr=line; ln=NR; depth=0 }
      inb { if (line ~ /keepers[[:space:]]*=/) kee=1
            n=gsub(/\{/,"{",line); m=gsub(/\}/,"}",line); depth+=n-m
            if (depth<=0) { if (!kee) print FN ":" ln ":" hdr; inb=0 } }
    ' "$f"
  done < <(scan_files "$base")
}

# --- one throwaway copy, one init, used by every plant ----------------------
mkcopy() {
  local dest="$1"; mkdir -p "$dest"
  tar -cf - --exclude='.terraform' --exclude='.terraform.tfstate*' \
      --warning=no-timestamp ./*.tf modules inputs tests .terraform.lock.hcl \
      2>"$WORK/tar.err" | tar -xf - --warning=no-timestamp -C "$dest" 2>>"$WORK/tar.err" || true
  local missing=""
  for f in outputs.tf main.tf modules/network/main.tf tests/idempotency.tftest.hcl .terraform.lock.hcl; do
    [ -e "$dest/$f" ] || missing="$missing $f"
  done
  [ -z "$missing" ] || die "scratch copy missing:$missing ($(tail -2 "$WORK/tar.err"))"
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
COPY="$WORK/copy"; mkcopy "$COPY"
cp "$COPY/outputs.tf" "$WORK/outputs.pristine"
cp "$COPY/tests/idempotency.tftest.hcl" "$WORK/idem.pristine"
export TF_CLI_CONFIG_FILE="$COPY/cli.hcl" TF_IN_AUTOMATION=1
( cd "$COPY" && "$IAC" init -backend=false -input=false ) >"$WORK/init.log" 2>&1 \
  || die "init -backend=false failed in the copy: $(tail -5 "$WORK/init.log")"

native() {  # run the idempotency file in the copy; echo pass|fail
  ( cd "$COPY" && "$IAC" test -filter=tests/idempotency.tftest.hcl ) >"$WORK/nat.log" 2>&1 \
    && echo pass || echo fail
}
restore_copy() { cp "$WORK/outputs.pristine" "$COPY/outputs.tf"; }

printf 'tests/test_n05_idempotency.sh — N-05 (AC-4) idempotency\n'

# ---------------------------------------------------------------------------
# CASE 1 — the shipped configuration is free of non-deterministic calls
case_ 1 "the configuration contains no non-deterministic function call"
hits="$(scan_nondet .)"
[ -z "$hits" ] && ok 'no timestamp()/uuid()/bcrypt() anywhere in the config' \
  || bad 'no timestamp()/uuid()/bcrypt() anywhere in the config' "$hits"

# ---------------------------------------------------------------------------
# CASE 2 — the scanner's file list equals an INDEPENDENT find, so it cannot re-state its own glob
case_ 2 "the scanner's file list equals an independent find (it must not re-implement its own glob)"
# N-04 round 10: a coverage check that RE-STATES the glob under test is
# unfalsifiable. This compares against a separately-written find.
indep="$(find . -name '*.tf' -not -path '*/.terraform/*' -not -path './tests/*' | LC_ALL=C sort)"
mine="$(scan_files .)"
[ "$indep" = "$mine" ] && ok "scanner sees exactly the independent list ($(printf '%s\n' "$mine" | grep -c .) files)" \
  || bad 'scanner file list disagrees with independent find' "$(diff <(echo "$indep") <(echo "$mine") | sed -n '1,5p')"
[ "$(printf '%s\n' "$mine" | grep -c .)" -ge 8 ] && ok 'the scanned set is non-trivial (>= 8 files)' \
  || bad 'the scanned set is non-trivial (>= 8 files)' "$(printf '%s\n' "$mine" | grep -c .)"

# ---------------------------------------------------------------------------
# CASE 3 — SELF-PROOF of the non-determinism scanner, at root level and inside modules/
case_ 3 "SELF-PROOF: a planted timestamp() IS reported (a silent scanner is worthless)"
printf 'locals {\n  planted = timestamp()\n}\n' > "$COPY/zz_planted.tf"
p_hits="$(scan_nondet "$COPY")"
case "$p_hits" in *zz_planted.tf*) ok 'planted timestamp() detected in a root-level .tf' ;;
  *) bad 'planted timestamp() detected in a root-level .tf' "$p_hits" ;; esac
mkdir -p "$COPY/modules/zzdeep"
printf 'locals {\n  planted = uuid()\n}\n' > "$COPY/modules/zzdeep/main.tf"
p_hits="$(scan_nondet "$COPY")"
case "$p_hits" in *zzdeep/main.tf*) ok 'planted uuid() detected inside modules/ (glob reaches submodules)' ;;
  *) bad 'planted uuid() detected inside modules/' "$p_hits" ;; esac
rm -f "$COPY/zz_planted.tf"; rm -rf "$COPY/modules/zzdeep"
[ -z "$(scan_nondet "$COPY")" ] && ok 'copy is clean again once the plants are removed' \
  || bad 'copy is clean again once the plants are removed' "$(scan_nondet "$COPY")"

# ---------------------------------------------------------------------------
# CASE 4 — no random_* resource without keepers
case_ 4 "no random_* resource without keepers (an unkeyed random re-rolls on every apply)"
r_hits="$(scan_unkeyed_random .)"
[ -z "$r_hits" ] && ok 'no unkeyed random_* resource in the config' \
  || bad 'no unkeyed random_* resource in the config' "$r_hits"

# ---------------------------------------------------------------------------
# CASE 5 — SELF-PROOF of the keepers scanner, with a keyed over-refusal control
case_ 5 "SELF-PROOF: the keepers scanner reports an unkeyed random_ and spares a keyed one"
printf 'resource "random_string" "bad" {\n  length = 8\n}\n' > "$COPY/zz_rand.tf"
case "$(scan_unkeyed_random "$COPY")" in *zz_rand.tf*) ok 'unkeyed random_string reported' ;;
  *) bad 'unkeyed random_string reported' "$(scan_unkeyed_random "$COPY")" ;; esac
printf 'resource "random_string" "good" {\n  length = 8\n  keepers = {\n    k = "v"\n  }\n}\n' > "$COPY/zz_rand.tf"
case "$(scan_unkeyed_random "$COPY")" in *zz_rand.tf*) bad 'KEYED random_string must NOT be reported (over-refusal control)' "$(scan_unkeyed_random "$COPY")" ;;
  *) ok 'keyed random_string is not reported (over-refusal control)' ;; esac
# the two shapes adversarial review proved were MISSED before this fix
printf 'resource "random_string" "cmt" {\n  # keepers are not needed here\n  length = 8\n}\n' > "$COPY/zz_rand.tf"
case "$(scan_unkeyed_random "$COPY")" in *zz_rand.tf*) ok 'a COMMENT mentioning keepers does not suppress the report' ;;
  *) bad 'a COMMENT mentioning keepers does not suppress the report' 'false negative returned' ;; esac
printf 'resource "random_id" "one" { byte_length = 4 }\n' > "$COPY/zz_rand.tf"
case "$(scan_unkeyed_random "$COPY")" in *zz_rand.tf*) ok 'a SINGLE-LINE unkeyed block is reported' ;;
  *) bad 'a SINGLE-LINE unkeyed block is reported' 'false negative returned' ;; esac
printf 'resource "random_id" "one" { keepers = { k = "v" } }\n' > "$COPY/zz_rand.tf"
case "$(scan_unkeyed_random "$COPY")" in *zz_rand.tf*) bad 'a SINGLE-LINE KEYED block must not be reported' 'over-refusal' ;;
  *) ok 'a single-line KEYED block is not reported (over-refusal control)' ;; esac
rm -f "$COPY/zz_rand.tf"

# ---------------------------------------------------------------------------
# CASE 6 — the native oracle exists and asserts ACROSS the apply boundary
case_ 6 "the native oracle exists and actually asserts across the apply boundary"
F=tests/idempotency.tftest.hcl
[ -s "$F" ] && ok 'tests/idempotency.tftest.hcl exists and is non-empty' || bad 'tests/idempotency.tftest.hcl exists and is non-empty'
grep -q 'command = apply' "$F" && ok 'it performs a real apply' || bad 'it performs a real apply'
# DERIVED, NOT ESTIMATED: `grep -c` counts LINES, not occurrences. Printing a
# line count as a reference count is the exact error R-33's row already records
# ("42 ... was the count of LINES"); measured here, 10 lines carry 33 references.
n_ref="$(grep -o 'run\.first_apply\.' "$F" | wc -l)"
[ "$n_ref" -ge 7 ] && ok "it compares re-planned outputs against the applied run ($n_ref references)" \
  || bad 'it compares re-planned outputs against the applied run' "only $n_ref references"
grep -q 'anti_vacuity' "$F" && ok 'it carries an anti-vacuity run (guards null==null)' || bad 'it carries an anti-vacuity run'

# ---------------------------------------------------------------------------
# CASE 7 — the native oracle passes on the unmutated config
case_ 7 "the native oracle PASSES on the unmutated config"
[ "$(native)" = "pass" ] && ok 'idempotency.tftest.hcl passes in the scratch copy' \
  || bad 'idempotency.tftest.hcl passes in the scratch copy' "$(tail -4 "$WORK/nat.log")"

# ---------------------------------------------------------------------------
# CASE 8 — SELF-PROOF: a planted re-evaluating expression turns the oracle RED
case_ 8 "SELF-PROOF: planting a re-evaluating expression into an output turns it RED"
python3 - "$COPY/outputs.tf" <<'PY'
import sys
p=sys.argv[1]; s=open(p).read()
i=s.index('output "rg_name"'); j=s.index('}', s.index('value', i))
seg=s[i:j]; new=seg.replace('value       =','value       = timestamp() == "" ? null :',1)
if new==seg: new=seg.replace('value =','value = timestamp() == "" ? null :',1)
assert new!=seg, seg
open(p,'w').write(s[:i]+new+s[j:])
PY
[ "$(native)" = "fail" ] && ok 'a planted timestamp() in an output makes the oracle FAIL' \
  || bad 'a planted timestamp() in an output makes the oracle FAIL' 'it stayed green -- the oracle proves nothing'
# MEASURED, and it changes what this case can claim: `timestamp()` is UNKNOWN
# at plan time, so the oracle reds with "Unknown condition value" rather than a
# value mismatch. That is a real detection -- but on its own it would leave the
# `==` comparisons UNPROVEN, since only the unknown-value path would ever have
# fired. Both signals are therefore accepted here, and CASE 9 below proves the
# equality path separately. Without CASE 9 the 7 equality assertions in the oracle
# could be decorative and this suite could not tell.
if grep -qE 'IDEMPOTENCY \(network\)|Unknown condition value' "$WORK/nat.log"; then
  ok 'the red is an idempotency verdict (value mismatch or unknown-at-plan), not an unrelated crash'
else
  bad 'the red is an idempotency verdict' "$(grep -E 'Error|assert' "$WORK/nat.log" | sed -n '1,3p')"
fi
restore_copy

# ---------------------------------------------------------------------------
# CASE 9 — SELF-PROOF: all 7 equality assertions, one plant per run
case_ 9 "SELF-PROOF: EACH of the 7 equality assertions is reached and can fail"
# ONE PLANT PER LEVEL, SEVEN RUNS. The first version mutated only assertion 1,
# and review scored that correctly as proving 1 of 7: the other six were
# unproven, and it was unknown whether they were even REACHED once an earlier
# assertion failed. Planting exactly one wrong comparand per run removes that
# question -- each run carries a single planted failure, so the message that
# comes back can only be that assertion's.
# It also settles assertion 7, which is `null == null` under valid.yaml and can
# never be FALSE: a wrong comparand still makes it fail, which is what separates
# "never false" from "never evaluated".
lvl_names="network|identity, control plane|identity, kubelet|aks|bastion|access|egress/remote_dns"
lvl_exprs="output.rg_name == run.first_apply.rg_name|output.cp_uami_id == run.first_apply.cp_uami_id|output.kubelet_uami_id == run.first_apply.kubelet_uami_id|output.cluster_id == run.first_apply.cluster_id|output.bastion_id == run.first_apply.bastion_id|output.rbac_assignment_ids == run.first_apply.rbac_assignment_ids|output.firewall_private_ip == run.first_apply.firewall_private_ip"
i=1
while [ "$i" -le 7 ]; do
  nm="$(printf '%s' "$lvl_names" | cut -d'|' -f"$i")"
  ex="$(printf '%s' "$lvl_exprs" | cut -d'|' -f"$i")"
  lhs="${ex%% ==*}"
  # NO CLOSING PAREN in the match below: assertion 7's message is
  # "IDEMPOTENCY (egress/remote_dns, disabled in valid.yaml)", so matching
  # "IDEMPOTENCY (egress/remote_dns)" scored a genuine detection as a miss.
  # The assertion was reached and DID fail; only the expected string was wrong.
  cp "$WORK/idem.pristine" "$COPY/tests/idempotency.tftest.hcl"
  sed -i "s|$ex|$lhs == \"n05-deliberately-wrong\"|" "$COPY/tests/idempotency.tftest.hcl"
  # THE PLANT MUST BE PROVEN TO HAVE APPLIED BEFORE ITS RESULT MEANS ANYTHING.
  # A `terraform fmt` reflow silently broke an anchor during this very item and
  # the unmutated file then reported green -- the same class N-04's row records.
  if ! grep -q 'n05-deliberately-wrong' "$COPY/tests/idempotency.tftest.hcl"; then
    bad "assertion $i ($nm): the plant did not apply" "sed matched no '$ex'"
  elif [ "$(native)" = "fail" ] && grep -qF "IDEMPOTENCY ($nm" "$WORK/nat.log"; then
    ok "assertion $i ($nm) is reached AND its equality can fail"
  else
    bad "assertion $i ($nm) is reached AND its equality can fail" "$(grep -F 'IDEMPOTENCY' "$WORK/nat.log" | sed -n '1,2p')"
  fi
  i=$((i+1))
done
cp "$WORK/idem.pristine" "$COPY/tests/idempotency.tftest.hcl"

# ---------------------------------------------------------------------------
# CASE 10 — the oracle is green again once the plant is removed
case_ 10 "and it goes GREEN again once the plant is removed (the red was the plant, not the copy)"
restore_copy
[ "$(native)" = "pass" ] && ok 'oracle green again after restore' \
  || bad 'oracle green again after restore' "$(tail -4 "$WORK/nat.log")"

# ---------------------------------------------------------------------------
# CASE 11 — the real working tree was never written to
case_ 11 "the real working tree was never written to"
TREE_SUM_AFTER="$(find . \( -name '*.tf' -o -name '*.tftest.hcl' -o -name '*.sh' -o -path './tests/data/*' \) -not -path './.terraform/*' -print0 2>/dev/null | sort -z | xargs -0 md5sum 2>/dev/null | md5sum)"
[ "$TREE_SUM_BEFORE" = "$TREE_SUM_AFTER" ] && ok 'every .tf in the real tree is byte-identical to before this suite ran' \
  || bad 'every .tf in the real tree is byte-identical to before this suite ran' "checksum changed -- INSPECT git diff NOW"

printf '\ntest_n05_idempotency: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
