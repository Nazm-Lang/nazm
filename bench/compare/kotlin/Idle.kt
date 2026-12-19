// Concurrency: memory per live task -- N coroutines (100,000 by default) all suspended on one gate at
// once; main waits until every one has started, then opens the gate and they end.
import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.*

fun main(args: Array<String>) = runBlocking {
    val n = args.getOrNull(0)?.toInt() ?: 100000
    val gate = CompletableDeferred<Unit>()
    val started = AtomicLong()
    val jobs = List(n) {
        launch(Dispatchers.Default) {
            started.incrementAndGet()
            gate.await()
        }
    }
    while (started.get() < n) delay(1)
    gate.complete(Unit)
    jobs.joinAll()
    println(started.get())
}
