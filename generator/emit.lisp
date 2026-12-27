(in-package #:cl-stack-iup.generator)

;;; Writing src/bindings.lisp. The text is built with FORMAT from strings and
;;; integers only, so it does not depend on the printer or the package of the
;;; image that runs the generator. No date, no path, no implementation name.

(defun include-directory ()
  "The directory of the vendored IUP headers."
  (asdf:system-relative-pathname "cl-stack-iup/generator" "vendor/iup/include/"))

(defun bindings-file ()
  "The generated file: src/bindings.lisp of cl-stack-iup."
  (asdf:system-relative-pathname "cl-stack-iup/generator" "src/bindings.lisp"))

;;; --- names ---

(defun lisp-name (c-name)
  "C-NAME in lower case, _ as -, and a - before an upper-case letter that
follows a lower-case letter or a digit, and before the last letter of an
upper-case run that a lower-case letter follows."
  (let ((name (with-output-to-string (out)
                (loop for index from 0 below (length c-name)
                      for char = (char c-name index)
                      for previous = (and (plusp index) (char c-name (1- index)))
                      for next = (and (< (1+ index) (length c-name)) (char c-name (1+ index)))
                      do (cond ((char= char #\_) (write-char #\- out))
                               (t (when (and previous
                                             (upper-case-p char)
                                             (or (lower-case-p previous)
                                                 (digit-char-p previous)
                                                 (and (upper-case-p previous)
                                                      next
                                                      (lower-case-p next))))
                                    (write-char #\- out))
                                  (write-char (char-downcase char) out)))))))
    (unless (and (plusp (length name))
                 (every (lambda (char)
                          (or (char<= #\a char #\z) (char<= #\0 char #\9) (char= char #\-)))
                        name))
      (error "~S does not give a Lisp name: ~S." c-name name))
    name))

(defun key-name (c-name header)
  "The Lisp name of the key code C-NAME (K_*), without the plus signs. The reader
folds case and the C names do not, so
- a code made by iup_XkeyShift, Ctrl, Alt or Sys spells that word out in place of
  its letter s, c, m or y: K_sHOME is k-shift-home, K_cR is k-ctrl-r (K_CR is k-cr);
- of two names that differ only in the case of their first letter, the upper-case
  one gets upper-: K_a is k-a, K_A is k-upper-a."
  (let* ((key (subseq c-name 2))
         (macro (cdr (assoc c-name (header-modified-keys header) :test #'string=)))
         (twin (concatenate 'string "K_" (string-downcase (subseq key 0 1)) (subseq key 1))))
    (flet ((plain (name) (string-downcase (substitute #\- #\_ name))))
      (cond (macro
             (let ((name (lisp-name macro)))
               (format nil "k-~A-~A" (subseq name (1+ (position #\- name :from-end t)))
                       (plain (subseq key 1)))))
            ((and (string/= twin c-name)
                  (assoc twin (header-constants header) :test #'string=)
                  ;; K_cR is Ctrl+R, no twin of K_CR.
                  (not (assoc twin (header-modified-keys header) :test #'string=)))
             (format nil "k-upper-~A" (plain key)))
            (t (plain c-name))))))

(defun constant-name (c-name header)
  "The Lisp name of the constant C-NAME, a +name+."
  (flet ((plain (name) (string-downcase (substitute #\- #\_ name))))
    (format nil "+~A+"
            (cond ((uiop:string-prefix-p "K_" c-name) (key-name c-name header))
                  ((assoc c-name (header-bit-macros header) :test #'string=) (lisp-name c-name))
                  (t (plain c-name))))))

(defun check-distinct (names what)
  (let ((seen (make-hash-table :test #'equal)))
    (dolist (name names)
      (when (gethash name seen)
        (error "Two ~A of the headers give the Lisp name ~A." what name))
      (setf (gethash name seen) t))))

;;; --- types ---

;;; IUP keeps these pointers and does not copy what they point at, so they are
;;; :pointer and not :string. The header cannot say it: this is the brief's
;;; "Stored pointers" rule, as C function and parameter name. It is the only
;;; table of names here. What is bound and what is skipped never depends on a
;;; name (see READ-PROTOTYPE).
(defparameter *stored-pointers*
  '(("IupSetAttribute" . "value")
    ("IupSetAttributeId" . "value")
    ("IupSetAttributeId2" . "value")
    ("IupSetGlobal" . "value")
    ("IupSetLanguageString" . "str")))

(defun stored-pointer-p (prototype parameter)
  (find-if (lambda (entry)
             (and (string= (car entry) (prototype-name prototype))
                  (equal (cdr entry) (parameter-name parameter))))
           *stored-pointers*))

(defun ffi-type (type header prototype &key result-p stored-p)
  "The CFFI type of the C-TYPE, as text. An unknown type is an error: the
generator does not guess."
  (let ((base (c-type-base type))
        (stars (c-type-stars type)))
    (cond ((and (= stars 1) (string= base "char"))
           (if (or result-p (and (c-type-const-p type) (not stored-p)))
               ":string"
               ":pointer"))
          ((plusp stars) ":pointer")
          ((member base (header-pointer-typedefs header) :test #'string=) ":pointer")
          ((string= base "int") ":int")
          ((string= base "float") ":float")
          ((string= base "double") ":double")
          ((string= base "unsigned char") ":unsigned-char")
          ((and result-p (string= base "void")) ":void")
          (t (error "~A: no CFFI type for the C type ~A." (prototype-name prototype) base)))))

(defun c-type-text (type)
  (format nil "~:[~;const ~]~A~A"
          (c-type-const-p type)
          (c-type-base type)
          (make-string (c-type-stars type) :initial-element #\*)))

(defun prototype-text (prototype)
  "The prototype in one normal form, for the docstring."
  (format nil "~A ~A(~:[void~;~:*~{~A~^, ~}~])"
          (c-type-text (prototype-result prototype))
          (prototype-name prototype)
          (loop for parameter in (prototype-parameters prototype)
                collect (format nil "~A~@[ ~A~]"
                                (c-type-text (parameter-type parameter))
                                (parameter-name parameter)))))

(defun parameter-lisp-names (prototype)
  (let ((names (loop for parameter in (prototype-parameters prototype)
                     for position from 1
                     collect (if (parameter-name parameter)
                                 (lisp-name (parameter-name parameter))
                                 (format nil "arg~D" position)))))
    (check-distinct names (format nil "parameters of ~A" (prototype-name prototype)))
    names))

;;; --- the file ---

(defun emit-bindings (header out)
  (let* ((prototypes (header-prototypes header))
         (constants (header-constants header))
         (function-names (mapcar (lambda (prototype) (lisp-name (prototype-name prototype)))
                                 prototypes))
         (constant-names (mapcar (lambda (constant) (constant-name (car constant) header))
                                 constants)))
    (check-distinct (append (list "iup-bindings" "iup-header-version") function-names)
                    "functions")
    (check-distinct constant-names "constants")
    (format out ";;;; Generated by cl-stack-iup/generator from iup.h, iupkey.h and iupdraw.h of IUP ~A. Do not edit.~%"
            (header-version header))
    (format out ";;;; Change the generator or the vendored header, then run~%")
    (format out ";;;; (cl-stack-iup.generator:write-bindings-file) and commit the result.~%")
    (format out ";;;; ~D functions and ~D constants. ~D variadic prototypes are not bound.~%~%"
            (length prototypes) (length constants) (header-variadic-count header))
    (format out "(cl:defpackage #:cl-stack-iup.ffi~%  (:use)~%")
    (format out "  (:documentation \"Generated IUP bindings: one function per fixed-arity IUP_API prototype of iup.h and iupdraw.h, and one constant per integer macro, key code and anonymous enum member. Never edited by hand.\")~%")
    (format out "  (:export~%   #:iup-bindings~%   #:iup-header-version")
    (format out "~{~%   #:~A~}~{~%   #:~A~}))~%~%" function-names constant-names)
    (format out "(cl:in-package #:cl-stack-iup.ffi)~%~%")
    (loop for (nil . value) in constants
          for name in constant-names
          do (format out "(cl:defconstant ~A ~D)~%" name value))
    (loop for prototype in prototypes
          for name in function-names
          do (format out "~%(cffi:defcfun (\"~A\" ~A) ~A~%  \"~A\""
                     (prototype-name prototype)
                     name
                     (ffi-type (prototype-result prototype) header prototype :result-p t)
                     (prototype-text prototype))
             (loop for parameter in (prototype-parameters prototype)
                   for parameter-name in (parameter-lisp-names prototype)
                   do (format out "~%  (~A ~A)"
                              parameter-name
                              (ffi-type (parameter-type parameter) header prototype
                                        :stored-p (stored-pointer-p prototype parameter))))
             (format out ")~%"))
    (format out "~%(cl:defun iup-header-version ()~%")
    (format out "  \"The IUP_VERSION of the header these bindings were generated from.\"~%")
    (format out "  \"~A\")~%" (header-version header))
    (format out "~%(cl:defun iup-bindings ()~%")
    (format out "  \"A fresh alist of C function name and binding symbol, in header order.\"~%")
    (format out "  (cl:copy-alist~%   '(")
    (loop for prototype in prototypes
          for name in function-names
          for first-p = t then nil
          do (format out "~:[~%     ~;~](\"~A\" . ~A)" first-p (prototype-name prototype) name))
    (format out ")))~%")))

(defun generate-bindings (&key (stream *standard-output*) (include-directory (include-directory)))
  "Write the text of src/bindings.lisp for the headers of INCLUDE-DIRECTORY (iup.h,
and iupkey.h and iupdraw.h when it has them) to STREAM. The same headers give the
same text, with LF line ends."
  (write-string (with-standard-io-syntax
                  (with-output-to-string (out)
                    (emit-bindings (read-header include-directory) out)))
                stream)
  (values))

(defun write-bindings-file ()
  "Replace src/bindings.lisp by the generator's output for the vendored header.
Returns the file. The octets are written as they are, so the line ends are LF
on every system."
  (let ((text (with-output-to-string (out) (generate-bindings :stream out)))
        (file (bindings-file)))
    (unless (every (lambda (char) (< (char-code char) 128)) text)
      (error "The generated bindings are not ASCII."))
    (with-open-file (out file :direction :output :if-exists :supersede
                              :element-type '(unsigned-byte 8))
      (write-sequence (map '(vector (unsigned-byte 8)) #'char-code text) out))
    file))
