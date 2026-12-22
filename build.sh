#!/usr/bin/env bash
# Build and assemble the native ARM64 PortMaster package for The Drifter
# using your legally owned Windows GOG copy of the game (Unity 2020.3.49f1, Mono).
#
# Usage:
#   ./build.sh --game <dir-or-gog-installer.exe>
#              [--out <dir>] [--prebuilt <dir-with-arm64-runtime>] [--pmunity <checkout-dir>]
#
# Output:
#   <out>/The Drifter.sh
#   <out>/the-drifter/  (copy both to /roms/ports/ on your handheld)
set -euo pipefail

ROOT="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
GAME_SRC=""
OUT_DIR="$ROOT/out/portmaster"
PREBUILT_DIR="${DRIFTER_PREBUILT:-$ROOT/prebuilt/arm64}"
PMUNITY_DIR="${PMUNITY:-$ROOT/vendor/portmaster-unity}"
UNITY_VER="2020.3.49f1"
UNITYPY_URL="https://files.pythonhosted.org/packages/10/a4/5b1c786cae645d30c882eac7933ab7c8916e13f1a571bf7d0f2cdc942a52/unitypy-1.25.4.tar.gz"
TPK_SHA256="16f1f8b809d1cd3bc3aeebf0cd43ecd3690b326a7a88b2273e57bcd83f5df608"

while [ $# -gt 0 ]; do
  case "$1" in
    --game)     GAME_SRC="$2"; shift 2 ;;
    --out)      OUT_DIR="$2"; shift 2 ;;
    --prebuilt) PREBUILT_DIR="$2"; shift 2 ;;
    --pmunity)  PMUNITY_DIR="$2"; shift 2 ;;
    -h|--help)
      sed -n '2,11p' "$0"; exit 0 ;;
    *)
      echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

if [ -z "$GAME_SRC" ]; then
  if [ -d "$ROOT/src_win/TheDrifter_Data" ]; then
    GAME_SRC="$ROOT/src_win"
  elif [ -d "$ROOT/gamedata/TheDrifter_Data" ]; then
    GAME_SRC="$ROOT/gamedata"
  else
    echo "Error: pass --game <extracted The Drifter folder or GOG setup_the_drifter_*.exe>" >&2
    exit 2
  fi
fi

DOTNET="${DOTNET:-$(command -v dotnet || true)}"
if [ -z "$DOTNET" ]; then
  echo "Error: .NET 8 SDK ('dotnet') is required on PATH (or set DOTNET=/path/to/dotnet)." >&2
  exit 1
fi
for cmd in git curl python3 cargo gcc g++; do
  command -v "$cmd" >/dev/null 2>&1 || { echo "Error: '$cmd' is required." >&2; exit 1; }
done

WORK="$ROOT/work"
mkdir -p "$WORK" "$OUT_DIR/the-drifter/lib" "$OUT_DIR/the-drifter/data"

# 1. Extract or locate The Drifter game data
GAME_DIR=""
if [ -f "$GAME_SRC" ]; then
  command -v innoextract >/dev/null 2>&1 || { echo "Error: 'innoextract' is required to unpack GOG .exe installers." >&2; exit 1; }
  GAME_DIR="$WORK/extracted_game"
  echo "==> Unpacking The Drifter GOG installer..."
  rm -rf "$GAME_DIR" && mkdir -p "$GAME_DIR"
  innoextract -s -d "$GAME_DIR" "$GAME_SRC"
else
  GAME_DIR="$(cd "$GAME_SRC" && pwd -P)"
fi

DATA_DIR=""
for cand in "$GAME_DIR/TheDrifter_Data" "$GAME_DIR/app/TheDrifter_Data" "$GAME_DIR"; do
  if [ -f "$cand/globalgamemanagers" ] && [ -d "$cand/Managed" ]; then
    DATA_DIR="$cand"
    break
  fi
done
[ -n "$DATA_DIR" ] || { echo "Error: 'TheDrifter_Data' not found in $GAME_DIR" >&2; exit 1; }
echo "==> Using game data: $DATA_DIR"

# 2. Ensure portmaster-unity checkout exists
if [ ! -d "$PMUNITY_DIR/.git" ]; then
  echo "==> Cloning wild1walker/portmaster-unity..."
  mkdir -p "$(dirname "$PMUNITY_DIR")"
  git clone --depth 1 --recurse-submodules --shallow-submodules \
    https://github.com/wild1walker/portmaster-unity "$PMUNITY_DIR"
fi

# 3. Build host tools: pmu & pmhlslcc
PMU_BIN="$PMUNITY_DIR/setup-rs/target/release/pmu"
if [ ! -x "$PMU_BIN" ]; then
  echo "==> Building pmu (Rust host converter)..."
  (cd "$PMUNITY_DIR/setup-rs" && cargo build --release --bin pmu)
fi

PMHLSLCC_BIN="$PMUNITY_DIR/tools/hlslcc/out/pmhlslcc"
if [ ! -x "$PMHLSLCC_BIN" ]; then
  echo "==> Building pmhlslcc (DX11 -> GLES3 shader translator)..."
  "$PMUNITY_DIR/tools/hlslcc/build.sh"
fi

# 4. Ensure Python environment with UnityPy + lz4 for fix_ppv2_yflip.py
PY_BIN="${PYTHON:-python3}"
if ! "$PY_BIN" -c "import UnityPy, lz4.block" >/dev/null 2>&1; then
  VENV="$ROOT/.venv"
  if [ ! -x "$VENV/bin/python" ]; then
    echo "==> Creating Python venv with UnityPy and lz4..."
    python3 -m venv "$VENV"
    "$VENV/bin/pip" install --quiet --upgrade pip
    "$VENV/bin/pip" install --quiet "UnityPy==1.25.4" "lz4"
  fi
  PY_BIN="$VENV/bin/python"
fi

# 5. Obtain UnityPy lzma.tpk class database
TPK_FILE="$WORK/lzma.tpk"
if [ ! -f "$TPK_FILE" ]; then
  echo "==> Downloading UnityPy lzma.tpk class database..."
  curl -fsSL "$UNITYPY_URL" | tar -xzO unitypy-1.25.4/UnityPy/resources/lzma.tpk > "$TPK_FILE"
  echo "$TPK_SHA256  $TPK_FILE" | sha256sum -c -
fi
export PMU_TPK="$TPK_FILE"
export PMHLSLCC="$PMHLSLCC_BIN"

# 6. Fetch official Unity 2020.3.49f1 Android ARM64 player (~9 MB via range requests)
PLAYER_DIR="$WORK/player64"
if [ ! -f "$PLAYER_DIR/Variations/il2cpp/Release/Libs/arm64-v8a/libunity.so" ]; then
  echo "==> Fetching Unity $UNITY_VER ARM64 Android player..."
  "$PMU_BIN" player fetch "$UNITY_VER" "$PLAYER_DIR" --backend il2cpp --abi arm64-v8a --managed
fi

# 7. Build or reuse open-source ARM64 Linux runtime (ua_host, libil2cpp_mono.so, unity-2020.3-mbe Mono)
UA_HOST=""
LIBIL2CPP_MONO=""
LIBMONO=""
LIBPOSIX=""

if [ -x "$PREBUILT_DIR/ua_host" ] && [ -f "$PREBUILT_DIR/libil2cpp.so" ] && \
   [ -f "$PREBUILT_DIR/libmonobdwgc-2.0.so" ] && [ -f "$PREBUILT_DIR/libMonoPosixHelper.so" ]; then
  echo "==> Using prebuilt open-source ARM64 runtime from $PREBUILT_DIR"
  UA_HOST="$PREBUILT_DIR/ua_host"
  LIBIL2CPP_MONO="$PREBUILT_DIR/libil2cpp.so"
  LIBMONO="$PREBUILT_DIR/libmonobdwgc-2.0.so"
  LIBPOSIX="$PREBUILT_DIR/libMonoPosixHelper.so"
else
  command -v docker >/dev/null 2>&1 || {
    echo "Error: Docker (with linux/arm64 binfmt) is required to build the ARM64 runtime, or supply --prebuilt <dir>." >&2
    exit 1
  }
  UA_HOST="$PMUNITY_DIR/runtime/host/out/arm64/ua_host"
  LIBIL2CPP_MONO="$PMUNITY_DIR/runtime/mono64/out/arm64/libil2cpp_mono.so"
  MONO_WORK="$ROOT/.mono64"
  LIBMONO="$MONO_WORK/out/unity-2020.3-mbe/libmonobdwgc-2.0.so"
  LIBPOSIX="$MONO_WORK/out/unity-2020.3-mbe/libMonoPosixHelper.so"

  if [ ! -x "$UA_HOST" ]; then
    echo "==> Building ARM64 ua_host in Docker..."
    OPENH264=0 "$PMUNITY_DIR/runtime/build.sh"
  fi
  if [ ! -f "$LIBIL2CPP_MONO" ]; then
    echo "==> Building ARM64 libil2cpp_mono.so in Docker..."
    "$PMUNITY_DIR/runtime/mono64/build.sh"
  fi
  if [ ! -f "$LIBMONO" ]; then
    echo "==> Building Unity 2020.3 Mono runtime for ARM64 in Docker..."
    "$PMUNITY_DIR/tools/mono64/build-mono.sh" "$UNITY_VER" "$MONO_WORK"
  fi
fi

# 8. Build DrifterPatcher
echo "==> Building DrifterPatcher..."
"$DOTNET" build "$ROOT/tools/DrifterPatcher/DrifterPatcher.csproj" -c Release -v q -nologo
PATCHER_DLL="$ROOT/tools/DrifterPatcher/bin/Release/net8.0/DrifterPatcher.dll"

# 9. Convert DX11 shaders to GLES 3.00 and textures to native Mali ASTC
echo "==> Converting DX11 shaders (GLES 3.00) and textures (ASTC)..."
printf '{"shaders":{"from":["d3d11"]}}\n' > "$WORK/convert.json"
rm -rf "$WORK/converted"
"$PMU_BIN" convert "$DATA_DIR" "$WORK/converted" --config "$WORK/convert.json" --steps shaders,textures

# 10. Stage assets, fix PostProcessing v2 Y-flips, patch Assembly-CSharp.dll & InControl.dll, and pack APK
echo "==> Staging assets and applying shader + assembly patches..."
rm -rf "$WORK/staged_data"
cp -a "$DATA_DIR" "$WORK/staged_data"

# Overlay converted shader/texture assets (skipping .pmunity.json metadata)
(cd "$WORK/converted" && find . -type f ! -name '.pmunity.json' -print0) | while IFS= read -r -d '' rel; do
  mkdir -p "$WORK/staged_data/$(dirname "$rel")"
  cp -f "$WORK/converted/$rel" "$WORK/staged_data/$rel"
done

# Fix baked D3D11 UNITY_UV_STARTS_AT_TOP Y-flips in Hidden/PostProcessing/* shaders
"$PY_BIN" "$ROOT/tools/fix_ppv2_yflip.py" "$WORK/staged_data/sharedassets1.assets"

# Patch Assembly-CSharp.dll (offline Steamworks bypass + handheld controller lock),
# InControl.dll (Android platform detection), and Unity.Postprocessing.Runtime.dll
# (silence per-frame letterboxed-viewport warning spam on 4:3 mobile GPUs)
rm -f "$WORK/staged_data/Managed/Assembly-CSharp.dll" \
      "$WORK/staged_data/Managed/InControl.dll" \
      "$WORK/staged_data/Managed/Unity.Postprocessing.Runtime.dll"
"$DOTNET" "$PATCHER_DLL" \
  "$DATA_DIR/Managed/Assembly-CSharp.dll" \
  "$WORK/staged_data/Managed/Assembly-CSharp.dll"
"$DOTNET" "$PATCHER_DLL" --incontrol \
  "$DATA_DIR/Managed/InControl.dll" \
  "$WORK/staged_data/Managed/InControl.dll"
"$DOTNET" "$PATCHER_DLL" --postprocess \
  "$DATA_DIR/Managed/Unity.Postprocessing.Runtime.dll" \
  "$WORK/staged_data/Managed/Unity.Postprocessing.Runtime.dll"

echo "==> Packing Android ARM64 APK..."
rm -rf "$WORK/android"
"$PMU_BIN" android-data \
  --src "$WORK/staged_data" \
  --pkg "$PLAYER_DIR" \
  --mono64 \
  --out "$WORK/android" \
  --pack apk \
  --package com.powerhoof.thedrifter \
  --zip-dir "$WORK/android/zip"

# 11. Assemble final PortMaster output
echo "==> Assembling PortMaster folder in $OUT_DIR..."
rm -rf "$OUT_DIR/the-drifter"
mkdir -p "$OUT_DIR/the-drifter/lib" "$OUT_DIR/the-drifter/data"
cp -f "$ROOT/portmaster/The Drifter.sh" "$OUT_DIR/The Drifter.sh"
chmod 755 "$OUT_DIR/The Drifter.sh"
cp -f "$ROOT/portmaster/the-drifter/port.env" "$OUT_DIR/the-drifter/port.env"
cp -f "$ROOT/portmaster/the-drifter/drifter.ini" "$OUT_DIR/the-drifter/drifter.ini"
cp -f "$ROOT/portmaster/the-drifter/port.json" "$OUT_DIR/the-drifter/port.json"

cp -f "$WORK/android/zip/scratch.apk" "$OUT_DIR/the-drifter/scratch.apk"
cp -f "$WORK/android/zip/android_package.json" "$OUT_DIR/the-drifter/android_package.json"
cp -f "$WORK/android/zip/plugins.map" "$OUT_DIR/the-drifter/plugins.map"

cp -f "$UA_HOST" "$OUT_DIR/the-drifter/ua_host"
chmod 755 "$OUT_DIR/the-drifter/ua_host"
cp -f "$PLAYER_DIR/Variations/il2cpp/Release/Libs/arm64-v8a/libmain.so" "$OUT_DIR/the-drifter/lib/libmain.so"
cp -f "$PLAYER_DIR/Variations/il2cpp/Release/Libs/arm64-v8a/libunity.so" "$OUT_DIR/the-drifter/lib/libunity.so"
cp -f "$LIBIL2CPP_MONO" "$OUT_DIR/the-drifter/lib/libil2cpp.so"
cp -f "$LIBMONO" "$OUT_DIR/the-drifter/lib/libmonobdwgc-2.0.so"
cp -f "$LIBPOSIX" "$OUT_DIR/the-drifter/lib/libMonoPosixHelper.so"

echo ""
echo "DONE! Copy these to /roms/ports/ on your handheld:"
echo "  $OUT_DIR/The Drifter.sh"
echo "  $OUT_DIR/the-drifter/"
du -sh "$OUT_DIR/the-drifter"
