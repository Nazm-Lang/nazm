# Concurrency: N round trips (100,000 by default) between two fibers over two channels of capacity 1;
# prints the sum of the values that came back.
require "wait_group"

# Fibers run in the default execution context, resized to every processor (-Dpreview_mt is deprecated;
# this is its replacement).
Fiber::ExecutionContext.default.resize(Fiber::ExecutionContext.default_workers_count)

n = ARGV[0]?.try(&.to_i) || 100000
ping = Channel(Int32).new(1)
pong = Channel(Int32).new(1)
result = Channel(Int64).new(1)
spawn do
  while v = ping.receive?
    pong.send(v + 1)
  end
  pong.close
end
spawn do
  sum = 0_i64
  n.times do |i|
    ping.send(i)
    sum += pong.receive
  end
  ping.close
  result.send(sum)
end
puts result.receive
