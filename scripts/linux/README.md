# Running larp on Linux (Proton, vkd3d-proton, RADV)

The Windows `vodka.exe` (VODKA 0.5.5) runs under Proton inside the Steam Linux Runtime, in a prefix of its own. Adapted from
[VIctory-Linux](https://github.com/LloydNicholson/VIctory-Linux/blob/main/scripts/linux/README.md)'s scripts.
Tested on CachyOS (kernel 7.3), RX 9070 XT, Mesa 26.3.1 (RADV), Proton-CachyOS 11.0 (20261015), with the
`v2026.12.05-amd-4.2` release `vodka.exe`.

## What it needs

- Steam with **Steam Linux Runtime 4.0** and **Proton-CachyOS 11** (or GE-Proton 11) in
  `~/.local/share/Steam/compatibilitytools.d` for `larp.sh`; or `umu-run` (below), which needs no Steam.
- The **Larp runtime folder** from a release zip (`bin/vodka.exe`, `bin/shader-replace`, `bin/fsr`, `bin/D3D12`,
  `options.ini`), laid out as `docs/setup-and-quickstart.md` shows. The build here
  (`scripts/linux/build.sh`) replaces its `bin/vodka.exe` and adds `bin/larp_pages.so`.
- Your own unpacked game folder (see `docs/setup-and-quickstart.md`); `TITLE_EXE` in `play.conf` names its
  executable. Nothing of the game is part of this repository.
- Microsoft's **`d3dcompiler_47.dll`** in the runtime folder's `bin/`, beside `vodka.exe` (e.g. from
  `winetricks d3dcompiler_47`'s cache): Wine's own compiler fails some of larp's shaders.
- **A newer vkd3d-proton** beside `vodka.exe`: `build-vkd3d.sh` (below).

## Known on Linux

- **Exit 3 a few seconds after the first screen** with the vkd3d-proton Proton ships (Proton-CachyOS 11 20261015,
  GE-Proton11-16): it turns some of larp's translated compute shaders (`23b874f86921fbbe`,
  `559fb027c6d5b1db`) into SPIR-V with unstructured loop exits (`spirv-val`: "exits the loop ... but not via a
  structured exit"). Mesa's `spirv_to_nir`
  refuses it and RADV 26.3.1 then dereferences a NULL shader (`radv_shader.c:547`, in `vkCreateComputePipelines`);
  Wine logs `err:vulkan:vkCreateComputePipelines Exception 0xc0000005 in Unix call` (seen with
  `WINEDEBUG=err+all,warn+seh`). vkd3d-proton's master with dxil-spirv's new structurizer (commit
  `71cae091`, 2026-11-25) makes valid SPIR-V of it: `build-vkd3d.sh` builds that and puts its `d3d12.dll` and
  `d3d12core.dll` beside `vodka.exe`, where Wine takes them over Proton's.
- **Faces and mouths** (from VIctory-Linux): the console's face shaders depend on the order of a wave's lanes across a
  group barrier, which the translated shader does not keep; on RADV in WGP mode the result can differ from the
  console's. `build-radv.sh` builds the system's Mesa version with `mesa/radv-cu-mode.patch.txt` into
  `~/.local/share/larp-proton/mesa-local` (the system's driver is not touched); then in `play.conf`
  `DRIVER_JSON=<the path it prints>` and `RADV_VICTORY_CU_MODE=1` in `SWITCHES`. Unset, the patched driver is the stock
  one. After a driver change larp makes its pipelines again (about two minutes behind the start screen).
- **Title pages mapped without the wineserver**: `build.sh` also builds `larp_pages.so` (from
  `crates/larp-hle/unix`), which `--install` puts beside `vodka.exe`. With it, larp under Wine shows the title's physical
  pages by `mremap` from a view of the whole section kept per allocation, in place of a view per mapping (each one a
  wineserver request under the lock over the process's memory map). The log says
  `title pages shown without the wineserver (larp_pages.so) loaded=true`. `LARP_DIRECT_PAGES=0` turns it off.

### xmem on Linux

The title always goes through larp's own `xmem` implementation
(`crates/larp-hle/src/modules/xmem.rs`), on Windows and on Linux alike:
`XMemVirtualAlloc`, `XMemAllocatePhysicalPages`, `XMemMapPhysicalPages`, the
scatter form and `XMemAlloc`/`XMemFree` are answered by the runtime, and the
GPU side (`crates/larp-gpu`) reads the same bytes. Two things are specific to
running that module under Wine:

- **Page mapping.** Windows needs a placeholder and a view per `XMemMapPhysicalPages`
  call. Under Wine every view made or taken away is a wineserver request that
  walks the server's list of the process's views under the lock over its memory
  map, and the title maps thousands of pages a second. `larp_pages.so` lets
  xmem keep one whole-section view per allocation and show its pages at the
  title's addresses with `mremap`, in one syscall and no wineserver request
  (`direct` in `xmem.rs`). It is on by default when the library is beside
  `vodka.exe`; `LARP_DIRECT_PAGES=0` restores the Windows path.
- **Where the pages come from.** xmem still backs each physical-page allocation
  with a pagefile section, exactly as on Windows. `larp_pages.so` only changes
  how the bytes are aliased into the title's address space; it does not copy
  them, and the GPU side continues to read the CPU addresses the title wrote.

`crates/larp-gpu/src/titleviews.rs` records the pages shown this way, so the
write guards (`watch.rs`) still see every address that aliases a block even
though `VirtualQuery` reports the mapping as private memory.

## Debugging

- To find a shader that Mesa refuses: `MESA_SPIRV_FAIL_DUMP_PATH=<folder> scripts/linux/larp.sh play`, then
  `spirv-val --target-env vulkan1.3 <folder>/*.comp`.
- Set `VKD3D_DEBUG=warn` and/or `WINEDEBUG=err+all,warn+seh` in `SWITCHES` for a run; the log is
  `$LARP_DIR/logs/play.log`.
- `LARP_DIRECT_PAGES=0` in `SWITCHES` compares against the Windows page-mapping path if the title misbehaves only
  with `larp_pages.so` loaded.

## Set up and play

1. Build vkd3d-proton once (needs `mingw-w64-gcc`, `meson`, `glslang`, `wine`'s `widl`):
   ```bash
   scripts/linux/build-vkd3d.sh
   ```
   If you would rather not build it, the official v3.2 or newer release's `x64/d3d12.dll` and
   `x64/d3d12core.dll` also go beside `vodka.exe` and are taken over Proton's.
2. Copy `play.conf.example.sh` to `~/.local/share/larp-proton/play.conf` and set `LARP_DIR`, `TITLE_EXE` and `PROTON`.
3. Make the prefix once, then play:
   ```bash
   scripts/linux/larp.sh init
   scripts/linux/larp.sh play
   ```
   The first start translates every shader (20 to 30 minutes, the bar at the top of the window); input is held
   until it is done. The log is `$LARP_DIR/logs/play.log`. `larp.sh play NAME=value` adds switches for one run
   (`LARP_*`, `VKD3D_DEBUG`, `WINEDEBUG`, ...). `larp.sh run <arguments>` runs `vodka.exe` with arguments as given
   (`larp.sh run config`).

### Without Steam (`umu-run`)

The Linux/Proton **FULL** runtime package ships its own `linux/` launcher
(`linux/setup.sh`, `linux/run.sh`, `linux/common.sh`), built around `umu-run`
and umu's own copy of Steam Linux Runtime 4 — no Steam install or
`SteamLinuxRuntime_4` folder needed. It reads `~/.config/larp/linux.env`:

```bash
mkdir -p ~/Games && unzip larp-*-linux-proton-FULL.zip -d ~/Games
# Point PROTONPATH at a Proton directory (GE-Proton 11 works) and
# LARP_GAME_EXE at the title in ~/.config/larp/linux.env, then:
~/Games/Larp/linux/setup.sh
~/Games/Larp/linux/run.sh
```

`linux/run.sh` uses `target/x86_64-pc-windows-msvc/release/vodka.exe` when run
from a source checkout, and `bin/vodka.exe` from a release package.
`scripts/linux/build.sh --install` puts this tree's build in the package's
`bin/`, so either launcher runs the same binary. `PROTONPATH=GE-Proton` with
`umu-run` fetches GE-Proton into `~/.local/share/Steam/compatibilitytools.d`
on first use.

`options.ini` is not read on Linux (it is read by `launch.ps1`): its settings are `play.conf`'s `CONSOLE`,
`FRAME_RATE`, `STREAM_BUDGET` and the `LARP_*` switches in `SWITCHES` (the example names each one's option).
`LARP_UPSCALER_SCALE` takes the ratio as a number (`0.667` quality, `0.58` balanced, `0.5` performance,
`0.333` ultra performance), unlike `upscaler_mode` in `settings.ini`, which takes the name.

## Build vodka.exe on Linux

The release `vodka.exe` runs as it is, without `larp_pages.so`. To build this tree's (needs `clang`, `lld`, `llvm`, rustup, and the MSVC CRT and
Windows SDK from [xwin](https://github.com/Jake-Shadle/xwin) in winsysroot style, `SDK=<folder>`):

```bash
scripts/linux/build.sh --install
```

`dxc` (`directx-shader-compiler`) compiles `shaders/replace`; without it the runtime folder's compiled ones are used
when the sources are unchanged.

## Credits

Adapted from [VIctory-Linux](https://github.com/LloydNicholson/VIctory-Linux)'s `scripts/linux` by Lloyd Nicholson and
contributors (GPL-3.0-or-later): the Proton and Steam Linux Runtime launch, `build-radv.sh` and its Mesa patch, and the
page mapping of `larp_pages.so`. This folder is GPL-3.0-or-later, as the rest of the repository.
