#!/usr/bin/env bash
# TMB does not interrupt downloads only because local file-type checks cannot
# obtain a Safe Browsing verdict. Server verdicts and policy blocks still apply.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB SILENCE UNVERIFIED DOWNLOAD WARNING' "$0" "$@"
fi

src="${1:?usage: silence_unverified_download_warning_tmb.sh chromium-src}"
target="$src/chrome/browser/download/download_target_determiner.cc"
delegate="$src/chrome/browser/download/chrome_download_manager_delegate.cc"
ui="$src/chrome/browser/ui/download/download_bubble_security_view_info.cc"

replace_once() {
  node "$(dirname -- "${BASH_SOURCE[0]}")/patch-tmb-source.cjs" replaceOnce "$@"
}

replace_once "$target" \
  '  if (danger_type_ == download::DOWNLOAD_DANGER_TYPE_NOT_DANGEROUS) {\n    danger_type_ = download::DOWNLOAD_DANGER_TYPE_DANGEROUS_FILE;\n  }' \
  '  // TMB suppresses extension-only download warnings.' \
  'TMB suppresses extension-only download warnings.'

replace_once "$target" \
  '  if (danger_level_ != DownloadFileType::NOT_DANGEROUS &&\n      danger_type_ == download::DOWNLOAD_DANGER_TYPE_NOT_DANGEROUS) {\n    danger_type_ = download::DOWNLOAD_DANGER_TYPE_DANGEROUS_FILE;\n  }' \
  '  // TMB suppresses extension-only download warnings after history lookup.' \
  'TMB suppresses extension-only download warnings after history lookup.'

replace_once "$delegate" \
  '      } else {\n        item->OnContentCheckCompleted(\n            download::DOWNLOAD_DANGER_TYPE_DANGEROUS_FILE,\n            download::DOWNLOAD_INTERRUPT_REASON_NONE);\n      }' \
  '      } else {\n        // TMB allows file-type-only downloads when no Safe Browsing verdict exists.\n        item->OnContentCheckCompleted(\n            download::DOWNLOAD_DANGER_TYPE_NOT_DANGEROUS,\n            download::DOWNLOAD_INTERRUPT_REASON_NONE);\n      }' \
  'TMB allows file-type-only downloads when no Safe Browsing verdict exists.'

replace_once "$ui" \
  'void DownloadBubbleSecurityViewInfo::PopulateForFileTypeWarningNoSafeBrowsing(\n    const DownloadUIModel& model) {\n  PopulateForSuspiciousUi(\n      l10n_util::GetStringUTF16(\n          IDS_DOWNLOAD_BUBBLE_SUBPAGE_SUMMARY_WARNING_NO_SAFE_BROWSING),\n      l10n_util::GetStringUTF16(IDS_DOWNLOAD_BUBBLE_CONTINUE_UNVERIFIED_FILE));\n  // Clear the "Learn why Chrome..." link. If the user is not capable of turning\n  // on SB, do not show the default link and label.\n  learn_more_link_ = std::nullopt;\n  if (CanUserTurnOnSafeBrowsing(model.profile())) {\n    PopulateLearnMoreLink(\n        IDS_DOWNLOAD_BUBBLE_SUBPAGE_SUMMARY_WARNING_SAFE_BROWSING_SETTING_LABEL,\n        IDS_DOWNLOAD_BUBBLE_SUBPAGE_SUMMARY_WARNING_SAFE_BROWSING_SETTING_LINK,\n        DownloadCommands::Command::OPEN_SAFE_BROWSING_SETTING);\n  }\n}' \
  'void DownloadBubbleSecurityViewInfo::PopulateForFileTypeWarningNoSafeBrowsing(\n    const DownloadUIModel& model) {\n  // TMB suppresses the unverified-file warning when Safe Browsing is disabled.\n  (void)model;\n}' \
  'TMB suppresses the unverified-file warning when Safe Browsing is disabled.'

printf 'TMB unverified-download warning removed.\n'
