# Concurrency: the parallel CPU job -- W tasks (Threads.@spawn, `julia -t auto`) count the primes below
# 3,000,000 in blocks of 1,000; block b is worker (b mod W)'s.
function isprime_(n::Int)
    n < 2 && return false
    n % 2 == 0 && return n == 2
    d = 3
    while d * d <= n
        n % d == 0 && return false
        d += 2
    end
    return true
end

function count_(w::Int, workers::Int)
    found = 0
    b = w
    while b < 3000
        for n in b*1000:b*1000+999
            isprime_(n) && (found += 1)
        end
        b += workers
    end
    return found
end

workers = length(ARGS) > 0 ? parse(Int, ARGS[1]) : 1
tasks = [Threads.@spawn(count_(w, workers)) for w in 0:workers-1]
println(sum(fetch, tasks))
