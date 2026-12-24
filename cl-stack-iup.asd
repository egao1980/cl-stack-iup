(defsystem "cl-stack-iup"
  :version "0.0.1"
  :description "IUP 4 natives (Win32, Cocoa, GTK3) built from source and a generated CFFI binding for cl-stack UI backends"
  :author "Nikolai Matiushev"
  :license "MIT"
  :serial t
  :pathname "src"
  :components ((:file "package"))
  :in-order-to ((test-op (test-op "cl-stack-iup/tests"))))

;; The binding generator: a development tool, loaded by the tests and by whoever
;; re-runs it. cl-stack-iup itself never depends on it.
(defsystem "cl-stack-iup/generator"
  :description "Writes src/bindings.lisp of cl-stack-iup from the vendored IUP headers"
  :author "Nikolai Matiushev"
  :license "MIT"
  :pathname "generator"
  :serial t
  :components ((:file "package")))

(defsystem "cl-stack-iup/tests"
  :depends-on ("cl-stack-iup"
               "cl-stack-iup/generator"
               "cffi"
               "float-features"
               "bordeaux-threads"
               (:version "rove" "0.15.1")
               (:version "rove-fixtures" "0.1.2"))
  :pathname "tests"
  :serial t
  :components ((:file "package")
               (:file "support")
               (:file "library-test")
               (:file "bindings-test")
               (:file "gui-test"))
  :perform (test-op (o c)
                    (unless (symbol-call :rove :run c)
                      (error "tests failed for ~A" (component-name c)))))
