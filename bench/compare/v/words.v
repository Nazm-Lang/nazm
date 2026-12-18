import os

struct Entry {
	word  string
	count int
}

fn main() {
	text := os.read_file(os.args[1])!
	mut counts := map[string]int{}
	for w in text.fields() {
		counts[w]++
	}
	mut all := []Entry{cap: counts.len}
	for w, c in counts {
		all << Entry{w, c}
	}
	all.sort_with_compare(fn (a &Entry, b &Entry) int {
		if a.count != b.count {
			return if a.count > b.count { -1 } else { 1 }
		}
		return if a.word < b.word { -1 } else if a.word > b.word { 1 } else { 0 }
	})
	println(counts.len)
	for i in 0 .. 10 {
		println('${all[i].word} ${all[i].count}')
	}
}
