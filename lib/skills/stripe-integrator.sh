#!/usr/bin/env bash
set -euo pipefail

# Stripe Integration Skill
# Detects Stripe usage, validates security, checks configuration

skill_name() {
  echo "stripe-integrator"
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

  # Optional: stripe CLI
  if ! command -v stripe >/dev/null 2>&1; then
    ru_log_info "Optional stripe CLI not found (some checks will be skipped)"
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

  ru_log_info "Analyzing Stripe integration in $project_dir"

  # Initialize result variables
  local stripe_detected=false
  local sdk_language=""
  local sdk_version=""
  local package_files=()
  local env_files=()
  local security_issues=()
  local webhook_endpoints=()
  local api_status="unknown"
  local test_mode=true
  local stripe_cli_available=false
  local recent_events=()
  local mcp_configured=false
  local recommendations=()

  # Check if stripe CLI is available
  if command -v stripe >/dev/null 2>&1; then
    stripe_cli_available=true
    ru_log_info "Stripe CLI detected"
  fi

  # Detect Stripe in package managers
  _detect_stripe_packages "$project_dir"

  # Detect Stripe in environment files
  _detect_stripe_env "$project_dir"

  # Scan source code for Stripe patterns
  _scan_stripe_patterns "$project_dir"

  # If Stripe CLI available, get live data
  if [[ "$stripe_cli_available" == true ]]; then
    _check_stripe_cli_status
    _list_stripe_events
    _list_webhook_endpoints
  fi

  # Check MCP configuration
  _check_mcp_config "$project_dir"

  # Generate recommendations
  _generate_recommendations

  # Build final JSON output
  _output_json
}

_detect_stripe_packages() {
  local dir="$1"

  # Check package.json (JavaScript/TypeScript)
  if [[ -f "$dir/package.json" ]]; then
    if grep -q '"stripe"' "$dir/package.json" 2>/dev/null; then
      stripe_detected=true
      sdk_language="javascript"

      # Extract version
      local version
      version=$(jq -r '.dependencies.stripe // .devDependencies.stripe // "unknown"' "$dir/package.json" 2>/dev/null || echo "unknown")
      sdk_version="$version"
      package_files+=("package.json")

      ru_log_info "Detected Stripe JavaScript SDK version: $sdk_version"
    fi
  fi

  # Check requirements.txt (Python)
  if [[ -f "$dir/requirements.txt" ]]; then
    if grep -q '^stripe' "$dir/requirements.txt" 2>/dev/null; then
      stripe_detected=true
      sdk_language="python"

      local version
      version=$(grep '^stripe' "$dir/requirements.txt" | cut -d'=' -f3 || echo "unknown")
      sdk_version="$version"
      package_files+=("requirements.txt")

      ru_log_info "Detected Stripe Python SDK"
    fi
  fi

  # Check Pipfile (Python)
  if [[ -f "$dir/Pipfile" ]]; then
    if grep -q 'stripe' "$dir/Pipfile" 2>/dev/null; then
      stripe_detected=true
      sdk_language="python"
      package_files+=("Pipfile")

      ru_log_info "Detected Stripe in Pipfile"
    fi
  fi

  # Check go.mod (Go)
  if [[ -f "$dir/go.mod" ]]; then
    if grep -q 'github.com/stripe/stripe-go' "$dir/go.mod" 2>/dev/null; then
      stripe_detected=true
      sdk_language="go"

      local version
      version=$(grep 'github.com/stripe/stripe-go' "$dir/go.mod" | awk '{print $2}' || echo "unknown")
      sdk_version="$version"
      package_files+=("go.mod")

      ru_log_info "Detected Stripe Go SDK version: $sdk_version"
    fi
  fi

  # Check Gemfile (Ruby)
  if [[ -f "$dir/Gemfile" ]]; then
    if grep -q "gem 'stripe'" "$dir/Gemfile" 2>/dev/null; then
      stripe_detected=true
      sdk_language="ruby"
      package_files+=("Gemfile")

      ru_log_info "Detected Stripe Ruby SDK"
    fi
  fi

  # Check composer.json (PHP)
  if [[ -f "$dir/composer.json" ]]; then
    if grep -q '"stripe/stripe-php"' "$dir/composer.json" 2>/dev/null; then
      stripe_detected=true
      sdk_language="php"
      package_files+=("composer.json")

      ru_log_info "Detected Stripe PHP SDK"
    fi
  fi
}

_detect_stripe_env() {
  local dir="$1"

  # Find all .env files
  local env_file_list
  env_file_list=$(find "$dir" -maxdepth 3 -type f \( -name ".env" -o -name ".env.*" \) 2>/dev/null || true)

  while IFS= read -r env_file; do
    [[ -z "$env_file" ]] && continue

    if grep -q 'STRIPE_' "$env_file" 2>/dev/null; then
      stripe_detected=true
      env_files+=("$(basename "$env_file")")

      # Check which mode
      if grep -q 'STRIPE_SECRET_KEY.*sk_live' "$env_file" 2>/dev/null; then
        test_mode=false
        ru_log_warn "Live mode Stripe keys detected in $env_file"
      fi

      ru_log_info "Found Stripe configuration in $env_file"
    fi
  done <<< "$env_file_list"
}

_scan_stripe_patterns() {
  local dir="$1"

  # Security scan: Look for hardcoded Stripe keys
  local key_patterns=(
    "sk_live_[a-zA-Z0-9]{24,}"
    "sk_test_[a-zA-Z0-9]{24,}"
    "pk_live_[a-zA-Z0-9]{24,}"
    "pk_test_[a-zA-Z0-9]{24,}"
    "rk_live_[a-zA-Z0-9]{24,}"
    "rk_test_[a-zA-Z0-9]{24,}"
  )

  for pattern in "${key_patterns[@]}"; do
    local matches
    matches=$(grep -r -E "$pattern" "$dir" \
      --exclude-dir=node_modules \
      --exclude-dir=.git \
      --exclude-dir=dist \
      --exclude-dir=build \
      --exclude-dir=vendor \
      --exclude="*.log" \
      --exclude="*.md" \
      2>/dev/null || true)

    if [[ -n "$matches" ]]; then
      local key_type
      if [[ "$pattern" == *"live"* ]]; then
        key_type="CRITICAL: Live Stripe key hardcoded in source code"
      else
        key_type="WARNING: Test Stripe key hardcoded in source code"
      fi

      security_issues+=("$key_type")
      ru_log_error "$key_type"
    fi
  done

  # Check .gitignore for .env
  if [[ -f "$dir/.gitignore" ]]; then
    if ! grep -q '\.env' "$dir/.gitignore" 2>/dev/null; then
      security_issues+=("WARNING: .env not in .gitignore")
      ru_log_warn ".env files not properly ignored in version control"
    fi
  fi

  # Check for webhook signature verification
  if [[ "$stripe_detected" == true ]]; then
    local webhook_verification=false

    # Language-specific patterns
    case "$sdk_language" in
      javascript)
        if grep -r "stripe.webhooks.constructEvent\|stripe.webhooks.signature.verify" "$dir" \
          --exclude-dir=node_modules --exclude-dir=.git 2>/dev/null | grep -q .; then
          webhook_verification=true
        fi
        ;;
      python)
        if grep -r "stripe.Webhook.construct_event\|stripe.WebhookSignature.verify" "$dir" \
          --exclude-dir=venv --exclude-dir=.git 2>/dev/null | grep -q .; then
          webhook_verification=true
        fi
        ;;
      go)
        if grep -r "webhook.ConstructEvent" "$dir" \
          --exclude-dir=vendor --exclude-dir=.git 2>/dev/null | grep -q .; then
          webhook_verification=true
        fi
        ;;
    esac

    if [[ "$webhook_verification" == false ]]; then
      security_issues+=("WARNING: No webhook signature verification detected")
      ru_log_warn "Webhook signature verification not found in code"
    fi
  fi
}

_check_stripe_cli_status() {
  ru_log_info "Checking Stripe CLI status"

  # Check authentication
  if stripe --version >/dev/null 2>&1; then
    local status_output
    if status_output=$(stripe status 2>&1); then
      api_status="connected"
      ru_log_info "Stripe CLI authenticated successfully"
    else
      api_status="not_authenticated"
      ru_log_warn "Stripe CLI not authenticated"
    fi
  fi
}

_list_stripe_events() {
  if [[ "$api_status" != "connected" ]]; then
    return
  fi

  ru_log_info "Fetching recent Stripe events"

  local events_json
  if events_json=$(stripe events list --limit 5 2>/dev/null); then
    # Parse events (simplified - just capture that we got them)
    recent_events+=("events_retrieved")
    ru_log_info "Retrieved recent Stripe events"
  else
    ru_log_warn "Failed to retrieve Stripe events"
  fi
}

_list_webhook_endpoints() {
  if [[ "$api_status" != "connected" ]]; then
    return
  fi

  ru_log_info "Fetching webhook endpoints"

  local webhooks_json
  if webhooks_json=$(stripe webhook_endpoints list 2>/dev/null); then
    # Parse webhook endpoints
    local count
    count=$(echo "$webhooks_json" | jq '.data | length' 2>/dev/null || echo "0")

    if [[ "$count" -gt 0 ]]; then
      webhook_endpoints+=("$count endpoints configured")
      ru_log_info "Found $count webhook endpoints"
    fi
  else
    ru_log_warn "Failed to retrieve webhook endpoints"
  fi
}

_check_mcp_config() {
  local dir="$1"

  # Check for Stripe MCP in Claude settings
  local claude_config="$HOME/.claude/settings.json"

  if [[ -f "$claude_config" ]]; then
    if grep -q '"stripe"' "$claude_config" 2>/dev/null; then
      mcp_configured=true
      ru_log_info "Stripe MCP server configured"
    fi
  fi

  # Also check project-level .claude directory
  if [[ -f "$dir/.claude/settings.json" ]]; then
    if grep -q '"stripe"' "$dir/.claude/settings.json" 2>/dev/null; then
      mcp_configured=true
      ru_log_info "Project-level Stripe MCP configured"
    fi
  fi
}

_generate_recommendations() {
  if [[ "$stripe_detected" == false ]]; then
    recommendations+=("No Stripe integration detected")
    return
  fi

  if [[ ${#security_issues[@]} -gt 0 ]]; then
    recommendations+=("URGENT: Address ${#security_issues[@]} security issues")
  fi

  if [[ "$api_status" == "not_authenticated" ]]; then
    recommendations+=("Run 'stripe login' to authenticate Stripe CLI")
  fi

  if [[ ${#webhook_endpoints[@]} -eq 0 ]] && [[ "$stripe_detected" == true ]]; then
    recommendations+=("Consider setting up webhook endpoints for real-time events")
  fi

  if [[ "$mcp_configured" == false ]]; then
    recommendations+=("Install Stripe MCP server for enhanced Claude integration")
  fi

  if [[ "$test_mode" == false ]]; then
    recommendations+=("CAUTION: Live mode keys detected - ensure proper security measures")
  fi

  # Check for idempotency key usage
  local has_idempotency=false
  if grep -r "idempotencyKey\|idempotency_key" "$project_dir" \
    --exclude-dir=node_modules --exclude-dir=.git 2>/dev/null | grep -q .; then
    has_idempotency=true
  fi

  if [[ "$has_idempotency" == false ]]; then
    recommendations+=("Consider implementing idempotency keys for payment operations")
  fi
}

_output_json() {
  jq -n \
    --argjson stripe_detected "$stripe_detected" \
    --arg sdk_language "$sdk_language" \
    --arg sdk_version "$sdk_version" \
    --argjson package_files "$(printf '%s\n' "${package_files[@]}" | jq -R . | jq -s .)" \
    --argjson env_files "$(printf '%s\n' "${env_files[@]}" | jq -R . | jq -s .)" \
    --argjson security_issues "$(printf '%s\n' "${security_issues[@]}" | jq -R . | jq -s .)" \
    --argjson webhook_endpoints "$(printf '%s\n' "${webhook_endpoints[@]}" | jq -R . | jq -s .)" \
    --arg api_status "$api_status" \
    --argjson test_mode "$test_mode" \
    --argjson stripe_cli_available "$stripe_cli_available" \
    --argjson mcp_configured "$mcp_configured" \
    --argjson recommendations "$(printf '%s\n' "${recommendations[@]}" | jq -R . | jq -s .)" \
    '{
      stripe_detected: $stripe_detected,
      sdk_info: {
        language: $sdk_language,
        version: $sdk_version,
        package_files: $package_files
      },
      environment: {
        env_files: $env_files,
        test_mode: $test_mode
      },
      security_issues: $security_issues,
      webhook_config: {
        endpoints: $webhook_endpoints
      },
      api_status: $api_status,
      integration_health: {
        stripe_cli_available: $stripe_cli_available,
        security_issues_count: ($security_issues | length)
      },
      mcp_configured: $mcp_configured,
      recommendations: $recommendations
    }'
}

# Only execute if run directly (not sourced)
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  skill_run "$@"
fi
