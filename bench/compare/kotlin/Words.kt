import java.io.File

fun main(args: Array<String>) {
    val counts = HashMap<String, Int>()
    for (w in File(args[0]).readText().split(' ', '\n')) {
        if (w.isNotEmpty()) counts.merge(w, 1, Int::plus)
    }
    val all = counts.entries.sortedWith(compareBy<Map.Entry<String, Int>>({ -it.value }, { it.key }))
    println(counts.size)
    for (e in all.take(10)) println("${e.key} ${e.value}")
}
