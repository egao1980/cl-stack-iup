(defsystem "cl-stack-iup"
  :version "0.0.1"
  :description "IUP 4 natives (Win32, Cocoa, GTK3) built from source and a generated CFFI binding for cl-stack UI backends"
  :author "Nikolai Matiushev"
  :license "MIT"
  :serial t
  :pathname "src"
  :components ((:file "package"))
  :in-order-to ((test-op (test-op "cl-stack-iup/tests"))))

(defsystem "cl-stack-iup/tests"
  :depends-on ("cl-stack-iup" (:version "rove" "0.15.1") (:version "rove-fixtures" "0.1.2"))
  :pathname "tests"
  :serial t
  :components ((:file "package"))
  :perform (test-op (o c)
             (unless (symbol-call :rove :run c)
               (error "tests failed for ~A" (component-name c)))))
