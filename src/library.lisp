(in-package #:cl-stack-iup)

;;; The native library. The ASDF component (:native-library "iup" ...) of the
;;; system loads it from $CL_STACK_IUP_NATIVE, native/ or lib/<pair>/. That
;;; component is optional, so a missing file is only a warning there. The
;;; last form of this file turns it into IUP-LIBRARY-NOT-FOUND with the same
;;; search LOAD-IUP-LIBRARY runs. The library is always opened by an absolute
;;; path, never through the system search path.

(defvar *loaded-library* nil
  "The library file LOAD-IUP-LIBRARY loaded, when the ASDF component loaded none.")

(defun iup-platform ()
  "The overlay pair of this image, such as \"windows-amd64\"."
  (asdf-native:host-pair))

(defun iup-overlay ()
  "The overlay directory of this platform, relative to the system: \"lib/<pair>/\"."
  (format nil "lib/~A/" (iup-platform)))

(defun iup-library-path ()
  "The IUP library file that is loaded, or NIL."
  (or (asdf-native:library-loaded-path "cl-stack-iup" "iup")
      *loaded-library*))

(defun search-directories (directory)
  "DIRECTORY alone when given, else the three places of the contract in order."
  (if directory
      (list (uiop:ensure-directory-pathname directory))
      (let ((root (asdf:system-source-directory "cl-stack-iup"))
            (override (uiop:getenvp "CL_STACK_IUP_NATIVE")))
        (append (and override (list (uiop:ensure-directory-pathname override)))
                (list (merge-pathnames "native/" root)
                      (merge-pathnames (iup-overlay) root))))))

(defun find-iup-library (directory)
  "The first library file that exists, or NIL; and every pathname looked for."
  (let ((tried (loop for place in (search-directories directory)
                     append (loop for name in (asdf-native:file-name-variants
                                               "iup" :versions '("4"))
                                  collect (merge-pathnames name place)))))
    (values (find-if #'uiop:file-exists-p tried) tried)))

(defun open-library (file)
  "Make FILE the loaded IUP library and return the loaded pathname. The file
that is loaded is not opened again. A file the linker refuses is CFFI's
LOAD-FOREIGN-LIBRARY-ERROR, with the linker's message."
  (let ((path (truename file))
        (loaded (iup-library-path)))
    (cond ((null loaded)
           (cffi:load-foreign-library path)
           (setf *loaded-library* path))
          ((uiop:pathname-equal path (truename loaded))
           loaded)
          (t
           (error 'iup-library-already-loaded :loaded loaded :requested path)))))

(defun load-iup-library (&key directory)
  "Load the IUP library and return its pathname. With no DIRECTORY the search
is $CL_STACK_IUP_NATIVE, native/, lib/<pair>/ of the system; with one, only
there. No file: IUP-LIBRARY-NOT-FOUND, with the restarts USE-VALUE (a library
file to load), RETRY (search again) and CONTINUE (return NIL)."
  (loop
    (multiple-value-bind (found tried) (find-iup-library directory)
      (when found
        (return (open-library found)))
      (restart-case
          (error 'iup-library-not-found :platform (iup-platform)
                                        :overlay (iup-overlay)
                                        :tried tried)
        (use-value (file)
          :report "Load a library file you name."
          :interactive (lambda ()
                         (format *query-io* "~&IUP library file: ")
                         (finish-output *query-io*)
                         (list (pathname (read-line *query-io*))))
          (return (open-library file)))
        (retry ()
          :report "Search for the IUP library again.")
        (continue ()
          :report "Go on without the IUP library."
          (return nil))))))

;; At ASDF load: the component found no library, so search as LOAD-IUP-LIBRARY
;; does and signal what it signals.
(unless (iup-library-path)
  (load-iup-library))
