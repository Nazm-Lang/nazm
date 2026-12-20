use "collections"
use "files"

class val Entry is Comparable[Entry box]
  let word: String
  let count: USize
  new val create(word': String, count': USize) =>
    word = word'
    count = count'
  fun eq(that: Entry box): Bool => (count == that.count) and (word == that.word)
  fun lt(that: Entry box): Bool =>
    if count != that.count then count > that.count else word < that.word end

actor Main
  new create(env: Env) =>
    try
      let path = FilePath(FileAuth(env.root), env.args(1)?)
      let file = File.open(path)
      let text: String val = file.read_string(file.size()).string()
      file.dispose()
      let counts = Map[String, USize]
      for w in text.split(" \n").values() do
        if w.size() > 0 then
          counts.upsert(w, 1, {(old: USize, n: USize): USize => old + n})
        end
      end
      let all = Array[Entry]
      for (w, n) in counts.pairs() do
        all.push(Entry(w, n))
      end
      let sorted = Sort[Array[Entry], Entry](all)
      env.out.print(sorted.size().string())
      var i: USize = 0
      while i < 10 do
        let e = sorted(i)?
        env.out.print(e.word + " " + e.count.string())
        i = i + 1
      end
    end
