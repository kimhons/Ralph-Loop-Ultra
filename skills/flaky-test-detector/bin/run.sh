#!/bin/bash
# flaky-test-detector: run.sh

set -e

# Read configuration from CLAUDE.md (or use defaults)
# This part would be more robust with a proper config parser
TEST_COMMAND=$(grep -A1 "npm run test" CLAUDE.md | tail -n1 | cut -d':' -f2- | xargs || echo "npm run test")
NUM_RUNS=$(grep -A1 "Number of Test Runs" CLAUDE.md | tail -n1 | cut -d':' -f2- | xargs || echo 5)

RESULTS_DIR=".ralph/test_results"
mkdir -p "$RESULTS_DIR"

echo "Running test suite $NUM_RUNS times..."

for i in $(seq 1 "$NUM_RUNS"); do
    echo "Run $i/$NUM_RUNS..."
    # Assumes a JSON reporter is configured for the test command
    eval "$TEST_COMMAND" -- --json --outputFile="$RESULTS_DIR/run_$i.json" || true # Continue even if tests fail
done

# Analyze the results (this is a simplified example)
# A more robust solution would use a dedicated script (e.g., Python) for analysis

FAILED_TESTS=$(cat "$RESULTS_DIR"/*.json | jq -r '.testResults[].assertionResults[] | select(.status == "failed") | .fullName' | sort | uniq)

FLAKY_TESTS=""

for test in $FAILED_TESTS; do
    PASS_COUNT=0
    FAIL_COUNT=0
    for i in $(seq 1 "$NUM_RUNS"); do
        if grep -q "$test" "$RESULTS_DIR/run_$i.json"; then
            STATUS=$(cat "$RESULTS_DIR/run_$i.json" | jq -r --arg test "$test" '.testResults[].assertionResults[] | select(.fullName == $test) | .status')
            if [ "$STATUS" == "failed" ]; then
                FAIL_COUNT=$((FAIL_COUNT + 1))
            else
                PASS_COUNT=$((PASS_COUNT + 1))
            fi
        else
            PASS_COUNT=$((PASS_COUNT + 1))
        fi
    done

    if [ "$PASS_COUNT" -gt 0 ] && [ "$FAIL_COUNT" -gt 0 ]; then
        FLAKY_TESTS="$FLAKY_TESTS\n$test"
    fi
done

if [ -z "$FLAKY_TESTS" ]; then
    echo "No flaky tests detected."
    exit 0
fi

echo "Flaky tests detected:"
echo -e "$FLAKY_TESTS"

# Here, you would typically trigger the quarantining and PRD update logic
# For now, we just report them.

# Example of invoking the analyzer sub-agent
# claude --print "$(cat ../prompts/analyzer_prompt.md)" --data "$FLAKY_TESTS"
