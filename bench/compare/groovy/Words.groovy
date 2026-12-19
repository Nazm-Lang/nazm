import groovy.transform.CompileStatic

@CompileStatic
class Words {
    static void main(String[] args) {
        Map<String, Integer> counts = [:]
        new File(args[0]).text.split(/[ \n]+/).each { String w ->
            if (!w.isEmpty()) counts[w] = counts.getOrDefault(w, 0) + 1
        }
        def all = counts.entrySet().toList()
        all.sort { a, b -> a.value != b.value ? b.value <=> a.value : a.key <=> b.key }
        println counts.size()
        all.subList(0, 10).each { println "${it.key} ${it.value}" }
    }
}
