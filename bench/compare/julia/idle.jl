# Concurrency: memory per live task -- N tasks (100,000 by default) all blocked on one Base.Event at once;
# main waits until every one has started, then notifies the event (wakes all) and they end.
# Run with `julia -t auto`.
n = length(ARGS) > 0 ? parse(Int, ARGS[1]) : 100000
gate = Base.Event()
started = Threads.Atomic{Int}(0)
tasks = [Threads.@spawn(begin
                            Threads.atomic_add!(started, 1)
                            wait(gate)
                        end) for _ in 1:n]
while started[] < n
    sleep(0.001)
end
notify(gate)
foreach(wait, tasks)
println(started[])
