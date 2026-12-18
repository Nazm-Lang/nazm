package main

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"

Entry :: struct {
	word:  string,
	count: int,
}

main :: proc() {
	data, err := os.read_entire_file(os.args[1], context.allocator)
	if err != nil {
		fmt.eprintln("cannot read file")
		os.exit(1)
	}
	text := string(data)
	counts := make(map[string]int)
	for w in strings.fields_iterator(&text) {
		counts[w] += 1
	}
	all := make([dynamic]Entry, 0, len(counts))
	for w, c in counts {
		append(&all, Entry{w, c})
	}
	slice.sort_by(all[:], proc(a, b: Entry) -> bool {
		if a.count != b.count {
			return a.count > b.count
		}
		return a.word < b.word
	})
	fmt.println(len(counts))
	for i in 0 ..< 10 {
		fmt.printf("%s %d\n", all[i].word, all[i].count)
	}
}
