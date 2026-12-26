# cl-stack-iup

[IUP](https://github.com/gen2brain/iup-go) 4 native libraries (Win32, Cocoa, GTK 3) built from source as
[cl-repository](https://github.com/egao1980/cl-repository) platform overlays, and a CFFI binding
generated from the IUP headers. It is the native layer under `ui-backend-iup`, the IUP backend of
`ui-protocol` (slice U2 of [ui.md](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md)).
Applications do not call it: they use `ui-protocol`. It is for people who write or debug a UI backend.

| | |
|--|--|
| ASDF | `cl-stack-iup` (and `cl-stack-iup/generator`, a development tool) |
| GHCR | `ghcr.io/egao1980/cl-systems/cl-stack-iup:4.0.0.3` |
| Version | `4.0.0.3`: IUP 4.0.0 plus the package revision |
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
  per fixed-arity `IUP_API` prototype of `iup.h` (225 of 247), one constant per integer macro and
  anonymous enum member (`+iup-close+`, `+iupaf-readonly+`), `(iup-bindings)` (an alist of C name and
  symbol in header order) and `(iup-header-version)`.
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

After a pin change, replace the headers under `vendor/iup/include/` (unmodified, with `COPYRIGHT` and
`ORIGIN`), then:

```lisp
(asdf:load-system "cl-stack-iup/generator")
(cl-stack-iup.generator:write-bindings-file)   ; replaces src/bindings.lisp
```

Commit the headers and `src/bindings.lisp` together. A test fails when the committed file is not the
generator's output. The generator reads `iup.h` only, needs no compiler and no network, and skips a
prototype only when it has `...` in its parameters.

## Tests

```sh
cl-repo test
```

The GUI tests open IUP and map (never show) a dialog, so they need a display: Linux CI runs them
under Xvfb. With no display they fail on `iup-open-error`. They are never skipped.
