# Concurrency: the parallel CPU job -- W fibers count the primes below 3,000,000 in blocks of 1,000;
# block b is worker (b mod W)'s.
require "wait_group"

# Fibers run in the default execution context, resized to every processor (-Dpreview_mt is deprecated;
# this is its replacement).
Fiber::ExecutionContext.default.resize(Fiber::ExecutionContext.default_workers_count)

def prime?(n : Int32) : Bool
  return false if n < 2
  return n == 2 if n % 2 == 0
  d = 3
  while d.to_i64 * d <= n
    return false if n % d == 0
    d += 2
  end
  true
end

def count(w : Int32, workers : Int32) : Int32
  found = 0
  b = w
  while b < 3000
    (b * 1000...b * 1000 + 1000).each { |n| found += 1 if prime?(n) }
    b += workers
  end
  found
end

workers = (ARGV[0]?.try(&.to_i) || 1).to_i32
out = Channel(Int32).new(workers)
workers.times { |w| spawn { out.send(count(w.to_i32, workers)) } }
total = 0
workers.times { total += out.receive }
puts total
