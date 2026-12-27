# cl-stack-iup

[IUP](https://github.com/gen2brain/iup-go) 4 native libraries (Win32, Cocoa, GTK 3) built from source as
[cl-repository](https://github.com/egao1980/cl-repository) platform overlays, and a CFFI binding
generated from the IUP headers. It is the native layer under `ui-backend-iup`, the IUP backend of
`ui-protocol` (slice U2 of [ui.md](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md)).
Applications do not call it: they use `ui-protocol`. It is for people who write or debug a UI backend.

| | |
|--|--|
| ASDF | `cl-stack-iup` (and `cl-stack-iup/generator`, a development tool) |
| GHCR | `ghcr.io/egao1980/cl-systems/cl-stack-iup:4.0.0.8` |
| Version | `4.0.0.8`: IUP 4.0.0 plus the package revision |
| Tracks | [egao1980/cl-stack#1097](https://github.com/egao1980/cl-stack/issues/1097) |

## Licence and source

The Lisp code is MIT, Copyright (c) 2026 Nikolai Matiushev ([LICENSE](LICENSE)).

IUP is MIT: Copyright (C) 1994-2025 Tecgraf/PUC-Rio. Copyright (C) 2022-2026 gen2brain.
([NOTICE](NOTICE), [vendor/iup/COPYRIGHT](vendor/iup/COPYRIGHT)).

| | |
|--|--|
| Repository | [gen2brain/iup-go](https://github.com/gen2brain/iup-go) |
| Tag | `iup/v0.40.0` |
| Commit | `a03fb31e19da965695760da8c3fdab20c9bab319` |
| Directory | `iup/external` |
| IUP version | 4.0.0 (`iup/external/VERSION`) |

The build scripts fetch that commit with git and build it with CMake. The prebuilt binaries in
`iup/libs/` of that repository are never fetched, used or run.

The libraries here are an altered IUP: the source is built with the patches in `patches/` applied
(same MIT licence). Report a fault here first, not to the authors of IUP.

- `0001-gtk-set-log-writer-once.patch`: the GTK driver set GLib's log writer on every `IupOpen`,
  and GLib aborts the process the second time, so IUP could not be opened again after `IupClose`.
- `0002-cocoa-table-autosize-ticket.patch`: the Cocoa table queued its column auto-size on the main
  dispatch queue and never cancelled it, so a table unmapped or destroyed before the loop ran was
  written through later (a memory fault at 0x38).
- `0003-cocoa-setfocus-keeps-hidden-window-hidden.patch`: the Cocoa `IupSetFocus` ordered the
  window front, which showed a dialog that was mapped and never shown.
- `0004-cocoa-tabs-remap-stale-containers.patch`: the Cocoa tabs kept each page's pointer to its
  container after an unmap had released it, so tabs with two pages or more faulted when they were
  mapped again, as when they move to another parent.
- `0005-gtk-multiline-line-height-of-own-font.patch`: the GTK driver gave a multiline text the line
  height of the theme's font, so one with a larger `FONT` was too low for its `VISIBLELINES`. In the
  theme's own font nothing changes.
- `0006-gtk-tray-connection-of-its-own.patch`: a tray on Linux closed the session bus connection that
  the whole process shares, which libdbus answers with an abort. Each tray now has a connection of its
  own, so a second tray works too, and a tray destroyed in its own callback is freed.
- `0007-cocoa-tree-marks-add-up.patch`: with `MARKMODE=MULTIPLE` each node marked with `MARKED` on
  Cocoa took the place of the ones before, so a program could not mark two.
- `0008-win-switch-keeps-its-value.patch`: on Windows a toggle with `SWITCH=YES` is an owner-drawn button,
  which keeps no check state, so `VALUE` always read `OFF`, `VALUE=OFF` did not move the thumb back and
  every press of the space bar turned the switch on. The switch now keeps its state itself. A double click
  is two changes, and `VALUE=NOTDEF` is `OFF`, as on GTK.
- `0009-win-canvas-paints-while-not-displayed.patch`: on Windows Direct2D shows nothing while the desktop
  of the window is not displayed (another desktop, by Microsoft's description also a locked session), and
  reports success. A canvas, the bar of a split included, kept its old pixels. The finished picture is now
  copied to the window with GDI in that case.

## What is built

The core `iup` library only (no `iupctrl`, `iupgl`, `iupweb`, `iupplot`, `iupmedia`), shared, Release.

| Overlay | Driver | File | Runner | Needs on the machine |
|---------|--------|------|--------|----------------------|
| `windows-amd64` | Win32 | `iup.dll` (static C runtime) | `windows-latest` | nothing: system DLLs only |
| `darwin-arm64` | Cocoa | `libiup.4.dylib` | `macos-latest` | system frameworks |
| `linux-amd64` | GTK 3 | `libiup.so.4` | `ubuntu-latest` | GTK 3 (`libgtk-3-0`) and a display |
| `linux-arm64` | GTK 3 | `libiup.so.4` | `ubuntu-24.04-arm` | GTK 3 (`libgtk-3-0`) and a display |

GTK 3 is not bundled. There is no `darwin-amd64` overlay.

## Loading

```lisp
(asdf:load-system "cl-stack-iup")
```

This loads the library by absolute path and checks its version (`IupVersion`) against the header the
bindings were generated from. There is no `load-*` or `ensure-*` call to make. The search order is
`$CL_STACK_IUP_NATIVE`, `native/` (the installed overlay), `lib/<os>-<arch>/` (a checkout). `PATH`,
`LD_LIBRARY_PATH` and the system's own IUP are never used.

With no library the load ends in the error `cl-stack-iup:iup-library-not-found`. Its report names
the platform, the overlay and the files tried. Its restarts are `use-value` (a library file to load),
`cl-stack-iup:retry` (search again) and `continue` (go on without the library).

## Two packages

- `cl-stack-iup.ffi` is generated (`src/bindings.lisp`) and never edited by hand. It has one function
  per fixed-arity `IUP_API` prototype of `iup.h` (225 of 247) and `iupdraw.h` (all 65), one constant
  per integer macro, key code of `iupkey.h` and anonymous enum member (`+iup-close+`, `+k-esc+`,
  `+iupaf-readonly+`), `(iup-bindings)` (an alist of C name and symbol in header order) and
  `(iup-header-version)`.
  - Names: `IupSetStrAttribute` is `iup-set-str-attribute`, `IupSetRGBId2` is `iup-set-rgb-id2`,
    `IupVboxv` is `iup-vboxv`.
  - C variadic functions (`IupVbox`, `IupSetfAttribute`, 22 in all) are not bound. Use the array
    forms (`iup-vboxv`, `iup-hboxv`, `iup-createv`, `iup-grid-boxv`) with `with-handle-array`.
  - Types: a `const char*` parameter is `:string`; a `char*` result is `:string` (NULL reads as NIL;
    IUP owns the memory); every other pointer and callback type is `:pointer`. To pass NULL for a
    string, pass `(cffi:null-pointer)`.
  - IUP keeps the `value` pointer of `iup-set-attribute`, `iup-set-attribute-id`,
    `iup-set-attribute-id2` and `iup-set-global`, and `str` of `iup-set-language-string`: these take
    a `:pointer`. Strings go through the copying `iup-set-str-attribute` family.
  - A callback is a `cffi:defcallback` passed to `iup-set-callback`. The binding keeps no registry.
- `cl-stack-iup` is written by hand:

| Name | Does |
|------|------|
| `(iup-platform)` | the overlay pair of this image, such as `"windows-amd64"` |
| `(iup-library-path)` | the library file that was loaded, or NIL |
| `(load-iup-library &key directory)` | loads the library and returns its path; with `directory`, looks only there |
| `(check-iup-version &optional expected)` | the library's version when it equals `expected`, else `iup-version-mismatch` (restart `continue`) |
| `(open-iup)`, `(close-iup)` | `IupOpen` (then `UTF8MODE` and `UTF8MODE_FILE` = `YES`) and `IupClose`; T when they changed the state. `open-iup` signals `iup-open-error` when there is no display |
| `(with-iup-float-traps &body)`, `(call-with-iup-float-traps thunk)` | run with `:invalid :divide-by-zero :overflow :inexact` masked |
| `(with-handle-array (var handles) &body)`, `(call-with-handle-array handles function)` | a NULL-terminated `Ihandle*` array, freed on exit |
| `(iup-attribute-pointer handle name)` | `IupGetAttribute` for attributes that hold a pointer (`WID`) |

One image holds one IUP library: asking for a second, different file is an error.

```lisp
(cl-stack-iup:with-iup-float-traps
  (cl-stack-iup:open-iup)
  (unwind-protect
       (let ((label (cl-stack-iup.ffi:iup-create "label")))
         (cl-stack-iup.ffi:iup-set-str-attribute label "TITLE" "Hello")
         (prog1 (cl-stack-iup.ffi:iup-get-attribute label "TITLE")
           (cl-stack-iup.ffi:iup-destroy label)))
    (cl-stack-iup:close-iup)))
;; => "Hello"
```

## Key codes

The 490 `K_*` codes of `iupkey.h` are constants. The Lisp reader folds case and C does not, so the
names follow one rule:

| C | Lisp | |
|---|------|--|
| `K_a`, `K_F5`, `K_ESC`, `K_KP_0` | `+k-a+`, `+k-f5+`, `+k-esc+`, `+k-kp-0+` | the same name, `_` as `-` |
| `K_A`, `K_Ccedilla` | `+k-upper-a+`, `+k-upper-ccedilla+` | the upper-case one of two names that differ only in the case of their first letter |
| `K_sHOME`, `K_cA`, `K_mF4`, `K_yQ` | `+k-shift-home+`, `+k-ctrl-a+`, `+k-alt-f4+`, `+k-sys-q+` | the modifier (s, c, m, y) as a word: Sys is the Windows or Command key |

Why: nothing needs `|...|`, the common names stay short, and spelling the modifier out keeps `K_cR`
(Ctrl+R, `+k-ctrl-r+`) apart from `K_CR` (Return, `+k-cr+`). The generator stops when a new header has
two names that the rule cannot keep apart.

`+iup-xkey-shift+`, `+iup-xkey-ctrl+`, `+iup-xkey-alt+` and `+iup-xkey-sys+` are the bits of the
`iup_Xkey*` macros, and `+iup-xkey-base+` is the mask of the key without them:
`(logior +iup-xkey-ctrl+ +k-f5+)`, `(logtest +iup-xkey-alt+ code)`, `(logand +iup-xkey-base+ code)`.
The values are what a `K_ANY` callback gets in an `:int` parameter, so a code with Sys is negative.

## Drawing on a canvas

`iup-draw-*` draw on an IUP `canvas` (or `backgroundbox`). Draw in the canvas's `ACTION` callback,
between `iup-draw-begin` and `iup-draw-end`; `iup-update` asks for a new `ACTION`. The style is set with
attributes of the canvas:

| Attribute | Is |
|-----------|----|
| `DRAWCOLOR` | `"r g b"` or `"r g b a"` |
| `DRAWSTYLE` | `FILL`, `STROKE`, `STROKE_DASH`, ... |
| `DRAWLINEWIDTH` | pixels |
| `DRAWFONT` | the font of `iup-draw-text`, else the canvas's `FONT` |
| `DRAWTEXTALIGNMENT`, `DRAWTEXTWRAP`, `DRAWTEXTELLIPSIS`, `DRAWTEXTCLIP` | text in a box |
| `DRAWDRIVER` | what draws, read only: `D2D`, `GDI+`, `CAIRO`, `COCOA` |

```lisp
(cffi:defcallback paint :int ((canvas :pointer))
  (cl-stack-iup:with-iup-float-traps
    (iup-draw-begin canvas)
    (iup-set-str-attribute canvas "DRAWSTYLE" "FILL")
    (iup-set-str-attribute canvas "DRAWCOLOR" "200 30 40")
    (iup-draw-rectangle canvas 10 10 60 40)
    (iup-draw-end canvas))
  +iup-default+)
(iup-set-callback canvas "ACTION" (cffi:callback paint))
```

- `iup-draw-get-image`, before `iup-draw-end`, gives the picture as an `IupImageRGBA` that the caller
  destroys: `(iup-attribute-pointer image "WID")` points at its R, G, B, A bytes, `WIDTH` and `HEIGHT`
  are attributes. It is a null pointer when there is none.
- The tests draw on a canvas of a dialog that was mapped and never shown. Win32 can do that. On GTK
  a canvas has no size (it is 1x1) until its window is shown.

## Threading

- IUP belongs to one thread: the one that calls `open-iup`. Every other call comes from that thread,
  callbacks run on it, and `close-iup` ends it. On macOS it must be the initial thread. The binding
  does not check this.
- `iup-post-message` is the one call other threads may make. `POSTMESSAGE_CB` then runs on the UI
  thread inside `iup-main-loop`; a callback that returns `+iup-close+` ends the loop.
- Mask float traps around `iup-main-loop`, each call into IUP and each callback body
  (`with-iup-float-traps`). `open-iup` and `close-iup` mask their own. The generated functions are
  raw calls and mask nothing.

## Build the natives locally

Needs git, CMake, and a C and C++ compiler. Linux also needs `pkg-config` and `libgtk-3-dev`; macOS the
Xcode command line tools; Windows the Visual Studio Build Tools (Ninja is used when it is on `PATH`).

```bash
./scripts/build-iup.sh      # Linux, macOS  -> lib/<os>-<arch>/libiup.so.4 or libiup.4.dylib
```

```powershell
.\scripts\build-iup.ps1     # Windows       -> lib\windows-amd64\iup.dll
```

Both take `IUP_VERSION` (default `4.0.0`), `DEST_DIR` (where the library is staged) and `BUILD_DIR`
(the work directory, default `build/`). The pinned commit is in the scripts. They fail when the
checkout is not that commit or its `VERSION` is not `IUP_VERSION`.

## Re-run the generator

The generator reads `iup.h`, `iupkey.h` and `iupdraw.h`. After a pin change, replace the headers under `vendor/iup/include/` (unmodified, with `COPYRIGHT` and
`ORIGIN`), then:

```lisp
(asdf:load-system "cl-stack-iup/generator")
(cl-stack-iup.generator:write-bindings-file)   ; replaces src/bindings.lisp
```

Commit the headers and `src/bindings.lisp` together. A test fails when the committed file is not the
generator's output. The generator needs no compiler and no network, and skips a prototype only when it
has `...` in its parameters. The build scripts fail when the library lacks a function the headers declare.

## Tests

```sh
cl-repo test
```

The GUI tests open IUP and map a dialog, so they need a display: Linux CI runs them under Xvfb. No
window is shown, but for one on GTK. With no display they fail on `iup-open-error`. They are never skipped.

The tests of the Win32 switch are skipped on the other platforms.

The tray test runs in a second Lisp under `dbus-run-session`, on a bus of its own and never on yours.
It is skipped, with the reason, off Linux, on a Lisp other than SBCL, and where `dbus-run-session` or
`dbus-send` is missing.
