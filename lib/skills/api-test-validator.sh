#!/usr/bin/env bash
set -euo pipefail

# api-test-validator.sh
# API contract testing, OpenAPI validation, endpoint health checking

skill_name() {
  echo "api-test-validator"
}

skill_version() {
  echo "1.0.0"
}

skill_check_deps() {
  local missing=()

  command -v jq >/dev/null 2>&1 || missing+=("jq")
  command -v curl >/dev/null 2>&1 || missing+=("curl")

  if [[ ${#missing[@]} -gt 0 ]]; then
    echo "Missing required dependencies: ${missing[*]}"
    return 1
  fi

  # Optional dependencies
  if ! command -v npx >/dev/null 2>&1; then
    ru_log_info "Optional: npx not found (needed for swagger-cli validation)"
  fi

  return 0
}

skill_run() {
  local project_dir="${1:-.}"
  local config_json_path="${2:-}"

  ru_log_info "Starting API test validation in: $project_dir"

  cd "$project_dir" || {
    ru_log_error "Cannot access project directory: $project_dir"
    jq -n '{error: "invalid_project_dir"}'
    return 1
  }

  # Initialize result arrays
  local -a api_specs_found=()
  local -a spec_validation_errors=()
  local -a spec_validation_warnings=()
  local spec_valid=true
  local total_endpoints=0
  local documented_endpoints=0
  local endpoints_by_method_file="/tmp/endpoints_by_method_$$.json"
  echo "{\"GET\":0,\"POST\":0,\"PUT\":0,\"DELETE\":0,\"PATCH\":0}" > "$endpoints_by_method_file"
  local health_status_code=0
  local health_response_time=0
  local health_url=""
  local -a tested_endpoints=()
  local -a untested_endpoints=()
  local -a recommendations=()
  local graphql_types_count=0
  local graphql_queries_count=0
  local graphql_mutations_count=0

  # Detect API specifications
  ru_log_info "Detecting API specifications..."

  # OpenAPI/Swagger detection
  local -a openapi_paths=(
    "openapi.json"
    "openapi.yaml"
    "openapi.yml"
    "swagger.json"
    "swagger.yaml"
    "swagger.yml"
    "docs/openapi.json"
    "docs/openapi.yaml"
    "docs/swagger.json"
    "docs/swagger.yaml"
    "api/openapi.json"
    "api/openapi.yaml"
  )

  local openapi_spec=""
  for spec_path in "${openapi_paths[@]}"; do
    if [[ -f "$spec_path" ]]; then
      api_specs_found+=("$spec_path")
      openapi_spec="$spec_path"
      ru_log_info "Found OpenAPI spec: $spec_path"
      break
    fi
  done

  # GraphQL schema detection
  local -a graphql_schemas=()
  if [[ -f "schema.graphql" ]]; then
    graphql_schemas+=("schema.graphql")
    api_specs_found+=("schema.graphql")
  fi

  # Find additional GraphQL files
  while IFS= read -r -d '' gql_file; do
    if [[ ! " ${graphql_schemas[*]} " =~ ${gql_file} ]]; then
      graphql_schemas+=("$gql_file")
      api_specs_found+=("$gql_file")
    fi
  done < <(find . -maxdepth 3 -name "*.graphql" -type f -print0 2>/dev/null || true)

  # Detect API routes from framework
  local routes_detected=false
  if [[ -d "pages/api" ]] || [[ -d "app/api" ]]; then
    ru_log_info "Detected Next.js API routes"
    routes_detected=true
  elif [[ -d "routes" ]] && [[ -f "package.json" ]]; then
    ru_log_info "Detected Express-like routes"
    routes_detected=true
  elif [[ -f "main.py" ]] || [[ -f "app.py" ]]; then
    ru_log_info "Detected FastAPI/Flask routes"
    routes_detected=true
  fi

  # OpenAPI validation
  if [[ -n "$openapi_spec" ]]; then
    ru_log_info "Validating OpenAPI specification..."

    # Check JSON/YAML syntax
    if [[ "$openapi_spec" == *.json ]]; then
      if ! jq empty "$openapi_spec" 2>/dev/null; then
        spec_valid=false
        spec_validation_errors+=("Invalid JSON syntax in $openapi_spec")
      fi
    elif [[ "$openapi_spec" == *.yaml ]] || [[ "$openapi_spec" == *.yml ]]; then
      if command -v python3 >/dev/null 2>&1; then
        if ! python3 -c "import yaml; yaml.safe_load(open('$openapi_spec'))" 2>/dev/null; then
          spec_valid=false
          spec_validation_errors+=("Invalid YAML syntax in $openapi_spec")
        fi
      fi
    fi

    if [[ "$spec_valid" == true ]]; then
      # Parse OpenAPI spec
      local spec_content=""
      if [[ "$openapi_spec" == *.json ]]; then
        spec_content=$(jq '.' "$openapi_spec")
      elif command -v python3 >/dev/null 2>&1; then
        spec_content=$(python3 -c "import yaml, json; print(json.dumps(yaml.safe_load(open('$openapi_spec'))))" 2>/dev/null || echo "{}")
      fi

      if [[ -n "$spec_content" ]] && [[ "$spec_content" != "{}" ]]; then
        # Check required OpenAPI fields
        if ! echo "$spec_content" | jq -e '.openapi' >/dev/null 2>&1; then
          spec_validation_errors+=("Missing 'openapi' version field")
        fi

        if ! echo "$spec_content" | jq -e '.info' >/dev/null 2>&1; then
          spec_validation_errors+=("Missing 'info' object")
        fi

        if ! echo "$spec_content" | jq -e '.paths' >/dev/null 2>&1; then
          spec_validation_errors+=("Missing 'paths' object")
        else
          # Count endpoints
          total_endpoints=$(echo "$spec_content" | jq '.paths | length' 2>/dev/null || echo 0)

          # Count by method
          for method in GET POST PUT DELETE PATCH; do
            local method_lower=$(echo "$method" | tr '[:upper:]' '[:lower:]')
            local count=$(echo "$spec_content" | jq "[.paths[] | select(has(\"$method_lower\"))] | length" 2>/dev/null || echo 0)
            jq --arg method "$method" --argjson count "$count" '.[$method] = $count' "$endpoints_by_method_file" > "${endpoints_by_method_file}.tmp" && mv "${endpoints_by_method_file}.tmp" "$endpoints_by_method_file"
          done

          # Check endpoint documentation
          local paths_with_desc=$(echo "$spec_content" | jq '[.paths[] | .. | select(type == "object" and has("description"))] | length' 2>/dev/null || echo 0)
          documented_endpoints=$paths_with_desc

          # Check for examples
          local has_examples=$(echo "$spec_content" | jq '[.. | select(type == "object" and has("example"))] | length' 2>/dev/null || echo 0)
          if [[ $has_examples -eq 0 ]]; then
            spec_validation_warnings+=("No examples found in request/response bodies")
          fi

          # Check error responses
          local has_error_schemas=true
          for error_code in 400 401 403 404 500; do
            if ! echo "$spec_content" | jq -e ".paths[][] | select(has(\"responses\")) | .responses | has(\"$error_code\")" >/dev/null 2>&1; then
              has_error_schemas=false
            fi
          done

          if [[ "$has_error_schemas" == false ]]; then
            spec_validation_warnings+=("Missing standard error response schemas (400, 401, 403, 404, 500)")
          fi

          # Check authentication schemes
          if ! echo "$spec_content" | jq -e '.components.securitySchemes' >/dev/null 2>&1 && \
             ! echo "$spec_content" | jq -e '.securityDefinitions' >/dev/null 2>&1; then
            spec_validation_warnings+=("No authentication schemes defined")
          fi
        fi
      fi
    fi
  else
    ru_log_warn "No OpenAPI specification found"
    recommendations+=("Consider adding OpenAPI/Swagger documentation")
  fi

  # Endpoint health checking
  ru_log_info "Checking API health endpoint..."

  # Try to find base URL from .env or config
  local base_url=""
  if [[ -f ".env" ]]; then
    base_url=$(grep -E '^(API_URL|BASE_URL|NEXT_PUBLIC_API_URL)=' .env 2>/dev/null | head -1 | cut -d'=' -f2 | tr -d '"' || echo "")
  fi

  if [[ -z "$base_url" ]]; then
    base_url="http://localhost:8000"  # Default fallback
  fi

  # Try common health endpoints
  for health_path in "/health" "/api/health" "/api/v1/health" "/healthz" "/_health"; do
    health_url="${base_url}${health_path}"
    local start_time=$(perl -MTime::HiRes=time -e 'printf "%.0f\n", time * 1000' 2>/dev/null || echo "$(date +%s)000")
    health_status_code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "$health_url" 2>/dev/null || echo 0)
    local end_time=$(perl -MTime::HiRes=time -e 'printf "%.0f\n", time * 1000' 2>/dev/null || echo "$(date +%s)000")
    health_response_time=$((end_time - start_time))

    if [[ $health_status_code -eq 200 ]]; then
      ru_log_info "Health check successful: $health_url (${health_response_time}ms)"
      break
    fi
  done

  if [[ $health_status_code -ne 200 ]]; then
    ru_log_warn "Health endpoint not accessible or server not running"
    health_url=""
  fi

  # API consistency checks
  ru_log_info "Checking API consistency..."

  local naming_convention="unknown"
  local versioning_strategy="unknown"
  local pagination_pattern="unknown"
  local error_format="unknown"

  if [[ -n "$openapi_spec" ]] && [[ -f "$openapi_spec" ]]; then
    # Check naming convention from paths
    if grep -qE '"/[a-z_]+/' "$openapi_spec" 2>/dev/null; then
      naming_convention="snake_case"
    elif grep -qE '"/[a-z][a-zA-Z]+/' "$openapi_spec" 2>/dev/null; then
      naming_convention="camelCase"
    elif grep -qE '"/[a-z-]+/' "$openapi_spec" 2>/dev/null; then
      naming_convention="kebab-case"
    fi

    # Check versioning
    if grep -qE '"/v[0-9]+/' "$openapi_spec" 2>/dev/null; then
      versioning_strategy="URL path"
    elif grep -qE '"X-API-Version"|"Api-Version"' "$openapi_spec" 2>/dev/null; then
      versioning_strategy="header"
    fi

    # Check pagination
    if grep -qE '"limit"|"offset"' "$openapi_spec" 2>/dev/null; then
      pagination_pattern="limit/offset"
    elif grep -qE '"page"|"per_page"' "$openapi_spec" 2>/dev/null; then
      pagination_pattern="page/per_page"
    elif grep -qE '"cursor"' "$openapi_spec" 2>/dev/null; then
      pagination_pattern="cursor-based"
    fi
  fi

  # Test coverage analysis
  ru_log_info "Analyzing API test coverage..."

  local test_file_count=0
  local -a test_files=()

  # Find API test files
  if [[ -d "tests/api" ]]; then
    test_file_count=$(find tests/api -type f \( -name "*.test.ts" -o -name "*.test.js" -o -name "test_*.py" \) 2>/dev/null | wc -l | tr -d ' ')
    while IFS= read -r -d '' test_file; do
      test_files+=("$test_file")
    done < <(find tests/api -type f \( -name "*.test.ts" -o -name "*.test.js" -o -name "test_*.py" \) -print0 2>/dev/null || true)
  fi

  # Check for integration test setup
  local has_integration_tests=false
  if [[ -f "package.json" ]]; then
    if grep -qE '"supertest"|"@playwright/test"|"cypress"' package.json 2>/dev/null; then
      has_integration_tests=true
    fi
  elif [[ -f "requirements.txt" ]] || [[ -f "pyproject.toml" ]]; then
    if grep -qE "httpx|pytest-httpx|requests-mock" requirements.txt pyproject.toml 2>/dev/null; then
      has_integration_tests=true
    fi
  fi

  local test_coverage_percentage=0
  if [[ $total_endpoints -gt 0 ]]; then
    # Estimate tested endpoints based on test files
    local estimated_tested=$test_file_count
    if [[ $estimated_tested -gt $total_endpoints ]]; then
      estimated_tested=$total_endpoints
    fi
    test_coverage_percentage=$((estimated_tested * 100 / total_endpoints))
  fi

  # GraphQL analysis
  if [[ ${#graphql_schemas[@]} -gt 0 ]]; then
    ru_log_info "Analyzing GraphQL schema..."

    for schema_file in "${graphql_schemas[@]}"; do
      if [[ -f "$schema_file" ]]; then
        # Count types
        graphql_types_count=$((graphql_types_count + $(grep -c "^type " "$schema_file" 2>/dev/null || echo 0)))

        # Count queries
        if grep -q "type Query" "$schema_file" 2>/dev/null; then
          local query_block=$(sed -n '/type Query {/,/^}/p' "$schema_file" 2>/dev/null || echo "")
          graphql_queries_count=$((graphql_queries_count + $(echo "$query_block" | grep -cE '^\s+\w+' || echo 0)))
        fi

        # Count mutations
        if grep -q "type Mutation" "$schema_file" 2>/dev/null; then
          local mutation_block=$(sed -n '/type Mutation {/,/^}/p' "$schema_file" 2>/dev/null || echo "")
          graphql_mutations_count=$((graphql_mutations_count + $(echo "$mutation_block" | grep -cE '^\s+\w+' || echo 0)))
        fi
      fi
    done

    # Check for resolver files
    local resolver_count=0
    if [[ -d "src/resolvers" ]] || [[ -d "resolvers" ]]; then
      resolver_count=$(find . -maxdepth 3 -name "*resolver*" -type f 2>/dev/null | wc -l | tr -d ' ')
    fi

    if [[ $resolver_count -eq 0 ]]; then
      spec_validation_warnings+=("GraphQL schema found but no resolver files detected")
    fi
  fi

  # Generate recommendations
  if [[ $total_endpoints -eq 0 ]] && [[ ! "$routes_detected" == true ]]; then
    recommendations+=("No API endpoints detected - consider adding API documentation")
  fi

  if [[ $test_coverage_percentage -lt 50 ]]; then
    recommendations+=("Low API test coverage ($test_coverage_percentage%) - add more integration tests")
  fi

  if [[ ! "$has_integration_tests" == true ]]; then
    recommendations+=("No integration testing framework detected - consider adding supertest, httpx, or Playwright")
  fi

  if [[ "$naming_convention" == "unknown" ]] && [[ $total_endpoints -gt 0 ]]; then
    recommendations+=("Inconsistent API naming convention detected - standardize on camelCase, snake_case, or kebab-case")
  fi

  if [[ "$versioning_strategy" == "unknown" ]] && [[ $total_endpoints -gt 0 ]]; then
    recommendations+=("No API versioning strategy detected - consider adding version to URL path or headers")
  fi

  if [[ ${#spec_validation_warnings[@]} -gt 0 ]]; then
    for warning in "${spec_validation_warnings[@]}"; do
      recommendations+=("OpenAPI: $warning")
    done
  fi

  # Build JSON output
  ru_log_info "Building validation results..."

  # Read endpoints_by_method from temp file
  local endpoints_by_method_json
  endpoints_by_method_json=$(cat "$endpoints_by_method_file" 2>/dev/null || echo '{"GET":0,"POST":0,"PUT":0,"DELETE":0,"PATCH":0}')
  local endpoints_get=$(echo "$endpoints_by_method_json" | jq -r '.GET // 0')
  local endpoints_post=$(echo "$endpoints_by_method_json" | jq -r '.POST // 0')
  local endpoints_put=$(echo "$endpoints_by_method_json" | jq -r '.PUT // 0')
  local endpoints_delete=$(echo "$endpoints_by_method_json" | jq -r '.DELETE // 0')
  local endpoints_patch=$(echo "$endpoints_by_method_json" | jq -r '.PATCH // 0')

  jq -n \
    --argjson api_specs "$(printf '%s\n' "${api_specs_found[@]}" | jq -R . | jq -s .)" \
    --argjson spec_valid "$([[ "$spec_valid" == true ]] && echo true || echo false)" \
    --argjson spec_errors "$(printf '%s\n' "${spec_validation_errors[@]}" | jq -R . | jq -s .)" \
    --argjson spec_warnings "$(printf '%s\n' "${spec_validation_warnings[@]}" | jq -R . | jq -s .)" \
    --argjson total_endpoints "$total_endpoints" \
    --argjson documented_endpoints "$documented_endpoints" \
    --argjson endpoints_get "$endpoints_get" \
    --argjson endpoints_post "$endpoints_post" \
    --argjson endpoints_put "$endpoints_put" \
    --argjson endpoints_delete "$endpoints_delete" \
    --argjson endpoints_patch "$endpoints_patch" \
    --arg health_url "$health_url" \
    --argjson health_status "$health_status_code" \
    --argjson health_response_time "$health_response_time" \
    --arg naming_convention "$naming_convention" \
    --arg versioning_strategy "$versioning_strategy" \
    --arg pagination_pattern "$pagination_pattern" \
    --arg error_format "$error_format" \
    --argjson test_file_count "$test_file_count" \
    --argjson test_coverage_pct "$test_coverage_percentage" \
    --argjson has_integration_tests "$([[ "$has_integration_tests" == true ]] && echo true || echo false)" \
    --argjson graphql_types "$graphql_types_count" \
    --argjson graphql_queries "$graphql_queries_count" \
    --argjson graphql_mutations "$graphql_mutations_count" \
    --argjson recommendations "$(printf '%s\n' "${recommendations[@]}" | jq -R . | jq -s .)" \
    '{
      api_specs_found: $api_specs,
      spec_validation: {
        valid: $spec_valid,
        errors: $spec_errors,
        warnings: $spec_warnings
      },
      endpoints: {
        total: $total_endpoints,
        by_method: {
          GET: $endpoints_get,
          POST: $endpoints_post,
          PUT: $endpoints_put,
          DELETE: $endpoints_delete,
          PATCH: $endpoints_patch
        },
        documented_count: $documented_endpoints
      },
      health_check: {
        url: $health_url,
        status_code: $health_status,
        response_time_ms: $health_response_time
      },
      consistency: {
        naming: $naming_convention,
        versioning: $versioning_strategy,
        pagination: $pagination_pattern,
        errors: $error_format
      },
      test_coverage: {
        tested: $test_file_count,
        untested: ($total_endpoints - $test_file_count),
        percentage: $test_coverage_pct,
        has_integration_framework: $has_integration_tests
      },
      graphql: {
        types_count: $graphql_types,
        queries_count: $graphql_queries,
        mutations_count: $graphql_mutations
      },
      recommendations: $recommendations
    }'

  # Clean up temp file
  rm -f "$endpoints_by_method_file"
}

# Only run if executed directly (not sourced)
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  skill_run "$@"
fi
