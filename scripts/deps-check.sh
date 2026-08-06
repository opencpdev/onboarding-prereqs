#!/usr/bin/env bash
# =============================================================================
# deps-check.sh — fast current-vs-latest table for the tools pinned in
# .devcontainer/Dockerfile. Reads the `# renovate:` annotation above each ARG
# to know each tool's upstream, then queries GitHub Releases / go.dev.
#
# Covers datasources: github-releases, golang-version. Other datasources
# (node-version, npm — i.e. node/renovate themselves) are left to
# `deps-check-full.sh` (Renovate). Needs only curl + jq (both in the dev image).
# Optional: export GITHUB_TOKEN to raise the GitHub API rate limit.
#
# Usage: bash scripts/deps-check.sh [path/to/Dockerfile]
# =============================================================================
set -euo pipefail
DOCKERFILE="${1:-.devcontainer/Dockerfile}"

CURL=(curl -fsSL)
[ -n "${GITHUB_TOKEN:-}" ] && CURL+=(-H "Authorization: Bearer ${GITHUB_TOKEN}")

latest_github() { # $1 = owner/repo
  "${CURL[@]}" "https://api.github.com/repos/$1/releases/latest" 2>/dev/null \
    | jq -r '.tag_name // empty' | sed 's/^v//'
}
latest_go() {
  curl -fsSL "https://go.dev/dl/?mode=json" 2>/dev/null \
    | jq -r '[.[] | select(.stable==true)][0].version // empty' | sed 's/^go//'
}

printf "%-14s %-14s %-14s %-11s\n" TOOL CURRENT LATEST STATUS
printf "%-14s %-14s %-14s %-11s\n" "------------" "------------" "------------" "----------"

ds="" ; dep=""
updates=0
while IFS= read -r line; do
  if [[ "$line" =~ ^#[[:space:]]*renovate:[[:space:]]*datasource=([^[:space:]]+)[[:space:]]+depName=([^[:space:]]+) ]]; then
    ds="${BASH_REMATCH[1]}" ; dep="${BASH_REMATCH[2]}" ; continue
  fi
  if [[ "$line" =~ ^ARG[[:space:]]+([A-Z0-9_]+_VERSION)=([^[:space:]]+) ]]; then
    arg="${BASH_REMATCH[1]}" ; cur="${BASH_REMATCH[2]}"
    tool="$(printf '%s' "$arg" | sed 's/_VERSION$//' | tr '[:upper:]' '[:lower:]')"
    case "$ds" in
      github-releases) latest="$(latest_github "$dep")" ;;
      golang-version)  latest="$(latest_go)" ;;
      *) ds="" ; dep="" ; continue ;;   # skip node-version/npm/etc — see deps-check-full
    esac
    ds="" ; dep=""
    if [ -z "${latest:-}" ]; then
      status="?"
    elif [ "$cur" = "$latest" ]; then
      status="up-to-date"
    else
      newest="$(printf '%s\n%s\n' "$cur" "$latest" | sort -V | tail -1)"
      if [ "$newest" = "$latest" ]; then status="UPDATE"; updates=$((updates+1)); else status="newer"; fi
    fi
    printf "%-14s %-14s %-14s %-11s\n" "$tool" "$cur" "${latest:-?}" "$status"
  fi
done < "$DOCKERFILE"

echo "----------------------------------------------------------------------"
[ "$updates" -eq 0 ] && echo "All pinned tools up to date." || echo "$updates update(s) available. Bump the ARG(s) in $DOCKERFILE, then rebuild."
