#!/usr/bin/env bash
# Keep the test URL syntactically valid without retaining a Google endpoint.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB SILENCE SAFE SEARCH STUB' "$0" "$@"
fi
file="${1:?usage: silence_safe_search_stub_tmb.sh stub_url_checker.cc}"
if grep -q 'safe-search.disabled.invalid' "$file"; then
  exit 0
fi
grep -Fq 'https://safesearch.googleapis.com/v1:classify' "$file" || {
  printf 'silence: expected Safe Search stub URL was not found in %s\n' "$file" >&2
  exit 1
}
sed -i 's|https://safesearch.googleapis.com/v1:classify|https://safe-search.disabled.invalid/v1:classify|' "$file"
