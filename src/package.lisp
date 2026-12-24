;;; The contract (docs/capabilities/ui.md, "cl-stack-iup contract") fixes this
;;; export list. The package CL-STACK-IUP.FFI is defined by the generated
;;; src/bindings.lisp, which owns its export list.

(defpackage #:cl-stack-iup
  (:use #:cl)
  (:documentation "IUP 4 binding for cl-stack UI backends: library loading, conditions and the few hand-written helpers. Apps do not call it.")
  (:export
   ;; the native library
   #:iup-platform
   #:iup-library-path
   #:load-iup-library
   #:check-iup-version
   ;; conditions and the one restart name CL does not have
   #:iup-error
   #:iup-library-not-found
   #:iup-library-not-found-platform
   #:iup-library-not-found-overlay
   #:iup-library-not-found-tried
   #:iup-version-mismatch
   #:iup-version-mismatch-expected
   #:iup-version-mismatch-actual
   #:iup-open-error
   #:retry
   ;; session
   #:open-iup
   #:close-iup
   ;; helpers
   #:call-with-iup-float-traps
   #:with-iup-float-traps
   #:call-with-handle-array
   #:with-handle-array
   #:iup-attribute-pointer))
