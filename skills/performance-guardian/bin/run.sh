#!/bin/bash
# performance-guardian: run.sh

set -e

BENCHMARK_COMMAND=$(grep -A1 "Benchmark Command" CLAUDE.md | tail -n1 | cut -d":" -f2- | xargs || echo "npm run benchmark")
BASELINE_FILE=$(grep -A1 "Baseline File" CLAUDE.md | tail -n1 | cut -d":" -f2- | xargs || echo ".ralph/performance.baseline.json")
REGRESSION_THRESHOLD=$(grep -A1 "Regression Threshold" CLAUDE.md | tail -n1 | cut -d":" -f2- | sed 's/%//' | xargs || echo 10)

# Establish baseline if it doesn't exist
if [ ! -f "$BASELINE_FILE" ]; then
    echo "Performance baseline not found. Establishing..."
    eval "$BENCHMARK_COMMAND" -- --json > "$BASELINE_FILE"
    echo "Baseline established."
fi

CURRENT_RESULTS_FILE=".ralph/performance.current.json"
eval "$BENCHMARK_COMMAND" -- --json > "$CURRENT_RESULTS_FILE"

# Compare current results to baseline
# This is a simplified example. A real implementation would use a more robust comparison script.

REGRESSION_DETECTED=false

for metric in $(jq -r 'keys[]' "$BASELINE_FILE"); do
    BASELINE_VALUE=$(jq -r --arg metric "$metric" '.[$metric]' "$BASELINE_FILE")
    CURRENT_VALUE=$(jq -r --arg metric "$metric" '.[$metric]' "$CURRENT_RESULTS_FILE")
    
    # Using bc for floating point arithmetic
    CHANGE=$(echo "($CURRENT_VALUE - $BASELINE_VALUE) / $BASELINE_VALUE * 100" | bc -l)
    
    if (( $(echo "$CHANGE > $REGRESSION_THRESHOLD" | bc -l) )); then
        echo "FAIL: Performance regression detected for metric '$metric'. Change: +${CHANGE}%. Threshold: ${REGRESSION_THRESHOLD}%."
        REGRESSION_DETECTED=true
    else
        echo "PASS: Metric '$metric' is within threshold. Change: ${CHANGE}%."
    fi
done

if [ "$REGRESSION_DETECTED" = true ]; then
    echo "Performance regression detected. Triggering self-correction loop..."
    exit 1
fi

echo "Performance check passed."
