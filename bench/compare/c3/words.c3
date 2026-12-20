import std::io, std::collections::map, std::sort;

struct Entry
{
	String word;
	long count;
}

fn int by_count(Entry a, Entry b)
{
	if (a.count != b.count) return a.count > b.count ? -1 : 1;
	return a.word.compare_to(b.word);
}

fn void? run(String path)
{
	char[] data = file::load_temp(path)!;
	HashMap{String, long} counts;
	counts.tinit();
	Splitter lines = ((String)data).tokenize("\n");
	while (try line = lines.next())
	{
		Splitter words = line.tokenize(" ");
		while (try w = words.next())
		{
			(*counts.get_or_create_ref(w))++;
		}
	}
	Entry[] all = mem::talloc_array(Entry, counts.len());
	usz n = 0;
	counts.@each(; String word, long count)
	{
		all[n++] = { word, count };
	};
	sort::quicksort(all, &by_count);
	io::printfn("%d", all.len);
	for (usz i = 0; i < 10; i++) io::printfn("%s %d", all[i].word, all[i].count);
}

fn void main(String[] args)
{
	if (catch err = run(args[1])) io::printfn("error: %s", err);
}
