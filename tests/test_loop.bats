#!/usr/bin/env bats
# Tests for lib/core/loop.sh - Main loop engine

load test_helper

setup() {
    create_test_dir
    source "${RALPH_ULTRA_HOME}/lib/core/loop.sh"
    create_sample_prd
    create_sample_config
    mkdir -p "${TEST_DIR}/.ralph-ultra/sessions/current"
    echo '{}' > "${TEST_DIR}/.ralph-ultra/sessions/current/failures.json"
}

teardown() {
    cleanup_test_dir
}

# Test 1: pick_story selects US-001 (first todo story)
@test "pick_story selects first todo story US-001" {
    run ru_loop_pick_story "${TEST_DIR}"

    [ "$status" -eq 0 ]
    [ "$output" = "US-001" ]
}

# Test 2: pick_story skips done stories
@test "pick_story skips done stories" {
    # Mark US-001 as done in PRD
    local prd_file="${TEST_DIR}/.ralph-ultra/prd.json"
    local tmp_prd
    tmp_prd=$(jq '(.stories[] | select(.id == "US-001")).status = "done"' "$prd_file")
    echo "$tmp_prd" > "$prd_file"

    run ru_loop_pick_story "${TEST_DIR}"

    [ "$status" -eq 0 ]
    # Should return empty or US-003 (but US-003 is blocked, so should be empty)
    [ "$output" != "US-001" ]
    [ "$output" != "US-002" ]  # US-002 is already done
}

# Test 3: pick_story skips blocked stories
@test "pick_story skips blocked stories" {
    run ru_loop_pick_story "${TEST_DIR}"

    [ "$status" -eq 0 ]
    # Should not pick US-003 since it's blocked
    [ "$output" != "US-003" ]
}

# Test 4: build_prompt includes story ID
@test "build_prompt includes story ID" {
    run ru_loop_build_prompt "${TEST_DIR}" "US-001" "1"

    [ "$status" -eq 0 ]
    [[ "$output" == *"US-001"* ]]
}

# Test 5: build_prompt includes iteration number
@test "build_prompt includes iteration number" {
    run ru_loop_build_prompt "${TEST_DIR}" "US-001" "5"

    [ "$status" -eq 0 ]
    [[ "$output" == *"Iteration: 5"* ]]
}

# Test 6: check_completion succeeds with marker + done status
@test "check_completion succeeds with marker and done status" {
    local output_file="${TEST_DIR}/output.txt"
    echo "<promise>COMPLETE</promise>" > "$output_file"

    # Update PRD to mark US-001 as done
    local prd_file="${TEST_DIR}/.ralph-ultra/prd.json"
    local tmp_prd
    tmp_prd=$(jq '(.stories[] | select(.id == "US-001")).status = "done"' "$prd_file")
    echo "$tmp_prd" > "$prd_file"

    run ru_loop_check_completion "${TEST_DIR}" "US-001" "$output_file"

    [ "$status" -eq 0 ]
}

# Test 7: check_completion fails without marker
@test "check_completion fails without completion marker" {
    local output_file="${TEST_DIR}/output.txt"
    echo "Some regular output without marker" > "$output_file"

    # Even if status is done, should fail without marker
    local prd_file="${TEST_DIR}/.ralph-ultra/prd.json"
    local tmp_prd
    tmp_prd=$(jq '(.stories[] | select(.id == "US-001")).status = "done"' "$prd_file")
    echo "$tmp_prd" > "$prd_file"

    run ru_loop_check_completion "${TEST_DIR}" "US-001" "$output_file"

    [ "$status" -eq 1 ]
}

# Test 8: checkpoint saves iteration and story to JSON
@test "checkpoint saves iteration and story to checkpoint.json" {
    local checkpoint_file="${TEST_DIR}/.ralph-ultra/sessions/current/checkpoint.json"
    echo '{}' > "$checkpoint_file"

    ru_loop_checkpoint "${TEST_DIR}" "3" "US-001"

    assert_file_exists "$checkpoint_file"
    assert_valid_json "$checkpoint_file"

    # Verify iteration saved
    local iteration
    iteration=$(jq -r '.iteration' "$checkpoint_file")
    [ "$iteration" = "3" ]

    # Verify story saved
    local story
    story=$(jq -r '.current_story' "$checkpoint_file")
    [ "$story" = "US-001" ]
}

# Test 9: resume detects existing checkpoint
@test "resume detects existing valid checkpoint" {
    local checkpoint_file="${TEST_DIR}/.ralph-ultra/sessions/current/checkpoint.json"
    cat > "$checkpoint_file" <<EOF
{
  "iteration": 2,
  "current_story": "US-001",
  "last_checkpoint": "2026-01-31T12:00:00Z"
}
EOF

    run ru_loop_resume "${TEST_DIR}"

    [ "$status" -eq 0 ]
}

# Test 10: resume fails without checkpoint file
@test "resume fails without checkpoint file" {
    # Ensure checkpoint file doesn't exist
    local checkpoint_file="${TEST_DIR}/.ralph-ultra/sessions/current/checkpoint.json"
    rm -f "$checkpoint_file"

    run ru_loop_resume "${TEST_DIR}"

    [ "$status" -eq 1 ]
}
