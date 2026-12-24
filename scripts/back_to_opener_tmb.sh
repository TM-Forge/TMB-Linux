#!/usr/bin/env bash
# Make Back from a newly opened link tab return to its opener in one click.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB BACK TO OPENER' "$0" "$@"
fi
src="${1:?usage: back_to_opener_tmb.sh chromium-src}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

features="$src/chrome/browser/ui/tabs/features.cc"
commands="$src/chrome/browser/ui/browser_commands.cc"

if ! grep -Fq 'TMB enables Back-to-Opener for links opened in a new tab.' "$features"; then
  sed -i \
    's@BASE_FEATURE(kBackToOpener, base::FEATURE_DISABLED_BY_DEFAULT);@// TMB enables Back-to-Opener for links opened in a new tab.\nBASE_FEATURE(kBackToOpener, base::FEATURE_ENABLED_BY_DEFAULT);@' \
    "$features"
fi

if ! grep -Fq 'TMB returns to the opener before the bundled blank new-tab entry.' "$commands"; then
  awk '
    !done && $0 == "  // Try regular back navigation first." {
      print "  // TMB returns to the opener before the bundled blank new-tab entry.";
      print "  auto& controller = web_contents->GetController();";
      print "  if (controller.GetEntryCount() <= 2 &&";
      print "      back_to_opener::BackToOpenerController::CanGoBackToOpener(";
      print "          web_contents)) {";
      print "    back_to_opener::BackToOpenerController::GoBackToOpener(web_contents);";
      print "    return;";
      print "  }";
      print "";
      print;
      done = 1;
      next;
    }
    { print }
    END { if (!done) exit 3 }
  ' "$commands" > "$work/edit"
  cp "$work/edit" "$commands"
fi

printf 'TMB Back-to-Opener enabled for newly opened link tabs.\n'
