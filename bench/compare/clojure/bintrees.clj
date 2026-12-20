(defn make [^long depth]
  (if (> depth 0)
    [(make (dec depth)) (make (dec depth))]
    [nil nil]))

(defn check ^long [node]
  (let [l (node 0)]
    (if (nil? l) 1 (+ 1 (check l) (check (node 1))))))

(let [min-depth 4
      max-depth (max (if-let [a (first *command-line-args*)] (Long/parseLong a) 10) (+ min-depth 2))
      stretch (inc max-depth)]
  (println (str "stretch tree of depth " stretch "\t check: " (check (make stretch))))
  (let [long-lived (make max-depth)]
    (doseq [d (range min-depth (inc max-depth) 2)]
      (let [iterations (bit-shift-left 1 (+ (- max-depth d) min-depth))
            total (loop [i 0 total 0]
                    (if (< i iterations) (recur (inc i) (+ total (check (make d)))) total))]
        (println (str iterations "\t trees of depth " d "\t check: " total))))
    (println (str "long lived tree of depth " max-depth "\t check: " (check long-lived)))))
