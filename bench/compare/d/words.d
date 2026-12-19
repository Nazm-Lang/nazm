import std.algorithm : sort;
import std.array : array, split;
import std.file : readText;
import std.stdio;
import std.typecons : Tuple, tuple;

void main(string[] args) {
    long[string] counts;
    foreach (w; readText(args[1]).split())
        counts[w]++;
    auto all = new Tuple!(string, long)[](counts.length);
    size_t i = 0;
    foreach (w, c; counts)
        all[i++] = tuple(w, c);
    all.sort!((a, b) => a[1] != b[1] ? a[1] > b[1] : a[0] < b[0]);
    writeln(counts.length);
    foreach (e; all[0 .. 10])
        writefln("%s %d", e[0], e[1]);
}
