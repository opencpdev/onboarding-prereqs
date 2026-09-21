#!/usr/bin/env bash
# =============================================================================
# Dispatcher: run one of the REPO-ROOT hook scripts from a TRACK-LEVEL session.
#
# WHY THIS EXISTS. Claude Code loads hook settings from the directory the
# session was started in. This track is three levels below the repo root, so a
# session started here never sees `onboarding-prereqs/.claude/settings.json`
# and reported "0 hooks configured" while a session started at the root
# reported 3. Copying the hook scripts down here would create a second copy to
# drift; pointing at the originals keeps ONE implementation.
#
# It also keeps the two-track isolation intact: this track gets a `.claude/`
# of its own (so its own CLAUDE.md still loads, and the Pulumi track is
# untouched) while the hook LOGIC stays repo-wide.
#
# HOW THE ROOT IS FOUND: `git rev-parse --show-toplevel`, the idiom this repo
# already uses in its Taskfile, so the depth is discovered rather than
# hardcoded. If git cannot answer, this exits 0 — see below.
#
# FAILS OPEN, ON PURPOSE. A missing target, a missing argument or a
# non-git checkout all exit 0 rather than erroring. A dispatcher that fails
# closed would break EVERY prompt and tool call in the session; the cost of a
# silent no-op is one un-run hook, and `/hooks` plus each hook's own
# observable effect is how you check that they really ran. Same asymmetry as
# `no-process-polling.sh`: a guard that can wedge the session is worse than a
# guard that can be absent.
#
# Self-test: `.claude/hooks/run-root-hook.sh --selftest`
# =============================================================================
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)" || exit 0
root="$(git -C "$here" rev-parse --show-toplevel 2>/dev/null)" || exit 0
[ -n "${root:-}" ] || exit 0

if [ "${1:-}" = "--selftest" ]; then
  fail=0
  printf 'run-root-hook selftest\n'
  printf '  repo root resolved: %s\n' "$root"
  for h in inject-rules.sh enforce-memory.sh no-process-polling.sh \
           ledger.sh inject-state.sh check-claims.sh; do
    if [ -x "$root/.claude/hooks/$h" ]; then
      printf '  %-26s FOUND and executable\n' "$h"
    else
      printf '  %-26s MISSING or not executable  <-- hook would be a no-op\n' "$h"; fail=1
    fi
  done
  # a bogus name and a missing argument must both be silent no-ops, not errors
  "$0" definitely-not-a-hook.sh </dev/null >/dev/null 2>&1
  [ "$?" -eq 0 ] && printf '  bogus target               exits 0 (fails open)\n' \
                 || { printf '  bogus target               NON-ZERO <-- would break the session\n'; fail=1; }
  "$0" </dev/null >/dev/null 2>&1
  [ "$?" -eq 0 ] && printf '  no argument                exits 0 (fails open)\n' \
                 || { printf '  no argument                NON-ZERO <-- would break the session\n'; fail=1; }
  [ "$fail" -eq 0 ] && printf 'run-root-hook selftest: OK\n' || printf 'run-root-hook selftest: PROBLEMS ABOVE\n'
  exit "$fail"
fi

target="$root/.claude/hooks/${1:-}"
[ -n "${1:-}" ] || exit 0
[ -x "$target" ] || exit 0
exec "$target"
