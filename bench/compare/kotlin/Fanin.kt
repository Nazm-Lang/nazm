// Concurrency: P producers (8 by default) each send 1,000,000 / P integers into one Channel of capacity
// 1,024; main sums them and prints the sum.
import kotlinx.coroutines.*
import kotlinx.coroutines.channels.Channel

fun main(args: Array<String>) = runBlocking {
    val producers = args.getOrNull(0)?.toInt() ?: 8
    val each = 1000000 / producers
    val c = Channel<Int>(1024)
    val jobs = (0 until producers).map { p ->
        launch(Dispatchers.Default) {
            for (i in p * each until p * each + each) c.send(i)
        }
    }
    launch { jobs.joinAll(); c.close() }
    var sum = 0L
    for (v in c) sum += v
    println(sum)
}
