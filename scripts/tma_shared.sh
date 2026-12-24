#!/usr/bin/env bash
# Shared TMA runtime fetcher for TMG/TML/TMS.
# Always downloads the latest TM-Forge/TMA-Linux GitHub release; no local
# binaries, cached stages, or environment overrides are used.

_tma_shared_script_dir() {
  cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd
}

_tma_release_fetcher() {
  local self_dir
  self_dir="$(_tma_shared_script_dir)"
  if [[ -x "$self_dir/fetch_github_release.sh" ]]; then
    printf '%s\n' "$self_dir/fetch_github_release.sh"
  else
    return 1
  fi
}

tma_shared_release_dir() {
  local repo_root=${1:-}
  if [[ -n ${TMOS_APP_WORK_ROOT:-} ]]; then
    printf '%s\n' "${TMOS_APP_WORK_ROOT%/}/TMA/stage"
  elif [[ -n $repo_root ]]; then
    printf '%s\n' "$repo_root/.tma-release"
  else
    printf '%s\n' "${TMPDIR:-/tmp}/tmos-tma-stage"
  fi
}

tma_shared_fetch_release() {
  local repo_root=${1:-} dest fetcher tmp
  dest="$(tma_shared_release_dir "$repo_root")"
  fetcher="$(_tma_release_fetcher)" ||
    { printf 'TMA release fetcher is missing (fetch_github_release.sh)\n' >&2; return 1; }
  tmp="$(mktemp "${TMPDIR:-/tmp}/tma-linux-release.XXXXXX.tar.gz")"
  if ! "$fetcher" TMA-Linux 'tma-linux-*.tar.gz' "$tmp" latest >/dev/null; then
    rm -f -- "$tmp"
    return 1
  fi
  rm -rf -- "$dest"
  mkdir -p "$dest"
  if ! tar -xzf "$tmp" -C "$dest" --strip-components=1 2>/dev/null; then
    tar -xzf "$tmp" -C "$dest" || { rm -f -- "$tmp"; return 1; }
  fi
  rm -f -- "$tmp"
  [[ -x "$dest/tma" ]]
}

# Fetch the latest TMA-Linux release and return the staged binary path.
tma_shared_ensure() {
  local repo_root=${1:-} dest
  printf 'Fetching latest TM-Forge/TMA-Linux release...\n' >&2
  tma_shared_fetch_release "$repo_root" >&2 || return 1
  dest="$(tma_shared_release_dir "$repo_root")"
  [[ -x "$dest/tma" ]] || return 1
  printf '%s\n' "$dest/tma"
}

# Return the directory populated by tma_shared_ensure in this build.
tma_shared_stage_dir() {
  local repo_root=${1:-} dest
  dest="$(tma_shared_release_dir "$repo_root")"
  [[ -x "$dest/tma" ]] || return 1
  printf '%s\n' "$dest"
}
