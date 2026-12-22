# The Drifter — PortMaster (ARM64 Native)

Native **ARM64 Linux** PortMaster port of **The Drifter** (by Powerhoof, Unity `2020.3.49f1`, Mono) for 64-bit handhelds — tested on both **Anbernic RG Vita PRO** (ROCKNIX, RK3576 / Mali-G52, 1920×1080 16:9) and **R36S 2 GB** (ArchR, RK3326 / Mali-G31, 640×480 4:3).

Runs natively on ARM64 via [wild1walker/portmaster-unity](https://github.com/wild1walker/portmaster-unity) (`ua_host` + `libil2cpp_mono.so` + ARM64 Unity 2020.3 Mono JIT + `HLSLcc` DX11→GLES3 shader translation + ASTC texture conversion) — **no Wine, no Box64, no Android OS**.

> **Important:** This repository contains **no copyrighted game files** and **no proprietary Unity binaries**. You must supply your own legally owned Windows GOG copy of *The Drifter*.

---

## Features

- **Smooth native ARM64 performance across 16:9 and 4:3 handhelds:**
  - **Anbernic RG Vita PRO (RK3576 / Mali-G52, 1080p):** Locked **59.4–60.6 FPS** (`~720 MiB` RSS, zero swap) with 3-pass CRT enabled. On `>720p` displays, the launcher automatically caps render size to `1280×720` (exact `4×` integer scale of the `320×180` pixel art, GPU-scaled to 1080p).
  - **R36S 2 GB (RK3326 / Mali-G31, 640×480 4:3):** **59.9–60.0 FPS** in normal scenes (`47–51 FPS` during 1080p VP8 intro video decode, `~520 MiB` PSS / `~695 MiB` RSS, zero swap). Renders natively at `640×480` (with 40 px top/bottom letterbox for the game's `16:10` minimum aspect ratio; the game automatically disables the CRT shader below 540p).
  - 520 textures converted to native Mali ASTC (`508 MB → 129 MB`).
- **Fixed PostProcessing v2 orientation & 4:3 mobile warning spam:**
  - `fix_ppv2_yflip.py` removes 153 baked Direct3D 11 `#if UNITY_UV_STARTS_AT_TOP` Y-flips across 18 `Hidden/PostProcessing/*` shaders after `HLSLcc` translation so gameplay renders right-side up alongside subtitles and UI, with full CRT phosphor mask and scanlines intact.
  - `DrifterPatcher --postprocess` silences `PostProcessLayer.OnPreCull()`'s per-frame non-fullscreen viewport `Debug.LogWarning` on mobile tile GPUs (`SystemInfo.usesLoadStoreActions`), eliminating continuous stack-trace GC hitches and megabytes of SD-card log spam on 4:3 letterboxed displays.
- **Full native gamepad support (`InControl` Android + handheld controller lock):** Patches `InControl.Utility.GetPlatformName()` in `InControl.dll` so `InControl` loads its native Android profile (`Xbox360AndroidUnityProfile`) instead of Windows button indices, locks `SystemInput.m_forceController = true` (preventing stray touch/pointer coordinates from kicking the game into mouse mode with a stuck cursor), and keeps `QuestMenuManager` gamepad focus active so every menu auto-selects its first button immediately. Every control — **Left Stick (Walk)**, **Right Stick (Look / Aim hotspots)**, **RT (Interact)**, **LT (Inventory Wheel)**, **Start (Menu)**, **Select (Skip Cutscene)**, and **D-Pad** — works seamlessly.
- **Offline Steamworks bypass (`DrifterPatcher`):** Neutralizes `SystemSteam` (`Enabled`, `Initialized`, `IsSteamDeck`, `GetStartupLanguage`, `Awake` `SteamAPI.Init()`) so the game boots cleanly offline without Steam and with zero exceptions.
- **Full audio & video support:** Native Vorbis/PCM voice acting and music via PipeWire/PulseAudio, plus VP8 intro video decoding.

---

## Requirements

### Handheld
- 64-bit ARM (`aarch64`) Linux handheld with **PortMaster** and **OpenGL ES 3.0+** (tested on **ROCKNIX** / RG Vita PRO and **ArchR** / R36S; works with external SD / symlinked ports).
- At least **1.5–2 GiB RAM** recommended (`~520 MiB` PSS / `~700 MiB` RSS in game; 1 GiB devices require zram/swap) and ~850 MB free storage.

### Build PC (Linux x86_64 or arm64)
- Your legally owned **Windows GOG** copy of *The Drifter* (`setup_the_drifter_*.exe` or extracted game folder; built with Unity `2020.3.49f1`, tested on v1.1.5 build `90125`).
- Tools: `.NET 8 SDK`, `Rust / cargo`, `gcc` / `g++`, `python3` (with `venv`), `git`, `curl`, and `innoextract` (if unpacking `.exe` installers directly).
- **Optional (fast path):** Download `The-Drifter-PortMaster-Runtime-v0.2.0.zip` (open-source ARM64 `ua_host`, `libil2cpp.so`, and Unity 2020.3 Mono — zero Unity or game files) from [GitHub Releases](https://github.com/ruslan-k/the-drifter-portmaster/releases/latest) and extract it to `prebuilt/arm64/` to skip building the ARM64 runtime in Docker.
- **Full from-source path:** `docker` with `linux/arm64` support (e.g. `qemu-aarch64` binfmt on x86_64, or native on arm64).

---

## Quick Start

### 1. Clone this repository

```bash
git clone https://github.com/ruslan-k/the-drifter-portmaster.git
cd the-drifter-portmaster
```

*(Optional, recommended to skip Docker compilation)* Download `The-Drifter-PortMaster-Runtime-v0.2.0.zip` from [Releases](https://github.com/ruslan-k/the-drifter-portmaster/releases/latest) and unpack into `prebuilt/arm64/`:

```bash
mkdir -p prebuilt/arm64
unzip The-Drifter-PortMaster-Runtime-v0.2.0.zip -d prebuilt/arm64
```

### 2. Build the PortMaster package from your GOG copy

From the GOG `.exe` installer:

```bash
./build.sh --game "/path/to/setup_the_drifter_1.1.5_(64bit)_(90125).exe"
```

Or from an already extracted Windows folder containing `TheDrifter_Data/`:

```bash
./build.sh --game "/path/to/The Drifter"
```

What `build.sh` does automatically:
1. Clones `wild1walker/portmaster-unity` (if not already present) and builds `pmu` and `pmhlslcc`.
2. Creates a local Python `.venv` with `UnityPy` + `lz4` (if not already installed), downloads UnityPy's `lzma.tpk` class database (verified by SHA-256), and fetches the official Unity `2020.3.49f1` Android ARM64 player (~9 MB) directly from Unity's public CDN.
3. Uses `prebuilt/arm64/` (or compiles `ua_host`, `libil2cpp_mono.so`, and `unity-2020.3-mbe` Mono in Docker).
4. Converts DX11 shaders to OpenGL ES 3.00 and textures to Mali ASTC via `pmu convert`.
5. Patches PostProcessing v2 vertical UV flips (`tools/fix_ppv2_yflip.py`), patches `Assembly-CSharp.dll` (Steamworks bypass + handheld controller lock), `InControl.dll` (Android platform detection), and `Unity.Postprocessing.Runtime.dll` (4:3 mobile viewport warning fix) via `DrifterPatcher`, and packs `scratch.apk`.
6. Outputs the ready-to-copy PortMaster package in `out/portmaster/`.

### 3. Install on your handheld

Copy `out/portmaster/The Drifter.sh` and `out/portmaster/the-drifter/` into your handheld's PortMaster ports folder (e.g., `/roms/ports/` or `/storage/roms/ports/` on ROCKNIX):

```bash
rsync -av "out/portmaster/The Drifter.sh" out/portmaster/the-drifter root@<handheld-ip>:/storage/roms/ports/
```

Refresh your Ports list in EmulationStation and launch **The Drifter**!

---

## Controls

The Drifter uses its native gamepad layout (`Xbox360AndroidUnityProfile`):

| Control | Action |
|---|---|
| **Left Stick** | Walk / Move / Menu navigation |
| **Right Stick** | Look / Aim hotspot cursor / Menu navigation |
| **RT (R2) / A** | Interact (`Use`) / Confirm dialogue / Skip dialogue line |
| **LT (L2)** | Inventory Wheel (`ShowInvWheel`) / Dialogue Back |
| **B / D-Pad Down** | Cancel / Unequip item (`ClearItem`) / Menu Back |
| **X** | Context action / Toggle inventory wheel |
| **Y** | Dialogue Topics |
| **L1 / R1** or **D-Pad Left / Right** | Previous / Next inventory item (and dialogue options) |
| **D-Pad Up** | Equip item |
| **Start** | Pause / Menu |
| **Select** | Skip Cutscene / Menu Back |
| **Select + Start** | Quit to EmulationStation (PortMaster hotkey) |

---

## Saves & Configuration

- **Saves & settings:** Stored under `ports/the-drifter/data/` (`shared_prefs/` and `files/`).
- **Logs:** Last run log is written to `ports/the-drifter/log.txt`.
- **Configuration (`ports/the-drifter/port.env`):**
  - `UA_RENDER_SIZE` — commented out by default; `The Drifter.sh` automatically sets `1280x720` on displays taller than `720p` (exact `4×` scale of `320×180` pixel art so 3-pass CRT holds 60 FPS on 1080p devices) and renders natively on `720p`/`480p` displays. Uncomment to force a specific size (e.g., `1920x1080` on faster GPUs).
  - `UA_PAD_NAME="Microsoft X-Box 360 pad"` — matches `InControl`'s `Xbox360AndroidUnityProfile`.
  - `UA_TOUCH=0` — touchscreen off by default so accidental taps don't move `Input.mousePosition` (set `1` to enable).
  - `UA_FPS=0` — set to `1` or `10` to log FPS/memory telemetry to `log.txt`.

---

## Project Layout

```text
├── build.sh                        # End-to-end automated builder
├── portmaster/
│   ├── The Drifter.sh              # PortMaster launcher script
│   └── the-drifter/
│       ├── drifter.ini             # gptokeyb2 exit-hotkey-only config
│       ├── port.env                # ua_host runtime configuration
│       └── port.json               # PortMaster metadata
├── tools/
│   ├── DrifterPatcher/             # Mono.Cecil patcher (Steamworks bypass, controller lock, InControl Android, 4:3 PostProcess fix)
│   ├── fix_ppv2_yflip.py           # Fixes D3D11->GLES3 PostProcessing v2 vertical UV flips
│   └── verify_portmaster.sh        # Repo & PortMaster sanity checker
├── LICENSE                         # MIT
└── THIRD_PARTY_LICENSES.md         # Third-party attributions & licenses
```

---

## Credits & Legal

- **The Drifter** is developed and published by **Powerhoof**. Support the developers on [GOG](https://www.gog.com/en/game/the_drifter) or [Steam](https://store.steampowered.com/app/1170570/The_Drifter/).
- Powered by **[wild1walker/portmaster-unity](https://github.com/wild1walker/portmaster-unity)** (`ua_host`, `libil2cpp_mono.so`, `pmu`, `pmhlslcc`).
- See [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md) for full license details.
