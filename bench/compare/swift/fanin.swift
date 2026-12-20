// Concurrency: P producers (8 by default) each send 1,000,000 / P integers into one AsyncStream; main
// sums them and prints the sum. DEVIATION: AsyncStream's buffer is unbounded (the standard library has no
// bounded channel with back-pressure), so producers never block; the capacity-1,024 bound is not kept.
let producers = CommandLine.arguments.count > 1 ? Int(CommandLine.arguments[1]) ?? 8 : 8
let each = 1_000_000 / producers
let (stream, input) = AsyncStream.makeStream(of: Int.self)
Task {
    await withTaskGroup(of: Void.self) { group in
        for p in 0..<producers {
            group.addTask {
                for i in (p * each)..<(p * each + each) { input.yield(i) }
            }
        }
    }
    input.finish()
}
var sum = 0
for await v in stream { sum += v }
print(sum)
