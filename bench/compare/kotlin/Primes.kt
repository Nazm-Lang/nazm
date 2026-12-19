// Concurrency: the parallel CPU job -- W coroutines on Dispatchers.Default count the primes below
// 3,000,000 in blocks of 1,000; block b is worker (b mod W)'s.
import kotlinx.coroutines.*

fun isPrime(n: Int): Boolean {
    if (n < 2) return false
    if (n % 2 == 0) return n == 2
    var d = 3
    while (d.toLong() * d <= n) {
        if (n % d == 0) return false
        d += 2
    }
    return true
}

fun count(w: Int, workers: Int): Int {
    var found = 0
    var b = w
    while (b < 3000) {
        for (n in b * 1000 until b * 1000 + 1000) if (isPrime(n)) found++
        b += workers
    }
    return found
}

fun main(args: Array<String>) = runBlocking {
    val workers = args.getOrNull(0)?.toInt() ?: 1
    val parts = (0 until workers).map { w -> async(Dispatchers.Default) { count(w, workers) } }
    println(parts.awaitAll().sum())
}
