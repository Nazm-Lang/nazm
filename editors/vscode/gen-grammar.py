# The TextMate grammar (`syntaxes/nazm.tmLanguage.json`), from the compiler's own words: the keywords of `compiler/lex.nz` and the built-in types
# of `compiler/sema.nz`. What a name refers to is not coloured here: `nazm lsp` says it (semantic tokens), over this.
#
#   python3 editors/vscode/gen-grammar.py [--check]      run from anywhere; `--check` writes nothing and fails where the file is another
import json
import pathlib
import re
import sys

here = pathlib.Path(__file__).resolve().parent
root = here.parent.parent
lexer = (root / "compiler/lex.nz").read_text()
words = re.findall(r'word == "(\w+)"', lexer[lexer.index("fn keyword_kind("):].split("\n}")[0])
sema = (root / "compiler/sema.nz").read_text()
types = re.findall(r'strs_push\(s, "(\w+)"\)', sema[sema.index("fn builtin_names("):].split("\n}")[0])
assert len(words) > 15 and len(types) > 25, "the compiler's lists are not where they were"
constants = [w for w in words if w in ("true", "false")]
storage = [w for w in words if w in ("fn", "let", "mut", "pub", "struct", "enum", "trait", "impl", "use")]
control = [w for w in words if w not in constants + storage]
# Words the parser takes for these in their places alone.
placed = {"for": r"\bfor\b(?=\s+[\w(])", "in": r"(?<=[\w)])\s+(in)\b(?=\s+[^=])", "extern": r"\bextern\b(?=\s+\")", "dyn": r"\bdyn\b(?=\s+[A-Z])", "const": r"\bconst\b(?=\s+\w)"}


def any_of(ws):
    return r"\b(" + "|".join(ws) + r")\b"


escape = {"name": "constant.character.escape.nazm", "match": r"\\(u\{[0-9a-fA-F]+\}|x[0-9a-fA-F]{2}|.)"}
hole = {"name": "meta.embedded.nazm", "begin": r"\{(?!\{)", "end": r"\}", "beginCaptures": {"0": {"name": "punctuation.section.embedded.begin.nazm"}},
        "endCaptures": {"0": {"name": "punctuation.section.embedded.end.nazm"}}, "patterns": [{"include": "#code"}]}
doubled = {"name": "constant.character.escape.nazm", "match": r"\{\{|\}\}"}


def string(begin, end, inside, name):
    return {"name": "string.quoted." + name + ".nazm", "begin": begin, "end": end, "patterns": inside,
            "beginCaptures": {"0": {"name": "punctuation.definition.string.begin.nazm"}}, "endCaptures": {"0": {"name": "punctuation.definition.string.end.nazm"}}}


grammar = {
    "$schema": "https://raw.githubusercontent.com/martinring/tmlanguage/master/tmlanguage.json",
    "comment": "Written by gen-grammar.py from the compiler's keywords and types.",
    "name": "Nazm",
    "scopeName": "source.nazm",
    "patterns": [{"include": "#code"}],
    "repository": {
        "code": {"patterns": [{"include": "#" + n} for n in ("comments", "strings", "numbers", "words", "calls", "marks", "braces")]},
        # A hole's own braces, so that the first `}` inside it does not end it.
        "braces": {"patterns": [{"begin": r"\{", "end": r"\}", "patterns": [{"include": "#code"}]}]},
        "comments": {"patterns": [
            {"name": "comment.line.documentation.nazm", "match": r"///.*$"},
            {"name": "comment.line.double-slash.nazm", "match": r"//.*$"},
            {"include": "#block"},
        ]},
        "block": {"name": "comment.block.nazm", "begin": r"/\*", "end": r"\*/", "patterns": [{"include": "#block"}]},
        "strings": {"patterns": [
            string(r'\br(#*)"', r'"\1', [], "raw"),
            string(r'\bf"""', r'"""', [escape, doubled, hole], "triple.interpolated"),
            string(r'\bf"', r'"|$', [escape, doubled, hole], "double.interpolated"),
            string(r'"""', r'"""', [escape], "triple"),
            string(r'"', r'"|$', [escape], "double"),
        ]},
        "numbers": {"patterns": [
            {"name": "constant.numeric.nazm", "match": r"\b(0x[0-9a-fA-F_]+|0b[01_]+|0o[0-7_]+|[0-9][0-9_]*(\.[0-9][0-9_]*)?([eE][+-]?[0-9_]+)?)\b"}]},
        "words": {"patterns": [
            {"match": r"\b(fn)\s+([A-Za-z_]\w*)", "captures": {"1": {"name": "storage.type.nazm"}, "2": {"name": "entity.name.function.nazm"}}},
            {"match": r"\b(struct|enum|trait)\s+([A-Za-z_]\w*)", "captures": {"1": {"name": "storage.type.nazm"}, "2": {"name": "entity.name.type.nazm"}}},
            {"name": "constant.language.nazm", "match": any_of(constants)},
            {"name": "storage.type.nazm", "match": any_of(storage)},
            {"name": "keyword.control.nazm", "match": any_of(control)},
            {"name": "keyword.control.nazm", "match": placed["for"]},
            {"match": placed["in"], "captures": {"1": {"name": "keyword.control.nazm"}}},
            {"name": "storage.modifier.nazm", "match": "|".join([placed["extern"], placed["dyn"], placed["const"]])},
            {"name": "support.type.nazm", "match": any_of(types)},
            {"name": "entity.name.type.nazm", "match": r"\b[A-Z]\w*\b"},
        ]},
        "calls": {"patterns": [{"match": r"\b([a-z_]\w*)(?=\s*(\[[^\]()]*\])?\()", "captures": {"1": {"name": "entity.name.function.nazm"}}}]},
        "marks": {"patterns": [
            {"name": "entity.other.attribute-name.nazm", "match": r"@[a-z_]\w*"},
            {"name": "keyword.operator.nazm", "match": r"->|=>|\.\.|&&|\|\||[-+*/%&|^]=|<<=?|>>=?|[=!<>]=|[-+*/%&|^~!<>=?]"},
        ]},
    },
}
text = json.dumps(grammar, indent=2) + "\n"
path = here / "syntaxes/nazm.tmLanguage.json"
if "--check" in sys.argv:
    if not path.exists() or path.read_text() != text:
        sys.exit("editors/vscode/syntaxes/nazm.tmLanguage.json is not what gen-grammar.py writes: run it")
else:
    path.write_text(text)
