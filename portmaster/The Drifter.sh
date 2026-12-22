#!/bin/bash
# PORTMASTER: the-drifter.zip, The Drifter.sh

XDG_DATA_HOME=${XDG_DATA_HOME:-$HOME/.local/share}

if [ -d "/opt/system/Tools/PortMaster/" ]; then
  controlfolder="/opt/system/Tools/PortMaster"
elif [ -d "/opt/tools/PortMaster/" ]; then
  controlfolder="/opt/tools/PortMaster"
elif [ -d "$HOME/.config/PortMaster/" ]; then
  controlfolder="$HOME/.config/PortMaster"
elif [ -d "$XDG_DATA_HOME/PortMaster/" ]; then
  controlfolder="$XDG_DATA_HOME/PortMaster"
else
  controlfolder="/roms/ports/PortMaster"
fi

[ -f "$controlfolder/control.txt" ] && source "$controlfolder/control.txt"
[ -f "${controlfolder}/mod_${CFW_NAME}.txt" ] && source "${controlfolder}/mod_${CFW_NAME}.txt"
type get_controls >/dev/null 2>&1 && get_controls

SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
if [ -d "$SCRIPT_DIR/the-drifter" ]; then
  GAMEDIR="$SCRIPT_DIR/the-drifter"
else
  GAMEDIR="/${directory:-roms}/ports/the-drifter"
fi
cd "$GAMEDIR" || exit 1
mv -f "$GAMEDIR/log.txt" "$GAMEDIR/log.prev.txt" 2>/dev/null
> "$GAMEDIR/log.txt" && exec > >(tee "$GAMEDIR/log.txt") 2>&1
echo "The Drifter: ${CFW_NAME:-linux} on ${DEVICE_NAME:-$(uname -n)} (${DEVICE_ARCH:-$(uname -m)}), ${DISPLAY_WIDTH:-?}x${DISPLAY_HEIGHT:-?}, RAM $(awk '/MemTotal/{print int($2/1024)" MB"}' /proc/meminfo)"

if [ "$(uname -m)" != aarch64 ]; then
  type pm_message >/dev/null 2>&1 && pm_message "The Drifter requires a 64-bit ARM (aarch64) system (this one: $(uname -m))."
  sleep 8
  type pm_finish >/dev/null 2>&1 && pm_finish
  exit 1
fi

if [ ! -f "$GAMEDIR/scratch.apk" ] || [ ! -f "$GAMEDIR/lib/libunity.so" ] || [ ! -f "$GAMEDIR/lib/libmonobdwgc-2.0.so" ]; then
  type pm_message >/dev/null 2>&1 && pm_message "The Drifter game data or runtime libraries are missing in $GAMEDIR."
  sleep 8
  type pm_finish >/dev/null 2>&1 && pm_finish
  exit 1
fi

mkdir -p "$GAMEDIR/data"

# Wayland / Sway defaults (e.g. ArchR / ROCKNIX when launched via runemu.sh)
if [ -S "/var/run/0-runtime-dir/wayland-1" ]; then
  export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/var/run/0-runtime-dir}"
  export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-1}"
  export SDL_VIDEODRIVER="${SDL_VIDEODRIVER:-wayland}"
  export SDL_AUDIODRIVER="${SDL_AUDIODRIVER:-pulseaudio}"
  export MALI_WAYLAND_AFBC="${MALI_WAYLAND_AFBC:-0}"
fi

[ -n "${sdl_controllerconfig:-}" ] && export SDL_GAMECONTROLLERCONFIG="${SDL_GAMECONTROLLERCONFIG:-$sdl_controllerconfig}"
if [ -z "${SDL_GAMECONTROLLERCONFIG_FILE:-}" ] && [ -f "$controlfolder/gamecontrollerdb.txt" ]; then
  export SDL_GAMECONTROLLERCONFIG_FILE="$controlfolder/gamecontrollerdb.txt"
fi

export LD_LIBRARY_PATH="$GAMEDIR/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export UA_FPS="${UA_FPS:-0}"
export UA_GL_PROGCACHE=1
export UA_GL_ARENA=1
export UA_GLES_POOL=1
export UA_PRESENT_SYNC=end
export UA_PAD_NAME="${UA_PAD_NAME:-Microsoft X-Box 360 pad}"
export UA_TOUCH="${UA_TOUCH:-0}"

# On displays taller than 720p (e.g. 1920x1080), cap render size to 1280x720
# (exact 4x scale of the 320x180 pixel art) so the 3-pass CRT holds 60 FPS.
# On 720p and 480p displays, render natively at display resolution.
if [ -z "${UA_RENDER_SIZE:-}" ] && [ "${DISPLAY_HEIGHT:-0}" -gt 720 ] 2>/dev/null; then
  export UA_RENDER_SIZE=1280x720
fi

[ -f "$GAMEDIR/port.env" ] && source "$GAMEDIR/port.env"

chmod +x "$GAMEDIR/ua_host" 2>/dev/null || true

if [ -n "${GPTOKEYB2:-}" ]; then
  $GPTOKEYB2 "ua_host" -c "$GAMEDIR/drifter.ini" &
fi
type pm_platform_helper >/dev/null 2>&1 && pm_platform_helper "$GAMEDIR/ua_host"

./ua_host "$GAMEDIR"
rc=$?
echo "The Drifter exited ($rc)"

type pm_finish >/dev/null 2>&1 && pm_finish
exit $rc
