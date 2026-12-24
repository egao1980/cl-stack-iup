(in-package #:cl-stack-iup)

;;; The version check, the IUP session and the few helpers the generated
;;; bindings cannot give. IUP belongs to one thread: the one that calls
;;; OPEN-IUP. Nothing here checks that.

(defun check-iup-version (&optional (expected (cl-stack-iup.ffi:iup-header-version)))
  "The loaded library's IupVersion when it equals EXPECTED (default: the
IUP_VERSION of the header the bindings were generated from). Else
IUP-VERSION-MISMATCH, with the restart CONTINUE (return the library's version)."
  (let ((actual (cl-stack-iup.ffi:iup-version)))
    (if (string= expected actual)
        actual
        (restart-case
            (error 'iup-version-mismatch :expected expected :actual actual)
          (continue ()
            :report "Use the loaded IUP library."
            actual)))))

;; At ASDF load. After CONTINUE from IUP-LIBRARY-NOT-FOUND there is no library
;; to ask.
(when (iup-library-path)
  (check-iup-version))

(defun call-with-iup-float-traps (thunk)
  "Call THUNK with the float traps :invalid, :divide-by-zero, :overflow and
:inexact masked, and return its values. Native toolkits compute with them."
  (float-features:with-float-traps-masked (:invalid :divide-by-zero :overflow :inexact)
    (funcall thunk)))

(defmacro with-iup-float-traps (&body body)
  "Run BODY as CALL-WITH-IUP-FLOAT-TRAPS does."
  `(call-with-iup-float-traps (lambda () ,@body)))

(defun open-iup ()
  "IupOpen, then UTF8MODE and UTF8MODE_FILE = YES. T when it opened IUP, NIL
when IUP was open already. IUP-OPEN-ERROR when IupOpen fails (no display)."
  (with-iup-float-traps
    (if (plusp (cl-stack-iup.ffi:iup-is-opened))
        nil
        (let ((status (cl-stack-iup.ffi:iup-open (cffi:null-pointer) (cffi:null-pointer))))
          (cond ((= status cl-stack-iup.ffi:+iup-error+)
                 (error 'iup-open-error))
                ((= status cl-stack-iup.ffi:+iup-opened+)
                 nil)
                (t
                 (cl-stack-iup.ffi:iup-set-str-global "UTF8MODE" "YES")
                 (cl-stack-iup.ffi:iup-set-str-global "UTF8MODE_FILE" "YES")
                 t))))))

(defun close-iup ()
  "IupClose. T when it closed IUP, NIL when IUP was not open."
  (with-iup-float-traps
    (when (plusp (cl-stack-iup.ffi:iup-is-opened))
      (cl-stack-iup.ffi:iup-close)
      t)))

(defun call-with-handle-array (handles function)
  "Call FUNCTION with a NULL-terminated foreign array of the Ihandle pointers
in the sequence HANDLES, for the array constructors (IupVboxv). The array is
freed on exit. Returns FUNCTION's values."
  (let ((count (length handles)))
    (cffi:with-foreign-object (array :pointer (1+ count))
      (let ((index 0))
        (map nil (lambda (handle)
                   (setf (cffi:mem-aref array :pointer index) handle)
                   (incf index))
             handles))
      (setf (cffi:mem-aref array :pointer count) (cffi:null-pointer))
      (funcall function array))))

(defmacro with-handle-array ((var handles) &body body)
  "Run BODY with VAR bound as CALL-WITH-HANDLE-ARRAY passes it."
  `(call-with-handle-array ,handles (lambda (,var) ,@body)))

(defun iup-attribute-pointer (handle name)
  "IupGetAttribute of NAME on HANDLE as a pointer, for attributes that hold
one (WID) and not a string."
  (cffi:foreign-funcall "IupGetAttribute" :pointer handle :string name :pointer))
