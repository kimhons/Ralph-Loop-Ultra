#!/usr/bin/env bash
set -euo pipefail

# ============================================================================
# Skill: performance-guardian
# Description: Tracks performance metrics with baselines
# ============================================================================

skill_name() {
  echo "performance-guardian"
}

skill_version() {
  echo "1.0.0"
}

skill_check_deps() {
  local missing=()

  if ! command -v jq &>/dev/null; then
    missing+=("jq")
  fi

  if [ ${#missing[@]} -gt 0 ]; then
    echo "Missing dependencies: ${missing[*]}" >&2
    return 1
  fi

  return 0
}

# Detect build command from project files
detect_build_command() {
  local project_dir="$1"

  if [ -f "$project_dir/package.json" ]; then
    local build_script
    build_script=$(jq -r '.scripts.build // empty' "$project_dir/package.json" 2>/dev/null || echo "")
    if [ -n "$build_script" ]; then
      echo "npm run build"
      return 0
    fi
  fi

  if [ -f "$project_dir/Makefile" ]; then
    if grep -q "^build:" "$project_dir/Makefile"; then
      echo "make build"
      return 0
    fi
  fi

  if [ -f "$project_dir/go.mod" ]; then
    echo "go build ./..."
    return 0
  fi

  if [ -f "$project_dir/Cargo.toml" ]; then
    echo "cargo build --release"
    return 0
  fi

  echo ""
}

# Detect test command
detect_test_command() {
  local project_dir="$1"

  if [ -f "$project_dir/package.json" ]; then
    local test_script
    test_script=$(jq -r '.scripts.test // empty' "$project_dir/package.json" 2>/dev/null || echo "")
    if [ -n "$test_script" ]; then
      echo "npm test"
      return 0
    fi
  fi

  if [ -f "$project_dir/Makefile" ]; then
    if grep -q "^test:" "$project_dir/Makefile"; then
      echo "make test"
      return 0
    fi
  fi

  if [ -f "$project_dir/go.mod" ]; then
    echo "go test ./..."
    return 0
  fi

  if [ -f "$project_dir/Cargo.toml" ]; then
    echo "cargo test"
    return 0
  fi

  if [ -f "$project_dir/pytest.ini" ] || [ -d "$project_dir/tests" ]; then
    echo "pytest"
    return 0
  fi

  echo ""
}

# Measure build time in milliseconds
measure_build_time() {
  local build_cmd="$1"

  if [ -z "$build_cmd" ]; then
    echo "0"
    return 0
  fi

  ru_log_info "Measuring build time: $build_cmd"

  local start_ms
  local end_ms
  start_ms=$(ru_platform_timestamp_ms)

  # Run build command (redirect output to /dev/null)
  if $build_cmd &>/dev/null; then
    end_ms=$(ru_platform_timestamp_ms)
    local duration_ms
    duration_ms=$(awk "BEGIN {print $end_ms - $start_ms}")
    echo "${duration_ms%.*}"  # Remove decimal if present
  else
    ru_log_warn "Build command failed"
    echo "-1"
  fi
}

# Measure test time in milliseconds
measure_test_time() {
  local test_cmd="$1"

  if [ -z "$test_cmd" ]; then
    echo "0"
    return 0
  fi

  ru_log_info "Measuring test time: $test_cmd"

  local start_ms
  local end_ms
  start_ms=$(ru_platform_timestamp_ms)

  # Run test command (redirect output to /dev/null)
  if $test_cmd &>/dev/null; then
    end_ms=$(ru_platform_timestamp_ms)
    local duration_ms
    duration_ms=$(awk "BEGIN {print $end_ms - $start_ms}")
    echo "${duration_ms%.*}"
  else
    ru_log_warn "Test command failed"
    echo "-1"
  fi
}

# Calculate bundle size in bytes
calculate_bundle_size() {
  local project_dir="$1"

  local total_size=0
  local bundle_dirs=("dist" "build" "out" ".next/static" "target/release")

  for dir in "${bundle_dirs[@]}"; do
    local full_path="$project_dir/$dir"
    if [ -d "$full_path" ]; then
      ru_log_info "Calculating bundle size from: $dir"

      # Use find + wc to get total size (macOS compatible)
      local dir_size
      dir_size=$(find "$full_path" -type f -exec wc -c {} + 2>/dev/null | awk '{sum+=$1} END {print sum}')

      if [ -n "$dir_size" ] && [ "$dir_size" != "0" ]; then
        total_size=$(awk "BEGIN {print $total_size + $dir_size}")
      fi
    fi
  done

  echo "${total_size%.*}"
}

# Count dependencies
count_dependencies() {
  local project_dir="$1"

  local dep_count=0

  # package.json (Node.js)
  if [ -f "$project_dir/package.json" ]; then
    local npm_deps
    npm_deps=$(jq '(.dependencies // {}) + (.devDependencies // {}) | length' "$project_dir/package.json" 2>/dev/null || echo "0")
    dep_count=$(awk "BEGIN {print $dep_count + $npm_deps}")
  fi

  # requirements.txt (Python)
  if [ -f "$project_dir/requirements.txt" ]; then
    local py_deps
    py_deps=$(grep -c "^[a-zA-Z0-9]" "$project_dir/requirements.txt" 2>/dev/null || echo "0")
    dep_count=$(awk "BEGIN {print $dep_count + $py_deps}")
  fi

  # go.mod (Go)
  if [ -f "$project_dir/go.mod" ]; then
    local go_deps
    go_deps=$(grep -c "^\s*[a-zA-Z0-9].*v[0-9]" "$project_dir/go.mod" 2>/dev/null || echo "0")
    dep_count=$(awk "BEGIN {print $dep_count + $go_deps}")
  fi

  # Cargo.toml (Rust)
  if [ -f "$project_dir/Cargo.toml" ]; then
    local cargo_deps
    cargo_deps=$(grep -c "^\s*[a-zA-Z0-9_-].*=" "$project_dir/Cargo.toml" 2>/dev/null || echo "0")
    dep_count=$(awk "BEGIN {print $dep_count + $cargo_deps}")
  fi

  echo "${dep_count%.*}"
}

# Count source lines of code
count_source_lines() {
  local project_dir="$1"

  ru_log_info "Counting source lines of code..."

  # Use ru_platform_find_code to get source files
  local code_files
  code_files=$(ru_platform_find_code "$project_dir" || echo "")

  if [ -z "$code_files" ]; then
    echo "0"
    return 0
  fi

  local total_lines=0

  while IFS= read -r file; do
    if [ -f "$file" ]; then
      local file_lines
      file_lines=$(wc -l < "$file" 2>/dev/null | awk '{print $1}')
      if [ -n "$file_lines" ]; then
        total_lines=$(awk "BEGIN {print $total_lines + $file_lines}")
      fi
    fi
  done <<< "$code_files"

  echo "${total_lines%.*}"
}

# Count files by type
count_files_by_type() {
  local project_dir="$1"

  local file_counts="{}"

  local extensions=("ts" "tsx" "js" "jsx" "py" "go" "rs" "java" "cpp" "c" "sh")

  for ext in "${extensions[@]}"; do
    local count
    count=$(find "$project_dir" -type f -name "*.$ext" 2>/dev/null | wc -l | awk '{print $1}')

    file_counts=$(echo "$file_counts" | jq --arg ext "$ext" --argjson count "$count" '. + {($ext): $count}')
  done

  echo "$file_counts"
}

# Load baseline
load_baseline() {
  local baseline_path="$1"

  if [ -f "$baseline_path" ]; then
    cat "$baseline_path"
  else
    echo "{}"
  fi
}

# Compare metrics and detect regressions
detect_regressions() {
  local current_metrics="$1"
  local baseline_metrics="$2"

  local regressions="[]"

  # Thresholds (configurable)
  local build_time_threshold=10
  local test_time_threshold=15
  local bundle_size_threshold=20
  local dep_count_threshold=25
  local sloc_threshold=30

  # Compare build time
  local current_build
  local baseline_build
  current_build=$(echo "$current_metrics" | jq -r '.build_time_ms')
  baseline_build=$(echo "$baseline_metrics" | jq -r '.build_time_ms // 0')

  if [ "$baseline_build" != "0" ] && [ "$baseline_build" != "null" ] && [ "$current_build" != "-1" ]; then
    local change_percent
    change_percent=$(awk "BEGIN {printf \"%.2f\", (($current_build - $baseline_build) / $baseline_build) * 100}")

    local threshold_exceeded
    threshold_exceeded=$(awk "BEGIN {print ($change_percent > $build_time_threshold) ? 1 : 0}")

    if [ "$threshold_exceeded" = "1" ]; then
      local regression
      regression=$(jq -n \
        --arg metric "build_time_ms" \
        --argjson current "$current_build" \
        --argjson baseline "$baseline_build" \
        --arg change_percent "$change_percent" \
        --argjson threshold "$build_time_threshold" \
        '{
          "metric": $metric,
          "current": $current,
          "baseline": $baseline,
          "change_percent": $change_percent,
          "threshold": $threshold
        }')

      regressions=$(echo "$regressions" | jq --argjson item "$regression" '. + [$item]')
    fi
  fi

  # Compare test time
  local current_test
  local baseline_test
  current_test=$(echo "$current_metrics" | jq -r '.test_time_ms')
  baseline_test=$(echo "$baseline_metrics" | jq -r '.test_time_ms // 0')

  if [ "$baseline_test" != "0" ] && [ "$baseline_test" != "null" ] && [ "$current_test" != "-1" ]; then
    local change_percent
    change_percent=$(awk "BEGIN {printf \"%.2f\", (($current_test - $baseline_test) / $baseline_test) * 100}")

    local threshold_exceeded
    threshold_exceeded=$(awk "BEGIN {print ($change_percent > $test_time_threshold) ? 1 : 0}")

    if [ "$threshold_exceeded" = "1" ]; then
      local regression
      regression=$(jq -n \
        --arg metric "test_time_ms" \
        --argjson current "$current_test" \
        --argjson baseline "$baseline_test" \
        --arg change_percent "$change_percent" \
        --argjson threshold "$test_time_threshold" \
        '{
          "metric": $metric,
          "current": $current,
          "baseline": $baseline,
          "change_percent": $change_percent,
          "threshold": $threshold
        }')

      regressions=$(echo "$regressions" | jq --argjson item "$regression" '. + [$item]')
    fi
  fi

  # Compare bundle size
  local current_bundle
  local baseline_bundle
  current_bundle=$(echo "$current_metrics" | jq -r '.bundle_size_bytes')
  baseline_bundle=$(echo "$baseline_metrics" | jq -r '.bundle_size_bytes // 0')

  if [ "$baseline_bundle" != "0" ] && [ "$baseline_bundle" != "null" ]; then
    local change_percent
    change_percent=$(awk "BEGIN {printf \"%.2f\", (($current_bundle - $baseline_bundle) / $baseline_bundle) * 100}")

    local threshold_exceeded
    threshold_exceeded=$(awk "BEGIN {print ($change_percent > $bundle_size_threshold) ? 1 : 0}")

    if [ "$threshold_exceeded" = "1" ]; then
      local regression
      regression=$(jq -n \
        --arg metric "bundle_size_bytes" \
        --argjson current "$current_bundle" \
        --argjson baseline "$baseline_bundle" \
        --arg change_percent "$change_percent" \
        --argjson threshold "$bundle_size_threshold" \
        '{
          "metric": $metric,
          "current": $current,
          "baseline": $baseline,
          "change_percent": $change_percent,
          "threshold": $threshold
        }')

      regressions=$(echo "$regressions" | jq --argjson item "$regression" '. + [$item]')
    fi
  fi

  echo "$regressions"
}

skill_run() {
  local project_dir="${1:-.}"
  local config_json_path="${2:-}"

  ru_log_info "Running performance guardian in: $project_dir"

  cd "$project_dir"

  # Create baselines directory
  mkdir -p .ralph-ultra/baselines

  local baseline_path=".ralph-ultra/baselines/performance.json"
  local history_path=".ralph-ultra/baselines/performance-history.jsonl"

  # Detect build and test commands
  local build_cmd
  local test_cmd
  build_cmd=$(detect_build_command "$project_dir")
  test_cmd=$(detect_test_command "$project_dir")

  ru_log_info "Build command: ${build_cmd:-none}"
  ru_log_info "Test command: ${test_cmd:-none}"

  # Collect metrics
  ru_log_info "Collecting performance metrics..."

  local build_time_ms
  local test_time_ms
  build_time_ms=$(measure_build_time "$build_cmd")
  test_time_ms=$(measure_test_time "$test_cmd")

  local bundle_size
  bundle_size=$(calculate_bundle_size "$project_dir")

  local dep_count
  dep_count=$(count_dependencies "$project_dir")

  local sloc
  sloc=$(count_source_lines "$project_dir")

  local file_count
  file_count=$(count_files_by_type "$project_dir")

  # Build metrics JSON
  local metrics
  metrics=$(jq -n \
    --argjson build_time "$build_time_ms" \
    --argjson test_time "$test_time_ms" \
    --argjson bundle_size "$bundle_size" \
    --argjson dep_count "$dep_count" \
    --argjson sloc "$sloc" \
    --argjson file_count "$file_count" \
    '{
      "build_time_ms": $build_time,
      "test_time_ms": $test_time,
      "bundle_size_bytes": $bundle_size,
      "dep_count": $dep_count,
      "sloc": $sloc,
      "file_count": $file_count
    }')

  # Load baseline
  ru_log_info "Loading baseline from: $baseline_path"
  local baseline
  baseline=$(load_baseline "$baseline_path")

  local is_first_run=false
  if [ "$(echo "$baseline" | jq 'keys | length')" -eq 0 ]; then
    is_first_run=true
    ru_log_info "No baseline found. This will be the first baseline."
  fi

  # Detect regressions
  local regressions="[]"
  local healthy=true

  if [ "$is_first_run" = false ]; then
    ru_log_info "Comparing against baseline..."
    regressions=$(detect_regressions "$metrics" "$baseline")

    local regression_count
    regression_count=$(echo "$regressions" | jq 'length')

    if [ "$regression_count" -gt 0 ]; then
      healthy=false
      ru_log_warn "Detected $regression_count performance regression(s)"
    fi
  fi

  # Save baseline if first run or --save-baseline flag
  if [ "$is_first_run" = true ]; then
    ru_log_info "Saving baseline to: $baseline_path"
    echo "$metrics" | jq '.' > "$baseline_path"
    baseline="$metrics"
  fi

  # Append to history
  local history_entry
  history_entry=$(echo "$metrics" | jq --arg timestamp "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '. + {"timestamp": $timestamp}')
  echo "$history_entry" >> "$history_path"

  # Output final JSON
  jq -n \
    --argjson metrics "$metrics" \
    --argjson baseline "$baseline" \
    --argjson regressions "$regressions" \
    --argjson healthy "$healthy" \
    '{
      "metrics": $metrics,
      "baseline": $baseline,
      "regressions": $regressions,
      "healthy": $healthy,
      "timestamp": (now | strftime("%Y-%m-%dT%H:%M:%SZ"))
    }'
}

# Self-test mode
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  if [ "${1:-}" = "--check-deps" ]; then
    skill_check_deps
  elif [ "${1:-}" = "--name" ]; then
    skill_name
  elif [ "${1:-}" = "--version" ]; then
    skill_version
  else
    skill_run "${@}"
  fi
fi
