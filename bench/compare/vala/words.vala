class Entry {
	public string word;
	public int count;

	public Entry (string word, int count) {
		this.word = word;
		this.count = count;
	}
}

int main (string[] args) {
	string text;
	try {
		FileUtils.get_contents (args[1], out text);
	} catch (FileError e) {
		stderr.printf ("%s\n", e.message);
		return 1;
	}
	var counts = new HashTable<string, int> (str_hash, str_equal);
	foreach (unowned string line in text.split ("\n")) {
		foreach (unowned string w in line.split (" ")) {
			if (w == "")
				continue;
			counts[w] = counts[w] + 1;
		}
	}
	var all = new GenericArray<Entry> ();
	counts.foreach ((w, n) => {
		all.add (new Entry (w, n));
	});
	all.sort ((a, b) => {
		if (a.count != b.count)
			return b.count - a.count;
		return strcmp (a.word, b.word);
	});
	stdout.printf ("%u\n", all.length);
	for (int i = 0; i < 10; i++)
		stdout.printf ("%s %d\n", all[i].word, all[i].count);
	return 0;
}
