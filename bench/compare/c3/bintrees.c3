import std::io;

struct Node
{
	Node* left;
	Node* right;
}

fn Node* make(int depth)
{
	Node* n = mem::new(Node);
	if (depth > 0)
	{
		n.left = make(depth - 1);
		n.right = make(depth - 1);
	}
	return n;
}

fn long check(Node* n)
{
	return n.left ? 1 + check(n.left) + check(n.right) : 1;
}

fn void release(Node* n)
{
	if (n.left)
	{
		release(n.left);
		release(n.right);
	}
	mem::free(n);
}

fn void main(String[] args)
{
	int min_depth = 4;
	int max_depth = args.len > 1 ? args[1].to_int()!! : 10;
	if (max_depth < min_depth + 2) max_depth = min_depth + 2;
	int stretch = max_depth + 1;
	Node* s = make(stretch);
	io::printfn("stretch tree of depth %d\t check: %d", stretch, check(s));
	release(s);
	Node* long_lived = make(max_depth);
	for (int d = min_depth; d <= max_depth; d += 2)
	{
		long iterations = 1L << (max_depth - d + min_depth);
		long total = 0;
		for (long i = 0; i < iterations; i++)
		{
			Node* t = make(d);
			total += check(t);
			release(t);
		}
		io::printfn("%d\t trees of depth %d\t check: %d", iterations, d, total);
	}
	io::printfn("long lived tree of depth %d\t check: %d", max_depth, check(long_lived));
	release(long_lived);
}
