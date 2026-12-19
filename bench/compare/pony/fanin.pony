// Concurrency: P producers (8 by default) each send 1,000,000 / P integers to one consumer, which sums
// them and prints the sum. The capacity-1,024 channel is modelled by credits: each producer may have
// at most 1,024 / P values unacknowledged and the consumer acknowledges every value it takes, so at most
// 1,024 are in flight in total (an actor mailbox has no capacity of its own).
actor Consumer
  let _env: Env
  var _left: USize
  var _sum: USize = 0

  new create(env: Env, total: USize) =>
    _env = env
    _left = total

  be value(from: Producer, v: USize) =>
    _sum = _sum + v
    from.ack()
    _left = _left - 1
    if _left == 0 then _env.out.print(_sum.string()) end

actor Producer
  let _c: Consumer
  var _i: USize
  let _end: USize
  var _credit: USize

  new create(c: Consumer, from: USize, count: USize, window: USize) =>
    _c = c
    _i = from
    _end = from + count
    _credit = window
    _pump()

  fun ref _pump() =>
    while (_credit > 0) and (_i < _end) do
      _c.value(this, _i)
      _i = _i + 1
      _credit = _credit - 1
    end

  be ack() =>
    _credit = _credit + 1
    _pump()

actor Main
  new create(env: Env) =>
    let producers = try env.args(1)?.usize()? else 8 end
    let each = 1000000 / producers
    let window = (1024 / producers).max(1)
    let c = Consumer(env, producers * each)
    var p: USize = 0
    while p < producers do
      Producer(c, p * each, each, window)
      p = p + 1
    end
