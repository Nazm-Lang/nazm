class val Node
  let left: (Node | None)
  let right: (Node | None)

  new val create(depth: I64) =>
    if depth > 0 then
      left = Node(depth - 1)
      right = Node(depth - 1)
    else
      left = None
      right = None
    end

  fun check(): I64 =>
    match (left, right)
    | (let l: Node, let r: Node) => 1 + l.check() + r.check()
    else
      1
    end

actor Main
  new create(env: Env) =>
    let min_depth: I64 = 4
    var max_depth: I64 = try env.args(1)?.i64()? else 10 end
    if max_depth < (min_depth + 2) then max_depth = min_depth + 2 end
    let stretch = max_depth + 1
    env.out.print("stretch tree of depth " + stretch.string() + "\t check: "
      + Node(stretch).check().string())
    let long_lived = Node(max_depth)
    var d = min_depth
    while d <= max_depth do
      let iterations: I64 = I64(1) << (((max_depth - d) + min_depth).u64())
      var total: I64 = 0
      var i: I64 = 0
      while i < iterations do
        total = total + Node(d).check()
        i = i + 1
      end
      env.out.print(iterations.string() + "\t trees of depth " + d.string()
        + "\t check: " + total.string())
      d = d + 2
    end
    env.out.print("long lived tree of depth " + max_depth.string() + "\t check: "
      + long_lived.check().string())
