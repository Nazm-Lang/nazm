// Concurrency: memory per live task -- N tasks (100,000 by default) all suspended on one gate at once;
// main waits until every one has started, then opens the gate and they end.
import Synchronization

final class Started: Sendable {
    let v = Atomic<Int>(0)
}

actor Gate {
    private var open = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    func wait() async {
        if open { return }
        await withCheckedContinuation { waiters.append($0) }
    }
    func release() {
        open = true
        for w in waiters { w.resume() }
        waiters.removeAll()
    }
}

let n = CommandLine.arguments.count > 1 ? Int(CommandLine.arguments[1]) ?? 100_000 : 100_000
let gate = Gate()
let started = Started()
let all = Task {
    await withTaskGroup(of: Void.self) { group in
        for _ in 0..<n {
            group.addTask {
                started.v.add(1, ordering: .relaxed)
                await gate.wait()
            }
        }
    }
}
while started.v.load(ordering: .acquiring) < n {
    try await Task.sleep(for: .milliseconds(1))
}
await gate.release()
await all.value
print(started.v.load(ordering: .sequentiallyConsistent))
