#!/usr/bin/env bash
# BATS test helper for Ralph Ultra
# Provides common fixtures, setup/teardown, and assertion helpers

# Determine Ralph Ultra home from test directory
export RALPH_ULTRA_HOME="${BATS_TEST_DIRNAME}/.."

# Disable colors for consistent test output
export NO_COLOR=1

# Create temporary test directory
create_test_dir() {
    TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/ralph-ultra-test.XXXXXX")"
    export TEST_DIR
    cd "$TEST_DIR" || return 1
}

# Cleanup test directory
cleanup_test_dir() {
    if [[ -n "${TEST_DIR:-}" ]] && [[ -d "$TEST_DIR" ]]; then
        rm -rf "$TEST_DIR"
    fi
}

# Source a specific core module (lazy loading)
load_module() {
    local module="$1"
    source "${RALPH_ULTRA_HOME}/lib/core/${module}"
}

# Create a valid sample JSON file
create_sample_json() {
    local file="${1:-${TEST_DIR}/sample.json}"
    cat > "$file" <<'JSONEOF'
{
  "name": "test-project",
  "version": "1.0.0",
  "settings": {
    "debug": true,
    "timeout": 30
  },
  "items": [
    {"id": 1, "value": "alpha"},
    {"id": 2, "value": "beta"}
  ]
}
JSONEOF
}

# Create invalid JSON
create_invalid_json() {
    local file="${1:-${TEST_DIR}/invalid.json}"
    echo '{"broken": invalid json}' > "$file"
}

# Create mock skill with full contract
create_mock_skill() {
    local skill_name="${1:-test-skill}"
    local skill_file="${2:-${TEST_DIR}/.ralph-ultra/skills/${skill_name}.sh}"
    mkdir -p "$(dirname "$skill_file")"

    cat > "$skill_file" <<'SKILLEOF'
#!/usr/bin/env bash
set -euo pipefail

skill_name() { echo "test-skill"; }
skill_version() { echo "1.0.0"; }
skill_check_deps() { command -v jq >/dev/null 2>&1; }
skill_run() {
    local project_dir="${1:-.}"
    echo '{"status": "success", "message": "Skill executed"}'
    return 0
}
SKILLEOF
    chmod +x "$skill_file"
}

# Create broken skill (missing functions)
create_broken_skill() {
    local skill_file="${1:-${TEST_DIR}/.ralph-ultra/skills/broken-skill.sh}"
    mkdir -p "$(dirname "$skill_file")"

    cat > "$skill_file" <<'SKILLEOF'
#!/usr/bin/env bash
set -euo pipefail
skill_name() { echo "broken-skill"; }
# Missing: skill_version, skill_check_deps, skill_run
SKILLEOF
    chmod +x "$skill_file"
}

# Create sample PRD
create_sample_prd() {
    local file="${1:-${TEST_DIR}/.ralph-ultra/prd.json}"
    mkdir -p "$(dirname "$file")"

    cat > "$file" <<'PRDEOF'
{
  "version": "1.0.0",
  "project_name": "test-project",
  "stories": [
    {
      "id": "US-001",
      "title": "First story",
      "description": "Test story one",
      "status": "todo",
      "priority": 1,
      "depends_on": []
    },
    {
      "id": "US-002",
      "title": "Second story",
      "description": "Test story two",
      "status": "done",
      "priority": 2,
      "depends_on": ["US-001"]
    },
    {
      "id": "US-003",
      "title": "Third story",
      "description": "Test story three",
      "status": "blocked",
      "priority": 3,
      "depends_on": []
    }
  ]
}
PRDEOF
}

# Create sample config
create_sample_config() {
    local file="${1:-${TEST_DIR}/.ralph-ultra/config.json}"
    mkdir -p "$(dirname "$file")"

    cat > "$file" <<'CFGEOF'
{
  "version": "1.0.0",
  "tool": "claude",
  "security": {
    "mode": "standard"
  },
  "loop": {
    "max_iterations": 20,
    "backoff_base": 2,
    "circuit_breaker": 3
  }
}
CFGEOF
}

# Assert file exists
assert_file_exists() {
    local file="$1"
    if [[ ! -f "$file" ]]; then
        echo "Expected file to exist: $file" >&2
        return 1
    fi
}

# Assert directory exists
assert_dir_exists() {
    local dir="$1"
    if [[ ! -d "$dir" ]]; then
        echo "Expected directory to exist: $dir" >&2
        return 1
    fi
}

# Assert file does not exist
assert_file_not_exists() {
    local file="$1"
    if [[ -f "$file" ]]; then
        echo "Expected file to not exist: $file" >&2
        return 1
    fi
}

# Assert JSON is valid
assert_valid_json() {
    local file="$1"
    if ! jq -e '.' "$file" >/dev/null 2>&1; then
        echo "Expected valid JSON in: $file" >&2
        return 1
    fi
}

# Assert last `run` succeeded (exit code 0)
assert_success() {
    if [[ "$status" -ne 0 ]]; then
        echo "Expected success (exit 0) but got exit code: $status" >&2
        echo "Output: $output" >&2
        return 1
    fi
}

# Assert last `run` failed (exit code != 0)
assert_failure() {
    if [[ "$status" -eq 0 ]]; then
        echo "Expected failure (exit != 0) but got exit code: 0" >&2
        echo "Output: $output" >&2
        return 1
    fi
}

# Assert output equals exact string
assert_output() {
    local expected="$1"
    if [[ "$output" != "$expected" ]]; then
        echo "Expected output: $expected" >&2
        echo "Actual output: $output" >&2
        return 1
    fi
}

# Assert output contains string
assert_output_contains() {
    local expected="$1"
    if [[ "$output" != *"$expected"* ]]; then
        echo "Expected output to contain: $expected" >&2
        echo "Actual output: $output" >&2
        return 1
    fi
}

# Assert output does not contain string
assert_output_not_contains() {
    local unexpected="$1"
    if [[ "$output" == *"$unexpected"* ]]; then
        echo "Expected output to NOT contain: $unexpected" >&2
        echo "Actual output: $output" >&2
        return 1
    fi
}
