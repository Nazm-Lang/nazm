// Concurrency: the parallel CPU job -- W child tasks of a TaskGroup count the primes below 3,000,000 in
// blocks of 1,000; block b is worker (b mod W)'s. Tasks run on the cooperative pool (one thread per processor).
func isPrime(_ n: Int) -> Bool {
    if n < 2 { return false }
    if n % 2 == 0 { return n == 2 }
    var d = 3
    while d * d <= n {
        if n % d == 0 { return false }
        d += 2
    }
    return true
}

func count(_ w: Int, _ workers: Int) -> Int {
    var found = 0
    var b = w
    while b < 3000 {
        for n in (b * 1000)..<(b * 1000 + 1000) where isPrime(n) { found += 1 }
        b += workers
    }
    return found
}

let workers = CommandLine.arguments.count > 1 ? Int(CommandLine.arguments[1]) ?? 1 : 1
let total = await withTaskGroup(of: Int.self) { group -> Int in
    for w in 0..<workers { group.addTask { count(w, workers) } }
    var t = 0
    for await f in group { t += f }
    return t
}
print(total)
