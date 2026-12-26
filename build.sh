#!/usr/bin/env bash
# Build Wine for Stained Glass: one amd64 binary that runs both 64-bit and
# 32-bit Windows applications, with no i386 Linux libraries anywhere.
#
# The whole point is --enable-archs=i386,x86_64 ("new WoW64"). Neither Debian's
# nor WineHQ's packaged Wine is built that way, which is why we build our own.
# See ADR 0002 and ADR 0005 in the stained-glass repo.
set -euo pipefail

HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/wine-version"

BUILD_DIR="${BUILD_DIR:-$HERE/build}"
SRC_DIR="$BUILD_DIR/wine-$WINE_VERSION"
OBJ_DIR="$BUILD_DIR/obj"
PREFIX="${PREFIX:-/opt/wine-sg}"
DESTDIR="${DESTDIR:-}"
JOBS="${JOBS:-$(nproc)}"

log() { echo "[wine-sg] $*"; }

mkdir -p "$BUILD_DIR"

# --- fetch -----------------------------------------------------------------
TARBALL="$BUILD_DIR/wine-$WINE_VERSION.tar.xz"
if [[ ! -f "$TARBALL" ]]; then
    log "fetching Wine $WINE_VERSION"
    # retried: a short outage at dl.winehq.org failed CI's lint (2026-10-09)
    curl -fsSL --retry 5 --retry-delay 10 --retry-all-errors --connect-timeout 20 \
        -o "$TARBALL.tmp" "$WINE_TARBALL_URL"
    mv "$TARBALL.tmp" "$TARBALL"
fi

log "verifying tarball checksum"
echo "$WINE_SHA256  $TARBALL" | sha256sum -c - >/dev/null

# --- unpack and patch ------------------------------------------------------
# The source tree must always be exactly the tarball plus the *current* series.
# It used to be patched only when first unpacked, so a patch added or changed
# later never reached an existing tree -- and a local build quietly shipped
# without it. The series is fingerprinted; when the fingerprint changes, the
# patched tree is rebuilt in a scratch directory and only files whose content
# differs are copied over. That keeps the object tree incremental and correct:
# a file a removed patch reverts gets a fresh mtime and is recompiled, which a
# plain re-extract (restoring the tarball's old mtimes) would not do.
series_fingerprint() {
    {
        cat "$HERE/wine-version"
        # the generated Dark colour scheme is part of the tree (0160)
        cat "$HERE/theme/dark.py" "$HERE/theme/images.list" "$HERE/theme/icons.py" "$HERE/theme/rounded.py" "$HERE/theme/eras.py"
        while read -r p; do
            [[ -z "$p" || "$p" == \#* ]] && continue
            echo "== $p"
            cat "$HERE/patches/$p"
        done < "$HERE/patches/series"
    } | sha256sum | cut -d' ' -f1
}

# The server protocol's number, made from the protocol itself. make_requests adds one to the
# tarball's number once, however often our requests have changed since the last release: every
# package of one Wine version then has the same number, and wine-sg-redirect (and ntdll's own
# check) take a running server of the old package for one the new programs can talk to. Above
# upstream's numbers, below 2^31.
number_server_protocol() {
    local header=$1/include/wine/server_protocol.h sum
    sum=$(grep -v '^#define SERVER_PROTOCOL_VERSION ' "$header" | cksum | cut -d' ' -f1)
    sed -i "s/^#define SERVER_PROTOCOL_VERSION .*/#define SERVER_PROTOCOL_VERSION $((100000 + sum % 1000000000))/" "$header"
    grep -q '^#define SERVER_PROTOCOL_VERSION [0-9]\{6,\}$' "$header" || { echo "no SERVER_PROTOCOL_VERSION" >&2; return 1; }
}

# Unpack the tarball and apply the series into directory $1.
prepare_tree() {
    local dest=$1 tmp
    tmp=$(mktemp -d "$BUILD_DIR/unpack.XXXXXX")
    tar -C "$tmp" -xf "$TARBALL"
    while read -r p; do
        [[ -z "$p" || "$p" == \#* ]] && continue
        log "  $p"
        # --fuzz=0: a patch whose context moved fails here instead of landing in the wrong place
        # (tools/series-check.py holds the series to the same rule)
        patch -d "$tmp/wine-$WINE_VERSION" -p1 -s --fuzz=0 -i "$HERE/patches/$p"
    done < "$HERE/patches/series"
    # generated files are not carried in the series (they are upstream's in the tarball and
    # every patch would conflict on them): made again from what the series changed --
    # the server protocol (protocol.def), the syscall tables and spec copies (the .spec
    # files), configure and include/config.h.in (configure.ac)
    log "  regenerating the server protocol, syscall tables, configure"
    (cd "$tmp/wine-$WINE_VERSION" && perl tools/make_requests && perl tools/make_specfiles &&
     autoconf -f && autoheader -f) >/dev/null
    number_server_protocol "$tmp/wine-$WINE_VERSION"
    # our own file and folder icons' SVG sources (theme/icons.py), rendered next
    python3 "$HERE/theme/icons.py" "$tmp/wine-$WINE_VERSION" >/dev/null
    regenerate_theme_images "$tmp/wine-$WINE_VERSION"
    generate_dark_scheme "$tmp/wine-$WINE_VERSION"
    generate_rounded_schemes "$tmp/wine-$WINE_VERSION"
    generate_era_schemes "$tmp/wine-$WINE_VERSION"
    mv "$tmp/wine-$WINE_VERSION" "$dest"
    rmdir "$tmp"
}

# The Light visual style (dlls/aero.msstyles since Wine 11: upstream renamed
# light.msstyles to aero.msstyles) ships pre-rendered .bmp/.cur/.ico, and a normal (non
# maintainer-mode) build packs those rather than re-rendering from the SVGs. Our
# purple recolour (patches/sg/0031) edits the SVGs, so those images must be
# regenerated from them, exactly as tools/buildimage does in maintainer mode --
# otherwise the theme would build blue. RSVG is passed as the bare name because
# tools/buildimage only adds rsvg-convert's -o flag when RSVG equals
# "rsvg-convert" (a full path silently drops it and every render fails).
regenerate_theme_images() {
    local tree=$1 dir="$1/dlls/aero.msstyles" svg base ext
    [[ -d "$dir" ]] || return 0
    if ! command -v rsvg-convert >/dev/null || ! command -v icotool >/dev/null || ! command -v convert >/dev/null; then
        log "  WARNING: rsvg-convert/icotool/convert missing; Light theme stays blue (see make deps)"
        return 0
    fi
    log "  rendering the purple Light theme images"
    # and the images the series redraws elsewhere (theme/images.list: SVGs
    # whose .ico/.bmp/.cur are re-rendered, e.g. user32's default window icon)
    while read -r svg; do
        case "$svg" in ''|'#'*) continue ;; esac
        base=$tree/${svg%.svg}
        for ext in bmp cur ico; do
            [[ -f "$base.$ext" ]] || continue
            CONVERT=convert ICOTOOL=icotool RSVG=rsvg-convert \
                perl "$tree/tools/buildimage" "$tree/$svg" "$base.$ext" >/dev/null 2>&1 \
                || log "    WARNING: could not render $(basename "$base.$ext")"
        done
    done < "$HERE/theme/images.list"
    for svg in "$dir"/*.svg; do
        base=${svg%.svg}
        for ext in bmp cur ico; do
            [[ -f "$base.$ext" ]] || continue
            CONVERT=convert ICOTOOL=icotool RSVG=rsvg-convert \
                perl "$tree/tools/buildimage" "$svg" "$base.$ext" >/dev/null 2>&1 \
                || log "    WARNING: could not render $(basename "$base.$ext")"
        done
    done
}

# The Light style's Dark colour scheme (patches/sg/0160): dark.rc and the
# dark_*.bmp images, generated from the Light INI and the images just rendered
# (theme/dark.py), so Dark follows every change to Light. aero.rc includes
# dark.rc; without it the style does not build, so a failure stops here.
generate_dark_scheme() {
    local dir="$1/dlls/aero.msstyles"
    [[ -f "$dir/aero.rc" ]] && grep -q 'dark.rc' "$dir/aero.rc" || return 0
    log "  generating the Dark colour scheme"
    python3 "$HERE/theme/dark.py" "$dir" >/dev/null
}

# The Light style's Rounded and Rounded Dark colour schemes (patches/sg/0486):
# rounded.rc and the rounded_*/roundeddark_* images, derived from the Light
# SVGs and INI by theme/rounded.py (it renders with tools/buildimage, as
# above). aero.rc includes rounded.rc; a failure stops here.
generate_rounded_schemes() {
    local dir="$1/dlls/aero.msstyles"
    [[ -f "$dir/aero.rc" ]] && grep -q 'rounded.rc' "$dir/aero.rc" || return 0
    log "  generating the Rounded colour schemes"
    python3 "$HERE/theme/rounded.py" "$dir" >/dev/null
}

# The Horizon and Glass colour schemes (patches/sg/0743): eras.rc and the
# horizon_*/glass_* images, drawn or recoloured from Light's by
# theme/eras.py. aero.rc includes eras.rc; a failure stops here.
generate_era_schemes() {
    local dir="$1/dlls/aero.msstyles"
    [[ -f "$dir/aero.rc" ]] && grep -q 'eras.rc' "$dir/aero.rc" || return 0
    log "  generating the Horizon and Glass colour schemes"
    python3 "$HERE/theme/eras.py" "$dir" >/dev/null
}

FINGERPRINT=$(series_fingerprint)
if [[ ! -d "$SRC_DIR" ]]; then
    log "unpacking and applying patches"
    prepare_tree "$SRC_DIR"
    echo "$FINGERPRINT" > "$SRC_DIR/.sg-series"
elif [[ "$(cat "$SRC_DIR/.sg-series" 2>/dev/null)" != "$FINGERPRINT" ]]; then
    log "patch series changed; refreshing the source tree"
    NEW_DIR="$BUILD_DIR/wine-$WINE_VERSION.new"
    rm -rf "$NEW_DIR"
    prepare_tree "$NEW_DIR"
    # diff -rq names every file that differs or exists on one side only; Wine's
    # tree has no spaces in its paths, so its output parses cleanly. It exits 1
    # when it finds differences -- the very case this is for -- which under
    # `set -e -o pipefail` would abort the script mid-refresh, so collect its
    # list first and tolerate that status.
    CHANGES="$BUILD_DIR/series-changes.txt"
    diff -rq -x .sg-series "$NEW_DIR" "$SRC_DIR" > "$CHANGES" || true
    while read -r line; do
        case $line in
            "Files $NEW_DIR/"*" differ")
                rel=${line#"Files $NEW_DIR/"}; rel=${rel%% and *}
                cp "$NEW_DIR/$rel" "$SRC_DIR/$rel"; log "  updated $rel" ;;
            "Only in $NEW_DIR"*)
                rel=${line#"Only in $NEW_DIR"}; rel=${rel#/}; rel=${rel/: //}; rel=${rel#/}
                mkdir -p "$(dirname "$SRC_DIR/$rel")"
                cp -r "$NEW_DIR/$rel" "$SRC_DIR/$rel"; log "  added $rel" ;;
            "Only in $SRC_DIR"*)
                rel=${line#"Only in $SRC_DIR"}; rel=${rel#/}; rel=${rel/: //}; rel=${rel#/}
                rm -rf "${SRC_DIR:?}/$rel"; log "  removed $rel" ;;
        esac
    done < "$CHANGES"
    rm -rf "$NEW_DIR" "$CHANGES"
    echo "$FINGERPRINT" > "$SRC_DIR/.sg-series"
fi

# --- configure -------------------------------------------------------------
# --enable-archs is the reason this repo exists. --without-oss and
# --without-netapi mirror Debian's choices: OSSv4 is not present on Debian and
# libnetapi is not packaged at all. Unlike Debian we keep sane, because S3
# (TWAIN imaging) needs it.
# A previously configured object tree is reused as-is -- that is what makes
# rebuilds and CI caches cheap. But configure bakes absolute paths into the
# generated Makefile, so a tree restored at a different path (a CI cache moved
# between repos, a renamed checkout) would fail in confusing ways. Detect that
# and reconfigure rather than letting it fail later.
mkdir -p "$OBJ_DIR"
if [[ -f "$OBJ_DIR/Makefile" ]] && ! grep -qF "$SRC_DIR" "$OBJ_DIR/Makefile"; then
    # the whole tree goes: another path is also another Wine version (wine-10.0, wine-12.0-rc2), whose
    # sources are older than the last build's objects, and make kept those: half of each Wine
    log "object tree was configured for a different path or Wine version; building from the start"
    rm -rf "$OBJ_DIR"
    mkdir -p "$OBJ_DIR"
fi
# A configure that failed in makedep (a header missing from include/Makefile.in,
# 10.0-26..31) leaves only the Makefile's preamble: "make" then says "Wine build
# complete" having built nothing, and a CI cache keeps that tree forever.
if [[ -f "$OBJ_DIR/Makefile" ]] && ! grep -q '^install install-lib::' "$OBJ_DIR/Makefile"; then
    log "object tree's Makefile is incomplete (a failed configure); reconfiguring"
    rm -f "$OBJ_DIR/Makefile"
fi
# A patch that adds a module changes configure; an object tree configured
# before it would build on without the module, and nothing would say so.
if [[ -f "$OBJ_DIR/config.status" && "$SRC_DIR/configure" -nt "$OBJ_DIR/config.status" ]]; then
    log "configure changed; rechecking the object tree"
    (cd "$OBJ_DIR" && ./config.status --recheck >/dev/null && ./config.status >/dev/null)
fi
if [[ ! -f "$OBJ_DIR/Makefile" ]]; then
    log "configuring (archs: i386,x86_64)"
    (cd "$OBJ_DIR" && "$SRC_DIR/configure" \
        --enable-archs=i386,x86_64 \
        --prefix="$PREFIX" \
        --with-mingw \
        --with-sane \
        --without-oss \
        --without-netapi \
        --disable-tests)
fi

# --- build -----------------------------------------------------------------
log "building with $JOBS jobs (this takes roughly 12 minutes on 12 cores)"
make -C "$OBJ_DIR" -j"$JOBS"

# curl.exe and tar.exe, as Windows ships them in System32 (issue #16): built
# from upstream curl and libarchive (tools/build-addons.sh, tools/addons-version)
if [[ -z "${SG_MUTANT_NO_ADDONS:-}" ]]; then
    JOBS="$JOBS" "$HERE/tools/build-addons.sh" "$SRC_DIR" "$OBJ_DIR"
fi

log "build complete"

if [[ -n "${DO_INSTALL:-}" ]]; then
    log "installing to ${DESTDIR}${PREFIX}"
    make -C "$OBJ_DIR" install ${DESTDIR:+DESTDIR="$DESTDIR"}

    # The server protocol this Wine speaks, and the helper that ends a kept running tree (see
    # tools/wine-sg-redirect and debian/wine-sg.preinst): an update compares the number with the
    # running server's tree to know whether new programs can start from the new Wine at once.
    sed -n 's/^#define SERVER_PROTOCOL_VERSION \([0-9]*\)$/\1/p' "$SRC_DIR/include/wine/server_protocol.h" \
        > "${DESTDIR}${PREFIX}/share/wine/sg-server-protocol"
    [[ -s "${DESTDIR}${PREFIX}/share/wine/sg-server-protocol" ]] || { echo "no SERVER_PROTOCOL_VERSION" >&2; exit 1; }
    install -D -m 755 "$(dirname "$0")/tools/wine-sg-redirect" "${DESTDIR}${PREFIX}/lib/wine-sg/wine-sg-redirect"

    # curl.exe and tar.exe beside Wine's own programs: wineboot copies them into system32/syswow64
    for prog in curl tar; do
        for arch in x86_64 i386; do
            exe="$OBJ_DIR/programs/$prog/$arch-windows/$prog.exe"
            [[ -f "$exe" ]] || { [[ -n "${SG_MUTANT_NO_ADDONS:-}" ]] && continue; echo "missing $exe" >&2; exit 1; }
            install -D -m 644 "$exe" "${DESTDIR}${PREFIX}/lib/wine/$arch-windows/$prog.exe"
        done
    done

    # Strip debug info unless asked not to. Wine builds with -g by default and
    # the result is enormous: 1.5G installed, of which about 1.1G is DWARF.
    # Stripped it is 454M -- for *both* architectures, where Debian's Wine
    # needs 717M (amd64) plus 601M (i386) to cover the same ground.
    #
    # Debian does not strip its Wine, so this is a deliberate divergence. It
    # costs symbolised winedbg backtraces. If you are chasing a crash inside
    # Wine, rebuild with STRIP=0 rather than guessing.
    #
    # PE files need the matching mingw strip, not the host one; the Unix side
    # is ordinary ELF. Only --strip-debug there, so Wine's own exported
    # symbols survive.
    if [[ "${STRIP:-1}" != "0" ]]; then
        local_root="${DESTDIR}${PREFIX}"
        log "stripping debug info"
        pe_names=( -name '*.dll' -o -name '*.exe' -o -name '*.drv' -o -name '*.sys'
                   -o -name '*.ocx' -o -name '*.acm' -o -name '*.cpl' -o -name '*.tlb' )
        find "$local_root/lib/wine/x86_64-windows" -type f \( "${pe_names[@]}" \) \
            -exec x86_64-w64-mingw32-strip {} + 2>/dev/null || true
        find "$local_root/lib/wine/i386-windows" -type f \( "${pe_names[@]}" \) \
            -exec i686-w64-mingw32-strip {} + 2>/dev/null || true
        find "$local_root/lib/wine/x86_64-unix" -name '*.so' \
            -exec strip --strip-debug {} + 2>/dev/null || true
        log "installed size: $(du -sh "$local_root" | cut -f1)"
    else
        log "STRIP=0: keeping debug info (installed size will be around 1.5G)"
    fi
fi
