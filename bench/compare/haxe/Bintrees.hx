class Node {
	public var left:Node;
	public var right:Node;

	public function new(depth:Int) {
		if (depth > 0) {
			left = new Node(depth - 1);
			right = new Node(depth - 1);
		}
	}

	public function check():Int {
		return left != null ? 1 + left.check() + right.check() : 1;
	}
}

class Bintrees {
	static function main() {
		var minDepth = 4;
		var args = Sys.args();
		var maxDepth = args.length > 0 ? Std.parseInt(args[0]) : 10;
		if (maxDepth < minDepth + 2)
			maxDepth = minDepth + 2;
		var stretch = maxDepth + 1;
		Sys.println('stretch tree of depth $stretch\t check: ${new Node(stretch).check()}');
		var longLived = new Node(maxDepth);
		var d = minDepth;
		while (d <= maxDepth) {
			var iterations = 1 << (maxDepth - d + minDepth);
			var total = 0;
			for (i in 0...iterations)
				total += new Node(d).check();
			Sys.println('$iterations\t trees of depth $d\t check: $total');
			d += 2;
		}
		Sys.println('long lived tree of depth $maxDepth\t check: ${longLived.check()}');
	}
}
