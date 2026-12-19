(import scheme (chicken base) (chicken process-context))

;; A node is a pair (left . right); a leaf is (#f . #f).
(define (make-tree depth)
  (if (> depth 0)
      (cons (make-tree (- depth 1)) (make-tree (- depth 1)))
      (cons #f #f)))

(define (check t)
  (if (car t) (+ 1 (check (car t)) (check (cdr t))) 1))

(define (line . parts) (for-each display parts) (newline))

(define min-depth 4)
(define max-depth
  (let ((args (command-line-arguments)))
    (max (if (null? args) 10 (string->number (car args))) (+ min-depth 2))))
(define stretch (+ max-depth 1))

(line "stretch tree of depth " stretch "\t check: " (check (make-tree stretch)))

(define long-lived (make-tree max-depth))

(do ((d min-depth (+ d 2))) ((> d max-depth))
  (let ((iterations (expt 2 (+ (- max-depth d) min-depth))))
    (let loop ((i 0) (total 0))
      (if (< i iterations)
          (loop (+ i 1) (+ total (check (make-tree d))))
          (line iterations "\t trees of depth " d "\t check: " total)))))

(line "long lived tree of depth " max-depth "\t check: " (check long-lived))
