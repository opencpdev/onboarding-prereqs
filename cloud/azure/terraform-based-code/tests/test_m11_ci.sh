#!/usr/bin/env bash
# =============================================================================
# tests/test_m11_ci.sh — the CI pipeline example (M-11, DL-12) and M-12's
# "runs in CI" clause.
#
# WHAT THE ROW ACTUALLY DEMANDS. M-11's Acceptance is "identical local/CI
# commands; secrets handling resolved (O-1)", and DL-12 is the reason:
# "Orchestration: Taskfile.dev, dependency-ordered, identical local & CI." So
# the thing under test is NOT "a workflow file exists" — it is that CI runs
# THE SAME COMMANDS an operator runs, rather than a parallel reimplementation
# that drifts. A workflow that inlined `terraform plan` would satisfy a
# file-exists check and violate the row.
#
# WHY THIS IS TESTABLE AT ALL WITHOUT A CI RUNNER. GitHub Actions cannot be
# executed here (no runner, no credentials, no network), so what is verified
# is the DEFINITION: the stage list and its order, derived from PRD §13's own
# `CI job = ...` sentence; that every task named exists in `Taskfile.yml`;
# that no stage is reimplemented with a raw tool call; that the destructive
# stages are absent from the PR job and gated on the protected branch; and
# that the credential path is the one N-02 decided. What is NOT verified, and
# is named in M-11's row rather than implied away, is a real run against a
# real subscription.
#
# CASES: 1-6 — see the banners below.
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

CI_FILE="ci/github-actions.yml"

# ---- derive the pipeline from the PRD, not from this file -------------------
# The same derivation tests/test_n01_readme.sh uses, for the same reason: a
# stage list written here would be a second copy of the spec, and the copy is
# what goes stale.
PRD_FILE="../prd-and-tracker-files/terraform/PRD.md"
[ -r "$PRD_FILE" ] || die "cannot read $PRD_FILE to derive the pipeline"
PR_STAGES="$(grep -ohE 'CI job = `task [a-z: ]+`' "$PRD_FILE" | sed -n '1p' \
             | sed -E 's/^CI job = `task //; s/`$//' | tr ' ' '\n' | grep -v '^$')"
[ -n "$PR_STAGES" ] || die "derived no PR stages from the PRD's 'CI job =' sentence"
# ... and the protected-branch half of the same sentence.
MAIN_STAGES="$(grep -ohE '`task up output` on protected branch' "$PRD_FILE" | sed -n '1p' \
               | grep -ohE 'task up output' | sed 's/^task //' | tr ' ' '\n' | grep -v '^$')"
[ -n "$MAIN_STAGES" ] || die "derived no protected-branch stages from the PRD"

# ---- the Taskfile's task set ------------------------------------------------
TASKS="$(awk '
  /^tasks:/      { inb = 1; next }
  inb && /^[^ ]/ { inb = 0 }
  inb && /^  [a-zA-Z][a-zA-Z0-9:_-]*:/ { name = $1; sub(/:$/, "", name); print name }
' Taskfile.yml | sort -u)"
[ -n "$TASKS" ] || die "derived no task names from Taskfile.yml"

# =============================================================================
# CASE 1 — the workflow exists and is a workflow.
# =============================================================================
# `CI_PRESENT` GATES EVERY DOWNSTREAM ASSERTION. Without it, four of them
# passed on an ABSENT file — no stages found means no stage out of order, an
# empty PR job runs nothing destructive, and an empty document contains no raw
# tool call. Measured when this suite was first run red: 5 of 18 "passed" with
# nothing to check, which is the shape this repo keeps finding. An assertion
# whose subject does not exist must FAIL, not pass.
# PRESENT **AND USABLE**, not merely readable. `_gated` keyed on readability
# alone, so a file emptied to a single comment counted as present and every
# gated negative assertion passed on it — "no injection", "no published
# plan", "no floating latest" are all trivially true of a document that says
# nothing. The battery's standing vacuity axis empties the file rather than
# deleting it, which is what exposed this; ten assertions passed. A workflow
# that does not parse into jobs cannot satisfy any claim about what it does.
if [ -r "$CI_FILE" ] && yq -e '.jobs' "$CI_FILE" >/dev/null 2>&1; then
  CI_PRESENT=1
  check "the CI workflow example exists at $CI_FILE" 0
  CI="$(cat "$CI_FILE")"
  # CODE, NOT PROSE. Every assertion about what the workflow DOES reads this
  # comment-stripped copy. Measured why: the workflow's header quotes PRD
  # §13's sentence verbatim ("...task preflight init lint validate test plan
  # policy on PR") and explains that no `ARM_CLIENT_SECRET` appears anywhere —
  # so the first version of this suite resolved "on", "PR" and "behind" as
  # task names and then FAILED the no-long-lived-secret assertion on the very
  # comment asserting compliance. A file that documents a rule must not fail
  # for documenting it, and a stage must not count as run because prose names
  # it.
  # WHOLE-LINE **AND** INLINE comments. Stripping only whole-line ones left
  # `terraform_wrapper: false # ... \`task plan\` reads rc 2`, whose trailing
  # comment put `plan` at position 1 of the derived sequence and made the
  # order assertion report `test>plan`. YAML starts a comment at a `#`
  # preceded by whitespace, so that is what is removed.
  CI_CODE="$(printf '%s\n' "$CI" | grep -vE '^[[:space:]]*#' | sed -E 's/[[:space:]]#.*$//')"
  # AND THE yq QUERIES RUN AGAINST THE STRIPPED COPY. `yq` PRESERVES comments
  # in its output, so a job block extracted from the original file carries the
  # job's own explanatory prose — and three assertions were satisfied by it.
  # Measured: commenting out `environment: production` and `OUTPUT_JSON:
  # masked`, and deleting the `up`/`output` steps outright, all left this
  # suite fully green, because the deploy job's header comment quotes PRD
  # §13's "task up output ... behind approval" and the commented-out lines
  # keep their own text. Same defect as reading `$CI` instead of `$CI_CODE`,
  # one layer out, in the half that goes through a YAML parser.
  CI_CODE_FILE="$(mktemp)" || die "mktemp failed"
  printf '%s\n' "$CI_CODE" > "$CI_CODE_FILE"
  trap 'rm -f "$CI_CODE_FILE"' EXIT
else
  CI_PRESENT=0
  check "the CI workflow example exists at $CI_FILE" 1
  CI=""; CI_CODE=""; CI_CODE_FILE="/dev/null"
fi
# CASE 1's own "exists" assertion must also fail on an unusable file, which
# the condition above now covers; the parse check below is kept because it
# names WHICH way it is unusable.
# Fails the assertion when the artifact is missing: `_gated <desc> <result>`.
# NOT a property of the suite as a whole — only of the assertions that
# actually call it. An earlier version of this comment said "absence can
# never read as compliance", which was false the moment three new negative
# assertions were added without it, including the two guarding the injection
# and published-plan findings. The battery carries a standing
# workflow-removed axis so the next one cannot repeat it. Assertions about the
# README are deliberately NOT gated: the README makes its claims whether or
# not the workflow file is present.
_gated() {
  if [ "$CI_PRESENT" -eq 0 ]; then
    echo "   (no $CI_FILE, so this cannot be satisfied)"
    check "$1" 1
  else
    check "$1" "$2"
  fi
}
if command -v yq >/dev/null 2>&1 && [ -n "$CI" ]; then
  yq -e '.jobs' "$CI_FILE" >/dev/null 2>&1 \
    && check "and it parses as YAML with a jobs: block" 0 \
    || check "and it parses as YAML with a jobs: block" 1
else
  check "and it parses as YAML with a jobs: block" 1
fi

# =============================================================================
# CASE 2 — the PR job runs PRD §13's stages, in the PRD's order, via `task`.
# =============================================================================
# Order matters and is not cosmetic: `policy` reads the plan `plan` saves, and
# `init` must precede everything that touches state. N-01's README suite
# asserts the same order for the operator-facing path; this asserts it for CI,
# which is what "identical local/CI commands" means.
# PER JOB, NOT PER FILE. Once the deploy job also runs the gates (so the plan
# it applies is one a gate has seen), a whole-file sequence makes three
# assertions satisfiable by the WRONG job: deleting the PR job's `policy`
# step, or its input-materialisation step, left the suite green because
# `deploy` still had one. Measured — all three had been CAUGHT before the
# deploy job gained those steps, and my own fix is what hid them. The claim
# "the PR job runs these stages" has to read the PR job.
_job_tasks() {  # _job_tasks <job> -> task names in run order
  yq -r '[.jobs["'"$1"'"].steps[] | select(has("run")) | .run] | join("\n")' \
    "$CI_CODE_FILE" 2>/dev/null \
    | grep -oE '(^|[^a-zA-Z])task [a-z][a-zA-Z0-9:_ -]*' \
    | sed -E 's/.*task //' | tr ' ' '\n' | grep -v '^$'
}
_job_runs() {   # _job_runs <job> -> the job's run blocks, joined
  yq -r '[.jobs["'"$1"'"].steps[] | select(has("run")) | .run] | join("\n")' \
    "$CI_CODE_FILE" 2>/dev/null
}
PR_TASK_SEQ="$(_job_tasks pr)"
[ -n "$PR_TASK_SEQ" ] || PR_TASK_SEQ="__none__"
CI_TASK_SEQ="$(printf '%s\n' "$CI_CODE" | grep -oE '(^|[^a-zA-Z])task [a-z][a-zA-Z0-9:_ -]*' \
               | sed -E 's/.*task //' | tr ' ' '\n' | grep -v '^$')"
[ -n "$CI_TASK_SEQ" ] || CI_TASK_SEQ="__none__"
# Order and presence are PR-job questions; "every task exists" is a whole-file
# question, so each reads the list that matches its claim.
_seq_pos() { printf '%s\n' "$PR_TASK_SEQ" | grep -nxF "$1" | sed -n '1p' | cut -d: -f1; }

_missing=""
while IFS= read -r _s; do
  [ -n "$_s" ] || continue
  grep -qxF "$_s" <<< "$PR_TASK_SEQ" || _missing="$_missing $_s"
done <<< "$PR_STAGES"
[ -z "$_missing" ] \
  && check "the PR job runs every stage PRD §13 names" 0 \
  || { echo "   stages the workflow never runs:$_missing"; \
       check "the PR job runs every stage PRD §13 names" 1; }

_order_bad=""; _prev=""; _prev_pos=0
while IFS= read -r _s; do
  [ -n "$_s" ] || continue
  _p="$(_seq_pos "$_s")"
  [ -n "$_p" ] || continue
  [ -n "$_prev" ] && [ "$_p" -lt "$_prev_pos" ] && _order_bad="$_order_bad $_prev>$_s"
  _prev="$_s"; _prev_pos="$_p"
done <<< "$PR_STAGES"
[ -z "$_order_bad" ] \
  && _gated "and in the order the PRD states" 0 \
  || { echo "   out of order:$_order_bad"; check "and in the order the PRD states" 1; }

# =============================================================================
# CASE 3 — IDENTICAL COMMANDS, which is the row's actual acceptance (DL-12).
# =============================================================================
# Every task the workflow names must exist, and no stage may be reimplemented
# with a raw tool call. The second half is the one that matters: a workflow
# that runs `terraform plan` directly still "has a plan step" while no longer
# being the command the operator runs, which is precisely the drift DL-12
# exists to prevent.
_unknown=""
while IFS= read -r _t; do
  [ -n "$_t" ] || continue
  [ "$_t" = "__none__" ] && continue
  grep -qx -- "$_t" <<< "$TASKS" || _unknown="$_unknown $_t"
done <<< "$CI_TASK_SEQ"
[ -z "$_unknown" ] \
  && _gated "every task the workflow invokes exists in Taskfile.yml" 0 \
  || { echo "   unknown tasks:$_unknown"; check "every task the workflow invokes exists in Taskfile.yml" 1; }

# Raw tool calls that BYPASS the Taskfile. `terraform`, `opa`, `cue` and
# `yamllint` each have a task that wraps them; invoking them directly in CI is
# the drift DL-12 forbids. Checked on RUN LINES only, so prose in a comment
# explaining the rule does not trip it.
# MATCHED ON TOOL+SUBCOMMAND, not on the tool name. The first version matched
# any bare `<tool> ` and would have failed the workflow for INSTALLING its own
# toolchain — `mv opa /usr/local/bin`, `cue` in a `go install` path. Installing
# a tool is not reimplementing a stage; running its pipeline subcommand is.
# So the pattern names the subcommands the Taskfile already wraps.
_raw="$(printf '%s\n' "$CI_CODE" \
        | grep -oE '(terraform|tofu) (init|plan|apply|validate|fmt|test|show|destroy|output|refresh)|opa (eval|test)|conftest |cue vet|yamllint inputs|terraform -chdir' \
        | sort -u | tr '\n' ' ')"
[ -z "$_raw" ] \
  && _gated "and no stage is reimplemented with a raw tool call (DL-12)" 0 \
  || { echo "   raw tool invocations in CI:$_raw"; \
       check "and no stage is reimplemented with a raw tool call (DL-12)" 1; }

# =============================================================================
# CASE 4 — the destructive half is gated, and absent from PR.
# =============================================================================
# PRD §13: `task up output` on the protected branch BEHIND APPROVAL. A PR job
# that could apply is the single worst defect this file could have, so it is
# asserted directly rather than inferred from the job's name.
PR_JOB="$(yq -r '.jobs | to_entries[] | select(.key == "pr") | .value' "$CI_CODE_FILE" 2>/dev/null)"
[ -n "$PR_JOB" ] && [ "$PR_JOB" != "null" ] \
  && check "there is a 'pr' job" 0 \
  || check "there is a 'pr' job" 1
_danger=""
# `refresh` and `backend:bootstrap` were missing: both mutate real state or
# real infrastructure, so a PR job running either is the same class of defect
# as one running `up`.
for _d in up destroy decommission "up:incremental" refresh "backend:bootstrap"; do
  has "$PR_JOB" "task $_d" && _danger="$_danger $_d"
done
[ -z "$_danger" ] \
  && _gated "and the PR job runs NOTHING that applies or destroys" 0 \
  || { echo "   destructive tasks in the PR job:$_danger"; \
       check "and the PR job runs NOTHING that applies or destroys" 1; }

DEPLOY_JOB="$(yq -r '.jobs | to_entries[] | select(.key == "deploy") | .value' "$CI_CODE_FILE" 2>/dev/null)"
[ -n "$DEPLOY_JOB" ] && [ "$DEPLOY_JOB" != "null" ] \
  && check "there is a 'deploy' job for the protected branch" 0 \
  || check "there is a 'deploy' job for the protected branch" 1
_dmissing=""
while IFS= read -r _s; do
  [ -n "$_s" ] || continue
  # `task $_s`, NOT a bare substring. `has "$DEPLOY_JOB" "up"` matched
  # `apt-get update` and `setup-terraform`, so deleting ONLY the `task up`
  # step left the suite fully green — the deploy job could stop applying
  # anything and the gate stayed silent. My own battery missed it because its
  # mutation deleted BOTH steps and the `output` half fired: R-30's
  # fixture-distinctness rule one level up, where the mutation was not
  # distinct on the axis it claimed to test.
  has "$DEPLOY_JOB" "task $_s" || _dmissing="$_dmissing $_s"
done <<< "$MAIN_STAGES"
[ -z "$_dmissing" ] \
  && check "and it runs the protected-branch stages the PRD names" 0 \
  || { echo "   missing:$_dmissing"; check "and it runs the protected-branch stages the PRD names" 1; }
# BEHIND APPROVAL — a GitHub `environment:` is the mechanism that provides it.
# THE VALUE AGAIN. `environment: ""` contains the key and names nothing, and
# passed the substring form — the third instance of key-vs-value in this one
# suite, after OUTPUT_JSON and id-token. Swept deliberately rather than fixed
# case by case.
_env_name="$(yq -r '.jobs.deploy.environment // ""' "$CI_CODE_FILE" 2>/dev/null)"
[ -n "$_env_name" ] && [ "$_env_name" != "null" ] \
  && check "and it names an environment (whose rules provide the approval)" 0 \
  || { echo "   jobs.deploy.environment='${_env_name}'"; \
       check "and it names an environment (whose rules provide the approval)" 1; }

# THE TRIGGER, not just the gate. An `environment:` makes a job WAIT; it does
# not stop the job existing on the wrong event. A deploy job reachable from a
# pull request is the worst defect this file could carry — a fork PR could
# apply infrastructure — so the condition is read directly. Asserted after
# the environment check because the two are independent: either alone is
# insufficient.
_dep_if="$(yq -r '.jobs.deploy.if // ""' "$CI_CODE_FILE" 2>/dev/null)"
if has "$_dep_if" "push" && has "$_dep_if" "refs/heads/"; then
  check "and it runs only on a push to a named branch, never on a PR" 0
else
  echo "   deploy job's if: '${_dep_if:-<absent>}'"
  check "and it runs only on a push to a named branch, never on a PR" 1
fi
_pr_if="$(yq -r '.jobs.pr.if // ""' "$CI_CODE_FILE" 2>/dev/null)"
has "$_pr_if" "pull_request" \
  && check "and the PR job is the one bound to pull_request" 0 \
  || { echo "   pr job's if: '${_pr_if:-<absent>}'"; \
       check "and the PR job is the one bound to pull_request" 1; }

# =============================================================================
# CASE 5 — secrets handling resolved (O-1), the row's second clause.
# =============================================================================
# N-02 decided: environment-supplied credentials, OIDC in CI, no long-lived
# secret. That decision is only "resolved" for M-11 if the workflow actually
# implements it.
# Again the value: `id-token: none` contains the key and grants nothing.
_idt="$(yq -r '.permissions.["id-token"] // ""' "$CI_CODE_FILE" 2>/dev/null)"
[ "$_idt" = "write" ] \
  && check "the workflow requests an OIDC id-token (N-02's CI path)" 0 \
  || { echo "   permissions.id-token='${_idt:-<absent>}', wanted 'write'"; \
       check "the workflow requests an OIDC id-token (N-02's CI path)" 1; }
# Least privilege: the token must not also be able to write repo contents.
_cts="$(yq -r '.permissions.contents // ""' "$CI_CODE_FILE" 2>/dev/null)"
[ "$_cts" = "read" ] \
  && check "and contents permission stays read-only" 0 \
  || { echo "   permissions.contents='${_cts:-<absent>}', wanted 'read'"; \
       check "and contents permission stays read-only" 1; }
has "$CI_CODE" "ARM_USE_OIDC" \
  && check "and sets ARM_USE_OIDC, so the provider uses federated auth" 0 \
  || check "and sets ARM_USE_OIDC, so the provider uses federated auth" 1
# The thing N-02 rejected must be absent.
# Gated too: an absent file "never references ARM_CLIENT_SECRET", which is
# true and worthless. A negative assertion needs its subject to exist as much
# as a positive one does.
has "$CI_CODE" "ARM_CLIENT_SECRET" \
  && _gated "and never references ARM_CLIENT_SECRET (no long-lived secret)" 1 \
  || _gated "and never references ARM_CLIENT_SECRET (no long-lived secret)" 0
# N-02's README places this obligation ON M-11 by name.
# THE VALUE, NOT THE KEY. The description says `OUTPUT_JSON=masked` and the
# assertion tested only that the key appeared — so `OUTPUT_JSON: raw` passed
# at full green, which is the FAIL-OPEN direction: sensitive outputs land
# verbatim in a retained log, the exact thing N-02 made this row responsible
# for. An assertion whose description names a value must test that value.
_out_json="$(yq -r '.jobs.deploy.env.OUTPUT_JSON // ""' "$CI_CODE_FILE" 2>/dev/null)"
[ "$_out_json" = "masked" ] \
  && check "and sets OUTPUT_JSON=masked where output runs (N-02's obligation)" 0 \
  || { echo "   deploy env OUTPUT_JSON='${_out_json:-<absent>}', wanted 'masked'"; \
       check "and sets OUTPUT_JSON=masked where output runs (N-02's obligation)" 1; }

# ---- the injection surface, and the step that has no other coverage --------
# `${{ ... }}` is a TEMPLATE expansion performed BEFORE the shell sees the
# script, so a `${{ vars.X }}` inside a `run:` block puts the variable's
# content into shell SOURCE. Measured against this repo's own
# `inputs/input.example.yaml` as the value: it holds 6 backticks and 6 double
# quotes, so the expansion both executes command substitutions and terminates
# the string early — the file is never written and the step fails, taking
# `task preflight` with it. On a runner holding `id-token: write`, anyone who
# can set that variable gets command execution. The fix is `env:`
# indirection, which passes the value through the environment where the shell
# treats it as data; this asserts the shape rather than the symptom.
# GATED. This assertion PASSED ON AN ABSENT FILE: `yq` over /dev/null emits
# nothing, `grep -cF` prints `0` — and `grep -c` ALWAYS prints a number, so
# the `${_run_tpl:-1}` default could never fire. Measured: with the workflow
# removed, this and the artifact assertion were both among 7 PASSes. That is
# round 1's absence-vacuity defect returning on the very assertions added to
# close the injection and published-plan findings, and it made this file's own
# claim — "absence can never read as compliance" — false. Every negative
# assertion about the workflow now routes through `_gated`.
_run_tpl="$(yq -r '[.jobs[].steps[] | select(has("run")) | .run] | join("\n")' \
            "$CI_CODE_FILE" 2>/dev/null | grep -cF '${{' || true)"
[ "${_run_tpl:-1}" = "0" ] \
  && _gated "no run: block expands \${{ }} into shell source (injection)" 0 \
  || { echo "   run: blocks containing \${{ }}: ${_run_tpl}"; \
       check "no run: block expands \${{ }} into shell source (injection)" 1; }

# The input-materialisation step had ZERO coverage — deleting it entirely left
# the suite green, while every later stage depends on it.
# IN EVERY JOB THAT RUNS TASKS, checked per job for the same reason as above:
# read across all jobs, deleting the PR job's materialise step passed on the
# deploy job's copy, while in reality every PR-job stage after it would fail.
_mat_missing=""
for _j in pr deploy; do
  _jr="$(_job_runs "$_j")"
  { has "$_jr" "inputs/input.yaml" && has "$_jr" "GITHUB_ENV"; } \
    || _mat_missing="$_mat_missing $_j"
done
[ -z "$_mat_missing" ] \
  && check "each job materialises the input and exports INPUT via \$GITHUB_ENV" 0 \
  || { echo "   jobs not materialising an input:$_mat_missing"; \
       check "each job materialises the input and exports INPUT via \$GITHUB_ENV" 1; }

# ---- the triggers and the run directory ------------------------------------
# `on.push.branches` was unasserted, so nothing pinned WHICH branch deploys.
# TIED TO THE BRANCH THE DEPLOY JOB PINS, because "names explicit branches"
# was satisfied by a `'**'` wildcard entry. Defence in depth rather than a
# live hole — `deploy.if` still pins the ref — but two independent statements
# of the same branch must agree, or one of them is decoration.
_push_branches="$(yq -r '.["on"].push.branches | join(",") // ""' "$CI_CODE_FILE" 2>/dev/null)"
_dep_branch="$(printf '%s' "$_dep_if" | grep -oE "refs/heads/[A-Za-z0-9._/-]+" | sed -n '1p' | sed 's|refs/heads/||')"
if [ -n "$_push_branches" ] && [ "$_push_branches" != "null" ] \
   && [ -n "$_dep_branch" ] && printf '%s' ",$_push_branches," | grep -F ",$_dep_branch," >/dev/null; then
  check "the push trigger names the same branch the deploy job pins" 0
else
  echo "   on.push.branches='${_push_branches}', deploy pins '${_dep_branch:-<none>}'"
  check "the push trigger names the same branch the deploy job pins" 1
fi
# EXACT event comparison. `has "$_pr_if" "pull_request"` substring-matched
# `pull_request_target`, so swapping the trigger to that far more dangerous
# event passed — while silently disabling the PR job, since the event name no
# longer matches its own condition.
_events="$(yq -r '.["on"] | keys | join(",")' "$CI_CODE_FILE" 2>/dev/null)"
case ",$_events," in
  *,pull_request,*) check "and the workflow triggers on pull_request, not pull_request_target" 0 ;;
  *) echo "   on: keys = '$_events'"; \
     check "and the workflow triggers on pull_request, not pull_request_target" 1 ;;
esac
# Every stage runs from the project directory; a wrong path fails every task.
_wd="$(yq -r '.defaults.run["working-directory"] // ""' "$CI_CODE_FILE" 2>/dev/null)"
# THE FULL REPO-RELATIVE PATH, from git itself. Two weaker versions failed
# first, and both failures were caught by the mutation battery's baseline
# assert rather than by reading:
#   * resolving against `git rev-parse --show-toplevel` and testing `-d` made
#     the assertion depend on the checkout's contents;
#   * comparing only the last component let `nope/terraform-based-code` pass,
#     which review demonstrated;
#   * comparing the last THREE components of $SELF_DIR hardcoded the depth,
#     so it broke wherever the project is not exactly three deep.
# `--show-prefix` states the path of the current directory relative to the
# repository root, which IS the value GitHub needs — no layout assumption at
# all. It requires a work tree, so the battery's fixture now mirrors the real
# repo layout and runs `git init`, which is the right direction: the fixture
# should reflect the structure the assertion is about.
# FAILS THIS ASSERTION, rather than aborting the suite. A `die` here made git
# a hard prerequisite for all ~36 assertions, so outside a work tree — or if
# this project ever sat at a repo root, where the prefix is legitimately
# empty — the suite exited 99 having reported almost nothing. Only this one
# assertion needs git, so only this one depends on it.
_self_tail="$(git rev-parse --show-prefix 2>/dev/null | sed 's|/$||')"
if [ -z "$_self_tail" ]; then
  echo "   cannot derive the repo-relative path (no work tree, or project at the root)"
  check "and defaults.run.working-directory is this project's repo-relative path" 1
elif [ -n "$_wd" ] && [ "$_wd" = "$_self_tail" ]; then
  check "and defaults.run.working-directory is this project's repo-relative path" 0
else
  echo "   working-directory='${_wd:-<absent>}', expected '$_self_tail'"
  check "and defaults.run.working-directory is this project's repo-relative path" 1
fi

# ---- the plan that gets applied must have passed the gates -----------------
# PRD §13 gates on PR, but the PR job is SKIPPED on push, so the plan `deploy`
# applies is a DIFFERENT plan from a different job that no gate ever saw. The
# Taskfile's own `policy` description is explicit that the point is checking
# "exactly the change about to be applied".
_dep_seq="$(yq -r '[.jobs.deploy.steps[] | select(has("run")) | .run] | join("\n")' \
            "$CI_CODE_FILE" 2>/dev/null)"
_ungated=""
for _g in lint validate test policy; do
  has "$_dep_seq" "task $_g" || _ungated="$_ungated $_g"
done
[ -z "$_ungated" ] \
  && check "the deploy job runs the gates before applying" 0 \
  || { echo "   gates missing from deploy:$_ungated"; \
       check "the deploy job runs the gates before applying" 1; }

# ORDER, NOT PRESENCE — the property the description and the workflow comment
# both actually claim. Three mutations survived the presence-only version at
# full green: `policy` moved after `up` (guardrails evaluated on a change
# ALREADY APPLIED, which is the state this fix was meant to remove), all four
# gates moved after `up`, and `plan` moved after `up` (so `task up` applies a
# stale or absent tfplan). A temporal claim needs a temporal assertion.
DEPLOY_TASK_SEQ="$(_job_tasks deploy)"
[ -n "$DEPLOY_TASK_SEQ" ] || DEPLOY_TASK_SEQ="__none__"
_dep_pos() { printf '%s\n' "$DEPLOY_TASK_SEQ" | grep -nxF "$1" | sed -n '1p' | cut -d: -f1; }
_up_pos="$(_dep_pos up)"
_late=""
for _g in lint validate test plan policy; do
  _gp="$(_dep_pos "$_g")"
  if [ -z "$_gp" ]; then _late="$_late $_g(absent)"
  elif [ -n "$_up_pos" ] && [ "$_gp" -gt "$_up_pos" ]; then _late="$_late $_g(after-up)"
  fi
done
# `output` must FOLLOW `up`, or it reports pre-apply state — the mirror of
# the gates-precede-up property, and it was missing from this loop.
_out_pos="$(_dep_pos output)"
if [ -n "$_up_pos" ] && [ -n "$_out_pos" ] && [ "$_out_pos" -lt "$_up_pos" ]; then
  _late="$_late output(before-up)"
fi
if [ -n "$_up_pos" ] && [ -z "$_late" ]; then
  check "and every gate and plan precedes 'up', with 'output' after it" 0
else
  echo "   up at '${_up_pos:-absent}'; problems:${_late:- none}"
  check "and every gate and plan precedes 'up', with 'output' after it" 1
fi

# ---- the version pins, which were new surface with no falsifiability ------
# R-30: every newly-added thing in the diff must be mutated and proven caught.
# The whole `env:` pin block and both `terraform_version:` lines were
# unmutated, so dropping a pin or restoring a `latest` URL passed at full
# green — the exact drift the pins were added against.
# THE PIN MUST BE THE PIN VARIABLE, not merely non-empty. `latest` is the
# canonical un-pin for `hashicorp/setup-terraform`, and it passed the
# non-emptiness form at full green — so the exact drift this assertion exists
# to prevent went undetected, and its description ("pins a terraform_version")
# was false for that value. Requiring the shared `env:` variable also keeps
# the two jobs from drifting apart, which a per-step literal would allow.
_tf_pinned="$(yq -r '[.jobs[].steps[] | select((.uses // "") | test("setup-terraform"))
                     | .with.terraform_version // ""]
                    | map(select(. == "${{ env.TF_VERSION }}")) | length' \
              "$CI_CODE_FILE" 2>/dev/null)"
_setup_count="$(yq -r '[.jobs[].steps[] | select((.uses // "") | test("setup-terraform"))] | length' \
                "$CI_CODE_FILE" 2>/dev/null)"
# AND EVERY TASK-RUNNING JOB MUST HAVE ONE. Comparing pinned==present held at
# 1==1 once the PR job's setup step was deleted, so that job could lose
# terraform entirely — every stage would fail on a real runner — while this
# assertion stayed green. The expected count is DERIVED from the jobs that
# actually run `task`, not written as a literal.
_task_jobs="$(yq -r '[.jobs | to_entries[]
                     | select([.value.steps[] | select(has("run")) | .run]
                              | join("\n") | test("(^|[^a-zA-Z])task "))] | length' \
              "$CI_CODE_FILE" 2>/dev/null)"
if [ -n "$_tf_pinned" ] && [ "$_tf_pinned" = "$_setup_count" ] \
   && [ -n "$_task_jobs" ] && [ "$_setup_count" = "$_task_jobs" ] && [ "$_task_jobs" != "0" ]; then
  check "every task-running job installs terraform at the pinned version" 0
else
  echo "   pinned=${_tf_pinned:-0}, setup-terraform steps=${_setup_count:-0}, task-running jobs=${_task_jobs:-0}"
  check "every task-running job installs terraform at the pinned version" 1
fi

# ITEM 4: the pin VALUES were unfalsifiable — `TF_VERSION: 0.0.1` passed. Now
# compared against the terraform this repo's own gates run on, when it is
# available. Skipped rather than failed when terraform is absent, because the
# minimal-PATH environments the other suites use legitimately lack it.
if command -v terraform >/dev/null 2>&1; then
  _tf_env="$(yq -r '.env.TF_VERSION // ""' "$CI_CODE_FILE" 2>/dev/null)"
  _tf_local="$(terraform version 2>/dev/null | sed -n '1p' | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  if [ -n "$_tf_env" ] && [ "$_tf_env" = "$_tf_local" ]; then
    check "and TF_VERSION matches the terraform these gates run on" 0
  else
    echo "   env.TF_VERSION='${_tf_env:-<absent>}' vs local terraform '${_tf_local:-unknown}'"
    check "and TF_VERSION matches the terraform these gates run on" 1
  fi
else
  echo "   (terraform not on PATH; TF_VERSION value unchecked here)"
fi
# `latest` in an install URL or a `go install` target defeats the pin block.
_unpinned="$(printf '%s\n' "$CI_CODE" | grep -oE 'releases/latest|downloads/latest|@latest' \
             | sort -u | tr '\n' ' ')"
[ -z "$_unpinned" ] \
  && _gated "and no tool is installed from a floating 'latest'" 0 \
  || { echo "   floating installs:$_unpinned"; \
       check "and no tool is installed from a floating 'latest'" 1; }

# ---- the guard on an unset input, which review asked for and nothing pinned
_mat_guard=""
for _j in pr deploy; do
  has "$(_job_runs "$_j")" "INPUT_YAML is unset" || _mat_guard="$_mat_guard $_j"
done
[ -z "$_mat_guard" ] \
  && check "and each job refuses to proceed when INPUT_YAML is unset" 0 \
  || { echo "   jobs with no unset-input guard:$_mat_guard"; \
       check "and each job refuses to proceed when INPUT_YAML is unset" 1; }

# ---- the saved plan must not be published ----------------------------------
# N-02's README says a saved plan holds resolved attribute values and is
# gitignored for that reason; uploading it as an artifact hands it to anyone
# with repo read access, and nothing consumes it (deploy re-plans).
# PATTERN WITNESS (R-65). Nothing can make the tool EMIT this string -- it is
# the text the tool must never print -- so a disappearance assertion over it
# can only rot one way: a typo in its own pattern, after which it passes
# forever. The sample below is a literal of the forbidden text, and the SAME
# bound pattern must still match it. Bind once, read twice: mistype the
# pattern and this reddens.
P_UPLOAD='upload-artifact'
SAMPLE_UPLOAD='      - uses: actions/upload-artifact@v4'
grep -q "$P_UPLOAD" <<< "$SAMPLE_UPLOAD" \
  && check "the artifact-upload pattern still matches a real upload step, so the check below can fail" 0 \
  || check "the artifact-upload pattern still matches a real upload step, so the check below can fail" 1
grep -q "$P_UPLOAD" <<< "$CI_CODE" \
  && { echo "   the workflow publishes an artifact"; \
       check "no saved plan is published as a downloadable artifact" 1; } \
  || _gated "no saved plan is published as a downloadable artifact" 0

# =============================================================================
# CASE 6 — M-12's "runs in CI" clause, and how it is activated.
# =============================================================================
# M-12's Acceptance is "both tasks run locally + CI; fail on violation". The
# local half is proven by tests/test_m12_lint_policy.sh. This is the CI half:
# both tasks must appear as CI stages. `fail on violation` is a property of the
# tasks themselves and stays where it is already proven, locally.
for _t in lint policy; do
  grep -qxF "$_t" <<< "$CI_TASK_SEQ" \
    && check "M-12's '$_t' task runs in CI" 0 \
    || check "M-12's '$_t' task runs in CI" 1
done
# The workflow does not live where GitHub reads workflows from, so the README
# must say how to activate it or it is decoration.
README="$(cat README.md 2>/dev/null)"
has "$README" ".github/workflows" \
  && check "and the README says where to place it for GitHub to run it" 0 \
  || check "and the README says where to place it for GitHub to run it" 1

# ACTIVATION IS FOUR STEPS, and the other three were undocumented while the
# workflow read as ready. Each is asserted because each is load-bearing: the
# copy alone yields a pipeline that applies unattended, on an unprotected
# branch, with an input that makes `task up` fail.
has "$README" "required reviewers" \
  && check "and that the environment needs required reviewers (the real gate)" 0 \
  || check "and that the environment needs required reviewers (the real gate)" 1
has "$README" "humanInteraction: false" \
  && check "and that the CI input must set humanInteraction: false (U6/U7)" 0 \
  || check "and that the CI input must set humanInteraction: false (U6/U7)" 1
# TWO ASSERTIONS, NOT ONE DISJUNCTION (R-70). This was
# `has "read-only token" || has "Fork pull requests" && check 0 || check 1`.
# MEASURED before changing it: that chain is CORRECT with this suite's `check`,
# which returns 0 on BOTH branches, so all three input combinations behave as
# intended -- the defect was never the semantics, it was VISIBILITY, since a
# leading disjunction leaves the verdict unattributable to either operand and
# negative_only.py classified neither string.
#
# THE FIRST REWRITE MADE IT ONE ALTERNATION AND CALLED THE BRANCHES
# INTERCHANGEABLE. THEY ARE NOT, and the round-1 review of R-70 showed why:
# README.md states the CLAIM and its MECHANISM in two different sentences --
# "Fork pull requests cannot pass the PR gate." and, next line, "receives a
# read-only token, so `id-token: write` is not granted". An alternation over
# the two passes when only the mechanism survives, so the assertion NAMED for
# the claim would not require the README to make it. That is cover.
#
# The mistake behind it is worth naming: a single-branch mutation staying GREEN
# proves only that the OTHER branch matches something. It does not prove the
# branches say the same thing. Two bound patterns and two checks assert both,
# and each is read by the gate on its own.
P_M11_FORK_LIMIT='Fork pull requests cannot pass'
P_M11_FORK_WHY='read-only token'
grep -qE "$P_M11_FORK_LIMIT" <<< "$README" \
  && check "and that fork PRs cannot pass the gate (platform limit)" 0 \
  || check "and that fork PRs cannot pass the gate (platform limit)" 1
grep -qE "$P_M11_FORK_WHY" <<< "$README" \
  && check "and WHY: the README says a fork receives a read-only token" 0 \
  || check "and WHY: the README says a fork receives a read-only token" 1
# The workflow's own comment must not claim the `environment:` line is the
# approval mechanism — it said exactly that, and it is false: gating comes
# from the environment's protection rules.
# PATTERN WITNESS (R-65). Nothing can make the tool EMIT this string -- it is
# the text the tool must never print -- so a disappearance assertion over it
# can only rot one way: a typo in its own pattern, after which it passes
# forever. The sample below is a literal of the forbidden text, and the SAME
# bound pattern must still match it. Bind once, read twice: mistype the
# pattern and this reddens.
P_ENV_CLAIM='environment.*mechanism that makes a job wait'
SAMPLE_ENV_CLAIM='    # environment: is the mechanism that makes a job wait for approval'
grep -qE "$P_ENV_CLAIM" <<< "$SAMPLE_ENV_CLAIM" \
  && check "the false-claim pattern still matches the sentence it forbids, so the check below can fail" 0 \
  || check "the false-claim pattern still matches the sentence it forbids, so the check below can fail" 1
grep -qE "$P_ENV_CLAIM" <<< "$CI" \
  && { echo "   the workflow still claims the environment: line gates"; \
       check "and the workflow does not claim that line is the gate" 1; } \
  || _gated "and the workflow does not claim that line is the gate" 0

echo
echo "test_m11_ci: $pass passed, $fail failed"
[ "$fail" -eq 0 ] || exit 1
