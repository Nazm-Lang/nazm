#lang racket/base
(require racket/flonum)

(define PI 3.141592653589793)
(define SOLAR-MASS (* 4.0 PI PI))
(define DAYS 365.24)

;; each body: flvector x y z vx vy vz mass
(define bodies
  (vector
   (flvector 0.0 0.0 0.0 0.0 0.0 0.0 SOLAR-MASS)
   (flvector 4.84143144246472090e+00 -1.16032004402742839e+00 -1.03622044471123109e-01
             (* 1.66007664274403694e-03 DAYS) (* 7.69901118419740425e-03 DAYS)
             (* -6.90460016972063023e-05 DAYS) (* 9.54791938424326609e-04 SOLAR-MASS))
   (flvector 8.34336671824457987e+00 4.12479856412430479e+00 -4.03523417114321381e-01
             (* -2.76742510726862411e-03 DAYS) (* 4.99852801234917238e-03 DAYS)
             (* 2.30417297573763929e-05 DAYS) (* 2.85885980666130812e-04 SOLAR-MASS))
   (flvector 1.28943695621391310e+01 -1.51111514016986312e+01 -2.23307578892655734e-01
             (* 2.96460137564761618e-03 DAYS) (* 2.37847173959480950e-03 DAYS)
             (* -2.96589568540237556e-05 DAYS) (* 4.36624404335156298e-05 SOLAR-MASS))
   (flvector 1.53796971148509165e+01 -2.59193146099879641e+01 1.79258772950371181e-01
             (* 2.68067772490389322e-03 DAYS) (* 1.62824170038242295e-03 DAYS)
             (* -9.51592254519715870e-05 DAYS) (* 5.15138902046611451e-05 SOLAR-MASS))))

(define (offset-momentum!)
  (define-values (px py pz)
    (for/fold ([px 0.0] [py 0.0] [pz 0.0]) ([b (in-vector bodies)])
      (define m (flvector-ref b 6))
      (values (fl+ px (fl* (flvector-ref b 3) m))
              (fl+ py (fl* (flvector-ref b 4) m))
              (fl+ pz (fl* (flvector-ref b 5) m)))))
  (define s (vector-ref bodies 0))
  (flvector-set! s 3 (fl/ (fl- 0.0 px) SOLAR-MASS))
  (flvector-set! s 4 (fl/ (fl- 0.0 py) SOLAR-MASS))
  (flvector-set! s 5 (fl/ (fl- 0.0 pz) SOLAR-MASS)))

(define (energy)
  (for/fold ([e 0.0]) ([i (in-range 5)])
    (define a (vector-ref bodies i))
    (define e1
      (fl+ e (fl* (fl* 0.5 (flvector-ref a 6))
                  (fl+ (fl+ (fl* (flvector-ref a 3) (flvector-ref a 3))
                            (fl* (flvector-ref a 4) (flvector-ref a 4)))
                       (fl* (flvector-ref a 5) (flvector-ref a 5))))))
    (for/fold ([e e1]) ([j (in-range (+ i 1) 5)])
      (define b (vector-ref bodies j))
      (define dx (fl- (flvector-ref a 0) (flvector-ref b 0)))
      (define dy (fl- (flvector-ref a 1) (flvector-ref b 1)))
      (define dz (fl- (flvector-ref a 2) (flvector-ref b 2)))
      (fl- e (fl/ (fl* (flvector-ref a 6) (flvector-ref b 6))
                  (flsqrt (fl+ (fl+ (fl* dx dx) (fl* dy dy)) (fl* dz dz))))))))

(define (advance! dt)
  (for ([i (in-range 5)])
    (define a (vector-ref bodies i))
    (for ([j (in-range (+ i 1) 5)])
      (define b (vector-ref bodies j))
      (define dx (fl- (flvector-ref a 0) (flvector-ref b 0)))
      (define dy (fl- (flvector-ref a 1) (flvector-ref b 1)))
      (define dz (fl- (flvector-ref a 2) (flvector-ref b 2)))
      (define d2 (fl+ (fl+ (fl* dx dx) (fl* dy dy)) (fl* dz dz)))
      (define mag (fl/ dt (fl* d2 (flsqrt d2))))
      (define ma (flvector-ref a 6))
      (define mb (flvector-ref b 6))
      (flvector-set! a 3 (fl- (flvector-ref a 3) (fl* (fl* dx mb) mag)))
      (flvector-set! a 4 (fl- (flvector-ref a 4) (fl* (fl* dy mb) mag)))
      (flvector-set! a 5 (fl- (flvector-ref a 5) (fl* (fl* dz mb) mag)))
      (flvector-set! b 3 (fl+ (flvector-ref b 3) (fl* (fl* dx ma) mag)))
      (flvector-set! b 4 (fl+ (flvector-ref b 4) (fl* (fl* dy ma) mag)))
      (flvector-set! b 5 (fl+ (flvector-ref b 5) (fl* (fl* dz ma) mag)))))
  (for ([b (in-vector bodies)])
    (flvector-set! b 0 (fl+ (flvector-ref b 0) (fl* dt (flvector-ref b 3))))
    (flvector-set! b 1 (fl+ (flvector-ref b 1) (fl* dt (flvector-ref b 4))))
    (flvector-set! b 2 (fl+ (flvector-ref b 2) (fl* dt (flvector-ref b 5))))))

(define n
  (let ([args (current-command-line-arguments)])
    (if (> (vector-length args) 0) (string->number (vector-ref args 0)) 1000)))
(offset-momentum!)
(displayln (real->decimal-string (energy) 9))
(for ([i (in-range n)]) (advance! 0.01))
(displayln (real->decimal-string (energy) 9))
