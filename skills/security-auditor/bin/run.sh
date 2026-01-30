#!/bin/bash
# security-auditor: run.sh

set -e

SCAN_COMMAND=$(grep -A1 "Scan Command" CLAUDE.md | tail -n1 | cut -d":" -f2- | xargs || echo "npm run security:scan")
FAIL_THRESHOLD=$(grep -A1 "Fail Threshold" CLAUDE.md | tail -n1 | cut -d":" -f2- | xargs || echo "HIGH")

RESULTS_FILE=".ralph/security_audit.json"

# The scan command should be configured to output JSON
eval "$SCAN_COMMAND" > "$RESULTS_FILE"

# This is a simplified parser. A real implementation would need to handle
# the specific JSON format of each security tool (npm audit, semgrep, bandit, etc.)

VULNERABILITIES_FOUND=false

# Example for npm audit format
if jq -e ".vulnerabilities" "$RESULTS_FILE" > /dev/null; then
    HIGH_VULNS=$(jq -r ".vulnerabilities | with_entries(select(.value.severity == \"high\")) | length" "$RESULTS_FILE")
    CRITICAL_VULNS=$(jq -r ".vulnerabilities | with_entries(select(.value.severity == \"critical\")) | length" "$RESULTS_FILE")

    if [ "$FAIL_THRESHOLD" == "HIGH" ] && ([ "$HIGH_VULNS" -gt 0 ] || [ "$CRITICAL_VULNS" -gt 0 ]); then
        VULNERABILITIES_FOUND=true
    elif [ "$FAIL_THRESHOLD" == "CRITICAL" ] && [ "$CRITICAL_VULNS" -gt 0 ]; then
        VULNERABILITIES_FOUND=true
    fi
fi

if [ "$VULNERABILITIES_FOUND" = true ]; then
    echo "FAIL: Security vulnerabilities found that meet or exceed the threshold ($FAIL_THRESHOLD)."
    echo "Audit results: $RESULTS_FILE"
    echo "Triggering self-correction loop..."
    exit 1
fi

echo "Security audit passed."
