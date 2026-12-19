(require '[clojure.string :as str])

(let [counts (frequencies (remove empty? (str/split (slurp (first *command-line-args*)) #"[ \n]+")))
      all (sort-by (fn [[w c]] [(- c) w]) counts)]
  (println (count counts))
  (doseq [[w c] (take 10 all)]
    (println w c)))
