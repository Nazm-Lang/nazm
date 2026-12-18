// Word counts: the text is read once into one buffer; the dictionary (open addressing,
// linear probing, stdlib) is keyed by slices into that buffer, so no word is copied.
import std;
import dictionary;
import os;

struct Entry { word: u8[:], count: i64 }

fn main() {
    var path: u8[>..] = [];
    arg(1, path);
    var text: u8[>..] = [];
    guard read_file(path, text) else { print("cannot read ", path); exit(1); }

    var counts = dictionary<u8[:], i64> {};
    var i = 0;
    while i < text.len {
        while i < text.len && (text[i] == ' ' || text[i] == '\n') { i++; }
        let start = i;
        while i < text.len && text[i] != ' ' && text[i] != '\n' { i++; }
        guard i > start else { continue; }
        counts.update(text[start..i], 0) { it += 1; };
    }

    var rows: Entry[>..] = [];
    counts.each() { w, n => rows.push(Entry { word: w, count: n }); };
    sort(rows) { a, b => a.count > b.count || (a.count == b.count && compare(a.word, b.word) < 0) };

    print(rows.len);
    for r in rows[..10] { print(r.word, " ", r.count); }
}
