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
  (let ((prototypes (header-prototypes '("iup.h"))))
    (ok (= 247 (length prototypes)) "iup.h of IUP 4.0.0 declares 247 IUP_API functions")
    (ok (= 22 (length (variadic-c-names '("iup.h")))) "22 of them are variadic")
    (ok (= 225 (length (fixed-c-names '("iup.h")))))
    (ok (= 65 (length (fixed-c-names '("iupdraw.h")))) "iupdraw.h declares 65, none variadic")
    (ok (null (variadic-c-names '("iupdraw.h"))))
    (ok (= 490 (length (key-c-names))) "iupkey.h defines 490 key codes")
    (ok (= 312 (length (remove-duplicates (mapcar #'car (header-prototypes)) :test #'string=)))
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

(deftest-parametrize key-codes-follow-the-naming-rule
    ((c-name lisp-name value)
     ;; The key itself.
     ("K_a" "+K-A+" 97)
     ("K_SP" "+K-SP+" 32)
     ("K_quotedbl" "+K-QUOTEDBL+" 34)
     ("K_apostrophe" "+K-APOSTROPHE+" 39)
     ("K_backslash" "+K-BACKSLASH+" 92)
     ("K_0" "+K-0+" 48)
     ("K_BS" "+K-BS+" 8)
     ("K_TAB" "+K-TAB+" 9)
     ("K_CR" "+K-CR+" 13)
     ("K_quoteleft" "+K-QUOTELEFT+" 96)
     ("K_F5" "+K-F5+" #xFFC2)
     ("K_Print" "+K-PRINT+" #xFF61)
     ("K_LSHIFT" "+K-LSHIFT+" #xFFE1)
     ("K_KP_HOME" "+K-KP-HOME+" #xFF95)
     ("K_ccedilla" "+K-CCEDILLA+" #xE7)
     ;; The upper-case one of two names that differ only in case.
     ("K_A" "+K-UPPER-A+" 65)
     ("K_S" "+K-UPPER-S+" 83)
     ("K_Ccedilla" "+K-UPPER-CCEDILLA+" #xC7)
     ;; A modifier, by the macro that makes the code.
     ("K_sHOME" "+K-SHIFT-HOME+" #x1000FF50)
     ("K_cR" "+K-CTRL-R+" #x20000052)
     ("K_c1" "+K-CTRL-1+" #x20000031)
     ("K_cCcedilla" "+K-CTRL-CCEDILLA+" #x200000C7)
     ("K_mF4" "+K-ALT-F4+" #x4000FFC1)
     ;; Sys sets the sign bit: the value is the int a K_ANY callback gets.
     ("K_yQ" "+K-SYS-Q+" -2147483567))
  (let ((symbol (ffi-symbol lisp-name)))
    (ok (member c-name (key-c-names) :test #'string=) (format nil "iupkey.h defines ~A" c-name))
    (ok (and symbol (constantp symbol) (eql value (symbol-value symbol)))
        (format nil "~A is ~A, ~D" c-name lisp-name value))))

(deftest every-key-code-has-its-own-constant
  (let ((keys '()))
    (do-external-symbols (symbol '#:cl-stack-iup.ffi)
      (when (prefix-p "+K-" (symbol-name symbol))
        (push symbol keys)))
    (ok (= (length (key-c-names)) (length keys)))
    (ok (every (lambda (key) (typep (symbol-value key) '(signed-byte 32))) keys)
        "each fits the int IUP passes")))

(deftest modifier-masks-work-on-key-codes
  (flet ((value (name) (symbol-value (ffi-symbol name))))
    (ok (= (value "+K-CTRL-A+") (logior (value "+IUP-XKEY-CTRL+") (value "+K-UPPER-A+"))))
    (ok (= (value "+K-SYS-Q+") (logior (value "+IUP-XKEY-SYS+") (value "+K-UPPER-Q+"))))
    (ok (= (value "+K-F4+") (logand (value "+IUP-XKEY-BASE+") (value "+K-SYS-F4+"))))
    (ok (logtest (value "+IUP-XKEY-ALT+") (value "+K-ALT-F4+")))
    (ok (logtest (value "+IUP-XKEY-SYS+") (value "+K-SYS-F4+")))
    (ok (not (logtest (value "+IUP-XKEY-SYS+") (value "+K-SHIFT-F4+"))))
    (ok (= #x10000000 (value "+IUP-XKEY-SHIFT+")))))

(deftest drawing-interface-is-bound
  (loop for (c-name lisp-name)
          in '(("IupDrawBegin" "IUP-DRAW-BEGIN")
               ("IupDrawSetClipRoundedRect" "IUP-DRAW-SET-CLIP-ROUNDED-RECT")
               ("IupDrawPathMoveToF" "IUP-DRAW-PATH-MOVE-TO-F")
               ("IupDrawSetSourceLinearGradient" "IUP-DRAW-SET-SOURCE-LINEAR-GRADIENT")
               ("IupDrawGetImage" "IUP-DRAW-GET-IMAGE")
               ("IupDrawGetSvg" "IUP-DRAW-GET-SVG"))
        for symbol = (cdr (assoc c-name (ffi:iup-bindings) :test #'string=))
        do (ok (and symbol (string= lisp-name (symbol-name symbol)))
               (format nil "~A is ~A" c-name lisp-name)))
  (ok (eql 0 (symbol-value (ffi-symbol "+IUP-DRAW-RULE-WINDING+"))))
  (ok (eql 1 (symbol-value (ffi-symbol "+IUP-DRAW-RULE-EVENODD+")))))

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

(deftest generator-refuses-two-keys-of-one-name
  (flet ((generate (&rest key-lines)
           (call-with-include-directory
            '("#define IUP_VERSION \"9.9.9\"")
            (lambda (directory)
              (with-output-to-string (out)
                (gen:generate-bindings :stream out :include-directory directory)))
            :key-lines key-lines)))
    (let ((generated (generate "#define iup_XkeyShift(_c) ((_c) | 0x10000000)"
                               "#define K_b 'b'" "#define K_B 'B'" "#define K_C 'C'"
                               "#define K_sB iup_XkeyShift(K_B)")))
      (loop for (name value) in '(("+k-b+" 98) ("+k-upper-b+" 66) ("+k-c+" 67)
                                  ("+k-shift-b+" #x10000042) ("+iup-xkey-shift+" #x10000000))
            do (ok (search (format nil "(cl:defconstant ~A ~D)" name value) generated)
                   (format nil "~A is ~D" name value))))
    (ok (signals (generate "#define K_Aa 1" "#define K_AA 2"))
        "names the rule cannot keep apart stop the generator")))
