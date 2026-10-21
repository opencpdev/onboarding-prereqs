#!/usr/bin/env python3
"""O-07 / ROUND-12 FINDING 8 fixture: pass a LISTENING unix socket to
scripts/report.sh BY PATH, as /dev/fd/N.

The stdin twin of this lives in listening_socket_stdin.py. This one exists
because the two branches rejected the same socket for different reasons and
only one of them did so in the script's own voice: the argument branch died in
bash's redirect ("No such device or address", with a line number), which
contract clause 3 forbids however the rejection is reached. `cat` rejects the
path too, so the verdict was never in question -- only who says it.
"""
import atexit
import os
import shutil
import socket
import subprocess
import sys
import tempfile

# ROUND-17 FINDINGS 4 AND 5 -- AF_UNIX PATHS ARE SHORT, AND TEMP DIRS MUST
# BE REMOVED.
# `sun_path` is 108 bytes, so binding under `tempfile.mkdtemp()` raises
# `OSError: AF_UNIX path too long` once TMPDIR exceeds roughly 85 characters.
# Measured by the reviewer: with a long TMPDIR the suite scored 189/5 and
# EVERY diagnostic blamed scripts/report.sh ("a LISTENING-socket stdin gets
# report.sh's own voice"), which is the worst kind of test failure -- loud,
# and pointing at the wrong file. This row's own gate history records re-running
# a gate with `TEST_TMPDIR=/tmp`, so a non-default TMPDIR is not hypothetical
# here. Bind under a SHORT directory, and remove it afterwards: the fixtures
# leaked a directory per run, and tests/mutate_o07.py runs the suite fifteen
# times.
# ROUND-18 FINDING 6: `dir="/tmp"` was HARDCODED, so the length guard below
# could never fire (paths came out ~23 bytes whatever TMPDIR said) while the
# record presented it as live protection -- and if `/tmp` were missing or
# unwritable the fixture would die with a traceback, reproducing round-17
# F4's own lesson: a loud failure blaming scripts/report.sh. Try the short
# directory first, fall back to the default, and let the guard below decide.
try:
    _sockdir = tempfile.mkdtemp(dir="/tmp")
except OSError:
    _sockdir = tempfile.mkdtemp()
atexit.register(shutil.rmtree, _sockdir, True)
sock_path = os.path.join(_sockdir, "s.sock")
if len(sock_path.encode()) > 100:
    # ROUND-19 FINDING 7: this printed len(sock_path) -- CHARACTERS -- while
    # the test above measures .encode() -- BYTES -- and the text says "bytes".
    # They agree only for an ASCII TMPDIR, so the one message an operator
    # would read while debugging a non-ASCII path was the one that lied.
    sys.exit(f"fixture: cannot bind, path is {len(sock_path.encode())} bytes "
             f"(sun_path is 108): {sock_path}")
srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
srv.bind(sock_path)
srv.listen(1)
fd = srv.fileno()
script = sys.argv[1] if len(sys.argv) > 1 else "scripts/report.sh"
# ROUND-27 FINDING 4 -- CASE 30 claimed EVERY rejection path was hermetic
# while this one, the unopenable-argument guard, was not among the paths it
# ran. `O7_HERMETIC_PATH` lets that case reuse this fixture under a PATH
# holding only the preflighted binaries, instead of growing a second socket
# fixture beside it. Unset, nothing changes. Only the SUBJECT is confined:
# the `cat` control below is a control, and must keep a real PATH or it
# would prove nothing about what `cat` does with this path.
_hermetic = os.environ.get("O7_HERMETIC_PATH")
_env = {"PATH": _hermetic, "HOME": _hermetic} if _hermetic else None
# The interpreter is resolved from THIS process's PATH, before confinement:
# a hermetic PATH holds only the preflighted externals, so a bare "bash"
# there is a FileNotFoundError, not a measurement. CASE 30's own runner
# invokes /bin/bash absolutely for the same reason.
_bash = shutil.which("bash") or "/bin/bash"
proc = subprocess.run([_bash, script, "/dev/fd/%d" % fd],
                      capture_output=True, text=True, pass_fds=(fd,),
                      env=_env)
ctl = subprocess.run(["cat", "/dev/fd/%d" % fd],
                     capture_output=True, text=True, pass_fds=(fd,))
print("RC=%d" % proc.returncode)
print("CAT_RC=%d" % ctl.returncode)
print("STDOUT<<<%s>>>" % proc.stdout.strip())
print("STDERR<<<%s>>>" % proc.stderr.strip())
