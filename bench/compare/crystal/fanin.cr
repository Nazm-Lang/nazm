# Concurrency: P producers (8 by default) each send 1,000,000 / P integers into one channel of capacity
# 1,024; main sums them and prints the sum.
require "wait_group"

# Fibers run in the default execution context, resized to every processor (-Dpreview_mt is deprecated;
# this is its replacement).
Fiber::ExecutionContext.default.resize(Fiber::ExecutionContext.default_workers_count)

producers = ARGV[0]?.try(&.to_i) || 8
each = 1000000 // producers
c = Channel(Int32).new(1024)
wg = WaitGroup.new(producers)
producers.times do |p|
  spawn do
    from = p * each
    (from...from + each).each { |i| c.send(i) }
    wg.done
  end
end
spawn do
  wg.wait
  c.close
end
sum = 0_i64
while v = c.receive?
  sum += v
end
puts sum
