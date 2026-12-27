(in-package #:cl-stack-iup/tests)

;;; Trays on a D-Bus session bus (patches/0006). The test runs in a second Lisp under
;;; dbus-run-session, that is on a bus of its own: never on the bus of the person who runs the
;;; suite, and a process that aborts is a failure to report, not the end of the suite.

;;; --- in the second Lisp ---

(defvar *tray-clicks* 0)

(cffi:defcallback destroy-clicked-tray :int
    ((tray :pointer) (button :int) (pressed :int) (double-click :int))
  (declare (ignore button pressed double-click))
  (incf *tray-clicks*)
  (ffi:iup-destroy tray)
  +callback-default+)

(defun step-until (predicate)
  "Turn IUP's loop until PREDICATE is true or five seconds are over."
  (loop repeat 500
        until (funcall predicate)
        do (ffi:iup-loop-step)
           (sleep 0.01)))

(defun ask-bus (&rest arguments)
  "What dbus-send prints for ARGUMENTS. IUP's loop turns meanwhile, as this process may be the
one that has to answer."
  (let ((process (uiop:launch-program
                  (list* "dbus-send" "--session" "--print-reply" "--reply-timeout=4000" arguments)
                  :output :stream :error-output nil)))
    (step-until (lambda () (not (uiop:process-alive-p process))))
    (prog1 (uiop:slurp-stream-string (uiop:process-info-output process))
      (uiop:close-streams process)
      (uiop:wait-process process))))

(defun bus-names (prefix)
  "The names on the bus that start with PREFIX."
  (loop for line in (uiop:split-string
                     (ask-bus "--dest=org.freedesktop.DBus" "/org/freedesktop/DBus"
                              "org.freedesktop.DBus.ListNames")
                     :separator '(#\Newline))
        for start = (search (format nil "\"~A" prefix) line)
        when start
          collect (subseq line (1+ start) (position #\" line :from-end t))))

(defun tray-names ()
  (bus-names "org.kde.StatusNotifierItem-"))

(defun tray-tip (name)
  "Which of the two trays answers for NAME."
  (let ((answer (ask-bus (format nil "--dest=~A" name) "/StatusNotifierItem"
                         "org.freedesktop.DBus.Properties.Get"
                         "string:org.kde.StatusNotifierItem" "string:ToolTip")))
    (find-if (lambda (tip) (search (format nil "\"~A\"" tip) answer)) '("first" "second"))))

(defun open-file-count ()
  "How many files this process has open."
  (parse-integer (uiop:run-program "ls /proc/$PPID/fd | wc -l" :output :string)))

(defun tray-pair ()
  (loop for tip in '("first" "second")
        collect (create "tray" "TIP" tip "VISIBLE" "YES")))

(defun report (key value)
  (format t "~&TRAY ~S~%" (list key value))
  (finish-output))

(defun tray-session ()
  "Make and destroy trays, and print what a client on the bus sees of them."
  (call-in-iup
   (lambda ()
     (ffi:iup-set-str-global "SINGLEINSTANCE" "cl-stack-iup-tray-test")
     (let ((trays (tray-pair)))
       (report :tips (sort (remove nil (mapcar #'tray-tip (tray-names))) #'string<))
       (ffi:iup-destroy (first trays))
       (report :left (mapcar #'tray-tip (tray-names)))
       (ffi:iup-destroy (second trays))
       (report :after (tray-names)))
     (let ((files (open-file-count)))
       (loop repeat 3
             do (mapc #'ffi:iup-destroy (tray-pair)))
       (loop repeat 3
             for tray = (create "tray" "TIP" "first" "VISIBLE" "YES")
             do (ffi:iup-set-callback tray "TRAYCLICK_CB" (cffi:callback destroy-clicked-tray))
                (ask-bus (format nil "--dest=~A" (first (tray-names))) "/StatusNotifierItem"
                         "org.kde.StatusNotifierItem.Activate" "int32:0" "int32:0"))
       (step-until (lambda () (= *tray-clicks* 3)))
       (loop repeat 20 do (ffi:iup-loop-step) (sleep 0.01))
       (report :clicks *tray-clicks*)
       (report :more-open-files (- (open-file-count) files)))
     (report :shared-connection-names (length (bus-names "org.iup.si.cl-stack-iup-tray-test")))))
  (report :done t))

;;; --- in the Lisp of the suite ---

(defun found-program-p (name)
  (zerop (nth-value 2 (uiop:run-program (list "which" name) :ignore-error-status t))))

(defun no-tray-bus-reason ()
  "Why the tray test cannot run here, or NIL."
  (cond ((not (and (uiop:os-unix-p) (not (uiop:os-macosx-p)))) "trays use D-Bus on Linux only")
        ((not (member :sbcl *features*)) "the second Lisp is started for SBCL only")
        ((notevery #'found-program-p '("dbus-run-session" "dbus-send"))
         "dbus-run-session or dbus-send is not installed")))

(defun second-lisp-registry ()
  "A source registry with the systems this Lisp has loaded, from where it has them."
  `(:source-registry
    ,@(loop for directory in (remove-duplicates
                              (loop for name in (asdf:already-loaded-systems)
                                    for directory = (asdf:system-source-directory name)
                                    when directory collect (uiop:native-namestring directory))
                              :test #'equal)
            collect `(:directory ,directory))
    :inherit-configuration))

(defun run-tray-session ()
  "TRAY-SESSION in a second Lisp on a new session bus. -> its reports, all output, exit code."
  (uiop:with-temporary-file (:stream script :pathname file :type "lisp")
    (with-standard-io-syntax
        (format script "~S~%~S~%~S~%~S~%"
                '(require "asdf")
                `(funcall (intern "INITIALIZE-SOURCE-REGISTRY" "ASDF") ',(second-lisp-registry))
                '(funcall (intern "LOAD-SYSTEM" "ASDF") "cl-stack-iup/tests")
                '(funcall (intern "TRAY-SESSION" "CL-STACK-IUP/TESTS"))))
    :close-stream
    (multiple-value-bind (output error-output code)
        (uiop:run-program
         (list "dbus-run-session" "--" "timeout" "280"
               #+sbcl (namestring sb-ext:*runtime-pathname*) "--core" #+sbcl (namestring sb-ext:*core-pathname*)
               "--non-interactive" "--no-sysinit" "--no-userinit"
               "--load" (uiop:native-namestring file))
         :output :string :error-output :output :ignore-error-status t)
      (declare (ignore error-output))
      (values (loop for line in (uiop:split-string output :separator '(#\Newline))
                    when (prefix-p "TRAY (" line)
                      collect (with-standard-io-syntax
                                  (let ((*read-eval* nil)) (read-from-string line t nil :start 5))))
              output code))))

(deftest trays-on-a-session-bus
  (let ((reason (no-tray-bus-reason)))
    (if reason
        (skip reason)
        (multiple-value-bind (reports output code) (run-tray-session)
          (flet ((seen (key) (second (assoc key reports))))
            (unless (ok (eql 0 code) "the process with the trays ends normally")
              (format t "~&~A~%" (subseq output (max 0 (- (length output) 3000)))))
            (ok (seen :done) "and gets to its end")
            (ok (equal '("first" "second") (seen :tips)) "each of two trays answers for itself")
            (ok (equal '("second") (seen :left)) "the second still answers when the first is gone")
            (ok (and (assoc :after reports) (null (seen :after))) "no name is left behind")
            (ok (eql 3 (seen :clicks)) "a tray can be destroyed by its own click")
            (ok (eql 0 (seen :more-open-files)) "no connection is left open")
            (ok (eql 1 (seen :shared-connection-names))
                "another user of the shared connection keeps it"))))))
