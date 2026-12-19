val pi = 3.141592653589793
val solarMass = 4.0 * pi * pi
val daysPerYear = 365.24

(* one row per body: x y z vx vy vz mass *)
val bodies : real array array = Array.fromList (map Array.fromList [
  [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, solarMass],
  [4.84143144246472090E0, ~1.16032004402742839E0, ~1.03622044471123109E~01,
   1.66007664274403694E~03 * daysPerYear, 7.69901118419740425E~03 * daysPerYear,
   ~6.90460016972063023E~05 * daysPerYear, 9.54791938424326609E~04 * solarMass],
  [8.34336671824457987E0, 4.12479856412430479E0, ~4.03523417114321381E~01,
   ~2.76742510726862411E~03 * daysPerYear, 4.99852801234917238E~03 * daysPerYear,
   2.30417297573763929E~05 * daysPerYear, 2.85885980666130812E~04 * solarMass],
  [1.28943695621391310E1, ~1.51111514016986312E1, ~2.23307578892655734E~01,
   2.96460137564761618E~03 * daysPerYear, 2.37847173959480950E~03 * daysPerYear,
   ~2.96589568540237556E~05 * daysPerYear, 4.36624404335156298E~05 * solarMass],
  [1.53796971148509165E1, ~2.59193146099879641E1, 1.79258772950371181E~01,
   2.68067772490389322E~03 * daysPerYear, 1.62824170038242295E~03 * daysPerYear,
   ~9.51592254519715870E~05 * daysPerYear, 5.15138902046611451E~05 * solarMass]])

val n = Array.length bodies
fun get (b, i) = Array.sub (b, i)
fun set (b, i, v) = Array.update (b, i, v)

fun offsetMomentum () =
  let
    fun sum k = Array.foldl (fn (b, acc) => acc + get (b, k) * get (b, 6)) 0.0 bodies
    val sun = Array.sub (bodies, 0)
  in
    set (sun, 3, ~(sum 3) / solarMass);
    set (sun, 4, ~(sum 4) / solarMass);
    set (sun, 5, ~(sum 5) / solarMass)
  end

fun energy () =
  let
    fun loop (i, e) =
      if i = n then e
      else
        let
          val a = Array.sub (bodies, i)
          val e = e + 0.5 * get (a, 6) *
                  (get (a, 3) * get (a, 3) + get (a, 4) * get (a, 4) + get (a, 5) * get (a, 5))
          fun inner (j, e) =
            if j = n then e
            else
              let
                val b = Array.sub (bodies, j)
                val dx = get (a, 0) - get (b, 0)
                val dy = get (a, 1) - get (b, 1)
                val dz = get (a, 2) - get (b, 2)
              in inner (j + 1, e - get (a, 6) * get (b, 6) / Math.sqrt (dx * dx + dy * dy + dz * dz)) end
        in loop (i + 1, inner (i + 1, e)) end
  in loop (0, 0.0) end

fun advance dt =
  let
    fun pairs i =
      if i < n then
        let
          val a = Array.sub (bodies, i)
          fun inner j =
            if j < n then
              let
                val b = Array.sub (bodies, j)
                val dx = get (a, 0) - get (b, 0)
                val dy = get (a, 1) - get (b, 1)
                val dz = get (a, 2) - get (b, 2)
                val d2 = dx * dx + dy * dy + dz * dz
                val mag = dt / (d2 * Math.sqrt d2)
              in
                set (a, 3, get (a, 3) - dx * get (b, 6) * mag);
                set (a, 4, get (a, 4) - dy * get (b, 6) * mag);
                set (a, 5, get (a, 5) - dz * get (b, 6) * mag);
                set (b, 3, get (b, 3) + dx * get (a, 6) * mag);
                set (b, 4, get (b, 4) + dy * get (a, 6) * mag);
                set (b, 5, get (b, 5) + dz * get (a, 6) * mag);
                inner (j + 1)
              end
            else ()
        in inner (i + 1); pairs (i + 1) end
      else ()
    fun move i =
      if i < n then
        let val b = Array.sub (bodies, i)
        in
          set (b, 0, get (b, 0) + dt * get (b, 3));
          set (b, 1, get (b, 1) + dt * get (b, 4));
          set (b, 2, get (b, 2) + dt * get (b, 5));
          move (i + 1)
        end
      else ()
  in pairs 0; move 0 end

fun fmt x = String.map (fn #"~" => #"-" | c => c) (Real.fmt (StringCvt.FIX (SOME 9)) x)

val steps =
  case CommandLine.arguments () of
    a :: _ => valOf (Int.fromString a)
  | [] => 1000

val () = offsetMomentum ()
val () = print (fmt (energy ()) ^ "\n")
val () = let fun go i = if i < steps then (advance 0.01; go (i + 1)) else () in go 0 end
val () = print (fmt (energy ()) ^ "\n")
