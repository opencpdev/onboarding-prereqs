#!/usr/bin/env bash
# =============================================================================
# tests/test_n02_secrets.sh — secrets handling + state hygiene (N-02, O-1).
#
# N-02's acceptance has three clauses — "documented; no plaintext secrets;
# state not committed" — and two of them are the kind of claim that is only
# ever true until the day it isn't. A decision recorded in prose decays; a
# decision with a guard does not. So each clause gets a test:
#   * "state not committed" -> CASE 1, which checks the tracked-file list AND
#     proves the .gitignore rules still WORK, rather than merely still exist.
#   * "no plaintext secrets" -> CASE 2, a VALUE-SHAPED scan of tracked files.
#   * "documented"           -> CASE 3, and CASE 4 makes the decision
#     executable rather than advisory.
#   * CASE 5 covers the one leak path M-08 explicitly deferred to this row.
#
# WHY THE SCAN MOSTLY MATCHES VALUES, NOT NAMES. The obvious spelling of
# CASE 2 is to grep for words like `client_secret` and then allowlist every
# file that legitimately discusses them — this suite, the README's own
# decision section, `.pre-commit-config.yaml`. That allowlist is the defect:
# it makes the files most likely to be edited by hand the files the scan
# cannot see, so a real secret pasted into the README would pass. Matching a
# VALUE SHAPE instead (a base64 account key, a PEM block, a signature
# parameter) needs no allowlist at all.
#
# THREE OF THE FOUR PATTERNS ARE VALUE SHAPES. The fourth, the client-secret
# one, is KEY-NAME anchored and therefore needs a reference-exclusion pass,
# which lives with it below. The blanket claim "value shapes, not key names"
# was written here and again in that pattern's own preamble, and review was
# right that it was false of one of the four. Corrected in every place it
# appeared rather than only the one review quoted (R-30: grep for the
# sentence). Written without a bare case-number token on purpose: check_refs
# reads "CASE <n> —" at the start of a comment line as a BANNER, and the first
# draft of this paragraph declared a phantom duplicate banner, which is how
# `task lint` caught it.
#
# AND THIS FILE STILL HAS TO WATCH ITSELF. A pattern DESCRIPTION is safe to
# write here; an INSTANTIATED match is not, and once this file is tracked it
# is scanned like any other. The planted positives below are therefore
# assembled at runtime and the prose paraphrases rather than quotes them —
# learned the hard way, see the note above the private-key probe.
#
# TRACKED FILES ONLY, on purpose and for the same reason `tests/check_refs.py`
# reads only tracked markdown: an operator's real `inputs/input.yaml` is
# gitignored (N-01 added the rule) and WILL contain their subscription id. A
# scan that read the working tree would fail on a correct machine, which is
# the fastest way to get a security gate switched off.
#
# CASES: 1-5 — see the banners below.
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

command -v git >/dev/null 2>&1 || die "git is not on PATH; this suite reads the tracked-file list"
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "not inside a git work tree"

# The tracked files under THIS project, paths relative to the project root.
# GIT'S OWN STATUS IS CHECKED SEPARATELY from the list's contents, so the two
# failures cannot be confused. Seen once under `task test` and not reproduced
# (3/3 standalone runs and a later `task test` were clean): this suite aborted
# with "the tracked list is missing README.md", which blamed the file list for
# what was far more likely a transient `git ls-files` failure — the same
# misattribution N-02's scanner had when grep's rc 2 was reported as a broken
# scanner. If it recurs, the message now says which of the two it was.
TRACKED="$(git ls-files)"
_gls_rc=$?
[ "$_gls_rc" -eq 0 ] || die "git ls-files exited $_gls_rc — git failed, not the tree (transient? re-run)"
[ -n "$TRACKED" ] || die "git ls-files returned nothing — a vacuous scan would pass everything"
# THE LIST ITSELF IS CHECKED, not just its non-emptiness. The planted-positive
# probe below proves no PATTERN is dead, but it substitutes its own file list,
# so it cannot detect a list that was truncated or repointed — review made
# exactly that point by repointing the scan at a single file and planting a
# key elsewhere. These are files that must be in any correct tracked set.
grep -qx "README.md" <<< "$TRACKED" \
  || die "the tracked list is missing README.md — either the list is wrong or git\
 returned a partial answer; re-run, and if it persists the scan scope is broken"
grep -qx "versions.tf" <<< "$TRACKED" \
  || die "the tracked list is missing versions.tf — the file list is wrong, not the tree"
grep -qE '^modules/.*\.tf$' <<< "$TRACKED" \
  || die "the tracked list contains no module .tf files — the scan would miss most of the code"

README="$(cat README.md 2>/dev/null)"
[ -n "$README" ] || die "README.md is missing or empty"
has() { [[ $1 == *"$2"* ]]; }

# =============================================================================
# CASE 1 — STATE IS NEVER COMMITTED (NFR-5, PRD §11).
# =============================================================================
# State carries every attribute of every resource in plaintext, including
# anything a provider marked sensitive. PRD §11 puts it in the Blob backend;
# this asserts it never lands in git instead.
_state_tracked="$(printf '%s\n' "$TRACKED" \
                  | grep -E '(^|/)[^/]*\.tfstate(\.|$)|(^|/)\.terraform/' || true)"
[ -z "$_state_tracked" ] \
  && check "no state file is tracked by git" 0 \
  || { echo "   tracked state files:"; printf '     %s\n' $_state_tracked; \
       check "no state file is tracked by git" 1; }

# THE RULES ARE PROVEN TO WORK, NOT MERELY TO EXIST. A `.gitignore` text match
# would still pass if a later rule un-ignored the path, or if the pattern were
# subtly wrong (`*.tfstate` does not cover `terraform.tfstate.backup` without
# the second rule). `git check-ignore` answers the question git itself will
# answer at commit time, which is the only answer that matters.
_unignored=""
# `tfplan` is in this list because `.gitignore`'s own comment says saved plans
# "may contain sensitive values" and `task plan` writes one at the project
# root — yet the first version of this list omitted it, and review showed the
# two tfplan rules could be deleted and the plan force-added with the suite
# still green.
for _p in terraform.tfstate terraform.tfstate.backup \
          .terraform/terraform.tfstate secrets.auto.tfvars inputs/input.yaml \
          inputs/backend.hcl tfplan saved.tfplan; do
  # --no-index, because `git check-ignore` CONSULTS THE INDEX by default and
  # never reports a TRACKED path as ignored. That made the mirror assertion
  # below unfalsifiable in the real repo, and — worse — made my own mutation
  # battery report it CAUGHT: in a fresh `git init` fixture the lock file is
  # not in the index, so the fixture caught what the real tree cannot.
  # Textbook harness masking (R-30's third answer). Measured: appending
  # `*.hcl` to the real .gitignore gives rc=1 without the flag and rc=0 with.
  git check-ignore --no-index -q "$_p" 2>/dev/null || _unignored="$_unignored $_p"
done
[ -z "$_unignored" ] \
  && check "and git actually ignores state, tfvars and operator-config paths" 0 \
  || { echo "   NOT ignored:$_unignored"; \
       check "and git actually ignores state, tfvars and operator-config paths" 1; }

# The mirror direction: the rules must NOT swallow the things that have to stay
# committed. An over-broad ignore is how a lock file or an example silently
# stops being tracked — and `.terraform.lock.hcl` is a hard rule in CLAUDE.md.
_wrongly_ignored=""
for _p in .terraform.lock.hcl inputs/input.example.yaml inputs/input.minimal.yaml \
          inputs/backend.hcl.example; do
  git check-ignore --no-index -q "$_p" 2>/dev/null && _wrongly_ignored="$_wrongly_ignored $_p"
done
[ -z "$_wrongly_ignored" ] \
  && check "and does NOT ignore the lock file or the committed examples" 0 \
  || { echo "   wrongly ignored:$_wrongly_ignored"; \
       check "and does NOT ignore the lock file or the committed examples" 1; }

# =============================================================================
# CASE 2 — NO PLAINTEXT SECRETS IN TRACKED FILES (NFR-5).
# =============================================================================
# Three value shapes plus one key-name-anchored pattern — see the header, and
# the note on the client-secret pattern below for why the fourth differs. The
# three value shapes each match a credential that cannot plausibly be anything
# else; the fourth needs an exclusion pass to stay off correct code.
#
# `detect-private-key` in .pre-commit-config.yaml already covers PEM blocks at
# COMMIT time; this repeats it because `task test` runs where pre-commit may
# not be installed (it is absent on the machine this row was built on), and a
# control that exists only in an uninstalled hook is not a control.
_scan_hits=""
_scan() {   # _scan <label> <ERE>
  local label="$1" re="$2" hit rc
  # `-e` IS LOAD-BEARING, not style. Without it grep parses a pattern starting
  # with `-` as an OPTION: the PEM pattern produced
  #   grep: unrecognized option '-----BEGIN [A-Z ]*PRIVATE KEY-----'
  # with rc 2, which the old `|| true` turned into "no hits" — so the private
  # key guard was DEAD CODE that reported PASS. Measured: a real PEM
  # private-key header appended to a tracked file left this suite fully green.
  # Found by review, not by the probe below, because the probe used to call
  # grep directly instead of going through _scan.
  #
  # NOTE THE PHRASING: that header is DESCRIBED, never quoted. A literal one
  # in this file would make the suite flag ITSELF once this file is tracked —
  # which is not hypothetical, it is what the first draft of the comment did,
  # and the mutation battery's baseline assert caught it in a fixture where
  # this file IS tracked.
  #
  # AND EVERY GREP FAILURE IS NOW FATAL. rc 0 = found, rc 1 = not found; any
  # rc above that is the scanner being broken (bad pattern, unreadable file,
  # a mangled file list) and is indistinguishable from a clean tree unless it
  # is treated as an error. Swallowing it is the exact masking shape this
  # file's header warns about, which it was itself committing.
  # GREP IS CALLED DIRECTLY, NOT THROUGH xargs. xargs collapses the statuses
  # that matter: it returns 123 if ANY invocation exits 1-125, so grep's
  # "no match" (1) and grep's "error" (2) become the same number and the
  # fatal check below could not tell them apart — measured, it fired on a
  # clean tree. A bash array preserves grep's own exit status, and also
  # handles paths with spaces, which the `tr`/`xargs` pipeline did only by
  # accident of there being none.
  local -a files=()
  mapfile -t files <<< "$TRACKED"
  [ "${#files[@]}" -gt 0 ] || die "scanner has no files to scan"
  # MISSING PATHS ARE DIAGNOSED SEPARATELY. GNU grep returns 2 for a missing
  # operand EVEN WHEN it found matches elsewhere, so a tracked file absent
  # from the working tree — mid-rebase, or an unstaged `rm` — used to abort
  # with "scanner broken", blaming the scanner for an ordinary local state.
  # Worse, a genuine hit co-occurring with a missing path was reported as
  # broken rather than as a hit. Checked first, so "scanner broken" is
  # reserved for real faults.
  local _absent="" _f
  for _f in "${files[@]}"; do
    [ -e "$_f" ] || _absent="$_absent $_f"
  done
  [ -z "$_absent" ] || die "tracked but absent from the working tree (not a scanner fault):$_absent"
  hit="$(grep -lIE -e "$re" -- "${files[@]}" 2>&1)"
  rc=$?
  if [ "$rc" -gt 1 ]; then
    die "scanner broken for '$label' (grep rc=$rc): $hit"
  fi
  [ "$rc" -eq 0 ] && [ -n "$hit" ] && _scan_hits="$_scan_hits
$label: $(printf '%s' "$hit" | tr '\n' ' ')"
  return 0
}
# ONE DEFINITION PER PATTERN, shared by the real scan and by its probe.
#
# THE CORRECTION THAT WAS APPLIED TO TWO OF FOUR. When the key-vault and
# client-secret patterns were hoisted, these three were left written twice —
# once at the `_scan` call and once at the `_probe_one` call — which is the
# one-copy-of-N residue R-30 warns about, and it was exploitable in the
# dangerous direction. Measured, one pattern at a time, narrowing ONLY the
# scan's copy while a genuine positive sat in a tracked file: each of the
# three stayed 27/27 GREEN with the secret present, and
# "every pattern detects a planted positive (none is dead code)" PASSED each
# time — on the probe's own intact second copy. Exactly the failure the
# key-vault note describes. Controls: all three plants are caught by the
# unmutated suite, so the survival was the narrowed pattern and nothing else.
#
# The FIXTURES need no such treatment and deliberately do not get it: they are
# CONSTRUCTED values (a `printf` run of 'A', `$_pem_dashes`, a run of 'Z'),
# not copies of the pattern, so they are already the independent specification
# the key-vault fix arrived at.
_AK_RE='AccountKey=[A-Za-z0-9+/]{60,}'          # a storage-account key in a connection string
_PEM_RE='-----BEGIN [A-Z ]*PRIVATE KEY-----'    # a PEM private key block, any flavour
_SAS_RE='sig=[A-Za-z0-9%+/]{40,}'               # a SAS token's signature parameter
_scan "storage account key" "$_AK_RE"
_scan "private key block"   "$_PEM_RE"
_scan "SAS signature"       "$_SAS_RE"
# A service-principal secret assigned a real-looking value.
#
# FACTORED INTO A FUNCTION so the probe can call the WHOLE pipeline. The
# pattern and its reference-exclusion pass used to sit inline, with the
# exclusion OUTSIDE `_scan` — so `_probe_one`, which calls `_scan`, proved the
# pattern and never the exclusion. Review measured the consequence: flipping
# one character (`grep -qvE` to `grep -qE`) left the suite 23/23 green AND let
# a real planted client secret through, while the unmutated suite caught the
# same plant. That is the SAME blind spot as the earlier dead-pattern defect,
# one layer out: the probe was moved inside `_scan` and the logic that stayed
# outside inherited the gap. Anything a probe cannot call is unproven.
#
# THIS PATTERN IS KEY-NAME ANCHORED, unlike the other three. Being
# name-anchored it has to exclude HCL REFERENCES or it fires on correct code:
# this repo's naming style routinely produces 20+ character references, and a
# gate that fails on a correct tree is a gate that gets switched off — the
# failure mode this file's header argues against. Measured: before the
# exclusion existed, an ordinary `var.`-prefixed reference tripped it. (Examples
# are paraphrased rather than written out, for the self-flagging reason the
# PEM note above gives.)
_CS_RE='(client_secret|clientSecret|ARM_CLIENT_SECRET)[[:space:]]*[:=][[:space:]]*["'"'"']?(\$\{)?[A-Za-z0-9~._-]{20,}'
_CS_REF_RE='[:=][[:space:]]*["'"'"']?(var|local|data|module|each|self)\.|\$\{'
_scan_client_secret() {
  # Two passes, deliberately: the raw pattern finds candidate FILES, then each
  # candidate is re-read line by line and kept only if it holds at least one
  # match whose value is NOT a var/local/data/module reference or an
  # interpolation. Separate rather than one clever regex, so the exclusion is
  # visible — and now callable.
  local saved="$_scan_hits" cand line f
  _scan_hits=""
  _scan "client secret value" "$_CS_RE"
  cand="$_scan_hits"
  _scan_hits=""
  if [ -n "$cand" ]; then
    while IFS= read -r line; do
      case "$line" in
        "") continue ;;
        "client secret value: "*) ;;
        # UNREACHABLE BY CONSTRUCTION, kept as a guard on that invariant:
        # `_scan_hits` is cleared immediately before the inner `_scan`, so
        # `cand` can only ever hold this function's own label. If that reset
        # is ever removed, this branch is what stops another pattern's hits
        # being silently dropped by the exclusion pass below. Noted because
        # dead code that reads as live is its own hazard.
        *) _scan_hits="$_scan_hits
$line"; continue ;;
      esac
      for f in ${line#client secret value: }; do
        [ -n "$f" ] || continue
        grep -hIE -e "$_CS_RE" -- "$f" 2>/dev/null \
          | grep -vE "$_CS_REF_RE" >/dev/null \
          && _scan_hits="$_scan_hits
client secret value: $f"
      done
    done <<< "$cand"
  fi
  _scan_hits="$saved$_scan_hits"
}
_scan_client_secret
[ -z "$_scan_hits" ] \
  && check "no tracked file contains a secret-shaped VALUE" 0 \
  || { echo "   hits:$_scan_hits"; check "no tracked file contains a secret-shaped VALUE" 1; }

# THE SCANNER MUST BE ABLE TO SEE THINGS. A scan whose file list or grep is
# broken reports zero hits and reads exactly like a clean tree — the shape
# this repo has hit repeatedly. So plant known positives and require them
# found.
#
# THE FIRST VERSION OF THIS PROBE PROVED NOTHING. It grepped a `mktemp` file
# directly, so it exercised neither the tracked-file list nor `_scan`'s own
# grep invocation — and only one of the four patterns. That is precisely why
# the dead PEM pattern above survived it. Review demonstrated the gap by
# repointing the file list at a single file and planting a key elsewhere: the
# suite stayed green. The probe now plants a positive for EVERY pattern in a
# scratch file, puts it on the scanned list the same way a tracked file would
# be, and requires `_scan` itself to find each one.
_probe_dir="$(mktemp -d)" || die "mktemp -d failed"
_probe_fail=""
_probe_one() {   # _probe_one <label> <ERE> <planted line>
  local label="$1" re="$2" line="$3" saved="$TRACKED" saved_hits="$_scan_hits"
  printf '%s\n' "$line" > "$_probe_dir/planted"
  TRACKED="$_probe_dir/planted"
  _scan_hits=""
  _scan "$label" "$re"
  [ -n "$_scan_hits" ] || _probe_fail="$_probe_fail $label"
  TRACKED="$saved"; _scan_hits="$saved_hits"
}
_probe_one "storage account key" "$_AK_RE" \
  "AccountKey=$(printf 'A%.0s' $(seq 1 62))=="
# ASSEMBLED AT RUNTIME, NEVER WRITTEN WHOLE. The planted positives are real
# matches by construction, so a literal one in this file would make the suite
# trip its OWN scan the moment this file is tracked — caught by the mutation
# battery's baseline assert, in a fixture where it IS tracked, before it could
# ever reach a commit. (The header states the same rule directly: a pattern
# DESCRIPTION is safe to write here, an INSTANTIATED match is not. This note
# is the worked example behind that rule, not an outstanding exception to
# it.) The `AccountKey=` and `sig=` probes were already safe by accident: in
# source they are followed by `$(`,
# which is outside their character classes.
# THE PHRASE IS SPLIT TOO, not just the dashes. `detect-private-key` in
# `.pre-commit-config.yaml` blocklists the PEM header phrases WITHOUT their
# leading dashes, so assembling only the dashes at runtime still left a
# blocklisted phrase in this file — and the hook flagged this suite as
# containing a private key, which would block every commit in the repo. Found
# the first time `pre-commit run --all-files` was actually executed here.
# (This note describes the phrases rather than quoting one, because the first
# draft of this very comment reintroduced the match it was explaining.)
#
# The earlier self-match check missed it because it tested this file against
# THIS suite's four patterns and not against the OTHER tool's blocklist. The
# lesson generalises: "never write an instantiated match whole" has to be
# measured against every detector that reads the file, not just the one the
# file implements.
_pem_dashes="$(printf -- '-%.0s' $(seq 1 5))"
_pem_kw="PRIVATE"" KEY"        # split so no blocklisted phrase is contiguous here
_probe_one "private key block" "$_PEM_RE" \
  "${_pem_dashes}BEGIN RSA ${_pem_kw}${_pem_dashes}"
_probe_one "SAS signature" "$_SAS_RE" \
  "https://x.blob.core.windows.net/c/b?sv=2021-01-01&sig=$(printf 'Z%.0s' $(seq 1 44))"
_cs_key="client""_secret"          # split, so the joined form is never in source
_cs_val="Abc8~defGHIjklMNOpqrSTUvwxYZ0123456"
# `"$_CS_RE"`, not a second inline copy — the same two-literals shape that
# made the key-vault guard unfalsifiable below. Not load-bearing today
# (gutting `_CS_RE` fires several other assertions), but it is the next one
# of those waiting to happen. The FIXTURE stays independent literals
# (`$_cs_key`/`$_cs_val`), which is the distinction F17 turns on: share the
# pattern under test, never the oracle that judges it.
_probe_one "client secret value" "$_CS_RE" "$_cs_key = \"$_cs_val\""
rm -rf "$_probe_dir"
[ -z "$_probe_fail" ] \
  && check "and every pattern detects a planted positive (none is dead code)" 0 \
  || { echo "   patterns that found nothing:$_probe_fail"; \
       check "and every pattern detects a planted positive (none is dead code)" 1; }

# THE WHOLE CLIENT-SECRET PIPELINE, BOTH DIRECTIONS, IN ONE FIXTURE. The
# previous control only proved the raw pattern MATCHES a reference — i.e. that
# an exclusion is needed. It never proved the exclusion PRESERVES real hits,
# which is the direction that matters: a corrupted exclusion drops every hit
# and reads as a clean tree. Review demonstrated it with a one-character edit.
# So this probe runs `_scan_client_secret` itself over a file holding BOTH a
# real literal and an ordinary reference, and requires the literal flagged and
# the reference not.
_probe_dir="$(mktemp -d)" || die "mktemp -d failed"
_saved_tracked="$TRACKED"; _saved_hits="$_scan_hits"

# (i) a real literal MUST be flagged, exclusion notwithstanding.
printf '%s = "%s"\n' "$_cs_key" "$_cs_val" > "$_probe_dir/real_secret"
printf '%s = var.service_principal_client_secret\n' "$_cs_key" >> "$_probe_dir/real_secret"
TRACKED="$_probe_dir/real_secret"; _scan_hits=""
_scan_client_secret
_real_flagged="$_scan_hits"

# (i-b) A file holding ONLY a real literal — no reference anywhere — is the
# DANGEROUS direction, and (i) does not cover it: with the exclusion inverted,
# a file that also contains a reference still gets flagged (for the wrong
# reason), so (i) passes while a lone real secret is dropped. Measured.
printf '%s = "%s"\n' "$_cs_key" "$_cs_val" > "$_probe_dir/lone_secret"
TRACKED="$_probe_dir/lone_secret"; _scan_hits=""
_scan_client_secret
_lone_flagged="$_scan_hits"

# (ii) a file of ONLY references must NOT be flagged.
printf '%s = var.service_principal_client_secret\n' "$_cs_key" > "$_probe_dir/refs_only"
printf '%s = local.some_long_client_secret_name\n' "$_cs_key" >> "$_probe_dir/refs_only"
TRACKED="$_probe_dir/refs_only"; _scan_hits=""
_scan_client_secret
_refs_flagged="$_scan_hits"

# (iii) and the RAW pattern must still match a reference — otherwise (ii)
# passes because the pattern is dead rather than because the exclusion works.
TRACKED="$_probe_dir/refs_only"; _scan_hits=""
_scan "client secret value" "$_CS_RE"
_raw_matches_ref="$_scan_hits"

TRACKED="$_saved_tracked"; _scan_hits="$_saved_hits"
rm -rf "$_probe_dir"

[ -n "$_real_flagged" ] \
  && check "and the exclusion still FLAGS a real literal beside a reference" 0 \
  || check "and the exclusion still FLAGS a real literal beside a reference" 1
[ -n "$_lone_flagged" ] \
  && check "and FLAGS a lone real literal with no reference to hide behind" 0 \
  || check "and FLAGS a lone real literal with no reference to hide behind" 1
[ -z "$_refs_flagged" ] \
  && check "and does NOT flag a file of ordinary HCL references" 0 \
  || { echo "   wrongly flagged:$_refs_flagged"; \
       check "and does NOT flag a file of ordinary HCL references" 1; }
[ -n "$_raw_matches_ref" ] \
  && check "and the raw pattern DOES match a reference (so the exclusion is load-bearing)" 0 \
  || check "and the raw pattern DOES match a reference (so the exclusion is load-bearing)" 1

# ---- the OTHER detector's blocklist, which this suite once tripped --------
# `detect-private-key` (pre-commit) blocklists the PEM header phrases WITHOUT
# leading dashes, so `$_PEM_RE` above does not cover them, and a tracked file
# can carry one while this suite stays green — which is exactly what happened
# to THIS file. That hook runs only at commit time and only where pre-commit
# is installed (it was NOT installed on the machine this row was built on and
# had to be added before it could be run at all), so the rule is enforced here
# too, where `task test` always runs it.
#
# The patterns are ASSEMBLED from parts, for the reason the probe note above
# gives: written whole, this assertion would flag its own source.
_pk_kw="PRIVATE"" KEY"
_pk_res="BEGIN $_pk_kw"
for _k in RSA DSA EC OPENSSH ENCRYPTED; do
  _pk_res="$_pk_res|BEGIN $_k $_pk_kw"
done
# This entry has no "PRIVATE KEY" to split, so it is split on its own tail —
# written whole, it flagged this file, which is the FOURTH time in this
# project that writing a detector's literal made the writing file match it.
# The general rule, now stated once: any phrase a scanner looks for must be
# assembled at runtime in the file that names it.
_pk_res="$_pk_res|PuTTY-User-Key-File""-2|BEGIN PGP $_pk_kw BLOCK"
_saved_hits="$_scan_hits"; _scan_hits=""
_scan "pre-commit private-key blocklist" "$_pk_res"
_pk_hits="$_scan_hits"; _scan_hits="$_saved_hits"
[ -z "$_pk_hits" ] \
  && check "and no tracked file trips pre-commit's private-key blocklist" 0 \
  || { echo "   hits:$_pk_hits"; \
       check "and no tracked file trips pre-commit's private-key blocklist" 1; }
# Probed, like every other scan in this file.
_probe_dir="$(mktemp -d)" || die "mktemp -d failed"
printf '%sBEGIN RSA %s%s\n' "$_pem_dashes" "$_pk_kw" "$_pem_dashes" > "$_probe_dir/planted"
_saved_tracked="$TRACKED"; _saved_hits="$_scan_hits"
TRACKED="$_probe_dir/planted"; _scan_hits=""
_scan "pre-commit private-key blocklist" "$_pk_res"
_pk_probe="$_scan_hits"
TRACKED="$_saved_tracked"; _scan_hits="$_saved_hits"
rm -rf "$_probe_dir"
[ -n "$_pk_probe" ] \
  && check "and that blocklist scan detects a planted header (not dead)" 0 \
  || check "and that blocklist scan detects a planted header (not dead)" 1

# =============================================================================
# CASE 3 — THE O-1 DECISION IS DOCUMENTED (the row's first clause).
# =============================================================================
# PRD §20 lists O-1 as "secrets handling (env vars vs Key Vault data sources)
# — blocks CI `up`", and M-11's acceptance requires it "resolved (O-1)". A
# decision is only resolved once it is written down with its reason, so the
# next person does not reopen it.
_sec="${README#*## Secrets and state}"
if [ "$_sec" = "$README" ]; then
  check "the README has a '## Secrets and state' section" 1
  SECRETS_DOC=""
else
  check "the README has a '## Secrets and state' section" 0
  SECRETS_DOC="${_sec%%$'\n'## *}"
fi
has "$SECRETS_DOC" "O-1" \
  && check "and cites O-1, so the decision is traceable to the PRD" 0 \
  || check "and cites O-1, so the decision is traceable to the PRD" 1
# THE DECISION ITSELF: environment variables, not Key Vault data sources.
has "$SECRETS_DOC" "Key Vault" \
  && check "and names the alternative it rejected (Key Vault data sources)" 0 \
  || check "and names the alternative it rejected (Key Vault data sources)" 1
# THE REASON, which is the half that stops the decision being reopened: a
# Key Vault data source reads the secret INTO state.
# CO-OCCURRENCE, not the bare word "state", which appears throughout the
# section (and in its own heading). Review replaced the entire justification
# with "Because I said so." and this assertion stayed green — leaving the
# load-bearing reason for the whole O-1 decision unguarded. The claim is
# specifically that a Key Vault DATA SOURCE puts the value INTO STATE, so both
# halves must be present.
# SCOPED TO THE REASON, not the section. The co-occurrence version was still
# too loose: "into state" also appears in the `kube_config` caveat further
# down and "data source" in the PRD §11 reconciliation, so deleting reason 1
# outright left both halves satisfied by unrelated paragraphs and the mutation
# SURVIVED. Shape nineteen one level out — the witness was in the right
# document but the wrong paragraph. The slice is the first numbered item.
_reason1="${SECRETS_DOC#*1. \*\*}"
if [ "$_reason1" = "$SECRETS_DOC" ]; then
  check "and gives the reason (a data source would put the value in state)" 1
else
  _reason1="${_reason1%%2. \*\**}"
  if has "$_reason1" "into state" \
     && { has "$_reason1" "azurerm_key_vault_secret" || has "$_reason1" "data source"; }; then
    check "and gives the reason (a data source would put the value in state)" 0
  else
    echo "   reason 1 does not say a data source puts the value into state"
    check "and gives the reason (a data source would put the value in state)" 1
  fi
fi
# THE CI PATH, which is what O-1 actually blocks.
# TWO WORDINGS OF ONE CLAIM, BOUND ONCE SO THE GATE CAN SEE IT (R-70). The old
# `has A || has B && check 0 || check 1` is CORRECT with this suite's `check`
# -- measured, it returns 0 on both branches -- but a leading disjunction left
# the verdict unattributable, so neither string was classified and nothing
# watched whether this document names the CI credential path at all.
#
# THE REASON IS DERIVED FROM THE DOCUMENT, not borrowed from the matching site
# in tests/test_m11_ci.sh, where the round-1 review of R-70 showed the two
# strings were a CLAIM and its MECHANISM and had to be split. Here they are not:
# in the "## Secrets and state" slice this case reads, both wordings belong to
# the same sentence -- the one that says CI authenticates by workload identity
# federation and so carries no long-lived secret.
#
# THE PATTERN ANCHORS ON THAT PROSE, NOT ON `OIDC` (R-71). It used to be
# `OIDC` or else `federated`, and `OIDC` is ALSO the spelling of the env-var
# names this same slice documents -- `ARM_USE_OIDC`, `ARM_OIDC_TOKEN` and
# siblings in code spans, plus a fenced `grep` example listing them. MEASURED
# by mutating the DOCUMENT rather than the pattern: deleting every PROSE
# mention of the credential path, while leaving those env-var names exactly
# where they are, left this assertion GREEN. It was satisfied by a variable
# name, not by the README making the claim.
#
# BOTH ANCHORS ARE SINGLE-LINE PROSE, which is not a stylistic choice: the
# claim sentence wraps, so "workload identity federation" spans a newline and
# a line-based grep could never match it whole.
P_N02_CI_CRED='workload identity|short-lived federated token'
grep -qE "$P_N02_CI_CRED" <<< "$SECRETS_DOC" \
  && check "and names the credential path" 0 \
  || check "and names the credential path" 1
# PER-BRANCH WITNESS, WITH THE ALTERNATION SPLIT OUT OF THE BOUND PATTERN AT
# RUN TIME (R-72). A PRESENCE assertion normally reddens on a typo, which is
# why most of them need no witness. An ALTERNATION does not: misspell either
# wording and the other branch carries the match, leaving a dead branch that
# nothing watches. MEASURED on the shipped bytes -- misspelling either
# alternative left every assertion in this suite green.
# THE SAMPLES' PADDING IS INDEPENDENT -- that is the property doing the work,
# and the earlier wording ("independent spellings") overstated it. Each sample
# must embed its alternative VERBATIM or the witness could not match, so the
# anchor is necessarily the README's own wording; what is hand-written, and
# shared with neither the README nor `$P_N02_CI_CRED`, is the text around it.
# They are not DERIVED from the pattern, which is the trap `_KV_TYPE` fell
# into further up this file: a fixture built out of the thing under test
# co-mutates with it and proves nothing.
# Requiring a 1:1 map in BOTH directions makes each side the other's control:
# misspell an alternative and it witnesses nothing, drop one and its sample
# goes unmatched, widen the pattern and the new alternative arrives without a
# sample. Neither count is written down; both are derived on every run.
# THE RESIDUE IT DOES NOT COVER is DEGENERATION: shortening an alternative to
# a fragment of itself keeps the 1:1 map, passes the literal guard and stays
# live against the section, while matching far more than it should. That is
# hand co-mutation of pattern and sample together, which no witness built from
# the pattern can catch; it is named here rather than left to be discovered.
SAMPLE_N02_CI_CRED_WIF='the pipeline signs in by workload identity federation'
SAMPLE_N02_CI_CRED_TOKEN='the provider is handed a short-lived federated token per job'
_cc_samples=( "$SAMPLE_N02_CI_CRED_WIF" "$SAMPLE_N02_CI_CRED_TOKEN" )
# THE APPENDED BAR IS LOAD-BEARING. `read` DROPS a trailing empty field, so
# splitting `a|b|` yields two alternatives and a stray trailing bar is
# invisible to everything below -- while `grep -E` reads it as an EMPTY
# alternative that matches ANY document, making the assertion vacuous.
# Appending one bar makes the field `read` drops the one we added, so a stray
# bar in the pattern survives as a genuine empty alternative and the guard
# below reddens on it.
# WHAT THIS SUITE ACTUALLY RUNS IS GNU grep. An earlier version of this
# comment said a trailing bar was a no-op here, measured against ugrep -- that
# was WRONG and is corrected rather than deleted, because the mistake is the
# instructive part: ugrep is what an interactive shell resolves, while a
# script resolves /usr/bin/grep. A measurement taken at a prompt is not a
# measurement of what the suite does.
# A NEWLINE IS THE OTHER HALF, and `read` cannot see past it: without `-d` it
# stops at the first one, so every alternative after a newline -- and the bar
# appended above -- vanishes from the witness while the live `grep -E` still
# reads them. Guarded below rather than split around.
IFS='|' read -r -a _cc_alts <<< "$P_N02_CI_CRED|"
# `case` matches GLOBS, so the 1:1 map below only reads an alternative the way
# `grep -E` does while that alternative is a non-empty plain literal. This
# guard asserts exactly that and nothing more -- it does NOT license the
# conclusion on its own, which is why the split above is fixed rather than
# explained.
_cc_meta=""
case "$P_N02_CI_CRED" in *$'\n'*) _cc_meta="$_cc_meta [NEWLINE]" ;; esac
for _a in "${_cc_alts[@]}"; do
  if [ -z "$_a" ]; then _cc_meta="$_cc_meta [EMPTY]"
  else case "$_a" in *[^A-Za-z0-9\ -]*) _cc_meta="$_cc_meta [$_a]" ;; esac
  fi
done
_cc_d="WITNESS: P_N02_CI_CRED carries no newline and every alternative is non-empty and free of regex metacharacters"
[ -z "$_cc_meta" ] \
  && check "$_cc_d" 0 \
  || { echo "   non-literal alternatives:$_cc_meta"; check "$_cc_d" 1; }
_cc_unwitnessed=""; _cc_ambiguous=""
for _a in "${_cc_alts[@]}"; do
  _n=0
  for _s in "${_cc_samples[@]}"; do
    case "$_s" in *"$_a"*) _n=$((_n + 1)) ;; esac
  done
  [ "$_n" -eq 1 ] || _cc_unwitnessed="$_cc_unwitnessed [$_a]=$_n"
done
for _s in "${_cc_samples[@]}"; do
  _n=0
  for _a in "${_cc_alts[@]}"; do
    case "$_s" in *"$_a"*) _n=$((_n + 1)) ;; esac
  done
  [ "$_n" -eq 1 ] || _cc_ambiguous="$_cc_ambiguous [$_s]=$_n"
done
_cc_w="WITNESS: each P_N02_CI_CRED alternative still matches exactly one hand-written sample, and each sample exactly one alternative"
[ -z "$_cc_unwitnessed$_cc_ambiguous" ] \
  && check "$_cc_w" 0 \
  || { echo "   unwitnessed:$_cc_unwitnessed ambiguous:$_cc_ambiguous"; \
       check "$_cc_w" 1; }
# AND EVERY ALTERNATIVE MUST BE LIVE AGAINST THE DOCUMENT. The witness above
# proves an alternative still matches a SAMPLE; it cannot prove it still
# matches the README. Each sample pads its alternative, so growing an
# alternative into that padding stays witnessed while going dead against the
# document -- which is the dead branch this case exists to stop, one level
# out. Raised by the round-1 review of R-72 and reproduced before fixing.
# THE DECISION THIS ENCODES, AND WHAT IT SUPERSEDES: the pattern may carry
# either wording, and every wording it carries must be one the section
# actually uses. That is stricter than the disjunction the live assertion
# runs -- deliberately, because an alternative no document matches is not a
# fallback, it is unreachable code. The consequence is that BOTH wordings are
# now required of the README, so the alternation no longer buys the document
# any freedom: R-71's row recorded that removing either wording alone left the
# claim carried, and that is no longer true of these bytes. That row is
# corrected to say so rather than left standing.
_cc_dead=""
for _a in "${_cc_alts[@]}"; do
  has "$SECRETS_DOC" "$_a" || _cc_dead="$_cc_dead [$_a]"
done
_cc_l="WITNESS: every P_N02_CI_CRED alternative is live against the README section, so no branch is unreachable"
[ -z "$_cc_dead" ] \
  && check "$_cc_l" 0 \
  || { echo "   alternatives matching nothing in the section:$_cc_dead"; \
       check "$_cc_l" 1; }
# THE DESCRIPTION'S OTHER CLAIM, NOW ITS OWN ASSERTION (R-72). The message
# above used to read "(no long-lived secret)", which the pattern never
# required: the phrase sits on the line BETWEEN the two wordings the pattern
# matches, so deleting it left this check green while its own description
# went on claiming it. MEASURED. The same overclaiming-description shape
# tests/test_m11_ci.sh carries, and the same remedy -- the claim gets its own
# pattern rather than a quieter sentence. Single-line prose, for the reason
# given above: the credential sentence wraps.
P_N02_NO_LONGLIVED='holds no long-lived secret'
grep -qE "$P_N02_NO_LONGLIVED" <<< "$SECRETS_DOC" \
  && check "and says no long-lived secret is held" 0 \
  || check "and says no long-lived secret is held" 1

# =============================================================================
# CASE 4 — THE DECISION IS ENFORCED, NOT JUST STATED.
# =============================================================================
# A `data "azurerm_key_vault_secret"` block is the concrete thing the decision
# rejects: it copies the secret into state on every plan. Asserted against the
# code so that adding one fails this suite rather than quietly contradicting
# the README.
# ROUTED THROUGH `_scan`, which is the only scanner in this file with a fatal
# rc check and a planted-positive probe. This scan kept the original
# `xargs … 2>/dev/null || true` shape after F1 removed it from `_scan` — the
# corrected idiom was applied to one caller and not the other, which is the
# same one-copy-of-two correction R-30 warns about. It was live (a planted
# data source is caught), but a scanner FAULT here would have read as clean.
# ONE DEFINITION, used by both the scan and its probe. Written as two
# separate literals, the probe proved only ITS OWN copy: a mutation could
# mangle the real scan's pattern while the probe kept passing on the intact
# one, and the battery measured exactly that survivor. Binding both to
# `_KV_TYPE` makes divergence impossible — the same fix this repo needed when
# a pinned assertion and the slice it pinned were allowed to drift apart.
_KV_TYPE="azurerm_key_vault_secret"
_KV_RE="data[[:space:]]+\"$_KV_TYPE\""
# AND AN INDEPENDENT SPELLING FOR THE PROBE TO PLANT. Binding the pattern and
# its probe fixture to one variable fixed DIVERGENCE and created CO-MUTATION:
# the probe wrote its fixture from `$_KV_TYPE`, the very thing under test, so
# editing that one string made the probe plant the mutated type and dutifully
# find it. Measured with the violation actually present: with `_KV_TYPE` set
# to a name that matches nothing AND a real key-vault-secret data source
# appended to main.tf, the suite was 27/27 GREEN — including "that scan
# detects a planted data source" — while the unmutated suite catches the same
# plant. One string edit disabled the whole guard.
#
# This is R-30's fixture-distinctness rule: a fixture must be distinct ON THE
# AXIS UNDER TEST. The resolution is that the FIXTURE is the SPECIFICATION and
# the pattern is the IMPLEMENTATION — the probe plants `$_KV_LITERAL` and
# asserts with `$_KV_RE`. Divergence stays impossible (one definition of the
# pattern) and co-mutation becomes impossible (the oracle no longer moves with
# it). Split so no joined instance exists in this file, in case a future scan
# is widened to read `.sh` as well as `.tf`.
_KV_LITERAL="azurerm_key_vault""_secret"
_saved_tracked="$TRACKED"; _saved_hits="$_scan_hits"
TRACKED="$(printf '%s\n' "$TRACKED" | grep -E '\.tf$')"
_scan_hits=""
if [ -n "$TRACKED" ]; then
  _scan "key vault secret data source" "$_KV_RE"
fi
_kv="$_scan_hits"
TRACKED="$_saved_tracked"; _scan_hits="$_saved_hits"
[ -z "$_kv" ] \
  && check "no azurerm_key_vault_secret data source exists (it would state the value)" 0 \
  || { echo "   key vault secret data sources in:$_kv"; \
       check "no azurerm_key_vault_secret data source exists (it would state the value)" 1; }
# ... and probed, so a fault in it cannot read as a clean tree.
_probe_dir="$(mktemp -d)" || die "mktemp -d failed"
printf 'data "%s" "x" {\n  name = "y"\n}\n' "$_KV_LITERAL" > "$_probe_dir/kv.tf"
_saved_tracked="$TRACKED"; _saved_hits="$_scan_hits"
TRACKED="$_probe_dir/kv.tf"; _scan_hits=""
_scan "key vault secret data source" "$_KV_RE"
_kv_probe="$_scan_hits"
TRACKED="$_saved_tracked"; _scan_hits="$_saved_hits"
rm -rf "$_probe_dir"
[ -n "$_kv_probe" ] \
  && check "and that scan detects a planted data source (it is not dead)" 0 \
  || check "and that scan detects a planted data source (it is not dead)" 1

# NFR-5 and PRD §17 also require `sensitive` on secret vars/outputs. The TREE
# has none that need it — the architecture is secretless by DL-4 (user-assigned
# identities), and its only key-named declaration is `ssh_public_key`, which is
# public by definition.
#
# THAT ABSENCE MADE THIS ASSERTION EXAMINE NOTHING AT ALL (R-56). The candidate
# loop ran zero times, so the check passed having entered no block, and it could
# not be made to fail in EITHER direction — which is how R-35's falsifiability
# sweep found it. The comment below already recorded ONE earlier emptying, after
# a review planted an unmarked `kube_config` output and watched the suite stay
# green; the pattern was widened and the assertion refilled, and then it emptied
# again the moment the tree changed. A derived scan does not guard itself: an
# empty derivation reads exactly like a clean tree, which is this repo's oldest
# failure shape.
#
# So the scan becomes a FUNCTION, and the list it walks is the tracked `.tf`
# files PLUS one planted declaration per secret shape, each marked
# `sensitive = true`. The assertion still says "nothing unmarked", and over a
# real tree it still passes — but it now ENTERS blocks. Strip `sensitive = true`
# from any plant and it fails; that is the falsification the row asked for.
#
# AND THE ANTI-EMPTYING GUARD IS NOT THE BLOCK COUNT ALONE. The first version
# of this compared `_sens_seen` against a count derived from `$_SECRET_SPEC` —
# the very string that generates the plants — so emptying the spec emptied the
# oracle with it and the comparison stayed true at zero. That is R-56's own
# defect, moved from the tree into the spec, and review measured it: with
# `_SECRET_SPEC` set to the empty string the suite was fully GREEN. The oracle
# is therefore taken from the OTHER side — the alternatives parsed out of
# `$_SECRET_RE` — and the two are required to be a 1:1 map. Emptying or
# shrinking the spec now breaks the map, and so does adding an alternative to
# the pattern that nothing plants.
#
# ONE DEFINITION OF THE PATTERN, used by the scan and by its probe — the same
# anti-divergence rule the key-vault probe above had to learn.
_SECRET_RE='^(variable|output) "[^"]*(secret|password|passwd|token|credential|connection|key|config|cert|pem|pfx)[^"]*"'
# AND THE PLANTED NAMES ARE WRITTEN OUT BY HAND, one per alternative the
# pattern claims, each matching exactly ONE of them. Deriving them from
# `$_SECRET_RE` would reproduce the CO-MUTATION defect measured on the
# key-vault probe above: edit the pattern and the fixture moves with it, so the
# probe hunts for whatever the mutant describes and finds it. Here the plants
# are the SPECIFICATION and the pattern is the IMPLEMENTATION, so dropping any
# alternative from `$_SECRET_RE` leaves that shape unflagged and turns the
# detector probe red.
_SECRET_SPEC='admin_secret db_password htpasswd_blob sas_token registry_credential connection_string storage_account_key kube_config client_certificate tls_pem_bundle signing_pfx'
_sens_seen=0
_sens_files=0
_sensitive_unmarked() {
  # $1 — a newline-separated list of `.tf` files. Sets `_unmarked` to the
  # offending ` <file>:<name>` list and ADDS to `_sens_seen` for every block it
  # actually entered and `_sens_files` for every file it opened, so "found
  # nothing", "looked at no block" and "was handed no file" stop being the same
  # observation. Review dropped the tracked half of the list and the suite
  # stayed green, which is why the file count exists at all.
  local _f _decl _name
  _unmarked=""
  while IFS= read -r _f; do
    [ -n "$_f" ] || continue
    _sens_files=$((_sens_files + 1))
    while IFS= read -r _decl; do
      [ -n "$_decl" ] || continue
      _name="${_decl#*\"}"; _name="${_name%\"*}"
      # `public_key`, NOT `public`. The broader form exempted any name merely
      # CONTAINING "public", so review's `public_cert_password` — a name with
      # both "password" and "public" in it — was silently exempted. Narrowed to
      # the substring that actually denotes a public key, and now PINNED: the
      # detector probe below plants that exact name and requires it flagged.
      #
      # The pattern deliberately does NOT include bare `private`: measured
      # against this tree it would flag `private_fqdn`, `firewall_private_ip`
      # and `inbound_private_ip`, which are network addresses. `key` already
      # covers `private_key`. `config` and `cert` are in because `kube_config`,
      # `kube_admin_config` and `client_certificate` are the canonical sensitive
      # AKS outputs and matched none of the original terms.
      case "$_name" in *public_key*) continue ;; esac
      _sens_seen=$((_sens_seen + 1))
      # The block's body, up to the closing brace at column 0.
      awk -v d="$_decl" '
        index($0, d) == 1 { inb = 1 }
        inb { print }
        inb && /^}/ { exit }
      ' "$_f" | grep -E '^[[:space:]]*sensitive[[:space:]]*=[[:space:]]*true' >/dev/null \
        || _unmarked="$_unmarked $_f:$_name"
    done <<< "$(grep -hoE "$_SECRET_RE" "$_f" 2>/dev/null)"
  done <<< "$1"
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
P_R67_SSH_PUBLIC_KEY=' ssh_public_key '
SAMPLE_R67_SSH_PUBLIC_KEY='< ssh_public_key >'
case "$SAMPLE_R67_SSH_PUBLIC_KEY" in *"$P_R67_SSH_PUBLIC_KEY"*) check "WITNESS: P_R67_SSH_PUBLIC_KEY still matches the string it forbids (SAMPLE_R67_SSH_PUBLIC_KEY)" 0;; *) check "WITNESS: P_R67_SSH_PUBLIC_KEY still matches the string it forbids (SAMPLE_R67_SSH_PUBLIC_KEY)" 1;; esac


_sens_dir="$(mktemp -d)" || die "mktemp -d failed"
{
  for _s in $_SECRET_SPEC; do
    printf 'variable "%s" {\n  type      = string\n  sensitive = true\n}\n' "$_s"
  done
  # Carried in the MARKED plant on purpose, so the exemption is exercised by
  # the live assertion and not only by the probe.
  printf 'variable "ssh_public_key" {\n  type = string\n}\n'
} > "$_sens_dir/marked.tf"
_sensitive_unmarked "$(printf '%s\n%s\n' \
  "$(printf '%s\n' "$TRACKED" | grep -E '\.tf$')" "$_sens_dir/marked.tf")"
[ -z "$_unmarked" ] \
  && check "and every secret-shaped variable/output is marked sensitive" 0 \
  || { echo "   unmarked:$_unmarked"; \
       check "and every secret-shaped variable/output is marked sensitive" 1; }
# THE ORACLE COMES FROM THE PATTERN, NOT FROM THE PLANTS. `$_SECRET_ALTS` is
# the alternation lifted straight out of `$_SECRET_RE`; the plants are the
# hand-written specification. Requiring a 1:1 map between them makes each side
# the other's witness: shrink the spec and an alternative loses its plant,
# widen the pattern and the new alternative has none. Neither number is
# written down — both are derived on every run, which is the only form of
# count this file is allowed to carry.
_t="${_SECRET_RE#*(}"; _t="${_t#*(}"; _SECRET_ALTS="${_t%%)*}"
_SECRET_ALTS="${_SECRET_ALTS//|/ }"
_alt_n=0; _unplanted=""
for _a in $_SECRET_ALTS; do
  _alt_n=$((_alt_n + 1))
  _n=0
  for _s in $_SECRET_SPEC; do
    case "$_s" in *"$_a"*) _n=$((_n + 1)) ;; esac
  done
  [ "$_n" -eq 1 ] || _unplanted="$_unplanted $_a=$_n"
done
_ambiguous=""
for _s in $_SECRET_SPEC; do
  _n=0
  for _a in $_SECRET_ALTS; do
    case "$_s" in *"$_a"*) _n=$((_n + 1)) ;; esac
  done
  [ "$_n" -eq 1 ] || _ambiguous="$_ambiguous $_s=$_n"
done
[ -z "$_unplanted$_ambiguous" ] \
  && check "and the plants are a 1:1 map onto the pattern's alternatives" 0 \
  || { echo "   unplanted:$_unplanted ambiguous:$_ambiguous"; \
       check "and the plants are a 1:1 map onto the pattern's alternatives" 1; }
[ "$_sens_seen" -ge "$_alt_n" ] \
  && check "and it entered a block for every shape it claims (not vacuous)" 0 \
  || { echo "   blocks entered:$_sens_seen want>=$_alt_n"; \
       check "and it entered a block for every shape it claims (not vacuous)" 1; }
# AND THE TRACKED TREE WAS ACTUALLY IN THE LIST. Counted with git's own
# pathspec rather than by re-filtering `$TRACKED`, so deleting the filter that
# builds the scanned list cannot also delete the expectation.
_want_files="$(( $(git ls-files -- '*.tf' | grep -c .) + 1 ))"
[ "$_sens_files" -eq "$_want_files" ] \
  && check "and it was handed every tracked .tf plus the plant" 0 \
  || { echo "   files scanned:$_sens_files want:$_want_files"; \
       check "and it was handed every tracked .tf plus the plant" 1; }

# ... AND THE DETECTOR FIRES. The assertion above is satisfied by silence, so
# silence has to be shown to mean something: the same function, over an
# UNMARKED copy of the same plants, must name every one of them.
{
  for _s in $_SECRET_SPEC; do
    printf 'variable "%s" {\n  type = string\n}\n' "$_s"
  done
  printf 'output "public_cert_password" {\n  value = ""\n}\n'
  printf 'variable "ssh_public_key" {\n  type = string\n}\n'
} > "$_sens_dir/unmarked.tf"
_sens_seen=0
_sensitive_unmarked "$_sens_dir/unmarked.tf"
_flagged=""
for _e in $_unmarked; do _flagged="$_flagged ${_e##*:}"; done
_missed=""
for _s in $_SECRET_SPEC; do
  case " $_flagged " in *" $_s "*) ;; *) _missed="$_missed $_s" ;; esac
done
rm -rf "$_sens_dir"
[ -z "$_missed" ] \
  && check "and an unmarked declaration of every shape is caught (it is not dead)" 0 \
  || { echo "   shapes missed:$_missed"; \
       check "and an unmarked declaration of every shape is caught (it is not dead)" 1; }
case " $_flagged " in
  *" public_cert_password "*) check "and the public_key exemption stays NARROW" 0 ;;
  *) check "and the public_key exemption stays NARROW" 1 ;;
esac
case " $_flagged " in
  *"$P_R67_SSH_PUBLIC_KEY"*) check "and ssh_public_key is still exempt (it is public)" 1 ;;
  *) check "and ssh_public_key is still exempt (it is public)" 0 ;;
esac

# =============================================================================
# CASE 5 — THE CI LOG LEAK, which M-08 deferred to this row by name.
# =============================================================================
# scripts/output.sh's header records it: report.sh masks sensitive values in
# the TABLE but passes the JSON through verbatim (D-03's contract, and what
# makes it scriptable), and PRD §13's protected-branch `up -> output` job
# writes that JSON into a retained CI log where no human reads the warning.
# M-08 wrote "the CONTROL belongs to N-02" and left the shape: an opt-in
# masked mode. Opt-in rather than default, because flipping the default would
# break the pass-through that D-03 exists for.
#
# TESTED BY RUNNING IT, NOT BY GREPPING FOR IT. The first version of this case
# asked whether `scripts/output.sh` CONTAINED the string "OUTPUT_JSON" — and
# it passed immediately, before the control existed, because M-08's header
# comment already NAMED the control it was deferring. A green that a comment
# can satisfy is the exact defect class this repo keeps finding: the witness
# pinned that the word appeared, not that the control worked.
[ -r scripts/output.sh ] || die "scripts/output.sh is missing"
[ -r scripts/report.sh ] || die "scripts/report.sh is missing (D-03's formatter)"
for _b in jq column; do
  command -v "$_b" >/dev/null 2>&1 || die "$_b is not on PATH; CASE 5 runs the real formatter"
done

N02_WORK="$(mktemp -d)" || die "mktemp -d failed"
trap 'rm -rf "$N02_WORK"' EXIT
# A project fixture output.sh will accept: providers + backend initialised.
mkdir -p "$N02_WORK/proj/scripts" "$N02_WORK/proj/.terraform" "$N02_WORK/bin"
: > "$N02_WORK/proj/.terraform/terraform.tfstate"
cp scripts/output.sh scripts/report.sh "$N02_WORK/proj/scripts/"
# The SENTINEL is a value that cannot occur anywhere else, so finding it in the
# output proves the real value was printed rather than something resembling it.
N02_SENTINEL="SENTINEL-c7f1a9-DO-NOT-LEAK"
cat > "$N02_WORK/bin/terraform" <<STUB
#!/usr/bin/env bash
# Stub: one sensitive output and one ordinary one, so masking can be shown to
# be TARGETED rather than blanket.
if [ "\$1" = "output" ]; then
  cat <<'JSON'
{
  "db_password": { "sensitive": true,  "type": "string", "value": "SENTINEL-c7f1a9-DO-NOT-LEAK" },
  "rg_name":     { "sensitive": false, "type": "string", "value": "rg-opencp-dev" }
}
JSON
  exit 0
fi
echo "stub: unexpected args: \$*" >&2
exit 90
STUB
chmod +x "$N02_WORK/bin/terraform"

_run_output() {   # _run_output [env assignments...] -> N02_OUT, N02_RC
  # `env -u OUTPUT_JSON` FIRST, so case (a) tests the DEFAULT rather than
  # whatever the caller exported. Without it this suite failed in the exact
  # environment its own README mandates: the README tells M-11's CI job to set
  # OUTPUT_JSON=masked, and `OUTPUT_JSON=masked bash tests/test_n02_secrets.sh`
  # then went 17/18 — a test that breaks when the documented configuration is
  # applied.
  N02_OUT="$(cd "$N02_WORK/proj" && env -u OUTPUT_JSON PATH="$N02_WORK/bin:$PATH" "$@" \
             bash scripts/output.sh 2>&1)"
  N02_RC=$?
}

# (a) THE DEFAULT IS UNCHANGED. D-03's pass-through is a contract, and this
# asserts N-02 did not quietly break it while adding a control.
_run_output
if [ "$N02_RC" -eq 0 ] && has "$N02_OUT" "$N02_SENTINEL"; then
  check "by default the JSON still passes sensitive values through (D-03)" 0
else
  echo "   rc=$N02_RC; sentinel present: $(has "$N02_OUT" "$N02_SENTINEL" && echo yes || echo no)"
  check "by default the JSON still passes sensitive values through (D-03)" 1
fi

# (b) MASKED MODE ACTUALLY MASKS. The sentinel must be absent from the ENTIRE
# output — JSON section and table both.
_run_output OUTPUT_JSON=masked
if [ "$N02_RC" -eq 0 ] && ! has "$N02_OUT" "$N02_SENTINEL"; then
  check "OUTPUT_JSON=masked removes the sensitive value from the whole report" 0
else
  echo "   rc=$N02_RC; sentinel STILL PRESENT: $(has "$N02_OUT" "$N02_SENTINEL" && echo yes || echo no)"
  check "OUTPUT_JSON=masked removes the sensitive value from the whole report" 1
fi
has "$N02_OUT" "<sensitive>" \
  && check "and says <sensitive> in its place, so the key is still visible" 0 \
  || check "and says <sensitive> in its place, so the key is still visible" 1
# TARGETED, not blanket: a mask that ate every value would also "pass" the
# assertion above while destroying the report.
has "$N02_OUT" "rg-opencp-dev" \
  && check "and leaves NON-sensitive values intact (the mask is targeted)" 0 \
  || check "and leaves NON-sensitive values intact (the mask is targeted)" 1

# (c) IT FAILS CLOSED. A typo in the mode must not degrade to the unmasked
# pass-through — the one direction a security control must never fail in.
_run_output OUTPUT_JSON=mask
if [ "$N02_RC" -ne 0 ] && ! has "$N02_OUT" "$N02_SENTINEL"; then
  check "an unrecognised OUTPUT_JSON fails CLOSED, printing no secret" 0
else
  echo "   rc=$N02_RC; sentinel present: $(has "$N02_OUT" "$N02_SENTINEL" && echo yes || echo no)"
  check "an unrecognised OUTPUT_JSON fails CLOSED, printing no secret" 1
fi

# (d) SET BUT EMPTY must also fail closed. `${VAR:-default}` treats an empty
# value as unset, so `OUTPUT_JSON=` printed the unmasked document while the
# header claimed unknown values are refused. This is the realistic CI shape —
# a workflow interpolating an undefined variable — so it gets its own case.
_run_output OUTPUT_JSON=
if [ "$N02_RC" -ne 0 ] && ! has "$N02_OUT" "$N02_SENTINEL"; then
  check "a SET-BUT-EMPTY OUTPUT_JSON also fails closed" 0
else
  echo "   rc=$N02_RC; sentinel present: $(has "$N02_OUT" "$N02_SENTINEL" && echo yes || echo no)"
  check "a SET-BUT-EMPTY OUTPUT_JSON also fails closed" 1
fi

# (e) THE NOTICE MUST NOT CONTRADICT THE MODE. Unbranched, it announced "the
# JSON section below is UNMASKED" and "Treat the JSON section as secret
# material" immediately before masking ran — a false statement written into
# the very CI log the masking protects, and the dangerous direction of wrong:
# it tells the reader the log is contaminated when it is not.
_run_output OUTPUT_JSON=masked
if ! has "$N02_OUT" "UNMASKED"; then
  check "and masked mode never calls the JSON section UNMASKED" 0
else
  echo "   the masked run still printed the word UNMASKED"
  check "and masked mode never calls the JSON section UNMASKED" 1
fi
# The mirror: the raw default SHOULD still carry the warning, or the operator
# loses the only notice they get.
_run_output
has "$N02_OUT" "UNMASKED" \
  && check "and the raw default still warns that the JSON is unmasked" 0 \
  || check "and the raw default still warns that the JSON is unmasked" 1

# THE CONTROL, NOT THE BARE NAME (R-72). `OUTPUT_JSON` on its own was
# satisfied by the closing "tests/test_n02_secrets.sh enforces all of the
# above" paragraph, which names the variable while documenting nothing about
# it: MEASURED, deleting the ENTIRE control subsection -- prose, fenced
# example and the M-11 directive together -- left every assertion in this
# suite green. Requiring the masked SETTING is the same correction the
# Taskfile assertion below already carries, applied to the copy that never
# got it.
# THE FENCE QUESTION, DECIDED FROM THE DOCUMENT: a fenced example DOES count
# as the README documenting this control. That block names the variable, both
# values, which one is the default and what each does, in copy-pasteable
# form -- a reader who sees only the fence can operate the control. So this
# assertion deliberately does
# NOT demand prose: deleting the surrounding sentences while keeping the fence
# leaves it green, and that is a recorded decision, not an oversight.
has "$SECRETS_DOC" "OUTPUT_JSON=masked" \
  && check "and the README documents OUTPUT_JSON=masked where the decision lives" 0 \
  || check "and the README documents OUTPUT_JSON=masked where the decision lives" 1
# THE SURFACE THE OPERATOR ACTUALLY READS. `task --list` shows the Taskfile's
# own desc, which asserted flatly that the JSON section is never masked and
# did not mention the control at all — the same stale-doc class N-02 fixed in
# providers.tf, on the one surface most likely to be read. Guarded so it
# cannot drift back, and so M-11 finds the control without reading this file.
_task_desc="$(awk '/^  output:/{inb=1} inb{print} inb&&/^    cmds:/{exit}' Taskfile.yml)"
[ -n "$_task_desc" ] || die "could not slice the output task from Taskfile.yml"
# `OUTPUT_JSON=masked`, not the bare variable name. The desc mentions
# OUTPUT_JSON three times, so a mutation gutting the sentence that actually
# tells the reader what to set left the bare-word assertion green.
has "$_task_desc" "OUTPUT_JSON=masked" \
  && check "and the output task's own description documents OUTPUT_JSON=masked" 0 \
  || check "and the output task's own description documents OUTPUT_JSON=masked" 1

echo
echo "test_n02_secrets: $pass passed, $fail failed"
[ "$fail" -eq 0 ] || exit 1
