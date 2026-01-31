#!/usr/bin/env bats
# BATS test suite for init.sh module
# Tests project initialization, fix integration, skill deployment, and project checks

load test_helper

setup() {
    create_test_dir
    source "${RALPH_ULTRA_HOME}/lib/core/init.sh"
    ru_log_init "${TEST_DIR}/session"
}

teardown() {
    cleanup_test_dir
}

# Test 1: init_check_project returns 0 when .ralph-ultra/config.json exists
@test "ru_init_check_project returns 0 when config exists" {
    create_sample_config

    run ru_init_check_project

    [ "$status" -eq 0 ]
}

# Test 2: init_check_project returns 1 for empty directory
@test "ru_init_check_project returns 1 for empty directory" {
    # TEST_DIR is already empty from setup

    run ru_init_check_project

    [ "$status" -eq 1 ]
}

# Test 3: init_fix creates .ralph-ultra directory structure when project detected
@test "ru_init_fix creates .ralph-ultra directory structure" {
    # Create package.json to signal node project
    echo '{"name":"test"}' > "${TEST_DIR}/package.json"

    run ru_init_fix "${TEST_DIR}"

    [ "$status" -eq 0 ]
    assert_dir_exists "${TEST_DIR}/.ralph-ultra"
    assert_dir_exists "${TEST_DIR}/.ralph-ultra/skills"
    assert_dir_exists "${TEST_DIR}/.ralph-ultra/sessions"
    assert_dir_exists "${TEST_DIR}/.ralph-ultra/baselines"
    assert_dir_exists "${TEST_DIR}/.ralph-ultra/cache"
}

# Test 4: init_fix creates config.json
@test "ru_init_fix creates valid config.json" {
    # Create package.json to signal node project
    echo '{"name":"test"}' > "${TEST_DIR}/package.json"

    run ru_init_fix "${TEST_DIR}"

    [ "$status" -eq 0 ]
    assert_file_exists "${TEST_DIR}/.ralph-ultra/config.json"
    assert_valid_json "${TEST_DIR}/.ralph-ultra/config.json"
}

# Test 5: init_fix creates prd.json
@test "ru_init_fix creates valid prd.json" {
    # Create package.json to signal node project
    echo '{"name":"test"}' > "${TEST_DIR}/package.json"

    run ru_init_fix "${TEST_DIR}"

    [ "$status" -eq 0 ]
    assert_file_exists "${TEST_DIR}/.ralph-ultra/prd.json"
    assert_valid_json "${TEST_DIR}/.ralph-ultra/prd.json"
}

# Test 6: init_fix creates sessions/ directory
@test "ru_init_fix creates sessions directory" {
    # Create package.json to signal node project
    echo '{"name":"test"}' > "${TEST_DIR}/package.json"

    run ru_init_fix "${TEST_DIR}"

    [ "$status" -eq 0 ]
    assert_dir_exists "${TEST_DIR}/.ralph-ultra/sessions"
}

# Test 7: init_fix creates cache/ directory
@test "ru_init_fix creates cache directory" {
    # Create package.json to signal node project
    echo '{"name":"test"}' > "${TEST_DIR}/package.json"

    run ru_init_fix "${TEST_DIR}"

    [ "$status" -eq 0 ]
    assert_dir_exists "${TEST_DIR}/.ralph-ultra/cache"
}

# Test 8: init_fix fails for directory with no recognizable project files
@test "ru_init_fix fails when no project files detected" {
    # TEST_DIR is empty - no package.json, pyproject.toml, etc.

    run ru_init_fix "${TEST_DIR}"

    [ "$status" -eq 1 ]
}

# Test 9: init_deploy_skills creates manifest.json in .ralph-ultra/skills/
@test "ru_init_deploy_skills creates manifest.json" {
    mkdir -p "${TEST_DIR}/.ralph-ultra/skills"
    cd "${TEST_DIR}"

    run ru_init_deploy_skills

    [ "$status" -eq 0 ]
    assert_file_exists "${TEST_DIR}/.ralph-ultra/skills/manifest.json"
}

# Test 10: init_deploy_skills manifest is valid JSON
@test "ru_init_deploy_skills creates valid JSON manifest" {
    mkdir -p "${TEST_DIR}/.ralph-ultra/skills"
    cd "${TEST_DIR}"

    run ru_init_deploy_skills

    [ "$status" -eq 0 ]
    assert_file_exists "${TEST_DIR}/.ralph-ultra/skills/manifest.json"
    assert_valid_json "${TEST_DIR}/.ralph-ultra/skills/manifest.json"
}
