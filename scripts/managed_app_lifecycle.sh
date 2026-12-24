#!/usr/bin/env bash
# Shared launch lock and cleanup for the five managed TMOS apps.
# Call tmos_managed_begin <lowercase-app-id> [--on-running=activate].
# Without the option a second launch is a successful no-op. With it the
# function returns 20 so the caller can ask the running app to raise its
# window; the caller owns that behaviour (only TMC implements --activate).
tmos_managed_begin() {
  local app_id=$1 on_running=${2:-ignore} app_name status
  case $on_running in
    ignore|--on-running=ignore) TMOS_MANAGED_ON_RUNNING=ignore ;;
    activate|--on-running=activate) TMOS_MANAGED_ON_RUNNING=activate ;;
    *)
      printf 'error: unknown on-running mode: %s\n' "$on_running" >&2
      return 2
      ;;
  esac
  app_name=$(printf '%s' "$app_id" | tr '[:lower:]' '[:upper:]')
  [[ -n "${XDG_RUNTIME_DIR:-}" ]] || { printf 'error: XDG_RUNTIME_DIR is not set\n' >&2; return 1; }
  command -v flock >/dev/null 2>&1 || { printf 'error: flock is required\n' >&2; return 1; }
  if [[ -f $ROOT/app-process.cjs ]]; then
    TMOS_MANAGED_PROCESS_HELPER="$ROOT/app-process.cjs"
  elif [[ -f $ROOT/src/app-process.cjs ]]; then
    TMOS_MANAGED_PROCESS_HELPER="$ROOT/src/app-process.cjs"
  elif [[ -f $ROOT/../TMC/src/app-process.cjs ]]; then
    TMOS_MANAGED_PROCESS_HELPER="$ROOT/../TMC/src/app-process.cjs"
  else
    printf 'error: app process helper is missing from this source tree or bundle\n' >&2
    return 1
  fi

  exec 9>"$XDG_RUNTIME_DIR/$app_name.launch.lock"
  if ! flock -n 9; then
    # A running launcher owns this lock. Raise it when asked, otherwise a
    # second launch stays a successful no-op.
    tmos_managed_already_running || return $?
  fi

  if flock -n -E 99 "$XDG_RUNTIME_DIR/$app_name.instance.lock" true; then
    :
  else
    status=$?
    if ((status == 99)); then tmos_managed_already_running || return $?; fi
    printf 'error: could not inspect the native app lock\n' >&2
    return 1
  fi

  if node "$TMOS_MANAGED_PROCESS_HELPER" running "$app_id" "$$" >/dev/null 2>&1; then
    tmos_managed_already_running || return $?
  else
    status=$?
    if ((status != 10)); then
      printf 'error: could not check whether %s is already running\n' "$app_name" >&2
      return "$status"
    fi
  fi

  trap 'tmos_managed_cleanup' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
}

# A running instance was found. In activate mode return 20 to the caller;
# every other mode keeps the historical "second launch is a no-op" exit.
tmos_managed_already_running() {
  [[ ${TMOS_MANAGED_ON_RUNNING:-ignore} == activate ]] && return 20
  exit 0
}

tmos_managed_cleanup() {
  local status=$?
  trap - EXIT
  # The backend is owned by systemd (or a detached fallback), not by this
  # launcher. Closing every app window must leave the server running.
  exit "$status"
}

