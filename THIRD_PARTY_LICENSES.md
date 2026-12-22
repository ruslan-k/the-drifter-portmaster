# Third-Party Components and Licenses

This port relies on the following open-source projects and components. None of the copyrighted
game assets of *The Drifter* (Powerhoof) or Unity Technologies proprietary player binaries are
stored in this repository.

## Open-Source Components

- **[portmaster-unity](https://github.com/wild1walker/portmaster-unity)** — MIT License
  Provides `ua_host` (native Linux ARM64 ELF/JNI/SDL2 host), `libil2cpp_mono.so` (IL2CPP-to-Mono
  bridge), `pmu` (Unity asset/shader/texture/APK converter), and `pmhlslcc` front end.
- **[libhybris](https://github.com/libhybris/libhybris)** — Apache-2.0 License
  Bionic/glibc dynamic linker compatibility used inside `ua_host`.
- **[Unity-Technologies/mono](https://github.com/Unity-Technologies/mono)** (`unity-2020.3-mbe`) — MIT / LGPL-2.1
  ARM64 Linux Mono runtime (`libmonobdwgc-2.0.so`, `libMonoPosixHelper.so`).
- **[Unity-Technologies/HLSLcc](https://github.com/Unity-Technologies/HLSLcc)** — MIT License
  Translates Windows Direct3D 11 (`DXBC`) shader bytecode to OpenGL ES 3.00 (`GLSL ES`).
- **[Mono.Cecil](https://github.com/jbevain/cecil)** — MIT License
  Used by `DrifterPatcher` to patch `Assembly-CSharp.dll` and `InControl.dll`.
- **[UnityPy](https://github.com/K0lb3/UnityPy)** (`resources/lzma.tpk` class database and Python library) — MIT License
  Used by `pmu` and `fix_ppv2_yflip.py` to read and patch Unity 2020.3 serialized files.
- **[python-lz4](https://github.com/python-lz4/python-lz4)** — BSD-3-Clause License
  Used by `fix_ppv2_yflip.py` to decompress and recompress Unity shader blobs.

## Proprietary Components Not Included

- **The Drifter** — Copyright Powerhoof. Users must supply their own legally owned Windows copy.
- **Unity 2020.3.49f1 Android Player** (`libunity.so`, `libmain.so`, engine modules) — Copyright
  Unity Technologies. Downloaded directly from Unity's official release servers during local
  packaging by `build.sh`.
