#!/usr/bin/env bash
# Disable Google-backed download verdict checks in TMB.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB SILENCE DOWNLOAD PROTECTION' "$0" "$@"
fi
file="${1:?usage: silence_download_protection_tmb.sh download_protection_delegate_desktop.cc}"

if grep -q 'TMB disables Safe Browsing download checks' "$file"; then
  sed -i '/^bool IsSafeBrowsingEnabledForDownloadProfile(/,/^}/d' "$file"
  exit 0
fi

for anchor in \
  'bool DownloadProtectionDelegateDesktop::ShouldCheckDownloadUrl(' \
  'bool DownloadProtectionDelegateDesktop::MayCheckClientDownload(' \
  'bool DownloadProtectionDelegateDesktop::MayCheckFileSystemAccessWrite('; do
  [[ $(grep -Fxc "$anchor" "$file") -eq 1 ]] || {
    printf 'silence: unexpected download-protection anchor in %s: %s\n' "$file" "$anchor" >&2
    exit 1
  }
done

sed -i '/^const char kDownloadRequestUrl\[\] =$/,/^    "";$/c\const char kDownloadRequestUrl[] =\n    "https://download-protection.disabled.invalid/";' "$file"
sed -i '/^bool DownloadProtectionDelegateDesktop::ShouldCheckDownloadUrl(/,/^}/c\bool DownloadProtectionDelegateDesktop::ShouldCheckDownloadUrl(\n    download::DownloadItem* item) const {\n  // TMB disables Safe Browsing download checks.\n  return false;\n}' "$file"
sed -i '/^bool DownloadProtectionDelegateDesktop::MayCheckClientDownload(/,/^}/c\bool DownloadProtectionDelegateDesktop::MayCheckClientDownload(\n    download::DownloadItem* item) const {\n  // TMB disables Safe Browsing download checks.\n  return false;\n}' "$file"
sed -i '/^bool DownloadProtectionDelegateDesktop::MayCheckFileSystemAccessWrite(/,/^}/c\bool DownloadProtectionDelegateDesktop::MayCheckFileSystemAccessWrite(\n    content::FileSystemAccessWriteItem* item) const {\n  // TMB disables Safe Browsing download checks.\n  return false;\n}' "$file"
sed -i '/^bool IsSafeBrowsingEnabledForDownloadProfile(/,/^}/d' "$file"
