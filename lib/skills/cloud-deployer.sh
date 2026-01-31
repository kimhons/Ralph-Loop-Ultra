#!/usr/bin/env bash
set -euo pipefail

# Cloud Deployment Skill
# Multi-cloud deployment readiness checker (Vercel, Render, AWS, Azure, Netlify, Fly.io, Railway)

skill_name() {
  echo "cloud-deployer"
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

  # Optional CLIs
  for cli in vercel render aws az netlify flyctl; do
    if ! command -v "$cli" >/dev/null 2>&1; then
      ru_log_info "Optional CLI not found: $cli (some checks will be skipped)"
    fi
  done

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

  ru_log_info "Analyzing cloud deployment configuration in $project_dir"

  # Initialize result structures
  local platforms_detected=()
  local platform_details_file="/tmp/platform_details_$$.json"
  echo "{}" > "$platform_details_file"
  local missing_configs=()
  local security_warnings=()
  local mcp_servers_configured=()
  local recommendations=()

  # Detect deployment platforms
  _detect_platforms "$project_dir"

  # Check each detected platform
  for platform in "${platforms_detected[@]}"; do
    case "$platform" in
      vercel)
        _check_vercel "$project_dir"
        ;;
      render)
        _check_render "$project_dir"
        ;;
      aws)
        _check_aws "$project_dir"
        ;;
      azure)
        _check_azure "$project_dir"
        ;;
      netlify)
        _check_netlify "$project_dir"
        ;;
      fly)
        _check_fly "$project_dir"
        ;;
      railway)
        _check_railway "$project_dir"
        ;;
    esac
  done

  # Check MCP configuration
  _check_mcp_servers

  # Generate recommendations
  _generate_deployment_recommendations

  # Output JSON
  _output_deployment_json
}

_detect_platforms() {
  local dir="$1"

  ru_log_info "Detecting deployment platforms"

  # Vercel
  if [[ -f "$dir/vercel.json" ]] || [[ -d "$dir/.vercel" ]]; then
    platforms_detected+=("vercel")
    ru_log_info "Detected: Vercel"
  fi

  # Render
  if [[ -f "$dir/render.yaml" ]] || [[ -f "$dir/render.yml" ]]; then
    platforms_detected+=("render")
    ru_log_info "Detected: Render"
  fi

  # AWS
  if [[ -d "$dir/.aws" ]] || [[ -f "$dir/samconfig.toml" ]] || [[ -f "$dir/serverless.yml" ]] \
     || [[ -f "$dir/cdk.json" ]] || [[ -f "$dir/appspec.yml" ]]; then
    platforms_detected+=("aws")
    ru_log_info "Detected: AWS"
  fi

  # Azure
  if [[ -d "$dir/.azure" ]] || [[ -f "$dir/azure-pipelines.yml" ]] || [[ -f "$dir/host.json" ]] \
     || find "$dir" -maxdepth 2 -name "*.bicep" 2>/dev/null | grep -q .; then
    platforms_detected+=("azure")
    ru_log_info "Detected: Azure"
  fi

  # Netlify
  if [[ -f "$dir/netlify.toml" ]] || [[ -d "$dir/.netlify" ]]; then
    platforms_detected+=("netlify")
    ru_log_info "Detected: Netlify"
  fi

  # Fly.io
  if [[ -f "$dir/fly.toml" ]]; then
    platforms_detected+=("fly")
    ru_log_info "Detected: Fly.io"
  fi

  # Railway
  if [[ -f "$dir/railway.json" ]] || [[ -f "$dir/railway.toml" ]]; then
    platforms_detected+=("railway")
    ru_log_info "Detected: Railway"
  fi

  if [[ ${#platforms_detected[@]} -eq 0 ]]; then
    ru_log_warn "No deployment platform configurations detected"
  fi
}

_check_vercel() {
  local dir="$1"
  local auth_status="unknown"
  local config_valid=false
  local build_ready=false
  local env_vars_set=false
  local recent_deployments=()

  ru_log_info "Checking Vercel configuration"

  # Check vercel.json
  if [[ -f "$dir/vercel.json" ]]; then
    config_valid=true

    # Validate JSON
    if ! jq empty "$dir/vercel.json" 2>/dev/null; then
      config_valid=false
      missing_configs+=("vercel.json is invalid JSON")
    else
      # Check for build configuration
      if jq -e '.buildCommand // .builds' "$dir/vercel.json" >/dev/null 2>&1; then
        build_ready=true
      fi

      # Check for environment variables
      if jq -e '.env' "$dir/vercel.json" >/dev/null 2>&1; then
        env_vars_set=true
      fi
    fi
  else
    missing_configs+=("vercel.json not found")
  fi

  # Check CLI authentication
  if command -v vercel >/dev/null 2>&1; then
    if vercel whoami >/dev/null 2>&1; then
      auth_status="authenticated"
      ru_log_info "Vercel CLI authenticated"

      # List recent deployments
      local deployments_json
      if deployments_json=$(vercel ls --json 2>/dev/null); then
        local count
        count=$(echo "$deployments_json" | jq '. | length' 2>/dev/null || echo "0")
        recent_deployments+=("$count recent deployments")
      fi
    else
      auth_status="not_authenticated"
      recommendations+=("Run 'vercel login' to authenticate")
    fi
  else
    auth_status="cli_not_installed"
  fi

  # Check for .vercel project linking
  if [[ -f "$dir/.vercel/project.json" ]]; then
    env_vars_set=true
    ru_log_info "Vercel project linked"
  fi

  # Store platform details
  local vercel_details
  vercel_details=$(jq -n \
    --arg auth "$auth_status" \
    --argjson config "$config_valid" \
    --argjson build "$build_ready" \
    --argjson env "$env_vars_set" \
    --argjson deployments "$(printf '%s\n' "${recent_deployments[@]}" | jq -R . | jq -s .)" \
    '{
      auth_status: $auth,
      config_valid: $config,
      build_ready: $build,
      env_vars_set: $env,
      recent_deployments: $deployments
    }')
  jq --argjson details "$vercel_details" '.vercel = $details' "$platform_details_file" > "${platform_details_file}.tmp" && mv "${platform_details_file}.tmp" "$platform_details_file"
}

_check_render() {
  local dir="$1"
  local auth_status="unknown"
  local config_valid=false
  local build_ready=false
  local env_vars_set=false

  ru_log_info "Checking Render configuration"

  # Check render.yaml
  if [[ -f "$dir/render.yaml" ]]; then
    config_valid=true

    # Basic YAML validation (check if it can be parsed)
    if command -v python3 >/dev/null 2>&1; then
      if ! python3 -c "import yaml; yaml.safe_load(open('$dir/render.yaml'))" 2>/dev/null; then
        config_valid=false
        missing_configs+=("render.yaml is invalid YAML")
      else
        build_ready=true
      fi
    fi
  elif [[ -f "$dir/render.yml" ]]; then
    config_valid=true
    build_ready=true
  else
    missing_configs+=("render.yaml not found")
  fi

  # Check CLI authentication
  if command -v render >/dev/null 2>&1; then
    if render services list >/dev/null 2>&1; then
      auth_status="authenticated"
      ru_log_info "Render CLI authenticated"
    else
      auth_status="not_authenticated"
      recommendations+=("Run 'render login' to authenticate")
    fi
  else
    auth_status="cli_not_installed"
  fi

  local render_details
  render_details=$(jq -n \
    --arg auth "$auth_status" \
    --argjson config "$config_valid" \
    --argjson build "$build_ready" \
    --argjson env "$env_vars_set" \
    '{
      auth_status: $auth,
      config_valid: $config,
      build_ready: $build,
      env_vars_set: $env
    }')
  jq --argjson details "$render_details" '.render = $details' "$platform_details_file" > "${platform_details_file}.tmp" && mv "${platform_details_file}.tmp" "$platform_details_file"
}

_check_aws() {
  local dir="$1"
  local auth_status="unknown"
  local config_valid=false
  local build_ready=false
  local region=""
  local deployment_type="unknown"

  ru_log_info "Checking AWS configuration"

  # Detect deployment type
  if [[ -f "$dir/samconfig.toml" ]]; then
    deployment_type="SAM (Serverless Application Model)"
    config_valid=true
    build_ready=true
  elif [[ -f "$dir/serverless.yml" ]]; then
    deployment_type="Serverless Framework"
    config_valid=true
    build_ready=true
  elif [[ -f "$dir/cdk.json" ]]; then
    deployment_type="CDK (Cloud Development Kit)"
    config_valid=true
  elif [[ -f "$dir/appspec.yml" ]]; then
    deployment_type="CodeDeploy"
    config_valid=true
  fi

  # Check AWS CLI authentication
  if command -v aws >/dev/null 2>&1; then
    if aws sts get-caller-identity >/dev/null 2>&1; then
      auth_status="authenticated"

      # Get default region
      region=$(aws configure get region 2>/dev/null || echo "not_set")
      ru_log_info "AWS CLI authenticated (region: $region)"

      if [[ "$region" == "not_set" ]]; then
        security_warnings+=("AWS region not configured")
      fi
    else
      auth_status="not_authenticated"
      recommendations+=("Run 'aws configure' to set up AWS credentials")
    fi
  else
    auth_status="cli_not_installed"
  fi

  local aws_details
  aws_details=$(jq -n \
    --arg auth "$auth_status" \
    --argjson config "$config_valid" \
    --argjson build "$build_ready" \
    --arg deployment_type "$deployment_type" \
    --arg region "$region" \
    '{
      auth_status: $auth,
      config_valid: $config,
      build_ready: $build,
      deployment_type: $deployment_type,
      region: $region
    }')
  jq --argjson details "$aws_details" '.aws = $details' "$platform_details_file" > "${platform_details_file}.tmp" && mv "${platform_details_file}.tmp" "$platform_details_file"
}

_check_azure() {
  local dir="$1"
  local auth_status="unknown"
  local config_valid=false
  local build_ready=false
  local resource_group=""

  ru_log_info "Checking Azure configuration"

  # Detect Azure configuration
  if [[ -f "$dir/azure-pipelines.yml" ]]; then
    config_valid=true
    build_ready=true
  fi

  if [[ -f "$dir/host.json" ]]; then
    config_valid=true
    build_ready=true
    ru_log_info "Azure Functions detected"
  fi

  if find "$dir" -maxdepth 2 -name "*.bicep" 2>/dev/null | grep -q .; then
    config_valid=true
    ru_log_info "Azure Bicep templates detected"
  fi

  # Check Azure CLI authentication
  if command -v az >/dev/null 2>&1; then
    if az account show >/dev/null 2>&1; then
      auth_status="authenticated"

      # Get default resource group
      resource_group=$(az configure --list-defaults 2>/dev/null | grep group | cut -d'=' -f2 | tr -d ' ' || echo "not_set")
      ru_log_info "Azure CLI authenticated"
    else
      auth_status="not_authenticated"
      recommendations+=("Run 'az login' to authenticate with Azure")
    fi
  else
    auth_status="cli_not_installed"
  fi

  local azure_details
  azure_details=$(jq -n \
    --arg auth "$auth_status" \
    --argjson config "$config_valid" \
    --argjson build "$build_ready" \
    --arg resource_group "$resource_group" \
    '{
      auth_status: $auth,
      config_valid: $config,
      build_ready: $build,
      resource_group: $resource_group
    }')
  jq --argjson details "$azure_details" '.azure = $details' "$platform_details_file" > "${platform_details_file}.tmp" && mv "${platform_details_file}.tmp" "$platform_details_file"
}

_check_netlify() {
  local dir="$1"
  local auth_status="unknown"
  local config_valid=false
  local build_ready=false

  ru_log_info "Checking Netlify configuration"

  if [[ -f "$dir/netlify.toml" ]]; then
    config_valid=true

    # Check for build command
    if grep -q '\[build\]' "$dir/netlify.toml" 2>/dev/null; then
      build_ready=true
    fi
  else
    missing_configs+=("netlify.toml not found")
  fi

  # Check CLI
  if command -v netlify >/dev/null 2>&1; then
    if netlify status >/dev/null 2>&1; then
      auth_status="authenticated"
      ru_log_info "Netlify CLI authenticated"
    else
      auth_status="not_authenticated"
      recommendations+=("Run 'netlify login' to authenticate")
    fi
  else
    auth_status="cli_not_installed"
  fi

  local netlify_details
  netlify_details=$(jq -n \
    --arg auth "$auth_status" \
    --argjson config "$config_valid" \
    --argjson build "$build_ready" \
    '{
      auth_status: $auth,
      config_valid: $config,
      build_ready: $build
    }')
  jq --argjson details "$netlify_details" '.netlify = $details' "$platform_details_file" > "${platform_details_file}.tmp" && mv "${platform_details_file}.tmp" "$platform_details_file"
}

_check_fly() {
  local dir="$1"
  local auth_status="unknown"
  local config_valid=false
  local app_name=""

  ru_log_info "Checking Fly.io configuration"

  if [[ -f "$dir/fly.toml" ]]; then
    config_valid=true

    # Extract app name
    app_name=$(grep '^app = ' "$dir/fly.toml" 2>/dev/null | cut -d'"' -f2 || echo "unknown")
    ru_log_info "Fly.io app: $app_name"
  else
    missing_configs+=("fly.toml not found")
  fi

  # Check CLI
  if command -v flyctl >/dev/null 2>&1; then
    if flyctl auth whoami >/dev/null 2>&1; then
      auth_status="authenticated"
      ru_log_info "Fly.io CLI authenticated"
    else
      auth_status="not_authenticated"
      recommendations+=("Run 'flyctl auth login' to authenticate")
    fi
  else
    auth_status="cli_not_installed"
  fi

  local fly_details
  fly_details=$(jq -n \
    --arg auth "$auth_status" \
    --argjson config "$config_valid" \
    --arg app_name "$app_name" \
    '{
      auth_status: $auth,
      config_valid: $config,
      app_name: $app_name
    }')
  jq --argjson details "$fly_details" '.fly = $details' "$platform_details_file" > "${platform_details_file}.tmp" && mv "${platform_details_file}.tmp" "$platform_details_file"
}

_check_railway() {
  local dir="$1"
  local config_valid=false

  ru_log_info "Checking Railway configuration"

  if [[ -f "$dir/railway.json" ]] || [[ -f "$dir/railway.toml" ]]; then
    config_valid=true
  else
    missing_configs+=("railway.json or railway.toml not found")
  fi

  local railway_details
  railway_details=$(jq -n \
    --argjson config "$config_valid" \
    '{
      config_valid: $config
    }')
  jq --argjson details "$railway_details" '.railway = $details' "$platform_details_file" > "${platform_details_file}.tmp" && mv "${platform_details_file}.tmp" "$platform_details_file"
}

_check_mcp_servers() {
  local claude_config="$HOME/.claude/settings.json"

  if [[ ! -f "$claude_config" ]]; then
    return
  fi

  # Check for Vercel MCP
  if grep -q '"vercel"' "$claude_config" 2>/dev/null; then
    mcp_servers_configured+=("vercel")
  fi

  # Check for AWS MCP
  if grep -q '"aws"' "$claude_config" 2>/dev/null; then
    mcp_servers_configured+=("aws")
  fi
}

_generate_deployment_recommendations() {
  if [[ ${#platforms_detected[@]} -eq 0 ]]; then
    recommendations+=("No deployment platform detected - consider adding vercel.json or similar")
    return
  fi

  if [[ ${#missing_configs[@]} -gt 0 ]]; then
    recommendations+=("Review ${#missing_configs[@]} missing or invalid configuration files")
  fi

  if [[ ${#security_warnings[@]} -gt 0 ]]; then
    recommendations+=("Address ${#security_warnings[@]} security warnings")
  fi

  # Platform-specific recommendations
  for platform in "${platforms_detected[@]}"; do
    case "$platform" in
      vercel)
        if [[ ! -f ".vercelignore" ]]; then
          recommendations+=("Consider adding .vercelignore to exclude unnecessary files")
        fi
        ;;
      aws)
        if [[ ${#security_warnings[@]} -eq 0 ]]; then
          recommendations+=("Review IAM permissions for least privilege access")
        fi
        ;;
      netlify)
        if [[ ! -f "_redirects" ]] && [[ ! -f "netlify.toml" ]]; then
          recommendations+=("Consider adding redirects configuration for SPA routing")
        fi
        ;;
    esac
  done
}

_output_deployment_json() {
  # Read platform_details from temp file
  local platform_details_json
  platform_details_json=$(cat "$platform_details_file" 2>/dev/null || echo "{}")

  jq -n \
    --argjson platforms "$(printf '%s\n' "${platforms_detected[@]}" | jq -R . | jq -s .)" \
    --argjson platform_details "$platform_details_json" \
    --argjson missing_configs "$(printf '%s\n' "${missing_configs[@]}" | jq -R . | jq -s .)" \
    --argjson security_warnings "$(printf '%s\n' "${security_warnings[@]}" | jq -R . | jq -s .)" \
    --argjson mcp_servers "$(printf '%s\n' "${mcp_servers_configured[@]}" | jq -R . | jq -s .)" \
    --argjson recommendations "$(printf '%s\n' "${recommendations[@]}" | jq -R . | jq -s .)" \
    '{
      platforms_detected: $platforms,
      platform_details: $platform_details,
      missing_configs: $missing_configs,
      security_warnings: $security_warnings,
      mcp_servers: $mcp_servers,
      recommendations: $recommendations
    }'

  # Clean up temp file
  rm -f "$platform_details_file"
}

# Only execute if run directly (not sourced)
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  skill_run "$@"
fi
