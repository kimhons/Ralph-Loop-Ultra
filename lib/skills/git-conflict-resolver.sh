#!/usr/bin/env bash
set -euo pipefail

# ============================================================================
# Skill: git-conflict-resolver
# Description: Detects and assists with git merge conflicts
# ============================================================================

skill_name() {
  echo "git-conflict-resolver"
}

skill_version() {
  echo "1.0.0"
}

skill_check_deps() {
  local missing=()

  if ! command -v git &>/dev/null; then
    missing+=("git")
  fi

  if ! command -v jq &>/dev/null; then
    missing+=("jq")
  fi

  if [ ${#missing[@]} -gt 0 ]; then
    echo "Missing dependencies: ${missing[*]}" >&2
    return 1
  fi

  return 0
}

# Parse conflict markers from a file
parse_conflict_blocks() {
  local file="$1"
  local conflicts_json="[]"

  # Use awk to extract conflict blocks with line numbers
  local awk_script='
  BEGIN { in_conflict=0; conflict_id=0; }
  /^<<<<<<< / {
    in_conflict=1;
    conflict_id++;
    start_line=NR;
    ours_section="";
    theirs_section="";
    phase="ours";
    next;
  }
  /^=======/ && in_conflict {
    phase="theirs";
    next;
  }
  /^>>>>>>> / && in_conflict {
    end_line=NR;
    # Escape quotes and newlines for JSON
    gsub(/"/, "\\\"", ours_section);
    gsub(/\n/, "\\n", ours_section);
    gsub(/"/, "\\\"", theirs_section);
    gsub(/\n/, "\\n", theirs_section);

    printf "{\"id\":%d,\"start\":%d,\"end\":%d,\"ours\":\"%s\",\"theirs\":\"%s\"}\n",
           conflict_id, start_line, end_line, ours_section, theirs_section;

    in_conflict=0;
    next;
  }
  in_conflict && phase=="ours" {
    ours_section = ours_section (ours_section ? "\\n" : "") $0;
  }
  in_conflict && phase=="theirs" {
    theirs_section = theirs_section (theirs_section ? "\\n" : "") $0;
  }
  '

  # Extract conflicts and build JSON array
  local conflict_data
  conflict_data=$(awk "$awk_script" "$file" 2>/dev/null || echo "")

  if [ -n "$conflict_data" ]; then
    conflicts_json=$(echo "$conflict_data" | jq -s '.')
  fi

  echo "$conflicts_json"
}

# Categorize conflict type
categorize_conflict() {
  local ours="$1"
  local theirs="$2"

  if [ -z "$ours" ] && [ -n "$theirs" ]; then
    echo "deletion_vs_modification"
  elif [ -n "$ours" ] && [ -z "$theirs" ]; then
    echo "modification_vs_deletion"
  elif echo "$ours" | grep -q "^import\|^from.*import"; then
    echo "import_conflict"
  elif echo "$ours" | grep -q "^function\|^const.*=\|^class"; then
    echo "code_definition_conflict"
  else
    echo "content_change"
  fi
}

# Generate resolution suggestion
generate_suggestion() {
  local conflict_type="$1"
  local ours="$2"
  local theirs="$3"

  case "$conflict_type" in
    deletion_vs_modification)
      echo "Review if the modification in 'theirs' is needed. If not, accept deletion. Otherwise, keep modification."
      ;;
    modification_vs_deletion)
      echo "Review if the deletion in 'theirs' is intentional. Consider keeping 'ours' if changes are required."
      ;;
    import_conflict)
      echo "Merge both import statements, removing duplicates. Ensure proper alphabetical ordering."
      ;;
    code_definition_conflict)
      echo "Manually review both versions. Consider refactoring if both changes are needed."
      ;;
    *)
      echo "Manually review and merge changes. Consider impact on surrounding code."
      ;;
  esac
}

# Check if file is binary
is_binary_file() {
  local file="$1"

  # Check first 512 bytes for null bytes
  if head -c 512 "$file" 2>/dev/null | grep -q $'\x00'; then
    return 0
  fi

  return 1
}

# Check for remaining conflict markers after resolution
check_remaining_markers() {
  local project_dir="$1"
  local extensions=("ts" "tsx" "js" "jsx" "py" "go" "rs" "java" "cpp" "c" "h" "hpp" "sh" "md" "json" "yaml" "yml")

  local include_args=()
  for ext in "${extensions[@]}"; do
    include_args+=(--include="*.${ext}")
  done

  local remaining
  remaining=$(cd "$project_dir" && grep -rn "^<<<<<<<\|^=======\|^>>>>>>>" "${include_args[@]}" . 2>/dev/null | wc -l | awk '{print $1}')

  echo "$remaining"
}

skill_run() {
  local project_dir="${1:-.}"
  local config_json_path="${2:-}"

  ru_log_info "Running git conflict resolver in: $project_dir"

  cd "$project_dir"

  # Initialize result variables
  local has_conflicts=false
  local conflict_files_json="[]"
  local conflicts_json="[]"
  local binary_files_json="[]"
  local resolution_status="clean"

  # Check for active merge/rebase
  local in_merge=false
  local in_rebase=false

  if [ -f .git/MERGE_HEAD ]; then
    in_merge=true
    ru_log_info "Detected active merge"
  fi

  if [ -d .git/rebase-merge ] || [ -d .git/rebase-apply ]; then
    in_rebase=true
    ru_log_info "Detected active rebase"
  fi

  if [ "$in_merge" = false ] && [ "$in_rebase" = false ]; then
    ru_log_info "No active merge or rebase detected"
    resolution_status="no_merge_in_progress"
  else
    resolution_status="merge_in_progress"
  fi

  # Find files with conflict markers
  local extensions=("ts" "tsx" "js" "jsx" "py" "go" "rs" "java" "cpp" "c" "h" "hpp" "sh" "md" "json" "yaml" "yml" "txt")
  local include_args=()
  for ext in "${extensions[@]}"; do
    include_args+=(--include="*.${ext}")
  done

  ru_log_info "Searching for conflict markers..."

  local conflicted_files
  conflicted_files=$(grep -rl "^<<<<<<<" "${include_args[@]}" . 2>/dev/null || echo "")

  if [ -z "$conflicted_files" ]; then
    ru_log_info "No conflict markers found"
  else
    has_conflicts=true
    resolution_status="conflicts_detected"

    local file_list=()
    local all_conflicts=()
    local binary_files=()

    while IFS= read -r file; do
      # Skip .git directory
      if [[ "$file" == ./.git/* ]]; then
        continue
      fi

      # Remove leading ./
      file="${file#./}"

      ru_log_info "Processing conflict in: $file"

      # Check if binary
      if is_binary_file "$file"; then
        ru_log_warn "Skipping binary file: $file"
        binary_files+=("$file")
        continue
      fi

      file_list+=("$file")

      # Parse conflict blocks
      local file_conflicts
      file_conflicts=$(parse_conflict_blocks "$file")

      # Process each conflict
      local conflict_count
      conflict_count=$(echo "$file_conflicts" | jq 'length')

      if [ "$conflict_count" -gt 0 ]; then
        ru_log_info "Found $conflict_count conflict(s) in $file"

        # Add file and conflict details to each conflict object
        local processed_conflicts
        processed_conflicts=$(echo "$file_conflicts" | jq --arg file "$file" '
          map(
            . + {
              "file": $file,
              "type": "pending",
              "suggestion": "pending"
            }
          )
        ')

        # Categorize and generate suggestions
        local idx=0
        while [ "$idx" -lt "$conflict_count" ]; do
          local ours
          local theirs
          ours=$(echo "$processed_conflicts" | jq -r ".[$idx].ours")
          theirs=$(echo "$processed_conflicts" | jq -r ".[$idx].theirs")

          local conflict_type
          conflict_type=$(categorize_conflict "$ours" "$theirs")

          local suggestion
          suggestion=$(generate_suggestion "$conflict_type" "$ours" "$theirs")

          # Update conflict object
          processed_conflicts=$(echo "$processed_conflicts" | jq \
            --argjson idx "$idx" \
            --arg type "$conflict_type" \
            --arg suggestion "$suggestion" \
            '.[$idx].type = $type | .[$idx].suggestion = $suggestion'
          )

          idx=$((idx + 1))
        done

        all_conflicts+=("$processed_conflicts")
      fi
    done <<< "$conflicted_files"

    # Build conflict_files array
    if [ ${#file_list[@]} -gt 0 ]; then
      conflict_files_json=$(printf '%s\n' "${file_list[@]}" | jq -R . | jq -s .)
    fi

    # Build binary_files array
    if [ ${#binary_files[@]} -gt 0 ]; then
      binary_files_json=$(printf '%s\n' "${binary_files[@]}" | jq -R . | jq -s .)
    fi

    # Merge all conflicts
    if [ ${#all_conflicts[@]} -gt 0 ]; then
      conflicts_json=$(printf '%s\n' "${all_conflicts[@]}" | jq -s 'flatten')
    fi
  fi

  # Check for remaining markers (post-resolution verification)
  local remaining_markers=0
  if [ "$resolution_status" = "clean" ] || [ "$resolution_status" = "no_merge_in_progress" ]; then
    remaining_markers=$(check_remaining_markers "$project_dir")
    if [ "$remaining_markers" -gt 0 ]; then
      ru_log_warn "Found $remaining_markers remaining conflict marker(s)"
      resolution_status="incomplete_resolution"
    fi
  fi

  # Output JSON result
  jq -n \
    --argjson has_conflicts "$has_conflicts" \
    --argjson conflict_files "$conflict_files_json" \
    --argjson conflicts "$conflicts_json" \
    --argjson binary_files_skipped "$binary_files_json" \
    --arg resolution_status "$resolution_status" \
    --argjson remaining_markers "$remaining_markers" \
    '{
      "has_conflicts": $has_conflicts,
      "conflict_files": $conflict_files,
      "conflicts": $conflicts,
      "binary_files_skipped": $binary_files_skipped,
      "resolution_status": $resolution_status,
      "remaining_markers": $remaining_markers,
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
