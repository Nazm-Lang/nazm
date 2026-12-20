#lang racket/base
(struct node (left right))

(define (make depth)
  (if (> depth 0)
      (node (make (- depth 1)) (make (- depth 1)))
      (node #f #f)))

(define (check n)
  (if (node-left n) (+ 1 (check (node-left n)) (check (node-right n))) 1))

(define min-depth 4)
(define max-depth
  (let* ([args (current-command-line-arguments)]
         [d (if (> (vector-length args) 0) (string->number (vector-ref args 0)) 10)])
    (max d (+ min-depth 2))))
(define stretch (+ max-depth 1))
(printf "stretch tree of depth ~a\t check: ~a\n" stretch (check (make stretch)))
(define long-lived (make max-depth))
(for ([d (in-range min-depth (+ max-depth 1) 2)])
  (define iterations (arithmetic-shift 1 (+ (- max-depth d) min-depth)))
  (define total
    (for/fold ([total 0]) ([i (in-range iterations)])
      (+ total (check (make d)))))
  (printf "~a\t trees of depth ~a\t check: ~a\n" iterations d total))
(printf "long lived tree of depth ~a\t check: ~a\n" max-depth (check long-lived))
