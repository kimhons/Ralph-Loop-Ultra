#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CORE_DIR="$(cd "$SCRIPT_DIR/../core" && pwd)"
source "$CORE_DIR/platform.sh"
source "$CORE_DIR/json.sh"
source "$CORE_DIR/logger.sh"

# Session recording and playback
# Records all events during execution for later analysis and replay

# Global sequence counter for events
SEQUENCE_COUNTER=0

# ru_session_init(project_dir) — Create new session directory
ru_session_init() {
    local project_dir="$1"

    # Generate session ID
    local timestamp
    timestamp=$(date +%Y%m%d_%H%M%S)

    local random_hash
    random_hash=$(ru_platform_md5_string "$$$(date +%s)" | head -c 8)

    local session_id="${timestamp}_${random_hash}"

    # Create session directory
    local sessions_dir="$project_dir/.ralph-ultra/sessions"
    local session_dir="$sessions_dir/$session_id"

    mkdir -p "$session_dir"

    # Create symlink to current session
    local current_link="$sessions_dir/current"
    rm -f "$current_link"
    ln -s "$session_dir" "$current_link"

    # Get configuration for session metadata
    local tool="claude-code"
    local security_mode="safe"
    local max_iterations=10

    if [[ -f "$project_dir/.ralph-ultra/config.json" ]]; then
        tool=$(jq -r '.tool // "claude-code"' "$project_dir/.ralph-ultra/config.json")
        security_mode=$(jq -r '.security.mode // "safe"' "$project_dir/.ralph-ultra/config.json")
        max_iterations=$(jq -r '.loop.max_iterations // 10' "$project_dir/.ralph-ultra/config.json")
    fi

    # Initialize session metadata
    local start_time
    start_time=$(date +%s)

    local session_data
    session_data=$(jq -n \
        --arg session_id "$session_id" \
        --arg start_time "$start_time" \
        --arg tool "$tool" \
        --arg security_mode "$security_mode" \
        --argjson max_iterations "$max_iterations" \
        '{
            session_id: $session_id,
            start_time: ($start_time | tonumber),
            end_time: null,
            tool: $tool,
            security_mode: $security_mode,
            max_iterations: $max_iterations,
            stories_completed: 0,
            stories_failed: 0,
            total_duration: 0,
            status: "running"
        }')

    echo "$session_data" > "$session_dir/session.json"

    # Initialize events file (empty)
    : > "$session_dir/events.jsonl"

    # Reset sequence counter
    SEQUENCE_COUNTER=0

    ru_log_info "Session initialized: $session_id"
    echo "$session_id"
}

# ru_session_record(project_dir, event_type, data) — Append event to session log
ru_session_record() {
    local project_dir="$1"
    local event_type="$2"
    local data="$3"  # JSON string

    local session_dir="$project_dir/.ralph-ultra/sessions/current"

    if [[ ! -d "$session_dir" ]]; then
        ru_log_error "No active session found"
        return 1
    fi

    # Increment sequence counter
    ((SEQUENCE_COUNTER++))

    # Create event
    local timestamp
    timestamp=$(date -u '+%Y-%m-%dT%H:%M:%SZ')

    local event
    event=$(jq -n \
        --arg timestamp "$timestamp" \
        --arg event_type "$event_type" \
        --argjson data "$data" \
        --argjson seq "$SEQUENCE_COUNTER" \
        '{
            timestamp: $timestamp,
            event_type: $event_type,
            data: $data,
            sequence_number: $seq
        }')

    # Append to events.jsonl
    echo "$event" >> "$session_dir/events.jsonl"

    ru_log_debug "Recorded event: $event_type (seq: $SEQUENCE_COUNTER)"
}

# ru_session_end(project_dir) — Finalize session
ru_session_end() {
    local project_dir="$1"
    local session_dir="$project_dir/.ralph-ultra/sessions/current"

    if [[ ! -d "$session_dir" ]]; then
        ru_log_error "No active session found"
        return 1
    fi

    if [[ ! -f "$session_dir/session.json" ]]; then
        ru_log_error "Session metadata not found"
        return 1
    fi

    # Get start time
    local start_time
    start_time=$(jq -r '.start_time' "$session_dir/session.json")

    # Calculate end time and duration
    local end_time
    end_time=$(date +%s)

    local total_duration=$((end_time - start_time))

    # Count completed and failed stories from events
    local stories_completed=0
    local stories_failed=0

    if [[ -f "$session_dir/events.jsonl" ]]; then
        stories_completed=$(grep -c "\"event_type\":\"story_complete\"" "$session_dir/events.jsonl" 2>/dev/null || echo "0")
        stories_failed=$(grep -c "\"event_type\":\"story_failed\"" "$session_dir/events.jsonl" 2>/dev/null || echo "0")
    fi

    # Determine final status
    local status="completed"
    if [[ "$stories_failed" -gt 0 ]]; then
        status="partial"
    fi

    # Check for error events
    if [[ -f "$session_dir/events.jsonl" ]]; then
        local error_count
        error_count=$(grep -c "\"event_type\":\"error\"" "$session_dir/events.jsonl" 2>/dev/null || echo "0")
        if [[ "$error_count" -gt 0 ]]; then
            status="error"
        fi
    fi

    # Update session metadata
    local updated_session
    updated_session=$(jq \
        --argjson end_time "$end_time" \
        --argjson duration "$total_duration" \
        --argjson completed "$stories_completed" \
        --argjson failed "$stories_failed" \
        --arg status "$status" \
        '.end_time = $end_time |
         .total_duration = $duration |
         .stories_completed = $completed |
         .stories_failed = $failed |
         .status = $status' \
        "$session_dir/session.json")

    echo "$updated_session" > "$session_dir/session.json"

    ru_log_info "Session ended: duration=${total_duration}s, completed=$stories_completed, failed=$stories_failed"
}

# Format event for display
_session_format_event() {
    local event="$1"

    local timestamp
    timestamp=$(echo "$event" | jq -r '.timestamp' | cut -d'T' -f2 | cut -d'.' -f1)

    local event_type
    event_type=$(echo "$event" | jq -r '.event_type')

    local data
    data=$(echo "$event" | jq -r '.data')

    # Color code by event type
    local color="\033[0m"  # Reset
    case "$event_type" in
        iteration_start|story_start)
            color="\033[1;34m"  # Bold Blue
            ;;
        iteration_end|story_complete)
            color="\033[1;32m"  # Bold Green
            ;;
        story_failed|error)
            color="\033[1;31m"  # Bold Red
            ;;
        skill_run)
            color="\033[1;33m"  # Bold Yellow
            ;;
        checkpoint)
            color="\033[1;35m"  # Bold Magenta
            ;;
    esac

    echo -e "${color}[$timestamp] $event_type\033[0m"
    echo "$data" | jq -C '.' 2>/dev/null || echo "$data"
    echo ""
}

# ru_session_replay(session_id) — Replay a recorded session
ru_session_replay() {
    local session_id="$1"

    # Find session directory
    local session_dir=""

    # Check if it's an absolute path
    if [[ -d "$session_id" ]]; then
        session_dir="$session_id"
    else
        # Search in standard locations
        local base_dirs=(
            "$PWD/.ralph-ultra/sessions"
            "/private/tmp/ralph-ultra-sessions"
        )

        for base in "${base_dirs[@]}"; do
            if [[ -d "$base/$session_id" ]]; then
                session_dir="$base/$session_id"
                break
            fi
        done
    fi

    if [[ ! -d "$session_dir" ]]; then
        ru_log_error "Session not found: $session_id"
        return 1
    fi

    if [[ ! -f "$session_dir/events.jsonl" ]]; then
        ru_log_error "No events found for session: $session_id"
        return 1
    fi

    ru_log_info "Replaying session: $session_id"
    echo ""

    # Read session metadata
    if [[ -f "$session_dir/session.json" ]]; then
        echo "Session Metadata:"
        jq -C '.' "$session_dir/session.json"
        echo ""
    fi

    # Replay events
    local prev_timestamp=0

    while IFS= read -r event; do
        if [[ -z "$event" ]]; then
            continue
        fi

        # Get timestamp
        local timestamp_str
        timestamp_str=$(echo "$event" | jq -r '.timestamp')

        local current_timestamp
        # Cross-platform timestamp parsing
        local ts_clean
        ts_clean=$(echo "$timestamp_str" | cut -d'.' -f1 | tr -d 'TZ' | sed 's/-//g;s/://g')
        if [[ "$RALPH_ULTRA_OS" == "Darwin" ]]; then
            current_timestamp=$(date -j -f "%Y%m%d%H%M%S" "$ts_clean" "+%s" 2>/dev/null || echo "0")
        else
            current_timestamp=$(date -d "$(echo "$timestamp_str" | cut -d'.' -f1)" "+%s" 2>/dev/null || echo "0")
        fi

        # Calculate sleep duration (respect original timing, capped at 2s)
        if [[ "$prev_timestamp" -gt 0 && "$current_timestamp" -gt 0 ]]; then
            local delta=$((current_timestamp - prev_timestamp))
            if [[ "$delta" -gt 0 && "$delta" -lt 3 ]]; then
                sleep "$delta"
            elif [[ "$delta" -ge 3 ]]; then
                sleep 2
            fi
        fi

        prev_timestamp=$current_timestamp

        # Display event
        _session_format_event "$event"

    done < "$session_dir/events.jsonl"

    ru_log_info "Replay complete"
}

# ru_session_list(project_dir) — List all sessions
ru_session_list() {
    local project_dir="$1"
    local sessions_dir="$project_dir/.ralph-ultra/sessions"

    if [[ ! -d "$sessions_dir" ]]; then
        ru_log_error "No sessions directory found"
        echo "[]"
        return 1
    fi

    # Collect session data
    local sessions_json="[]"

    for session_path in "$sessions_dir"/*; do
        # Skip 'current' symlink
        if [[ "$(basename "$session_path")" == "current" ]]; then
            continue
        fi

        if [[ ! -d "$session_path" ]]; then
            continue
        fi

        local session_file="$session_path/session.json"
        if [[ ! -f "$session_file" ]]; then
            continue
        fi

        local session_data
        session_data=$(cat "$session_file")

        sessions_json=$(echo "$sessions_json" | jq --argjson session "$session_data" '. += [$session]')
    done

    # Sort by start_time descending
    sessions_json=$(echo "$sessions_json" | jq 'sort_by(.start_time) | reverse')

    # Output JSON to stdout
    echo "$sessions_json"

    # Output formatted table to stderr
    {
        echo ""
        echo "Session History:"
        echo "─────────────────────────────────────────────────────────────────────"
        printf "%-25s %-20s %-10s %-8s %-12s\n" "Session ID" "Start Time" "Duration" "Stories" "Status"
        echo "─────────────────────────────────────────────────────────────────────"

        echo "$sessions_json" | jq -r '.[] |
            [.session_id, .start_time, .total_duration, (.stories_completed | tostring), .status] |
            @tsv' | while IFS=$'\t' read -r session_id start_time duration completed status; do

            # Format start time
            local start_formatted
            start_formatted=$(date -r "$start_time" "+%Y-%m-%d %H:%M:%S" 2>/dev/null || echo "$start_time")

            # Format duration
            local duration_formatted
            if [[ "$duration" -gt 0 ]]; then
                local hours=$((duration / 3600))
                local minutes=$(( (duration % 3600) / 60 ))
                local seconds=$((duration % 60))
                duration_formatted=$(printf "%02d:%02d:%02d" "$hours" "$minutes" "$seconds")
            else
                duration_formatted="--:--:--"
            fi

            printf "%-25s %-20s %-10s %-8s %-12s\n" \
                "$session_id" "$start_formatted" "$duration_formatted" "$completed" "$status"
        done

        echo "─────────────────────────────────────────────────────────────────────"
        echo ""
    } >&2
}

# ru_session_cleanup(project_dir, keep_count) — Remove old sessions
ru_session_cleanup() {
    local project_dir="$1"
    local keep_count="${2:-10}"

    local sessions_dir="$project_dir/.ralph-ultra/sessions"

    if [[ ! -d "$sessions_dir" ]]; then
        ru_log_error "No sessions directory found"
        return 1
    fi

    # Get list of sessions sorted by date (oldest first)
    local sessions=()
    while IFS= read -r session_path; do
        if [[ "$(basename "$session_path")" == "current" ]]; then
            continue
        fi

        if [[ -d "$session_path" ]]; then
            sessions+=("$session_path")
        fi
    done < <(find "$sessions_dir" -mindepth 1 -maxdepth 1 -type d | sort)

    local total_count=${#sessions[@]}

    if [[ "$total_count" -le "$keep_count" ]]; then
        ru_log_info "No cleanup needed ($total_count sessions, keeping $keep_count)"
        return 0
    fi

    local remove_count=$((total_count - keep_count))

    ru_log_info "Cleaning up $remove_count old sessions (keeping $keep_count most recent)"

    # Remove oldest sessions
    local i
    for (( i=0; i<remove_count; i++ )); do
        local session_path="${sessions[$i]}"
        local session_id
        session_id=$(basename "$session_path")

        ru_log_debug "Removing session: $session_id"
        rm -rf "$session_path"
    done

    ru_log_info "Cleanup complete"
}

# Export functions
export -f ru_session_init
export -f ru_session_record
export -f ru_session_end
export -f ru_session_replay
export -f ru_session_list
export -f ru_session_cleanup
