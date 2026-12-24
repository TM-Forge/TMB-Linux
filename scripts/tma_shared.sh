#!/usr/bin/env bash
# Shared TMA runtime discovery and GitHub-release fetching for TMG/TML/TMS.
#
# One TMA build is produced by TMOS-Ecosystem/TMA-Linux on GitHub Actions and
# published as a release asset. Local development can still point TMA_BIN or
# TMOS_APP_WORK_ROOT at a staged build; otherwise the app fetches the release
# itself so it never needs to build Chromium locally.

_tma_shared_script_dir() {
  cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd
}

tma_shared_bin() {
  local repo_root=${1:-}
  local cand
  if [[ -n ${TMA_BIN:-} && -x ${TMA_BIN} ]]; then
    printf '%s\n' "$TMA_BIN"
    return 0
  fi
  local candidates=()
  if [[ -n ${TMOS_APP_WORK_ROOT:-} ]]; then
    candidates+=("${TMOS_APP_WORK_ROOT%/}/TMA/stage/tma")
  fi
  if [[ -n $repo_root ]]; then
    candidates+=(
      "$repo_root/App/TMA/stage/tma"
      "$repo_root/App/TMA/build/tma"
      "$repo_root/stage/tma"
      "$repo_root/.tmos-cache/TMA/stage/tma"
      "$repo_root/.tma-release/tma"
      "$repo_root/work/apps/TMA/stage/tma"
      "$repo_root/../work/apps/TMA/stage/tma"
      "$repo_root/../TMOS-data/work/apps/TMA/stage/tma"
      "$repo_root/../../TMOS-data/work/apps/TMA/stage/tma"
    )
  fi
  local self_dir
  self_dir="$(_tma_shared_script_dir)"
  candidates+=("$self_dir/tma" "$self_dir/../TMA/stage/tma" "$self_dir/../../TMA/stage/tma")
  for cand in "${candidates[@]}"; do
    if [[ -n $cand && -x $cand ]]; then
      printf '%s\n' "$cand"
      return 0
    fi
  done
  return 1
}

tma_shared_stage_dir() {
  local bin
  bin="$(tma_shared_bin "${1:-}")" || return 1
  dirname -- "$bin"
}

_tma_release_fetcher() {
  local repo_root=${1:-} self_dir
  self_dir="$(_tma_shared_script_dir)"
  if [[ -x "$self_dir/fetch_github_release.sh" ]]; then
    printf '%s\n' "$self_dir/fetch_github_release.sh"
  elif [[ -n $repo_root && -x "$repo_root/App/TMA/scripts/fetch_github_release.sh" ]]; then
    printf '%s\n' "$repo_root/App/TMA/scripts/fetch_github_release.sh"
  elif [[ -n $repo_root && -x "$repo_root/scripts/fetch_github_release.sh" ]]; then
    printf '%s\n' "$repo_root/scripts/fetch_github_release.sh"
  else
    return 1
  fi
}

tma_shared_release_dir() {
  local repo_root=${1:-}
  if [[ -n ${TMOS_APP_WORK_ROOT:-} ]]; then
    printf '%s\n' "${TMOS_APP_WORK_ROOT%/}/TMA/stage"
  elif [[ -n $repo_root ]]; then
    printf '%s\n' "$repo_root/.tmos-cache/TMA/stage"
  else
    printf '%s\n' "${TMPDIR:-/tmp}/tmos-tma-stage"
  fi
}

tma_shared_fetch_release() {
  local repo_root=${1:-} dest fetcher
  local tag="${TMA_RELEASE_TAG:-latest}"
  dest="$(tma_shared_release_dir "$repo_root")"
  fetcher="$(_tma_release_fetcher "$repo_root")" ||
    { printf 'TMA release fetcher is missing (fetch_github_release.sh)\n' >&2; return 1; }
  local tmp
  tmp="$(mktemp "${TMPDIR:-/tmp}/tma-linux-release.XXXXXX.tar.gz")"
  if ! "$fetcher" TMA-Linux 'tma-linux-*.tar.gz' "$tmp" "$tag" >/dev/null; then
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

# Locate the shared runtime, fetching the TMA-Linux GitHub release when absent.
tma_shared_ensure() {
  local repo_root=${1:-}
  local bin
  if bin="$(tma_shared_bin "$repo_root")"; then
    printf '%s\n' "$bin"
    return 0
  fi
  if [[ -z ${TMA_DISABLE_RELEASE_FETCH:-} ]]; then
    printf 'Shared TMA runtime not present; fetching TMOS-Ecosystem/TMA-Linux release...\n' >&2
    tma_shared_fetch_release "$repo_root" >&2 || true
    if bin="$(tma_shared_bin "$repo_root")"; then
      printf '%s\n' "$bin"
      return 0
    fi
  fi
  if [[ ${TMA_LOCAL_BUILD:-0} == 1 && -n $repo_root && -x "$repo_root/App/TMA/build.sh" ]]; then
    printf 'TMA_LOCAL_BUILD=1: building App/TMA locally...\n' >&2
    (cd "$repo_root/App/TMA" && ./build.sh) >&2
    if bin="$(tma_shared_bin "$repo_root")"; then
      printf '%s\n' "$bin"
      return 0
    fi
  fi
  return 1
}
