# Concurrency: spawn N fibers (1,000,000 by default), each adding 1 to a shared atomic counter; a
# WaitGroup waits for all of them, then the count is printed.
require "wait_group"

# Fibers run in the default execution context, resized to every processor (-Dpreview_mt is deprecated;
# this is its replacement).
Fiber::ExecutionContext.default.resize(Fiber::ExecutionContext.default_workers_count)

n = ARGV[0]?.try(&.to_i) || 1000000
done = Atomic(Int64).new(0)
wg = WaitGroup.new(n)
n.times do
  spawn do
    done.add(1)
    wg.done
  end
end
wg.wait
puts done.get
