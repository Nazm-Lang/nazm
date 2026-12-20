#lang racket/base
(require racket/file racket/string racket/list)
(define counts (make-hash))
(for ([w (in-list (string-split (file->string (vector-ref (current-command-line-arguments) 0))))])
  (hash-update! counts w add1 0))
(define all
  (sort (hash->list counts)
        (lambda (a b)
          (or (> (cdr a) (cdr b))
              (and (= (cdr a) (cdr b)) (string<? (car a) (car b)))))))
(displayln (hash-count counts))
(for ([p (in-list (take all 10))])
  (printf "~a ~a\n" (car p) (cdr p)))
