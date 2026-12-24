#!/usr/bin/env bash
# TMB runtime launcher.
#
# Passes through browser arguments and normalises the URL-open command that
# other apps use:
#
#   tmb https://example.com
#   tmb --open-url https://example.com
#   tmb --open-url=https://example.com
#
# A bare URL or --open-url is handed to Chromium as a URL argument. Chromium's
# process singleton forwards it to an already-running TMB window (opening a
# tab there) or starts TMB on that URL if none is running.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export FONTCONFIG_FILE="${FONTCONFIG_FILE:-$HERE/fonts.conf}"

# TMB embeds FFmpeg n9.1, libva and AMD-only Mesa in runtime/ so H.264
# decoding/encoding and VA-API/Vulkan never depend on the system media stack.
RUNTIME="$HERE/runtime"
if [[ -d "$RUNTIME" ]]; then
  export TMOS_MEDIA_RUNTIME_ROOT="$RUNTIME"
  export TMS_RUNTIME_ROOT="$RUNTIME"
  export LD_LIBRARY_PATH="$RUNTIME/ffmpeg/lib:$RUNTIME/mesa/lib64${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
  export LIBVA_DRIVER_NAME=radeonsi
  export LIBVA_DRIVERS_PATH="$RUNTIME/mesa/lib64/dri"
  export LIBGL_DRIVERS_PATH="$RUNTIME/mesa/lib64/dri"
  export GBM_BACKENDS_PATH="$RUNTIME/mesa/lib64/gbm"
  export __EGL_VENDOR_LIBRARY_FILENAMES="$RUNTIME/mesa/share/glvnd/egl_vendor.d/50_mesa.json"
  export VK_DRIVER_FILES="$RUNTIME/mesa/share/vulkan/icd.d/radeon_icd.x86_64.json"
  export VK_ICD_FILENAMES="$VK_DRIVER_FILES"
  export TMS_FFMPEG="$RUNTIME/ffmpeg/bin/ffmpeg"
  export TMS_FFPROBE="$RUNTIME/ffmpeg/bin/ffprobe"
  export TMS_FFPLAY="$RUNTIME/ffmpeg/bin/ffplay"
  unset LD_PRELOAD LD_AUDIT LD_ORIGIN_PATH
fi

args=()
while (($# > 0)); do
  case "$1" in
    --open-url)
      shift
      if (($# == 0)) || [[ -z "$1" ]]; then
        echo "tmb: --open-url requires a URL" >&2
        exit 2
      fi
      args+=("$1")
      shift
      ;;
    --open-url=*)
      url="${1#--open-url=}"
      if [[ -z "$url" ]]; then
        echo "tmb: --open-url requires a URL" >&2
        exit 2
      fi
      args+=("$url")
      shift
      ;;
    *)
      args+=("$1")
      shift
      ;;
  esac
done

exec "$HERE/tmb-bin" --lang=en-US ${args[@]+"${args[@]}"}
