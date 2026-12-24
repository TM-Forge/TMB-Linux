# TMB-Linux — Time Mini Browser

Standalone Chromium browser for TMOS Linux with bundled H.264/VA-API media support.

## Overview

TMB is the full `//chrome` browser of the TMOS-Ecosystem. It builds on GitHub Actions and publishes a release archive containing the browser, Widevine CDM when available, and the embedded FFmpeg + libva + AMD-only Mesa runtime. Other apps can fetch the TMB-Linux release for its media runtime instead of rebuilding it.

## Features

- Full tabbed Chromium browser with TMB branding and UI.
- URL handoff from other apps and desktop files: `tmb URL`, `tmb --open-url URL`, `tmb-open-url URL`, desktop `%U`.
- Chromium built with its own static FFmpeg: `media_use_ffmpeg = true`, `ffmpeg_branding = "Chrome"`, `proprietary_codecs = true` for embedded H.264/AAC.
- Embedded runtime: FFmpeg `n9.1`, libva `2.24.1`, AMD-only Mesa `26.3.2` (radeonsi VA-API/DRI + RADV Vulkan).
- Bundled Widevine CDM and local privacy/shields patches.
- English UI, TMB assets/fonts kept private to the app.

## Requirements

- Linux x86_64 with a Wayland session.
- GitHub Actions runner for builds (`ubuntu-24.04`).
- Node.js 18+ for packaging metadata scripts.
- AMD GPU with VA-API for hardware H.264; software fallback uses embedded Chromium FFmpeg.

## Run

```bash
./tmb https://example.com
./tmb --open-url https://example.com
./tmb-open-url https://example.com
```

The launcher sets `LD_LIBRARY_PATH`, `LIBVA_DRIVERS_PATH`, `LIBGL_DRIVERS_PATH`, `GBM_BACKENDS_PATH`, `VK_DRIVER_FILES` and EGL vendor paths to `runtime/` so the browser does not use system FFmpeg/libva/Mesa packages.

## Build on GitHub

All release builds run in GitHub Actions; no local Chromium/media build is required for dependent apps.

- Repository: `https://github.com/TMOS-Ecosystem/TMB-Linux`
- Workflow: `.github/workflows/build-release.yml`
- Trigger: `workflow_dispatch` or a `v*` tag push.
- Output asset: `tmb-linux-<version>.tar.gz` (+ `.sha256`).

## Release assets

`tmb-linux-<version>.tar.gz` contains a top-level `tmb-<version>/` directory with:

- `tmb`, `tmb-bin`, `TMB.desktop`, `tmb.svg`, `icudtl.dat`, resources and locales
- `WidevineCdm/` when prepared
- `runtime/ffmpeg/` — `ffmpeg`, `ffprobe`, `ffplay`, `libav*`, `libsw*`, `libva`, headers/pkg-config and manifest
- `runtime/mesa/` — AMD-only `radeonsi` VA-API/DRI, RADV Vulkan, EGL/GBM, drirc and ICD JSON
- `libvulkan.so.1`

## Configuration

`tmb.conf` defines the browser identity and startup defaults. The launcher also honors `TMB_SRC`, `TMB_OUT` and `TMOS_APP_WORK_ROOT` during GitHub builds.

| Variable | Default | Description |
|---|---|---|
| `TMB_SRC` | `$HOME/chromium-tmb/src` | TMB Chromium checkout path. |
| `TMB_OUT` | `$TMB_SRC/out/TMB` | GN output directory. |
| `TMB_DIST` | `$TMOS_APP_WORK_ROOT/TMB/browser` | Staged browser output directory. |
| `TMOS_MEDIA_RUNTIME_SOURCE` | unset | Prebuilt `runtime/` directory supplied by the workflow. |

## Related repositories

- [TMA-Linux](https://github.com/TMOS-Ecosystem/TMA-Linux)
- [TMG-Linux](https://github.com/TMOS-Ecosystem/TMG-Linux)
- [TML-Linux](https://github.com/TMOS-Ecosystem/TML-Linux)
- [TMS-Linux](https://github.com/TMOS-Ecosystem/TMS-Linux)
- [TMSystem](https://github.com/TMOS-Ecosystem/TMSystem)

## License

GPL-3.0-or-later. See [LICENSE](LICENSE).
