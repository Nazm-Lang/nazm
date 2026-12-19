class Node {
	public Node? left = null;
	public Node? right = null;

	public Node (int depth) {
		if (depth > 0) {
			left = new Node (depth - 1);
			right = new Node (depth - 1);
		}
	}

	public long check () {
		return left != null ? 1 + left.check () + right.check () : 1;
	}
}

void main (string[] args) {
	int min_depth = 4;
	int max_depth = args.length > 1 ? int.parse (args[1]) : 10;
	if (max_depth < min_depth + 2)
		max_depth = min_depth + 2;
	int stretch = max_depth + 1;
	stdout.printf ("stretch tree of depth %d\t check: %ld\n", stretch, new Node (stretch).check ());
	var long_lived = new Node (max_depth);
	for (int d = min_depth; d <= max_depth; d += 2) {
		long iterations = 1L << (max_depth - d + min_depth);
		long total = 0;
		for (long i = 0; i < iterations; i++)
			total += new Node (d).check ();
		stdout.printf ("%ld\t trees of depth %d\t check: %ld\n", iterations, d, total);
	}
	stdout.printf ("long lived tree of depth %d\t check: %ld\n", max_depth, long_lived.check ());
}
