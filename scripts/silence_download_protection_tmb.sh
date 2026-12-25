#!/usr/bin/env bash
# Disable Google-backed download verdict checks in TMB.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB SILENCE DOWNLOAD PROTECTION' "$0" "$@"
fi
file="${1:?usage: silence_download_protection_tmb.sh download_protection_delegate_desktop.cc}"
[[ -f "$file" ]] || { printf 'silence: missing file %s\n' "$file" >&2; exit 1; }

python3 - "$file" <<'PY'
import re
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text()
if 'TMB disables Safe Browsing download checks' in text:
    sys.exit(0)

old_url = 'https://sb-ssl.google.com/safebrowsing/clientreport/download'
new_url = 'https://download-protection.disabled.invalid/'
if old_url in text:
    text = text.replace(old_url, new_url)

# Drop the helper that only these three methods used.
text = re.sub(
    r'bool IsSafeBrowsingEnabledForDownloadProfile\([^)]*\) \{\n.*?\n\}\n\n',
    '', text, count=1, flags=re.S)

replacements = {
    'ShouldCheckDownloadUrl':
        'bool DownloadProtectionDelegateDesktop::ShouldCheckDownloadUrl(\n'
        '    download::DownloadItem* item) const {\n'
        '  // TMB disables Safe Browsing download checks.\n'
        '  return false;\n'
        '}',
    'MayCheckClientDownload':
        'bool DownloadProtectionDelegateDesktop::MayCheckClientDownload(\n'
        '    download::DownloadItem* item) const {\n'
        '  // TMB disables Safe Browsing download checks.\n'
        '  return false;\n'
        '}',
    'MayCheckFileSystemAccessWrite':
        'bool DownloadProtectionDelegateDesktop::MayCheckFileSystemAccessWrite(\n'
        '    content::FileSystemAccessWriteItem* item) const {\n'
        '  // TMB disables Safe Browsing download checks.\n'
        '  return false;\n'
        '}',
}
for name, replacement in replacements.items():
    pattern = (
        r'bool DownloadProtectionDelegateDesktop::' + name +
        r'\([^)]*\) const \{\n.*?\n\}')
    text, count = re.subn(pattern, replacement, text, count=1, flags=re.S)
    if count != 1:
        raise SystemExit(f'silence: unexpected download-protection anchor: {name}')
path.write_text(text)
PY
