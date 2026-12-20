import java.nio.file.{Files, Path}
import scala.collection.mutable

@main def run(file: String): Unit =
  val counts = mutable.HashMap.empty[String, Int]
  for w <- Files.readString(Path.of(file)).split("[ \n]+" ) if w.nonEmpty do
    counts(w) = counts.getOrElse(w, 0) + 1
  val all = counts.toSeq.sortBy((w, c) => (-c, w))
  println(counts.size)
  for (w, c) <- all.take(10) do println(s"$w $c")
