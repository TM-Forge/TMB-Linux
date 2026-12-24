#!/usr/bin/env bash
# Keep the disabled uploader's URL syntactically valid without a real endpoint.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB SILENCE MODEL QUALITY LOGS' "$0" "$@"
fi
file="${1:?usage: silence_model_quality_logs_tmb.sh model_quality_logs_uploader_service.cc}"
if grep -q 'model-quality.disabled.invalid' "$file"; then
  exit 0
fi
[[ $(grep -Fxc 'const char kOptimizationGuideServiceModelQualityDefaultURL[] =' "$file") -eq 1 ]] || {
  printf 'silence: unexpected model-quality URL anchor in %s\n' "$file" >&2
  exit 1
}
sed -i '/^const char kOptimizationGuideServiceModelQualityDefaultURL\[\] =$/,/^    "";$/c\const char kOptimizationGuideServiceModelQualityDefaultURL[] =\n    "https://model-quality.disabled.invalid/";' "$file"
