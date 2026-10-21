#!/usr/bin/env bash
# =============================================================================
# scripts/output.sh — the `output` task (M-08, PRD §10 U3, PRD §13).
#
# `terraform output -json` -> `scripts/report.sh` (D-03), which prints the JSON
# first and then an aligned table. This script is the wiring, the preconditions
# and the two things a naive wiring gets wrong.
#
# NOT A PIPELINE, and that is the point. `terraform output -json | report.sh`
# takes its exit status from report.sh, so a FAILED `terraform output` — no
# state, expired credentials — exits 0 having reported nothing. Measured at 0
# before this script existed. Both commands run separately and both statuses
# are checked. (`set -o pipefail` would fix the status but not the ordering
# problem below: the JSON has to be validated BEFORE the formatter sees it, so
# a non-JSON stdout is refused here rather than crashing jq mid-format.)
#
# THE JSON SECTION IS UNMASKED, BY DESIGN AND BY THE PRD. report.sh masks
# sensitive values in the TABLE but passes the JSON through verbatim, because
# `terraform output -json` does not mask either — the JSON section is a
# faithful pass-through, which is what makes it useful for scripting. That is
# the documented convention (D-03), not a defect. But it IS the section an
# operator copies into a ticket, so this task names the sensitive outputs
# up-front rather than letting them find out afterwards.
#
# THE NOTICE IS A WARNING, NOT A CONTROL: it warns a HUMAN AT A TERMINAL, and
# does nothing about PRD §13's protected-branch `up -> output` job, where no
# one reads it and the value lands in a retained CI log. M-08 recorded that
# gap and deferred the control to N-02 ("no plaintext secrets"); N-02
# implements it below as `OUTPUT_JSON`.
#
# WHY OPT-IN RATHER THAN DEFAULT. Masking the JSON by default would change
# D-03's contract and break the scriptability the pass-through exists for
# (`task output | jq ...`). Masking automatically when stdout is not a
# terminal was the other candidate and is WORSE: it makes the document depend
# on whether a pipe is attached, so the same command yields different data in
# a script than at a prompt — silently. So the mode is explicit, and PRD §13's
# CI job is the caller that must set it (recorded in the README's
# "Secrets and state" section, which M-11 has to honour when it writes the
# workflow).
#
# An unknown OUTPUT_JSON value is a FAILURE, not a fallback to raw. A typo
# (`OUTPUT_JSON=mask`) that silently degraded to the unmasked pass-through
# would be a security control that fails open, which is the one direction a
# control must never fail in.
#
# AN EMPTY OUTPUT SET IS A SUCCESS. A zero-resource deployment — every level
# `lifecycle.create:false`, or the terminal state after `decommission` — has no
# outputs, and PRD §13's protected-branch job runs `task up output` in exactly
# that state. M-07 hit the mirror image of this and briefly refused a
# legitimate empty plan; refusing an empty output set would break the same
# pipeline in the same way.
#
# READ-ONLY: this task never plans, applies, destroys or inits. It is the one
# task in the pipeline an operator can run without thinking about it.
#
# Usage: bash scripts/output.sh
# =============================================================================
set -uo pipefail

if [ "$#" -gt 0 ]; then
  echo "output: FAILED — this task takes no positional arguments, but got: $*" >&2
  echo "  it reports the CURRENT state's outputs; there is nothing to select." >&2
  exit 1
fi

_src_dir="${BASH_SOURCE[0]%/*}"
[ "$_src_dir" = "${BASH_SOURCE[0]}" ] && _src_dir="."
PROJECT_DIR="$(cd "$_src_dir/.." && pwd)" || {
  echo "output: cannot resolve the project directory from '${BASH_SOURCE[0]}'" >&2
  exit 2
}
cd "$PROJECT_DIR" || exit 2

# ---- the IaC binary ---------------------------------------------------------
IAC=""
if command -v terraform >/dev/null 2>&1; then IAC="terraform"
elif command -v tofu >/dev/null 2>&1; then IAC="tofu"
else
  echo "output: FAILED — neither terraform nor tofu is on PATH." >&2
  echo "  install terraform (https://developer.hashicorp.com/terraform/install)" >&2
  echo "  or tofu (https://opentofu.org/docs/intro/install/), then re-run." >&2
  exit 1
fi
echo "output: using $IAC ($(command -v "$IAC"))"

# ---- preconditions ----------------------------------------------------------
# Providers and the backend are initialised by DIFFERENT tasks, so `.terraform/`
# alone does not imply both: `task install` runs `init -backend=false` and
# leaves no `.terraform/terraform.tfstate`. Checked here so the failure names
# this repo's tasks rather than relaying terraform's, whose backend advice
# contradicts this repo's -backend-config-from-YAML flow (C-03/DL-T1).
if [ ! -d ".terraform" ]; then
  echo "output: FAILED — providers are not initialised (no .terraform/)." >&2
  echo "  run: task install   (providers from the committed lock)" >&2
  exit 1
fi
if [ ! -f ".terraform/terraform.tfstate" ]; then
  echo "output: FAILED — the backend is not initialised, so state cannot be" >&2
  echo "  read and there are no outputs to report." >&2
  echo "  run: task init      (backend settings from input.yaml)" >&2
  exit 1
fi

# The FORMATTER and its dependencies are checked here, where the operator can
# act on them. Without this, `report.sh` dies mid-format on a bare "jq: command
# not found" — after this task has already printed the JSON and implied success.
if [ ! -f "scripts/report.sh" ]; then
  echo "output: FAILED — scripts/report.sh is missing, so there is nothing" >&2
  echo "  to format the outputs with. It is Tracker D-03's deliverable." >&2
  exit 1
fi
for _bin in jq column; do
  if ! command -v "$_bin" >/dev/null 2>&1; then
    echo "output: FAILED — $_bin is not on PATH, and scripts/report.sh needs it" >&2
    echo "  to render the report. install $_bin, then re-run." >&2
    echo "  (task preflight checks for jq too.)" >&2
    exit 1
  fi
done

# ---- read the outputs -------------------------------------------------------
# Captured, not piped. stderr is NOT redirected: it flows to the operator, so a
# terraform error is visible without being able to corrupt the JSON — the same
# discipline scripts/up.sh arrived at after folding stderr into a document made
# it unparseable.
OUT_JSON="$("$IAC" output -json)"
OUT_RC=$?
if [ "$OUT_RC" -ne 0 ]; then
  echo "output: FAILED — '$IAC output -json' exited $OUT_RC (see above)." >&2
  echo "  if nothing has been applied yet, run: task plan && task up" >&2
  exit 1
fi

# VALIDATED BEFORE THE FORMATTER SEES IT. `terraform output -json` always emits
# a JSON OBJECT (possibly `{}`); anything else means the command did not do what
# this task assumes, and handing it to report.sh turns a clear failure into a
# confusing one inside jq.
# ROUND-18 FINDING 2's TWIN, CLOSED IN THE SAME TURN RATHER THAN FILED.
# `jq -e 'type == "object"'` evaluates PER DOCUMENT, so a concatenated
# stream passes it at rc 0; scripts/report.sh then rendered a FABRICATED
# report (real levels dropped, a level named `absent` invented). This guard
# exists precisely so report.sh never sees a document it cannot trust, so
# the same hole here would hand it the same stream. Count first.
# SCOPED TO *VALID* JSON ON PURPOSE. A non-JSON document makes `jq -s` fail
# and `_n` empty, and this guard then stands aside so the existing one below
# answers -- it owns that case and test_m08_output asserts its exact
# sentence ("did not produce a JSON object"), which is the diagnosis an
# operator needs for a stub that printed garbage. Firing here instead would
# have replaced a specific message with a vaguer one: a fix for one defect
# quietly degrading an unrelated guarantee, which is the shape this item has
# spent eight rounds finding.
_n="$(jq -s 'length' <<<"$OUT_JSON" 2>/dev/null || true)"
if [ -n "$_n" ] && [ "$_n" -ne 1 ]; then
  echo "output: FAILED — '$IAC output -json' produced $_n JSON documents, not one," >&2
  echo "  so there is nothing this task can safely format." >&2
  exit 1
fi
if ! jq -e 'type == "object"' <<<"$OUT_JSON" >/dev/null 2>&1; then
  echo "output: FAILED — '$IAC output -json' did not produce a JSON object," >&2
  echo "  so there is nothing this task can safely format." >&2
  exit 1
fi

# ---- the JSON masking mode (N-02, O-1) --------------------------------------
# `${VAR-default}`, NOT `${VAR:-default}`. The colon form treats a SET-BUT-EMPTY
# value as unset and substitutes `raw` — so `OUTPUT_JSON= task output` printed
# the unmasked document while the header claimed an unknown value is refused.
# That is the realistic CI shape, not a contrived one: a workflow writing
# `OUTPUT_JSON: ${{ vars.OUTPUT_JSON }}` with the variable unset sets it to the
# empty string. Measured (`OUTPUT_JSON= ` against the test fixture printed the
# sensitive value), and it is the one direction this control must never fail
# in. The empty case is now named explicitly rather than folded into `*`, so
# the message can say which mistake was made.
OUTPUT_JSON="${OUTPUT_JSON-raw}"
case "$OUTPUT_JSON" in
  raw|masked) : ;;
  "")
    echo "output: FAILED — OUTPUT_JSON is set but EMPTY." >&2
    echo "  Refusing rather than defaulting to the unmasked pass-through: an" >&2
    echo "  empty value usually means a CI variable that was never defined." >&2
    echo "  set OUTPUT_JSON=raw explicitly, or OUTPUT_JSON=masked for CI logs." >&2
    exit 1
    ;;
  *)
    echo "output: FAILED — OUTPUT_JSON must be 'raw' or 'masked', got '$OUTPUT_JSON'." >&2
    echo "  raw (the default) passes the JSON through verbatim, as D-03 specifies." >&2
    echo "  masked replaces every sensitive value with <sensitive>, for CI logs." >&2
    echo "  Refusing rather than assuming: a typo must not silently unmask." >&2
    exit 1
    ;;
esac

# ---- the sensitive-output notice -------------------------------------------
# Named BEFORE the report, so the operator reads it before scrolling past the
# JSON rather than after pasting it somewhere. Only when there is something to
# warn about: a notice that always fires is one that stops being read.
SENSITIVE="$(jq -r 'to_entries[] | select(.value.sensitive == true) | .key' \
             <<<"$OUT_JSON" 2>/dev/null)"
if [ -n "$SENSITIVE" ]; then
  # BRANCHED ON THE MODE. Unbranched, this notice asserted "the JSON section
  # below is UNMASKED" and "Treat the JSON section as secret material"
  # immediately before the masking ran — a false statement printed into the
  # very CI log the masking exists to protect, and the more dangerous
  # direction of wrong: it tells a reader the log is contaminated when it is
  # not, so a real leak elsewhere gets dismissed as this known one.
  if [ "$OUTPUT_JSON" = "masked" ]; then
    echo "output: NOTE — these outputs are sensitive, and OUTPUT_JSON=masked"
    echo "  so their values are replaced with <sensitive> in BOTH sections:"
  else
    echo "output: NOTE — the JSON section below is UNMASKED, and these outputs"
    echo "  are sensitive:"
  fi
  while IFS= read -r _name; do
    [ -n "$_name" ] && echo "    $_name"
  done <<<"$SENSITIVE"
  if [ "$OUTPUT_JSON" = "masked" ]; then
    echo "  Re-run without OUTPUT_JSON=masked if you need the real values."
  else
    echo "  The TABLE masks them; the JSON does not, because 'terraform output"
    echo "  -json' does not either and the JSON is a faithful pass-through (D-03)."
    echo "  Treat the JSON section as secret material."
    echo "  OUTPUT_JSON=masked replaces them in the JSON too (N-02)."
  fi
fi

# ---- mask, if asked ---------------------------------------------------------
# Applied to the document HANDED TO THE FORMATTER, because report.sh is what
# prints the JSON section. The table is already masked by report.sh itself, so
# this closes the JSON half and nothing else changes.
REPORT_JSON="$OUT_JSON"
if [ "$OUTPUT_JSON" = "masked" ]; then
  REPORT_JSON="$(jq '
    with_entries(if .value.sensitive == true
                 then .value.value = "<sensitive>"
                 else . end)' <<<"$OUT_JSON")"
  MASK_RC=$?
  if [ "$MASK_RC" -ne 0 ] || [ -z "$REPORT_JSON" ]; then
    echo "output: FAILED — could not mask the JSON (jq exited $MASK_RC)." >&2
    echo "  refusing to print the UNMASKED document after being asked to mask." >&2
    exit 1
  fi
  echo "output: OUTPUT_JSON=masked — sensitive values in the JSON section are"
  echo "  replaced with <sensitive>. The table masks them either way."
fi

# ---- report -----------------------------------------------------------------
bash scripts/report.sh <<<"$REPORT_JSON"
REPORT_RC=$?
if [ "$REPORT_RC" -ne 0 ]; then
  echo "output: FAILED — scripts/report.sh exited $REPORT_RC (see above)." >&2
  echo "  the outputs were read successfully; the formatter is what failed." >&2
  exit 1
fi

# `{}` is a real, ordinary state — not an error. report.sh prints "(no outputs)"
# for it; this line says WHY, which "(no outputs)" alone does not.
if [ "$(jq -r 'length' <<<"$OUT_JSON" 2>/dev/null)" = "0" ]; then
  echo
  echo "output: no outputs are defined in the current state. That is normal"
  echo "  before the first 'task up', and for a deployment whose levels are"
  echo "  all lifecycle.create:false."
fi
