(in-package #:cl-stack-iup/tests)

;;; Helpers of the contract tests. They use public names only: CL-STACK-IUP
;;; (iup:), CL-STACK-IUP.FFI (ffi:), CL-STACK-IUP.GENERATOR (gen:), CFFI, UIOP.
;;; Feature macros are not used here, only their CALL-WITH- functions, so that
;;; this system compiles before the feature exists.

;;; Callback return values, as iup.h defines them (IUP_DEFAULT, IUP_CLOSE).
;;; CONSTANTS-MATCH-THE-HEADER checks the generated constants against the header.
(defconstant +callback-default+ -2)
(defconstant +callback-close+ -3)

(defparameter *supported-platforms*
  '("linux-amd64" "linux-arm64" "darwin-arm64" "windows-amd64"))

(defvar *zero* 0d0
  "A zero the compiler cannot fold, for the float-trap test.")

(defun system-file (relative)
  (asdf:system-relative-pathname "cl-stack-iup" relative))

;;; --- the vendored headers, read by the tests themselves ---

(defun header-lines (name)
  (mapcar (lambda (line) (string-right-trim '(#\Return) line))
          (uiop:read-file-lines (system-file (format nil "vendor/iup/include/~A" name)))))

(defun c-name-char-p (char)
  (or (alphanumericp char) (char= char #\_)))

(defun prefix-p (prefix string)
  (and (>= (length string) (length prefix))
       (string= prefix string :end2 (length prefix))))

(defun header-prototypes ()
  "Every IUP_API prototype of the vendored iup.h as (C-NAME . VARIADIC-P), in header order."
  (loop for line in (header-lines "iup.h")
        when (prefix-p "IUP_API " line)
          collect (let* ((paren (position #\( line))
                         (before (position-if-not #'c-name-char-p line :end paren :from-end t)))
                    (cons (subseq line (1+ before) paren)
                          (and (search "..." line) t)))))

(defun variadic-c-names ()
  (loop for (name . variadic-p) in (header-prototypes) when variadic-p collect name))

(defun fixed-c-names ()
  (loop for (name . variadic-p) in (header-prototypes) unless variadic-p collect name))

(defun header-version ()
  "The string of #define IUP_VERSION in the vendored iup.h."
  (loop for line in (header-lines "iup.h")
        when (prefix-p "#define IUP_VERSION \"" line)
          return (let ((start (1+ (position #\" line))))
                   (subseq line start (position #\" line :start start)))))

(defun quoted (name)
  (format nil "\"~A\"" name))

;;; --- files and directories ---

(defun fresh-directory (prefix)
  (let ((directory (merge-pathnames
                    (format nil "~A-~36R/" prefix (random (expt 36 8) (make-random-state t)))
                    (uiop:temporary-directory))))
    (ensure-directories-exist directory)
    (truename directory)))

(defun call-with-empty-directory (function)
  "Call FUNCTION with the truename of a new empty directory, removed afterwards."
  (let ((directory (fresh-directory "cl-stack-iup-empty")))
    (unwind-protect (funcall function directory)
      (uiop:delete-empty-directory directory))))

(defun call-with-include-directory (lines function)
  "Call FUNCTION with a new directory that holds an iup.h made of LINES."
  (let* ((directory (fresh-directory "cl-stack-iup-include"))
         (header (merge-pathnames "iup.h" directory)))
    (unwind-protect
         (progn
           (with-open-file (out header :direction :output :external-format :utf-8)
             (dolist (line lines)
               (write-string line out)
               (write-char #\Newline out)))
           (funcall function directory))
      (uiop:delete-file-if-exists header)
      (uiop:delete-empty-directory directory))))

(defun overlay-directories ()
  "Where the contract lets the library come from: $CL_STACK_IUP_NATIVE, native/, lib/<platform>/."
  (remove nil
          (list (let ((override (uiop:getenvp "CL_STACK_IUP_NATIVE")))
                  (and override (probe-file (uiop:ensure-directory-pathname override))))
                (probe-file (system-file "native/"))
                (probe-file (system-file (format nil "lib/~A/" (iup:iup-platform)))))))

;;; --- an IUP session on the current thread ---

(defun call-in-iup (thunk)
  "Call THUNK between OPEN-IUP and CLOSE-IUP, float traps masked, on this thread.
With no display OPEN-IUP signals IUP-OPEN-ERROR and the test fails: never a skip."
  (iup:call-with-iup-float-traps
   (lambda ()
     (iup:open-iup)
     (unwind-protect (funcall thunk)
       (iup:close-iup)))))

(defun set-attributes (handle &rest names-and-values)
  (loop for (name value) on names-and-values by #'cddr
        do (ffi:iup-set-str-attribute handle name value))
  handle)

(defun create (class &rest names-and-values)
  (apply #'set-attributes (ffi:iup-create class) names-and-values))

;;; --- callbacks ---

(defvar *messages* '()
  "What RECORD-MESSAGE saw, newest first: (handle-address text number real data-address thread).")

(defvar *timed-out* nil
  "True once the watchdog timer has fired.")

(cffi:defcallback record-message :int
    ((handle :pointer) (text :string) (number :int) (real :double) (data :pointer))
  (push (list (cffi:pointer-address handle) text number real
              (cffi:pointer-address data) (bordeaux-threads:current-thread))
        *messages*)
  +callback-close+)

(cffi:defcallback watchdog :int ((handle :pointer))
  (declare (ignore handle))
  (setf *timed-out* t)
  +callback-close+)

(defun make-watchdog (milliseconds)
  "A running IupTimer that leaves the main loop after MILLISECONDS, so a test whose wake never comes fails and does not hang."
  (let ((timer (ffi:iup-create "timer")))
    (ffi:iup-set-callback timer "ACTION_CB" (cffi:callback watchdog))
    (ffi:iup-set-int timer "TIME" milliseconds)
    (ffi:iup-set-str-attribute timer "RUN" "YES")
    timer))
