# Concurrency: N round trips (100,000 by default) between two tasks over two Channels of capacity 1;
# prints the sum of the values that came back. Run with `julia -t auto`.
n = length(ARGS) > 0 ? parse(Int, ARGS[1]) : 100000
ping = Channel{Int}(1)
pong = Channel{Int}(1)
out = Channel{Int}(1)
Threads.@spawn begin
    for v in ping
        put!(pong, v + 1)
    end
    close(pong)
end
Threads.@spawn begin
    sum = 0
    for i in 0:n-1
        put!(ping, i)
        sum += take!(pong)
    end
    close(ping)
    put!(out, sum)
end
println(take!(out))
