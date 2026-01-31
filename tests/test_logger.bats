#!/usr/bin/env bats
# BATS test suite for logger.sh module

load test_helper

setup() {
    create_test_dir
    source "${RALPH_ULTRA_HOME}/lib/core/logger.sh"
    ru_log_init "${TEST_DIR}/session"
}

teardown() {
    cleanup_test_dir
}

# Helper to get last JSONL line
_get_last_jsonl_entry() {
    tail -n1 "${TEST_DIR}/session/log.jsonl"
}

@test "log_init creates log.jsonl file" {
    assert_file_exists "${TEST_DIR}/session/log.jsonl"
}

@test "log_info writes message to JSONL file" {
    ru_log_info "Test information message"

    local last_line
    last_line=$(_get_last_jsonl_entry)

    echo "$last_line" | jq -e '.msg' >/dev/null
    [[ $(echo "$last_line" | jq -r '.msg') == "Test information message" ]]
    [[ $(echo "$last_line" | jq -r '.level') == "info" ]]
}

@test "log_error includes error level in JSONL" {
    ru_log_error "Error occurred"

    local last_line
    last_line=$(_get_last_jsonl_entry)

    [[ $(echo "$last_line" | jq -r '.level') == "error" ]]
    [[ $(echo "$last_line" | jq -r '.msg') == "Error occurred" ]]
}

@test "log_debug is filtered when RU_LOG_LEVEL=info" {
    export RU_LOG_LEVEL=info

    local lines_before
    lines_before=$(wc -l < "${TEST_DIR}/session/log.jsonl" | tr -d ' ')

    ru_log_debug "This debug message should be filtered"

    local lines_after
    lines_after=$(wc -l < "${TEST_DIR}/session/log.jsonl" | tr -d ' ')

    [[ "$lines_after" -eq "$lines_before" ]]
}

@test "log_success creates success level entry" {
    ru_log_success "Operation completed successfully"

    local last_line
    last_line=$(_get_last_jsonl_entry)

    [[ $(echo "$last_line" | jq -r '.level') == "success" ]]
    [[ $(echo "$last_line" | jq -r '.msg') == "Operation completed successfully" ]]
}

@test "log with context includes ctx field in JSONL" {
    local context
    context=$(jq -n --arg key "value" --argjson num 42 '{key: $key, num: $num}')

    ru_log_info "Message with context" "$context"

    local last_line
    last_line=$(_get_last_jsonl_entry)

    echo "$last_line" | jq -e '.ctx' >/dev/null
    [[ $(echo "$last_line" | jq -r '.ctx.key') == "value" ]]
    [[ $(echo "$last_line" | jq -r '.ctx.num') == "42" ]]
}

@test "log_skill_start includes skill name in context" {
    ru_log_skill_start "test-skill"

    local last_line
    last_line=$(_get_last_jsonl_entry)

    [[ $(echo "$last_line" | jq -r '.ctx.skill') == "test-skill" ]]
    [[ $(echo "$last_line" | jq -r '.ctx.event') == "skill_start" ]]
}

@test "log_skill_end with exit_code 0 has status success" {
    ru_log_skill_end "test-skill" 0 5

    local last_line
    last_line=$(_get_last_jsonl_entry)

    [[ $(echo "$last_line" | jq -r '.ctx.status') == "success" ]]
    [[ $(echo "$last_line" | jq -r '.ctx.exit_code') == "0" ]]
    [[ $(echo "$last_line" | jq -r '.ctx.duration_seconds') == "5" ]]
}

@test "log_skill_end with exit_code 1 has status failure" {
    ru_log_skill_end "failed-skill" 1 3

    local last_line
    last_line=$(_get_last_jsonl_entry)

    [[ $(echo "$last_line" | jq -r '.ctx.status') == "failure" ]]
    [[ $(echo "$last_line" | jq -r '.ctx.exit_code') == "1" ]]
    [[ $(echo "$last_line" | jq -r '.level') == "error" ]]
}

@test "log_story_result includes result field" {
    ru_log_story_result "US-001" "pass" "All tests passed"

    local last_line
    last_line=$(_get_last_jsonl_entry)

    [[ $(echo "$last_line" | jq -r '.ctx.story_id') == "US-001" ]]
    [[ $(echo "$last_line" | jq -r '.ctx.result') == "pass" ]]
    [[ $(echo "$last_line" | jq -r '.ctx.notes') == "All tests passed" ]]
    [[ $(echo "$last_line" | jq -r '.ctx.event') == "story_result" ]]
}

@test "Every JSONL line is valid JSON" {
    ru_log_info "First message"
    ru_log_warn "Second message"
    ru_log_error "Third message"

    local line_num=0
    while IFS= read -r line; do
        line_num=$((line_num + 1))
        if [ -n "$line" ]; then
            echo "$line" | jq -e '.ts and .level and .msg' >/dev/null || {
                echo "Line $line_num is not valid JSONL: $line"
                return 1
            }
        fi
    done < "${TEST_DIR}/session/log.jsonl"

    [ "$line_num" -ge 4 ]
}

@test "JSONL entries include timestamp field" {
    ru_log_info "Test message"

    local last_line
    last_line=$(_get_last_jsonl_entry)

    local timestamp
    timestamp=$(echo "$last_line" | jq -r '.ts')

    [[ -n "$timestamp" ]]
    [[ "$timestamp" != "null" ]]
    [[ "$timestamp" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]]
}

@test "Log file is append-only" {
    local initial_count
    initial_count=$(wc -l < "${TEST_DIR}/session/log.jsonl" | tr -d ' ')

    ru_log_info "First append"
    ru_log_info "Second append"

    local final_count
    final_count=$(wc -l < "${TEST_DIR}/session/log.jsonl" | tr -d ' ')

    [[ "$final_count" -eq $((initial_count + 2)) ]]
}

@test "log_timer_start + sleep + log_timer_end measures duration" {
    ru_log_timer_start "test_timer"
    sleep 1
    local duration
    duration=$(ru_log_timer_end "test_timer")
    [[ "$duration" -ge 1 ]]
}

@test "log_timer_end fails for non-existent timer" {
    run ru_log_timer_end "nonexistent_timer"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"0"* ]]
}
