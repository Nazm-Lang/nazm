class Node
  getter left : Node?
  getter right : Node?

  def initialize(@left = nil, @right = nil)
  end
end

def make(depth : Int32) : Node
  depth > 0 ? Node.new(make(depth - 1), make(depth - 1)) : Node.new
end

def check(n : Node) : Int64
  l = n.left
  r = n.right
  l && r ? 1_i64 + check(l) + check(r) : 1_i64
end

min_depth = 4
max_depth = {(ARGV[0]? || "10").to_i, min_depth + 2}.max
stretch = max_depth + 1
puts "stretch tree of depth #{stretch}\t check: #{check(make(stretch))}"
long_lived = make(max_depth)
min_depth.step(to: max_depth, by: 2) do |d|
  iterations = 1_i64 << (max_depth - d + min_depth)
  total = 0_i64
  iterations.times { total += check(make(d)) }
  puts "#{iterations}\t trees of depth #{d}\t check: #{total}"
end
puts "long lived tree of depth #{max_depth}\t check: #{check(long_lived)}"
