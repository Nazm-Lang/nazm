#!/usr/bin/env python3
"""R1, 5b.10: three small programs in fifteen languages, timed on the host (docs/internal/performance-log.md).

Each workload is written once per language under bench/compare/<lang>/, idiomatically and as
short as is natural there:

    hello  prints `Hello, world!`
    fib    recursive fib(35), printing 9227465
    words  counts the words of a generated file with the language's standard hash map and prints
           the number of distinct words, then the ten most frequent as `word count`, most frequent
           first, ties by word ascending (words.expected; the input is gen_words.py's)
    nbody  the Computer Language Benchmarks Game's n-body (floating point): five bodies, 5,000,000
           steps of 0.01, printing the energy before and after to 9 decimals
    bintrees  the benchmarks game's binary-trees (allocation): depth 18, a stretch tree, a
           long-lived tree and the checks, as tab-separated lines. Both are sized for C -O2 at
           about 100-300 ms; `--tiny` runs them at 1,000 steps and depth 8, to check every
           language's output without measuring anything
    primes the parallel workload (performance leadership, multicore; Nazm, C, Go and Rust):
           counts the primes below 3,000,000 by trial division, printing 216816, on W workers —
           blocks of 1,000 numbers dealt round robin, block b to worker b mod W, each worker
           sending its count back — run at W = 1, 2, 4, 8 and the host's processor count, each
           with its speed-up over the same build's W=1. Blocks rather than single numbers: with
           n ≡ w mod W and W even, every odd number, so every prime but 2, falls to the odd
           workers, and half the workers would have nothing to do in every language.
           Interpreters are not timed on it. Each run records the load average before and after

Every program is built with its language's usual release flags (recorded in the output) and must
print the expected output before it is timed; one that does not is recorded as not measured. A
toolchain that is absent is recorded as absent, never skipped silently.

    python3 bench/compare/compare.py NAZM OUT_DIR [--runs N] [--only NAME,...]

`--check-only` (with `--tiny` sizes implied) builds every program once and runs it once, comparing
its output with the expected one and timing nothing: no repeated builds, no hyperfine, no peak
memory, no parallel workload; Nazm's interpreter row is checked on `hello` only. Rows say
`check: output correct` (or why not). Use it to check that every language's program still works.

`--only` measures the named programs alone (say `--only primes`); the default is every one.

`--host-run XTASK` (or NAZM_HOST_RUN=XTASK; the holder's decision of 2026-11-29, openspec
fan-in-and-start-up H1): the two compiled Nazm rows are built with `--heap-limit 2G` and their runs
are timed on the host, one at a time, through `XTASK host-run` (the xtask binary), taking the wall
time and peak memory from its report line (docs/internal/runbook.md, R6). Every other language, and
Nazm's interpreter row, are measured as before. `--langs Nazm,C,Rust,Go` measures only the named languages (the labels of the table). Only for a quiet window: see
bench/compare/quiet-window-0-12-0.sh. `--no-moves` adds that flag to the Nazm builds (the allocator A/B).

NAZM is the `nazm` binary to measure. Results go to OUT_DIR/compare.json and OUT_DIR/compare.md;
builds (run in OUT_DIR/work, since gnatmake writes objects to its working directory), caches
and the generated input go to OUT_DIR/work. Nothing is written outside OUT_DIR.

Measured for each program: run time (`hyperfine --warmup 2 --runs N --shell=none` when hyperfine
is on PATH, else a wall clock around the process, as bench/cross.py), peak resident memory of one
run (`/usr/bin/time`), the size of the executable where there is one, build time (the median of
BUILD_RUNS builds after one unmeasured build, so a toolchain's caches of its own standard library
are warm; Nazm's twice, as two rows — uncached with `--no-cache`, and with its user cache warm
and its project store empty, R1.5 1.2), and lines of code (non-blank lines that are not wholly a comment).
Since 2026-10-17 also: the run time's σ, the program's characters (of those lines, without
indentation), and the cold build — the first of the run, its work directory's caches empty — beside
the warm median; and Fortran, COBOL and hand-written aarch64 assembly. Each variant also states what
it checks at run or compile time (R1.5 5.1, the `checks` column, SAFETY below), and the compiled
languages that can are built a second time with the checks Nazm always has — Rust with overflow
checks, Zig ReleaseSafe, C and C++ with AddressSanitizer and UndefinedBehaviorSanitizer — so a row
compares like with like. The host is not
controlled: thermal state, other processes and frequency scaling all reach these numbers, which
is why each run time carries its spread.
"""

import glob
import json
import os
import platform
import re
import shlex
import shutil
import statistics
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
WARMUP = 2
RUNS = 10
SLOW_RUNS = 3  # for a program whose checking run took longer than SLOW_SECONDS
SLOW_SECONDS = 2.0
BUILD_RUNS = 3
WORKLOADS = ["hello", "fib", "words", "nbody", "bintrees"]
# Sizes of the two newer programs, as the argument each is run with. The default is sized for C
# -O2 at roughly 100-300 ms (the Computer Language Benchmarks Game's figures, scaled; not timed
# here); `--tiny` runs a small size, for checking every language's output without a benchmark.
NBODY_STEPS = 5_000_000
BINTREES_DEPTH = 18
TINY = {"nbody": 1000, "bintrees": 8}
# The parallel workload (performance leadership, multicore): run at each of worker_counts().
PARALLEL = ["primes"]
# Programs Nazm's interpreter is not timed on: minutes a run, and its row is never ranked.
INTERPRETER_UNTIMED = ["nbody", "bintrees"]
DASH = "—"

# R1.5 5.1: what each variant checks — integer overflow, bounds, memory (use after free, double
# free), data races — and when: at compile time, or at run time. Nazm's are checked in every build
# (overflow and bounds at run time; memory by the language's ownership and reclamation; races and
# leaked tasks refused at compile time, N0321 and N0320).
SAFETY = {
    "nazm build --opt-level 2": "overflow, bounds, memory; races refused at compile time",
    "nazm build --opt-level 2 (user cache warm)": "as above",
    "nazm run (interpreter)": "as above",
    "clang -O2": "none",
    "clang -O2 -fsanitize=address,undefined": "overflow, bounds, memory (sanitizers, run time)",
    "clang++ -O2": "none",
    "clang++ -O2 -fsanitize=address,undefined": "overflow, bounds, memory (sanitizers, run time)",
    "go build": "bounds, memory; overflow wraps; races only under -race",
    "rustc -C opt-level=3": "bounds, memory, races (compile time); overflow wraps",
    "rustc -C opt-level=3 -C overflow-checks=on": "overflow, bounds, memory, races (compile time)",
    "zig build-exe -O ReleaseFast": "none",
    "zig build-exe -O ReleaseSafe": "overflow, bounds",
    "javac + java": "bounds, memory; overflow wraps",
    "dotnet build -c Release": "bounds, memory; overflow wraps",
    "python3": "bounds, memory; integers do not overflow",
    "ruby": "bounds, memory; integers do not overflow",
    "node": "bounds, memory; numbers are doubles",
    "bun": "bounds, memory; numbers are doubles",
    "swiftc -O": "overflow, bounds, memory",
    "fpc -O3": "none (range and overflow checks off by default)",
    "gnatmake -O2": "overflow, bounds (GNAT's default checks)",
    "gfortran -O2": "none",
    "gfortran -O2 -fcheck=all -ftrapv": "overflow, bounds (run time)",
    "cobc -x -O2": "none (size errors only where ON SIZE ERROR is written)",
    "clang (hand-written aarch64 assembly)": "none",
    "lua": "bounds, memory; numbers are doubles or 64-bit integers (wrap)",
    "luajit": "bounds, memory; numbers are doubles",
    "perl": "bounds, memory; integers promote to doubles",
    "clang -O2 -fobjc-arc": "none (ARC reclaims memory; no overflow or bounds checks)",
    "ocamlopt": "bounds, memory; integers 63-bit and wrap",
    "nim c -d:release": "overflow, bounds, memory (ORC); checks stay on in release",
    "raco exe": "bounds, memory; integers do not overflow (bignums); flonum ops unchecked-free",
    "crystal --release": "bounds, integer overflow raises, nil-checked types; GC memory",
    "odin -o:speed": "bounds checks on; integer overflow wraps; manual memory (no GC)",
    "v -prod": "bounds checks on; integer overflow wraps; Boehm GC by default",
    "ldc2 -O3": "bounds checks on (no -release); integer overflow wraps; GC memory",
    "erlc + erl": "bounds, memory; integers do not overflow (bignums); no shared mutable state",
    "elixirc + elixir": "bounds, memory; integers do not overflow (bignums); no shared mutable state",
    "gleam export erlang-shipment": ("types checked at compile time, memory; integers do not "
                                     "overflow on the BEAM; no shared mutable state"),
    "kotlinc + java": "bounds, memory, null checks; overflow wraps",
    "scala-cli + java": "bounds, memory; overflow wraps",
    "clojure": "bounds, memory; arithmetic on longs throws on overflow",
    "sbcl (save-lisp-and-die)": "overflow (integers are bignums), bounds, memory; type checks at default safety",
    "csc -O3": "bounds, type, memory; integers overflow into flonums",
    "guile": "bounds, memory; integers do not overflow",
    "php": "bounds (warning, null), memory; integers promote to floats on overflow",
    "deno": "bounds, memory; numbers are doubles",
    "ponyc (release)": ("bounds (partial array access), memory (GC), data races refused at compile "
                        "time by reference capabilities; integer overflow wraps"),
    "haxe --cpp (hxcpp)": ("bounds (checked), memory (GC), null-checked at run time; Int wraps; "
                           "native C++ via hxcpp"),
    "c3c -O3 --safe=yes": "bounds, null, contracts (run time); integer overflow wraps; manual memory",
    "valac -X -O2": "none beyond GLib asserts (no bounds checks); reference-counted memory; C integers wrap",
    "swipl -O (saved state)": "bounds, memory; integers do not overflow (bignums); dynamic types",
    "tclsh": "bounds (errors), memory; integers do not overflow (bignums); everything is a string",
    "gforth-fast": "none (no bounds or type checks; raw memory access)",
    "mlton": "overflow (raises Overflow), bounds, memory; static types",
    "groovyc + java (@CompileStatic)": "bounds, memory, null checks; overflow wraps",
    "dart compile exe": "bounds, memory, null safety; overflow wraps (64-bit ints)",
    "dotnet build -c Release (F#)": "bounds, memory; overflow wraps",
    "koka -O2": "bounds, memory (Perceus reference counting); integers do not overflow (bigint)",
    "ghc -O2": "bounds (except unsafeRead/unsafeWrite in nbody), memory; Int wraps at 64 bits",
    "julia": "bounds, memory; integers wrap at 64 bits",
    "Rscript": "bounds, memory; numbers are doubles (no integer wrap)",
    "chpl --fast": "none (--fast turns off bounds, nil and overflow checks)",
    "pypy3": "bounds, memory; integers do not overflow (bignums)",
    "goose build": "bounds (BCE removes provable ones), memory (scoped data stacks, no free); signed overflow wraps (checked only with --debug)",
    "idris2 (Chez)": "bounds, memory; Int wraps at 64 bits; Integer does not overflow",
}


def nbody_expected(steps):
    """Energy before and after `steps` steps of 0.01: the benchmarks game's own figures."""
    after = {1000: "-0.169087605", 5_000_000: "-0.169083134"}[steps]
    return "-0.169075164\n" + after


def bintrees_expected(max_depth, min_depth=4):
    """The binary-trees output, which is arithmetic: a tree of depth d has 2^(d+1)-1 nodes."""
    max_depth = max(max_depth, min_depth + 2)

    def nodes(d):
        return 2 ** (d + 1) - 1

    out = [f"stretch tree of depth {max_depth + 1}\t check: {nodes(max_depth + 1)}"]
    for d in range(min_depth, max_depth + 1, 2):
        n = 1 << (max_depth - d + min_depth)
        out.append(f"{n}\t trees of depth {d}\t check: {n * nodes(d)}")
    out.append(f"long lived tree of depth {max_depth}\t check: {nodes(max_depth)}")
    return "\n".join(out)


def worker_counts():
    """W = 1, 2, 4 and 8, and the host's processors when that is another count."""
    counts = [1, 2, 4, 8]
    cpus = os.cpu_count() or 1
    return counts if cpus in counts else counts + [cpus]


def plan_first(plan, name):
    """The first record key of a program's runs."""
    return next(key for key, n, _ in plan if n == name)


def speedups(record):
    """Each parallel row's speed-up: its own W=1 median over its median, by language and variant."""
    base = {}
    for key, w in record["workloads"].items():
        for r in w["rows"]:
            if key.endswith(" W=1") and r.get("run"):
                base[(key.split(" ")[0], r["language"], r["variant"])] = r["run"]["median_ms"]
    for key, w in record["workloads"].items():
        if " W=" not in key:
            continue
        for r in w["rows"]:
            one = base.get((key.split(" ")[0], r["language"], r["variant"]))
            if one and r.get("run"):
                r["speedup"] = round(one / r["run"]["median_ms"], 2)


def version(cmd, env=None):
    try:
        out = subprocess.run(cmd, capture_output=True, text=True, timeout=60, env=env)
        text = (out.stdout or out.stderr).strip().splitlines()
        return text[0].strip() if text and out.returncode == 0 else None
    except (OSError, subprocess.TimeoutExpired):
        return None


def timed(cmd, env=None, cwd=None, timeout=1800):
    start = time.perf_counter()
    out = subprocess.run(cmd, capture_output=True, text=True, env=env, cwd=cwd, timeout=timeout)
    return time.perf_counter() - start, out


def spread(xs):
    xs = sorted(xs)
    q = statistics.quantiles(xs, n=4) if len(xs) >= 4 else [xs[0], xs[len(xs) // 2], xs[-1]]
    return {
        "runs": len(xs),
        "median_ms": round(statistics.median(xs) * 1000, 3),
        "min_ms": round(xs[0] * 1000, 3),
        "max_ms": round(xs[-1] * 1000, 3),
        "iqr_ms": round((q[2] - q[0]) * 1000, 3),
        "stdev_ms": round(statistics.stdev(xs) * 1000, 3) if len(xs) > 1 else 0.0,
    }


# The host-run wrapper (argv prefix) when Nazm is timed through it, else None; set by main().
HOST_RUN = None
HOST_REPORT = None


def is_host(cmd):
    return HOST_RUN is not None and cmd[:len(HOST_RUN)] == HOST_RUN


def host_once(cmd, env):
    """One run through host-run: (wall seconds, peak KiB) from the report line it appends."""
    HOST_REPORT.write_text("")
    out = subprocess.run(cmd, capture_output=True, text=True, env=env)
    line = HOST_REPORT.read_text().strip().splitlines()[-1:] or [""]
    wall = re.search(r"; wall ([0-9.]+) s", line[0])
    peak = re.search(r"peak resident (\d+) bytes", line[0])
    if out.returncode != 0 or not wall:
        raise RuntimeError(f"host-run exit {out.returncode}: {line[0] or out.stderr.strip()[:200]}")
    return float(wall.group(1)), (int(peak.group(1)) // 1024 if peak else None)


def peak_rss(cmd, env):
    """Peak resident memory of one run, in KiB, from the system's `time`."""
    if is_host(cmd):
        return host_once(cmd, env)[1]
    if platform.system() == "Darwin":
        out = subprocess.run(["/usr/bin/time", "-l", *cmd], capture_output=True, text=True,
                             env=env)
        for line in out.stderr.splitlines():
            if "maximum resident set size" in line:
                return int(line.split()[0]) // 1024
    else:
        out = subprocess.run(["/usr/bin/time", "-v", *cmd], capture_output=True, text=True,
                             env=env)
        for line in out.stderr.splitlines():
            if "Maximum resident set size" in line:
                return int(line.split()[-1])
    return None


def run_times(cmd, env, runs, warmup, work):
    """Run-time spread: hyperfine when it is installed, else the wall clock of cross.py."""
    if is_host(cmd):
        for _ in range(warmup):
            host_once(cmd, env)
        return spread([host_once(cmd, env)[0] for _ in range(runs)]), "host-run wall time"
    if shutil.which("hyperfine"):
        export = work / "hyperfine.json"
        out = subprocess.run(["hyperfine", "--warmup", str(warmup), "--runs", str(runs),
                              "--shell=none", "--style", "none", "--export-json", str(export),
                              shlex.join(cmd)], capture_output=True, text=True, env=env)
        if out.returncode != 0:
            raise RuntimeError(out.stderr.strip()[:300])
        result = json.loads(export.read_text())["results"][0]
        if "times" in result:  # hyperfine 1
            times = result["times"]
        else:  # hyperfine 2
            times = [m["time_wall_clock"]["value"] for m in result["measurements"]]
        export.unlink()
        return spread(times), "hyperfine"
    for _ in range(warmup):
        timed(cmd, env=env)
    return spread([timed(cmd, env=env)[0] for _ in range(runs)]), "wall clock"


def loc_lines(path):
    """Non-blank lines that are not wholly a comment, each without its indentation."""
    ext = path.suffix
    # The Forth sources are .fs like F#'s: Forth's line comment is a backslash, F#'s is //.
    if path.parent.name == "forth":
        ext = ".forth"
    markers = {".py": ("#",), ".rb": ("#",), ".adb": ("--",), ".pas": ("//", "(*"),
               ".f90": ("!",), ".cob": ("*>",), ".lua": ("--",), ".pl": ("#",),
               ".ml": ("(*",), ".nim": ("#",), ".rkt": (";",), ".cr": ("#",), ".erl": ("%",),
               ".ex": ("#",), ".exs": ("#",), ".clj": (";",), ".lisp": (";",), ".scm": (";",),
               ".php": ("//", "#"),
               ".pro": ("%",), ".tcl": ("#",), ".forth": ("\\",), ".sml": ("(*",),
               ".idr": ("--",), ".hs": ("--",), ".jl": ("#",), ".R": ("#",)}.get(ext, ("//",))
    out = []
    for line in path.read_text().splitlines():
        s = line.strip()
        if not s or s.startswith(markers):
            continue
        if ext == ".pas" and s.startswith("{") and not s.startswith("{$"):
            continue
        out.append(s)
    return out


def loc(path):
    """Non-blank lines that are not wholly a comment."""
    return len(loc_lines(path))


def chars(path):
    """Characters of the lines `loc` counts, without indentation or trailing space."""
    return sum(len(s) for s in loc_lines(path))


def first_glob(pattern):
    found = sorted(glob.glob(os.path.expanduser(pattern)))
    return found[-1] if found else None


def find_tools():
    """Each language's tools, or None where they are absent."""
    tools = {name: shutil.which(name) for name in
             ["clang", "clang++", "go", "rustc", "zig", "swiftc", "fpc", "dotnet", "python3",
              "ruby", "node", "bun", "gfortran", "cobc", "lua", "luajit", "perl", "ocamlopt", "nim",
              "racket", "raco", "crystal", "odin", "v", "ldc2", "erl", "erlc", "elixir",
              "elixirc", "gleam", "kotlinc", "scala-cli", "clojure", "sbcl", "csc", "guile",
              "php", "deno", "ponyc", "haxe", "c3c", "valac", "swipl", "tclsh",
              "gforth-fast", "mlton", "groovyc", "dart", "koka", "idris2", "ghc", "julia", "Rscript", "chpl", "pypy3", "goose"]}
    # The plain `java` on a Mac's PATH may be a stub that only says Java is not installed.
    java = None
    for d in ["/opt/homebrew/opt/openjdk/bin", os.path.dirname(shutil.which("javac") or "")]:
        if d and os.path.exists(os.path.join(d, "javac")) and \
                version([os.path.join(d, "java"), "-version"]) is not None:
            java = d
            break
    tools["java"] = os.path.join(java, "java") if java else None
    tools["javac"] = os.path.join(java, "javac") if java else None
    # The .NET SDK as `dotnet-install.sh` puts it, where nothing adds it to PATH.
    if tools["dotnet"] is None and os.path.exists(os.path.expanduser("~/.dotnet/dotnet")):
        tools["dotnet"] = os.path.expanduser("~/.dotnet/dotnet")
        # An app built there looks for its runtime here, and the SDK sends nothing home.
        os.environ["DOTNET_ROOT"] = os.path.expanduser("~/.dotnet")
        os.environ["DOTNET_CLI_TELEMETRY_OPTOUT"] = "1"
    # Homebrew's dotnet: its apphosts (the C# and F# builds) need DOTNET_ROOT to find the runtime.
    brew_dotnet = "/opt/homebrew/opt/dotnet/libexec"
    if tools["dotnet"] and "DOTNET_ROOT" not in os.environ and os.path.isdir(brew_dotnet) \
            and tools["dotnet"].startswith("/opt/homebrew/"):
        os.environ["DOTNET_ROOT"] = brew_dotnet
    gnat = shutil.which("gnatmake") or first_glob(
        "~/.local/share/alire/toolchains/gnat_native_*/bin/gnatmake")
    tools["gnatmake"] = gnat
    # The Groovy runtime jar that `java -cp` needs next to the compiled classes.
    jars = sorted(glob.glob("/opt/homebrew/opt/groovy/libexec/lib/groovy-[0-9]*.jar"))
    tools["groovy_jar"] = jars[0] if jars else None
    return tools


def java_environment(tools, env):
    """`env` with the real JDK first on PATH (and JAVA_HOME), for kotlinc, scala-cli and clojure."""
    out = dict(env)
    if tools["java"]:
        jdir = os.path.dirname(tools["java"])
        out["PATH"] = jdir + os.pathsep + env.get("PATH", "")
        out["JAVA_HOME"] = os.path.dirname(jdir)
    return out


def languages(nazm, tools, work, env, goenv, zigenv, gnatenv, host_run=None, no_moves=False):
    """Language label -> (directory, file extension, file naming, variants).

    A variant is (label, tool needed, build command or None, run command, environment, flags),
    the commands as functions of the source path and the output path, and optionally a function
    run before every build, outside its time.
    """
    # R1.5, 1.2: Nazm's build measured twice. Uncached, `--no-cache`: every unit and the runtime
    # compiled each build. Cached: a warm user cache (D12), which the unmeasured first build fills
    # and every timed build keeps, beside a project store emptied before each build — so the
    # program's own units are compiled every time and only the runtime's and `@std`'s are reused.
    # Both caches are under OUT_DIR/work, never the user's own.
    user_cache = work / "nazm-user-cache"
    project_cache = work / "nazm-project-cache"
    cached_env = dict(env, NAZM_USER_CACHE_DIR=str(user_cache),
                      NAZM_CACHE_DIR=str(project_cache))

    def cold_project():
        shutil.rmtree(project_cache, ignore_errors=True)

    def exe(name, tag):
        return str(work / f"{name}.{tag}")

    def unit_dir(name):
        # fpc writes its units and assembler files here and does not create it.
        (work / name).mkdir(parents=True, exist_ok=True)
        return work / name

    def dotnet_build(src, out):
        # `dotnet` needs a project: one beside a copy of the source, in the work directory.
        proj = Path(out + ".proj")
        proj.mkdir(parents=True, exist_ok=True)
        shutil.copy(src, proj / Path(src).name)
        major = (version([tools["dotnet"], "--version"]) or "8").split(".")[0]
        (proj / "p.csproj").write_text(
            "<Project Sdk=\"Microsoft.NET.Sdk\"><PropertyGroup><OutputType>Exe</OutputType>"
            f"<TargetFramework>net{major}.0</TargetFramework><ImplicitUsings>enable"
            "</ImplicitUsings><AssemblyName>p</AssemblyName></PropertyGroup></Project>\n")
        return [tools["dotnet"], "build", str(proj / "p.csproj"), "-c", "Release", "-o",
                out + ".dir", "-nologo", "-v", "q"]

    def scratch(out, tag):
        """A fresh directory beside the output, for tools that write next to their source."""
        d = Path(f"{out}.{tag}")
        shutil.rmtree(d, ignore_errors=True)
        d.mkdir(parents=True)
        return d

    def copy_src(src, out, tag):
        """The source copied into a scratch directory: its build then leaves the tree clean."""
        d = scratch(out, tag)
        shutil.copy(src, d / Path(src).name)
        return str(d / Path(src).name)

    def in_dir(d, cmd):
        """The command run with `d` as its working directory (builds are run in `work`)."""
        return ["sh", "-c", 'cd "$0" && exec "$@"', str(d), *cmd]

    # The Java-based tools (kotlinc, scala-cli, clojure) find `java` through PATH: put the real
    # JDK first, once; the plain `java` on a Mac's PATH may be a stub.
    java_env = java_environment(tools, env)
    crenv = dict(env, CRYSTAL_CACHE_DIR=str(work / "crystal-cache"))
    cljenv = dict(java_env, CLJ_CACHE=str(work / "clj-cache"))
    haxeenv = dict(env, HAXELIB_PATH=str(Path.home() / ".haxelib"))
    guileenv = dict(env, XDG_CACHE_HOME=str(work / "guile-cache"))

    def fsharp_build(src, out):
        # One tiny project per program, like C#'s, in the work directory.
        proj = Path(out + ".proj")
        shutil.rmtree(proj, ignore_errors=True)
        proj.mkdir(parents=True)
        shutil.copy(src, proj / Path(src).name)
        major = (version([tools["dotnet"], "--version"]) or "8").split(".")[0]
        (proj / "p.fsproj").write_text(
            "<Project Sdk=\"Microsoft.NET.Sdk\"><PropertyGroup><OutputType>Exe</OutputType>"
            f"<TargetFramework>net{major}.0</TargetFramework><AssemblyName>p</AssemblyName>"
            "<SatelliteResourceLanguages>en</SatelliteResourceLanguages></PropertyGroup>"
            f"<ItemGroup><Compile Include=\"{Path(src).name}\" /></ItemGroup></Project>\n")
        return [tools["dotnet"], "build", str(proj / "p.fsproj"), "-c", "Release", "-o",
                out + ".dir", "-nologo", "-v", "q"]

    def koka_build(src, n):
        # koka resolves the module from its cwd and writes .koka/ there: build from a copy.
        copy = copy_src(src, exe(n, "kk"), "src")
        return in_dir(Path(copy).parent, ["koka", "-O2", "-o", exe(n, "kk"), Path(copy).name])

    def idris_build(src, n):
        # The launcher needs its NAME_app/ beside it: each program builds in its own directory.
        copy = copy_src(src, exe(n, "idr"), "src")
        extra = ["-p", "contrib"] if n == "words" else []
        return in_dir(Path(copy).parent, ["idris2", *extra, "-o", n, Path(copy).name])

    def scala_build(src, n):
        copy = copy_src(src, exe(n, "scala"), "src")
        return in_dir(Path(copy).parent,
                      ["scala-cli", "--power", "package", "--assembly", "--server=false", "-f",
                       copy, "-o", exe(n, "scala.jar")])

    def gleam_build(src, n):
        # One project for five programs: a copy in the work directory (its `build/` lands there).
        proj = work / f"gleam-{n}"
        shutil.rmtree(proj, ignore_errors=True)
        shutil.copytree(HERE / "gleam", proj, ignore=shutil.ignore_patterns("build"))
        return in_dir(proj, ["gleam", "export", "erlang-shipment"])

    def gleam_run(n):
        ebins = sorted(glob.glob(str(work / f"gleam-{n}" / "build" / "erlang-shipment" / "*" /
                                     "ebin")))
        cmd = ["erl", "-noshell"]
        for e in ebins:
            cmd += ["-pa", e]
        return cmd + ["-eval", f"{n}:main(),halt().", "-extra"]

    # `--host-run`: the compiled rows are built with a 2 GiB heap limit and run through host-run.
    heap = ["--heap-limit", "2G"] if host_run else []
    if no_moves:
        heap = heap + ["--no-moves"]

    def nz_run(path):
        if not host_run:
            return [path]
        return host_run + ["--deadline-secs", "900", "--report", str(HOST_REPORT), "--", path]

    return [
        ("Nazm", "nazm", "{n}.nz", [
            ("nazm build --opt-level 2", nazm,
             lambda s, n: [nazm, "build", "--no-cache", "--opt-level", "2", *heap, s, "-o",
                           exe(n, "nazm")],
             lambda s, n: nz_run(exe(n, "nazm")), env,
             "LLVM backend, clang -O2; checked arithmetic and bounds; --no-cache: every unit "
             "and the runtime compiled each build"),
            ("nazm build --opt-level 2 (user cache warm)", nazm,
             lambda s, n: [nazm, "build", "--opt-level", "2", *heap, s, "-o", exe(n, "nazmc")],
             lambda s, n: nz_run(exe(n, "nazmc")), cached_env,
             "as above, with the user cache (R1.5 D12) warm and the project store empty: the "
             "runtime's and @std's objects reused, the program's own compiled each build",
             cold_project),
            ("nazm run (interpreter)", nazm, None,
             lambda s, n: [nazm, "run", "--interpret", "--max-iterations", "1000000000000", s, "--"], env,
             "tree-walking interpreter"),
        ]),
        ("C", "c", "{n}.c", [
            ("clang -O2", "clang", lambda s, n: ["clang", "-O2", "-o", exe(n, "c"), s],
             lambda s, n: [exe(n, "c")], env, "-O2"),
            ("clang -O2 -fsanitize=address,undefined", "clang",
             lambda s, n: ["clang", "-O2", "-fsanitize=address,undefined", "-o", exe(n, "csan"),
                           s],
             lambda s, n: [exe(n, "csan")], env, "-O2, AddressSanitizer and UBSan: Nazm's checks"),
        ]),
        ("C++", "cpp", "{n}.cpp", [
            ("clang++ -O2", "clang++",
             lambda s, n: ["clang++", "-O2", "-std=c++20", "-o", exe(n, "cpp"), s],
             lambda s, n: [exe(n, "cpp")], env, "-O2 -std=c++20"),
            ("clang++ -O2 -fsanitize=address,undefined", "clang++",
             lambda s, n: ["clang++", "-O2", "-std=c++20", "-fsanitize=address,undefined", "-o",
                           exe(n, "cppsan"), s],
             lambda s, n: [exe(n, "cppsan")], env,
             "-O2 -std=c++20, AddressSanitizer and UBSan: Nazm's checks"),
        ]),
        ("Go", "go", "{n}.go", [
            ("go build", "go", lambda s, n: ["go", "build", "-o", exe(n, "go"), s],
             lambda s, n: [exe(n, "go")], goenv,
             "default (optimised); build cache warm, so a rebuild may reuse the package"),
        ]),
        ("Rust", "rust", "{n}.rs", [
            ("rustc -C opt-level=3", "rustc",
             lambda s, n: ["rustc", "-C", "opt-level=3", "--edition", "2021", "-o",
                           exe(n, "rs"), s],
             lambda s, n: [exe(n, "rs")], env, "-C opt-level=3 (cargo --release)"),
            ("rustc -C opt-level=3 -C overflow-checks=on", "rustc",
             lambda s, n: ["rustc", "-C", "opt-level=3", "-C", "overflow-checks=on", "--edition",
                           "2021", "-o", exe(n, "rss"), s],
             lambda s, n: [exe(n, "rss")], env, "-C opt-level=3, overflow checks on: Nazm's checks"),
        ]),
        ("Zig", "zig", "{n}.zig", [
            ("zig build-exe -O ReleaseFast", "zig",
             lambda s, n: ["zig", "build-exe", "-O", "ReleaseFast", f"-femit-bin={exe(n, 'zig')}",
                           s],
             lambda s, n: [exe(n, "zig")], zigenv, "-O ReleaseFast"),
            ("zig build-exe -O ReleaseSafe", "zig",
             lambda s, n: ["zig", "build-exe", "-O", "ReleaseSafe",
                           f"-femit-bin={exe(n, 'zigs')}", s],
             lambda s, n: [exe(n, "zigs")], zigenv, "-O ReleaseSafe: overflow and bounds checked"),
        ]),
        ("Java", "java", "{N}.java", [
            ("javac + java", "javac",
             lambda s, n: [tools["javac"], "-d", exe(n, "classes"), s],
             lambda s, n: [tools["java"], "-cp", exe(n, "classes"), n.capitalize()], env,
             "javac default; JVM default flags"),
        ]),
        ("C#", "csharp", "{n}.cs", [
            ("dotnet build -c Release", "dotnet", lambda s, n: dotnet_build(s, exe(n, "cs")),
             lambda s, n: [exe(n, "cs") + ".dir/p"], env, "-c Release"),
        ]),
        ("Python", "python", "{n}.py", [
            ("python3", "python3", None, lambda s, n: ["python3", s], env, "CPython, no flags"),
            ("pypy3", "pypy3", None, lambda s, n: ["pypy3", s], env, "PyPy JIT, no flags"),
        ]),
        ("Ruby", "ruby", "{n}.rb", [
            ("ruby", "ruby", None, lambda s, n: ["ruby", s], env, "no flags"),
        ]),
        ("JavaScript", "javascript", "{n}.js", [
            ("node", "node", None, lambda s, n: ["node", s], env, "no flags"),
            ("bun", "bun", None, lambda s, n: ["bun", "run", s], env, "no flags"),
        ]),
        ("TypeScript", "typescript", "{n}.ts", [
            ("bun", "bun", None, lambda s, n: ["bun", s], env, "no flags"),
            ("deno", "deno", None, lambda s, n: ["deno", "run", "--allow-read", s], env,
             "--allow-read, no type check"),
        ]),
        ("Swift", "swift", "{n}.swift", [
            ("swiftc -O", "swiftc", lambda s, n: ["swiftc", "-O", "-o", exe(n, "swift"), s],
             lambda s, n: [exe(n, "swift")], env, "-O"),
        ]),
        ("Pascal", "pascal", "{n}.pas", [
            ("fpc -O3", "fpc",
             lambda s, n: ["fpc", "-O3", "-v0", f"-FU{unit_dir('fpc-' + n)}",
                           f"-o{exe(n, 'pas')}", s],
             lambda s, n: [exe(n, "pas")], env, "-O3 (Free Pascal)"),
        ]),
        ("Fortran", "fortran", "{n}.f90", [
            ("gfortran -O2", "gfortran",
             lambda s, n: [tools["gfortran"] or "gfortran", "-O2", "-o", exe(n, "f90"), s],
             lambda s, n: [exe(n, "f90")], env, "-O2 (GNU Fortran)"),
            ("gfortran -O2 -fcheck=all -ftrapv", "gfortran",
             lambda s, n: [tools["gfortran"] or "gfortran", "-O2", "-fcheck=all", "-ftrapv", "-o",
                           exe(n, "f90c"), s],
             lambda s, n: [exe(n, "f90c")], env, "-O2, bounds and overflow checked: Nazm's checks"),
        ]),
        ("COBOL", "cobol", "{n}.cob", [
            ("cobc -x -O2", "cobc",
             lambda s, n: [tools["cobc"] or "cobc", "-x", "-free", "-O2", "-o", exe(n, "cob"), s],
             lambda s, n: [exe(n, "cob")], env, "-x -free -O2 (GnuCOBOL, through the C compiler)"),
        ]),
        ("Assembly", "asm", "{n}.s", [
            ("clang (hand-written aarch64 assembly)", "clang",
             lambda s, n: ["clang", "-o", exe(n, "asm"), s],
             lambda s, n: [exe(n, "asm")], env, "hand-written for aarch64 macOS; assembled, linked"),
        ]),
        ("Ada", "ada", "{n}.adb", [
            ("gnatmake -O2", "gnatmake",
             lambda s, n: [tools["gnatmake"] or "gnatmake", "-q", "-f", "-O2",
                           f"-D{work / ('gnat-' + n)}", s, "-o", exe(n, "ada")],
             lambda s, n: [exe(n, "ada")], gnatenv, "-O2 (GNAT), -f: every unit compiled"),
        ]),
        ("Lua", "lua", "{n}.lua", [
            ("lua", "lua", None, lambda s, n: ["lua", s], env, "PUC-Rio Lua, no flags"),
        ]),
        ("LuaJIT", "lua", "{n}.lua", [
            ("luajit", "luajit", None, lambda s, n: ["luajit", s], env, "JIT on, no flags"),
        ]),
        ("Perl", "perl", "{n}.pl", [
            ("perl", "perl", None, lambda s, n: ["perl", s], env, "no flags"),
        ]),
        ("PHP", "php", "{n}.php", [
            ("php", "php", None, lambda s, n: ["php", s], env,
             "no flags (opcache.enable_cli=0, JIT disabled by default)"),
        ]),
        ("Objective-C", "objc", "{n}.m", [
            ("clang -O2 -fobjc-arc", "clang",
             lambda s, n: ["clang", "-O2", "-fobjc-arc", "-framework", "Foundation", "-o",
                           exe(n, "objc"), s],
             lambda s, n: [exe(n, "objc")], env, "-O2, ARC, Foundation"),
        ]),
        ("OCaml", "ocaml", "{n}.ml", [
            ("ocamlopt", "ocamlopt",
             lambda s, n: ["ocamlopt", "-O3", "-o", exe(n, "mlb"),
                           copy_src(s, exe(n, "mlb"), "src")],
             lambda s, n: [exe(n, "mlb")], env, "native code, -O3 ignored (no flambda)"),
        ]),
        ("Nim", "nim", "{n}.nim", [
            ("nim c -d:release", "nim",
             lambda s, n: ["nim", "c", "-d:release", "--hints:off",
                           f"--nimcache:{work / ('nimcache-' + n)}", f"-o:{exe(n, 'nimb')}", s],
             lambda s, n: [exe(n, "nimb")], env, "-d:release (checks on), ORC"),
        ]),
        ("Racket", "racket", "{n}.rkt", [
            ("raco exe", "raco",
             lambda s, n: ["raco", "exe", "-o", exe(n, "rktb"),
                           copy_src(s, exe(n, "rktb"), "src")],
             lambda s, n: [exe(n, "rktb")], env, "raco exe, racket/base, CS"),
        ]),
        ("Crystal", "crystal", "{n}.cr", [
            ("crystal --release", "crystal",
             lambda s, n: ["crystal", "build", "--release", "-o", exe(n, "crb"), s],
             lambda s, n: [exe(n, "crb")], crenv, "--release, GC, bounds checks on"),
        ]),
        ("Odin", "odin", "{n}.odin", [
            ("odin -o:speed", "odin",
             lambda s, n: ["odin", "build", s, "-file", "-o:speed", f"-out:{exe(n, 'odinb')}"],
             lambda s, n: [exe(n, "odinb")], env, "-o:speed, bounds checks on, manual memory"),
        ]),
        ("V", "v", "{n}.v", [
            ("v -prod", "v",
             lambda s, n: ["v", "-prod", "-o", exe(n, "vb"), s],
             lambda s, n: [exe(n, "vb")], env, "-prod, default Boehm GC"),
        ]),
        ("D", "d", "{n}.d", [
            ("ldc2 -O3", "ldc2",
             lambda s, n: ["ldc2", "-O3", f"-of={exe(n, 'db')}", f"-od={unit_dir('ldc-' + n)}", s],
             lambda s, n: [exe(n, "db")], env, "LDC -O3, no -release (bounds checks on), GC"),
        ]),
        ("Erlang", "erlang", "{n}.erl", [
            ("erlc + erl", "erlc",
             lambda s, n: ["erlc", "-o", str(unit_dir("erl-" + n)), s],
             lambda s, n: ["erl", "-noshell", "-pa", str(work / f"erl-{n}"), "-run", n, "main"],
             env, "erlc defaults; BEAM start-up included"),
        ]),
        ("Elixir", "elixir", "{n}.ex", [
            ("elixirc + elixir", "elixirc",
             lambda s, n: ["elixirc", "-o", str(unit_dir("ex-" + n)), s],
             lambda s, n: ["elixir", "-pa", str(work / f"ex-{n}"), "-e",
                           "Bench.main(System.argv())", "--"],
             env, "elixirc ahead of time; BEAM + Elixir start-up included"),
        ]),
        ("Gleam", "gleam", "src/{n}.gleam", [
            ("gleam export erlang-shipment", "gleam", gleam_build,
             lambda s, n: gleam_run(n), env,
             "Erlang target, stdlib only; BEAM start-up included"),
        ]),
        ("Kotlin", "kotlin", "{N}.kt", [
            ("kotlinc + java", "kotlinc",
             lambda s, n: ["kotlinc", s, "-include-runtime", "-d", exe(n, "kt.jar")],
             lambda s, n: [tools["java"], "-jar", exe(n, "kt.jar")], java_env,
             "kotlinc default; JVM default flags"),
        ]),
        ("Scala", "scala", "{N}.scala", [
            ("scala-cli + java", "scala-cli",
             scala_build,
             lambda s, n: [tools["java"], "-jar", exe(n, "scala.jar")], java_env,
             "Scala 3 assembly jar; JVM default flags"),
        ]),
        ("Clojure", "clojure", "{n}.clj", [
            ("clojure", "clojure", None, lambda s, n: ["clojure", "-M", s], cljenv,
             "Clojure CLI, source run; includes JVM + Clojure start-up"),
        ]),
        ("Common Lisp", "lisp", "{n}.lisp", [
            ("sbcl (save-lisp-and-die)", "sbcl",
             lambda s, n: ["sbcl", "--noinform", "--non-interactive", "--no-sysinit",
                           "--no-userinit", "--load", s, "--eval",
                           f'(sb-ext:save-lisp-and-die "{exe(n, "lispb")}" :executable t '
                           ':toplevel (function main) :save-runtime-options t)'],
             lambda s, n: [exe(n, "lispb")], env, "default safety, standalone image"),
        ]),
        ("Scheme (CHICKEN)", "chicken", "{n}.scm", [
            ("csc -O3", "csc",
             lambda s, n: ["csc", "-O3", "-o", exe(n, "chickenb"), s],
             lambda s, n: [exe(n, "chickenb")], env, "-O3, core units only"),
        ]),
        ("Guile", "guile", "{n}.scm", [
            ("guile", "guile", None, lambda s, n: ["guile", s], guileenv,
             "auto-compile; .go cache under the work directory"),
        ]),
        ("Dart", "dart", "{n}.dart", [
            ("dart compile exe", "dart",
             lambda s, n: ["dart", "compile", "exe", s, "-o", exe(n, "dartb")],
             lambda s, n: [exe(n, "dartb")], env, "AOT native executable"),
        ]),
        ("F#", "fsharp", "{n}.fs", [
            ("dotnet build -c Release (F#)", "dotnet", lambda s, n: fsharp_build(s, exe(n, "fs")),
             lambda s, n: [tools["dotnet"], exe(n, "fs") + ".dir/p.dll"], env,
             "-c Release, JIT"),
        ]),
        ("Koka", "koka", "{n}.kk", [
            ("koka -O2", "koka", koka_build, lambda s, n: [exe(n, "kk")], env,
             "-O2, C backend, Perceus"),
        ]),
        ("Idris 2", "idris", "{n}.idr", [
            ("idris2 (Chez)", "idris2", idris_build,
             lambda s, n: [str(work / f"{n}.idr.src" / "build" / "exec" / n)], env,
             "default Chez Scheme backend"),
        ]),
        ("Haskell", "haskell", "{n}.hs", [
            ("ghc -O2", "ghc",
             lambda s, n: ["ghc", "-O2", "-outputdir", str(unit_dir("ghc-" + n)), "-o",
                           exe(n, "hsb"), s],
             lambda s, n: [exe(n, "hsb")], env, "native code generator, containers Data.Map"),
        ]),
        ("Julia", "julia", "{n}.jl", [
            ("julia", "julia", None, lambda s, n: ["julia", "--startup-file=no", s], env,
             "JIT, warmup included, no flags"),
        ]),
        ("R", "r", "{n}.R", [
            ("Rscript", "Rscript", None, lambda s, n: ["Rscript", s], env,
             "bytecode JIT, no flags"),
        ]),
        ("Chapel", "chapel", "{n}.chpl", [
            ("chpl --fast", "chpl",
             lambda s, n: ["chpl", "--fast", "-o", exe(n, "chplb"), s],
             lambda s, n: [exe(n, "chplb")], env, "--fast, single locale, no GC"),
        ]),
        ("Goose", "goose", "{n}.goose", [
            ("goose build", "goose",
             lambda s, n: ["goose", "build", s, "-o", exe(n, "goose")],
             lambda s, n: [exe(n, "goose")], env,
             "clang backend -O2; bintrees = scoped pool (arena), words = stdlib dictionary keyed by slices"),
        ]),
        ("Pony", "pony", "{n}/main.pony", [
            ("ponyc (release)", "ponyc",
             lambda s, n: ["ponyc", "-o", str(unit_dir("pony-" + n)), "--bin-name", n,
                           os.path.dirname(s)],
             lambda s, n: [str(work / f"pony-{n}" / n)], env, "release (default), ORCA GC"),
        ]),
        ("Haxe", "haxe", "{N}.hx", [
            ("haxe --cpp (hxcpp)", "haxe",
             lambda s, n: ["haxe", "-cp", os.path.dirname(s), "--main", n.capitalize(), "--cpp",
                           str(unit_dir("haxe-" + n))],
             lambda s, n: [str(work / f"haxe-{n}" / n.capitalize())], haxeenv,
             "C++ target (hxcpp), release; native"),
        ]),
        ("C3", "c3", "{n}.c3", [
            ("c3c -O3 --safe=yes", "c3c",
             lambda s, n: ["c3c", "compile", "-O3", "--safe=yes", "-o", exe(n, "c3b"), s],
             lambda s, n: [exe(n, "c3b")], env, "-O3 (single module), safety checks kept on"),
        ]),
        ("Vala", "vala", "{n}.vala", [
            ("valac -X -O2", "valac",
             lambda s, n: ["valac", "-X", "-O2", "--pkg", "glib-2.0", "-o", exe(n, "valab"), s],
             lambda s, n: [exe(n, "valab")], env, "-O2 via cc, GLib types, ref-counted classes"),
        ]),
        ("Prolog", "prolog", "{n}.pro", [
            ("swipl -O (saved state)", "swipl",
             lambda s, n: ["swipl", "-O", "-o", exe(n, "plb"), "-c", s],
             lambda s, n: [exe(n, "plb")], env, "-O; saved state"),
        ]),
        ("Tcl", "tcl", "{n}.tcl", [
            ("tclsh", "tclsh", None, lambda s, n: ["tclsh", s], env, "no flags"),
        ]),
        ("Forth", "forth", "{n}.fs", [
            ("gforth-fast", "gforth-fast", None, lambda s, n: ["gforth-fast", s], env,
             "gforth-fast engine, source loaded each run"),
        ]),
        ("Standard ML", "sml", "{n}.sml", [
            ("mlton", "mlton",
             # words needs smlnj-lib: build its .mlb (same directory, same stem) instead
             lambda s, n: ["mlton", "-output", exe(n, "smlb"),
                           s[:-4] + ".mlb" if n == "words" else s],
             lambda s, n: [exe(n, "smlb")], env, "defaults (whole-program optimisation)"),
        ]),
        ("Groovy", "groovy", "{N}.groovy", [
            ("groovyc + java (@CompileStatic)", "groovyc",
             lambda s, n: ["groovyc", "-d", exe(n, "groovy.classes"), s],
             lambda s, n: [tools["java"], "-cp",
                           exe(n, "groovy.classes") + ":" + (tools["groovy_jar"] or ""),
                           n.capitalize()],
             java_env, "groovyc default; @CompileStatic; JVM default flags"),
        ]),
    ]


def main():
    args = sys.argv[1:]
    runs = RUNS
    if "--runs" in args:
        i = args.index("--runs")
        runs = int(args[i + 1])
        del args[i:i + 2]
    only = None
    only_langs = None
    if "--langs" in args:
        i = args.index("--langs")
        only_langs = set(args[i + 1].split(","))
        del args[i:i + 2]
    if "--only" in args:
        i = args.index("--only")
        only = set(args[i + 1].split(","))
        del args[i:i + 2]
    # A quick development pass (`--runs 1` or 2) skips the warm-up runs.
    warmup = WARMUP if runs >= 3 else 0
    global HOST_RUN, HOST_REPORT
    host_xtask = os.environ.get("NAZM_HOST_RUN") or None
    if "--host-run" in args:
        i = args.index("--host-run")
        host_xtask = args[i + 1]
        del args[i:i + 2]
    no_moves = "--no-moves" in args
    if no_moves:
        args.remove("--no-moves")
    tiny = "--tiny" in args
    if tiny:
        args.remove("--tiny")
    check_only = "--check-only" in args
    if check_only:
        args.remove("--check-only")
        tiny = True
    if len(args) != 2:
        print(__doc__)
        return 2
    nazm = str(Path(args[0]).resolve())
    out_dir = Path(args[1]).resolve()
    work = out_dir / "work"
    shutil.rmtree(work, ignore_errors=True)
    work.mkdir(parents=True)
    if host_xtask:
        HOST_RUN = [str(Path(host_xtask).resolve()), "host-run"]
        HOST_REPORT = work / "host-run-report.txt"
    tools = find_tools()
    # NAZM_* settings are dropped so none changes what is measured, except the four that say where a
    # Nazm-built `nazm` finds its own programs and library (the self-build's stage3 has no libexec layout).
    keep = {"NAZM_PIPELINE", "NAZM_NZCG", "NAZM_LIBRARY", "NAZM_LIBEXEC"}
    env = {k: v for k, v in os.environ.items() if not k.startswith("NAZM_") or k in keep}
    goenv = dict(env, GOCACHE=str(work / "gocache"), GOPATH=str(work / "gopath"),
                 GOTOOLCHAIN="local", GOFLAGS="-mod=mod")
    zigenv = dict(env, ZIG_GLOBAL_CACHE_DIR=str(work / "zig-global"),
                  ZIG_LOCAL_CACHE_DIR=str(work / "zig-local"))
    gnatenv = dict(env)
    if tools["gnatmake"]:
        gnatenv["PATH"] = os.path.dirname(tools["gnatmake"]) + os.pathsep + env["PATH"]

    words_txt = work / "words.txt"
    subprocess.run([sys.executable, str(HERE / "gen_words.py"), str(words_txt)], check=True)
    expected = {
        "hello": "Hello, world!",
        "fib": "9227465",
        "words": (HERE / "words.expected").read_text().strip(),
        "primes": "216816",
    }
    steps = TINY["nbody"] if tiny else NBODY_STEPS
    depth = TINY["bintrees"] if tiny else BINTREES_DEPTH
    expected["nbody"] = nbody_expected(steps)
    expected["bintrees"] = bintrees_expected(depth)
    sized = {"nbody": [str(steps)], "bintrees": [str(depth)]}

    def tool_version(name, cmd, venv=env):
        return version(cmd, venv) if tools.get(name) or name == "nazm" else None

    java_env = java_environment(tools, env)
    record = {
        "host": {
            "machine": platform.machine(),
            "system": f"{platform.system()} {platform.release()}",
            "os": version(["sw_vers", "-productVersion"]),
            "cpus": os.cpu_count(),
            "processor": version(["sysctl", "-n", "machdep.cpu.brand_string"]),
            "memory_bytes": int(version(["sysctl", "-n", "hw.memsize"]) or 0) or None,
        },
        "date": time.strftime("%Y-%m-%d"),
        "toolchains": {
            "nazm": version([nazm, "--version"]),
            "clang": tool_version("clang", ["clang", "--version"]),
            "go": tool_version("go", ["go", "version"]),
            "rustc": tool_version("rustc", ["rustc", "--version"]),
            "zig": tool_version("zig", ["zig", "version"]),
            "java": tool_version("java", [tools["java"] or "java", "-version"]),
            "dotnet": tool_version("dotnet", [tools["dotnet"] or "dotnet", "--version"]),
            "python3": tool_version("python3", ["python3", "--version"]),
            "ruby": tool_version("ruby", ["ruby", "--version"]),
            "node": tool_version("node", ["node", "--version"]),
            "bun": tool_version("bun", ["bun", "--version"]),
            "swiftc": tool_version("swiftc", ["swiftc", "--version"]),
            "fpc": tool_version("fpc", ["fpc", "-iV"]),
            "gfortran": tool_version("gfortran", ["gfortran", "--version"]),
            "cobc": tool_version("cobc", ["cobc", "--version"]),
            "gnat": tool_version("gnatmake", [tools["gnatmake"] or "gnatmake", "--version"],
                                 gnatenv),
            "lua": tool_version("lua", ["lua", "-v"]),
            "luajit": tool_version("luajit", ["luajit", "-v"]),
            "perl": tool_version("perl", ["perl", "-e", "print $^V"]),
            "php": tool_version("php", ["php", "-r", "echo PHP_VERSION;"]),
            "ocamlopt": tool_version("ocamlopt", ["ocamlopt", "-version"]),
            "nim": tool_version("nim", ["nim", "--version"]),
            "racket": tool_version("racket", ["racket", "--version"]),
            "crystal": tool_version("crystal", ["crystal", "--version"]),
            "odin": tool_version("odin", ["odin", "version"]),
            "v": tool_version("v", ["v", "version"]),
            "ldc2": tool_version("ldc2", ["ldc2", "--version"]),
            "erlang": tool_version("erl", ["erl", "-noshell", "-eval",
                                           'io:format("OTP ~s~n",[erlang:system_info('
                                           'otp_release)]),halt().']),
            "elixir": tool_version("elixir", ["elixir", "--short-version"]),
            "gleam": tool_version("gleam", ["gleam", "--version"]),
            "kotlinc": tool_version("kotlinc", ["kotlinc", "-version"], java_env),
            "scala-cli": tool_version("scala-cli", ["scala-cli", "version"], java_env),
            "clojure": tool_version("clojure", ["clojure", "--version"], java_env),
            "sbcl": tool_version("sbcl", ["sbcl", "--version"]),
            "csc": tool_version("csc", ["csc", "-release"]),
            "guile": tool_version("guile", ["guile", "--version"]),
            "deno": tool_version("deno", ["deno", "--version"]),
            "ponyc": tool_version("ponyc", ["ponyc", "--version"]),
            "haxe": tool_version("haxe", ["haxe", "--version"]),
            "hxcpp": version(["sh", "-c", "ls \"$HOME/.haxelib/hxcpp\" | grep -v '^\\.'"]),
            "c3c": tool_version("c3c", ["c3c", "--version"]),
            "valac": tool_version("valac", ["valac", "--version"]),
            "swipl": tool_version("swipl", ["swipl", "--version"]),
            "tclsh": tool_version("tclsh", ["sh", "-c", "echo 'puts [info patchlevel]' | tclsh"]),
            "gforth": tool_version("gforth-fast", ["gforth-fast", "--version"]),
            "mlton": tool_version("mlton", ["mlton"]),
            "dart": tool_version("dart", ["dart", "--version"]),
            "koka": tool_version("koka", ["koka", "--version"]),
            "ghc": tool_version("ghc", ["ghc", "--version"]),
            "julia": tool_version("julia", ["julia", "--version"]),
            "Rscript": tool_version("Rscript", ["Rscript", "--version"]),
            "chpl": tool_version("chpl", ["chpl", "--version"]),
            "pypy3": tool_version("pypy3", ["pypy3", "--version"]),
            "goose": tool_version("goose", ["goose", "version"]),
            "idris2": tool_version("idris2", ["idris2", "--version"]),
            "groovy": tool_version("groovyc", ["groovy", "--version"], java_env),
            "hyperfine": version(["hyperfine", "--version"]),
        },
        "method": {
            "warmup": warmup,
            "runs": runs,
            "slow_runs": f"{SLOW_RUNS} when the checking run took over {SLOW_SECONDS} s",
            "build_runs": BUILD_RUNS,
            "clock": "hyperfine --shell=none (stdout discarded) when installed, else "
                     "time.perf_counter around the process with stdout captured",
            "memory": "maximum resident set size of one run, from /usr/bin/time",
            "nazm_timing": ("host-run (--heap-limit 2G builds; wall time and peak from its report "
                            "line)" if HOST_RUN else "as every other language, hyperfine or the wall clock"),
            "nazm_no_moves": no_moves,
            "build": "median of the timed builds after one unmeasured build",
            "loc": "non-blank lines that are not wholly a comment",
            "words_input": "gen_words.py: 2,000,000 words, 5,000-word vocabulary, fixed seed",
        },
        "workloads": {},
    }

    langs = languages(nazm, tools, work, env, goenv, zigenv, gnatenv, HOST_RUN, no_moves)
    # Each timed run: (the record's key, the program, its arguments). The parallel workload is one
    # program run at each worker count, built once.
    plan = [(name, name, [str(words_txt)] if name == "words" else sized.get(name, []))
            for name in WORKLOADS]
    plan += [(f"primes W={w}", "primes", [str(w)]) for w in worker_counts()]
    if check_only:
        plan = [p for p in plan if p[1] not in PARALLEL]
    if only is not None:
        plan = [p for p in plan if p[1] in only]
    record["method"]["primes"] = (
        "primes below 3,000,000 by trial division, in blocks of 1,000 dealt round robin to W "
        f"workers; W = {', '.join(str(w) for w in worker_counts())} (the last the host's "
        "processors); the speed-up is each row's median over its own W=1 median")
    builds = {}
    for key, name, extra in plan:
        rows = []
        load_before = os.getloadavg()
        for lang, d, pattern, variants in langs:
            if only_langs is not None and lang not in only_langs:
                continue
            src = HERE / d / pattern.format(n=name, N=name.capitalize())
            for variant in variants:
                label, tool, build, run, venv, flags = variant[:6]
                prepare = variant[6] if len(variant) > 6 else None
                row = {"language": lang, "variant": label, "flags": flags,
                       "safety": SAFETY.get(label, DASH),
                       "source": str(src.relative_to(HERE.parent.parent))}
                print(f"{key}: {lang}, {label}", file=sys.stderr, flush=True)
                if not src.exists():
                    # A language with no parallel program is said once, not at every W.
                    if key == name or key == plan_first(plan, name):
                        row["status"] = "unmeasured: no source"
                        rows.append(row)
                    continue
                row["loc"] = loc(src)
                row["chars"] = chars(src)
                if tool != nazm and not tools.get(tool):
                    row["status"] = f"absent: {tool} is not installed"
                    rows.append(row)
                    continue
                if name in PARALLEL and build is None:
                    if key == plan_first(plan, name):
                        row["status"] = ("unmeasured: the parallel workload is timed on "
                                         "compiled builds only (an interpreter would take "
                                         "minutes a run)")
                        rows.append(row)
                    continue
                if check_only and label == "nazm run (interpreter)" and name != "hello":
                    row["status"] = "check skipped: the interpreter is checked on hello only"
                    rows.append(row)
                    continue
                if name in INTERPRETER_UNTIMED and label == "nazm run (interpreter)" \
                        and not check_only:
                    row["status"] = ("unmeasured: Nazm's tree-walking interpreter takes minutes "
                                     "a run here, and the interpreter row is not ranked")
                    rows.append(row)
                    continue
                srcs = str(src)
                if (lang, label, name) in builds:
                    row.update(builds[(lang, label, name)])
                    if "status" in row:
                        rows.append(row)
                        continue
                elif build is not None:
                    cmd = build(srcs, name)
                    failed = None
                    times = []
                    for i in range(1 if check_only else BUILD_RUNS + 1):
                        if prepare is not None:
                            prepare()
                        t, out = timed(cmd, env=venv, cwd=work)
                        if out.returncode != 0:
                            text = (out.stderr.strip() or out.stdout.strip()).splitlines()
                            failed = " / ".join(text[-3:])[:400].replace("|", "/")
                            break
                        if i > 0:
                            times.append(t)
                        else:
                            # The first build of the run, its work directory's caches (Go's,
                            # Zig's, Nazm's user cache) empty: the cold build.
                            cold = t
                    if failed is not None:
                        row["status"] = f"unmeasured: the build failed: {failed}"
                        builds[(lang, label, name)] = {"status": row["status"]}
                        rows.append(row)
                        continue
                    row["build"] = spread(times) if times else None
                    row["build_cold_ms"] = round(cold * 1000, 1)
                    row["build_command"] = " ".join(
                        Path(a).name if "/" in a else a for a in cmd)
                    builds[(lang, label, name)] = {"build": row["build"],
                                                   "build_cold_ms": row["build_cold_ms"],
                                                   "build_command": row["build_command"]}
                base = run(srcs, name)
                runc = base + extra
                exe_path = Path(base[-1] if is_host(base) else base[0])
                if build is not None and exe_path.is_file() and str(exe_path).startswith(
                        str(work)):
                    row["binary_bytes"] = exe_path.stat().st_size
                try:
                    t, out = timed(runc, env=venv)
                except subprocess.TimeoutExpired:
                    row["status"] = "unmeasured: the checking run timed out"
                    rows.append(row)
                    continue
                got = out.stdout.strip()
                if out.returncode != 0 or got != expected[name]:
                    first = got.splitlines()[0] if got else " / ".join(
                        out.stderr.strip().splitlines()[-2:])[:200]
                    row["status"] = (f"unmeasured: exit {out.returncode}, it printed "
                                     f"{first!r}, not the expected output")
                    rows.append(row)
                    continue
                if check_only:
                    row["status"] = "check: output correct"
                    rows.append(row)
                    continue
                n = min(SLOW_RUNS, runs) if t > SLOW_SECONDS else runs
                try:
                    row["run"], row["clock"] = run_times(runc, venv, n, warmup, work)
                except RuntimeError as e:
                    row["status"] = f"unmeasured: the timer failed: {e}"
                    rows.append(row)
                    continue
                row["peak_rss_kib"] = peak_rss(runc, venv)
                row["status"] = "measured; output checked"
                rows.append(row)
        record["workloads"][key] = {"expected": expected[name], "rows": rows,
                                    "load_before": [round(x, 2) for x in load_before],
                                    "load_after": [round(x, 2) for x in os.getloadavg()]}
    speedups(record)

    (out_dir / "compare.json").write_text(json.dumps(record, indent=2) + "\n")
    md = render(record)
    (out_dir / "compare.md").write_text(md)
    print(md)
    return 0


def render(record):
    h = record["host"]
    mem = f", {h['memory_bytes'] // 2**30} GiB" if h.get("memory_bytes") else ""
    lines = [f"Host: {h['processor']}, {h['cpus']} CPUs{mem}, macOS {h['os']} "
             f"({h['system']}, {h['machine']}); {record['date']}. Not controlled.", ""]
    for name, w in record["workloads"].items():
        parallel = " W=" in name
        lines += [f"### {name}", ""]
        if "load_before" in w:
            lines += [f"Load average (1, 5, 15 min): {w['load_before']} before, "
                      f"{w['load_after']} after.", ""]
        lines += ["| language | variant | checks | LOC | chars | run median (ms) | σ (ms) | "
                  "run min–max (ms) | " + ("speed-up over W=1 | " if parallel else "")
                  + "peak RSS (KiB) | binary (KiB) | build cold (ms) | build warm, median (ms) | "
                  "status |",
                  "| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | "
                  + ("---: | " if parallel else "") + "---: | ---: | ---: | ---: | --- |"]
        for r in w["rows"]:
            run = r.get("run")
            build = r.get("build")
            span = f"{run['min_ms']:.1f}–{run['max_ms']:.1f}" if run else DASH
            size = f"{r['binary_bytes'] / 1024:.0f}" if r.get("binary_bytes") else DASH
            median = f"{run['median_ms']:.1f}" if run else DASH
            built = f"{build['median_ms']:.0f}" if build else DASH
            gain = (f"{r['speedup']:.2f}× | " if r.get("speedup") else f"{DASH} | ") \
                if parallel else ""
            sd = f"{run['stdev_ms']:.1f}" if run else DASH
            cold = f"{r['build_cold_ms']:.0f}" if r.get("build_cold_ms") else DASH
            lines.append(
                f"| {r['language']} | {r['variant']} | {r.get('safety', DASH)} | "
                f"{r.get('loc', DASH)} | {r.get('chars', DASH)} | {median} | {sd} | "
                f"{span} | {gain}{r.get('peak_rss_kib') or DASH} | {size} | {cold} | {built} | "
                f"{r['status']} |")
        lines.append("")
    lines += ["Toolchains:", ""]
    for k, v in record["toolchains"].items():
        lines.append(f"- {k}: {v or 'absent'}")
    return "\n".join(lines) + "\n"


if __name__ == "__main__":
    sys.exit(main())
