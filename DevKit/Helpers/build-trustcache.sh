#!/usr/bin/env bash

# Builds the `trustcache` CLI on the build host.
#
# The vendored BaseBin Makefile (Vendor/Dopamine/BaseBin/Makefile) shells out to
# `trustcache create` to produce basebin.tc, and
# DevKit/Helpers/build-basebin-resources.sh requires it in PATH. macOS hosts do
# not ship that utility, so the Relaxin build stages its own copy under
# build/Tools and puts that directory on PATH (see the top-level Makefile).

set -Eeuo pipefail

if [[ "$#" -ne 1 ]]; then
    echo "usage: $0 <output-path>" >&2
    exit 64
fi

OUTPUT_PATH="$1"

if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "error: trustcache must be built on macOS" >&2
    exit 69
fi

mkdir -p "$(dirname "$OUTPUT_PATH")"

if command -v trustcache >/dev/null 2>&1; then
    HOST_TRUSTCACHE="$(command -v trustcache)"
    echo "note: using host trustcache at $HOST_TRUSTCACHE"
    install -m 755 "$HOST_TRUSTCACHE" "$OUTPUT_PATH"
    exit 0
fi

WORK_DIRECTORY="$(mktemp -d "${TMPDIR:-/tmp}/relaxin-trustcache.XXXXXX")"
trap 'rm -rf "$WORK_DIRECTORY"' EXIT

LIBMD_VERSION="${LIBMD_VERSION:-1.0.4}"
LIBMD_ROOT="$WORK_DIRECTORY/libmd-$LIBMD_VERSION"
LIBMD_PREFIX="$WORK_DIRECTORY/libmd-prefix"
JOBS="$(sysctl -n hw.ncpu)"

echo "downloading libmd $LIBMD_VERSION"
curl -fsSL --retry 3 --retry-delay 2 \
    -o "$WORK_DIRECTORY/libmd.tar.xz" \
    "https://archive.hadrons.org/software/libmd/libmd-$LIBMD_VERSION.tar.xz"
tar xf "$WORK_DIRECTORY/libmd.tar.xz" -C "$WORK_DIRECTORY"

# libmd assumes MSVC-style local linking helpers on non-Linux hosts.
sed -i '' 's|_MSC_VER|__APPLE__|' "$LIBMD_ROOT/src/local-link.h" 2>/dev/null || true

echo "building libmd"
(
    cd "$LIBMD_ROOT"
    ./configure --prefix="$LIBMD_PREFIX" --disable-shared
    make -j"$JOBS"
    make install
)

echo "building trustcache"
git clone --depth 1 https://github.com/CRKatri/trustcache.git "$WORK_DIRECTORY/trustcache-src"
make -C "$WORK_DIRECTORY/trustcache-src" -j"$JOBS" \
    CPPFLAGS="-I$LIBMD_PREFIX/include" \
    LDFLAGS="-L$LIBMD_PREFIX/lib"

install -m 755 "$WORK_DIRECTORY/trustcache-src/trustcache" "$OUTPUT_PATH"
# `-v` needs -DVERSION, which the upstream Makefile only sets when CPPFLAGS is
# not overridden on the command line; just print the usage banner instead.
"$OUTPUT_PATH" 2>&1 | head -n 3 || true
