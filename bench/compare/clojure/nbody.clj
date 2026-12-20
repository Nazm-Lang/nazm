(set! *unchecked-math* true)

(def ^:const pi 3.141592653589793)
(def ^:const solar-mass (* 4 pi pi))
(def ^:const days-per-year 365.24)

;; each body is a double-array [x y z vx vy vz mass]
(defn body ^doubles [x y z vx vy vz m]
  (double-array [x y z vx vy vz m]))

(def bodies
  [(body 0 0 0 0 0 0 solar-mass)
   (body 4.84143144246472090e+00 -1.16032004402742839e+00 -1.03622044471123109e-01
         (* 1.66007664274403694e-03 days-per-year) (* 7.69901118419740425e-03 days-per-year)
         (* -6.90460016972063023e-05 days-per-year) (* 9.54791938424326609e-04 solar-mass))
   (body 8.34336671824457987e+00 4.12479856412430479e+00 -4.03523417114321381e-01
         (* -2.76742510726862411e-03 days-per-year) (* 4.99852801234917238e-03 days-per-year)
         (* 2.30417297573763929e-05 days-per-year) (* 2.85885980666130812e-04 solar-mass))
   (body 1.28943695621391310e+01 -1.51111514016986312e+01 -2.23307578892655734e-01
         (* 2.96460137564761618e-03 days-per-year) (* 2.37847173959480950e-03 days-per-year)
         (* -2.96589568540237556e-05 days-per-year) (* 4.36624404335156298e-05 solar-mass))
   (body 1.53796971148509165e+01 -2.59193146099879641e+01 1.79258772950371181e-01
         (* 2.68067772490389322e-03 days-per-year) (* 1.62824170038242295e-03 days-per-year)
         (* -9.51592254519715870e-05 days-per-year) (* 5.15138902046611451e-05 solar-mass))])

(def ^:const X 0) (def ^:const Y 1) (def ^:const Z 2)
(def ^:const VX 3) (def ^:const VY 4) (def ^:const VZ 5) (def ^:const M 6)

(defn offset-momentum []
  (let [px (reduce + (map #(* (aget ^doubles % VX) (aget ^doubles % M)) bodies))
        py (reduce + (map #(* (aget ^doubles % VY) (aget ^doubles % M)) bodies))
        pz (reduce + (map #(* (aget ^doubles % VZ) (aget ^doubles % M)) bodies))
        ^doubles sun (first bodies)]
    (aset sun VX (/ (- px) solar-mass))
    (aset sun VY (/ (- py) solar-mass))
    (aset sun VZ (/ (- pz) solar-mass))))

(defn energy ^double []
  (let [bs (vec bodies) n (count bs)]
    (loop [i 0 e 0.0]
      (if (< i n)
        (let [^doubles a (bs i)
              e (+ e (* 0.5 (aget a M) (+ (* (aget a VX) (aget a VX)) (* (aget a VY) (aget a VY))
                                          (* (aget a VZ) (aget a VZ)))))
              e (loop [j (inc i) e e]
                  (if (< j n)
                    (let [^doubles b (bs j)
                          dx (- (aget a X) (aget b X))
                          dy (- (aget a Y) (aget b Y))
                          dz (- (aget a Z) (aget b Z))]
                      (recur (inc j) (- e (/ (* (aget a M) (aget b M))
                                             (Math/sqrt (+ (* dx dx) (* dy dy) (* dz dz)))))))
                    e))]
          (recur (inc i) e))
        e))))

(defn advance [^double dt]
  (let [bs (vec bodies) n (count bs)]
    (loop [i 0]
      (when (< i n)
        (let [^doubles a (bs i)]
          (loop [j (inc i)]
            (when (< j n)
              (let [^doubles b (bs j)
                    dx (- (aget a X) (aget b X))
                    dy (- (aget a Y) (aget b Y))
                    dz (- (aget a Z) (aget b Z))
                    d2 (+ (* dx dx) (* dy dy) (* dz dz))
                    mag (/ dt (* d2 (Math/sqrt d2)))]
                (aset a VX (- (aget a VX) (* dx (aget b M) mag)))
                (aset a VY (- (aget a VY) (* dy (aget b M) mag)))
                (aset a VZ (- (aget a VZ) (* dz (aget b M) mag)))
                (aset b VX (+ (aget b VX) (* dx (aget a M) mag)))
                (aset b VY (+ (aget b VY) (* dy (aget a M) mag)))
                (aset b VZ (+ (aget b VZ) (* dz (aget a M) mag))))
              (recur (inc j)))))
        (recur (inc i))))
    (doseq [^doubles b bs]
      (aset b X (+ (aget b X) (* dt (aget b VX))))
      (aset b Y (+ (aget b Y) (* dt (aget b VY))))
      (aset b Z (+ (aget b Z) (* dt (aget b VZ)))))))

(let [n (if-let [a (first *command-line-args*)] (Long/parseLong a) 1000)]
  (offset-momentum)
  (println (format "%.9f" (energy)))
  (loop [i 0]
    (when (< i n) (advance 0.01) (recur (inc i))))
  (println (format "%.9f" (energy))))
