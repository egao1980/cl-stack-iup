# cl-stack-iup

IUP 4 natives (Win32, Cocoa, GTK3) built from source, and a CFFI binding generated from the IUP headers, for cl-stack UI backends. Slice U2 of [ui.md](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md). Apps do not call it: they use `ui-protocol` with `ui-backend-iup`.

IUP is MIT-licensed (Tecgraf/PUC-Rio and gen2brain). The C sources come from [gen2brain/iup-go](https://github.com/gen2brain/iup-go), tag `iup/v0.40.0` (commit `a03fb31e19da965695760da8c3fdab20c9bab319`, IUP 4.0.0), directory `iup/external`.

Status: skeleton; the contract is being written.
