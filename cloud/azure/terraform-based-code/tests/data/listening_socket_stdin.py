#!/usr/bin/env python3
"""O-07 / ROUND-12 FINDING 3 fixture: hand scripts/report.sh a LISTENING unix
socket as fd 0.

Why this file is committed rather than built inline in the test: a listening
socket is the one stdin shape that PASSES the `read -N 0` descriptor probe and
then fails inside the read loop (ENOTCONN/EINVAL), and round 11's comment in
scripts/report.sh asserted that no such stream could be constructed. It could.
A fixture that is hard to build is exactly the one that stops being rebuilt.

Prints RC= / STDOUT / STDERR so the shell test can assert on all three.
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
srv.listen(1)                      # LISTENING, never connected: reads fail
script = sys.argv[1] if len(sys.argv) > 1 else "scripts/report.sh"
# ROUND-28 FINDING 1 -- the post-slurp failing-stream guard was one of TWO
# that CASE 30 never reached hermetically, and the proof it mattered is a
# mutation: piping that guard's message through an unpreflighted `sed` left
# the whole suite at a FULL GREEN 347/0. `O7_HERMETIC_PATH` is the same knob
# the argument twin carries. The interpreter is resolved from THIS process's
# PATH, BEFORE confinement -- a hermetic PATH holds only the preflighted
# externals, so a bare "bash" there is a FileNotFoundError, not a
# measurement.
_hermetic = os.environ.get("O7_HERMETIC_PATH")
_env = {"PATH": _hermetic, "HOME": _hermetic} if _hermetic else None
_bash = shutil.which("bash") or "/bin/bash"
proc = subprocess.run([_bash, script], stdin=srv.fileno(),
                      capture_output=True, text=True, env=_env)
print("RC=%d" % proc.returncode)
print("STDOUT<<<%s>>>" % proc.stdout.strip())
print("STDERR<<<%s>>>" % proc.stderr.strip())
