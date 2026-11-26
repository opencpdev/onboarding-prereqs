#!/usr/bin/env bash
# =============================================================================
# tests/test_install.sh — shell test for M-02's `install` task
# (scripts/install.sh). PRD §13 lists `install` as "providers + Go deps for
# terratest"; the row's Acceptance is "reproducible install".
#
# WHAT "REPRODUCIBLE" IS TAKEN TO MEAN, since the row is one word: providers are
# resolved from the COMMITTED `.terraform.lock.hcl` and that file is not
# rewritten. The mechanism is `terraform init -lockfile=readonly`, which FAILS
# rather than silently re-resolving — so the load-bearing assertions here are
# (a) the lock file is byte-identical afterwards and (b) removing the lock makes
# install fail instead of generating a fresh one. Asserting the flag appears in
# the source would test the implementation; these test the behaviour.
#
# Structure, chosen to keep the suite usable: the BRANCH logic (missing
# terraform, missing go, no go.mod) runs against a stub PATH and is fast; only
# the reproducibility proof runs a real `terraform init`, which needs the
# network and is slow. Follows tests/test_backend.sh's isolated-tmp-copy idiom.
#
# Usage: bash tests/test_install.sh
# =============================================================================
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALL="${SELF_DIR}/scripts/install.sh"
WORK="$(mktemp -d -p "${TEST_TMPDIR:-/tmp}")"
trap 'rm -rf "$WORK"' EXIT

pass=0
fail=0
skipped=0
check() {
  local desc="$1" result="$2"
  if [ "$result" -eq 0 ]; then echo "PASS: $desc"; pass=$((pass + 1))
  else echo "FAIL: $desc"; fail=$((fail + 1)); fi
}

# ---- disk guard -------------------------------------------------------------
# NOT defensive boilerplate. A populated `.terraform/` is ~630 MB and /tmp here
# is a 2 GB tmpfs, so the real-install cases can exhaust it — and when they do,
# terraform fails with "Failed to install provider ... write", which is an
# ENVIRONMENTAL failure that silently SATISFIED this suite's assertions:
# install exited non-zero and left the lock untouched, so "install failed" and
# "lock unchanged" both passed while the mechanism under test never ran. That
# produced a false green that took a mutation battery and an output dump to
# find. Cases that need real providers now check for room first and SKIP
# loudly rather than passing for the wrong reason.
# TEST_TMPDIR lets a roomier filesystem be pointed at, since /tmp here is a 2GB
# tmpfs and one real install downloads ~646MB.
TMPROOT="${TEST_TMPDIR:-/tmp}"
free_mb() { df -Pm "$TMPROOT" | awk 'NR==2{print $4}'; }
have_space() {  # have_space <mb-needed> <case-label>
  local need="$1" label="$2" got; got="$(free_mb)"
  if [ "$got" -lt "$need" ]; then
    echo "SKIP: $label — only ${got}MB free in $TMPROOT, needs ~${need}MB (one real provider install is ~646MB)."
    echo "      Counted as SKIPPED, which FAILS this suite: see the note at the bottom."
    skipped=$((skipped + 1))
    return 1
  fi
  return 0
}

# isolated_copy <dest> — the project without .terraform, so install has work to do
isolated_copy() {
  local d="$1"; rm -rf "$d"; mkdir -p "$d"
  ( cd "$SELF_DIR" && tar --exclude='./.terraform' --exclude='./.git' -cf - . ) | ( cd "$d" && tar -xf - )
}

# ---- stubs, absolute shebangs (M-01's lesson: `#!/usr/bin/env bash` cannot
# ---- execute on a stub-only PATH, and the failure is invisible to `command -v`)
make_stubs() {  # <dir> <terraform: yes|no> <go: yes|no>
  local d="$1"; rm -rf "$d"; mkdir -p "$d"
  [ "$2" = "yes" ] && { printf '#!/bin/bash\nexit 0\n' > "$d/terraform"; chmod +x "$d/terraform"; }
  [ "$3" = "yes" ] && { printf '#!/bin/bash\nexit 0\n' > "$d/go"; chmod +x "$d/go"; }
}

# =============================================================================
# CASES: 1-12 — the case set this file declares. check_refs.py asserts that the
# banners it finds EQUAL this set, so a `# CASE n —` the author did not intend —
# inside a heredoc, a jq or awk program, any generated content — is a LOUD
# mismatch rather than a silently-minted extra definition. Scoped honestly:
# that holds for files the checker SCANS (tests/*.sh, scripts/*.sh) and for
# declarations, which are honoured only for files on its DECLARING_SUITES
# allowlist. A suite moved outside those globs is simply unscanned.
# Update it when you add or remove a case; that is the point of declaring it.

# CASE 1 — no IaC binary at all: fail fast with guidance
# =============================================================================
make_stubs "$WORK/bin1" no no
P1="$WORK/p1"; isolated_copy "$P1"
OUT="$(env -i PATH="$WORK/bin1" HOME="$WORK" /bin/bash "$P1/scripts/install.sh" 2>&1)"; RC=$?
check "no terraform/tofu => non-zero exit" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
# Anchored to the sentence, not to the word. `grep -qiE 'terraform|tofu'` was
# VACUOUS: the install-URL line contains "terraform", so replacing the message
# with "no IaC binary found" left the suite green (measured by review).
grep -q 'neither terraform nor tofu' <<< "$OUT" \
  && check "the failure states that neither terraform nor tofu was found" 0 \
  || check "the failure states that neither terraform nor tofu was found" 1
# Anchored to the actual URLs. `grep -qiE 'install|https?://'` was VACUOUS —
# every line of this script starts with "install:", so a replacement guidance of
# "install it" satisfied it. Measured: stripping the real guidance left the suite
# green.
grep -qE 'developer\.hashicorp\.com|opentofu\.org' <<< "$OUT" \
  && check "the failure carries a real install URL for terraform or tofu" 0 \
  || check "the failure carries a real install URL for terraform or tofu" 1
rm -rf "$P1"   # free the copy immediately; see the disk guard above

# =============================================================================
# CASE 2 — no tests/terratest/go.mod (the repo's state today): the Go half must
# SKIP cleanly and say which row owns it, not fail and not silently do nothing.
# =============================================================================
make_stubs "$WORK/bin2" yes yes
P2="$WORK/p2"; isolated_copy "$P2"; rm -f "$P2/tests/terratest/go.mod"
OUT="$(env -i PATH="$WORK/bin2" HOME="$WORK" /bin/bash "$P2/scripts/install.sh" 2>&1)"; RC=$?
check "absent tests/terratest/go.mod does NOT fail the install" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
grep -qi 'skip' <<< "$OUT" && check "the Go step reports that it skipped" 0 || check "the Go step reports that it skipped" 1
# `M-05` alone. The `|terratest` alternative made this VACUOUS — the skip line
# names the path `tests/terratest/go.mod`, so deleting the M-05 sentence
# entirely left the suite green.
grep -q 'M-05' <<< "$OUT" \
  && check "the skip names M-05 as what will introduce the Go tests" 0 \
  || check "the skip names M-05 as what will introduce the Go tests" 1
rm -rf "$P2"

# =============================================================================
# CASE 3 — a go.mod exists but the Go toolchain is absent. PRD §16 says the Go
# toolchain is needed "only if running Terratest", so this must fail only
# BECAUSE a go.mod is present, and say so.
# =============================================================================
make_stubs "$WORK/bin3" yes no
P3="$WORK/p3"; isolated_copy "$P3"
printf 'module example.test\n\ngo 1.21\n' > "$P3/tests/terratest/go.mod"
OUT="$(env -i PATH="$WORK/bin3" HOME="$WORK" /bin/bash "$P3/scripts/install.sh" 2>&1)"; RC=$?
check "go.mod present but go absent => non-zero exit" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
# Both of these were VACUOUS: deleting the `command -v go` check still failed the
# run (via `go mod download` hitting "command not found"), and its error text
# satisfied `grep -qi 'go'` and `grep -qiE '...|install'` alike — every line here
# begins "install:". Anchored to the specific message and URL.
grep -q 'the Go toolchain is not on PATH' <<< "$OUT" \
  && check "the failure states the Go TOOLCHAIN is missing (not a generic go error)" 0 \
  || check "the failure states the Go TOOLCHAIN is missing (not a generic go error)" 1
grep -q 'go\.dev/dl' <<< "$OUT" \
  && check "the Go failure carries the go.dev install URL" 0 \
  || check "the Go failure carries the go.dev install URL" 1
grep -q 'only when running Terratest' <<< "$OUT" \
  && check "the Go failure explains WHY go is required here (PRD §16)" 0 \
  || check "the Go failure explains WHY go is required here (PRD §16)" 1
rm -rf "$P3"

# =============================================================================
# CASE 4 — go.mod present AND go available: the Go step must actually run.
# A require-less go.mod keeps this offline: `go mod download` succeeds trivially,
# which exercises the code path without pulling a real module graph.
# =============================================================================
# A RECORDING `go` stub, not the real toolchain. Two reasons, both measured:
#   - the previous assertion (`grep -qiE 'go mod download|go deps'`) was HOLLOW:
#     the SKIP branch prints "install: Go deps SKIPPED", which matches, so
#     deleting the entire `go mod download` invocation left the suite 24/24
#     green. The Go half of PRD §13 was asserted by nothing.
#   - the previous version symlinked the real `go` and went RED, not skipped,
#     on a machine without it — contradicting the PRD §16 clause ("Go toolchain
#     only if running Terratest") this item leans on.
# The stub records its ARGV and CWD, so the test can assert that `mod download`
# really ran, and ran INSIDE tests/terratest.
P4="$WORK/p4"; isolated_copy "$P4"
printf 'module example.test\n\ngo 1.21\n' > "$P4/tests/terratest/go.mod"
GOBIN_DIR="$WORK/bin4"; rm -rf "$GOBIN_DIR"; mkdir -p "$GOBIN_DIR"
printf '#!/bin/bash\nexit 0\n' > "$GOBIN_DIR/terraform"; chmod +x "$GOBIN_DIR/terraform"
GO_CALLS="$WORK/go.calls"; : > "$GO_CALLS"
{ printf '#!/bin/bash\n'; printf 'printf "%%s | %%s\\n" "$PWD" "$*" >> %s\n' "$GO_CALLS"; printf 'exit 0\n'; } > "$GOBIN_DIR/go"
chmod +x "$GOBIN_DIR/go"
OUT="$(env -i PATH="$GOBIN_DIR" HOME="$WORK" /bin/bash "$P4/scripts/install.sh" 2>&1)"; RC=$?
check "go.mod + go present => install succeeds" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
grep -q 'mod download' "$GO_CALLS" \
  && check "the Go step actually INVOKED 'go mod download' (recorded, not grepped from prose)" 0 \
  || check "the Go step actually INVOKED 'go mod download' (recorded, not grepped from prose)" 1
grep -q "tests/terratest | mod download" "$GO_CALLS" \
  && check "'go mod download' ran with tests/terratest as the working directory" 0 \
  || check "'go mod download' ran with tests/terratest as the working directory" 1
rm -rf "$P4"

# =============================================================================
# CASE 5 — REPRODUCIBILITY, the row's actual Acceptance. Real `terraform init`
# (slow, needs the network).
# =============================================================================
if have_space 900 "CASE 5 (real provider install)"; then
P5="$WORK/p5"; isolated_copy "$P5"
LOCK_BEFORE="$(cd "$P5" && sha256sum .terraform.lock.hcl | cut -d' ' -f1)"
OUT="$(cd "$P5" && bash scripts/install.sh 2>&1)"; RC=$?
check "install succeeds against the real toolchain" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
[ -d "$P5/.terraform" ] && check "providers are installed (.terraform/ created)" 0 || check "providers are installed (.terraform/ created)" 1
LOCK_AFTER="$(cd "$P5" && sha256sum .terraform.lock.hcl | cut -d' ' -f1)"
[ "$LOCK_BEFORE" = "$LOCK_AFTER" ] \
  && check "REPRODUCIBLE: the committed .terraform.lock.hcl is byte-identical afterwards" 0 \
  || check "REPRODUCIBLE: the committed .terraform.lock.hcl is byte-identical afterwards" 1
OUT2="$(cd "$P5" && bash scripts/install.sh 2>&1)"; RC2=$?
check "install is repeatable (second run also succeeds)" "$([ "$RC2" -eq 0 ] && echo 0 || echo 1)"
rm -rf "$P5"   # frees ~630MB of downloaded providers before the next real case
fi

# =============================================================================
# CASE 6 — the lock file is what makes it reproducible, so install must REFUSE
# to invent one. Without `-lockfile=readonly` terraform happily generates a
# fresh lock from the `~>` ranges in versions.tf, which is the opposite of a
# reproducible install.
# =============================================================================
# NO disk guard here, deliberately: with the explicit refusal in place this case
# never reaches the network, so it needs no room. That is the whole point of the
# assertions below — review MEASURED that removing the refusal is NOT an
# equivalent mutant (as this row first claimed): terraform then FETCHES all
# providers (630MB) before readonly refuses. The `.terraform` check is the
# offline, wording-independent discriminator.
P6="$WORK/p6"; isolated_copy "$P6"; rm -f "$P6/.terraform.lock.hcl"
OUT="$(cd "$P6" && bash scripts/install.sh 2>&1)"; RC=$?
check "a MISSING .terraform.lock.hcl fails the install rather than being regenerated" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
[ ! -f "$P6/.terraform.lock.hcl" ] \
  && check "no lock file is written when one was absent (nothing silently re-resolved)" 0 \
  || check "no lock file is written when one was absent (nothing silently re-resolved)" 1
grep -q 'refuses to create one' <<< "$OUT" \
  && check "the refusal says it will not create a lock, and why" 0 \
  || check "the refusal says it will not create a lock, and why" 1
[ ! -d "$P6/.terraform" ] \
  && check "the refusal happens BEFORE any provider download (no .terraform/)" 0 \
  || check "the refusal happens BEFORE any provider download (no .terraform/)" 1
rm -rf "$P6"

# =============================================================================
# CASE 7 — the lock does NOT cover what versions.tf requires. This is the case
# that actually proves `-lockfile=readonly` is load-bearing: on the happy path
# the committed lock already matches the pins exactly, so `-lockfile=update`
# rewrites nothing and dropping the flag is an EQUIVALENT MUTANT (measured).
# Here a fourth provider is added that the lock knows nothing about:
#   readonly            => install FAILS, lock untouched
#   update (the mutant) => terraform resolves it and REWRITES the lock, which is
#                          exactly the non-reproducible behaviour this row exists
#                          to prevent.
# This case is what makes BOTH the flag and the post-install lock comparison
# falsifiable; without it neither was.
# =============================================================================
if have_space 900 "CASE 7 (readonly refuses an uncovered provider)"; then
P7="$WORK/p7"; isolated_copy "$P7"
LOCK7_BEFORE="$(cat "$P7/.terraform.lock.hcl")"
awk '/required_providers \{/{
       print
       print "    random = {"
       print "      source  = \"hashicorp/random\""
       print "      version = \"~> 3.0\""
       print "    }"
       next
     } {print}' "$P7/versions.tf" > "$P7/versions.tf.new" && mv "$P7/versions.tf.new" "$P7/versions.tf"
grep -q 'hashicorp/random' "$P7/versions.tf" \
  && check "CASE 7 fixture applied (an uncovered provider is now required)" 0 \
  || check "CASE 7 fixture applied (an uncovered provider is now required)" 1
OUT="$(cd "$P7" && bash scripts/install.sh 2>&1)"; RC=$?
check "a lock that does not cover versions.tf FAILS the install" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
LOCK7_AFTER="$(cat "$P7/.terraform.lock.hcl")"
[ "$LOCK7_BEFORE" = "$LOCK7_AFTER" ] \
  && check "REPRODUCIBLE: the lock is NOT rewritten to cover a new provider" 0 \
  || check "REPRODUCIBLE: the lock is NOT rewritten to cover a new provider" 1
grep -q 'init -upgrade' <<< "$OUT" \
  && check "the refusal tells the operator how to update the lock deliberately" 0 \
  || check "the refusal tells the operator how to update the lock deliberately" 1

# THE DISCRIMINATOR, and it took two attempts to get right. Asserting only
# "install failed" + "lock unchanged" did NOT catch the flag being removed:
# without it, terraform tries to FETCH the new provider, and when that fetch
# does not succeed install fails for an unrelated reason with the lock still
# untouched — so both assertions passed while the mechanism was gone. Measured;
# the outcome even varied between a hand-run (fetch succeeded, lock rewritten)
# and the suite (fetch failed), i.e. the test was network-dependent and flaky.
#
# What IS deterministic: with -lockfile=readonly, terraform refuses in ~7s
# WITHOUT any network fetch, emitting "Provider dependency changes detected".
# That string appears only on the readonly path. Coupled to terraform's wording
# on purpose — it is the only offline, non-flaky evidence that the flag is in
# play, and a wording change here should force a re-read of this case.
grep -q 'Provider dependency changes detected' <<< "$OUT" \
  && check "readonly REFUSED offline (terraform's own lock error), proving the flag is in play" 0 \
  || check "readonly REFUSED offline (terraform's own lock error), proving the flag is in play" 1

# ...and the refusal must come from the FLAG, not from the post-install
# comparison. That comparison is a fallback for a lock already rewritten; if it
# is what fired, the flag was not doing its job.
# PATTERN WITNESS (R-65). Nothing can make the tool EMIT this string -- it is
# the text the tool must never print -- so a disappearance assertion over it
# can only rot one way: a typo in its own pattern, after which it passes
# forever. The sample below is a literal of the forbidden text, and the SAME
# bound pattern must still match it. Bind once, read twice: mistype the
# pattern and this reddens.
# The fallback at scripts/install.sh:121 fires only when the lock really is
# rewritten mid-install, which the readonly flag exists to prevent -- so there
# is no run in this suite that can legitimately produce it.
P_FALLBACK='changed during install'
SAMPLE_FALLBACK='install: FAILED — .terraform.lock.hcl changed during install, so this was NOT reproducible.'
grep -q "$P_FALLBACK" <<< "$OUT" \
  && check "the refusal came from the flag, NOT from the post-install fallback" 1 \
  || check "the refusal came from the flag, NOT from the post-install fallback" 0
grep -qF "$P_FALLBACK" "$SELF_DIR/scripts/install.sh" \
  && check "...and scripts/install.sh STILL CARRIES that wording, so the check can fail" 0 \
  || check "...and scripts/install.sh STILL CARRIES that wording, so the check can fail" 1
grep -qF "$P_FALLBACK" <<< "$SAMPLE_FALLBACK" \
  && check "...and it still matches the message as the fallback renders it" 0 \
  || check "...and it still matches the message as the fallback renders it" 1
rm -rf "$P7"
fi

# =============================================================================
# CASE 8 — the `install` TASK, which is the deliverable the Tracker row names.
# Everything above drives `scripts/install.sh` directly, so a path typo in
# Taskfile.yml would pass every suite in this repo. M-01's review caught the
# identical gap for `preflight`; this is the same lesson applied.
#
# Runs the go.mod-absent branch with a stub terraform, so it needs no network
# and no disk.
# =============================================================================
if command -v task >/dev/null 2>&1; then
  P8="$WORK/p8"; isolated_copy "$P8"
  make_stubs "$WORK/bin8" yes no
  TOUT="$(cd "$P8" && env PATH="$WORK/bin8:$PATH" task install 2>&1)"; TRC=$?
  check "task install runs and succeeds (stubbed terraform, no go.mod)" "$([ "$TRC" -eq 0 ] && echo 0 || echo 1)"
  grep -q 'install: done' <<< "$TOUT" \
    && check "task install reaches the script's completion line" 0 \
    || check "task install reaches the script's completion line" 1
  # and the task must propagate failure, or CI gates nothing
  mv "$P8/.terraform.lock.hcl" "$P8/lock.bak"
  TOUT2="$(cd "$P8" && env PATH="$WORK/bin8:$PATH" task install 2>&1)"; TRC2=$?
  check "task install propagates the script's FAILURE (non-zero)" "$([ "$TRC2" -ne 0 ] && echo 0 || echo 1)"
  grep -q 'refuses to create one' <<< "$TOUT2" \
    && check "task install surfaces the script's own message, not a generic task error" 0 \
    || check "task install surfaces the script's own message, not a generic task error" 1
  rm -rf "$P8"
else
  echo "SKIP: task not on PATH — cannot exercise the Taskfile wiring"
  skipped=$((skipped + 1))
fi

# =============================================================================
# CASE 9 — tofu instead of terraform. The repo is kept OpenTofu-compatible as a
# hard rule, so a tofu-only machine is a supported configuration; `make_stubs`
# never created a `tofu`, so this selection branch was untested.
# =============================================================================
P9="$WORK/p9"; isolated_copy "$P9"
TOFU_DIR="$WORK/bin9"; rm -rf "$TOFU_DIR"; mkdir -p "$TOFU_DIR"
printf '#!/bin/bash\nexit 0\n' > "$TOFU_DIR/tofu"; chmod +x "$TOFU_DIR/tofu"
OUT="$(env -i PATH="$TOFU_DIR" HOME="$WORK" /bin/bash "$P9/scripts/install.sh" 2>&1)"; RC=$?
check "tofu alone satisfies the IaC dependency" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
grep -qE '^install: using tofu' <<< "$OUT" \
  && check "the report names tofu as the binary in use" 0 \
  || check "the report names tofu as the binary in use" 1
rm -rf "$P9"

# =============================================================================
# CASE 10 — invoked by BASENAME from inside scripts/, i.e. `$0` with no path
# separator. `%/*` strips nothing then, so without the guard the script runs
# `cd install.sh/..` and PROJECT_DIR ends up empty — after which every path is
# resolved against the wrong directory. Same guard, and same untested state, as
# scripts/preflight.sh had.
# =============================================================================
P10="$WORK/p10"; isolated_copy "$P10"
make_stubs "$WORK/bin10" yes no
OUT="$(cd "$P10/scripts" && env -i PATH="$WORK/bin10" HOME="$WORK" /bin/bash install.sh 2>&1)"; RC=$?
check "basename invocation succeeds (PROJECT_DIR resolves)" "$([ "$RC" -eq 0 ] && echo 0 || echo 1)"
# PATTERN WITNESS (R-65). Nothing can make the tool EMIT this string -- it is
# the text the tool must never print -- so a disappearance assertion over it
# can only rot one way: a typo in its own pattern, after which it passes
# forever. The sample below is a literal of the forbidden text, and the SAME
# PATTERN WITNESS, ONE SAMPLE PER BRANCH (R-65 round-1 finding F3). The
# comment that stood here said "mistype the pattern and this reddens", and for
# an ALTERNATION that was false: a single sample witnesses only the branch it
# happens to match, so `cannot resolve the project directory` could have been
# misspelt and this stayed green. Each branch now has its own witness, and the
# branch naming a string THIS REPO owns reads the REAL SOURCE rather than a
# hand-written copy -- strictly stronger, since rewording scripts/install.sh
# then reddens here too (round-1 finding F4; the idiom
# tests/test_r44_enumerator.sh already uses with $TASKFILE).
P_CD_ERROR='Not a directory|cannot resolve the project directory'
SAMPLE_CD_ERROR='install.sh: line 9: cd: install.sh/..: Not a directory'
grep -qE "$P_CD_ERROR" <<< "$OUT" \
  && check "basename invocation emits no cd error" 1 \
  || check "basename invocation emits no cd error" 0
grep -qE "$P_CD_ERROR" <<< "$SAMPLE_CD_ERROR" \
  && check "...and that pattern still matches bash's own 'Not a directory' wording" 0 \
  || check "...and that pattern still matches bash's own 'Not a directory' wording" 1
grep -qE "$P_CD_ERROR" "$SELF_DIR/scripts/install.sh" \
  && check "...and its OTHER branch still matches the message install.sh really prints" 0 \
  || check "...and its OTHER branch still matches the message install.sh really prints" 1
rm -rf "$P10"

# =============================================================================
# CASE 11 — `go mod download` FAILS. Wholly unproven before: the only Go-branch
# assertion matched the skip text, so neither the invocation nor its failure
# handling was covered.
# =============================================================================
P11="$WORK/p11"; isolated_copy "$P11"
printf 'module example.test\n\ngo 1.21\n' > "$P11/tests/terratest/go.mod"
FAILGO="$WORK/bin11"; rm -rf "$FAILGO"; mkdir -p "$FAILGO"
printf '#!/bin/bash\nexit 0\n' > "$FAILGO/terraform"; chmod +x "$FAILGO/terraform"
printf '#!/bin/bash\necho "go: simulated download failure" >&2\nexit 1\n' > "$FAILGO/go"; chmod +x "$FAILGO/go"
OUT="$(env -i PATH="$FAILGO" HOME="$WORK" /bin/bash "$P11/scripts/install.sh" 2>&1)"; RC=$?
check "a failing 'go mod download' FAILS the install" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
grep -q 'go mod download failed' <<< "$OUT" \
  && check "the Go download failure is reported as such" 0 \
  || check "the Go download failure is reported as such" 1
rm -rf "$P11"

# =============================================================================
# CASE 12 — a NON-lock init failure must NOT advise `init -upgrade`.
# This is a safety property, not cosmetics: `init -upgrade` REWRITES the lock,
# the one thing this task exists to prevent. The first version printed that
# advice for EVERY init failure, and it was observed verbatim on a backend
# failure and on a disk-full failure. Untested until a mutation making the
# advice unconditional stayed green.
#
# A stub terraform failing with an unrelated error makes this deterministic and
# offline — no real init, no disk.
# =============================================================================
P12="$WORK/p12"; isolated_copy "$P12"
BADTF="$WORK/bin12"; rm -rf "$BADTF"; mkdir -p "$BADTF"
printf '#!/bin/bash\necho "Error: Failed to query available provider packages" >&2\nexit 1\n' > "$BADTF/terraform"
chmod +x "$BADTF/terraform"
OUT="$(env -i PATH="$BADTF" HOME="$WORK" /bin/bash "$P12/scripts/install.sh" 2>&1)"; RC=$?
check "an unrelated init failure fails the install" "$([ "$RC" -ne 0 ] && echo 0 || echo 1)"
grep -q 'NOT a lock-coverage failure' <<< "$OUT" \
  && check "an unrelated init failure says it is NOT a lock-coverage problem" 0 \
  || check "an unrelated init failure says it is NOT a lock-coverage problem" 1
grep -q 'init -upgrade' <<< "$OUT" \
  && check "an unrelated init failure does NOT advise 'init -upgrade' (it would rewrite the lock)" 1 \
  || check "an unrelated init failure does NOT advise 'init -upgrade' (it would rewrite the lock)" 0
rm -rf "$P12"

echo
echo "---------------------------------------------"
echo "$pass passed, $fail failed, $skipped skipped"
if [ "$skipped" -ne 0 ]; then
  echo
  echo "SUITE FAILS: $skipped acceptance-critical case(s) were SKIPPED for lack of disk."
  echo "  Skipping them is not a pass. This exists because a disk-full run once"
  echo "  produced a FALSE GREEN here: terraform failed with 'Failed to install"
  echo "  provider ... write', which satisfied 'install failed' and 'lock"
  echo "  unchanged' while the mechanism under test never ran. Review then showed"
  echo "  that merely skipping the case left the SUITE exiting 0 — so the whole"
  echo "  Acceptance could go unverified while this script reported success."
  echo "  Free space in $TMPROOT, or point TEST_TMPDIR at a larger filesystem:"
  echo "    TEST_TMPDIR=/var/tmp bash tests/test_install.sh"
fi
[ "$fail" -eq 0 ] && [ "$skipped" -eq 0 ]
