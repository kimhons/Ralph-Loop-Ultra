#!/usr/bin/env bash
set -euo pipefail

# Supabase Manager Skill
# Comprehensive Supabase backend operations: DB, Auth, Edge Functions, Storage

skill_name() {
  echo "supabase-manager"
}

skill_version() {
  echo "1.0.0"
}

skill_check_deps() {
  local missing=()

  if ! command -v jq >/dev/null 2>&1; then
    missing+=("jq")
  fi

  if [[ ${#missing[@]} -gt 0 ]]; then
    printf "Missing required dependencies: %s\n" "${missing[*]}"
    return 1
  fi

  # Optional: supabase CLI
  if ! command -v supabase >/dev/null 2>&1; then
    ru_log_info "Optional supabase CLI not found (some checks will be skipped)"
  fi

  # Optional: psql
  if ! command -v psql >/dev/null 2>&1; then
    ru_log_info "Optional psql not found (some checks will be skipped)"
  fi

  return 0
}

skill_run() {
  local project_dir="${1:-}"
  local config_json_path="${2:-}"

  if [[ -z "$project_dir" ]]; then
    ru_log_error "project_dir argument required"
    return 1
  fi

  if [[ ! -d "$project_dir" ]]; then
    ru_log_error "project_dir does not exist: $project_dir"
    return 1
  fi

  ru_log_info "Analyzing Supabase configuration in $project_dir"

  # Initialize result variables
  local supabase_detected=false
  local local_dev_status="not_running"
  local local_dev_version=""
  local migrations_count=0
  local pending_migrations=()
  local destructive_migrations=()
  local auth_providers=()
  local auth_config_valid=false
  local edge_functions=()
  local rls_enabled_tables=()
  local rls_disabled_tables=()
  local security_issues=()
  local storage_buckets=()
  local mcp_configured=false
  local recommendations=()

  # Detect Supabase usage
  _detect_supabase "$project_dir"

  if [[ "$supabase_detected" == false ]]; then
    ru_log_info "No Supabase configuration detected"
    _output_supabase_json
    return 0
  fi

  # Analyze Supabase components
  _check_local_dev "$project_dir"
  _analyze_migrations "$project_dir"
  _check_auth_config "$project_dir"
  _check_edge_functions "$project_dir"
  _check_rls_policies "$project_dir"
  _check_storage "$project_dir"
  _check_security "$project_dir"
  _check_mcp_config "$project_dir"

  # Generate recommendations
  _generate_supabase_recommendations

  # Output JSON
  _output_supabase_json
}

_detect_supabase() {
  local dir="$1"

  ru_log_info "Detecting Supabase usage"

  # Check for supabase directory
  if [[ -d "$dir/supabase" ]]; then
    supabase_detected=true
    ru_log_info "Found supabase/ directory"
  fi

  # Check for Supabase SDK in package.json
  if [[ -f "$dir/package.json" ]]; then
    if grep -q '@supabase/supabase-js' "$dir/package.json" 2>/dev/null; then
      supabase_detected=true
      ru_log_info "Found @supabase/supabase-js in package.json"
    fi
  fi

  # Check for Supabase Python SDK
  if [[ -f "$dir/requirements.txt" ]]; then
    if grep -q '^supabase' "$dir/requirements.txt" 2>/dev/null; then
      supabase_detected=true
      ru_log_info "Found supabase in requirements.txt"
    fi
  fi

  # Check for environment variables
  local env_files
  env_files=$(find "$dir" -maxdepth 2 -type f \( -name ".env" -o -name ".env.*" \) 2>/dev/null || true)

  while IFS= read -r env_file; do
    [[ -z "$env_file" ]] && continue

    if grep -q 'SUPABASE_URL\|SUPABASE_ANON_KEY\|SUPABASE_SERVICE_ROLE_KEY' "$env_file" 2>/dev/null; then
      supabase_detected=true
      ru_log_info "Found Supabase environment variables in $(basename "$env_file")"

      # Security check: service_role key should not be exposed
      if grep -q 'SUPABASE_SERVICE_ROLE_KEY' "$env_file" 2>/dev/null; then
        if [[ "$(basename "$env_file")" != ".env.local" ]] && [[ "$(basename "$env_file")" != ".env" ]]; then
          security_issues+=("WARNING: SUPABASE_SERVICE_ROLE_KEY found in non-local env file")
        fi
      fi
    fi
  done <<< "$env_files"
}

_check_local_dev() {
  local dir="$1"

  if ! command -v supabase >/dev/null 2>&1; then
    return
  fi

  ru_log_info "Checking Supabase local development status"

  # Change to project directory for supabase commands
  (
    cd "$dir" || return

    # Check status
    local status_output
    if status_output=$(supabase status 2>&1); then
      local_dev_status="running"

      # Extract version
      if supabase --version >/dev/null 2>&1; then
        local_dev_version=$(supabase --version 2>&1 | head -n1 | awk '{print $NF}')
      fi

      ru_log_info "Supabase local dev running (version: $local_dev_version)"
    else
      if echo "$status_output" | grep -q "not running\|stopped"; then
        local_dev_status="stopped"
        ru_log_info "Supabase local dev not running"
      else
        local_dev_status="error"
        ru_log_warn "Error checking Supabase status"
      fi
    fi
  )
}

_analyze_migrations() {
  local dir="$1"
  local migrations_dir="$dir/supabase/migrations"

  if [[ ! -d "$migrations_dir" ]]; then
    ru_log_info "No migrations directory found"
    return
  fi

  ru_log_info "Analyzing database migrations"

  # Count migration files
  local migration_files
  migration_files=$(find "$migrations_dir" -type f -name "*.sql" 2>/dev/null | sort || true)
  migrations_count=$(echo "$migration_files" | grep -c . || echo "0")

  ru_log_info "Found $migrations_count migration files"

  # Analyze each migration
  local prev_timestamp=""
  while IFS= read -r migration_file; do
    [[ -z "$migration_file" ]] && continue

    local filename
    filename=$(basename "$migration_file")

    # Check naming convention (should start with timestamp)
    if [[ ! "$filename" =~ ^[0-9]{14}_ ]] && [[ ! "$filename" =~ ^[0-9]{8}_[0-9]{6}_ ]]; then
      security_issues+=("WARNING: Migration $filename does not follow timestamp naming convention")
    fi

    # Extract timestamp for sequence check
    local timestamp
    timestamp=$(echo "$filename" | grep -oE '^[0-9]+' || echo "")

    if [[ -n "$prev_timestamp" ]] && [[ -n "$timestamp" ]]; then
      if [[ "$timestamp" -le "$prev_timestamp" ]]; then
        security_issues+=("WARNING: Migration sequence issue - $filename timestamp <= previous")
      fi
    fi
    prev_timestamp="$timestamp"

    # Check for destructive operations
    local destructive_patterns=(
      "DROP TABLE"
      "DROP COLUMN"
      "TRUNCATE"
      "DELETE FROM.*WHERE"
    )

    for pattern in "${destructive_patterns[@]}"; do
      if grep -qi "$pattern" "$migration_file" 2>/dev/null; then
        destructive_migrations+=("$filename: $pattern")
        ru_log_warn "Destructive operation in $filename: $pattern"
      fi
    done

  done <<< "$migration_files"

  # Check for pending migrations (if CLI available)
  if command -v supabase >/dev/null 2>&1; then
    (
      cd "$dir" || return

      local migration_list
      if migration_list=$(supabase migration list 2>/dev/null); then
        # Parse for pending migrations (simplified)
        while IFS= read -r line; do
          if echo "$line" | grep -q "pending\|not applied"; then
            pending_migrations+=("$line")
          fi
        done <<< "$migration_list"
      fi
    )
  fi
}

_check_auth_config() {
  local dir="$1"
  local config_file="$dir/supabase/config.toml"

  if [[ ! -f "$config_file" ]]; then
    ru_log_info "No config.toml found"
    return
  fi

  ru_log_info "Checking authentication configuration"

  # Check for auth providers in config
  local auth_section
  if auth_section=$(sed -n '/\[auth\]/,/^\[/p' "$config_file" 2>/dev/null); then
    auth_config_valid=true

    # Extract enabled providers
    local providers
    providers=$(echo "$auth_section" | grep -E 'enable.*=.*true' | cut -d'=' -f1 | tr -d ' ' || true)

    while IFS= read -r provider; do
      [[ -z "$provider" ]] && continue
      auth_providers+=("$provider")
    done <<< "$providers"

    if [[ ${#auth_providers[@]} -gt 0 ]]; then
      ru_log_info "Auth providers enabled: ${auth_providers[*]}"
    fi
  fi

  # Check for redirect URLs
  if grep -q 'redirect_url' "$config_file" 2>/dev/null; then
    ru_log_info "Redirect URLs configured"
  else
    recommendations+=("Configure auth redirect URLs in config.toml")
  fi
}

_check_edge_functions() {
  local dir="$1"
  local functions_dir="$dir/supabase/functions"

  if [[ ! -d "$functions_dir" ]]; then
    ru_log_info "No edge functions directory found"
    return
  fi

  ru_log_info "Checking edge functions"

  # List function directories
  local function_dirs
  function_dirs=$(find "$functions_dir" -mindepth 1 -maxdepth 1 -type d 2>/dev/null || true)

  while IFS= read -r func_dir; do
    [[ -z "$func_dir" ]] && continue

    local func_name
    func_name=$(basename "$func_dir")

    # Check for index.ts or index.js
    if [[ -f "$func_dir/index.ts" ]] || [[ -f "$func_dir/index.js" ]]; then
      edge_functions+=("$func_name")
      ru_log_info "Found edge function: $func_name"

      # Check for Deno imports (edge functions use Deno)
      local index_file="$func_dir/index.ts"
      [[ ! -f "$index_file" ]] && index_file="$func_dir/index.js"

      if [[ -f "$index_file" ]]; then
        if ! grep -q 'Deno\|https://deno.land' "$index_file" 2>/dev/null; then
          recommendations+=("Edge function $func_name may be missing Deno-specific imports")
        fi
      fi
    else
      recommendations+=("Edge function $func_name missing index.ts/index.js")
    fi
  done <<< "$function_dirs"
}

_check_rls_policies() {
  local dir="$1"
  local migrations_dir="$dir/supabase/migrations"

  if [[ ! -d "$migrations_dir" ]]; then
    return
  fi

  ru_log_info "Checking Row Level Security (RLS) policies"

  # Scan all migrations for RLS configuration
  local all_migrations
  all_migrations=$(cat "$migrations_dir"/*.sql 2>/dev/null || true)

  # Find tables with RLS enabled
  local tables_with_rls
  tables_with_rls=$(echo "$all_migrations" | grep -i "ALTER TABLE.*ENABLE ROW LEVEL SECURITY" | grep -oE "TABLE [a-zA-Z_][a-zA-Z0-9_]*" | awk '{print $2}' || true)

  while IFS= read -r table; do
    [[ -z "$table" ]] && continue
    rls_enabled_tables+=("$table")
  done <<< "$tables_with_rls"

  # Find all CREATE TABLE statements and check which don't have RLS
  local all_tables
  all_tables=$(echo "$all_migrations" | grep -i "CREATE TABLE" | grep -oE "TABLE [a-zA-Z_][a-zA-Z0-9_]*" | awk '{print $2}' | sort -u || true)

  while IFS= read -r table; do
    [[ -z "$table" ]] && continue

    # Skip system tables
    if [[ "$table" =~ ^(auth|storage|realtime|supabase_functions)\. ]]; then
      continue
    fi

    # Check if table has RLS enabled
    local has_rls=false
    for rls_table in "${rls_enabled_tables[@]}"; do
      if [[ "$table" == "$rls_table" ]]; then
        has_rls=true
        break
      fi
    done

    if [[ "$has_rls" == false ]]; then
      rls_disabled_tables+=("$table")
      security_issues+=("WARNING: Table '$table' does not have RLS enabled")
    fi
  done <<< "$all_tables"

  if [[ ${#rls_enabled_tables[@]} -gt 0 ]]; then
    ru_log_info "Tables with RLS: ${#rls_enabled_tables[@]}"
  fi

  if [[ ${#rls_disabled_tables[@]} -gt 0 ]]; then
    ru_log_warn "Tables without RLS: ${#rls_disabled_tables[@]}"
  fi
}

_check_storage() {
  local dir="$1"
  local migrations_dir="$dir/supabase/migrations"

  if [[ ! -d "$migrations_dir" ]]; then
    return
  fi

  ru_log_info "Checking storage bucket configuration"

  # Scan migrations for storage bucket creation
  local all_migrations
  all_migrations=$(cat "$migrations_dir"/*.sql 2>/dev/null || true)

  # Find storage bucket insertions
  local buckets
  buckets=$(echo "$all_migrations" | grep -i "INSERT INTO storage.buckets" | grep -oE "VALUES.*\('([^']+)'" | cut -d"'" -f2 || true)

  while IFS= read -r bucket; do
    [[ -z "$bucket" ]] && continue
    storage_buckets+=("$bucket")
    ru_log_info "Found storage bucket: $bucket"
  done <<< "$buckets"

  # Check for public buckets
  local public_buckets
  public_buckets=$(echo "$all_migrations" | grep -i "public.*true" | grep -B2 "storage.buckets" || true)

  if [[ -n "$public_buckets" ]]; then
    security_issues+=("WARNING: Public storage buckets detected - verify access control")
  fi
}

_check_security() {
  local dir="$1"

  ru_log_info "Running security checks"

  # Check for service_role key exposure in client-side code
  local client_code_patterns=(
    "src/**/*.ts"
    "src/**/*.tsx"
    "src/**/*.js"
    "src/**/*.jsx"
  )

  for pattern in "${client_code_patterns[@]}"; do
    local files
    files=$(find "$dir" -path "*/$pattern" 2>/dev/null || true)

    while IFS= read -r file; do
      [[ -z "$file" ]] && continue

      if grep -q 'SUPABASE_SERVICE_ROLE_KEY\|service_role' "$file" 2>/dev/null; then
        security_issues+=("CRITICAL: service_role key usage detected in client code: $(basename "$file")")
        ru_log_error "Service role key in client code: $file"
      fi
    done <<< "$files"
  done

  # Check .gitignore for .env
  if [[ -f "$dir/.gitignore" ]]; then
    if ! grep -q '\.env' "$dir/.gitignore" 2>/dev/null; then
      security_issues+=("WARNING: .env not in .gitignore")
    fi
  fi

  # Check for proper auth helpers usage
  local has_auth_helpers=false

  if [[ -f "$dir/package.json" ]]; then
    if grep -q '@supabase/auth-helpers' "$dir/package.json" 2>/dev/null; then
      has_auth_helpers=true
      ru_log_info "Supabase auth helpers detected"
    fi
  fi

  if [[ "$has_auth_helpers" == false ]] && [[ "$supabase_detected" == true ]]; then
    recommendations+=("Consider using @supabase/auth-helpers for better auth integration")
  fi
}

_check_mcp_config() {
  local dir="$1"

  # Check for Supabase MCP in Claude settings
  local claude_config="$HOME/.claude/settings.json"

  if [[ -f "$claude_config" ]]; then
    if grep -q '"supabase"' "$claude_config" 2>/dev/null; then
      mcp_configured=true
      ru_log_info "Supabase MCP server configured"
    fi
  fi

  # Check project-level .claude directory
  if [[ -f "$dir/.claude/settings.json" ]]; then
    if grep -q '"supabase"' "$dir/.claude/settings.json" 2>/dev/null; then
      mcp_configured=true
      ru_log_info "Project-level Supabase MCP configured"
    fi
  fi
}

_generate_supabase_recommendations() {
  if [[ "$supabase_detected" == false ]]; then
    return
  fi

  if [[ ${#security_issues[@]} -gt 0 ]]; then
    recommendations+=("URGENT: Address ${#security_issues[@]} security issues")
  fi

  if [[ ${#rls_disabled_tables[@]} -gt 0 ]]; then
    recommendations+=("Enable RLS on ${#rls_disabled_tables[@]} tables for data security")
  fi

  if [[ ${#pending_migrations[@]} -gt 0 ]]; then
    recommendations+=("Apply ${#pending_migrations[@]} pending migrations")
  fi

  if [[ "$local_dev_status" == "stopped" ]]; then
    recommendations+=("Start local dev environment with 'supabase start'")
  fi

  if [[ ${#edge_functions[@]} -eq 0 ]] && [[ "$supabase_detected" == true ]]; then
    recommendations+=("Consider using Supabase Edge Functions for serverless backend logic")
  fi

  if [[ "$mcp_configured" == false ]]; then
    recommendations+=("Install Supabase MCP server for enhanced Claude integration")
  fi

  if [[ "$local_dev_status" == "running" ]]; then
    if ! command -v supabase >/dev/null 2>&1; then
      :
    else
      # Check if db lint is available
      if supabase db lint --help >/dev/null 2>&1; then
        recommendations+=("Run 'supabase db lint' to check database schema quality")
      fi
    fi
  fi
}

_output_supabase_json() {
  jq -n \
    --argjson supabase_detected "$supabase_detected" \
    --arg local_dev_status "$local_dev_status" \
    --arg local_dev_version "$local_dev_version" \
    --argjson migrations_count "$migrations_count" \
    --argjson pending_migrations "$(printf '%s\n' "${pending_migrations[@]}" | jq -R . | jq -s .)" \
    --argjson destructive_migrations "$(printf '%s\n' "${destructive_migrations[@]}" | jq -R . | jq -s .)" \
    --argjson auth_providers "$(printf '%s\n' "${auth_providers[@]}" | jq -R . | jq -s .)" \
    --argjson auth_config_valid "$auth_config_valid" \
    --argjson edge_functions "$(printf '%s\n' "${edge_functions[@]}" | jq -R . | jq -s .)" \
    --argjson rls_enabled_tables "$(printf '%s\n' "${rls_enabled_tables[@]}" | jq -R . | jq -s .)" \
    --argjson rls_disabled_tables "$(printf '%s\n' "${rls_disabled_tables[@]}" | jq -R . | jq -s .)" \
    --argjson security_issues "$(printf '%s\n' "${security_issues[@]}" | jq -R . | jq -s .)" \
    --argjson storage_buckets "$(printf '%s\n' "${storage_buckets[@]}" | jq -R . | jq -s .)" \
    --argjson mcp_configured "$mcp_configured" \
    --argjson recommendations "$(printf '%s\n' "${recommendations[@]}" | jq -R . | jq -s .)" \
    '{
      supabase_detected: $supabase_detected,
      local_dev: {
        status: $local_dev_status,
        version: $local_dev_version
      },
      migrations: {
        count: $migrations_count,
        pending: $pending_migrations,
        destructive: $destructive_migrations
      },
      auth: {
        providers: $auth_providers,
        config_valid: $auth_config_valid
      },
      edge_functions: $edge_functions,
      rls_status: {
        enabled_tables: $rls_enabled_tables,
        disabled_tables: $rls_disabled_tables
      },
      security_issues: $security_issues,
      storage: {
        buckets: $storage_buckets
      },
      mcp_configured: $mcp_configured,
      recommendations: $recommendations
    }'
}

# Only execute if run directly (not sourced)
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  skill_run "$@"
fi
