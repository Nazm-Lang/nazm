// Concurrency: N round trips (100,000 by default) between two coroutines over two Channels of capacity 1;
// prints the sum of the values that came back.
import kotlinx.coroutines.*
import kotlinx.coroutines.channels.Channel

fun main(args: Array<String>) = runBlocking {
    val n = args.getOrNull(0)?.toInt() ?: 100000
    val ping = Channel<Int>(1)
    val pong = Channel<Int>(1)
    launch(Dispatchers.Default) {
        for (v in ping) pong.send(v + 1)
        pong.close()
    }
    val sum = async(Dispatchers.Default) {
        var s = 0L
        for (i in 0 until n) {
            ping.send(i)
            s += pong.receive()
        }
        ping.close()
        s
    }
    println(sum.await())
}
