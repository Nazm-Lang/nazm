// Concurrency: the parallel CPU job -- W actors count the primes below 3,000,000 in blocks of 1,000;
// block b is worker (b mod W)'s. The Pony runtime runs actors on one scheduler thread per processor.
primitive Primes
  fun is_prime(n: USize): Bool =>
    if n < 2 then return false end
    if (n % 2) == 0 then return n == 2 end
    var d: USize = 3
    while (d * d) <= n do
      if (n % d) == 0 then return false end
      d = d + 2
    end
    true

actor Collector
  let _env: Env
  var _left: USize
  var _total: USize = 0

  new create(env: Env, workers: USize) =>
    _env = env
    _left = workers

  be found(f: USize) =>
    _total = _total + f
    _left = _left - 1
    if _left == 0 then _env.out.print(_total.string()) end

actor Worker
  let _w: USize
  let _workers: USize
  let _c: Collector

  new create(w: USize, workers: USize, c: Collector) =>
    _w = w
    _workers = workers
    _c = c
    run()

  be run() =>
    var found: USize = 0
    var b = _w
    while b < 3000 do
      var n = b * 1000
      let e = n + 1000
      while n < e do
        if Primes.is_prime(n) then found = found + 1 end
        n = n + 1
      end
      b = b + _workers
    end
    _c.found(found)

actor Main
  new create(env: Env) =>
    let workers = try env.args(1)?.usize()? else 1 end
    let c = Collector(env, workers)
    var w: USize = 0
    while w < workers do
      Worker(w, workers, c)
      w = w + 1
    end
