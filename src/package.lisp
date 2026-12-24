;;; The contract (docs/capabilities/ui.md, "cl-stack-iup contract") fixes these
;;; export lists. The CL-STACK-IUP.FFI form below is a placeholder: it exports
;;; only the names the tests read. The generated src/bindings.lisp owns the
;;; full export list of that package.

(defpackage #:cl-stack-iup.ffi
  (:use)
  (:documentation "Generated IUP 4 bindings: one function per fixed-arity IUP_API prototype of iup.h, and its integer constants. Never edited by hand.")
  (:export #:iup-bindings
           #:iup-header-version
           #:iup-version
           #:iup-version-number
           #:iup-is-opened
           #:iup-main-loop
           #:iup-loop-step
           #:iup-exit-loop
           #:iup-post-message
           #:iup-create
           #:iup-destroy
           #:iup-detach
           #:iup-append
           #:iup-get-child
           #:iup-get-child-count
           #:iup-get-parent
           #:iup-get-class-name
           #:iup-map
           #:iup-set-str-attribute
           #:iup-get-attribute
           #:iup-set-int
           #:iup-get-int
           #:iup-get-global
           #:iup-set-callback
           #:iup-get-callback
           #:iup-vboxv))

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
