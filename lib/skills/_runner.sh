#!/usr/bin/env bash
# _runner.sh - Skill Framework for Ralph Ultra
# Provides skill discovery, validation, and execution with parallel support

set -euo pipefail

# Source core dependencies
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CORE_DIR="$(cd "$SCRIPT_DIR/../core" && pwd)"
source "$CORE_DIR/platform.sh"
source "$CORE_DIR/json.sh"
source "$CORE_DIR/logger.sh"

# Skill Contract - Every skill must implement:
# - skill_name()       : Returns skill name string
# - skill_version()    : Returns semver version (e.g., "1.0.0")
# - skill_run()        : Main execution (args: project_dir, config_json_path)
# - skill_check_deps() : Verify dependencies, returns 0 if OK

# ru_skill_discover - Find all skill files in skills directories
# Args: project_dir
# Output: Newline-separated list of skill file paths (absolute)
ru_skill_discover() {
    local project_dir="${1:-.}"
    local skills=()

    # Check project-local skills directory
    if [[ -d "$project_dir/.ralph-ultra/skills" ]]; then
        while IFS= read -r -d '' skill_file; do
            # Skip _runner.sh itself
            if [[ "$(basename "$skill_file")" != "_runner.sh" ]]; then
                skills+=("$skill_file")
            fi
        done < <(find "$project_dir/.ralph-ultra/skills" -maxdepth 1 -name "*.sh" -type f -print0 2>/dev/null || true)
    fi

    # Check global skills directory
    if [[ -d "$RALPH_ULTRA_HOME/lib/skills" ]]; then
        while IFS= read -r -d '' skill_file; do
            local basename_skill
            basename_skill="$(basename "$skill_file")"

            # Skip _runner.sh
            if [[ "$basename_skill" == "_runner.sh" ]]; then
                continue
            fi

            # Skip if already found in project-local (project-local takes precedence)
            local already_found=0
            for existing in "${skills[@]}"; do
                if [[ "$(basename "$existing")" == "$basename_skill" ]]; then
                    already_found=1
                    break
                fi
            done

            if [[ $already_found -eq 0 ]]; then
                skills+=("$skill_file")
            fi
        done < <(find "$RALPH_ULTRA_HOME/lib/skills" -maxdepth 1 -name "*.sh" -type f -print0 2>/dev/null || true)
    fi

    # Output skill paths
    printf "%s\n" "${skills[@]}"
}

# ru_skill_validate - Validate that a skill file implements the required contract
# Args: skill_path
# Returns: 0 if valid, 1 if invalid
ru_skill_validate() {
    local skill_path="$1"
    local missing_functions=()

    # Validate in a subshell to avoid namespace pollution
    if ! (
        # shellcheck disable=SC1090
        source "$skill_path" 2>/dev/null || exit 1

        # Check for required functions
        if ! declare -f skill_name >/dev/null 2>&1; then
            echo "skill_name" >&2
            exit 1
        fi

        if ! declare -f skill_version >/dev/null 2>&1; then
            echo "skill_version" >&2
            exit 1
        fi

        if ! declare -f skill_run >/dev/null 2>&1; then
            echo "skill_run" >&2
            exit 1
        fi

        if ! declare -f skill_check_deps >/dev/null 2>&1; then
            echo "skill_check_deps" >&2
            exit 1
        fi
    ); then
        ru_log_error "Skill validation failed for $skill_path"
        return 1
    fi

    return 0
}

# ru_skill_find - Find a skill file by name
# Args: skill_name, project_dir
# Output: Absolute path to skill file, or empty if not found
ru_skill_find() {
    local skill_name="$1"
    local project_dir="${2:-.}"

    # Normalize skill name (remove .sh extension if present)
    skill_name="${skill_name%.sh}"

    # Check project-local first
    if [[ -f "$project_dir/.ralph-ultra/skills/${skill_name}.sh" ]]; then
        echo "$project_dir/.ralph-ultra/skills/${skill_name}.sh"
        return 0
    fi

    # Check global
    if [[ -f "$RALPH_ULTRA_HOME/lib/skills/${skill_name}.sh" ]]; then
        echo "$RALPH_ULTRA_HOME/lib/skills/${skill_name}.sh"
        return 0
    fi

    return 1
}

# ru_skill_run - Execute a skill with full lifecycle management
# Args: skill_name, project_dir
# Returns: Skill's exit code
ru_skill_run() {
    local skill_name="$1"
    local project_dir="${2:-.}"
    local skill_path
    local start_time
    local end_time
    local duration
    local skill_output
    local skill_exit_code

    # Find the skill
    if ! skill_path="$(ru_skill_find "$skill_name" "$project_dir")"; then
        ru_log_error "Skill not found: $skill_name"
        return 1
    fi

    # Validate the skill
    if ! ru_skill_validate "$skill_path"; then
        ru_log_error "Skill validation failed: $skill_name"
        return 1
    fi

    # Source the skill file
    # shellcheck disable=SC1090
    source "$skill_path"

    # Check dependencies
    if ! skill_check_deps >/dev/null 2>&1; then
        ru_log_warn "Skill $skill_name has missing dependencies (running anyway)"
        skill_check_deps >&2 || true
    fi

    # Prepare config path
    local config_path="$project_dir/.ralph-ultra/config.json"

    # Log start
    start_time=$(ru_platform_timestamp_ms)
    ru_log_info "Running skill: $(skill_name) v$(skill_version)"

    # Execute skill and capture output
    skill_output=$(mktemp)
    if skill_run "$project_dir" "$config_path" > "$skill_output"; then
        skill_exit_code=0
    else
        skill_exit_code=$?
    fi

    # Calculate duration
    end_time=$(ru_platform_timestamp_ms)
    duration=$((end_time - start_time))

    # Save output to cache
    mkdir -p "$project_dir/.ralph-ultra/cache"
    cp "$skill_output" "$project_dir/.ralph-ultra/cache/${skill_name}.json"

    # Log completion
    if [[ $skill_exit_code -eq 0 ]]; then
        ru_log_success "Skill $skill_name completed in ${duration}ms"
        cat "$skill_output"
    else
        ru_log_error "Skill $skill_name failed (exit code: $skill_exit_code) after ${duration}ms"
        cat "$skill_output" >&2
    fi

    rm -f "$skill_output"
    return $skill_exit_code
}

# ru_skill_run_parallel - Execute multiple skills in parallel
# Args: project_dir, skill_names...
# Returns: 0 if all succeeded, 1 if any failed
ru_skill_run_parallel() {
    local project_dir="$1"
    shift
    local skill_names=("$@")
    local pids=()
    local failed=0

    if [[ ${#skill_names[@]} -eq 0 ]]; then
        ru_log_warn "No skills specified for parallel execution"
        return 0
    fi

    ru_log_info "Running ${#skill_names[@]} skills in parallel"

    # Start all skills in background
    for skill_name in "${skill_names[@]}"; do
        (
            ru_skill_run "$skill_name" "$project_dir"
        ) &
        pids+=($!)
    done

    # Wait for all and collect results
    local idx=0
    for pid in "${pids[@]}"; do
        if wait "$pid"; then
            ru_log_success "Parallel skill ${skill_names[$idx]} completed"
        else
            ru_log_error "Parallel skill ${skill_names[$idx]} failed"
            failed=1
        fi
        ((idx++))
    done

    if [[ $failed -eq 1 ]]; then
        ru_log_error "Some parallel skills failed"
        return 1
    fi

    ru_log_success "All parallel skills completed successfully"
    return 0
}

# ru_skill_list - List all available skills with metadata
# Args: project_dir
# Output: JSON array to stdout, formatted table to stderr
ru_skill_list() {
    local project_dir="${1:-.}"
    local skills=()
    local skill_data=()

    # Discover all skills
    while IFS= read -r skill_path; do
        skills+=("$skill_path")
    done < <(ru_skill_discover "$project_dir")

    if [[ ${#skills[@]} -eq 0 ]]; then
        ru_log_info "No skills found"
        echo "[]"
        return 0
    fi

    # Print header
    ru_log_info "Available Skills:"
    printf "%-30s %-10s %-15s %s\n" "Name" "Version" "Dependencies" "Location" >&2
    printf "%-30s %-10s %-15s %s\n" "----" "-------" "------------" "--------" >&2

    # Collect skill metadata
    for skill_path in "${skills[@]}"; do
        if ! ru_skill_validate "$skill_path"; then
            continue
        fi

        # Source the skill (in subshell to avoid pollution)
        local name version deps_ok location
        name=$(
            # shellcheck disable=SC1090
            source "$skill_path" && skill_name
        )
        version=$(
            # shellcheck disable=SC1090
            source "$skill_path" && skill_version
        )

        # Check dependencies
        if (
            # shellcheck disable=SC1090
            source "$skill_path" && skill_check_deps >/dev/null 2>&1
        ); then
            deps_ok="OK"
        else
            deps_ok="MISSING"
        fi

        # Determine location
        if [[ "$skill_path" == "$project_dir/.ralph-ultra/skills/"* ]]; then
            location="project-local"
        else
            location="global"
        fi

        # Print row
        printf "%-30s %-10s %-15s %s\n" "$name" "$version" "$deps_ok" "$location" >&2

        # Collect JSON data using jq
        local deps_bool="false"
        [[ "$deps_ok" == "OK" ]] && deps_bool="true"
        skill_data+=($(jq -n \
            --arg name "$name" \
            --arg version "$version" \
            --argjson deps_ok "$deps_bool" \
            --arg location "$location" \
            --arg path "$skill_path" \
            '{name: $name, version: $version, deps_ok: $deps_ok, location: $location, path: $path}'))
    done

    # Output JSON array
    printf '%s\n' "${skill_data[@]}" | jq -s '.'
}

# ru_skill_check_all_deps - Check dependencies for all skills
# Args: project_dir
# Returns: 0 if all deps OK, 1 if any missing
ru_skill_check_all_deps() {
    local project_dir="${1:-.}"
    local skills=()
    local any_missing=0

    # Discover all skills
    while IFS= read -r skill_path; do
        skills+=("$skill_path")
    done < <(ru_skill_discover "$project_dir")

    if [[ ${#skills[@]} -eq 0 ]]; then
        ru_log_info "No skills found"
        return 0
    fi

    ru_log_info "Checking dependencies for all skills"

    for skill_path in "${skills[@]}"; do
        if ! ru_skill_validate "$skill_path"; then
            continue
        fi

        # Source and check
        # shellcheck disable=SC1090
        source "$skill_path"

        local name
        name="$(skill_name)"

        if skill_check_deps >/dev/null 2>&1; then
            ru_log_success "[$name] Dependencies OK"
        else
            ru_log_error "[$name] Missing dependencies:"
            skill_check_deps >&2 || true
            any_missing=1
        fi
    done

    if [[ $any_missing -eq 1 ]]; then
        ru_log_warn "Some skills have missing dependencies"
        return 1
    fi

    ru_log_success "All skills have required dependencies"
    return 0
}
