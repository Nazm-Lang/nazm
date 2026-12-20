// Concurrency: spawn N actors (1,000,000 by default), each adding 1 to a shared counter; main's counter
// prints the count when all have reported. Pony has no shared mutable state, so the "shared atomic
// counter" is a Counter actor that every Worker sends one message to.
actor Counter
  let _env: Env
  let _n: USize
  var _count: USize = 0

  new create(env: Env, n: USize) =>
    _env = env
    _n = n
    if n == 0 then env.out.print("0") end

  be add() =>
    _count = _count + 1
    if _count == _n then _env.out.print(_count.string()) end

actor Worker
  new create(c: Counter) =>
    c.add()

actor Main
  new create(env: Env) =>
    let n = try env.args(1)?.usize()? else 1000000 end
    let c = Counter(env, n)
    var i: USize = 0
    while i < n do
      Worker(c)
      i = i + 1
    end
