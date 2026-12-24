#!/usr/bin/env bash
# Shared resident-server helpers for the TMA-based TMOS apps.
# The server is owned by systemd --user, not by the app window.

tmos_server_unit() {
    printf 'tmos-%s-server.service' "$1"
}

tmos_server_health() {
    local base=$1
    if command -v curl >/dev/null 2>&1; then
        curl -fsS --max-time 1 "$base" >/dev/null 2>&1
        return
    fi
    node -e 'fetch(process.argv[1],{signal:AbortSignal.timeout(1000)}).then(r=>process.exit(r.ok?0:1),()=>process.exit(1))' "$base" >/dev/null 2>&1
}

# Returns 0 when the server is ready, 2 when no user unit exists (caller should
# use its detached fallback), and 1 when a unit exists but did not become ready.
tmos_ensure_systemd_server() {
    local app=$1 base=$2 unit
    unit=$(tmos_server_unit "$app")
    tmos_server_health "$base" && return 0
    # Developer checkouts must keep using their local build, not the installed
    # unit that points at /opt/tmos/apps.
    if [[ ${TMOS_SYSTEMD_SERVER:-0} != 1 ]]; then
        case ${ROOT:-} in
            /opt/tmos/apps/*) ;;
            *) return 2 ;;
        esac
    fi
    systemctl --user cat "$unit" >/dev/null 2>&1 || return 2
    systemctl --user start "$unit" >/dev/null 2>&1 || true
    for _ in $(seq 1 100); do
        tmos_server_health "$base" && return 0
        sleep 0.05
    done
    return 1
}