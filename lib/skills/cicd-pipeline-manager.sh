#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Ralph Ultra Skill: CI/CD Pipeline Manager
# ==============================================================================
# CI/CD pipeline management: GitHub Actions, Azure DevOps, GitLab CI.
#
# Contract:
#   skill_name()         - Returns skill name
#   skill_version()      - Returns semver version
#   skill_run()          - Main execution (args: project_dir, config_json_path)
#   skill_check_deps()   - Verifies dependencies
# ==============================================================================

skill_name() {
  echo "cicd-pipeline-manager"
}

skill_version() {
  echo "1.0.0"
}

skill_check_deps() {
  local missing=()

  if ! command -v jq &>/dev/null; then
    missing+=("jq")
  fi

  if [[ ${#missing[@]} -gt 0 ]]; then
    echo "Missing required dependencies: ${missing[*]}"
    return 1
  fi

  # Optional dependencies (warnings only)
  if ! command -v gh &>/dev/null; then
    ru_log_warn "gh (GitHub CLI) not found - recent runs check disabled"
  fi

  if ! command -v yq &>/dev/null; then
    ru_log_warn "yq not found - advanced YAML parsing disabled"
  fi

  return 0
}

# ==============================================================================
# Helper Functions
# ==============================================================================

detect_cicd_platform() {
  local project_dir="$1"
  local platforms=()

  # GitHub Actions
  if [[ -d "${project_dir}/.github/workflows" ]]; then
    platforms+=("GitHub Actions")
  fi

  # Azure DevOps
  if [[ -f "${project_dir}/azure-pipelines.yml" ]] || [[ -f "${project_dir}/azure-pipelines.yaml" ]]; then
    platforms+=("Azure DevOps")
  fi

  # GitLab CI
  if [[ -f "${project_dir}/.gitlab-ci.yml" ]]; then
    platforms+=("GitLab CI")
  fi

  # CircleCI
  if [[ -f "${project_dir}/.circleci/config.yml" ]]; then
    platforms+=("CircleCI")
  fi

  # Jenkins
  if [[ -f "${project_dir}/Jenkinsfile" ]]; then
    platforms+=("Jenkins")
  fi

  # Travis CI
  if [[ -f "${project_dir}/.travis.yml" ]]; then
    platforms+=("Travis CI")
  fi

  if [[ ${#platforms[@]} -eq 0 ]]; then
    echo "none"
  else
    IFS=", "
    echo "${platforms[*]}"
  fi
}

analyze_github_actions_workflow() {
  local workflow_file="$1"
  local security_issues=()
  local optimization_suggestions=()

  ru_log_info "Analyzing workflow: $(basename "$workflow_file")"

  # Extract workflow name
  local workflow_name=$(grep -E '^name:' "$workflow_file" 2>/dev/null | sed 's/^name:\s*//' | tr -d '"' | head -1)
  [[ -z "$workflow_name" ]] && workflow_name="$(basename "$workflow_file" .yml)"

  # Extract triggers
  local triggers=()
  if grep -qE '^\s*push:' "$workflow_file" 2>/dev/null; then
    triggers+=("\"push\"")
  fi
  if grep -qE '^\s*pull_request:' "$workflow_file" 2>/dev/null; then
    triggers+=("\"pull_request\"")
  fi
  if grep -qE '^\s*schedule:' "$workflow_file" 2>/dev/null; then
    triggers+=("\"schedule\"")
  fi
  if grep -qE '^\s*workflow_dispatch:' "$workflow_file" 2>/dev/null; then
    triggers+=("\"manual\"")
  fi

  local triggers_json="[]"
  if [[ ${#triggers[@]} -gt 0 ]]; then
    triggers_json="[$(IFS=,; echo "${triggers[*]}")]"
  fi

  # Count jobs
  local job_count=0
  if command -v yq &>/dev/null; then
    job_count=$(yq eval '.jobs | length' "$workflow_file" 2>/dev/null || echo "0")
  else
    # Fallback: count job blocks
    job_count=$(grep -E '^\s{2}[a-zA-Z0-9_-]+:' "$workflow_file" 2>/dev/null | grep -v 'name:\|runs-on:\|steps:' | wc -l | tr -d ' ')
  fi

  # Check for actions pinned to SHA (security best practice)
  local unpinned_actions=0
  while IFS= read -r line; do
    if echo "$line" | grep -qE 'uses:.*@[^a-f0-9]{40}'; then
      ((unpinned_actions++)) || true
    fi
  done < <(grep -E '^\s+-?\s*uses:' "$workflow_file" 2>/dev/null)

  if [[ $unpinned_actions -gt 0 ]]; then
    security_issues+=("{\"type\":\"unpinned_actions\",\"count\":$unpinned_actions,\"severity\":\"medium\",\"recommendation\":\"Pin actions to commit SHA for immutability\"}")
  fi

  # Check for secrets in logs
  if grep -iE '(echo.*\${{.*secret|print.*secret)' "$workflow_file" 2>/dev/null | grep -qv 'GITHUB_TOKEN'; then
    security_issues+=("{\"type\":\"potential_secret_exposure\",\"severity\":\"critical\",\"recommendation\":\"Never echo secrets to logs\"}")
  fi

  # Check for pull_request_target misuse
  if grep -qE '^\s*pull_request_target:' "$workflow_file" 2>/dev/null; then
    security_issues+=("{\"type\":\"pull_request_target_usage\",\"severity\":\"high\",\"recommendation\":\"Use pull_request_target with extreme caution - can expose secrets to untrusted code\"}")
  fi

  # Check GITHUB_TOKEN permissions
  local has_explicit_permissions=$(grep -qE '^\s*permissions:' "$workflow_file" 2>/dev/null && echo true || echo false)
  if [[ "$has_explicit_permissions" == "false" ]]; then
    security_issues+=("{\"type\":\"missing_token_permissions\",\"severity\":\"low\",\"recommendation\":\"Define explicit GITHUB_TOKEN permissions for least privilege\"}")
  fi

  # Check for caching
  local has_cache=$(grep -qE 'actions/cache@' "$workflow_file" 2>/dev/null && echo true || echo false)
  if [[ "$has_cache" == "false" ]]; then
    # Check if it's a Node.js or Python project that could benefit from caching
    if grep -qE '(npm|yarn|pnpm|pip|poetry)' "$workflow_file" 2>/dev/null; then
      optimization_suggestions+=("{\"type\":\"missing_cache\",\"recommendation\":\"Add actions/cache to speed up dependency installation\"}")
    fi
  fi

  # Check for matrix builds
  local has_matrix=$(grep -qE '^\s*strategy:' "$workflow_file" 2>/dev/null && echo true || echo false)

  # Extract runner types
  local runners=()
  while IFS= read -r runner; do
    runner=$(echo "$runner" | sed 's/^runs-on:\s*//' | tr -d '"' | tr -d "'" | xargs)
    runners+=("\"$runner\"")
  done < <(grep -E '^\s*runs-on:' "$workflow_file" 2>/dev/null | head -10)

  local runners_json="[]"
  if [[ ${#runners[@]} -gt 0 ]]; then
    runners_json="[$(IFS=,; echo "${runners[*]}")]"
  fi

  # Security score calculation
  local security_score=100
  security_score=$((security_score - ${#security_issues[@]} * 15))
  [[ $security_score -lt 0 ]] && security_score=0

  local security_issues_json="[]"
  if [[ ${#security_issues[@]} -gt 0 ]]; then
    security_issues_json="[$(IFS=,; echo "${security_issues[*]}")]"
  fi

  local optimization_suggestions_json="[]"
  if [[ ${#optimization_suggestions[@]} -gt 0 ]]; then
    optimization_suggestions_json="[$(IFS=,; echo "${optimization_suggestions[*]}")]"
  fi

  jq -n \
    --arg name "$workflow_name" \
    --argjson triggers "$triggers_json" \
    --argjson job_count "$job_count" \
    --argjson runners "$runners_json" \
    --argjson has_cache "$([ "$has_cache" = true ] && echo true || echo false)" \
    --argjson has_matrix "$([ "$has_matrix" = true ] && echo true || echo false)" \
    --argjson security_score "$security_score" \
    --argjson security_issues "$security_issues_json" \
    --argjson optimizations "$optimization_suggestions_json" \
    '{
      name: $name,
      triggers: $triggers,
      job_count: $job_count,
      runners: $runners,
      has_cache: $has_cache,
      has_matrix: $has_matrix,
      security_score: $security_score,
      security_issues: $security_issues,
      optimization_suggestions: $optimizations
    }'
}

analyze_github_actions() {
  local project_dir="$1"
  local workflows_dir="${project_dir}/.github/workflows"

  if [[ ! -d "$workflows_dir" ]]; then
    echo "[]"
    return 0
  fi

  local workflow_analyses=()

  while IFS= read -r workflow_file; do
    if [[ -f "$workflow_file" ]]; then
      local analysis
      analysis=$(analyze_github_actions_workflow "$workflow_file")
      workflow_analyses+=("$analysis")
    fi
  done < <(find "$workflows_dir" -name "*.yml" -o -name "*.yaml" 2>/dev/null | head -20)

  if [[ ${#workflow_analyses[@]} -eq 0 ]]; then
    echo "[]"
    return 0
  fi

  echo "[$(IFS=,; printf '%s' "${workflow_analyses[*]}")]"
}

check_recent_runs() {
  if ! command -v gh &>/dev/null; then
    echo "[]"
    return 0
  fi

  # Check if we're in a GitHub repo
  if ! gh repo view &>/dev/null 2>&1; then
    ru_log_warn "Not a GitHub repository or gh not authenticated"
    echo "[]"
    return 0
  fi

  local runs_json
  runs_json=$(gh run list --limit 10 --json status,conclusion,name,databaseId,createdAt 2>/dev/null || echo "[]")

  echo "$runs_json"
}

analyze_pipeline_steps() {
  local project_dir="$1"
  local platform="$2"

  local has_build=false
  local has_test=false
  local has_lint=false
  local has_security_scan=false
  local has_deploy=false

  if [[ "$platform" == *"GitHub Actions"* ]]; then
    local workflows_dir="${project_dir}/.github/workflows"

    if [[ -d "$workflows_dir" ]]; then
      # Search for common step patterns
      while IFS= read -r file; do
        if grep -qiE '(npm run build|yarn build|pnpm build|cargo build|go build|mvn package)' "$file" 2>/dev/null; then
          has_build=true
        fi
        if grep -qiE '(npm test|yarn test|pnpm test|pytest|cargo test|go test|mvn test)' "$file" 2>/dev/null; then
          has_test=true
        fi
        if grep -qiE '(npm run lint|yarn lint|eslint|flake8|clippy|golangci-lint)' "$file" 2>/dev/null; then
          has_lint=true
        fi
        if grep -qiE '(snyk|trivy|codeql|semgrep|bandit|ossf-scorecard)' "$file" 2>/dev/null; then
          has_security_scan=true
        fi
        if grep -qiE '(deploy|vercel|netlify|aws|azure|gcp|kubernetes|docker push)' "$file" 2>/dev/null; then
          has_deploy=true
        fi
      done < <(find "$workflows_dir" -name "*.yml" -o -name "*.yaml" 2>/dev/null)
    fi
  fi

  jq -n \
    --argjson build "$([ "$has_build" = true ] && echo true || echo false)" \
    --argjson test "$([ "$has_test" = true ] && echo true || echo false)" \
    --argjson lint "$([ "$has_lint" = true ] && echo true || echo false)" \
    --argjson security "$([ "$has_security_scan" = true ] && echo true || echo false)" \
    --argjson deploy "$([ "$has_deploy" = true ] && echo true || echo false)" \
    '{
      build: $build,
      test: $test,
      lint: $lint,
      security_scan: $security,
      deploy: $deploy
    }'
}

# ==============================================================================
# Main Execution
# ==============================================================================

skill_run() {
  local project_dir="${1:-}"
  local config_json_path="${2:-}"

  if [[ -z "$project_dir" ]] || [[ ! -d "$project_dir" ]]; then
    ru_log_error "Invalid project directory: $project_dir"
    jq -n '{error: "Invalid project directory"}'
    return 1
  fi

  ru_log_info "Running cicd-pipeline-manager on $project_dir"

  # Detect platform
  local platform
  platform=$(detect_cicd_platform "$project_dir")

  if [[ "$platform" == "none" ]]; then
    ru_log_warn "No CI/CD platform detected"
    jq -n '{
      platform: "none",
      workflows: [],
      recent_runs: [],
      security_issues: [],
      optimization_suggestions: [],
      missing_steps: [],
      recommendations: ["Set up CI/CD pipeline using GitHub Actions, GitLab CI, or Azure DevOps"]
    }'
    return 0
  fi

  # Analyze workflows (GitHub Actions primary)
  local workflows_json="[]"
  if [[ "$platform" == *"GitHub Actions"* ]]; then
    workflows_json=$(analyze_github_actions "$project_dir")
  fi

  # Check recent runs
  local recent_runs_json
  recent_runs_json=$(check_recent_runs)

  # Analyze pipeline steps
  local steps_json
  steps_json=$(analyze_pipeline_steps "$project_dir" "$platform")

  # Aggregate security issues from all workflows
  local all_security_issues=()
  while IFS= read -r issue; do
    if [[ -n "$issue" ]]; then
      all_security_issues+=("$issue")
    fi
  done < <(echo "$workflows_json" | jq -c '.[] | .security_issues[]' 2>/dev/null)

  local security_issues_json="[]"
  if [[ ${#all_security_issues[@]} -gt 0 ]]; then
    security_issues_json="[$(IFS=,; printf '%s' "${all_security_issues[*]}")]"
  fi

  # Aggregate optimization suggestions
  local all_optimizations=()
  while IFS= read -r opt; do
    if [[ -n "$opt" ]]; then
      all_optimizations+=("$opt")
    fi
  done < <(echo "$workflows_json" | jq -c '.[] | .optimization_suggestions[]' 2>/dev/null)

  local optimization_suggestions_json="[]"
  if [[ ${#all_optimizations[@]} -gt 0 ]]; then
    optimization_suggestions_json="[$(IFS=,; printf '%s' "${all_optimizations[*]}")]"
  fi

  # Identify missing steps
  local missing_steps=()

  local has_build has_test has_lint has_security has_deploy
  has_build=$(echo "$steps_json" | jq -r '.build')
  has_test=$(echo "$steps_json" | jq -r '.test')
  has_lint=$(echo "$steps_json" | jq -r '.lint')
  has_security=$(echo "$steps_json" | jq -r '.security_scan')
  has_deploy=$(echo "$steps_json" | jq -r '.deploy')

  [[ "$has_build" == "false" ]] && missing_steps+=("\"build\"")
  [[ "$has_test" == "false" ]] && missing_steps+=("\"test\"")
  [[ "$has_lint" == "false" ]] && missing_steps+=("\"lint\"")
  [[ "$has_security" == "false" ]] && missing_steps+=("\"security_scan\"")

  local missing_steps_json="[]"
  if [[ ${#missing_steps[@]} -gt 0 ]]; then
    missing_steps_json="[$(IFS=,; echo "${missing_steps[*]}")]"
  fi

  # Generate recommendations
  local recommendations=()

  if [[ ${#all_security_issues[@]} -gt 3 ]]; then
    recommendations+=("\"Critical: Fix ${#all_security_issues[@]} security issues in CI/CD pipelines\"")
  fi

  if [[ "$has_test" == "false" ]]; then
    recommendations+=("\"Add automated testing step to catch bugs before deployment\"")
  fi

  if [[ "$has_security" == "false" ]]; then
    recommendations+=("\"Add security scanning (CodeQL, Snyk, or Trivy) to detect vulnerabilities\"")
  fi

  if [[ ${#all_optimizations[@]} -gt 0 ]]; then
    recommendations+=("\"Apply ${#all_optimizations[@]} optimization suggestions to improve pipeline performance\"")
  fi

  # Check for failed recent runs
  local failed_runs=0
  if [[ "$recent_runs_json" != "[]" ]]; then
    failed_runs=$(echo "$recent_runs_json" | jq '[.[] | select(.conclusion == "failure")] | length' 2>/dev/null || echo "0")
    if [[ $failed_runs -gt 0 ]]; then
      recommendations+=("\"Investigate ${failed_runs} failed workflow runs\"")
    fi
  fi

  local recommendations_json="[]"
  if [[ ${#recommendations[@]} -gt 0 ]]; then
    recommendations_json="[$(IFS=,; echo "${recommendations[*]}")]"
  fi

  # Output final JSON
  jq -n \
    --arg platform "$platform" \
    --argjson workflows "$workflows_json" \
    --argjson recent_runs "$recent_runs_json" \
    --argjson security_issues "$security_issues_json" \
    --argjson optimization_suggestions "$optimization_suggestions_json" \
    --argjson missing_steps "$missing_steps_json" \
    --argjson recommendations "$recommendations_json" \
    '{
      platform: $platform,
      workflows: $workflows,
      recent_runs: $recent_runs,
      security_issues: $security_issues,
      optimization_suggestions: $optimization_suggestions,
      missing_steps: $missing_steps,
      recommendations: $recommendations
    }'

  return 0
}

# Execute if run directly (not sourced)
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  skill_check_deps || exit 1
  skill_run "$@"
fi
