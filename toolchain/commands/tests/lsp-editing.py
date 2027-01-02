# An editor at work with `nazm lsp` (`openspec/changes/editors-and-upgrades`, A): what it shows beside the text, how it lays it out, and that no
# edit, however broken the text is meanwhile, and no question ends it.
#
#   python3 -I lsp-editing.py NAZM OUT shown|edited [FILE.nz ...]      NAZM_LIBRARY as for any checkout build
#
# `edited` types, deletes and pastes at random (a seed for each file, so a run can be had again) and asks something after every change.

import json
import os
import random
import subprocess
import sys
import threading

nazm, out, what, files = sys.argv[1], os.path.realpath(sys.argv[2]), sys.argv[3], sys.argv[4:]
os.makedirs(out, exist_ok=True)
bad = []
ran = 0


def check(ok, why):
    global ran
    ran += 1
    if not ok:
        bad.append(why)
        print("FAILED: " + why[:600])


def units(s):
    return len(s.encode("utf-16-le")) // 2


def place(text, at):
    before = text[:at]
    return {"line": before.count("\n"), "character": units(before[before.rfind("\n") + 1:])}


def index(text, pos):
    lines = text.split("\n")
    line = lines[pos["line"]]
    n = 0
    while units(line[:n]) < pos["character"]:
        n += 1
    return sum(len(x) + 1 for x in lines[: pos["line"]]) + n


def edited(text, edits):
    for e in sorted(edits, key=lambda e: -index(text, e["range"]["start"])):
        text = text[: index(text, e["range"]["start"])] + e["newText"] + text[index(text, e["range"]["end"]):]
    return text


class Editor:
    def __init__(self, folder):
        self.p = subprocess.Popen([nazm, "lsp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=open(out + "/log", "a"), cwd=folder)
        self.id = 0
        self.version = 0
        self.said = {}
        self.can = self.ask("initialize", {"capabilities": {"workspace": {"workspaceEdit": {"documentChanges": True}}}})["capabilities"]
        self.tell("initialized", {})

    def write(self, message):
        body = json.dumps({"jsonrpc": "2.0", **message}).encode()
        self.p.stdin.write(b"Content-Length: %d\r\n\r\n" % len(body) + body)
        self.p.stdin.flush()

    def read(self):
        length = None
        while True:
            line = self.p.stdout.readline()
            if line == b"":
                raise EOFError
            if line == b"\r\n":
                return json.loads(self.p.stdout.read(length))
            if line.lower().startswith(b"content-length:"):
                length = int(line.split(b":")[1])

    def tell(self, method, params):
        self.write({"method": method, "params": params})

    def ask(self, method, params):
        self.id += 1
        self.write({"id": self.id, "method": method, "params": params})
        # An answer that does not come in a minute is none.
        late = threading.Timer(60, self.p.kill)
        late.start()
        try:
            while True:
                m = self.read()
                if m.get("id") == self.id:
                    return m["result"] if "result" in m else m
                if m.get("method") == "textDocument/publishDiagnostics":
                    self.said[m["params"]["uri"]] = m["params"]
        finally:
            late.cancel()

    def open(self, path, text):
        self.uri, self.text = "file://" + path, text
        self.tell("textDocument/didOpen", {"textDocument": {"uri": self.uri, "languageId": "nazm", "version": 0, "text": text}})

    def change(self, a, b, new):
        self.version += 1
        r = {"start": place(self.text, a), "end": place(self.text, b)}
        self.tell("textDocument/didChange", {"textDocument": {"uri": self.uri, "version": self.version}, "contentChanges": [{"range": r, "text": new}]})
        self.text = self.text[:a] + new + self.text[b:]

    def on(self, method, **more):
        return self.ask("textDocument/" + method, {"textDocument": {"uri": self.uri}, **more})

    def end(self):
        self.ask("shutdown", None)
        self.tell("exit", None)
        return self.p.wait(20)


SHOWN = """use "other.nz"

struct Point { x: Int, y: Int }
impl Point { fn moved(self: Point, by: Int) -> Int { self.x + by } }
fn add(first: Int, label: Str, deep: Bool) -> Int { first }
fn pick[T](v: Vec[T], at: Int) -> T { vec_get(v, at) }
fn main() -> Int {
    let e = "𝄞é"; let n = add(1, "a", true);
    let mut total: Int = 0;
    let p = Point(x: 1, y: 2);
    let (a, b) = (n, e);
    let v = vec_new[Point]();
    for i in 0..3 { total += i }
    let m = add(-5, b, n > 2) + pick(v, 0).x + twice(21) + p.moved(7) + twice(2 * n);
    total = total + m + a + p.x
    total
}
"""
# The same with each hint written where it is shown.
HINTED = """use "other.nz"

struct Point { x: Int, y: Int }
impl Point { fn moved(self: Point, by: Int) -> Int { self.x + by } }
fn add(first: Int, label: Str, deep: Bool) -> Int { first }
fn pick[T](v: Vec[T], at: Int) -> T { vec_get(v, at) }
fn main() -> Int {
    let e«: Str» = "𝄞é"; let n«: Int» = add(«first:»1, «label:»"a", «deep:»true);
    let mut total: Int = 0;
    let p = Point(x: 1, y: 2);
    let (a«: Int», b«: Str») = (n, e);
    let v«: Vec[Point]» = vec_new[Point]();
    for i«: Int» in 0..3 { total += i }
    let m«: Int» = add(«first:»-5, b, n > 2) + pick(v, «at:»0).x + twice(«n:»21) + p.moved(«by:»7) + twice(2 * n);
    total = total + m + a + p.x
    total
}
"""


def hinted(text, hints):
    for h in sorted(hints or [], key=lambda h: -index(text, h["position"])):
        at = index(text, h["position"])
        text = text[:at] + "«" + h["label"] + "»" + text[at:]
    return text


def shown():
    d = out + "/shown"
    os.makedirs(d, exist_ok=True)
    open(d + "/other.nz", "w").write("pub fn twice(n: Int) -> Int { n * 2 }\n")
    open(d + "/p.nz", "w").write(SHOWN)
    e = Editor(d)
    for name in ["inlayHintProvider", "documentFormattingProvider", "documentHighlightProvider"]:
        check(e.can.get(name) is True, "the server does not say `" + name + "`")
    e.open(d + "/p.nz", SHOWN)
    whole = {"start": {"line": 0, "character": 0}, "end": place(SHOWN, len(SHOWN))}
    got = hinted(SHOWN, e.on("inlayHint", range=whole))
    check(got == HINTED, "the hints are\n" + got)
    line = {"start": {"line": 10, "character": 0}, "end": {"line": 10, "character": 40}}
    check([h["label"] for h in e.on("inlayHint", range=line)] == [": Int", ": Str"], "the hints of one line are not its own")
    places = e.on("documentHighlight", position=place(SHOWN, SHOWN.index("total: Int") + 2)) or []
    check(len(places) == 5 and all(SHOWN[index(SHOWN, x["range"]["start"]):index(SHOWN, x["range"]["end"])] == "total" for x in places), "`total` is highlighted at " + json.dumps(places))
    check(e.on("formatting", options={}) is not None, "a text is not laid out")
    # Laid out as `nazm fmt` does, in an edit that leaves the lines before and after alone.
    messy = SHOWN.replace("    for i in 0..3 { total += i }", "  for  i in 0..3   {total+=i}")
    at = e.text
    e.change(0, len(at), messy)
    edits = e.on("formatting", options={})
    open(d + "/f.nz", "w").write(messy)
    subprocess.run([nazm, "fmt", "f.nz"], cwd=d, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    check(edited(messy, edits) == open(d + "/f.nz").read(), "laid out otherwise than `nazm fmt`: " + json.dumps(edits))
    e.change(0, len(messy), open(d + "/f.nz").read())
    check(e.on("formatting", options={}) == [], "a text laid out is laid out again")
    e.change(0, 0, '"never closed\n')
    check(e.on("formatting", options={}) is None, "a text that does not lex is laid out")
    # A `use` half written: said, and everything back once it is whole.
    e.change(0, len(e.text), SHOWN.replace("other.nz", "oth"))
    check("kind" in str(e.on("hover", position={"line": 7, "character": 9})), "nothing is known of a text whose other file is not found")
    check(e.said[e.uri]["diagnostics"] != [], "why it did not load is not said")
    e.change(0, len(e.text), SHOWN)
    check(hinted(SHOWN, e.on("inlayHint", range=whole)) == HINTED, "the hints do not come back")
    check(e.said[e.uri]["diagnostics"] == [], "an error stays: " + json.dumps(e.said[e.uri])[:200])
    # What it cannot say is no answer, and not its end: a call through a value, a place it cannot read, the same file by another name.
    called = "fn main() -> Int {\n    let g = |x: Int| x + 1;\n    g(3)\n}\n"
    e.change(0, len(e.text), called)
    last = "a call through a value"
    try:
        e.on("hover", position={"line": 2, "character": 4})
        last = "a request without a place"
        e.on("definition", position={})
        e.on("hover", position={"line": -1, "character": 0})
        e.on("semanticTokens/full", position=None)
        e.ask("textDocument/semanticTokens/full", {"textDocument": {"uri": "untitled: 1"}})
        last = "a link to an open file"
        if os.path.lexists(d + "/link.nz"):
            os.unlink(d + "/link.nz")
        os.symlink("p.nz", d + "/link.nz")
        got = e.ask("textDocument/inlayHint", {"textDocument": {"uri": "file://" + d + "/link.nz"}})
        check([h["label"] for h in got] == [": fn(Int) -> Int"], "the hints of a link are " + json.dumps(got))
        check(e.end() == 0, "the server did not end well")
    except (EOFError, BrokenPipeError):
        check(False, "the server ended at " + last)


ASKED = ["hover", "definition", "references", "documentHighlight", "prepareRename", "completion", "signatureHelp", "documentSymbol", "semanticTokens/full", "inlayHint",
         "formatting", "codeAction", "rename"]
TYPED = ["{", "}", "(", ")", "\"", ".", ",", ":", "\n", " ", "x", "0", "let q = ", "fn ", "use \"", "match ", "é", "for i in ", "| ", "struct S {", "[", "//", "/*", "@", "= ", "-> "]


def worked(path, steps):
    text = open(path).read()
    r = random.Random(os.path.basename(path))
    e = Editor(os.path.dirname(path))
    e.open(path, text)
    last = "didOpen"
    try:
        e.on("documentSymbol")
        before = e.said[e.uri]["diagnostics"]
        for step in range(steps):
            a = r.randrange(len(e.text) + 1)
            kind = r.randrange(4)
            b = min(len(e.text), a + (r.randrange(1, 40) if kind == 0 else 0))
            new = "" if kind == 0 else r.choice(TYPED) if kind < 3 else text[(c := r.randrange(len(text))): c + r.randrange(60)]
            old = e.text[a:b]
            e.change(a, b, new)
            last = f"step {step}: {old!r} became {new!r} at {a}"
            method = r.choice(ASKED)
            at = place(e.text, r.choice([a, a + len(new), r.randrange(len(e.text) + 1)]))
            last += f", then {method} at {at}"
            full = {"start": {"line": 0, "character": 0}, "end": place(e.text, len(e.text))}
            more = {"position": at, "range": full, "context": {"diagnostics": [], "includeDeclaration": True}, "newName": "renamed", "options": {}}
            e.on(method, **more)
            # Undone half the time, so that the text is often nearly right.
            if r.randrange(2):
                e.change(a, a + len(new), old)
        e.change(0, len(e.text), text)
        e.on("documentSymbol")
        check(e.said[e.uri]["diagnostics"] == before, path + ": other diagnostics for the same text")
        check(e.end() == 0, path + ": the server did not end well")
    except (EOFError, BrokenPipeError):
        check(False, f"{path}: the server ended ({e.p.wait(20)}) at {last}")
        open(f"{out}/ended-{os.path.basename(path)}", "w").write(e.text)


if what == "shown":
    shown()
else:
    steps = int(os.environ.get("LSP_STEPS", "60"))
    for f in files:
        worked(os.path.realpath(f), steps)
print(f"lsp-editing: {ran} checks, {len(bad)} failed")
sys.exit(1 if bad else 0)
