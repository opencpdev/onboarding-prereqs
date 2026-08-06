#!/usr/bin/env bash
# =============================================================================
# deps-check-full.sh — authoritative, ALL-ECOSYSTEM current-vs-latest report
# via the Renovate CLI run locally (no PRs, no git host). Covers the Dockerfile
# ARG pins (via renovate.json customManager) PLUS the debian base image,
# pre-commit hook revs, and (once present) pip / go.mod / terraform providers.
#
# HOW: Renovate's file report is only a summary — the per-dependency
# current/latest data lives in its DEBUG logs. So we run with JSON debug logs
# and extract every {depName, currentValue, updates[]} object from them.
#
# Heavier than deps-check.sh (Node + Renovate + network). On-demand / CI only —
# NOT a per-commit hook.
#
# Usage: bash scripts/deps-check-full.sh
# Env:   GITHUB_TOKEN (recommended — raises GitHub rate limits for lookups)
# =============================================================================
set -uo pipefail
LOG="${RENOVATE_LOG:-/tmp/renovate.jsonl}"
export LOG_LEVEL=debug
export LOG_FORMAT=json
export RENOVATE_CONFIG_FILE="${RENOVATE_CONFIG_FILE:-renovate.json}"
# Renovate reads GITHUB_COM_TOKEN for github.com datasource lookups.
[ -n "${GITHUB_TOKEN:-}" ] && export GITHUB_COM_TOKEN="${GITHUB_TOKEN}"

# Renovate's `local` platform scans git-TRACKED files only (via `git ls-files`).
# Untracked/new files are invisible to it — so warn if our key file isn't tracked.
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  if ! git ls-files --error-unmatch .devcontainer/Dockerfile >/dev/null 2>&1; then
    echo "WARNING: .devcontainer/Dockerfile is NOT git-tracked."
    echo "         Renovate's local platform only scans git-tracked files, so the report"
    echo "         will be empty. Fix: 'git add' (stage) or commit the files, then re-run."
    echo
  fi
fi

echo "Running Renovate locally (dry-run, no PRs). Querying upstream feeds — may take a minute..."
# --onboarding=false + --require-config=optional keep the "local" platform from
# trying to create an onboarding branch / fetch org presets (which it can't).
renovate \
  --platform=local \
  --onboarding=false \
  --require-config=optional \
  --dry-run=lookup \
  > "$LOG" 2>&1 || true

echo
echo "Dependency report (current -> latest):"
# Walk every JSON log record (one per line) and pull out dep objects that carry
# both depName and currentValue. `fromjson? // empty` drops any non-JSON lines.
rows="$(jq -Rrs '
  split("\n") | map(fromjson? // empty)
  | [ .[] | .. | objects | select((.depName? // null) != null and (.currentValue? // null) != null) ]
  | unique_by((.depName|tostring) + "@" + (.currentValue|tostring))
  | (["PACKAGE","CURRENT","LATEST/UPDATE","SOURCE"] | @tsv),
    (.[] | [
        .depName,
        .currentValue,
        (((.updates // []) | map(.newVersion // .newValue) | map(select(. != null)) | last) // "up-to-date"),
        (.datasource // .depType // "-")
      ] | @tsv)
' "$LOG" 2>/dev/null)"

if [ -n "$rows" ] && [ "$(printf '%s\n' "$rows" | wc -l)" -gt 1 ]; then
  printf '%s\n' "$rows" | awk -F'\t' '{printf "%-42s %-16s %-16s %-18s\n", $1, $2, $3, $4}'
else
  echo "(no dependencies parsed from the Renovate log at: $LOG)"
  echo "===== DIAGNOSTICS (paste this whole block back) ====="
  echo "log lines            : $(wc -l < "$LOG" 2>/dev/null | tr -d ' ')"
  echo "first non-empty line : $(grep -m1 . "$LOG" 2>/dev/null | cut -c1-160)"
  echo "  ^ starts with '{' => JSON logs; anything else => LOG_FORMAT=json not honored"
  echo "json-parseable lines : $(jq -Rrs 'split("\n")|map(fromjson? // empty)|length' "$LOG" 2>/dev/null)"
  echo "objects w/ depName   : $(jq -Rrs 'split("\n")|map(fromjson? // empty)|[.[]|..|objects|select(.depName?)]|length' "$LOG" 2>/dev/null)"
  echo "objects w/ currentValue: $(jq -Rrs 'split("\n")|map(fromjson? // empty)|[.[]|..|objects|select(.currentValue?)]|length' "$LOG" 2>/dev/null)"
  echo "-- distinct log msgs (tail 40) --"
  jq -Rrs 'split("\n")|map(fromjson? // empty)|[.[].msg // empty]|unique|.[]' "$LOG" 2>/dev/null | tail -40
  echo "-- first object that has depName (if any) --"
  jq -Rrs 'split("\n")|map(fromjson? // empty)|[.[]|..|objects|select(.depName?)][0]' "$LOG" 2>/dev/null
  echo "===== END DIAGNOSTICS ====="
fi
