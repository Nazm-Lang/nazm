// The colouring of a sample, word by word, and of every example: none leaves a text or a comment open at its end.
const fs = require("fs");
const path = require("path");
const oniguruma = require("vscode-oniguruma");
const { Registry, INITIAL } = require("vscode-textmate");

const here = path.join(__dirname, "..");
const root = path.join(here, "..", "..");
const SAMPLE = `/// Says it.
pub fn hello(name: Str, n: Int) -> Result[Int, Str] { /* a /* b */ c */
    let x = f"a {name + "}"} {{b}} \\n"; for i in 0..3 { spawn work(i) }
    let y = r#"raw " \\n"# + """
    many " lines
    """; 0xFF + 1_000.5e3 // end
    true
}`;
const WANTED = [
  ["Says it", "comment.line.documentation"], ["pub", "storage.type"], ["hello", "entity.name.function"], ["Str", "support.type"], ["Result", "entity.name.type"], ["b ", "comment.block"],
  ["c ", "comment.block"], ["let", "storage.type"], ["+", "meta.embedded"], ["{{", "constant.character.escape"], ["\\n", "constant.character.escape"],
  ["for", "keyword.control"], ["in", "keyword.control"], ["spawn", "keyword.control"], ["work", "entity.name.function"], ["raw", "string.quoted.raw"],
  ["many", "string.quoted.triple"], ["0xFF", "constant.numeric"], ["1_000.5e3", "constant.numeric"], ["end", "comment.line"], ["true", "constant.language"],
];

function lines(grammar, text) {
  let state = INITIAL;
  const out = [];
  for (const line of text.split("\n")) {
    const r = grammar.tokenizeLine(line, state);
    state = r.ruleStack;
    for (const t of r.tokens) out.push([line.slice(t.startIndex, t.endIndex), t.scopes.join(" ")]);
  }
  return { out, depth: state.depth };
}

(async () => {
  const wasm = fs.readFileSync(require.resolve("vscode-oniguruma/release/onig.wasm"));
  await oniguruma.loadWASM(wasm.buffer.slice(wasm.byteOffset, wasm.byteOffset + wasm.byteLength));
  const file = path.join(here, "syntaxes/nazm.tmLanguage.json");
  const registry = new Registry({
    onigLib: Promise.resolve({ createOnigScanner: (p) => new oniguruma.OnigScanner(p), createOnigString: (s) => new oniguruma.OnigString(s) }),
    loadGrammar: async () => JSON.parse(fs.readFileSync(file, "utf8")),
  });
  const grammar = await registry.loadGrammar("source.nazm");
  let bad = 0;
  const got = lines(grammar, SAMPLE);
  let from = 0;
  for (const [word, scope] of WANTED) {
    const at = got.out.findIndex(([w, s], i) => i >= from && w.includes(word.trim()) && s.includes(scope));
    if (at < 0) { bad++; console.log(`FAILED: \`${word}\` is not ${scope}: ${JSON.stringify(got.out.filter(([w]) => w.includes(word.trim())))}`); } else from = at;
  }
  const files = [];
  const walk = (d) => fs.readdirSync(d, { withFileTypes: true }).forEach((e) => (e.isDirectory() ? walk(path.join(d, e.name)) : e.name.endsWith(".nz") && files.push(path.join(d, e.name))));
  ["examples", "library", "compiler", "toolchain/pipeline"].forEach((d) => walk(path.join(root, d)));
  for (const f of files) {
    const { depth, out } = lines(grammar, fs.readFileSync(f, "utf8"));
    if (depth !== 1) { bad++; console.log(`FAILED: ${path.relative(root, f)} ends inside something: ${out[out.length - 1]}`); }
  }
  console.log(`grammar: ${WANTED.length + files.length} checks, ${bad} failed`);
  process.exit(bad ? 1 : 0);
})();
