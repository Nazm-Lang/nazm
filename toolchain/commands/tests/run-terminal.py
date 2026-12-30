#!/usr/bin/env python3
"""`nazm run` as a person starts it: its standard input a terminal, or a pipe nobody writes to.

    toolchain/commands/tests/run-terminal.py NAZM        (an installed or unpacked toolchain's `nazm`)

Every other lane runs `nazm run` with no standard input or one that ends, so none saw 0.13.0 wait for
Enter before it printed anything: the relay of a terminal held the worker the output relays were on.
Small programs, a few seconds. POSIX only (it opens a pseudo-terminal)."""
import concurrent.futures as cf
import os
import select
import signal
import subprocess
import sys
import tempfile
import time

NAZM = os.path.abspath(sys.argv[1])
# As INSTALL.txt says: on macOS a `nazm` that no shell started finds its stages only through `PATH`.
os.environ["PATH"] = os.path.dirname(NAZM) + os.pathsep + os.environ.get("PATH", "")
LINES = "".join(f"{i}\n" for i in range(200000))
PROGRAMS = {
    "hello": 'fn main() { println("hi") }\n',
    "status": 'fn main() -> Int {\n    println("x")\n    7\n}\n',
    "echo": 'use "@std/io"\nfn main(io: IoCap) {\n    for l in io_stdin_lines(io).unwrap_or([]) { println(l) }\n}\n',
    "big": "fn main() {\n    for i in 0..200000 { println(i) }\n}\n",
    # Prints until it is ended: `nazm run endless.nz | head -1` must end with its reader.
    "endless": 'fn main() {\n    while true { println("y") }\n}\n',
    # Prints, then waits for input that does not come: what it printed must be seen meanwhile.
    "prompt": 'use "@std/io"\nfn main(io: IoCap) {\n    println("name?")\n    io_stdin_read_line(io);\n}\n',
}


def start(name, kind):
    keep = None
    if kind == "terminal":
        keep, given = os.openpty()
    elif kind == "null":
        given = os.open("/dev/null", os.O_RDONLY)
    else:
        given, keep = os.pipe()
    p = subprocess.Popen([NAZM, "run", name + ".nz"], stdin=given, stdout=subprocess.PIPE,
                         stderr=subprocess.STDOUT, start_new_session=True)
    os.close(given)
    return p, keep


def stop(p):
    try:
        os.killpg(p.pid, signal.SIGKILL)
    except (ProcessLookupError, PermissionError):
        p.kill()
    p.communicate()


def run(job):
    name, kind, data = job
    p, keep = start(name, kind)
    if data is not None:
        os.write(keep, data)
        os.close(keep)
        keep = None
    try:
        out = p.communicate(timeout=30)[0].decode()
        got = (p.returncode, out)
    except subprocess.TimeoutExpired:
        stop(p)
        got = ("still running after 30 s", "")
    if keep is not None:
        os.close(keep)
    return got


def main():
    bad = 0
    with tempfile.TemporaryDirectory() as d:
        os.chdir(d)
        for name, text in PROGRAMS.items():
            with open(name + ".nz", "w") as f:
                f.write(text)
        for label, want, job, times in [
            ("terminal", (0, "hi\n"), ("hello", "terminal", None), 12),
            ("open pipe", (0, "hi\n"), ("hello", "pipe", None), 12),
            ("no input", (0, "hi\n"), ("hello", "null", None), 4),
            ("exit status", (7, "x\n"), ("status", "terminal", None), 4),
            ("input passed on", (0, "a\nb\n"), ("echo", "pipe", b"a\nb\n"), 8),
            ("200,000 lines", (0, LINES), ("big", "terminal", None), 2),
        ]:
            with cf.ThreadPoolExecutor(4) as pool:
                got = list(pool.map(run, [job] * times))
            wrong = [g for g in got if g != want]
            bad += len(wrong)
            print(f"{label:18}{times - len(wrong)} of {times}" + (f"  first wrong: {str(wrong[0])[:120]}" if wrong else ""), flush=True)
        p, keep = start("prompt", "terminal")
        t = time.time()
        seen = bool(select.select([p.stdout], [], [], 30)[0]) and os.read(p.stdout.fileno(), 99) == b"name?\n"
        seen = seen and p.poll() is None
        bad += not seen
        print(f"{'prompt seen':18}{'yes' if seen else 'NO'}, after {time.time() - t:.1f} s")
        stop(p)
        os.close(keep)
        p, _ = start("endless", "null")
        first = p.stdout.readline()
        p.stdout.close()
        try:
            ended = p.wait(30) != 0 and first == b"y\n"
        except subprocess.TimeoutExpired:
            ended = False
            os.killpg(p.pid, signal.SIGKILL)
        bad += not ended
        print(f"{'reader gone':18}{'ended' if ended else 'STILL RUNNING'}")
        os.chdir("/")
    print("run-terminal: " + (f"{bad} wrong" if bad else "all right"))
    return 1 if bad else 0


sys.exit(main())
