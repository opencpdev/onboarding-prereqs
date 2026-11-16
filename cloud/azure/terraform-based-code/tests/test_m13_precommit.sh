#!/usr/bin/env bash
# =============================================================================
# tests/test_m13_precommit.sh — the pre-commit offline slice (M-13).
#
# M-13's Acceptance is "`pre-commit run --all-files` green; hooks fire on
# commit". Both halves are MACHINE STATE, not repo content: the tool is
# installed per machine and the hook lives in `.git/hooks/`, which is never
# committed. So a suite that only ran pre-commit would prove something about
# this laptop and nothing about the repo, and would report PASS on a machine
# where pre-commit is absent — which is the state this project was in until
# the operator asked why (measured: not on PATH, no module, no pipx entry, no
# git hook, though a stale `~/.cache/pre-commit` made it look installed).
#
# WHAT IS ACTUALLY DURABLE, and therefore what this suite tests:
#   * the CONFIG is well-formed, pinned, and scoped to this track;
#   * no hook is silently INERT — a `files:` pattern matching nothing is a
#     hook that runs on every commit and checks nothing, the exact shape this
#     repo keeps finding, and pre-commit reports it as a cheerful "Skipped";
#   * every local hook's `entry` names paths that exist;
#   * the documented activation carries `-c`, without which a plain
#     `pre-commit install` bakes a path that does not exist and then blocks
#     EVERY commit (documented in CLAUDE.md, and re-confirmed live);
#   * when a hook IS installed, it carries the right `--config`.
# The two Acceptance clauses themselves are then exercised where they can be:
# `pre-commit validate-config` here when the tool is present, and the full
# `--all-files` run in CI, which is what makes "green" a continuing claim
# rather than a one-time observation.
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
has() { [[ $1 == *"$2"* ]]; }

CFG=".pre-commit-config.yaml"
command -v yq >/dev/null 2>&1 || die "yq is required to read $CFG structurally"

# This project's path relative to the repository root — the value every hook
# pattern in the config is written against. Derived from git rather than
# assumed, the same way tests/test_m11_ci.sh derives the CI working directory.
PREFIX="$(git rev-parse --show-prefix 2>/dev/null | sed 's|/$||')"
[ -n "$PREFIX" ] || die "cannot derive this project's repo-relative path"
REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null)"
[ -n "$REPO_ROOT" ] || die "not inside a git work tree"

# Tracked files, repo-root-relative — which is the form pre-commit matches
# `files:` patterns against.
TRACKED_ROOT="$(git -C "$REPO_ROOT" ls-files -- "$PREFIX")"
[ -n "$TRACKED_ROOT" ] || die "git ls-files returned nothing for $PREFIX"

# =============================================================================
# CASE 1 — the config exists, parses, and REQUIRES `-c`.
# =============================================================================
if [ -r "$CFG" ]; then
  CFG_PRESENT=1
  check "the pre-commit config exists in this folder" 0
else
  CFG_PRESENT=0
  check "the pre-commit config exists in this folder" 1
fi
_gated() {
  if [ "$CFG_PRESENT" -eq 0 ]; then
    echo "   (no $CFG, so this cannot be satisfied)"; check "$1" 1
  else
    check "$1" "$2"
  fi
}
if [ "$CFG_PRESENT" -eq 1 ] && yq -e '.repos' "$CFG" >/dev/null 2>&1; then
  check "and parses with a repos: block" 0
else
  check "and parses with a repos: block" 1
fi
# THE `-c` REQUIREMENT IS A CONSEQUENCE OF WHERE THIS FILE LIVES. If a config
# ever appears at the repo root, a plain `pre-commit install` would silently
# pick THAT up instead, and this track's hooks would stop running while every
# commit still looked fine.
[ ! -e "$REPO_ROOT/.pre-commit-config.yaml" ] \
  && check "and no config sits at the repo root to shadow it" 0 \
  || { echo "   a root .pre-commit-config.yaml exists; -c would be ambiguous"; \
       check "and no config sits at the repo root to shadow it" 1; }

# =============================================================================
# CASE 2 — every remote hook repo is PINNED, and the slice is complete.
# =============================================================================
# Same discipline as M-11's CI pins and M-02's provider lock: a floating rev
# means the gate can change without a commit to this repo.
_unpinned="$(yq -r '[.repos[] | select(.repo != "local")
                    | select((.rev // "") | test("^v?[0-9]") | not)
                    | .repo] | join(" ")' "$CFG" 2>/dev/null)"
{ [ -z "$_unpinned" ] || [ "$_unpinned" = "null" ]; } \
  && _gated "every remote hook repo pins a versioned rev" 0 \
  || { echo "   unpinned:$_unpinned"; check "every remote hook repo pins a versioned rev" 1; }

# THE REQUIRED HOOK SET IS A HAND-MAINTAINED LIST. It is written out below,
# and it is NOT derived — an earlier version of this comment claimed it was
# "derived from the gates this repo actually has, not from a list written
# here" while the list sat on the next line, which review correctly called the
# file's one outright false statement. It cannot be derived from the gate
# scripts either: `detect-private-key` and the hygiene hooks correspond to no
# `command -v` probe in `scripts/`.
#
# MAINTENANCE RULE, since the list is hand-held: it must name every hook the
# Tracker row and the README claim the offline slice runs — hygiene, yamllint,
# fmt/tflint, cue vet, opa check — plus `check_refs` (R-30's own gate) and
# `detect-private-key`, which caught a real defect in N-02's suite that would
# otherwise have blocked every commit. Add an id here whenever one is added to
# the config; that is the same arrangement `mutation_sweep.py`'s
# `DONOR_OVERRIDES` documents for its own curated table.
_hook_ids="$(yq -r '[.repos[].hooks[].id] | join(" ")' "$CFG" 2>/dev/null)"
_missing_hooks=""
for _h in trailing-whitespace end-of-file-fixer check-yaml check-merge-conflict \
          check-added-large-files detect-private-key \
          yamllint terraform_fmt terraform_tflint cue-vet opa-check check-refs; do
  has " $_hook_ids " " $_h " || _missing_hooks="$_missing_hooks $_h"
done
[ -z "$_missing_hooks" ] \
  && _gated "and every hook the row and README claim is present" 0 \
  || { echo "   hooks missing:$_missing_hooks"; \
       check "and every hook the row and README claim is present" 1; }

# =============================================================================
# CASE 3 — NO HOOK IS SILENTLY INERT.
# =============================================================================
# A hook that selects no files makes pre-commit print `(no files to check)
# Skipped` and exit 0 for ever. That is this repo's signature defect shape —
# loudest exactly when checking nothing — and pre-commit's own output dresses
# it as success.
#
# THE FIRST VERSION OF THIS CASE READ ONLY `files:`, AND REVIEW BYPASSED IT
# THREE WAYS, each leaving the suite fully green and each measured against a
# real `pre-commit run`:
#   * `exclude:` covering the hook's own subtree -> Skipped;
#   * `stages: [manual]` -> the hook vanishes from the run ENTIRELY, with no
#     line in the output to notice and no firing on commit either;
#   * the TOP-LEVEL `files:` narrowed rather than emptied -> 11 of 12 hooks
#     inert, while an existential "matches >= 1 file" check still passed.
# So selection is now computed the way pre-commit computes it, and the
# top-level scope is checked for COVERAGE rather than non-emptiness.
#
# A FIFTH BYPASS, found after the four above were closed: `default_stages`.
# Setting it to `[manual]` left this suite fully green while a real
# `pre-commit run --all-files` dropped from TWELVE hooks to THREE — rc=0, no
# output line for any of the nine that vanished, and the same on commit. That
# is whole-config inertness, worse than the narrowing case, and it is why the
# stage resolution below reads `hook.stages // default_stages` rather than the
# hook's own field alone.
#
# It also falsified this note's previous last sentence, which claimed coverage
# of "every selector expressed in THIS file" while `default_stages` is exactly
# such a selector and was unread (`grep -c default_stages` on this file was
# 0). Corrected rather than narrowed away.
#
# KNOWN BOUND, stated rather than implied: pre-commit's real filter is
# `files ∩ ¬exclude ∩ types/types_or ∩ stages`. The one part this suite cannot
# see is a REMOTE hook's `types:`, which is declared in that hook's own
# repository — so a remote hook could still select nothing via a type
# mismatch. Everything expressed in THIS file is read, including
# `default_stages`.
_top_files="$(yq -r '.files // ""' "$CFG" 2>/dev/null)"
_top_excl="$(yq -r '.exclude // ""' "$CFG" 2>/dev/null)"
_def_stages="$(yq -r '(.default_stages // []) | join(",")' "$CFG" 2>/dev/null)"

_selects() {   # _selects <files-re> <exclude-re> -> matching tracked paths
  local f="$1" x="$2" out
  out="$(printf '%s\n' "$TRACKED_ROOT")"
  [ -n "$_top_files" ] && [ "$_top_files" != "null" ] \
    && out="$(printf '%s\n' "$out" | grep -E "$_top_files" || true)"
  [ -n "$_top_excl" ] && [ "$_top_excl" != "null" ] \
    && out="$(printf '%s\n' "$out" | grep -vE "$_top_excl" || true)"
  [ -n "$f" ] && [ "$f" != "null" ] \
    && out="$(printf '%s\n' "$out" | grep -E "$f" || true)"
  [ -n "$x" ] && [ "$x" != "null" ] \
    && out="$(printf '%s\n' "$out" | grep -vE "$x" || true)"
  printf '%s' "$out" | grep -c . || true
}

_inert=""; _wrongstage=""
# QUERIED PER HOOK, WITH NO DELIMITER AT ALL. Two delimiter attempts failed
# first, and both produced wrong answers rather than errors:
#   * `|`-separated rows were shredded by the alternation character inside the
#     very `files:` regexes being read — a false RED on two hooks;
#   * tab-separated rows looked right but TAB IS IFS WHITESPACE, so `read`
#     collapses consecutive tabs: an empty `exclude` field disappeared and the
#     `stages` value shifted into it. The `stages: [manual]` bypass therefore
#     still passed, silently, which is a false GREEN on the very axis this
#     case exists for.
# Fields are now fetched one at a time by id, so no character in the data can
# be mistaken for structure.
for _id in $_hook_ids; do
  _f="$(yq -r "[.repos[].hooks[] | select(.id == \"$_id\") | (.files // \"\")][0] // \"\"" "$CFG" 2>/dev/null)"
  _x="$(yq -r "[.repos[].hooks[] | select(.id == \"$_id\") | (.exclude // \"\")][0] // \"\"" "$CFG" 2>/dev/null)"
  _st="$(yq -r "[.repos[].hooks[] | select(.id == \"$_id\") | ((.stages // []) | join(\",\"))][0] // \"\"" "$CFG" 2>/dev/null)"
  # EFFECTIVE stages: the hook's own field if it has one, else the config's
  # `default_stages`, else every stage. A hook that never runs at the
  # `pre-commit` stage never fires on commit at all — and with no line in the
  # output to notice, which is worse than a "Skipped".
  _eff="$_st"
  { [ -z "$_eff" ] || [ "$_eff" = "null" ]; } && _eff="$_def_stages"
  if [ -n "$_eff" ] && [ "$_eff" != "null" ]; then
    has ",$_eff," ",pre-commit," || _wrongstage="$_wrongstage $_id($_eff)"
  fi
  # Only hooks that constrain files can be inert by pattern; a hook with no
  # `files:` inherits the top-level scope, which is checked separately.
  if [ -n "$_f" ] && [ "$_f" != "null" ]; then
    [ "$(_selects "$_f" "$_x")" = "0" ] && _inert="$_inert $_id"
  fi
done
[ -z "$_inert" ] \
  && _gated "no hook selects zero files once files+exclude are applied" 0 \
  || { echo "   hooks selecting NOTHING:$_inert"; \
       check "no hook selects zero files once files+exclude are applied" 1; }
[ -z "$_wrongstage" ] \
  && _gated "and no hook's stages: exclude pre-commit (it would never fire)" 0 \
  || { echo "   hooks not staged for pre-commit:$_wrongstage"; \
       check "and no hook's stages: exclude pre-commit (it would never fire)" 1; }

# PER-HOOK NARROWING, the per-hook analogue of the top-level hole. The check
# above is existential — "selects != 0" — so a local hook's pattern can be
# narrowed until it stops seeing most of what its own comments say it must.
# Measured: restricting `check-refs` to `.*\.md$` left the suite green, while
# the hook then stopped firing on `.tf`, `.sh`, `tests/*.py` and this config
# itself — each of which that hook's own R-31/R-33 comments argue is
# load-bearing (dropping `.sh` is described there as leaving the gate
# "HALF-WIRED"). So each local hook must still select a file of every CLASS it
# claims. The classes are listed here because the claim lives in prose, which
# no parser can derive; the maintenance rule is the same as CASE 2's.
_class_gaps=""
_needs_class() {   # _needs_class <hook-id> <example-path>...
  local id="$1"; shift
  local f x p
  f="$(yq -r "[.repos[].hooks[] | select(.id == \"$id\") | (.files // \"\")][0] // \"\"" "$CFG" 2>/dev/null)"
  [ -n "$f" ] && [ "$f" != "null" ] || { _class_gaps="$_class_gaps $id(no-pattern)"; return; }
  for p in "$@"; do
    grep -qE "$f" <<< "$p" || _class_gaps="$_class_gaps $id:${p##*/}"
  done
}
_needs_class check-refs \
  "$PREFIX/main.tf" "$PREFIX/scripts/lint.sh" "$PREFIX/tests/check_refs.py" \
  "$PREFIX/README.md" "$PREFIX/.pre-commit-config.yaml"
_needs_class cue-vet \
  "$PREFIX/inputs/input.example.yaml" "$PREFIX/tests/data/valid.yaml"
_needs_class opa-check "$PREFIX/policy/aks.rego"
[ -z "$_class_gaps" ] \
  && _gated "and each local hook still selects every file class its comments claim" 0 \
  || { echo "   classes a hook's pattern no longer selects:$_class_gaps"; \
       check "and each local hook still selects every file class its comments claim" 1; }

# THE TOP-LEVEL SCOPE MUST COVER THE TRACK, not merely match something in it.
# Narrowing it is the worst case and the one an existential check misses: the
# config keeps every hook and silently stops examining almost everything.
_all_tracked="$(printf '%s\n' "$TRACKED_ROOT" | grep -c .)"
_scoped="$(_selects "" "")"
if [ "$_scoped" = "$_all_tracked" ] && [ "$_all_tracked" != "0" ]; then
  check "and the top-level scope covers every tracked file in this track" 0
else
  echo "   top-level files:/exclude: select $_scoped of $_all_tracked tracked files"
  check "and the top-level scope covers every tracked file in this track" 1
fi
has "$_top_files" "$PREFIX" \
  && _gated "and that scope is this project's own path" 0 \
  || { echo "   top-level files: does not mention '$PREFIX'"; \
       check "and that scope is this project's own path" 1; }

# =============================================================================
# CASE 4 — every LOCAL hook's entry names paths that exist.
# =============================================================================
# A local hook is a shell command; a typo'd path makes it fail on every commit
# (loud, fine) or succeed against the wrong file (not fine).
#
# THE EXTRACTOR IS NAME-AGNOSTIC, and that is the whole point. TWO earlier
# versions matched a FIXED SET of directory names (`tests|inputs|scripts|
# policy`), which makes the check blind in exactly the case it exists for: a
# typo'd directory name matches no known segment, so nothing is extracted and
# nothing is checked. Review demonstrated it for the project-relative form;
# the first fix left the SAME hole for the repo-root-relative form, and the
# battery caught that. Any slash-bearing token is now a candidate.
#
# Entries are written repo-root-relative (pre-commit runs at the git root),
# except where they `cd` into this project first, so a token is accepted if it
# resolves under EITHER root — and the project prefix is stripped before the
# project-relative try.
_bad_paths=""
while IFS= read -r _e; do
  [ -n "$_e" ] || continue
  while IFS= read -r _p; do
    [ -n "$_p" ] || continue
    case "$_p" in *://*) continue ;; esac      # URLs are not repo paths
    _rel="${_p#"$PREFIX"/}"
    { [ -n "$_rel" ] && [ -e "$_rel" ]; } && continue
    [ -e "$_p" ] && continue
    [ -e "$REPO_ROOT/$_p" ] && continue
    _bad_paths="$_bad_paths $_p"
  done <<< "$(printf '%s\n' "$_e" \
              | grep -oE '([A-Za-z0-9_.-]+/)+[A-Za-z0-9_.*-]*' \
              | sed 's/[*].*//' | sed 's|/$||' | sort -u)"
done <<< "$(yq -r '.repos[] | select(.repo == "local") | .hooks[].entry' "$CFG" 2>/dev/null)"
[ -z "$_bad_paths" ] \
  && _gated "every local hook's entry names paths that exist" 0 \
  || { echo "   nonexistent paths in hook entries:$_bad_paths"; \
       check "every local hook's entry names paths that exist" 1; }

# =============================================================================
# CASE 5 — ACTIVATION: the `-c` requirement, one command, and the hook.
# =============================================================================
# CLAUDE.md records that a plain `pre-commit install` bakes
# `--config=.pre-commit-config.yaml` and then blocks every commit. Re-confirmed
# live while installing the tool: a bare `pre-commit run` dies with
# `InvalidConfigError: .pre-commit-config.yaml is not a file`.
CLAUDE_MD="$(cat CLAUDE.md 2>/dev/null)"
has "$CLAUDE_MD" "install -c $PREFIX/$CFG" \
  && check "CLAUDE.md documents the install command WITH -c" 0 \
  || check "CLAUDE.md documents the install command WITH -c" 1

# THE README IS ASSERTED ON SUBSTANCE, not on one line. Review stripped `-c`
# from its RUN command and deleted the whole section but for the install line,
# and the old single grep stayed green — so the deliverable was effectively
# unasserted.
README_MD="$(cat README.md 2>/dev/null)"
_readme_gaps=""
has "$README_MD" "pre-commit install -c $PREFIX/$CFG" || _readme_gaps="$_readme_gaps install-with-c"
has "$README_MD" "task hooks"                          || _readme_gaps="$_readme_gaps task-hooks"
has "$README_MD" "InvalidConfigError"                  || _readme_gaps="$_readme_gaps why-c-is-required"
has "$README_MD" "tflint" || _readme_gaps="$_readme_gaps tflint-prerequisite"
has "$README_MD" "no files to check" || _readme_gaps="$_readme_gaps inert-hook-warning"
[ -z "$_readme_gaps" ] \
  && check "and the README documents install, the run command, and both prerequisites" 0 \
  || { echo "   README missing:$_readme_gaps"; \
       check "and the README documents install, the run command, and both prerequisites" 1; }

# ONE SPELLING OF THE GATE (DL-12). The `hooks` task must carry the real
# command with `-c`, so CI, the README and an operator cannot drift apart.
_hooks_task="$(yq -r '.tasks.hooks.cmds | tostring' Taskfile.yml 2>/dev/null)"
{ has "$_hooks_task" "pre-commit run --all-files" && has "$_hooks_task" '-c "$_cfg"'; } \
  && check "the hooks task runs the full slice with the required -c" 0 \
  || { echo "   tasks.hooks does not run 'pre-commit run --all-files' with -c"; \
       check "the hooks task runs the full slice with the required -c" 1; }
has "$_hooks_task" "rev-parse --show-toplevel" \
  && check "and runs it from the git root, where pre-commit matches paths" 0 \
  || check "and runs it from the git root, where pre-commit matches paths" 1

# CI MUST RUN IT, IN THE PR JOB, AS A TASK. Asserted through `yq` on
# `.jobs.pr.steps` rather than by grepping the whole file: the step could
# otherwise sit in the post-merge `deploy` job, where it can no longer block
# anything, and still pass.
_ci="ci/github-actions.yml"
if [ -r "$_ci" ]; then
  _pr_runs="$(yq -r '[.jobs.pr.steps[] | select(has("run")) | .run] | join("\n")' "$_ci" 2>/dev/null)"
  has "$_pr_runs" "task hooks" \
    && check "CI's PR job runs 'task hooks', so 'green' keeps being true" 0 \
    || { echo "   .jobs.pr.steps has no 'task hooks' run step"; \
         check "CI's PR job runs 'task hooks', so 'green' keeps being true" 1; }
  # And installs it at the pinned version — the previous assertion tested only
  # that the string PRE_COMMIT_VERSION appeared SOMEWHERE, which the `env:`
  # declaration satisfied on its own, so deleting the install line passed.
  _pcv="$(yq -r '.env.PRE_COMMIT_VERSION // ""' "$_ci" 2>/dev/null)"
  if printf '%s' "$_pr_runs" | grep -F 'pipx install "pre-commit==${PRE_COMMIT_VERSION}"' >/dev/null \
     && printf '%s' "$_pcv" | grep -E '^[0-9]+\.[0-9]+' >/dev/null; then
    check "and installs pre-commit at a pinned, concrete version" 0
  else
    echo "   install line present: $(printf '%s' "$_pr_runs" | grep -cF 'pre-commit==' || true); env.PRE_COMMIT_VERSION='${_pcv:-<absent>}'"
    check "and installs pre-commit at a pinned, concrete version" 1
  fi
else
  echo "   ($_ci absent; CI enforcement unchecked)"
  check "CI's PR job runs 'task hooks', so 'green' keeps being true" 1
fi

# THE INSTALLED HOOK, when there is one. A fresh clone has none, and that is
# not a defect — but a hook that exists with the WRONG config is the
# commit-blocking failure CLAUDE.md warns about, so absence is REPORTED and
# misconfiguration FAILS.
_hook="$REPO_ROOT/.git/hooks/pre-commit"
if [ -f "$_hook" ]; then
  if grep -qF -- "--config=$PREFIX/$CFG" "$_hook"; then
    check "the installed git hook points at this track's config" 0
  else
    echo "   $_hook exists but does not carry --config=$PREFIX/$CFG"
    check "the installed git hook points at this track's config" 1
  fi
else
  echo "   (no .git/hooks/pre-commit — run: pre-commit install -c $PREFIX/$CFG)"
fi

# `validate-config` is pre-commit's own structural check, and it is fast. The
# full `--all-files` run is NOT done here: it is minutes long, needs network on
# a cold cache, and includes FIXER hooks that rewrite files — none of which
# belongs inside `task test`. `task hooks` and CI run it instead.
if command -v pre-commit >/dev/null 2>&1; then
  if (cd "$REPO_ROOT" && pre-commit validate-config "$PREFIX/$CFG" >/dev/null 2>&1); then
    check "and pre-commit validate-config accepts it" 0
  else
    check "and pre-commit validate-config accepts it" 1
  fi
else
  echo "   (pre-commit not on PATH; validate-config unchecked here)"
fi

echo
echo "test_m13_precommit: $pass passed, $fail failed"
[ "$fail" -eq 0 ] || exit 1
