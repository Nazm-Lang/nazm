use IO, Map, Sort;

record Entry {
  var word: string;
  var count: int;
}

record ByCount: relativeComparator {
  proc compare(a: Entry, b: Entry): int {
    if a.count != b.count then return if a.count > b.count then -1 else 1;
    return if a.word < b.word then -1 else if a.word > b.word then 1 else 0;
  }
}

proc main(args: [] string) {
  var counts = new map(string, int);
  const r = openReader(args[1]);
  for line in r.lines(stripNewline=true) {
    for w in line.split(" ", ignoreEmpty=true) do
      counts[w] += 1;
  }
  var all: [0..<counts.size] Entry;
  var k = 0;
  for w in counts.keys() {
    all[k] = new Entry(w, counts[w]);
    k += 1;
  }
  sort(all, new ByCount());
  writeln(counts.size);
  for i in 0..<10 do writeln(all[i].word, " ", all[i].count);
}
