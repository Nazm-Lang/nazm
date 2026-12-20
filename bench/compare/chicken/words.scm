;; CHICKEN 6's core has no public hash table (srfi-69 is an egg), so this is the shortest honest
;; open-addressing table, as in the C program.
(import scheme (chicken base) (chicken bitwise) (chicken io) (chicken process-context)
        (chicken sort))

(define text
  (call-with-input-file (car (command-line-arguments))
    (lambda (in) (read-string #f in))))

(define len (string-length text))
(define (sep? c) (or (char=? c #\space) (char=? c #\newline)))

(define cap 65536)
(define keys (make-vector cap #f))
(define counts (make-vector cap 0))
(define distinct 0)

(define (hash s)
  (let loop ((i 0) (h 5381))
    (if (< i (string-length s))
        (loop (+ i 1) (bitwise-and (+ (* h 33) (char->integer (string-ref s i))) #xFFFFFFFFFFF))
        h)))

(define (add! w)
  (let loop ((i (bitwise-and (hash w) (- cap 1))))
    (let ((k (vector-ref keys i)))
      (cond ((not k)
             (vector-set! keys i w)
             (vector-set! counts i 1)
             (set! distinct (+ distinct 1)))
            ((string=? k w) (vector-set! counts i (+ (vector-ref counts i) 1)))
            (else (loop (bitwise-and (+ i 1) (- cap 1))))))))

(let loop ((i 0))
  (when (< i len)
    (if (sep? (string-ref text i))
        (loop (+ i 1))
        (let scan ((j i))
          (if (and (< j len) (not (sep? (string-ref text j))))
              (scan (+ j 1))
              (begin (add! (substring text i j)) (loop j)))))))

(define all
  (sort (let loop ((i 0) (acc '()))
          (if (= i cap)
              acc
              (loop (+ i 1)
                    (if (vector-ref keys i)
                        (cons (cons (vector-ref keys i) (vector-ref counts i)) acc)
                        acc))))
        (lambda (a b)
          (if (= (cdr a) (cdr b))
              (string<? (car a) (car b))
              (> (cdr a) (cdr b))))))

(display distinct)
(newline)
(let loop ((l all) (k 0))
  (when (< k 10)
    (display (car (car l))) (display " ") (display (cdr (car l))) (newline)
    (loop (cdr l) (+ k 1))))
