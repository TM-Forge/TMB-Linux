#!/usr/bin/env bash
# Download a release asset from a TMOS-Ecosystem GitHub repository.
#
# Usage:
#   fetch_github_release.sh REPO ASSET_PATTERN OUTPUT_FILE [TAG]
#
# REPO may be "TMA-Linux" (resolved under TMOS-Ecosystem) or "owner/repo".
# TAG defaults to "latest"; set GITHUB_TOKEN/GH_TOKEN for authenticated API
# calls and private repositories. Public release assets need no token.
set -euo pipefail

REPO="${1:?usage: fetch_github_release.sh REPO ASSET_PATTERN OUTPUT_FILE [TAG]}"
PATTERN="${2:?usage: fetch_github_release.sh REPO ASSET_PATTERN OUTPUT_FILE [TAG]}"
OUT="${3:?usage: fetch_github_release.sh REPO ASSET_PATTERN OUTPUT_FILE [TAG]}"
TAG="${4:-latest}"

die() { printf 'fetch_github_release: %s\n' "$*" >&2; exit 1; }
command -v curl >/dev/null || die 'curl is required'
command -v sha256sum >/dev/null || die 'sha256sum is required'

case "$REPO" in
  */*) slug="$REPO" ;;
  *) slug="TMOS-Ecosystem/$REPO" ;;
esac

if [[ "$TAG" == "latest" ]]; then
  api="https://api.github.com/repos/$slug/releases/latest"
else
  api="https://api.github.com/repos/$slug/releases/tags/$TAG"
fi

token="${GITHUB_TOKEN:-${GH_TOKEN:-}}"
headers=(-H 'Accept: application/vnd.github+json' -H 'User-Agent: TMOS-Ecosystem-release-fetch')
[[ -z "$token" ]] || headers+=(-H "Authorization: Bearer $token")

json="$(curl -fsSL --retry 3 --retry-delay 2 "${headers[@]}" "$api")" ||
  die "cannot read release metadata for $slug ($TAG)"

mapfile -t urls < <(printf '%s\n' "$json" |
  sed -nE 's/.*"browser_download_url"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p')
((${#urls[@]})) || die "release $slug ($TAG) has no downloadable assets"

asset_url=""
for url in "${urls[@]}"; do
  name="${url##*/}"
  # shellcheck disable=SC2254
  case "$name" in
    $PATTERN) asset_url="$url"; break ;;
  esac
done
[[ -n "$asset_url" ]] ||
  die "no asset matching '$PATTERN' in $slug ($TAG); available: $(printf '%s ' "${urls[@]##*/}")"

asset_name="${asset_url##*/}"
sha_url=""
for url in "${urls[@]}"; do
  [[ "${url##*/}" == "$asset_name.sha256" ]] && { sha_url="$url"; break; }
done

mkdir -p "$(dirname -- "$OUT")"
tmp="$(mktemp "${OUT}.download.XXXXXX")"
tmp_sha=""
cleanup() { rm -f -- "$tmp" ${tmp_sha:+"$tmp_sha"}; }
trap cleanup EXIT
curl -fsSL --retry 3 --retry-delay 2 -H "User-Agent: TMOS-Ecosystem-release-fetch" \
  -o "$tmp" "$asset_url" || die "download failed: $asset_url"

if [[ -n "$sha_url" ]]; then
  tmp_sha="${tmp}.sha256"
  curl -fsSL --retry 3 --retry-delay 2 -H "User-Agent: TMOS-Ecosystem-release-fetch" \
    -o "$tmp_sha" "$sha_url" || die "checksum download failed: $sha_url"
  expected="$( awk 'NR==1 {print $1}' "$tmp_sha" )"
  actual="$(sha256sum "$tmp" | awk '{print $1}')"
  [[ "$expected" =~ ^[0-9a-fA-F]{64}$ && "${expected,,}" == "$actual" ]] ||
    die "checksum mismatch for $asset_name"
fi

mv -f -- "$tmp" "$OUT"
printf 'Fetched %s@%s -> %s\n' "$slug" "${TAG}" "$OUT" >&2
printf '%s\n' "$OUT"
