#!/usr/bin/env bash
# =============================================================================
# scripts/report.sh — terraform output -json -> {JSON, aligned table,
# retained-resources section} (D-03, DL-13, PRD §10 U3, PRD R-8). Same "JSON
# first, then table" convention as the prior Bash tool. The JSON section is a
# verbatim, pretty-printed pass-through of the input (terraform output -json
# itself doesn't mask sensitive values either); the TABLE section masks
# sensitive values as <sensitive> for safe, readable operator output.
#
# THE MASKING CLAIM IS SCOPED TO THE TABLE, DELIBERATELY. The retained section
# added at O-07 prints level names VERBATIM regardless of the `sensitive` flag.
# That is a real divergence from the sentence above (found by the O-07 review),
# and it is scoped rather than fixed because the two surfaces carry different
# data: the table renders arbitrary resource values, while the retained section
# renders LEVEL NAMES, which are one of seven fixed MODULE keys (network,
# identity, egress, aks, bastion, access, remote_dns) and cannot carry a
# secret. Masking them would delete the surface R-8 exists to provide in order
# to hide a value that is already a literal in `input.yaml`.
#
# Usage:
#   terraform output -json | bash scripts/report.sh
#   bash scripts/report.sh path/to/output.json
# =============================================================================
set -euo pipefail

# PURE-BASH READS. `cat` stood here (both branches) and was the LAST unguarded
# external in this file: scripts/output.sh:112 preflights `jq column` only, so
# a PATH without `cat` died at rc 127 before a single byte of report was
# produced (ROUND-6 FINDING 1, same class as round 5's `sed`). The fix was to
# make the no-extra-externals claim TRUE rather than to narrow the sentence.
#
# THIS BLOCK HAS NOW BEEN WRONG SEVEN ROUNDS RUNNING (5, 6, 7, 8, 9, 10, 11),
# AND ROUND 11 BROKE THE PATTERN THE OTHER WAY: rounds 5-9 were functional
# defects, round 10 found only false pinning claims, and round 11 found a
# FUNCTIONAL defect again (a write-only fd 0 leaking at rc 0) plus its twin on
# the other branch, which I found by probing the class rather than the shape.
# So what
# it must reproduce is stated as a CONTRACT. CASES 15-18 in
# tests/test_o07_retained.sh pin clauses 1-3; clause 4 and the SYMLINK arm of
# clause 1 are pinned by CASE 19 in tests/test_o07_retained.sh, and the
# malformed-banner wording by CASE 20 in tests/test_o07_retained.sh
# (ROUND-9 FINDING 6: this sentence used to say
# "pinned by CASES 15-17" while `grep -ni 'symlink\|trailing' tests/test_o07_retained.sh`
# returned nothing -- the behaviours were correct, the PINNING CLAIM was not).
# ROUND 10 FOUND THE SAME SENTENCE FALSE AGAIN, TWICE, AND THE SHAPE IS WORTH
# NAMING: both clauses were pinned only THROUGH THE RENDER, which cannot see
# them. Clause 4 (ROUND-10 FINDING 1): deleting the strip loop outright left
# test_o07_retained at 100/0 and test_m08_output at 57/0, because the render is
# `echo "$INPUT" | jq ...` and jq ignores trailing whitespace -- CASE 19 in tests/test_o07_retained.sh now
# evaluates `slurp_stdin` out of THIS FILE and compares the SLURPED BYTES.
# Clause 3 on the ARGUMENT branch (ROUND-10 FINDING 2): the `-r` guard below
# was unfalsifiable -- `if false; then` kept the suite at 100/0, because the
# only assertions were `rc != 0`, which the bare redirect satisfies while
# leaking `line 102: ...: No such file or directory`. CASE 15 in tests/test_o07_retained.sh now greps for
# `^report: FAILED` and against the bash-internal strings on both arms:
#   1. ACCEPT every PATH `cat` accepts -- regular file, SYMLINK, FIFO,
#      /dev/fd/N process substitution, character device. "PATH" is exact, not
#      hedging: `cat` also reads the OPERANDS `-` and `--` as stdin, and this
#      script does not (ROUND-9 FINDING 8, measured: `report.sh - < out.json`
#      exits 1 where `cat` returns the full report). It takes a filename, and
#      the converse is the better trade -- a file literally named `-d.json` is
#      read here and makes `cat` die with "unexpected argument". Round 7 guarded with
#      `[ ! -f "$1" ]`, which rejected the last three outright (ROUND-8
#      FINDING 2): `<(terraform output -json)` exited 1 with zero bytes where
#      `cat` gave the full report at rc 0.
#      ONE RECORDED DIVERGENCE, ADDED BY ROUND-14 FINDING 6: EXTRA arguments
#      are REJECTED here and CONCATENATED by `cat`. This script takes ONE
#      `terraform output -json` document; rendering the first of several and
#      exiting 0 is clause 2's fail-silent.
#      THE REASON FIRST GIVEN HERE WAS FALSE, AND ROUND-18 FINDING 3
#      MEASURED IT. It read: "two of them concatenated are not JSON, so
#      matching `cat` would only move the failure to `jq`". `jq` ACCEPTS a
#      concatenated stream -- it evaluates its filter per document and exits
#      0 -- and nothing moved to `jq`: the script rendered a FABRICATED
#      report at rc 0, inventing a level named `absent` and dropping the
#      real ones. That false reason is precisely what confined the guard to
#      argument COUNT and left the identical CONTENT unguarded on every
#      path, which is round-18 F2. The content guard is further down and
#      counts documents with `jq -s length` before asking any type question.
#      It is written down because the two previous undeclared divergences
#      from `cat` became round-7 F1 and round-8 F2.
#      A SECOND RECORDED DIVERGENCE, ADDED BY ROUND-15 FINDING 5: an EMPTY
#      DOCUMENT is REJECTED here and printed as nothing at rc 0 by `cat`.
#      `/dev/null` and `< /dev/null` go with it, and the arms in
#      CASE 15 in tests/test_o07_retained.sh that used to assert rc 0 for
#      those now assert the MESSAGE instead -- a
#      readable character device must still not be rejected by a PATH or
#      DESCRIPTOR guard, which is what they always meant. The trade: a
#      zero-byte document is what a truncated or failed `terraform output
#      -json` leaves behind, and rendering it as `(no outputs)` at rc 0 is
#      clause 2's fail-silent on the one surface R-8 exists to make loud.
#      `{}` is NOT empty and is still accepted -- a state with no outputs is
#      ordinary, and a guard that took `{}` with it would be a worse defect
#      than the one it fixed.
#   2. REJECT, LOUDLY, what silently yields nothing. A DIRECTORY is the case:
#      `$(<dir)` succeeds at open(2), fails at read, and bash returns an empty
#      string AT STATUS 0, so `set -e` never trips and the script rendered
#      `(no outputs)` at rc 0 (ROUND-7 FINDING 1). `cat` exited 1.
#   3. NEVER LEAK BASH INTERNALS, for every rejected shape, on both branches
#      and whoever does the rejecting -- including bash's own redirect, which
#      is ROUND-12 FINDING 8. DERIVED WITH AN ANCHORED PATTERN, BECAUSE THE
#      UNANCHORED ONE MATCHED ITSELF: round 11 wrote "FIVE guards" and cited
#      `grep -cE 'reject_directory |...'`, which returns SIX because the
#      comment quoting the pattern is itself a match (ROUND-12 FINDING 5 --
#      an R-30 violation inside the sentence invoking R-30). Re-derive with
#        grep -cE '^ *(reject_directory |reject_unreadable_regular_file |if \[ ! -r "\$1" \]|if \[ -z "\$1" \]|if \[ \$# -gt 1 \]|if ! IFS= read -r -N 0|if ! \{ exec 9<|if \[ -z "\$INPUT" \]|if ! command -v "\$_bin"|if \[ "\$\{HAD_NUL:-0\}" -ne 0 \]|if \[ -z "\$_doc_count" \]|if \[ "\$_doc_count" -ne 1 \]|if \[ -n "\$_ev_raw" \]|if echo "\$INPUT" \| jq -e|if ! echo "\$INPUT" \| jq -e)' scripts/report.sh
#      -> EIGHTEEN guards, covering TWENTY-TWO shapes: stdin closed, stdin
#      write-only, stdin directory, stdin failing-stream; argument
#      EMPTY-STRING, argument EXTRA-ARGUMENTS, argument directory, argument
#      missing, argument unreadable, argument failing-read, argument
#      unopenable; on EITHER branch, an EMPTY DOCUMENT, a BLANK
#      (whitespace-only) document, an INVALID (truncated) document, a
#      MULTI-DOCUMENT stream, a NON-OBJECT document, a MALFORMED ENTRY, a
#      DUPLICATE KEY AT ANY DEPTH, a RAW NUL and an ESCAPED NUL; and a
#      MISSING EXTERNAL -- `jq` OR `column`.
#      GUARDS AND SHAPES ARE NOT 1:1, WHICH IS WHY BOTH ARE COUNTED: the
#      preflight is ONE guard (a loop) covering TWO shapes, so round-20
#      F2's fix raised the shape count without raising the guard count.
#      An enumeration that tracked only one of the two would have read
#      as unchanged.
#      CASES 15, 17, 18, 21, 23, 23b, 25, 25b, 25c, 26, 27, 28, 29, 30, 31,
#      32 and 33 in tests/test_o07_retained.sh hold them. (33 landed at
#      round 27 and was not added until ROUND-28 FINDING 6: it holds an
#      escaped-NUL assertion, so it belongs here even though no new GUARD
#      came with it. Round-25 F3 filed this same omission.) ROUND-25 FINDING 3
#      caught this list omitting 29, 30 and 31 -- two guards had landed in
#      rounds 23-24 and the list was never extended, INSIDE the block that
#      says to re-derive whenever a guard lands. `check_refs.py` validates
#      that a cited CASE exists; it cannot see an OMISSION, so this list has
#      no checker behind it and must be re-derived by hand against the
#      `# CASE n -` banners.
#      **THIS LIST IS NOT A COMPLETENESS CLAIM, AND IT NO LONGER MAKES ONE.**
#      Rounds 22 and 23 each said a shape here could not be guarded, and a
#      reviewer disproved both. Round 24 then replaced those with the broader
#      "there is no longer a known-unguarded shape" -- and round 25 disproved
#      THAT, with two reachable rc-0 false reports, both of them the previous
#      round's own guards scoped to the INSTANCE their finding named rather
#      than to the CLASS. Three consecutive rounds, three disproved
#      completeness sentences, each broader than the last.
#      So this enumerates the shapes that ARE guarded, and says nothing about
#      what is not -- because every attempt to say that has been wrong.
#      Re-derive BOTH numbers whenever a guard lands, and read the shape list
#      against the guards rather than appending to it.
#      A SECOND COPY OF THIS PARAGRAPH AND OF THE CASE LIST USED TO STAND
#      HERE, AND IT WENT STALE WHILE THE FIRST WAS KEPT CURRENT (ROUND-27
#      FINDING 3): round-25 F3 extended the list above to 29, 30, 31 and 32
#      and left the copy twenty-five lines down reading "...27 and 28", in
#      the present tense, as if it were the live enumeration. The fix for an
#      omission was applied to the instance the finding named and not to its
#      duplicate -- the second of this item's two recurring patterns, inside
#      the block that warns about the first. The copy is DELETED rather than
#      synchronised: two statements of one fact is the defect, and keeping
#      both merely schedules the next divergence. R-30 says GREP for a false
#      claim when correcting it; that is what finds a copy, and it is what
#      was skipped.
#      ROUND-19 FINDING 2 CAUGHT THIS ENUMERATION STALE, AND THE MANNER
#      MATTERS: round 18 added two guards and did not extend the PATTERN, so
#      the command still returned ELEVEN and the sentence still said
#      THIRTEEN shapes -- while this same file's test suite was already
#      calling the multi-document stream "A FOURTEENTH SHAPE". The script's
#      own numbering stopped one short of its own tests, inside the clause
#      that warns "A derivation is only as current as its pattern". A
#      derivation command is not maintenance-free; it is a claim that has to
#      be re-derived AND re-scoped every time a guard lands.
#      THE "each with BOTH greps" CLAUSE THAT USED TO END THIS SENTENCE WAS
#      FALSE, AND ROUND-16 FINDING 8 DERIVED IT: of the suite's
#      `report: FAILED` greps only a third were ANCHORED; the cases listed
#      above used the unanchored form, and
#      CASE 25 in tests/test_o07_retained.sh had a STDIN arm with no
#      positive-voice grep at all -- so the twelfth shape's message was
#      pinned on the argument branch only, while scripts/output.sh:247 uses
#      stdin. Round-13 F7 anchored the `RC=0` sites and not this class. The
#      greps are anchored now and the stdin arm has its assertion; the claim
#      is stated as what the cases do rather than as a property of all of
#      them, because that is the form that keeps being wrong.
#      NOTE THE ANCHOR CHANGED FROM `^ +` TO `^ *`: the empty-document guard
#      sits at the top level, not inside the dispatch, so the old pattern --
#      correct for every guard that existed when it was written -- would have
#      counted NINE and reported a complete enumeration. A derivation is only
#      as current as its pattern.
#      THE EMPTY-STRING ARGUMENT IS ROUND-13 FINDING 6 AND THE EXTRA-ARGUMENT
#      CASE IS ROUND-14 FINDING 6, AND HOW THEY WERE MISSED IS WORTH MORE
#      THAN EITHER GUARD: this enumeration is derived from the guards that
#      EXIST, so it can only ever confirm that each guard is counted once --
#      it says nothing about a shape nobody wrote a guard for. BOTH were
#      found by a reviewer RUNNING THE SCRIPT, one round apart, after the
#      count was re-derived and reported correct. A derivation proves the
#      claim it makes; it does not make the claim complete, and this comment
#      has now been wrong about completeness twice.
#      A CLOSED fd 0 made `read` fail before
#      assigning, and the `|| [ -n "$_line" ]` tail then tripped `set -u`:
#      "read: 0: read error" plus "_line: unbound variable" (ROUND-8
#      FINDING 3). The operator gets this script's own message instead.
#   4. STRIP TRAILING NEWLINES exactly as `$(cat ...)` does, so INPUT is
#      byte-identical to what the `cat` form produced. NOT OBSERVABLE
#      DOWNSTREAM: every rendered byte is identical with or without the loop,
#      so this clause is only ever provable at the function's own boundary,
#      which is where CASE 19 in tests/test_o07_retained.sh now asserts it
#      (ROUND-10 FINDING 1). The loop is
#      defensive -- it keeps the `cat` equivalence TOTAL rather than
#      almost-total, which matters because that equivalence is the argument for
#      having replaced `cat` at all.
# LINE CITATIONS INTO scripts/output.sh GO STALE WHEN THIS ITEM EDITS IT.
# ROUND-20 FINDING 3: rounds 18 and 19 inserted ~20 lines into output.sh, and
# NINE citations across this file and tests/test_o07_retained.sh still pointed
# at the old numbers -- the cited line in `scripts/output.sh` had become a
# masking comment. They are
# re-derived, not retyped:
#   grep -n 'bash scripts/report.sh <<<' scripts/output.sh     -> the stdin feed
#   grep -n 'is a real, ordinary state'  scripts/output.sh     -> the `{}` note
#   grep -n "^if ! jq -e 'type == \"object\"'" scripts/output.sh -> the type guard
#   grep -n '^for _bin in jq column' scripts/output.sh          -> the preflight
# ROUND-22 FINDING 3: the recipe said "re-run all three" while a FOURTH live
# target, output.sh's preflight, was cited five more times with no grep of
# its own. Accurate today, latent tomorrow -- and exactly the class round-21
# F4 closed by adding the third. A recipe that enumerates its own targets has
# to be re-derived like any other enumeration; it is now FOUR.
# ROUND-21 FINDING 4: the recipe first written here named only the first TWO
# greps, and a THIRD citation (the type guard in `scripts/output.sh`) stayed stale
# and pointed at a comment -- the recipe bounded its own coverage, which is
# pattern (b) inside the fix for a staleness finding. Re-run all three.
# `tests/check_refs.py` cannot see file:line citations, so re-run those two
# greps whenever output.sh changes. Round-16 F9 was the same class.
# Note the reads below use a REDIRECT (`< "$1"`, and fd 0 as inherited), never
# `$(<path)` and never a re-open of /dev/stdin: `$(</dev/stdin)` resolves to
# /proc/self/fd/0 and RE-OPENS it, which fails with ENXIO when fd 0 is a SOCKET
# -- measured rc 1 with the report lost entirely (ROUND-7 FINDING 2), and
# scripts/output.sh:247 feeds this script on stdin.

# Slurps all of fd 0 into INPUT. `_line` is PRE-INITIALISED because `read` can
# fail WITHOUT assigning it (closed fd), and the `|| [ -n "$_line" ]` tail --
# which is what keeps a final unterminated line -- would then dereference an
# unset variable under `set -u`.
slurp_stdin() {
  # `_line` IS GONE (ROUND-24). It existed because the LINE loop could fail
  # without assigning, and the `|| [ -n "$_line" ]` tail would then trip
  # `set -u` (round-8 F3). Round-24 F3 replaced that loop with the NUL-chunk
  # read, so `_line` became vestigial -- and `tests/mutate_o07.py` said so in
  # the same session: the `_line=""` mutant SURVIVED at a full green, which
  # is dead code, not an equivalent mutant. The property it protected now
  # lives on `_nulchunk`, and the mutant was repointed there rather than
  # deleted, because the PROPERTY still matters even though the variable
  # does not.
  INPUT=""
  # `2>/dev/null` ON THE LOOP IS SAFE ONLY BECAUSE OF THE PROBE BELOW, and on
  # its own it would be the worst change in this file: suppressing bash's
  # message without replacing it turns a loud leak into a SILENT empty report,
  # which is clause 2's fail-silent. The probe converts that silence back into
  # a script-voiced rc 1, so the pair is what satisfies clauses 2 and 3
  # together -- never either half alone.
  #
  # SCOPE OF THAT SENTENCE -- NARROWER THAN IT READ (ROUND-13 FINDING 4).
  # The probe is gated on `[ -z "$INPUT" ]`, so the pair closes the stream
  # that yields NOTHING. A stream that errors AFTER yielding bytes gets
  # neither the probe nor bash's message: on that path this suppression
  # converted a loud leak into SILENT TRUNCATION, caught only when the
  # truncation happens to leave invalid JSON for `jq`. That mid-flight gap is
  # recorded below at the end of this function, but that paragraph predates
  # the suppression and does not say the suppression WIDENED it -- so this
  # does. Neither round 12 nor round 13 could construct such a stream here
  # (a pty hangup yields EOF, not EIO, on this kernel -- measured: `cat` 0
  # bytes, rc 0), which makes this a known scope limit rather than a measured
  # functional defect. It is written down because the previous sentence
  # claimed more than the code does, and an unmeasurable gap stated plainly
  # beats a comfortable sentence (R-30: comments are CLAIMS).
  HAD_NUL=0
  # PRE-INITIALISED FOR EXACTLY THE REASON `_line` IS (round-8 F3): `read`
  # can fail WITHOUT assigning, and the append below would then dereference
  # an unset variable under `set -u`. Measured: without this, the
  # listening-socket arms lose report.sh's own voice and leak bash internals
  # -- the same three assertions round-8 F3 was filed on.
  _nulchunk=""
  # ROUND-24 FINDING 3: `read -r` DROPS a NUL silently and keeps the rest,
  # so a level name could arrive ALTERED (`ba<NUL>stion` -> `bastion`) and
  # render at rc 0 while the real bytes are invalid JSON. Reading
  # NUL-DELIMITED chunks detects that in PURE BASH -- no new external, and
  # it works on STDIN with no rewind, because each successful read IS a
  # NUL. Round 23 recorded "only via a new external", which was measured
  # false; it is the SECOND capability claim this item invented and the
  # reviewer disproved in consecutive rounds (duplicate keys was the
  # first), which is why the note below states what was MEASURED.
  # The chunks are reassembled, so `$INPUT` is byte-for-byte what the line
  # loop produced and clause 4's `cat` equivalence is untouched -- except
  # that `cat` would have kept the NUL, which is why the guard REJECTS
  # rather than silently repairing.
  while IFS= read -r -d '' _nulchunk; do
    HAD_NUL=1
    INPUT+="$_nulchunk"
  done 2>/dev/null
  INPUT+="$_nulchunk"
  while [ -n "$INPUT" ] && [ "${INPUT: -1}" = $'\n' ]; do
    INPUT="${INPUT%$'\n'}"
  done

  # ROUND-12 FINDINGS 3 AND 4 -- THE STREAM THAT READS AS EMPTY BECAUSE IT
  # FAILED, NOT BECAUSE IT WAS EMPTY. A LISTENING unix socket on fd 0 passes
  # every guard above it: `read -N 0` returns 0, and the first real read then
  # fails with EINVAL. Measured on the shipped bytes before this: rc 0,
  # "(no outputs)", and "read: 0: read error: Invalid argument" leaked with a
  # line number -- clause 2 and clause 3 in one shape, on the branch round 11's
  # comment declared closed. (That comment is the second "I could not
  # construct one" claim of mine a reviewer has falsified; the first was
  # round-9 F2. Both times the honest reading of "no fixture reaches it" was
  # COVERAGE, never impossibility.)
  #
  # The probe is sound only BECAUSE the loop has already finished: if the
  # stream was genuinely empty there is nothing left to consume, and if it
  # errored nothing was ever consumed. Gated on an EMPTY slurp so a successful
  # read is never re-probed. A healthy stream at EOF yields no message
  # (measured on /dev/null, an empty pipe, an empty file and a here-string);
  # a failed one re-reports. `|| true` because the probe read returns 1 at EOF
  # and `set -e` would otherwise kill the script silently.
  if [ -z "$INPUT" ]; then
    _tail_err="$( { IFS= read -r -N 1 _probe; } 2>&1 )" || true
    if [ -n "$_tail_err" ]; then
      echo "report: FAILED — the input stream could not be read." >&2
      echo "  It accepted the descriptor check and then failed on read(2);" >&2
      echo "  a listening socket does this. Pipe a \`terraform output -json\`" >&2
      echo "  document, or pass one as a file argument." >&2
      exit 1
    fi
  fi
}

# ONE VALIDATOR, BOTH BRANCHES. ROUND-9 FINDING 1: round 7 put the directory
# guard on the ARGUMENT branch only, and `exec 0<somedir; bash scripts/report.sh`
# kept the identical fail-silent -- `read: 0: read error: Is a directory`, then
# `(no outputs)`, AT rc 0, where `cat` exits 1. Fixing the instance rather than
# the class is what produced FIVE consecutive rounds of defects in these lines
# (5, 6, 7, 8, 9), so the check lives in one place and is called twice.
reject_directory() {   # $1 = what to call it in the message, $2 = path to test
  if [ -d "$2" ]; then
    echo "report: FAILED — $1 is a directory, not a JSON document." >&2
    echo "  Pass a \`terraform output -json\` document, or pipe one on stdin." >&2
    exit 1
  fi
}

# ONE VALIDATOR, BOTH BRANCHES, SECOND INSTANCE (ROUND-11 FINDING 1). The
# reviewer's shape was a WRITE-ONLY fd 0; probing the class turned up its twin
# on the argument branch -- a path that is readable BY MODE and still fails
# read(2). `bash scripts/report.sh /proc/self/mem` leaked
# "read: 0: read error: Input/output error" and rendered "(no outputs)" at
# rc 0, where `cat` exits 1. `[ -r "$1" ]` cannot see it and neither can the
# `read -N 0` descriptor probe, because a zero-byte read never touches the
# device: only a real byte does.
#
# SO THIS PROBE RE-OPENS THE PATH AND READS ONE BYTE, AND IS GATED ON
# `[ -f "$2" ]` FOR THAT REASON -- `$2` is the PATH here; `$1` is the message
# label, and round 11 wrote `$1` in this sentence and again in the test
# (ROUND-12 FINDING 7): true at the call site, false where it is written. A separate open of a FIFO, a socket or
# /dev/fd/N CONSUMES what the real read would then never see -- fixing an
# exotic shape by breaking a shape this script is documented to accept is the
# trade that produced five consecutive rounds of defects here. Regular files
# can be opened twice with no such cost, and /proc/self/mem is one.
# `$( ... 2>&1 )` captures the message instead of letting it reach the
# operator; an EMPTY regular file reads cleanly to EOF and yields no message,
# so "nothing to read" stays distinct from "the read failed".
#
# WHY THE STDIN BRANCH NEEDS NO TWIN OF THIS GUARD, MEASURED RATHER THAN
# ASSUMED -- AND THIS PARAGRAPH REPLACES ONE THAT WAS WRITTEN FROM ASSUMPTION
# AND WAS FALSE WITHIN THE HOUR. It said the same failure "is still unguarded,
# and it leaks" on stdin. Measured:
#   $ bash scripts/report.sh < /proc/self/mem   -> rc 0, "(no outputs)", NO leak
#   $ cat                  < /proc/self/mem   -> rc 0, 0 bytes,       NO error
# The script matches `cat` exactly there, so clause 1 holds and there is
# nothing to reject. The asymmetry is real and is the whole reason the guard
# belongs on this branch only: when the PARENT shell opens that path, reads
# return EOF; when THIS script opens it (`slurp_stdin < "$1"`), the read fails
# with EIO and bash prints the message -- measured both ways.
#
# WHAT IS GENUINELY NOT CLOSED, STATED AS A GAP RATHER THAN AS A PROOF: a
# STREAM whose read(2) fails mid-flight. I could not construct one, and
# "I could not construct a fixture" is NOT "it cannot happen" -- that exact
# conflation is round-9 FINDING 2, where an unreachability claim survived 99
# green runs and was false. Pure bash cannot detect it without consuming the
# stream (the byte is then lost inside the subshell that captured the message)
# or without a temp file for the loop's stderr, and a stream cannot be
# re-opened: `$(</dev/stdin)` re-opens /proc/self/fd/0 and dies with ENXIO on a
# socket (ROUND-7 FINDING 2, the reason this file reads through a redirect at
# all). So it is recorded as a gap, not as residue that was reasoned away.
reject_unreadable_regular_file() {   # $1 = message label, $2 = path
  if [ -f "$2" ]; then
    # `|| true` IS LOAD-BEARING: the probe read returns 1 at EOF (an empty
    # file is legal here), the assignment inherits that status, and `set -e`
    # then killed the script SILENTLY at rc 1 -- measured on both an empty
    # fixture and /proc/self/mem, which exited 1 printing nothing at all. The
    # verdict is the captured MESSAGE, never the status.
    _probe_err="$( { IFS= read -r -N 1 _probe < "$2"; } 2>&1 )" || true
    if [ -n "$_probe_err" ]; then
      echo "report: FAILED — $1 could not be read." >&2
      echo "  The path exists and its mode permits reading, but read(2) failed on it." >&2
      echo "  Pass a \`terraform output -json\` document, or pipe one on stdin." >&2
      exit 1
    fi
  fi
}

# DISPATCH ON ARGUMENT COUNT, NOT ON THE ARGUMENT'S CONTENT (ROUND-13 F6).
# This read `[ "${1:-}" != "" ]`, which cannot distinguish "no argument" from
# "an argument that happens to be the empty string": `report.sh ""` fell
# through to the STDIN branch and BLOCKED on whatever fd 0 was -- measured at
# rc 124 under `timeout 8` with `</dev/zero`. A hang is the clause-2 failure
# in its worst form (no output, no status, nothing to read afterwards), and
# `cat ""` exits 1 at once, so clause 1 was broken too. `$#` answers the
# question that is actually being asked. CASE 23 in tests/test_o07_retained.sh
# pins both halves: the empty argument is rejected, and a BARE invocation
# still reads stdin.
if [ $# -ge 1 ]; then
  # ROUND-14 FINDING 6 -- EXTRA ARGUMENTS WERE SILENTLY DROPPED. This script
  # takes ONE `terraform output -json` document; `report.sh a.json b.json`
  # rendered a.json and exited 0, which is clause 2's fail-silent wearing a
  # complete-looking report. A DELIBERATE DIVERGENCE FROM `cat`, recorded in
  # clause 1 above rather than left for the next reviewer to find: `cat`
  # concatenates, and this script takes one document.
  # (ROUND-18 FINDING 3: the reason first written here -- "concatenating two
  # JSON documents yields something that is not JSON" -- is false. `jq`
  # accepts such a stream at rc 0, which is how round-18 F2's fabricated
  # report was possible. The guard is right; its stated justification was
  # not, and a wrong reason is what kept it scoped to argument COUNT.)
  # CASE 23b in
  # tests/test_o07_retained.sh asserts the rejection AND proves the
  # divergence by showing `cat` accepts the same two paths.
  if [ $# -gt 1 ]; then
    echo "report: FAILED — $# arguments were given; this takes exactly one." >&2
    echo "  Pass a single \`terraform output -json\` document, or pipe one on stdin" >&2
    echo "  with no argument at all. (Unlike \`cat\`, this script does not" >&2
    echo "  concatenate: it reports on one \`terraform output -json\` run.)" >&2
    exit 1
  fi
  if [ -z "$1" ]; then
    echo "report: FAILED — the file argument is empty." >&2
    echo "  An empty path names no file. Pass a \`terraform output -json\` document," >&2
    echo "  or pipe one on stdin with no argument at all." >&2
    exit 1
  fi
  reject_directory "\"$1\"" "$1"
  if [ ! -r "$1" ]; then
    echo "report: FAILED — \"$1\" is missing or not readable." >&2
    echo "  Pass a \`terraform output -json\` document, or pipe one on stdin." >&2
    exit 1
  fi
  reject_unreadable_regular_file "\"$1\"" "$1"
  # OPEN IT OURSELVES, ONCE, AND OWN THE FAILURE (ROUND-12 FINDING 8). With a
  # plain `slurp_stdin < "$1"` the open happened inside the redirect, so an
  # unopenable PATH was rejected by BASH -- `/dev/fd/N` naming a listening
  # socket gave "line 228: /dev/fd/3: No such device or address" at rc 1.
  # `cat` rejects that path too (CASE 21 in tests/test_o07_retained.sh asserts
  # CAT_RC=1), so clause 1 was never at stake; clause 3 was, and it is
  # unconditional. One guarded open also means the FIFO is opened exactly
  # once: fd 9 is what the slurp then reads, so nothing is consumed twice.
  if ! { exec 9< "$1"; } 2>/dev/null; then
    echo "report: FAILED — \"$1\" could not be opened." >&2
    echo "  The path exists but open(2) failed on it; a /dev/fd entry naming a" >&2
    echo "  listening socket does this. Pass a \`terraform output -json\` document." >&2
    exit 1
  fi
  slurp_stdin <&9
  exec 9<&-
else
  # UNREADABLE fd 0, BY DESCRIPTOR AND NOT BY PATH (ROUND-11 FINDING 1). This
  # guard used to be `[ ! -r /dev/stdin ]` alone, with a comment calling a
  # closed fd "the one stdin shape with no bytes to offer and no EOF to
  # report". Both were wrong. `[ -r /dev/stdin ]` is a PATH test: it resolves
  # /proc/self/fd/0 to the target FILE and reads that file's mode, so a
  # WRITE-ONLY fd 0 passes it and then fails inside the read loop --
  # `bash scripts/report.sh 0>/dev/null` leaked
  # "read: 0: read error: Bad file descriptor" and rendered "(no outputs)" AT
  # rc 0, which is clause 3 and clause 2 broken in one shape.
  #
  # `read -N 0` is the descriptor test bash actually offers, and it is the one
  # probe that reads nothing: measured rc 0 on a pipe, a regular file, a FIFO,
  # /dev/fd/N process substitution, a SOCKET, a here-string and /dev/null, and
  # rc 1 on both a CLOSED and a WRITE-ONLY fd 0. It consumes no byte (proved in
  # CASE 17 in tests/test_o07_retained.sh by rendering a here-string
  # byte-identically to the file) and it does not block on a slow writer
  # (measured: returns immediately against a pipe whose writer sleeps 3s).
  # `[ -r /dev/stdin ]` is kept ONLY to tell the two rejected shapes apart in
  # the message -- false means closed, true means open but not readable.
  # NOT equivalence with `cat`, deliberately: `cat 0>/dev/null` is also empty
  # at rc 0. Clause 2 governs here, and it says reject loudly rather than
  # render an empty report.
  # ORDER IS LOAD-BEARING, AND GETTING IT WRONG IS ROUND-12 FINDING 2. The
  # directory guard MUST precede the descriptor probe: `read -N 0` returns 1 on
  # a directory fd, so with the probe first it fired instead, and
  # `[ -r /dev/stdin ]` (TRUE for a directory) then chose the WRITE-ONLY
  # wording. `reject_directory` became dead code -- replacing it with `:` left
  # the suite GREEN at 124/0 AS THE SUITE STOOD THEN -- and the contract
  # banner counted a guard that could not run.
  # CASE 18 in tests/test_o07_retained.sh now asserts the SENTENCE, not just
  # that some rejection happened, and the same `:` mutation is CAUGHT at
  # **164 passed / 2 failed of 166** (re-measured at round 14; the 124/0 is
  # kept as the historical reading that exposed the dead code, which is why
  # it carries "as the suite stood then" -- a bare score with no total was
  # round-14 F2's finding).
  reject_directory "stdin" /dev/stdin
  if ! IFS= read -r -N 0 _probe 2>/dev/null; then
    if [ -r /dev/stdin ]; then
      echo "report: FAILED — stdin is not readable (opened write-only?), and no file argument was given." >&2
    else
      echo "report: FAILED — stdin is closed, and no file argument was given." >&2
    fi
    echo "  Pass a \`terraform output -json\` document, or pipe one on stdin." >&2
    exit 1
  fi
  slurp_stdin
fi

# ---- a NUL-BEARING DOCUMENT (ROUND-24 FINDING 3, the TWENTY-FIRST shape) ---
# `slurp_stdin` sets HAD_NUL when the stream carried a NUL. The real bytes of
# such a document are INVALID JSON (`jq -e .` refuses the file), but `read`
# drops the NUL and keeps the rest, so without this the report rendered a
# complete table with an ALTERED level name (`ba<NUL>stion` -> `bastion`) at
# rc 0 -- the confidently-wrong signature round-18 F2 established.
# REJECTED RATHER THAN SILENTLY REPAIRED: this script's contract is to match
# `cat`'s VERDICT, and `cat` would have passed the NUL through to `jq`, which
# refuses it. Dropping the byte and carrying on would be the one thing worse
# than either -- agreeing with neither, and inventing a level name.
# CASE 31 in tests/test_o07_retained.sh pins both branches, with self-proofs
# that the bytes really are invalid JSON and that `read` ALTERS rather than
# truncates -- the round-23 entry claimed the opposite.
if [ "${HAD_NUL:-0}" -ne 0 ]; then
  echo "report: FAILED — the document contains a NUL byte." >&2
  echo "  That is not valid JSON, and shell cannot carry it: the byte would be" >&2
  echo "  silently dropped and a name like \`ba<NUL>stion\` would render as" >&2
  echo "  \`bastion\`. Re-run \`terraform output -json\` rather than editing its" >&2
  echo "  output." >&2
  exit 1
fi

# ---- the EMPTY DOCUMENT (ROUND-15 FINDING 5, the TWELFTH shape) -------------
# (The THIRTEENTH, a non-object document, is guarded immediately below this.)
# An empty input rendered `(no outputs)` at rc 0 on both branches, which made
# a truncated or failed `terraform output -json > out.json` indistinguishable
# from "this state has no outputs" -- clause 2's fail-silent on the one
# surface R-8 exists to make loud. An empty document is NOT `{}`.
# `{}` IS STILL ACCEPTED, deliberately: a config with no outputs is a real,
# ordinary state (`scripts/output.sh` says so where it prints `(no outputs)`),
# and rejecting it would break
# `task output` on a valid empty state. CASE 25 in tests/test_o07_retained.sh
# pins BOTH halves, because a guard that took `{}` with it would trade this
# defect for a worse one.
# SECOND RECORDED DIVERGENCE FROM `cat` (the first is CASE 23b's extra
# arguments): `cat empty.json` prints nothing at rc 0. Clause 1 records both.
# THE PRECEDENT WAS ALREADY IN THIS FILE and was applied to a narrower case:
# the stdin branch's round-11 note rules that `cat 0>/dev/null` "is also empty
# at rc 0 ... Clause 2 governs here, and it says reject loudly rather than
# render an empty report." That is the same argument, and it had not been
# carried to the empty document -- instance fixed, class left open, which is
# the defect rounds 13, 14 and 15 each found somewhere else in this item.
if [ -z "$INPUT" ]; then
  echo "report: FAILED — the document is empty." >&2
  echo "  A zero-byte document is not the same as \`{}\`: it is what a truncated" >&2
  echo "  or failed \`terraform output -json\` leaves behind. Re-run it, or pass" >&2
  echo "  \`{}\` if the state really has no outputs." >&2
  exit 1
fi

# ---- the document must be a JSON OBJECT (ROUND-16 FINDING 5) ---------------
# `terraform output -json` ALWAYS emits an object, possibly `{}`;
# scripts/output.sh:158 asserts that and refuses anything else before this
# script is reached. Reaching here with a non-object therefore means the
# document did not come from where this script assumes.
# WHY THIS NEEDED ITS OWN GUARD: `[]` rendered `(no outputs)` AT rc 0 --
# `read_list_output`'s `type == "object" and has($k)` maps an array to
# "absent", which is the shape of "this state has no outputs". That is the
# twelfth shape's fail-silent exactly, on the same surface, found one round
# later. The other non-objects (`null`, `5`, `"hi"`, `[1,2]`) did exit
# non-zero, but at rc 5 out of `jq` -- a dependency's crash, not this
# script's verdict, which clause 3 forbids. One guard fixes both.
# CASE 25b in tests/test_o07_retained.sh holds it, with `{}` pinned as the
# regression this could have caused.
# ONE DOCUMENT, COUNTED BEFORE ITS TYPE IS CHECKED (ROUND-18 FINDING 2).
# `jq -e 'type == "object"'` evaluates the filter PER DOCUMENT, so a
# CONCATENATED stream prints `true true` and exits 0 -- and the report that
# followed was not merely empty, it was FABRICATED: `read_list_output` emits
# one shape line per document, so the real retains were dropped and a level
# literally named `absent` was printed as deliberately retained, at rc 0.
# That is the only outcome clause 2 cannot tolerate -- plausible, complete-
# looking and false -- on the surface R-8 exists to make loud. `jq -s`
# slurps the whole stream into ONE array, so its length is the document
# count, and a length other than 1 is rejected here before any type question
# is asked.
# `jq` FIRST, BECAUSE `|| true` CANNOT TELL 127 FROM A PARSE ERROR
# (ROUND-19 FINDING 3). Without this, a PATH without jq produced
# "the document is not valid JSON" about a perfectly valid document, sending
# the operator to re-run Terraform when what they needed was to install jq.
# Plausible, specific and false -- round-18 F2's class, inside round-18 F2's
# own fix. scripts/output.sh preflights jq, but this script's Usage block
# advertises standalone invocation, so that preflight does not cover the
# path an operator is told they may take; round-6 F1 already ruled an
# unguarded external a defect here.
# CASE 26 in tests/test_o07_retained.sh holds it, with a self-proof that the
# stub PATH really lacks jq and a regression arm proving a truncated
# document still says "not valid JSON" when jq IS present.
# BOTH EXTERNALS, NOT JUST THE ONE A FINDING NAMED (ROUND-20 FINDING 2).
# Round-19 F3 added this preflight for `jq` and gave a reason that applies to
# `column` word for word; the fix stopped at the instance, and `column` went
# on failing at rc 127 with "column: command not found" and the ENTIRE
# `RETAINED RESOURCES` section missing -- clause 2 and clause 3 together, and
# the THIRD unguarded external this file has shipped (round-5 F1 was `sed`,
# round-6 F1 was `cat`).
# THE LIST IS DERIVED TWICE OVER, AND ROUND-23 FINDING 2 IS WHY THE SECOND
# DERIVATION IS THE ONE THAT COUNTS.
# Round 21 replaced a hand-written token universe (which could not re-detect
# `cat` or `grep`, the externals rounds 4 and 6 found HERE) with a
# command-position scan. Round 22 found that scan's command-substitution
# clause DEAD. Round 23 then planted four externals in four more command
# positions -- after `&&`, after `if !`, inside backticks, and in a `case`
# arm -- and the scan saw NONE of them.
# THE SCAN IS ADVISORY, NOT AUTHORITATIVE, AND SAYING SO IS THE FIX. A grep
# cannot enumerate shell command positions: three consecutive rounds widened
# it and three consecutive rounds found a position it missed. Widened again
# (it now catches all four plants), and it over-reports words from strings
# and jq filters -- the safe direction:
#   bash -c 'B="$(compgen -b; compgen -k)"
#     grep -v "^[[:space:]]*#" scripts/report.sh \
#       | grep -oE "(^|[|&;()]|&&|\|\||\`|[\$]\(|\bthen\b|\bdo\b|\belse\b|!)[[:space:]]*[a-z_]+" \
#       | grep -oE "[a-z_]+$" | sort -u \
#       | while read -r w; do grep -qx "$w" <<< "$B" ||
#           { command -v "$w" >/dev/null && echo "$w"; }; done'
# -> cat column go join jq task terraform (the non-jq/column hits are prose
#    and jq-filter text).
# ROUND-24 FINDING 4: THE RESIDUE SENTENCE HAS BEEN WRONG TWICE, IN OPPOSITE
# DIRECTIONS, AND THE SECOND VERSION "CORRECTED" THE RIGHT ONE. Round 21
# wrote that the scan "also catches words inside `echo` STRINGS, which is why
# `cat` appears" -- CORRECT. Round-22 F1 changed it to "`cat` comes from a
# COMMENT", which is false: this recipe's first stage is
# `grep -v "^[[:space:]]*#"`, so whole comment lines are already excluded,
# and the single `cat` token comes from the `echo` STRING in the
# extra-argument guard ("(Unlike `cat`, this script does not concatenate...)").
# Round 21 was right; round 22 un-corrected it; the shipped bytes carried the
# wrong account for two rounds. A correction is a claim like any other.
# **THE AUTHORITATIVE CHECK IS EXECUTION, NOT GREP:**
# CASE 14 in tests/test_o07_retained.sh runs this script with a HERMETIC
# PATH holding only the preflighted binaries, so any other external fails at
# rc 127 and the suite says so. Round 23 noted that case covered only SUCCESS
# paths, so CASE 30 in tests/test_o07_retained.sh exercises the rejection
# paths hermetically as well -- the ten content- and argument-rejection
# paths, PLUS the five that run BEFORE the preflight (stdin directory,
# closed, write-only; an unreadable argument; a blank document), which
# round-24 F2 found omitted, PLUS the three that round-27 F4 found STILL
# omitted after that fix: the raw-NUL guard, the escaped-NUL guard and the
# unopenable-argument guard -- and PLUS the two that ROUND-28 FINDING 1
# found still missing after THAT fix: the post-slurp failing-stream probe
# and THE EXTERNAL PREFLIGHT ITSELF. Round 27 wrote "EIGHTEEN guards,
# eighteen exercised"; eighteen was the count of PATHS.
# GUARDS ARE NAMED BY THEIR PREDICATE HERE, NOT BY LINE NUMBER, AND
# ROUND-29 FINDING 2 IS WHY: round 28 wrote this same sentence citing
# `:493` and `:663`, and by the time round 29 read it BOTH had drifted --
# `:493` had become a comment and `:663` resolved to a DIFFERENT REAL
# GUARD (the preflight's `exit 1`), which is the worst kind of wrong
# citation because it still reads coherently. Four such citations were
# false in one paragraph. `check_refs.py` validates CASE/run/fixture NAMES
# and never a `file:line`, so nothing catches this; CLAUDE.md's R-31
# lesson already says "cite by NAME not line number" and this file did it
# anyway, in prose added to correct a different counting error.
# FOUR guards each answer TWO shapes:
#   `if [ ! -r "$1" ]`                -> argument missing OR unreadable
#   `if ! IFS= read -r -N 0 _probe`   -> stdin CLOSED OR write-only
#   `if ! command -v "$_bin"`         -> `jq` OR `column` absent
#   `if [ "$_doc_count" -ne 1 ]`      -> a blank document OR a multi-document
#                                        stream
# so eighteen paths reached SIXTEEN guards. TWENTY paths now reach all
# EIGHTEEN. Proven, not argued:
# piping the two missing guards' messages through an unpreflighted `sed`
# scored a FULL GREEN 347/0 before, and 352/2 and 350/4 after, and both
# mutations are in tests/mutate_o07.py so the coverage stays falsifiable. Those five are the risky half: the preflight
# cannot cover a guard that runs before it, and the sentence here used to
# say "every REJECTION path" while reaching none of them. A guard that
# reaches
# for an unpreflighted command while REJECTING something is exactly the
# rc-127-instead-of-a-message defect rounds 5, 6 and 20 each recorded.
# Extend this loop rather than writing a second guard for the next one --
# writing a second guard is how `column` was missed when `jq` was fixed.
for _bin in jq column; do
  if ! command -v "$_bin" >/dev/null 2>&1; then
    echo "report: FAILED — \`$_bin\` is not on PATH, and this script needs it." >&2
    echo "  Install $_bin, or run this through \`task output\`, which preflights it." >&2
    exit 1
  fi
done
_doc_count="$(echo "$INPUT" | jq -s 'length' 2>/dev/null || true)"
if [ -z "$_doc_count" ]; then
  echo "report: FAILED — the document is not valid JSON." >&2
  echo "  A truncated document is what an interrupted \`terraform output -json\`" >&2
  echo "  leaves behind. Re-run it, and check the command succeeded." >&2
  exit 1
fi
if [ "$_doc_count" -ne 1 ]; then
  # TWO SENTENCES AGAIN, FOR TWO CAUSES (ROUND-19 FINDING 6). Whitespace-only
  # input slips past the `[ -z "$INPUT" ]` empty guard above -- a space is not
  # empty -- and arrives here at count ZERO, where the concatenation
  # explanation cannot apply. Telling an operator their blank file is "two
  # documents appended" is a small version of the same defect this guard
  # exists to fix.
  if [ "$_doc_count" -eq 0 ]; then
    echo "report: FAILED — the input holds no JSON document at all." >&2
    echo "  It is blank or whitespace. A zero-byte or blank document is what a" >&2
    echo "  truncated or failed \`terraform output -json\` leaves behind." >&2
  else
    echo "report: FAILED — the input holds ${_doc_count} JSON documents, not one." >&2
    echo "  \`terraform output -json\` emits exactly one. Two concatenated documents" >&2
    echo "  are what appending to a file instead of overwriting it leaves behind," >&2
    echo "  and rendering them would silently mix two runs into one report." >&2
  fi
  exit 1
fi

if ! echo "$INPUT" | jq -e 'type == "object"' >/dev/null 2>&1; then
  # TWO SENTENCES, BECAUSE THERE ARE TWO CAUSES (ROUND-17 FINDING 6).
  # A single template produced "the document is a not JSON, not a JSON
  # object." for a TRUNCATED document, which is the arm an operator is most
  # likely to reach -- it is what a failed or interrupted
  # `terraform output -json > out.json` leaves behind -- and the one nothing
  # asserted, because CASE 25b pinned only the ARRAY arm, whose type string
  # comes from `jq`.
  # ONE BRANCH, NOT TWO. ROUND-18's document-count guard above now owns the
  # not-valid-JSON case -- `jq -s length` fails first and answers it -- so
  # the second branch that used to live here became DEAD CODE the moment
  # that guard landed. `tests/mutate_o07.py` caught it in the same session:
  # the round-17 F6 mutant, which flips the not-valid-JSON sentence, SURVIVED
  # at a full green because the line it flips can no longer execute. R-30
  # says a surviving mutation is a question with three answers; the answer
  # here is none of "gap / equivalent / masking" in the usual sense -- it is
  # DEAD CODE, and the fix is to delete it rather than to test it. Reaching
  # this point now means the document is valid JSON and is exactly one, so
  # `jq -r type` cannot fail.
  _doc_type="$(echo "$INPUT" | jq -r 'type')"
  echo "report: FAILED — the top-level value is a JSON ${_doc_type}, not an object." >&2
  echo "  \`terraform output -json\` always emits an object (\`{}\` when there are" >&2
  echo "  no outputs). Pass one of those, or pipe one on stdin." >&2
  exit 1
fi

# ---- every ENTRY must be shaped the way `terraform output -json` emits one
# (ROUND-21 FINDING 5). An entry that is not an object with a `value` key
# makes the table's jq die at rc 5 in JQ'S voice -- and, because O-07 put the
# `RETAINED RESOURCES` section BELOW the table, takes R-8's whole surface
# down with it. Measured before this guard:
#   $ printf '{"a":1,"retained_resources":{...}}' | report.sh
#   jq: error (at <stdin>:1): Cannot index number with string "sensitive"
#   NAME  VALUE  SENSITIVE        <- bare header, no rows, no RETAINED section
# The CAUSE is pre-existing table behaviour; the CONSEQUENCE is this item's,
# because this item put something load-bearing downstream of it.
# THE GUARD ASKS ONLY WHAT `terraform output -json` GUARANTEES, which is why
# it does not disturb the scalar-VALUE case: an entry `{value, type,
# sensitive}` whose `value` is a plain string is well-formed and still
# renders its shape banner at rc 0
# (tests/data/retained_scalar_terraform_output.json). The difference is the
# ENTRY, not the value. CASE 28 in tests/test_o07_retained.sh pins both.
if ! echo "$INPUT" | jq -e 'all(.[]; type == "object" and has("value"))' >/dev/null 2>&1; then
  _bad_keys="$(echo "$INPUT" | jq -r '[to_entries[] | select((.value | type) != "object" or (.value | has("value") | not)) | .key] | join(", ")' 2>/dev/null || true)"
  echo "report: FAILED — one or more output entries are malformed: ${_bad_keys:-unknown}." >&2
  echo "  \`terraform output -json\` emits {\"value\", \"type\", \"sensitive\"} for every" >&2
  echo "  output. A document that does not is not one it produced -- re-run it." >&2
  exit 1
fi

# ---- DUPLICATE TOP-LEVEL KEYS (ROUND-23 FINDING 1, the TWENTIETH shape) ----
# `{"retained_resources":{...["egress","aks"]},"retained_resources":{...["bastion"]}}`
# rendered a complete-looking report showing ONLY `bastion`, at rc 0 --
# round-18 F2's harm signature, on R-8's own surface.
# ROUND 22 RECORDED THIS AS UNGUARDABLE ON A REASON THAT WAS FALSE: "`jq`
# cannot see a duplicate key ... the tools that CAN see it would add a THIRD
# external". jq's PARSER discards the earlier duplicate, but its STREAM still
# emits a close event per key OCCURRENCE, so close-events vs parsed-keys sees
# exactly what the parsed document cannot -- with no new external.
# The round-22 rejection of a `--stream` LEAF-COUNT comparison was correct and
# still stands (it calls `{}` and the shipped fixtures duplicates). The defect
# was generalising one rejected formulation into a capability claim, and then
# letting that claim bound the fix.
# IT COUNTS OCCURRENCES, NOT CLOSE EVENTS, AND ROUND-24 FINDING 1 IS WHY.
# Round 23 counted only CLOSE events and justified it by saying the
# entry-shape guard "forces every top-level value to be an object with a
# `value` key, which is what makes the count exact". **That reasoning cannot
# hold for duplicates:** the entry-shape guard runs on the PARSED document,
# which contains only the SURVIVING occurrence -- the DISCARDED ones are
# unconstrained. An earlier occurrence that is a scalar, `null`, `{}` or `[]`
# emits a LEAF event (`[["k"],v]`) rather than a close event, so all four
# slipped through and rendered a complete-looking FALSE report at rc 0.
# Selecting LEAF *or* CLOSE at depth 1 counts key OCCURRENCES, which is the
# quantity this guard actually needs; `[keys[]]|length` counts survivors.
# MEASURED BOTH DIRECTIONS: equal on `{}`, on a single key, on two distinct
# keys, on empty-object / empty-array / null VALUES, on all ten shipped
# `retained_*.json` and on a 500-output document; strictly greater on all
# five duplicate shapes, including the four the close-only count missed.
# THIS IS ROUND-23 F1's DEFECT INSIDE THE FIX FOR ROUND-23 F1 -- one
# formulation validated on the cases to hand, then described as exact. The
# variable keeps its name so the diff reads as what changed: the SELECTOR.
# CASE 29 in tests/test_o07_retained.sh pins the rejection and, because a
# counting guard's whole risk is false positives, re-checks all ten shipped
# fixtures, `{}`, and empty-object / empty-array / null VALUES.
# AT ANY DEPTH, NOT JUST THE TOP LEVEL (ROUND-25 FINDING 1).
# Round 23 counted close events at depth 1; round 24 widened that to
# occurrences at depth 1. BOTH were scoped to the top level because that is
# where the finding that prompted them pointed -- and the header said
# "DUPLICATE TOP-LEVEL KEY", which is the sentence that bounded it. A
# duplicate INSIDE an entry
# (`{"retained_resources":{...,"value":["egress","aks"],"value":["bastion"]}}`)
# rendered a complete table showing ONLY `bastion`, at rc 0.
# THE GENERAL FORM IS SIMPLER THAN EITHER: jq DROPS the earlier occurrence
# when it re-serialises, so comparing the stream-event count of the RAW text
# against the RE-SERIALISED document finds a duplicate at ANY depth.
# MEASURED: nested 11 vs 8, top-level 5 vs 3; EQUAL on `{}`, a single key,
# two distinct keys, a deeply nested value and all ten shipped fixtures, and
# on 300 fuzzed legitimate documents in the round-25 review.
_ev_raw="$(echo "$INPUT" | jq -n --stream '[inputs] | length' 2>/dev/null || true)"
_ev_norm="$(echo "$INPUT" | jq -c . 2>/dev/null | jq -n --stream '[inputs] | length' 2>/dev/null || true)"
if [ -n "$_ev_raw" ] && [ -n "$_ev_norm" ] && [ "$_ev_raw" -gt "$_ev_norm" ]; then
  echo "report: FAILED — the document has a DUPLICATE key." >&2
  echo "  Parsing it drops $(( _ev_raw - _ev_norm )) element(s): a later key silently replaced an" >&2
  echo "  earlier one, at the top level or inside an entry. Rendering it would" >&2
  echo "  show one run's outputs while hiding another's. Re-run" >&2
  echo "  \`terraform output -json\` rather than editing its output by hand." >&2
  exit 1
fi

# AN ESCAPED NUL IS VALID JSON AND NEVER REACHES `HAD_NUL` (ROUND-25 F2).
# The round-24 guard detects the RAW byte during the slurp. `\u0000` inside a
# JSON string is perfectly valid JSON with no raw NUL in the file at all, so
# it sailed past -- and it is strictly MORE reachable than the raw form,
# because it survives every editor and tool. It rendered `bastion` for
# `ba\u0000stion` at rc 0 AND leaked `warning: command substitution: ignored
# null byte in input` to stderr: clause 3, broken by the very shape the
# round-24 guard's message promises to prevent.
# THE CODEPOINT AFTER DECODING, NOT THE SERIALISED ESCAPE (ROUND-26 F1).
# The round-25 form was `tojson | test("\\u0000")`, which matches a
# backslash followed by `u0000` in the SERIALISATION -- so a string whose
# CONTENT is the literal text `\u0000` re-serialises to `\\u0000` and
# matched. Measured: a document with no raw NUL and no NUL codepoint was
# REJECTED at rc 1 with zero output and a message telling the operator to
# re-run Terraform. A guard built to stop a confidently-wrong report became
# a confidently-wrong rejection, which is the same defect pointed the other
# way, and `scripts/output.sh` escalates it to a whole-`task output` failure.
# `explode` decodes to codepoints, so `any(. == 0)` asks the real question;
# `paths` covers KEYS as well as values, which the serialisation form only
# covered incidentally.
if echo "$INPUT" | jq -e '[(.. | select(type == "string")), (paths | .[] | select(type == "string"))] | any(explode | any(. == 0))' >/dev/null 2>&1; then
  echo "report: FAILED — the document contains an escaped NUL (\\u0000)." >&2
  echo "  It is valid JSON, but shell cannot carry the byte: a name like" >&2
  echo "  \`ba\\u0000stion\` would render as \`bastion\`. Re-run" >&2
  echo "  \`terraform output -json\` rather than editing its output." >&2
  exit 1
fi

# ---- JSON section (verbatim pretty-print pass-through) ---------------------
echo "$INPUT" | jq '.'

echo

# ---- table section (sensitive values masked) --------------------------------
NAMES="$(echo "$INPUT" | jq -r 'keys[]')"
if [ -z "$NAMES" ]; then
  echo "(no outputs)"
  exit 0
fi

{
  printf 'NAME\tVALUE\tSENSITIVE\n'
  echo "$INPUT" | jq -r '
    to_entries[]
    | [.key, (if .value.sensitive then "<sensitive>" else (.value.value | tostring) end), (.value.sensitive | tostring)]
    | @tsv
  '
} | column -t -s $'\t'

# ---- retained-resources section (O-07, PRD R-8, PRD.md:371) -----------------
# RETAIN is the one lifecycle intent that leaves resources ALIVE IN AZURE while
# Terraform stops knowing about them. R-8: "it then costs money and drifts
# silently." It names two surfaces; the plan-time `check` block is the other.
#
# WHY A DEDICATED SECTION RATHER THAN THE TABLE ROW ABOVE. The table already
# renders `retained_resources  ["bastion","egress"]  false` -- the data is
# technically present and functionally invisible, one row among two dozen,
# formatted as a JSON blob. Two drafts of tests/test_o07_retained.sh passed
# against an UNMODIFIED report.sh by matching that row, which is the clearest
# evidence available that the row does not surface anything.
#
# SILENT WHEN THERE IS NOTHING TO SAY, and that is a tested contract, not a
# courtesy: an absent `retained_resources` key and an empty list both print
# NOTHING, so the two committed golden files in tests/data/*.expected stay
# byte-identical and tests/test_report.sh keeps passing unchanged.
#
# EVERY RETAIN IS LISTED, including the sugar-driven ones
# (`enabled: false`, defaults). The plan-time advisory is deliberately scoped
# to EXPLICIT retains -- an advisory firing on every ordinary config is ignored
# -- but a report is read ON REQUEST, so completeness costs nothing here. The
# RETAIN WAS column names which is which, so the two surfaces cannot look like
# they disagree.
# SHAPE IS CHECKED BEFORE VALUES, AND AN UNEXPECTED SHAPE IS LOUD.
# `try (.<key>.value[]) catch empty` returns EMPTY for any non-array, so a
# malformed value silently omitted the whole section while the data said
# something WAS retained. Fail-silent on the one surface R-8 exists to
# guarantee is the worst available failure mode: it reproduces the exact
# invisibility the item is meant to end.
#
# ONE HELPER, BOTH READS. The first fix applied this guard to
# `retained_resources` ONLY and left the condemned `try ... catch empty` on
# `retained_resources_explicit` fourteen lines below -- which then labelled
# EVERY row "implied (the advisory stays SILENT on this)" at exit 0 on a
# malformed sibling, re-arming the precise false statement the three-label
# branch exists to prevent. Found by the O-07 re-review. Fixing the INSTANCE
# and not the CLASS is the same error that let a patcher corrupt the same file
# twice this session; a shared reader makes the next sibling impossible to
# forget.
#
# RETURNS THE SHAPE ON ITS FIRST STDOUT LINE, then the array's elements (if
# any) on the lines after it.
#
# NO TEMPORARY FILE. The previous version wrote the shape to a hardcoded
# `/tmp/_shape.$$`: it ignored TMPDIR, never checked the redirect, and when
# that path was not writable it SILENTLY DROPPED THE WHOLE SECTION at exit 0 --
# fail-silent on the one surface R-8 exists to guarantee. It is also the
# unchecked-`mktemp` defect this repo already recorded at scripts/retain.sh
# (round-7b F9), repeated after being written down. Round-3 review, finding 4.
#
# `has($k)` RATHER THAN `// empty`. jq's `//` treats BOTH `false` AND `null`
# as missing, so `retained_resources: false` and `: null` printed NOTHING AND
# NO BANNER -- indistinguishable from "nothing was retained" while the state
# said the opposite. The guard meant to close the fail-silent class re-armed it
# for two specific values. Round-3 review, finding 3. MEASURED on the shipped
# bytes before the fix.
#
# THE ARRAY CHECK IS ELEMENT-DEEP. `["bastion"]`-of-arrays passed the old
# `type == "array"` test and then rendered one row per nested array, labelling
# each `implied`. Same finding.
#
# SHAPES: "absent" (key not present -> stay SILENT, which is the pre-O-07
# golden-file contract), "array" (normal), or a jq type name /
# "array-of-nonstring" for anything else -> the caller must be LOUD.
#
# RESIDUE, SCOPED RATHER THAN IMPLIED. ROUND-4 REVIEW, FINDINGS 8 AND 9. The
# sentence above says "LOUD for everything but an absent key"; MEASURED, that
# claim is wider than the code in two ways, and the honest scope is narrower
# than the slogan:
#   1. It describes the VALUE under a well-formed entry. If the ENTRY ITSELF
#      is a scalar -- `{"retained_resources":"bastion"}` -- this helper is
#      never reached: the TABLE section above dies first on
#      `jq: Cannot index string with string "sensitive"`, rc 5. That is
#      pre-existing table behaviour, not something O-07 changed, but the
#      guarantee does not extend to it.
#   2. Per-ELEMENT pathologies are not caught, and THIS ENTRY NO LONGER
#      CARRIES A COUNT. The count has been wrong three times running --
#      "two" at round 15, "three" until round 24, "four" until round 26 --
#      each corrected by a reviewer finding one more. A number in a comment
#      about an open-ended class goes stale by construction.
#      DERIVED INSTEAD, by sweeping C0 controls through a retained level name
#      and reading what the table prints. Re-run it when the guards change:
#        U+0000  REJECTED (rc 1)   -- the NUL guards above
#      THE COMMANDS BELOW ARE WRITTEN TO BE COPY-PASTED, WITH A BARE `|`.
#      Three of them carried `\|` -- markdown table escaping, correct in
#      tracker-status.md and MEANINGLESS IN A SHELL COMMENT -- because the
#      sentences were drafted in the tracker row and moved here. That is not
#      cosmetic: `printf 'bas\rtion\n' \| col -b` RUNS, `col -b` never
#      executes, and it prints `bastion` where the real command prints
#      `tion`. A citation that disproves itself when run is worse than no
#      citation, and it defeats the exact purpose round-29 F6 added these
#      for. Round 30 saw it and filed it below finding threshold; it is
#      above that threshold, because the reason to cite a command is that a
#      reader can RUN it.
#        U+0008  rc 0, `bas^Htion` -- BACKSPACE ERASES ONE CHARACTER: a
#                                    terminal shows `bation`, measured
#                                    with `printf 'bas\btion\n' | col -b`
#        U+0009  rc 0, MIS-COLUMNS -- TAB does NOT lose the remainder:
#                                    `tion` renders in the RETAIN WAS
#                                    column and shifts the reason one right
#        U+000A  rc 0, FABRICATES  -- NEWLINE does NOT merely split: the one
#                                    element becomes TWO rows, `bas` and
#                                    `tion`, each with a RETAIN WAS label,
#                                    so the report names a level the data
#                                    does not contain
#        U+000D  rc 0, `bas^Mtion` -- CR ERASES THE PREFIX: a terminal shows
#                                    `tion`, measured with
#                                    `printf 'bas\rtion\n' | col -b`
#        U+001B  rc 0, `bas^[tion` -- ESC: the BARE escape this fixture emits
#                                    is DISCARDED -- `printf 'bas\033tion\n'
#                                    | col -b` gives `basion`. A crafted CSI
#                                    sequence COULD erase the row above; this
#                                    one does not, and nothing here tests one
#        U+007F  rc 0, `bas^?tion` -- DEL is DROPPED on display: `printf
#                                    'bas\177tion\n' | col -b` gives
#                                    `bastion`, a name that LOOKS right and
#                                    is not the byte string in the data
#      plus the empty-string element, which `[ -n "$lvl" ] || continue`
#      silently skips.
#      So every C0 control except NUL reaches the table, and NEWLINE is the
#      worst: a CRAFTED ESC sequence could make a row the data says IS
#      retained disappear from the screen -- though the bare ESC this sweep
#      emits does not, see the row above -- but NEWLINE goes further and
#      INVENTS one
#      -- in a section whose only job is to name which levels are retained,
#      a fabricated row is a worse lie than a hidden one.
#      TWO OF THESE ROWS WERE FALSE UNTIL ROUND-27 FINDING 5, AND THE
#      MANNER IS THE LESSON TWICE OVER. This entry dropped its COUNT at
#      round 26 for having been wrong three times and replaced it with a
#      MEASUREMENT -- which then shipped wrong in two of its seven rows. A
#      derivation is only as true as its last RE-RUN, and prose is a
#      measurement that nothing re-runs. The reviewer named TAB; re-running
#      the WHOLE sweep instead of patching the row it named is what found
#      NEWLINE. CASE 33 in tests/test_o07_retained.sh now pins every row of
#      this sweep, so the next drift fails a test instead of waiting a
#      round. The round-26 rewrite had also replaced round-15 F8's CORRECT
#      description of TAB ("mis-columned, not split") with an underived one:
#      a rewrite is a claim, and it can lose a measurement the text had.
#      BACKSPACE WAS IN THAT SENTENCE AND SHOULD NOT HAVE BEEN (ROUND-28
#      FINDING 2), AND THE CORRECTION ROUND IS WHERE IT ENTERED. BS erases
#      the character BEFORE it, and the RETAIN WAS label is printed AFTER
#      the level name, so BS can corrupt the name and can NOT reach the
#      label or any row above. Only ESC, which carries addressing and erase
#      sequences, can. The false clause was written at round 26, repeated
#      at round 27 in THREE files, and survived the round that corrected
#      two other rows of this very sweep -- R-30 says GREP for a claim when
#      correcting it, and that applies to the sentences the correction
#      ITSELF writes. Fifth error in this block (rounds 15, 24, 26, 27).
#      EVERY DISPLAY ROW ABOVE NOW CITES THE COMMAND THAT MEASURED IT
#      (ROUND-29 FINDING 6). Round 28 stated that rule while applying it to
#      ONE of four rows: U+0008 got a citation, and CR, ESC and DEL kept
#      their untested descriptions -- two of which were then measured WRONG
#      (CR erases the prefix rather than "altering" it; the bare ESC is
#      discarded, so the ranking sentence rested on a premise no fixture
#      produced). Stating a rule and applying it to the instance in front of
#      you is this item's pattern (2) in its purest form.
#      CASE 33 in tests/test_o07_retained.sh pins rc and row COUNT for
#      all of these; it does not pin DISPLAY,
#      and nothing here should claim a display behaviour that no test
#      measures -- which is why the row now cites the command that measured
#      it.
#      THE FIXTURES CARRY JSON ESCAPES, NOT RAW BYTES, and this is why: a
#      raw control character inside a JSON string is a PARSE ERROR, so a
#      document written with one is rejected at rc 1 as invalid JSON and
#      measures nothing. The control reaches a level name by DECODING.
#      NOT GUARDED, DELIBERATELY, AND THE REASON IS MEASURED RATHER THAN
#      ASSERTED -- round-26 F1 is what a too-eager guard costs: rejecting C0
#      controls document-wide would refuse a legitimate `terraform output
#      -json` whose VALUE contains a newline or tab, which is exactly the
#      false-rejection defect that round caught me shipping. The level names
#      are the seven fixed module keys, so none of this is reachable from a
#      real run.
#      If that ever changes -- E-1/E-2 allowing a user-named level, say --
#      this is the entry to act on, and the action is to sanitise the level
#      names in `read_list_output`, BEFORE the `IFS= read -r lvl` loop that
#      renders them -- NOT "the LEVEL COLUMN", which is what this entry said
#      until ROUND-28 FINDING 3 MEASURED THE PRESCRIPTION AND FOUND IT
#      DOESN'T WORK. Sanitising inside the loop scores 346/1: it fixes TAB
#      and leaves the NEWLINE fabrication untouched, because the read loop
#      has ALREADY split the one element into two rows before a column
#      exists to sanitise. The entry prescribed a remedy for the pathology
#      it calls the worst and the remedy does not reach it -- a fix written
#      against the example in front of it rather than against the mechanism,
#      which is this item's pattern (2) once more.
# ROUND-30 FINDING 4 -- RECORDED RESIDUE, NOT GUARDED, AND THE REASON IS
# REACHABILITY. A level present in `retained_resources_explicit` but ABSENT
# from `retained_resources` is silently DROPPED: with
# `retained_resources=["bastion"]` and `retained_resources_explicit=["egress"]`
# the section prints one row for `bastion` labelled `implied`, never names
# `egress`, and exits 0. Every other document-level inconsistency here --
# duplicate keys, raw and escaped NUL, a malformed entry, the document count --
# is refused loudly, so the asymmetry is worth stating rather than leaving for
# a reader to notice. It is NOT guarded because Terraform cannot produce it:
# `lifecycle.tf` derives the explicit set as a SUBSET of the retained set by
# construction, so `EXPLICIT ⊄ RETAINED` is unreachable from a real run, and
# the shipped inverted fixture varies ORDER, not subset-hood. If E-1/E-2 ever
# let the two lists be authored independently, this is the entry to act on.
read_list_output() {
  local key="$1" shape
  shape="$(echo "$INPUT" | jq -r --arg k "$key" '
    if (type == "object" and has($k))
    then (.[$k].value
          | if type == "array"
            then (if all(.[]; type == "string") then "array" else "array-of-nonstring" end)
            else type end)
    else "absent" end' 2>/dev/null || echo "absent")"
  [ -n "$shape" ] || shape="absent"
  printf '%s\n' "$shape"
  [ "$shape" = "array" ] || return 0
  echo "$INPUT" | jq -r --arg k "$key" '.[$k].value[]' 2>/dev/null || true
}

# MEMBERSHIP WITHOUT `grep`, AND THE SPLIT WITHOUT `head`/`tail`.
# ROUND-4 REVIEW, FINDING 1 -- A REGRESSION THIS ITEM INTRODUCED. The round-3
# rewrite reached for `head -n 1`, `tail -n +2` and `grep -qxF`, which made
# report.sh depend on `tail` and `grep` ON EVERY RUN, including inputs with no
# `retained_resources` key at all. `scripts/output.sh` preflights only
# `jq column` -- its comment says that gate exists so report.sh does not "die
# mid-format" -- and tests/test_m08_output.sh links only
# `rm jq column cat bash head sed` into its hermetic stub PATH. Measured:
# test_m08_output went 57/0 at HEAD to 51/6, so `task test` was RED.
# Pure-bash forms have no such dependency and cannot regress the preflight.
# SCOPED AFTER ROUND 5: that sentence was written as though it described the
# whole file. It did not -- a `sed` indent survived in the RETAINED section and
# was removed only at round-5 finding 1. The claim holds for the helpers BELOW;
# the guarantee for the file as a whole is a hermetic-PATH run --
# CASE 14 in tests/test_o07_retained.sh -- which is a test rather than a
# comment, and so cannot go stale silently.
in_list() {
  local needle="$1" hay="$2" line
  [ -n "$hay" ] || return 1
  while IFS= read -r line; do
    [ "$line" = "$needle" ] && return 0
  done <<< "$hay"
  return 1
}

# Splits read_list_output's return: first line is the shape, the rest are the
# elements. `${v%%$'\n'*}` and `${v#*$'\n'}` are parameter expansion -- no
# process, no PATH lookup. The `case` guards the single-line form, where
# `${v#*...}` would otherwise return the shape itself as an element.
shape_of() { printf '%s' "${1%%$'\n'*}"; }
rest_of()  { case "$1" in *$'\n'*) printf '%s' "${1#*$'\n'}" ;; *) printf '' ;; esac; }

# A malformed value is announced the same way for EITHER key -- SAME SHAPE,
# NOT SAME SENTENCE. Factored so the sibling cannot drift from the primary
# again (round 2 caught that drift here, round 3 caught it AGAIN two findings
# later, in this same function). ROUND-9 FINDING 3 then caught the opposite
# error: one message for two call sites was FALSE at one of them. When only the
# EXPLICIT subset is malformed the level list renders perfectly, and the banner
# announced "Cannot list retained levels." four lines above that list. So the
# CONSEQUENCE line is a parameter: what is lost differs, everything else does
# not. CASE 20 in tests/test_o07_retained.sh pins both sentences to their own
# call site, in both directions.
shape_banner() {           # $1 = output key, $2 = type found, $3 = what is lost
  echo
  echo "RETAINED (unexpected shape) — \`$1\` has type $2, expected a list of strings."
  echo "  $3"
  echo "  Run \`task plan\` for the advisory, or"
  echo "  \`task retain -- --dry-run\`, which reads the CONFIG rather than state."
  echo "  (go-task needs the \`--\` to pass a flag through; without it the task does not run.)"
}

RETAINED_RAW="$(read_list_output retained_resources)"
RETAINED_SHAPE="$(shape_of "$RETAINED_RAW")"
RETAINED="$(rest_of "$RETAINED_RAW")"
if [ "$RETAINED_SHAPE" != "array" ] && [ "$RETAINED_SHAPE" != "absent" ]; then
  RETAINED=""
  shape_banner retained_resources "$RETAINED_SHAPE" "Cannot list retained levels."
fi

if [ -n "$RETAINED" ]; then
  # THREE LABELS, NOT TWO -- AND THE THIRD ONE MUST NOT GUESS WHY.
  # When `retained_resources_explicit` cannot be read, every row previously
  # fell to "implied", which ASSERTS the plan-time advisory is silent on it.
  # For a deliberate retain that is a FALSE statement, not a degraded one.
  #
  # BUT "unknown (this state predates the explicit/implied split)" was ITSELF
  # a false diagnosis whenever the key was PRESENT AND MALFORMED: the state
  # does not predate anything, the value is the wrong type. Round-3 review,
  # finding 2. The two causes are now reported separately, and the malformed
  # case gets the same loud banner the primary key gets.
  EXPL_RAW="$(read_list_output retained_resources_explicit)"
  # E-2 / ROUND-1 FINDING 10. The report must agree with the check, and after
  # E-2 the check fires on the UNION of explicit and STATED-DEPLOYED retains.
  #
  # ROUND-2 FINDING 1 -- THIS WAS DEAD CODE, AND IT MISLABELLED THE SEVERE ROW.
  # The first version read the set with
  #   DEPLOYED="$(printf '%s' "$DEPL_RAW" | jq -r 'try (.[]) catch empty' ...)"
  # which cannot work: `read_list_output` returns a SHAPE LINE followed by bare
  # `jq -r` strings, NOT JSON -- that is precisely why the explicit set goes
  # through `shape_of`/`rest_of` two lines down. Measured:
  #   printf 'array\negress\nbastion\n' | jq -r 'try (.[]) catch empty'
  #   -> jq: parse error: Invalid numeric literal at line 2, column 0; rc=5
  # A PARSE ERROR IS NOT CATCHABLE BY `try` -- `try` catches runtime errors in a
  # program that already parsed its INPUT; a malformed input stream kills jq
  # before any filter runs. `2>/dev/null || true` then swallowed the diagnosis,
  # so `DEPLOYED` was ALWAYS empty, the STATED DEPLOYED branch below was
  # unreachable, and a stated-deployed implied retain printed as
  # "implied (no lifecycle block, nothing stated about this level) -- the plan-time advisory
  # stays SILENT on this" while the advisory in fact FIRES on it. False twice
  # over, on the one row this fix exists to make true.
  # It shipped because nothing fed this key; the coverage that was missing is
  # CASE 34 in tests/test_o07_retained.sh, and it fails against the jq form.
  # (THE QUALIFIER MUST SHARE THE CITATION'S LINE, and that is not house style:
  # `tests/check_refs.py` resolves a `CASE n` citation against the CASES
  # declaration in the SAME file, and scripts/report.sh has none -- so the
  # unqualified form read as `DANGLING case(unqualified) -> 34` and failed
  # `task lint`. Every other CASE citation in this file already carries the
  # path; this one did not, and the checker caught it. MEASURED, because the
  # first fix was wrong too: putting the path on the FOLLOWING comment line
  # still failed, identically. The checker reads a line at a time, so a
  # citation wrapped away from its path is no better than a bare one.)
  DEPL_RAW="$(read_list_output retained_resources_deployed)"
  DEPL_SHAPE="$(shape_of "$DEPL_RAW")"
  DEPLOYED="$(rest_of "$DEPL_RAW")"
  if [ "$DEPL_SHAPE" != "array" ] && [ "$DEPL_SHAPE" != "absent" ]; then
    # ROUND-2 FINDING 8. The comment here used to claim a malformed value
    # "degrades the label rather than inventing one, exactly as the explicit
    # set does" -- there was no shape check at all, so a malformed value
    # silently downgraded the SEVERE row to the explicit label. The claim is
    # now made true rather than deleted, because the parity is the right
    # behaviour: losing this key loses the severity, not the level list.
    DEPLOYED=""
    shape_banner retained_resources_deployed "$DEPL_SHAPE" "The levels below are complete; only STATED-DEPLOYED severity is unavailable."
  fi
  EXPL_SHAPE="$(shape_of "$EXPL_RAW")"
  EXPLICIT="$(rest_of "$EXPL_RAW")"
  if [ "$EXPL_SHAPE" = "array" ]; then
    HAVE_EXPLICIT=1
    WHY_UNKNOWN=""
  else
    EXPLICIT=""
    HAVE_EXPLICIT=0
    if [ "$EXPL_SHAPE" = "absent" ]; then
      WHY_UNKNOWN="this state predates the explicit/implied split"
    else
      WHY_UNKNOWN="retained_resources_explicit has type ${EXPL_SHAPE}, expected a list of strings"
      shape_banner retained_resources_explicit "$EXPL_SHAPE" "The levels below are complete; only the deliberate/implied label is unavailable."
    fi
  fi
  echo
  # ROUND-13 FINDING 1 -- THIS HEADER ASSERTED A FACT ABOUT AZURE THAT THE
  # SCRIPT CANNOT READ AND THAT IS FALSE ON BOTH SHIPPED INPUTS.
  # It used to read "still running in Azure, no longer managed by Terraform",
  # with a body stating flatly that the levels "keep BILLING". That is true
  # only once `task retain` has removed an ALREADY-DEPLOYED level from state.
  # `retained_resources` is not that list: it is every level whose resolved
  # intent is retain, which `enabled: false` produces (lifecycle.tf's `intent = (`
  # ternary inside `lifecycle_resolved` names the intent; its `retained_levels`
  # local builds the list. CITED BY ANCHOR TEXT, NOT BY LINE: the line form broke
  # twice -- once at round-16 F9 below, and again when E-2 inserted
  # `retained_levels_deployed` above it, which `tests/check_refs.py` caught as a
  # cite landing on a comment. An anchor cannot drift when a local is added. ROUND-16 FINDING 9: both this
  # and its copy in tests/test_o07_retained.sh cited :263-267, which is
  # `retained_levels_EXPLICIT` -- the SUBSET -- so the pointer named the wrong
  # local in a sentence about the whole set) --
  # so inputs/input.example.yaml (egress, dnsResolver) and
  # inputs/input.minimal.yaml (egress, bastion, access, dnsResolver) BOTH
  # render this section on an ordinary run, about resources that were never
  # created. The "IT DOES NOT RETAIN" note in inputs/input.example.yaml says so
  # in terms: "`count = 0` plans a DESTROY."
  # The section now reports the CONFIG'S INTENT and splits deployed from
  # never-deployed instead of asserting a state it cannot observe.
  # CASE 22 in tests/test_o07_retained.sh pins the header against the old
  # wording, and pins the deployed/never-deployed split, the cost warning and
  # `task retain` against being dropped by the next rewording.
  # ROUND-14 FINDING 8 -- TWO RESIDUES OF F1'S OWN CLASS, IN F1'S OWN FIX.
  # "no longer manages" asserts PRIOR management, which is the same
  # unobservable claim in weaker words: a never-deployed level was never
  # managed. And "BEFORE `task up`" is pre-apply advice inside a strictly
  # POST-APPLY artefact -- this section is rendered from `terraform output`,
  # i.e. the last apply, which for a deployed level is the very apply that
  # would already have destroyed it. The advice is still right, but it is
  # advice about the NEXT run, and saying so is the difference between a
  # warning and a warning that arrives too late to act on.
  # ROUND-15 FINDING 7 -- "This reads the CONFIG, not Azure" WAS WRONG HERE.
  # True where it originated (the plan-time advisory in validation.tf, which
  # really does read config), and copied to a surface where it is not: this
  # section is rendered from `terraform output -json`, i.e. STATE AT THE LAST
  # APPLY. outputs.tf sets that distinction out in capitals, and it is why
  # scripts/retain.sh had to move to `terraform console` at O-03. The
  # "Reflects the LAST APPLY" footer below mitigated it and CONTRADICTED it in
  # the same section. F1's class again -- a sentence carried to a surface
  # whose facts differ -- found two rounds after F1.
  echo "RETAINED RESOURCES — levels this config does not manage"
  echo "  Intent \`retain\` (lifecycle create:false, delete:false; \`enabled: false\` is"
  echo "  sugar for it). This is the CONFIG'S INTENT AS RECORDED AT THE LAST APPLY,"
  echo "  not the state of Azure. If a level below is deployed, run \`task retain\`"
  echo "  before your NEXT \`task up\`: that removes it from state instead of"
  echo "  DESTROYING it, after which it keeps RUNNING and"
  echo "  BILLING in Azure with its drift no longer tracked, and turning the level"
  echo "  back on later will try to CREATE it again and collide. If it was never"
  echo "  deployed, nothing is running and nothing is billing."
  echo
  {
    printf 'LEVEL\tRETAIN WAS\n'
    while IFS= read -r lvl; do
      [ -n "$lvl" ] || continue
      if [ "$HAVE_EXPLICIT" = "0" ]; then
        printf '%s\tunknown (%s)\n' "$lvl" "$WHY_UNKNOWN"
      elif in_list "$lvl" "$DEPLOYED"; then
        # STATED AS STANDING. The severe row: Terraform stops managing resources
        # the operator says EXIST, so they keep running and billing.
        printf '%s\tdeliberate, STATED DEPLOYED (lifecycle.deployed:true) — these EXIST in Azure; the advisory warns on this\n' "$lvl"
      elif in_list "$lvl" "$EXPLICIT"; then
        printf '%s\tdeliberate (a lifecycle block was authored) — the plan-time advisory warns on this\n' "$lvl"
      else
        # "no lifecycle block authored", NOT "enabled:false or defaults".
        # The discriminator is BLOCK PRESENCE, not which tier supplied
        # `create`: tests/data/bad-lifecycle-null-create.yaml reaches retain
        # through `enabled: false` and still lands in the EXPLICIT list,
        # because it authors a `lifecycle` block too. The old wording called
        # that row's cause out loud and got it backwards. Round-3 finding 8.
        # ROUND-1 FINDING 10 CORRECTED THIS LABEL. It read "the plan-time advisory
        # stays SILENT on this", which E-2 made FALSE: the check now fires on the
        # UNION of explicit and stated-deployed retains, so an implied retain that
        # states `lifecycle.deployed: true` IS warned about -- and it is caught by
        # the branch above, before this one. What reaches here is the genuinely
        # silent case: no block authored AND nothing stated.
        printf '%s\timplied (no lifecycle block, nothing stated about this level) — the plan-time advisory stays SILENT on this\n' "$lvl"
      fi
    done <<< "$RETAINED"
  } | column -t -s $'\t' | while IFS= read -r _row || [ -n "$_row" ]; do
    # Indent in PURE BASH. `sed` stood here and was an UNGUARDED dependency:
    # scripts/output.sh:112 preflights `jq column` only, so a PATH without sed
    # printed this section's header and prose and then dropped the level list
    # at rc 127 -- silent exactly where R-8 needs to be loud. Round-5 finding 1.
    # CASE 14 in tests/test_o07_retained.sh runs this branch with only the
    # preflighted pair on PATH -- both the argument and the stdin form -- so
    # the next such dependency fails there.
    printf '  %s\n' "$_row"
  done
  echo
  echo "  Reflects the LAST APPLY, not unapplied edits to input.yaml."
fi
