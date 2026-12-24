#!/usr/bin/env bash
# Build this app on Fedora and publish the result as a TM-Forge GitHub release.
set -euo pipefail

GITHUB_ORG="TM-Forge"
GITHUB_REPO="TMB-Linux"
APP_NAME="TMB"
REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cd "$REPO_ROOT"

die() { printf 'error: %s\n' "$*" >&2; exit 1; }
log() { printf '==> %s\n' "$*"; }

[[ -r /etc/os-release ]] || die "/etc/os-release is missing (Fedora is required)"
# shellcheck disable=SC1091
source /etc/os-release
[[ ${ID:-} == "fedora" ]] || die "this script supports Fedora only (detected ${PRETTY_NAME:-unknown})"
command -v dnf >/dev/null || die "dnf is required"

SUDO=()
if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
  command -v sudo >/dev/null || die "sudo is required when running as a non-root user"
  SUDO=(sudo)
fi

FEDORA_PACKAGES=(
  git curl wget ca-certificates tar xz unzip which findutils
  python3 python3-pip perl
  gcc gcc-c++ make binutils pkgconf-pkg-config
  ninja-build meson cmake flex bison
  librsvg2-tools patchelf
  nodejs npm
  openssl-devel zlib-devel expat-devel elfutils-libelf-devel libunwind-devel
  nss-devel nspr-devel dbus-devel
  libva-devel libdrm-devel vulkan-loader-devel mesa-libgbm-devel
  wayland-devel wayland-protocols-devel libxkbcommon-devel
  libX11-devel libXext-devel libXfixes-devel libXrandr-devel
  libXcomposite-devel libXdamage-devel libXcursor-devel libXi-devel
  libXtst-devel libxcb-devel
  alsa-lib-devel fontconfig-devel freetype-devel
)

log "installing Fedora build dependencies"
"${SUDO[@]}" dnf install -y "${FEDORA_PACKAGES[@]}"

# Local build staging inside the repository. Dependency binaries/releases are
# always fetched from GitHub by the app scripts themselves.
export TMOS_SOURCE_ROOT="$REPO_ROOT"
export TMOS_DATA_ROOT="$REPO_ROOT/.tmos-local"
export TMOS_APP_WORK_ROOT="$TMOS_DATA_ROOT/work/apps"
export TMOS_APP_OUTPUT_ROOT="$TMOS_DATA_ROOT/output/apps"
JOBS="${JOBS:-$(nproc)}"
[[ $JOBS =~ ^[1-9][0-9]*$ ]] || die "JOBS must be a positive integer"

log "building $APP_NAME with $JOBS job(s)"
chmod +x build.sh pack.sh scripts/*.sh scripts/*.cjs scripts/*.awk
./build.sh --jobs "$JOBS" browser new

VERSION="$(tr -d '[:space:]' < "$REPO_ROOT/APP_VERSION")"
[[ -n "$VERSION" ]] || die "APP_VERSION is empty"
RELEASE_DIR="$REPO_ROOT/dist"
mkdir -p "$RELEASE_DIR"
ASSET="$RELEASE_DIR/tmb-linux-$VERSION.tar.gz"
SRC="$TMOS_APP_OUTPUT_ROOT/TMB/browser/tmb-$VERSION.tar.gz"
[[ -s "$SRC" ]] || die "release asset missing: $SRC"
cp -f "$SRC" "$ASSET"
( cd "$RELEASE_DIR" && sha256sum "$(basename "$ASSET")" > "$(basename "$ASSET").sha256" )

log "build finished: $ASSET"

TOKEN=""
while [[ -z "$TOKEN" ]]; do
  read -r -s -p "GitHub token for ${GITHUB_ORG}/${GITHUB_REPO} release: " TOKEN
  printf '\n'
done
[[ -n "$TOKEN" ]] || die "GitHub token is required"

API="https://api.github.com/repos/${GITHUB_ORG}/${GITHUB_REPO}"
UPLOAD_API="https://uploads.github.com/repos/${GITHUB_ORG}/${GITHUB_REPO}"
TAG="v${VERSION}"
AUTH=(-H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" -H "User-Agent: TMOS-local-release")
RELEASE_JSON="$(mktemp)"
ASSETS_JSON="$(mktemp)"
cleanup() { rm -f -- "$RELEASE_JSON" "$ASSETS_JSON"; }
trap cleanup EXIT

http="$(curl -sS -o "$RELEASE_JSON" -w '%{http_code}' "${AUTH[@]}" "$API/releases/tags/$TAG")"
if [[ "$http" == "404" ]]; then
  payload="$(python3 -c 'import json,sys; print(json.dumps({"tag_name": sys.argv[1], "name": sys.argv[2], "generate_release_notes": True}))' "$TAG" "${GITHUB_REPO%-Linux} ${APP_NAME} ${VERSION}")"
  http="$(curl -sS -o "$RELEASE_JSON" -w '%{http_code}' -X POST "${AUTH[@]}" -H 'Content-Type: application/json' -d "$payload" "$API/releases")"
  [[ "$http" == "201" ]] || { cat "$RELEASE_JSON" >&2; die "could not create release $TAG (HTTP $http)"; }
elif [[ "$http" != "200" ]]; then
  cat "$RELEASE_JSON" >&2
  die "could not read release $TAG (HTTP $http)"
fi
RELEASE_ID="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["id"])' "$RELEASE_JSON")"
[[ -n "$RELEASE_ID" ]] || die "release id is missing"

log "uploading release assets to ${GITHUB_ORG}/${GITHUB_REPO}@${TAG}"
for file in "$ASSET" "${ASSET}.sha256"; do
  name="$(basename -- "$file")"
  [[ -s "$file" ]] || die "release file missing: $file"
  curl -fsS "${AUTH[@]}" "$API/releases/$RELEASE_ID/assets" -o "$ASSETS_JSON"
  asset_id="$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(next((str(a["id"]) for a in d if a.get("name")==sys.argv[2]), ""))' "$ASSETS_JSON" "$name")"
  if [[ -n "$asset_id" ]]; then
    curl -fsS -X DELETE "${AUTH[@]}" "$API/releases/assets/$asset_id" >/dev/null
  fi
  curl -fsSL --retry 3 --retry-delay 2 -X POST "${AUTH[@]}" \
    -H "Content-Type: application/octet-stream" \
    --data-binary @"$file" \
    "$UPLOAD_API/releases/$RELEASE_ID/assets?name=$name" >/dev/null
done

log "release published: https://github.com/${GITHUB_ORG}/${GITHUB_REPO}/releases/tag/${TAG}"
