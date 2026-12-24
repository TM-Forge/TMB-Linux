#!/usr/bin/env bash
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB VERIFY SCHEME' "$0" "$@"
fi

root="${1:?usage: verify_scheme_tmb.sh chromium-src}"
[[ -e "$root/.gn" ]] || { printf 'scheme: no source tree at %s\n' "$root" >&2; exit 1; }

die() { printf 'error: %s\n' "$*" >&2; exit 1; }

for spec in \
  'content/public/common/url_constants.h|kChromeUIScheme[] = "tmb"' \
  'components/url_formatter/url_fixer.cc|kChromeUIScheme[] = "tmb"' \
  'components/ukm/scheme_constants.cc|kChromeUIScheme[] = "tmb"' \
  'components/error_page/common/localized_error.cc|kChromeUIScheme[] = "tmb"' \
  'components/content_settings/core/browser/content_settings_utils.h|kChromeUIScheme[] = "tmb"' \
  'third_party/blink/renderer/platform/weborigin/security_origin.cc|protocol_ == "tmb"'; do
  rel=${spec%%|*}
  needle=${spec#*|}
  grep -Fq -- "$needle" "$root/$rel" || die "$rel does not carry $needle"
done
printf 'scheme: the constant and its clones all say tmb\n'

# Production sources may mention chrome:// in comments, but no live line may
# contain it. Exclude tests and platforms this Linux target does not build.
scan_roots=()
for top in chrome content components ui extensions net services gpu pdf third_party/blink google_apis; do
  [[ -d "$root/$top" ]] && scan_roots+=("$root/$top")
done
find "${scan_roots[@]}" \
  \( -type d \( -name ash -o -name chromeos -o -name chromecast -o -name ios \
     -o -name out -o -name test -o -name tests -o -name testing \
     -o -name unittests -o -name browser_tests -o -name devtools-frontend \) -prune \) -o \
  \( -type f \( -name '*.cc' -o -name '*.h' -o -name '*.mm' -o -name '*.hpp' \
     -o -name '*.ts' -o -name '*.js' -o -name '*.mjs' -o -name '*.html' -o -name '*.css' \) \
     -print0 \) |
  ( xargs -0 -r grep -nH 'chrome://' 2>/dev/null || true ) |
  awk '
    {
      line=$0
      if ($0 ~ /unittest|browsertest|uitest/) next
      sub(/^[^:]*:[0-9]+:/, "", line)
      sub(/^[[:space:]]+/, "", line)
      if (line ~ /^\/\// || line ~ /^\*/ || line ~ /^\/\*/ || line ~ /^#/) next
      print $0
      bad=1
    }
    END { exit bad }
  ' || die 'chrome:// remains in a production source line'
printf 'scheme: no chrome:// literal left in a non-comment production line\n'

find "$root" -type d \( -name third_party -o -name out -o -name ash -o -name chromeos \
  -o -name chromecast -o -name ios -o -name test -o -name tests -o -name testing \) -prune -o \
  -type f \( -name BUILD.gn -o -name '*.gni' \) -print0 |
  xargs -0 -r grep -nH 'chrome://' >/dev/null 2>&1 &&
  die 'chrome:// remains in a BUILD.gn or .gni host mapping'
printf 'scheme: no chrome:// host mapping left in a BUILD.gn or .gni\n'

for needle in chrome-untrusted:// chrome-extension:// chrome-error://; do
  grep -RIlF --exclude-dir=out --exclude-dir=.git -- "$needle" \
    "$root/content" "$root/chrome" >/dev/null 2>&1 ||
    die "$needle is missing; the scheme rewrite may have been too broad"
done
printf 'scheme: independent chrome schemes are intact\n'
