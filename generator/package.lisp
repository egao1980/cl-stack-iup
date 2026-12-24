;;; Export list fixed by the contract (docs/capabilities/ui.md, "cl-stack-iup contract").

(defpackage #:cl-stack-iup.generator
  (:use #:cl)
  (:documentation "Writes src/bindings.lisp from the vendored IUP headers. A development tool: cl-stack-iup does not load it.")
  (:export #:include-directory
           #:bindings-file
           #:generate-bindings
           #:write-bindings-file))
