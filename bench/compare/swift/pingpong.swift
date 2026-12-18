// Concurrency: N round trips (100,000 by default) between two tasks over two AsyncStreams; prints the sum
// of the values that came back. AsyncStream has no capacity-1 bound (yield never suspends); the
// exchange is lock-step, so at most one value is buffered in each stream at a time.
let n = CommandLine.arguments.count > 1 ? Int(CommandLine.arguments[1]) ?? 100_000 : 100_000
let (ping, pingIn) = AsyncStream.makeStream(of: Int.self)
let (pong, pongIn) = AsyncStream.makeStream(of: Int.self)
let echo = Task {
    for await v in ping { pongIn.yield(v + 1) }
    pongIn.finish()
}
let client = Task { () -> Int in
    var it = pong.makeAsyncIterator()
    var sum = 0
    for i in 0..<n {
        pingIn.yield(i)
        sum += await it.next()!
    }
    pingIn.finish()
    return sum
}
print(await client.value)
await echo.value
