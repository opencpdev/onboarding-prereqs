#!/usr/bin/env bash
# =============================================================================
# scripts/preflight.sh — dependency preflight (M-01, PRD §10 U4, DL-13).
#
# U4: "verifies `terraform` (or `tofu`), `az` (logged in, subscription set),
# `jq`/`yq`, and provider init; prints an install/status report (JSON + table).
# Missing tools fail fast with guidance."
#
# TWO DESIGN RULES, and they are not stylistic — the missing-tool cases in
# tests/test_preflight.sh cannot exist without them:
#   1. Detect every tool with `command -v` BEFORE using it. A dependency
#      checker that needs `jq` in order to report that `jq` is missing is
#      useless exactly when it matters.
#   2. Format the JSON and the table with bash builtins only. No `jq`, no
#      `column`, no `sed`/`awk`. Same reason: this script must produce a
#      well-formed report on a machine where none of those exist.
# `yq` is the one exception, and it is guarded: it is used ONLY to read
# config.subscriptionId, and only after `command -v yq` succeeds. When yq is
# absent the subscription check degrades to `skipped` rather than crashing.
#
# Output order is JSON first, then the table, matching scripts/report.sh's
# convention (D-03) so operators see one shape across the pipeline.
#
# Exit status: 0 when no check is `missing` or `failed` — note that `warn` AND
# `skipped` both exit 0; 1 when any check is `missing` or `failed`; 2 when the
# script cannot resolve its own project directory, which is a bug in the script
# rather than a dependency problem and so must not masquerade as either.
# `warn` never fails the run: provider-init is a warn because the fix is
# `task init`, the pipeline's very next step, so failing would block the command
# that fixes it.
#
# Usage: bash scripts/preflight.sh [inputs/input.example.yaml]
# =============================================================================
set -uo pipefail

INPUT="${1:-inputs/input.example.yaml}"
# `${BASH_SOURCE[0]%/*}` and not `dirname`: dirname is an EXTERNAL command, and
# rule 2 above forbids those. The first draft of this line used dirname and the
# stub-only PATH in tests/test_preflight.sh caught it immediately
# ("dirname: command not found") — which is the test earning its design.
#
# The `= "$BASH_SOURCE"` guard is not decoration: `%/*` strips nothing when the
# invocation has NO slash (`bash preflight.sh` from inside scripts/), so the
# first version of this line ran `cd preflight.sh/..`, printed "Not a directory"
# to stderr, left PROJECT_DIR empty and then reported provider-init `warn`
# FALSELY — silently, because a warn never fails the run. And `cd` is checked:
# an unresolvable script dir is a bug in this script, not a dependency problem,
# so it must be loud rather than degrade into a misleading check row.
_src_dir="${BASH_SOURCE[0]%/*}"
[ "$_src_dir" = "${BASH_SOURCE[0]}" ] && _src_dir="."
PROJECT_DIR="$(cd "$_src_dir/.." && pwd)" || {
  echo "preflight: cannot resolve the project directory from '${BASH_SOURCE[0]}'" >&2
  exit 2
}

# ---- check accumulator (parallel arrays: bash 3 compatible) -----------------
NAMES=(); STATUSES=(); DETAILS=(); GUIDANCES=()
add() { NAMES+=("$1"); STATUSES+=("$2"); DETAILS+=("$3"); GUIDANCES+=("$4"); }

# ---- 1. the IaC binary: terraform OR tofu ----------------------------------
# Either satisfies U4. This track is kept OpenTofu-compatible (CLAUDE.md hard
# rule), so a tofu-only machine is a supported configuration, not a fallback.
IAC=""
if command -v terraform >/dev/null 2>&1; then IAC="terraform"
elif command -v tofu >/dev/null 2>&1; then IAC="tofu"
fi
if [ -n "$IAC" ]; then
  add "iac" "ok" "$IAC found at $(command -v "$IAC")" "-"
else
  add "iac" "missing" "neither terraform nor tofu on PATH" \
      "install terraform (https://developer.hashicorp.com/terraform/install) or tofu (https://opentofu.org/docs/intro/install/)"
fi

# ---- 2. az CLI --------------------------------------------------------------
AZ_PRESENT=0
if command -v az >/dev/null 2>&1; then
  AZ_PRESENT=1
  add "az" "ok" "az found at $(command -v az)" "-"
else
  add "az" "missing" "az not on PATH" \
      "install the Azure CLI: https://learn.microsoft.com/cli/azure/install-azure-cli"
fi

# ---- 3. jq ------------------------------------------------------------------
if command -v jq >/dev/null 2>&1; then
  add "jq" "ok" "jq found at $(command -v jq)" "-"
else
  add "jq" "missing" "jq not on PATH" "install jq: https://jqlang.github.io/jq/download/ (apt install jq)"
fi

# ---- 4. yq ------------------------------------------------------------------
YQ_PRESENT=0
if command -v yq >/dev/null 2>&1; then
  YQ_PRESENT=1
  add "yq" "ok" "yq found at $(command -v yq)" "-"
else
  add "yq" "missing" "yq not on PATH" \
      "install yq (mikefarah/yq): https://github.com/mikefarah/yq#install (snap install yq)"
fi

# ---- 4a. read the config ONCE, before anything reports on it ---------------
# Order matters and it bit me: the `input` row below reports on parseability,
# so the probe must run BEFORE it. The first version computed INPUT_PARSES down
# in section 5 and referenced it in 4b, which under `set -u` killed the script
# outright — 33 of 53 assertions failed at once, which is at least a loud
# failure rather than a silent one.
WANT_SUB=""
SUB_IS_PLACEHOLDER=0
INPUT_PARSES=1
if [ "$YQ_PRESENT" -eq 1 ] && [ -f "$INPUT" ]; then
  # Parseability is probed SEPARATELY from the key lookup. The first version ran
  # the lookup with `2>/dev/null || true`, which collapsed every yq failure —
  # malformed YAML, an unreadable file, an absent key — into the single "key
  # absent" arm. Measured consequence: a config that does not parse reported
  # `subscription skipped`, verdict `ok: true`, exit 0, and told the operator to
  # "set config.subscriptionId", which was already set. A green preflight then
  # preceded a failing `terraform validate` — precisely what U4 exists to
  # prevent.
  yq -e '.' "$INPUT" >/dev/null 2>&1 || INPUT_PARSES=0
  if [ "$INPUT_PARSES" -eq 1 ]; then
    WANT_SUB="$(yq -r '.config.subscriptionId' "$INPUT" 2>/dev/null || true)"
    [ "$WANT_SUB" = "null" ] && WANT_SUB=""
  fi
  # Detected HERE, in the check phase, and not down at the export block: a row
  # added after the report has been printed never appears in it, and flipping the
  # verdict there would leave the JSON saying `ok: true` beside a non-zero exit.
  # That is exactly what the first version of this fix did.
  case "$WANT_SUB" in "<"*">") SUB_IS_PLACEHOLDER=1 ;; esac
fi

# ---- 4b. the input file itself ----------------------------------------------
# There was NO check for this, and its absence made U4's "subscription set"
# verification silently skippable: with yq installed and a mistyped path, the
# subscription row degraded to `skipped`, the verdict stayed `ok: true` and the
# run exited 0 — while the guidance told the operator to "install yq", which was
# already installed. A typo in the path bypassed the check and reported success.
if [ ! -f "$INPUT" ]; then
  add "input" "missing" "config file $INPUT does not exist" \
      "pass the right path: task preflight INPUT=inputs/input.example.yaml"
elif [ "$YQ_PRESENT" -eq 1 ] && [ "$INPUT_PARSES" -eq 0 ]; then
  # FAILED, not skipped: an unparseable config cannot be validated at all, and
  # letting it through green is how a passing preflight came to precede a
  # failing `terraform validate`.
  add "input" "failed" "config file $INPUT exists but is not parseable YAML (or is unreadable)" \
      "fix the YAML (yamllint $INPUT) or the file permissions"
else
  add "input" "ok" "config file $INPUT found" "-"
fi

# ---- 5. subscription: logged in AND set to config.subscriptionId ------------
# Asked of az as a projected field (`--query id -o tsv`) rather than parsed out
# of JSON, so this check never needs jq.
if [ "$AZ_PRESENT" -eq 0 ]; then
  add "subscription" "skipped" "cannot check without az" "install az first"
else
  ACTIVE_SUB="$(az account show --query id --output tsv 2>/dev/null || true)"
  if [ -z "$ACTIVE_SUB" ]; then
    # U4 names "logged in" and "subscription set" as SEPARATE conditions, so they
    # get separate remedies. The first version reported every empty
    # `az account show` as "not logged in" and told the operator to run
    # `az login` — the wrong remedy for a principal that IS logged in but has no
    # DEFAULT subscription, where the fix is `az account set`.
    if az account list --output tsv >/dev/null 2>&1 && [ -n "$(az account list --query '[0].id' --output tsv 2>/dev/null || true)" ]; then
      add "subscription" "failed" "az is logged in but no default subscription is set" \
          "run: az account set --subscription ${WANT_SUB:-<subscription-id>}"
    else
      add "subscription" "failed" "az is not logged in (az account show returned nothing)" \
          "run: az login"
    fi
  elif [ -z "$WANT_SUB" ]; then
    # Guidance branched on the ACTUAL cause. The first version emitted one
    # message — "install yq and re-run" — for three different causes, and it was
    # actively wrong for two of them (yq present but the file missing, or the key
    # absent), telling the operator to install something they already had.
    if [ "$YQ_PRESENT" -eq 0 ]; then
      add "subscription" "skipped" "active=$ACTIVE_SUB; cannot read config.subscriptionId without yq" \
          "install yq (see the yq row) and re-run"
    elif [ ! -f "$INPUT" ]; then
      add "subscription" "skipped" "active=$ACTIVE_SUB; cannot read config.subscriptionId — $INPUT does not exist" \
          "pass the right input path (see the input row)"
    elif [ "$INPUT_PARSES" -eq 0 ]; then
      add "subscription" "skipped" "active=$ACTIVE_SUB; cannot read config.subscriptionId — $INPUT does not parse" \
          "fix the YAML (see the input row)"
    else
      # FAILED, not skipped. `config.subscriptionId` is REQUIRED —
      # inputs/schema.cue:110 types it `string` with no default, and
      # validation.tf's first precondition requires it — so its absence is a
      # config error, not something to shrug at with exit 0.
      add "subscription" "failed" "active=$ACTIVE_SUB; config.subscriptionId is absent from $INPUT (it is REQUIRED — inputs/schema.cue)" \
          "set config.subscriptionId in $INPUT"
    fi
  elif [ "$ACTIVE_SUB" != "$WANT_SUB" ]; then
    add "subscription" "failed" "active=$ACTIVE_SUB but config.subscriptionId=$WANT_SUB" \
        "run: az account set --subscription $WANT_SUB"
  else
    add "subscription" "ok" "active subscription matches config.subscriptionId ($ACTIVE_SUB)" "-"
  fi
fi

# ---- 5b. the configured id must be a real id, not the shipped placeholder ---
# `inputs/input.example.yaml` and `input.minimal.yaml` both ship
# `subscriptionId: "<your-subscription-id>"`. Left unreported, that value flows
# into the ARM_SUBSCRIPTION_ID line below and produces a command the operator
# cannot run (see the note there).
if [ "$SUB_IS_PLACEHOLDER" -eq 1 ]; then
  add "subscription-id" "failed" "config.subscriptionId is still the placeholder $WANT_SUB" \
      "set config.subscriptionId in $INPUT to a real subscription id"
fi

# ---- 6. provider init -------------------------------------------------------
# A WARN, never a failure: the remedy is `task init`, which is the pipeline's
# very next step (PRD §13), so failing here would block the operator from the
# command that fixes it.
# `.terraform/` ONLY. The first version also accepted `.terraform.lock.hcl`, which
# made this check DEAD: that file is deliberately git-TRACKED (`.gitignore`'s
# `!.terraform.lock.hcl`, per the CLAUDE.md hard rule "commit
# `.terraform.lock.hcl`"), so it exists on every fresh clone and the row reported
# `ok` — with the detail "(.terraform present)" — before `init` had ever run. The
# lock file proves a provider PIN, not an INIT. Review caught it.
if [ -d "$PROJECT_DIR/.terraform" ]; then
  add "provider-init" "ok" "providers initialised (.terraform/ present)" "-"
else
  add "provider-init" "warn" "providers not initialised yet (no .terraform/ — note .terraform.lock.hcl is committed and does NOT imply init)" "run: task init"
fi

# ---- verdict ----------------------------------------------------------------
OK="true"; EXIT=0
for s in "${STATUSES[@]}"; do
  case "$s" in missing|failed) OK="false"; EXIT=1 ;; esac
done

# ---- JSON section, first (printf only) --------------------------------------
# Values are shell-controlled (tool paths, ids, our own guidance strings), so
# escaping is limited to the double quotes and backslashes that could appear in
# a path — deliberately minimal rather than a general-purpose JSON encoder.
# Escapes backslash and quote, AND the C0 controls that real inputs actually
# produce: `yq` emits a MULTI-LINE value for a sequence, a block scalar or a
# multi-doc file, and a raw newline or tab inside a JSON string is invalid —
# `jq .` rejects it with "control characters from U+0000 through U+001F must be
# escaped". Review found this by feeding `subscriptionId: [a, b]`. Remaining C0
# characters ARE now stripped — an earlier version of this comment claimed they
# were "dropped" while nothing dropped them, so `subscriptionId: "a\fb"` still
# produced JSON that `jq` rejected. Stripping (rather than \u-encoding) keeps
# this builtins-only, and no path or Azure id can legitimately contain them.
esc() {
  local s="${1//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"
  s="${s//$'\r'/\\r}"
  s="${s//$'\t'/\\t}"
  s="${s//[$'\x01'-$'\x08'$'\x0b'$'\x0c'$'\x0e'-$'\x1f']/}"
  printf '%s' "$s"
}
printf '{\n  "preflight": {\n    "ok": %s,\n    "input": "%s",\n    "checks": [\n' "$OK" "$(esc "$INPUT")"
for i in "${!NAMES[@]}"; do
  printf '      { "name": "%s", "status": "%s", "detail": "%s", "guidance": "%s" }' \
    "$(esc "${NAMES[$i]}")" "$(esc "${STATUSES[$i]}")" "$(esc "${DETAILS[$i]}")" "$(esc "${GUIDANCES[$i]}")"
  if [ "$i" -lt $(( ${#NAMES[@]} - 1 )) ]; then printf ',\n'; else printf '\n'; fi
done
printf '    ]\n  }\n}\n'

echo

# ---- table section (aligned with printf; no `column` dependency) ------------
w_name=4; w_status=6
for i in "${!NAMES[@]}"; do
  [ "${#NAMES[$i]}" -gt "$w_name" ] && w_name="${#NAMES[$i]}"
  [ "${#STATUSES[$i]}" -gt "$w_status" ] && w_status="${#STATUSES[$i]}"
done
printf "%-${w_name}s  %-${w_status}s  %s\n" "NAME" "STATUS" "DETAIL / GUIDANCE"
for i in "${!NAMES[@]}"; do
  line="${DETAILS[$i]}"
  case "${STATUSES[$i]}" in
    missing|failed|warn|skipped) [ "${GUIDANCES[$i]}" != "-" ] && line="$line -> ${GUIDANCES[$i]}" ;;
  esac
  printf "%-${w_name}s  %-${w_status}s  %s\n" "${NAMES[$i]}" "${STATUSES[$i]}" "$line"
done

# ---- the subscription env var (PRD §16 (PRD.md:357)) ------------------------------------
# PRD §16 (PRD.md:357) says config.subscriptionId reaches the provider via
# ARM_SUBSCRIPTION_ID "exported by preflight". A child process CANNOT mutate
# its parent's environment, so this prints the assignment instead of pretending
# to export it — stated plainly because the alternative is a line of code that
# looks like it works and silently does not. Consume it with:
#   eval "$(bash scripts/preflight.sh <input> | grep '^export ARM_SUBSCRIPTION_ID=')"
# %q, not %s, and the placeholder is refused. The first version printed the value
# RAW, which review measured to be broken on the shipped default config and
# unsafe in general:
#   - `inputs/input.example.yaml` ships `subscriptionId: "<your-subscription-id>"`,
#     so the emitted line was `export ARM_SUBSCRIPTION_ID=<your-subscription-id>`
#     and the very idiom documented above died with
#     "parse error near `>'" — leaving ARM_SUBSCRIPTION_ID unset. A documented
#     command that cannot run is worse than none.
#   - a value like `aaa; echo pwned` executed under that eval. %q quotes it.
# The placeholder is now reported rather than exported, because emitting an
# export line for a value that is obviously unset is a trap either way.
if [ -n "$WANT_SUB" ] && [ "$SUB_IS_PLACEHOLDER" -eq 0 ]; then
  echo
  printf 'export ARM_SUBSCRIPTION_ID=%q\n' "$WANT_SUB"
fi

if [ "$EXIT" -ne 0 ]; then
  echo
  echo "preflight FAILED — resolve the rows above marked 'missing' or 'failed', then re-run." >&2
fi
exit "$EXIT"
