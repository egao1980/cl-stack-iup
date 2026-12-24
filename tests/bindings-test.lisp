(in-package #:cl-stack-iup/tests)

;;; The generated bindings against the vendored headers: what is bound, what is
;;; never bound (C varargs), how names are made, and that the committed file is
;;; what the generator writes. No display is needed here.

(defun bound-c-names ()
  (mapcar #'car (ffi:iup-bindings)))

(defun ffi-symbol (name)
  "The external symbol NAME of CL-STACK-IUP.FFI, or NIL."
  (multiple-value-bind (symbol status) (find-symbol name '#:cl-stack-iup.ffi)
    (and (eq status :external) symbol)))

(defun source-files ()
  (directory (merge-pathnames "**/*.lisp" (system-file "src/"))))

(deftest vendored-header-is-the-pinned-one
  (let ((prototypes (header-prototypes)))
    (ok (= 247 (length prototypes)) "iup.h of IUP 4.0.0 declares 247 IUP_API functions")
    (ok (= 22 (length (variadic-c-names))) "22 of them are variadic")
    (ok (= 225 (length (fixed-c-names))))
    (ok (= 247 (length (remove-duplicates (mapcar #'car prototypes) :test #'string=)))
        "no name is declared twice")
    (ok (member "IupVbox" (variadic-c-names) :test #'string=))
    (ok (member "IupSetfAttribute" (variadic-c-names) :test #'string=))
    (ok (member "IupVboxv" (fixed-c-names) :test #'string=))
    (ok (probe-file (system-file "vendor/iup/COPYRIGHT")) "the licence travels with the headers")))

(deftest no-variadic-prototype-is-bound
  (let ((bound (bound-c-names))
        (sources (mapcar #'uiop:read-file-string (source-files))))
    (ok (consp bound))
    (ok (probe-file (system-file "src/bindings.lisp")) "the generated file is committed")
    (dolist (name (variadic-c-names))
      (ok (not (member name bound :test #'string=))
          (format nil "~A is variadic: not in (iup-bindings)" name))
      (ok (notany (lambda (text) (search (quoted name) text)) sources)
          (format nil "~A is variadic: no source file under src/ names it" name)))
    (ok (null (ffi-symbol "IUP-VBOX")))
    (ok (null (ffi-symbol "IUP-SETF-ATTRIBUTE")))
    (ok (null (ffi-symbol "IUP-SET-STRF")))
    (ok (null (ffi-symbol "IUP-LOG")))))

(deftest every-fixed-prototype-is-bound-and-resolves
  (let ((bindings (ffi:iup-bindings)))
    (ok (equal (fixed-c-names) (mapcar #'car bindings))
        "(iup-bindings) lists exactly the fixed-arity prototypes, in header order")
    (ok (every (lambda (binding)
                 (let ((symbol (cdr binding)))
                   (and (symbolp symbol)
                        (eq symbol (ffi-symbol (symbol-name symbol)))
                        (fboundp symbol))))
               bindings)
        "each is an exported function of cl-stack-iup.ffi")
    (let ((unresolved (remove-if #'cffi:foreign-symbol-pointer (mapcar #'car bindings))))
      (ok (null unresolved)
          (format nil "each resolves in the loaded library~@[; missing: ~{~A~^ ~}~]" unresolved)))))

(deftest ffi-exports-are-all-accounted-for
  (let ((generated (mapcar #'cdr (ffi:iup-bindings)))
        (stray '()))
    (do-external-symbols (symbol '#:cl-stack-iup.ffi)
      (when (and (fboundp symbol)
                 (not (member symbol generated))
                 (not (member symbol '(ffi:iup-bindings ffi:iup-header-version))))
        (push symbol stray)))
    (ok (null stray)
        (format nil "every exported function is a binding listed in (iup-bindings)~@[; stray: ~{~A~^ ~}~]" stray))))

(deftest lisp-names-follow-the-rule
  (let ((bindings (ffi:iup-bindings)))
    (loop for (c-name lisp-name)
            in '(("IupOpen" "IUP-OPEN")
                 ("IupSetStrAttribute" "IUP-SET-STR-ATTRIBUTE")
                 ("IupGetInt2" "IUP-GET-INT2")
                 ("IupGetIntInt" "IUP-GET-INT-INT")
                 ("IupSetRGB" "IUP-SET-RGB")
                 ("IupSetRGBA" "IUP-SET-RGBA")
                 ("IupSetRGBId2" "IUP-SET-RGB-ID2")
                 ("IupGetAttributeId2" "IUP-GET-ATTRIBUTE-ID2")
                 ("IupImageRGBA" "IUP-IMAGE-RGBA")
                 ("IupConvertXYToPos" "IUP-CONVERT-XY-TO-POS")
                 ("IupTextConvertLinColToPos" "IUP-TEXT-CONVERT-LIN-COL-TO-POS")
                 ("IupFdWatch" "IUP-FD-WATCH")
                 ("IupMessageDlg" "IUP-MESSAGE-DLG")
                 ("IupVboxv" "IUP-VBOXV")
                 ("IupGridBoxv" "IUP-GRID-BOXV")
                 ("IupGetParamv" "IUP-GET-PARAMV"))
          for symbol = (cdr (assoc c-name bindings :test #'string=))
          do (ok (and symbol (string= lisp-name (symbol-name symbol)))
                 (format nil "~A is ~A" c-name lisp-name)))))

(deftest constants-match-the-header
  (loop for (name value)
          in '(("+IUP-ERROR+" 1) ("+IUP-NOERROR+" 0) ("+IUP-OPENED+" -1)
               ("+IUP-INVALID+" -1) ("+IUP-INVALID-ID+" -10)
               ("+IUP-IGNORE+" -1) ("+IUP-DEFAULT+" -2) ("+IUP-CLOSE+" -3) ("+IUP-CONTINUE+" -4)
               ("+IUP-CENTER+" 65535) ("+IUP-MOUSEPOS+" 65532) ("+IUP-CENTERPARENT+" 65530)
               ("+IUP-VERSION-NUMBER+" 400000)
               ("+IUP-SHOW+" 0) ("+IUP-RESTORE+" 1) ("+IUP-MINIMIZE+" 2)
               ("+IUP-MAXIMIZE+" 3) ("+IUP-HIDE+" 4)
               ("+IUP-SBUP+" 0) ("+IUP-SBDRAGH+" 11)
               ("+IUPAF-DEFAULT+" 0) ("+IUPAF-READONLY+" 32) ("+IUPAF-IHANDLE+" 4096)
               ("+IUPDRV-WIN+" 1) ("+IUPDRV-COCOA+" 8) ("+IUPDRV-GTK+" 4)
               ("+IUP-RECTEXT+" 1))
        for symbol = (ffi-symbol name)
        do (ok (and symbol (constantp symbol) (eql value (symbol-value symbol)))
               (format nil "~A is ~D" name value)))
  (ok (= +callback-default+ (symbol-value (ffi-symbol "+IUP-DEFAULT+"))))
  (ok (= +callback-close+ (symbol-value (ffi-symbol "+IUP-CLOSE+")))))

(deftest committed-bindings-are-what-the-generator-writes
  (ok (uiop:pathname-equal (system-file "src/bindings.lisp") (gen:bindings-file)))
  (ok (uiop:pathname-equal (system-file "vendor/iup/include/") (gen:include-directory)))
  (let ((generated (with-output-to-string (out) (gen:generate-bindings :stream out)))
        (committed (uiop:read-file-string (gen:bindings-file))))
    (ok (plusp (length generated)))
    (ok (string= generated committed)
        "src/bindings.lisp is byte for byte the generator's output for the vendored headers")
    (ok (not (find #\Return committed)) "the generated file has LF line ends")
    (ok (string= generated (with-output-to-string (out) (gen:generate-bindings :stream out)))
        "the generator is deterministic")
    (ok (every (lambda (name) (search (quoted name) generated)) (fixed-c-names))
        "every bound C function is named by a string literal")))

(deftest generator-skips-variadics-by-rule-not-by-list
  (call-with-include-directory
   '("#define IUP_VERSION \"9.9.9\""
     "typedef struct Ihandle_ Ihandle;"
     "IUP_API int       IupProbeFixed(Ihandle* ih, const char* name);"
     "IUP_API void      IupProbeVariadic(Ihandle* ih, const char* format, ...);"
     "IUP_API Ihandle*  IupProbeVariadicv(Ihandle* *children);"
     "#define IUP_PROBE  7")
   (lambda (directory)
     (let ((generated (with-output-to-string (out)
                        (gen:generate-bindings :stream out :include-directory directory))))
       (ok (search (quoted "IupProbeFixed") generated) "a fixed-arity prototype is bound")
       (ok (search (quoted "IupProbeVariadicv") generated) "the array form is bound")
       (ok (not (search (quoted "IupProbeVariadic") generated)) "the variadic prototype is not")
       (ok (search "iup-probe-fixed" generated :test #'char-equal))
       (ok (search "+iup-probe+" generated :test #'char-equal) "an integer macro becomes a constant")
       (ok (search (quoted "9.9.9") generated) "the header's IUP_VERSION is recorded")
       (ok (not (search (quoted "IupOpen") generated))
           "nothing comes from anywhere but the given directory")))))
