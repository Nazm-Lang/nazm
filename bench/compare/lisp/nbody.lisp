(defconstant +pi+ 3.141592653589793d0)
(defconstant +solar-mass+ (* 4d0 +pi+ +pi+))
(defconstant +days-per-year+ 365.24d0)

(defstruct body
  (x 0d0 :type double-float) (y 0d0 :type double-float) (z 0d0 :type double-float)
  (vx 0d0 :type double-float) (vy 0d0 :type double-float) (vz 0d0 :type double-float)
  (mass 0d0 :type double-float))

(defun make-bodies ()
  (flet ((b (x y z vx vy vz m)
           (make-body :x x :y y :z z
                      :vx (* vx +days-per-year+) :vy (* vy +days-per-year+)
                      :vz (* vz +days-per-year+) :mass (* m +solar-mass+))))
    (vector
     (make-body :mass +solar-mass+)
     (b 4.84143144246472090d+00 -1.16032004402742839d+00 -1.03622044471123109d-01
        1.66007664274403694d-03 7.69901118419740425d-03 -6.90460016972063023d-05
        9.54791938424326609d-04)
     (b 8.34336671824457987d+00 4.12479856412430479d+00 -4.03523417114321381d-01
        -2.76742510726862411d-03 4.99852801234917238d-03 2.30417297573763929d-05
        2.85885980666130812d-04)
     (b 1.28943695621391310d+01 -1.51111514016986312d+01 -2.23307578892655734d-01
        2.96460137564761618d-03 2.37847173959480950d-03 -2.96589568540237556d-05
        4.36624404335156298d-05)
     (b 1.53796971148509165d+01 -2.59193146099879641d+01 1.79258772950371181d-01
        2.68067772490389322d-03 1.62824170038242295d-03 -9.51592254519715870d-05
        5.15138902046611451d-05))))

(defun offset-momentum (bodies)
  (let ((px 0d0) (py 0d0) (pz 0d0))
    (declare (type double-float px py pz))
    (loop for b across bodies
          do (incf px (* (body-vx b) (body-mass b)))
             (incf py (* (body-vy b) (body-mass b)))
             (incf pz (* (body-vz b) (body-mass b))))
    (let ((sun (aref bodies 0)))
      (setf (body-vx sun) (/ (- px) +solar-mass+)
            (body-vy sun) (/ (- py) +solar-mass+)
            (body-vz sun) (/ (- pz) +solar-mass+)))))

(defun energy (bodies)
  (let ((e 0d0))
    (declare (type double-float e))
    (dotimes (i 5)
      (let ((a (aref bodies i)))
        (incf e (* 0.5d0 (body-mass a)
                   (+ (* (body-vx a) (body-vx a)) (* (body-vy a) (body-vy a))
                      (* (body-vz a) (body-vz a)))))
        (loop for j from (1+ i) below 5
              do (let* ((b (aref bodies j))
                        (dx (- (body-x a) (body-x b)))
                        (dy (- (body-y a) (body-y b)))
                        (dz (- (body-z a) (body-z b))))
                   (decf e (/ (* (body-mass a) (body-mass b))
                              (sqrt (+ (* dx dx) (* dy dy) (* dz dz)))))))))
    e))

(defun advance (bodies dt)
  (declare (type simple-vector bodies) (type double-float dt))
  (dotimes (i 5)
    (let ((a (svref bodies i)))
      (loop for j from (1+ i) below 5
            do (let* ((b (svref bodies j))
                      (dx (- (body-x a) (body-x b)))
                      (dy (- (body-y a) (body-y b)))
                      (dz (- (body-z a) (body-z b)))
                      (d2 (+ (* dx dx) (* dy dy) (* dz dz)))
                      (mag (/ dt (* d2 (sqrt d2)))))
                 (declare (type double-float dx dy dz d2 mag))
                 (decf (body-vx a) (* dx (body-mass b) mag))
                 (decf (body-vy a) (* dy (body-mass b) mag))
                 (decf (body-vz a) (* dz (body-mass b) mag))
                 (incf (body-vx b) (* dx (body-mass a) mag))
                 (incf (body-vy b) (* dy (body-mass a) mag))
                 (incf (body-vz b) (* dz (body-mass a) mag))))))
  (loop for b across bodies
        do (incf (body-x b) (* dt (body-vx b)))
           (incf (body-y b) (* dt (body-vy b)))
           (incf (body-z b) (* dt (body-vz b)))))

;; printf "%.9f": round the exact binary value to nine decimals (half to even on the exact value).
(defun fixed9 (x)
  (multiple-value-bind (q r) (floor (abs (round (* (rational x) 1000000000))) 1000000000)
    (format nil "~A~D.~9,'0D" (if (minusp x) "-" "") q r)))

(defun main ()
  (let* ((args sb-ext:*posix-argv*)
         (n (if (second args) (parse-integer (second args)) 1000))
         (bodies (make-bodies)))
    (offset-momentum bodies)
    (write-line (fixed9 (energy bodies)))
    (dotimes (i n) (advance bodies 0.01d0))
    (write-line (fixed9 (energy bodies)))))
