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

export CC="${CC:-gcc}"
export CFLAGS="${CFLAGS:--O2}"
export LDFLAGS="${LDFLAGS:--L${STAGE}/lib}"
export PKG_CONFIG_PATH="${STAGE}/lib/pkgconfig:${STAGE}/lib/pkgconfig/x11:${PKG_CONFIG_PATH:-}"
export LD_LIBRARY_PATH="${STAGE}/lib:${STAGE}/lib/xorg:${LD_LIBRARY_PATH:-}"
export PATH="${STAGE}/bin:${PATH}"

# ─── Helpers ─────────────────────────────────────────────────────────────────
log()  { printf '\n\033[1;34m==>\033[0m %s\n' "$*"; }
err()  { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

# Generic autotools builder
# Usage: download_and_build <name> [configure_opts...]
download_and_build() {
    local name="$1"
    shift
    local configure_opts=("$@")

    log "Building ${name}"
    cd "${SRC_DIR}"

    # Locate the tarball
    local tarball=""
    for ext in tar.bz2 tar.xz tar.gz; do
        if [ -f "${name}.${ext}" ]; then
            tarball="${name}.${ext}"
            break
        fi
    done
    # Fallback for packages whose tarball name differs from the package name
    if [ -z "${tarball}" ]; then
        for f in "${name}"*.tar.*; do
            [ -f "$f" ] && tarball="$f" && break
        done
    fi
    [ -n "${tarball}" ] || err "No tarball found for ${name}"

    tar -xf "${tarball}"

    # Find the extracted directory
    local dir
    dir="$(ls -d ${name}-* 2>/dev/null | head -1 || true)"
    if [ -z "${dir}" ]; then
        dir="$(ls -d ${name}* 2>/dev/null | head -1 || true)"
    fi
    [ -n "${dir}" ] && [ -d "${dir}" ] || err "Could not find extracted directory for ${name}"
    cd "${dir}"

    # Generate configure script if needed
    if [ -f configure.ac ] && [ ! -f configure ]; then
        log "Running autoreconf for ${name}"
        autoreconf --install --force
    fi

    ./configure \
        --prefix="${STAGE}" \
        --libdir="${STAGE}/lib" \
        --includedir="${STAGE}/include" \
        --disable-static \
        "${configure_opts[@]}"

    make -j"${JOBS}"
    make install
    cd "${SRC_DIR}"
    log "Done: ${name}"
}

# Meson / Ninja builder
# Usage: download_and_build_meson <name> [meson_opts...]
download_and_build_meson() {
    local name="$1"
    shift
    local meson_opts=("$@")

    log "Building ${name} (meson)"
    cd "${SRC_DIR}"

    local tarball=""
    for ext in tar.bz2 tar.xz tar.gz; do
        if [ -f "${name}.${ext}" ]; then
            tarball="${name}.${ext}"
            break
        fi
    done
    if [ -z "${tarball}" ]; then
        for f in "${name}"*.tar.*; do
            [ -f "$f" ] && tarball="$f" && break
        done
    fi
    [ -n "${tarball}" ] || err "No tarball found for ${name}"

    tar -xf "${tarball}"

    local dir
    dir="$(ls -d ${name}-* 2>/dev/null | head -1 || true)"
    if [ -z "${dir}" ]; then
        dir="$(ls -d ${name}* 2>/dev/null | head -1 || true)"
    fi
    [ -n "${dir}" ] && [ -d "${dir}" ] || err "Could not find extracted directory for ${name}"
    cd "${dir}"

    meson setup build \
        --prefix="${STAGE}" \
        --libdir="${STAGE}/lib" \
        --buildtype=release \
        -Ddefault_library=shared \
        "${meson_opts[@]}"

    ninja -C build -j"${JOBS}"
    ninja -C build install
    cd "${SRC_DIR}"
    log "Done: ${name}"
}

# ─── Preflight ───────────────────────────────────────────────────────────────
REQUIRED_TOOLS=(gcc make bison flex pkg-config wget cmake ninja meson python3)
for cmd in "${REQUIRED_TOOLS[@]}"; do
    command -v "${cmd}" &>/dev/null || err "Required tool '${cmd}' not found in PATH."
done

mkdir -p "${SRC_DIR}" "${STAGE}"/{bin,lib,include,share,lib/xorg,share/fonts}
cd "${SRC_DIR}"

# ─── Download all sources ────────────────────────────────────────────────────
log "Downloading source tarballs"

declare -a TARBALLS=(
    # Protocol / misc
    "https://xorg.freedesktop.org/archive/individual/proto/xorgproto-2022.1.tar.bz2"
    "https://xorg.freedesktop.org/archive/individual/lib/libXau-1.0.11.tar.xz"
    "https://xorg.freedesktop.org/archive/individual/lib/libXdmcp-1.1.4.tar.xz"
    "https://xorg.freedesktop.org/archive/individual/proto/xcb-proto-1.15.2.tar.xz"
    "https://xorg.freedesktop.org/archive/individual/lib/libxcb-1.15.tar.xz"
    "https://xorg.freedesktop.org/archive/individual/lib/libX11-1.8.6.tar.xz"
    "https://xorg.freedesktop.org/archive/individual/lib/libXext-1.3.5.tar.xz"
    "https://xorg.freedesktop.org/archive/individual/lib/libXfixes-6.0.1.tar.xz"
    "https://xorg.freedesktop.org/archive/individual/lib/libXdamage-1.1.6.tar.xz"
    "https://xorg.freedesktop.org/archive/individual/lib/libXrandr-1.5.3.tar.xz"
    "https://xorg.freedesktop.org/archive/individual/lib/libXrender-0.9.11.tar.xz"
    "https://xorg.freedesktop.org/archive/individual/lib/libXinerama-1.1.5.tar.xz"
    "https://xorg.freedesktop.org/archive/individual/lib/libXtst-1.2.5.tar.xz"
    "https://xorg.freedesktop.org/archive/individual/lib/libXxf86vm-1.1.5.tar.xz"
    "https://xorg.freedesktop.org/archive/individual/app/xkbcomp-1.4.7.tar.xz"
    "https://xorg.freedesktop.org/archive/individual/app/xinit-1.4.2.tar.xz"
    "https://invisible-island.net/datafiles/release/xterm.tar.gz"
    "https://xorg.freedesktop.org/archive/individual/app/xset-1.2.5.tar.xz"
    "https://xorg.freedesktop.org/archive/individual/app/xdpyinfo-1.3.4.tar.xz"
    "https://xorg.freedesktop.org/archive/individual/app/xhost-1.0.10.tar.xz"
    # Mesa (llvmpipe)
    "https://gitlab.freedesktop.org/mesa/mesa/-/archive/23.1.9/mesa-23.1.9.tar.xz"
    # Xorg server
    "https://xorg.freedesktop.org/archive/individual/xserver/xorg-server-21.1.10.tar.gz"
    # i3 + helpers
    "https://github.com/i3/i3/archive/refs/tags/4.23.tar.gz"
    "https://i3wm.org/i3status/i3status-2.15.tar.xz"
    # xkbcommon
    "https://xkbcommon.org/download/libxkbcommon-1.6.0.tar.xz"
)

for url in "${TARBALLS[@]}"; do
    fname="$(basename "${url}")"
    if [ ! -f "${fname}" ]; then
        log "Downloading ${fname}"
        wget -q --show-progress "${url}" -O "${fname}"
    else
        log "Already present: ${fname}"
    fi
done
log "All tarballs downloaded."

# ─── Build in strict dependency order ────────────────────────────────────────

# ── Layer 0: Protocol headers & low-level libs ──
download_and_build "xorgproto"   "--with-xorg-extra-protocols"
download_and_build "libXau"
download_and_build "libXdmcp"
download_and_build "xcb-proto"

# ── Layer 1: XCB core ──
download_and_build "libxcb" \
    "--enable-xlib" \
    "--enable-xcb" \
    "--enable-xcb-shape" \
    "--enable-xcb-shm" \
    "--enable-xcb-xfixes" \
    "--enable-xcb-xkb" \
    "--enable-xcb-randr" \
    "--enable-xcb-render" \
    "--enable-xcb-xtest"

# ── Layer 2: Xlib & core extensions ──
download_and_build "libX11"
download_and_build "libXext"
download_and_build "libXfixes"
download_and_build "libXdamage"
download_and_build "libXrandr"
download_and_build "libXrender"
download_and_build "libXinerama"
download_and_build "libXtst"
download_and_build "libXxf86vm"

# ── Layer 3: Keyboard / input support ──
download_and_build "xkbcomp"
download_and_build_meson "libxkbcommon" \
    -Denable-x11=true \
    -Denable-wayland=false \
    -Denable-docs=false

# ── Layer 4: Mesa (llvmpipe software rendering) ──
log "Building Mesa (llvmpipe only – this is the slowest step)"
cd "${SRC_DIR}"
tar -xf mesa-23.1.9.tar.xz
cd mesa-23.1.9
mkdir -p build && cd build
cmake .. \
    -DCMAKE_INSTALL_PREFIX="${STAGE}" \
    -DCMAKE_BUILD_TYPE=Release \
    -DBUILD_SHARED_LIBS=ON \
    -Dgallium-drivers=swrast \
    -Dvulkan-drivers= \
    -Dglx=gallium \
    -Dplatforms=x11 \
    -Dllvm=enabled \
    -Dshared-glapi=enabled \
    -Dgles1=disabled \
    -Dgles2=disabled \
    -Degl=disabled \
    -Dgbm=disabled \
    -Ddri3=disabled
make -j"${JOBS}"
make install
cd "${SRC_DIR}"
log "Done: mesa"

# ── Layer 5: Xorg X server ──
download_and_build "xorg-server" \
    "--enable-xephyr" \
    "--enable-xv" \
    "--disable-glamor" \
    "--with-font-dir=${STAGE}/share/fonts"

# ── Layer 6: Desktop utilities & window manager ──
download_and_build "xinit"
download_and_build "xterm"          # tarball is just "xterm.tar.gz"
download_and_build "xset"
download_and_build "xdpyinfo"
download_and_build "xhost"

# i3 window manager
download_and_build_meson "i3" -Ddocs=false -Dmans=false

# i3status
download_and_build_meson "i3status"

# ─── Finish ───────────────────────────────────────────────────────────────────
log "Build complete."
log "Staging directory : ${STAGE}"
log "Source directory  : ${SRC_DIR}"
log ""
log "You can now use the stack with:"
log "  export PATH=\"${STAGE}/bin:\$PATH\""
log "  export LD_LIBRARY_PATH=\"${STAGE}/lib:${STAGE}/lib/xorg:\$LD_LIBRARY_PATH\""
log "  export PKG_CONFIG_PATH=\"${STAGE}/lib/pkgconfig:\$PKG_CONFIG_PATH\""
log ""
log "Next step (if you still have one): run install_xorg.sh as root."