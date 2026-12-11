#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Source: VIctory-Linux@2bde0309ac12 scripts/linux/build-radv.sh
# build-radv.sh [mesa tag]: builds Mesa's RADV (the AMD Vulkan driver) with mesa/radv-cu-mode.patch.txt into
# $LARP_STATE/mesa-local (default ~/.local/share/larp-proton/mesa-local), for larp.sh alone. The system's driver is not
# touched. From VIctory-Linux's scripts/linux/build-radv.sh (the face/mouth workaround, see README.md).
#
# The patch only changes anything with RADV_VICTORY_CU_MODE set (1: compute shaders that sync storage memory at a
# workgroup barrier run with the whole workgroup on one CU; 2: every compute shader); unset, the driver is the stock one.
# Tag default: the system's Mesa version (pacman -Q mesa), else mesa-26.3.1.
# Needs git, a C/C++ compiler, ninja, python3 (meson, mako, pyyaml go into a venv here) and RADV's build dependencies.
set -euo pipefail
HERE=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
STATE=${LARP_STATE:-$HOME/.local/share/larp-proton}
sys=$(pacman -Q mesa 2>/dev/null | sed -E 's/^mesa [0-9]+:([0-9.]+).*/\1/') || true
TAG=${1:-mesa-${sys:-26.3.1}}
SRC=$STATE/mesa-src
PREFIX=$STATE/mesa-local
PATCH=$HERE/mesa/radv-cu-mode.patch.txt

if [ ! -d "$SRC/.git" ]; then
    git clone --depth 1 --branch "$TAG" https://gitlab.freedesktop.org/mesa/mesa.git "$SRC"
elif [ "$(git -C "$SRC" describe --tags --exact-match 2>/dev/null)" != "$TAG" ]; then
    git -C "$SRC" fetch -q --depth 1 origin tag "$TAG"
    git -C "$SRC" checkout -q -f "$TAG"
    rm -rf "$SRC/build"
fi
cd "$SRC"
git checkout -q -- . && git clean -qfd src
git apply --check "$PATCH" && git apply "$PATCH"
[ -x .venv/bin/meson ] || { python3 -m venv .venv && .venv/bin/pip install -q meson mako pyyaml packaging; }
export PATH=$SRC/.venv/bin:$PATH
[ -f build/build.ninja ] || meson setup build -Dprefix="$PREFIX" -Dbuildtype=release -Db_ndebug=true \
    -Dvulkan-drivers=amd -Dgallium-drivers= -Dplatforms=x11,wayland -Dllvm=disabled -Dvideo-codecs= \
    -Dglx=disabled -Degl=disabled -Dgles1=disabled -Dgles2=disabled -Dopengl=false -Dgbm=disabled \
    -Dvulkan-layers= -Dtools= -Dbuild-tests=false
ninja -C build
meson install -C build --quiet
echo "$TAG" > "$PREFIX/mesa-tag"
echo
echo "Built $TAG with the CU-mode patch. In play.conf:"
echo "DRIVER_JSON=\"$PREFIX/share/vulkan/icd.d/radeon_icd.x86_64.json\""
echo "and RADV_VICTORY_CU_MODE=1 in SWITCHES."
