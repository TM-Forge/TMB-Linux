#!/usr/bin/env bash
# Owner: Time And Time Studio
# Date: 2026-10-09 08:50 +0700

# Stages a distributable TMA directory: strip the binary, copy the resources.
#
# Chromium never strips its own output on Linux — `enable_stripping` is only
# referenced from build/config/apple/ — so on this platform stripping is a
# packaging step you run yourself. It is by far the largest single saving:
# the symbol table alone is ~140 MB of the binary.
#
# The staged copy lands in this repository's build/ directory by default, not
# in the Chromium checkout: the build tree is disposable, the staged copy is
# what you keep or ship.
#
# Usage:
#   scripts/package_tma.sh [output-dir]
#
# Arguments:
#   output-dir    default: <this repository>/build
#
# Environment:
#   CHROMIUM_SRC  Chromium src/ directory. Default: $HOME/chromium/src
#   TMA_OUT       GN output directory.     Default: <chromium-src>/out/Default

set -euo pipefail

log() { tma_log_err "$@"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

source "$SCRIPT_DIR/tma_conf.sh"
source "$SCRIPT_DIR/tma_ui.sh"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../../.." && pwd)"
tma_ui_bootstrap 'TMA TOOL package_tma' "$REPO_ROOT" "$REPO_ROOT/App/TMB/package_tma.log" "$0" "$@"
tma_ui_begin 'TMA TOOL package_tma'
tma_plan_singleton "action-${BASHPID}-package_tma" 'TMA TOOL package_tma'

CHROMIUM_SRC="${CHROMIUM_SRC:-$HOME/chromium/src}"
TMA_OUT="${TMA_OUT:-$CHROMIUM_SRC/out/Default}"

# The build produced these names from tmb.conf; see //tma/BUILD.gn. Reading the
# file again here rather than hardcoding "tma" is what keeps a rename from
# leaving a package full of files under the old name.
APP="$(tma_conf_name)"

DIST="${1:-${TMOS_APP_WORK_ROOT:-$PROJECT_ROOT/../../work/apps}/TMA/stage}"

EXE="$TMA_OUT/$APP"
PAK="$TMA_OUT/content_shell.pak"

[[ -x "$EXE" ]] || die "$EXE not found; run scripts/build_tma.sh first"
[[ -f "$PAK" ]] || die "$PAK not found; run scripts/build_tma.sh first"

bytes() { # bytes <file> -> "12345678 B (117.7 MB)"
  local n
  n="$(stat -c '%s' "$1")"
  awk -v n="$n" 'BEGIN { printf "%d B (%.1f MB)", n, n / 1048576 }'
}

mkdir -p "$DIST"

# App bundles carry their own artwork; browser icons belong only to TMB.
if [[ "$APP" != tmb ]]; then
  rm -f -- "$DIST/browser.svg" "$DIST/tmb.svg" "$DIST/$APP.svg"
fi


field_err "staging" "$DIST"
cp -f "$EXE"   "$DIST/$APP"
cp -f "$PAK"   "$DIST/content_shell.pak"

# Runtime files that must sit next to the binary. Chromium resolves them
# relative to /proc/self/exe, so a staged copy without them dies at startup
# with "Invalid file descriptor to ICU data received" — icudtl.dat in
# particular. This is the same set Chrome's own Linux packaging ships.
# (.TOC files are link-time artifacts; libtest_*, libVkLayer_* and
# libVkICD_* are test/validation only, and the qt shims are optional.)
runtime_files=(
  icudtl.dat               # ICU data, 10.8 MB — without it the process aborts
  snapshot_blob.bin        # V8 external startup data (gin/v8_initializer.cc:
                           #   kSnapshotFileName) — without it: "Error loading
                           #   V8 startup snapshot file", then the zygote dies
  v8_context_snapshot.bin  # V8 context snapshot, second of the two
  # ANGLE's libEGL.so and libGLESv2.so are not shipped. ANGLE is not optional
  # -- gpu/ipc/service/gpu_init.cc:516 initializes GL on every GPU process
  # start -- but it is linked into the binary rather than loaded, so the
  # process maps neither these two copies nor Mesa's /usr/lib64/libEGL.so.1.
  # Read off /proc/<pid>/maps with WebGL off and --use-angle=vulkan set: no
  # libEGL, no libGL, no libGLdispatch -- Vulkan loaders, Vulkan ICDs and what
  # those link in, and that is all. That also retires the old "the next
  # machine may have neither" reasoning: no host maps them to be without.
  #
  # libvulkan.so.1 stays: VulkanInstance::Initialize dlopen()s it by name
  # (gpu/vulkan/vulkan_instance.cc:122) and the VulkanImplementationWayland
  # path resolves exactly "libvulkan.so.1" (vulkan_implementation_wayland.cc:
  # 42). Without it ANGLE and Dawn both fail to find Vulkan and the GPU process
  # exits during initialization -- measured, not assumed.
  libvulkan.so.1           # the Vulkan loader
)
staged_runtime=0
for f in "${runtime_files[@]}"; do
  if [[ -e "$TMA_OUT/$f" ]]; then
    cp -a "$TMA_OUT/$f" "$DIST/"
    staged_runtime=$((staged_runtime + 1))
  else
    log "  note: $f is not in $TMA_OUT; skipped"
  fi
done
raw="$(bytes "$DIST/$APP")"
field_err "stripping" "$DIST/$APP"
strip "$DIST/$APP"
stripped="$(bytes "$DIST/$APP")"

log ""
log "  $APP, unstripped   $raw"
log "  $APP, stripped     $stripped"
log "  runtime files     $staged_runtime"

log ""
log "  content_shell.pak $(bytes "$DIST/content_shell.pak")"
log ""
field_err "total" "$(du -sh --apparent-size "$DIST" | cut -f1) in $DIST"
field_err "run it with" "$DIST/$APP   (needs a Wayland session)"
tma_artifact "$DIST"
