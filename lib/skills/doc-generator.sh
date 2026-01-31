#!/usr/bin/env bash
set -euo pipefail

# doc-generator.sh
# Auto-generate documentation: READMEs, changelogs, API specs

skill_name() {
  echo "doc-generator"
}

skill_version() {
  echo "1.0.0"
}

skill_check_deps() {
  local missing=()

  command -v jq >/dev/null 2>&1 || missing+=("jq")
  command -v git >/dev/null 2>&1 || missing+=("git")

  if [[ ${#missing[@]} -gt 0 ]]; then
    echo "Missing required dependencies: ${missing[*]}"
    return 1
  fi

  return 0
}

skill_run() {
  local project_dir="${1:-.}"
  local config_json_path="${2:-}"

  ru_log_info "Starting documentation analysis in: $project_dir"

  cd "$project_dir" || {
    ru_log_error "Cannot access project directory: $project_dir"
    jq -n '{error: "invalid_project_dir"}'
    return 1
  }

  # Check if this is a git repository
  if ! git rev-parse --git-dir >/dev/null 2>&1; then
    ru_log_warn "Not a git repository - limited git-based analysis"
  fi

  # Initialize result variables
  local readme_exists=false
  local readme_last_updated=""
  local readme_size=0
  local changelog_exists=false
  local changelog_format="none"
  local changelog_latest_version=""
  local api_docs_exists=false
  local license_exists=false
  local contributing_exists=false
  local code_of_conduct_exists=false
  local -a readme_sections_present=()
  local -a readme_sections_missing=()
  local -a readme_badges=()
  local undocumented_commits=0
  local total_functions=0
  local documented_functions=0
  local undocumented_functions=0
  local doc_coverage_percentage=0
  local -a readme_improvements=()
  local -a changelog_entries=()
  local -a undocumented_function_list=()
  local -a recommendations=()

  # Assess documentation state
  ru_log_info "Assessing documentation state..."

  # Check for README
  if [[ -f "README.md" ]]; then
    readme_exists=true
    readme_size=$(wc -c < "README.md" 2>/dev/null || echo 0)
    ru_log_info "Found README.md (${readme_size} bytes)"

    if git rev-parse --git-dir >/dev/null 2>&1; then
      readme_last_updated=$(git log -1 --format="%ci" README.md 2>/dev/null || echo "unknown")
    fi
  fi

  # Check for CHANGELOG
  if [[ -f "CHANGELOG.md" ]]; then
    changelog_exists=true
    ru_log_info "Found CHANGELOG.md"
  fi

  # Check for API documentation
  if [[ -d "docs" ]] || [[ -f "openapi.json" ]] || [[ -f "openapi.yaml" ]] || [[ -f "swagger.json" ]]; then
    api_docs_exists=true
    ru_log_info "Found API documentation"
  fi

  # Check for LICENSE
  if [[ -f "LICENSE" ]] || [[ -f "LICENSE.md" ]] || [[ -f "LICENSE.txt" ]]; then
    license_exists=true
    ru_log_info "Found LICENSE file"
  fi

  # Check for CONTRIBUTING
  if [[ -f "CONTRIBUTING.md" ]]; then
    contributing_exists=true
    ru_log_info "Found CONTRIBUTING.md"
  fi

  # Check for CODE_OF_CONDUCT
  if [[ -f "CODE_OF_CONDUCT.md" ]]; then
    code_of_conduct_exists=true
    ru_log_info "Found CODE_OF_CONDUCT.md"
  fi

  # README analysis
  if [[ "$readme_exists" == true ]]; then
    ru_log_info "Analyzing README.md..."

    # Check for required sections
    local -a required_sections=("Installation" "Usage" "API" "Contributing" "License")

    for section in "${required_sections[@]}"; do
      if grep -qi "^#.*$section" README.md 2>/dev/null; then
        readme_sections_present+=("$section")
      else
        readme_sections_missing+=("$section")
      fi
    done

    # Special case: check for description (often at top, not a heading)
    if [[ $(head -20 README.md | wc -l) -gt 5 ]]; then
      readme_sections_present+=("Description")
    else
      readme_sections_missing+=("Description")
    fi

    # Check for title
    if grep -q "^# " README.md 2>/dev/null; then
      readme_sections_present+=("Title")
    else
      readme_sections_missing+=("Title")
    fi

    # Check for badges
    if grep -q "!\[.*\](https://img.shields.io" README.md 2>/dev/null; then
      local badge_count=$(grep -c "!\[.*\](https://img.shields.io" README.md 2>/dev/null || echo 0)
      readme_badges+=("$badge_count shield.io badges found")
    fi

    if grep -qi "build.*passing\|build.*status" README.md 2>/dev/null; then
      readme_badges+=("build status")
    fi

    if grep -qi "coverage" README.md 2>/dev/null; then
      readme_badges+=("test coverage")
    fi

    if grep -qi "version" README.md 2>/dev/null; then
      readme_badges+=("version")
    fi

    # Check for code examples
    local code_block_count=$(grep -c '```' README.md 2>/dev/null || echo 0)
    if [[ $code_block_count -lt 2 ]]; then
      readme_improvements+=("Add code examples to demonstrate usage")
    fi

    # Check for dead links (basic check)
    if grep -q "http" README.md 2>/dev/null; then
      local http_count=$(grep -c "http" README.md 2>/dev/null || echo 0)
      readme_improvements+=("$http_count links found - verify they are not dead links")
    fi

    # Check for outdated references
    if grep -qi "node 10\|node 12\|python 2" README.md 2>/dev/null; then
      readme_improvements+=("Update outdated runtime version references")
    fi
  else
    readme_sections_missing=("Title" "Description" "Installation" "Usage" "API" "Contributing" "License")
    recommendations+=("Create README.md with project overview and usage instructions")
  fi

  # Changelog analysis
  if [[ "$changelog_exists" == true ]]; then
    ru_log_info "Analyzing CHANGELOG.md..."

    # Detect format
    if grep -q "^## \[" CHANGELOG.md 2>/dev/null; then
      changelog_format="Keep a Changelog"
      ru_log_info "Detected Keep a Changelog format"
    elif grep -q "^# \[" CHANGELOG.md 2>/dev/null; then
      changelog_format="Conventional Changelog"
      ru_log_info "Detected Conventional Changelog format"
    else
      changelog_format="custom"
    fi

    # Extract latest version
    changelog_latest_version=$(grep -m 1 -oE '\[[0-9]+\.[0-9]+\.[0-9]+\]' CHANGELOG.md 2>/dev/null | tr -d '[]' || echo "unknown")

    if git rev-parse --git-dir >/dev/null 2>&1; then
      # Get latest git tag
      local latest_tag=$(git tag --sort=-creatordate | head -1 2>/dev/null || echo "")

      if [[ -n "$latest_tag" ]]; then
        # Count commits since last tag
        undocumented_commits=$(git rev-list "${latest_tag}..HEAD" --count 2>/dev/null || echo 0)

        if [[ $undocumented_commits -gt 0 ]]; then
          ru_log_info "Found $undocumented_commits commits since last release"

          # Generate changelog entry suggestions
          while IFS= read -r commit_msg; do
            changelog_entries+=("$commit_msg")
          done < <(git log --oneline "${latest_tag}..HEAD" 2>/dev/null | head -10 || true)
        fi
      fi
    fi
  else
    recommendations+=("Create CHANGELOG.md to track version history")
  fi

  # Code documentation coverage
  ru_log_info "Analyzing code documentation coverage..."

  # Detect project type
  local project_type="unknown"
  if [[ -f "package.json" ]]; then
    project_type="javascript"
  elif [[ -f "pyproject.toml" ]] || [[ -f "setup.py" ]]; then
    project_type="python"
  elif [[ -f "Cargo.toml" ]]; then
    project_type="rust"
  elif [[ -f "go.mod" ]]; then
    project_type="go"
  fi

  # Count functions and documentation
  if [[ "$project_type" == "javascript" ]]; then
    # Count JavaScript/TypeScript functions
    local func_files=$(find . -type f \( -name "*.js" -o -name "*.ts" -o -name "*.jsx" -o -name "*.tsx" \) ! -path "*/node_modules/*" ! -path "*/dist/*" ! -path "*/build/*" 2>/dev/null | head -100)

    if [[ -n "$func_files" ]]; then
      total_functions=$(echo "$func_files" | xargs grep -hE "^(export )?(async )?function |^(export )?(const|let|var) \w+ = (\(.*\)|async \(.*\)) =>" 2>/dev/null | wc -l | tr -d ' ')

      # Count JSDoc comments
      documented_functions=$(echo "$func_files" | xargs grep -B 1 "^(export )?(async )?function " 2>/dev/null | grep -c "/\*\*" || echo 0)
    fi

  elif [[ "$project_type" == "python" ]]; then
    # Count Python functions
    local py_files=$(find . -type f -name "*.py" ! -path "*/venv/*" ! -path "*/.venv/*" ! -path "*/site-packages/*" 2>/dev/null | head -100)

    if [[ -n "$py_files" ]]; then
      total_functions=$(echo "$py_files" | xargs grep -hE "^def |^async def " 2>/dev/null | wc -l | tr -d ' ')

      # Count docstrings (functions with next line being """ or ''')
      documented_functions=$(echo "$py_files" | xargs grep -A 1 "^def \|^async def " 2>/dev/null | grep -cE "^\s+(\"\"\"|('''))" || echo 0)
    fi

  elif [[ "$project_type" == "rust" ]]; then
    # Count Rust functions
    local rs_files=$(find . -type f -name "*.rs" ! -path "*/target/*" 2>/dev/null | head -100)

    if [[ -n "$rs_files" ]]; then
      total_functions=$(echo "$rs_files" | xargs grep -hE "^(pub )?fn " 2>/dev/null | wc -l | tr -d ' ')

      # Count doc comments (///)
      documented_functions=$(echo "$rs_files" | xargs grep -B 1 "^(pub )?fn " 2>/dev/null | grep -c "///" || echo 0)
    fi

  elif [[ "$project_type" == "go" ]]; then
    # Count Go functions
    local go_files=$(find . -type f -name "*.go" ! -path "*/vendor/*" 2>/dev/null | head -100)

    if [[ -n "$go_files" ]]; then
      total_functions=$(echo "$go_files" | xargs grep -hE "^func " 2>/dev/null | wc -l | tr -d ' ')

      # Count doc comments (// before func)
      documented_functions=$(echo "$go_files" | xargs grep -B 1 "^func " 2>/dev/null | grep -c "^//" || echo 0)
    fi
  fi

  # Calculate coverage
  if [[ $total_functions -gt 0 ]]; then
    undocumented_functions=$((total_functions - documented_functions))
    doc_coverage_percentage=$((documented_functions * 100 / total_functions))
  fi

  # Find top undocumented functions
  if [[ "$project_type" == "javascript" ]]; then
    while IFS= read -r func_line; do
      undocumented_function_list+=("$func_line")
    done < <(find . -type f \( -name "*.js" -o -name "*.ts" \) ! -path "*/node_modules/*" -exec grep -H "^export.*function " {} \; 2>/dev/null | head -10 || true)

  elif [[ "$project_type" == "python" ]]; then
    while IFS= read -r func_line; do
      undocumented_function_list+=("$func_line")
    done < <(find . -type f -name "*.py" ! -path "*/venv/*" -exec grep -H "^def " {} \; 2>/dev/null | head -10 || true)
  fi

  # Git-based insights
  if git rev-parse --git-dir >/dev/null 2>&1; then
    ru_log_info "Gathering git-based insights..."

    # Recent commits for changelog
    if [[ ${#changelog_entries[@]} -eq 0 ]]; then
      while IFS= read -r commit_msg; do
        changelog_entries+=("$commit_msg")
      done < <(git log --oneline -20 2>/dev/null || true)
    fi

    # Files changed most frequently (likely need documentation)
    local -a frequently_changed=()
    while IFS= read -r file_info; do
      frequently_changed+=("$file_info")
    done < <(git log --pretty=format: --name-only 2>/dev/null | sort | uniq -c | sort -rn | head -5 || true)

    if [[ ${#frequently_changed[@]} -gt 0 ]]; then
      recommendations+=("Frequently changed files may need documentation updates: ${frequently_changed[0]}")
    fi
  fi

  # Generate recommendations
  if [[ ! "$readme_exists" == true ]]; then
    recommendations+=("Create README.md with project overview")
  elif [[ $readme_size -lt 500 ]]; then
    recommendations+=("README.md is very short ($readme_size bytes) - expand with more details")
  fi

  if [[ ${#readme_sections_missing[@]} -gt 0 ]]; then
    recommendations+=("Add missing README sections: ${readme_sections_missing[*]}")
  fi

  if [[ ${#readme_badges[@]} -eq 0 ]]; then
    readme_improvements+=("Add badges for build status, test coverage, and version")
  fi

  if [[ ! "$changelog_exists" == true ]]; then
    recommendations+=("Create CHANGELOG.md following Keep a Changelog format")
  elif [[ $undocumented_commits -gt 5 ]]; then
    recommendations+=("$undocumented_commits commits since last release - update CHANGELOG.md")
  fi

  if [[ ! "$license_exists" == true ]]; then
    recommendations+=("Add LICENSE file to clarify usage terms")
  fi

  if [[ ! "$contributing_exists" == true ]]; then
    recommendations+=("Add CONTRIBUTING.md to guide contributors")
  fi

  if [[ $doc_coverage_percentage -lt 30 ]] && [[ $total_functions -gt 0 ]]; then
    recommendations+=("Low code documentation coverage ($doc_coverage_percentage%) - add docstrings/JSDoc")
  fi

  if [[ $total_functions -gt 20 ]] && [[ ! "$api_docs_exists" == true ]]; then
    recommendations+=("Consider generating API documentation (JSDoc, Sphinx, rustdoc)")
  fi

  if [[ ${#undocumented_function_list[@]} -gt 0 ]]; then
    readme_improvements+=("Document public functions: ${undocumented_function_list[0]}")
  fi

  # Build JSON output
  ru_log_info "Building documentation analysis results..."

  jq -n \
    --argjson readme_exists "$([[ "$readme_exists" == true ]] && echo true || echo false)" \
    --argjson changelog_exists "$([[ "$changelog_exists" == true ]] && echo true || echo false)" \
    --argjson api_docs_exists "$([[ "$api_docs_exists" == true ]] && echo true || echo false)" \
    --argjson license_exists "$([[ "$license_exists" == true ]] && echo true || echo false)" \
    --argjson contributing_exists "$([[ "$contributing_exists" == true ]] && echo true || echo false)" \
    --argjson code_of_conduct_exists "$([[ "$code_of_conduct_exists" == true ]] && echo true || echo false)" \
    --argjson sections_present "$(printf '%s\n' "${readme_sections_present[@]}" | jq -R . | jq -s .)" \
    --argjson sections_missing "$(printf '%s\n' "${readme_sections_missing[@]}" | jq -R . | jq -s .)" \
    --argjson badges "$(printf '%s\n' "${readme_badges[@]}" | jq -R . | jq -s .)" \
    --arg changelog_format "$changelog_format" \
    --arg latest_version "$changelog_latest_version" \
    --argjson undoc_commits "$undocumented_commits" \
    --argjson total_funcs "$total_functions" \
    --argjson doc_funcs "$documented_functions" \
    --argjson undoc_funcs "$undocumented_functions" \
    --argjson doc_pct "$doc_coverage_percentage" \
    --argjson readme_improvements "$(printf '%s\n' "${readme_improvements[@]}" | jq -R . | jq -s .)" \
    --argjson changelog_suggestions "$(printf '%s\n' "${changelog_entries[@]}" | jq -R . | jq -s .)" \
    --argjson undoc_func_list "$(printf '%s\n' "${undocumented_function_list[@]}" | jq -R . | jq -s .)" \
    --argjson recommendations "$(printf '%s\n' "${recommendations[@]}" | jq -R . | jq -s .)" \
    '{
      documentation_state: {
        readme: $readme_exists,
        changelog: $changelog_exists,
        api_docs: $api_docs_exists,
        license: $license_exists,
        contributing: $contributing_exists,
        code_of_conduct: $code_of_conduct_exists
      },
      readme_analysis: {
        exists: $readme_exists,
        sections_present: $sections_present,
        sections_missing: $sections_missing,
        badges: $badges
      },
      changelog: {
        format: $changelog_format,
        latest_version: $latest_version,
        undocumented_commits: $undoc_commits
      },
      code_coverage: {
        total_functions: $total_funcs,
        documented: $doc_funcs,
        undocumented: $undoc_funcs,
        percentage: $doc_pct
      },
      suggestions: {
        readme_improvements: $readme_improvements,
        changelog_entries: $changelog_suggestions,
        undocumented_functions: $undoc_func_list
      },
      recommendations: $recommendations
    }'
}

# Only run if executed directly (not sourced)
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  skill_run "$@"
fi
