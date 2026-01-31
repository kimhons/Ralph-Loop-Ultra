#!/usr/bin/env bash
# Ralph Ultra - Safe JSON Operations
# ALL JSON construction MUST go through this module
# Zero string interpolation for JSON. Uses jq exclusively.
#
# Usage: source this file, then use ru_json_* functions
# Requires: jq (tested at source time)

set -euo pipefail

# Check jq is available (called once at source time)
_ru_json_check_jq() {
    if ! command -v jq &>/dev/null; then
        echo "Error: jq is required but not installed" >&2
        echo "Install with: brew install jq (macOS) or apt-get install jq (Linux)" >&2
        return 1
    fi
    return 0
}

# Verify jq on source
_ru_json_check_jq || return 1

# Read a value from a JSON file
# Usage: ru_json_get file.json '.path.to.value'
# Outputs: value to stdout
# Returns: 0 on success, 1 if file missing or parse error
ru_json_get() {
    local file="$1"
    local filter="$2"

    if [[ ! -f "$file" ]]; then
        echo "Error: JSON file not found: $file" >&2
        return 1
    fi

    if ! jq -e "$filter" "$file" 2>/dev/null; then
        echo "Error: Failed to parse JSON or filter invalid: $filter" >&2
        return 1
    fi
}

# Set a value in a JSON file (in-place update)
# Value is treated as a STRING
# Usage: ru_json_set file.json '.path.to.value' 'new value'
# Uses a temp file + mv for atomic writes
ru_json_set() {
    local file="$1"
    local filter="$2"
    local value="$3"

    if [[ ! -f "$file" ]]; then
        echo "Error: JSON file not found: $file" >&2
        return 1
    fi

    local tmp
    tmp="$(mktemp "${TMPDIR:-/tmp}/ralph-ultra-json.XXXXXX")"

    if ! jq --arg val "$value" "${filter} = \$val" "$file" > "$tmp" 2>/dev/null; then
        echo "Error: Failed to set value in JSON: $filter" >&2
        rm -f "$tmp"
        return 1
    fi

    mv "$tmp" "$file"
}

# Set a raw/non-string value (boolean, number, null, object)
# Value is treated as RAW JSON (not quoted)
# Usage: ru_json_set_raw file.json '.path.to.value' 'true'
# Usage: ru_json_set_raw file.json '.path.to.value' '42'
# Usage: ru_json_set_raw file.json '.path.to.value' '{"key":"val"}'
ru_json_set_raw() {
    local file="$1"
    local filter="$2"
    local value="$3"

    if [[ ! -f "$file" ]]; then
        echo "Error: JSON file not found: $file" >&2
        return 1
    fi

    local tmp
    tmp="$(mktemp "${TMPDIR:-/tmp}/ralph-ultra-json.XXXXXX")"

    if ! jq --argjson val "$value" "${filter} = \$val" "$file" > "$tmp" 2>/dev/null; then
        echo "Error: Failed to set raw value in JSON: $filter = $value" >&2
        rm -f "$tmp"
        return 1
    fi

    mv "$tmp" "$file"
}

# Create a JSON object from key-value pairs
# Usage: ru_json_create "name" "test" "version" "1.0" "active" "true"
# Output: {"name":"test","version":"1.0","active":"true"}
# All values are treated as STRINGS
ru_json_create() {
    if [[ $(($# % 2)) -ne 0 ]]; then
        echo "Error: ru_json_create requires an even number of arguments (key-value pairs)" >&2
        return 1
    fi

    local args=()
    local jq_expr="{"

    while [[ $# -gt 0 ]]; do
        local key="$1"
        local val="$2"
        shift 2

        args+=("--arg" "val_${key}" "$val")

        if [[ "${jq_expr}" == "{" ]]; then
            jq_expr="${jq_expr}\"${key}\": \$val_${key}"
        else
            jq_expr="${jq_expr}, \"${key}\": \$val_${key}"
        fi
    done

    jq_expr="${jq_expr}}"

    jq -n "${args[@]}" "$jq_expr"
}

# Create a JSON array from values
# Usage: ru_json_array "val1" "val2" "val3"
# Output: ["val1","val2","val3"]
# All values are treated as STRINGS
ru_json_array() {
    if [[ $# -eq 0 ]]; then
        echo "[]"
        return
    fi

    local args=()
    local i=0

    for val in "$@"; do
        args+=("--arg" "val${i}" "$val")
        ((i++))
    done

    # Build array: [$val0, $val1, $val2, ...]
    local jq_expr="["
    for ((j=0; j<i; j++)); do
        if [[ $j -gt 0 ]]; then
            jq_expr="${jq_expr}, "
        fi
        jq_expr="${jq_expr}\$val${j}"
    done
    jq_expr="${jq_expr}]"

    jq -n "${args[@]}" "$jq_expr"
}

# Merge two JSON files (overlay wins on conflicts)
# Usage: ru_json_merge base.json overlay.json
# Output: merged JSON to stdout
ru_json_merge() {
    local base="$1"
    local overlay="$2"

    if [[ ! -f "$base" ]]; then
        echo "Error: Base JSON file not found: $base" >&2
        return 1
    fi

    if [[ ! -f "$overlay" ]]; then
        echo "Error: Overlay JSON file not found: $overlay" >&2
        return 1
    fi

    if ! jq -s '.[0] * .[1]' "$base" "$overlay" 2>/dev/null; then
        echo "Error: Failed to merge JSON files" >&2
        return 1
    fi
}

# Append an object to an array in a JSON file
# Usage: ru_json_array_append file.json '.userStories' '{"id":"US-005","title":"New story"}'
# The appended value must be valid JSON
ru_json_array_append() {
    local file="$1"
    local path="$2"
    local value="$3"

    if [[ ! -f "$file" ]]; then
        echo "Error: JSON file not found: $file" >&2
        return 1
    fi

    # Validate the value is valid JSON
    if ! echo "$value" | jq -e '.' &>/dev/null; then
        echo "Error: Invalid JSON value to append: $value" >&2
        return 1
    fi

    local tmp
    tmp="$(mktemp "${TMPDIR:-/tmp}/ralph-ultra-json.XXXXXX")"

    if ! jq --argjson item "$value" "${path} += [\$item]" "$file" > "$tmp" 2>/dev/null; then
        echo "Error: Failed to append to array at: $path" >&2
        rm -f "$tmp"
        return 1
    fi

    mv "$tmp" "$file"
}

# Count elements in a JSON array
# Usage: ru_json_array_count file.json '.userStories'
# Output: count as integer
ru_json_array_count() {
    local file="$1"
    local path="$2"

    if [[ ! -f "$file" ]]; then
        echo "Error: JSON file not found: $file" >&2
        return 1
    fi

    if ! jq -r "${path} | length" "$file" 2>/dev/null; then
        echo "Error: Failed to count array at: $path" >&2
        return 1
    fi
}

# Filter array elements
# Usage: ru_json_array_filter file.json '.userStories' 'select(.passes == false)'
# Output: filtered array elements as JSON stream
ru_json_array_filter() {
    local file="$1"
    local path="$2"
    local filter="$3"

    if [[ ! -f "$file" ]]; then
        echo "Error: JSON file not found: $file" >&2
        return 1
    fi

    if ! jq "${path}[] | ${filter}" "$file" 2>/dev/null; then
        echo "Error: Failed to filter array at: $path with filter: $filter" >&2
        return 1
    fi
}

# Pretty print JSON file
# Usage: ru_json_pretty file.json
ru_json_pretty() {
    local file="$1"

    if [[ ! -f "$file" ]]; then
        echo "Error: JSON file not found: $file" >&2
        return 1
    fi

    jq '.' "$file"
}

# Validate JSON file is parseable
# Usage: ru_json_is_valid file.json
# Returns: 0 if valid JSON, 1 if not
ru_json_is_valid() {
    local file="$1"

    if [[ ! -f "$file" ]]; then
        return 1
    fi

    jq -e '.' "$file" &>/dev/null
}

# Create a new empty JSON object file
# Usage: ru_json_create_file file.json
ru_json_create_file() {
    local file="$1"

    echo '{}' | jq '.' > "$file"
}

# Create a new empty JSON array file
# Usage: ru_json_create_array_file file.json
ru_json_create_array_file() {
    local file="$1"

    echo '[]' | jq '.' > "$file"
}

# Safe JSON object creation with mixed types
# Usage: ru_json_create_typed key1:string:value1 key2:number:42 key3:bool:true key4:null
# Types: string, number, bool, null, raw (for objects/arrays)
ru_json_create_typed() {
    local args=()
    local jq_expr="{"
    local first=true

    for arg in "$@"; do
        # Parse key:type:value format
        local key type value
        key="$(echo "$arg" | cut -d: -f1)"
        type="$(echo "$arg" | cut -d: -f2)"
        value="$(echo "$arg" | cut -d: -f3-)"

        if [[ -z "$key" ]] || [[ -z "$type" ]]; then
            echo "Error: Invalid argument format: $arg (expected key:type:value)" >&2
            return 1
        fi

        if [[ "$first" == true ]]; then
            first=false
        else
            jq_expr="${jq_expr}, "
        fi

        case "$type" in
            string)
                args+=("--arg" "val_${key}" "$value")
                jq_expr="${jq_expr}\"${key}\": \$val_${key}"
                ;;
            number|bool|null|raw)
                args+=("--argjson" "val_${key}" "$value")
                jq_expr="${jq_expr}\"${key}\": \$val_${key}"
                ;;
            *)
                echo "Error: Unknown type: $type (use string, number, bool, null, or raw)" >&2
                return 1
                ;;
        esac
    done

    jq_expr="${jq_expr}}"

    jq -n "${args[@]}" "$jq_expr"
}

# Export all functions for subshells
export -f ru_json_get
export -f ru_json_set
export -f ru_json_set_raw
export -f ru_json_create
export -f ru_json_array
export -f ru_json_merge
export -f ru_json_array_append
export -f ru_json_array_count
export -f ru_json_array_filter
export -f ru_json_pretty
export -f ru_json_is_valid
export -f ru_json_create_file
export -f ru_json_create_array_file
export -f ru_json_create_typed
