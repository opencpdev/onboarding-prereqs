#!/usr/bin/env python3
# =============================================================================
# PreToolUse hook — refuse the process-polling shapes that MECHANICALLY cannot
# work, so the "wait on the artefact" rule has a backstop.
#
# WHY THIS EXISTS. `pgrep -f` matches the full command line INCLUDING THE
# CALLER'S OWN, so `until ! pgrep -f my_job; do sleep 5; done` finds itself and
# waits forever. That exact line cost the operator ten hours: the job had died
# two seconds after launch and had written the reason to line one of its log,
# while the wait reported "still running" all day. `pkill -f` self-matches the
# same way and killed the invoking shell. Building the pattern at runtime so it
# "cannot match itself" does NOT help — the literal is still in the waiting
# command's own argv. The rule and its reasoning live in the track's CLAUDE.md
# under the verification discipline; this file only enforces the subset that is
# broken by construction.
#
# SCOPE IS DELIBERATELY NARROW — it refuses SELF-MATCHING shapes, not every
# process inspection:
#   * a wait LOOP driving pgrep/pkill/killall, or `ps | grep`   -> refused
#   * killing by command-line PATTERN (`pkill -f`, `killall --full`) -> refused
#   * a ONE-SHOT `pgrep -f` (diagnosis, not waiting)            -> allowed
#   * `until ! ps -p "$PID"` — PID-based, cannot self-match     -> allowed
# The wider rule (waiting on a process answers "is something running", not
# "did the work succeed") is discipline, not something a matcher can police.
# Refusing more than is broken would make this hook the thing people disable.
#
# QUOTED TEXT IS NOT A COMMAND. Single- and double-quoted spans are stripped
# before matching, so `grep -n 'pgrep -f' file` and `echo "until ! pgrep ..."`
# are not refused. Tokens count only at COMMAND POSITION, so `foo --pgrep` and
# a filename containing "pkill" are ignored too.
#
# FAILS OPEN, ON PURPOSE. Any parse problem allows the call. That is the
# opposite of the fail-CLOSED rule this repo applies to destroy gates, and the
# asymmetry is the reason: a destroy gate that guesses wrong destroys
# infrastructure, while a hook that guesses wrong blocks every shell command in
# the session. Missing one warning is cheap; a wedged session is not.
#
# HOOKS LOAD AT SESSION START. Editing this file or .claude/settings.json does
# nothing for the session that made the change — verify with a fresh session.
# The session that first wired this up probed `until ! pgrep -f zzz-no-such-job`
# and it RAN, printing three pids for a nonexistent job: the probe's own
# `timeout`, `bash -c` and subshell. That is the bug, reproduced live.
#
# Self-test: `.claude/hooks/no-process-polling.sh --selftest` (all cases, both
# directions — the ALLOW half is the over-refusal control and is the half that
# catches a matcher grown too greedy).
# =============================================================================
import json
import os
import re
import sys

PROC_CMDS = ("pgrep", "pkill", "killall")
LOOP_KW = re.compile(r"(?:^|[\s;|&(){}])(?:while|until)(?=[\s;|&(){}]|$)")
WATCH = re.compile(r"(?:^|[\s;|&(){}])watch(?=[\s;|&(){}]|$)")
PATTERN_FLAG = re.compile(r"(?:^|\s)(?:-[A-Za-z]*f[A-Za-z]*|--full)(?=[\s=]|$)")
SPLIT = re.compile(r"\|\||&&|[;|&\n(){}]")
# `ps | grep` is one SHAPE spanning a pipe, so it is matched on the whole
# command line — SPLIT has already cut the pipe apart by the time segments are
# inspected, which is why a per-segment check for it silently never fired.
PS_GREP = re.compile(r"(?:^|[\s;|&(){}])ps\b[^|;&\n]*\|\s*(?:grep|egrep|fgrep)\b")
LEAD_KW = re.compile(r"^(?:!|do|then|else|elif|if|while|until|time|exec|env|sudo|nohup|watch)\s+")
LEAD_ASSIGN = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=\S*\s+")
SHELL_DASH_C = re.compile(
    r"\b(?:ba|z|da)?sh\s+(?:-[A-Za-z]+\s+)*-c\s+('[^']*'|\"[^\"]*\")")


def strip_quotes(text):
    """Remove single- and double-quoted spans: quoted text is data, not a command."""
    out = []
    i, n = 0, len(text)
    while i < n:
        c = text[i]
        if c == "\\" and i + 1 < n:
            i += 2
            continue
        if c in "'\"":
            i += 1
            while i < n and text[i] != c:
                i += 2 if (c == '"' and text[i] == "\\") else 1
            i += 1
            out.append(" ")
            continue
        out.append(c)
        i += 1
    return "".join(out)


def segments(text):
    """Split into command positions and return each segment's leading command."""
    found = []
    for seg in SPLIT.split(text):
        seg = seg.strip()
        while True:
            new = LEAD_KW.sub("", seg, count=1)
            new = LEAD_ASSIGN.sub("", new, count=1)
            if new == seg:
                break
            seg = new.strip()
        if not seg:
            continue
        head = seg.split()[0]
        found.append((os.path.basename(head), seg))
    return found


def verdict(command, depth=0):
    """Return a refusal reason, or None to allow."""
    # `bash -c '<cmd>'` is the ONE place a quoted span IS a command, so it is
    # analysed recursively before the quotes are stripped. Found by trying to
    # build a SAFE live probe of this hook: `timeout 3 bash -c '<denied shape>'`
    # is how such a shape actually gets typed, and stripping quotes made it
    # invisible — the matcher would have allowed the very line it exists to
    # refuse, and the self-test would have kept saying 23/23.
    if depth < 3:
        for inner in SHELL_DASH_C.findall(command):
            reason = verdict(inner[1:-1], depth + 1)
            if reason:
                return reason
    bare = strip_quotes(command)
    segs = segments(bare)
    looping = bool(LOOP_KW.search(bare)) or bool(WATCH.search(bare))

    for name, seg in segs:
        # kill-by-pattern: self-matching AND destructive, loop or not.
        if name in ("pkill", "killall") and PATTERN_FLAG.search(seg[len(name):]):
            return (
                "`%s` by command-line PATTERN matches the caller's own command line, so it "
                "can kill this shell — it has done exactly that in this repo (exit 144). "
                "Resolve the PID first and kill by PID." % name
            )
        if looping and name in PROC_CMDS:
            return (
                "this waits on a PROCESS: `%s` matches the full command line including this "
                "command's own, so the loop finds itself and never ends. Wait on the ARTEFACT "
                "instead — read the job's log or marker file, or use the harness's background "
                "mechanism and its completion notification — and treat a missing/empty log as "
                '"I cannot tell", never as success. A one-shot `%s` for diagnosis is fine; a '
                "loop is not." % (name, name)
            )
        if looping and name == "ps" and PS_GREP.search(bare):
            return (
                "`ps | grep` in a wait loop matches this command's own line (the grep pattern "
                "is in its argv), so the loop can never end. Wait on the job's log or marker "
                "file instead, and fail closed when it says nothing."
            )
    return None


SELFTEST = [
    # (must_deny, tool_name, command)
    (True,  "Bash", "until ! pgrep -f schema_verify_battery; do sleep 5; done"),
    (True,  "Bash", "while pgrep -f foo >/dev/null 2>&1; do sleep 2; done"),
    (True,  "Bash", "pkill -f schema_verify_battery"),
    (True,  "Bash", "pkill --full foo"),
    (True,  "Bash", "killall --full foo"),
    (True,  "Bash", "while ps aux | grep -q myjob; do sleep 1; done"),
    (True,  "Bash", "watch pgrep -f myjob"),
    (True,  "Bash", "until ! PATTERN=x pgrep -f myjob; do sleep 5; done"),
    (True,  "Bash", "cd /tmp && until ! pgrep -f myjob; do sleep 5; done"),
    # ALLOW — the over-refusal control half.
    (False, "Bash", "pgrep -f schema_verify_battery"),
    (False, "Bash", "pgrep -f myjob || echo 'not running'"),
    (False, "Bash", "grep -rn 'pgrep -f' .claude/hooks/"),
    (False, "Bash", 'echo "until ! pgrep -f x; do sleep 5; done" > notes.txt'),
    (False, "Bash", "until [ -f /tmp/done.marker ]; do sleep 5; done"),
    (False, "Bash", "until grep -q DONE job.log; do sleep 5; done"),
    (False, "Bash", 'while read -r l; do echo "$l"; done < job.log'),
    (False, "Bash", 'until ! ps -p "$PID" >/dev/null; do sleep 5; done'),
    (False, "Bash", "killall myjob"),
    (False, "Bash", "kill -TERM 12345"),
    (False, "Bash", "tail -f job.log | grep -q DONE"),
    (False, "Bash", "ls /tmp/pkill-f-notes"),
    (False, "Bash", "python3 -c \"print('pkill -f')\""),
    (False, "Read", "until ! pgrep -f myjob; do sleep 5; done"),
    # `bash -c` — the one context where a quoted span is a command.
    (True,  "Bash", "timeout 3 bash -c 'while pgrep -f zzz >/dev/null; do sleep 1; done'"),
    (True,  "Bash", 'bash -c "pkill -f myjob"'),
    (True,  "Bash", "nohup sh -c 'until ! pgrep -f myjob; do sleep 5; done' &"),
    (False, "Bash", "bash -c 'until grep -q DONE job.log; do sleep 5; done'"),
    (False, "Bash", "grep -rn 'bash -c' notes.md"),
]


def selftest():
    bad = 0
    for must_deny, tool, cmd in SELFTEST:
        got = verdict(cmd) is not None if tool == "Bash" else False
        if got != must_deny:
            bad += 1
            print("  MISMATCH: expected %s, got %s for %s: %s"
                  % ("DENY" if must_deny else "ALLOW",
                     "DENY" if got else "ALLOW", tool, cmd))
    total = len(SELFTEST)
    denies = sum(1 for d, _, _ in SELFTEST if d)
    print("no-process-polling selftest: %d/%d cases as expected "
          "(%d must-deny, %d must-allow — the allow half is the over-refusal control)"
          % (total - bad, total, denies, total - denies))
    return 1 if bad else 0


def main():
    if "--selftest" in sys.argv[1:]:
        return selftest()
    try:
        payload = json.load(sys.stdin)
        if payload.get("tool_name") != "Bash":
            return 0
        command = payload.get("tool_input", {}).get("command") or ""
        reason = verdict(command)
    except Exception:
        return 0  # fail OPEN — see the header.
    if not reason:
        return 0
    msg = ("REFUSED by .claude/hooks/no-process-polling.sh — %s\n"
           "See the track's CLAUDE.md: \"WAIT ON THE ARTEFACT, NEVER ON A PROCESS\"." % reason)
    print(json.dumps({"hookSpecificOutput": {
        "hookEventName": "PreToolUse",
        "permissionDecision": "deny",
        "permissionDecisionReason": msg,
    }}))
    sys.stderr.write(msg + "\n")
    return 2


if __name__ == "__main__":
    sys.exit(main())
