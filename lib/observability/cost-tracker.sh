#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CORE_DIR="$(cd "$SCRIPT_DIR/../core" && pwd)"
source "$CORE_DIR/platform.sh"
source "$CORE_DIR/json.sh"
source "$CORE_DIR/logger.sh"

# Token and cost estimation for AI tool usage
# Tracks usage across models with configurable pricing

# Default rate table (per million tokens)
# Using indexed arrays for bash 3.2 compatibility
_RU_RATE_KEYS=("claude-sonnet-input" "claude-sonnet-output" "claude-opus-input" "claude-opus-output" "claude-haiku-input" "claude-haiku-output" "gpt-4o-input" "gpt-4o-output" "gpt-4-turbo-input" "gpt-4-turbo-output")
_RU_RATE_VALS=("3" "15" "15" "75" "0.25" "1.25" "2.50" "10" "10" "30")

# Lookup function for rates (bash 3.2 compatible)
_ru_get_rate() {
    local key="$1"
    local i
    for i in "${!_RU_RATE_KEYS[@]}"; do
        if [[ "${_RU_RATE_KEYS[$i]}" == "$key" ]]; then
            echo "${_RU_RATE_VALS[$i]}"
            return 0
        fi
    done
    echo "0"
    return 1
}

# ru_cost_init(project_dir) — Initialize cost tracking file
ru_cost_init() {
    local project_dir="$1"
    local session_dir="$project_dir/.ralph-ultra/sessions/current"

    if [[ ! -d "$session_dir" ]]; then
        ru_log_error "Session directory not found: $session_dir"
        return 1
    fi

    local costs_file="$session_dir/costs.json"

    # Initialize with empty array if file doesn't exist
    if [[ ! -f "$costs_file" ]]; then
        echo "[]" > "$costs_file"
        ru_log_debug "Initialized cost tracking: $costs_file"
    fi
}

# Get rate for model (checks config, falls back to default)
_cost_get_rate() {
    local project_dir="$1"
    local model="$2"
    local direction="$3"  # "input" or "output"

    local rate_key="${model}-${direction}"

    # Check config file for custom rates
    local config_file="$project_dir/.ralph-ultra/config.json"
    if [[ -f "$config_file" ]]; then
        local custom_rate
        custom_rate=$(jq -r ".cost.rates[\"$rate_key\"] // \"null\"" "$config_file" 2>/dev/null || echo "null")

        if [[ "$custom_rate" != "null" ]]; then
            echo "$custom_rate"
            return 0
        fi
    fi

    # Fall back to default rates
    if [[ -n "${DEFAULT_RATES[$rate_key]:-}" ]]; then
        echo "${DEFAULT_RATES[$rate_key]}"
    else
        # Unknown model, use conservative estimate (GPT-4 Turbo rates)
        if [[ "$direction" == "input" ]]; then
            echo "10"
        else
            echo "30"
        fi
    fi
}

# ru_cost_estimate(text) — Estimate token count from text
ru_cost_estimate() {
    local text="$1"

    # Heuristic: ~4 characters per token for English text
    local char_count
    char_count=$(echo -n "$text" | wc -c | tr -d ' ')

    local token_estimate=$((char_count / 4))

    # Minimum 1 token
    if [[ "$token_estimate" -eq 0 ]]; then
        token_estimate=1
    fi

    echo "$token_estimate"
}

# ru_cost_record(project_dir, model, input_tokens, output_tokens) — Record a cost entry
ru_cost_record() {
    local project_dir="$1"
    local model="$2"
    local input_tokens="$3"
    local output_tokens="$4"

    local session_dir="$project_dir/.ralph-ultra/sessions/current"
    local costs_file="$session_dir/costs.json"

    # Ensure costs file exists
    if [[ ! -f "$costs_file" ]]; then
        ru_cost_init "$project_dir"
    fi

    # Get rates
    local input_rate
    input_rate=$(_cost_get_rate "$project_dir" "$model" "input")

    local output_rate
    output_rate=$(_cost_get_rate "$project_dir" "$model" "output")

    # Calculate cost (rate is per million tokens)
    # Use bc for floating point math
    local input_cost
    input_cost=$(echo "scale=6; $input_tokens * $input_rate / 1000000" | bc)

    local output_cost
    output_cost=$(echo "scale=6; $output_tokens * $output_rate / 1000000" | bc)

    local total_cost
    total_cost=$(echo "scale=6; $input_cost + $output_cost" | bc)

    # Create entry
    local timestamp
    timestamp=$(date -u +"%Y-%m-%dT%H:%M:%SZ")

    local entry
    entry=$(jq -n \
        --arg ts "$timestamp" \
        --arg model "$model" \
        --argjson input_tokens "$input_tokens" \
        --argjson output_tokens "$output_tokens" \
        --arg input_rate "$input_rate" \
        --arg output_rate "$output_rate" \
        --arg input_cost "$input_cost" \
        --arg output_cost "$output_cost" \
        --arg total_cost "$total_cost" \
        '{
            timestamp: $ts,
            model: $model,
            input_tokens: $input_tokens,
            output_tokens: $output_tokens,
            input_rate: $input_rate,
            output_rate: $output_rate,
            input_cost: ($input_cost | tonumber),
            output_cost: ($output_cost | tonumber),
            cost: ($total_cost | tonumber)
        }')

    # Append to costs array
    local updated
    updated=$(jq --argjson entry "$entry" '. += [$entry]' "$costs_file")

    echo "$updated" > "$costs_file"

    ru_log_debug "Recorded cost: $model, $input_tokens in, $output_tokens out = \$$total_cost"
}

# ru_cost_format(amount) — Format as $X.XX string
ru_cost_format() {
    local amount="$1"
    printf "\$%.2f" "$amount"
}

# ru_cost_report(project_dir) — Generate cost summary
ru_cost_report() {
    local project_dir="$1"
    local session_dir="$project_dir/.ralph-ultra/sessions/current"
    local costs_file="$session_dir/costs.json"

    if [[ ! -f "$costs_file" ]]; then
        ru_log_error "No cost data found"
        echo "{}"
        return 1
    fi

    # Calculate totals
    local total_input_tokens
    total_input_tokens=$(jq '[.[] | .input_tokens] | add // 0' "$costs_file")

    local total_output_tokens
    total_output_tokens=$(jq '[.[] | .output_tokens] | add // 0' "$costs_file")

    local total_cost
    total_cost=$(jq '[.[] | .cost] | add // 0' "$costs_file")

    # Get iteration count
    local iteration_count=1
    if [[ -f "$session_dir/events.jsonl" ]]; then
        iteration_count=$(grep -c "iteration_start" "$session_dir/events.jsonl" 2>/dev/null || echo "1")
    fi

    # Get story count
    local story_count=1
    if [[ -f "$project_dir/.ralph-ultra/prd.json" ]]; then
        story_count=$(jq -r '.stories | length' "$project_dir/.ralph-ultra/prd.json" 2>/dev/null || echo "1")
    fi

    # Ensure minimum of 1 to avoid division by zero
    if [[ "$iteration_count" -eq 0 ]]; then iteration_count=1; fi
    if [[ "$story_count" -eq 0 ]]; then story_count=1; fi

    # Calculate averages
    local cost_per_iteration
    cost_per_iteration=$(echo "scale=6; $total_cost / $iteration_count" | bc)

    local cost_per_story
    cost_per_story=$(echo "scale=6; $total_cost / $story_count" | bc)

    # Cost breakdown by model
    local breakdown
    breakdown=$(jq -r '
        group_by(.model) |
        map({
            model: .[0].model,
            input_tokens: ([.[] | .input_tokens] | add),
            output_tokens: ([.[] | .output_tokens] | add),
            cost: ([.[] | .cost] | add)
        })
    ' "$costs_file")

    # Generate report JSON
    local report
    report=$(jq -n \
        --argjson total_input "$total_input_tokens" \
        --argjson total_output "$total_output_tokens" \
        --arg total_cost "$total_cost" \
        --arg cost_per_iteration "$cost_per_iteration" \
        --arg cost_per_story "$cost_per_story" \
        --argjson breakdown "$breakdown" \
        '{
            total_input_tokens: $total_input,
            total_output_tokens: $total_output,
            total_cost: ($total_cost | tonumber),
            cost_per_iteration: ($cost_per_iteration | tonumber),
            cost_per_story: ($cost_per_story | tonumber),
            breakdown_by_model: $breakdown
        }')

    echo "$report"
}

# Export functions
export -f ru_cost_init
export -f ru_cost_estimate
export -f ru_cost_record
export -f ru_cost_format
export -f ru_cost_report
