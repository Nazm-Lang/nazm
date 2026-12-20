// Concurrency: memory per live task -- N actors (100,000 by default) all idle (no message to run) at
// once; the coordinator waits until every one has reported in, then tells each to finish, and prints
// the started count. Pony has no blocking receive: an idle actor is one with an empty mailbox.
actor Sleeper
  new create(c: Coord) =>
    c.started(this)

  be go(c: Coord) =>
    c.finished()

actor Coord
  let _env: Env
  let _n: USize
  let _all: Array[Sleeper]
  var _finished: USize = 0

  new create(env: Env, n: USize) =>
    _env = env
    _n = n
    _all = Array[Sleeper](n)
    if n == 0 then env.out.print("0") end

  be started(s: Sleeper) =>
    _all.push(s)
    if _all.size() == _n then
      for x in _all.values() do x.go(this) end
    end

  be finished() =>
    _finished = _finished + 1
    if _finished == _n then _env.out.print(_all.size().string()) end

actor Main
  new create(env: Env) =>
    let n = try env.args(1)?.usize()? else 100000 end
    let c = Coord(env, n)
    var i: USize = 0
    while i < n do
      Sleeper(c)
      i = i + 1
    end
