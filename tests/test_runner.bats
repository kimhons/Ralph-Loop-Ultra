#!/usr/bin/env bats
# Tests for lib/skills/_runner.sh - Skill framework runner

load test_helper

setup() {
    create_test_dir
    source "${RALPH_ULTRA_HOME}/lib/core/logger.sh"
    ru_log_init "${TEST_DIR}/session"
    source "${RALPH_ULTRA_HOME}/lib/skills/_runner.sh"
    create_sample_config
}

teardown() {
    cleanup_test_dir
}

# Test 1: skill_discover finds skills in .ralph-ultra/skills/
@test "skill_discover finds skills in project skills directory" {
    create_mock_skill "my-test-skill"

    run ru_skill_discover "${TEST_DIR}"

    [ "$status" -eq 0 ]
    [[ "$output" == *"my-test-skill.sh"* ]]
}

# Test 2: skill_discover excludes _runner.sh
@test "skill_discover excludes _runner.sh from results" {
    create_mock_skill "valid-skill"
    mkdir -p "${TEST_DIR}/.ralph-ultra/skills"
    echo '#!/bin/bash' > "${TEST_DIR}/.ralph-ultra/skills/_runner.sh"

    run ru_skill_discover "${TEST_DIR}"

    [ "$status" -eq 0 ]
    [[ "$output" == *"valid-skill.sh"* ]]
    [[ "$output" != *"_runner.sh"* ]]
}

# Test 3: skill_validate accepts valid skill
@test "skill_validate accepts valid skill with all required functions" {
    create_mock_skill "valid-skill"
    local skill_path="${TEST_DIR}/.ralph-ultra/skills/valid-skill.sh"

    run ru_skill_validate "$skill_path"

    [ "$status" -eq 0 ]
}

# Test 4: skill_validate rejects skill missing skill_run
@test "skill_validate rejects skill missing skill_run function" {
    create_broken_skill "${TEST_DIR}/.ralph-ultra/skills/broken.sh"

    run ru_skill_validate "${TEST_DIR}/.ralph-ultra/skills/broken.sh"

    [ "$status" -eq 1 ]
}

# Test 5: skill_validate rejects non-sourceable file
@test "skill_validate rejects non-sourceable file" {
    mkdir -p "${TEST_DIR}/.ralph-ultra/skills"
    echo "not valid bash syntax {{{" > "${TEST_DIR}/.ralph-ultra/skills/invalid.sh"

    run ru_skill_validate "${TEST_DIR}/.ralph-ultra/skills/invalid.sh"

    [ "$status" -eq 1 ]
}

# Test 6: skill_find locates skill by name
@test "skill_find locates skill by name" {
    create_mock_skill "findable-skill"

    run ru_skill_find "findable-skill" "${TEST_DIR}"

    [ "$status" -eq 0 ]
    [[ "$output" == *"findable-skill.sh"* ]]
}

# Test 7: skill_find returns empty for nonexistent
@test "skill_find returns non-zero for nonexistent skill" {
    run ru_skill_find "does-not-exist" "${TEST_DIR}"

    [ "$status" -eq 1 ]
    [ -z "$output" ]
}

# Test 8: skill_run executes valid skill successfully
@test "skill_run executes valid skill successfully" {
    create_mock_skill "executable-skill"

    run ru_skill_run "executable-skill" "${TEST_DIR}"

    [ "$status" -eq 0 ]
    [[ "$output" == *"success"* ]]
}

# Test 9: skill_run fails on missing skill
@test "skill_run fails on missing skill" {
    run ru_skill_run "missing-skill" "${TEST_DIR}"

    [ "$status" -eq 1 ]
}

# Test 10: skill_run creates cache output file
@test "skill_run creates cache output file" {
    create_mock_skill "caching-skill"

    run ru_skill_run "caching-skill" "${TEST_DIR}"

    [ "$status" -eq 0 ]
    [ -f "${TEST_DIR}/.ralph-ultra/cache/caching-skill.json" ]
}

# Test 11: skill_list returns skill information
@test "skill_list returns skill information" {
    create_mock_skill "listed-skill"

    # skill_list outputs JSON to stdout and log messages to stderr
    # Filter to only the last line which should be the JSON array
    local result
    result=$(ru_skill_list "${TEST_DIR}" 2>/dev/null | tail -n1) || true

    # Should produce some output (may be JSON array or empty)
    [ -n "$result" ]
}

# Test 12: mock skill output is valid JSON
@test "mock skill output is valid JSON" {
    create_mock_skill "json-skill"

    run ru_skill_run "json-skill" "${TEST_DIR}"

    [ "$status" -eq 0 ]
    # Validate the cached output is valid JSON
    jq -e '.' "${TEST_DIR}/.ralph-ultra/cache/json-skill.json" > /dev/null
}

# Test 13: Multiple skills discovered correctly
@test "multiple skills discovered correctly" {
    create_mock_skill "skill-one"
    create_mock_skill "skill-two"

    # Count discovered .sh files
    local discovered
    discovered=$(ru_skill_discover "${TEST_DIR}" | grep -c '\.sh$')

    [ "$discovered" -ge 2 ]
}
