# Owner: Time And Time Studio
# Shared build/update/pack console API. The renderer is the native tmos-cli binary.

_TMA_UI_SOURCE="${BASH_SOURCE[0]}"
_TMA_UI_DIR="$(cd -- "$(dirname -- "$_TMA_UI_SOURCE")" && pwd)"
_TMA_UI_ROOT=""
_tma_ui_probe="$_TMA_UI_DIR"
while [[ $_tma_ui_probe != / ]]; do
  if [[ -f $_tma_ui_probe/config/release.conf && -f $_tma_ui_probe/build/tmos-cli.sh ]]; then
    _TMA_UI_ROOT="$_tma_ui_probe"
    break
  fi
  _tma_ui_probe="$(dirname -- "$_tma_ui_probe")"
done
unset _tma_ui_probe

if [[ -z ${TMOS_SOURCE_ROOT:-} && -n $_TMA_UI_ROOT ]]; then
  TMOS_SOURCE_ROOT=$_TMA_UI_ROOT
fi
if [[ -n ${TMOS_SOURCE_ROOT:-} ]]; then
  TMOS_SOURCE_ROOT="$(cd -- "$TMOS_SOURCE_ROOT" && pwd)"
  TMOS_DATA_ROOT="${TMOS_DATA_ROOT:-$(dirname -- "$TMOS_SOURCE_ROOT")/TMOS-data}"
  TMOS_OUTPUT_ROOT="${TMOS_OUTPUT_ROOT:-$TMOS_DATA_ROOT/output}"
  TMOS_WORK_ROOT="${TMOS_WORK_ROOT:-$TMOS_DATA_ROOT/work}"
  TMOS_CACHE_ROOT="${TMOS_CACHE_ROOT:-$TMOS_DATA_ROOT/cache}"
  TMOS_TOOLS_ROOT="${TMOS_TOOLS_ROOT:-$TMOS_DATA_ROOT/tools}"
  TMOS_LOG_ROOT="${TMOS_LOG_ROOT:-$TMOS_DATA_ROOT/log}"
  TMOS_TMOS_OUTPUT_ROOT="${TMOS_TMOS_OUTPUT_ROOT:-$TMOS_OUTPUT_ROOT/TMOS}"
  TMOS_APP_OUTPUT_ROOT="${TMOS_APP_OUTPUT_ROOT:-$TMOS_OUTPUT_ROOT/apps}"
  TMOS_APP_WORK_ROOT="${TMOS_APP_WORK_ROOT:-$TMOS_WORK_ROOT/apps}"
  export TMOS_SOURCE_ROOT TMOS_DATA_ROOT TMOS_OUTPUT_ROOT TMOS_WORK_ROOT
  export TMOS_CACHE_ROOT TMOS_TOOLS_ROOT TMOS_LOG_ROOT TMOS_TMOS_OUTPUT_ROOT
  export TMOS_APP_OUTPUT_ROOT TMOS_APP_WORK_ROOT
fi

_tmos_app_id_from_root() {
  local base
  base="$(basename -- "${1:-}")"
  case "$base" in
    TMA|TMA-Linux) printf 'TMA' ;;
    TMB|TMB-Linux) printf 'TMB' ;;
    TMG|TMG-Linux) printf 'TMG' ;;
    TML|TML-Linux) printf 'TML' ;;
    TMS|TMS-Linux) printf 'TMS' ;;
    TMSystem|tmsystem) printf 'TMSystem' ;;
    *) printf 'TMA' ;;
  esac
}

tmos_app_output_dir() {
  local app_root=${1:-} app_id source_root=${TMOS_SOURCE_ROOT:-$_TMA_UI_ROOT}
  app_id="$(_tmos_app_id_from_root "$app_root")"
  printf '%s/%s' "${TMOS_APP_OUTPUT_ROOT:-${source_root:-$PWD}/dist}" "$app_id"
}

tmos_app_work_dir() {
  local app_root=${1:-} app_id source_root=${TMOS_SOURCE_ROOT:-$_TMA_UI_ROOT}
  app_id="$(_tmos_app_id_from_root "$app_root")"
  printf '%s/%s/tma' "${TMOS_APP_WORK_ROOT:-${source_root:-$PWD}/work/apps}" "$app_id"
}

_tma_ui_cols() {
  local w
  w="$(tput cols 2>/dev/null || true)"
  [[ $w =~ ^[0-9]+$ ]] || w=80
  ((w > 1)) && w=$((w - 1))
  ((w < 39)) && w=39
  printf '%s' "$w"
}

_tma_ui_bin() {
  if [[ -n ${TMOS_CLI_BIN:-} && -x $TMOS_CLI_BIN ]]; then
    printf '%s' "$TMOS_CLI_BIN"
  elif [[ -n $_TMA_UI_ROOT ]]; then
    printf '%s' "$_TMA_UI_ROOT/build/tmos-cli.sh"
  fi
}

tma_ui_bootstrap() {
  local title=$1 root=$2 legacy=$3
  shift 3
  local command=$1
  shift
  if [[ $command != /* ]]; then
    if [[ -e $PWD/$command ]]; then command="$PWD/$command"
    elif [[ -n ${ROOT:-} && -e $ROOT/$command ]]; then command="$ROOT/$command"
    elif [[ -n ${SCRIPT_DIR:-} && -e $SCRIPT_DIR/$command ]]; then command="$SCRIPT_DIR/$command"
    else command="$PWD/$command"
    fi
  fi
  # Match the canonical entry token produced by the native scope runner,
  # including entrypoints invoked as ./pack.sh or through a symlink.
  command="$(readlink -f -- "$command")"
  if [[ $title == *BUILD && ${1:-} == run ]]; then return 0; fi
  # A live TMOS_CLI_SESSION owns a renderer scope; a Fedora build VM with a
  # progress relay (TMOS_GUEST_PROGRESS_FILE) runs the script inline instead so
  # its phases/counters stream into progress.tsv for the host controller.
  if [[ ${TMOS_CLI_SESSION:-} == 1 || -n ${TMOS_GUEST_PROGRESS_FILE:-} ]]; then
    # A nested build/update/pack script owns a stage scope. The scope runner
    # waits for this script and closes its stages on every exit path. Its
    # one-use token prevents the child from wrapping itself again.
    if [[ -n ${TMOS_CLI_SCOPE_ENTRY:-} && $TMOS_CLI_SCOPE_ENTRY == "$command" ]]; then
      unset TMOS_CLI_SCOPE_ENTRY
      return 0
    fi
    local cli_bin
    cli_bin="$(_tma_ui_bin)"
    if [[ -n $cli_bin && -n ${TMOS_CLI_EVENT_FILE:-} ]]; then
      exec "$cli_bin" scope \
        --events "$TMOS_CLI_EVENT_FILE" \
        --parent "${TMOS_CLI_CURRENT_STAGE:-${TMOS_CLI_PARENT_STAGE:-}}" \
        --entry "$command" -- bash "$command" "$@"
    fi
    return 0
  fi
  # Standalone app repositories (GitHub clones/releases) have no TMOS build
  # console; run scripts directly without the optional UI wrapper.
  [[ -n $_TMA_UI_ROOT ]] || return 0
  local sudo_policy=${TMOS_CLI_SUDO_POLICY:-none}
  case $sudo_policy in
    none|required) ;;
    *) printf 'error: invalid TMOS_CLI_SUDO_POLICY: %s\n' "$sudo_policy" >&2; return 2 ;;
  esac
  local owner=TMOS operation
  if [[ $command == "$TMOS_SOURCE_ROOT"/App/*/* ]]; then
    owner="$(basename -- "$(dirname -- "$command")")"
  fi
  operation="$(basename -- "$command" .sh)"
  export TMOS_CLI_OWNER=$owner TMOS_CLI_OPERATION=$operation
  exec "$_TMA_UI_ROOT/build/with-cli-box.sh" --title "$title" --root "$root" --sudo "$sudo_policy" -- "$command" "$@"
}

# Small source-preparation helpers may also be copied out of the repository.
# They opt into the common UI only when its runtime can be located.
tma_ui_optional() {
  [[ -n $_TMA_UI_ROOT ]] || return 0
  local title=$1
  shift
  tma_ui_bootstrap "$title" "$_TMA_UI_ROOT" "${TMOS_LOG_ROOT:-$_TMA_UI_ROOT/TMOS-data/log}/TMOS/helpers/output.log" "$@"
  tma_ui_begin "$title"
  tma_plan_singleton "script-${BASHPID}" "$title"
}

_tma_ui_event() {
  [[ ${TMOS_CLI_SESSION:-} == 1 && -n ${TMOS_CLI_EVENT_FILE:-} ]] || return 0
  local cli_bin
  cli_bin="$(_tma_ui_bin)"
  [[ -n $cli_bin ]] || return 0
  "$cli_bin" event --events "$TMOS_CLI_EVENT_FILE" "$@"
}

# ---------------------------------------------------------------------------
# Guest progress relay. Inside the disposable Fedora build VM there is no
# renderer/event file, so detailed per-phase percentages would never reach the
# host and every guest step would appear frozen at 0% until it flips to 100%.
# When TMOS_GUEST_PROGRESS_FILE is set the helpers below mirror declared phases
# and live progress into that tab-separated file; run-qemu-build.sh reads the
# PHASE/PROGRESS records and forwards them to the matching tmos-cli stage.
# ---------------------------------------------------------------------------
_tma_guest_progress_key() {
  # run_step exports TMOS_GUEST_STEP=tmos-N so child scripts (which reset
  # TMOS_CLI_CURRENT_STAGE to an action-* scope id) still key by the step.
  local key=${TMOS_GUEST_STEP:-${TMOS_CLI_CURRENT_STAGE:-}}
  [[ -n $key ]] || return 1
  printf '%s' "$key"
}

_tma_guest_progress_relay() {
  [[ -n ${TMOS_GUEST_PROGRESS_FILE:-} ]] || return 0
  local key
  key=$(_tma_guest_progress_key) || return 0
  if [[ $1 != PHASE ]]; then
    # Only phases a step script explicitly declared are meaningful; anonymous
    # automatic command phases exist only inside the native renderer.
    [[ " ${_TMA_GUEST_DECLARED:-} " == *" $2 "* ]] || return 0
  fi
  local IFS=$'\t'
  printf '%s\t%s\n' "$key" "$*" >>"$TMOS_GUEST_PROGRESS_FILE" 2>/dev/null || true
}

_tma_guest_progress_emit() {
  local phase_id=$1 completed=$2 total=$3 unit=$4
  [[ " ${_TMA_GUEST_DECLARED:-} " == *" $phase_id "* ]] || return 0
  local var="__TMA_GPROG_${phase_id//[^A-Za-z0-9_]/_}"
  # Suppress repeats so a phase id at the same completed/total is not spammed.
  if [[ ${!var:-} == "$completed/$total" ]]; then return 0; fi
  _tma_guest_progress_relay PROGRESS "$phase_id" "$completed" "$total" "$unit"
  printf -v "$var" '%s/%s' "$completed" "$total"
}

# Mirror the native command parsers (build/tmos-cli.c parse_progress_line) so
# the VM's live percentage lines (Ninja/CMake "[ 51%] Building ...", git clone,
# squashfs, DNF) keep the host CLI box moving instead of a phase stuck at 0%.
_tma_guest_parse_line() {
  local parser=$1 line=$2 selected=$1
  _TMA_GUEST_CUR=''
  _TMA_GUEST_TOTAL=''
  case $parser in
    auto)
      if [[ $line =~ ^[[:space:]]*\[[0-9][0-9]*\][[:space:]]*(ACTION[[:space:]]|CXX[[:space:]]|LINK[[:space:]]|CC[[:space:]]|AR[[:space:]]|ASM[[:space:]]|SOLINK[[:space:]]|SOLINK_MODULE[[:space:]]|PROTOC[[:space:]]|STAMP[[:space:]]|COPY[[:space:]]|OBJCOPY[[:space:]]|Compiling[[:space:]]|Generating[[:space:]]|Linking[[:space:]]|Building[[:space:]]|Running custom command) ]]; then
        selected=ninja
      elif [[ $line == *'Receiving objects:'* || $line == *'Resolving deltas:'* || \
              $line == *'Updating files:'* || $line == *'Writing objects:'* ]]; then
        selected=git
      elif [[ $line == *%* ]] && [[ $line == *Fedora* || $line == *DNF* || $line == *dnf* || \
              $line == *Direct* || $line == *KiB/s* || $line == *MiB/s* || $line == *B/s* ]]; then
        selected=dnf5
      else
        return 0
      fi
      ;;
    none) return 0 ;;
  esac
  case $selected in
    ninja|ninja-json)
      if [[ $line =~ \[[0-9]+/[0-9]+\] ]]; then
        local pair=${BASH_REMATCH[0]}; pair=${pair#\[}; pair=${pair%\]}
        local done=${pair%/*} all=${pair#*/}
        if ((all > 0 && done <= all)); then _TMA_GUEST_CUR=$done; _TMA_GUEST_TOTAL=$all; fi
      fi ;;
    percent|dnf5|dnf)
      if [[ $line =~ (^|[^0-9])([0-9]+)% ]] && (( ${BASH_REMATCH[2]} <= 100 )); then
        _TMA_GUEST_CUR=${BASH_REMATCH[2]}; _TMA_GUEST_TOTAL=100
      fi ;;
    git)
      local phrase='' low=0 span=0
      case $line in
        *'Receiving objects:'*) phrase='Receiving objects:'; low=0; span=80 ;;
        *'Resolving deltas:'*) phrase='Resolving deltas:'; low=80; span=15 ;;
        *'Updating files:'*) phrase='Updating files:'; low=95; span=5 ;;
        *'Writing objects:'*) phrase='Writing objects:'; low=0; span=95 ;;
      esac
      if [[ -n $phrase ]]; then
        local after=${line#*"$phrase"}
        if [[ $after =~ ([0-9]+)% ]]; then
          local pct=${BASH_REMATCH[1]}
          if ((pct <= 100)); then _TMA_GUEST_CUR=$((low + pct * span / 100)); _TMA_GUEST_TOTAL=100; fi
        fi
      fi ;;
    items)
      # Items markers look like "TMOS_CLI_PROGRESS 5/42"; use a balanced regex
      # pre-filter (the lone-quote glob above was a bash syntax error) and let
      # the ^N/N$ check below validate the actual numbers.
      if [[ $line =~ TMOS_CLI_PROGRESS[[:space:]]+[0-9]+/[0-9]+ ]]; then
        local tok=${line#*TMOS_CLI_PROGRESS }
        if [[ $tok =~ ^([0-9]+)/([0-9]+)$ ]]; then
          local done=${BASH_REMATCH[1]} all=${BASH_REMATCH[2]}
          if ((all > 0 && done <= all)); then _TMA_GUEST_CUR=$done; _TMA_GUEST_TOTAL=$all; fi
        fi
      fi ;;
    count)
      # Deterministic item token "completed/total" with no trailing "%". Used by
      # black-box sub-phase counters that advance a fixed number of steps (for
      # example "staging 5/12 payloads") where a percent or Ninja parser cannot
      # match. Matches a bare N/M fraction in the line.
      if [[ $line =~ (^|[^0-9])([0-9]+)/([0-9]+)([^0-9]|$) ]]; then
        local done=${BASH_REMATCH[2]} all=${BASH_REMATCH[3]}
        if ((all > 0 && done <= all)); then _TMA_GUEST_CUR=$done; _TMA_GUEST_TOTAL=$all; fi
      fi ;;
    squashfs)
      if [[ $line =~ (^|[^0-9])\[.*\][[:space:]]*([0-9]+)/([0-9]+)[[:space:]]+[0-9]+% ]]; then
        local done=${BASH_REMATCH[2]} all=${BASH_REMATCH[3]}
        if ((all > 0 && done <= all)); then _TMA_GUEST_CUR=$done; _TMA_GUEST_TOTAL=$all; fi
      fi ;;
    squashfs-info)      # mksquashfs -info streams one entry line per inode (file /...,
      # directory /..., ...) for the whole run, and the bracket row only
      # appears at the very end. Count the entry lines against the total
      # TMOS_CLI_PROGRESS_TOTAL that tma_tool_progress already knows, the
      # same way the native parser does, so the relay advances live instead
      # of jumping 0 -> 100% at completion. Throttle to whole-percent steps
      # so 4k entry lines do not become 4k relay records.
      if [[ $line == 'file '* || $line == 'directory '* || $line == 'symbolic link '* || \
            $line == 'hard link '* || $line == 'block device '* || $line == 'character device '* || \
            $line == 'fifo '* || $line == 'socket '* ]]; then
        local total=${TMOS_CLI_PROGRESS_TOTAL:-0}
        if (( total > 0 )); then
          _TMA_GUEST_SQ_COUNT=$((${_TMA_GUEST_SQ_COUNT:-0} + 1))
          (( _TMA_GUEST_SQ_COUNT <= total )) || _TMA_GUEST_SQ_COUNT=$total
          local done=$_TMA_GUEST_SQ_COUNT
          local bucket=$((done * 100 / total))
          if (( bucket != ${_TMA_GUEST_SQ_PCT:-0} )); then
            _TMA_GUEST_SQ_PCT=$bucket
            _TMA_GUEST_CUR=$done
            _TMA_GUEST_TOTAL=$total
          fi
        fi
      fi ;;
    dracut)
      # dracut prints one "*** Including module: <name>" line per module it
      # stages. Count them against TMOS_CLI_PROGRESS_TOTAL (the host/guest
      # pre-counts module directories) so initramfs generation advances live.
      if [[ $line == *'*** Including module:'* ]]; then
        local dracut_total=${TMOS_CLI_PROGRESS_TOTAL:-0}
        if (( dracut_total > 0 )); then
          _TMA_GUEST_DRACUT_COUNT=$((${_TMA_GUEST_DRACUT_COUNT:-0} + 1))
          (( _TMA_GUEST_DRACUT_COUNT <= dracut_total )) || _TMA_GUEST_DRACUT_COUNT=$dracut_total
          _TMA_GUEST_CUR=$_TMA_GUEST_DRACUT_COUNT
          _TMA_GUEST_TOTAL=$dracut_total
        fi
      fi ;;
  esac
}

# Run a step command in the VM, forward its output, and translate live
# progress lines into guest relay records. Mirrors the native `command` event.
_tma_guest_run_command() {
  local phase_id=$1 phase_label=$2 parser=$3 unit=$4 status=0
  shift 4
  if [[ -z ${phase_id:-} || -z ${TMOS_GUEST_PROGRESS_FILE:-} ]]; then
    "$@"
    return $?
  fi
  _PARSING_PHASE=$phase_id
  # squashfs-info counts entry lines across the whole run, so its running
  # total must not leak from a previous command.
  _TMA_GUEST_SQ_COUNT=0
  _TMA_GUEST_SQ_PCT=0
  _TMA_GUEST_DRACUT_COUNT=0
  # Mirror output while streaming parsed progress, then take the command's own
  # exit status from PIPESTATUS before anything else can clobber it. errexit is
  # suspended only around this one pipeline so a failing command cannot abort
  # this function before PIPESTATUS is read; this works with or without pipefail
  # in the caller.
  set +e
  # Carriage-return progress (mksquashfs -progress, git clone, dnf) rewrites
  # one line in place; without splitting those ticks the reader only sees
  # them when the command finally emits a newline, so the whole phase jumps
  # from 0% to done at completion. tr runs as its own middle pipeline stage,
  # so PIPESTATUS[0] below still reads the command's own exit status.
  "$@" 2>&1 | tr '\r' '\n' | while IFS= read -r line; do
    printf '%s\n' "$line"
    _tma_guest_parse_line "$parser" "$line"
    if [[ -n ${_TMA_GUEST_CUR:-} && -n ${_TMA_GUEST_TOTAL:-} ]]; then
      _tma_guest_progress_emit "$_PARSING_PHASE" "$_TMA_GUEST_CUR" "$_TMA_GUEST_TOTAL" "$unit"
    fi
  done
  status=${PIPESTATUS[0]}
  set -e
  unset _PARSING_PHASE
  case $parser in
    percent|ninja|ninja-json|git|dnf5|dnf|items|count|squashfs|squashfs-info|dracut|auto)
      # Close percent-like phases on a clean exit, as the native parser does.
      if [[ $status == 0 ]]; then _tma_guest_progress_emit "$phase_id" 100 100 "$unit"; fi ;;
  esac
  return "$status"
}

tma_progress_phase() {
  local stage_id=$1 phase_id=$2 label=$3 weight=${4:-1}
  # A parent build that re-runs dependency scripts inside its own step (see
  # build/build-usb.sh) exports TMOS_USB_DEP_RERUN: those children would
  # otherwise declare phases onto the parent's relay key and drag its
  # weighted average toward 100% before the parent's own work starts.
  [[ -z ${TMOS_USB_DEP_RERUN:-} ]] || return 0
  if [[ -n ${TMOS_GUEST_PROGRESS_FILE:-} ]]; then
    _TMA_GUEST_DECLARED="${_TMA_GUEST_DECLARED:-} $phase_id"
    _tma_guest_progress_relay PHASE "$phase_id" "$label" "$weight"
  fi
  _tma_ui_event --kind phase --stage-id "$stage_id" --phase-id "$phase_id" \
    --label "$label" --weight "$weight"
}

tma_progress_update() {
  local stage_id=$1 phase_id=$2 completed=$3 total=$4 unit=${5:-items} source=${6:-counter}
  if [[ -n ${TMOS_GUEST_PROGRESS_FILE:-} ]]; then
    _tma_guest_progress_relay PROGRESS "$phase_id" "$completed" "$total" "$unit"
  fi
  _tma_ui_event --kind progress --stage-id "$stage_id" --phase-id "$phase_id" \
    --completed "$completed" --total "$total" --unit "$unit" --source "$source"
}

TMOS_CLI_STAGE_SEQ="${TMOS_CLI_STAGE_SEQ:-0}"
TMOS_CLI_LAST_STAGE="${TMOS_CLI_LAST_STAGE:-}"
TMOS_CLI_LAST_STAGE_PARENT="${TMOS_CLI_LAST_STAGE_PARENT:-}"
TMOS_CLI_ACTION_STAGE="${TMOS_CLI_ACTION_STAGE:-}"
TMOS_CLI_CURRENT_STAGE="${TMOS_CLI_CURRENT_STAGE:-${TMOS_CLI_PARENT_STAGE:-}}"
TMOS_CLI_PLAN_LOCKED="${TMOS_CLI_PLAN_LOCKED:-}"
TMOS_CLI_PLAN_PARENT="${TMOS_CLI_PLAN_PARENT:-}"
TMOS_CLI_PLAN_OWNED="${TMOS_CLI_PLAN_OWNED:-}"

tma_plan_register() {
  local id=$1 label=$2 parent=${3-${TMOS_CLI_ACTION_STAGE:-${TMOS_CLI_PARENT_STAGE:-}}}
  if [[ ${TMOS_CLI_PLAN_LOCKED:-} == 1 ]]; then
    tma_stage_register "$id" "$label" "$parent"
  else
    _tma_ui_event --kind plan_stage --id "$id" --label "$label" --parent "$parent"
  fi
}

tma_plan_lock() {
  [[ ${TMOS_CLI_PLAN_LOCKED:-} == 1 ]] && return 0
  _tma_ui_event --kind plan_lock
  TMOS_CLI_PLAN_LOCKED=1
  TMOS_CLI_PLAN_PARENT="${1-${TMOS_CLI_ACTION_STAGE:-${TMOS_CLI_PARENT_STAGE:-}}}"
  TMOS_CLI_PLAN_OWNED=1
  export TMOS_CLI_PLAN_LOCKED TMOS_CLI_PLAN_PARENT TMOS_CLI_PLAN_OWNED
}

tma_plan_start() {
  local id=$1 label=$2 parent=${3-}
  [[ ${TMOS_CLI_PLAN_LOCKED:-} == 1 ]] || {
    printf 'error: tma_plan_start requires tma_plan_lock\n' >&2
    return 2
  }
  if [[ -z $parent ]]; then
    if [[ ${TMOS_CLI_PLAN_OWNED:-} == 1 ]]; then parent=${TMOS_CLI_PLAN_PARENT:-};
    else parent=${TMOS_CLI_ACTION_STAGE:-${TMOS_CLI_PARENT_STAGE:-}}; fi
  fi
  tma_stage_start "$id" "$label" "$parent"
}

tma_plan_done() {
  local id=$1 parent=${2-}
  if [[ -z $parent ]]; then
    if [[ ${TMOS_CLI_PLAN_OWNED:-} == 1 ]]; then parent=${TMOS_CLI_PLAN_PARENT:-};
    else parent=${TMOS_CLI_PARENT_STAGE:-}; fi
  fi
  tma_stage_done "$id" "$parent"
  TMOS_CLI_CURRENT_STAGE=$parent
  TMOS_CLI_ACTION_STAGE=$parent
  TMOS_CLI_LAST_STAGE=''
  TMOS_CLI_LAST_STAGE_PARENT=''
  export TMOS_CLI_CURRENT_STAGE TMOS_CLI_ACTION_STAGE TMOS_CLI_LAST_STAGE TMOS_CLI_LAST_STAGE_PARENT
}

tma_plan_singleton() {
  local id=$1 label=$2
  if [[ ${TMOS_CLI_PLAN_LOCKED:-} != 1 ]]; then
    TMOS_CLI_PLAN_PARENT="${TMOS_CLI_ACTION_STAGE:-${TMOS_CLI_PARENT_STAGE:-}}"
    tma_plan_register "$id" "$label" "$TMOS_CLI_PLAN_PARENT"
    tma_plan_lock "$TMOS_CLI_PLAN_PARENT"
    TMOS_CLI_PLAN_OWNED=1
    export TMOS_CLI_PLAN_OWNED TMOS_CLI_PLAN_PARENT
    tma_plan_start "$id" "$label" "$TMOS_CLI_PLAN_PARENT"
  else
    TMOS_CLI_PLAN_OWNED=''
    tma_stage_start "$id" "$label"
  fi
}

tma_stage_register() {
  local id=$1 label=$2 default_parent=${TMOS_CLI_ACTION_STAGE:-${TMOS_CLI_PARENT_STAGE:-}}
  local parent=${3-$default_parent}
  _tma_ui_event --kind stage --id "$id" --label "$label" --state TODO --parent "$parent"
}

tma_stage_start() {
  local id=$1 label=$2 default_parent=${TMOS_CLI_ACTION_STAGE:-${TMOS_CLI_PARENT_STAGE:-}}
  local parent=${3-$default_parent}
  _tma_ui_event --kind stage --id "$id" --label "$label" --state RUN --parent "$parent"
  TMOS_CLI_LAST_STAGE=$id
  TMOS_CLI_LAST_STAGE_PARENT=$parent
  TMOS_CLI_CURRENT_STAGE=$id
  if [[ $id == action-* ]]; then TMOS_CLI_ACTION_STAGE=$id; fi
  export TMOS_CLI_LAST_STAGE TMOS_CLI_LAST_STAGE_PARENT TMOS_CLI_CURRENT_STAGE TMOS_CLI_ACTION_STAGE
}

tma_stage_done() {
  local id=${1:-$TMOS_CLI_LAST_STAGE} default_parent=${TMOS_CLI_PARENT_STAGE:-}
  [[ $id != "$TMOS_CLI_LAST_STAGE" ]] || default_parent=$TMOS_CLI_LAST_STAGE_PARENT
  local parent=${2-$default_parent}
  [[ -n $id ]] || return 0
  _tma_ui_event --kind stage --id "$id" --label '' --state DONE --parent "$parent"
  if [[ $TMOS_CLI_LAST_STAGE == "$id" ]]; then
    TMOS_CLI_LAST_STAGE=''
    TMOS_CLI_LAST_STAGE_PARENT=''
  fi
  export TMOS_CLI_LAST_STAGE TMOS_CLI_LAST_STAGE_PARENT
}

tma_stage_skip() {
  local id=$1 reason=${2:-skipped} parent=${3-${TMOS_CLI_PARENT_STAGE:-}}
  _tma_ui_event --kind stage --id "$id" --label '' --state SKIP --parent "$parent" --reason "$reason"
}

tma_stage_fail() {
  local id=${1:-$TMOS_CLI_LAST_STAGE} reason=${2:-failed} parent=${3-${TMOS_CLI_PARENT_STAGE:-}}
  [[ -n $id ]] || return 0
  _tma_ui_event --kind stage --id "$id" --label '' --state FAIL --parent "$parent" --reason "$reason"
}

tma_ui_begin() {
  local title=$1
  [[ ${TMOS_CLI_SESSION:-} == 1 ]] || return 0
  TMOS_CLI_STAGE_SEQ=$((TMOS_CLI_STAGE_SEQ + 1))
  local id="entry-${BASHPID}-${TMOS_CLI_STAGE_SEQ}"
  local parent="${TMOS_CLI_CURRENT_STAGE:-${TMOS_CLI_PARENT_STAGE:-}}"
  _tma_ui_event --kind stage --id "$id" --label "$title" --state RUN --parent "$parent" --synthetic
  TMOS_CLI_PARENT_STAGE=$id
  TMOS_CLI_ACTION_STAGE=''
  TMOS_CLI_CURRENT_STAGE=$id
  TMOS_CLI_PLAN_OWNED=''
  TMOS_CLI_LAST_STAGE=''
  TMOS_CLI_LAST_STAGE_PARENT=''
  export TMOS_CLI_PARENT_STAGE TMOS_CLI_STAGE_SEQ TMOS_CLI_LAST_STAGE \
    TMOS_CLI_LAST_STAGE_PARENT TMOS_CLI_ACTION_STAGE TMOS_CLI_CURRENT_STAGE TMOS_CLI_PLAN_OWNED
}

tma_artifact() {
  local path
  for path in "$@"; do
    [[ -e $path ]] || continue
    _tma_ui_event --kind artifact --path "$path"
  done
}

tma_prompt_begin() {
  _tma_ui_event --kind prompt --state RUN --label 'Waiting for administrator authentication'
}

tma_prompt_end() {
  _tma_ui_event --kind prompt --state DONE --label 'Administrator prompt closed'
}

# Export a small wrapper so Bash helpers that do not source tma_ui.sh still
# release the renderer's key reader while sudo reads a password from /dev/tty.
sudo() {
  local status option cli_bin=${TMOS_CLI_BIN:-}
  if [[ ${TMOS_CLI_SESSION:-} != 1 ]]; then
    command sudo "$@"
    return $?
  fi
  if [[ ${TMOS_CLI_SUDO_POLICY:-none} != required ]]; then
    printf 'error: this workflow declared --sudo=none but attempted to run sudo\n' >&2
    return 2
  fi
  for option in "$@"; do
    if [[ $option == -n || $option == --non-interactive ]]; then
      command sudo "$@"
      return $?
    fi
  done
  if [[ -z $cli_bin ]] && declare -F _tma_ui_bin >/dev/null; then
    cli_bin="$(_tma_ui_bin)"
  fi
  # Keep the CLI box on screen while a privileged command runs when sudo's
  # ticket is already valid. Only yield the terminal when a real password
  # prompt is needed.
  if [[ ${TMOS_CLI_SESSION:-} == 1 ]] && command sudo -n -v >/dev/null 2>&1; then
    command sudo -n "$@"
    return $?
  fi
  if ! ( : </dev/tty ) 2>/dev/null; then
    # A provisioned build guest may grant this exact command NOPASSWD while
    # `sudo -n -v` still fails because no timestamp ticket exists. Try the
    # non-interactive command before reporting that authentication is needed.
    command sudo -n "$@"
    return $?
  fi
  if [[ ${TMOS_CLI_SESSION:-} == 1 && -n $cli_bin && -n ${TMOS_CLI_EVENT_FILE:-} ]]; then
    if ! "$cli_bin" event --events "$TMOS_CLI_EVENT_FILE" --kind prompt --state RUN --label 'Waiting for administrator authentication'; then
      printf 'error: could not hand the terminal to the sudo prompt.\n' >&2
      return 1
    fi
  fi
  # Authenticate on the actual terminal; keep the privileged command's
  # stdout/stderr in the build log once authentication has finished.
  if command sudo -v </dev/tty >/dev/tty 2>/dev/tty; then status=0; else status=$?; fi
  if [[ ${TMOS_CLI_SESSION:-} == 1 && -n $cli_bin && -n ${TMOS_CLI_EVENT_FILE:-} ]]; then
    "$cli_bin" event --events "$TMOS_CLI_EVENT_FILE" --kind prompt --state DONE --label 'Administrator prompt closed' >/dev/null 2>&1 || true
  fi
  [[ $status == 0 ]] || return "$status"
  command sudo -n "$@"
}
export -f sudo

# rule <character>, step_header <label>, field <label> <value>
rule() {
  local c=${1:--}
  printf '%*s\n' "$(_tma_ui_cols)" '' | tr ' ' "$c"
}

step_header() {
  TMOS_CLI_STAGE_SEQ=$((TMOS_CLI_STAGE_SEQ + 1))
  local id="step-${BASHPID}-${TMOS_CLI_STAGE_SEQ}"
  tma_stage_start "$id" "$*"
  rule '-'
  printf '  %s\n' "$*"
  rule '-'
}

field() { printf '  %-14s %s\n' "$1" "$2"; }
field_err() { printf '  %-14s %s\n' "$1" "$2" >&2; }

tma_log() {
  if [[ ${TMOS_CLI_SESSION:-} == 1 ]]; then
    if [[ ${TMOS_CLI_LAST_STAGE:-} == note-* ]]; then
      tma_stage_done "$TMOS_CLI_LAST_STAGE"
    fi
    TMOS_CLI_STAGE_SEQ=$((TMOS_CLI_STAGE_SEQ + 1))
    tma_stage_start "note-${BASHPID}-${TMOS_CLI_STAGE_SEQ}" "$*"
  fi
  if [[ -n $* ]]; then printf '  %s\n' "$*"; else printf '\n'; fi
}

tma_log_err() {
  if [[ ${TMOS_CLI_SESSION:-} == 1 ]]; then
    if [[ ${TMOS_CLI_LAST_STAGE:-} == note-* ]]; then
      tma_stage_done "$TMOS_CLI_LAST_STAGE"
    fi
    TMOS_CLI_STAGE_SEQ=$((TMOS_CLI_STAGE_SEQ + 1))
    tma_stage_start "note-${BASHPID}-${TMOS_CLI_STAGE_SEQ}" "$*"
  fi
  if [[ -n $* ]]; then printf '  %s\n' "$*" >&2; else printf '\n' >&2; fi
}

# Keep command output and status intact. The outer renderer performs all
# capture, sanitizing, full-log persistence, and terminal-only clipping.
tma_tool() {
  if [[ ${TMOS_CLI_SESSION:-} == 1 && -n ${TMOS_CLI_CURRENT_STAGE:-} && -n ${TMOS_CLI_EVENT_FILE:-} ]]; then
    local cli_bin seq phase_id parser=auto
    cli_bin="$(_tma_ui_bin)"
    if [[ -n $cli_bin ]]; then
      # A shell script may launch many tools that each print their own
      # percentage (DNF, Ninja, git, etc.). Those values describe nested
      # work, not the wrapper command as a whole; only the script's explicit
      # phase events should advance its parent stage.
      case "${1##*/}" in
        bash|sh|dash|*.sh) parser=none ;;
      esac
      TMOS_CLI_COMMAND_SEQ=$(( ${TMOS_CLI_COMMAND_SEQ:-0} + 1 ))
      seq=$TMOS_CLI_COMMAND_SEQ
      phase_id="cmd-${BASHPID}-${seq}"
      export TMOS_CLI_COMMAND_SEQ
      "$cli_bin" command --events "$TMOS_CLI_EVENT_FILE" \
        --stage-id "$TMOS_CLI_CURRENT_STAGE" --phase-id "$phase_id" \
        --label "${1##*/}" --parser "$parser" -- "$@"
      return $?
    fi
  fi
  "$@"
}

# Run a command against a progress phase declared before the work starts.
# This keeps the phase list stable while the native command parser updates it.
tma_tool_progress() {
  [[ $# -ge 5 ]] || { printf 'error: tma_tool_progress requires phase ID, label, parser, unit and command\n' >&2; return 2; }
  local phase_id=$1 phase_label=$2 parser=$3 unit=$4 cli_bin
  shift 4
  if [[ ${TMOS_CLI_SESSION:-} == 1 && -n ${TMOS_CLI_CURRENT_STAGE:-} && -n ${TMOS_CLI_EVENT_FILE:-} ]]; then
    cli_bin="$(_tma_ui_bin)"
    if [[ -n $cli_bin ]]; then
      "$cli_bin" command --events "$TMOS_CLI_EVENT_FILE" \
        --stage-id "$TMOS_CLI_CURRENT_STAGE" --phase-id "$phase_id" \
        --label "$phase_label" --parser "$parser" --unit "$unit" --reuse-phase -- "$@"
      return $?
    fi
  fi
  if [[ -n ${TMOS_CLI_CURRENT_STAGE:-} && -n ${TMOS_GUEST_PROGRESS_FILE:-} ]]; then
    # Fedora build VM: no renderer/event file, so parse progress from the
    # command output and relay it into TMOS_GUEST_PROGRESS_FILE for the host.
    _tma_guest_run_command "$phase_id" "$phase_label" "$parser" "$unit" "$@"
    return $?
  fi
  "$@"
}

# Interrupts are cancellation, not transient failures. Keep them out of retry
# delays even when this function is called from an if/|| condition.
tma_retry() {
  [[ $# -ge 4 ]] || { printf 'error: tma_retry requires attempts, delay, label and command\n' >&2; return 2; }
  local attempts=$1 delay=$2 label=$3 attempt status
  shift 3
  [[ $attempts =~ ^[1-9][0-9]*$ && $delay =~ ^[0-9]+([.][0-9]+)?$ ]] || return 2
  for ((attempt = 1; attempt <= attempts; attempt++)); do
    if tma_tool "$@"; then return 0; else status=$?; fi
    case $status in
      129|130|131|143) return "$status" ;;
    esac
    ((attempt < attempts)) || return "$status"
    tma_log "$label failed (attempt $attempt/$attempts); retrying in ${delay}s"
    sleep "$delay" || return $?
  done
}
