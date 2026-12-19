args <- commandArgs(trailingOnly = TRUE)
size <- file.info(args[1])$size
text <- readChar(args[1], size, useBytes = TRUE)
words <- strsplit(text, "[ \n]+", useBytes = TRUE)[[1]]
words <- words[nzchar(words)]

counts <- new.env(hash = TRUE)
for (w in words) {
  c <- counts[[w]]
  counts[[w]] <- if (is.null(c)) 1L else c + 1L
}

keys <- ls(counts, sorted = FALSE)
freq <- vapply(keys, function(k) counts[[k]], integer(1), USE.NAMES = FALSE)
ranked <- order(-freq, keys, method = "radix")
cat(length(keys), "\n", sep = "")
for (i in ranked[1:10]) cat(keys[i], " ", freq[i], "\n", sep = "")
