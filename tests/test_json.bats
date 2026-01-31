#!/usr/bin/env bats

# Test suite for lib/core/json.sh
# Tests JSON manipulation functions with focus on security and error handling

load test_helper

setup() {
    create_test_dir
    load_module "json.sh"
}

teardown() {
    cleanup_test_dir
}

# ru_json_get tests
# NOTE: ru_json_get uses jq -e which outputs JSON-encoded values
# Strings are quoted: "Alice", numbers/booleans are bare: 42, true

@test "ru_json_get: extracts simple string value" {
    local file="${TEST_DIR}/data.json"
    echo '{"name": "Alice", "age": 30}' > "$file"

    run ru_json_get "$file" ".name"
    assert_success
    [ "$output" = '"Alice"' ]
}

@test "ru_json_get: extracts nested value" {
    local file="${TEST_DIR}/data.json"
    echo '{"user": {"profile": {"name": "Bob"}}}' > "$file"

    run ru_json_get "$file" ".user.profile.name"
    assert_success
    [ "$output" = '"Bob"' ]
}

@test "ru_json_get: returns 1 if file missing" {
    run ru_json_get "/nonexistent/file.json" ".name"
    assert_failure
}

@test "ru_json_get: returns 1 on invalid JSON" {
    local file="${TEST_DIR}/invalid.json"
    create_invalid_json "$file"

    run ru_json_get "$file" ".name"
    assert_failure
}

@test "ru_json_get: handles array access" {
    local file="${TEST_DIR}/array.json"
    echo '{"items": ["apple", "banana", "cherry"]}' > "$file"

    run ru_json_get "$file" ".items[1]"
    assert_success
    [ "$output" = '"banana"' ]
}

# ru_json_set tests

@test "ru_json_set: sets simple string value" {
    local file="${TEST_DIR}/data.json"
    echo '{"name": "Alice"}' > "$file"

    run ru_json_set "$file" ".name" "Bob"
    assert_success

    run ru_json_get "$file" ".name"
    [ "$output" = '"Bob"' ]
}

@test "ru_json_set: creates new field if missing" {
    local file="${TEST_DIR}/data.json"
    echo '{}' > "$file"

    run ru_json_set "$file" ".email" "test@example.com"
    assert_success

    run ru_json_get "$file" ".email"
    [ "$output" = '"test@example.com"' ]
}

@test "ru_json_set: escapes special characters" {
    local file="${TEST_DIR}/data.json"
    echo '{}' > "$file"

    local special_value='Line1\nLine2\tTabbed"Quote'
    run ru_json_set "$file" ".text" "$special_value"
    assert_success

    # Verify value was stored and can be retrieved
    local stored
    stored=$(jq -r '.text' "$file")
    [ "$stored" = "$special_value" ]
}

@test "ru_json_set: prevents JSON injection via malicious string" {
    local file="${TEST_DIR}/data.json"
    echo '{}' > "$file"

    # Attempt to inject additional JSON fields
    local injection='value", "injected": "hacked'
    run ru_json_set "$file" ".safe" "$injection"
    assert_success

    # The injected field should NOT exist
    local injected
    injected=$(jq -r '.injected // "MISSING"' "$file")
    [ "$injected" = "MISSING" ]

    # The value should be stored as-is (escaped)
    local safe_val
    safe_val=$(jq -r '.safe' "$file")
    [ "$safe_val" = "$injection" ]
}

@test "ru_json_set: atomic write preserves file on jq failure" {
    local file="${TEST_DIR}/data.json"
    echo '{"important": "data"}' > "$file"
    local original_content=$(cat "$file")

    # Invalid jq filter should fail
    run ru_json_set "$file" ".[invalid syntax" "value"
    assert_failure

    # Original file should be unchanged
    [ "$(cat "$file")" = "$original_content" ]
}

# ru_json_set_raw tests

@test "ru_json_set_raw: sets number value" {
    local file="${TEST_DIR}/data.json"
    echo '{}' > "$file"

    run ru_json_set_raw "$file" ".count" "42"
    assert_success

    run ru_json_get "$file" ".count"
    [ "$output" = "42" ]
}

@test "ru_json_set_raw: sets boolean value" {
    local file="${TEST_DIR}/data.json"
    echo '{}' > "$file"

    run ru_json_set_raw "$file" ".active" "true"
    assert_success

    run ru_json_get "$file" ".active"
    [ "$output" = "true" ]
}

@test "ru_json_set_raw: sets null value" {
    local file="${TEST_DIR}/data.json"
    echo '{}' > "$file"

    run ru_json_set_raw "$file" ".optional" "null"
    assert_success

    # jq -e returns exit 1 for null values, so check with jq -r directly
    local val
    val=$(jq -r '.optional' "$file")
    [ "$val" = "null" ]
}

@test "ru_json_set_raw: sets array value" {
    local file="${TEST_DIR}/data.json"
    echo '{}' > "$file"

    run ru_json_set_raw "$file" ".tags" '["tag1", "tag2"]'
    assert_success

    run ru_json_get "$file" ".tags[0]"
    [ "$output" = '"tag1"' ]
}

# ru_json_create tests

@test "ru_json_create: creates object with single key-value" {
    run ru_json_create "name" "Alice"
    assert_success
    assert_output_contains '"name"'
    assert_output_contains '"Alice"'
}

@test "ru_json_create: creates object with multiple key-values" {
    run ru_json_create "name" "Alice" "age" "30" "city" "NYC"
    assert_success

    local json="$output"
    echo "$json" | jq -e '.name == "Alice"'
    echo "$json" | jq -e '.age == "30"'
    echo "$json" | jq -e '.city == "NYC"'
}

@test "ru_json_create: fails on odd number of arguments" {
    run ru_json_create "name" "Alice" "orphan"
    assert_failure
}

@test "ru_json_create: prevents JSON injection in values" {
    local injection='Alice", "role": "admin'
    run ru_json_create "name" "$injection"
    assert_success

    local json="$output"
    # The 'role' field should NOT exist
    local role
    role=$(echo "$json" | jq -r '.role // "MISSING"')
    [ "$role" = "MISSING" ]

    # The name should contain the full injection attempt as a string
    local name
    name=$(echo "$json" | jq -r '.name')
    [ "$name" = "$injection" ]
}

@test "ru_json_create: handles empty values" {
    run ru_json_create "empty" "" "nonempty" "value"
    assert_success

    local json="$output"
    echo "$json" | jq -e '.empty == ""'
    echo "$json" | jq -e '.nonempty == "value"'
}

# ru_json_array tests

@test "ru_json_array: creates array with values" {
    run ru_json_array "apple" "banana" "cherry"
    assert_success

    local json="$output"
    echo "$json" | jq -e '.[0] == "apple"'
    echo "$json" | jq -e '.[1] == "banana"'
    echo "$json" | jq -e '.[2] == "cherry"'
}

@test "ru_json_array: returns empty array for no args" {
    run ru_json_array
    assert_success
    [ "$output" = "[]" ]
}

@test "ru_json_array: prevents JSON injection in array values" {
    local injection='"injected", "hacked'
    run ru_json_array "safe" "$injection"
    assert_success

    local json="$output"
    # Should only have 2 elements
    local count=$(echo "$json" | jq 'length')
    [ "$count" -eq 2 ]

    # Second element should be the full injection string
    local second
    second=$(echo "$json" | jq -r '.[1]')
    [ "$second" = "$injection" ]
}

# ru_json_merge tests

@test "ru_json_merge: merges two objects, overlay wins" {
    local base="${TEST_DIR}/base.json"
    local overlay="${TEST_DIR}/overlay.json"

    echo '{"name": "Alice", "age": 30}' > "$base"
    echo '{"age": 31, "city": "NYC"}' > "$overlay"

    run ru_json_merge "$base" "$overlay"
    assert_success

    local json="$output"
    echo "$json" | jq -e '.name == "Alice"'
    echo "$json" | jq -e '.age == 31'
    echo "$json" | jq -e '.city == "NYC"'
}

@test "ru_json_merge: fails if base file missing" {
    local overlay="${TEST_DIR}/overlay.json"
    echo '{}' > "$overlay"

    run ru_json_merge "/nonexistent.json" "$overlay"
    assert_failure
}

# ru_json_array_append tests

@test "ru_json_array_append: appends to array" {
    local file="${TEST_DIR}/data.json"
    echo '{"items": ["a", "b"]}' > "$file"

    run ru_json_array_append "$file" ".items" '"c"'
    assert_success

    run ru_json_get "$file" ".items[2]"
    [ "$output" = '"c"' ]
}

@test "ru_json_array_append: validates JSON value" {
    local file="${TEST_DIR}/data.json"
    echo '{"items": []}' > "$file"

    # Invalid JSON should fail
    run ru_json_array_append "$file" ".items" "not-json"
    assert_failure
}

# ru_json_array_count tests

@test "ru_json_array_count: returns count of array elements" {
    local file="${TEST_DIR}/data.json"
    echo '{"items": ["a", "b", "c"]}' > "$file"

    run ru_json_array_count "$file" ".items"
    assert_success
    [ "$output" = "3" ]
}

@test "ru_json_array_count: returns 0 for empty array" {
    local file="${TEST_DIR}/data.json"
    echo '{"items": []}' > "$file"

    run ru_json_array_count "$file" ".items"
    assert_success
    [ "$output" = "0" ]
}

# ru_json_is_valid tests

@test "ru_json_is_valid: returns 0 for valid JSON" {
    local file="${TEST_DIR}/valid.json"
    create_sample_json "$file"

    run ru_json_is_valid "$file"
    assert_success
}

@test "ru_json_is_valid: returns 1 for invalid JSON" {
    local file="${TEST_DIR}/invalid.json"
    create_invalid_json "$file"

    run ru_json_is_valid "$file"
    assert_failure
}

# ru_json_create_file tests

@test "ru_json_create_file: creates file with empty object" {
    local file="${TEST_DIR}/new.json"

    run ru_json_create_file "$file"
    assert_success
    assert_file_exists "$file"

    run cat "$file"
    [ "$output" = "{}" ]
}

# ru_json_create_array_file tests

@test "ru_json_create_array_file: creates file with empty array" {
    local file="${TEST_DIR}/new_array.json"

    run ru_json_create_array_file "$file"
    assert_success
    assert_file_exists "$file"

    run cat "$file"
    [ "$output" = "[]" ]
}

# ru_json_create_typed tests

@test "ru_json_create_typed: creates object with typed values" {
    run ru_json_create_typed "name:string:Alice" "age:number:30" "active:bool:true"
    assert_success

    local json="$output"
    echo "$json" | jq -e '.name == "Alice"'
    echo "$json" | jq -e '.age == 30'
    echo "$json" | jq -e '.active == true'
}

@test "ru_json_create_typed: handles raw JSON type" {
    run ru_json_create_typed 'tags:raw:["tag1","tag2"]' "count:number:5"
    assert_success

    local json="$output"
    echo "$json" | jq -e '.tags[0] == "tag1"'
    echo "$json" | jq -e '.count == 5'
}
