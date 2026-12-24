(in-package #:cl-stack-iup)

;;; Conditions of the binding (CLHS 9). Restarts are established where the
;;; condition is signalled: LOAD-IUP-LIBRARY and CHECK-IUP-VERSION. RETRY is
;;; only a restart name: CL has none, so the package exports the symbol.

(define-condition iup-error (error)
  ()
  (:documentation "The root of the errors cl-stack-iup signals."))

(define-condition iup-library-not-found (iup-error)
  ((platform :initarg :platform :reader iup-library-not-found-platform
             :documentation "The overlay pair of this image, such as \"linux-arm64\".")
   (overlay :initarg :overlay :reader iup-library-not-found-overlay
            :documentation "The overlay directory of this platform, such as \"lib/linux-arm64/\".")
   (tried :initarg :tried :reader iup-library-not-found-tried
          :documentation "The pathnames that were looked for, in search order."))
  (:documentation "No IUP library file where the search looked. Restarts: USE-VALUE (a library file to load), RETRY (search again), CONTINUE (go on without the library).")
  (:report (lambda (condition stream)
             (format stream "The IUP library of system cl-stack-iup was not found for platform ~A (overlay ~A).~%Files tried:~{~%  ~A~}"
                     (iup-library-not-found-platform condition)
                     (iup-library-not-found-overlay condition)
                     (mapcar #'uiop:native-namestring
                             (iup-library-not-found-tried condition))))))

(define-condition iup-library-already-loaded (iup-error)
  ((loaded :initarg :loaded :reader iup-library-already-loaded-loaded)
   (requested :initarg :requested :reader iup-library-already-loaded-requested))
  (:documentation "A second, different IUP library file was asked for. One image holds one IUP library.")
  (:report (lambda (condition stream)
             (format stream "The IUP library ~A is loaded: system cl-stack-iup cannot also load ~A."
                     (uiop:native-namestring (iup-library-already-loaded-loaded condition))
                     (uiop:native-namestring (iup-library-already-loaded-requested condition))))))

(define-condition iup-version-mismatch (iup-error)
  ((expected :initarg :expected :reader iup-version-mismatch-expected
             :documentation "The version asked for: by default the header's IUP_VERSION.")
   (actual :initarg :actual :reader iup-version-mismatch-actual
           :documentation "IupVersion of the loaded library."))
  (:documentation "The loaded IUP library is not the version asked for. Restart: CONTINUE (use the loaded library).")
  (:report (lambda (condition stream)
             (format stream "The loaded IUP library is version ~A, and version ~A was expected."
                     (iup-version-mismatch-actual condition)
                     (iup-version-mismatch-expected condition)))))

(define-condition iup-open-error (iup-error)
  ()
  (:documentation "IupOpen failed.")
  (:report "IupOpen failed: IUP could not be opened (is there a display?)."))
