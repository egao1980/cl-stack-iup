(in-package #:cl-stack-iup.generator)

;;; Reading iup.h. Comments go first, by a scanner that knows string and
;;; character literals. What is left is preprocessor lines and statements that
;;; end at a semicolon, both read as tokens. Three statement shapes matter:
;;; an IUP_API prototype, an anonymous enum, and a function-pointer typedef.
;;; Nothing here names a function of the header: a prototype is skipped when
;;; its parameters hold the token "...", and for no other reason.

(defstruct (c-type (:constructor make-c-type (base stars const-p)))
  "A C type as the header spells it: base words, number of stars, const."
  (base "" :type string :read-only t)
  (stars 0 :type (integer 0) :read-only t)
  (const-p nil :read-only t))

(defstruct parameter
  "A parameter of a prototype: its C name (or NIL) and its type."
  (name nil :read-only t)
  (type nil :read-only t))

(defstruct prototype
  "A fixed-arity IUP_API prototype."
  (name "" :type string :read-only t)
  (result nil :read-only t)
  (parameters '() :type list :read-only t))

(defstruct header
  "What the generator takes from the headers, each list in header order."
  (version nil)
  (constants '() :type list)
  ;; Function-like macros of one bit operation: (C name, LOGIOR or LOGAND, integer).
  (bit-macros '() :type list)
  ;; Key codes made by a bit macro: C name -> the macro's C name.
  (modified-keys '() :type list)
  (prototypes '() :type list)
  (pointer-typedefs '() :type list)
  (variadic-count 0 :type (integer 0)))

(defun word-char-p (char)
  (or (char<= #\a char #\z) (char<= #\A char #\Z) (char<= #\0 char #\9) (char= char #\_)))

(defun word-p (token)
  (word-char-p (char token 0)))

(defun literal-end (text start)
  "The index after the string or character literal of TEXT that opens at START.
An unterminated literal ends at its line's end."
  (let ((quote (char text start)))
    (loop with index = (1+ start)
          while (< index (length text))
          do (let ((char (char text index)))
               (cond ((char= char #\\) (incf index 2))
                     ((char= char quote) (return (1+ index)))
                     ((char= char #\Newline) (return index))
                     (t (incf index))))
          finally (return (length text)))))

(defun strip-comments (text)
  "TEXT without C comments and carriage returns. Literals are copied as they
are, and a block comment leaves a space and its newlines."
  (with-output-to-string (out)
    (let ((index 0) (end (length text)))
      (flet ((next-is (char)
               (and (< (1+ index) end) (char= char (char text (1+ index))))))
        (loop while (< index end)
              do (let ((char (char text index)))
                   (cond ((char= char #\Return) (incf index))
                         ((and (char= char #\/) (next-is #\*))
                          (let ((close (or (search "*/" text :start2 (+ index 2)) end)))
                            (write-char #\Space out)
                            (loop for position from index below close
                                  when (char= #\Newline (char text position))
                                    do (write-char #\Newline out))
                            (setf index (min end (+ close 2)))))
                         ((and (char= char #\/) (next-is #\/))
                          (setf index (or (position #\Newline text :start index) end)))
                         ((or (char= char #\") (char= char #\'))
                          (let ((close (literal-end text index)))
                            (write-string text out :start index :end close)
                            (setf index close)))
                         (t (write-char char out) (incf index)))))))))

(defun tokenize (text)
  "The C tokens of TEXT as strings: words and numbers, literals, the ellipsis,
and every other character alone."
  (let ((tokens '()) (index 0) (end (length text)))
    (loop while (< index end)
          do (let ((char (char text index)))
               (cond ((member char '(#\Space #\Tab #\Newline #\Page #\Return)) (incf index))
                     ((word-char-p char)
                      (let ((stop (or (position-if-not #'word-char-p text :start index) end)))
                        (push (subseq text index stop) tokens)
                        (setf index stop)))
                     ((or (char= char #\") (char= char #\'))
                      (let ((stop (literal-end text index)))
                        (push (subseq text index stop) tokens)
                        (setf index stop)))
                     ((and (<= (+ index 3) end) (string= "..." text :start2 index :end2 (+ index 3)))
                      (push "..." tokens)
                      (incf index 3))
                     (t (push (string char) tokens) (incf index)))))
    (nreverse tokens)))

(defun split-tokens (tokens separator)
  "TOKENS cut at each SEPARATOR that is not inside parentheses."
  (let ((groups '()) (group '()) (depth 0))
    (dolist (token tokens)
      (cond ((string= token "(") (incf depth) (push token group))
            ((string= token ")") (decf depth) (push token group))
            ((and (zerop depth) (string= token separator))
             (push (nreverse group) groups)
             (setf group '()))
            (t (push token group))))
    (nreverse (cons (nreverse group) groups))))

;;; --- integers ---

(defun integer-literal (token)
  "The value of the C integer literal TOKEN (decimal, 0x hex, leading-0 octal,
u and l suffixes), or NIL when TOKEN is not one."
  (let* ((digits (string-right-trim "uUlL" token))
         (hex-p (and (> (length digits) 2) (string-equal "0x" digits :end2 2)))
         (radix (cond (hex-p 16)
                      ((and (> (length digits) 1) (char= #\0 (char digits 0))) 8)
                      (t 10)))
         (start (if hex-p 2 0)))
    (and (< start (length digits))
         (every (lambda (char) (digit-char-p char radix)) (subseq digits start))
         (parse-integer digits :start start :radix radix))))

(defun character-literal (token)
  "The code of the C character literal TOKEN, or NIL when TOKEN is not one."
  (let ((end (1- (length token))))
    (when (and (<= 2 end) (char= #\' (char token 0) (char token end)))
      (cond ((= end 2) (char-code (char token 1)))
            ((and (= end 3) (char= #\\ (char token 1)))
             (case (char token 2)
               (#\b 8) (#\t 9) (#\n 10) (#\r 13)
               ((#\\ #\' #\") (char-code (char token 2)))
               (t (error "Unknown escape in the character literal ~A." token))))
            (t (error "Cannot read the character literal ~A." token))))))

(defun integer-value (tokens constants)
  "The integer TOKENS stand for, or NIL: an integer or character literal with an
optional sign and parentheses, or the name of a constant already in CONSTANTS."
  (loop while (and (cddr tokens)
                   (string= "(" (first tokens))
                   (string= ")" (first (last tokens))))
        do (setf tokens (butlast (rest tokens))))
  (let ((sign 1))
    (when (and (rest tokens) (member (first tokens) '("-" "+") :test #'string=))
      (when (string= "-" (first tokens)) (setf sign -1))
      (setf tokens (rest tokens)))
    (when (and tokens (null (rest tokens)))
      (let* ((token (first tokens))
             (value (or (integer-literal token)
                        (character-literal token)
                        (and (= sign 1) (cdr (assoc token constants :test #'string=))))))
        (and value (* sign value))))))

(defun as-int (value)
  "The 32 bits of VALUE as a C int: what IUP passes a key code as."
  (if (logbitp 31 value) (- value (expt 2 32)) value))

;;; --- preprocessor lines ---

(defun read-bit-macro (name tokens header)
  "Record the function-like macro NAME when TOKENS, its parameter and body, are
(p) ((p) | N) or (p) ((p) & N): the constant is N. Any other macro is left out."
  (destructuring-bind (&optional open parameter close &rest body) tokens
    (when (and (equal "(" open) (equal ")" close) (= 7 (length body)))
      (destructuring-bind (outer inner use inner-close operator literal outer-close) body
        (let ((function (cdr (assoc operator '(("|" . logior) ("&" . logand)) :test #'string=)))
              (value (integer-literal literal)))
          (when (and function
                     value
                     (equal (list outer inner use inner-close outer-close)
                            (list "(" "(" parameter ")" ")")))
            (add-constant name (as-int value) header)
            (push (list name function (as-int value)) (header-bit-macros header))))))))

(defun read-modified-key (name tokens header)
  "Record NAME when TOKENS are a bit macro applied to a constant, as in
iup_XkeyShift(K_HOME). -> true when they are."
  (destructuring-bind (&optional function mask)
      (rest (assoc (first tokens) (header-bit-macros header) :test #'string=))
    (let ((key (and function (integer-value (rest tokens) (header-constants header)))))
      (when key
        (add-constant name (funcall function key mask) header)
        (push (cons name (first tokens)) (header-modified-keys header))))))

(defun read-define (line header)
  "Record what the #define of LINE (the text after the #) gives: the version,
an integer constant, or nothing."
  (let* ((text (string-trim '(#\Space #\Tab) line))
         (keyword-end (or (position-if-not #'word-char-p text) (length text))))
    (when (string= "define" text :end2 keyword-end)
      (let* ((rest (string-left-trim '(#\Space #\Tab) (subseq text keyword-end)))
             (name-end (or (position-if-not #'word-char-p rest) (length rest)))
             (name (subseq rest 0 name-end))
             (function-like-p (and (< name-end (length rest)) (char= #\( (char rest name-end))))
             (body (tokenize (subseq rest name-end))))
        (cond ((or (zerop name-end) (null body)))
              (function-like-p (read-bit-macro name body header))
              ((read-modified-key name body header))
              (t
               (let ((value (integer-value body (header-constants header))))
                 (cond (value (add-constant name value header))
                       ((and (string= name "IUP_VERSION")
                             (null (rest body))
                             (char= #\" (char (first body) 0)))
                        (setf (header-version header) (string-trim "\"" (first body))))))))))))

(defun add-constant (name value header)
  (when (assoc name (header-constants header) :test #'string=)
    (error "The headers define the constant ~A twice." name))
  (setf (header-constants header)
        (append (header-constants header) (list (cons name value)))))

;;; --- statements ---

(defparameter *type-words*
  '("char" "int" "float" "double" "void" "unsigned" "signed" "short" "long")
  "C type keywords: the last word of a parameter is its name unless it is one of these.")

(defun read-type (tokens statement &key parameter-p)
  "The C-TYPE of TOKENS and, for a parameter, its name or NIL."
  (let ((words '()) (stars 0) (const-p nil))
    (dolist (token tokens)
      (cond ((string= token "const") (setf const-p t))
            ((string= token "*") (incf stars))
            ((word-p token) (push token words))
            (t (error "Cannot read the type in ~S of~%  ~{~A~^ ~}" tokens statement))))
    (setf words (nreverse words))
    (let ((name (and parameter-p
                     (rest words)
                     (not (member (first (last words)) *type-words* :test #'string=))
                     (first (last words)))))
      (when name (setf words (butlast words)))
      (unless words
        (error "A type with no name in ~S of~%  ~{~A~^ ~}" tokens statement))
      (values (make-c-type (format nil "~{~A~^ ~}" words) stars const-p) name))))

(defun read-prototype (tokens header)
  "TOKENS start after IUP_API. Variadic: counted and dropped. Else recorded."
  (let* ((open (position "(" tokens :test #'string=))
         (close (position ")" tokens :test #'string= :from-end t)))
    (unless (and open close (< 1 open close))
      (error "Cannot read the prototype~%  ~{~A~^ ~}" tokens))
    (let ((name (nth (1- open) tokens))
          (arguments (subseq tokens (1+ open) close)))
      (if (member "..." arguments :test #'string=)
          (incf (header-variadic-count header))
          (let ((result (read-type (subseq tokens 0 (1- open)) tokens))
                (parameters
                  (loop for group in (split-tokens arguments ",")
                        collect (multiple-value-bind (type parameter-name)
                                    (read-type group tokens :parameter-p t)
                                  (make-parameter :name parameter-name :type type)))))
            ;; f(void) takes nothing.
            (when (and (null (rest parameters))
                       (let ((type (parameter-type (first parameters))))
                         (and (string= "void" (c-type-base type)) (zerop (c-type-stars type)))))
              (setf parameters '()))
            (when (find name (header-prototypes header) :key #'prototype-name :test #'string=)
              (error "iup.h declares ~A twice." name))
            (setf (header-prototypes header)
                  (append (header-prototypes header)
                          (list (make-prototype :name name :result result
                                                :parameters parameters)))))))))

(defun read-enum (tokens header)
  "TOKENS are the members between the braces of an anonymous enum."
  (let ((next 0))
    (dolist (member (split-tokens tokens ","))
      (when member
        (let ((name (first member)))
          (cond ((null (rest member)))
                ((string= "=" (second member))
                 (setf next (or (integer-value (cddr member) (header-constants header))
                                (error "Cannot read the value of the enum member ~A." name))))
                (t (error "Cannot read the enum member ~{~A~^ ~}." member)))
          (add-constant name next header)
          (incf next))))))

(defun read-statement (tokens header)
  "TOKENS are one statement, without its semicolon."
  (let ((api (position "IUP_API" tokens :test #'string=))
        (typedef (position "typedef" tokens :test #'string=))
        (enum (position "enum" tokens :test #'string=)))
    (cond (api (read-prototype (subseq tokens (1+ api)) header))
          (typedef
           ;; typedef R (*Name)(...): Name is a pointer type.
           (loop for (open star name close) on (subseq tokens typedef)
                 when (and close (string= open "(") (string= star "*")
                           (word-p name) (string= close ")"))
                   do (pushnew name (header-pointer-typedefs header) :test #'string=)))
          ((and enum (equal "{" (nth (1+ enum) tokens)))
           (let ((close (position "}" tokens :test #'string= :start enum)))
             (unless close
               (error "An enum without its closing brace:~%  ~{~A~^ ~}" tokens))
             (read-enum (subseq tokens (+ enum 2) close) header))))))

(defun read-header-file (file header)
  "Add what FILE declares to HEADER. #include is not followed."
  (let ((text (strip-comments (uiop:read-file-string file :external-format :latin-1)))
        (pending '())
        (directive nil))
    (dolist (line (uiop:split-string text :separator '(#\Newline)))
      (let* ((trimmed (string-trim '(#\Space #\Tab) line))
             (continued-p (and (plusp (length trimmed))
                               (char= #\\ (char trimmed (1- (length trimmed))))))
             (body (if continued-p (subseq trimmed 0 (1- (length trimmed))) trimmed)))
        (cond (directive
               (setf directive (concatenate 'string directive " " body))
               (unless continued-p
                 (read-define directive header)
                 (setf directive nil)))
              ((and (plusp (length trimmed)) (char= #\# (char trimmed 0)))
               (if continued-p
                   (setf directive (subseq body 1))
                   (read-define (subseq body 1) header)))
              (t
               (dolist (token (tokenize line))
                 (cond ((string= token ";")
                        (read-statement (nreverse pending) header)
                        (setf pending '()))
                       (t (push token pending))))))))))

(defun read-header (include-directory)
  "The HEADER of iup.h in INCLUDE-DIRECTORY and, where they are there too, of
iupkey.h and iupdraw.h."
  (flet ((file (name)
           (merge-pathnames name (uiop:ensure-directory-pathname include-directory))))
    (let ((header (make-header)))
      (read-header-file (file "iup.h") header)
      (unless (header-version header)
        (error "~A has no #define IUP_VERSION \"...\"." (file "iup.h")))
      (dolist (name '("iupkey.h" "iupdraw.h") header)
        (when (probe-file (file name))
          (read-header-file (file name) header))))))
