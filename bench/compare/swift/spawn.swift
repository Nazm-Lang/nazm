// Concurrency: add N child tasks (1,000,000 by default) to a TaskGroup, each adding 1 to a shared
// atomic counter; the group is awaited, then the count is printed.
import Synchronization

final class Counter: Sendable {
    let v = Atomic<Int>(0)
}

let n = CommandLine.arguments.count > 1 ? Int(CommandLine.arguments[1]) ?? 1_000_000 : 1_000_000
let done = Counter()
await withTaskGroup(of: Void.self) { group in
    for _ in 0..<n {
        group.addTask { done.v.add(1, ordering: .relaxed) }
    }
}
print(done.v.load(ordering: .sequentiallyConsistent))
