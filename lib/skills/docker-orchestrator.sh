#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Ralph Ultra Skill: Docker Orchestrator
# ==============================================================================
# Container management: Docker build, compose, registry, health.
#
# Contract:
#   skill_name()         - Returns skill name
#   skill_version()      - Returns semver version
#   skill_run()          - Main execution (args: project_dir, config_json_path)
#   skill_check_deps()   - Verifies dependencies
# ==============================================================================

skill_name() {
  echo "docker-orchestrator"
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
  if ! command -v docker &>/dev/null; then
    ru_log_warn "docker not found - daemon checks disabled"
  fi

  return 0
}

# ==============================================================================
# Helper Functions
# ==============================================================================

detect_docker_files() {
  local project_dir="$1"
  local dockerfiles=()
  local compose_files=()
  local has_dockerignore=false

  # Find Dockerfiles
  while IFS= read -r file; do
    dockerfiles+=("$file")
  done < <(find "$project_dir" -maxdepth 3 -name "Dockerfile*" 2>/dev/null)

  # Find Compose files
  for compose_name in docker-compose.yml docker-compose.yaml compose.yml compose.yaml; do
    if [[ -f "${project_dir}/${compose_name}" ]]; then
      compose_files+=("${project_dir}/${compose_name}")
    fi
  done

  # Check for .dockerignore
  if [[ -f "${project_dir}/.dockerignore" ]]; then
    has_dockerignore=true
  fi

  jq -n \
    --argjson dockerfiles "$(printf '%s\n' "${dockerfiles[@]}" | jq -R . | jq -s .)" \
    --argjson compose_files "$(printf '%s\n' "${compose_files[@]}" | jq -R . | jq -s .)" \
    --argjson has_dockerignore "$([ "$has_dockerignore" = true ] && echo true || echo false)" \
    '{
      dockerfiles: $dockerfiles,
      compose_files: $compose_files,
      has_dockerignore: $has_dockerignore
    }'
}

analyze_dockerfile() {
  local dockerfile="$1"
  local issues=()
  local best_practices=()

  ru_log_info "Analyzing Dockerfile: $(basename "$dockerfile")"

  # Check for specific image tags (not latest)
  if grep -qE '^FROM\s+[^:]+:latest' "$dockerfile" 2>/dev/null; then
    issues+=("{\"type\":\"using_latest_tag\",\"severity\":\"medium\",\"file\":\"$(basename "$dockerfile")\"}")
  fi

  # Check for multi-stage builds
  local from_count=$(grep -c '^FROM' "$dockerfile" 2>/dev/null || echo "0")
  if [[ $from_count -gt 1 ]]; then
    best_practices+=("{\"type\":\"multi_stage_build\",\"file\":\"$(basename "$dockerfile")\"}")
  fi

  # Check for non-root USER
  if ! grep -q '^USER\s' "$dockerfile" 2>/dev/null; then
    issues+=("{\"type\":\"running_as_root\",\"severity\":\"high\",\"file\":\"$(basename "$dockerfile")\"}")
  fi

  # Check for HEALTHCHECK
  if ! grep -q '^HEALTHCHECK' "$dockerfile" 2>/dev/null; then
    issues+=("{\"type\":\"missing_healthcheck\",\"severity\":\"low\",\"file\":\"$(basename "$dockerfile")\"}")
  fi

  # Check for ADD vs COPY
  if grep -qE '^ADD\s+[^http]' "$dockerfile" 2>/dev/null; then
    issues+=("{\"type\":\"using_add_instead_of_copy\",\"severity\":\"low\",\"file\":\"$(basename "$dockerfile")\"}")
  fi

  # Check for hardcoded secrets in ENV
  if grep -iE '^ENV\s+(PASSWORD|SECRET|API_KEY|TOKEN)=' "$dockerfile" 2>/dev/null; then
    issues+=("{\"type\":\"hardcoded_secrets\",\"severity\":\"critical\",\"file\":\"$(basename "$dockerfile")\"}")
  fi

  # Parse base images
  local base_images=()
  while IFS= read -r line; do
    local image=$(echo "$line" | sed 's/^FROM\s*//' | awk '{print $1}')
    base_images+=("\"$image\"")
  done < <(grep '^FROM' "$dockerfile" 2>/dev/null)

  local base_images_json="[]"
  if [[ ${#base_images[@]} -gt 0 ]]; then
    base_images_json="[$(IFS=,; echo "${base_images[*]}")]"
  fi

  local issues_json="[]"
  if [[ ${#issues[@]} -gt 0 ]]; then
    issues_json="[$(IFS=,; echo "${issues[*]}")]"
  fi

  local best_practices_json="[]"
  if [[ ${#best_practices[@]} -gt 0 ]]; then
    best_practices_json="[$(IFS=,; echo "${best_practices[*]}")]"
  fi

  jq -n \
    --arg file "$(basename "$dockerfile")" \
    --argjson base_images "$base_images_json" \
    --argjson multi_stage "$([ "$from_count" -gt 1 ] && echo true || echo false)" \
    --argjson issues "$issues_json" \
    --argjson best_practices "$best_practices_json" \
    '{
      file: $file,
      base_images: $base_images,
      multi_stage: $multi_stage,
      issues: $issues,
      best_practices: $best_practices
    }'
}

analyze_compose() {
  local compose_file="$1"
  local issues=()

  ru_log_info "Analyzing Docker Compose: $(basename "$compose_file")"

  # Count services
  local service_count=0
  if command -v yq &>/dev/null; then
    service_count=$(yq eval '.services | length' "$compose_file" 2>/dev/null || echo "0")
  else
    # Fallback: count service blocks
    service_count=$(grep -E '^\s{2}[a-zA-Z0-9_-]+:' "$compose_file" 2>/dev/null | wc -l | tr -d ' ')
  fi

  # Check for health checks
  if ! grep -q 'healthcheck:' "$compose_file" 2>/dev/null; then
    issues+=("{\"type\":\"missing_healthcheck\",\"severity\":\"medium\"}")
  fi

  # Check for resource limits
  if ! grep -qE '(mem_limit|cpus):' "$compose_file" 2>/dev/null; then
    issues+=("{\"type\":\"missing_resource_limits\",\"severity\":\"low\"}")
  fi

  # Check for volume mount security (no root mounts)
  if grep -qE '^\s+-\s+/:|volumes:.*/:' "$compose_file" 2>/dev/null; then
    issues+=("{\"type\":\"root_volume_mount\",\"severity\":\"high\"}")
  fi

  # Check for env_file vs inline environment
  local has_env_file=$(grep -c 'env_file:' "$compose_file" 2>/dev/null || echo "0")
  local has_inline_env=$(grep -c 'environment:' "$compose_file" 2>/dev/null || echo "0")

  if [[ $has_inline_env -gt 0 ]] && [[ $has_env_file -eq 0 ]]; then
    issues+=("{\"type\":\"inline_env_vars\",\"severity\":\"low\",\"recommendation\":\"Use env_file for better secret management\"}")
  fi

  # Parse service names
  local services=()
  while IFS= read -r line; do
    local service_name=$(echo "$line" | sed 's/^\s*//' | sed 's/:$//')
    services+=("\"$service_name\"")
  done < <(grep -E '^\s{2}[a-zA-Z0-9_-]+:' "$compose_file" 2>/dev/null | head -20)

  local services_json="[]"
  if [[ ${#services[@]} -gt 0 ]]; then
    services_json="[$(IFS=,; echo "${services[*]}")]"
  fi

  local issues_json="[]"
  if [[ ${#issues[@]} -gt 0 ]]; then
    issues_json="[$(IFS=,; echo "${issues[*]}")]"
  fi

  jq -n \
    --argjson service_count "$service_count" \
    --argjson services "$services_json" \
    --argjson issues "$issues_json" \
    '{
      service_count: $service_count,
      services: $services,
      issues: $issues
    }'
}

check_dockerignore() {
  local project_dir="$1"
  local dockerignore_path="${project_dir}/.dockerignore"
  local issues=()

  if [[ ! -f "$dockerignore_path" ]]; then
    issues+=("{\"type\":\"missing_dockerignore\",\"severity\":\"medium\"}")
  else
    # Check for common exclusions
    local has_node_modules=$(grep -q 'node_modules' "$dockerignore_path" 2>/dev/null && echo true || echo false)
    local has_git=$(grep -q '.git' "$dockerignore_path" 2>/dev/null && echo true || echo false)
    local has_env=$(grep -q '.env' "$dockerignore_path" 2>/dev/null && echo true || echo false)

    if [[ "$has_node_modules" == "false" ]]; then
      issues+=("{\"type\":\"dockerignore_missing_node_modules\",\"severity\":\"high\"}")
    fi

    if [[ "$has_git" == "false" ]]; then
      issues+=("{\"type\":\"dockerignore_missing_git\",\"severity\":\"medium\"}")
    fi

    if [[ "$has_env" == "false" ]]; then
      issues+=("{\"type\":\"dockerignore_missing_env\",\"severity\":\"critical\"}")
    fi
  fi

  local issues_json="[]"
  if [[ ${#issues[@]} -gt 0 ]]; then
    issues_json="[$(IFS=,; echo "${issues[*]}")]"
  fi

  echo "$issues_json"
}

check_docker_daemon() {
  local daemon_running=false
  local containers_running=0
  local images_count=0
  local disk_usage=""

  if ! command -v docker &>/dev/null; then
    jq -n '{
      running: false,
      containers_running: 0,
      images_count: 0,
      disk_usage: "docker not available"
    }'
    return 0
  fi

  # Check if daemon is running
  if docker info &>/dev/null; then
    daemon_running=true

    # Count running containers
    containers_running=$(docker ps -q 2>/dev/null | wc -l | tr -d ' ')

    # Count images
    images_count=$(docker images -q 2>/dev/null | wc -l | tr -d ' ')

    # Get disk usage
    disk_usage=$(docker system df --format "{{.Type}}: {{.Size}}" 2>/dev/null | tr '\n' '; ' || echo "unknown")
  fi

  jq -n \
    --argjson running "$([ "$daemon_running" = true ] && echo true || echo false)" \
    --argjson containers "$containers_running" \
    --argjson images "$images_count" \
    --arg disk_usage "$disk_usage" \
    '{
      running: $running,
      containers_running: $containers,
      images_count: $images,
      disk_usage: $disk_usage
    }'
}

check_container_health() {
  if ! command -v docker &>/dev/null || ! docker info &>/dev/null; then
    echo "[]"
    return 0
  fi

  local containers=()

  # Get container health status
  while IFS= read -r line; do
    if [[ -n "$line" ]]; then
      containers+=("$line")
    fi
  done < <(docker ps --format '{"id":"{{.ID}}","name":"{{.Names}}","status":"{{.Status}}","state":"{{.State}}"}' 2>/dev/null)

  if [[ ${#containers[@]} -eq 0 ]]; then
    echo "[]"
    return 0
  fi

  local containers_json="[$(IFS=,; printf '%s' "${containers[*]}")]"
  echo "$containers_json"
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

  ru_log_info "Running docker-orchestrator on $project_dir"

  # Detect Docker files
  local detection_json
  detection_json=$(detect_docker_files "$project_dir")

  local dockerfiles
  dockerfiles=$(echo "$detection_json" | jq -r '.dockerfiles[]' 2>/dev/null || echo "")

  local compose_files
  compose_files=$(echo "$detection_json" | jq -r '.compose_files[]' 2>/dev/null || echo "")

  local docker_detected=false
  [[ -n "$dockerfiles" ]] || [[ -n "$compose_files" ]] && docker_detected=true

  # Analyze Dockerfiles
  local dockerfile_analyses=()
  while IFS= read -r dockerfile; do
    if [[ -n "$dockerfile" ]]; then
      local analysis
      analysis=$(analyze_dockerfile "$dockerfile")
      dockerfile_analyses+=("$analysis")
    fi
  done <<< "$dockerfiles"

  local dockerfiles_json="[]"
  if [[ ${#dockerfile_analyses[@]} -gt 0 ]]; then
    dockerfiles_json="[$(IFS=,; printf '%s' "${dockerfile_analyses[*]}")]"
  fi

  # Analyze Compose files
  local compose_analysis="{}"
  if [[ -n "$compose_files" ]]; then
    local first_compose=$(echo "$compose_files" | head -1)
    compose_analysis=$(analyze_compose "$first_compose")
  fi

  # Check .dockerignore
  local dockerignore_issues
  dockerignore_issues=$(check_dockerignore "$project_dir")

  # Check Docker daemon
  local daemon_json
  daemon_json=$(check_docker_daemon)

  # Check container health
  local containers_json
  containers_json=$(check_container_health)

  # Aggregate security issues
  local security_issues=()

  # Extract issues from Dockerfiles
  while IFS= read -r issue; do
    if [[ -n "$issue" ]]; then
      security_issues+=("$issue")
    fi
  done < <(echo "$dockerfiles_json" | jq -c '.[] | .issues[]' 2>/dev/null)

  # Add dockerignore issues
  while IFS= read -r issue; do
    if [[ -n "$issue" ]]; then
      security_issues+=("$issue")
    fi
  done < <(echo "$dockerignore_issues" | jq -c '.[]' 2>/dev/null)

  local security_issues_json="[]"
  if [[ ${#security_issues[@]} -gt 0 ]]; then
    security_issues_json="[$(IFS=,; printf '%s' "${security_issues[*]}")]"
  fi

  # Generate recommendations
  local recommendations=()

  if [[ "$docker_detected" == "false" ]]; then
    recommendations+=("\"No Docker configuration detected. Consider containerizing your application for consistent deployment.\"")
  fi

  local has_dockerignore
  has_dockerignore=$(echo "$detection_json" | jq -r '.has_dockerignore')
  if [[ "$has_dockerignore" == "false" ]] && [[ "$docker_detected" == "true" ]]; then
    recommendations+=("\"Create a .dockerignore file to exclude unnecessary files from build context.\"")
  fi

  local security_count=${#security_issues[@]}
  if [[ $security_count -gt 0 ]]; then
    recommendations+=("\"Fix ${security_count} security issues in Docker configuration.\"")
  fi

  local daemon_running
  daemon_running=$(echo "$daemon_json" | jq -r '.running')
  if [[ "$daemon_running" == "true" ]]; then
    local images_count
    images_count=$(echo "$daemon_json" | jq -r '.images_count')
    if [[ $images_count -gt 20 ]]; then
      recommendations+=("\"Clean up Docker images: ${images_count} images detected. Run 'docker image prune' to remove unused images.\"")
    fi
  fi

  local recommendations_json="[]"
  if [[ ${#recommendations[@]} -gt 0 ]]; then
    recommendations_json="[$(IFS=,; echo "${recommendations[*]}")]"
  fi

  # Output final JSON
  jq -n \
    --argjson docker_detected "$([ "$docker_detected" = true ] && echo true || echo false)" \
    --argjson dockerfiles "$dockerfiles_json" \
    --argjson compose "$compose_analysis" \
    --argjson daemon "$daemon_json" \
    --argjson containers "$containers_json" \
    --argjson security_issues "$security_issues_json" \
    --argjson recommendations "$recommendations_json" \
    '{
      docker_detected: $docker_detected,
      dockerfiles: $dockerfiles,
      compose: $compose,
      daemon: $daemon,
      containers: $containers,
      security_issues: $security_issues,
      best_practice_violations: [],
      recommendations: $recommendations
    }'

  return 0
}

# Execute if run directly (not sourced)
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  skill_check_deps || exit 1
  skill_run "$@"
fi
