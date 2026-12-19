# Concurrency: memory per live task -- N fibers (100,000 by default) all blocked on one channel at once;
# main waits until every one has started, then closes the channel and they end.
require "wait_group"

# Fibers run in the default execution context, resized to every processor (-Dpreview_mt is deprecated;
# this is its replacement).
Fiber::ExecutionContext.default.resize(Fiber::ExecutionContext.default_workers_count)

n = ARGV[0]?.try(&.to_i) || 100000
gate = Channel(Int32).new(1)
started = Atomic(Int64).new(0)
wg = WaitGroup.new(n)
n.times do
  spawn do
    started.add(1)
    gate.receive?
    wg.done
  end
end
while started.get < n
  sleep 1.millisecond
end
gate.close
wg.wait
puts started.get
