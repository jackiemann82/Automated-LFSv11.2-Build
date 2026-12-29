#!/usr/bin/env bash
#
# build_xorg.sh
# Download & compile a minimal Xorg stack into a user-space staging area.
# Run as a NON-root user.  Output goes to ~/xorg-staging.
#
set -euo pipefail

# ─── Configuration ───────────────────────────────────────────────────────────
SRC_DIR="${HOME}/xorg-src"
STAGE="${HOME}/xorg-staging"
JOBS="$(nproc)"
PKG_CONFIG_PATH="${STAGE}/lib/pkgconfig"
LD_LIBRARY_PATH="${STAGE}/lib:${STAGE}/lib/xorg"

export CC="${CC:-gcc}"
export CFLAGS="${CFLAGS:--O2}"
export LDFLAGS="${LDFLAGS:--L${STAGE}/lib}"
export PKG_CONFIG_PATH
export LD_LIBRARY_PATH
export PATH="${STAGE}/bin:${PATH}"

# ─── Helpers ─────────────────────────────────────────────────────────────────
log()  { printf '\n\033[1;34m==>\033[0m %s\n' "$*"; }
err()  { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; }

download_and_build() {
    local name="$1"  url="$2"  [configure_opts="$3"]  [make_target="$4"]

    log "Building ${name}"
    cd "${SRC_DIR}"
    tar -xf "${name}.tar.bz2" 2>/dev/null || tar -xf "${name}.tar.xz" 2>/dev/null \
        || tar -xf "${name}.tar.gz" 2>/dev/null
    local dir
    dir="$(ls -d ${name}-* 2>/dev/null | head -1)"
    cd "${dir}"

    # Some projects need autoreconf
    if [ -f configure.ac ] && [ ! -f configure ]; then
        autoreconf --install
    fi

    ./configure \
        --prefix="${STAGE}" \
        --libdir="${STAGE}/lib" \
        --includedir="${STAGE}/include" \
        --disable-static \
        ${configure_opts}

    make -j"${JOBS}" ${make_target}
    make install
    cd "${SRC_DIR}"
    log "Done: ${name}"
}

# ─── Preflight ───────────────────────────────────────────────────────────────
for cmd in gcc make bison flex pkg-config wget; do
    command -v "${cmd}" &>/dev/null || { err "Required tool '${cmd}' not found in PATH."; exit 1; }
done

mkdir -p "${SRC_DIR}" "${STAGE}"/{bin,lib,include,share,lib/xorg}
cd "${SRC_DIR}"

# ─── Download all sources ────────────────────────────────────────────────────
log "Downloading source tarballs"

declare -a TARBALLS=(
    # Protocol / misc
    "https://xorg.freedesktop.org/releases/individual/proto/xorgproto-2022.1.tar.bz2"
    "https://xorg.freedesktop.org/releases/individual/lib/libXau-1.0.11.tar.bz2"
    "https://xorg.freedesktop.org/releases/individual/lib/libXdmcp-1.1.4.tar.bz2"
    "https://xorg.freedesktop.org/releases/individual/proto/xcb-proto-1.15.2.tar.bz2"
    "https://xorg.freedesktop.org/releases/individual/lib/libxcb-1.15.tar.bz2"
    "https://xorg.freedesktop.org/releases/individual/lib/libX11-1.8.6.tar.bz2"
    "https://xorg.freedesktop.org/releases/individual/lib/libXext-1.3.5.tar.bz2"
    "https://xorg.freedesktop.org/releases/individual/lib/libXfixes-6.0.1.tar.bz2"
    "https://xorg.freedesktop.org/releases/individual/lib/libXdamage-1.1.6.tar.bz2"
    "https://xorg.freedesktop.org/releases/individual/lib/libXrandr-1.5.3.tar.bz2"
    "https://xorg.freedesktop.org/releases/individual/lib/libXrender-0.9.11.tar.bz2"
    "https://xorg.freedesktop.org/releases/individual/lib/libXinerama-1.1.5.tar.bz2"
    "https://xorg.freedesktop.org/releases/individual/lib/libXtst-1.2.5.tar.bz2"
    "https://xorg.freedesktop.org/releases/individual/lib/libXxf86vm-1.1.5.tar.bz2"
    "https://xorg.freedesktop.org/releases/individual/app/xkbcomp-1.4.7.tar.bz2"
    "https://xorg.freedesktop.org/releases/individual/lib/libX11-1.8.6.tar.bz2"
    "https://xorg.freedesktop.org/releases/individual/app/xinit-1.4.2.tar.bz2"
    "https://xorg.freedesktop.org/releases/individual/app/xterm-3.6a.tar.bz2"
    "https://xorg.freedesktop.org/releases/individual/app/xset-1.2.5.tar.bz2"
    "https://xorg.freedesktop.org/releases/individual/app/xdpyinfo-1.3.4.tar.bz2"
    "https://xorg.freedesktop.org/releases/individual/app/xhost-1.0.10.tar.bz2"
    # Mesa (llvmpipe software rasteriser – needed for Xorg without GPU drivers)
    "https://gitlab.freedesktop.org/mesa/mesa/-/archive/23.1.9/mesa-23.1.9.tar.gz"
    # Xorg server
    "https://xorg.freedesktop.org/releases/individual/xserver/xorg-server-21.1.10.tar.gz"
    # i3 window manager (minimal "desktop")
    "https://github.com/i3/i3/releases/download/i3-4.23/i3-4.23.tar.xz"
    # i3 dependencies
    "https://github.com/enchansen/i3status-core/archive/refs/tags/v3.1.tar.gz"
    # xkbcommon (keyboard handling for modern X apps)
    "https://gitlab.freedesktop.org/xorg/lib/libxkbcommon/-/archive/1.6.0/libxkbcommon-1.6.0.tar.gz"
)

for url in "${TARBALLS[@]}"; do
    fname="$(basename "${url}")"
    if [ ! -f "${fname}" ]; then
        wget -q --show-progress "${url}" -O "${fname}"
    fi
done
log "All tarballs downloaded."

# ─── Build in strict dependency order ────────────────────────────────────────

# ── Layer 0: Protocol headers & low-level libs ──
download_and_build "xorgproto"    "xorgproto-2022.1"   "--with-xorg-extra-protocols"
download_and_build "libXau"       "libXau-1.0.11"
download_and_build "libXdmcp"     "libXdmcp-1.1.4"
download_and_build "xcb-proto"    "xcb-proto-1.15.2"

# ── Layer 1: XCB core ──
download_and_build "libxcb"       "libxcb-1.15" \
    "--enable-xlib" "--enable-xcb" "--enable-xcb-shape" "--enable-xcb-shm" \
    "--enable-xcb-xfixes" "--enable-xcb-xkb" "--enable-xcb-randr" \
    "--enable-xcb-render" "--enable-xcb-xtest" "--enable-xcb-xvmc"

# ── Layer 2: Xlib & core extensions ──
download_and_build "libX11"       "libX11-1.8.6"
download_and_build "libXext"      "libXext-1.3.5"
download_and_build "libXfixes"    "libXfixes-6.0.1"
download_and_build "libXdamage"   "libXdamage-1.1.6"
download_and_build "libXrandr"    "libXrandr-1.5.3"
download_and_build "libXrender"   "libXrender-0.9.11"
download_and_build "libXinerama"  "libXinerama-1.1.5"
download_and_build "libXtst"      "libXtst-1.2.5"
download_and_build "libXxf86vm"   "libXxf86vm-1.1.5"

# ── Layer 3: Keyboard / input support ──
download_and_build "xkbcomp"      "xkbcomp-1.4.7"
download_and_build "libxkbcommon" "libxkbcommon-1.6.0"

# ── Layer 4: Mesa (llvmpipe software rendering) ──
log "Building Mesa (llvmpipe only – this is the slowest step)"
cd "${SRC_DIR}"
tar -xf mesa-23.1.9.tar.gz
cd mesa-23.1.9
mkdir -p build && cd build
cmake .. \
    -DCMAKE_INSTALL_PREFIX="${STAGE}" \
    -DBUILD_SHARED_LIBS=ON \
    -DBUILD_TESTS=OFF \
    -DGLX=ON \
    -DEGL=OFF \
    -DGBM=OFF \
    -DDRI3=OFF \
    -DVA=OFF \
    -DVDAU=OFF \
    -DVulkan=OFF \
    -DZLIB=OFF \
    -DBIG_ENDIAN=OFF \
    -DENABLE_NATIVE_BINARY=ON \
    -DPLATFORMS=x11 \
    -DGL_API=GL_COMPAT \
    -DGLVND=OFF
make -j"${JOBS}"
make install
cd "${SRC_DIR}"
log "Done: mesa"

# ── Layer 5: Xorg X server ──
download_and_build "xorg-server"  "xorg-server-21.1.10" \
    "--with-output-drivers=fake" \
    "--with-font-dir=${STAGE}/share/fonts" \
    "--disable-glamor" \
    "--enable-xv" \
    "--with-xephyr"

# ── Layer 6: Desktop utilities & window manager ──
download_and_build "xinit"        "xinit-1.4.2"
download_and_build "xterm"        "xterm-3.6a"
download_and_build "xset"         "xset-1.2.5"
download_and_build "xdpyinfo"     "xdpyinfo-1.3.4"
download_and_build "xhost"        "xhost-1.0.10"

# i3 window manager
log "Building i3 window manager"
cd "${SRC_DIR}"
tar -xf i3-4.23.tar.xz
cd i3-4.23
./meson-setup.py build \
    --prefix="${STAGE}" \
    --libdir="${STAGE}/lib" \
    --default-library=shared \
    -Dtests=false
ninja -C build -j"${JOBS}"
ninja -C build install
cd "${SRC_DIR}"
log "Done: i3"

# ─── Finish ───────────────────────────────────────────────────────────────────
log "Refresh pkg-config cache"
export PKG_CONFIG_PATH="${STAGE}/lib/pkgconfig:${STAGE}/lib/pkgconfig/x11"
if command -v pkg-config &>/dev/null; then
    : # already available
fi

log "Build complete. Staging directory: ${STAGE}"
log "Next step: run install_xorg.sh as root."
