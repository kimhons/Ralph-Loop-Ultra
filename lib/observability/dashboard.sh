#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CORE_DIR="$(cd "$SCRIPT_DIR/../core" && pwd)"
source "$CORE_DIR/platform.sh"
source "$CORE_DIR/json.sh"
source "$CORE_DIR/logger.sh"

# Terminal dashboard using tput + ANSI codes (no ncurses dependency)
# Provides real-time visibility into Ralph Ultra execution

# Terminal capabilities
TPUT_AVAILABLE=0
COLORS_AVAILABLE=0

# Dashboard state
DASHBOARD_RUNNING=0
ORIGINAL_TPUT_STATE=""

# ru_dashboard_init(project_dir) — Initialize dashboard, verify terminal capabilities
ru_dashboard_init() {
    local project_dir="$1"

    # Check if tput is available
    if command -v tput >/dev/null 2>&1; then
        TPUT_AVAILABLE=1

        # Check color support
        local colors
        colors=$(tput colors 2>/dev/null || echo "0")
        if [[ "$colors" -ge 8 ]]; then
            COLORS_AVAILABLE=1
        fi

        # Save terminal state
        ORIGINAL_TPUT_STATE=$(stty -g 2>/dev/null || echo "")

        # Set up terminal: hide cursor, clear screen
        tput civis 2>/dev/null || true  # Hide cursor
        tput clear 2>/dev/null || clear

        DASHBOARD_RUNNING=1
    else
        ru_log_error "tput not available, dashboard disabled"
        return 1
    fi
}

# ru_dashboard_cleanup() — Restore terminal state on exit
ru_dashboard_cleanup() {
    if [[ "$DASHBOARD_RUNNING" -eq 1 ]]; then
        # Show cursor
        tput cnorm 2>/dev/null || true

        # Restore terminal state
        if [[ -n "$ORIGINAL_TPUT_STATE" ]]; then
            stty "$ORIGINAL_TPUT_STATE" 2>/dev/null || true
        fi

        # Clear screen one last time
        tput clear 2>/dev/null || clear

        DASHBOARD_RUNNING=0
    fi
}

# Set color (falls back gracefully if colors not available)
_dashboard_color() {
    if [[ "$COLORS_AVAILABLE" -eq 1 ]]; then
        tput setaf "$1" 2>/dev/null || true
    fi
}

# Reset color
_dashboard_reset() {
    if [[ "$COLORS_AVAILABLE" -eq 1 ]]; then
        tput sgr0 2>/dev/null || true
    fi
}

# Bold text
_dashboard_bold() {
    if [[ "$TPUT_AVAILABLE" -eq 1 ]]; then
        tput bold 2>/dev/null || true
    fi
}

# Move cursor to line, column
_dashboard_move_cursor() {
    local line="$1"
    local col="${2:-0}"
    if [[ "$TPUT_AVAILABLE" -eq 1 ]]; then
        tput cup "$line" "$col" 2>/dev/null || true
    fi
}

# Clear current line
_dashboard_clear_line() {
    if [[ "$TPUT_AVAILABLE" -eq 1 ]]; then
        tput el 2>/dev/null || true
    fi
}

# Draw progress bar
_dashboard_progress_bar() {
    local current="$1"
    local total="$2"
    local width="${3:-40}"

    local filled=0
    if [[ "$total" -gt 0 ]]; then
        filled=$(( current * width / total ))
    fi

    local bar=""
    local i
    for (( i=0; i<width; i++ )); do
        if [[ $i -lt $filled ]]; then
            bar+="█"
        else
            bar+="░"
        fi
    done

    echo -n "$bar $current/$total"
}

# Format elapsed time (seconds to HH:MM:SS)
_dashboard_format_time() {
    local seconds="$1"
    local hours=$((seconds / 3600))
    local minutes=$(( (seconds % 3600) / 60 ))
    local secs=$((seconds % 60))
    printf "%02d:%02d:%02d" "$hours" "$minutes" "$secs"
}

# Get story status icon
_dashboard_story_icon() {
    local status="$1"
    case "$status" in
        "done"|"complete"|"completed") echo "✓" ;;
        "failed"|"error") echo "✗" ;;
        "in-progress"|"running") echo "◉" ;;
        "pending"|"queued") echo "○" ;;
        "blocked") echo "⊘" ;;
        *) echo "?" ;;
    esac
}

# ru_dashboard_update_line(line_number, content) — Update a single line
ru_dashboard_update_line() {
    local line="$1"
    local content="$2"

    _dashboard_move_cursor "$line" 0
    _dashboard_clear_line
    echo -n "$content"
}

# ru_dashboard_render(project_dir) — Main render function
ru_dashboard_render() {
    local project_dir="$1"
    local session_dir="$project_dir/.ralph-ultra/sessions/current"

    # Clear screen
    tput clear 2>/dev/null || clear

    local line=0

    # Header
    _dashboard_move_cursor $((line++)) 0
    _dashboard_bold
    _dashboard_color 5  # Magenta
    echo "╔════════════════════════════════════════════════════════════════════════╗"
    _dashboard_move_cursor $((line++)) 0
    echo "║              Ralph Ultra Dashboard v1.0.0                              ║"
    _dashboard_move_cursor $((line++)) 0
    echo "╚════════════════════════════════════════════════════════════════════════╝"
    _dashboard_reset
    ((line++))

    # Read session metadata
    local max_iterations=10
    local current_iteration=0
    local start_time=0

    if [[ -f "$session_dir/session.json" ]]; then
        max_iterations=$(ru_json_get "$session_dir/session.json" ".max_iterations" "10")
        start_time=$(ru_json_get "$session_dir/session.json" ".start_time" "0")

        # Get current iteration from events
        if [[ -f "$session_dir/events.jsonl" ]]; then
            current_iteration=$(grep -c "iteration_start" "$session_dir/events.jsonl" 2>/dev/null || echo "0")
        fi
    fi

    # Progress bar
    _dashboard_move_cursor $((line++)) 0
    _dashboard_bold
    echo -n "Progress: "
    _dashboard_reset
    _dashboard_progress_bar "$current_iteration" "$max_iterations" 50
    ((line++))

    # Elapsed time
    local elapsed=0
    if [[ "$start_time" -gt 0 ]]; then
        local now
        now=$(date +%s)
        elapsed=$((now - start_time))
    fi

    _dashboard_move_cursor $((line++)) 0
    _dashboard_bold
    echo -n "Elapsed: "
    _dashboard_reset
    _dashboard_format_time "$elapsed"
    ((line++))

    # Cost estimate
    _dashboard_move_cursor $((line++)) 0
    _dashboard_bold
    echo -n "Cost: "
    _dashboard_reset
    if [[ -f "$session_dir/costs.json" ]]; then
        local total_cost
        total_cost=$(jq -r '[.[] | .cost] | add // 0' "$session_dir/costs.json" 2>/dev/null || echo "0")
        printf "\$%.2f" "$total_cost"
    else
        echo "\$0.00"
    fi
    ((line++))

    # Story status grid
    _dashboard_move_cursor $((line++)) 0
    _dashboard_bold
    _dashboard_color 3  # Yellow
    echo "Stories:"
    _dashboard_reset
    ((line++))

    if [[ -f "$project_dir/.ralph-ultra/prd.json" ]]; then
        local story_count
        story_count=$(jq -r '.stories | length' "$project_dir/.ralph-ultra/prd.json" 2>/dev/null || echo "0")

        local i
        for (( i=0; i<story_count; i++ )); do
            local story_id
            story_id=$(jq -r ".stories[$i].id" "$project_dir/.ralph-ultra/prd.json")

            local story_title
            story_title=$(jq -r ".stories[$i].title" "$project_dir/.ralph-ultra/prd.json")

            # Truncate title to 50 chars
            if [[ ${#story_title} -gt 50 ]]; then
                story_title="${story_title:0:47}..."
            fi

            # Get status from session events
            local status="pending"
            if [[ -f "$session_dir/events.jsonl" ]]; then
                # Check for story completion
                if grep -q "\"event_type\":\"story_complete\".*\"story_id\":\"$story_id\"" "$session_dir/events.jsonl" 2>/dev/null; then
                    status="done"
                elif grep -q "\"event_type\":\"story_failed\".*\"story_id\":\"$story_id\"" "$session_dir/events.jsonl" 2>/dev/null; then
                    status="failed"
                elif grep -q "\"event_type\":\"story_start\".*\"story_id\":\"$story_id\"" "$session_dir/events.jsonl" 2>/dev/null; then
                    status="in-progress"
                fi
            fi

            local icon
            icon=$(_dashboard_story_icon "$status")

            _dashboard_move_cursor $((line++)) 2
            case "$status" in
                "done") _dashboard_color 2 ;;  # Green
                "failed") _dashboard_color 1 ;;  # Red
                "in-progress") _dashboard_color 3 ;;  # Yellow
                *) _dashboard_color 7 ;;  # White
            esac
            echo -n "$icon $story_id: $story_title"
            _dashboard_reset
        done
    else
        _dashboard_move_cursor $((line++)) 2
        _dashboard_color 1
        echo "No stories found (prd.json missing)"
        _dashboard_reset
    fi

    ((line++))

    # Skill results
    _dashboard_move_cursor $((line++)) 0
    _dashboard_bold
    _dashboard_color 3
    echo "Last Skill Results:"
    _dashboard_reset
    ((line++))

    if [[ -f "$session_dir/events.jsonl" ]]; then
        # Get last skill_run event
        local last_skill
        last_skill=$(grep "\"event_type\":\"skill_run\"" "$session_dir/events.jsonl" 2>/dev/null | tail -n 1 || echo "")

        if [[ -n "$last_skill" ]]; then
            local skill_name
            skill_name=$(echo "$last_skill" | jq -r '.data.skill_name // "unknown"')

            local skill_status
            skill_status=$(echo "$last_skill" | jq -r '.data.status // "unknown"')

            _dashboard_move_cursor $((line++)) 2
            echo -n "$skill_name: "

            if [[ "$skill_status" == "success" ]]; then
                _dashboard_color 2
                echo "PASS"
            else
                _dashboard_color 1
                echo "FAIL"
            fi
            _dashboard_reset
        else
            _dashboard_move_cursor $((line++)) 2
            echo "No skill runs yet"
        fi
    fi

    ((line++))

    # Last 5 log lines
    _dashboard_move_cursor $((line++)) 0
    _dashboard_bold
    _dashboard_color 3
    echo "Recent Logs:"
    _dashboard_reset
    ((line++))

    if [[ -f "$session_dir/events.jsonl" ]]; then
        local log_lines
        log_lines=$(tail -n 5 "$session_dir/events.jsonl" 2>/dev/null || echo "")

        if [[ -n "$log_lines" ]]; then
            while IFS= read -r log_line; do
                local timestamp
                timestamp=$(echo "$log_line" | jq -r '.timestamp // ""' | cut -d'T' -f2 | cut -d'.' -f1)

                local event_type
                event_type=$(echo "$log_line" | jq -r '.event_type // "unknown"')

                _dashboard_move_cursor $((line++)) 2
                _dashboard_color 6  # Cyan
                echo -n "[$timestamp] "
                _dashboard_reset
                echo "$event_type"
            done <<< "$log_lines"
        fi
    fi

    ((line++))

    # Footer
    _dashboard_move_cursor $((line++)) 0
    _dashboard_bold
    _dashboard_color 5
    echo "╔════════════════════════════════════════════════════════════════════════╗"
    _dashboard_move_cursor $((line++)) 0
    echo "║  Press 'q' to quit  |  Press 'r' to refresh                           ║"
    _dashboard_move_cursor $((line++)) 0
    echo "╚════════════════════════════════════════════════════════════════════════╝"
    _dashboard_reset
}

# ru_dashboard_run(project_dir) — Main loop
ru_dashboard_run() {
    local project_dir="$1"

    # Initialize dashboard
    if ! ru_dashboard_init "$project_dir"; then
        return 1
    fi

    # Set up cleanup trap
    trap ru_dashboard_cleanup EXIT INT TERM

    # Main loop
    while true; do
        # Render dashboard
        ru_dashboard_render "$project_dir"

        # Non-blocking read with 2-second timeout
        local key=""
        if read -t 2 -n 1 key 2>/dev/null; then
            case "$key" in
                q|Q)
                    ru_log_info "Dashboard quit requested"
                    break
                    ;;
                r|R)
                    # Force refresh (will happen on next iteration anyway)
                    continue
                    ;;
            esac
        fi

        # Check if session is still running
        local session_dir="$project_dir/.ralph-ultra/sessions/current"
        if [[ -f "$session_dir/session.json" ]]; then
            local end_time
            end_time=$(ru_json_get "$session_dir/session.json" ".end_time" "")

            if [[ -n "$end_time" && "$end_time" != "null" ]]; then
                ru_log_info "Session ended, dashboard will exit in 5 seconds"
                sleep 5
                break
            fi
        fi
    done

    # Cleanup is handled by trap
}

# Export functions
export -f ru_dashboard_init
export -f ru_dashboard_render
export -f ru_dashboard_update_line
export -f ru_dashboard_run
export -f ru_dashboard_cleanup
