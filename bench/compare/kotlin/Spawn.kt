// Concurrency: launch N coroutines (1,000,000 by default) on Dispatchers.Default, each adding 1 to a
// shared atomic counter; main joins them all and prints the count. kotlinx-coroutines-core-jvm.
import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.*

fun main(args: Array<String>) = runBlocking {
    val n = args.getOrNull(0)?.toInt() ?: 1000000
    val done = AtomicLong()
    coroutineScope {
        repeat(n) { launch(Dispatchers.Default) { done.incrementAndGet() } }
    }
    println(done.get())
}
