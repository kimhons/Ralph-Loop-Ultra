#!/usr/bin/env bash
set -euo pipefail

# environment-doctor.sh
# Diagnoses project environment health across multiple runtime ecosystems

skill_name() {
  echo "environment-doctor"
}

skill_version() {
  echo "1.0.0"
}

skill_check_deps() {
  local missing=()

  command -v jq >/dev/null 2>&1 || missing+=("jq")
  command -v git >/dev/null 2>&1 || missing+=("git")

  if [ ${#missing[@]} -gt 0 ]; then
    echo "Missing dependencies: ${missing[*]}"
    return 1
  fi

  return 0
}

# Check Node.js environment
_check_nodejs() {
  local project_dir="$1"
  local issues=()
  local versions="{}"

  if command -v node >/dev/null 2>&1; then
    local node_version
    node_version=$(node --version 2>/dev/null || echo "unknown")
    versions=$(echo "$versions" | jq --arg v "$node_version" '.node = $v')

    # Check .nvmrc match
    if [ -f "$project_dir/.nvmrc" ]; then
      local expected_version
      expected_version=$(cat "$project_dir/.nvmrc" | tr -d 'v' | head -n1)
      local current_version
      current_version=$(echo "$node_version" | tr -d 'v')

      if [[ ! "$current_version" =~ ^$expected_version ]]; then
        issues+=("$(ru_json_create \
          severity "medium" \
          message "Node version mismatch: expected $expected_version, got $current_version" \
          fix_suggestion "Run: nvm use or nvm install")")
      fi
    fi

    # Check npm
    if command -v npm >/dev/null 2>&1; then
      local npm_version
      npm_version=$(npm --version 2>/dev/null || echo "unknown")
      versions=$(echo "$versions" | jq --arg v "$npm_version" '.npm = $v')
    fi

    # Check yarn
    if command -v yarn >/dev/null 2>&1; then
      local yarn_version
      yarn_version=$(yarn --version 2>/dev/null || echo "unknown")
      versions=$(echo "$versions" | jq --arg v "$yarn_version" '.yarn = $v')
    fi

    # Check pnpm
    if command -v pnpm >/dev/null 2>&1; then
      local pnpm_version
      pnpm_version=$(pnpm --version 2>/dev/null || echo "unknown")
      versions=$(echo "$versions" | jq --arg v "$pnpm_version" '.pnpm = $v')
    fi

    # Check bun
    if command -v bun >/dev/null 2>&1; then
      local bun_version
      bun_version=$(bun --version 2>/dev/null || echo "unknown")
      versions=$(echo "$versions" | jq --arg v "$bun_version" '.bun = $v')
    fi

    # Check node_modules
    if [ -f "$project_dir/package.json" ] && [ ! -d "$project_dir/node_modules" ]; then
      issues+=("$(ru_json_create \
        severity "high" \
        message "node_modules missing but package.json exists" \
        fix_suggestion "Run: npm install or yarn install")")
    fi

    # Check lockfile consistency
    local lockfiles=()
    [ -f "$project_dir/package-lock.json" ] && lockfiles+=("package-lock.json")
    [ -f "$project_dir/yarn.lock" ] && lockfiles+=("yarn.lock")
    [ -f "$project_dir/pnpm-lock.yaml" ] && lockfiles+=("pnpm-lock.yaml")
    [ -f "$project_dir/bun.lockb" ] && lockfiles+=("bun.lockb")

    if [ ${#lockfiles[@]} -gt 1 ]; then
      issues+=("$(ru_json_create \
        severity "medium" \
        message "Multiple lockfiles found: ${lockfiles[*]}" \
        fix_suggestion "Remove unused lockfiles to avoid confusion")")
    fi
  fi

  echo "$versions"
  printf '%s\n' "${issues[@]}"
}

# Check Python environment
_check_python() {
  local project_dir="$1"
  local issues=()
  local versions="{}"

  if command -v python3 >/dev/null 2>&1; then
    local python_version
    python_version=$(python3 --version 2>&1 | awk '{print $2}')
    versions=$(echo "$versions" | jq --arg v "$python_version" '.python3 = $v')

    # Check pip
    if command -v pip >/dev/null 2>&1 || command -v pip3 >/dev/null 2>&1; then
      local pip_cmd="pip3"
      command -v pip >/dev/null 2>&1 && pip_cmd="pip"
      local pip_version
      pip_version=$($pip_cmd --version 2>&1 | awk '{print $2}')
      versions=$(echo "$versions" | jq --arg v "$pip_version" '.pip = $v')
    fi

    # Check for virtual environment
    if [ -f "$project_dir/requirements.txt" ] || [ -f "$project_dir/pyproject.toml" ]; then
      if [ -z "${VIRTUAL_ENV:-}" ] && [ ! -d "$project_dir/venv" ] && [ ! -d "$project_dir/.venv" ]; then
        issues+=("$(ru_json_create \
          severity "medium" \
          message "No virtual environment detected for Python project" \
          fix_suggestion "Create venv: python3 -m venv venv && source venv/bin/activate")")
      fi
    fi

    # Check requirements.txt vs installed
    if [ -f "$project_dir/requirements.txt" ]; then
      if command -v pip >/dev/null 2>&1 || command -v pip3 >/dev/null 2>&1; then
        local pip_cmd="pip3"
        command -v pip >/dev/null 2>&1 && pip_cmd="pip"

        # Check if any requirements are not installed
        if ! $pip_cmd freeze >/dev/null 2>&1; then
          issues+=("$(ru_json_create \
            severity "low" \
            message "Cannot verify installed packages" \
            fix_suggestion "Ensure pip is working correctly")")
        fi
      fi
    fi
  fi

  echo "$versions"
  printf '%s\n' "${issues[@]}"
}

# Check Rust environment
_check_rust() {
  local project_dir="$1"
  local issues=()
  local versions="{}"

  if command -v cargo >/dev/null 2>&1; then
    local cargo_version
    cargo_version=$(cargo --version 2>/dev/null | awk '{print $2}')
    versions=$(echo "$versions" | jq --arg v "$cargo_version" '.cargo = $v')

    local rustc_version
    rustc_version=$(rustc --version 2>/dev/null | awk '{print $2}')
    versions=$(echo "$versions" | jq --arg v "$rustc_version" '.rustc = $v')

    # Check Cargo.lock
    if [ -f "$project_dir/Cargo.toml" ] && [ ! -f "$project_dir/Cargo.lock" ]; then
      issues+=("$(ru_json_create \
        severity "low" \
        message "Cargo.lock missing but Cargo.toml exists" \
        fix_suggestion "Run: cargo build to generate lockfile")")
    fi
  fi

  echo "$versions"
  printf '%s\n' "${issues[@]}"
}

# Check Go environment
_check_go() {
  local project_dir="$1"
  local issues=()
  local versions="{}"

  if command -v go >/dev/null 2>&1; then
    local go_version
    go_version=$(go version 2>/dev/null | awk '{print $3}' | sed 's/go//')
    versions=$(echo "$versions" | jq --arg v "$go_version" '.go = $v')

    # Check go.sum
    if [ -f "$project_dir/go.mod" ] && [ ! -f "$project_dir/go.sum" ]; then
      issues+=("$(ru_json_create \
        severity "low" \
        message "go.sum missing but go.mod exists" \
        fix_suggestion "Run: go mod download")")
    fi
  fi

  echo "$versions"
  printf '%s\n' "${issues[@]}"
}

# Check Flutter environment
_check_flutter() {
  local project_dir="$1"
  local issues=()
  local versions="{}"

  if command -v flutter >/dev/null 2>&1; then
    local flutter_version
    flutter_version=$(flutter --version 2>/dev/null | head -n1 | awk '{print $2}')
    versions=$(echo "$versions" | jq --arg v "$flutter_version" '.flutter = $v')

    # Run flutter doctor with machine-readable output
    if [ -f "$project_dir/pubspec.yaml" ]; then
      local doctor_output
      doctor_output=$(flutter doctor --machine 2>/dev/null || echo '{}')

      # Parse doctor output for issues
      local doctor_status
      doctor_status=$(echo "$doctor_output" | jq -r '.[] | select(.status == "notAvailable" or .status == "partial") | .name' 2>/dev/null || echo "")

      if [ -n "$doctor_status" ]; then
        while IFS= read -r line; do
          [ -n "$line" ] && issues+=("$(ru_json_create \
            severity "medium" \
            message "Flutter doctor issue: $line" \
            fix_suggestion "Run: flutter doctor for details")")
        done <<< "$doctor_status"
      fi
    fi
  fi

  echo "$versions"
  printf '%s\n' "${issues[@]}"
}

# Check git environment
_check_git() {
  local project_dir="$1"
  local issues=()
  local git_info="{}"

  if [ -d "$project_dir/.git" ]; then
    local branch
    branch=$(git -C "$project_dir" rev-parse --abbrev-ref HEAD 2>/dev/null || echo "unknown")
    git_info=$(echo "$git_info" | jq --arg b "$branch" '.branch = $b')

    # Check for uncommitted changes
    if ! git -C "$project_dir" diff-index --quiet HEAD -- 2>/dev/null; then
      local changed_files
      changed_files=$(git -C "$project_dir" status --porcelain 2>/dev/null | wc -l | tr -d ' ')
      git_info=$(echo "$git_info" | jq --arg c "$changed_files" '.uncommitted_changes = ($c | tonumber)')

      issues+=("$(ru_json_create \
        severity "info" \
        message "$changed_files uncommitted changes detected" \
        fix_suggestion "Review changes with: git status")")
    fi

    # Check if branch is up to date with remote
    local remote_branch
    remote_branch=$(git -C "$project_dir" rev-parse --abbrev-ref --symbolic-full-name @{u} 2>/dev/null || echo "")
    if [ -n "$remote_branch" ]; then
      local behind_count
      behind_count=$(git -C "$project_dir" rev-list HEAD.."$remote_branch" --count 2>/dev/null || echo "0")
      if [ "$behind_count" -gt 0 ]; then
        issues+=("$(ru_json_create \
          severity "low" \
          message "Branch is $behind_count commits behind $remote_branch" \
          fix_suggestion "Run: git pull")")
      fi
    fi
  fi

  echo "$git_info"
  printf '%s\n' "${issues[@]}"
}

# Check disk space
_check_disk_space() {
  local project_dir="$1"
  local issues=()
  local disk_info="{}"

  local available_kb
  if ru_platform_is_macos; then
    available_kb=$(df -k "$project_dir" | tail -1 | awk '{print $4}')
  else
    available_kb=$(df -k "$project_dir" | tail -1 | awk '{print $4}')
  fi

  local available_gb=$((available_kb / 1024 / 1024))
  disk_info=$(echo "$disk_info" | jq --arg gb "$available_gb" '.available_gb = ($gb | tonumber)')

  if [ "$available_gb" -lt 1 ]; then
    issues+=("$(ru_json_create \
      severity "critical" \
      message "Less than 1GB disk space available" \
      fix_suggestion "Free up disk space immediately")")
  elif [ "$available_gb" -lt 5 ]; then
    issues+=("$(ru_json_create \
      severity "high" \
      message "Less than 5GB disk space available" \
      fix_suggestion "Consider freeing up disk space")")
  fi

  echo "$disk_info"
  printf '%s\n' "${issues[@]}"
}

# Check for stale caches
_check_stale_caches() {
  local project_dir="$1"
  local issues=()

  # Check for stale __pycache__
  if [ -d "$project_dir/__pycache__" ]; then
    local py_files_newer
    py_files_newer=$(find "$project_dir" -name "*.py" -newer "$project_dir/__pycache__" -type f 2>/dev/null | wc -l | tr -d ' ')
    if [ "$py_files_newer" -gt 0 ]; then
      issues+=("$(ru_json_create \
        severity "low" \
        message "Stale __pycache__ detected" \
        fix_suggestion "Clean with: find . -type d -name __pycache__ -exec rm -rf {} +")")
    fi
  fi

  # Check for stale .next (Next.js)
  if [ -d "$project_dir/.next" ]; then
    local src_files_newer
    src_files_newer=$(find "$project_dir/src" "$project_dir/app" "$project_dir/pages" -type f -newer "$project_dir/.next" 2>/dev/null | wc -l | tr -d ' ')
    if [ "$src_files_newer" -gt 0 ]; then
      issues+=("$(ru_json_create \
        severity "low" \
        message "Stale .next cache detected" \
        fix_suggestion "Clean with: rm -rf .next")")
    fi
  fi

  # Check for stale dist
  if [ -d "$project_dir/dist" ]; then
    local src_files_newer
    src_files_newer=$(find "$project_dir/src" -type f -newer "$project_dir/dist" 2>/dev/null | wc -l | tr -d ' ')
    if [ "$src_files_newer" -gt 0 ]; then
      issues+=("$(ru_json_create \
        severity "low" \
        message "Stale dist directory detected" \
        fix_suggestion "Rebuild with: npm run build or yarn build")")
    fi
  fi

  printf '%s\n' "${issues[@]}"
}

skill_run() {
  local project_dir="${1:-$(pwd)}"
  local config_json_path="${2:-}"

  ru_log_info "Running environment health check for: $project_dir"

  # Detect project type
  local project_type
  project_type=$(ru_detect_project_type "$project_dir")
  ru_log_info "Detected project type: $project_type"

  # Collect all issues
  local all_issues=()
  local runtime_versions="{}"
  local git_info="{}"
  local disk_info="{}"

  # Check Node.js
  local nodejs_result
  nodejs_result=$(_check_nodejs "$project_dir")
  local nodejs_versions
  nodejs_versions=$(echo "$nodejs_result" | head -n1)
  runtime_versions=$(echo "$runtime_versions" | jq --argjson nv "$nodejs_versions" '.nodejs = $nv')
  local nodejs_issues=()
  while IFS= read -r line; do
    nodejs_issues+=("$line")
  done < <(echo "$nodejs_result" | tail -n +2)
  all_issues+=("${nodejs_issues[@]}")

  # Check Python
  local python_result
  python_result=$(_check_python "$project_dir")
  local python_versions
  python_versions=$(echo "$python_result" | head -n1)
  runtime_versions=$(echo "$runtime_versions" | jq --argjson pv "$python_versions" '.python = $pv')
  local python_issues=()
  while IFS= read -r line; do
    python_issues+=("$line")
  done < <(echo "$python_result" | tail -n +2)
  all_issues+=("${python_issues[@]}")

  # Check Rust
  local rust_result
  rust_result=$(_check_rust "$project_dir")
  local rust_versions
  rust_versions=$(echo "$rust_result" | head -n1)
  runtime_versions=$(echo "$runtime_versions" | jq --argjson rv "$rust_versions" '.rust = $rv')
  local rust_issues=()
  while IFS= read -r line; do
    rust_issues+=("$line")
  done < <(echo "$rust_result" | tail -n +2)
  all_issues+=("${rust_issues[@]}")

  # Check Go
  local go_result
  go_result=$(_check_go "$project_dir")
  local go_versions
  go_versions=$(echo "$go_result" | head -n1)
  runtime_versions=$(echo "$runtime_versions" | jq --argjson gv "$go_versions" '.go = $gv')
  local go_issues=()
  while IFS= read -r line; do
    go_issues+=("$line")
  done < <(echo "$go_result" | tail -n +2)
  all_issues+=("${go_issues[@]}")

  # Check Flutter
  local flutter_result
  flutter_result=$(_check_flutter "$project_dir")
  local flutter_versions
  flutter_versions=$(echo "$flutter_result" | head -n1)
  runtime_versions=$(echo "$runtime_versions" | jq --argjson fv "$flutter_versions" '.flutter = $fv')
  local flutter_issues=()
  while IFS= read -r line; do
    flutter_issues+=("$line")
  done < <(echo "$flutter_result" | tail -n +2)
  all_issues+=("${flutter_issues[@]}")

  # Check git
  local git_result
  git_result=$(_check_git "$project_dir")
  git_info=$(echo "$git_result" | head -n1)
  local git_issues=()
  while IFS= read -r line; do
    git_issues+=("$line")
  done < <(echo "$git_result" | tail -n +2)
  all_issues+=("${git_issues[@]}")

  # Check disk space
  local disk_result
  disk_result=$(_check_disk_space "$project_dir")
  disk_info=$(echo "$disk_result" | head -n1)
  local disk_issues=()
  while IFS= read -r line; do
    disk_issues+=("$line")
  done < <(echo "$disk_result" | tail -n +2)
  all_issues+=("${disk_issues[@]}")

  # Check stale caches
  local cache_issues=()
  while IFS= read -r line; do
    cache_issues+=("$line")
  done < <(_check_stale_caches "$project_dir")
  all_issues+=("${cache_issues[@]}")

  # Determine overall health
  local environment_healthy=true
  local critical_count=0
  local high_count=0

  for issue in "${all_issues[@]}"; do
    [ -z "$issue" ] && continue
    local severity
    severity=$(echo "$issue" | jq -r '.severity')
    if [ "$severity" = "critical" ]; then
      critical_count=$((critical_count + 1))
      environment_healthy=false
    elif [ "$severity" = "high" ]; then
      high_count=$((high_count + 1))
      environment_healthy=false
    fi
  done

  ru_log_info "Found ${#all_issues[@]} total issues ($critical_count critical, $high_count high)"

  # Build issues array for JSON
  local issues_json="[]"
  for issue in "${all_issues[@]}"; do
    [ -z "$issue" ] && continue
    issues_json=$(echo "$issues_json" | jq --argjson i "$issue" '. += [$i]')
  done

  # Output final JSON
  jq -n \
    --arg pt "$project_type" \
    --argjson rv "$runtime_versions" \
    --argjson gi "$git_info" \
    --argjson di "$disk_info" \
    --argjson iss "$issues_json" \
    --argjson eh "$environment_healthy" \
    '{
      project_type: $pt,
      runtime_versions: $rv,
      git_info: $gi,
      disk_info: $di,
      issues: $iss,
      environment_healthy: $eh,
      total_issues: ($iss | length),
      timestamp: (now | todate)
    }'
}

# If run directly (not sourced), execute skill_run
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  skill_run "$@"
fi
