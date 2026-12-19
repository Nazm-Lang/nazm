// Concurrency: N round trips (100,000 by default) between two actors; prints the sum of the values that
// came back. Pony mailboxes are unbounded (no capacity-1 channel); the exchange is lock-step, so one
// message is in flight at a time.
actor Echo
  be ping(from: Client, v: USize) =>
    from.pong(v + 1)

actor Client
  let _env: Env
  let _echo: Echo
  let _n: USize
  var _i: USize = 0
  var _sum: USize = 0

  new create(env: Env, echo: Echo, n: USize) =>
    _env = env
    _echo = echo
    _n = n
    _next()

  fun ref _next() =>
    if _i < _n then
      _echo.ping(this, _i)
    else
      _env.out.print(_sum.string())
    end

  be pong(v: USize) =>
    _sum = _sum + v
    _i = _i + 1
    _next()

actor Main
  new create(env: Env) =>
    let n = try env.args(1)?.usize()? else 100000 end
    Client(env, Echo, n)
