#!/usr/bin/env bash
# =============================================================================
# tests/test_n06_opentofu.sh — N-06 (DL-T6): OpenTofu compatibility, MEASURED.
#
# Acceptance is "`tofu validate`/`plan` works OR gaps documented". Both halves
# are true here and this file proves each rather than asserting it:
#
#   WORKS  — the CONFIGURATION is OpenTofu-clean. `tofu init -backend=false`
#            plus `tofu validate` succeed on a copy containing every `.tf` and
#            every module, and CASE 4 proves that check can fail.
#   GAP    — the TEST SUITE cannot run under OpenTofu. THREE independent
#            capability differences, counted by CASE 6, not one:
#              53  `Module instance address with keys`   (module.network[0]...)
#               3  `Resource instance address with keys` (this["AzureBastion.."])
#               3  `Unsupported argument` on `override_during` (remote_dns)
#              59  total, across 6 test files.
#            `override_during` is its OWN blocker: OpenTofu v1.12.5 has no such
#            argument, so it survives any fix to addressing.
#
# "THERE IS NOTHING TO RENAME" WAS FALSE, and an earlier version of this header
# said it. Measured (CASE 7): de-indexing clears the module-instance class
# ENTIRELY, 53 -> 0 — those addresses ARE renameable as far as OpenTofu is
# concerned. What it cannot do is make the suite work: resource-key errors rise
# 3 -> 24 (the de-indexed targets keep their ["key"]) and override_during
# survives at 3.
#
# THE REAL BLOCKER IS ON THE TERRAFORM SIDE, and CASE 7b asserts it rather than
# merely stating it here:
#   * OpenTofu REFUSES `module.network[0]...` outright.
#   * Terraform ACCEPTS `module.network...` without the index and then SILENTLY
#     IGNORES the override. Measured, one copy, one binary: indexed
#     `terraform test` = 132 passed / 0 failed; de-indexed = 113 passed /
#     4 failed / **15 SKIPPED** (113+4+15 = 132 — the 15 never ran, the R-26
#     skip-after-failure artefact, and an earlier version of this header quoted
#     "113 / 4" as though the suite had completed). The failures are WRONG
#     VALUES, not syntax: the bastion receives the generic mock subnet instead
#     of the pinned `AzureBastionSubnet`, which azurerm rejects client-side.
#     Other value errors appear too (scope, Azure-ID, PublicIP parsing).
#     A silently-ignored override is worse than a rejected one, which is why
#     this direction is closed rather than shipped.
#
# CONSEQUENCE, recorded so it is not rediscovered: `task test` is a TERRAFORM
# gate. Running it under OpenTofu needs OpenTofu to grow instance-address
# targets AND `override_during`, or this suite to stop pinning instances.
# Neither is N-06's to do. The operator decision of 2026-09-22 stands — ONE
# portable suite, never a forked second copy — and the measurements above
# strengthen it: a fork would not help, because the binaries disagree on what
# an address IS.
#
# EVERY VERDICT HERE IS BOUND TO OpenTofu v1.12.x (CASE 1 enforces it).
# Everything runs in throwaway copies; CASE 8 checksums the .tf/.tftest.hcl it
# can affect.
#
# CASES: 1-8 — plus 3b and 7b, each with its own banner below.
# CASES 4, 7 and 7b are SELF-PROOFS: each plants a defect and requires the
# check above it to report.
# =============================================================================
set -uo pipefail

# BOUND ONCE AT FILE SCOPE so the CASE 7b assertion and its pattern witness
# cannot drift apart. Terraform owns this wording; this repo cannot make it
# print, so the witness is all the cover there is -- see the witness itself.
P_ADDR_COMPLAINT='Resource instance address|Module instance address'

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$SELF_DIR" || exit 99
pass=0; fail=0
ok()    { pass=$((pass+1)); printf '  PASS  %s\n' "$1"; }
bad()   { fail=$((fail+1)); printf '  FAIL  %s -- %s\n' "$1" "${2:-}"; }
die()   { echo "FATAL: $*" >&2; exit 99; }
case_() { printf '\nCASE %s: %s\n' "$1" "$2"; }
has()   { case "$2" in *"$1"*) return 0 ;; *) return 1 ;; esac; }

command -v terraform >/dev/null 2>&1 || die "terraform is not on PATH."
MIRROR="$SELF_DIR/.terraform/providers"
[ -d "$MIRROR" ] || die "$MIRROR missing — run 'task install' first."

WORK="$(mktemp -d)"
# `set -uo pipefail` has no -e, so a failed mktemp would leave WORK empty and
# make `mkcfg "$WORK/cfg"` run `rm -rf "/cfg"`. Guard before anything uses it.
[ -n "${WORK:-}" ] && [ -d "$WORK" ] || die "mktemp -d failed; refusing to continue"
trap 'rm -rf "$WORK"' EXIT INT TERM HUP
TREE_BEFORE="$(find . \( -name '*.tf' -o -name '*.tftest.hcl' \) -not -path './.terraform/*' -print0 2>/dev/null | sort -z | xargs -0 md5sum 2>/dev/null | md5sum)"

cli_config() {
  cat > "$1/cli.hcl" <<EOF
provider_installation {
  filesystem_mirror {
    path    = "$MIRROR"
    include = ["registry.terraform.io/*/*"]
  }
  direct { exclude = ["registry.terraform.io/*/*"] }
}
EOF
}
# a copy carrying ONLY the configuration — no tests/
mkcfg() {
  local d="$1"; rm -rf "$d"; mkdir -p "$d"
  cp ./*.tf "$d"/ 2>/dev/null
  cp -r modules inputs "$d"/ 2>/dev/null
  cp .terraform.lock.hcl "$d"/ 2>/dev/null
  # backend.tf is removed because `tofu validate` on an azurerm backend wants
  # initialisation we deliberately skip. CASE 3 therefore does NOT cover the
  # backend block; CASE 3b covers it separately by PARSING it.
  rm -f "$d/backend.tf"
  cli_config "$d"
  for f in main.tf modules/network/main.tf inputs/input.example.yaml; do
    [ -e "$d/$f" ] || die "config copy missing $f"
  done
}
# a copy carrying the configuration AND tests/
mkfull() {
  local d="$1"; rm -rf "$d"; mkdir -p "$d"
  tar -cf - --exclude='.terraform' --exclude='.terraform.tfstate*' --warning=no-timestamp \
      ./*.tf modules inputs tests .terraform.lock.hcl 2>/dev/null \
    | tar -xf - --warning=no-timestamp -C "$d" 2>/dev/null || true
  rm -f "$d/backend.tf"
  cli_config "$d"
  [ -e "$d/tests/root_dispatch.tftest.hcl" ] || die "full copy missing tests/"
}

printf 'tests/test_n06_opentofu.sh — N-06 (DL-T6) OpenTofu compatibility\n'

# ---------------------------------------------------------------------------
# CASE 1 — OpenTofu is present, and its absence is a LOUD skip, never a silent pass
case_ 1 "OpenTofu is installed (absence must not read as compatibility)"
if command -v tofu >/dev/null 2>&1; then
  tofu_ver="$(tofu version 2>/dev/null | sed -n '1p')"
  ok "tofu on PATH: $tofu_ver"
  # EVERY verdict below is bound to this major/minor. A future OpenTofu that
  # grows instance-address targets or `override_during` inverts CASES 5-7, and
  # this row must then be re-derived rather than trusted.
  case "$tofu_ver" in
    *"v1.12."*) ok 'version is the v1.12.x these conclusions were measured against' ;;
    *) bad 'version is v1.12.x' "measured against v1.12.5, running $tofu_ver — RE-DERIVE N-06 before trusting it" ;;
  esac
else
  bad 'tofu on PATH' 'OpenTofu is NOT installed — every verdict below would be vacuous, so this is a FAILURE, not a skip'
  printf '\ntest_n06_opentofu: %d passed, %d failed\n' "$pass" "$fail"; exit 1
fi
export TF_IN_AUTOMATION=1

CFG="$WORK/cfg"; mkcfg "$CFG"
export TF_CLI_CONFIG_FILE="$CFG/cli.hcl"

# ---------------------------------------------------------------------------
# CASE 2 — the configuration initialises under OpenTofu
case_ 2 "tofu init -backend=false succeeds on the configuration"
if ( cd "$CFG" && tofu init -backend=false -input=false ) >"$WORK/init.log" 2>&1; then
  ok 'tofu init -backend=false OK on the config'
else
  bad 'tofu init -backend=false OK on the config' "$(tail -4 "$WORK/init.log")"
fi

# ---------------------------------------------------------------------------
# CASE 3 — THE ACCEPTANCE HALF THAT WORKS
case_ 3 "tofu validate succeeds on the configuration (AC: '\`tofu validate\` works')"
if ( cd "$CFG" && tofu validate ) >"$WORK/val.log" 2>&1; then
  ok 'tofu validate: the configuration is valid'
else
  bad 'tofu validate: the configuration is valid' "$(tail -6 "$WORK/val.log")"
fi

# ---------------------------------------------------------------------------
# CASE 3b — the BACKEND BLOCK, which CASE 3 cannot see. mkcfg deletes
#           backend.tf (validating an azurerm backend wants an init we skip), so
#           without this the row's "the CONFIGURATION is OpenTofu-clean" would
#           exclude the one file most likely to diverge between the binaries.
#           Parsed, not validated: `tofu validate` on it needs a backend.
# ---------------------------------------------------------------------------
# R-67 PATTERN WITNESS for the fmt-log classifier in case 3b below. That `if`
# reads a FAILED `tofu fmt -check` log and decides whether the failure was a
# parse error or mere formatting drift; nothing can require OpenTofu to emit
# either word, so a typo in the pattern would silently route every real parse
# error into the "formatting drift" arm and report `ok`.
#
# ONE SAMPLE PER BRANCH, with an ABLATION CONTROL DERIVED FROM THE BOUND
# PATTERN AT RUN TIME. A single sample witnesses whichever branch it happens to
# match and leaves the other free to rot; a control copied by hand drifts from
# its parent, which is how an earlier witness elsewhere in this tree came to
# match two branches at once and disarm itself.
# ---------------------------------------------------------------------------
P_N06_FMT_BAD='error|invalid'
SAMPLE_N06_FMT_ERR='Error: unexpected token after argument'
SAMPLE_N06_FMT_INV='The argument here is invalid for this block'
n06_drop_alt() { # <pattern> <1-based branch to drop> -> the pattern without it
  local pat="$1" n="$2" i out=""
  local -a parts
  IFS='|' read -r -a parts <<< "$pat"
  for ((i = 0; i < ${#parts[@]}; i++)); do
    [ "$((i + 1))" -eq "$n" ] && continue
    [ -n "$out" ] && out="$out|"
    out="$out${parts[i]}"
  done
  printf '%s' "$out"
}
# SELF-PROOF of the helper, by EQUALITY, which cannot pass against a run that
# derived nothing. A broken n06_drop_alt would make both controls vacuous.
[ "$(n06_drop_alt 'a|b' 1)" = "b" ] \
  && ok 'SELF-PROOF: n06_drop_alt removes the first alternative' \
  || bad 'SELF-PROOF: n06_drop_alt removes the first alternative' "got [$(n06_drop_alt 'a|b' 1)]"
[ "$(n06_drop_alt 'a|b' 2)" = "a" ] \
  && ok 'SELF-PROOF: ...and the second' \
  || bad 'SELF-PROOF: ...and the second' "got [$(n06_drop_alt 'a|b' 2)]"

grep -qiE "$P_N06_FMT_BAD" <<< "$SAMPLE_N06_FMT_ERR" \
  && ok 'WITNESS: P_N06_FMT_BAD still matches an error line (SAMPLE_N06_FMT_ERR)' \
  || bad 'WITNESS: P_N06_FMT_BAD still matches an error line (SAMPLE_N06_FMT_ERR)'
grep -qiE "$P_N06_FMT_BAD" <<< "$SAMPLE_N06_FMT_INV" \
  && ok 'WITNESS: ...and an invalid line (SAMPLE_N06_FMT_INV)' \
  || bad 'WITNESS: ...and an invalid line (SAMPLE_N06_FMT_INV)'
_n06_ctl1="$(n06_drop_alt "$P_N06_FMT_BAD" 1)"
_n06_ctl2="$(n06_drop_alt "$P_N06_FMT_BAD" 2)"
grep -qiE "$_n06_ctl1" <<< "$SAMPLE_N06_FMT_ERR" \
  && bad 'CONTROL: the error sample must match ONLY the first alternative' \
  || ok 'CONTROL: the error sample matches ONLY the first alternative'
grep -qiE "$_n06_ctl2" <<< "$SAMPLE_N06_FMT_INV" \
  && bad 'CONTROL: the invalid sample must match ONLY the second alternative' \
  || ok 'CONTROL: the invalid sample matches ONLY the second alternative'

case_ "3b" "the backend block itself parses under OpenTofu"
BK="$WORK/backend"; rm -rf "$BK"; mkdir -p "$BK"
cp backend.tf "$BK"/ 2>/dev/null || die "backend.tf not found at the project root"
printf 'terraform {\n  required_version = ">= 1.5.0"\n}\n' > "$BK/zz_stub.tf"
cli_config "$BK"
if ( cd "$BK" && TF_CLI_CONFIG_FILE="$BK/cli.hcl" tofu fmt -check ) >"$WORK/bk.log" 2>&1; then
  ok 'backend.tf parses and is canonically formatted under tofu fmt'
else
  if grep -qiE "$P_N06_FMT_BAD" "$WORK/bk.log"; then
    bad 'backend.tf parses under OpenTofu' "$(tail -3 "$WORK/bk.log")"
  else
    ok 'backend.tf parses under OpenTofu (fmt reported only formatting drift)'
  fi
fi
grep -q 'backend "azurerm"' backend.tf && ok 'and it is the azurerm backend this track pins (not pg)' \
  || bad 'backend.tf declares the azurerm backend' "$(head -5 backend.tf)"

# CASE 4 — SELF-PROOF: CASE 3 can fail. A green that cannot go red proves nothing
case_ 4 "SELF-PROOF: an OpenTofu-invalid construct makes CASE 3 fail"
printf 'resource "azurerm_resource_group" "n06_probe" {\n  name     = var.does_not_exist_anywhere\n  location = "westus2"\n}\n' \
  > "$CFG/zz_n06_probe.tf"
if ( cd "$CFG" && tofu validate ) >"$WORK/val2.log" 2>&1; then
  bad 'planted invalid config makes tofu validate fail' 'it stayed valid — CASE 3 proves nothing'
else
  if grep -qiE 'does_not_exist_anywhere|Reference to undeclared' "$WORK/val2.log"; then
    ok 'planted invalid config fails tofu validate, naming the planted symbol'
  else
    bad 'planted invalid config fails for the PLANTED reason' "$(tail -4 "$WORK/val2.log")"
  fi
fi
rm -f "$CFG/zz_n06_probe.tf"
if ( cd "$CFG" && tofu validate ) >"$WORK/val3.log" 2>&1; then
  ok 'and the config is valid again once the plant is removed'
else
  bad 'config valid again after removing the plant' "$(tail -4 "$WORK/val3.log")"
fi

# ---------------------------------------------------------------------------
# CASE 5 — THE MEASURED GAP, and its FIRST diagnostic named correctly
case_ 5 "GAP: tofu init fails with tests/ present, first on a RESOURCE key in access.tftest.hcl"
FULL="$WORK/full"; mkfull "$FULL"
export TF_CLI_CONFIG_FILE="$FULL/cli.hcl"
if ( cd "$FULL" && tofu init -backend=false -input=false ) >"$WORK/finit.log" 2>&1; then
  bad 'tofu init fails with tests/ present' 'it SUCCEEDED — the gap may be closed; re-derive this row'
else
  ok 'tofu init fails with tests/ present (the gap is real)'
  # THE FIRST DIAGNOSTIC, read with head. An earlier version of this row claimed
  # the standing note was wrong about which file fails first; that claim came
  # from reading `tail`, i.e. the LAST diagnostics, and the note was right.
  first_err="$(grep -A3 'Error:' "$WORK/finit.log" | grep -oE 'on tests/[a-z_]+\.tftest\.hcl line [0-9]+' | sed -n '1p')"
  first_msg="$(grep -oE '(Resource|Module) instance address with keys' "$WORK/finit.log" | sed -n '1p')"
  has 'tests/access.tftest.hcl' "$first_err" && ok "first diagnostic is in access.tftest.hcl ($first_err)" \
    || bad 'first diagnostic is in access.tftest.hcl' "got: $first_err"
  [ "$first_msg" = "Resource instance address with keys" ] \
    && ok 'and it is a RESOURCE instance address, as the original note recorded' \
    || bad 'first message is a Resource instance address' "got: $first_msg"
fi

# helper: the error inventory of a tofu init log, as four counts
inv_mod() { grep -c 'Module instance address with keys' "$1"; }
inv_res() { grep -c 'Resource instance address with keys' "$1"; }
inv_ovr() { grep -c 'Unsupported argument' "$1"; }
inv_tot() { grep -c 'Error:' "$1"; }
inv_fil() { grep -oE 'on tests/[a-z_]+\.tftest\.hcl' "$1" | sort -u | grep -c .; }

# ---------------------------------------------------------------------------
# CASE 6 — THREE distinct gaps, counted. `override_during` is its own blocker
#          and would survive OpenTofu gaining instance addresses.
case_ 6 "the gap is THREE independent capability differences, not one"
m=$(inv_mod "$WORK/finit.log"); r=$(inv_res "$WORK/finit.log")
o=$(inv_ovr "$WORK/finit.log"); t=$(inv_tot "$WORK/finit.log"); fl=$(inv_fil "$WORK/finit.log")
REDERIVE='if this changed on purpose, RE-DERIVE N-06 before trusting its row'
# 53 is CROSS-CHECKED against the source rather than frozen: the log count must
# equal the number of `target = module.X[0]` sites in tests/.
# WHAT THIS ACTUALLY BUYS, stated correctly after review caught the first
# version overstating it: a routine edit moves BOTH sides equally and this stays
# GREEN -- that is the point of a consistency check, not a defect, and the
# RE-DERIVE hint on this branch will therefore almost never fire for the reason
# the earlier comment gave. What it catches is DISAGREEMENT: OpenTofu starting
# to accept some module-instance addresses (log < source), or a site spelled so
# the grep misses it (log > source).
# THE TRADE-OFF, named rather than hidden: the literal 53 is now asserted
# NOWHERE. Only the log<->source consistency and the literals 3/3/6 remain. That
# is deliberate -- consistency is the more durable property. This paragraph used
# to end "but it does mean this suite would not notice all 53 sites disappearing
# together", which the non-vacuity guard added below at R-69 made false in the
# same turn it was written: both counts reaching zero now FAILS rather than
# comparing equal.
src_mod="$(grep -rh 'target *= *module\.[a-z_]*\[0\]' tests/*.tftest.hcl 2>/dev/null | grep -c .)"
# NON-VACUITY, ADDED AT R-69. The comment above already names the hole -- "this
# suite would not notice all 53 sites disappearing together" -- and an equality
# between two zeroes passes while asserting nothing. Asserting the source sweep
# derived SOMETHING closes it, and is also what makes the grep above readable:
# until this line the only thing testing `$src_mod` compared it to another
# variable, which says nothing about whether the pattern matched.
[ "$src_mod" -ge 1 ] \
  && ok "the source sweep found module-instance targets ($src_mod), so the equality below is not vacuous" \
  || bad 'the source sweep found module-instance targets' "got $src_mod -- two zeroes would compare equal while proving nothing"
[ "$m" = "$src_mod" ] && ok "module-instance errors ($m) equal the source sites ($src_mod)" \
  || bad 'module-instance errors equal the source sites' "log=$m source=$src_mod -- $REDERIVE"
[ "$r" = "3"  ] && ok "resource-key targets rejected: 3" || bad 'resource-key targets rejected: 3' "got $r -- $REDERIVE"
[ "$o" = "3"  ] && ok "override_during unsupported: 3"   || bad 'override_during unsupported: 3'   "got $o -- $REDERIVE"
# DERIVED, not a third literal to keep in step: this also asserts there is no
# FOURTH error class, which a hardcoded 59 could not.
[ "$t" -eq $((m + r + o)) ] && ok "total errors ($t) = 53+3+3 with no fourth class" \
  || bad 'total errors are exactly the three known classes' "total=$t but m+r+o=$((m+r+o)) -- a NEW error class appeared"
[ "$fl" = "6" ] && ok "spread across 6 test files" || bad 'spread across 6 test files' "got $fl -- $REDERIVE"
# override_during is a SEPARATE blocker: OpenTofu v1.12.5 has no such argument,
# so it survives any fix to addressing. Named here because a row closed on
# "gaps documented" is defeated by an undocumented gap.
n_ovr_src="$(grep -c 'override_during' tests/remote_dns.tftest.hcl 2>/dev/null)"
[ "$n_ovr_src" = "3" ] && ok 'the 3 override_during sites are all in tests/remote_dns.tftest.hcl' \
  || bad 'override_during sites located' "got $n_ovr_src in remote_dns.tftest.hcl"

# ---------------------------------------------------------------------------
# CASE 7 — SELF-PROOF, and the correction of a claim this row used to make.
#   The row once said "there is nothing to rename". FALSE: de-indexing clears
#   the module-instance class ENTIRELY (53 -> 0). What it cannot do is make the
#   suite work, because the residue rises (3 -> 24 resource keys, as the
#   de-indexed module targets keep their ["key"]) and override_during survives.
#   The real blocker is on the TERRAFORM side and is measured in CASE 7b.
#   Asserting the TRANSITION is what makes this falsifiable; the previous
#   version matched a regex that also matched the un-mutated log 59 times.
case_ 7 "SELF-PROOF: de-indexing clears one class (53->0) and cannot clear the rest"
UNIDX="$WORK/unidx"; mkfull "$UNIDX"
export TF_CLI_CONFIG_FILE="$UNIDX/cli.hcl"
for f in "$UNIDX"/tests/*.tftest.hcl; do
  sed -i 's/^\( *target *= *module\.[a-z_]*\)\[0\]\./\1./' "$f"
done
if grep -rq 'target *= *module\.[a-z_]*\[0\]' "$UNIDX"/tests/*.tftest.hcl; then
  bad 'the de-indexing rewrite applied' 'sed matched nothing — the rest of this case proves nothing'
else
  ok 'de-indexing rewrite applied to every module target'
  ( cd "$UNIDX" && tofu init -backend=false -input=false ) >"$WORK/uinit.log" 2>&1
  # ANTI-VACUITY: a crashed tofu writes an empty log, which satisfies `um = 0`
  # for the wrong reason. Require the log to carry errors at all first.
  if [ "$(inv_tot "$WORK/uinit.log")" -gt 0 ]; then
    ok 'the de-indexed init produced diagnostics (so um=0 below is not an empty log)'
  else
    bad 'the de-indexed init produced diagnostics' 'log is empty -- every count below is vacuous'
  fi
  um=$(inv_mod "$WORK/uinit.log"); ur=$(inv_res "$WORK/uinit.log"); uo=$(inv_ovr "$WORK/uinit.log")
  [ "$um" = "0" ]  && ok "de-indexing takes module-instance errors 53 -> 0 (so they ARE renameable)" \
    || bad 'de-indexing clears the module-instance class' "still $um"
  [ "$ur" = "24" ] && ok "but resource-key errors rise 3 -> 24, so the suite still cannot init" \
    || bad 'resource-key errors rise to 24' "got $ur"
  [ "$uo" = "3" ]  && ok "and override_during survives the rewrite untouched (3)" \
    || bad 'override_during survives at 3' "got $uo"
fi

# CASE 7b — THE LOAD-BEARING MEASUREMENT FOR THIS ROW, now asserted rather than
#           only written down. Terraform ACCEPTS the de-indexed address and then
#           SILENTLY IGNORES the override. That, not OpenTofu, is why the rewrite
#           cannot ship — and a claim that can never go red is not evidence.
#           The exact tallies (132/0/0 baseline vs 113/4/15) are recorded in the
#           tracker row; asserted here is the DURABLE fact: the de-indexed suite
#           fails on a WRONG VALUE, not on a syntax error.
case_ "7b" "Terraform silently ignores the de-indexed override (a wrong VALUE, not a parse error)"
if [ "${N06_SKIP_TERRAFORM:-0}" = "1" ]; then
  bad 'terraform-side proof ran' 'N06_SKIP_TERRAFORM=1 — the load-bearing half was skipped, so this run proves less'
else
  ( cd "$UNIDX" && rm -rf .terraform && terraform init -backend=false -input=false ) >"$WORK/tinit.log" 2>&1
  if ( cd "$UNIDX" && terraform test ) >"$WORK/ttest.log" 2>&1; then
    bad 'terraform REJECTS the de-indexed suite' 'it PASSED — Terraform may now honour un-indexed overrides; re-derive this row'
  else
    ok 'terraform fails on the de-indexed suite'
    if grep -q 'must be exactly .AzureBastionSubnet.' "$WORK/ttest.log"; then
      ok 'and it fails on a WRONG VALUE (bastion got the generic mock subnet), proving the override was ignored'
    else
      bad 'it fails on a wrong VALUE, not a parse error' "$(grep -E 'Error:' "$WORK/ttest.log" | sed -n '1,2p')"
    fi
    # NARROWED: this assertion only claims Terraform raised no ADDRESS complaint.
    # The earlier `Invalid|Unsupported` alternation also matched the 16 lowercase
    # `invalid value for scope` lines the de-indexed log already carries, so one
    # capitalisation change in a provider would have flipped it to a false red.
    if grep -qE "$P_ADDR_COMPLAINT" "$WORK/ttest.log"; then
      bad 'terraform did NOT reject the address itself' 'a syntax complaint appeared — the silent-ignore claim is wrong'
    else
      ok 'terraform raised no address complaint at all — it accepted and ignored it'
    fi
    # PATTERN WITNESS, ONE SAMPLE PER ALTERNATIVE. The assertion above is
    # satisfied by ANY log that lacks the wording, an empty one included, and
    # no run can be made to emit it on purpose: the spelling belongs to
    # Terraform, not to this repo, so there is nothing here to make it print.
    # What CAN be closed is a typo in the pattern -- and only per-alternative,
    # since one sample witnesses the branch it matched and leaves the other
    # free to rot.
    for _alt in 'Resource instance address' 'Module instance address'; do
      grep -qE "$P_ADDR_COMPLAINT" <<<"  Error: $_alt \"x\" is invalid" \
        && ok "and the address-complaint pattern still matches \`$_alt\`" \
        || bad "and the address-complaint pattern still matches \`$_alt\`" 'that alternative is misspelt, so the check above is blind to it'
    done
  fi
fi

# CASE 8 — no .tf/.tftest.hcl in the real tree was written to. SCOPED DELIBERATELY:
#          the checksum covers exactly the kinds the plants touch, not inputs/,
#          policy/ or scripts/. The banner used to say "the real working tree",
#          which was broader than the check.
case_ 8 "no .tf or .tftest.hcl in the real tree was written to (the files the plants touch)"
TREE_AFTER="$(find . \( -name '*.tf' -o -name '*.tftest.hcl' \) -not -path './.terraform/*' -print0 2>/dev/null | sort -z | xargs -0 md5sum 2>/dev/null | md5sum)"
[ "$TREE_BEFORE" = "$TREE_AFTER" ] && ok 'every .tf/.tftest.hcl in the real tree is byte-identical to before' \
  || bad 'real tree unchanged' 'checksum moved — INSPECT git diff NOW'

printf '\ntest_n06_opentofu: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
