#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# build.sh [--install] [--diag] [cargo arguments...]: builds the Windows vodka.exe on Linux (no Windows needed), and
# larp_pages.so (title pages mapped without the wineserver, see crates/larp-hle/unix). With --install, copies both
# into $LARP_DIR/bin (from ~/.local/share/larp-proton/play.conf), keeping the previous vodka.exe as vodka.exe.bak.
#
# Needs: rustup (the toolchain in rust-toolchain.toml and its x86_64-pc-windows-msvc target are fetched by rustup),
# clang-cl, lld-link, llvm-lib (clang, lld, llvm), dxc (directx-shader-compiler), and the MSVC CRT and Windows SDK
# unpacked by xwin (https://github.com/Jake-Shadle/xwin) in winsysroot style:
#   xwin --accept-license splat --use-winsysroot-style --preserve-ms-arch-notation --output ~/.local/share/xwin-sdk
# SDK names that folder (default: ~/.local/share/xwin-sdk).
set -euo pipefail
HERE=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
install=0 profile=release
args=()
for a in "$@"; do
    case "$a" in
        --install) install=1;;
        --diag) profile=diag;;
        *) args+=("$a");;
    esac
done

sdk=${SDK:-$HOME/.local/share/xwin-sdk}
[ -d "$sdk/VC" ] && [ -d "$sdk/Windows Kits" ] || { echo "no MSVC SDK at $sdk (set SDK, see the top of $0)"; exit 1; }
# cargo and cc split RUSTFLAGS/CFLAGS on whitespace: a space in the SDK's path needs a space-free alias.
if [[ "$sdk" == *[[:space:]]* ]]; then
    link="${XDG_CACHE_HOME:-$HOME/.cache}/larp-msvc-$(printf %s "$sdk" | sha1sum | cut -c1-8)"
    ln -sfn "$sdk" "$link"; sdk=$link
fi
for t in clang-cl lld-link llvm-lib; do command -v "$t" >/dev/null || { echo "missing $t (install clang, lld, llvm)"; exit 1; }; done
conf=${LARP_CONF:-$HOME/.local/share/larp-proton/play.conf}
LARP_DIR=""
# shellcheck disable=SC1090
[ -f "$conf" ] && . "$conf"
if ! command -v "${DXC:-dxc}" >/dev/null; then
    # apps/larp/build.rs compiles shaders/replace with dxc only where an output is missing or older than its
    # source: a release's compiled ones (same sources) stand in, made newer than the sources.
    rel=${LARP_DIR:-}/bin/shader-replace
    if [ -d "$rel" ] && [ -z "$(git -C "$REPO" status --porcelain -- shaders)" ]; then
        echo "no dxc: the replacement shaders are taken from $rel (install directx-shader-compiler to compile them)"
        mkdir -p "$REPO/target/shader-replace"
        cp "$rel"/* "$REPO/target/shader-replace/"
        touch "$REPO/target/shader-replace"/*
    else
        echo "missing dxc (install directx-shader-compiler, or name it in DXC)"; exit 1
    fi
fi

export CARGO_BUILD_TARGET=x86_64-pc-windows-msvc
export CARGO_TARGET_X86_64_PC_WINDOWS_MSVC_LINKER=lld-link
export CARGO_TARGET_X86_64_PC_WINDOWS_MSVC_RUSTFLAGS="-Clink-arg=/winsysroot:$sdk"
export CC_x86_64_pc_windows_msvc=clang-cl CXX_x86_64_pc_windows_msvc=clang-cl AR_x86_64_pc_windows_msvc=llvm-lib
# opus includes <Intsafe.h>, the SDK ships intsafe.h, and Linux is case sensitive.
# A space in the checkout's path would split `-imsvc<dir>` in CFLAGS: use a path without one.
shims=${XDG_CACHE_HOME:-$HOME/.cache}/larp-msvc-shims
mkdir -p "$shims"
printf '#include <intsafe.h>\n' >"$shims/Intsafe.h"
export CFLAGS_x86_64_pc_windows_msvc="--target=x86_64-pc-windows-msvc -Wno-unused-command-line-argument -fuse-ld=lld-link -winsysroot $sdk -imsvc$shims -march=x86-64-v3"
export CXXFLAGS_x86_64_pc_windows_msvc="$CFLAGS_x86_64_pc_windows_msvc"
unset INCLUDE LIB LIBPATH

cd "$REPO"
if [ "$profile" = diag ]; then pargs=(--profile diag --features diagnostics); else pargs=(--release); fi
cargo build --locked "${pargs[@]}" -p larp ${args[@]+"${args[@]}"}
out=$REPO/target/x86_64-pc-windows-msvc/$profile
# The Linux helper for page mapping under Wine (crates/larp-hle/unix), built for the host, not Windows.
env -u CARGO_BUILD_TARGET -u CC_x86_64_pc_windows_msvc -u CFLAGS_x86_64_pc_windows_msvc sh "$REPO/crates/larp-hle/unix/build.sh" "$out"
ls -la "$out/vodka.exe" "$out/larp_pages.so"

if [ "$install" = 1 ]; then
    [ -d "${LARP_DIR:-}/bin" ] || { echo "no LARP_DIR/bin from $conf: not installed"; exit 1; }
    [ -f "$LARP_DIR/bin/vodka.exe" ] && [ ! -f "$LARP_DIR/bin/vodka.exe.bak" ] && cp "$LARP_DIR/bin/vodka.exe" "$LARP_DIR/bin/vodka.exe.bak"
    cp "$out/vodka.exe" "$out/larp_pages.so" "$LARP_DIR/bin/"
    # The replacement shaders compiled by the build (apps/larp/build.rs), over the release's.
    # RETIRED replacements (crates/larp-gpu/src/shader_replace.rs) stay out of clean installs (#227),
    # as scripts/build-release.sh does.
    if [ -d "$REPO/target/shader-replace" ]; then
        mkdir -p "$LARP_DIR/bin/shader-replace"
        retired="$(sed -n '/const RETIRED: &\[&str\] = &\[/,/\];/p' "$REPO/crates/larp-gpu/src/shader_replace.rs" |
            grep -oE '"[0-9a-f]{16}\.(compute|pixel|vertex|mesh)"' | tr -d '"' || true)"
        for f in "$REPO/target/shader-replace"/*; do
            [ -f "$f" ] || continue
            stem="${f##*/}"
            stem="${stem%%.*}"
            if grep -qxF "${stem,,}" <<<"$retired"; then
                continue
            fi
            cp "$f" "$LARP_DIR/bin/shader-replace/"
        done
    fi
    echo "installed into $LARP_DIR/bin"
fi
