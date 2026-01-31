#!/usr/bin/env bash
set -euo pipefail

# log-analyzer.sh
# Log parsing, error pattern detection, debugging assistance

skill_name() {
  echo "log-analyzer"
}

skill_version() {
  echo "1.0.0"
}

skill_check_deps() {
  local missing=()

  command -v jq >/dev/null 2>&1 || missing+=("jq")

  if [[ ${#missing[@]} -gt 0 ]]; then
    echo "Missing required dependencies: ${missing[*]}"
    return 1
  fi

  # Optional dependencies
  if ! command -v grep >/dev/null 2>&1; then
    ru_log_info "Optional: grep not found (using built-in text processing)"
  fi

  return 0
}

skill_run() {
  local project_dir="${1:-.}"
  local config_json_path="${2:-}"

  ru_log_info "Starting log analysis in: $project_dir"

  cd "$project_dir" || {
    ru_log_error "Cannot access project directory: $project_dir"
    jq -n '{error: "invalid_project_dir"}'
    return 1
  }

  # Initialize result variables
  local -a log_sources=()
  local total_errors=0
  local error_count=0
  local fatal_count=0
  local critical_count=0
  local exception_count=0
  local -a top_errors=()
  local total_warnings=0
  local deprecation_warnings=0
  local performance_warnings=0
  local security_warnings=0
  local -a performance_signals=()
  local recent_error_message=""
  local recent_error_stack=""
  local recent_error_file=""
  local recent_error_line=""
  local recent_error_suggestion=""
  local -a recommendations=()
  local session_iterations=0
  local session_success_rate=0
  local -a failing_skills=()

  # Find log sources
  ru_log_info "Finding log sources..."

  # Application logs directory
  if [[ -d "logs" ]]; then
    log_sources+=("logs/")
    ru_log_info "Found logs/ directory"
  fi

  # Individual log files
  while IFS= read -r -d '' log_file; do
    log_sources+=("$log_file")
    ru_log_info "Found log file: $log_file"
  done < <(find . -maxdepth 2 -name "*.log" -type f -print0 2>/dev/null || true)

  # Ralph Ultra session logs
  if [[ -d ".ralph-ultra/sessions" ]]; then
    log_sources+=(".ralph-ultra/sessions/")
    ru_log_info "Found Ralph Ultra session logs"
  fi

  # Build output logs
  if [[ -d ".next" ]] && [[ -f ".next/trace" ]]; then
    log_sources+=(".next/trace")
  fi

  if [[ -d "dist" ]] || [[ -d "build" ]]; then
    log_sources+=("build output")
  fi

  # Docker logs (if available)
  if command -v docker >/dev/null 2>&1; then
    local running_containers=""
    running_containers=$(docker ps --format '{{.Names}}' 2>/dev/null || echo "")
    if [[ -n "$running_containers" ]]; then
      log_sources+=("docker logs")
      ru_log_info "Docker containers running: $running_containers"
    fi
  fi

  # PM2 logs
  if [[ -d "$HOME/.pm2/logs" ]]; then
    log_sources+=("$HOME/.pm2/logs/")
    ru_log_info "Found PM2 logs"
  fi

  # Collect all log content
  local -a all_logs=()
  local temp_log_file="/tmp/ralph_log_analysis_$$.txt"

  # Aggregate logs from various sources
  if [[ -d "logs" ]]; then
    find logs -type f -name "*.log" -exec cat {} \; >> "$temp_log_file" 2>/dev/null || true
  fi

  find . -maxdepth 2 -name "*.log" -type f -exec cat {} \; >> "$temp_log_file" 2>/dev/null || true

  # Error pattern detection
  ru_log_info "Detecting error patterns..."

  if [[ -f "$temp_log_file" ]]; then
    # Count errors by severity
    error_count=$(grep -ci "ERROR" "$temp_log_file" 2>/dev/null || echo 0)
    fatal_count=$(grep -ci "FATAL" "$temp_log_file" 2>/dev/null || echo 0)
    critical_count=$(grep -ci "CRITICAL" "$temp_log_file" 2>/dev/null || echo 0)
    exception_count=$(grep -ci -E "Exception|Traceback" "$temp_log_file" 2>/dev/null || echo 0)

    total_errors=$((error_count + fatal_count + critical_count + exception_count))

    # Extract top error messages (group by similarity)
    local error_frequency_file="/tmp/error_frequency_$$.json"
    echo "{}" > "$error_frequency_file"

    while IFS= read -r error_line; do
      # Normalize error message (remove timestamps, line numbers)
      local normalized=$(echo "$error_line" | sed -E 's/[0-9]{4}-[0-9]{2}-[0-9]{2}//g' | sed -E 's/:[0-9]+//g' | sed -E 's/line [0-9]+//g')

      # Extract core error message
      local error_msg=$(echo "$normalized" | grep -oE '(ERROR|FATAL|CRITICAL|Exception)[^,]*' | head -1 || echo "$normalized")

      if [[ -n "$error_msg" ]]; then
        local current_count
        current_count=$(jq -r --arg key "$error_msg" '.[$key] // 0' "$error_frequency_file")
        local new_count=$((current_count + 1))
        jq --arg key "$error_msg" --argjson count "$new_count" '.[$key] = $count' "$error_frequency_file" > "${error_frequency_file}.tmp" && mv "${error_frequency_file}.tmp" "$error_frequency_file"
      fi
    done < <(grep -i -E "ERROR|FATAL|CRITICAL|Exception" "$temp_log_file" 2>/dev/null || true)

    # Sort errors by frequency
    while IFS= read -r error_msg; do
      local count
      count=$(jq -r --arg key "$error_msg" '.[$key]' "$error_frequency_file")
      top_errors+=("$error_msg (${count}x)")
    done < <(jq -r 'keys[]' "$error_frequency_file")

    # Sort top_errors by count (descending) - simplified sorting
    IFS=$'\n' top_errors=($(printf '%s\n' "${top_errors[@]}" | head -10))
    unset IFS

    rm -f "$error_frequency_file"

    # Warning analysis
    ru_log_info "Analyzing warnings..."

    total_warnings=$(grep -ci "WARN" "$temp_log_file" 2>/dev/null || echo 0)
    deprecation_warnings=$(grep -ci "deprecated" "$temp_log_file" 2>/dev/null || echo 0)
    performance_warnings=$(grep -ci -E "slow|timeout|performance" "$temp_log_file" 2>/dev/null || echo 0)
    security_warnings=$(grep -ci -E "security|unauthorized|forbidden" "$temp_log_file" 2>/dev/null || echo 0)

    # Performance signals
    ru_log_info "Detecting performance signals..."

    if grep -qi "slow query" "$temp_log_file" 2>/dev/null; then
      performance_signals+=("Slow database queries detected")
    fi

    if grep -qi "timeout" "$temp_log_file" 2>/dev/null; then
      performance_signals+=("Timeout errors detected")
    fi

    if grep -qi -E "heap|out of memory|OOM" "$temp_log_file" 2>/dev/null; then
      performance_signals+=("Memory issues detected")
    fi

    if grep -qi "429" "$temp_log_file" 2>/dev/null; then
      performance_signals+=("Rate limiting detected (429 responses)")
    fi

    # Extract most recent error with context
    ru_log_info "Extracting recent error details..."

    local recent_error_block=""
    recent_error_block=$(grep -i -A 10 -E "ERROR|FATAL|CRITICAL|Exception" "$temp_log_file" 2>/dev/null | tail -20 || echo "")

    if [[ -n "$recent_error_block" ]]; then
      # Extract error message
      recent_error_message=$(echo "$recent_error_block" | grep -i -m 1 -E "ERROR|FATAL|CRITICAL|Exception" || echo "")

      # Extract stack trace
      recent_error_stack=$(echo "$recent_error_block" | grep -E "^\s+at |^\s+File " || echo "")

      # Extract file and line number
      if [[ -n "$recent_error_stack" ]]; then
        local first_trace_line=$(echo "$recent_error_stack" | head -1)

        # Try to extract file path (Node.js style: at /path/to/file.js:123:45)
        if [[ "$first_trace_line" =~ at[[:space:]]+([^:]+):([0-9]+) ]]; then
          recent_error_file="${BASH_REMATCH[1]}"
          recent_error_line="${BASH_REMATCH[2]}"
        # Try Python style: File "/path/to/file.py", line 123
        elif [[ "$first_trace_line" =~ File[[:space:]]+\"([^\"]+)\".*line[[:space:]]+([0-9]+) ]]; then
          recent_error_file="${BASH_REMATCH[1]}"
          recent_error_line="${BASH_REMATCH[2]}"
        fi
      fi

      # Generate suggestion based on error type
      if [[ "$recent_error_message" =~ "null"|"undefined" ]]; then
        recent_error_suggestion="Check for null/undefined values. Add null checks or optional chaining (?.)"
      elif [[ "$recent_error_message" =~ "permission"|"EACCES" ]]; then
        recent_error_suggestion="File permission error. Check file/directory permissions or run with appropriate privileges"
      elif [[ "$recent_error_message" =~ "ENOENT"|"not found" ]]; then
        recent_error_suggestion="File or module not found. Verify file path or install missing dependency"
      elif [[ "$recent_error_message" =~ "timeout" ]]; then
        recent_error_suggestion="Request timeout. Increase timeout limit or optimize slow operation"
      elif [[ "$recent_error_message" =~ "connection" ]]; then
        recent_error_suggestion="Connection error. Check network connectivity, database status, or API endpoint"
      elif [[ "$recent_error_message" =~ "syntax" ]]; then
        recent_error_suggestion="Syntax error. Review code at indicated line for typos or structural issues"
      elif [[ "$recent_error_message" =~ "memory" ]]; then
        recent_error_suggestion="Memory issue. Reduce memory usage, increase heap size, or check for memory leaks"
      else
        recent_error_suggestion="Review stack trace and error message. Check documentation for specific error code"
      fi
    fi
  fi

  # Session log analysis (Ralph Ultra specific)
  if [[ -f ".ralph-ultra/sessions/current/log.jsonl" ]]; then
    ru_log_info "Analyzing Ralph Ultra session logs..."

    local session_log=".ralph-ultra/sessions/current/log.jsonl"

    # Count total iterations
    session_iterations=$(wc -l < "$session_log" 2>/dev/null || echo 0)

    # Count successful vs failed iterations
    local success_count=0
    local failure_count=0

    while IFS= read -r log_entry; do
      if echo "$log_entry" | jq -e '.status == "success"' >/dev/null 2>&1; then
        ((success_count++)) || true
      elif echo "$log_entry" | jq -e '.status == "failure"' >/dev/null 2>&1; then
        ((failure_count++)) || true
      fi

      # Track failing skills
      local failed_skill=$(echo "$log_entry" | jq -r '.skill // empty' 2>/dev/null || echo "")
      if [[ -n "$failed_skill" ]] && echo "$log_entry" | jq -e '.status == "failure"' >/dev/null 2>&1; then
        if [[ ! " ${failing_skills[*]} " =~ ${failed_skill} ]]; then
          failing_skills+=("$failed_skill")
        fi
      fi
    done < "$session_log"

    if [[ $session_iterations -gt 0 ]]; then
      session_success_rate=$((success_count * 100 / session_iterations))
    fi
  fi

  # Generate recommendations
  if [[ $total_errors -gt 10 ]]; then
    recommendations+=("High error count ($total_errors) - investigate and fix recurring errors")
  fi

  if [[ $fatal_count -gt 0 ]] || [[ $critical_count -gt 0 ]]; then
    recommendations+=("Critical/fatal errors detected - address immediately")
  fi

  if [[ $deprecation_warnings -gt 5 ]]; then
    recommendations+=("Multiple deprecation warnings ($deprecation_warnings) - update deprecated APIs")
  fi

  if [[ ${#performance_signals[@]} -gt 0 ]]; then
    recommendations+=("Performance issues detected - optimize slow operations")
  fi

  if [[ $session_success_rate -lt 70 ]] && [[ $session_iterations -gt 0 ]]; then
    recommendations+=("Ralph Ultra session success rate low ($session_success_rate%) - review failing skills")
  fi

  if [[ ${#failing_skills[@]} -gt 0 ]]; then
    recommendations+=("Skills failing: ${failing_skills[*]} - review skill configuration")
  fi

  if [[ ${#log_sources[@]} -eq 0 ]]; then
    recommendations+=("No log sources found - consider adding logging to application")
  fi

  if [[ -n "$recent_error_message" ]]; then
    recommendations+=("Recent error: $recent_error_message")
  fi

  # Clean up temp file
  rm -f "$temp_log_file"

  # Build JSON output
  ru_log_info "Building log analysis results..."

  jq -n \
    --argjson log_sources "$(printf '%s\n' "${log_sources[@]}" | jq -R . | jq -s .)" \
    --argjson total_errors "$total_errors" \
    --argjson error_count "$error_count" \
    --argjson fatal_count "$fatal_count" \
    --argjson critical_count "$critical_count" \
    --argjson exception_count "$exception_count" \
    --argjson top_errors "$(printf '%s\n' "${top_errors[@]}" | jq -R . | jq -s .)" \
    --argjson total_warnings "$total_warnings" \
    --argjson deprecations "$deprecation_warnings" \
    --argjson perf_warnings "$performance_warnings" \
    --argjson sec_warnings "$security_warnings" \
    --argjson perf_signals "$(printf '%s\n' "${performance_signals[@]}" | jq -R . | jq -s .)" \
    --arg recent_msg "$recent_error_message" \
    --arg recent_stack "$recent_error_stack" \
    --arg recent_file "$recent_error_file" \
    --arg recent_line "$recent_error_line" \
    --arg recent_suggestion "$recent_error_suggestion" \
    --argjson session_iters "$session_iterations" \
    --argjson session_success "$session_success_rate" \
    --argjson failing_skills "$(printf '%s\n' "${failing_skills[@]}" | jq -R . | jq -s .)" \
    --argjson recommendations "$(printf '%s\n' "${recommendations[@]}" | jq -R . | jq -s .)" \
    '{
      log_sources: $log_sources,
      error_summary: {
        total: $total_errors,
        by_severity: {
          error: $error_count,
          fatal: $fatal_count,
          critical: $critical_count,
          exception: $exception_count
        },
        top_errors: $top_errors
      },
      warnings: {
        total: $total_warnings,
        deprecations: $deprecations,
        performance: $perf_warnings,
        security: $sec_warnings
      },
      performance_signals: $perf_signals,
      recent_error: {
        message: $recent_msg,
        stack_trace: $recent_stack,
        file: $recent_file,
        line: $recent_line,
        suggestion: $recent_suggestion
      },
      session_analysis: {
        iterations: $session_iters,
        success_rate: $session_success,
        failing_skills: $failing_skills
      },
      recommendations: $recommendations
    }'
}

# Only run if executed directly (not sourced)
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  skill_run "$@"
fi
