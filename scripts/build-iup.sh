#!/usr/bin/env bash
# Build the shared IUP core library from source into lib/<os>-<arch>/.
# Linux (GTK 3) and macOS arm64 (Cocoa). Windows: use build-iup.ps1.
# Usage: ./scripts/build-iup.sh
# Env: IUP_VERSION (default 4.0.0; must be the VERSION of the pinned commit),
#      DEST_DIR (where the library is staged; default lib/<os>-<arch>),
#      BUILD_DIR (work directory; default build)
# Needs: git, cmake, a C and a C++ compiler; Linux: pkg-config and the GTK 3
#        development files (libgtk-3-dev); macOS: Xcode command line tools.
set -euo pipefail

# The pin. IUP's C sources are iup/external of gen2brain/iup-go at this commit
# (tag iup/v0.40.0). The prebuilt binaries of iup/libs are never fetched.
IUP_REPOSITORY="https://github.com/gen2brain/iup-go"
IUP_COMMIT="a03fb31e19da965695760da8c3fdab20c9bab319"
IUP_SOURCE_PATH="iup/external"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IUP_VERSION="${IUP_VERSION:-4.0.0}"
JOBS="$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4)"

uname_s="$(uname -s)"
uname_m="$(uname -m)"
case "$uname_s" in
  Linux) os=linux; backend=gtk3 ;;
  Darwin) os=darwin; backend=cocoa ;;
  *) echo "unsupported OS: $uname_s (Windows: use build-iup.ps1)" >&2; exit 1 ;;
esac
case "$uname_m" in
  x86_64|amd64) arch=amd64 ;;
  aarch64|arm64) arch=arm64 ;;
  *) echo "unsupported arch: $uname_m" >&2; exit 1 ;;
esac
if [[ "$os" == "darwin" && "$arch" != "arm64" ]]; then
  echo "cl-stack-iup has no darwin-$arch overlay (darwin-arm64 only)" >&2
  exit 1
fi

WORK="${BUILD_DIR:-$ROOT/build}"
OUT="${DEST_DIR:-$ROOT/lib/${os}-${arch}}"
CHECKOUT="$WORK/iup-go"
BUILD="$WORK/iup-${IUP_VERSION}-${os}-${arch}"
SRC="$CHECKOUT/$IUP_SOURCE_PATH"

# Every function the vendored headers declare must be in $symbols (nm output),
# each name after the prefix $1.
check_exports() {
  local name missing=""
  while read -r name; do
    grep -q "$1$name\$" <<<"$symbols" || missing+=" $name"
  done < <(sed -nE 's/^IUP_API .*[ *](Iup[A-Za-z0-9]+) *\(.*/\1/p' \
             "$ROOT/vendor/iup/include/iup.h" "$ROOT/vendor/iup/include/iupdraw.h")
  if [[ -n "$missing" ]]; then
    echo "$staged does not export$missing" >&2
    exit 1
  fi
}

mkdir -p "$WORK" "$OUT"

# Fetch: one commit, sparse to iup/external, blobs on demand. Nothing of
# iup/libs is downloaded.
if [[ "$(git -C "$CHECKOUT" rev-parse HEAD 2>/dev/null || true)" != "$IUP_COMMIT" ]]; then
  echo "==> fetch $IUP_REPOSITORY at $IUP_COMMIT ($IUP_SOURCE_PATH)"
  rm -rf "$CHECKOUT"
  git init -q "$CHECKOUT"
  git -C "$CHECKOUT" remote add origin "$IUP_REPOSITORY"
  git -C "$CHECKOUT" config core.autocrlf false
  git -C "$CHECKOUT" sparse-checkout set --cone "$IUP_SOURCE_PATH"
  git -C "$CHECKOUT" fetch --depth 1 --filter=blob:none origin "$IUP_COMMIT"
  git -C "$CHECKOUT" checkout -q FETCH_HEAD
fi

head="$(git -C "$CHECKOUT" rev-parse HEAD)"
if [[ "$head" != "$IUP_COMMIT" ]]; then
  echo "the checkout is at $head, not at the pinned $IUP_COMMIT" >&2
  exit 1
fi
version="$(tr -d '[:space:]' < "$SRC/VERSION")"
if [[ "$version" != "$IUP_VERSION" ]]; then
  echo "$IUP_SOURCE_PATH/VERSION is $version, not $IUP_VERSION" >&2
  exit 1
fi
if [[ -e "$CHECKOUT/iup/libs" ]]; then
  echo "iup/libs (prebuilt binaries) is in the checkout: the sparse fetch failed" >&2
  exit 1
fi

# Our patches to the pinned source (patches/*.patch, in name order), so every
# platform builds the same tree. A patch already applied is left alone.
for patch in "$ROOT"/patches/*.patch; do
  [[ -e "$patch" ]] || continue
  if git -C "$CHECKOUT" apply --reverse --check "$patch" 2>/dev/null; then
    continue
  fi
  echo "==> apply $(basename "$patch")"
  git -C "$CHECKOUT" apply "$patch"
done

cmake_platform=()
if [[ "$os" == "darwin" ]]; then
  cmake_platform=(-DCMAKE_OSX_ARCHITECTURES=arm64)
fi

echo "==> cmake/build IUP ${IUP_VERSION} (${backend}) -> $OUT"
rm -rf "$BUILD"
# Core library only: the IUP_BUILD_* options are off by default and stay off.
cmake -S "$SRC" -B "$BUILD" \
  -DCMAKE_BUILD_TYPE=Release \
  -DBUILD_SHARED_LIBS=ON \
  -DIUP_BACKEND="$backend" \
  -DIUP_BUILD_CTRL=OFF \
  -DIUP_BUILD_GL=OFF \
  -DIUP_BUILD_WEB=OFF \
  -DIUP_BUILD_PLOT=OFF \
  -DIUP_BUILD_MEDIA=OFF \
  -DIUP_BUILD_EXAMPLES=OFF \
  ${cmake_platform[@]+"${cmake_platform[@]}"}
cmake --build "$BUILD" --config Release -j"$JOBS"

# Stage one real file under the name the loader asks for (the SONAME or the
# install name), not the symlink chain CMake leaves.
if [[ "$os" == "linux" ]]; then
  staged="libiup.so.4"
  built="$(find "$BUILD" -type f -name 'libiup.so*' -print -quit)"
else
  staged="libiup.4.dylib"
  built="$(find "$BUILD" -type f -name 'libiup*.dylib' -print -quit)"
fi
if [[ -z "$built" ]]; then
  echo "the IUP shared library was not found under $BUILD" >&2
  find "$BUILD" -maxdepth 2 -name 'libiup*' >&2 || true
  exit 1
fi
rm -f "$OUT/$staged"
cp -L "$built" "$OUT/$staged"
chmod 755 "$OUT/$staged"

if [[ "$os" == "linux" ]]; then
  if command -v readelf >/dev/null; then
    soname="$(readelf -d "$OUT/$staged" | sed -n 's/.*(SONAME).*\[\(.*\)\].*/\1/p')"
    if [[ "$soname" != "$staged" ]]; then
      echo "SONAME of $staged is '$soname', not $staged" >&2
      exit 1
    fi
  fi
  # The symbol list goes to a variable first: `nm | grep -q` under pipefail
  # fails with a broken pipe when grep leaves at the first match.
  if command -v nm >/dev/null; then
    symbols="$(nm -D --defined-only "$OUT/$staged")"
    check_exports ' '
  fi
else
  if command -v install_name_tool >/dev/null; then
    install_name_tool -id "@loader_path/$staged" "$OUT/$staged" 2>/dev/null || true
  fi
  # Changing the install name breaks the ad-hoc signature arm64 needs.
  if command -v codesign >/dev/null; then
    codesign --force --sign - "$OUT/$staged"
  fi
  if command -v nm >/dev/null; then
    symbols="$(nm -gU "$OUT/$staged")"
    check_exports ' _'
  fi
fi

echo "==> staged:"
ls -la "$OUT"
echo "OK: IUP ${IUP_VERSION} (${backend}) -> ${os}/${arch}"
