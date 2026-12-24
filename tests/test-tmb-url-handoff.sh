#!/usr/bin/env bash
# Verify TMB's launcher accepts URLs from other apps / desktop handlers.
set -euo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/tmb-url-test.XXXXXX")"
trap 'rm -rf -- "$tmp"' EXIT
mkdir -p "$tmp/runtime/ffmpeg/lib" "$tmp/runtime/mesa/lib64/dri" \
  "$tmp/runtime/mesa/share/vulkan/icd.d" "$tmp/runtime/mesa/share/glvnd/egl_vendor.d"
cp "$ROOT/scripts/tmb-launcher.sh" "$tmp/tmb"
cp "$ROOT/scripts/tmb-open-url.sh" "$tmp/tmb-open-url"
cat > "$tmp/tmb-bin" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$TMB_TEST_ARGS"
{
  printf 'LD_LIBRARY_PATH=%s\n' "${LD_LIBRARY_PATH:-}"
  printf 'LIBVA_DRIVER_NAME=%s\n' "${LIBVA_DRIVER_NAME:-}"
  printf 'LIBVA_DRIVERS_PATH=%s\n' "${LIBVA_DRIVERS_PATH:-}"
  printf 'LIBGL_DRIVERS_PATH=%s\n' "${LIBGL_DRIVERS_PATH:-}"
  printf 'GBM_BACKENDS_PATH=%s\n' "${GBM_BACKENDS_PATH:-}"
  printf 'VK_DRIVER_FILES=%s\n' "${VK_DRIVER_FILES:-}"
  printf 'TMS_FFMPEG=%s\n' "${TMS_FFMPEG:-}"
  printf 'TMS_FFPLAY=%s\n' "${TMS_FFPLAY:-}"
} > "$TMB_TEST_ENV"
STUB
chmod +x "$tmp/tmb" "$tmp/tmb-open-url" "$tmp/tmb-bin"
export TMB_TEST_ARGS="$tmp/args"
export TMB_TEST_ENV="$tmp/env"

expect_args() {
  local expected="$1"; shift
  "$tmp/tmb" "$@"
  local got
  got="$(tr '\n' ' ' < "$TMB_TEST_ARGS" | sed 's/ $//')"
  if [[ "$got" != "$expected" ]]; then
    printf 'FAIL expected [%s] got [%s]\n' "$expected" "$got" >&2
    exit 1
  fi
}

expect_args '--lang=en-US https://example.com' --open-url https://example.com
expect_args '--lang=en-US https://example.com' https://example.com
expect_args '--lang=en-US https://example.com/a?b=1' --open-url=https://example.com/a?b=1
"$tmp/tmb-open-url" https://example.org/path
got="$(tr '\n' ' ' < "$TMB_TEST_ARGS" | sed 's/ $//')"
[[ "$got" == '--lang=en-US https://example.org/path' ]] || { echo "FAIL open-url helper: $got" >&2; exit 1; }
if "$tmp/tmb" --open-url 2>/dev/null; then
  echo 'FAIL missing URL must be rejected' >&2
  exit 1
fi
grep -Fq 'LIBVA_DRIVER_NAME=radeonsi' "$TMB_TEST_ENV"
grep -Fq "LIBVA_DRIVERS_PATH=$tmp/runtime/mesa/lib64/dri" "$TMB_TEST_ENV"
grep -Fq "LIBGL_DRIVERS_PATH=$tmp/runtime/mesa/lib64/dri" "$TMB_TEST_ENV"
grep -Fq "GBM_BACKENDS_PATH=$tmp/runtime/mesa/lib64/gbm" "$TMB_TEST_ENV"
grep -Fq "VK_DRIVER_FILES=$tmp/runtime/mesa/share/vulkan/icd.d/radeon_icd.x86_64.json" "$TMB_TEST_ENV"
grep -Fq "LD_LIBRARY_PATH=$tmp/runtime/ffmpeg/lib:$tmp/runtime/mesa/lib64" "$TMB_TEST_ENV"
grep -Fq "TMS_FFMPEG=$tmp/runtime/ffmpeg/bin/ffmpeg" "$TMB_TEST_ENV"
grep -Fq "TMS_FFPLAY=$tmp/runtime/ffmpeg/bin/ffplay" "$TMB_TEST_ENV"
grep -Fq 'Exec=/opt/tmos/apps/tmb/tmb %U' "$ROOT/scripts/install_tmb_desktop.sh"
grep -Fq 'x-scheme-handler/http' "$ROOT/scripts/install_tmb_desktop.sh"
echo 'test-tmb-url-handoff: ok'
