(use-modules (ice-9 textual-ports))

(define text
  (call-with-input-file (cadr (command-line))
    (lambda (in) (set-port-encoding! in "ISO-8859-1") (get-string-all in))))

(define len (string-length text))
(define (sep? c) (or (char=? c #\space) (char=? c #\newline)))

(define counts (make-hash-table))

(let loop ((i 0))
  (when (< i len)
    (if (sep? (string-ref text i))
        (loop (+ i 1))
        (let scan ((j i))
          (if (and (< j len) (not (sep? (string-ref text j))))
              (scan (+ j 1))
              (let ((w (substring text i j)))
                (hash-set! counts w (+ 1 (hash-ref counts w 0)))
                (loop j)))))))

(define all
  (sort (hash-map->list cons counts)
        (lambda (a b)
          (if (= (cdr a) (cdr b))
              (string<? (car a) (car b))
              (> (cdr a) (cdr b))))))

(display (hash-count (const #t) counts))
(newline)
(let loop ((l all) (k 0))
  (when (< k 10)
    (display (car (car l))) (display " ") (display (cdr (car l))) (newline)
    (loop (cdr l) (+ k 1))))
