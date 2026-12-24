#!/usr/bin/env bash
# Disable the Google Live Translate dispatcher and remove its request body.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB SILENCE LIVE TRANSLATE' "$0" "$@"
fi
file="${1:?usage: silence_live_translate_tmb.sh dispatcher.cc}"

# Brackets are escaped so GNU sed treats [] as literal characters in the name.
sed -i '/^const size_t kMaxMessageSize = /d; /^constexpr char kUploadContentType\[\] = /d' "$file"

if grep -q 'TMB disables Live Translate requests' "$file"; then
  exit 0
fi

[[ $(grep -Fxc '    TranslateEventCallback callback) {' "$file") -eq 1 ]] || {
  printf 'silence: unexpected Live Translate function anchor in %s\n' "$file" >&2
  exit 1
}
[[ $(grep -Fxc 'void GoogleApiTranslationDispatcher::ResetURLLoaderFactory() {' "$file") -eq 1 ]] || {
  printf 'silence: unexpected Live Translate function end anchor in %s\n' "$file" >&2
  exit 1
}

sed -i '/^    TranslateEventCallback callback) {$/,/^}/c\    TranslateEventCallback callback) {\
  // TMB disables Live Translate requests.\
  EmitError(std::move(callback), "Live Translate is disabled in TMB.");\
  return;\
}' "$file"
