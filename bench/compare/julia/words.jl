function main()
    text = read(ARGS[1], String)
    counts = Dict{SubString{String},Int}()
    for w in eachsplit(text, (' ', '\n'); keepempty = false)
        counts[w] = get(counts, w, 0) + 1
    end
    all = collect(counts)
    sort!(all; lt = (a, b) -> a.second != b.second ? a.second > b.second : a.first < b.first)
    println(length(counts))
    for i in 1:10
        println(all[i].first, " ", all[i].second)
    end
end

main()
