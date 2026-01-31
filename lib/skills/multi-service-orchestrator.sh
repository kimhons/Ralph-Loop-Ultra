#!/usr/bin/env bash
set -euo pipefail

# Multi-Service Orchestrator Skill
# Orchestrates multi-service projects (monorepos, microservices, docker-compose)

skill_name() {
  echo "multi-service-orchestrator"
}

skill_version() {
  echo "1.0.0"
}

skill_check_deps() {
  local missing=()

  if ! command -v jq &>/dev/null; then
    missing+=("jq")
  fi

  # Docker is optional
  if ! command -v docker &>/dev/null; then
    ru_log_warn "Docker not found - Docker-based features will be unavailable"
  fi

  if [[ ${#missing[@]} -gt 0 ]]; then
    echo "Missing dependencies: ${missing[*]}"
    return 1
  fi

  return 0
}

skill_run() {
  local project_dir="${1:-}"
  local config_json_path="${2:-}"

  if [[ -z "$project_dir" ]]; then
    ru_log_error "project_dir required"
    jq -n '{error: "project_dir required"}'
    return 1
  fi

  ru_log_info "Running Multi-Service Orchestrator for: $project_dir"

  # Initialize result structure
  local services=()
  local dependency_graph='{}'
  local impact_analysis='{}'
  local build_order=()
  local parallel_groups=()
  local recommendations=()

  # Detect service structure
  local structure_type
  structure_type=$(_detect_service_structure "$project_dir")
  ru_log_info "Detected structure type: $structure_type"

  # Parse services based on structure type
  _parse_services "$project_dir" "$structure_type" services

  # Build dependency graph
  _build_dependency_graph "$project_dir" services dependency_graph build_order parallel_groups

  # Analyze cross-service impact
  _analyze_cross_service_impact "$project_dir" services impact_analysis

  # Perform service health checks
  _check_service_health "$project_dir" services

  # Generate recommendations
  _generate_service_recommendations "$project_dir" services recommendations

  # Build final JSON output
  jq -n \
    --arg structure "$structure_type" \
    --argjson services "$(printf '%s\n' "${services[@]}" | jq -s '.')" \
    --argjson dep_graph "$dependency_graph" \
    --argjson impact "$impact_analysis" \
    --argjson build_order "$(printf '%s\n' "${build_order[@]}" | jq -Rs 'split("\n") | map(select(length > 0))')" \
    --argjson parallel_groups "$(printf '%s\n' "${parallel_groups[@]}" | jq -s '.')" \
    --argjson recommendations "$(printf '%s\n' "${recommendations[@]}" | jq -s '.')" \
    '{
      skill: "multi-service-orchestrator",
      version: "1.0.0",
      timestamp: (now | strftime("%Y-%m-%dT%H:%M:%SZ")),
      structure_type: $structure,
      services: $services,
      dependency_graph: $dep_graph,
      impact_analysis: $impact,
      build_order: $build_order,
      parallel_groups: $parallel_groups,
      recommendations: $recommendations,
      total_services: ($services | length),
      healthy_services: ($services | map(select(.health == "healthy")) | length)
    }'
}

_detect_service_structure() {
  local project_dir="$1"

  # Check for docker-compose (highest priority for multi-service)
  if [[ -f "$project_dir/docker-compose.yml" ]] || \
     [[ -f "$project_dir/docker-compose.yaml" ]] || \
     [[ -f "$project_dir/compose.yml" ]]; then
    echo "docker-compose"
    return 0
  fi

  # Check for Ralph Ultra native config
  if [[ -f "$project_dir/services.json" ]]; then
    echo "ralph-services"
    return 0
  fi

  # Check for workspace configs
  if [[ -f "$project_dir/pnpm-workspace.yaml" ]]; then
    echo "pnpm-workspace"
    return 0
  fi

  if [[ -f "$project_dir/lerna.json" ]]; then
    echo "lerna"
    return 0
  fi

  if [[ -f "$project_dir/turbo.json" ]]; then
    echo "turborepo"
    return 0
  fi

  # Check for npm/yarn workspaces
  if [[ -f "$project_dir/package.json" ]]; then
    if jq -e '.workspaces' "$project_dir/package.json" &>/dev/null; then
      echo "npm-workspaces"
      return 0
    fi
  fi

  # Check for common service directories
  local common_service_dirs=("services" "packages" "apps" "backend" "frontend")
  for dir in "${common_service_dirs[@]}"; do
    if [[ -d "$project_dir/$dir" ]]; then
      local has_subdirs=false
      while IFS= read -r subdir; do
        if [[ -d "$subdir" ]] && [[ -f "$subdir/package.json" || -f "$subdir/requirements.txt" ]]; then
          has_subdirs=true
          break
        fi
      done < <(find "$project_dir/$dir" -mindepth 1 -maxdepth 1 -type d 2>/dev/null || true)

      if [[ "$has_subdirs" == "true" ]]; then
        echo "multi-directory"
        return 0
      fi
    fi
  done

  echo "single-service"
}

_parse_services() {
  local project_dir="$1"
  local structure_type="$2"
  local -n _services="$3"

  case "$structure_type" in
    docker-compose)
      _parse_docker_compose "$project_dir" _services
      ;;
    ralph-services)
      _parse_ralph_services "$project_dir" _services
      ;;
    pnpm-workspace|npm-workspaces|lerna|turborepo)
      _parse_workspace_services "$project_dir" "$structure_type" _services
      ;;
    multi-directory)
      _parse_directory_services "$project_dir" _services
      ;;
    single-service)
      _parse_single_service "$project_dir" _services
      ;;
  esac
}

_parse_docker_compose() {
  local project_dir="$1"
  local -n _services="$2"

  local compose_file
  if [[ -f "$project_dir/docker-compose.yml" ]]; then
    compose_file="$project_dir/docker-compose.yml"
  elif [[ -f "$project_dir/docker-compose.yaml" ]]; then
    compose_file="$project_dir/docker-compose.yaml"
  elif [[ -f "$project_dir/compose.yml" ]]; then
    compose_file="$project_dir/compose.yml"
  else
    return 1
  fi

  ru_log_info "Parsing docker-compose file: $compose_file"

  # Extract service names (using yq if available, otherwise basic parsing)
  local service_names
  if command -v yq &>/dev/null; then
    service_names=$(yq eval '.services | keys | .[]' "$compose_file" 2>/dev/null || echo "")
  else
    # Fallback: basic grep parsing (fragile but works for simple cases)
    service_names=$(grep -A 1 '^services:' "$compose_file" | grep -E '^  [a-zA-Z0-9_-]+:' | sed 's/://g' | sed 's/^  //g' || echo "")
  fi

  while IFS= read -r service_name; do
    [[ -z "$service_name" ]] && continue

    # Determine service path (look for context or build directory)
    local service_path="$project_dir"
    local service_type="docker"

    # Try to extract build context
    if command -v yq &>/dev/null; then
      local context
      context=$(yq eval ".services.$service_name.build.context // \"\"" "$compose_file" 2>/dev/null || echo "")
      if [[ -n "$context" && "$context" != "null" ]]; then
        service_path="$project_dir/$context"
      fi
    fi

    # Detect service language/type
    if [[ -f "$service_path/package.json" ]]; then
      service_type="nodejs"
    elif [[ -f "$service_path/requirements.txt" ]] || [[ -f "$service_path/pyproject.toml" ]]; then
      service_type="python"
    elif [[ -f "$service_path/go.mod" ]]; then
      service_type="go"
    elif [[ -f "$service_path/Cargo.toml" ]]; then
      service_type="rust"
    fi

    _services+=($(jq -n \
      --arg name "$service_name" \
      --arg path "$service_path" \
      --arg type "$service_type" \
      --argjson deps '[]' \
      '{
        name: $name,
        path: $path,
        type: $type,
        dependencies: $deps,
        health: "unknown"
      }'))
  done <<< "$service_names"
}

_parse_ralph_services() {
  local project_dir="$1"
  local -n _services="$2"

  local services_file="$project_dir/services.json"
  if [[ ! -f "$services_file" ]]; then
    return 1
  fi

  ru_log_info "Parsing Ralph services file: $services_file"

  local service_names
  service_names=$(jq -r '.services | keys[]' "$services_file" 2>/dev/null || echo "")

  while IFS= read -r service_name; do
    [[ -z "$service_name" ]] && continue

    local service_config
    service_config=$(jq --arg name "$service_name" '.services[$name]' "$services_file")

    local service_path
    service_path=$(echo "$service_config" | jq -r '.path // ""')
    if [[ -z "$service_path" || "$service_path" == "null" ]]; then
      service_path="$project_dir/$service_name"
    else
      service_path="$project_dir/$service_path"
    fi

    local service_type
    service_type=$(echo "$service_config" | jq -r '.type // "unknown"')

    local deps
    deps=$(echo "$service_config" | jq -c '.dependencies // []')

    _services+=($(jq -n \
      --arg name "$service_name" \
      --arg path "$service_path" \
      --arg type "$service_type" \
      --argjson deps "$deps" \
      '{
        name: $name,
        path: $path,
        type: $type,
        dependencies: $deps,
        health: "unknown"
      }'))
  done <<< "$service_names"
}

_parse_workspace_services() {
  local project_dir="$1"
  local structure_type="$2"
  local -n _services="$3"

  ru_log_info "Parsing workspace services: $structure_type"

  local workspace_patterns=()

  case "$structure_type" in
    pnpm-workspace)
      if [[ -f "$project_dir/pnpm-workspace.yaml" ]]; then
        if command -v yq &>/dev/null; then
          workspace_patterns=($(yq eval '.packages[]' "$project_dir/pnpm-workspace.yaml" 2>/dev/null || echo ""))
        else
          workspace_patterns=("packages/*" "apps/*")
        fi
      fi
      ;;
    npm-workspaces)
      workspace_patterns=($(jq -r '.workspaces[]' "$project_dir/package.json" 2>/dev/null || echo ""))
      ;;
    lerna|turborepo)
      workspace_patterns=("packages/*" "apps/*")
      ;;
  esac

  for pattern in "${workspace_patterns[@]}"; do
    [[ -z "$pattern" ]] && continue

    # Expand glob pattern
    local service_dirs
    service_dirs=$(find "$project_dir" -path "$project_dir/$pattern/package.json" 2>/dev/null | sed 's|/package.json$||' || true)

    while IFS= read -r service_path; do
      [[ -z "$service_path" ]] && continue

      local service_name
      service_name=$(basename "$service_path")

      _services+=($(jq -n \
        --arg name "$service_name" \
        --arg path "$service_path" \
        --arg type "nodejs" \
        --argjson deps '[]' \
        '{
          name: $name,
          path: $path,
          type: $type,
          dependencies: $deps,
          health: "unknown"
        }'))
    done <<< "$service_dirs"
  done
}

_parse_directory_services() {
  local project_dir="$1"
  local -n _services="$2"

  local service_dirs=("services" "packages" "apps" "backend" "frontend")

  for dir in "${service_dirs[@]}"; do
    local base_dir="$project_dir/$dir"
    [[ ! -d "$base_dir" ]] && continue

    while IFS= read -r service_path; do
      [[ ! -d "$service_path" ]] && continue

      local service_name
      service_name=$(basename "$service_path")

      local service_type="unknown"
      if [[ -f "$service_path/package.json" ]]; then
        service_type="nodejs"
      elif [[ -f "$service_path/requirements.txt" ]]; then
        service_type="python"
      elif [[ -f "$service_path/go.mod" ]]; then
        service_type="go"
      fi

      _services+=($(jq -n \
        --arg name "$service_name" \
        --arg path "$service_path" \
        --arg type "$service_type" \
        --argjson deps '[]' \
        '{
          name: $name,
          path: $path,
          type: $type,
          dependencies: $deps,
          health: "unknown"
        }'))
    done < <(find "$base_dir" -mindepth 1 -maxdepth 1 -type d 2>/dev/null || true)
  done
}

_parse_single_service() {
  local project_dir="$1"
  local -n _services="$2"

  local service_type="unknown"
  if [[ -f "$project_dir/package.json" ]]; then
    service_type="nodejs"
  elif [[ -f "$project_dir/requirements.txt" ]]; then
    service_type="python"
  elif [[ -f "$project_dir/go.mod" ]]; then
    service_type="go"
  fi

  local service_name
  service_name=$(basename "$project_dir")

  _services+=($(jq -n \
    --arg name "$service_name" \
    --arg path "$project_dir" \
    --arg type "$service_type" \
    --argjson deps '[]' \
    '{
      name: $name,
      path: $path,
      type: $type,
      dependencies: $deps,
      health: "unknown"
    }'))
}

_build_dependency_graph() {
  local project_dir="$1"
  local -n _services="$2"
  local -n _dep_graph="$3"
  local -n _build_order="$4"
  local -n _parallel_groups="$5"

  # Build dependency graph
  local graph_entries=()

  for service_json in "${_services[@]}"; do
    local name
    name=$(echo "$service_json" | jq -r '.name')

    local deps
    deps=$(echo "$service_json" | jq -c '.dependencies')

    graph_entries+=("$(jq -n --arg name "$name" --argjson deps "$deps" '{($name): $deps}')")
  done

  if [[ ${#graph_entries[@]} -gt 0 ]]; then
    _dep_graph=$(printf '%s\n' "${graph_entries[@]}" | jq -s 'add')
  fi

  # Topological sort for build order
  # Simplified: services with no deps first, then rest
  local no_deps=()
  local with_deps=()

  for service_json in "${_services[@]}"; do
    local name
    name=$(echo "$service_json" | jq -r '.name')

    local deps_count
    deps_count=$(echo "$service_json" | jq '.dependencies | length')

    if [[ $deps_count -eq 0 ]]; then
      no_deps+=("$name")
    else
      with_deps+=("$name")
    fi
  done

  # Build order: no deps first
  for name in "${no_deps[@]}"; do
    _build_order+=("$name")
  done

  for name in "${with_deps[@]}"; do
    _build_order+=("$name")
  done

  # Parallel groups: services with no deps can build in parallel
  if [[ ${#no_deps[@]} -gt 0 ]]; then
    _parallel_groups+=($(printf '%s\n' "${no_deps[@]}" | jq -Rs 'split("\n") | map(select(length > 0))'))
  fi
}

_analyze_cross_service_impact() {
  local project_dir="$1"
  local -n _services="$2"
  local -n _impact="$3"

  # Check git diff for changed files
  local changed_files=()
  if command -v git &>/dev/null && git -C "$project_dir" rev-parse --git-dir &>/dev/null; then
    while IFS= read -r file; do
      [[ -n "$file" ]] && changed_files+=("$file")
    done < <(git -C "$project_dir" diff --name-only HEAD 2>/dev/null || true)
  fi

  local affected_services=()
  for service_json in "${_services[@]}"; do
    local name path
    name=$(echo "$service_json" | jq -r '.name')
    path=$(echo "$service_json" | jq -r '.path')

    for changed_file in "${changed_files[@]}"; do
      if [[ "$changed_file" == "$path"* ]]; then
        affected_services+=("$name")
        break
      fi
    done
  done

  _impact=$(jq -n \
    --argjson changed "$(printf '%s\n' "${changed_files[@]}" | jq -Rs 'split("\n") | map(select(length > 0))')" \
    --argjson affected "$(printf '%s\n' "${affected_services[@]}" | jq -Rs 'split("\n") | map(select(length > 0))')" \
    '{
      changed_files: $changed,
      affected_services: $affected,
      total_affected: ($affected | length)
    }')
}

_check_service_health() {
  local project_dir="$1"
  local -n _services="$2"

  for i in "${!_services[@]}"; do
    local service_json="${_services[$i]}"
    local name path service_type
    name=$(echo "$service_json" | jq -r '.name')
    path=$(echo "$service_json" | jq -r '.path')
    service_type=$(echo "$service_json" | jq -r '.type')

    local health="healthy"
    local health_message="OK"

    # Check if service directory exists
    if [[ ! -d "$path" ]]; then
      health="unhealthy"
      health_message="Service directory not found"
    else
      # Type-specific health checks
      case "$service_type" in
        nodejs)
          if [[ ! -f "$path/package.json" ]]; then
            health="unhealthy"
            health_message="Missing package.json"
          fi
          ;;
        python)
          if [[ ! -f "$path/requirements.txt" ]] && [[ ! -f "$path/pyproject.toml" ]]; then
            health="unhealthy"
            health_message="Missing requirements.txt or pyproject.toml"
          fi
          ;;
        go)
          if [[ ! -f "$path/go.mod" ]]; then
            health="unhealthy"
            health_message="Missing go.mod"
          fi
          ;;
      esac
    fi

    # Update service with health status
    _services[$i]=$(echo "$service_json" | jq \
      --arg health "$health" \
      --arg msg "$health_message" \
      '.health = $health | .health_message = $msg')
  done
}

_generate_service_recommendations() {
  local project_dir="$1"
  local -n _services="$2"
  local -n _recommendations="$3"

  # Check for unhealthy services
  local unhealthy_count=0
  for service_json in "${_services[@]}"; do
    local health
    health=$(echo "$service_json" | jq -r '.health')
    [[ "$health" == "unhealthy" ]] && ((unhealthy_count++))
  done

  if [[ $unhealthy_count -gt 0 ]]; then
    _recommendations+=($(jq -n \
      --arg severity "warning" \
      --arg title "Unhealthy Services Detected" \
      --arg desc "$unhealthy_count service(s) have health issues" \
      '{severity: $severity, title: $title, description: $desc}'))
  fi

  # Recommend shared dependency management
  if [[ ${#_services[@]} -gt 1 ]]; then
    _recommendations+=($(jq -n \
      --arg severity "info" \
      --arg title "Consider Shared Dependency Management" \
      --arg desc "Use workspace features to deduplicate dependencies across ${#_services[@]} services" \
      '{severity: $severity, title: $title, description: $desc}'))
  fi
}

# Only run if executed directly
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  skill_run "$@"
fi
