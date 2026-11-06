#!/usr/bin/env python3
"""tests/data/pty_drive.py -- drive an interactive script on a REAL pty and
emit a byte-stable transcript.  Written for O-08's golden tests of
scripts/approve.sh, which refuses to run unless stdin is a terminal (U7).

WHY NOT `script -qec`, which the rest of this repo uses.  `script` writes the
whole of its own stdin to the pty master at start-up, so the LINE DISCIPLINE
ECHOES the answers back before the child has printed anything, and the
transcript opens with a block of bare `y`/`n`/`a` lines.  Measured 110 times
(50 without `stty -echo`, 60 with) it was byte-identical every run -- but it is
an ORDERING RACE between two processes, not a guarantee, and a golden file is
the one place where "it has not flaked yet" is not good enough.  `stty -echo`
inside the command does NOT fix it: the echo has already happened by the time
that runs, which is why both arms hashed the same.

THIS DRIVER REMOVES THE RACE INSTEAD OF MEASURING IT, two ways:
  * ECHO is turned off on the SLAVE's termios BEFORE the child is spawned, so
    an answer can never appear in the transcript at all; and
  * an answer is written only AFTER the prompt that asks for it has been read,
    so the interleaving is causally fixed rather than merely usually right.
ONLCR is cleared for the same reason -- without it every "\\n" the child writes
comes back as "\\r\\n" and the golden would pin a terminal artefact.
Measured on this driver: 150 runs of tests/test_o08_golden.sh's CASE 3 command
-- 60 idle and 90 under 6-way parallel load -- produced ONE hash.

STDERR SHARES THE PTY BY DEFAULT, deliberately: that is what an operator at a
terminal sees, and approve.sh's refusals go to stderr while its rows go to
stdout.  --stderr-file OVERRIDES THAT for the cases that must tell the two
apart: it gives fd 2 its own file while stdin and stdout stay on the pty, so
approve.sh:456's tty gate still sees a terminal and the prompts still arrive
here.  THIS PARAGRAPH SAID "a test that needs the two streams apart must run
the non-tty path", WHICH STOPPED BEING TRUE WHEN --stderr-file WAS ADDED AT
ROUND 39 and was still saying it at round 40 (R40-F2) -- and it mattered,
because the refusals reached only through the walk cannot run the non-tty
path at all.

A DRIVER THAT SILENTLY PRODUCES AN EMPTY TRANSCRIPT WOULD STILL PASS a golden
captured from it, so `--selftest` pins the properties the goldens rest on --
the child sees a tty, no echo, no CR, the child's own exit status, that
answers are fed ONE PROMPT AT A TIME rather than all at once, that
--eof-when-spent really delivers EOF (and does NOT pre-empt an answer that
is still available), and that a TIMEOUT is marked in the transcript so a
hang can never read as a clean run
-- against known commands rather than against approve.sh.  THIS SENTENCE SAID
"the four properties" AND NAMED FOUR while the selftest ran ten checks over
more than four; tests/test_o08_golden.sh's copy of it was corrected at round
18 and this one was not, which is R-30's grep-for-it rule failing on the
second copy (R19-F10).  The live figure is EXPECT_CHECKS in that suite, which
the selftest's own output is compared against.  `/hooks`'s lesson applies here
too: a tool nobody proved is decoration.

Usage:  pty_drive.py [--answer A]... [--eof-when-spent] [--prompt STR]
                    [--stderr-file PATH] -- CMD [ARG]...
        pty_drive.py --selftest

--prompt WAS MISSING FROM THIS BLOCK UNTIL R45-F8, AND IT IS A LIVE WIRED FLAG
(see the argparse call below, which passes it straight into drive()). R40-F2
raised exactly this defect, added --stderr-file and --eof-when-spent, and left
--prompt out -- a half-applied fix to a usage block, which is the same shape as
the half-applied correction recorded at tests/test_o08_golden.sh's R18-F8.
Exits with the child's own status; a timeout exits 99 after dumping what it
has, because a driver that hangs forever is a worse failure than a red test.
"""
import argparse
import os
import select
import signal
import sys
import termios
import time

TIMEOUT = 60.0


def drive(cmd, answers, prompt="> ", timeout=TIMEOUT, eof_when_spent=False,
          stderr_file=None):
    """Run `cmd` on a pty, feeding one answer each time the output ENDS with
    `prompt`. Returns (transcript, rc); rc is 99 on timeout.

    `eof_when_spent` SENDS EOF ONCE THE ANSWERS RUN OUT, instead of going
    quiet and letting the child block to the timeout.  A subject that asks
    more questions than it was given answers has a REFUSAL path, and that
    path is unreachable from a driver that merely stops typing: the child
    sits in read(2) until TIMEOUT and the transcript records a hang rather
    than the refusal.  Round 25 proposed closing scripts/approve.sh's
    nobody-left-to-ask verdict with "a pty run with fewer answers than
    items", measured that it produced `pty_drive: TIMEOUT` rc 99, and
    recorded the proposal as rejected -- correctly for the driver AS IT
    THEN STOOD.  For eight rounds after that the gap was then described as
    belonging to "a different file", which was wrong twice over: this file
    is part of the same Tracker item, and the fix is nine lines.
    EOF IS SENT AS VEOF (0x04), NOT BY CLOSING THE MASTER.  The master is
    one fd for both directions, so closing it to signal EOF would also end
    our own reading and truncate the very transcript the refusal has to
    appear in.  The slave is in canonical mode, where a 0x04 at the start
    of a line makes the pending read(2) return 0 -- exactly the EOF a
    closed pipe or a shut terminal delivers, which is the condition the
    subject's refusal is written for.
    """
    import pty

    master, slave = pty.openpty()
    attrs = termios.tcgetattr(slave)
    attrs[0] &= ~termios.ICRNL           # iflag: no CR->NL on input
    attrs[1] &= ~termios.ONLCR           # oflag: no NL->CRNL on output
    attrs[3] &= ~(termios.ECHO | termios.ECHOE | termios.ECHOK | termios.ECHONL)
    termios.tcsetattr(slave, termios.TCSANOW, attrs)

    pid = os.fork()
    if pid == 0:                          # child
        try:
            os.close(master)
            os.setsid()
            try:
                import fcntl
                fcntl.ioctl(slave, termios.TIOCSCTTY, 0)
            except Exception:
                pass
            os.dup2(slave, 0)
            os.dup2(slave, 1)
            # STDERR OFF THE TERMINAL, ON REQUEST. stdin and stdout stay on the
            # pty because approve.sh's `[ ! -t 0 ]` gate (scripts/approve.sh:456)
            # must still see a terminal and this driver must still SEE the
            # prompts it answers; only fd 2 is diverted. That is what makes a
            # golden able to say WHICH STREAM a message went to -- on the merged
            # transcript, dropping a `>&2` is invisible by construction, which
            # round 39 measured as 23 of 43 `>&2` sites uncatchable by any suite.
            if stderr_file is not None:
                efd = os.open(stderr_file,
                              os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o644)
                os.dup2(efd, 2)
                if efd > 2:
                    os.close(efd)
            else:
                os.dup2(slave, 2)
            if slave > 2:
                os.close(slave)
            os.execvp(cmd[0], cmd)
        except Exception:
            pass
        os._exit(127)

    os.close(slave)
    pending = list(answers)
    chunks = []
    seen = ""
    end = time.time() + timeout
    while True:
        remaining = end - time.time()
        if remaining <= 0:
            os.kill(pid, signal.SIGKILL)
            os.waitpid(pid, 0)
            os.close(master)
            return "".join(chunks) + "\npty_drive: TIMEOUT\n", 99
        r, _, _ = select.select([master], [], [], min(0.25, remaining))
        if r:
            try:
                data = os.read(master, 65536)
            except OSError:
                data = b""
            if not data:
                break
            text = data.decode("utf-8", "replace")
            chunks.append(text)
            seen += text
            while pending and seen.endswith(prompt):
                os.write(master, (pending.pop(0) + "\n").encode())
                seen = ""
            # ANSWERS SPENT AND STILL BEING ASKED -> EOF, once.
            if eof_when_spent and not pending and seen.endswith(prompt):
                os.write(master, b"\x04")
                seen = ""
        else:
            wpid, status = os.waitpid(pid, os.WNOHANG)
            if wpid == pid:
                # DRAIN BEFORE REPORTING. The child can exit with bytes still
                # in the pty buffer; returning at waitpid() would truncate the
                # transcript at a point that depends on scheduling.
                # MEASURED, NOT ASSUMED, AND THE MEASUREMENT IS UNFLATTERING:
                # on Linux this branch is DEAD. Instrumenting both exits and
                # running the whole O-08 suite recorded 22 returns through the
                # EOF path at the `if not data: break` above and ZERO through
                # here, because the master reports readable-with-zero-bytes
                # once the last slave fd closes, so the loop always leaves by
                # EOF and the drain never runs. It is kept as defence for a
                # platform whose master does not report that EOF (where the
                # select would instead time out and reach this waitpid), NOT
                # because it is load-bearing here. Neutering it entirely
                # leaves the suite at its full score and this selftest at its
                # own -- which is precisely why that fact is written down
                # rather than left for the next reader to rediscover.
                while True:
                    r2, _, _ = select.select([master], [], [], 0.1)
                    if not r2:
                        break
                    try:
                        data = os.read(master, 65536)
                    except OSError:
                        data = b""
                    if not data:
                        break
                    chunks.append(data.decode("utf-8", "replace"))
                os.close(master)
                return "".join(chunks), os.waitstatus_to_exitcode(status)
    _, status = os.waitpid(pid, 0)
    os.close(master)
    return "".join(chunks), os.waitstatus_to_exitcode(status)


def selftest():
    passed = failed = 0

    def check(desc, got, want):
        nonlocal passed, failed
        if got == want:
            passed += 1
            print("PASS: %s" % desc)
        else:
            failed += 1
            print("FAIL: %s (got %r, want %r)" % (desc, got, want))

    out, rc = drive(["/bin/sh", "-c", "printf 'hello\\nworld\\n'"], [])
    check("a plain transcript is verbatim", out, "hello\nworld\n")
    check("and carries no CR", "\r" in out, False)
    check("and reports the child's rc", rc, 0)

    out, rc = drive(["/bin/sh", "-c", "exit 7"], [])
    check("a non-zero exit is passed through", rc, 7)

    out, rc = drive(["/bin/sh", "-c", "test -t 0 && test -t 1 && echo TTY"], [])
    check("the child sees a terminal on stdin AND stdout", out, "TTY\n")

    # --stderr-file: fd 2 LEAVES the terminal while fds 0 and 1 stay on it.
    # BOTH DIRECTIONS ARE PINNED, because a diversion that merely emptied the
    # transcript would pass a one-sided check while losing the message entirely.
    import tempfile
    with tempfile.NamedTemporaryFile(suffix=".err", delete=False) as _tf:
        _ep = _tf.name
    out, rc = drive(["/bin/sh", "-c", "echo OUT; echo ERR >&2"], [],
                    stderr_file=_ep)
    check("with --stderr-file the transcript keeps ONLY stdout", out, "OUT\n")
    check("and stderr lands in the file, not the transcript",
          open(_ep).read(), "ERR\n")
    out, rc = drive(["/bin/sh", "-c",
                     "test -t 0 && test -t 1 && test ! -t 2 && echo SPLIT"],
                    [], stderr_file=_ep)
    check("stdin and stdout stay terminals while stderr does not", out, "SPLIT\n")
    os.unlink(_ep)

    # THE ANSWER MUST NOT APPEAR unless the child itself prints it: that is
    # the whole reason this file exists instead of `script -qec`.
    out, rc = drive(
        ["/bin/sh", "-c", "printf 'ask> '; read a; printf '\\ngot[%s]\\n' \"$a\""],
        ["yes"],
    )
    check("the answer is not echoed by the line discipline", out, "ask> \ngot[yes]\n")

    # ORDERING IS CAUSAL, not lucky: the second prompt cannot be answered
    # before it has been read, so the transcript is fixed by construction.
    out, rc = drive(
        ["/bin/sh", "-c",
         "printf 'one> '; read a; printf '[%s]\\ntwo> ' \"$a\"; read b; printf '[%s]\\n' \"$b\""],
        ["A", "B"],
    )
    check("answers are fed one prompt at a time", out, "one> [A]\ntwo> [B]\n")

    # THE NEW MODE, BOTH DIRECTIONS.  A mode that silently did nothing would
    # leave the suite's new golden pinning a TIMEOUT transcript and still
    # reading as a pass, which is the same shape as the empty-transcript
    # failure this selftest exists for.
    out, rc = drive(
        ["/bin/sh", "-c",
         "printf 'one> '; read a || { printf '\\nEOF\\n'; exit 3; }; printf '[%s]\\n' \"$a\""],
        [], eof_when_spent=True, timeout=5.0)
    check("eof_when_spent makes a spent driver deliver EOF, not a hang",
          (out, rc), ("one> \nEOF\n", 3))
    out, rc = drive(
        ["/bin/sh", "-c",
         "printf 'one> '; read a || { printf '\\nEOF\\n'; exit 3; }; printf '[%s]\\n' \"$a\""],
        ["A"], eof_when_spent=True, timeout=5.0)
    check("while an answer that IS available is still typed first",
          (out, rc), ("one> [A]\n", 0))

    out, rc = drive(["/bin/sh", "-c", "sleep 30"], [], timeout=1.0)
    check("a hung child times out rather than hanging the suite", rc, 99)
    # rc 99 ALONE IS AMBIGUOUS, and the marker is the only thing that resolves
    # it. A child is free to exit 99 of its own accord, so a caller reading the
    # rc by itself cannot tell "the driver gave up" from "the subject said 99".
    # These two checks pin BOTH directions; deleting the marker from the
    # timeout return used to leave this selftest at full marks.
    check("and the transcript carries the TIMEOUT marker",
          "pty_drive: TIMEOUT" in out, True)
    out, rc = drive(["/bin/sh", "-c", "exit 99"], [])
    check("while a child that genuinely exits 99 carries no such marker",
          (rc, "pty_drive: TIMEOUT" in out), (99, False))

    print()
    print("pty_drive --selftest: %d passed, %d failed" % (passed, failed))
    return 0 if failed == 0 else 1


def main():
    if "--selftest" in sys.argv[1:]:
        return selftest()
    ap = argparse.ArgumentParser()
    ap.add_argument("--answer", action="append", default=[])
    ap.add_argument("--prompt", default="> ")
    ap.add_argument("--eof-when-spent", action="store_true")
    ap.add_argument("--stderr-file", default=None)
    ap.add_argument("cmd", nargs=argparse.REMAINDER)
    args = ap.parse_args()
    cmd = args.cmd[1:] if args.cmd and args.cmd[0] == "--" else args.cmd
    if not cmd:
        sys.stderr.write("pty_drive: no command given\n")
        return 2
    out, rc = drive(cmd, args.answer, args.prompt,
                    eof_when_spent=args.eof_when_spent,
                    stderr_file=args.stderr_file)
    sys.stdout.write(out)
    return rc


if __name__ == "__main__":
    sys.exit(main())
