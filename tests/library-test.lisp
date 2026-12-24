(in-package #:cl-stack-iup/tests)

;;; The native library: found in the overlay and loaded at ASDF load, the pinned
;;; version, and what happens when it is missing. No display is needed here.

;; First on purpose: nothing in this suite has asked for the library yet, so a
;; loaded library can only come from (asdf:load-system "cl-stack-iup").
(deftest library-is-loaded-from-the-overlay-at-asdf-load
  (let ((path (iup:iup-library-path)))
    (ok (pathnamep path) "iup-library-path is a pathname once the system is loaded")
    (ok (uiop:absolute-pathname-p path) "the library was loaded by an absolute path")
    (ok (probe-file path) "the loaded library file exists")
    (ok (member (uiop:pathname-directory-pathname (truename path)) (overlay-directories)
                :test #'uiop:pathname-equal)
        "it comes from $CL_STACK_IUP_NATIVE, native/ or lib/<platform>/, not from the system search path")
    (ok (cffi:foreign-symbol-pointer "IupVersion") "IUP's symbols resolve with no further call")
    (ok (equal (truename path) (truename (iup:load-iup-library)))
        "load-iup-library with no directory returns the loaded library")))

(deftest platform-is-an-overlay-pair
  (let ((platform (iup:iup-platform)))
    (ok (stringp platform))
    (ok (member platform *supported-platforms* :test #'string=)
        "one of the four pairs cl-stack-iup ships an overlay for")))

(deftest version-matches-the-pin
  (ok (string= "4.0.0" (header-version)) "the vendored header is IUP 4.0.0")
  (ok (string= "4.0.0" (ffi:iup-version)) "IupVersion of the loaded library")
  (ok (= 400000 (ffi:iup-version-number)) "IupVersionNumber of the loaded library")
  (ok (string= (header-version) (ffi:iup-header-version))
      "the bindings record the IUP_VERSION they were generated from")
  (ok (string= "4.0.0" (iup:check-iup-version))
      "check-iup-version returns the library's version when it is the header's"))

(deftest version-mismatch-is-an-error-with-continue
  (ok (signals (iup:check-iup-version "9.9.9") 'iup:iup-version-mismatch))
  (ok (signals (iup:check-iup-version "9.9.9") 'iup:iup-error))
  (let ((seen nil) (result :unset))
    (handler-bind ((iup:iup-version-mismatch
                     (lambda (condition)
                       (setf seen condition)
                       (continue condition))))
      (setf result (iup:check-iup-version "9.9.9")))
    (ok seen "the handler saw the condition")
    (ok (equal "9.9.9" (iup:iup-version-mismatch-expected seen)))
    (ok (equal "4.0.0" (iup:iup-version-mismatch-actual seen)))
    (ok (equal "4.0.0" result) "continue accepts the loaded library and returns its version")))

(deftest missing-library-is-an-error-naming-platform-and-overlay
  (call-with-empty-directory
   (lambda (directory)
     (let ((seen nil) (restarts '()) (result :unset))
       (handler-bind ((iup:iup-library-not-found
                        (lambda (condition)
                          (setf seen condition
                                restarts (mapcar #'restart-name (compute-restarts condition)))
                          (continue condition))))
         (setf result (iup:load-iup-library :directory directory)))
       (ok seen "an empty directory signals iup-library-not-found")
       (ok (typep seen 'iup:iup-error))
       (ok (typep seen 'error))
       (let ((platform (iup:iup-library-not-found-platform seen))
             (overlay (iup:iup-library-not-found-overlay seen))
             (tried (iup:iup-library-not-found-tried seen))
             (report (princ-to-string seen)))
         (ok (equal (iup:iup-platform) platform) "the condition carries the platform pair")
         (ok (equal (format nil "lib/~A/" (iup:iup-platform)) overlay)
             "the condition carries the overlay directory of this platform")
         (ok (and (consp tried) (every #'pathnamep tried)) "it lists the files it looked for")
         (ok (every (lambda (path) (uiop:subpathp path directory)) tried)
             "with :directory it looks nowhere else")
         (ok (search platform report) "the report names the platform")
         (ok (search overlay report) "the report names the overlay")
         (ok (search "cl-stack-iup" report) "the report names the system"))
       (ok (member 'use-value restarts) "restart use-value")
       (ok (member 'continue restarts) "restart continue")
       (ok (member 'iup:retry restarts) "restart retry")
       (ok (null result) "continue returns NIL: nothing was loaded")))))

(deftest missing-library-use-value-loads-the-given-file
  (call-with-empty-directory
   (lambda (directory)
     (let ((loaded (iup:iup-library-path)) (result :unset))
       (handler-bind ((iup:iup-library-not-found
                        (lambda (condition)
                          (use-value loaded condition))))
         (setf result (iup:load-iup-library :directory directory)))
       (ok (pathnamep result) "use-value returns the pathname it loaded")
       (ok (equal (truename loaded) (truename result)))
       (ok (equal (truename loaded) (truename (iup:iup-library-path)))
           "iup-library-path still names the loaded library")))))

(deftest missing-library-retry-searches-again
  (call-with-empty-directory
   (lambda (directory)
     (let ((signals 0) (result :unset))
       (handler-bind ((iup:iup-library-not-found
                        (lambda (condition)
                          (incf signals)
                          (if (= signals 1)
                              (invoke-restart (find-restart 'iup:retry condition))
                              (continue condition)))))
         (setf result (iup:load-iup-library :directory directory)))
       (ok (= 2 signals) "retry searched the directory again and signalled again")
       (ok (null result))))))

(deftest float-traps-are-masked-inside-the-wrapper
  (ok (macro-function 'iup:with-iup-float-traps) "with-iup-float-traps is a macro")
  (ok (macro-function 'iup:with-handle-array) "with-handle-array is a macro")
  (let ((quotient (iup:call-with-iup-float-traps (lambda () (/ 1d0 *zero*)))))
    (ok (float-features:float-infinity-p quotient)
        "division by zero gives an infinity and does not trap"))
  (ok (equal '(1 2) (multiple-value-list (iup:call-with-iup-float-traps (lambda () (values 1 2)))))
      "the wrapper returns the thunk's values"))
