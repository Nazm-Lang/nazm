# A node is list(left, right); a leaf has NULL children.
make <- function(d) {
  if (d > 0) list(make(d - 1), make(d - 1)) else list(NULL, NULL)
}

check <- function(n) {
  if (is.null(n[[1]])) 1 else 1 + check(n[[1]]) + check(n[[2]])
}

args <- commandArgs(trailingOnly = TRUE)
min_depth <- 4
max_depth <- if (length(args) > 0) as.integer(args[1]) else 10
max_depth <- max(max_depth, min_depth + 2)
stretch <- max_depth + 1
cat(sprintf("stretch tree of depth %d\t check: %d\n", stretch, as.integer(check(make(stretch)))))
long_lived <- make(max_depth)
for (d in seq(min_depth, max_depth, by = 2)) {
  iterations <- bitwShiftL(1L, max_depth - d + min_depth)
  total <- 0
  for (i in seq_len(iterations)) total <- total + check(make(d))
  cat(sprintf("%d\t trees of depth %d\t check: %.0f\n", iterations, d, total))
}
cat(sprintf("long lived tree of depth %d\t check: %d\n", max_depth, as.integer(check(long_lived))))
