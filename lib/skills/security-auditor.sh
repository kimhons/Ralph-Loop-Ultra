#!/usr/bin/env bash
set -euo pipefail

# security-auditor.sh
# Scans for security vulnerabilities using multiple scanners and custom checks

skill_name() {
  echo "security-auditor"
}

skill_version() {
  echo "1.0.0"
}

skill_check_deps() {
  local missing=()

  command -v jq >/dev/null 2>&1 || missing+=("jq")

  if [ ${#missing[@]} -gt 0 ]; then
    echo "Missing dependencies: ${missing[*]}"
    return 1
  fi

  # Optional deps - warn but don't fail
  command -v npm >/dev/null 2>&1 || ru_log_warn "npm not found - skipping npm audit"
  command -v pip >/dev/null 2>&1 || ru_log_warn "pip not found - skipping Python audits"

  return 0
}

# Run npm audit
_scan_npm_audit() {
  local project_dir="$1"
  local findings=()

  if [ ! -f "$project_dir/package.json" ]; then
    return 0
  fi

  if ! command -v npm >/dev/null 2>&1; then
    ru_log_warn "npm not available, skipping npm audit"
    return 0
  fi

  ru_log_info "Running npm audit..."

  local audit_output
  audit_output=$(cd "$project_dir" && npm audit --json 2>/dev/null || echo '{}')

  # Parse vulnerabilities
  local vulns
  vulns=$(echo "$audit_output" | jq -c '.vulnerabilities // {} | to_entries[]' 2>/dev/null || echo "")

  while IFS= read -r vuln; do
    [ -z "$vuln" ] && continue

    local name
    name=$(echo "$vuln" | jq -r '.key')
    local severity
    severity=$(echo "$vuln" | jq -r '.value.severity')
    local title
    title=$(echo "$vuln" | jq -r '.value.via[0].title // .value.via[0] // "Unknown vulnerability"')
    local fix_available
    fix_available=$(echo "$vuln" | jq -r '.value.fixAvailable // false')

    local fix_suggestion="Run: npm audit fix"
    if [ "$fix_available" = "false" ]; then
      fix_suggestion="No automatic fix available - review manually"
    fi

    findings+=("$(ru_json_create \
      scanner "npm-audit" \
      severity "$severity" \
      title "$title" \
      description "Vulnerability in package: $name" \
      file "package.json" \
      line "0" \
      fix_suggestion "$fix_suggestion")")
  done <<< "$vulns"

  printf '%s\n' "${findings[@]}"
}

# Run pip-audit or safety check
_scan_python_audit() {
  local project_dir="$1"
  local findings=()

  if [ ! -f "$project_dir/requirements.txt" ] && [ ! -f "$project_dir/pyproject.toml" ]; then
    return 0
  fi

  if ! command -v pip >/dev/null 2>&1 && ! command -v pip3 >/dev/null 2>&1; then
    ru_log_warn "pip not available, skipping Python audits"
    return 0
  fi

  local pip_cmd="pip3"
  command -v pip >/dev/null 2>&1 && pip_cmd="pip"

  # Try pip-audit first
  if command -v pip-audit >/dev/null 2>&1; then
    ru_log_info "Running pip-audit..."

    local audit_output
    audit_output=$(cd "$project_dir" && pip-audit --format=json 2>/dev/null || echo '{"vulnerabilities": []}')

    local vulns
    vulns=$(echo "$audit_output" | jq -c '.vulnerabilities[]?' 2>/dev/null || echo "")

    while IFS= read -r vuln; do
      [ -z "$vuln" ] && continue

      local name
      name=$(echo "$vuln" | jq -r '.name')
      local version
      version=$(echo "$vuln" | jq -r '.version')
      local id
      id=$(echo "$vuln" | jq -r '.id')
      local description
      description=$(echo "$vuln" | jq -r '.description // "Vulnerability detected"')

      findings+=("$(ru_json_create \
        scanner "pip-audit" \
        severity "high" \
        title "$id" \
        description "Vulnerability in $name@$version: $description" \
        file "requirements.txt" \
        line "0" \
        fix_suggestion "Update package $name to latest secure version")")
    done <<< "$vulns"

  # Fallback to safety if available
  elif command -v safety >/dev/null 2>&1; then
    ru_log_info "Running safety check..."

    local safety_output
    safety_output=$(cd "$project_dir" && safety check --json 2>/dev/null || echo '[]')

    local vulns
    vulns=$(echo "$safety_output" | jq -c '.[]?' 2>/dev/null || echo "")

    while IFS= read -r vuln; do
      [ -z "$vuln" ] && continue

      local package
      package=$(echo "$vuln" | jq -r '.[0]')
      local version
      version=$(echo "$vuln" | jq -r '.[2]')
      local description
      description=$(echo "$vuln" | jq -r '.[3]')

      findings+=("$(ru_json_create \
        scanner "safety" \
        severity "high" \
        title "Vulnerability in $package" \
        description "$description" \
        file "requirements.txt" \
        line "0" \
        fix_suggestion "Update package $package from version $version")")
    done <<< "$vulns"
  fi

  printf '%s\n' "${findings[@]}"
}

# Run semgrep if available
_scan_semgrep() {
  local project_dir="$1"
  local findings=()

  if ! command -v semgrep >/dev/null 2>&1; then
    ru_log_info "semgrep not available, skipping"
    return 0
  fi

  ru_log_info "Running semgrep security scan..."

  local semgrep_output
  semgrep_output=$(cd "$project_dir" && semgrep --config=auto --json --quiet 2>/dev/null || echo '{"results": []}')

  local results
  results=$(echo "$semgrep_output" | jq -c '.results[]?' 2>/dev/null || echo "")

  while IFS= read -r result; do
    [ -z "$result" ] && continue

    local check_id
    check_id=$(echo "$result" | jq -r '.check_id')
    local severity
    severity=$(echo "$result" | jq -r '.extra.severity // "medium"')
    local message
    message=$(echo "$result" | jq -r '.extra.message // "Security issue detected"')
    local file
    file=$(echo "$result" | jq -r '.path')
    local line
    line=$(echo "$result" | jq -r '.start.line // 0')
    local fix
    fix=$(echo "$result" | jq -r '.extra.fix // "Review and fix manually"')

    findings+=("$(ru_json_create \
      scanner "semgrep" \
      severity "$severity" \
      title "$check_id" \
      description "$message" \
      file "$file" \
      line "$line" \
      fix_suggestion "$fix")")
  done <<< "$results"

  printf '%s\n' "${findings[@]}"
}

# Run trivy if available
_scan_trivy() {
  local project_dir="$1"
  local findings=()

  if ! command -v trivy >/dev/null 2>&1; then
    ru_log_info "trivy not available, skipping"
    return 0
  fi

  ru_log_info "Running trivy filesystem scan..."

  local trivy_output
  trivy_output=$(cd "$project_dir" && trivy fs --format json --quiet . 2>/dev/null || echo '{"Results": []}')

  local results
  results=$(echo "$trivy_output" | jq -c '.Results[]?.Vulnerabilities[]?' 2>/dev/null || echo "")

  while IFS= read -r vuln; do
    [ -z "$vuln" ] && continue

    local vuln_id
    vuln_id=$(echo "$vuln" | jq -r '.VulnerabilityID')
    local pkg_name
    pkg_name=$(echo "$vuln" | jq -r '.PkgName')
    local severity
    severity=$(echo "$vuln" | jq -r '.Severity' | tr '[:upper:]' '[:lower:]')
    local title
    title=$(echo "$vuln" | jq -r '.Title // "Vulnerability detected"')
    local fixed_version
    fixed_version=$(echo "$vuln" | jq -r '.FixedVersion // "No fix available"')

    findings+=("$(ru_json_create \
      scanner "trivy" \
      severity "$severity" \
      title "$vuln_id" \
      description "$title in package $pkg_name" \
      file "dependency" \
      line "0" \
      fix_suggestion "Update to version $fixed_version")")
  done <<< "$results"

  printf '%s\n' "${findings[@]}"
}

# Check for .env files committed to git
_check_env_files() {
  local project_dir="$1"
  local findings=()

  if [ ! -d "$project_dir/.git" ]; then
    return 0
  fi

  ru_log_info "Checking for committed .env files..."

  # Check if .env is tracked by git
  local tracked_env_files
  tracked_env_files=$(git -C "$project_dir" ls-files | grep -E '\.(env|env\.local|env\.production|env\.development)$' 2>/dev/null || echo "")

  while IFS= read -r file; do
    [ -z "$file" ] && continue

    findings+=("$(ru_json_create \
      scanner "env-check" \
      severity "critical" \
      title "Environment file committed to git" \
      description "File $file contains potentially sensitive data" \
      file "$file" \
      line "0" \
      fix_suggestion "Add $file to .gitignore and remove from git history: git rm --cached $file")")
  done <<< "$tracked_env_files"

  # Check .gitignore
  if [ -f "$project_dir/.gitignore" ]; then
    if ! grep -q '\.env' "$project_dir/.gitignore" 2>/dev/null; then
      findings+=("$(ru_json_create \
        scanner "env-check" \
        severity "high" \
        title ".env pattern not in .gitignore" \
        description ".gitignore does not exclude .env files" \
        file ".gitignore" \
        line "0" \
        fix_suggestion "Add '.env*' to .gitignore")")
    fi
  fi

  printf '%s\n' "${findings[@]}"
}

# Check for hardcoded secrets
_check_hardcoded_secrets() {
  local project_dir="$1"
  local findings=()

  ru_log_info "Scanning for hardcoded secrets..."

  # Patterns for common secrets
  local patterns=(
    "api[_-]?key['\"]?\s*[:=]\s*['\"][a-zA-Z0-9_-]{20,}['\"]"
    "secret[_-]?key['\"]?\s*[:=]\s*['\"][a-zA-Z0-9_-]{20,}['\"]"
    "password['\"]?\s*[:=]\s*['\"][^'\"]{8,}['\"]"
    "token['\"]?\s*[:=]\s*['\"][a-zA-Z0-9_-]{20,}['\"]"
    "aws[_-]?access[_-]?key['\"]?\s*[:=]\s*['\"]AKI[A-Z0-9]{16}['\"]"
    "private[_-]?key['\"]?\s*[:=]\s*['\"]-----BEGIN"
    "sk_live_[a-zA-Z0-9]{24,}"
    "sk_test_[a-zA-Z0-9]{24,}"
    "gh[pousr]_[a-zA-Z0-9]{36,}"
  )

  # Use ru_platform_find_code to get code files
  local code_files
  code_files=$(ru_platform_find_code "$project_dir" 2>/dev/null || echo "")

  for pattern in "${patterns[@]}"; do
    while IFS= read -r file; do
      [ -z "$file" ] || [ ! -f "$file" ] && continue

      local matches
      matches=$(grep -n -E "$pattern" "$file" 2>/dev/null || echo "")

      while IFS=: read -r line_num matched_text; do
        [ -z "$line_num" ] && continue

        # Skip common false positives
        if echo "$matched_text" | grep -qE '(example|test|mock|placeholder|your-|xxx|123)'; then
          continue
        fi

        local relative_file
        relative_file="${file#$project_dir/}"

        findings+=("$(ru_json_create \
          scanner "secret-scan" \
          severity "critical" \
          title "Potential hardcoded secret detected" \
          description "Possible credential or API key in code" \
          file "$relative_file" \
          line "$line_num" \
          fix_suggestion "Move secret to environment variable or secure vault")")
      done <<< "$matches"
    done <<< "$code_files"
  done

  printf '%s\n' "${findings[@]}"
}

# Check for insecure HTTP URLs
_check_insecure_urls() {
  local project_dir="$1"
  local findings=()

  ru_log_info "Checking for insecure HTTP URLs..."

  # Find config files
  local config_files
  config_files=$(find "$project_dir" -type f \( -name "*.json" -o -name "*.yaml" -o -name "*.yml" -o -name "*.toml" -o -name "*.env.example" \) 2>/dev/null || echo "")

  while IFS= read -r file; do
    [ -z "$file" ] || [ ! -f "$file" ] && continue

    local matches
    matches=$(grep -n 'http://' "$file" 2>/dev/null | grep -v 'localhost\|127\.0\.0\.1\|0\.0\.0\.0' || echo "")

    while IFS=: read -r line_num matched_text; do
      [ -z "$line_num" ] && continue

      local relative_file
      relative_file="${file#$project_dir/}"

      findings+=("$(ru_json_create \
        scanner "http-check" \
        severity "medium" \
        title "Insecure HTTP URL detected" \
        description "HTTP URL should use HTTPS" \
        file "$relative_file" \
        line "$line_num" \
        fix_suggestion "Replace http:// with https://")")
    done <<< "$matches"
  done <<< "$config_files"

  printf '%s\n' "${findings[@]}"
}

# Check file permissions
_check_file_permissions() {
  local project_dir="$1"
  local findings=()

  ru_log_info "Checking file permissions..."

  # Check for world-readable sensitive files
  local sensitive_patterns=(".env" ".pem" ".key" "id_rsa" "credentials" "secrets")

  for pattern in "${sensitive_patterns[@]}"; do
    local files
    files=$(find "$project_dir" -type f -name "*$pattern*" 2>/dev/null || echo "")

    while IFS= read -r file; do
      [ -z "$file" ] || [ ! -f "$file" ] && continue

      local perms
      if ru_platform_is_macos; then
        perms=$(stat -f "%Lp" "$file" 2>/dev/null || echo "")
      else
        perms=$(stat -c "%a" "$file" 2>/dev/null || echo "")
      fi

      # Check if world-readable (last digit > 0)
      if [ -n "$perms" ] && [ "${perms: -1}" != "0" ]; then
        local relative_file
        relative_file="${file#$project_dir/}"

        findings+=("$(ru_json_create \
          scanner "permission-check" \
          severity "high" \
          title "Sensitive file has insecure permissions" \
          description "File $relative_file has permissions $perms (world-readable)" \
          file "$relative_file" \
          line "0" \
          fix_suggestion "Run: chmod 600 $relative_file")")
      fi
    done <<< "$files"
  done

  printf '%s\n' "${findings[@]}"
}

skill_run() {
  local project_dir="${1:-$(pwd)}"
  local config_json_path="${2:-}"

  ru_log_info "Running security audit for: $project_dir"

  local all_findings=()
  local scanners_run=()

  # Run all scanners
  local npm_findings=()
  while IFS= read -r line; do
    npm_findings+=("$line")
  done < <(_scan_npm_audit "$project_dir")
  if [ ${#npm_findings[@]} -gt 0 ] && [ -n "${npm_findings[0]}" ]; then
    all_findings+=("${npm_findings[@]}")
    scanners_run+=("npm-audit")
  fi

  local python_findings=()
  while IFS= read -r line; do
    python_findings+=("$line")
  done < <(_scan_python_audit "$project_dir")
  if [ ${#python_findings[@]} -gt 0 ] && [ -n "${python_findings[0]}" ]; then
    all_findings+=("${python_findings[@]}")
    scanners_run+=("python-audit")
  fi

  local semgrep_findings=()
  while IFS= read -r line; do
    semgrep_findings+=("$line")
  done < <(_scan_semgrep "$project_dir")
  if [ ${#semgrep_findings[@]} -gt 0 ] && [ -n "${semgrep_findings[0]}" ]; then
    all_findings+=("${semgrep_findings[@]}")
    scanners_run+=("semgrep")
  fi

  local trivy_findings=()
  while IFS= read -r line; do
    trivy_findings+=("$line")
  done < <(_scan_trivy "$project_dir")
  if [ ${#trivy_findings[@]} -gt 0 ] && [ -n "${trivy_findings[0]}" ]; then
    all_findings+=("${trivy_findings[@]}")
    scanners_run+=("trivy")
  fi

  # Run custom checks
  local env_findings=()
  while IFS= read -r line; do
    env_findings+=("$line")
  done < <(_check_env_files "$project_dir")
  if [ ${#env_findings[@]} -gt 0 ] && [ -n "${env_findings[0]}" ]; then
    all_findings+=("${env_findings[@]}")
    scanners_run+=("env-check")
  fi

  local secret_findings=()
  while IFS= read -r line; do
    secret_findings+=("$line")
  done < <(_check_hardcoded_secrets "$project_dir")
  if [ ${#secret_findings[@]} -gt 0 ] && [ -n "${secret_findings[0]}" ]; then
    all_findings+=("${secret_findings[@]}")
    scanners_run+=("secret-scan")
  fi

  local http_findings=()
  while IFS= read -r line; do
    http_findings+=("$line")
  done < <(_check_insecure_urls "$project_dir")
  if [ ${#http_findings[@]} -gt 0 ] && [ -n "${http_findings[0]}" ]; then
    all_findings+=("${http_findings[@]}")
    scanners_run+=("http-check")
  fi

  local perm_findings=()
  while IFS= read -r line; do
    perm_findings+=("$line")
  done < <(_check_file_permissions "$project_dir")
  if [ ${#perm_findings[@]} -gt 0 ] && [ -n "${perm_findings[0]}" ]; then
    all_findings+=("${perm_findings[@]}")
    scanners_run+=("permission-check")
  fi

  # Count findings by severity
  local critical_count=0
  local high_count=0
  local medium_count=0
  local low_count=0

  for finding in "${all_findings[@]}"; do
    [ -z "$finding" ] && continue
    local severity
    severity=$(echo "$finding" | jq -r '.severity')
    case "$severity" in
      critical) critical_count=$((critical_count + 1)) ;;
      high) high_count=$((high_count + 1)) ;;
      medium) medium_count=$((medium_count + 1)) ;;
      low) low_count=$((low_count + 1)) ;;
    esac
  done

  ru_log_info "Found ${#all_findings[@]} total findings ($critical_count critical, $high_count high, $medium_count medium, $low_count low)"

  # Build JSON arrays
  local scanners_json="[]"
  for scanner in "${scanners_run[@]}"; do
    scanners_json=$(echo "$scanners_json" | jq --arg s "$scanner" '. += [$s]')
  done

  local findings_json="[]"
  for finding in "${all_findings[@]}"; do
    [ -z "$finding" ] && continue
    findings_json=$(echo "$findings_json" | jq --argjson f "$finding" '. += [$f]')
  done

  # Output final JSON
  jq -n \
    --argjson scanners "$scanners_json" \
    --argjson findings "$findings_json" \
    --arg total "${#all_findings[@]}" \
    --arg critical "$critical_count" \
    --arg high "$high_count" \
    --arg medium "$medium_count" \
    --arg low "$low_count" \
    '{
      scanners_run: $scanners,
      total_findings: ($total | tonumber),
      findings_by_severity: {
        critical: ($critical | tonumber),
        high: ($high | tonumber),
        medium: ($medium | tonumber),
        low: ($low | tonumber)
      },
      findings: $findings,
      scan_timestamp: (now | todate)
    }'
}

# If run directly (not sourced), execute skill_run
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  skill_run "$@"
fi
