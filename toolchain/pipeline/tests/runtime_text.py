"""Write `toolchain/pipeline/rtext.nz` from the runtime crate (`crates/nazm-runtime/src`): every
text constant of the hosted runtime (`const NAME: &str = ...;`, as `rt_FILE_NAME()`), the
declarations every unit carries (`os::declarations`, `GLOBALS`, the declared `INVENTORY`), the
state a program of one thread keeps in plain globals (`SINGLE_THREAD_STATE`), the functions whose
reference counts it makes plain (`PLAIN_IN_ONE_THREAD`), and each inventory
entry as Rust's `Debug` prints it (what the runtime's digest covers). The texts are the runtime's
data; the rules that assemble them are ported by hand in `rtgen.nz`. Run from the repository root;
`run.sh` checks the file (`--check`). Since the seed froze, a function `OWN` names is the toolchain's
own and edited in `rtext.nz` directly; every other is held to the crate's text."""
import re
import sys

SRC = "crates/nazm-runtime/src/"
# The hosted runtime's files, then WASI's (`wasm-toolchain` W2): `wasi.rs` and the `__multi3` it takes
# from `wasm.rs`.
FILES = ["core", "files", "net", "switch", "platform", "heap", "board", "tls", "wasi", "wasm"]


def literal(s, i):
    """The Rust string literal at `s[i]`: its value and the index after it."""
    if s[i] == "r":
        j = i + 1
        while s[j] == "#":
            j += 1
        hashes = s[i + 1:j]
        assert s[j] == '"', s[i:i + 40]
        end = s.index('"' + hashes, j + 1)
        return s[j + 1:end], end + 1 + len(hashes)
    assert s[i] == '"', s[i:i + 40]
    out = []
    j = i + 1
    while True:
        c = s[j]
        if c == '"':
            return "".join(out), j + 1
        if c == "\\":
            e = s[j + 1]
            if e == "\n":
                j += 2
                while s[j] in " \t\n\r":
                    j += 1
                continue
            simple = {"n": "\n", "t": "\t", "r": "\r", "0": "\0", "\\": "\\", '"': '"', "'": "'"}
            if e in simple:
                out.append(simple[e])
                j += 2
                continue
            if e == "x":
                out.append(chr(int(s[j + 2:j + 4], 16)))
                j += 4
                continue
            if e == "u":
                close = s.index("}", j)
                out.append(chr(int(s[j + 3:close], 16)))
                j = close + 1
                continue
            raise ValueError("escape " + e)
        out.append(c)
        j += 1


def raw(text):
    """`text` as a Nazm raw string."""
    n = 1
    while ('"' + "#" * n) in text:
        n += 1
    return "r" + "#" * n + '"' + text + '"' + "#" * n


def debug(v):
    """A `&str` as Rust's `Debug` writes it."""
    out = []
    for ch in v:
        if ch == '"':
            out.append('\\"')
        elif ch == "\\":
            out.append("\\\\")
        elif ch == "\n":
            out.append("\\n")
        elif ch == "\t":
            out.append("\\t")
        elif ch == "\r":
            out.append("\\r")
        elif ch == "\0":
            out.append("\\0")
        elif ord(ch) < 0x20 or ord(ch) == 0x7F:
            out.append("\\u{%x}" % ord(ch))
        else:
            out.append(ch)
    return '"' + "".join(out) + '"'


fns = []


def add(name, text):
    fns.append("pub fn " + name + "() -> Str ! {} {\n    " + raw(text) + "\n}\n")


for f in FILES:
    s = open(SRC + f + ".rs").read()
    # Leave out the crate's tests.
    s = s.split("\n#[cfg(test)]")[0]
    for m in re.finditer(r"^(?:pub(?:\(crate\))? )?const ([A-Z][A-Z0-9_]*): &str =\s*", s, re.M):
        value, _ = literal(s, m.end())
        add("rt_" + f + "_" + m.group(1), value)

# The `os` unit's POSIX head, a format string whose holes `rtgen.nz` fills by name.
plat = open(SRC + "platform.rs").read()
head = plat[plat.index("pub fn emit_os"):]
head = head[head.index("write!(") :]
value, _ = literal(head, head.index('"'))
add("rt_platform_OS_FORMAT", value)

lib = open(SRC + "lib.rs").read()
os_src = open(SRC + "os.rs").read()
body = os_src[os_src.index("pub fn declarations"):]
body = body[:body.index("] {")]
decls = []
for m in re.finditer(r'^\s*"', body, re.M):
    v, _ = literal(body, m.end() - 1)
    decls.append(v)
add("rt_os_declarations", "\n".join(decls) + "\n")

glob = []
for m in re.finditer(r'RuntimeGlobal \{\s*symbol: "([^"]+)",\s*ty: "([^"]+)",\s*thread_local: (true|false),', lib):
    tl = "thread_local " if m.group(3) == "true" else ""
    glob.append("@" + m.group(1) + " = external " + tl + "global " + m.group(2))
add("rt_globals", "\n".join(glob) + "\n")

inv = []
dbg = []
for line in lib.splitlines():
    t = line.strip()
    if not t.startswith('rt!("'):
        continue
    i = t.index("(") + 1
    sym, i = literal(t, i)
    i += 2
    ret, i = literal(t, i)
    i = t.index("(", i) + 1
    params = []
    while t[i] != ")":
        if t[i] in ", ":
            i += 1
            continue
        p, i = literal(t, i)
        params.append(p)
    i += 2
    attrs, i = literal(t, i)
    rest = t[i:]
    m = re.match(r', (true|false), ([A-Za-z]+), ', rest)
    declared, part = m.group(1), m.group(2)
    i += m.end()
    eff, i = literal(t, i)
    m = re.match(r', ([A-Za-z]+), ([A-Za-z]+), ', t[i:])
    fail, safe = m.group(1), m.group(2)
    i += m.end()
    resp, i = literal(t, i)
    i += 2
    own, i = literal(t, i)
    assert t[i:] == "),", t
    if declared == "true":
        a = " " + attrs if attrs else ""
        inv.append("declare " + ret + " @" + sym + "(" + ", ".join(params) + ")" + a)
    dbg.append(
        "RuntimeSymbol { symbol: " + debug(sym) + ", ret: " + debug(ret) + ", params: ["
        + ", ".join(debug(p) for p in params) + "], attrs: " + debug(attrs) + ", declared: "
        + declared + ", part: " + part + ", responsibility: " + debug(resp) + ", ownership: "
        + debug(own) + ", effect: " + debug(eff) + ", failure: " + fail + ", safety: " + safe + " }")
add("rt_inventory_declarations", "\n".join(inv) + "\n")
add("rt_inventory_debug", "\n".join(dbg) + "\n")

m = re.search(r"pub const SINGLE_THREAD_STATE: &\[&str\] = &\[([^\]]*)\];", lib)
add("rt_single_thread_state", "\n".join(re.findall(r'"([^"]+)"', m.group(1))) + "\n")
core = open(SRC + "core.rs").read()
m = re.search(r"pub const PLAIN_IN_ONE_THREAD: \[&str; \d+\] = \[([^\]]*)\];", core)
add("rt_plain_in_one_thread", "\n".join(re.findall(r'"([^"]+)"', m.group(1))) + "\n")
m = re.search(r"pub const RUNTIME_ABI_REVISION: u32 = (\d+);", lib)
fns.append("pub fn rt_abi_revision() -> Int ! {} { " + m.group(1) + " }\n")
m = re.search(r'pub const TARGET_NOTE: &str = "', lib)
note, _ = literal(lib, m.end() - 1)
add("rt_target_note", note)

# WASI's imports (`wasi::IMPORTS`), a line each: the name, the result and the parameters, by tabs; and the
# shadow stack the linker reserves (`wasi::STACK`).
wasi = open(SRC + "wasi.rs").read()
m = re.search(r"const IMPORTS: &\[\(&str, &str, &str\)\] = &\[(.*?)\n\];", wasi, re.S)
rows = re.findall(r'\(\s*"([^"]+)",\s*"([^"]+)",\s*"([^"]+)",?\s*\)', m.group(1))
assert len(rows) == 17, rows
add("rt_wasi_imports", "".join(n + "\t" + r + "\t" + q + "\n" for n, r, q in rows))
# `wasi::stack_check`'s format and the entry's (`wasi::emit_entry`): its declarations, `_start`, and its
# attributes, each a format string whose named holes `rtgen.nz` fills.
body = wasi[wasi.index("fn stack_check()"):]
value, _ = literal(body, body.index('r"'))
add("rt_wasi_STACK_CHECK_FORMAT", value)
body = wasi[wasi.index("pub fn emit_entry"):wasi.index("pub const HOST")]
entry = [literal(body, m.end())[0] for m in re.finditer(r"out,\n\s*", body)]
assert len(entry) == 4 and entry[2].startswith("define void @_start()"), [e[:30] for e in entry]
add("rt_wasi_ENTRY_DECLARATIONS", entry[0])
add("rt_wasi_START_FORMAT", entry[2])
add("rt_wasi_ENTRY_ATTRIBUTES_FORMAT", entry[3])
m = re.search(r"pub const STACK: u64 = (0x[0-9a-f_]+);", wasi)
fns.append("pub fn rt_wasi_stack() -> Int ! {} { " + str(int(m.group(1).replace("_", ""), 16)) + " }\n")

HEADER = ("// Generated by `toolchain/pipeline/tests/runtime_text.py` from the runtime crate\n"
          "// (`crates/nazm-runtime/src`); do not edit, except the functions that script's `OWN` names,\n"
          "// which are the toolchain's since the seed froze. The hosted runtime's texts and tables, and WASI's,\n"
          "// which `rtgen.nz` assembles as the crate does.\n\n")
target = "toolchain/pipeline/rtext.nz"


def chunks(body):
    """`body` (the file after its header) as (name, text) per `pub fn`, in order; their texts joined
    are `body` again."""
    starts = [m.start() for m in re.finditer(r"^pub fn ", body, re.M)]
    assert starts and starts[0] == 0, "rtext.nz does not start with a function after its header"
    out = []
    for k, a in enumerate(starts):
        b = starts[k + 1] if k + 1 < len(starts) else len(body)
        text = body[a:b]
        out.append((re.match(r"pub fn ([A-Za-z0-9_]+)\(", text).group(1), text))
    return out


# The seed is frozen (decisions-log, 2026-11-05) and `rtext.nz` is the shipped runtime's source from
# then on (`openspec/changes/r3-pipeline/design.md`; `fan-in-and-start-up/design.md`, D1): a change to the
# shipped runtime edits a function of `rtext.nz` directly and names it here, or adds one here and there.
# Every function this file does not name is still the crate's text, byte for byte, which `--check` holds;
# a named one is the file's own, kept as it is when this script writes the file again. Name only what a
# change since the freeze edits, with the change that edits it.
OWN = [
    # fan-in-and-start-up FS0 (runtime ABI 53): the scheduler's trace, counted in the pool and the
    # channel, its four functions in the inventory.
    "rt_core_POOL_RUNTIME",
    "rt_core_CHANNEL_RUNTIME",
    "rt_inventory_debug",
    # fan-in-and-start-up FS4 (runtime ABI 55): spawns from outside a worker queued on the worker's
    # inbox, without its lock; a spinner's pause instruction (`nz_os_relax`, in the switch unit) and its
    # clock read every 64 rounds; the timers' clock read only when a timer is set; the trace's
    # `spawn_locked`.
    "rt_switch_RELAX_AARCH64",
    "rt_switch_RELAX_X86_64",
    # fan-in-and-start-up FS1 (runtime ABI 56): the channel's header in 640 bytes, `dequeue`, `enqueue`
    # and `waiting` 128 bytes apart and 256 from its start, and the slot map (`nz.chq_index`), which the
    # generic channel's release walks the ring by.
    "rt_core_GENERIC_CHANNEL_RUNTIME",
    # supervision SV2 (runtime ABI 59): a wait that observes a cancellation — `nz.cwait` and
    # `nz.ctimedwait` through `@nz.sv_hook`, answering -7 — leaves it: a channel's parked record taken
    # off its list (`nz.chq_unpark`), a select, a sleep and the reactor's wait out as their deadline or
    # close would be. The pool's and the channel's texts are named above.
    "rt_core_SELECT_RUNTIME",
    "rt_core_SLEEP_RUNTIME",
    "rt_net_NET_RUNTIME",
    # supervision SV8 (runtime ABI 65): deadlock detection — a thread of a task started through
    # `nz.dl_thread_main` and counted from before it starts until it ends; a scope's join with its site
    # (`nz.scope_join_at`, `nz.scope_join_to_at`), joining by the spawn block. The pool's, the channels',
    # the select's and the reactor's texts are named above.
    "rt_core_TASK_RUNTIME",
    "rt_core_SHIM_TASK_RUNTIME",
    # wasm-toolchain W2 (D3): WASI's stack check defines `nz.stack_limit`, which every unit with an inlined
    # check reads and the crate's WASI runtime never defined, and sets it at the first check.
    "rt_wasi_STACK_CHECK_FORMAT",
    # wasi-numbers: the C library the number runtime calls (`snprintf`, `strtod`, `strtof`, `atoll`), which
    # a WASI module has none of (D5); written by `wasi-number/make.sh` from `wasi-number/wasi_number.c`.
    "rt_wasi_NUMBER_LIBC",
    # string equality (runtime ABI 64): `nz.str_eq`, the bytes of two strings of one length compared by
    # two overlapping loads where there are at most 16, `memcmp` past that; `==` on `Str` calls it.
    "rt_core_TEXT_RUNTIME",
    # enforced-capabilities: a certificate judged with no host name or no policy for it is refused, where the
    # crate's text released a null and, had it not, would have judged the chain without the name.
    "rt_tls_SECTRUST",
    # stuck-tasks (runtime ABI 70): a task's read of standard input does not hold its worker; the lock and the
    # read are in a text of their own, one for programs with tasks and one for the rest, and the systems' `os`
    # units say whether a read would wait.
    "rt_files_FILES_RUNTIME",
    "rt_files_STDIN_PLAIN",
    "rt_files_STDIN_TASKS",
    "rt_platform_POSIX_STDIN",
    "rt_platform_WINDOWS_STDIN",
    # stuck-tasks (runtime ABI 73): nor does its wait for a child or a lock.
    "rt_files_FS_RUNTIME",
    "rt_net_PROCESS_RUNTIME",
]

fresh = [(re.match(r"pub fn ([A-Za-z0-9_]+)\(", f).group(1), f) for f in fns]
try:
    current = open(target).read()
except FileNotFoundError:
    current = ""
mine = {}
if current:
    # The functions after the header (a header not this script's is a difference `--check` reports).
    mine = dict(chunks(current[current.index("\npub fn ") + 1:]))
bad = [n for n in OWN if n not in mine]
if bad:
    sys.exit("runtime_text.py: OWN names functions rtext.nz does not have: " + ", ".join(bad))
names = {n for n, _ in fresh}


def seed_name(n):
    """The name of the seed's own copy of the crate's function `n` (`rt_core_X` -> `rt_seed_core_X`)."""
    return "rt_seed_" + n[len("rt_"):]


# The crate's functions in its order, a named one with the file's text; then what the toolchain added;
# then, for each named function the crate has, the crate's text again under `seed_name`, which
# `rtgen.nz` emits for the comparisons with the seed (`Needs.seed`) and `--check` holds to the crate.
parts = ([mine[n] if n in OWN else t for n, t in fresh] + [mine[n] for n in OWN if n not in names]
         + [t.replace("pub fn " + n + "(", "pub fn " + seed_name(n) + "(", 1) for n, t in fresh if n in OWN])
out = HEADER + "\n".join(t.rstrip("\n") + "\n" for t in parts)
if len(sys.argv) > 1 and sys.argv[1] == "--check":
    sys.exit(0 if current == out else 1)
open(target, "w").write(out)
