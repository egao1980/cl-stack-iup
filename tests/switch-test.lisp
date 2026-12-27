(in-package #:cl-stack-iup/tests)

;;; A toggle with SWITCH=YES on Windows (patches/0008): an owner-drawn button, which
;;; keeps no check state of its own. The dialog is mapped and never shown; the presses
;;; are the messages Windows sends for them.

(defvar *switch-log* '()
  "What the callbacks of the switch saw, newest first: (:action state) and (:changed VALUE).")

(cffi:defcallback switch-action :int ((switch :pointer) (state :int))
  (declare (ignore switch))
  (push (list :action state) *switch-log*)
  +callback-default+)

(cffi:defcallback switch-changed :int ((switch :pointer))
  (push (list :changed (ffi:iup-get-attribute switch "VALUE")) *switch-log*)
  +callback-default+)

(defun send-message (window message &optional (wparam 0) (lparam 0))
  "SendMessageW of user32, found when it is called: no other platform has it."
  (cffi:foreign-funcall-pointer (cffi:foreign-symbol-pointer "SendMessageW") ()
                                :pointer window :uint message
                                :size wparam :ssize lparam :ssize))

(defun press-switch (switch how)
  (let ((window (iup:iup-attribute-pointer switch "WID"))
        (inside (logior (ash 8 16) 8)))
    (flet ((button (message keys) (send-message window message keys inside)))
      (ecase how
        (:click (button #x201 1) (button #x202 0))
        (:double-click (button #x201 1) (button #x202 0) (button #x203 1) (button #x202 0))
        ;; what an assistive tool sends
        (:button-click (send-message window #xF5))
        (:space (send-message window #x100 #x20 #x00390001)
         (send-message window #x101 #x20 #xC0390001))))))

(defun call-with-switch (function &rest attributes)
  "Call FUNCTION with a mapped switch that had ATTRIBUTES before the map."
  (cffi:load-foreign-library "user32.dll")
  (call-in-iup
   (lambda ()
     (let ((switch (apply #'create "toggle" "SWITCH" "YES" attributes))
           (dialog (create "dialog" "TITLE" "cl-stack-iup test"))
           (*switch-log* '()))
       (unwind-protect
            (progn
              (ffi:iup-set-callback switch "ACTION" (cffi:callback switch-action))
              (ffi:iup-set-callback switch "VALUECHANGED_CB" (cffi:callback switch-changed))
              (ffi:iup-append dialog switch)
              (ok (eql 0 (ffi:iup-map dialog)))
              (funcall function switch))
         (ffi:iup-destroy dialog))))))

(defun switch-value (switch)
  (ffi:iup-get-attribute switch "VALUE"))

(defun off-windows ()
  "Why the tests of the Win32 switch do not run here, or NIL."
  (unless (equal "windows-amd64" (iup:iup-platform))
    "the switch of the Win32 driver"))

(deftest-parametrize a-switch-reads-its-value
    ((before after expected) :ids ("default" "on-before" "off-before" "on-after" "off-after"
                                   "toggle-on" "toggle-off" "two-states")
     (nil nil "OFF")
     ("ON" nil "ON")
     ("OFF" nil "OFF")
     (nil "ON" "ON")
     ("ON" "OFF" "OFF")
     (nil "TOGGLE" "ON")
     ("ON" "TOGGLE" "OFF")
     ("ON" "NOTDEF" "OFF"))
  (if (off-windows)
      (skip (off-windows))
      (apply #'call-with-switch
             (lambda (switch)
               (when after (set-attributes switch "VALUE" after))
               (ok (equal expected (switch-value switch)))
               (ok (null *switch-log*) "setting VALUE calls nothing back"))
             (when before (list "VALUE" before)))))

(deftest-parametrize a-pressed-switch
    ((how changes) :ids ("click" "space" "button-click" "double-click")
     (:click 1)
     (:space 1)
     (:button-click 1)
     (:double-click 2))
  (if (off-windows)
      (skip (off-windows))
      (call-with-switch
       (lambda (switch)
         (flet ((press-from (on)
                  ;; what the callbacks must see, one change after the other
                  (let ((states (loop repeat changes collect (setf on (not on)))))
                    (setf *switch-log* '())
                    (press-switch switch how)
                    (ok (equal (loop for state in states
                                     collect (list :action (if state 1 0))
                                     collect (list :changed (if state "ON" "OFF")))
                               (reverse *switch-log*))
                        "ACTION has the new state, and VALUE is it in VALUECHANGED_CB")
                    (ok (equal (if on "ON" "OFF") (switch-value switch)))
                    on)))
           (press-from (press-from nil))
           ;; a press starts from what the program has set
           (set-attributes switch "VALUE" "ON")
           (press-from t)
           (set-attributes switch "VALUE" "OFF")
           (press-from nil))))))
