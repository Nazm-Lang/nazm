# Concurrency: P producers (8 by default) each send 1,000,000 / P integers into one Channel of capacity
# 1,024; main sums them and prints the sum. Run with `julia -t auto`.
producers = length(ARGS) > 0 ? parse(Int, ARGS[1]) : 8
each = 1000000 ÷ producers
c = Channel{Int}(1024)
tasks = [Threads.@spawn(for i in p*each:p*each+each-1
                            put!(c, i)
                        end) for p in 0:producers-1]
Threads.@spawn begin
    foreach(wait, tasks)
    close(c)
end
sum = 0
for v in c
    global sum += v
end
println(sum)
