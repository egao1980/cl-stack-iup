(in-package #:cl-stack-iup/tests)

;;; IUP itself, through public names only. Each test opens IUP, works and closes
;;; it again on the thread that runs the suite, and destroys every handle it
;;; made. Dialogs are mapped (native windows exist) and never shown, so no test
;;; takes the focus. A display is required: Linux CI runs the suite under Xvfb.
;;; On macOS the suite must run on the initial thread (cl-repo test does).

(defun expected-driver ()
  (let ((platform (iup:iup-platform)))
    (cond ((prefix-p "windows-" platform) "Win32")
          ((prefix-p "darwin-" platform) "Cocoa")
          (t "GTK"))))

(deftest open-and-close
  (iup:call-with-iup-float-traps
   (lambda ()
     (ok (zerop (ffi:iup-is-opened)) "IUP is closed before the test")
     (unwind-protect
          (progn
            (ok (eq t (iup:open-iup)) "open-iup returns T when it opened IUP")
            (ok (= 1 (ffi:iup-is-opened)))
            (ok (null (iup:open-iup)) "and NIL when IUP was open already")
            (ok (equal "YES" (ffi:iup-get-global "UTF8MODE")) "open-iup turns UTF-8 strings on")
            (ok (equal (expected-driver) (ffi:iup-get-global "DRIVER"))
                "the driver is the platform's: Win32, Cocoa or GTK")
            (when (equal "GTK" (expected-driver))
              (ok (prefix-p "3." (ffi:iup-get-global "GTKVERSION")) "GTK 3 on Linux")))
       (ok (eq t (iup:close-iup)) "close-iup returns T when it closed IUP"))
     (ok (zerop (ffi:iup-is-opened)))
     (ok (null (iup:close-iup)) "and NIL when IUP was not open")
     (ok (eq t (iup:open-iup)) "IUP opens again after a close")
     (ok (eq t (iup:close-iup))))))

(deftest dialog-maps-and-attributes-read-back
  (call-in-iup
   (lambda ()
     (let* ((label (create "label" "TITLE" "Name"))
            (text (create "text"))
            (button (create "button" "TITLE" "OK"))
            (box (create "vbox"))
            (dialog (create "dialog" "TITLE" "cl-stack-iup test"))
            (button-attached t))
       (unwind-protect
            (progn
              (ok (notany #'cffi:null-pointer-p (list label text button box dialog))
                  "IupCreate returns a handle for label, text, button, vbox and dialog")
              (ok (cffi:pointer-eq box (ffi:iup-append box label)) "IupAppend returns the parent")
              (ffi:iup-append box text)
              (ffi:iup-append box button)
              (ok (cffi:pointer-eq dialog (ffi:iup-append dialog box)))
              (ok (= 3 (ffi:iup-get-child-count box)))
              (ok (= 1 (ffi:iup-get-child-count dialog)))
              (ok (cffi:pointer-eq text (ffi:iup-get-child box 1)))
              (ok (cffi:pointer-eq box (ffi:iup-get-parent text)))
              (ok (equal "text" (ffi:iup-get-class-name text)))
              (ok (cffi:null-pointer-p (iup:iup-attribute-pointer text "WID"))
                  "no native control before the map")
              (ok (eql 0 (ffi:iup-map dialog)) "IupMap returns IUP_NOERROR")
              (ok (not (cffi:null-pointer-p (iup:iup-attribute-pointer text "WID")))
                  "the text has a native control once mapped")
              (ok (equal "NO" (ffi:iup-get-attribute dialog "VISIBLE"))
                  "mapped, not shown: the test takes no focus")
              (ok (equal "Name" (ffi:iup-get-attribute label "TITLE")))
              (ok (equal "OK" (ffi:iup-get-attribute button "TITLE")))
              (ok (equal "cl-stack-iup test" (ffi:iup-get-attribute dialog "TITLE")))
              (set-attributes text "VALUE" "Привет, 日本語")
              (ok (equal "Привет, 日本語" (ffi:iup-get-attribute text "VALUE"))
                  "UTF-8 text round-trips through the native control")
              (set-attributes text "VALUE" "")
              (ok (member (ffi:iup-get-attribute text "VALUE") '(nil "") :test #'equal))
              (ok (equal "YES" (ffi:iup-get-attribute button "ACTIVE")))
              (set-attributes button "ACTIVE" "NO")
              (ok (equal "NO" (ffi:iup-get-attribute button "ACTIVE")))
              (ffi:iup-set-int box "GAP" 5)
              (ok (= 5 (ffi:iup-get-int box "GAP")))
              (ok (null (ffi:iup-get-attribute text "CL_STACK_IUP_NO_SUCH_ATTRIBUTE"))
                  "an unset attribute reads as NIL")
              (ffi:iup-detach button)
              (setf button-attached nil)
              (ok (= 2 (ffi:iup-get-child-count box)) "IupDetach removes the child")
              (ok (cffi:null-pointer-p (ffi:iup-get-parent button))))
         (unless button-attached
           (ffi:iup-destroy button))
         (ffi:iup-destroy dialog))))))

(deftest unmapped-table-leaves-nothing-behind
  ;; Cocoa queued the table's column auto-size for the next turn of the loop and
  ;; did not cancel it: the block then wrote through the unmapped table (a
  ;; memory fault at 0x38). patches/0002.
  (call-in-iup
   (lambda ()
     (let* ((table (create "table" "NUMCOL" "2" "NUMLIN" "1"))
            (dialog (create "dialog" "TITLE" "cl-stack-iup test")))
       (unwind-protect
            (progn
              (ffi:iup-append dialog table)
              (ok (eql 0 (ffi:iup-map dialog)))
              (ffi:iup-unmap dialog)
              (ok (cffi:null-pointer-p (iup:iup-attribute-pointer table "WID"))
                  "the table has no native control after IupUnmap")
              (ok (handler-case (progn (dotimes (i 5) (ffi:iup-loop-step)) t)
                    (error () nil))
                  "the loop runs what the table queued without touching it")
              (ok (eql 0 (ffi:iup-map dialog)) "and the table maps again")
              (ok (handler-case (progn (dotimes (i 5) (ffi:iup-loop-step)) t)
                    (error () nil))))
         (ffi:iup-destroy dialog))))))

(deftest tabs-move-to-another-parent
  ;; Cocoa kept each page's pointer to its released container; the next map sent
  ;; messages to those of the later pages (a memory fault, not every time).
  ;; patches/0004. Pages come and go, while the tabs are mapped and while not.
  (call-in-iup
   (lambda ()
     (let* ((tabs (create "tabs"))
            (boxes (list (create "vbox") (create "vbox")))
            (dialog (create "dialog" "TITLE" "cl-stack-iup test")))
       (labels ((count-is (count what)
                  (ok (eql count (ffi:iup-get-child-count tabs)) what))
                (add-page ()
                  (let ((page (create "vbox")))
                    (ffi:iup-append page (create "label" "TITLE" "page"))
                    (ffi:iup-append tabs page)
                    page))
                (drop-page (position)
                  (ffi:iup-destroy (ffi:iup-get-child tabs position)))
                (runs-p (function)
                  (handler-case (progn (funcall function) t)
                    (error () nil)))
                (move (box)
                  (ffi:iup-detach tabs)
                  (ffi:iup-append box tabs)
                  (ffi:iup-map tabs)))
         (unwind-protect
              (let ((outer (create "vbox")))
                (dolist (box boxes) (ffi:iup-append outer box))
                (ffi:iup-append dialog outer)
                (dotimes (i 3) (add-page))
                (ffi:iup-append (first boxes) tabs)
                (ok (eql 0 (ffi:iup-map dialog)))
                (ok (runs-p (lambda () (move (second boxes)))) "moved")
                (ok (runs-p (lambda () (ffi:iup-map (add-page)))) "a page added while mapped")
                (count-is 4 "four pages")
                (ok (runs-p (lambda () (move (first boxes)))) "moved back")
                (ok (runs-p (lambda () (drop-page 1))) "a page removed while mapped")
                (count-is 3 "three pages")
                  (ok (runs-p (lambda ()
                                (dotimes (i 6)
                                  (move (nth (mod i 2) boxes)))))
                      "moved to and fro")
                (ok (runs-p (lambda ()
                              (ffi:iup-detach tabs)
                              (drop-page 0)
                              (add-page)
                              (add-page)
                              (ffi:iup-append (second boxes) tabs)
                              (ffi:iup-map tabs)))
                    "moved, with pages removed and added while it is in no parent")
                (count-is 4 "four pages")
                (ok (runs-p (lambda ()
                              (set-attributes tabs "VALUEPOS" "3")
                              (dotimes (i 5) (ffi:iup-loop-step)))))
                (ok (equal "3" (ffi:iup-get-attribute tabs "VALUEPOS")) "the last page can be chosen"))
           (ffi:iup-destroy dialog)))))))

(deftest set-focus-does-not-show-a-mapped-dialog
  ;; Cocoa's IupSetFocus ordered the window front, so a dialog that was mapped
  ;; and never shown appeared (and got RESIZE_CB and FOCUS_CB). patches/0003.
  (call-in-iup
   (lambda ()
     (let* ((text (create "text"))
            (dialog (create "dialog" "TITLE" "cl-stack-iup test")))
       (unwind-protect
            (progn
              (ffi:iup-append dialog text)
              (ok (eql 0 (ffi:iup-map dialog)))
              (ffi:iup-set-focus text)
              (dotimes (i 5) (ffi:iup-loop-step))
              (ok (equal "NO" (ffi:iup-get-attribute dialog "VISIBLE"))
                  "mapped, focused, still not shown"))
         (ffi:iup-destroy dialog))))))

(deftest tree-marks-add-up-in-multiple-mode
  ;; On Cocoa each new mark took the place of the ones before. patches/0007.
  (call-in-iup
   (lambda ()
     (let* ((tree (create "tree"))
            (dialog (create "dialog" "TITLE" "cl-stack-iup test")))
       (flet ((marks ()
                (loop for id below 4
                      when (equal "YES" (ffi:iup-get-attribute tree (format nil "MARKED~D" id)))
                        collect id)))
         (unwind-protect
              (progn
                (ffi:iup-append dialog tree)
                (ok (eql 0 (ffi:iup-map dialog)))
                (set-attributes tree "ADDBRANCH-1" "root" "ADDLEAF0" "a" "ADDLEAF1" "b" "ADDLEAF2" "c"
                                "STATE0" "EXPANDED" "MARKMODE" "MULTIPLE")
                (dotimes (id 4)
                  (set-attributes tree (format nil "MARKED~D" id) "NO"))
                (ok (null (marks)))
                (set-attributes tree "MARKED3" "YES" "MARKED1" "YES")
                (ok (equal '(1 3) (marks)) "both stay marked")
                (set-attributes tree "MARKED3" "NO")
                (ok (equal '(1) (marks)))
                (when (equal "Cocoa" (expected-driver))
                  ;; what the patch must leave alone; GTK keeps the old mark here
                  (set-attributes tree "MARKMODE" "SINGLE" "MARKED2" "YES")
                  (ok (equal '(2) (marks)) "in single mode a new mark takes the old one's place")))
           (ffi:iup-destroy dialog)))))))

(deftest array-constructor-takes-a-handle-array
  (call-in-iup
   (lambda ()
     (let* ((one (create "label" "TITLE" "a"))
            (two (create "label" "TITLE" "b"))
            (box (iup:call-with-handle-array (list one two) #'ffi:iup-vboxv)))
       (unwind-protect
            (progn
              (ok (not (cffi:null-pointer-p box)))
              (ok (equal "vbox" (ffi:iup-get-class-name box)))
              (ok (= 2 (ffi:iup-get-child-count box)))
              (ok (cffi:pointer-eq one (ffi:iup-get-child box 0)))
              (ok (cffi:pointer-eq two (ffi:iup-get-child box 1)))
              (ok (equal '(:a :b)
                         (multiple-value-list
                          (iup:call-with-handle-array '() (lambda (array)
                                                            (declare (ignore array))
                                                            (values :a :b)))))
                  "call-with-handle-array returns the function's values"))
         (ffi:iup-destroy box))))))

(deftest canvas-draws-and-is-read-back
  (call-in-iup
   (lambda ()
     (let* ((canvas (create "canvas" "RASTERSIZE" "120x80" "BORDER" "NO" "SCROLLBAR" "NO"))
            (dialog (create "dialog")))
       (ffi:iup-append dialog canvas)
       (unwind-protect
            (progn
              (ok (eql 0 (ffi:iup-map dialog)))
              ;; GTK gives a widget its size when its window is shown: a canvas that
              ;; was only mapped is 1x1 there. Win32 and Cocoa need no window on screen.
              (when (equal "GTK" (expected-driver))
                (ffi:iup-show dialog)
                (loop repeat 100
                      until (equal '(120 80) (size-attribute canvas "DRAWSIZE"))
                      do (ffi:iup-flush)
                         (sleep 0.02)))
              (ffi:iup-draw-begin canvas)
              (cffi:with-foreign-objects ((width :int) (height :int) (ascent :int) (descent :int)
                                          (line :int))
                (ffi:iup-draw-get-size canvas width height)
                (ok (and (<= 120 (cffi:mem-ref width :int)) (<= 80 (cffi:mem-ref height :int)))
                    "the canvas has its size")
                (set-attributes canvas "DRAWSTYLE" "FILL" "DRAWCOLOR" "255 255 255")
                (ffi:iup-draw-rectangle canvas 0 0 119 79)
                (set-attributes canvas "DRAWCOLOR" "200 30 40")
                (ffi:iup-draw-rectangle canvas 10 10 60 40)
                (ffi:iup-draw-get-text-size canvas "Wide text" -1 width height)
                (let ((wide (cffi:mem-ref width :int)))
                  (ok (and (plusp wide) (plusp (cffi:mem-ref height :int))) "text has a size")
                  (ffi:iup-draw-get-text-size canvas "W" -1 width height)
                  (ok (< 0 (cffi:mem-ref width :int) wide)))
                (ffi:iup-draw-get-text-metrics canvas ascent descent line)
                (ok (plusp (cffi:mem-ref ascent :int)))
                (ok (<= (cffi:mem-ref ascent :int) (cffi:mem-ref line :int)))
                (set-attributes canvas "DRAWCOLOR" "0 0 0")
                (ffi:iup-draw-text canvas "MMM" -1 10 50 0 0))
              (let ((image (ffi:iup-draw-get-image canvas)))
                (ffi:iup-draw-end canvas)
                (ok (not (cffi:null-pointer-p image)) "IupDrawGetImage gives a picture")
                (unwind-protect
                     (progn
                       (ok (equal '(200 30 40) (image-pixel image 30 25)) "the rectangle")
                       (ok (equal '(255 255 255) (image-pixel image 100 25)) "beside it")
                       (ok (loop for x from 10 below 60
                                 thereis (loop for y from 50 below 78
                                               thereis (> 128 (first (image-pixel image x y)))))
                           "the text left dark pixels"))
                  (ffi:iup-destroy image))))
         (ffi:iup-destroy dialog))))))

(defun window-pixel (handle x y)
  "The (R G B) that the window of HANDLE holds at X, Y, or NIL (Windows)."
  (flet ((call (name) (cffi:foreign-symbol-pointer name)))
    (let* ((window (iup:iup-attribute-pointer handle "WID"))
           (dc (cffi:foreign-funcall-pointer (call "GetDC") () :pointer window :pointer))
           (color (cffi:foreign-funcall-pointer (call "GetPixel") ()
                                                :pointer dc :int x :int y :uint32)))
      (cffi:foreign-funcall-pointer (call "ReleaseDC") () :pointer window :pointer dc :int)
      (unless (= color #xFFFFFFFF)
        (loop for shift in '(0 -8 -16) collect (logand #xFF (ash color shift)))))))

(deftest canvas-paints-its-window
  ;; Direct2D presents nothing on a desktop that is not displayed (patches/0009).
  (if (not (equal "windows-amd64" (iup:iup-platform)))
      (skip "reads the pixels of a Win32 window")
      (call-in-iup
       (lambda ()
         (cffi:load-foreign-library "user32.dll")
         (cffi:load-foreign-library "gdi32.dll")
         (let* ((canvas (create "separator" "STYLE" "FILL" "RASTERSIZE" "100x40" "COLOR" "200 30 40"))
                (box (create "vbox"))
                (dialog (create "dialog" "RASTERSIZE" "200x120" "SHOWNOACTIVATE" "YES")))
           (ffi:iup-append box canvas)
           (ffi:iup-append dialog box)
           (unwind-protect
                (flet ((painted (color)
                         (loop repeat 50
                               do (ffi:iup-flush)
                               thereis (equal color (window-pixel canvas 10 10))
                               do (sleep 0.02))))
                  (ffi:iup-show dialog)
                  (ok (painted '(200 30 40)) "the first paint is in the window")
                  (set-attributes canvas "COLOR" "20 120 60")
                  (ffi:iup-update canvas)
                  (ok (painted '(20 120 60)) "and the next one"))
             (ffi:iup-destroy dialog)))))))

(deftest-parametrize multiline-text-is-as-high-as-its-own-font
    ((font) ("Helvetica, 10") ("Helvetica, 24") ("Courier, 10") ("Courier, 30"))
  (call-in-iup
   (lambda ()
     (let* ((five (create "multiline" "FONT" font "VISIBLELINES" "5"))
            (ten (create "multiline" "FONT" font "VISIBLELINES" "10"))
            (box (create "vbox"))
            (dialog (create "dialog")))
       (ffi:iup-append box five)
       (ffi:iup-append box ten)
       (ffi:iup-append dialog box)
       (unwind-protect
            (progn
              (ffi:iup-map dialog)
              (let ((line (second (size-attribute five "CHARSIZE")))
                    (added (- (second (size-attribute ten "NATURALSIZE"))
                              (second (size-attribute five "NATURALSIZE")))))
                (ok (<= (abs (- added (* 5 line))) 5)
                    (format nil "~A: 5 more lines of ~D pixels add ~D" font line added))))
         (ffi:iup-destroy dialog))))))

(deftest callback-is-called-with-its-handle
  (call-in-iup
   (lambda ()
     (setf *messages* '() *timed-out* nil)
     (let ((one (ffi:iup-create "user"))
           (two (ffi:iup-create "user"))
           (timer (make-watchdog 10000)))
       (unwind-protect
            (progn
              (ok (cffi:null-pointer-p
                   (ffi:iup-set-callback one "POSTMESSAGE_CB" (cffi:callback record-message)))
                  "IupSetCallback returns the previous callback: none")
              (ffi:iup-set-callback two "POSTMESSAGE_CB" (cffi:callback record-message))
              (ok (cffi:pointer-eq (cffi:callback record-message)
                                   (ffi:iup-get-callback two "POSTMESSAGE_CB")))
              (ffi:iup-post-message two "second" 7 1.5d0 (cffi:null-pointer))
              (ffi:iup-main-loop)
              (ok (not *timed-out*) "the callback's IUP_CLOSE ended the loop, not the watchdog")
              (ok (= 1 (length *messages*)) "one message, one call")
              (destructuring-bind (&optional address text number real data thread) (first *messages*)
                (ok (eql (cffi:pointer-address two) address)
                    "the callback gets the handle the message was posted to")
                (ok (equal "second" text))
                (ok (eql 7 number))
                (ok (eql 1.5d0 real))
                (ok (eql 0 data))
                (ok (eq (bordeaux-threads:current-thread) thread))))
         (ffi:iup-destroy timer)
         (ffi:iup-destroy one)
         (ffi:iup-destroy two))))))

(deftest wake-from-another-thread
  (call-in-iup
   (lambda ()
     (setf *messages* '() *timed-out* nil)
     (let* ((ui-thread (bordeaux-threads:current-thread))
            (target (ffi:iup-create "user"))
            (timer (make-watchdog 10000))
            (started (get-internal-real-time))
            (poster nil))
       (unwind-protect
            (progn
              (ffi:iup-set-callback target "POSTMESSAGE_CB" (cffi:callback record-message))
              (setf poster
                    (bordeaux-threads:make-thread
                     (lambda ()
                       (sleep 0.3)
                       (ffi:iup-post-message target "wake" 42 2.5d0 (cffi:make-pointer 99)))
                     :name "cl-stack-iup-test-poster"))
              ;; Blocks in the toolkit until the other thread's message arrives.
              (ffi:iup-main-loop)
              (bordeaux-threads:join-thread poster)
              (ok (not *timed-out*) "the posted message woke the loop, not the watchdog")
              (ok (>= (- (get-internal-real-time) started)
                      (* 0.2 internal-time-units-per-second))
                  "the loop was blocked until the message came")
              (ok (= 1 (length *messages*)))
              (destructuring-bind (&optional address text number real data thread) (first *messages*)
                (ok (eql (cffi:pointer-address target) address))
                (ok (equal "wake" text))
                (ok (eql 42 number))
                (ok (eql 2.5d0 real))
                (ok (eql 99 data))
                (ok (eq ui-thread thread) "POSTMESSAGE_CB ran on the thread that runs the loop")
                (ok (not (eq poster thread)))))
         (ffi:iup-destroy timer)
         (ffi:iup-destroy target))))))
