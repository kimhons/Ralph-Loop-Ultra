#!/usr/bin/env bash
set -euo pipefail

# flaky-test-detector.sh
# Detects and quarantines flaky tests by running them multiple times

skill_name() {
  echo "flaky-test-detector"
}

skill_version() {
  echo "1.0.0"
}

skill_check_deps() {
  local missing=()

  command -v jq >/dev/null 2>&1 || missing+=("jq")

  if [ ${#missing[@]} -gt 0 ]; then
    echo "Missing dependencies: ${missing[*]}"
    return 1
  fi

  return 0
}

# Detect test framework
_detect_test_framework() {
  local project_dir="$1"

  # Check for Jest
  if [ -f "$project_dir/package.json" ]; then
    if grep -q '"jest"' "$project_dir/package.json" 2>/dev/null || \
       [ -f "$project_dir/jest.config.js" ] || \
       [ -f "$project_dir/jest.config.ts" ] || \
       [ -f "$project_dir/jest.config.json" ]; then
      echo "jest"
      return 0
    fi

    # Check for Vitest
    if grep -q '"vitest"' "$project_dir/package.json" 2>/dev/null || \
       [ -f "$project_dir/vitest.config.js" ] || \
       [ -f "$project_dir/vitest.config.ts" ]; then
      echo "vitest"
      return 0
    fi
  fi

  # Check for Pytest
  if [ -f "$project_dir/pytest.ini" ] || \
     [ -f "$project_dir/pyproject.toml" ]; then
    if [ -f "$project_dir/pyproject.toml" ] && grep -q '\[tool.pytest' "$project_dir/pyproject.toml" 2>/dev/null; then
      echo "pytest"
      return 0
    elif [ -f "$project_dir/pytest.ini" ]; then
      echo "pytest"
      return 0
    fi
  fi

  # Check for Go tests
  if find "$project_dir" -name "*_test.go" -type f 2>/dev/null | grep -q .; then
    echo "go-test"
    return 0
  fi

  echo "unknown"
}

# Run Jest tests multiple times
_run_jest_tests() {
  local project_dir="$1"
  local iterations="$2"
  local results=()

  if ! command -v npx >/dev/null 2>&1; then
    ru_log_error "npx not found - cannot run Jest"
    return 1
  fi

  ru_log_info "Running Jest tests $iterations times..."

  for i in $(seq 1 "$iterations"); do
    ru_log_info "Jest run $i/$iterations"

    local output_file
    output_file=$(mktemp)

    if (cd "$project_dir" && npx jest --json --outputFile="$output_file" --testLocationInResults 2>/dev/null); then
      results+=("$output_file")
    else
      # Even if tests fail, we still want the results
      if [ -f "$output_file" ]; then
        results+=("$output_file")
      fi
    fi
  done

  printf '%s\n' "${results[@]}"
}

# Run Vitest tests multiple times
_run_vitest_tests() {
  local project_dir="$1"
  local iterations="$2"
  local results=()

  if ! command -v npx >/dev/null 2>&1; then
    ru_log_error "npx not found - cannot run Vitest"
    return 1
  fi

  ru_log_info "Running Vitest tests $iterations times..."

  for i in $(seq 1 "$iterations"); do
    ru_log_info "Vitest run $i/$iterations"

    local output_file
    output_file=$(mktemp)

    # Vitest doesn't have native JSON reporter, parse TAP or use --reporter=json if available
    if (cd "$project_dir" && npx vitest run --reporter=json --outputFile="$output_file" 2>/dev/null); then
      results+=("$output_file")
    else
      # Fallback: run without JSON and parse stdout
      local plain_output
      plain_output=$(mktemp)
      cd "$project_dir" && npx vitest run 2>&1 | tee "$plain_output" || true
      results+=("$plain_output")
    fi
  done

  printf '%s\n' "${results[@]}"
}

# Run Pytest tests multiple times
_run_pytest_tests() {
  local project_dir="$1"
  local iterations="$2"
  local results=()

  if ! command -v python3 >/dev/null 2>&1; then
    ru_log_error "python3 not found - cannot run Pytest"
    return 1
  fi

  ru_log_info "Running Pytest tests $iterations times..."

  for i in $(seq 1 "$iterations"); do
    ru_log_info "Pytest run $i/$iterations"

    local output_file
    output_file=$(mktemp)

    # Use JUnit XML for structured output
    if (cd "$project_dir" && python3 -m pytest --junitxml="$output_file" -v 2>/dev/null); then
      results+=("$output_file")
    else
      # Even if tests fail, we still want the results
      if [ -f "$output_file" ]; then
        results+=("$output_file")
      fi
    fi
  done

  printf '%s\n' "${results[@]}"
}

# Run Go tests multiple times
_run_go_tests() {
  local project_dir="$1"
  local iterations="$2"
  local results=()

  if ! command -v go >/dev/null 2>&1; then
    ru_log_error "go not found - cannot run Go tests"
    return 1
  fi

  ru_log_info "Running Go tests $iterations times..."

  for i in $(seq 1 "$iterations"); do
    ru_log_info "Go test run $i/$iterations"

    local output_file
    output_file=$(mktemp)

    # Run with JSON output
    if (cd "$project_dir" && go test -json ./... > "$output_file" 2>&1); then
      results+=("$output_file")
    else
      if [ -f "$output_file" ]; then
        results+=("$output_file")
      fi
    fi
  done

  printf '%s\n' "${results[@]}"
}

# Analyze Jest results for flakiness
_analyze_jest_results() {
  local results=("$@")
  local test_outcomes=()

  # Build a map of test name -> outcomes using temp file
  local test_map_file="/tmp/flaky_test_map_$$.json"
  echo "{}" > "$test_map_file"

  for result_file in "${results[@]}"; do
    [ ! -f "$result_file" ] && continue

    local tests
    tests=$(jq -c '.testResults[]?.assertionResults[]?' "$result_file" 2>/dev/null || echo "")

    while IFS= read -r test; do
      [ -z "$test" ] && continue

      local test_name
      test_name=$(echo "$test" | jq -r '.fullName')
      local test_file
      test_file=$(echo "$test" | jq -r '.ancestorTitles[0] // "unknown"')
      local status
      status=$(echo "$test" | jq -r '.status')

      local key="$test_file::$test_name"

      local existing_value
      existing_value=$(jq -r --arg k "$key" '.[$k] // ""' "$test_map_file")

      if [ -z "$existing_value" ]; then
        jq --arg k "$key" --arg v "$status" '.[$k] = $v' "$test_map_file" > "${test_map_file}.tmp" && mv "${test_map_file}.tmp" "$test_map_file"
      else
        jq --arg k "$key" --arg v "${existing_value},${status}" '.[$k] = $v' "$test_map_file" > "${test_map_file}.tmp" && mv "${test_map_file}.tmp" "$test_map_file"
      fi
    done <<< "$tests"
  done

  # Find flaky tests (tests with mixed pass/fail)
  while IFS= read -r key; do
    local outcomes
    outcomes=$(jq -r --arg k "$key" '.[$k]' "$test_map_file")

    if echo "$outcomes" | grep -q "passed" && echo "$outcomes" | grep -q "failed"; then
      local pass_count
      pass_count=$(echo "$outcomes" | tr ',' '\n' | grep -c "passed" || echo "0")
      local total_count
      total_count=$(echo "$outcomes" | tr ',' '\n' | wc -l | tr -d ' ')
      local pass_rate
      pass_rate=$(awk "BEGIN {printf \"%.2f\", ($pass_count / $total_count) * 100}")

      local test_file="${key%%::*}"
      local test_name="${key#*::}"

      test_outcomes+=("$(ru_json_create \
        name "$test_name" \
        file "$test_file" \
        pass_rate "$pass_rate" \
        total_runs "$total_count" \
        pass_count "$pass_count" \
        last_error "Intermittent failure")")
    fi
  done < <(jq -r 'keys[]' "$test_map_file")

  rm -f "$test_map_file"
  printf '%s\n' "${test_outcomes[@]}"
}

# Analyze Pytest results for flakiness
_analyze_pytest_results() {
  local results=("$@")
  local test_outcomes=()

  # Build a map of test name -> outcomes using temp file
  local test_map_file="/tmp/pytest_test_map_$$.json"
  echo "{}" > "$test_map_file"

  for result_file in "${results[@]}"; do
    [ ! -f "$result_file" ] && continue

    # Parse JUnit XML
    local testcases
    testcases=$(xmllint --xpath "//testcase" "$result_file" 2>/dev/null || echo "")

    # Fallback to grep-based parsing if xmllint not available
    if [ -z "$testcases" ] && command -v grep >/dev/null 2>&1; then
      while IFS= read -r line; do
        if echo "$line" | grep -q '<testcase'; then
          local name
          name=$(echo "$line" | grep -oE 'name="[^"]+"' | cut -d'"' -f2 || echo "unknown")
          local classname
          classname=$(echo "$line" | grep -oE 'classname="[^"]+"' | cut -d'"' -f2 || echo "unknown")
          local status="passed"

          # Check if failure or error tag follows
          if echo "$line" | grep -q '<failure\|<error'; then
            status="failed"
          fi

          local key="$classname::$name"

          local existing_value
          existing_value=$(jq -r --arg k "$key" '.[$k] // ""' "$test_map_file")

          if [ -z "$existing_value" ]; then
            jq --arg k "$key" --arg v "$status" '.[$k] = $v' "$test_map_file" > "${test_map_file}.tmp" && mv "${test_map_file}.tmp" "$test_map_file"
          else
            jq --arg k "$key" --arg v "${existing_value},${status}" '.[$k] = $v' "$test_map_file" > "${test_map_file}.tmp" && mv "${test_map_file}.tmp" "$test_map_file"
          fi
        fi
      done < "$result_file"
    fi
  done

  # Find flaky tests
  while IFS= read -r key; do
    local outcomes
    outcomes=$(jq -r --arg k "$key" '.[$k]' "$test_map_file")

    if echo "$outcomes" | grep -q "passed" && echo "$outcomes" | grep -q "failed"; then
      local pass_count
      pass_count=$(echo "$outcomes" | tr ',' '\n' | grep -c "passed" || echo "0")
      local total_count
      total_count=$(echo "$outcomes" | tr ',' '\n' | wc -l | tr -d ' ')
      local pass_rate
      pass_rate=$(awk "BEGIN {printf \"%.2f\", ($pass_count / $total_count) * 100}")

      local test_file="${key%%::*}"
      local test_name="${key#*::}"

      test_outcomes+=("$(ru_json_create \
        name "$test_name" \
        file "$test_file" \
        pass_rate "$pass_rate" \
        total_runs "$total_count" \
        pass_count "$pass_count" \
        last_error "Intermittent failure")")
    fi
  done < <(jq -r 'keys[]' "$test_map_file")

  rm -f "$test_map_file"
  printf '%s\n' "${test_outcomes[@]}"
}

# Generate quarantine configuration
_generate_quarantine_config() {
  local framework="$1"
  shift
  local flaky_tests=("$@")

  case "$framework" in
    jest)
      local test_pattern=""
      for test in "${flaky_tests[@]}"; do
        [ -z "$test" ] && continue
        local test_name
        test_name=$(echo "$test" | jq -r '.name')
        if [ -z "$test_pattern" ]; then
          test_pattern="$test_name"
        else
          test_pattern="$test_pattern|$test_name"
        fi
      done

      if [ -n "$test_pattern" ]; then
        echo "Add to jest.config.js: testPathIgnorePatterns: ['$test_pattern']"
      fi
      ;;

    pytest)
      local deselect_flags=""
      for test in "${flaky_tests[@]}"; do
        [ -z "$test" ] && continue
        local test_name
        test_name=$(echo "$test" | jq -r '.name')
        local test_file
        test_file=$(echo "$test" | jq -r '.file')
        deselect_flags="$deselect_flags --deselect ${test_file}::${test_name}"
      done

      if [ -n "$deselect_flags" ]; then
        echo "Run pytest with: pytest $deselect_flags"
      fi
      ;;

    vitest)
      local test_pattern=""
      for test in "${flaky_tests[@]}"; do
        [ -z "$test" ] && continue
        local test_name
        test_name=$(echo "$test" | jq -r '.name')
        if [ -z "$test_pattern" ]; then
          test_pattern="$test_name"
        else
          test_pattern="$test_pattern|$test_name"
        fi
      done

      if [ -n "$test_pattern" ]; then
        echo "Add to vitest.config.ts: test.exclude: ['$test_pattern']"
      fi
      ;;

    go-test)
      local skip_pattern=""
      for test in "${flaky_tests[@]}"; do
        [ -z "$test" ] && continue
        local test_name
        test_name=$(echo "$test" | jq -r '.name')
        if [ -z "$skip_pattern" ]; then
          skip_pattern="$test_name"
        else
          skip_pattern="$skip_pattern|$test_name"
        fi
      done

      if [ -n "$skip_pattern" ]; then
        echo "Run go test with: go test -skip '$skip_pattern'"
      fi
      ;;
  esac
}

skill_run() {
  local project_dir="${1:-$(pwd)}"
  local config_json_path="${2:-}"

  # Read configuration
  local iterations=3
  if [ -n "$config_json_path" ] && [ -f "$config_json_path" ]; then
    iterations=$(jq -r '.iterations // 3' "$config_json_path" 2>/dev/null || echo "3")
  fi

  ru_log_info "Running flaky test detection for: $project_dir (iterations: $iterations)"

  # Detect test framework
  local framework
  framework=$(_detect_test_framework "$project_dir")
  ru_log_info "Detected test framework: $framework"

  if [ "$framework" = "unknown" ]; then
    ru_log_warn "No supported test framework detected"
    jq -n \
      --arg fw "$framework" \
      '{
        framework: $fw,
        total_tests: 0,
        flaky_tests: [],
        quarantine_config: null,
        recommendations: ["Install a supported test framework (Jest, Vitest, Pytest, Go)"],
        timestamp: (now | todate)
      }'
    return 0
  fi

  # Run tests multiple times
  local test_results=()
  case "$framework" in
    jest)
      while IFS= read -r line; do
        test_results+=("$line")
      done < <(_run_jest_tests "$project_dir" "$iterations")
      ;;
    vitest)
      while IFS= read -r line; do
        test_results+=("$line")
      done < <(_run_vitest_tests "$project_dir" "$iterations")
      ;;
    pytest)
      while IFS= read -r line; do
        test_results+=("$line")
      done < <(_run_pytest_tests "$project_dir" "$iterations")
      ;;
    go-test)
      while IFS= read -r line; do
        test_results+=("$line")
      done < <(_run_go_tests "$project_dir" "$iterations")
      ;;
  esac

  # Analyze results for flakiness
  local flaky_tests=()
  case "$framework" in
    jest)
      while IFS= read -r line; do
        flaky_tests+=("$line")
      done < <(_analyze_jest_results "${test_results[@]}")
      ;;
    pytest)
      while IFS= read -r line; do
        flaky_tests+=("$line")
      done < <(_analyze_pytest_results "${test_results[@]}")
      ;;
  esac

  # Generate quarantine config
  local quarantine_config
  quarantine_config=$(_generate_quarantine_config "$framework" "${flaky_tests[@]}")

  # Build recommendations
  local recommendations=()
  if [ ${#flaky_tests[@]} -gt 0 ]; then
    recommendations+=("Found ${#flaky_tests[@]} flaky tests - consider quarantining or fixing")
    recommendations+=("Review test isolation - flaky tests often share state")
    recommendations+=("Check for timing issues, race conditions, or external dependencies")
  else
    recommendations+=("No flaky tests detected - test suite is stable")
  fi

  # Save to history
  local cache_dir="$project_dir/.ralph-ultra/cache"
  mkdir -p "$cache_dir"
  local history_file="$cache_dir/flaky-tests.json"

  # Build flaky tests JSON
  local flaky_json="[]"
  for test in "${flaky_tests[@]}"; do
    [ -z "$test" ] && continue
    flaky_json=$(echo "$flaky_json" | jq --argjson t "$test" '. += [$t]')
  done

  # Build recommendations JSON
  local recs_json="[]"
  for rec in "${recommendations[@]}"; do
    recs_json=$(echo "$recs_json" | jq --arg r "$rec" '. += [$r]')
  done

  # Output final JSON
  local output
  output=$(jq -n \
    --arg fw "$framework" \
    --arg total "0" \
    --argjson flaky "$flaky_json" \
    --arg qc "$quarantine_config" \
    --argjson recs "$recs_json" \
    '{
      framework: $fw,
      total_tests: ($total | tonumber),
      flaky_tests: $flaky,
      quarantine_config: $qc,
      recommendations: $recs,
      timestamp: (now | todate)
    }')

  # Save history
  echo "$output" > "$history_file"

  ru_log_info "Found ${#flaky_tests[@]} flaky tests"

  # Output to stdout
  echo "$output"

  # Cleanup temp files
  for result_file in "${test_results[@]}"; do
    [ -f "$result_file" ] && rm -f "$result_file"
  done
}

# If run directly (not sourced), execute skill_run
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  skill_run "$@"
fi
