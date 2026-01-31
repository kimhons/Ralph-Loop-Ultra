#!/usr/bin/env bash
set -euo pipefail

# dependency-updater.sh
# Automated dependency updates, vulnerability scanning, license auditing

skill_name() {
  echo "dependency-updater"
}

skill_version() {
  echo "1.0.0"
}

skill_check_deps() {
  local missing=()

  command -v jq >/dev/null 2>&1 || missing+=("jq")

  if [[ ${#missing[@]} -gt 0 ]]; then
    echo "Missing required dependencies: ${missing[*]}"
    return 1
  fi

  # Optional dependencies
  if ! command -v npm >/dev/null 2>&1; then
    ru_log_info "Optional: npm not found (needed for Node.js dependency analysis)"
  fi

  if ! command -v pip >/dev/null 2>&1 && ! command -v pip3 >/dev/null 2>&1; then
    ru_log_info "Optional: pip not found (needed for Python dependency analysis)"
  fi

  if ! command -v cargo >/dev/null 2>&1; then
    ru_log_info "Optional: cargo not found (needed for Rust dependency analysis)"
  fi

  return 0
}

skill_run() {
  local project_dir="${1:-.}"
  local config_json_path="${2:-}"

  ru_log_info "Starting dependency analysis in: $project_dir"

  cd "$project_dir" || {
    ru_log_error "Cannot access project directory: $project_dir"
    jq -n '{error: "invalid_project_dir"}'
    return 1
  }

  # Initialize result variables
  local package_manager="unknown"
  local total_direct_deps=0
  local total_transitive_deps=0
  local -a patch_updates=()
  local -a minor_updates=()
  local -a major_updates=()
  local vuln_critical=0
  local vuln_high=0
  local vuln_medium=0
  local vuln_low=0
  local -a vuln_findings=()
  local license_permissive=0
  local license_copyleft=0
  local license_unknown=0
  local -a license_flagged=()
  local -a deprecated_packages=()
  local -a stale_packages=()
  local -a duplicate_packages=()
  local automation_configured=false
  local -a update_commands=()
  local -a recommendations=()

  # Detect package manager
  ru_log_info "Detecting package manager..."

  if [[ -f "package-lock.json" ]]; then
    package_manager="npm"
    ru_log_info "Detected npm (package-lock.json)"
  elif [[ -f "yarn.lock" ]]; then
    package_manager="yarn"
    ru_log_info "Detected yarn (yarn.lock)"
  elif [[ -f "pnpm-lock.yaml" ]]; then
    package_manager="pnpm"
    ru_log_info "Detected pnpm (pnpm-lock.yaml)"
  elif [[ -f "bun.lockb" ]]; then
    package_manager="bun"
    ru_log_info "Detected bun (bun.lockb)"
  elif [[ -f "poetry.lock" ]]; then
    package_manager="poetry"
    ru_log_info "Detected poetry (poetry.lock)"
  elif [[ -f "Pipfile.lock" ]]; then
    package_manager="pipenv"
    ru_log_info "Detected pipenv (Pipfile.lock)"
  elif [[ -f "requirements.txt" ]]; then
    package_manager="pip"
    ru_log_info "Detected pip (requirements.txt)"
  elif [[ -f "Cargo.lock" ]]; then
    package_manager="cargo"
    ru_log_info "Detected cargo (Cargo.lock)"
  elif [[ -f "go.sum" ]]; then
    package_manager="go"
    ru_log_info "Detected go modules (go.sum)"
  fi

  # Node.js dependency analysis
  if [[ "$package_manager" == "npm" ]] || [[ "$package_manager" == "yarn" ]] || [[ "$package_manager" == "pnpm" ]] || [[ "$package_manager" == "bun" ]]; then
    if command -v npm >/dev/null 2>&1; then
      ru_log_info "Analyzing Node.js dependencies..."

      # Count dependencies
      if [[ -f "package.json" ]]; then
        total_direct_deps=$(jq '(.dependencies // {} | length) + (.devDependencies // {} | length)' package.json 2>/dev/null || echo 0)
      fi

      if [[ -f "package-lock.json" ]]; then
        total_transitive_deps=$(jq '.packages | length' package-lock.json 2>/dev/null || echo 0)
      fi

      # Check for outdated dependencies
      ru_log_info "Checking for outdated packages..."
      local outdated_json=""
      outdated_json=$(npm outdated --json 2>/dev/null || echo "{}")

      if [[ -n "$outdated_json" ]] && [[ "$outdated_json" != "{}" ]]; then
        # Parse outdated packages
        while IFS= read -r pkg_name; do
          local current_version=$(echo "$outdated_json" | jq -r ".[\"$pkg_name\"].current" 2>/dev/null || echo "")
          local wanted_version=$(echo "$outdated_json" | jq -r ".[\"$pkg_name\"].wanted" 2>/dev/null || echo "")
          local latest_version=$(echo "$outdated_json" | jq -r ".[\"$pkg_name\"].latest" 2>/dev/null || echo "")

          if [[ -n "$current_version" ]] && [[ -n "$latest_version" ]]; then
            local current_major=$(echo "$current_version" | cut -d. -f1)
            local latest_major=$(echo "$latest_version" | cut -d. -f1)
            local current_minor=$(echo "$current_version" | cut -d. -f2)
            local latest_minor=$(echo "$latest_version" | cut -d. -f2)

            if [[ "$current_major" != "$latest_major" ]]; then
              major_updates+=("$pkg_name: $current_version → $latest_version")
            elif [[ "$current_minor" != "$latest_minor" ]]; then
              minor_updates+=("$pkg_name: $current_version → $wanted_version")
            else
              patch_updates+=("$pkg_name: $current_version → $wanted_version")
            fi
          fi
        done < <(echo "$outdated_json" | jq -r 'keys[]' 2>/dev/null || true)
      fi

      # Vulnerability scanning
      ru_log_info "Scanning for vulnerabilities..."
      local audit_json=""
      audit_json=$(npm audit --json 2>/dev/null || echo '{"vulnerabilities":{}}')

      if [[ -n "$audit_json" ]]; then
        # Parse vulnerabilities (npm 7+ format)
        if echo "$audit_json" | jq -e '.vulnerabilities' >/dev/null 2>&1; then
          vuln_critical=$(echo "$audit_json" | jq '[.vulnerabilities[] | select(.severity == "critical")] | length' 2>/dev/null || echo 0)
          vuln_high=$(echo "$audit_json" | jq '[.vulnerabilities[] | select(.severity == "high")] | length' 2>/dev/null || echo 0)
          vuln_medium=$(echo "$audit_json" | jq '[.vulnerabilities[] | select(.severity == "moderate")] | length' 2>/dev/null || echo 0)
          vuln_low=$(echo "$audit_json" | jq '[.vulnerabilities[] | select(.severity == "low")] | length' 2>/dev/null || echo 0)

          # Extract findings
          while IFS= read -r vuln_name; do
            local severity=$(echo "$audit_json" | jq -r ".vulnerabilities[\"$vuln_name\"].severity" 2>/dev/null || echo "unknown")
            local via=$(echo "$audit_json" | jq -r ".vulnerabilities[\"$vuln_name\"].via[0]" 2>/dev/null || echo "unknown")
            vuln_findings+=("$vuln_name: $severity")
          done < <(echo "$audit_json" | jq -r '.vulnerabilities | keys[]' 2>/dev/null | head -10 || true)
        fi
      fi

      # License auditing
      ru_log_info "Auditing licenses..."
      if [[ -d "node_modules" ]]; then
        # Sample node_modules for licenses
        while IFS= read -r pkg_json; do
          local license=$(jq -r '.license // "UNKNOWN"' "$pkg_json" 2>/dev/null || echo "UNKNOWN")

          case "$license" in
            MIT|Apache-2.0|BSD-*|ISC)
              ((license_permissive++)) || true
              ;;
            GPL*|LGPL*|AGPL*)
              ((license_copyleft++)) || true
              license_flagged+=("$(dirname "$pkg_json" | xargs basename): $license")
              ;;
            UNKNOWN|"")
              ((license_unknown++)) || true
              ;;
            *)
              if [[ "$license" != "null" ]]; then
                ((license_permissive++)) || true
              else
                ((license_unknown++)) || true
              fi
              ;;
          esac
        done < <(find node_modules -maxdepth 2 -name package.json -type f 2>/dev/null | head -100 || true)
      fi

      # Check for deprecated packages
      if [[ -f "package.json" ]]; then
        while IFS= read -r pkg_name; do
          local npm_info=""
          npm_info=$(npm view "$pkg_name" --json 2>/dev/null || echo "{}")

          if echo "$npm_info" | jq -e '.deprecated' >/dev/null 2>&1; then
            deprecated_packages+=("$pkg_name")
          fi

          # Check last publish date
          local publish_time=$(echo "$npm_info" | jq -r '.time.modified // .time.created // ""' 2>/dev/null || echo "")
          if [[ -n "$publish_time" ]]; then
            local publish_epoch=$(date -j -f "%Y-%m-%dT%H:%M:%S" "${publish_time:0:19}" +%s 2>/dev/null || echo 0)
            local current_epoch=$(date +%s)
            local age_days=$(( (current_epoch - publish_epoch) / 86400 ))

            if [[ $age_days -gt 730 ]]; then  # More than 2 years
              stale_packages+=("$pkg_name (${age_days} days old)")
            fi
          fi
        done < <(jq -r '.dependencies // {} | keys[]' package.json 2>/dev/null | head -10 || true)
      fi

      # Check for duplicate dependencies
      if [[ -f "package-lock.json" ]]; then
        while IFS= read -r pkg_name; do
          local version_count=$(jq "[.packages | to_entries[] | select(.key | contains(\"$pkg_name\"))] | length" package-lock.json 2>/dev/null || echo 0)
          if [[ $version_count -gt 1 ]]; then
            duplicate_packages+=("$pkg_name ($version_count versions)")
          fi
        done < <(jq -r '.dependencies // {} | keys[]' package.json 2>/dev/null | head -20 || true)
      fi

      # Generate update commands
      if [[ ${#patch_updates[@]} -gt 0 ]]; then
        update_commands+=("npm update  # Apply ${#patch_updates[@]} patch updates")
      fi

      if [[ ${#minor_updates[@]} -gt 0 ]]; then
        update_commands+=("npm update --save  # Apply ${#minor_updates[@]} minor updates")
      fi

      if [[ $vuln_critical -gt 0 ]] || [[ $vuln_high -gt 0 ]]; then
        update_commands+=("npm audit fix  # Fix $vuln_critical critical, $vuln_high high vulnerabilities")
      fi
    fi

  # Python dependency analysis
  elif [[ "$package_manager" == "pip" ]] || [[ "$package_manager" == "poetry" ]] || [[ "$package_manager" == "pipenv" ]]; then
    local pip_cmd="pip3"
    if ! command -v pip3 >/dev/null 2>&1; then
      pip_cmd="pip"
    fi

    if command -v "$pip_cmd" >/dev/null 2>&1; then
      ru_log_info "Analyzing Python dependencies..."

      # Count dependencies
      if [[ -f "requirements.txt" ]]; then
        total_direct_deps=$(grep -cE '^[a-zA-Z]' requirements.txt 2>/dev/null || echo 0)
      elif [[ -f "pyproject.toml" ]]; then
        total_direct_deps=$(grep -cE '^\s*[a-zA-Z]' pyproject.toml 2>/dev/null || echo 0)
      fi

      # Check for outdated packages
      ru_log_info "Checking for outdated Python packages..."
      local outdated_output=""
      outdated_output=$($pip_cmd list --outdated --format=json 2>/dev/null || echo "[]")

      if [[ -n "$outdated_output" ]] && [[ "$outdated_output" != "[]" ]]; then
        while IFS= read -r pkg_data; do
          local pkg_name=$(echo "$pkg_data" | jq -r '.name' 2>/dev/null || echo "")
          local current_version=$(echo "$pkg_data" | jq -r '.version' 2>/dev/null || echo "")
          local latest_version=$(echo "$pkg_data" | jq -r '.latest_version' 2>/dev/null || echo "")

          if [[ -n "$pkg_name" ]] && [[ -n "$current_version" ]] && [[ -n "$latest_version" ]]; then
            local current_major=$(echo "$current_version" | cut -d. -f1)
            local latest_major=$(echo "$latest_version" | cut -d. -f1)
            local current_minor=$(echo "$current_version" | cut -d. -f2)
            local latest_minor=$(echo "$latest_version" | cut -d. -f2)

            if [[ "$current_major" != "$latest_major" ]]; then
              major_updates+=("$pkg_name: $current_version → $latest_version")
            elif [[ "$current_minor" != "$latest_minor" ]]; then
              minor_updates+=("$pkg_name: $current_version → $latest_version")
            else
              patch_updates+=("$pkg_name: $current_version → $latest_version")
            fi
          fi
        done < <(echo "$outdated_output" | jq -c '.[]' 2>/dev/null || true)
      fi

      # Vulnerability scanning (if pip-audit or safety available)
      if command -v pip-audit >/dev/null 2>&1; then
        ru_log_info "Scanning for vulnerabilities with pip-audit..."
        local vuln_output=""
        vuln_output=$(pip-audit --format=json 2>/dev/null || echo '{"vulnerabilities":[]}')

        if [[ -n "$vuln_output" ]]; then
          while IFS= read -r vuln_data; do
            local pkg_name=$(echo "$vuln_data" | jq -r '.name' 2>/dev/null || echo "")
            local vuln_id=$(echo "$vuln_data" | jq -r '.id' 2>/dev/null || echo "")
            vuln_findings+=("$pkg_name: $vuln_id")
            ((vuln_high++)) || true
          done < <(echo "$vuln_output" | jq -c '.vulnerabilities[]?' 2>/dev/null || true)
        fi
      elif command -v safety >/dev/null 2>&1; then
        ru_log_info "Scanning for vulnerabilities with safety..."
        local safety_output=""
        safety_output=$(safety check --json 2>/dev/null || echo "[]")

        if [[ -n "$safety_output" ]] && [[ "$safety_output" != "[]" ]]; then
          local vuln_count=$(echo "$safety_output" | jq 'length' 2>/dev/null || echo 0)
          vuln_high=$vuln_count
        fi
      fi

      # License auditing (basic - from PyPI metadata)
      ru_log_info "Checking Python package licenses..."
      if [[ -f "requirements.txt" ]]; then
        while IFS= read -r pkg_line; do
          local pkg_name=$(echo "$pkg_line" | cut -d'=' -f1 | cut -d'>' -f1 | cut -d'<' -f1 | tr -d ' ')
          if [[ -n "$pkg_name" ]] && [[ "$pkg_name" != \#* ]]; then
            # Try to get license from pip show
            local license_info=""
            license_info=$($pip_cmd show "$pkg_name" 2>/dev/null | grep "^License:" | cut -d: -f2- | tr -d ' ' || echo "UNKNOWN")

            case "$license_info" in
              MIT|Apache*|BSD*|ISC)
                ((license_permissive++)) || true
                ;;
              GPL*|LGPL*|AGPL*)
                ((license_copyleft++)) || true
                license_flagged+=("$pkg_name: $license_info")
                ;;
              *)
                ((license_unknown++)) || true
                ;;
            esac
          fi
        done < <(head -20 requirements.txt 2>/dev/null || true)
      fi

      # Generate update commands
      if [[ ${#patch_updates[@]} -gt 0 ]] || [[ ${#minor_updates[@]} -gt 0 ]]; then
        update_commands+=("$pip_cmd install --upgrade -r requirements.txt  # Upgrade packages")
      fi
    fi

  # Rust dependency analysis
  elif [[ "$package_manager" == "cargo" ]]; then
    if command -v cargo >/dev/null 2>&1; then
      ru_log_info "Analyzing Rust dependencies..."

      # Count dependencies
      if [[ -f "Cargo.toml" ]]; then
        total_direct_deps=$(grep -cE '^\s*[a-zA-Z]' Cargo.toml 2>/dev/null || echo 0)
      fi

      # Check for outdated (if cargo-outdated available)
      if command -v cargo-outdated >/dev/null 2>&1; then
        ru_log_info "Checking for outdated Rust crates..."
        local outdated_output=""
        outdated_output=$(cargo outdated --format=json 2>/dev/null || echo '{"dependencies":[]}')

        # Parse outdated crates (simplified)
        if [[ -n "$outdated_output" ]]; then
          local outdated_count=$(echo "$outdated_output" | jq '.dependencies | length' 2>/dev/null || echo 0)
          if [[ $outdated_count -gt 0 ]]; then
            minor_updates+=("$outdated_count Rust crates outdated")
          fi
        fi
      fi
    fi
  fi

  # Check for automation configuration
  ru_log_info "Checking for dependency automation..."

  if [[ -f "renovate.json" ]] || [[ -f ".renovaterc" ]] || [[ -f ".renovaterc.json" ]]; then
    automation_configured=true
    ru_log_info "Renovate configuration found"
  elif [[ -f ".github/dependabot.yml" ]] || [[ -f ".github/dependabot.yaml" ]]; then
    automation_configured=true
    ru_log_info "Dependabot configuration found"
  fi

  # Generate recommendations
  if [[ $total_direct_deps -eq 0 ]]; then
    recommendations+=("No dependencies detected in this project")
  fi

  if [[ ${#major_updates[@]} -gt 0 ]]; then
    recommendations+=("${#major_updates[@]} major version updates available - review breaking changes before updating")
  fi

  if [[ $vuln_critical -gt 0 ]]; then
    recommendations+=("CRITICAL: $vuln_critical critical vulnerabilities found - update immediately")
  fi

  if [[ $vuln_high -gt 0 ]]; then
    recommendations+=("HIGH: $vuln_high high-severity vulnerabilities found - prioritize updates")
  fi

  if [[ ${#license_flagged[@]} -gt 0 ]]; then
    recommendations+=("${#license_flagged[@]} copyleft licenses detected - review compliance for commercial use")
  fi

  if [[ $license_unknown -gt 5 ]]; then
    recommendations+=("$license_unknown packages with unknown licenses - audit license compliance")
  fi

  if [[ ${#deprecated_packages[@]} -gt 0 ]]; then
    recommendations+=("${#deprecated_packages[@]} deprecated packages found - find alternatives")
  fi

  if [[ ${#duplicate_packages[@]} -gt 0 ]]; then
    recommendations+=("${#duplicate_packages[@]} packages have duplicate versions - deduplicate to reduce bundle size")
  fi

  if [[ ! "$automation_configured" == true ]]; then
    recommendations+=("No automated dependency updates configured - consider adding Renovate or Dependabot")
  fi

  # Build JSON output
  ru_log_info "Building dependency analysis results..."

  jq -n \
    --arg package_manager "$package_manager" \
    --argjson total_direct "$total_direct_deps" \
    --argjson total_transitive "$total_transitive_deps" \
    --argjson patch_updates "$(printf '%s\n' "${patch_updates[@]}" | jq -R . | jq -s .)" \
    --argjson minor_updates "$(printf '%s\n' "${minor_updates[@]}" | jq -R . | jq -s .)" \
    --argjson major_updates "$(printf '%s\n' "${major_updates[@]}" | jq -R . | jq -s .)" \
    --argjson vuln_critical "$vuln_critical" \
    --argjson vuln_high "$vuln_high" \
    --argjson vuln_medium "$vuln_medium" \
    --argjson vuln_low "$vuln_low" \
    --argjson vuln_findings "$(printf '%s\n' "${vuln_findings[@]}" | jq -R . | jq -s .)" \
    --argjson license_permissive "$license_permissive" \
    --argjson license_copyleft "$license_copyleft" \
    --argjson license_unknown "$license_unknown" \
    --argjson license_flagged "$(printf '%s\n' "${license_flagged[@]}" | jq -R . | jq -s .)" \
    --argjson deprecated "$(printf '%s\n' "${deprecated_packages[@]}" | jq -R . | jq -s .)" \
    --argjson stale "$(printf '%s\n' "${stale_packages[@]}" | jq -R . | jq -s .)" \
    --argjson duplicates "$(printf '%s\n' "${duplicate_packages[@]}" | jq -R . | jq -s .)" \
    --argjson automation "$([[ "$automation_configured" == true ]] && echo true || echo false)" \
    --argjson update_cmds "$(printf '%s\n' "${update_commands[@]}" | jq -R . | jq -s .)" \
    --argjson recommendations "$(printf '%s\n' "${recommendations[@]}" | jq -R . | jq -s .)" \
    '{
      package_manager: $package_manager,
      total_deps: {
        direct: $total_direct,
        transitive: $total_transitive
      },
      outdated: {
        patch: $patch_updates,
        minor: $minor_updates,
        major: $major_updates
      },
      vulnerabilities: {
        critical: $vuln_critical,
        high: $vuln_high,
        medium: $vuln_medium,
        low: $vuln_low,
        findings: $vuln_findings
      },
      licenses: {
        permissive: $license_permissive,
        copyleft: $license_copyleft,
        unknown: $license_unknown,
        flagged: $license_flagged
      },
      health: {
        deprecated: $deprecated,
        stale: $stale,
        duplicates: $duplicates
      },
      automation_configured: $automation,
      update_commands: $update_cmds,
      recommendations: $recommendations
    }'
}

# Only run if executed directly (not sourced)
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  skill_run "$@"
fi
