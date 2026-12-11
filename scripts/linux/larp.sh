#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Source: VIctory-Linux@2bde0309ac12 scripts/linux/victory.sh
# larp.sh [init | play [NAME=value...] | run <vodka.exe arguments...>]
# Runs the Windows vodka.exe under Proton inside the Steam Linux Runtime, in a prefix of its own.
# Adapted from VIctory-Linux's scripts/linux/victory.sh and this repository's bin/launch.ps1.
#
#   init    makes the Proton prefix (once)
#   play    starts the game as series-x.cmd / series-s.cmd do, with the settings of play.conf
#   run     passes its arguments to vodka.exe as they are (e.g. `larp.sh run --help`)
#
# Settings are read from $LARP_CONF (default: ~/.local/share/larp-proton/play.conf); see play.conf.example.sh.
# The whole script is one block: bash reads it all before running it, so a script updated (git pull) while the game
# runs does not go on from a stale position in the new file when the game ends.
{
set -u
HERE=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
STATE=${LARP_STATE:-$HOME/.local/share/larp-proton}
CONF=${LARP_CONF:-$STATE/play.conf}
STEAM_DIR=${STEAM_DIR:-$HOME/.local/share/Steam}

# Defaults, then the conf over them.
LARP_DIR=""          # the Larp runtime folder (bin/vodka.exe, bin/shader-replace, bin/fsr, options.ini)
TITLE_EXE=""         # the title's executable, in your own unpacked game folder
EXE=""               # vodka.exe to run (default: $LARP_DIR/bin/vodka.exe)
PROTON="$STEAM_DIR/compatibilitytools.d/Proton-CachyOS Latest"
SLR="$STEAM_DIR/steamapps/common/SteamLinuxRuntime_4"
MOUNT=""             # extra host folders the runtime must see, colon-separated
CONSOLE=series-x     # series-x or series-s
FRAME_RATE=60        # 30, 40, 60
STREAM_BUDGET=""     # MB, empty for the game's own
INTRO=0              # 1 keeps the intro video
DRIVER_JSON=""       # a Vulkan ICD json to use instead of the system's (e.g. a patched RADV)
SWITCHES=""          # extra NAME=value environment for vodka.exe (LARP_* switches, RADV_*, ...)
[ -f "$CONF" ] && . "$CONF"

[ -n "$LARP_DIR" ] || { echo "set LARP_DIR in $CONF (the Larp runtime folder)"; exit 1; }
EXE=${EXE:-$LARP_DIR/bin/vodka.exe}
[ -x "$PROTON/proton" ] || { echo "no Proton at $PROTON (set PROTON in $CONF)"; exit 1; }
[ -x "$SLR/_v2-entry-point" ] || { echo "no Steam Linux Runtime 4 at $SLR: install 'Steam Linux Runtime 4.0' in Steam"; exit 1; }

win() { local p; p=$(readlink -f "$1"); printf 'Z:%s' "${p//\//\\}"; }

mkdir -p "$STATE/compatdata"
export STEAM_COMPAT_CLIENT_INSTALL_PATH=$STEAM_DIR STEAM_COMPAT_DATA_PATH=$STATE/compatdata
export STEAM_COMPAT_INSTALL_PATH=$LARP_DIR
mounts=$LARP_DIR:$STATE:$REPO
[ -n "$TITLE_EXE" ] && mounts=$mounts:$(dirname "$(readlink -f "$TITLE_EXE")")
[ -n "$MOUNT" ] && mounts=$mounts:$MOUNT
[ -n "$DRIVER_JSON" ] && mounts=$mounts:$(dirname "$(readlink -f "$DRIVER_JSON")")
export STEAM_COMPAT_MOUNTS=$mounts
unset LD_LIBRARY_PATH
slr() { "$SLR/_v2-entry-point" --verb=run -- "$PROTON/proton" "$@"; }

mode=${1:-play}; [ $# -gt 0 ] && shift
if [ "$mode" = init ]; then
    slr run cmd.exe /d /c ver
    exit
fi

# vkd3d-proton's d3d12 and dxgi; Microsoft's d3dcompiler_47.dll beside vodka.exe (Wine's own fails some shaders).
export WINEDLLOVERRIDES='d3d12,d3d12core,dxgi=n;d3dcompiler_47=n,b;winemenubuilder.exe=d'
[ -f "$(dirname "$EXE")/d3dcompiler_47.dll" ] ||
    echo "warning: no d3dcompiler_47.dll beside $EXE: Wine's compiler fails some of larp's shaders" >&2
[ -f "$(dirname "$EXE")/d3d12core.dll" ] ||
    echo "warning: no vkd3d-proton beside $EXE: Proton's own crashes RADV on one of larp's shaders (run build-vkd3d.sh)" >&2
[ -n "$DRIVER_JSON" ] && export VK_DRIVER_FILES=$DRIVER_JSON

if [ "$mode" = run ]; then
    cd "$LARP_DIR" || exit 1
    slr runinprefix "$EXE" "$@"
    exit
fi
[ "$mode" = play ] || { echo "usage: larp.sh init | play [NAME=value...] | run <vodka.exe arguments>"; exit 1; }

[ -f "$TITLE_EXE" ] || { echo "no title executable at TITLE_EXE='$TITLE_EXE' (set it in $CONF)"; exit 1; }
[ -d "$STATE/compatdata/pfx" ] || { echo "no prefix yet: run '$0 init' first"; exit 1; }
case "$FRAME_RATE" in 30|40|60) ;; *) echo "FRAME_RATE is 30, 40 or 60"; exit 1;; esac
case "$CONSOLE" in series-x|series-s) ;; *) echo "CONSOLE is series-x or series-s"; exit 1;; esac

# Only these switches: none taken over from the shell this is started in (as launch.ps1).
for k in $(env | grep -o '^LARP_[A-Z0-9_]*'); do unset "$k"; done
mkdir -p "$LARP_DIR/cache" "$LARP_DIR/data" "$LARP_DIR/logs"
export LARP_CACHE_DIR=$(win "$LARP_DIR/cache") LARP_DATA_DIR=$(win "$LARP_DIR/data")
export LARP_FRAME_RATE=$FRAME_RATE
export LARP_DLSS_PATH=$(win "$LARP_DIR/bin/dlss") LARP_FSR_PATH=$(win "$LARP_DIR/bin/fsr")
# shellcheck disable=SC2086
for kv in $SWITCHES "$@"; do case "$kv" in *=*) export "$kv";; esac; done

args=(run "$(win "$TITLE_EXE")" --execute)
[ "$CONSOLE" = series-s ] && args+=(--console series-s)
[ -n "$STREAM_BUDGET" ] && args+=(--stream-budget "$STREAM_BUDGET")
args+=(--)
[ "$INTRO" = 1 ] || args+=(-skipToIIS)

log=$LARP_DIR/logs/play.log
echo "title:  $TITLE_EXE, as an Xbox $CONSOLE"
echo "proton: $PROTON"
echo "exe:    $EXE"
echo "log:    $log"
# While the game runs the PC neither sleeps nor counts as idle.
inhibit=()
command -v systemd-inhibit >/dev/null && inhibit=(systemd-inhibit --what=sleep:idle --who=larp "--why=game running")
cd "$LARP_DIR" || exit 1
"${inhibit[@]}" "$SLR/_v2-entry-point" --verb=run -- "$PROTON/proton" runinprefix "$EXE" "${args[@]}" 2>&1 | tee "$log"
code=${PIPESTATUS[0]}
echo "exit $code"
exit "$code"
}
