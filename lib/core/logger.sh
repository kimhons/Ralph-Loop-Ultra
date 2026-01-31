#!/usr/bin/env bash
# Ralph Ultra - Structured Logging System
# Dual output: colored stderr (human) + JSONL file (machine)

set -euo pipefail

# Source dependencies
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/core/platform.sh
source "$SCRIPT_DIR/platform.sh"
# shellcheck source=lib/core/json.sh
source "$SCRIPT_DIR/json.sh"

# Log levels
RU_LOG_LEVEL="${RU_LOG_LEVEL:-info}"  # debug, info, warn, error
RU_LOG_FILE=""  # Set by ru_log_init

# Log level priority lookup (bash 3.2 compatible, no declare -A)
_ru_log_priority() {
    case "${1:-}" in
        debug) echo 0 ;;
        info)  echo 1 ;;
        warn)  echo 2 ;;
        error) echo 3 ;;
        *)     echo 1 ;;
    esac
}

# Colors (respect NO_COLOR env var)
_RU_COLOR_RED='\033[0;31m'
_RU_COLOR_GREEN='\033[0;32m'
_RU_COLOR_YELLOW='\033[1;33m'
_RU_COLOR_BLUE='\033[0;34m'
_RU_COLOR_CYAN='\033[0;36m'
_RU_COLOR_DIM='\033[0;90m'
_RU_COLOR_BOLD='\033[1m'
_RU_COLOR_NC='\033[0m'

# Disable colors if NO_COLOR set or not a terminal
if [[ -n "${NO_COLOR:-}" ]] || [[ ! -t 2 ]]; then
    _RU_COLOR_RED=''
    _RU_COLOR_GREEN=''
    _RU_COLOR_YELLOW=''
    _RU_COLOR_BLUE=''
    _RU_COLOR_CYAN=''
    _RU_COLOR_DIM=''
    _RU_COLOR_BOLD=''
    _RU_COLOR_NC=''
fi

# Timer storage directory (bash 3.2 compatible, no declare -A)
_RU_TIMER_DIR="${TMPDIR:-/tmp}/ralph-ultra-timers.$$"
mkdir -p "$_RU_TIMER_DIR"

# Initialize logging (creates session log file)
ru_log_init() {
    local session_dir="${1:?Session directory required}"

    # Create session directory if it doesn't exist
    mkdir -p "$session_dir"

    # Set log file path
    RU_LOG_FILE="$session_dir/log.jsonl"

    # Create or truncate log file
    : > "$RU_LOG_FILE"

    # Log initialization
    _ru_log "info" "Logging initialized" "$(jq -n --arg logfile "$RU_LOG_FILE" '{log_file: $logfile}')"
}

# Core log function (all others call this)
_ru_log() {
    local level="${1:?Log level required}"
    local message="${2:?Log message required}"
    local context="${3:-}"

    # Check log level filtering
    local current_priority
    current_priority="$(_ru_log_priority "$RU_LOG_LEVEL")"
    local message_priority
    message_priority="$(_ru_log_priority "$level")"

    if (( message_priority < current_priority )); then
        return 0
    fi

    # Determine color based on level
    local color=""
    case "$level" in
        debug) color="$_RU_COLOR_DIM" ;;
        info)  color="$_RU_COLOR_BLUE" ;;
        warn)  color="$_RU_COLOR_YELLOW" ;;
        error) color="$_RU_COLOR_RED" ;;
        success) color="$_RU_COLOR_GREEN" ;;
    esac

    # Format timestamp
    local timestamp
    timestamp="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"

    # Output to stderr with color
    local level_upper
    level_upper="$(echo "$level" | tr '[:lower:]' '[:upper:]')"
    printf "%b[%s]%b %b%-5s%b %s\n" \
        "$_RU_COLOR_DIM" "$timestamp" "$_RU_COLOR_NC" \
        "$color" "$level_upper" "$_RU_COLOR_NC" \
        "$message" >&2

    # Append JSONL line to log file if initialized
    if [[ -n "$RU_LOG_FILE" ]]; then
        local json_line
        if [[ -n "$context" ]]; then
            # Merge context into log entry
            json_line="$(jq -n \
                --arg ts "$timestamp" \
                --arg level "$level" \
                --arg msg "$message" \
                --argjson ctx "$context" \
                '{ts: $ts, level: $level, msg: $msg, ctx: $ctx}'
            )"
        else
            json_line="$(jq -n \
                --arg ts "$timestamp" \
                --arg level "$level" \
                --arg msg "$message" \
                '{ts: $ts, level: $level, msg: $msg}'
            )"
        fi
        echo "$json_line" | jq -c '.' >> "$RU_LOG_FILE"
    fi
}

ru_log_debug() { _ru_log "debug" "$1" "${2:-}"; }
ru_log_info()  { _ru_log "info" "$1" "${2:-}"; }
ru_log_warn()  { _ru_log "warn" "$1" "${2:-}"; }
ru_log_error() { _ru_log "error" "$1" "${2:-}"; }

ru_log_success() {
    local message="${1:?Message required}"
    local context="${2:-}"
    # Output green success message to stderr
    printf "%b[%s]%b %b%-5s%b %s\n" \
        "$_RU_COLOR_DIM" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$_RU_COLOR_NC" \
        "$_RU_COLOR_GREEN" "OK" "$_RU_COLOR_NC" \
        "$message" >&2
    # Also log to JSONL
    if [[ -n "$RU_LOG_FILE" ]]; then
        local json_line
        if [[ -n "$context" ]]; then
            json_line="$(jq -n \
                --arg ts "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" \
                --arg level "success" \
                --arg msg "$message" \
                --argjson ctx "$context" \
                '{ts: $ts, level: $level, msg: $msg, ctx: $ctx}'
            )"
        else
            json_line="$(jq -n \
                --arg ts "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" \
                --arg level "success" \
                --arg msg "$message" \
                '{ts: $ts, level: $level, msg: $msg}'
            )"
        fi
        echo "$json_line" | jq -c '.' >> "$RU_LOG_FILE"
    fi
}

# Specialized logging functions
ru_log_skill_start() {
    local skill="${1:?Skill name required}"
    ru_log_info "Skill starting: $skill" "$(jq -n --arg skill "$skill" '{skill: $skill, event: "skill_start"}')"
}

ru_log_skill_end() {
    local skill="${1:?Skill name required}"
    local exit_code="${2:?Exit code required}"
    local duration="${3:?Duration required}"

    local status="success"
    if [[ "$exit_code" != "0" ]]; then
        status="failure"
    fi

    local context
    context="$(jq -n \
        --arg skill "$skill" \
        --arg status "$status" \
        --argjson exit_code "$exit_code" \
        --argjson duration "$duration" \
        '{skill: $skill, event: "skill_end", status: $status, exit_code: $exit_code, duration_seconds: $duration}'
    )"

    if [[ "$exit_code" == "0" ]]; then
        ru_log_info "Skill completed: $skill (${duration}s)" "$context"
    else
        ru_log_error "Skill failed: $skill (exit: $exit_code, ${duration}s)" "$context"
    fi
}

ru_log_iteration() {
    local iteration="${1:?Iteration number required}"
    local max_iterations="${2:?Max iterations required}"
    local story_id="${3:-}"

    local context
    if [[ -n "$story_id" ]]; then
        context="$(jq -n \
            --argjson iteration "$iteration" \
            --argjson max "$max_iterations" \
            --arg story "$story_id" \
            '{iteration: $iteration, max_iterations: $max, story_id: $story, event: "iteration_start"}'
        )"
    else
        context="$(jq -n \
            --argjson iteration "$iteration" \
            --argjson max "$max_iterations" \
            '{iteration: $iteration, max_iterations: $max, event: "iteration_start"}'
        )"
    fi

    ru_log_info "Iteration $iteration/$max_iterations" "$context"
}

ru_log_story_result() {
    local story_id="${1:?Story ID required}"
    local result="${2:?Result required}"  # pass/fail/blocked
    local notes="${3:-}"

    local context
    context="$(jq -n \
        --arg story "$story_id" \
        --arg result "$result" \
        --arg notes "$notes" \
        '{story_id: $story, result: $result, notes: $notes, event: "story_result"}'
    )"

    case "$result" in
        pass)
            ru_log_info "Story PASSED: $story_id" "$context"
            ;;
        fail)
            ru_log_error "Story FAILED: $story_id" "$context"
            ;;
        blocked)
            ru_log_warn "Story BLOCKED: $story_id" "$context"
            ;;
        *)
            ru_log_warn "Story completed with unknown result: $story_id ($result)" "$context"
            ;;
    esac
}

# Progress bar for terminal (non-blocking, writes to stderr)
ru_log_progress() {
    local current="${1:?Current value required}"
    local total="${2:?Total value required}"
    local label="${3:-Processing}"

    # Only show progress bar if stderr is a terminal
    if [[ ! -t 2 ]]; then
        return 0
    fi

    # Calculate percentage
    local percent=$((current * 100 / total))

    # Calculate bar width (40 characters)
    local bar_width=40
    local filled=$((current * bar_width / total))
    local empty=$((bar_width - filled))

    # Build progress bar
    local bar=""
    for ((i=0; i<filled; i++)); do
        bar+="█"
    done
    for ((i=0; i<empty; i++)); do
        bar+="░"
    done

    # Print with carriage return (overwrites previous line)
    printf "\r%b[%s]%b %3d%% %s" \
        "$_RU_COLOR_CYAN" "$bar" "$_RU_COLOR_NC" \
        "$percent" "$label" >&2

    # Add newline if complete
    if [[ "$current" -eq "$total" ]]; then
        echo >&2
    fi
}

# Section header for visual separation
ru_log_section() {
    local title="${1:?Section title required}"

    # Only show section headers if stderr is a terminal
    if [[ ! -t 2 ]]; then
        ru_log_info "$title"
        return 0
    fi

    # Calculate padding
    local total_width=70
    local title_length=${#title}
    local padding_total=$((total_width - title_length - 2))  # -2 for spaces around title
    local padding_left=$((padding_total / 2))
    local padding_right=$((padding_total - padding_left))

    # Build separator
    local left_sep=""
    local right_sep=""
    for ((i=0; i<padding_left; i++)); do
        left_sep+="═"
    done
    for ((i=0; i<padding_right; i++)); do
        right_sep+="═"
    done

    # Print section header
    printf "\n%b%s %s %s%b\n\n" \
        "$_RU_COLOR_BOLD" "$left_sep" "$title" "$right_sep" "$_RU_COLOR_NC" >&2
}

# Timer functions for measuring durations
ru_log_timer_start() {
    local timer_name="${1:?Timer name required}"

    local timestamp
    timestamp="$(ru_platform_timestamp)"
    mkdir -p "$_RU_TIMER_DIR"
    echo "$timestamp" > "$_RU_TIMER_DIR/$timer_name"
}

ru_log_timer_end() {
    local timer_name="${1:?Timer name required}"

    local timer_file="$_RU_TIMER_DIR/$timer_name"
    if [[ ! -f "$timer_file" ]]; then
        ru_log_error "Timer '$timer_name' was not started"
        echo "0"
        return 1
    fi

    local start_time
    start_time="$(cat "$timer_file")"
    local end_time
    end_time="$(ru_platform_timestamp)"

    local duration=$((end_time - start_time))

    # Clean up timer file
    rm -f "$timer_file"

    echo "$duration"
}

# Export all functions for subshells
export -f _ru_log_priority
export -f _ru_log
export -f ru_log_init
export -f ru_log_debug
export -f ru_log_info
export -f ru_log_warn
export -f ru_log_error
export -f ru_log_success
export -f ru_log_skill_start
export -f ru_log_skill_end
export -f ru_log_iteration
export -f ru_log_story_result
export -f ru_log_progress
export -f ru_log_section
export -f ru_log_timer_start
export -f ru_log_timer_end
export _RU_TIMER_DIR
