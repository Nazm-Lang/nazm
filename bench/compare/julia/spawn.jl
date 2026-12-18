# Concurrency: Threads.@spawn N tasks (1,000,000 by default), each adding 1 to a shared atomic counter;
# @sync waits for all of them, then the count is printed. Run with `julia -t auto`.
n = length(ARGS) > 0 ? parse(Int, ARGS[1]) : 1000000
done = Threads.Atomic{Int}(0)
@sync for _ in 1:n
    Threads.@spawn Threads.atomic_add!(done, 1)
end
println(done[])
