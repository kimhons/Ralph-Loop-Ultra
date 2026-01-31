#!/usr/bin/env bash
set -euo pipefail

# ============================================================================
# Skill: requirement-analyzer
# Description: Analyzes and validates PRD requirements
# ============================================================================

skill_name() {
  echo "requirement-analyzer"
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

# Validate PRD schema
validate_prd_schema() {
  local prd_json="$1"
  local errors=()

  # Check for stories array
  if ! echo "$prd_json" | jq -e '.stories' &>/dev/null; then
    errors+=("Missing 'stories' array")
  else
    local stories_count
    stories_count=$(echo "$prd_json" | jq '.stories | length')

    if [ "$stories_count" -eq 0 ]; then
      errors+=("Stories array is empty")
    else
      # Validate each story
      local idx=0
      while [ "$idx" -lt "$stories_count" ]; do
        local story
        story=$(echo "$prd_json" | jq ".stories[$idx]")

        # Check required fields
        if ! echo "$story" | jq -e '.id' &>/dev/null; then
          errors+=("Story $idx missing 'id'")
        fi

        if ! echo "$story" | jq -e '.title' &>/dev/null; then
          errors+=("Story $idx missing 'title'")
        fi

        if ! echo "$story" | jq -e '.description' &>/dev/null; then
          errors+=("Story $idx missing 'description'")
        fi

        if ! echo "$story" | jq -e '.status' &>/dev/null; then
          errors+=("Story $idx missing 'status'")
        fi

        if ! echo "$story" | jq -e '.acceptance_criteria' &>/dev/null; then
          errors+=("Story $idx missing 'acceptance_criteria'")
        fi

        idx=$((idx + 1))
      done
    fi
  fi

  # Return errors as JSON array
  printf '%s\n' "${errors[@]}" | jq -R . | jq -s .
}

# Build dependency graph and detect cycles
analyze_dependencies() {
  local prd_json="$1"

  local stories
  stories=$(echo "$prd_json" | jq -c '.stories[]')

  local dependency_graph="{}"
  local all_story_ids=()
  local cycles=()
  local orphaned_deps=()

  # Build graph and collect story IDs
  while IFS= read -r story; do
    local story_id
    story_id=$(echo "$story" | jq -r '.id')
    all_story_ids+=("$story_id")

    local depends_on
    depends_on=$(echo "$story" | jq -c '.depends_on // []')

    dependency_graph=$(echo "$dependency_graph" | jq \
      --arg id "$story_id" \
      --argjson deps "$depends_on" \
      '. + {($id): $deps}')
  done <<< "$stories"

  # Check for orphaned dependencies
  local story_id_set
  story_id_set=$(printf '%s\n' "${all_story_ids[@]}" | jq -R . | jq -s .)

  for story_id in "${all_story_ids[@]}"; do
    local deps
    deps=$(echo "$dependency_graph" | jq -r --arg id "$story_id" '.[$id][]' 2>/dev/null || echo "")

    if [ -n "$deps" ]; then
      while IFS= read -r dep; do
        if [ -n "$dep" ]; then
          # Check if dependency exists in story IDs
          local dep_exists
          dep_exists=$(echo "$story_id_set" | jq --arg dep "$dep" 'any(. == $dep)')

          if [ "$dep_exists" = "false" ]; then
            orphaned_deps+=("Story '$story_id' depends on non-existent story '$dep'")
          fi
        fi
      done <<< "$deps"
    fi
  done

  # Detect cycles using DFS (iterative approach with stack simulation)
  local visited="{}"
  local rec_stack="{}"

  for start_id in "${all_story_ids[@]}"; do
    # Skip if already visited
    local already_visited
    already_visited=$(echo "$visited" | jq --arg id "$start_id" '.[$id] // false')

    if [ "$already_visited" = "true" ]; then
      continue
    fi

    # DFS stack: array of [node, path]
    local dfs_stack="[]"
    dfs_stack=$(echo "$dfs_stack" | jq --arg id "$start_id" '. + [[$id, [$id]]]')

    while [ "$(echo "$dfs_stack" | jq 'length')" -gt 0 ]; do
      # Pop from stack
      local current_entry
      current_entry=$(echo "$dfs_stack" | jq '.[-1]')
      dfs_stack=$(echo "$dfs_stack" | jq '.[:-1]')

      local current_id
      local current_path
      current_id=$(echo "$current_entry" | jq -r '.[0]')
      current_path=$(echo "$current_entry" | jq -c '.[1]')

      # Mark as visited
      visited=$(echo "$visited" | jq --arg id "$current_id" '. + {($id): true}')

      # Get dependencies
      local deps
      deps=$(echo "$dependency_graph" | jq -c --arg id "$current_id" '.[$id] // []')

      local dep_count
      dep_count=$(echo "$deps" | jq 'length')

      local idx=0
      while [ "$idx" -lt "$dep_count" ]; do
        local dep
        dep=$(echo "$deps" | jq -r ".[$idx]")

        # Check if dep is in current path (cycle detected)
        local in_path
        in_path=$(echo "$current_path" | jq --arg dep "$dep" 'any(. == $dep)')

        if [ "$in_path" = "true" ]; then
          # Cycle found
          local cycle_path
          cycle_path=$(echo "$current_path" | jq --arg dep "$dep" '. + [$dep] | join(" -> ")')
          cycles+=("$cycle_path")
        else
          # Add to stack if not visited
          local dep_visited
          dep_visited=$(echo "$visited" | jq --arg dep "$dep" '.[$dep] // false')

          if [ "$dep_visited" = "false" ]; then
            local new_path
            new_path=$(echo "$current_path" | jq --arg dep "$dep" '. + [$dep]')
            dfs_stack=$(echo "$dfs_stack" | jq --arg dep "$dep" --argjson path "$new_path" '. + [[$dep, $path]]')
          fi
        fi

        idx=$((idx + 1))
      done
    done
  done

  # Build result JSON
  local cycles_json="[]"
  if [ ${#cycles[@]} -gt 0 ]; then
    cycles_json=$(printf '%s\n' "${cycles[@]}" | jq -R . | jq -s .)
  fi

  local orphaned_json="[]"
  if [ ${#orphaned_deps[@]} -gt 0 ]; then
    orphaned_json=$(printf '%s\n' "${orphaned_deps[@]}" | jq -R . | jq -s .)
  fi

  jq -n \
    --argjson graph "$dependency_graph" \
    --argjson cycles "$cycles_json" \
    --argjson orphaned "$orphaned_json" \
    '{
      "dependency_graph": $graph,
      "cycles": $cycles,
      "orphaned_deps": $orphaned
    }'
}

# Analyze acceptance criteria quality
analyze_criteria() {
  local prd_json="$1"

  local stories
  stories=$(echo "$prd_json" | jq -c '.stories[]')

  local criteria_analysis="{}"
  local action_verbs=("verify" "check" "ensure" "validate" "test" "confirm" "measure" "calculate" "display" "show" "return" "send" "receive" "create" "update" "delete" "process")
  local vague_words=("good" "nice" "fast" "slow" "better" "improved" "clean" "simple" "easy")

  while IFS= read -r story; do
    local story_id
    story_id=$(echo "$story" | jq -r '.id')

    local criteria
    criteria=$(echo "$story" | jq -c '.acceptance_criteria // []')

    local criteria_count
    criteria_count=$(echo "$criteria" | jq 'length')

    local testable_count=0
    local vague_count=0
    local vague_criteria=()

    local idx=0
    while [ "$idx" -lt "$criteria_count" ]; do
      local criterion
      criterion=$(echo "$criteria" | jq -r ".[$idx]")

      # Check for action verbs (testable)
      local is_testable=false
      for verb in "${action_verbs[@]}"; do
        if echo "$criterion" | grep -qi "\b$verb\b"; then
          is_testable=true
          break
        fi
      done

      if [ "$is_testable" = true ]; then
        testable_count=$((testable_count + 1))
      fi

      # Check for vague words
      local is_vague=false
      for word in "${vague_words[@]}"; do
        if echo "$criterion" | grep -qi "\b$word\b"; then
          # Only vague if no numbers present
          if ! echo "$criterion" | grep -qE '[0-9]+'; then
            is_vague=true
            break
          fi
        fi
      done

      if [ "$is_vague" = true ]; then
        vague_count=$((vague_count + 1))
        vague_criteria+=("$criterion")
      fi

      idx=$((idx + 1))
    done

    local vague_list_json="[]"
    if [ ${#vague_criteria[@]} -gt 0 ]; then
      vague_list_json=$(printf '%s\n' "${vague_criteria[@]}" | jq -R . | jq -s .)
    fi

    criteria_analysis=$(echo "$criteria_analysis" | jq \
      --arg id "$story_id" \
      --argjson total "$criteria_count" \
      --argjson testable "$testable_count" \
      --argjson vague "$vague_count" \
      --argjson vague_list "$vague_list_json" \
      '. + {($id): {
        "total": $total,
        "testable": $testable,
        "vague": $vague,
        "vague_criteria": $vague_list
      }}')
  done <<< "$stories"

  echo "$criteria_analysis"
}

# Calculate story quality scores
calculate_quality_scores() {
  local prd_json="$1"

  local stories
  stories=$(echo "$prd_json" | jq -c '.stories[]')

  local quality_scores="{}"

  while IFS= read -r story; do
    local story_id
    story_id=$(echo "$story" | jq -r '.id')

    local description
    description=$(echo "$story" | jq -r '.description // ""')

    local criteria_count
    criteria_count=$(echo "$story" | jq '.acceptance_criteria | length')

    local depends_on_count
    depends_on_count=$(echo "$story" | jq '.depends_on | length // 0')

    # Scoring algorithm
    local score=0

    # Description length (max 40 points)
    local desc_length=${#description}
    if [ "$desc_length" -ge 200 ]; then
      score=$((score + 40))
    elif [ "$desc_length" -ge 100 ]; then
      score=$((score + 30))
    elif [ "$desc_length" -ge 50 ]; then
      score=$((score + 20))
    else
      score=$((score + 10))
    fi

    # Criteria count (max 40 points)
    if [ "$criteria_count" -ge 5 ]; then
      score=$((score + 40))
    elif [ "$criteria_count" -ge 3 ]; then
      score=$((score + 30))
    elif [ "$criteria_count" -ge 1 ]; then
      score=$((score + 20))
    fi

    # Dependency clarity (max 20 points)
    if [ "$depends_on_count" -eq 0 ]; then
      score=$((score + 20))  # No deps is clear
    else
      score=$((score + 10))  # Has deps, less clear
    fi

    quality_scores=$(echo "$quality_scores" | jq \
      --arg id "$story_id" \
      --argjson score "$score" \
      '. + {($id): $score}')
  done <<< "$stories"

  echo "$quality_scores"
}

skill_run() {
  local project_dir="${1:-.}"
  local config_json_path="${2:-}"

  ru_log_info "Running requirement analyzer in: $project_dir"

  cd "$project_dir"

  # Look for prd.json
  local prd_path="prd.json"
  if [ ! -f "$prd_path" ]; then
    ru_log_error "prd.json not found in $project_dir"
    jq -n '{
      "valid": false,
      "error": "prd.json not found",
      "schema_errors": ["prd.json file does not exist"]
    }'
    return 0
  fi

  # Load PRD
  local prd_json
  prd_json=$(cat "$prd_path")

  ru_log_info "Validating PRD schema..."
  local schema_errors
  schema_errors=$(validate_prd_schema "$prd_json")

  local is_valid=true
  local error_count
  error_count=$(echo "$schema_errors" | jq 'length')

  if [ "$error_count" -gt 0 ]; then
    is_valid=false
    ru_log_error "Found $error_count schema validation error(s)"
  fi

  # Count stories
  local stories_count=0
  if echo "$prd_json" | jq -e '.stories' &>/dev/null; then
    stories_count=$(echo "$prd_json" | jq '.stories | length')
  fi

  # Progress tracking
  ru_log_info "Analyzing story progress..."
  local progress
  progress=$(echo "$prd_json" | jq '{
    "pending": ([.stories[]? | select(.status == "pending")] | length),
    "in_progress": ([.stories[]? | select(.status == "in-progress" or .status == "in_progress")] | length),
    "done": ([.stories[]? | select(.status == "done" or .status == "completed")] | length),
    "blocked": ([.stories[]? | select(.status == "blocked")] | length),
    "total": (.stories | length)
  }')

  # Dependency analysis
  ru_log_info "Analyzing dependencies..."
  local dependency_result
  dependency_result=$(analyze_dependencies "$prd_json")

  # Criteria analysis
  ru_log_info "Analyzing acceptance criteria..."
  local criteria_analysis
  criteria_analysis=$(analyze_criteria "$prd_json")

  # Quality scores
  ru_log_info "Calculating quality scores..."
  local quality_scores
  quality_scores=$(calculate_quality_scores "$prd_json")

  # Output final JSON
  jq -n \
    --argjson valid "$is_valid" \
    --argjson schema_errors "$schema_errors" \
    --argjson stories_count "$stories_count" \
    --argjson progress "$progress" \
    --argjson dep_result "$dependency_result" \
    --argjson criteria "$criteria_analysis" \
    --argjson scores "$quality_scores" \
    '{
      "valid": $valid,
      "schema_errors": $schema_errors,
      "stories_count": $stories_count,
      "progress": $progress,
      "dependency_graph": $dep_result.dependency_graph,
      "cycles": $dep_result.cycles,
      "orphaned_deps": $dep_result.orphaned_deps,
      "criteria_analysis": $criteria,
      "quality_scores": $scores,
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
