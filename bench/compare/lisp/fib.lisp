(defun fib (n)
  (declare (type fixnum n))
  (if (< n 2) n (+ (the fixnum (fib (- n 1))) (the fixnum (fib (- n 2))))))

(defun main ()
  (format t "~D~%" (fib 35)))
