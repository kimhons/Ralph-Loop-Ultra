#!/usr/bin/env bash
set -euo pipefail

# MCP Tool Manager Skill
# Manages Model Context Protocol (MCP) server configurations across global and project levels

skill_name() {
  echo "mcp-tool-manager"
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

  ru_log_info "Running MCP Tool Manager for: $project_dir"

  # Initialize result structure
  local config_sources=()
  local servers=()
  local profiles=()
  local conflicts=()
  local recommendations=()

  # Find and parse MCP configurations
  _find_mcp_configs "$project_dir" config_sources servers conflicts

  # List saved profiles
  _list_mcp_profiles "$project_dir" profiles

  # Generate recommendations
  _generate_mcp_recommendations "$project_dir" servers recommendations

  # Build final JSON output
  jq -n \
    --argjson config_sources "$(printf '%s\n' "${config_sources[@]}" | jq -s '.')" \
    --argjson servers "$(printf '%s\n' "${servers[@]}" | jq -s '.')" \
    --argjson profiles "$(printf '%s\n' "${profiles[@]}" | jq -s '.')" \
    --argjson conflicts "$(printf '%s\n' "${conflicts[@]}" | jq -s '.')" \
    --argjson recommendations "$(printf '%s\n' "${recommendations[@]}" | jq -s '.')" \
    '{
      skill: "mcp-tool-manager",
      version: "1.0.0",
      timestamp: (now | strftime("%Y-%m-%dT%H:%M:%SZ")),
      config_sources: $config_sources,
      servers: $servers,
      profiles: $profiles,
      conflicts: $conflicts,
      recommendations: $recommendations,
      total_servers: ($servers | length),
      total_conflicts: ($conflicts | length),
      healthy_servers: ($servers | map(select(.status == "healthy")) | length)
    }'
}

_find_mcp_configs() {
  local project_dir="$1"
  local -n _config_sources="$2"
  local -n _servers="$3"
  local -n _conflicts="$4"

  local config_files=()
  local server_names_seen=()

  # Standard MCP config locations (in priority order)
  local global_claude="$HOME/.claude/settings.json"
  local project_claude="$project_dir/.claude/settings.json"
  local project_mcp="$project_dir/.mcp.json"

  # Check global Claude settings
  if [[ -f "$global_claude" ]]; then
    ru_log_info "Found global MCP config: $global_claude"
    config_files+=("$global_claude")
    _config_sources+=($(jq -n --arg path "$global_claude" --arg scope "global" \
      '{path: $path, scope: $scope, exists: true}'))

    _parse_mcp_config "$global_claude" "global" _servers server_names_seen _conflicts
  else
    _config_sources+=($(jq -n --arg path "$global_claude" --arg scope "global" \
      '{path: $path, scope: $scope, exists: false}'))
  fi

  # Check project-level Claude settings
  if [[ -f "$project_claude" ]]; then
    ru_log_info "Found project MCP config: $project_claude"
    config_files+=("$project_claude")
    _config_sources+=($(jq -n --arg path "$project_claude" --arg scope "project" \
      '{path: $path, scope: $scope, exists: true}'))

    _parse_mcp_config "$project_claude" "project" _servers server_names_seen _conflicts
  else
    _config_sources+=($(jq -n --arg path "$project_claude" --arg scope "project" \
      '{path: $path, scope: $scope, exists: false}'))
  fi

  # Check alternative .mcp.json
  if [[ -f "$project_mcp" ]]; then
    ru_log_info "Found alternative MCP config: $project_mcp"
    config_files+=("$project_mcp")
    _config_sources+=($(jq -n --arg path "$project_mcp" --arg scope "alternative" \
      '{path: $path, scope: $scope, exists: true}'))

    _parse_mcp_config "$project_mcp" "alternative" _servers server_names_seen _conflicts
  else
    _config_sources+=($(jq -n --arg path "$project_mcp" --arg scope "alternative" \
      '{path: $path, scope: $scope, exists: false}'))
  fi
}

_parse_mcp_config() {
  local config_file="$1"
  local scope="$2"
  local -n _servers_ref="$3"
  local -n _names_seen="$4"
  local -n _conflicts_ref="$5"

  # Extract mcpServers section from config
  local mcp_servers
  if ! mcp_servers=$(jq -r '.mcpServers // empty' "$config_file" 2>/dev/null); then
    ru_log_warn "Failed to parse MCP config: $config_file"
    return 1
  fi

  if [[ -z "$mcp_servers" || "$mcp_servers" == "null" ]]; then
    ru_log_info "No MCP servers found in: $config_file"
    return 0
  fi

  # Parse each server
  local server_names
  server_names=$(echo "$mcp_servers" | jq -r 'keys[]' 2>/dev/null || echo "")

  while IFS= read -r server_name; do
    [[ -z "$server_name" ]] && continue

    # Check for conflicts
    if [[ " ${_names_seen[*]} " =~ " ${server_name} " ]]; then
      ru_log_warn "Duplicate server name detected: $server_name in $config_file"
      _conflicts_ref+=($(jq -n \
        --arg name "$server_name" \
        --arg scope "$scope" \
        --arg file "$config_file" \
        '{server_name: $name, scope: $scope, config_file: $file, type: "duplicate_name"}'))
    fi
    _names_seen+=("$server_name")

    # Extract server config
    local server_config
    server_config=$(echo "$mcp_servers" | jq --arg name "$server_name" '.[$name]')

    local command
    command=$(echo "$server_config" | jq -r '.command // ""')

    local args
    args=$(echo "$server_config" | jq -c '.args // []')

    local env_vars
    env_vars=$(echo "$server_config" | jq -c '.env // {}')

    # Check server health
    local status="unknown"
    local health_message=""

    if [[ -n "$command" ]]; then
      if command -v "$command" &>/dev/null || [[ -x "$command" ]]; then
        status="healthy"
        health_message="Command found on PATH"
      else
        status="unhealthy"
        health_message="Command not found: $command"
        ru_log_warn "MCP server '$server_name' command not found: $command"
      fi
    else
      status="invalid"
      health_message="No command specified"
    fi

    # Count tools (estimate from config or use placeholder)
    local tools_count=0
    # Note: Actual tool count requires running the MCP server
    # For now, we mark it as unknown

    _servers_ref+=($(jq -n \
      --arg name "$server_name" \
      --arg scope "$scope" \
      --arg config_file "$config_file" \
      --arg command "$command" \
      --argjson args "$args" \
      --argjson env "$env_vars" \
      --arg status "$status" \
      --arg health_msg "$health_message" \
      --argjson tools_count "$tools_count" \
      '{
        name: $name,
        scope: $scope,
        config_file: $config_file,
        command: $command,
        args: $args,
        env: $env,
        status: $status,
        health_message: $health_msg,
        tools_count: $tools_count
      }'))
  done <<< "$server_names"
}

_list_mcp_profiles() {
  local project_dir="$1"
  local -n _profiles_ref="$2"

  local profiles_dir="$project_dir/.ralph-ultra/cache/mcp-profiles"

  if [[ ! -d "$profiles_dir" ]]; then
    ru_log_info "No MCP profiles directory found"
    return 0
  fi

  # Find all profile files
  local profile_files
  profile_files=$(find "$profiles_dir" -maxdepth 1 -type f -name "*.json" 2>/dev/null || true)

  if [[ -z "$profile_files" ]]; then
    ru_log_info "No MCP profiles found"
    return 0
  fi

  while IFS= read -r profile_file; do
    [[ -z "$profile_file" ]] && continue

    local profile_name
    profile_name=$(basename "$profile_file" .json)

    local created_at=""
    if [[ "$(uname)" == "Darwin" ]]; then
      created_at=$(stat -f "%Sm" -t "%Y-%m-%dT%H:%M:%SZ" "$profile_file" 2>/dev/null || echo "")
    else
      created_at=$(stat -c "%y" "$profile_file" 2>/dev/null | cut -d. -f1 || echo "")
    fi

    local server_count
    server_count=$(jq -r '.mcpServers | keys | length' "$profile_file" 2>/dev/null || echo 0)

    _profiles_ref+=($(jq -n \
      --arg name "$profile_name" \
      --arg path "$profile_file" \
      --arg created "$created_at" \
      --argjson count "$server_count" \
      '{
        name: $name,
        path: $path,
        created_at: $created,
        server_count: $count
      }'))
  done <<< "$profile_files"
}

_generate_mcp_recommendations() {
  local project_dir="$1"
  local -n _servers_ref="$2"
  local -n _recommendations_ref="$3"

  # Recommendation 1: Check for unhealthy servers
  local unhealthy_count=0
  for server_json in "${_servers_ref[@]}"; do
    local status
    status=$(echo "$server_json" | jq -r '.status')
    if [[ "$status" == "unhealthy" || "$status" == "invalid" ]]; then
      ((unhealthy_count++))
    fi
  done

  if [[ $unhealthy_count -gt 0 ]]; then
    _recommendations_ref+=($(jq -n \
      --arg severity "warning" \
      --arg title "Unhealthy MCP Servers Detected" \
      --arg desc "Found $unhealthy_count server(s) with missing commands or invalid configuration" \
      --arg action "Review server configurations and install missing dependencies" \
      '{
        severity: $severity,
        title: $title,
        description: $desc,
        action: $action
      }'))
  fi

  # Recommendation 2: Suggest commonly used MCP servers
  local common_servers=("filesystem" "github" "sqlite" "postgres" "browser-tools" "playwright" "puppeteer")
  local configured_names=()

  for server_json in "${_servers_ref[@]}"; do
    local name
    name=$(echo "$server_json" | jq -r '.name')
    configured_names+=("$name")
  done

  local missing_common=()
  for common in "${common_servers[@]}"; do
    if [[ ! " ${configured_names[*]} " =~ " ${common} " ]]; then
      missing_common+=("$common")
    fi
  done

  if [[ ${#missing_common[@]} -gt 0 ]]; then
    _recommendations_ref+=($(jq -n \
      --arg severity "info" \
      --arg title "Consider Adding Popular MCP Servers" \
      --arg desc "Commonly used servers not configured: ${missing_common[*]}" \
      --arg action "Review and add MCP servers that may benefit your project" \
      '{
        severity: $severity,
        title: $title,
        description: $desc,
        action: $action,
        suggested_servers: $desc
      }'))
  fi

  # Recommendation 3: Check for duplicate tool names (across servers)
  # This would require running servers to get actual tool lists
  # For now, we'll flag it as a potential issue if multiple servers exist
  if [[ ${#_servers_ref[@]} -gt 5 ]]; then
    _recommendations_ref+=($(jq -n \
      --arg severity "info" \
      --arg title "Large Number of MCP Servers" \
      --arg desc "You have ${#_servers_ref[@]} MCP servers configured" \
      --arg action "Consider if all servers are necessary, or organize into profiles for different use cases" \
      '{
        severity: $severity,
        title: $title,
        description: $desc,
        action: $action
      }'))
  fi

  # Recommendation 4: No servers configured
  if [[ ${#_servers_ref[@]} -eq 0 ]]; then
    _recommendations_ref+=($(jq -n \
      --arg severity "info" \
      --arg title "No MCP Servers Configured" \
      --arg desc "MCP servers provide powerful tooling integration for AI assistants" \
      --arg action "Consider configuring MCP servers like filesystem, github, or browser-tools to enhance capabilities" \
      '{
        severity: $severity,
        title: $title,
        description: $desc,
        action: $action
      }'))
  fi

  ru_log_info "Generated ${#_recommendations_ref[@]} recommendations"
}

# Only run if executed directly
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  skill_run "$@"
fi
