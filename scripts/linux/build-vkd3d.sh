#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# build-vkd3d.sh: builds vkd3d-proton (d3d12.dll, d3d12core.dll) from a pinned commit and puts them beside larp.exe
# ($LARP_DIR/bin from ~/.local/share/larp-proton/play.conf), where Wine takes them over the Proton's own.
#
# Why: the vkd3d-proton of Proton-CachyOS 11 (20261015) and of GE-Proton11-16 (v3.1-102) turns one of larp's
# translated compute shaders (23b874f86921fbbe) into SPIR-V whose loops are not structured (spirv-val: "exits the
# loop ... but not via a structured exit"). Mesa's spirv_to_nir refuses it and RADV dereferences the NULL it gets
# (radv_shader.c:547 in 26.3.1): the process ends with exit 3 seconds after the first screen. vkd3d-proton's master
# with dxil-spirv's new structurizer (the legacy one removed, 2026-11-25) makes valid SPIR-V of it.
#
# Needs: git, mingw-w64-gcc, meson (or `pip install meson` in a venv: MESON names it), ninja, glslang, widl
# (wine or mingw-w64-tools).
set -euo pipefail
REPO_URL=https://github.com/HansKristian-Work/vkd3d-proton
COMMIT=${VKD3D_COMMIT:-71cae091b06571e51446cf2a937f0b04c237c04d}
STATE=${LARP_STATE:-$HOME/.local/share/larp-proton}
SRC=${VKD3D_SRC:-$STATE/vkd3d-proton}
MESON=${MESON:-meson}
command -v "$MESON" >/dev/null || { echo "missing meson (install meson, or set MESON to one in a venv)"; exit 1; }
for t in git x86_64-w64-mingw32-gcc x86_64-w64-mingw32-strip glslangValidator; do
    command -v "$t" >/dev/null || { echo "missing $t"; exit 1; }
done

if [ ! -d "$SRC/.git" ]; then
    git clone "$REPO_URL" "$SRC"
fi
git -C "$SRC" fetch -q origin "$COMMIT" 2>/dev/null || git -C "$SRC" fetch -q origin
git -C "$SRC" checkout -q "$COMMIT"
git -C "$SRC" submodule update -q --init --recursive

build=$SRC/build
if [ ! -f "$build/build.ninja" ]; then
    "$MESON" setup "$build" "$SRC" --cross-file "$SRC/build-win64.txt" --buildtype release \
        -Denable_tests=false -Denable_extras=false
fi
"$MESON" compile -C "$build"
mkdir -p "$STATE/vkd3d-bin"
x86_64-w64-mingw32-strip -o "$STATE/vkd3d-bin/d3d12.dll" "$build/libs/d3d12/d3d12.dll"
x86_64-w64-mingw32-strip -o "$STATE/vkd3d-bin/d3d12core.dll" "$build/libs/d3d12core/d3d12core.dll"
echo "$COMMIT" > "$STATE/vkd3d-bin/commit"
echo "built: $STATE/vkd3d-bin (vkd3d-proton $COMMIT)"

conf=${LARP_CONF:-$STATE/play.conf}
LARP_DIR=""
# shellcheck disable=SC1090
[ -f "$conf" ] && . "$conf"
if [ -d "${LARP_DIR:-}/bin" ]; then
    cp "$STATE/vkd3d-bin/d3d12.dll" "$STATE/vkd3d-bin/d3d12core.dll" "$LARP_DIR/bin/"
    echo "installed beside $LARP_DIR/bin/larp.exe"
fi
