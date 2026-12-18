class Words {
	static function main() {
		var text = sys.io.File.getContent(Sys.args()[0]);
		var counts = new Map<String, Int>();
		for (line in text.split("\n")) {
			for (w in line.split(" ")) {
				if (w == "")
					continue;
				var c = counts.get(w);
				counts.set(w, c == null ? 1 : c + 1);
			}
		}
		var all = [for (w => n in counts) {word: w, count: n}];
		all.sort(function(a, b) {
			if (a.count != b.count)
				return b.count - a.count;
			return a.word < b.word ? -1 : (a.word > b.word ? 1 : 0);
		});
		Sys.println(all.length);
		for (i in 0...10)
			Sys.println(all[i].word + " " + all[i].count);
	}
}
