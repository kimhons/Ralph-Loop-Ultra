#!/usr/bin/env bash
# Ralph Ultra - Smart Adaptive Loop Engine
# Core iteration engine that drives autonomous development
# Version: 1.0.0

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/platform.sh"
source "$SCRIPT_DIR/json.sh"
source "$SCRIPT_DIR/logger.sh"
source "$SCRIPT_DIR/security.sh"

# ============================================================================
# Main Loop Entry Point
# ============================================================================

ru_loop_start() {
    local project_dir="$1"
    local max_iterations="${2:-10}"
    local tool="${3:-claude}"

    ru_log_info "Starting Ralph Ultra loop: max=$max_iterations, tool=$tool"

    # Validate project directory
    if [[ ! -d "$project_dir" ]]; then
        ru_log_error "Project directory not found: $project_dir"
        return 1
    fi

    # Ensure .ralph-ultra structure exists
    local ralph_dir="$project_dir/.ralph-ultra"
    local session_dir="$ralph_dir/sessions/current"
    mkdir -p "$ralph_dir/cache"
    mkdir -p "$session_dir"

    # Validate PRD exists
    local prd_file="$project_dir/.ralph-ultra/prd.json"
    if [[ ! -f "$prd_file" ]]; then
        ru_log_error "PRD file not found: $prd_file"
        return 1
    fi

    # Check for resume
    if ru_loop_resume "$project_dir"; then
        ru_log_info "Resuming from checkpoint"
    else
        ru_log_info "Starting fresh session"
        # Initialize session state files first
        echo '{}' > "$session_dir/checkpoint.json"
        echo '{}' > "$session_dir/failures.json"
        ru_json_set "$session_dir/checkpoint.json" '.iteration' '0'
        ru_json_set "$session_dir/checkpoint.json" '.start_time' "\"$(date -u +%Y-%m-%dT%H:%M:%SZ)\""
    fi

    # Run pre-flight skills
    ru_log_info "Running pre-flight skills"
    ru_loop_run_skills "$project_dir" "pre-flight"

    # Get security mode
    local security_mode
    ru_security_init "$project_dir"
    security_mode="$(ru_security_get_mode)"
    ru_log_info "Security mode: $security_mode"

    # Main loop
    local iteration=0
    local current_story=""
    local completed_count=0
    local failed_count=0

    # Load checkpoint if exists
    local checkpoint_file="$session_dir/checkpoint.json"
    if [[ -f "$checkpoint_file" ]]; then
        iteration=$(ru_json_get "$checkpoint_file" '.iteration' 2>/dev/null || echo "0")
        current_story=$(ru_json_get "$checkpoint_file" '.current_story' 2>/dev/null || echo "")
    fi

    while [[ $iteration -lt $max_iterations ]]; do
        iteration=$((iteration + 1))
        ru_log_info "=== Iteration $iteration/$max_iterations ==="

        # Pick next story
        local story_id
        story_id=$(ru_loop_pick_story "$project_dir")

        if [[ -z "$story_id" ]]; then
            ru_log_info "No more stories to process. All work complete!"
            break
        fi

        ru_log_info "Working on story: $story_id"

        # Build prompt for this story
        local prompt
        prompt=$(ru_loop_build_prompt "$project_dir" "$story_id" "$iteration")

        # Execute AI tool
        local output_file="$session_dir/iteration_${iteration}_output.txt"
        local exit_code=0

        ru_loop_execute "$project_dir" "$prompt" "$tool" "$security_mode" > "$output_file" 2>&1 || exit_code=$?

        if [[ $exit_code -ne 0 ]]; then
            ru_log_warn "Execution failed with code $exit_code"
            ru_loop_handle_failure "$project_dir" "$story_id" "$(cat "$output_file")" "$iteration"
            failed_count=$((failed_count + 1))

            # API backoff if needed
            if [[ $exit_code -eq 124 ]] || grep -q "rate.limit\|429\|throttle" "$output_file" 2>/dev/null; then
                ru_log_warn "API rate limit detected, backing off"
                ru_loop_api_backoff "$failed_count"
            fi

            # Save checkpoint and continue
            ru_loop_checkpoint "$project_dir" "$iteration" "$story_id"
            continue
        fi

        # Check if story is complete
        if ru_loop_check_completion "$project_dir" "$story_id" "$output_file"; then
            ru_log_success "Story $story_id completed!"
            completed_count=$((completed_count + 1))

            # Run post-story skills
            ru_loop_run_skills "$project_dir" "post-story"
        else
            ru_log_warn "Story $story_id not complete yet"
        fi

        # Run post-iteration skills
        ru_loop_run_skills "$project_dir" "post-iteration"

        # Save checkpoint
        ru_loop_checkpoint "$project_dir" "$iteration" "$story_id"

        # Reset failure counter on success
        failed_count=0
    done

    # Final summary
    ru_log_info "=== Loop Complete ==="
    ru_log_info "Iterations: $iteration/$max_iterations"
    ru_log_info "Stories completed: $completed_count"

    # Save final state
    ru_json_set "$session_dir/checkpoint.json" '.end_time' "\"$(date -u +%Y-%m-%dT%H:%M:%SZ)\""
    ru_json_set "$session_dir/checkpoint.json" '.final_iteration' "$iteration"
    ru_json_set "$session_dir/checkpoint.json" '.completed_count' "$completed_count"

    return 0
}

# ============================================================================
# Story Selection
# ============================================================================

ru_loop_pick_story() {
    local project_dir="$1"
    local prd_file="$project_dir/.ralph-ultra/prd.json"

    if [[ ! -f "$prd_file" ]]; then
        return 1
    fi

    # Get all stories
    local stories
    stories=$(ru_json_get "$prd_file" '.stories' 2>/dev/null || echo "[]")

    if [[ "$stories" == "[]" ]] || [[ -z "$stories" ]]; then
        return 0
    fi

    # Load failure counts
    local failures_file="$project_dir/.ralph-ultra/sessions/current/failures.json"
    if [[ ! -f "$failures_file" ]]; then
        echo "{}" > "$failures_file"
    fi

    # Find eligible story (not done, not blocked, dependencies met, fewest failures)
    # This is a simplified version - in production would use jq for complex queries
    local best_story=""
    local best_priority=999999

    # Extract story IDs (simplified - assumes stories array exists)
    # In production, would use proper JSON parsing
    local story_count
    story_count=$(echo "$stories" | grep -o '"id"' | wc -l | tr -d ' ')

    local i=0
    while [[ $i -lt $story_count ]]; do
        local story_id
        local story_status
        local story_priority

        # Get story details (use jq -r for raw strings)
        story_id=$(jq -r ".stories[$i].id // empty" "$prd_file" 2>/dev/null || echo "")
        story_status=$(jq -r ".stories[$i].status // \"todo\"" "$prd_file" 2>/dev/null || echo "todo")
        story_priority=$(jq -r ".stories[$i].priority // 999" "$prd_file" 2>/dev/null || echo "999")

        if [[ -z "$story_id" ]]; then
            i=$((i + 1))
            continue
        fi

        # Skip completed or blocked stories
        if [[ "$story_status" == "done" ]] || [[ "$story_status" == "blocked" ]]; then
            i=$((i + 1))
            continue
        fi

        # Check failure count (circuit breaker)
        local failure_count
        failure_count=$(jq -r ".[\"${story_id}\"].count // 0" "$failures_file" 2>/dev/null || echo "0")

        if [[ $failure_count -ge 3 ]]; then
            ru_log_warn "Story $story_id has $failure_count failures, skipping"
            i=$((i + 1))
            continue
        fi

        # Check dependencies (simplified - would need proper parsing)
        local dependencies_met=1
        local deps
        deps=$(jq -r ".stories[$i].depends_on // [] | if . == [] then \"[]\" else tojson end" "$prd_file" 2>/dev/null || echo "[]")

        if [[ "$deps" != "[]" ]] && [[ -n "$deps" ]]; then
            # Check each dependency status
            # Simplified: assume dependencies met for now
            # Production version would iterate and check status
            dependencies_met=1
        fi

        if [[ $dependencies_met -eq 0 ]]; then
            i=$((i + 1))
            continue
        fi

        # Calculate effective priority (lower is better)
        local effective_priority=$((story_priority + failure_count * 100))

        if [[ $effective_priority -lt $best_priority ]]; then
            best_story="$story_id"
            best_priority=$effective_priority
        fi

        i=$((i + 1))
    done

    echo "$best_story"
}

# ============================================================================
# Prompt Building
# ============================================================================

ru_loop_build_prompt() {
    local project_dir="$1"
    local story_id="$2"
    local iteration="$3"

    local prompt=""

    # Add enhanced prompt if exists
    local enhanced_prompt="$project_dir/.ralph-ultra/cache/enhanced_prompt.md"
    if [[ -f "$enhanced_prompt" ]]; then
        prompt+="$(cat "$enhanced_prompt")"
        prompt+=$'\n\n'
    fi

    # Add project CLAUDE.md if exists
    if [[ -f "$project_dir/CLAUDE.md" ]]; then
        prompt+="# Project Context"$'\n'
        prompt+="$(cat "$project_dir/CLAUDE.md")"
        prompt+=$'\n\n'
    fi

    # Add skill outputs from cache
    local cache_dir="$project_dir/.ralph-ultra/cache"
    if [[ -d "$cache_dir" ]]; then
        for skill_output in "$cache_dir"/*.md; do
            if [[ -f "$skill_output" ]] && [[ "$skill_output" != "$enhanced_prompt" ]]; then
                prompt+="# Skill Output: $(basename "$skill_output" .md)"$'\n'
                prompt+="$(cat "$skill_output")"
                prompt+=$'\n\n'
            fi
        done
    fi

    # Add progress context
    prompt+="# Progress Context"$'\n'
    prompt+="Iteration: $iteration"$'\n'

    local prd_file="$project_dir/.ralph-ultra/prd.json"
    if [[ -f "$prd_file" ]]; then
        local completed_stories
        completed_stories=$(ru_json_get "$prd_file" '[.stories[] | select(.status=="done")] | length' 2>/dev/null || echo "0")
        prompt+="Completed stories: $completed_stories"$'\n'
    fi

    # Add failure context if this story has failures
    local failures_file="$project_dir/.ralph-ultra/sessions/current/failures.json"
    if [[ -f "$failures_file" ]]; then
        local last_error
        last_error=$(ru_json_get "$failures_file" ".[\"${story_id}\"].last_error // empty" 2>/dev/null || echo "")
        if [[ -n "$last_error" ]]; then
            prompt+=$'\n'"# Previous Attempt Failed"$'\n'
            prompt+="Last error for this story:"$'\n'
            prompt+="$last_error"$'\n\n'
        fi
    fi

    # Add current story details
    prompt+=$'\n'"# Current Story: $story_id"$'\n'

    if [[ -f "$prd_file" ]]; then
        # Find story in PRD (simplified)
        local story_title
        local story_description
        local story_acceptance

        story_title=$(ru_json_get "$prd_file" "[.stories[] | select(.id==\"$story_id\")][0].title // empty" 2>/dev/null || echo "")
        story_description=$(ru_json_get "$prd_file" "[.stories[] | select(.id==\"$story_id\")][0].description // empty" 2>/dev/null || echo "")
        story_acceptance=$(ru_json_get "$prd_file" "[.stories[] | select(.id==\"$story_id\")][0].acceptance_criteria // empty" 2>/dev/null || echo "")

        if [[ -n "$story_title" ]]; then
            prompt+="Title: $story_title"$'\n'
        fi
        if [[ -n "$story_description" ]]; then
            prompt+="Description: $story_description"$'\n'
        fi
        if [[ -n "$story_acceptance" ]]; then
            prompt+="Acceptance Criteria: $story_acceptance"$'\n'
        fi
    fi

    # Add instructions
    prompt+=$'\n'"# Instructions"$'\n'
    prompt+="1. Implement the story requirements"$'\n'
    prompt+="2. Write tests for all new functionality"$'\n'
    prompt+="3. Run all tests and ensure they pass"$'\n'
    prompt+="4. Update prd.json story status to 'done' when complete"$'\n'
    prompt+="5. Reply with <promise>COMPLETE</promise> when finished"$'\n'

    echo "$prompt"
}

# ============================================================================
# Execution
# ============================================================================

ru_loop_execute() {
    local project_dir="$1"
    local prompt="$2"
    local tool="$3"
    local security_mode="$4"

    # Get security flags
    local security_flags
    security_flags=$(ru_security_get_flags "$tool")

    # Change to project directory
    cd "$project_dir" || return 1

    local exit_code=0

    case "$tool" in
        claude)
            ru_log_debug "Executing: claude --print <prompt> $security_flags"
            # shellcheck disable=SC2086
            echo "$prompt" | claude --print $security_flags || exit_code=$?
            ;;
        amp)
            ru_log_debug "Executing: amp --prompt <prompt> $security_flags"
            # shellcheck disable=SC2086
            amp --prompt "$prompt" $security_flags || exit_code=$?
            ;;
        *)
            ru_log_error "Unknown tool: $tool"
            return 1
            ;;
    esac

    return $exit_code
}

# ============================================================================
# Completion Check
# ============================================================================

ru_loop_check_completion() {
    local project_dir="$1"
    local story_id="$2"
    local output_file="$3"

    # Check for completion marker in output
    if ! grep -q "<promise>COMPLETE</promise>" "$output_file" 2>/dev/null; then
        return 1
    fi

    # Verify story status updated in prd.json
    local prd_file="$project_dir/.ralph-ultra/prd.json"
    if [[ ! -f "$prd_file" ]]; then
        return 1
    fi

    local story_status
    story_status=$(jq -r "[.stories[] | select(.id==\"$story_id\")][0].status // empty" "$prd_file" 2>/dev/null || echo "")

    if [[ "$story_status" == "done" ]]; then
        return 0
    fi

    return 1
}

# ============================================================================
# Failure Handling
# ============================================================================

ru_loop_handle_failure() {
    local project_dir="$1"
    local story_id="$2"
    local error_output="$3"
    local iteration="$4"

    local failures_file="$project_dir/.ralph-ultra/sessions/current/failures.json"

    # Get current failure count
    local failure_count
    failure_count=$(ru_json_get "$failures_file" ".[\"${story_id}\"].count // 0" 2>/dev/null || echo "0")
    failure_count=$((failure_count + 1))

    # Update failure tracking using jq directly for nested key updates
    local tmp_failures
    tmp_failures=$(jq --arg sid "$story_id" --argjson cnt "$failure_count" --argjson iter "$iteration" \
        '.[$sid] = ((.[$sid] // {}) + {count: $cnt, last_iteration: $iter})' "$failures_file")
    echo "$tmp_failures" > "$failures_file"

    # Store truncated error (first 500 chars)
    local error_summary
    error_summary=$(echo "$error_output" | head -c 500)
    tmp_failures=$(jq --arg sid "$story_id" --arg err "$error_summary" \
        '.[$sid].last_error = $err' "$failures_file")
    echo "$tmp_failures" > "$failures_file"

    ru_log_warn "Story $story_id failure count: $failure_count"

    # Circuit breaker: 3 failures = blocked
    if [[ $failure_count -ge 3 ]]; then
        ru_log_error "Story $story_id has $failure_count failures, marking as BLOCKED"
        local prd_file="$project_dir/.ralph-ultra/prd.json"
        if [[ -f "$prd_file" ]]; then
            # Update story status to blocked
            local tmp_prd
            tmp_prd=$(jq --arg sid "$story_id" \
                '(.stories[] | select(.id == $sid)).status = "blocked"' "$prd_file")
            echo "$tmp_prd" > "$prd_file"
        fi
    fi
}

# ============================================================================
# Checkpointing
# ============================================================================

ru_loop_checkpoint() {
    local project_dir="$1"
    local iteration="$2"
    local story_id="$3"

    local checkpoint_file="$project_dir/.ralph-ultra/sessions/current/checkpoint.json"

    ru_json_set "$checkpoint_file" '.iteration' "$iteration"
    ru_json_set "$checkpoint_file" '.current_story' "$story_id"
    ru_json_set "$checkpoint_file" '.last_checkpoint' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"

    ru_log_debug "Checkpoint saved: iteration=$iteration, story=$story_id"
}

ru_loop_resume() {
    local project_dir="$1"
    local checkpoint_file="$project_dir/.ralph-ultra/sessions/current/checkpoint.json"

    if [[ ! -f "$checkpoint_file" ]]; then
        return 1
    fi

    local iteration
    local story
    iteration=$(ru_json_get "$checkpoint_file" '.iteration' 2>/dev/null || echo "")
    story=$(ru_json_get "$checkpoint_file" '.current_story' 2>/dev/null || echo "")

    if [[ -n "$iteration" ]] && [[ -n "$story" ]]; then
        ru_log_info "Resuming from iteration $iteration, story $story"
        return 0
    fi

    return 1
}

# ============================================================================
# Skills Integration
# ============================================================================

ru_loop_run_skills() {
    local project_dir="$1"
    local phase="$2"

    local skills_to_run=()

    case "$phase" in
        pre-flight)
            skills_to_run=("environment-doctor" "deep-codebase-navigator")
            ;;
        post-iteration)
            skills_to_run=("security-auditor" "performance-guardian")
            ;;
        post-story)
            skills_to_run=("flaky-test-detector")
            ;;
        *)
            ru_log_warn "Unknown skill phase: $phase"
            return 0
            ;;
    esac

    for skill in "${skills_to_run[@]}"; do
        ru_log_debug "Running skill: $skill ($phase)"

        # Check if skill runner exists
        local runner_script="$SCRIPT_DIR/../skills/_runner.sh"
        if [[ -f "$runner_script" ]]; then
            # Source runner only once
            if ! declare -f ru_skill_run &>/dev/null; then
                # shellcheck disable=SC1090
                source "$runner_script"
            fi
            ru_skill_run "$skill" "$project_dir" || ru_log_warn "Skill $skill failed (non-fatal)"
        else
            ru_log_warn "Skill runner not found, skipping $skill"
        fi
    done
}

# ============================================================================
# API Backoff
# ============================================================================

ru_loop_api_backoff() {
    local attempt="$1"

    # Exponential backoff: 2s, 4s, 8s, 16s, 32s, cap at 60s
    local delay=$((2 ** attempt))
    if [[ $delay -gt 60 ]]; then
        delay=60
    fi

    ru_log_info "Backing off for ${delay}s before retry"
    sleep "$delay"
}

# ============================================================================
# Export Functions
# ============================================================================

export -f ru_loop_start
export -f ru_loop_pick_story
export -f ru_loop_build_prompt
export -f ru_loop_execute
export -f ru_loop_check_completion
export -f ru_loop_handle_failure
export -f ru_loop_checkpoint
export -f ru_loop_resume
export -f ru_loop_run_skills
export -f ru_loop_api_backoff
