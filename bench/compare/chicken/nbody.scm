(import scheme (chicken base) (chicken process-context))

(define pi 3.141592653589793)
(define solar-mass (* 4.0 pi pi))
(define days-per-year 365.24)

;; a body is a vector #(x y z vx vy vz mass)
(define (make-body x y z vx vy vz m)
  (vector x y z (* vx days-per-year) (* vy days-per-year) (* vz days-per-year) (* m solar-mass)))

(define bodies
  (vector
   (vector 0.0 0.0 0.0 0.0 0.0 0.0 solar-mass)
   (make-body 4.84143144246472090e+00 -1.16032004402742839e+00 -1.03622044471123109e-01
              1.66007664274403694e-03 7.69901118419740425e-03 -6.90460016972063023e-05
              9.54791938424326609e-04)
   (make-body 8.34336671824457987e+00 4.12479856412430479e+00 -4.03523417114321381e-01
              -2.76742510726862411e-03 4.99852801234917238e-03 2.30417297573763929e-05
              2.85885980666130812e-04)
   (make-body 1.28943695621391310e+01 -1.51111514016986312e+01 -2.23307578892655734e-01
              2.96460137564761618e-03 2.37847173959480950e-03 -2.96589568540237556e-05
              4.36624404335156298e-05)
   (make-body 1.53796971148509165e+01 -2.59193146099879641e+01 1.79258772950371181e-01
              2.68067772490389322e-03 1.62824170038242295e-03 -9.51592254519715870e-05
              5.15138902046611451e-05)))

(define-syntax x (syntax-rules () ((_ b) (vector-ref b 0))))
(define-syntax y (syntax-rules () ((_ b) (vector-ref b 1))))
(define-syntax z (syntax-rules () ((_ b) (vector-ref b 2))))
(define-syntax vx (syntax-rules () ((_ b) (vector-ref b 3))))
(define-syntax vy (syntax-rules () ((_ b) (vector-ref b 4))))
(define-syntax vz (syntax-rules () ((_ b) (vector-ref b 5))))
(define-syntax mass (syntax-rules () ((_ b) (vector-ref b 6))))

(define (offset-momentum!)
  (let loop ((i 0) (px 0.0) (py 0.0) (pz 0.0))
    (if (< i 5)
        (let ((b (vector-ref bodies i)))
          (loop (+ i 1) (+ px (* (vx b) (mass b))) (+ py (* (vy b) (mass b)))
                (+ pz (* (vz b) (mass b)))))
        (let ((sun (vector-ref bodies 0)))
          (vector-set! sun 3 (/ (- px) solar-mass))
          (vector-set! sun 4 (/ (- py) solar-mass))
          (vector-set! sun 5 (/ (- pz) solar-mass))))))

(define (energy)
  (let iloop ((i 0) (e 0.0))
    (if (= i 5)
        e
        (let* ((a (vector-ref bodies i))
               (e (+ e (* 0.5 (mass a) (+ (* (vx a) (vx a)) (* (vy a) (vy a)) (* (vz a) (vz a)))))))
          (iloop (+ i 1)
                 (let jloop ((j (+ i 1)) (e e))
                   (if (= j 5)
                       e
                       (let* ((b (vector-ref bodies j))
                              (dx (- (x a) (x b))) (dy (- (y a) (y b))) (dz (- (z a) (z b))))
                         (jloop (+ j 1)
                                (- e (/ (* (mass a) (mass b))
                                        (sqrt (+ (* dx dx) (* dy dy) (* dz dz))))))))))))))

(define (advance! dt)
  (do ((i 0 (+ i 1))) ((= i 5))
    (let ((a (vector-ref bodies i)))
      (do ((j (+ i 1) (+ j 1))) ((= j 5))
        (let* ((b (vector-ref bodies j))
               (dx (- (x a) (x b))) (dy (- (y a) (y b))) (dz (- (z a) (z b)))
               (d2 (+ (* dx dx) (* dy dy) (* dz dz)))
               (mag (/ dt (* d2 (sqrt d2)))))
          (vector-set! a 3 (- (vx a) (* dx (mass b) mag)))
          (vector-set! a 4 (- (vy a) (* dy (mass b) mag)))
          (vector-set! a 5 (- (vz a) (* dz (mass b) mag)))
          (vector-set! b 3 (+ (vx b) (* dx (mass a) mag)))
          (vector-set! b 4 (+ (vy b) (* dy (mass a) mag)))
          (vector-set! b 5 (+ (vz b) (* dz (mass a) mag)))))))
  (do ((i 0 (+ i 1))) ((= i 5))
    (let ((b (vector-ref bodies i)))
      (vector-set! b 0 (+ (x b) (* dt (vx b))))
      (vector-set! b 1 (+ (y b) (* dt (vy b))))
      (vector-set! b 2 (+ (z b) (* dt (vz b)))))))

;; printf "%.9f": round the exact binary value to nine decimals (half to even on the exact value).
(define (fixed9 v)
  (let* ((n (round (* (inexact->exact v) 1000000000)))
         (a (abs n))
         (q (quotient a 1000000000))
         (r (number->string (remainder a 1000000000)))
         (pad (make-string (- 9 (string-length r)) #\0)))
    (string-append (if (< v 0.0) "-" "") (number->string q) "." pad r)))

(define n
  (let ((args (command-line-arguments)))
    (if (null? args) 1000 (string->number (car args)))))

(offset-momentum!)
(display (fixed9 (energy))) (newline)
(do ((i 0 (+ i 1))) ((= i n)) (advance! 0.01))
(display (fixed9 (energy))) (newline)
